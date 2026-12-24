import AppKit
import CraCore
import BlasKit
import SwiftUI

/// Beside the page: what you have read that belongs with it, and a conversation about it.
struct BlasPanelView: View {
    let conversation: BlasConversation
    @State private var related: [BlasReader.Related] = []
    @State private var known: PageRecord?
    @State private var showsAll = false
    @Environment(BlasFreshness.self) private var fresh
    private let service = BlasService.shared

    var body: some View {
        VStack(spacing: 0) {
            if known != nil || !related.isEmpty { memory; BlasRule() }
            BlasAskView(conversation: conversation, compact: true) { service.open($0) }
        }
        .foregroundStyle(.blas(.ink))
        .tint(.blas(.accent))
        .background(.blas(.canvas))
        .task(id: "\(fresh.front) \(fresh.revision)") {
            guard let reader = service.reader else { return }
            let page = (try? await reader.page(address: fresh.front)) ?? nil
            let found = page == nil ? [] : (try? await reader.related(to: page!.id, limit: 8)) ?? []
            guard !Task.isCancelled else { return }
            (known, related) = (page, found)
        }
    }

    private var memory: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                BlasLabel(summary).lineLimit(1)
                Spacer()
                if let known {
                    Button { let id = known.id, on = !known.starred; service.perform { try await $0.star(on, page: id) } } label: { Image(systemName: known.starred ? "star.fill" : "star").foregroundStyle(known.starred ? .blas(.ink) : .blas(.muted)) }
                        .help(known.starred ? "Remove Star" : "Star This Page").accessibilityLabel(known.starred ? "Remove Star" : "Star This Page")
                    Button { service.open(BlasAddress(.page, id: known.id)) } label: { Image(systemName: "info.circle").foregroundStyle(.blas(.muted)) }.help("Page details").accessibilityLabel("Page Details")
                }
            }.buttonStyle(.plain)
            if !related.isEmpty {
                BlasRows(showsAll ? related : Array(related.prefix(3))) { other in BlasPageRow(page: other.page, detail: other.reason, dense: true, show: { service.open(BlasAddress(.page, id: other.id)) }) }.padding(.top, 5)
                if related.count > 3 { Button(showsAll ? "Show Fewer" : "Show \(related.count - 3) More") { showsAll.toggle() }.buttonStyle(.plain).font(.system(size: BlasLook.Size.caption)).foregroundStyle(.blas(.muted)).padding(.bottom, 2) }
            }
        }.padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var summary: String {
        guard let known else { return "" }
        if known.visits <= 1 { return related.isEmpty ? "First visit" : "First visit · Related pages" }
        return "\(known.visits) visits · \(BlasText.time(known.seconds))"
    }
}

/// The panel in one browser window.
@MainActor
final class BlasPanel {
    let conversation = BlasConversation(usesPage: true)
    private(set) lazy var view: NSView = BlasSurface(BlasPanelView(conversation: conversation))
}
