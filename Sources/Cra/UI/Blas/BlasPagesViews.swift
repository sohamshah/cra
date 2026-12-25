import CraCore
import BlasKit
import SwiftUI

struct BlasSearchView: View {
    @Environment(BlasFreshness.self) private var fresh
    let navigator: BlasNavigator
    @State private var query = ""
    @State private var hits: [SearchHit]?
    @State private var searches: [SearchRecord] = []
    @FocusState private var typing: Bool
    private let service = BlasService.shared

    var body: some View {
        BlasColumn(crumbs: ["Search"], spacing: 0) {
            BlasHeader(number: BlasPlace.of(.search).number, kind: "Pages by word and meaning", title: "Search", intro: "Every page you visited and what it said.", count: hits.map { "\($0.count) page\($0.count == 1 ? "" : "s")" } ?? "")
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.blas(.muted))
                TextField("Search the pages you read", text: $query).textFieldStyle(.plain).font(.system(size: BlasLook.Size.field)).focused($typing)
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.blas(.muted)).accessibilityLabel("Clear") }
            }
            .padding(.horizontal, 13).padding(.vertical, 11).blasField(focused: typing)
            BlasFlow {
                ForEach(["kind:paper", "kind:code", "kind:video", "since:1w", "since:1m", "is:starred", "is:noted", "is:unread"], id: \.self) { filter in
                    let on = query.contains(filter)
                    Button { query = on ? query.replacingOccurrences(of: filter, with: "").trimmingCharacters(in: .whitespaces) : (query + " " + filter).trimmingCharacters(in: .whitespaces) } label: {
                        Text(filter)
                    }.buttonStyle(BlasChipStyle(on: on)).accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(.top, 10).padding(.bottom, 26)
            if let hits {
                if hits.isEmpty { BlasEmpty(title: "No pages match", detail: "Try fewer words, or other words for the same thing. Filters such as site:arxiv.org or before:2026-01 narrow a search.") }
                BlasRows(hits) { hit in
                    BlasPageRow(page: hit.page, snippet: hit.snippet.isEmpty ? nil : BlasText.snippet(hit.snippet), show: { navigator.go(BlasAddress(.page, id: hit.id)) })
                }
                if !hits.isEmpty { Button("Ask About “\(query)”") { navigator.go(BlasAddress(.ask, query: query, pass: service.pass)) }.buttonStyle(BlasButton()).padding(.top, 18) }
            } else if !searches.isEmpty {
                BlasSection(title: "Your web searches") {
                    BlasFlow { ForEach(searches, id: \.query) { search in
                        Button { query = search.query } label: { Text(search.query).lineLimit(1) }.buttonStyle(BlasChipStyle())
                    } }
                }
            }
        }
        .onAppear { query = navigator.address.query; typing = true }
        .onChange(of: navigator.address.query) { if navigator.address.page == .search, navigator.address.query != query { query = navigator.address.query } }
        .task(id: "\(query) \(fresh.revision)") {
            let asked = query.trimmingCharacters(in: .whitespaces)
            if asked.isEmpty { hits = nil; searches = (try? await service.reader?.recentSearches(limit: 24)) ?? []; return }
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled, let found = try? await service.reader?.search(asked, limit: 60), !Task.isCancelled else { return }
            hits = found
            navigator.go(BlasAddress(.search, query: asked), replacing: true)
        }
    }
}

struct BlasNamesView: View {
    @Environment(BlasFreshness.self) private var fresh
    var open: (BlasAddress) -> Void
    @State private var kind: EntityKind?
    @State private var filter = ""
    @State private var names: [Entity] = []
    @State private var loaded = false
    private let service = BlasService.shared
    var body: some View {
        BlasColumn(crumbs: ["People & Topics"], spacing: 0) {
            BlasHeader(number: BlasPlace.of(.names).number, kind: "Index of names", title: "People & Topics", intro: "Names found on the pages you read, by how much you read about them.",
                       count: names.isEmpty ? "" : names.count < Self.limit ? "\(names.count) name\(names.count == 1 ? "" : "s")" : "The first \(Self.limit) names")
            BlasFlow {
                chip("All", nil)
                ForEach(EntityKind.allCases, id: \.self) { chip(BlasText.name($0), $0) }
            }.padding(.bottom, 10)
            TextField("Filter by name", text: $filter).textFieldStyle(BlasField()).frame(maxWidth: 320).padding(.bottom, 22)
            if loaded, names.isEmpty {
                if filter.isEmpty, kind == nil { BlasEmptyPlate(label: "The first name", title: "No names recorded yet", detail: "People, projects, papers and topics are listed here once you have read pages that name them.") }
                else { BlasEmpty(title: "No names match", detail: "Choose another kind, or clear the filter.") }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 24)], spacing: 0) {
                ForEach(names) { name in
                    Button { open(BlasAddress(.name, id: name.id)) } label: {
                        HStack(spacing: 9) {
                            BlasGlyph(shape: BlasShape(name.kind))
                            Text(name.name).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\(name.pages)").font(.system(size: BlasLook.Size.facts)).monospacedDigit().foregroundStyle(.blas(.muted))
                        }.font(.system(size: BlasLook.Size.body)).frame(height: 38).contentShape(Rectangle()).overlay(alignment: .top) { BlasRule() }
                    }.buttonStyle(BlasRowButton()).help(BlasText.one(.entity(name.kind)))
                }
            }
        }
        .task(id: "\(kind?.rawValue ?? "") \(filter) \(fresh.revision)") {
            names = (try? await service.reader?.entities(matching: filter, kind: kind, limit: Self.limit)) ?? []
            loaded = true
        }
    }

    private static let limit = 240
    private func chip(_ name: String, _ value: EntityKind?) -> some View {
        Button { kind = value } label: {
            HStack(spacing: 5) {
                if let value { BlasGlyph(shape: BlasShape(value), size: BlasLook.Size.smallGlyph) }
                Text(name)
            }
        }.buttonStyle(BlasChipStyle(on: kind == value)).accessibilityAddTraits(kind == value ? .isSelected : [])
    }
}

struct BlasNameView: View {
    @Environment(BlasFreshness.self) private var fresh
    let id: Int64
    let navigator: BlasNavigator
    @State private var entity: Entity?
    @State private var pages: [PageRecord] = []
    @State private var beside: [Entity] = []
    @State private var facts: [Fact] = []
    @State private var months: [(month: Date, pages: Int)] = []
    @State private var width: CGFloat = 900
    private let service = BlasService.shared
    var body: some View {
        BlasColumn(crumbs: ["People & Topics"] + (entity.map { [$0.name] } ?? [])) {
            if let entity {
                // Beside the name, or under it where there is no room.
                let layout = width >= 620 ? AnyLayout(HStackLayout(alignment: .top, spacing: 30)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 22))
                layout {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 7) { BlasGlyph(shape: BlasShape(entity.kind)); BlasLabel(BlasText.one(.entity(entity.kind))) }
                        Text(entity.name).font(BlasType.slip(BlasLook.Size.name(entity.name))).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                        if !entity.about.isEmpty { Text(entity.about).font(.system(size: BlasLook.Size.intro)).foregroundStyle(.blas(.muted)).fixedSize(horizontal: false, vertical: true) }
                        BlasFlow(spacing: 8) {
                            Button("Show in Graph") { navigator.go(BlasAddress(.graph, id: id)) }
                            Button("Ask") { navigator.go(BlasAddress(.ask, query: "What have I read about \(entity.name)?", pass: service.pass)) }
                            Button("Hide This Name") { let id = id; service.perform { try await $0.hide(entity: id) }; navigator.go(BlasAddress(.names)) }.help("Leaves it out of the graph and the lists")
                        }.buttonStyle(BlasButton()).padding(.top, 8)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    BlasGrowth(months: months) { month in
                        let next = Calendar.current.date(byAdding: .month, value: 1, to: month) ?? month
                        navigator.go(BlasAddress(.search, query: "about:\"\(entity.name)\" since:\(BlasReader.dayName(month)) before:\(BlasReader.dayName(next))"))
                    }
                }.padding(.top, 26)
                if !facts.isEmpty {
                    BlasSection(title: "What the pages say") {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(facts, id: \.self) { fact in
                                BlasRule()
                                Button { navigator.go(BlasAddress(.page, id: fact.page)) } label: {
                                    (Text(fact.subject).fontWeight(.semibold) + Text(" \(fact.relation) ").foregroundColor(.blas(.muted)) + Text(fact.object).fontWeight(.semibold)).font(.system(size: BlasLook.Size.body))
                                        .multilineTextAlignment(.leading).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(BlasRowButton())
                            }
                        }
                    }
                }
                if !beside.isEmpty { BlasSection(title: "On the same pages") { BlasFlow { ForEach(beside) { other in BlasChip(entity: other) { navigator.go(BlasAddress(.name, id: other.id)) } } } } }
                BlasSection(title: "Pages", note: "\(entity.pages)") { BlasRows(pages) { page in BlasPageRow(page: page, note: page.summary, show: { navigator.go(BlasAddress(.page, id: page.id)) }) } }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: "\(id) \(fresh.revision)") {
            guard let reader = service.reader else { return }
            entity = (try? await reader.entity(id)) ?? nil
            navigator.heading = entity?.name ?? ""
            pages = (try? await reader.pages(entity: id)) ?? []
            beside = (try? await reader.companions(entity: id)) ?? []
            facts = (try? await reader.facts(entity: id)) ?? []
            months = (try? await reader.growth(entity: id)) ?? []
        }
    }
}

struct BlasPageView: View {
    @Environment(BlasFreshness.self) private var fresh
    let id: Int64
    let navigator: BlasNavigator
    @State private var page: PageRecord?
    @State private var names: [Entity] = []
    @State private var related: [BlasReader.Related] = []
    @State private var before: [PageRecord] = []
    @State private var after: [PageRecord] = []
    @State private var notes: [NoteRecord] = []
    @State private var visits: [VisitRecord] = []
    @State private var versions: [BlasReader.Version] = []
    @State private var text = ""
    @State private var shown: Int64?
    @State private var note = ""
    private let service = BlasService.shared

    var body: some View {
        BlasColumn(crumbs: ["Page"] + (page.map { [$0.host] } ?? [])) {
            if let page {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 7) { BlasGlyph(shape: BlasShape(.page(page.kind))); BlasLabel(BlasText.one(.page(page.kind))) }
                    Text(page.displayTitle).font(BlasType.slip(BlasLook.Size.name(page.displayTitle))).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                    HStack(spacing: 7) { BlasIcon(page: page, size: 14); Text(page.address).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }.font(.system(size: BlasLook.Size.note)).foregroundStyle(.blas(.muted))
                    BlasFacts(facts(page))
                    BlasFlow(spacing: 8) {
                        Button("Open Page") { service.open(page: page.address) }.buttonStyle(BlasButton(isMain: true)).keyboardShortcut(.defaultAction)
                        if page.words > 0 { Button("Read Kept Copy") { navigator.go(BlasAddress(.copy, id: id)) }.buttonStyle(BlasButton()) }
                        Button(page.starred ? "Remove Star" : "Star") { let id = id, on = !page.starred; service.perform { try await $0.star(on, page: id) } }.buttonStyle(BlasButton())
                    }.padding(.top, 8)
                }.padding(.top, 26)
                if !page.summary.isEmpty || !page.about.isEmpty { Text(page.summary.isEmpty ? page.about : page.summary).font(.system(size: BlasLook.Size.intro)).lineSpacing(4).textSelection(.enabled) }
                if !names.isEmpty { BlasSection(title: "Names on this page") { BlasFlow { ForEach(names) { name in BlasChip(entity: name) { navigator.go(BlasAddress(.name, id: name.id)) } } } } }
                BlasSection(title: "Notes") {
                    ForEach(notes) { BlasNoteText(note: $0) }
                    HStack(alignment: .bottom, spacing: 8) {
                        TextField("Add a note", text: $note, axis: .vertical).textFieldStyle(BlasField()).onSubmit { add(page) }
                        Button("Add") { add(page) }.buttonStyle(BlasButton()).disabled(note.isEmpty)
                    }
                }
                if !related.isEmpty {
                    BlasSection(title: "Related pages") { BlasRows(related) { other in BlasPageRow(page: other.page, detail: other.page.host, note: other.reason, show: { navigator.go(BlasAddress(.page, id: other.id)) }) } }
                }
                if !before.isEmpty { BlasSection(title: "Came from") { rows(before) } }
                if !after.isEmpty { BlasSection(title: "Led to") { rows(after) } }
                if !visits.isEmpty {
                    BlasSection(title: "Visits") {
                        VStack(spacing: 0) {
                            ForEach(visits.prefix(12)) { visit in
                                BlasRule()
                                HStack(spacing: 14) {
                                    Text(visit.at.formatted(date: .abbreviated, time: .shortened)).monospacedDigit().frame(width: 178, alignment: .leading)
                                    Text(arrival(visit.arrival)).foregroundStyle(.blas(.muted))
                                    Spacer()
                                    Text(BlasText.time(visit.seconds)).monospacedDigit().foregroundStyle(.blas(.muted))
                                }.font(.system(size: BlasLook.Size.note)).frame(height: 32)
                            }
                        }
                    }
                }
                if !text.isEmpty {
                    BlasSection(title: "Page text", note: "\(page.words) words") {
                        if !versions.isEmpty {
                            Picker("Version", selection: $shown) {
                                Text("Now").tag(Int64?.none)
                                ForEach(versions) { Text("Until \($0.at.formatted(date: .abbreviated, time: .shortened))").tag(Int64?.some($0.id)) }
                            }.fixedSize()
                        }
                        Text(text.prefix(20_000)).font(.system(size: BlasLook.Size.body)).lineSpacing(4).foregroundStyle(.blas(.muted)).textSelection(.enabled)
                            .padding(18).frame(maxWidth: .infinity, alignment: .leading).background(.blas(.paper)).overlay { Rectangle().strokeBorder(.blas(.rule), lineWidth: 1) }
                    }
                }
            }
        }
        .task(id: "\(id) \(fresh.revision)") {
            guard let reader = service.reader else { return }
            page = (try? await reader.page(id)) ?? nil
            navigator.heading = page?.displayTitle ?? ""
            names = (try? await reader.entities(page: id)) ?? []
            notes = (try? await reader.notes(page: id)) ?? []
            visits = (try? await reader.visits(page: id)) ?? []
            versions = (try? await reader.versions(id)) ?? []
            (before, after) = (try? await reader.neighbours(id)) ?? ([], [])
            let shown = Set((before + after).map(\.id))
            related = ((try? await reader.related(to: id)) ?? []).filter { !shown.contains($0.id) }
        }
        .task(id: "\(id) \(shown ?? 0) \(fresh.revision)") {
            if let shown { text = (try? await service.reader?.text(version: shown)) ?? "" } else { text = (try? await service.reader?.text(id)) ?? "" }
        }
    }

    private func rows(_ pages: [PageRecord]) -> some View {
        BlasRows(pages) { other in BlasPageRow(page: other, show: { navigator.go(BlasAddress(.page, id: other.id)) }) }
    }

    private func facts(_ page: PageRecord) -> String {
        var parts = ["First seen \(page.firstSeen.formatted(date: .abbreviated, time: .omitted))"]
        if page.visits > 1 { parts.append("\(page.visits) visits") }
        if page.seconds > 0 { parts.append("\(BlasText.time(page.seconds)) in all") }
        if !page.author.isEmpty { parts.append("by \(page.author)") }
        if !page.folder.isEmpty { parts.append("in \(page.folder)") }
        return parts.joined(separator: " · ")
    }
    private func arrival(_ arrival: Arrival) -> String {
        switch arrival { case .link: "from a link"; case .opened: "opened from a link"; case .typed: "typed"; case .within: "within the site"; case .back: "went back"; case .returned: "came back to its tab"; case .imported: "imported" }
    }
    private func add(_ page: PageRecord) {
        let text = note, address = page.address
        note = ""
        service.perform { try await $0.addNote(text, kind: .note, address: address, at: Date()) }
    }
}

struct BlasNoteText: View {
    let note: NoteRecord
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            // Words of the page have a line beside them; one's own have none.
            if note.kind == .highlight { Rectangle().fill(.blas(.controlLine)).frame(width: 2) }
            Text(note.text).font(.system(size: BlasLook.Size.intro)).lineSpacing(3).textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contextMenu {
            Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(note.text, forType: .string) }
            Button("Delete Note") { let id = note.id; BlasService.shared.perform { try await $0.deleteNote(id) } }
        }
    }
}

struct BlasNotesView: View {
    @Environment(BlasFreshness.self) private var fresh
    var open: (BlasAddress) -> Void
    @State private var notes: [(note: NoteRecord, page: PageRecord?)] = []
    @State private var loaded = false
    private let service = BlasService.shared
    var body: some View {
        BlasColumn(crumbs: ["Notes"], spacing: 0) {
            BlasHeader(number: BlasPlace.of(.notes).number, kind: "Highlights and notes", title: "Notes", intro: "Text you saved from pages, and what you wrote about them.", count: notes.isEmpty ? "" : "\(notes.count) note\(notes.count == 1 ? "" : "s")")
            if loaded, notes.isEmpty { BlasEmptyPlate(label: "The first note", title: "No notes recorded yet", detail: "Select text on a page and press ⌥⌘S. The text is kept here with its page.") }
            ForEach(notes, id: \.note.id) { item in
                VStack(alignment: .leading, spacing: 8) {
                    BlasNoteText(note: item.note)
                    if let page = item.page { BlasPageRow(page: page, detail: "\(page.host) · \(item.note.at.formatted(date: .abbreviated, time: .shortened))", dense: true, show: { open(BlasAddress(.page, id: page.id)) }) }
                }.padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .top) { BlasRule() }
            }
        }.task(id: fresh.revision) { notes = (try? await service.reader?.recentNotes(limit: 200)) ?? []; loaded = true }
    }
}

struct BlasLaterView: View {
    @Environment(BlasFreshness.self) private var fresh
    var open: (BlasAddress) -> Void
    @State private var waiting: [PageRecord] = []
    @State private var again: [PageRecord] = []
    private let service = BlasService.shared
    var body: some View {
        BlasColumn(crumbs: ["Later"], spacing: 0) {
            BlasHeader(number: BlasPlace.of(.later).number, kind: "Unread and read before", title: "Later", intro: "Links you opened and did not read, and pages to read again.", count: waiting.isEmpty ? "" : "\(waiting.count) unread")
            VStack(alignment: .leading, spacing: 32) {
                BlasSection(title: "Opened, not read", note: "last 30 days") {
                    if waiting.isEmpty { BlasEmpty(title: "No unread pages", detail: "A link you open in a tab and do not read is listed here.") }
                    BlasRows(waiting) { page in BlasPageRow(page: page, show: { open(BlasAddress(.page, id: page.id)) }) }
                }
                if !again.isEmpty {
                    BlasSection(title: "Read again", note: "other pages each day") { BlasRows(again) { page in BlasPageRow(page: page, note: page.summary, show: { open(BlasAddress(.page, id: page.id)) }) } }
                }
            }
        }.task(id: fresh.revision) {
            waiting = (try? await service.reader?.neverGotTo(since: Date().addingTimeInterval(-30 * 86400))) ?? []
            again = (try? await service.reader?.revisit()) ?? []
        }
    }
}
