import Foundation

/// The command bar's commands that ask where to: "Pin to…", "Move to…", "Go to…" and "Split with…" (this fork's; the first
/// two are Arc's words). Typing the words lists the command with the places under it, typing on ("pin to rea") narrows
/// them, and Return on the command itself puts its name in a pill before the field, where only a place is asked for.
///
/// Arc 1.174.3 lists "Pin to <space> / <folder>" for each folder and "Move to Today in <space>" for each other space, both
/// found by typing them (docs/arc-reverse-engineering.md). It has no row for "pin to" where there are no folders, and
/// neither finds a space by name after the other's words. Here one list has both.
public enum PlaceCommand: String, CaseIterable, Sendable {
    case pin, move, go, split

    /// Its key action, by which Settings ▸ Shortcuts, the Tabs menu and the bar's Actions know it.
    public var actionID: String {
        switch self {
        case .pin: "pinTabTo"
        case .move: "moveTabTo"
        case .go: "goToPlace"
        case .split: "splitWithTab"
        }
    }

    /// Their actions in a copy without the fork's look, which has none of them.
    public static let absent: Set<String> = ForkIdentity.wearsItsLook ? [] : Set(allCases.map(\.actionID))

    public init?(actionID: String) {
        guard let c = Self.allCases.first(where: { $0.actionID == actionID }) else { return nil }
        self = c
    }

    /// The command's name, and without its dots what the pill before the field says.
    public var title: String {
        switch self {
        case .pin: L10n.key("Pin to…")
        case .move: L10n.key("Move to…")
        case .go: L10n.key("Go to…")
        case .split: L10n.key("Split with…")
        }
    }
    public var pill: String { String(L10n.lookup(title).prefix { $0 != "…" }) }

    public var symbol: String {
        switch self {
        case .pin: "pin"
        case .move: "arrow.right.square"
        case .go: "arrow.turn.down.right"
        case .split: "rectangle.split.2x1"
        }
    }

    /// What the empty field asks for in the command's scope, and what Tab offers beside "pin to".
    public var placeholder: String { self == .split ? L10n.tr("Type a tab’s name…") : L10n.tr("Type a space or a folder…") }
    public var hint: String { self == .split ? L10n.tr("Choose a tab") : L10n.tr("Choose a place") }

    /// Whether it acts on the page in front. "Go to…" needs none.
    public var needsPage: Bool { self != .go }

    /// The words it is typed with, in English and as the app's language names it.
    var leads: [String] {
        let words: [String] = switch self {
        case .pin: ["pin to", "pin tab to", "pin this to", "pin it to", "pin in"]
        case .move: ["move to", "move tab to", "move this to", "move it to", "send to", "send tab to", "send this to"]
        case .go: ["go to", "jump to", "switch to"]
        case .split: ["split with", "split view with"]
        }
        let own = pill.lowercased()
        return words.contains(own) || own.isEmpty ? words : words + [own]
    }

    /// The command `text` is the start of ("pin", "move t"), which the bar then keeps in view among the pages.
    public static func begun(_ text: String) -> PlaceCommand? {
        let typed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        guard typed.count >= 3 else { return nil }
        return allCases.first { $0.leads[0].hasPrefix(typed) && $0.leads[0] != typed }
    }

    /// The command `text` starts with, and what is typed after its words, as it was typed. nil for other text, "pin" alone
    /// too: that finds the command by its name, beside Pin Tab.
    public static func typed(_ text: String) -> (command: PlaceCommand, rest: String)? {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        for command in allCases {
            // The longest first: "pin tab to work" is not "tab to work" after "pin".
            for lead in command.leads.sorted(by: { $0.count > $1.count }) {
                let l = lead.split(separator: " ").map(String.init)
                guard words.count >= l.count, zip(l, words).allSatisfy({ $0 == $1.lowercased() }) else { continue }
                return (command, words.dropFirst(l.count).joined(separator: " "))
            }
        }
        return nil
    }
}

/// Where a tab can go: a space, a section of one, or a folder.
public enum TabPlace: Hashable, Sendable {
    /// The space, in the section the tab is in now.
    case space(UUID)
    case today(UUID)
    case pinned(UUID)
    case favorites(UUID)
    case folder(UUID, in: UUID)
    /// A folder made for it at the end of the space's pinned section.
    case newFolder(String, in: UUID)

    public var space: UUID {
        switch self {
        case .space(let s), .today(let s), .pinned(let s), .favorites(let s), .folder(_, let s), .newFolder(_, let s): s
        }
    }

    /// What its uses are counted by, beside the commands': the most used places come first.
    public var usageKey: String {
        switch self {
        case .space(let s): "place:\(s)"
        case .today(let s): "place:today:\(s)"
        case .pinned(let s): "place:pinned:\(s)"
        case .favorites(let s): "place:favorites:\(s)"
        case .folder(let f, _): "place:\(f)"
        case .newFolder(_, let s): "place:new:\(s)"
        }
    }
}

/// One place a command offers, and how it is found.
public struct PlaceTarget: Equatable, Sendable {
    /// Where the tab is now, which isn't offered.
    public struct Spot: Equatable, Sendable {
        public enum Section: Equatable, Sendable { case today, pinned, favorites }
        public let space: UUID
        public let section: Section
        /// The folder it is in, nil at the top of its section.
        public let folder: UUID?
        public init(space: UUID, section: Section, folder: UUID?) {
            (self.space, self.section, self.folder) = (space, section, folder)
        }
    }

    public let place: TabPlace
    /// The space's name, each folder above this one, then its own name.
    public let path: [String]
    /// What it is, at the row's end: "Pinned", "Today", "Folder".
    public let kind: String
    /// Only listed when it is asked for by name: Pinned of a space under "Move to", another space's favorites.
    public let isAside: Bool

    public init(_ place: TabPlace, path: [String], kind: String, isAside: Bool = false) {
        (self.place, self.path, self.kind, self.isAside) = (place, path, kind, isAside)
    }

    public var title: String { path.joined(separator: " / ") }

    public var symbol: String {
        switch place {
        case .space: "arrow.right.square"
        case .today: "tray"
        case .pinned: "pin"
        case .favorites: "star"
        case .folder: "folder"
        case .newFolder: "folder.badge.plus"
        }
    }

    /// Every place `command` offers: the spaces first, then their folders in sidebar order. `shown` is the window's space,
    /// first for "Pin to" and last for "Move to", which is mostly to another. `spot` is nil for a page with no tab yet (a
    /// Little Window's), which can go anywhere. `folderWord` is what a folder is called (Group on cards).
    public static func all(for command: PlaceCommand, spaces: [Space], shown: UUID, spot: Spot?, folderWord: String,
                           children: (UUID) -> [SidebarItem]) -> [PlaceTarget] {
        guard command != .split else { return [] }
        let here = spaces.filter { $0.id == shown }, others = spaces.filter { $0.id != shown }
        let order = command == .move ? others + here : here + others
        let (today, pinned, favorites) = (L10n.tr("Today"), L10n.tr("Pinned"), L10n.tr("Favorites"))
        func isAt(_ space: UUID, _ section: Spot.Section) -> Bool {
            spot.map { $0.space == space && $0.section == section && $0.folder == nil } ?? false
        }
        var out: [PlaceTarget] = []
        for s in order {
            let name = s.title.isEmpty ? L10n.tr("Space") : s.title
            switch command {
            case .pin:
                if !isAt(s.id, .pinned) { out.append(.init(.pinned(s.id), path: [name], kind: pinned)) }
                if !isAt(s.id, .favorites) { out.append(.init(.favorites(s.id), path: [name, favorites], kind: "", isAside: s.id != shown)) }
            case .move:
                let section = spot?.section ?? .today
                if s.id != (spot?.space) {
                    out.append(.init(.space(s.id), path: [name], kind: section == .today ? today : section == .pinned ? pinned : favorites))
                    if section != .today { out.append(.init(.today(s.id), path: [name, today], kind: "", isAside: true)) }
                } else if section != .today || spot?.folder != nil {
                    out.append(.init(.today(s.id), path: [name, today], kind: ""))
                }
                if !isAt(s.id, .pinned), s.id == spot?.space || section != .pinned {
                    out.append(.init(.pinned(s.id), path: [name, pinned], kind: "", isAside: true))
                }
                if !isAt(s.id, .favorites), s.id == spot?.space || section != .favorites {
                    out.append(.init(.favorites(s.id), path: [name, favorites], kind: "", isAside: true))
                }
            case .go:
                if s.id != shown { out.append(.init(.space(s.id), path: [name], kind: L10n.tr("Space"))) }
            case .split: break
            }
        }
        for f in FolderMoveTarget.all(in: here + others, children: children) where command == .go || f.folderID != spot?.folder {
            out.append(.init(.folder(f.folderID, in: f.spaceID), path: f.path, kind: folderWord))
        }
        return out
    }

    /// Below this so much of the name is missing that Return keeps searching: the row comes after the typed one.
    public static let sureFrom = 60.0

    /// How well `typed`, what comes after the command's words, finds this place: 100 for its name or its whole path, 82 or
    /// 80 when it starts the name (a space before a folder), 68 when it starts a later word of it, 66 when its words start
    /// words of the path and one of them the name's ("work rel"), 62 for the start of the path, which has the folders of a
    /// space under the space, and 30 to 55 for a slip or left out letters. 0 otherwise.
    public func score(_ typed: String) -> Double {
        let q = typed.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return isAside ? 0 : 1 }
        let name = (path.last ?? "").lowercased(), whole = title.lowercased()
        if q == name || q == whole { return 100 }
        if name.hasPrefix(q) { return path.count == 1 ? 82 : 80 }
        if FolderMoveTarget.names(q, in: name) { return 68 }
        let wanted = FolderNameMatch.words(q), own = FolderNameMatch.words(name)
        if FolderNameMatch.startsWords(wanted, of: path.flatMap(FolderNameMatch.words)),
           wanted.contains(where: { FolderNameMatch.startsWords([$0], of: own) }) { return 66 }
        // Not a place asked for by its own name: "work" is Work and its folders, "work fav" its Favorites.
        if !isAside, whole.hasPrefix(q) { return 62 }
        return FolderNameMatch.loosely(wanted, in: own, shortest: 3).map { 30 + 25 * $0 } ?? 0
    }

    /// The places `typed` finds, best first, those equally good by how often they were picked and then in their order: the
    /// ones it names, and the ones it only may mean.
    public static func found(_ typed: String, among places: [PlaceTarget], uses: (TabPlace) -> Int) -> (sure: [PlaceTarget], loose: [PlaceTarget]) {
        struct Ranked { let at: Int, target: PlaceTarget, score: Double, uses: Int }
        let bare = typed.trimmingCharacters(in: .whitespaces).isEmpty
        var ranked: [Ranked] = []
        for (at, target) in places.enumerated() {
            let score = target.score(typed)
            if score > 0 { ranked.append(Ranked(at: at, target: target, score: score, uses: uses(target.place))) }
        }
        ranked.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.uses != b.uses ? a.uses > b.uses : a.at < b.at
        }
        let split = bare ? ranked.count : ranked.firstIndex { $0.score < sureFrom } ?? ranked.count
        return (ranked[..<split].map(\.target), ranked[split...].map(\.target))
    }

    /// The folder "Pin to" offers to make when nothing has the name typed: in the space shown, as it was typed.
    public static func toMake(_ typed: String, command: PlaceCommand, shown: Space?, among places: [PlaceTarget]) -> PlaceTarget? {
        let name = typed.trimmingCharacters(in: .whitespaces)
        guard command == .pin, let shown, !name.isEmpty, !name.contains("/"), name.count <= 60,
              !places.contains(where: { $0.path.last?.lowercased() == name.lowercased() }) else { return nil }
        return PlaceTarget(.newFolder(name, in: shown.id), path: [shown.title.isEmpty ? L10n.tr("Space") : shown.title, name], kind: "")
    }

    /// The bar's rows for "pin to" (`rest` empty) or "pin to wor", outside the scope. For the bare words the command comes
    /// first, so Return asks for a place rather than taking one, and the places follow. A name typed after them has its
    /// place first, for Return; the search for what was typed stays among the rows in view. A name nothing has leaves the
    /// search first, with the folder it could make under it. `most` is how many rows the bar lists.
    public static func arranged<T>(command: T, sure: [T], loose: [T], make: T?, typed: T, others: [T], bare: Bool, most: Int) -> [T] {
        var rows: [T] = bare ? [command] : []
        let before = bare ? max(0, most - 2) : 3
        rows += Array(sure.prefix(before))
        rows.append(typed)
        if !bare {
            rows += Array(sure.dropFirst(before))
            rows += loose
            if sure.isEmpty, let make { rows.append(make) }
        }
        return rows + others
    }

    /// What the toast says once the tab is there.
    public static func toast(_ command: PlaceCommand, _ place: TabPlace, space: String, folder: String?) -> String {
        let space = space.isEmpty ? L10n.tr("Space") : space
        let folder = folder.map { $0.isEmpty ? L10n.tr("Folder") : $0 }
        switch place {
        case .folder, .newFolder: return command == .pin ? PinTabToast.text(folderTitle: folder ?? "") : L10n.tr("Moved to \(folder ?? space)")
        case .pinned: return PinTabToast.text(pinned: true, spaceTitle: space)
        case .favorites: return L10n.tr("Added to Favorites in \(space)")
        case .today, .space: return L10n.tr("Moved to \(space)")
        }
    }
}
