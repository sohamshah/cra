import CraCore
import MemexKit
import SwiftUI

struct MemexSearchView: View {
    let navigator: MemexNavigator
    @State private var query = ""
    @State private var hits: [SearchHit]?
    @State private var searches: [SearchRecord] = []
    @FocusState private var typing: Bool
    private let service = MemexService.shared

    var body: some View {
        MemexColumn(title: "") {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search what you have read", text: $query).textFieldStyle(.plain).font(.system(size: MemexLook.Size.field)).focused($typing)
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.tertiary).accessibilityLabel("Clear") }
            }
            .padding(12).background(Color.primary.opacity(MemexLook.Ink.fill), in: RoundedRectangle(cornerRadius: MemexLook.Radius.field, style: .continuous))
            MemexFlow {
                ForEach(["kind:paper", "kind:code", "kind:video", "since:1w", "since:1m", "is:starred", "is:noted", "is:unread"], id: \.self) { filter in
                    let on = query.contains(filter)
                    Button { query = on ? query.replacingOccurrences(of: filter, with: "").trimmingCharacters(in: .whitespaces) : (query + " " + filter).trimmingCharacters(in: .whitespaces) } label: {
                        Text(filter).font(.system(size: MemexLook.Size.caption, design: .monospaced)).padding(.vertical, 3).padding(.horizontal, 7)
                            .background(on ? Color.accentColor.opacity(MemexLook.Ink.chosen) : Color.primary.opacity(MemexLook.Ink.fill), in: Capsule()).foregroundStyle(on ? Color.accentColor : .secondary)
                    }.buttonStyle(.plain)
                }
            }.padding(.top, -14)
            if let hits {
                if hits.isEmpty { MemexEmpty(title: "Nothing you visited matches", detail: "Try fewer words, or describe it another way. Filters such as site:arxiv.org or before:2026-01 narrow a search.") }
                VStack(spacing: 0) {
                    ForEach(hits) { hit in
                        MemexPageRow(page: hit.page, snippet: hit.snippet.isEmpty ? nil : MemexText.snippet(hit.snippet), show: { navigator.go(MemexAddress(.page, id: hit.id)) })
                    }
                }.padding(.horizontal, -8)
                if !hits.isEmpty { Button("Ask About “\(query)”") { navigator.go(MemexAddress(.ask, query: query, pass: service.pass)) } }
            } else if !searches.isEmpty {
                MemexSection(title: "You searched the web for") {
                    MemexFlow { ForEach(searches, id: \.query) { search in
                        Button { query = search.query } label: { Text(search.query).font(.system(size: MemexLook.Size.note)).lineLimit(1).padding(.vertical, 4).padding(.horizontal, 9).background(Color.primary.opacity(MemexLook.Ink.fill), in: Capsule()) }.buttonStyle(.plain)
                    } }
                }
            }
        }
        .onAppear { query = navigator.address.query; typing = true }
        .onChange(of: navigator.address.query) { if navigator.address.page == .search, navigator.address.query != query { query = navigator.address.query } }
        .task(id: "\(query) \(service.revision)") {
            let asked = query.trimmingCharacters(in: .whitespaces)
            if asked.isEmpty { hits = nil; searches = (try? await service.reader?.recentSearches(limit: 24)) ?? []; return }
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled, let found = try? await service.reader?.search(asked, limit: 60), !Task.isCancelled else { return }
            hits = found
            navigator.go(MemexAddress(.search, query: asked), replacing: true)
        }
    }
}

struct MemexNamesView: View {
    var open: (MemexAddress) -> Void
    @State private var kind: EntityKind?
    @State private var filter = ""
    @State private var names: [Entity] = []
    private let service = MemexService.shared
    var body: some View {
        MemexColumn(title: "People & Topics") {
            HStack {
                Picker("Kind", selection: $kind) {
                    Text("All").tag(EntityKind?.none)
                    ForEach(EntityKind.allCases, id: \.self) { Text(MemexText.name($0)).tag(EntityKind?.some($0)) }
                }.labelsHidden().fixedSize()
                TextField("Filter", text: $filter).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
            }
            if names.isEmpty { MemexEmpty(title: "No names yet", detail: "People, projects, papers and topics gather here from the pages you read.") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 6)], spacing: 2) {
                ForEach(names) { name in
                    Button { open(MemexAddress(.name, id: name.id)) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: MemexText.symbol(name.kind)).foregroundStyle(MemexText.color(name.kind)).frame(width: 18)
                            Text(name.name).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\(name.pages)").foregroundStyle(.tertiary).monospacedDigit()
                        }.font(.system(size: MemexLook.Size.body)).padding(.vertical, 6).padding(.horizontal, 8).contentShape(Rectangle())
                    }.buttonStyle(MemexRowButton())
                }
            }.padding(.horizontal, -8)
        }
        .task(id: "\(kind?.rawValue ?? "") \(filter) \(service.revision)") { names = (try? await service.reader?.entities(matching: filter, kind: kind, limit: 240)) ?? [] }
    }
}

struct MemexNameView: View {
    let id: Int64
    let navigator: MemexNavigator
    @State private var entity: Entity?
    @State private var pages: [PageRecord] = []
    @State private var beside: [Entity] = []
    @State private var facts: [Fact] = []
    private let service = MemexService.shared
    var body: some View {
        MemexColumn(title: "") {
            if let entity {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: MemexText.symbol(entity.kind)).foregroundStyle(MemexText.color(entity.kind))
                    Text(entity.name).font(.system(size: MemexLook.Size.title, weight: .semibold)).textSelection(.enabled)
                    Text("\(entity.pages) page\(entity.pages == 1 ? "" : "s")").foregroundStyle(.secondary)
                    Spacer()
                    Button("Show in Graph") { navigator.go(MemexAddress(.graph, id: id)) }
                    Button("Ask") { navigator.go(MemexAddress(.ask, query: "What have I read about \(entity.name)?", pass: service.pass)) }
                    Menu { Button("Hide This Name") { let id = id; service.perform { try await $0.hide(entity: id) }; navigator.go(MemexAddress(.names)) } } label: { Image(systemName: "ellipsis") }.menuIndicator(.hidden).fixedSize()
                }
                if !facts.isEmpty {
                    MemexSection(title: "What the pages say") {
                        ForEach(facts, id: \.self) { fact in
                            Button { navigator.go(MemexAddress(.page, id: fact.page)) } label: { (Text(fact.subject).fontWeight(.medium) + Text(" \(fact.relation) ").foregroundColor(.secondary) + Text(fact.object).fontWeight(.medium)).font(.system(size: MemexLook.Size.body)) }.buttonStyle(.plain)
                        }
                    }
                }
                if !beside.isEmpty { MemexSection(title: "Often read about with") { MemexFlow { ForEach(beside) { other in MemexChip(entity: other) { navigator.go(MemexAddress(.name, id: other.id)) } } } } }
                MemexSection(title: "Pages") { VStack(spacing: 0) { ForEach(pages) { page in MemexPageRow(page: page, show: { navigator.go(MemexAddress(.page, id: page.id)) }) } }.padding(.horizontal, -8) }
            }
        }
        .task(id: "\(id) \(service.revision)") {
            guard let reader = service.reader else { return }
            entity = (try? await reader.entity(id)) ?? nil
            navigator.heading = entity?.name ?? ""
            pages = (try? await reader.pages(entity: id)) ?? []
            beside = (try? await reader.companions(entity: id)) ?? []
            facts = (try? await reader.facts(entity: id)) ?? []
        }
    }
}

struct MemexPageView: View {
    let id: Int64
    let navigator: MemexNavigator
    @State private var page: PageRecord?
    @State private var names: [Entity] = []
    @State private var related: [MemexReader.Related] = []
    @State private var before: [PageRecord] = []
    @State private var after: [PageRecord] = []
    @State private var notes: [NoteRecord] = []
    @State private var visits: [VisitRecord] = []
    @State private var versions: [MemexReader.Version] = []
    @State private var text = ""
    @State private var shown: Int64?
    @State private var note = ""
    private let service = MemexService.shared

    var body: some View {
        MemexColumn(title: "") {
            if let page {
                VStack(alignment: .leading, spacing: 8) {
                    Text(page.displayTitle).font(.system(size: MemexLook.Size.title, weight: .semibold)).textSelection(.enabled)
                    HStack(spacing: 6) { MemexIcon(page: page, size: 14); Text(page.address).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }.font(.system(size: MemexLook.Size.note)).foregroundStyle(.secondary)
                    Text(facts(page)).font(.system(size: MemexLook.Size.note)).foregroundStyle(.tertiary)
                    HStack {
                        Button("Open") { service.open(page: page.address) }.keyboardShortcut(.defaultAction)
                        Button(page.starred ? "Remove Star" : "Star") { let id = id, on = !page.starred; service.perform { try await $0.star(on, page: id) } }
                    }.padding(.top, 4)
                }
                if !page.summary.isEmpty || !page.about.isEmpty { Text(page.summary.isEmpty ? page.about : page.summary).font(.system(size: MemexLook.Size.lead)).lineSpacing(3).textSelection(.enabled) }
                if !names.isEmpty { MemexFlow { ForEach(names) { name in MemexChip(entity: name) { navigator.go(MemexAddress(.name, id: name.id)) } } } }
                MemexSection(title: "Notes") {
                    ForEach(notes) { MemexNoteText(note: $0) }
                    HStack {
                        TextField("Add a note", text: $note, axis: .vertical).textFieldStyle(.roundedBorder).onSubmit { add(page) }
                        Button("Add") { add(page) }.disabled(note.isEmpty)
                    }
                }
                if !related.isEmpty {
                    MemexSection(title: "Belongs with") {
                        VStack(spacing: 0) { ForEach(related) { other in MemexPageRow(page: other.page, detail: "\(other.reason) · \(other.page.host)", show: { navigator.go(MemexAddress(.page, id: other.id)) }) } }.padding(.horizontal, -8)
                    }
                }
                if !before.isEmpty { MemexSection(title: "You came here from") { rows(before) } }
                if !after.isEmpty { MemexSection(title: "It led you to") { rows(after) } }
                if !visits.isEmpty {
                    MemexSection(title: "Visits") {
                        ForEach(visits.prefix(12)) { visit in
                            HStack { Text(visit.at.formatted(date: .abbreviated, time: .shortened)); Text(arrival(visit.arrival)).foregroundStyle(.tertiary); Spacer(); Text(MemexText.time(visit.seconds)).foregroundStyle(.secondary).monospacedDigit() }.font(.system(size: MemexLook.Size.note))
                        }
                    }
                }
                if !text.isEmpty {
                    MemexSection(title: "What it said", note: "\(page.words) words") {
                        if !versions.isEmpty {
                            Picker("Version", selection: $shown) {
                                Text("Now").tag(Int64?.none)
                                ForEach(versions) { Text("Until \($0.at.formatted(date: .abbreviated, time: .shortened))").tag(Int64?.some($0.id)) }
                            }.fixedSize()
                        }
                        Text(text.prefix(20_000)).font(.system(size: MemexLook.Size.body)).lineSpacing(4).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
        }
        .task(id: "\(id) \(service.revision)") {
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
        .task(id: "\(id) \(shown ?? 0) \(service.revision)") {
            if let shown { text = (try? await service.reader?.text(version: shown)) ?? "" } else { text = (try? await service.reader?.text(id)) ?? "" }
        }
    }

    private func rows(_ pages: [PageRecord]) -> some View {
        VStack(spacing: 0) { ForEach(pages) { other in MemexPageRow(page: other, dense: true, show: { navigator.go(MemexAddress(.page, id: other.id)) }) } }.padding(.horizontal, -8)
    }

    private func facts(_ page: PageRecord) -> String {
        var parts = ["First seen \(page.firstSeen.formatted(date: .abbreviated, time: .omitted))"]
        if page.visits > 1 { parts.append("\(page.visits) visits") }
        if page.seconds > 0 { parts.append("\(MemexText.time(page.seconds)) in all") }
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

struct MemexNoteText: View {
    let note: NoteRecord
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            if note.kind == .highlight { RoundedRectangle(cornerRadius: MemexLook.Radius.bar).fill(Color.yellow).frame(width: 3) }
            Text(note.text).font(.system(size: MemexLook.Size.body)).lineSpacing(3).textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contextMenu {
            Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(note.text, forType: .string) }
            Button("Delete Note") { let id = note.id; MemexService.shared.perform { try await $0.deleteNote(id) } }
        }
    }
}

struct MemexNotesView: View {
    var open: (MemexAddress) -> Void
    @State private var notes: [(note: NoteRecord, page: PageRecord?)] = []
    private let service = MemexService.shared
    var body: some View {
        MemexColumn(title: "Notes") {
            if notes.isEmpty { MemexEmpty(title: "No notes yet", detail: "Select text on a page and press ⌥⌘S to keep it here with its page. Notes are searched with everything else.") }
            ForEach(notes, id: \.note.id) { item in
                VStack(alignment: .leading, spacing: 6) {
                    MemexNoteText(note: item.note)
                    if let page = item.page { MemexPageRow(page: page, detail: "\(page.host) · \(item.note.at.formatted(date: .abbreviated, time: .shortened))", dense: true, show: { open(MemexAddress(.page, id: page.id)) }).padding(.horizontal, -8) }
                }
            }
        }.task(id: service.revision) { notes = (try? await service.reader?.recentNotes(limit: 200)) ?? [] }
    }
}

struct MemexLaterView: View {
    var open: (MemexAddress) -> Void
    @State private var waiting: [PageRecord] = []
    @State private var again: [PageRecord] = []
    private let service = MemexService.shared
    var body: some View {
        MemexColumn(title: "Later") {
            MemexSection(title: "Opened, never read", note: "last 30 days") {
                if waiting.isEmpty { MemexEmpty(title: "You're caught up", detail: "Links you open in a tab and don't get to show up here.") }
                VStack(spacing: 0) { ForEach(waiting) { page in MemexPageRow(page: page, show: { open(MemexAddress(.page, id: page.id)) }) } }.padding(.horizontal, -8)
            }
            if !again.isEmpty {
                MemexSection(title: "Worth another look", note: "new ones each day") {
                    VStack(spacing: 0) { ForEach(again) { page in MemexPageRow(page: page, show: { open(MemexAddress(.page, id: page.id)) }) } }.padding(.horizontal, -8)
                }
            }
        }.task(id: service.revision) {
            waiting = (try? await service.reader?.neverGotTo(since: Date().addingTimeInterval(-30 * 86400))) ?? []
            again = (try? await service.reader?.revisit()) ?? []
        }
    }
}
