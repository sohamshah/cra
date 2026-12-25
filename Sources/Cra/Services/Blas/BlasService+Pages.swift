import AppKit
import BlasKit
import CraCore
import CraEngine

/// What the memory adds to a page while it is read: marks on what was saved from it, the way back to where reading
/// stopped, and its kept text when the page itself doesn't come. The words are BlasMarks', the slip is BlasNotice.
extension BlasService {
    func evaluate(_ script: String, in browser: CraBrowser) async -> Any? {
        await withCheckedContinuation { waiting in
            browser.evaluate(inIsolatedWorld: PageScript.world, params: BlasPageScript.parameters(script)) { answer, _ in
                nonisolated(unsafe) let value = BlasPageScript.value(answer)
                waiting.resume(returning: value)
            }
        }
    }

    private func isStill(_ browser: CraBrowser, at url: String) -> Bool { !browser.isClosed && PageAddress(browser.currentURL)?.key == PageAddress(url)?.key }

    /// A page has come up. `within`: the same document under a new address, as an app's pages are.
    func dress(_ tab: UUID, at url: String, within: Bool) {
        guard let browser = browser(of: tab), !browser.isIncognito, !(browser is NativePage), let reader else { return }
        places[tab] = nil
        Task {
            let page = (try? await reader.page(address: url)) ?? nil
            if settings.marksPages, page != nil || within { await mark(browser, at: url, page: page?.id) }
            if !within, settings.offersPlace, let page { await offerPlace(on: browser, at: url, page) }
        }
    }

    // MARK: What was saved

    private func highlights(_ page: Int64?) async -> [NoteRecord] {
        guard let page, let notes = try? await reader?.notes(page: page) else { return [] }
        return notes.filter { $0.kind == .highlight }
    }

    private func mark(_ browser: CraBrowser, at url: String, page: Int64?) async {
        let notes = await highlights(page)
        // Many pages fill themselves in after they have come: what isn't there yet is looked for twice more.
        for wait in [0, 1.2, 3.5] {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard isStill(browser, at: url) else { return }
            let found = (await evaluate(BlasMarks.show(notes), in: browser) as? NSNumber)?.intValue ?? 0
            if found >= notes.count { return }
        }
    }

    /// Keeps the selection as a highlight on its page. On a text already kept, with the caret in it or all of it selected,
    /// it is let go again.
    func saveSelection() {
        Task {
            guard let (_, browser) = pageInFront, !browser.isIncognito, !(browser is NativePage), let store else { NSSound.beep(); return }
            let url = browser.currentURL, title = browser.currentTitle
            guard url.hasPrefix("http") || url.hasPrefix("file:") else { NSSound.beep(); return }
            let picked = BlasMarks.object(await evaluate(BlasMarks.selection, in: browser)), text = picked["text"] as? String ?? "", lead = picked["lead"] as? String ?? ""
            let known = (try? await reader?.page(address: url)) ?? nil
            if let id = (picked["on"] as? String).flatMap(Int64.init), let note = await highlights(known?.id).first(where: { $0.id == id }) {
                try? await store.deleteNote(id)
                changed()
                await mark(browser, at: url, page: known?.id)
                app?.main?.showToast("Removed from Memory", action: .init(title: "Undo") { [weak self] in
                    Task { await self?.keep(note.text, lead: note.lead, from: browser, at: url, title: title, when: note.at) }
                })
                return
            }
            guard !text.isEmpty else { NSSound.beep(); return }
            guard rules.remembering(url) != .never else { app?.main?.showToast("This site is kept out of your memory"); return }
            await keep(text, lead: lead, from: browser, at: url, title: title, when: Date())
            app?.main?.showToast("Saved to Memory")
        }
    }

    private func keep(_ text: String, lead: String, from browser: CraBrowser, at url: String, title: String, when: Date) async {
        do { _ = try await store?.addNote(text, kind: .highlight, address: url, title: title, lead: lead, at: when) } catch { CraLog.note("blas: \(error)") }
        changed()
        if settings.marksPages, isStill(browser, at: url) { await mark(browser, at: url, page: ((try? await reader?.page(address: url)) ?? nil)?.id) }
    }

    // MARK: Where reading stopped

    /// Follows the reading of a long page, with what `BlasMarks.depth` said of it. The store keeps it only of pages whose text it keeps.
    func follow(_ seen: [String: Any], in tab: UUID, at url: String) {
        guard settings.offersPlace, let store, let depth = (seen["depth"] as? NSNumber)?.doubleValue else { return }
        let isDone = depth >= BlasStore.finished
        guard let words = isDone ? "end" : seen["words"] as? String, places[tab] != words else { return }
        places[tab] = words
        Task { try? await store.stopped(at: words, depth: depth, address: url, when: Date()) }
    }

    private func offerPlace(on browser: CraBrowser, at url: String, _ page: PageRecord) async {
        guard !url.contains("#"), [.page, .paper, .document, .code].contains(page.kind), page.words >= 600,
              let place = (try? await reader?.place(page: page.id)) ?? nil else { return }
        // The browser itself brings back the place in a tab that was only asleep, or gone back to.
        try? await Task.sleep(for: .seconds(1))
        guard isStill(browser, at: url), await evaluate(BlasMarks.isAtTop, in: browser) as? Bool == true, isStill(browser, at: url), BlasNotice.shown(on: browser) == nil else { return }
        BlasNotice.show("Continue where you stopped?", "\(Self.day(place.at)) you had read \(Int((place.depth * 100).rounded()))% of this page.", [
            .init(title: "Continue Reading") { [weak self, weak browser] in
                guard let self, let browser else { return }
                Task { _ = await self.evaluate(BlasMarks.goOn(at: place.words, depth: place.depth, moves: !ReduceMotion.isOn), in: browser) }
            },
        ], on: browser, stays: 14)
    }

    private static func day(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Earlier today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        let days = calendar.dateComponents([.day], from: date, to: Date()).day ?? 99
        return "On " + (days < 6 ? date.formatted(.dateTime.weekday(.wide)) : date.formatted(.dateTime.day().month(.wide).year()))
    }

    // MARK: A page that doesn't come

    func missed(_ tab: UUID, url: String, status: Int) {
        guard settings.helpsWhenGone, let loss = BlasLoss(status: status), let app, !app.store.isIncognito(item: tab), let browser = browser(of: tab), !browser.isIncognito, let reader else { return }
        BlasNotice.remove(from: browser)
        Task {
            guard let page = (try? await reader.page(address: url)) ?? nil, !page.kind.isPassing, !page.title.isEmpty, !browser.isClosed else { return }
            var actions: [BlasNotice.Action] = []
            if page.words > 0 { actions.append(.init(title: "Read Kept Copy") { [weak self] in self?.open(BlasAddress(.copy, id: page.id)) }) }
            // Without a network there is no archive either. Nothing is asked of it until this is pressed.
            if loss != .offline, let archive = KeptText.archive(of: page.address, on: page.lastSeen) { actions.append(.init(title: "Look in Web Archive") { [weak self] in self?.open(page: archive) }) }
            guard !actions.isEmpty else { return }
            BlasNotice.show(loss.title, "Last seen on \(page.lastSeen.formatted(date: .long, time: .omitted)).\(page.words > 0 ? " Its text is in your memory." : "")", actions, on: browser)
        }
    }
}
