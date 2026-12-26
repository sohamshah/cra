import AppKit
import CraCore
import CraEngine
import BlasKit
import Observation

/// Runs the knowledge graph in the browser: follows the tabs, writes what was visited and read, and does the slow work
/// (names, meanings, summaries, backups) while nobody is waiting for it.
@MainActor @Observable
final class BlasService {
    static let shared = BlasService()

    private(set) var reader: BlasReader?
    private(set) var store: BlasStore?
    /// Counts up as the graph changes, at most every two seconds: what shows it loads again.
    private(set) var revision = 0 { didSet { followers.allObjects.forEach { $0.refresh() } } }
    /// Why nothing is being remembered, for the user to put right.
    private(set) var problem: String?
    private(set) var rules = PrivacyRules()
    /// What is worked on in the background, for the settings page.
    private(set) var activity = ""
    /// The address of the page in front, for the panel beside it.
    private(set) var front = "" { didSet { followers.allObjects.forEach { $0.refresh() } } }
    var settings = BlasSettings() { didSet { if settings != oldValue { settingsFile.save(settings) } } }

    /// What this launch puts in its own `blas://ask` addresses (BlasAddress.pass).
    @ObservationIgnored let pass = UUID().uuidString
    @ObservationIgnored let paths = BlasPaths(folder: AppPaths.supportDir)
    @ObservationIgnored private(set) weak var app: AppDelegate?
    @ObservationIgnored private let settingsFile = JSONStore<BlasSettings>("blas-settings.json")
    @ObservationIgnored private var tracker = VisitTracker()
    /// Pages that came up in tabs out of sight: visited once the tab is looked at.
    @ObservationIgnored private var unseen: [UUID: (page: VisitTracker.Page, within: Bool, restored: Bool)] = [:]
    @ObservationIgnored private var titles: [UUID: String] = [:]
    /// The words last written down as each tab's place (BlasService+Pages).
    @ObservationIgnored var places: [UUID: String] = [:]
    @ObservationIgnored private var lastTick = Date()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var queue: AsyncStream<Change>.Continuation?
    @ObservationIgnored private var barReader: BlasReader?
    @ObservationIgnored private var found: (query: String, profile: UUID?, rows: [BlasHooks.Remembered])?
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var working: Task<Void, Never>?
    @ObservationIgnored private var hasNews = false
    @ObservationIgnored private var changedAt = Date.distantPast

    private enum Change: Sendable {
        case tracker(VisitTracker.Output)
        case reading(PageReading, address: String, at: Date)
    }

    @ObservationIgnored private let fetcher = PageFetcher()
    @ObservationIgnored private var lastBackup = Date.distantPast
    @ObservationIgnored private var journalTries = 0
    /// The on-device model was busy or missing: not before this.
    @ObservationIgnored private var digestAgain = Date.distantPast
    /// The memory's views, which load again as it changes (BlasSurface).
    @ObservationIgnored private let followers = NSHashTable<BlasFreshness>.weakObjects()

    static let tick: TimeInterval = 5
    /// Without a key or the pointer this long, nobody is reading; a page of text takes longer than a glance.
    static let away: TimeInterval = 90
    fileprivate static let backupsKept = 3
    /// A test copy behind other apps (docs/development.md) is never the active one; its front page counts as looked at.
    static let isBackgroundTest = ProcessInfo.processInfo.environment["CRA_TEST_BACKGROUND"] == "1"
}

extension BlasService {
    func start(app: AppDelegate) {
        guard self.app == nil else { return }
        self.app = app
        let kept = settingsFile.loadWithData(or: { BlasSettings() })
        settings = kept.value
        // Unreadable, it can't say that remembering was off.
        if kept.corrupt { settings.recording = false; CraLog.note("blas: settings unreadable, paused") }
        do {
            rules = try PrivacyRules.load(paths.rules)
        } catch {
            problem = "blas-rules.json can't be read, so nothing is being remembered. Fix or remove the file, then restart. (\(error.localizedDescription))"
            CraLog.note("blas: rules unreadable, not recording: \(error)")
            return
        }
        let (changes, queue) = AsyncStream<Change>.makeStream()
        self.queue = queue
        let path = paths.database.path, rules = rules
        Task { [weak self] in
            do {
                let (store, reader, bar) = try await Task.detached {
                    let store = try BlasStore(path: path, rules: rules)
                    try await store.checkEmbedder()
                    let embedder = Embedder()
                    return (store, try BlasReader(path: path, embedder: embedder), try BlasReader(path: path, embedder: embedder))
                }.value
                self?.opened(store, reader, bar)
                for await change in changes { await self?.write(change, to: store) }
            } catch {
                self?.problem = "The memory can't be opened, so nothing is being remembered. (\(error.localizedDescription))"
                CraLog.note("blas: can't open the database: \(error)")
            }
        }
        // Tabs not opened since launch have no page to give them their icon.
        app.favicons.store(BlasMark.icon, forKeys: BlasAddress.Page.allCases.map(\.rawValue), persist: false)
        BlasHooks.arrived = { [weak self] tab, url, title, within, profile in self?.arrived(tab, url: url, title: title, within: within, profile: profile) }
        BlasHooks.missed = { [weak self] tab, url, status in self?.missed(tab, url: url, status: status) }
        BlasHooks.typed = { [weak self] tab in self?.tracker.willLoadTyped(tab) }
        BlasHooks.look = { [weak self] query, profile, done in self?.look(query, profile: profile, done: done) }
        BlasHooks.abouts = { [weak self] urls, profile in
            guard let reader = self?.reader else { return [:] }
            return (try? await reader.abouts(urls, profile: profile?.uuidString ?? "")) ?? [:]
        }
        BlasHooks.meanings = { [weak self] texts in
            guard let embedder = await self?.reader?.embedder else { return [] }
            return await Task.detached { texts.map(embedder.vector(of:)) }.value
        }
        TidyTabsService.shared.told = { [weak app] end, space, store in app.map { BlasTidy.tell(end, space: space, store: store, app: $0) } }
        BlasHooks.askURL = { [weak self] query in
            guard let self, self.problem == nil, query.split(separator: " ").count > 1 else { return nil }
            return BlasAddress(.ask, query: query, pass: self.pass).url
        }
        BlasHooks.remembered = { [weak self] query, profile in
            guard let found = self?.found, found.profile == profile, found.query == query.trimmingCharacters(in: .whitespaces).lowercased() else { return [] }
            return found.rows
        }
        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tickNow() } }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.quit() }
        }
    }

    private func opened(_ store: BlasStore, _ reader: BlasReader, _ bar: BlasReader) {
        (self.store, self.reader, barReader) = (store, reader, bar)
        hasNews = true
        revision += 1
        CraLog.note("blas: remembering in \(paths.database.path)")
    }

    // MARK: Following the tabs

    private func remembers(_ url: String) -> Bool { settings.recording && problem == nil && rules.remembering(url) != .never }

    private func arrived(_ tab: UUID, url: String, title: String, within: Bool, profile: UUID?) {
        guard let app, !app.store.isIncognito(item: tab) else { return }
        if let browser = browser(of: tab) { BlasNotice.remove(from: browser) }
        guard remembers(url) else { unseen[tab] = nil; send(tracker.closed(tab)); return }
        let item = app.store.item(tab)
        let space = app.store.spaceID(ofItem: tab).flatMap { app.store.space($0)?.title } ?? ""
        let page = VisitTracker.Page(address: url, title: title, space: space, folder: folder(of: tab), profile: profile?.uuidString ?? "")
        let isNew = tracker.visit(in: tab) == nil
        if isNew, let opener = item?.tab?.referrerID { tracker.opened(tab, from: opener) }
        let restored = isNew && item?.tab?.referrerID == nil && (item.map { Date().timeIntervalSince($0.createdAt) > 600 } ?? false)
        // A tab restored at launch, or an app that moves by itself, isn't visited until somebody looks.
        if restored || within, app.browserManager(for: tab)?.visibleTabIDs.contains(tab) != true {
            unseen[tab] = (page, within, restored)
            return
        }
        unseen[tab] = nil
        titles[tab] = title
        send(tracker.arrived(tab, at: page, within: within, restored: restored, now: Date()))
        dress(tab, at: url, within: within)
        lookInFront()
    }

    private func folder(of tab: UUID) -> String {
        guard let store = app?.store else { return "" }
        var names: [String] = [], next = store.item(tab)?.parentID
        while let id = next, let item = store.item(id), names.count < 6 {
            if item.isFolder { names.insert(item.displayTitle, at: 0) }
            next = item.parentID
        }
        return names.joined(separator: " / ")
    }

    /// The page in front of the user, in whichever window has the keys.
    var pageInFront: (tab: UUID, browser: CraBrowser)? {
        guard let main = app?.main, main.window?.isVisible == true, main.window?.isMiniaturized == false, let runtime = main.browsers.visibleRuntime, !runtime.discarded else { return nil }
        return (runtime.tabID, runtime.browser)
    }

    /// The page being looked at: the one above, or a Little Window's while it has the keys.
    private var pageWatched: (tab: UUID, browser: CraBrowser)? {
        let window = app?.main?.window, key = NSApp.keyWindow
        if let little = app?.littleWindows.first(where: { $0.window === key }), key != nil { return little.browser.map { (little.blasID, $0) } }
        guard Self.isBackgroundTest || key === window || key?.parent === window else { return nil }
        return pageInFront
    }

    func browser(of tab: UUID) -> CraBrowser? {
        if let runtime = app?.runtime(for: tab) { return runtime.discarded ? nil : runtime.browser }
        return app?.littleWindows.first(where: { $0.blasID == tab })?.browser
    }

    private func tickNow() {
        let now = Date(), elapsed = now.timeIntervalSince(lastTick)
        lastTick = now
        guard let app else { return }
        // A tab closed before anybody looked at it.
        for tab in unseen.keys where app.store.item(tab) == nil { unseen[tab] = nil }
        for tab in tracker.tracked where browser(of: tab) == nil {
            (titles[tab], places[tab]) = (nil, nil)
            send(tracker.closed(tab))
        }
        let anyInput = CGEventType(rawValue: ~0)!
        let still = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        if NSApp.isActive || Self.isBackgroundTest, settings.recording, let (tab, browser) = pageWatched, !browser.isIncognito {
            if let waiting = unseen.removeValue(forKey: tab) {
                titles[tab] = waiting.page.title
                send(tracker.arrived(tab, at: waiting.page, within: waiting.within, restored: waiting.restored, now: now))
                dress(tab, at: waiting.page.address, within: waiting.within)
            }
            let title = browser.currentTitle
            if tracker.visit(in: tab) != nil, !title.isEmpty, titles[tab] != title, browser.currentURL == tracker.address(in: tab) {
                titles[tab] = title
                send(tracker.retitled(tab, title: title))
            }
            if still < Self.away || Self.isBackgroundTest || app.main.browsers.isShowingPlayingVideo { look(at: tab, browser, for: elapsed) }
        }
        workIfIdle(still: still)
        if hasNews, now.timeIntervalSince(changedAt) > 2 { changedAt = now; hasNews = false; revision += 1 }
    }

    private func look(at tab: UUID, _ browser: CraBrowser, for elapsed: TimeInterval) {
        guard tracker.visit(in: tab) != nil, !(browser is NativePage) else { return }
        browser.evaluate(inIsolatedWorld: PageScript.world, params: BlasPageScript.parameters(BlasMarks.depth)) { [weak self, weak browser] answer, _ in
            let value = BlasPageScript.value(answer) as? String
            DispatchQueue.main.async {
                guard let self else { return }
                let seen = BlasMarks.object(value)
                self.send(self.tracker.looked(at: tab, for: elapsed, depth: (seen["depth"] as? NSNumber)?.doubleValue ?? 0))
                if let url = browser?.currentURL, url == self.tracker.address(in: tab) { self.follow(seen, in: tab, at: url) }
            }
        }
    }

    private func send(_ outputs: [VisitTracker.Output]) {
        for output in outputs {
            if case .read(let tab, let address) = output { read(tab, address: address) } else { queue?.yield(.tracker(output)) }
        }
    }

    private func read(_ tab: UUID, address: String) {
        guard rules.remembering(address) == .everything, let browser = browser(of: tab), !browser.isIncognito, browser.currentURL == address else { return }
        browser.evaluate(inIsolatedWorld: PageScript.world, params: BlasPageScript.parameters(BlasPageScript.reading)) { [weak self] answer, _ in
            if case .pdf(let url) = BlasPageScript.reading(BlasPageScript.value(answer)) { DispatchQueue.main.async { self?.readPDF(url, visitedAs: address) }; return }
            // The tab may have moved on while the page answered: what came back says whose words they are.
            guard case .page(let url, let reading) = BlasPageScript.reading(BlasPageScript.value(answer)), PageAddress(url)?.key == PageAddress(address)?.key else { return }
            DispatchQueue.main.async { self?.queue?.yield(.reading(reading, address: address, at: Date())) }
        }
    }

    private func readPDF(_ url: String, visitedAs address: String) {
        guard PageAddress(url)?.key == PageAddress(address)?.key, let store, let reader else { return }
        Task { [fetcher] in
            // Once is enough: a PDF doesn't change as a page does.
            if let known = try? await reader.page(address: address), known.words > 0 { return }
            guard let reading = await fetcher.pdf(address), rules.remembering(address) == .everything else { return }
            queue?.yield(.reading(reading, address: address, at: Date()))
            try? await store.nameIfNumbered(address, reading.title)
        }
    }

    private func write(_ change: Change, to store: BlasStore) async {
        do {
            switch change {
            case .tracker(.visit(let visit)): try await store.record(visit)
            case .tracker(.spent(let visit, let seconds, let depth)): try await store.spent(seconds, depth: depth, on: visit)
            case .tracker(.retitle(let address, let title)): try await store.retitle(address: address, title: title)
            case .tracker(.read): return
            case .reading(let reading, let address, let at): try await store.save(reading, address: address, at: at)
            }
            hasNews = true
        } catch { CraLog.note("blas: can't write: \(error)") }
    }

    private func quit() {
        timer?.invalidate()
        guard let store else { return }
        let last = tracker.flush()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for case .spent(let visit, let seconds, let depth) in last { try? await store.spent(seconds, depth: depth, on: visit) }
            try? await store.tidy()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 1.5)
    }

    // MARK: Command bar

    private func look(_ raw: String, profile: UUID?, done: @escaping @MainActor () -> Void) {
        looking?.cancel()
        let query = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard settings.suggestsInCommandBar, query.count > 2, !query.contains("://"), let barReader else { return }
        looking = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 40_000_000)
            guard !Task.isCancelled, let hits = try? await barReader.search(query, limit: 6, quick: true, profile: profile?.uuidString ?? ""), !Task.isCancelled else { return }
            self?.found = (query, profile, hits.filter { !$0.page.kind.isPassing && !$0.page.title.isEmpty }.map { .init(title: $0.page.title, url: $0.page.address) })
            done()
        }
    }

    // MARK: Work in the background

    private func workIfIdle(still: TimeInterval) {
        guard working == nil, let store, let reader, problem == nil else { return }
        let power = ProcessInfo.processInfo
        let calm = power.thermalState == .nominal || power.thermalState == .fair
        let rested = (still > 45 || Self.isBackgroundTest) && calm && !power.isLowPowerModeEnabled
        let settings = settings, paths = paths
        working = Task(priority: .utility) { [weak self] in
            defer { self?.working = nil }
            do {
                await reader.rest(after: 600)
                var linked = 0
                while case let some = try await store.linkSome(embedder: reader.embedder), some > 0 {
                    linked += some
                    if linked >= 48 { self?.activity = "Linking pages" }
                    if linked % 480 == 0 { self?.hasNews = true }
                    try await Task.sleep(nanoseconds: 20_000_000)
                }
                if linked > 0 { self?.hasNews = true }
                if rested {
                    if settings.fillsIn, let fetcher = self?.fetcher {
                        self?.activity = "Reading imported pages"
                        if try await store.fillIn(8, with: fetcher).read > 0 { self?.hasNews = true }
                    }
                    if settings.digests { _ = try await self?.digestSome(store) }
                    if settings.journal { try await self?.writeJournal(store, reader, digesting: settings.digests) }
                    if settings.backups { try await self?.backUp(store, paths) }
                }
            } catch is CancellationError {} catch { CraLog.note("blas: background work stopped: \(error)") }
            self?.activity = ""
        }
    }

    private func digestSome(_ store: BlasStore) async throws -> Int {
        #if canImport(FoundationModels)
        guard #available(macOS 26.0, *), Date() > digestAgain, OnDeviceProvider.isAvailable else { return 0 }
        let waiting = try await store.waitingForDigest(limit: 3)
        for (page, body) in waiting {
            activity = "Reading \(page.displayTitle)"
            do {
                try await store.save(PageDigester().digest(title: page.title, body: body), page: page.id)
            } catch {
                let lasts = PageDigester.isLasting(error)
                CraLog.note("blas: page \(page.id) not digested\(lasts ? "" : ", to be tried again"): \(String(describing: error).prefix(60))")
                guard lasts else { digestAgain = Date().addingTimeInterval(600); return 0 }
                try await store.skipDigest(page: page.id)
            }
            hasNews = true
        }
        return waiting.count
        #else
        return 0
        #endif
    }

    private func writeJournal(_ store: BlasStore, _ reader: BlasReader, digesting: Bool) async throws {
        guard let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: Date())),
              journalTries < 3, try await store.setting("journal") != BlasReader.dayName(yesterday) else { return }
        let day = try await reader.day(yesterday)
        if day.pages >= 5, day.seconds > 300 {
            #if canImport(FoundationModels)
            guard #available(macOS 26.0, *), OnDeviceProvider.isAvailable else { return }
            journalTries += 1
            // The entry says what the pages said, which it takes from their digests.
            if digesting { for _ in 0..<8 where try await digestSome(store) == 0 { break } }
            activity = "Writing yesterday's journal"
            try await writeJournal(reader.day(yesterday), with: OnDeviceProvider(), named: "On this Mac")
            #endif
        }
        try await store.set("journal", BlasReader.dayName(yesterday))
        journalTries = 0
    }

    func writeJournal(_ day: DaySummary, with provider: AssistantProvider, named name: String) async throws {
        let prompt = Prompts.journal(day, room: provider.room)
        let text = try await provider.answer(.init(system: Prompts.memory(now: Date(), lookups: false), messages: [.init(.user, prompt)], memory: false))
        guard !text.isEmpty else { return }
        try await store?.write(journal: text, day: day.day, by: name)
        hasNews = true
    }

    private func backUp(_ store: BlasStore, _ paths: BlasPaths) async throws {
        guard Date().timeIntervalSince(lastBackup) > 3600 else { return }
        lastBackup = Date()
        let files = FileManager.default
        try files.createDirectory(at: paths.backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let today = paths.backups.appendingPathComponent("blas-\(BlasReader.dayName(Date())).sqlite")
        guard !files.fileExists(atPath: today.path) else { return }
        activity = "Backing up"
        try await store.copy(to: today)
        let old = try files.contentsOfDirectory(at: paths.backups, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.range(of: #"^blas-\d{4}-\d{2}-\d{2}\.sqlite$"#, options: .regularExpression) != nil }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }.dropFirst(Self.backupsKept)
        for file in old { try? files.removeItem(at: file) }
    }

    // MARK: Changes the user makes

    func follow(_ shown: BlasFreshness) { followers.add(shown) }

    func changed() { hasNews = false; changedAt = Date(); revision += 1 }

    func remember(_ level: Remembering, host: String) {
        rules.set(level, host: host)
        saveRules()
    }

    func setRules(_ new: PrivacyRules) { rules = new; saveRules() }

    /// Saves the rules and applies them to what is already kept.
    private func saveRules() {
        let rules = rules
        do { try rules.save(paths.rules) } catch { problem = "The rules can't be saved. (\(error.localizedDescription))"; return }
        for tab in tracker.tracked where tracker.address(in: tab).map({ rules.remembering($0) == .never }) == true { _ = tracker.closed(tab) }
        Task {
            await store?.use(rules: rules)
            _ = try? await store?.applyRules()
            changed()
        }
    }

    func perform(_ work: @escaping @Sendable (BlasStore) async throws -> Void) {
        guard let store else { return }
        Task {
            do { try await work(store) } catch { CraLog.note("blas: \(error)") }
            changed()
        }
    }

    // MARK: The assistant

    /// The model that answers, by the settings: Claude Code when it is installed, else the Mac's own.
    var providerKind: BlasSettings.Provider { settings.provider ?? (ClaudeCodeProvider.find() != nil ? .claudeCode : .onDevice) }

    func provider() throws -> AssistantProvider {
        if BlasFakeProvider.isOn { return BlasFakeProvider() }
        switch providerKind {
        case .claudeCode:
            guard let executable = ClaudeCodeProvider.find() else { throw AssistantError.notInstalled }
            let command = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("blas")
            return ClaudeCodeProvider(executable: executable, model: settings.claudeCodeModel, effort: settings.effort,
                                      blasCommand: command.flatMap { FileManager.default.isExecutableFile(atPath: $0.path) ? $0 : nil }, dataFolder: paths.folder)
        case .claudeAPI:
            guard let key = BlasKey.saved else { throw AssistantError.noKey }
            return ClaudeAPIProvider(key: key, model: settings.claudeAPIModel, effort: settings.effort, tools: reader.map(MemoryTools.init))
        case .onDevice:
            #if canImport(FoundationModels)
            if #available(macOS 26.0, *) { return OnDeviceProvider() }
            #endif
            throw AssistantError.failed("The on-device model needs macOS 26 with Apple Intelligence.")
        case .chatServer:
            guard let base = URL(string: settings.serverAddress), base.host != nil, !settings.serverModel.isEmpty else { throw AssistantError.failed("Choose a server and a model in Memory settings.") }
            return ChatServerProvider(base: base, model: settings.serverModel)
        }
    }

    /// What the page in front says, for a question about it. nil when there is none, or it must not be read.
    func readPageInFront() async -> (address: String, title: String, text: String, selection: String)? {
        guard let (_, browser) = pageInFront, !browser.isIncognito, !(browser is NativePage), browser.currentURL.hasPrefix("http") || browser.currentURL.hasPrefix("file:") else { return nil }
        let selection = BlasMarks.object(await evaluate(BlasMarks.selection, in: browser))["text"] as? String ?? ""
        let answer = BlasPageScript.reading(await evaluate(BlasPageScript.reading, in: browser))
        if case .pdf(let url) = answer {
            var text = "", title = browser.currentTitle
            if let known = try? await reader?.page(address: url), known.words > 0 { (text, title) = ((try? await reader?.text(known.id)) ?? "", known.displayTitle) }
            if text.isEmpty, let reading = await fetcher.pdf(url) { (text, title) = (reading.text, reading.title.isEmpty ? title : reading.title) }
            return text.isEmpty ? nil : (url, title, text, selection)
        }
        guard case .page(let url, let reading) = answer else { return nil }
        return (url, reading.title.isEmpty ? browser.currentTitle : reading.title, reading.text, selection)
    }

    // MARK: Opening

    /// The tab in front, or its address, may have changed.
    func lookInFront() {
        let address = pageInFront.flatMap { $0.browser.isIncognito || $0.browser is NativePage ? nil : $0.browser.currentURL } ?? ""
        if front != address { front = address }
    }

    /// Blas's tab in this window's space, on the page it was left at, or a new one. From that tab itself: Today.
    func showHome() {
        guard let app, let main = app.main, !main.isIncognito else { return }
        let space = main.focusedSpaceID
        let tabs = app.store.visibleTabs(in: space).filter { BlasAddress.matches($0.tab?.url ?? "") }.map(\.id)
        if let front = tabs.first(where: { main.browsers.visibleTabIDs.contains($0) }) { browser(of: front)?.loadURL(BlasAddress(.today).url) }
        else if let tab = tabs.first { app.store.selectTab(tab, in: space, window: main.windowID) }
        else { open(BlasAddress(.today)) }
        main.window?.makeKeyAndOrderFront(nil)
    }

    func togglePanel() {
        guard let main = app?.main, !main.isIncognito else { NSSound.beep(); return }
        if main.sidePanel.own != nil { return main.sidePanel.hideOwn() }
        lookInFront()
        main.sidePanel.showOwn(main.blasPanel.view, name: ForkIdentity.name, icon: BlasMark.icon)
        let view = main.blasPanel.view
        DispatchQueue.main.async { main.window?.makeFirstResponder(view) }
    }

    /// Asks, then keeps the site of the page in front out of the memory from now on.
    func forgetSiteInFront() {
        guard let host = pageInFront.flatMap({ PageAddress($0.browser.currentURL)?.host }), !host.isEmpty, pageInFront?.browser is NativePage == false else { NSSound.beep(); return }
        BlasForget.site(host)
    }

    func togglePause() {
        settings.recording.toggle()
        if !settings.recording { send(tracker.flush()); for tab in tracker.tracked { send(tracker.closed(tab)) }; unseen = [:] }
        app?.main?.showToast(settings.recording ? "Memory is on again" : "Memory is paused")
    }

    func open(_ address: BlasAddress) { app?.main?.openTab(address.url) }
    func open(page address: String) { app?.main?.openTab(address) }
    func ask(_ question: String) { open(BlasAddress(.ask, query: question, pass: question.isEmpty ? "" : pass)) }
}
