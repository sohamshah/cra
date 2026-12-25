import CraCore
import BlasKit
import SwiftUI

struct BlasRootView: View {
    @Bindable var navigator: BlasNavigator
    private let service = BlasService.shared
    @State private var width: CGFloat = 900
    private var isNarrow: Bool { width < BlasLook.narrow }

    var body: some View {
        HStack(spacing: 0) {
            if isNarrow { foldedRail } else { rail }
            BlasRule(vertical: true)
            page.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.blas(.ink))
        .tint(.blas(.accent))
        .background(.blas(.canvas))
        .environment(\.blasIsNarrow, isNarrow)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onAppear(perform: askIfPassed)
        .onChange(of: navigator.address) { askIfPassed() }
    }

    private var rail: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { navigator.go(BlasAddress(.today)) } label: {
                BlasDrawing(art: BlasPicture.lockup, tone: .ink).frame(width: BlasLook.railLockup)
            }
            .buttonStyle(.plain).accessibilityLabel(ForkIdentity.name)
            .padding(.leading, 5).padding(.top, 28).padding(.bottom, 26)
            BlasLabel(ForkIdentity.memory).padding(.leading, 10).padding(.bottom, 9)
            ForEach(BlasPlace.all, id: \.page) { place in
                BlasRule()
                row(place)
            }
            BlasRule()
            Spacer(minLength: 16)
            if let problem = service.problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.system(size: BlasLook.Size.caption)).foregroundStyle(.blas(.accent)).padding(.bottom, 12)
            }
            BlasRuler().padding(.horizontal, 4).padding(.bottom, 9)
            state.padding(.horizontal, 4)
        }
        .padding(.horizontal, 16).padding(.bottom, 20)
        .frame(width: BlasLook.rail, alignment: .leading)
        .background(.blas(.surface))
    }

    /// The mark and the numbers: beside a page in a split, or in a small window.
    private var foldedRail: some View {
        VStack(spacing: 0) {
            Button { navigator.go(BlasAddress(.today)) } label: { BlasFossilShape().fill(.blas(.ink)).frame(width: 24, height: 24).frame(maxWidth: .infinity).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel(ForkIdentity.name).padding(.top, 14).padding(.bottom, 16)
            ForEach(BlasPlace.all, id: \.page) { place in
                let isHere = BlasPlace.of(navigator.address.page).page == place.page
                BlasRule()
                Button { navigator.go(BlasAddress(place.page)) } label: {
                    Text(place.number).font(BlasType.slip(BlasLook.Size.label)).foregroundStyle(isHere ? .blas(.accent) : .blas(.ink)).frame(maxWidth: .infinity).frame(height: 38).contentShape(Rectangle())
                }
                .buttonStyle(BlasRowButton(selected: isHere))
                .overlay(alignment: .leading) { if isHere { Rectangle().fill(.blas(.accent)).frame(width: 2).padding(.vertical, 8) } }
                .help(place.name).accessibilityLabel(place.name).accessibilityAddTraits(isHere ? .isSelected : [])
            }
            BlasRule()
            Spacer(minLength: 0)
            if !service.settings.recording {
                Button { service.settings.recording = true } label: { Image(systemName: "pause.circle").foregroundStyle(.blas(.accent)).frame(width: 30, height: 30).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Memory is paused. Click to resume.").accessibilityLabel("Resume Memory").padding(.bottom, 12)
            }
        }
        .frame(width: BlasLook.foldedRail).background(.blas(.surface))
    }

    /// Whether pages are being remembered, and what is done with them just now.
    @ViewBuilder private var state: some View {
        if !service.settings.recording {
            VStack(alignment: .leading, spacing: 7) {
                BlasLabel("Memory is paused", tone: .accent)
                Button("Resume") { service.settings.recording = true }.buttonStyle(BlasButton())
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                BlasLabel("Recording")
                Text(service.activity.isEmpty ? "Kept on this Mac" : service.activity).font(.system(size: BlasLook.Size.note)).foregroundStyle(.blas(.muted)).lineLimit(2)
            }
        }
    }

    private func row(_ place: BlasPlace) -> some View {
        let isHere = BlasPlace.of(navigator.address.page).page == place.page
        return Button { navigator.go(BlasAddress(place.page)) } label: {
            HStack(spacing: 8) {
                Text(place.number).font(BlasType.slip(BlasLook.Size.label)).frame(width: 18, alignment: .leading).foregroundStyle(isHere ? .blas(.accent) : .blas(.muted))
                Text(place.name).font(BlasType.slip(BlasLook.Size.place)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 38).contentShape(Rectangle())
        }
        .buttonStyle(BlasRowButton(selected: isHere))
        .overlay(alignment: .leading) { if isHere { Rectangle().fill(.blas(.accent)).frame(width: 2).padding(.vertical, 8) } }
        .accessibilityAddTraits(isHere ? .isSelected : [])
    }

    @ViewBuilder private var page: some View {
        let open: (BlasAddress) -> Void = { navigator.go($0) }
        switch navigator.address.page {
        case .today: BlasTodayView(open: open)
        case .layers: BlasLayersView(navigator: navigator)
        case .search: BlasSearchView(navigator: navigator)
        case .ask: BlasAskView(conversation: navigator.conversation, open: open)
        case .graph: BlasGraphView(entity: navigator.address.id, open: open)
        case .names: BlasNamesView(open: open)
        case .name: BlasNameView(id: navigator.address.id ?? 0, navigator: navigator)
        case .page: BlasPageView(id: navigator.address.id ?? 0, navigator: navigator)
        case .copy: BlasCopyView(id: navigator.address.id ?? 0, navigator: navigator)
        case .notes: BlasNotesView(open: open)
        case .later: BlasLaterView(open: open)
        case .settings: BlasSettingsView()
        }
    }

    private func askIfPassed() {
        let address = navigator.address
        guard address.page == .ask, !address.query.isEmpty else { return }
        if address.pass == service.pass { navigator.conversation.ask(address.query) } else { navigator.conversation.draft = address.query }
        navigator.go(BlasAddress(.ask), replacing: true)
    }
}

/// The memory's pages in their order: the number and the name each goes by, in the rail and over the page.
struct BlasPlace {
    let page: BlasAddress.Page, name: String
    var number: String { String(format: "%02d", (Self.all.firstIndex { $0.page == page } ?? 0) + 1) }

    static let all = [BlasPlace(page: .today, name: "Journal"), .init(page: .layers, name: "Layers"), .init(page: .search, name: "Search"), .init(page: .ask, name: "Ask"), .init(page: .graph, name: "Graph"),
                      .init(page: .names, name: "People & Topics"), .init(page: .notes, name: "Notes"), .init(page: .later, name: "Later"), .init(page: .settings, name: "Settings")]
    /// One page or one name is shown from its list's place.
    static func of(_ page: BlasAddress.Page) -> BlasPlace {
        let listed: BlasAddress.Page = page == .name ? .names : page == .page || page == .copy ? .today : page
        return all.first { $0.page == listed } ?? all[0]
    }
}

/// The rail's foot: the ticks of a rule.
private struct BlasRuler: View {
    var body: some View {
        Canvas { context, size in
            var ticks = Path()
            for i in 0..<Int(size.width / 4) {
                let x = CGFloat(i) * 4 + 0.5
                ticks.move(to: CGPoint(x: x, y: size.height)); ticks.addLine(to: CGPoint(x: x, y: size.height - (i % 4 == 0 ? 9 : 4)))
            }
            context.stroke(ticks, with: .color(.blas(.controlLine)), lineWidth: 1)
        }.frame(height: 10).accessibilityHidden(true)
    }
}

/// Where this is, along the top of every page.
struct BlasCrumbs: View {
    let parts: [String]
    var body: some View {
        HStack(spacing: 7) {
            BlasLabel(ForkIdentity.memory)
            ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                BlasLabel("/")
                BlasLabel(part, tone: index == parts.count - 1 ? .ink : .muted)
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1).frame(height: 44)
        .overlay(alignment: .bottom) { BlasRule() }
    }
}

extension EnvironmentValues {
    /// The page has little room, so the rail is folded.
    @Entry var blasIsNarrow = false
}

/// A page's scrolling column, with where it is over it.
struct BlasColumn<Content: View>: View {
    @Environment(\.blasIsNarrow) private var isNarrow
    let crumbs: [String]
    var spacing: CGFloat = 28
    /// A list or a form is easier to read narrow; a journal's sheet has two columns of its own.
    var width: CGFloat = 960
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BlasCrumbs(parts: crumbs)
                VStack(alignment: .leading, spacing: spacing) { content }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, isNarrow ? 20 : 32).padding(.bottom, 40)
            .frame(maxWidth: width, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}
