import Foundation
import MemexKit

/// The `memex` command: the graph from a terminal, a script or another assistant. Reading needs no running browser.
public enum Command {
    static let help = """
        memex: the pages you have visited, from the command line.

          memex search <words>            pages by words and meaning; site: kind: since: before: about: is: filter
          memex page <id or address>      what a page said, with your notes
          memex related <id or address>   pages that belong with it
          memex day [2026-03-14]          a day's trails (today, yesterday or a date)
          memex name <name>               a person, project, paper or topic in your reading
          memex searches                  what you searched the web for
          memex stats                     how much is remembered
          memex import <file.jsonl>       bring pages in, one JSON object a line (url, title, first_seen, last_seen, visits, folder…)
          memex link                      find names and meanings for pages that wait for it
          memex fetch [100]               read pages brought in with only their titles, asking their sites without cookies
          memex export <folder>           Markdown files that link to each other, for Obsidian
          memex backup <file>             a whole copy of the database
          memex rules                     apply memex-rules.json to what is already kept
          memex mcp                       serve the graph to an assistant over MCP (read-only)

          --data <folder>                 the data folder (default: \(defaultFolder().path))
          --json                          results as JSON (search, stats)
        """

    /// The browser's own folder; its name is one with `ForkIdentity.dataFolder` in the app.
    public static func defaultFolder() -> URL {
        if let set = ProcessInfo.processInfo.environment["CRA_DATA_DIR"], !set.isEmpty { return URL(fileURLWithPath: (set as NSString).expandingTildeInPath) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Memex", isDirectory: true)
    }

    struct Problem: Error { let text: String }

    public static func run(_ arguments: [String]) async -> Int32 {
        var words: [String] = [], folder = defaultFolder(), json = false
        var rest = arguments[...]
        while let next = rest.popFirst() {
            switch next {
            case "--data": if let path = rest.popFirst() { folder = URL(fileURLWithPath: (path as NSString).expandingTildeInPath) }
            case "--json": json = true
            case "-h", "--help": print(help); return 0
            default: words.append(next)
            }
        }
        guard let verb = words.first else { print(help); return 0 }
        do {
            try await run(verb, Array(words.dropFirst()), folder: folder, json: json)
            return 0
        } catch {
            FileHandle.standardError.write(Data("memex: \((error as? Problem)?.text ?? (error as? LocalizedError)?.errorDescription ?? "\(error)")\n".utf8))
            return 1
        }
    }

    private static func run(_ verb: String, _ words: [String], folder: URL, json: Bool) async throws {
        let paths = MemexPaths(folder: folder)
        func reader() throws -> MemexReader {
            guard FileManager.default.fileExists(atPath: paths.database.path) else { throw Problem(text: "nothing is remembered in \(folder.path) yet") }
            return try MemexReader(path: paths.database.path)
        }
        func store() throws -> MemexStore { try MemexStore(path: paths.database.path, rules: PrivacyRules.load(paths.rules)) }
        func one(_ what: String) throws -> String {
            guard !words.isEmpty else { throw Problem(text: "\(verb) needs \(what)") }
            return words.joined(separator: " ")
        }
        func say(_ tool: String, _ input: [String: Any]) async throws { print(try await MemoryTools(reader()).run(tool, input: input)) }

        switch verb {
        case "search":
            let query = try one("words to look for")
            guard json else { return try await say("search_memory", ["query": query, "limit": 20]) }
            let hits = try await reader().search(query, limit: 50)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            print(String(decoding: try encoder.encode(hits.map(\.page)), as: UTF8.self))
        case "page": try await say("read_page", ["id": one("an id or an address")])
        case "related": try await say("related_pages", ["id": one("an id or an address")])
        case "day": try await say("browsing_day", ["day": words.first ?? "today"])
        case "name": try await say("look_up_name", ["name": one("a name")])
        case "searches": try await say("recent_searches", [:])
        case "stats":
            let stats = try await reader().stats()
            if json {
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                print(String(decoding: try encoder.encode(stats), as: UTF8.self))
            } else {
                print("""
                    \(stats.pages) pages, \(stats.read) with their text (\(stats.words) words)
                    \(stats.visits) visits, \(Int(stats.seconds / 3600)) hours of reading
                    \(stats.entities) names on \(stats.mentions) mentions
                    \(stats.searches) searches, \(stats.notes) notes
                    \(stats.waitingToEmbed) pages waiting to be linked
                    \(ByteCountFormatter.string(fromByteCount: Int64(stats.bytes), countStyle: .file)) in \(paths.database.path)
                    """)
            }
        case "import":
            let file = URL(fileURLWithPath: (try one("a file") as NSString).expandingTildeInPath)
            let result = try await store().bring(file: file, from: "import")
            print("\(result.added) added, \(result.known) already known, \(result.searches) searches, \(result.keptOut) kept out by the rules, \(result.unreadable) unreadable")
        case "link":
            let store = try store(), embedder = Embedder()
            try await store.checkEmbedder()
            var done = 0
            while case let some = try await store.linkSome(batch: 200, embedder: embedder), some > 0 {
                done += some
                if isatty(2) == 1 { FileHandle.standardError.write(Data("\r\(done) pages".utf8)) }
            }
            FileHandle.standardError.write(Data("\n".utf8))
            try await store.tidy()
        case "fetch":
            let store = try store(), fetcher = PageFetcher(), most = Int(words.first ?? "") ?? 100
            var tried = 0, read = 0
            while tried < most, case let some = try await store.fillIn(min(24, most - tried), with: fetcher), some.tried > 0 {
                (tried, read) = (tried + some.tried, read + some.read)
                if isatty(2) == 1 { FileHandle.standardError.write(Data("\r\(tried) asked for, \(read) read".utf8)) }
            }
            print("\(read) of \(tried) pages read. Run “memex link” to join them to the rest.")
        case "export":
            let target = URL(fileURLWithPath: (try one("a folder") as NSString).expandingTildeInPath, isDirectory: true)
            let result = try await MarkdownExport.write(reader(), to: target)
            print("\(result.pages) pages, \(result.entities) names and \(result.days) days in \(target.path)")
        case "backup":
            let target = URL(fileURLWithPath: (try one("a file") as NSString).expandingTildeInPath)
            guard !FileManager.default.fileExists(atPath: target.path) else { throw Problem(text: "\(target.path) is already there") }
            try await store().copy(to: target)
            print(target.path)
        case "rules":
            let result = try await store().applyRules()
            print("\(result.forgotten) pages forgotten, the text of \(result.silenced) dropped")
        case "mcp": try await MCPServer(MemoryTools(reader())).serve()
        default: throw Problem(text: "there is no command \"\(verb)\"; memex --help lists them")
        }
    }
}
