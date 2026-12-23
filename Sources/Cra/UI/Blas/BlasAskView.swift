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
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if conversation.turns.isEmpty { opening }
                        ForEach(conversation.turns) { turn in
                            let isLast = turn.id == conversation.turns.last?.id
                            BlasTurnView(turn: turn, working: conversation.isAnswering && isLast, compact: compact, open: open).id(turn.id)
                                // Room under a new question, so it can stand at the top while its answer grows.
                                .frame(minHeight: isLast && conversation.turns.count > 2 ? max(0, height - 110) : nil, alignment: .top)
                        }
                    }
                    .padding(compact ? 14 : 28)
                    .frame(maxWidth: 760)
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
            Text(compact ? "Ask about this page, or anything you have read." : "Ask anything you have read")
                .font(.system(size: compact ? BlasLook.Size.body : BlasLook.Size.title, weight: compact ? .medium : .semibold))
            if !compact {
                Text("Answers come from the pages you visited, and say which.").foregroundStyle(.secondary)
            }
            if conversation.usesPage {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(conversation.commands.prefix(7)) { command in
                        Button { conversation.ask("/\(command.name)") } label: {
                            HStack(alignment: .firstTextBaseline) {
                                Text("/\(command.name)").fontWeight(.medium)
                                Text(command.about).foregroundStyle(.secondary).lineLimit(1)
                                Spacer(minLength: 0)
                            }.padding(.vertical, 5).padding(.horizontal, 8).contentShape(Rectangle())
                        }.buttonStyle(BlasRowButton())
                    }
                }.font(.system(size: BlasLook.Size.note)).padding(.horizontal, -8)
            }
            if !talks.isEmpty, !compact {
                Text("Earlier").font(.system(size: BlasLook.Size.note, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 10)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(talks) { talk in
                        Button { conversation.load(talk) } label: {
                            HStack {
                                Text(talk.title).lineLimit(1)
                                Spacer()
                                Text(talk.at, format: .relative(presentation: .named)).foregroundStyle(.tertiary).font(.system(size: BlasLook.Size.caption))
                            }.padding(.vertical, 6).padding(.horizontal, 8).contentShape(Rectangle())
                        }
                        .buttonStyle(BlasRowButton())
                        .contextMenu { Button("Delete Conversation") { let id = talk.id; service.perform { try await $0.forget(talk: id) } } }
                    }
                }.padding(.horizontal, -8)
            }
        }
    }

    private var matching: [Prompts.Command] {
        guard conversation.draft.hasPrefix("/"), !conversation.draft.contains(" ") else { return [] }
        let typed = conversation.draft.dropFirst().lowercased()
        return conversation.commands.filter { $0.name.hasPrefix(typed) && $0.name != typed }
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !matching.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(matching) { command in
                        Button { conversation.ask("/\(command.name)") } label: {
                            HStack { Text("/\(command.name)").fontWeight(.medium); Text(command.about).foregroundStyle(.secondary); Spacer() }
                                .padding(.vertical, 4).padding(.horizontal, 6).contentShape(Rectangle())
                        }.buttonStyle(BlasRowButton())
                    }
                }.font(.system(size: BlasLook.Size.note))
            }
            TextField(conversation.turns.isEmpty ? "Ask, or type / for commands" : "Ask a follow-up", text: $conversation.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: BlasLook.Size.body))
                .lineLimit(1...8)
                .focused($typing)
                .onSubmit { send() }
            HStack(spacing: 6) {
                if compact { BlasToggleChip(title: "Page", symbol: "doc.text", on: $conversation.usesPage) }
                BlasToggleChip(title: "Memory", symbol: "brain", on: $conversation.usesMemory)
                Spacer()
                Text(service.providerKind == .chatServer ? service.settings.serverModel : service.providerKind.short).font(.system(size: BlasLook.Size.caption)).foregroundStyle(.tertiary).lineLimit(1)
                    .help(service.providerKind.leavesThisMac ? "Your question, the page and the pages found are sent to Anthropic." : "What you ask goes to \(service.providerKind.name).")
                if !conversation.turns.isEmpty {
                    Button { conversation.clear() } label: { Image(systemName: "square.and.pencil") }.buttonStyle(.plain).foregroundStyle(.secondary).help("New Conversation")
                        .accessibilityLabel("New Conversation")
                }
                Button { conversation.isAnswering ? conversation.stop() : send() } label: {
                    Image(systemName: conversation.isAnswering ? "stop.circle.fill" : "arrow.up.circle.fill").font(.system(size: BlasLook.Size.sendGlyph)).symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(.plain)
                .foregroundStyle(conversation.isAnswering || !conversation.draft.isEmpty ? Color.accentColor : .secondary)
                .accessibilityLabel(conversation.isAnswering ? "Stop" : "Ask")
            }
        }
        .padding(11)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: BlasLook.Radius.field, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: BlasLook.Radius.field, style: .continuous).strokeBorder(Color.primary.opacity(typing ? BlasLook.Ink.focusedBorder : BlasLook.Ink.border)) }
        .frame(maxWidth: 760)
        .padding(compact ? 10 : 20)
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
                if !turn.about.isEmpty { Text("With \(turn.about)").font(.system(size: BlasLook.Size.caption)).foregroundStyle(.tertiary) }
            }.padding(.top, 4)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if !turn.steps.isEmpty {
                    Button { showsSteps.toggle() } label: {
                        Label(working ? turn.steps.last ?? "" : "\(turn.steps.count) lookup\(turn.steps.count == 1 ? "" : "s")", systemImage: "magnifyingglass").lineLimit(1)
                    }.buttonStyle(.plain).font(.system(size: BlasLook.Size.caption)).foregroundStyle(.secondary)
                    if showsSteps { ForEach(Array(turn.steps.enumerated()), id: \.offset) { _, step in Text(step).font(.system(size: BlasLook.Size.caption)).foregroundStyle(.tertiary) } }
                }
                if !turn.text.isEmpty { BlasMarkdown(text: turn.text, numbers: numbers, narrow: compact) }
                if working { ProgressView().controlSize(.small).accessibilityLabel("Answering") }
                if let failure = turn.failure { Label(failure, systemImage: "exclamationmark.circle").font(.system(size: BlasLook.Size.note)).foregroundStyle(.secondary).textSelection(.enabled) }
                if !turn.sources.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(turn.sources.enumerated()), id: \.element.id) { index, page in
                            BlasPageRow(page: page, lead: "\(index + 1)", dense: true, show: { open(BlasAddress(.page, id: page.id)) })
                        }
                    }.padding(.horizontal, -8)
                }
                if !working, !turn.text.isEmpty {
                    Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(copyable, forType: .string) } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.plain).font(.system(size: BlasLook.Size.caption)).foregroundStyle(.tertiary).help("Copy Answer").accessibilityLabel("Copy Answer")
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
    let symbol: String
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle() } label: {
            Label(title, systemImage: symbol).lineLimit(1).fixedSize().font(.system(size: BlasLook.Size.caption, weight: .medium)).padding(.vertical, 3).padding(.horizontal, 8)
                .background(on ? Color.accentColor.opacity(BlasLook.Ink.chosen) : Color.primary.opacity(BlasLook.Ink.fill), in: Capsule())
                .foregroundStyle(on ? Color.accentColor : .secondary)
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension BlasSettings.Provider {
    var short: String {
        switch self { case .claudeCode: "Claude Code"; case .claudeAPI: "Claude API"; case .onDevice: "On this Mac"; case .chatServer: "Server" }
    }
}
