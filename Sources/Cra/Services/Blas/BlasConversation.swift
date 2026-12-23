import AppKit
import BlasKit
import Observation

/// One conversation with the assistant, in the side panel or in a Blas tab.
@MainActor @Observable
final class BlasConversation {
    struct Turn: Identifiable, Equatable {
        let id = UUID()
        let role: AssistantMessage.Role
        var text: String
        /// What it looked up on the way, for the user to see.
        var steps: [String] = []
        var sources: [PageRecord] = []
        var failure: String?
        /// What the question was asked with ("this page"), under it.
        var about = ""
    }

    private(set) var turns: [Turn] = []
    private(set) var isAnswering = false
    private(set) var isThinking = false
    var draft = ""
    var usesPage: Bool
    var usesMemory = true
    private(set) var id = UUID().uuidString
    @ObservationIgnored private var task: Task<Void, Never>?
    /// What the model was sent for each question, page and evidence included, so a follow-up still has them.
    @ObservationIgnored private var sent: [AssistantMessage] = []
    @ObservationIgnored private let service: BlasService

    init(usesPage: Bool) {
        (service, self.usesPage) = (.shared, usesPage)
        BlasHeld.note(self)
    }

    func clear() {
        stop()
        (turns, sent, draft, id) = ([], [], "", UUID().uuidString)
    }

    func stop() {
        task?.cancel()
        task = nil
        isAnswering = false
        isThinking = false
    }

    func load(_ talk: TalkRecord) {
        clear()
        id = talk.id
        Task {
            guard let messages = try? await service.reader?.messages(talk: talk.id), id == talk.id else { return }
            turns = messages.map { Turn(role: $0.role, text: $0.text) }
            sent = messages.map { AssistantMessage($0.role, $0.text) }
            for i in turns.indices where turns[i].role == .assistant { turns[i].sources = await sources(of: turns[i].text) }
        }
    }

    /// The user's own commands (`blas-commands.json`) before the built-in ones of the same name.
    var commands: [Prompts.Command] {
        let own = (try? Data(contentsOf: service.paths.commands)).flatMap { try? JSONDecoder().decode([Prompts.Command].self, from: $0) } ?? []
        return own + Prompts.commands.filter { command in !own.contains { $0.name == command.name } }
    }

    func ask(_ raw: String) {
        let typed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, !isAnswering else { return }
        var question = typed
        if typed.hasPrefix("/") {
            let parts = typed.dropFirst().split(separator: " ", maxSplits: 1).map(String.init)
            if let name = parts.first, let command = commands.first(where: { $0.name == name.lowercased() }) {
                question = command.prompt + (parts.count > 1 ? "\n\n\(parts[1])" : "")
            }
        }
        draft = ""
        isAnswering = true
        turns.append(Turn(role: .user, text: typed))
        turns.append(Turn(role: .assistant, text: ""))
        let place = turns.count - 1, talk = id, title = turns[0].text
        task = Task { [weak self] in await self?.answer(question, shown: typed, place: place, talk: talk, title: title) }
    }

    private func answer(_ question: String, shown: String, place: Int, talk: String, title: String) async {
        defer { if id == talk { isAnswering = false; isThinking = false } }
        do {
            let provider = try service.provider()
            var parts: [String] = [], about: [String] = [], room = provider.room, pageAddress = ""
            if usesPage {
                if let page = await service.readPageInFront() {
                    let quoted = Prompts.open(title: page.title, address: page.address, text: String(page.text.prefix(room * 2 / 3)), selection: String(page.selection.prefix(room / 6)))
                    // The same page again needs saying once.
                    if !sent.contains(where: { $0.text.contains(quoted) }) { parts.append(quoted); room -= quoted.count }
                    about.append(page.selection.isEmpty ? "this page" : "the selection on this page")
                    pageAddress = page.address
                } else { about.append("no page: this one can't be read") }
            }
            if usesMemory, let reader = service.reader {
                let search = parts.isEmpty || !shown.hasPrefix("/") ? shown : turns.dropLast(2).last?.text ?? ""
                if !search.isEmpty {
                    let found = try await reader.evidence(for: search, pages: 8, budget: min(24_000, max(1500, room / 3))).filter { $0.page.address != pageAddress }
                    if !found.isEmpty { parts.append(Prompts.evidence(found)); about.append("\(found.count) pages from memory") }
                }
            }
            guard id == talk else { return }
            if turns.indices.contains(place - 1) { turns[place - 1].about = about.joined(separator: " · ") }
            parts.append(question)
            sent.append(.init(.user, parts.joined(separator: "\n\n")))
            let lookups = usesMemory && service.providerKind.looksUp
            let system = usesPage ? Prompts.page(now: Date(), lookups: lookups) : Prompts.memory(now: Date(), lookups: lookups)
            var text = "", shownAt = Date.distantPast
            for try await event in provider.stream(.init(system: system, messages: trimmed(to: provider.room), memory: lookups)) {
                guard id == talk else { return }
                switch event {
                case .text(let more): text += more; isThinking = false
                case .restart: text = ""
                case .thinking: isThinking = true
                case .tool(let name, let detail): turns[place].steps.append(Self.step(name, detail)); isThinking = true
                }
                // Drawing Markdown at every few letters costs more than reading them.
                if Date().timeIntervalSince(shownAt) > 0.08 { turns[place].text = text; shownAt = Date() }
            }
            try Task.checkCancellation()
            guard id == talk else { return }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            turns[place].text = text
            if text.isEmpty { throw AssistantError.failed("The model gave no answer.") }
            sent.append(.init(.assistant, text))
            turns[place].sources = await sources(of: text)
            let answer = text, page = pageAddress
            service.perform { store in
                try await store.add(.init(role: .user, text: shown, at: Date()), to: talk, title: title, page: page)
                try await store.add(.init(role: .assistant, text: answer, at: Date()), to: talk, title: title, page: page)
            }
        } catch {
            guard id == talk, turns.indices.contains(place) else { return }
            if sent.last?.role == .user { sent.removeLast() }
            turns[place].failure = error is CancellationError || Task.isCancelled ? "Stopped." : error.localizedDescription
        }
    }

    /// The latest messages that fit, starting with a question.
    private func trimmed(to room: Int) -> [AssistantMessage] {
        var kept: [AssistantMessage] = [], size = 0
        for message in sent.reversed() {
            size += message.text.count
            if !kept.isEmpty, size > room { break }
            kept.insert(message, at: 0)
        }
        while kept.count > 1, kept.first?.role == .assistant { kept.removeFirst() }
        return kept
    }

    private func sources(of text: String) async -> [PageRecord] { (try? await service.reader?.pages(Prompts.cited(text))) ?? [] }

    static func step(_ tool: String, _ detail: String) -> String {
        switch tool {
        case "search_memory": "Searched memory for “\(detail)”"
        case "read_page": "Read \(detail)"
        case "related_pages": "Looked for pages like \(detail)"
        case "browsing_day": "Looked at \(detail)"
        case "look_up_name": "Looked up \(detail)"
        case "recent_searches": "Looked at recent searches"
        default: tool
        }
    }
}

extension BlasSettings.Provider {
    /// Whether it can go on looking through the graph while it answers.
    var looksUp: Bool { self == .claudeCode || self == .claudeAPI }
}
