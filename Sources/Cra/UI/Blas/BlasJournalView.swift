import CraCore
import BlasKit
import SwiftUI

/// A day at a time: what was read, in the order it was read, under a short account of it.
struct BlasTodayView: View {
    @Environment(BlasFreshness.self) private var fresh
    var open: (BlasAddress) -> Void
    @State private var date = Calendar.current.startOfDay(for: Date())
    @State private var day: DaySummary?
    @State private var journal: String?
    @State private var activity: [(day: Date, seconds: Double, pages: Int)] = []
    @State private var past: [PageRecord] = []
    @State private var rising: [Entity] = []
    @State private var writing = false
    @State private var failure: String?
    @State private var width: CGFloat = 900
    private let service = BlasService.shared
    private var today: Date { Calendar.current.startOfDay(for: Date()) }
    private var isToday: Bool { date == today }

    var body: some View {
        BlasColumn(crumbs: ["Journal"], spacing: 0, width: 1180) {
            BlasHeader(number: "01", kind: "Daily record", title: "Daily journal", intro: "The pages of each day, in the order you read them.",
                       edition: date.formatted(.dateTime.month(.wide).year()), count: recorded)
            if !activity.isEmpty { BlasActivity(days: activity, selected: date) { date = $0 }.padding(.bottom, 20) }
            HStack(alignment: .top, spacing: 17) {
                if width >= 620 { BlasDays(pages: Dictionary(activity.map { ($0.day, $0.pages) }, uniquingKeysWith: { a, _ in a }), selected: $date, today: today).frame(width: 164) }
                VStack(alignment: .leading, spacing: 12) {
                    if width < 620 { steps }
                    sheet
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            VStack(alignment: .leading, spacing: 28) {
                if isToday, !rising.isEmpty {
                    BlasSection(title: "Read about more this week") { BlasFlow { ForEach(rising) { topic in BlasChip(entity: topic) { open(BlasAddress(.name, id: topic.id)) } } } }
                }
                if isToday, !past.isEmpty {
                    BlasSection(title: "On this day in other years") {
                        BlasRows(past) { page in BlasPageRow(page: page, detail: "\(page.host) · \(page.firstSeen.formatted(.dateTime.year()))", show: { open(BlasAddress(.page, id: page.id)) }) }
                    }
                }
            }.padding(.top, 32)
        }
        .task(id: "\(fresh.revision) \(date.timeIntervalSince1970)") { await load() }
    }

    private var recorded: String {
        let days = activity.count { $0.pages > 0 }
        return days == 0 ? "" : "\(days) of the last \(activity.count) days recorded"
    }

    /// Where there is no room for the list of days.
    private var steps: some View {
        HStack(spacing: 8) {
            Button("Day Before") { move(-1) }.buttonStyle(BlasButton())
            Button("Day After") { move(1) }.buttonStyle(BlasButton()).disabled(isToday)
        }
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            BlasRule()
            if let day, day.visits > 0 {
                VStack(alignment: .leading, spacing: 22) {
                    if day.trails.isEmpty { BlasEmpty(title: "No pages to list yet", detail: "A page is listed once you have spent a moment on it.") }
                    ForEach(Array(day.trails.enumerated()), id: \.element.id) { index, trail in
                        BlasTrailView(number: day.trails.count > 1 ? index + 1 : nil, trail: trail, open: open)
                    }
                    if !day.topics.isEmpty {
                        VStack(alignment: .leading, spacing: 9) {
                            BlasLabel("Names on these pages")
                            BlasFlow { ForEach(day.topics) { topic in BlasChip(entity: topic) { open(BlasAddress(.name, id: topic.id)) } } }
                        }
                    }
                }
                .padding(.horizontal, 26).padding(.vertical, 22)
                if day.pages >= 5 {
                    BlasRule().padding(.horizontal, 26)
                    HStack(spacing: 12) {
                        Button(journal == nil ? "Write a Journal Entry" : "Write It Again") { write(day) }.buttonStyle(BlasButton()).disabled(writing)
                        if writing { ProgressView().controlSize(.small) }
                        Text(failure ?? "Written by \(service.providerKind.short)").font(.system(size: BlasLook.Size.note)).foregroundStyle(.blas(.muted))
                    }.padding(.horizontal, 26).padding(.vertical, 14)
                }
            } else if day != nil {
                BlasEmpty(title: isToday ? "No pages recorded yet" : "No pages were recorded on this day",
                          detail: isToday ? "Pages you visit today are listed here, with the pages that led to them." : "Choose another day.").padding(.horizontal, 26).padding(.vertical, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.blas(.paper))
        .overlay { Rectangle().strokeBorder(.blas(.rule), lineWidth: 1) }
    }

    private var head: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 9) {
                BlasLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                Text(dayTitle).blasDisplay(BlasLook.Size.day).lineLimit(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                if let journal {
                    BlasMarkdown(text: journal).foregroundStyle(.blas(.muted))
                        .environment(\.openURL, OpenURLAction { url in if let address = BlasAddress(url.absoluteString) { open(address) }; return .handled })
                } else if let day, day.visits > 0 {
                    Text(account(day)).font(.system(size: BlasLook.Size.body)).foregroundStyle(.blas(.muted))
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if width >= 760 { BlasDrawing(art: BlasPicture.journal, tone: .controlLine).frame(width: 214) }
        }
        .padding(.horizontal, 26).padding(.vertical, 24)
        .background(.blas(.surface))
    }

    /// What most of the day went to.
    private var dayTitle: String {
        guard let day, day.visits > 0 else { return isToday ? "Today" : date.formatted(.dateTime.weekday(.wide)) }
        return day.trails.max { $0.seconds < $1.seconds }?.heading ?? (isToday ? "Today" : date.formatted(.dateTime.weekday(.wide)))
    }
    private func account(_ day: DaySummary) -> String {
        "\(day.pages) page\(day.pages == 1 ? "" : "s")" + (day.trails.count > 1 ? " in \(day.trails.count) trails" : "") + ", \(BlasText.time(day.seconds)) of reading"
    }

    private func move(_ days: Int) { if let next = Calendar.current.date(byAdding: .day, value: days, to: date) { date = min(next, today) } }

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

/// Seven days to choose from, the newest first, and the weeks before and after them.
private struct BlasDays: View {
    let pages: [Date: Int]
    @Binding var selected: Date
    let today: Date
    /// The newest day listed, when it isn't today.
    @State private var last: Date?
    @State private var hovered: Date?

    var body: some View {
        let newest = last ?? today
        VStack(alignment: .leading, spacing: 0) {
            BlasLabel("Choose a day").padding(.leading, 8).padding(.bottom, 10)
            BlasRule()
            ForEach(0..<7, id: \.self) { back in
                let day = Calendar.current.date(byAdding: .day, value: -back, to: newest) ?? newest
                row(day)
                BlasRule()
            }
            HStack(spacing: 8) {
                Button("Earlier") { shift(-7) }.help("The week before")
                Button("Later") { shift(7) }.disabled(newest >= today).help("The week after")
            }.buttonStyle(BlasButton()).padding(.top, 12)
        }
        // A bar of the last months may choose a day that isn't listed.
        .onChange(of: selected) {
            let gap = Calendar.current.dateComponents([.day], from: selected, to: newest).day ?? 0
            if !(0..<7).contains(gap) { last = Calendar.current.date(byAdding: .day, value: 3, to: selected).map { min($0, today) } }
        }
    }

    private func shift(_ days: Int) { last = Calendar.current.date(byAdding: .day, value: days, to: last ?? today).map { min($0, today) } }

    private func row(_ day: Date) -> some View {
        let isPicked = day == selected, count = pages[day] ?? 0
        return Button { selected = day } label: {
            HStack(spacing: 10) {
                Text(day.formatted(.dateTime.day(.twoDigits))).font(BlasType.display(BlasLook.Size.numeral)).foregroundStyle(isPicked ? .blas(.accent) : .blas(count == 0 ? .muted : .ink)).frame(width: 34, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(day == today ? "Today" : day.formatted(.dateTime.weekday(.wide))).font(.system(size: BlasLook.Size.body, weight: isPicked ? .semibold : .regular))
                    Text(count == 0 ? "No pages" : "\(count) page\(count == 1 ? "" : "s")").font(BlasType.mono(BlasLook.Size.label, .medium)).foregroundStyle(.blas(.muted))
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 10).padding(.trailing, 6).frame(height: 50).contentShape(Rectangle())
            .background(isPicked ? Color.blas(.surface) : hovered == day ? .blas(.hover) : .clear)
            .overlay(alignment: .leading) { if isPicked { Rectangle().fill(.blas(.accent)).frame(width: 2) } }
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? day : hovered == day ? nil : hovered }
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// Minutes read on each day as the lines of a rule, one a day; a click goes to it.
private struct BlasActivity: View {
    let days: [(day: Date, seconds: Double, pages: Int)]
    let selected: Date
    var pick: (Date) -> Void
    var body: some View {
        let most = max(days.map(\.seconds).max() ?? 1, 600)
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(days, id: \.day) { day in
                    let isPicked = day.day == selected
                    Rectangle()
                        .fill(isPicked ? .blas(.accent) : day.pages == 0 ? .blas(.rule) : .blas(.graphLine))
                        .frame(width: isPicked ? 3 : 2, height: max(3, 34 * day.seconds / most))
                        .frame(maxWidth: .infinity, maxHeight: 36, alignment: .bottom)
                        .contentShape(Rectangle())
                        .onTapGesture { pick(day.day) }
                        .help("\(day.day.formatted(date: .abbreviated, time: .omitted)): \(day.pages) page\(day.pages == 1 ? "" : "s"), \(BlasText.time(day.seconds))")
                }
            }.frame(height: 36)
            BlasRule()
        }
        .accessibilityElement()
        .accessibilityLabel("Reading time over the last \(days.count) days")
    }
}

private extension Trail {
    /// Its title as a heading: a search is typed without a capital.
    var heading: String { searches.contains(title) ? title.prefix(1).uppercased() + title.dropFirst() : title }
}

/// Pages that followed from one another, in reading order.
struct BlasTrailView: View {
    /// Its place in the day, where the day has more than one.
    var number: Int?
    let trail: Trail
    var open: (BlasAddress) -> Void
    @State private var all = false
    private static let shown = 7

    var body: some View {
        let steps = trail.steps.filter { !$0.page.kind.isPassing || trail.steps.count == 1 }
        VStack(alignment: .leading, spacing: 0) {
            BlasLabel((number.map { "Trail \($0) · " } ?? "") + "\(steps.count) page\(steps.count == 1 ? "" : "s") · \(BlasText.time(trail.seconds))")
            if number != nil { Text(trail.heading).font(.system(size: BlasLook.Size.lead, weight: .semibold)).lineLimit(2).padding(.top, 5) }
            if trail.searches.count > 1 || trail.searches.first != trail.title, !trail.searches.isEmpty {
                Text("Searched for " + trail.searches.prefix(5).map { "“\($0)”" }.joined(separator: ", ")).font(.system(size: BlasLook.Size.note)).foregroundStyle(.blas(.muted)).lineLimit(2).padding(.top, 4)
            }
            BlasRows(all ? steps : Array(steps.prefix(Self.shown))) { step in
                BlasPageRow(page: step.page, lead: step.at.formatted(date: .omitted, time: .shortened), detail: "\(step.page.host) · \(BlasText.time(step.seconds))",
                            note: step.page.summary, inset: CGFloat(min(step.depth, 4)) * 12, show: { open(BlasAddress(.page, id: step.page.id)) })
            }.padding(.top, 9)
            if steps.count > Self.shown {
                Button(all ? "Show Fewer" : "Show \(steps.count - Self.shown) More") { all.toggle() }.buttonStyle(BlasButton()).padding(.top, 10)
            }
        }
    }
}
