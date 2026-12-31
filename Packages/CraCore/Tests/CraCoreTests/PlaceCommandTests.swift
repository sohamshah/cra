import XCTest
@testable import CraCore

final class PlaceCommandTests: XCTestCase {
    private static func space(_ title: String) -> Space {
        Space(id: UUID(), title: title, emoji: "", theme: SpaceTheme.presets[0], favoritesContainerID: UUID(), pinnedContainerID: UUID(), todayContainerID: UUID(),
              createdAt: Date(timeIntervalSince1970: 0))
    }
    private let home = space("Home"), work = space("Work"), money = space("Money")
    private var items: [UUID: SidebarItem] = [:]
    private var reading = UUID(), papers = UUID(), taxes = UUID(), workouts = UUID()

    override func setUp() {
        items = [:]
        reading = folder("Reading List", in: work.pinnedContainerID)
        papers = folder("Papers", in: reading)
        workouts = folder("Workouts", in: home.pinnedContainerID)
        taxes = folder("Taxes 2026", in: money.pinnedContainerID)
    }

    private func folder(_ name: String, in parent: UUID) -> UUID {
        let f = SidebarItem.folder(name, parent: parent)
        items[f.id] = f
        return f.id
    }
    private func children(_ parent: UUID) -> [SidebarItem] { items.values.filter { $0.parentID == parent }.sorted { $0.displayTitle < $1.displayTitle } }

    private func places(_ command: PlaceCommand, spot: PlaceTarget.Spot? = nil) -> [PlaceTarget] {
        PlaceTarget.all(for: command, spaces: [home, work, money], shown: home.id, spot: spot ?? .init(space: home.id, section: .today, folder: nil),
                        folderWord: "Folder", children: children)
    }
    private func found(_ typed: String, _ command: PlaceCommand, spot: PlaceTarget.Spot? = nil, uses: [TabPlace: Int] = [:]) -> [String] {
        PlaceTarget.found(typed, among: places(command, spot: spot), uses: { uses[$0] ?? 0 }).sure.map(\.title)
    }

    // MARK: What is typed

    func testTheWordsNameTheCommand() {
        XCTAssertEqual(PlaceCommand.typed("pin to")?.command, .pin)
        XCTAssertEqual(PlaceCommand.typed("Pin To ")?.rest, "")
        XCTAssertEqual(PlaceCommand.typed("move to")?.command, .move)
        XCTAssertEqual(PlaceCommand.typed("send to work")?.command, .move)
        XCTAssertEqual(PlaceCommand.typed("go to work")?.command, .go)
        XCTAssertEqual(PlaceCommand.typed("split with")?.command, .split)
    }

    func testWhatFollowsKeepsItsCase() {
        XCTAssertEqual(PlaceCommand.typed("pin to Reading List")?.rest, "Reading List")
        XCTAssertEqual(PlaceCommand.typed("pin tab to  work")?.rest, "work")
    }

    func testOtherTextIsNoCommand() {
        for text in ["", "pin", "pin t", "pinterest", "pin tomato", "move", "moved to", "gotomeeting", "how to pin to"] {
            XCTAssertNil(PlaceCommand.typed(text), text)
        }
    }

    func testTheStartOfTheWordsBringsTheCommandUp() {
        XCTAssertEqual(PlaceCommand.begun("pin"), .pin)
        XCTAssertEqual(PlaceCommand.begun("Move t"), .move)
        XCTAssertEqual(PlaceCommand.begun("go t"), .go)
        XCTAssertEqual(PlaceCommand.begun("split"), .split)
        for text in ["", "p", "pi", "go", "pint", "pin to", "pin to work", "movie"] { XCTAssertNil(PlaceCommand.begun(text), text) }
    }

    func testEachCommandHasItsActionAndPill() {
        for c in PlaceCommand.allCases { XCTAssertEqual(PlaceCommand(actionID: c.actionID), c) }
        XCTAssertNil(PlaceCommand(actionID: "pinTab"))
        XCTAssertEqual(PlaceCommand.allCases.map(\.pill), ["Pin to", "Move to", "Go to", "Split with"])
    }

    /// Without the fork's look the commands aren't there, nor their menu rows.
    func testTheCommandsAreTheForksOwn() {
        guard !ForkIdentity.wearsItsLook else { return }
        XCTAssertEqual(PlaceCommand.absent, Set(PlaceCommand.allCases.map(\.actionID)))
        XCTAssertEqual(TabsMenu.asking, [])
    }

    // MARK: What is offered

    func testPinToListsEverySpaceAndFolder() {
        XCTAssertEqual(found("", .pin), ["Home", "Home / Favorites", "Work", "Money", "Home / Workouts", "Work / Reading List",
                                         "Work / Reading List / Papers", "Money / Taxes 2026"])
    }

    func testMoveToListsTheOtherSpacesFirst() {
        XCTAssertEqual(found("", .move), ["Work", "Money", "Home / Workouts", "Work / Reading List", "Work / Reading List / Papers", "Money / Taxes 2026"])
        XCTAssertEqual(places(.move).first?.kind, "Today")
    }

    func testWhereTheTabIsIsNotOffered() {
        let pinned = PlaceTarget.Spot(space: home.id, section: .pinned, folder: nil)
        XCTAssertFalse(found("", .pin, spot: pinned).contains("Home"))
        let inFolder = PlaceTarget.Spot(space: work.id, section: .pinned, folder: reading)
        let offered = found("", .pin, spot: inFolder)
        XCTAssertFalse(offered.contains("Work / Reading List"))
        // Out of the folder, to the top of the same section, is a move.
        XCTAssertTrue(offered.contains("Work"))
        XCTAssertTrue(offered.contains("Work / Reading List / Papers"))
    }

    func testAPinnedTabKeepsItsSectionInAnotherSpaceAndCanGoToToday() {
        let pinned = PlaceTarget.Spot(space: home.id, section: .pinned, folder: nil)
        XCTAssertEqual(places(.move, spot: pinned).first { $0.place == .space(work.id) }?.kind, "Pinned")
        XCTAssertEqual(found("today", .move, spot: pinned), ["Work / Today", "Money / Today", "Home / Today"])
        XCTAssertTrue(found("", .move, spot: pinned).contains("Home / Today"))
        XCTAssertFalse(found("", .move, spot: pinned).contains("Work / Today"))
    }

    func testTheSectionsOfOtherSpacesAreFoundByName() {
        XCTAssertEqual(found("fav", .pin), ["Home / Favorites", "Work / Favorites", "Money / Favorites"])
        XCTAssertEqual(found("work pinned", .move), ["Work / Pinned"])
    }

    func testGoToOffersNoSections() {
        XCTAssertEqual(found("", .go), ["Work", "Money", "Home / Workouts", "Work / Reading List", "Work / Reading List / Papers", "Money / Taxes 2026"])
        XCTAssertTrue(places(.split).isEmpty)
    }

    func testAPageWithNoTabCanGoAnywhere() {
        let all = PlaceTarget.all(for: .move, spaces: [home, work], shown: home.id, spot: nil, folderWord: "Folder", children: children)
        XCTAssertTrue(all.contains { $0.place == .space(home.id) })
        XCTAssertTrue(all.contains { $0.place == .space(work.id) })
    }

    // MARK: How it is found

    func testANameFindsItsPlaceBest() {
        XCTAssertEqual(found("work", .pin), ["Work", "Home / Workouts", "Work / Reading List", "Work / Reading List / Papers"])
        XCTAssertEqual(found("read", .pin), ["Work / Reading List"])
        XCTAssertEqual(found("list", .pin), ["Work / Reading List"])
        XCTAssertEqual(found("work pap", .pin), ["Work / Reading List / Papers"])
        XCTAssertEqual(found("work/pap", .pin), ["Work / Reading List / Papers"])
        XCTAssertEqual(found("2026", .pin), ["Money / Taxes 2026"])
    }

    func testASlipIsNotSure() {
        let r = PlaceTarget.found("raeding", among: places(.pin), uses: { _ in 0 })
        XCTAssertTrue(r.sure.isEmpty)
        XCTAssertEqual(r.loose.map(\.title), ["Work / Reading List"])
    }

    func testOrdinaryWordsFindNothing() {
        for text in ["canada", "work visa", "a new city", "the beach"] {
            let r = PlaceTarget.found(text, among: places(.move), uses: { _ in 0 })
            XCTAssertTrue(r.sure.isEmpty, text)
        }
    }

    func testThePlacesUsedMostComeFirst() {
        XCTAssertEqual(found("", .pin, uses: [.folder(papers, in: work.id): 3, .pinned(money.id): 1]).prefix(2), ["Work / Reading List / Papers", "Money"])
        // A habit doesn't beat a better match.
        XCTAssertEqual(found("work", .pin, uses: [.folder(papers, in: work.id): 30]).first, "Work")
    }

    // MARK: A folder made for it

    func testPinToOffersToMakeAFolderNothingIsCalled() {
        let made = PlaceTarget.toMake("Recipes", command: .pin, shown: home, among: places(.pin))
        XCTAssertEqual(made?.place, .newFolder("Recipes", in: home.id))
        XCTAssertNil(PlaceTarget.toMake("papers", command: .pin, shown: home, among: places(.pin)))
        XCTAssertNil(PlaceTarget.toMake("work", command: .pin, shown: home, among: places(.pin)))
        XCTAssertNil(PlaceTarget.toMake("work / new", command: .pin, shown: home, among: places(.pin)))
        XCTAssertNil(PlaceTarget.toMake("Recipes", command: .move, shown: home, among: places(.move)))
        XCTAssertNil(PlaceTarget.toMake(" ", command: .pin, shown: home, among: places(.pin)))
    }

    // MARK: The rows

    private func rows(sure: [String], loose: [String] = [], make: String? = nil, bare: Bool = false, most: Int = 20) -> [String] {
        PlaceTarget.arranged(command: "Pin to…", sure: sure, loose: loose, make: make, typed: "search", others: ["page"], bare: bare, most: most)
    }

    func testTheBareWordsAskFirst() {
        XCTAssertEqual(rows(sure: ["Work", "Home"], bare: true), ["Pin to…", "Work", "Home", "search", "page"])
        // The search stays within what the bar lists.
        XCTAssertEqual(rows(sure: (1...30).map(String.init), bare: true, most: 10).firstIndex(of: "search"), 9)
    }

    func testReturnTakesTheNamedPlaceAndTheSearchStaysInView() {
        XCTAssertEqual(rows(sure: ["1", "2", "3", "4", "5"], make: "new").prefix(5), ["1", "2", "3", "search", "4"])
    }

    func testReturnSearchesWhenNothingIsNamed() {
        XCTAssertEqual(rows(sure: [], loose: ["Reading"], make: "new"), ["search", "Reading", "new", "page"])
        XCTAssertEqual(rows(sure: []), ["search", "page"])
    }

    func testTheToastSaysWhere() {
        XCTAssertEqual(PlaceTarget.toast(.pin, .pinned(work.id), space: "Work", folder: nil), "Pinned Tab to Work")
        XCTAssertEqual(PlaceTarget.toast(.pin, .folder(reading, in: work.id), space: "Work", folder: "Reading List"), "Pinned to Reading List")
        XCTAssertEqual(PlaceTarget.toast(.move, .space(work.id), space: "Work", folder: nil), "Moved to Work")
        XCTAssertEqual(PlaceTarget.toast(.move, .folder(reading, in: work.id), space: "Work", folder: "Reading List"), "Moved to Reading List")
    }

    func testEveryCommandHasItsOwnAction() {
        for c in PlaceCommand.allCases { XCTAssertEqual(PlaceCommand(actionID: c.actionID), c) }
        XCTAssertNil(PlaceCommand(actionID: "pinTab"))
        XCTAssertEqual(PlaceCommand.pin.pill, "Pin to")
    }
}
