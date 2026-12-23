import CraCore
import MemexKit
import SwiftUI

struct MemexRootView: View {
    @Bindable var navigator: MemexNavigator
    private let service = MemexService.shared

    private static let pages: [(MemexAddress.Page, String, String)] = [
        (.today, "Today", "sun.max"), (.search, "Search", "magnifyingglass"), (.ask, "Ask", "bubble.left"), (.graph, "Graph", "point.3.connected.trianglepath.dotted"),
        (.names, "People & Topics", "number"), (.notes, "Notes", "highlighter"), (.later, "Later", "clock"),
    ]

    var body: some View {
        HStack(spacing: 0) {
            rail
            Divider()
            page.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear(perform: askIfPassed)
        .onChange(of: navigator.address) { askIfPassed() }
    }

    private var rail: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Self.pages, id: \.0) { page, name, symbol in row(page, name, symbol) }
            Spacer()
            if let problem = service.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").font(.system(size: MemexLook.Size.caption)).foregroundStyle(.orange).padding(8)
            } else if !service.settings.recording {
                Button { service.settings.recording = true } label: { Label("Paused. Resume", systemImage: "pause.circle.fill").padding(8) }
                    .buttonStyle(MemexRowButton()).font(.system(size: MemexLook.Size.note)).foregroundStyle(.orange)
            } else if !service.activity.isEmpty {
                Text(service.activity).font(.system(size: MemexLook.Size.caption)).foregroundStyle(.tertiary).lineLimit(2).padding(8)
            }
            row(.settings, "Settings", "gearshape")
        }
        .padding(10)
        .frame(width: 176)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func row(_ page: MemexAddress.Page, _ name: String, _ symbol: String) -> some View {
        Button { navigator.go(MemexAddress(page)) } label: {
            HStack(spacing: 8) { Image(systemName: symbol).frame(width: 18); Text(name); Spacer(minLength: 0) }
                .font(.system(size: MemexLook.Size.body)).padding(.vertical, 6).padding(.horizontal, 8).contentShape(Rectangle())
        }
        .buttonStyle(MemexRowButton(selected: navigator.address.page == page))
        .accessibilityAddTraits(navigator.address.page == page ? .isSelected : [])
    }

    @ViewBuilder private var page: some View {
        let open: (MemexAddress) -> Void = { navigator.go($0) }
        switch navigator.address.page {
        case .today: MemexTodayView(open: open)
        case .search: MemexSearchView(navigator: navigator)
        case .ask: MemexAskView(conversation: navigator.conversation, open: open)
        case .graph: MemexGraphView(entity: navigator.address.id, open: open)
        case .names: MemexNamesView(open: open)
        case .name: MemexNameView(id: navigator.address.id ?? 0, navigator: navigator)
        case .page: MemexPageView(id: navigator.address.id ?? 0, navigator: navigator)
        case .notes: MemexNotesView(open: open)
        case .later: MemexLaterView(open: open)
        case .settings: MemexSettingsView()
        }
    }

    private func askIfPassed() {
        let address = navigator.address
        guard address.page == .ask, !address.query.isEmpty else { return }
        if address.pass == service.pass { navigator.conversation.ask(address.query) } else { navigator.conversation.draft = address.query }
        navigator.go(MemexAddress(.ask), replacing: true)
    }
}

/// A page's scrolling column.
struct MemexColumn<Content: View>: View {
    var title: String
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if !title.isEmpty { Text(title).font(.system(size: MemexLook.Size.title, weight: .semibold)) }
                content
            }
            .padding(.horizontal, 32).padding(.vertical, 28)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

struct MemexTodayView: View {
    var open: (MemexAddress) -> Void
    @State private var date = Calendar.current.startOfDay(for: Date())
    @State private var day: DaySummary?
    @State private var journal: String?
    @State private var activity: [(day: Date, seconds: Double, pages: Int)] = []
    @State private var past: [PageRecord] = []
    @State private var rising: [Entity] = []
    @State private var writing = false
    @State private var failure: String?
    private let service = MemexService.shared
    private var isToday: Bool { Calendar.current.isDateInToday(date) }

    var body: some View {
        MemexColumn(title: "") {
            HStack(alignment: .firstTextBaseline) {
                Text(isToday ? "Today" : date.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: MemexLook.Size.title, weight: .semibold))
                if let day, day.visits > 0 { Text("\(day.pages) page\(day.pages == 1 ? "" : "s") · \(MemexText.time(day.seconds))").foregroundStyle(.secondary) }
                Spacer()
                Button { move(-1) } label: { Image(systemName: "chevron.left") }.help("Previous Day").accessibilityLabel("Previous Day")
                Button { move(1) } label: { Image(systemName: "chevron.right") }.disabled(isToday).help("Next Day").accessibilityLabel("Next Day")
                if !isToday { Button("Today") { date = Calendar.current.startOfDay(for: Date()) } }
            }
            if !activity.isEmpty { MemexActivity(days: activity, selected: date) { date = $0 } }
            if let journal { MemexMarkdown(text: journal).padding(14).background(Color.primary.opacity(MemexLook.Ink.faint), in: RoundedRectangle(cornerRadius: MemexLook.Radius.block, style: .continuous))
                .environment(\.openURL, OpenURLAction { url in if let address = MemexAddress(url.absoluteString) { open(address) }; return .handled })
            }
            if let day, day.visits > 0 {
                if !day.topics.isEmpty { MemexFlow { ForEach(day.topics) { topic in MemexChip(entity: topic) { open(MemexAddress(.name, id: topic.id)) } } } }
                if day.trails.isEmpty { MemexEmpty(title: "Nothing long enough to call a trail yet", detail: "Pages show here once you have spent a moment on them.") }
                else { VStack(alignment: .leading, spacing: 20) { ForEach(day.trails) { MemexTrailView(trail: $0, open: open) } } }
                if day.pages >= 5 {
                    HStack(spacing: 10) {
                        Button(journal == nil ? "Write a Journal Entry" : "Write It Again") { write(day) }.disabled(writing)
                        if writing { ProgressView().controlSize(.small) }
                        Text(failure ?? "Written by \(service.providerKind.short)").font(.system(size: MemexLook.Size.caption)).foregroundStyle(.tertiary)
                    }
                }
            } else if day != nil {
                MemexEmpty(title: isToday ? "Nothing read yet today" : "Nothing was read on this day",
                           detail: isToday ? "Browse as usual. The pages you visit gather here as trails: what you were after, and where it led." : "Pick another day above.")
            }
            if isToday, !rising.isEmpty {
                MemexSection(title: "On your mind lately") { MemexFlow { ForEach(rising) { topic in MemexChip(entity: topic) { open(MemexAddress(.name, id: topic.id)) } } } }
            }
            if isToday, !past.isEmpty {
                MemexSection(title: "On this day in other years") {
                    VStack(spacing: 0) { ForEach(past) { page in MemexPageRow(page: page, detail: "\(page.host) · \(page.firstSeen.formatted(.dateTime.year()))", show: { open(MemexAddress(.page, id: page.id)) }) } }.padding(.horizontal, -8)
                }
            }
        }
        .task(id: "\(service.revision) \(date.timeIntervalSince1970)") { await load() }
    }

    private func move(_ days: Int) { if let next = Calendar.current.date(byAdding: .day, value: days, to: date) { date = min(next, Calendar.current.startOfDay(for: Date())) } }

    private func load() async {
        guard let reader = service.reader else { return }
        let date = date
        let loaded = try? await reader.day(date), text = try? await reader.journal(day: date)
        guard date == self.date else { return }
        day = loaded
        journal = text ?? nil
        activity = (try? await reader.activity(days: 90)) ?? []
        if activity.allSatisfy({ $0.pages == 0 }) { activity = [] }
        if past.isEmpty { past = (try? await reader.onThisDay()) ?? [] }
        rising = (try? await reader.rising()) ?? []
    }

    private func write(_ day: DaySummary) {
        writing = true
        failure = nil
        Task {
            defer { writing = false }
            do { try await service.writeJournal(day, with: service.provider(), named: service.providerKind.short); await load() } catch { failure = error.localizedDescription }
        }
    }
}

/// Minutes read on each day, a bar a day; a click goes to it.
private struct MemexActivity: View {
    let days: [(day: Date, seconds: Double, pages: Int)]
    let selected: Date
    var pick: (Date) -> Void
    var body: some View {
        let most = max(days.map(\.seconds).max() ?? 1, 600)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(days, id: \.day) { day in
                RoundedRectangle(cornerRadius: MemexLook.Radius.bar)
                    .fill(day.day == selected ? Color.accentColor : Color.primary.opacity(day.pages == 0 ? MemexLook.Ink.emptyBar : MemexLook.Ink.bar))
                    .frame(height: max(3, 38 * day.seconds / most))
                    .frame(maxWidth: .infinity, maxHeight: 38, alignment: .bottom)
                    .contentShape(Rectangle())
                    .onTapGesture { pick(day.day) }
                    .help("\(day.day.formatted(date: .abbreviated, time: .omitted)): \(day.pages) page\(day.pages == 1 ? "" : "s"), \(MemexText.time(day.seconds))")
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Reading time over the last \(days.count) days")
    }
}

struct MemexTrailView: View {
    let trail: Trail
    var open: (MemexAddress) -> Void
    @State private var all = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(trail.title).font(.system(size: MemexLook.Size.lead, weight: .semibold)).lineLimit(1)
                Text("\(trail.start.formatted(date: .omitted, time: .shortened)) · \(MemexText.time(trail.seconds))").font(.system(size: MemexLook.Size.caption)).foregroundStyle(.tertiary).fixedSize()
                Spacer(minLength: 0)
            }
            if trail.searches.count > 1 || trail.searches.first != trail.title, !trail.searches.isEmpty {
                Label(trail.searches.prefix(5).joined(separator: "  ·  "), systemImage: "magnifyingglass").font(.system(size: MemexLook.Size.caption)).foregroundStyle(.secondary).lineLimit(2)
            }
            VStack(spacing: 0) {
                let steps = trail.steps.filter { !$0.page.kind.isPassing || trail.steps.count == 1 }
                ForEach(all ? steps : Array(steps.prefix(7))) { step in
                    MemexPageRow(page: step.page, detail: "\(step.page.host) · \(MemexText.time(step.seconds))", dense: true, show: { open(MemexAddress(.page, id: step.page.id)) })
                        .padding(.leading, CGFloat(min(step.depth, 4)) * 14)
                }
                if steps.count > 7 {
                    Button(all ? "Show Fewer" : "Show \(steps.count - 7) More") { all.toggle() }.buttonStyle(.plain).font(.system(size: MemexLook.Size.note)).foregroundStyle(.secondary)
                        .padding(.leading, 33).padding(.top, 4).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(.horizontal, -8)
        }
    }
}
