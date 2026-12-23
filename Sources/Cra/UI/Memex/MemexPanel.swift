import AppKit
import CraCore
import MemexKit
import SwiftUI

/// Beside the page: what you have read that belongs with it, and a conversation about it.
struct MemexPanelView: View {
    let conversation: MemexConversation
    @State private var related: [MemexReader.Related] = []
    @State private var known: PageRecord?
    @State private var showsAll = false
    private let service = MemexService.shared

    var body: some View {
        VStack(spacing: 0) {
            if known != nil || !related.isEmpty { memory; Divider() }
            MemexAskView(conversation: conversation, compact: true) { service.open($0) }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .task(id: "\(service.front) \(service.revision)") {
            guard let reader = service.reader else { return }
            let page = (try? await reader.page(address: service.front)) ?? nil
            let found = page == nil ? [] : (try? await reader.related(to: page!.id, limit: 8)) ?? []
            guard !Task.isCancelled else { return }
            (known, related) = (page, found)
        }
    }

    private var memory: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(summary).font(.system(size: MemexLook.Size.caption)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if let known {
                    Button { let id = known.id, on = !known.starred; service.perform { try await $0.star(on, page: id) } } label: { Image(systemName: known.starred ? "star.fill" : "star").foregroundStyle(known.starred ? .yellow : .secondary) }
                        .help(known.starred ? "Remove Star" : "Star This Page").accessibilityLabel(known.starred ? "Remove Star" : "Star This Page")
                    Button { service.open(MemexAddress(.page, id: known.id)) } label: { Image(systemName: "info.circle").foregroundStyle(.secondary) }.help("What Memex knows of this page").accessibilityLabel("Page Details")
                }
            }.buttonStyle(.plain)
            if !related.isEmpty {
                VStack(spacing: 0) { ForEach(showsAll ? related : Array(related.prefix(3))) { other in MemexPageRow(page: other.page, detail: other.reason, dense: true, show: { service.open(MemexAddress(.page, id: other.id)) }) } }.padding(.horizontal, -8)
                if related.count > 3 { Button(showsAll ? "Fewer" : "\(related.count - 3) more from memory") { showsAll.toggle() }.buttonStyle(.plain).font(.system(size: MemexLook.Size.caption)).foregroundStyle(.tertiary) }
            }
        }.padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var summary: String {
        guard let known else { return "" }
        if known.visits <= 1 { return related.isEmpty ? "First time here" : "First time here. You have read:" }
        return "Visited \(known.visits) times, \(MemexText.time(known.seconds)) in all"
    }
}

/// The panel in one browser window.
@MainActor
final class MemexPanel {
    let conversation = MemexConversation(usesPage: true)
    private(set) lazy var view: NSView = {
        let host = NSHostingView(rootView: MemexPanelView(conversation: conversation))
        host.sizingOptions = []
        host.safeAreaRegions = []
        return host
    }()
}
