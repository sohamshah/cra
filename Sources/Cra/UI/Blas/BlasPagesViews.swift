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
        BlasColumn(title: "") {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search what you have read", text: $query).textFieldStyle(.plain).font(.system(size: BlasLook.Size.field)).focused($typing)
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.tertiary).accessibilityLabel("Clear") }
            }
            .padding(12).background(Color.primary.opacity(BlasLook.Ink.fill), in: RoundedRectangle(cornerRadius: BlasLook.Radius.field, style: .continuous))
            BlasFlow {
                ForEach(["kind:paper", "kind:code", "kind:video", "since:1w", "since:1m", "is:starred", "is:noted", "is:unread"], id: \.self) { filter in
                    let on = query.contains(filter)
                    Button { query = on ? query.replacingOccurrences(of: filter, with: "").trimmingCharacters(in: .whitespaces) : (query + " " + filter).trimmingCharacters(in: .whitespaces) } label: {
                        Text(filter).font(.system(size: BlasLook.Size.caption, design: .monospaced)).padding(.vertical, 3).padding(.horizontal, 7)
                            .background(on ? Color.accentColor.opacity(BlasLook.Ink.chosen) : Color.primary.opacity(BlasLook.Ink.fill), in: Capsule()).foregroundStyle(on ? Color.accentColor : .secondary)
                    }.buttonStyle(.plain)
                }
            }.padding(.top, -14)
            if let hits {
                if hits.isEmpty { BlasEmpty(title: "Nothing you visited matches", detail: "Try fewer words, or describe it another way. Filters such as site:arxiv.org or before:2026-01 narrow a search.") }
                VStack(spacing: 0) {
                    ForEach(hits) { hit in
                        BlasPageRow(page: hit.page, snippet: hit.snippet.isEmpty ? nil : BlasText.snippet(hit.snippet), show: { navigator.go(BlasAddress(.page, id: hit.id)) })
                    }
                }.padding(.horizontal, -8)
                if !hits.isEmpty { Button("Ask About “\(query)”") { navigator.go(BlasAddress(.ask, query: query, pass: service.pass)) } }
            } else if !searches.isEmpty {
                BlasSection(title: "You searched the web for") {
                    BlasFlow { ForEach(searches, id: \.query) { search in
                        Button { query = search.query } label: { Text(search.query).font(.system(size: BlasLook.Size.note)).lineLimit(1).padding(.vertical, 4).padding(.horizontal, 9).background(Color.primary.opacity(BlasLook.Ink.fill), in: Capsule()) }.buttonStyle(.plain)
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
    private let service = BlasService.shared
    var body: some View {
        BlasColumn(title: "People & Topics") {
            HStack {
                Picker("Kind", selection: $kind) {
                    Text("All").tag(EntityKind?.none)
                    ForEach(EntityKind.allCases, id: \.self) { Text(BlasText.name($0)).tag(EntityKind?.some($0)) }
                }.labelsHidden().fixedSize()
                TextField("Filter", text: $filter).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
            }
            if names.isEmpty { BlasEmpty(title: "No names yet", detail: "People, projects, papers and topics gather here from the pages you read.") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 6)], spacing: 2) {
                ForEach(names) { name in
                    Button { open(BlasAddress(.name, id: name.id)) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: BlasText.symbol(name.kind)).foregroundStyle(BlasText.color(name.kind)).frame(width: 18)
                            Text(name.name).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\(name.pages)").foregroundStyle(.tertiary).monospacedDigit()
                        }.font(.system(size: BlasLook.Size.body)).padding(.vertical, 6).padding(.horizontal, 8).contentShape(Rectangle())
                    }.buttonStyle(BlasRowButton())
                }
            }.padding(.horizontal, -8)
        }
        .task(id: "\(kind?.rawValue ?? "") \(filter) \(fresh.revision)") { names = (try? await service.reader?.entities(matching: filter, kind: kind, limit: 240)) ?? [] }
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
    private let service = BlasService.shared
    var body: some View {
        BlasColumn(title: "") {
            if let entity {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: BlasText.symbol(entity.kind)).foregroundStyle(BlasText.color(entity.kind))
                    Text(entity.name).font(.system(size: BlasLook.Size.title, weight: .semibold)).textSelection(.enabled)
                    Text("\(entity.pages) page\(entity.pages == 1 ? "" : "s")").foregroundStyle(.secondary)
                    Spacer()
                    Button("Show in Graph") { navigator.go(BlasAddress(.graph, id: id)) }
                    Button("Ask") { navigator.go(BlasAddress(.ask, query: "What have I read about \(entity.name)?", pass: service.pass)) }
                    Menu { Button("Hide This Name") { let id = id; service.perform { try await $0.hide(entity: id) }; navigator.go(BlasAddress(.names)) } } label: { Image(systemName: "ellipsis") }.menuIndicator(.hidden).fixedSize()
                }
                if !facts.isEmpty {
                    BlasSection(title: "What the pages say") {
                        ForEach(facts, id: \.self) { fact in
                            Button { navigator.go(BlasAddress(.page, id: fact.page)) } label: { (Text(fact.subject).fontWeight(.medium) + Text(" \(fact.relation) ").foregroundColor(.secondary) + Text(fact.object).fontWeight(.medium)).font(.system(size: BlasLook.Size.body)) }.buttonStyle(.plain)
                        }
                    }
                }
                if !beside.isEmpty { BlasSection(title: "Often read about with") { BlasFlow { ForEach(beside) { other in BlasChip(entity: other) { navigator.go(BlasAddress(.name, id: other.id)) } } } } }
                BlasSection(title: "Pages") { VStack(spacing: 0) { ForEach(pages) { page in BlasPageRow(page: page, show: { navigator.go(BlasAddress(.page, id: page.id)) }) } }.padding(.horizontal, -8) }
            }
        }
        .task(id: "\(id) \(fresh.revision)") {
            guard let reader = service.reader else { return }
            entity = (try? await reader.entity(id)) ?? nil
            navigator.heading = entity?.name ?? ""
            pages = (try? await reader.pages(entity: id)) ?? []
            beside = (try? await reader.companions(entity: id)) ?? []
            facts = (try? await reader.facts(entity: id)) ?? []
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
        BlasColumn(title: "") {
            if let page {
                VStack(alignment: .leading, spacing: 8) {
                    Text(page.displayTitle).font(.system(size: BlasLook.Size.title, weight: .semibold)).textSelection(.enabled)
                    HStack(spacing: 6) { BlasIcon(page: page, size: 14); Text(page.address).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }.font(.system(size: BlasLook.Size.note)).foregroundStyle(.secondary)
                    Text(facts(page)).font(.system(size: BlasLook.Size.note)).foregroundStyle(.tertiary)
                    HStack {
                        Button("Open") { service.open(page: page.address) }.keyboardShortcut(.defaultAction)
                        Button(page.starred ? "Remove Star" : "Star") { let id = id, on = !page.starred; service.perform { try await $0.star(on, page: id) } }
                    }.padding(.top, 4)
                }
                if !page.summary.isEmpty || !page.about.isEmpty { Text(page.summary.isEmpty ? page.about : page.summary).font(.system(size: BlasLook.Size.lead)).lineSpacing(3).textSelection(.enabled) }
                if !names.isEmpty { BlasFlow { ForEach(names) { name in BlasChip(entity: name) { navigator.go(BlasAddress(.name, id: name.id)) } } } }
                BlasSection(title: "Notes") {
                    ForEach(notes) { BlasNoteText(note: $0) }
                    HStack {
                        TextField("Add a note", text: $note, axis: .vertical).textFieldStyle(.roundedBorder).onSubmit { add(page) }
                        Button("Add") { add(page) }.disabled(note.isEmpty)
                    }
                }
                if !related.isEmpty {
                    BlasSection(title: "Belongs with") {
                        VStack(spacing: 0) { ForEach(related) { other in BlasPageRow(page: other.page, detail: "\(other.reason) · \(other.page.host)", show: { navigator.go(BlasAddress(.page, id: other.id)) }) } }.padding(.horizontal, -8)
                    }
                }
                if !before.isEmpty { BlasSection(title: "You came here from") { rows(before) } }
                if !after.isEmpty { BlasSection(title: "It led you to") { rows(after) } }
                if !visits.isEmpty {
                    BlasSection(title: "Visits") {
                        ForEach(visits.prefix(12)) { visit in
                            HStack { Text(visit.at.formatted(date: .abbreviated, time: .shortened)); Text(arrival(visit.arrival)).foregroundStyle(.tertiary); Spacer(); Text(BlasText.time(visit.seconds)).foregroundStyle(.secondary).monospacedDigit() }.font(.system(size: BlasLook.Size.note))
                        }
                    }
                }
                if !text.isEmpty {
                    BlasSection(title: "What it said", note: "\(page.words) words") {
                        if !versions.isEmpty {
                            Picker("Version", selection: $shown) {
                                Text("Now").tag(Int64?.none)
                                ForEach(versions) { Text("Until \($0.at.formatted(date: .abbreviated, time: .shortened))").tag(Int64?.some($0.id)) }
                            }.fixedSize()
                        }
                        Text(text.prefix(20_000)).font(.system(size: BlasLook.Size.body)).lineSpacing(4).foregroundStyle(.secondary).textSelection(.enabled)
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
        VStack(spacing: 0) { ForEach(pages) { other in BlasPageRow(page: other, dense: true, show: { navigator.go(BlasAddress(.page, id: other.id)) }) } }.padding(.horizontal, -8)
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
            if note.kind == .highlight { RoundedRectangle(cornerRadius: BlasLook.Radius.bar).fill(Color.yellow).frame(width: 3) }
            Text(note.text).font(.system(size: BlasLook.Size.body)).lineSpacing(3).textSelection(.enabled)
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
    private let service = BlasService.shared
    var body: some View {
        BlasColumn(title: "Notes") {
            if notes.isEmpty { BlasEmpty(title: "No notes yet", detail: "Select text on a page and press ⌥⌘S to keep it here with its page. Notes are searched with everything else.") }
            ForEach(notes, id: \.note.id) { item in
                VStack(alignment: .leading, spacing: 6) {
                    BlasNoteText(note: item.note)
                    if let page = item.page { BlasPageRow(page: page, detail: "\(page.host) · \(item.note.at.formatted(date: .abbreviated, time: .shortened))", dense: true, show: { open(BlasAddress(.page, id: page.id)) }).padding(.horizontal, -8) }
                }
            }
        }.task(id: fresh.revision) { notes = (try? await service.reader?.recentNotes(limit: 200)) ?? [] }
    }
}

struct BlasLaterView: View {
    @Environment(BlasFreshness.self) private var fresh
    var open: (BlasAddress) -> Void
    @State private var waiting: [PageRecord] = []
    @State private var again: [PageRecord] = []
    private let service = BlasService.shared
    var body: some View {
        BlasColumn(title: "Later") {
            BlasSection(title: "Opened, never read", note: "last 30 days") {
                if waiting.isEmpty { BlasEmpty(title: "You're caught up", detail: "Links you open in a tab and don't get to show up here.") }
                VStack(spacing: 0) { ForEach(waiting) { page in BlasPageRow(page: page, show: { open(BlasAddress(.page, id: page.id)) }) } }.padding(.horizontal, -8)
            }
            if !again.isEmpty {
                BlasSection(title: "Worth another look", note: "new ones each day") {
                    VStack(spacing: 0) { ForEach(again) { page in BlasPageRow(page: page, show: { open(BlasAddress(.page, id: page.id)) }) } }.padding(.horizontal, -8)
                }
            }
        }.task(id: fresh.revision) {
            waiting = (try? await service.reader?.neverGotTo(since: Date().addingTimeInterval(-30 * 86400))) ?? []
            again = (try? await service.reader?.revisit()) ?? []
        }
    }
}
