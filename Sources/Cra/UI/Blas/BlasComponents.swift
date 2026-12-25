import CraCore
import BlasKit
import SwiftUI

enum BlasText {
    static func time(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        return seconds < 45 ? "\(Int(seconds)) s" : minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }

    static func meta(_ page: PageRecord) -> String {
        var parts = [page.host]
        if page.lastSeen > .distantPast { parts.append(page.lastSeen.formatted(.relative(presentation: .named))) }
        if page.seconds >= 45 { parts.append(time(page.seconds)) }
        if !page.folder.isEmpty { parts.append(page.folder) }
        return parts.joined(separator: " · ")
    }

    /// A match's words, the matched ones in bold.
    static func snippet(_ raw: String) -> AttributedString {
        var out = AttributedString()
        for (index, part) in raw.components(separatedBy: SearchHit.open).enumerated() {
            let halves = part.components(separatedBy: SearchHit.close)
            if index == 0 || halves.count < 2 { out += AttributedString(part.replacingOccurrences(of: SearchHit.close, with: "")); continue }
            var strong = AttributedString(halves[0])
            strong.font = .system(size: BlasLook.Size.note, weight: .semibold)
            strong.foregroundColor = .blas(.ink)
            out += strong + AttributedString(halves.dropFirst().joined())
        }
        return out
    }

    static func symbol(_ kind: PageKind) -> String {
        switch kind {
        case .page: "doc.text"; case .search: "magnifyingglass"; case .code: "chevron.left.forwardslash.chevron.right"; case .paper: "text.book.closed"
        case .video: "play.rectangle"; case .document: "doc.richtext"; case .conversation: "bubble.left.and.bubble.right"; case .artifact: "square.on.square.dashed"
        case .social: "person.2"; case .mail: "envelope"; case .pdf: "doc"; case .file: "doc"; case .home: "house"
        }
    }

    static func name(_ kind: EntityKind) -> String {
        switch kind {
        case .topic: "Topics"; case .person: "People"; case .organization: "Organizations"; case .place: "Places"; case .project: "Projects"; case .paper: "Papers"; case .product: "Products"
        }
    }

    /// What one of them is.
    static func one(_ kind: GraphNode.Kind) -> String {
        switch kind {
        case .page(let page): return page == .paper ? "Paper" : page == .pdf ? "PDF" : page == .video ? "Video" : page == .code ? "Code" : "Page"
        case .entity(let kind):
            switch kind {
            case .topic: return "Topic"; case .person: return "Person"; case .organization: return "Organization"; case .place: return "Place"; case .project: return "Project"
            case .paper: return "Paper"; case .product: return "Product"
            }
        }
    }
}

struct BlasIcon: View {
    let page: PageRecord
    var size: CGFloat = 16
    var body: some View {
        if let image = BlasService.shared.app?.favicons.image(for: page.address) {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: BlasLook.Radius.icon))
        } else {
            Image(systemName: BlasText.symbol(page.kind)).font(.system(size: size * 0.75)).foregroundStyle(.blas(.muted)).frame(width: size, height: size)
        }
    }
}

/// Rows with a line over each.
struct BlasRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let row: (Item) -> Row
    init(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) { (self.items, self.row) = (items, row) }
    var body: some View { VStack(spacing: 0) { ForEach(items) { item in BlasRule(); row(item) } } }
}

/// A page in a list: a click opens it, its arrow shows what is known of it.
struct BlasPageRow: View {
    let page: PageRecord
    /// Before it: the time it was read at, or its number among an answer's sources.
    var lead: String?
    var detail: String?
    /// What it is about, or why it is listed.
    var note = ""
    var snippet: AttributedString?
    /// In the side panel, and under a note.
    var dense = false
    /// How deep in its trail.
    var inset: CGFloat = 0
    var show: (() -> Void)?
    @State private var hovered = false
    @State private var asksToForget = false
    private var service: BlasService { .shared }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let lead { Text(lead).font(.system(size: BlasLook.Size.facts)).monospacedDigit().foregroundStyle(.blas(.muted)).frame(minWidth: lead.count > 3 ? 62 : 14, alignment: .leading).padding(.top, 1) }
            BlasIcon(page: page).padding(.leading, inset)
            VStack(alignment: .leading, spacing: 3) {
                Text(page.displayTitle).font(.system(size: dense ? BlasLook.Size.note : BlasLook.Size.lead, weight: .semibold)).lineLimit(dense ? 1 : 2).truncationMode(.tail)
                    .underline(hovered, color: .blas(.controlLine))
                if let snippet, !snippet.characters.isEmpty { Text(snippet).font(.system(size: BlasLook.Size.note)).foregroundStyle(.blas(.muted)).lineLimit(2) }
                else if !note.isEmpty { Text(note).font(.system(size: BlasLook.Size.note)).foregroundStyle(.blas(.muted)).lineLimit(2) }
                BlasFacts(detail ?? BlasText.meta(page)).lineLimit(1).padding(.top, 1)
            }
            Spacer(minLength: 0)
            if page.starred { Image(systemName: "star.fill").font(.system(size: BlasLook.Size.label)).foregroundStyle(.blas(.muted)).padding(.top, 3).accessibilityLabel("Starred") }
            if let show {
                Button(action: show) { Image(systemName: "arrow.up.right").font(.system(size: BlasLook.Size.note)).foregroundStyle(.blas(.muted)).frame(width: 20, height: 18).contentShape(Rectangle()) }
                    .buttonStyle(.plain).opacity(hovered ? 1 : 0).help("Page details").accessibilityLabel("Details of \(page.displayTitle)")
            }
        }
        .padding(.vertical, dense ? 7 : 11)
        .background { if hovered { Color.blas(.hover).padding(.horizontal, -8) } }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { service.open(page: page.address) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { service.open(page: page.address) }
        .contextMenu {
            Button("Open Page") { service.open(page: page.address) }
            if let show { Button("Show Details", action: show) }
            Button("Copy Link") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(page.address, forType: .string) }
            let id = page.id, starred = page.starred
            Button(starred ? "Remove Star" : "Star") { service.perform { try await $0.star(!starred, page: id) } }
            Divider()
            Button("Forget This Page…") { asksToForget = true }
            Button("Never Remember \(page.host)…") { BlasForget.site(page.host) }
        }
        .confirmationDialog("Forget “\(page.displayTitle)”?", isPresented: $asksToForget) {
            Button("Forget Page", role: .destructive) { let id = page.id; service.perform { try await $0.forget(pages: [id]) } }
        } message: { Text("Its visits, text and notes are deleted. This can't be undone.") }
    }
}

@MainActor
enum BlasForget {
    /// Asks, then keeps a site out from now on and forgets what is known of it.
    static func site(_ host: String) {
        Task {
            let count = (try? await BlasService.shared.reader?.search("site:\(host)", limit: 100_000).count) ?? 0
            let alert = NSAlert()
            alert.messageText = "Never remember \(host)?"
            alert.informativeText = "\(count) page\(count == 1 ? "" : "s") from it will be deleted from your memory, and new visits won't be kept. The deletion can't be undone."
            alert.addButton(withTitle: "Forget and Block").hasDestructiveAction = true
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn { BlasService.shared.remember(.never, host: host) }
        }
    }

    static func since(_ date: Date, named name: String) {
        let alert = NSAlert()
        alert.messageText = "Forget \(name)?"
        alert.informativeText = "Visits and searches since \(date.formatted(date: .abbreviated, time: .shortened)), and pages first seen since then, will be deleted. This can't be undone."
        alert.addButton(withTitle: "Forget").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { BlasService.shared.perform { try await $0.forget(since: date) } }
    }
}

struct BlasChip: View {
    let entity: Entity
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                BlasGlyph(shape: BlasShape(entity.kind), size: BlasLook.Size.smallGlyph)
                Text(entity.name).lineLimit(1)
                if entity.pages > 1 { Text("\(entity.pages)").font(.system(size: BlasLook.Size.facts)).monospacedDigit().foregroundStyle(.blas(.muted)) }
            }
        }.buttonStyle(BlasChipStyle()).help(BlasText.one(.entity(entity.kind)))
    }
}

/// Lays its children in rows, as words in a paragraph.
struct BlasFlow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(subviews, width: proposal.width ?? 600).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, place(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
    private func place(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], heights: [CGFloat] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, first = 0
        // A row is as high as its highest, and the others stand in its middle.
        func end() { for i in first..<points.count { points[i].y += (row - heights[i]) / 2 }; first = points.count }
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { end(); x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            heights.append(size.height)
            x += size.width + spacing
            row = max(row, size.height)
        }
        end()
        return (points, CGSize(width: width, height: y + row))
    }
}

struct BlasSection<Content: View>: View {
    let title: String
    var note = ""
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                BlasLabel(title, tone: .ink)
                if !note.isEmpty { BlasFacts(note) }
            }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            content
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Nothing here yet: what will be, and what to do for it.
struct BlasEmpty: View {
    let title: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(BlasType.slip(BlasLook.Size.field))
            Text(detail).foregroundStyle(.blas(.muted)).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: BlasLook.Size.body)).padding(.vertical, 16).frame(maxWidth: 460, alignment: .leading)
    }
}

/// A whole page with nothing in it: its plate stays, with an unfilled slip in it.
struct BlasEmptyPlate: View {
    var figure = "Fig. 01"
    let label: String
    let title: String
    let detail: String
    var action: (name: String, run: () -> Void)?
    @State private var width: CGFloat = 900

    var body: some View {
        BlasPlate {
            BlasLabel(figure, tone: .ink)
            BlasLabel("/")
            BlasLabel(label)
        } content: {
            HStack(spacing: 28) {
                if width >= 560 { BlasDrawing(art: BlasPicture.slip, tone: .controlLine).frame(maxWidth: 420) }
                VStack(alignment: .leading, spacing: 11) {
                    Text(title).font(BlasType.slip(BlasLook.Size.empty)).fixedSize(horizontal: false, vertical: true)
                    Text(detail).font(.system(size: BlasLook.Size.intro)).foregroundStyle(.blas(.muted)).fixedSize(horizontal: false, vertical: true)
                    if let action { Button(action.name, action: action.run).buttonStyle(BlasButton()).padding(.top, 8) }
                }.frame(maxWidth: 340, alignment: .leading)
            }
            .padding(.horizontal, 34).padding(.vertical, 26).frame(maxWidth: .infinity, minHeight: 300)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
