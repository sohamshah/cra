import BlasKit
import CraCore
import SwiftUI

/// The text the memory kept of a page, set to be read: for when the page itself is gone, or out of reach.
struct BlasCopyView: View {
    @Environment(BlasFreshness.self) private var fresh
    let id: Int64
    let navigator: BlasNavigator
    @State private var page: PageRecord?
    @State private var blocks: [KeptText.Block] = []
    @State private var loaded = false
    private let service = BlasService.shared

    var body: some View {
        BlasColumn(crumbs: ["Kept copy"] + (page.map { [$0.host] } ?? []), width: 760) {
            if let page {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 7) { BlasGlyph(shape: BlasShape(.page(page.kind))); BlasLabel("Kept copy") }
                    Text(page.displayTitle).font(BlasType.slip(BlasLook.Size.name(page.displayTitle))).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                    BlasFacts((page.author.isEmpty ? [] : ["by \(page.author)"]).joined() + (page.author.isEmpty ? "" : " · ") + "\(page.host) · last seen \(page.lastSeen.formatted(date: .long, time: .omitted))")
                    BlasFlow(spacing: 8) {
                        Button("Open Page") { service.open(page: page.address) }
                        if let archive = KeptText.archive(of: page.address, on: page.lastSeen) { Button("Look in Web Archive") { service.open(page: archive) }.help("Asks web.archive.org for this address") }
                        Button("Page Details") { navigator.go(BlasAddress(.page, id: id)) }
                    }.buttonStyle(BlasButton()).padding(.top, 8)
                }.padding(.top, 26)
                if blocks.isEmpty, loaded { BlasEmpty(title: "No text kept", detail: "Only the address and the title of this page were kept.") }
                LazyVStack(alignment: .leading, spacing: 13) {
                    ForEach(blocks) { block in
                        if block.kind == .heading { Text(block.text).font(BlasType.slip(BlasLook.Size.panelTitle)).padding(.top, 12).textSelection(.enabled).accessibilityAddTraits(.isHeader) }
                        else { Text(marked(block)).font(.system(size: BlasLook.Size.field)).lineSpacing(6).textSelection(.enabled) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                .overlay(alignment: .top) { if !blocks.isEmpty { BlasRule().offset(y: -12) } }
                if !blocks.isEmpty { BlasFacts("Only the words of the page are kept, without its pictures and layout.") }
            }
        }
        .task(id: "\(id) \(fresh.revision)") {
            guard let reader = service.reader else { return }
            page = (try? await reader.page(id)) ?? nil
            navigator.heading = page.map { "\($0.displayTitle) (kept copy)" } ?? ""
            let saved = ((try? await reader.notes(page: id)) ?? []).filter { $0.kind == .highlight }.map(\.text)
            blocks = KeptText.blocks((try? await reader.text(id)) ?? "", title: page?.displayTitle ?? "", highlights: saved)
            loaded = true
        }
    }

    private func marked(_ block: KeptText.Block) -> AttributedString {
        var text = AttributedString(block.text)
        for mark in block.marks {
            guard let range = Range(mark, in: text) else { continue }
            text[range].backgroundColor = .blas(.focalFill).opacity(BlasMarks.fill)
            text[range].underlineStyle = .init(pattern: .solid, color: .blas(.accent))
        }
        return text
    }
}
