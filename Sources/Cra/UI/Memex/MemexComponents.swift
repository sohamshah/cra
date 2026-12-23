import CraCore
import MemexKit
import SwiftUI

struct MemexRowButton: ButtonStyle {
    var selected = false
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? MemexLook.Ink.pressed : selected ? MemexLook.Ink.selected : hovered ? MemexLook.Ink.fill : 0), in: RoundedRectangle(cornerRadius: MemexLook.Radius.row, style: .continuous))
            .onHover { hovered = $0 }
    }
}

enum MemexText {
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
            strong.font = .system(size: MemexLook.Size.note, weight: .semibold)
            strong.foregroundColor = .primary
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

    static func symbol(_ kind: EntityKind) -> String {
        switch kind {
        case .topic: "number"; case .person: "person"; case .organization: "building.2"; case .place: "mappin"; case .project: "shippingbox"
        case .paper: "text.book.closed"; case .product: "cube"
        }
    }

    static func color(_ kind: EntityKind) -> Color {
        switch kind {
        case .topic: .blue; case .person: .orange; case .organization: .purple; case .place: .green; case .project: .teal; case .paper: .pink; case .product: .indigo
        }
    }

    static func name(_ kind: EntityKind) -> String {
        switch kind {
        case .topic: "Topics"; case .person: "People"; case .organization: "Organizations"; case .place: "Places"; case .project: "Projects"; case .paper: "Papers"; case .product: "Products"
        }
    }
}

struct MemexIcon: View {
    let page: PageRecord
    var size: CGFloat = 16
    var body: some View {
        if let image = MemexService.shared.app?.favicons.image(for: page.address) {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: MemexLook.Radius.icon))
        } else {
            Image(systemName: MemexText.symbol(page.kind)).font(.system(size: size * 0.75)).foregroundStyle(.secondary).frame(width: size, height: size)
        }
    }
}

/// A page in a list: a click opens it, its arrow shows what is known of it.
struct MemexPageRow: View {
    let page: PageRecord
    var lead: String?
    var detail: String?
    var snippet: AttributedString?
    var dense = false
    var show: (() -> Void)?
    @State private var hovered = false
    @State private var asksToForget = false
    private var service: MemexService { .shared }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            if let lead { Text(lead).font(.system(size: MemexLook.Size.caption)).monospacedDigit().foregroundStyle(.tertiary).frame(minWidth: 14).padding(.top, 2) }
            MemexIcon(page: page).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(page.displayTitle).font(.system(size: dense ? MemexLook.Size.note : MemexLook.Size.body, weight: .medium)).lineLimit(1).truncationMode(.tail)
                if let snippet, !snippet.characters.isEmpty { Text(snippet).font(.system(size: MemexLook.Size.note)).foregroundStyle(.secondary).lineLimit(2) }
                Text(detail ?? MemexText.meta(page)).font(.system(size: MemexLook.Size.caption)).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if page.starred { Image(systemName: "star.fill").font(.system(size: MemexLook.Size.badge)).foregroundStyle(.yellow).padding(.top, 3) }
            if let show {
                Button(action: show) { Image(systemName: "info.circle").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).opacity(hovered ? 1 : 0).help("What Memex knows of this page").accessibilityLabel("Details of \(page.displayTitle)")
            }
        }
        .padding(.vertical, dense ? 5 : 7).padding(.horizontal, 8)
        .background(Color.primary.opacity(hovered ? MemexLook.Ink.fill : 0), in: RoundedRectangle(cornerRadius: MemexLook.Radius.row, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { service.open(page: page.address) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { service.open(page: page.address) }
        .contextMenu {
            Button("Open") { service.open(page: page.address) }
            if let show { Button("Show Details", action: show) }
            Button("Copy Link") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(page.address, forType: .string) }
            let id = page.id, starred = page.starred
            Button(starred ? "Remove Star" : "Star") { service.perform { try await $0.star(!starred, page: id) } }
            Divider()
            Button("Forget This Page…") { asksToForget = true }
            Button("Never Remember \(page.host)…") { MemexForget.site(page.host) }
        }
        .confirmationDialog("Forget “\(page.displayTitle)”?", isPresented: $asksToForget) {
            Button("Forget Page", role: .destructive) { let id = page.id; service.perform { try await $0.forget(pages: [id]) } }
        } message: { Text("Its visits, text and notes are deleted. This can't be undone.") }
    }
}

@MainActor
enum MemexForget {
    /// Asks, then keeps a site out from now on and forgets what is known of it.
    static func site(_ host: String) {
        Task {
            let count = (try? await MemexService.shared.reader?.search("site:\(host)", limit: 100_000).count) ?? 0
            let alert = NSAlert()
            alert.messageText = "Never remember \(host)?"
            alert.informativeText = "\(count) page\(count == 1 ? "" : "s") from it will be deleted from your memory, and new visits won't be kept. The deletion can't be undone."
            alert.addButton(withTitle: "Forget and Block").hasDestructiveAction = true
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn { MemexService.shared.remember(.never, host: host) }
        }
    }

    static func since(_ date: Date, named name: String) {
        let alert = NSAlert()
        alert.messageText = "Forget \(name)?"
        alert.informativeText = "Visits and searches since \(date.formatted(date: .abbreviated, time: .shortened)), and pages first seen since then, will be deleted. This can't be undone."
        alert.addButton(withTitle: "Forget").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { MemexService.shared.perform { try await $0.forget(since: date) } }
    }
}

struct MemexChip: View {
    let entity: Entity
    var action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle().fill(MemexText.color(entity.kind)).frame(width: 6, height: 6)
                Text(entity.name).lineLimit(1)
                if entity.pages > 1 { Text("\(entity.pages)").foregroundStyle(.tertiary).monospacedDigit() }
            }
            .font(.system(size: MemexLook.Size.note)).padding(.vertical, 4).padding(.horizontal, 9)
            .background(Color.primary.opacity(hovered ? MemexLook.Ink.pressed : MemexLook.Ink.fill), in: Capsule())
        }.buttonStyle(.plain).onHover { hovered = $0 }.help(MemexText.name(entity.kind))
    }
}

/// Lays its children in rows, as words in a paragraph.
struct MemexFlow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(subviews, width: proposal.width ?? 600).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, place(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
    private func place(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            row = max(row, size.height)
        }
        return (points, CGSize(width: width, height: y + row))
    }
}

struct MemexSection<Content: View>: View {
    let title: String
    var note = ""
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.system(size: MemexLook.Size.body, weight: .semibold))
                if !note.isEmpty { Text(note).font(.system(size: MemexLook.Size.note)).foregroundStyle(.tertiary) }
            }
            content
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MemexEmpty: View {
    let title: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: MemexLook.Size.lead, weight: .medium))
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: MemexLook.Size.body)).padding(.vertical, 18).frame(maxWidth: 460, alignment: .leading)
    }
}
