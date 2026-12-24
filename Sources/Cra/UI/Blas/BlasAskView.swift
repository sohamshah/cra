import CraCore
import BlasKit
import SwiftUI

/// The conversation: questions, answers with their sources, and the field. In the side panel and in a tab.
struct BlasAskView: View {
    @Environment(BlasFreshness.self) private var fresh
    @Bindable var conversation: BlasConversation
    /// Narrow, in the side panel.
    var compact = false
    var open: (BlasAddress) -> Void
    @State private var talks: [TalkRecord] = []
    @State private var height: CGFloat = 0
    @FocusState private var typing: Bool
    private let service = BlasService.shared

    var body: some View {
        VStack(spacing: 0) {
            if !compact { BlasCrumbs(parts: ["Ask"]).padding(.horizontal, 32).frame(maxWidth: 960) }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if conversation.turns.isEmpty { opening }
                        ForEach(conversation.turns) { turn in
                            let isLast = turn.id == conversation.turns.last?.id
                            BlasTurnView(turn: turn, working: conversation.isAnswering && isLast, compact: compact, open: open).id(turn.id)
                                // Room under a new question, so it can stand at the top while its answer grows.
                                .frame(minHeight: isLast && conversation.turns.count > 2 ? max(0, height - 110) : nil, alignment: .top)
                        }
                    }
                    .frame(maxWidth: 760, alignment: .leading)
                    .padding(.horizontal, compact ? 14 : 32).padding(.vertical, compact ? 14 : conversation.turns.isEmpty ? 0 : 24)
                    .frame(maxWidth: 960, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .onChange(of: conversation.turns.count) {
                    guard conversation.turns.count > 2, let question = conversation.turns.dropLast().last?.id else { return }
                    withAnimation(.easeOut(duration: Design.Motion.moving(Design.Motion.fade, reduceMotion: ReduceMotion.isOn))) { proxy.scrollTo(question, anchor: .top) }
                }
            }
            field
        }
        .environment(\.openURL, OpenURLAction { url in
            if let address = BlasAddress(url.absoluteString), address.page == .page, let id = address.id {
                Task { if let page = try? await service.reader?.page(id) { service.open(page: page.address) } }
            } else if ["http", "https"].contains(url.scheme) { service.open(page: url.absoluteString) }
            return .handled
        })
        .task(id: fresh.revision) { talks = (try? await service.reader?.talks(limit: 12)) ?? [] }
        .onAppear { typing = true }
    }

    private var opening: some View {
        VStack(alignment: .leading, spacing: 14) {
            if compact {
                Text("Ask about this page").blasDisplay(BlasLook.Size.panelTitle).accessibilityAddTraits(.isHeader)
                Text("Or about anything else you have read.").font(.system(size: BlasLook.Size.body)).foregroundStyle(.blas(.muted))
            } else {
                BlasHeader(number: "03", kind: "Questions and answers", title: "Ask", intro: "Answers come from the pages you visited, and each one lists them.")
            }
            if conversation.usesPage {
                VStack(alignment: .leading, spacing: 0) { ForEach(conversation.commands.prefix(7)) { command in BlasRule(); row(command) } }.padding(.top, 4)
            }
            if !talks.isEmpty, !compact {
                BlasSection(title: "Earlier conversations") {
                    BlasRows(talks) { talk in
                        Button { conversation.load(talk) } label: {
                            HStack(spacing: 14) {
                                Text(talk.title).font(.system(size: BlasLook.Size.body)).lineLimit(1)
                                Spacer(minLength: 0)
                                BlasLabel(talk.at.formatted(.relative(presentation: .named))).lineLimit(1).fixedSize()
                            }.frame(height: 38).contentShape(Rectangle())
                        }
                        .buttonStyle(BlasRowButton())
                        .contextMenu { Button("Delete Conversation") { let id = talk.id; service.perform { try await $0.forget(talk: id) } } }
                    }
                }
            }
        }
    }

    private func row(_ command: Prompts.Command) -> some View {
        Button { conversation.ask("/\(command.name)") } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("/\(command.name)").font(BlasType.mono(BlasLook.Size.time, .medium))
                Text(command.about).font(.system(size: BlasLook.Size.note)).foregroundStyle(.blas(.muted)).lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.horizontal, 6).frame(minHeight: 32).contentShape(Rectangle())
        }.buttonStyle(BlasRowButton())
    }

    private var matching: [Prompts.Command] {
        guard conversation.draft.hasPrefix("/"), !conversation.draft.contains(" ") else { return [] }
        let typed = conversation.draft.dropFirst().lowercased()
        return conversation.commands.filter { $0.name.hasPrefix(typed) && $0.name != typed }
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !matching.isEmpty { VStack(alignment: .leading, spacing: 0) { ForEach(matching) { command in row(command); BlasRule() } } }
            TextField(conversation.turns.isEmpty ? "Ask, or type / for commands" : "Ask a follow-up", text: $conversation.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: BlasLook.Size.body))
                .lineLimit(1...8)
                .focused($typing)
                .onSubmit { send() }
            HStack(spacing: 6) {
                if compact { BlasToggleChip(title: "Page", shape: .page, on: $conversation.usesPage) }
                BlasToggleChip(title: "Memory", on: $conversation.usesMemory)
                Spacer()
                Text(service.providerKind == .chatServer ? service.settings.serverModel : service.providerKind.short).font(.system(size: BlasLook.Size.caption)).foregroundStyle(.blas(.muted)).lineLimit(1)
                    .help(service.providerKind.leavesThisMac ? "Your question, the page and the pages found are sent to Anthropic." : "What you ask goes to \(service.providerKind.name).")
                if !conversation.turns.isEmpty {
                    Button { conversation.clear() } label: { Image(systemName: "square.and.pencil") }.buttonStyle(.plain).foregroundStyle(.blas(.muted)).help("New Conversation")
                        .accessibilityLabel("New Conversation")
                }
                Button { conversation.isAnswering ? conversation.stop() : send() } label: {
                    Image(systemName: conversation.isAnswering ? "stop.fill" : "arrow.up")
                }
                .buttonStyle(BlasButton(isMain: true)).disabled(!conversation.isAnswering && conversation.draft.isEmpty)
                .accessibilityLabel(conversation.isAnswering ? "Stop" : "Ask")
            }
        }
        .padding(11)
        .blasField(focused: typing)
        .frame(maxWidth: 760)
        .padding(.horizontal, compact ? 10 : 32).padding(.vertical, compact ? 10 : 20)
        .frame(maxWidth: 960, alignment: .leading)
    }

    private func send() { conversation.ask(conversation.draft) }
}

private struct BlasTurnView: View {
    let turn: BlasConversation.Turn
    let working: Bool
    let compact: Bool
    var open: (BlasAddress) -> Void
    @State private var showsSteps = false

    var body: some View {
        if turn.role == .user {
            VStack(alignment: .leading, spacing: 3) {
                Text(turn.text).font(.system(size: BlasLook.Size.lead, weight: .semibold)).textSelection(.enabled)
                if !turn.about.isEmpty { Text("With \(turn.about)").font(.system(size: BlasLook.Size.caption)).foregroundStyle(.blas(.muted)) }
            }.padding(.top, 4)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if !turn.steps.isEmpty {
                    Button { showsSteps.toggle() } label: {
                        Label(working ? turn.steps.last ?? "" : "\(turn.steps.count) lookup\(turn.steps.count == 1 ? "" : "s")", systemImage: "magnifyingglass").lineLimit(1)
                    }.buttonStyle(.plain).font(.system(size: BlasLook.Size.caption)).foregroundStyle(.blas(.muted))
                    if showsSteps { ForEach(Array(turn.steps.enumerated()), id: \.offset) { _, step in Text(step).font(.system(size: BlasLook.Size.caption)).foregroundStyle(.blas(.muted)) } }
                }
                if !turn.text.isEmpty { BlasMarkdown(text: turn.text, numbers: numbers, narrow: compact) }
                if working { ProgressView().controlSize(.small).accessibilityLabel("Answering") }
                if let failure = turn.failure { Label(failure, systemImage: "exclamationmark.circle").font(.system(size: BlasLook.Size.note)).foregroundStyle(.blas(.accent)).textSelection(.enabled) }
                if !turn.sources.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        BlasLabel("Sources").padding(.top, 6).padding(.bottom, 8)
                        ForEach(Array(turn.sources.enumerated()), id: \.element.id) { index, page in
                            BlasRule()
                            BlasPageRow(page: page, lead: "\(index + 1)", dense: true, show: { open(BlasAddress(.page, id: page.id)) })
                        }
                    }
                }
                if !working, !turn.text.isEmpty {
                    Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(copyable, forType: .string) } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.plain).font(.system(size: BlasLook.Size.caption)).foregroundStyle(.blas(.muted)).help("Copy Answer").accessibilityLabel("Copy Answer")
                }
            }
        }
    }

    private var numbers: [Int64: Int] { Dictionary(turn.sources.enumerated().map { ($1.id, $0 + 1) }, uniquingKeysWith: { a, _ in a }) }

    /// With the sources' addresses, so it reads the same anywhere.
    private var copyable: String {
        var text = turn.text
        for (id, number) in numbers { text = text.replacingOccurrences(of: "p\(id)]", with: "\(number)]").replacingOccurrences(of: "p\(id),", with: "\(number),") }
        return turn.sources.isEmpty ? text : text + "\n\n" + turn.sources.enumerated().map { "[\($0 + 1)] \($1.displayTitle) \($1.address)" }.joined(separator: "\n")
    }
}

struct BlasToggleChip: View {
    let title: String
    /// What it adds to the question; the mark stands for the memory.
    var shape: BlasShape?
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle() } label: {
            HStack(spacing: 5) {
                if let shape { BlasGlyph(shape: shape, size: BlasLook.Size.smallGlyph, tone: on ? .accent : .ink) }
                else { BlasFossilShape().frame(width: BlasLook.Size.smallGlyph, height: BlasLook.Size.smallGlyph) }
                Text(title)
            }.lineLimit(1).fixedSize().font(.system(size: BlasLook.Size.note, weight: .medium))
        }.buttonStyle(BlasChipStyle(on: on)).accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension BlasSettings.Provider {
    var short: String {
        switch self { case .claudeCode: "Claude Code"; case .claudeAPI: "Claude API"; case .onDevice: "On this Mac"; case .chatServer: "Server" }
    }
}
