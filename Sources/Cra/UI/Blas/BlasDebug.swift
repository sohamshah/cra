import AppKit
import CraCore
import BlasKit

/// `cra://debug?blas=<step>&label=<label>`: the knowledge graph for scenarios (Tests/Scenarios/blas.scenario).
///   state              "blas <label>: recording= pages= visits= read= searches= notes= waiting= panel= problem="
///   page:<text>        what is known of the page whose address holds the text: "blas <label> page: title= visits= seconds=
///                      words= arrival= names= linkedFrom=", or "none"
///   search:<query>     "blas <label> search: <title> | <title>…"
///   answers            the front tab's conversation, or the panel's: "blas <label> answers: turns= busy= last= about= sources= failure="
///   watchWindows       remembers the browser windows open now
///   windowsLeft        "blas <label> windows left: <n>": those of them that are closed and still in memory
///   touch              the graph changed: what is seen of it loads again
///   ask:<question>     asks in the panel, with the page in front
///   draft              what stands unsent in the front Blas tab's field
///   never:<host>       Never Remember, without the question
///   held               "blas <label> held: tabs= surfaces= navigators= conversations= queries=": what is in memory of its
///                      views, and the statements read for them since the last time
///   tabs               the front Blas tab's address and title
///   look               "blas <label> look: worn=<0|1> title=<font> label=<font> art=<drawings read>": whether the app wears the
///                      fork's look, and what its type and drawings came from (blas-look.scenario)
extension BlasService {
    private static var debugStatements = 0

    func debug(_ raw: String, label: String) {
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init), text = parts.count > 1 ? parts[1] : ""
        func note(_ line: String) { CraLog.note("blas \(label)\(line)") }
        let shown = (app?.main?.browsers.visibleRuntime?.browser as? BlasBrowser)?.debugNavigator
        let conversation = shown?.conversation ?? app?.main?.blasPanel.conversation
        Task {
            guard let reader else { return note(": closed problem=\(problem ?? "none")") }
            switch parts.first ?? "" {
            case "state":
                guard let stats = try? await reader.stats() else { return note(": unreadable") }
                note(": recording=\(settings.recording ? 1 : 0) pages=\(stats.pages) visits=\(stats.visits) read=\(stats.read) searches=\(stats.searches) notes=\(stats.notes) waiting=\(stats.waitingToEmbed) panel=\(app?.main?.sidePanel.own == nil ? 0 : 1) problem=\(problem ?? "none")")
            case "page":
                let recent = (try? await reader.recent(limit: 400)) ?? []
                guard let page = recent.first(where: { $0.address.contains(text) }) else { return note(" page: none") }
                let visits = (try? await reader.visits(page: page.id)) ?? [], names = (try? await reader.entities(page: page.id)) ?? []
                var from = "none"
                if let previous = visits.first?.from, let visit = try? await reader.page(visit: previous) { from = visit.title }
                note(" page: title=\(page.title) visits=\(page.visits) seconds=\(Int(page.seconds)) words=\(page.words) arrival=\(visits.first?.arrival.rawValue ?? "none") names=\(names.map(\.name).joined(separator: ",")) linkedFrom=\(from)")
            case "search":
                note(" search: " + ((try? await reader.search(text)) ?? []).map(\.page.displayTitle).joined(separator: " | "))
            case "answers":
                let turn = conversation?.turns.last, question = conversation?.turns.dropLast().last
                note(" answers: turns=\(conversation?.turns.count ?? 0) busy=\(conversation?.isAnswering == true ? 1 : 0) last=\(turn?.text.replacingOccurrences(of: "\n", with: "⏎") ?? "none") about=\(question?.about ?? "none") sources=\(turn?.sources.map(\.displayTitle).joined(separator: ",") ?? "") failure=\(turn?.failure ?? "none")")
            case "touch": changed()
            case "look":
                let art = [BlasPicture.lockup, BlasPicture.atlas, BlasPicture.journal, BlasPicture.slip].compactMap { $0 }.count
                note(" look: worn=\(ForkIdentity.wearsItsLook ? 1 : 0) \(BlasType.readout) art=\(art + (BlasPicture.clay == nil ? 0 : 1))")
            case "ask": app?.main?.blasPanel.conversation.ask(text)
            case "draft": note(" draft: \(conversation?.draft ?? "")")
            case "never": remember(.never, host: text)
            case "held":
                let held = BlasHeld.count, run = await reader.statementsRun, queries = run - Self.debugStatements
                Self.debugStatements = run
                note(" held: tabs=\(held["BlasBrowser"] ?? 0) surfaces=\(held["BlasSurface"] ?? 0) navigators=\(held["BlasNavigator"] ?? 0) conversations=\(held["BlasConversation"] ?? 0) queries=\(queries)")
            case "watchWindows": BlasHeld.watchWindows()
            case "windowsLeft": BlasHeld.closedWindows { note(" windows left: \($0)") }
            case "tabs": note(" tab: \(shown?.address.url ?? "none") title=\(shown?.title ?? "none") heading=\(shown?.heading ?? "")")
            default: note(": unknown step \(raw)")
            }
        }
    }
}

/// Stands in for a model (CRA_BLAS_FAKE_MODEL=1): says what it was given, and cites the first page of the evidence.
struct BlasFakeProvider: AssistantProvider {
    static let isOn = ProcessInfo.processInfo.environment["CRA_BLAS_FAKE_MODEL"] == "1"
    let room = 40_000
    func stream(_ request: AssistantRequest) -> AsyncThrowingStream<AssistantEvent, Error> {
        AsyncThrowingStream { out in
            let given = request.messages.last?.text ?? ""
            let cited = given.range(of: #"\[p\d+\]"#, options: .regularExpression).map { " " + given[$0] } ?? ""
            let asked = given.components(separatedBy: "\n").last ?? ""
            for word in "Asked **\(asked)** with\(given.contains("<page ") ? " a page" : "")\(given.contains("<selection>") ? " a selection" : "")\(given.contains("<memory>") ? " memory" : "").\(cited)".split(separator: " ") {
                out.yield(.text(word + " "))
            }
            out.finish()
        }
    }
}
