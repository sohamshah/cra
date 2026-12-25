import AppKit
import CraCore
import BlasKit

/// `cra://debug?blas=<step>&label=<label>`: the knowledge graph for scenarios (Tests/Scenarios/blas.scenario).
///   state              "blas <label>: recording= pages= visits= read= searches= notes= waiting= panel= problem="
///   page:<text>        what is known of the page whose address holds the text: "blas <label> page: title= visits= seconds=
///                      words= arrival= names= linkedFrom=", or "none"
///   search:<query>     "blas <label> search: <title> | <title>…"
///   answers            the front tab's conversation, or the panel's: "blas <label> answers: turns= busy= last= about= sources= failure="
///   watchWindows       remembers the browser windows open now
///   windowsLeft        "blas <label> windows left: <n>": those of them that are closed and still in memory
///   touch              the graph changed: what is seen of it loads again
///   ask:<question>     asks in the panel, with the page in front
///   draft              what stands unsent in the front Blas tab's field
///   never:<host>       Never Remember, without the question
///   held               "blas <label> held: tabs= surfaces= navigators= conversations= queries=": what is in memory of its
///                      views, and the statements read for them since the last time
///   tabs               the front Blas tab's address and title
///   know:<address>     puts a page into the memory that nobody visited here, with a few words
///   save               Save Selection to Memory, as ⌥⌘S does it
///   marks              "blas <label> marks: <n>": the saved texts marked on the page in front
///   notice             "blas <label> notice: <title> | <detail> | <button>…", or "none": the slip over the page in front
///   press:<button>     presses that button of it
///   place:<text>       "blas <label> place: <0 to 100> <words>": where reading stopped on the page whose address holds the text
///   layers             "blas <label> layers: weeks= months= pages= saved=", the last two of the newest month
///   unfold:<n>         clicks the n-th layer in view; unfolded  "blas <label> unfolded: open= moving= part= frames= slowest=" (ms)
///   poster:<look>      writes the picture of all the layers, light or dark, to layers.png in the data folder
///   look               "blas <label> look: worn=<0|1> title=<font> label=<font> art=<drawings read>": whether the app wears the
///                      fork's look, and what its type and drawings came from (blas-look.scenario)
extension BlasService {
    private static var debugStatements = 0

    func debug(_ raw: String, label: String) {
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init), text = parts.count > 1 ? parts[1] : ""
        func note(_ line: String) { CraLog.note("blas \(label)\(line)") }
        let shown = (app?.main?.browsers.visibleRuntime?.browser as? BlasBrowser)?.debugNavigator
        let conversation = shown?.conversation ?? app?.main?.blasPanel.conversation
        Task {
            guard let reader else { return note(": closed problem=\(problem ?? "none")") }
            switch parts.first ?? "" {
            case "state":
                guard let stats = try? await reader.stats() else { return note(": unreadable") }
                note(": recording=\(settings.recording ? 1 : 0) pages=\(stats.pages) visits=\(stats.visits) read=\(stats.read) searches=\(stats.searches) notes=\(stats.notes) waiting=\(stats.waitingToEmbed) panel=\(app?.main?.sidePanel.own == nil ? 0 : 1) problem=\(problem ?? "none")")
            case "page":
                let recent = (try? await reader.recent(limit: 400)) ?? []
                guard let page = recent.first(where: { $0.address.contains(text) }) else { return note(" page: none") }
                let visits = (try? await reader.visits(page: page.id)) ?? [], names = (try? await reader.entities(page: page.id)) ?? []
                var from = "none"
                if let previous = visits.first?.from, let visit = try? await reader.page(visit: previous) { from = visit.title }
                note(" page: title=\(page.title) visits=\(page.visits) seconds=\(Int(page.seconds)) words=\(page.words) arrival=\(visits.first?.arrival.rawValue ?? "none") names=\(names.map(\.name).joined(separator: ",")) linkedFrom=\(from)")
            case "search":
                note(" search: " + ((try? await reader.search(text)) ?? []).map(\.page.displayTitle).joined(separator: " | "))
            case "answers":
                let turn = conversation?.turns.last, question = conversation?.turns.dropLast().last
                note(" answers: turns=\(conversation?.turns.count ?? 0) busy=\(conversation?.isAnswering == true ? 1 : 0) last=\(turn?.text.replacingOccurrences(of: "\n", with: "⏎") ?? "none") about=\(question?.about ?? "none") sources=\(turn?.sources.map(\.displayTitle).joined(separator: ",") ?? "") failure=\(turn?.failure ?? "none")")
            case "touch": changed()
            case "save": saveSelection()
            case "know":
                let id = Int64(Date().timeIntervalSince1970 * 1000)
                _ = try? await store?.record(.init(id: id, address: text, title: "Kept for later", at: Date().addingTimeInterval(-3600), arrival: .typed))
                _ = try? await store?.save(.init(title: "Kept for later", author: "", tags: [], text: "What this page said while it was still there.", links: []), address: text, at: Date().addingTimeInterval(-3600))
            case "marks":
                let count = await pageInFront.asyncMap { await self.evaluate("(window.__blasMarks || []).length * (CSS.highlights.has('blas-kept') ? 1 : 0)", in: $0.browser) }
                note(" marks: \((count.flatMap { $0 } as? NSNumber)?.intValue ?? 0)")
            case "notice":
                let shown = pageInFront.flatMap { BlasNotice.shown(on: $0.browser) }
                note(" notice: " + (shown.map { ([$0.title, $0.detail] + $0.actions.map(\.title)).joined(separator: " | ") } ?? "none"))
            case "press":
                guard let shown = pageInFront.flatMap({ BlasNotice.shown(on: $0.browser) }), let action = shown.actions.first(where: { $0.title == text }) else { return note(" press: no \(text)") }
                shown.leave()
                action.run()
            case "place":
                guard let page = (try? await reader.recent(limit: 400))?.first(where: { $0.address.contains(text) }), let place = try? await reader.place(page: page.id) else { return note(" place: none") }
                note(" place: \(Int(place.depth * 100)) \(place.words)")
            case "layers":
                guard let weeks = try? await reader.layers(by: .week), let months = try? await reader.layers(by: .month) else { return note(" layers: unreadable") }
                note(" layers: weeks=\(weeks.count) months=\(months.count) pages=\(months.first?.pages ?? 0) saved=\(months.first?.saved ?? 0)")
            case "unfold":
                guard let row = BlasUnfolding.latest?.row(Int(text) ?? 0) else { return note(" unfold: none") }
                NotificationCenter.default.post(name: BlasUnfolding.pressed, object: row)
            case "unfolded": note(" unfolded: \(BlasUnfolding.latest?.readout ?? "none")")
            case "poster":
                let png = (try? await reader.layers(by: .month)).flatMap { BlasPoster.png($0, names: true, dark: text == "dark") }
                try? png?.write(to: paths.folder.appendingPathComponent("layers.png"))
                note(" poster: \(png?.count ?? 0 > 10_000 ? "written" : "none")")
            case "look":
                let art = [BlasPicture.lockup, BlasPicture.atlas, BlasPicture.journal, BlasPicture.slip].compactMap { $0 }.count
                note(" look: worn=\(ForkIdentity.wearsItsLook ? 1 : 0) \(BlasType.readout) art=\(art + (BlasPicture.clay == nil ? 0 : 1))")
            case "ask": app?.main?.blasPanel.conversation.ask(text)
            case "draft": note(" draft: \(conversation?.draft ?? "")")
            case "never": remember(.never, host: text)
            case "held":
                let held = BlasHeld.count, run = await reader.statementsRun, queries = run - Self.debugStatements
                Self.debugStatements = run
                note(" held: tabs=\(held["BlasBrowser"] ?? 0) surfaces=\(held["BlasSurface"] ?? 0) navigators=\(held["BlasNavigator"] ?? 0) conversations=\(held["BlasConversation"] ?? 0) queries=\(queries)")
            case "watchWindows": BlasHeld.watchWindows()
            case "windowsLeft": BlasHeld.closedWindows { note(" windows left: \($0)") }
            case "tabs": note(" tab: \(shown?.address.url ?? "none") title=\(shown?.title ?? "none") heading=\(shown?.heading ?? "")")
            default: note(": unknown step \(raw)")
            }
        }
    }
}

private extension Optional {
    func asyncMap<T>(_ change: (Wrapped) async -> T) async -> T? { if let self { await change(self) } else { nil } }
}

/// Stands in for a model (CRA_BLAS_FAKE_MODEL=1): says what it was given, and cites the first page of the evidence.
struct BlasFakeProvider: AssistantProvider {
    static let isOn = ProcessInfo.processInfo.environment["CRA_BLAS_FAKE_MODEL"] == "1"
    let room = 40_000
    func stream(_ request: AssistantRequest) -> AsyncThrowingStream<AssistantEvent, Error> {
        AsyncThrowingStream { out in
            let given = request.messages.last?.text ?? ""
            let cited = given.range(of: #"\[p\d+\]"#, options: .regularExpression).map { " " + given[$0] } ?? ""
            let asked = given.components(separatedBy: "\n").last ?? ""
            // "slowly …": the answer is waited for, to see what is shown meanwhile.
            Task {
                if asked.hasPrefix("slowly") { try? await Task.sleep(for: .seconds(4)) }
                for word in "Asked **\(asked)** with\(given.contains("<page ") ? " a page" : "")\(given.contains("<selection>") ? " a selection" : "")\(given.contains("<memory>") ? " memory" : "").\(cited)".split(separator: " ") {
                    out.yield(.text(word + " "))
                }
                out.finish()
            }
        }
    }
}
