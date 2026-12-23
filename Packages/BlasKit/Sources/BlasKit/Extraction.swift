import Foundation
import NaturalLanguage

/// Who and what a page is about, without a model: its address, its own metadata, then the names and phrases in its words.
public enum Extraction {
    public struct Source: Sendable {
        public var address: String
        public var kind: PageKind
        public var title: String
        public var about: String
        public var author: String
        public var tags: [String]
        public var body: String
        public init(address: String, kind: PageKind, title: String, about: String = "", author: String = "", tags: [String] = [], body: String = "") {
            (self.address, self.kind, self.title, self.about, self.author, self.tags, self.body) = (address, kind, title, about, author, tags, body)
        }
    }

    public static func mentions(_ source: Source) -> [EntityMention] {
        // A list of results or a mailbox names whatever it lists.
        guard source.kind != .search, source.kind != .mail else { return [] }
        var all = fromAddress(source)
        all += fromMetadata(source)
        if source.kind != .home { all += fromWords(source) }
        var best: [String: EntityMention] = [:]
        for mention in all {
            let id = "\(mention.kind.rawValue)|\(mention.key)"
            if let known = best[id], known.weight >= mention.weight { continue }
            best[id] = mention
        }
        // One name is one thing: "Anthropic" read as a place in one sentence and an organization in another is what it
        // was read as most.
        var byName: [String: EntityMention] = [:]
        for mention in best.values {
            if let other = byName[mention.key], other.weight > mention.weight || other.weight == mention.weight && other.kind.rawValue < mention.kind.rawValue { continue }
            byName[mention.key] = mention
        }
        return byName.values.sorted { ($0.weight, $1.key) > ($1.weight, $0.key) }.prefix(24).map { $0 }
    }

    // MARK: The address

    private static let codePages: Set<String> = [
        "orgs", "settings", "topics", "search", "notifications", "features", "marketplace", "explore", "sponsors", "login", "join", "about",
        "pricing", "enterprise", "collections", "trending", "new", "organizations", "issues", "pulls", "codespaces", "account", "apps", "stars",
        "models", "datasets", "spaces", "docs", "blog", "papers", "tasks", "learn", "chat", "posts", "inference", "users", "groups", "dashboard",
    ]

    static func fromAddress(_ source: Source) -> [EntityMention] {
        guard let url = URLComponents(string: source.address), var host = url.host?.lowercased() else { return [] }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let parts = url.path.split(separator: "/").map(String.init)
        func mention(_ kind: EntityKind, _ name: String, identity: String? = nil) -> [EntityMention] {
            [EntityMention(kind, name, weight: 1, how: "address", identity: identity)]
        }
        switch host {
        case "github.com", "gitlab.com", "huggingface.co":
            if parts.first == "topics", parts.count == 2 { return mention(.topic, parts[1].replacingOccurrences(of: "-", with: " ")) }
            if parts.first == "papers", parts.count == 2 { return paper(parts[1], title: source.title) }
            var parts = parts
            if host == "huggingface.co", let first = parts.first, ["datasets", "spaces"].contains(first) { parts.removeFirst() }
            guard parts.count >= 2, !codePages.contains(parts[0].lowercased()) else { return [] }
            let name = "\(parts[0])/\(parts[1].replacingOccurrences(of: ".git", with: ""))"
            return mention(.project, name, identity: "\(host)/\(name.lowercased())")
        case "arxiv.org", "alphaxiv.org", "export.arxiv.org", "ar5iv.org":
            guard parts.count >= 2 else { return [] }
            return paper(parts[1], title: source.title)
        case "pypi.org" where parts.count >= 2 && parts[0] == "project": return mention(.project, parts[1], identity: "pypi/\(parts[1].lowercased())")
        case "npmjs.com" where parts.count >= 2 && parts[0] == "package":
            let name = parts.dropFirst().prefix(parts[1].hasPrefix("@") ? 2 : 1).joined(separator: "/")
            return mention(.project, name, identity: "npm/\(name.lowercased())")
        case "x.com", "twitter.com":
            guard let handle = parts.first, handle.range(of: #"^\w{1,15}$"#, options: .regularExpression) != nil, !["home", "explore", "i", "search", "settings", "messages", "notifications", "compose", "intent", "hashtag"].contains(handle.lowercased())
            else { return [] }
            return mention(.person, "@\(handle)")
        case "linkedin.com" where parts.count >= 2 && parts[0] == "in":
            let name = source.title.components(separatedBy: " | ").first?.components(separatedBy: " - ").first ?? ""
            return looksLikePerson(name) ? mention(.person, name) : []
        case "linkedin.com" where parts.count >= 2 && parts[0] == "company":
            let name = source.title.components(separatedBy: " | ").first?.components(separatedBy: ": ").first ?? ""
            return name.isEmpty || name == "LinkedIn" ? [] : mention(.organization, name)
        case "reddit.com", "old.reddit.com":
            return parts.count >= 2 && parts[0] == "r" ? mention(.topic, "r/\(parts[1])") : []
        case _ where host.hasSuffix("wikipedia.org") && parts.count == 2 && parts[0] == "wiki" && !parts[1].contains(":"):
            let name = parts[1].replacingOccurrences(of: "_", with: " ")
            return mention(.topic, name.replacingOccurrences(of: #" \([^)]*\)$"#, with: "", options: .regularExpression))
        default: return []
        }
    }

    /// One paper, whether its abstract, its PDF or somebody's reading page is open.
    static func paper(_ raw: String, title: String) -> [EntityMention] {
        guard let range = raw.range(of: #"^\d{4}\.\d{4,5}"#, options: .regularExpression) else { return [] }
        let number = String(raw[range])
        var name = title.replacingOccurrences(of: #"^\[[^\]]*\]\s*"#, with: "", options: .regularExpression)
        for tail in [" | alphaXiv", " - arXiv", " | arXiv", " - Hugging Face", ".pdf"] where name.hasSuffix(tail) { name.removeLast(tail.count) }
        name = name.replacingOccurrences(of: "Paper page - ", with: "")
        if name.isEmpty || name.contains(number) || name.lowercased().hasPrefix("arxiv") { name = "arXiv:\(number)" }
        return [EntityMention(.paper, name, weight: name.hasPrefix("arXiv:") ? 0.9 : 1, how: "address", identity: "arxiv:\(number)")]
    }

    // MARK: The page's own metadata

    static func fromMetadata(_ source: Source) -> [EntityMention] {
        var found: [EntityMention] = []
        for author in source.author.components(separatedBy: CharacterSet(charactersIn: ",;&")).flatMap({ $0.components(separatedBy: " and ") }).prefix(8) {
            let name = author.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: #"^[Bb]y\s+"#, with: "", options: .regularExpression)
            if looksLikePerson(name) { found.append(.init(.person, name, weight: 0.9, how: "metadata")) }
        }
        for tag in source.tags.prefix(8) {
            let name = tag.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "#")))
            guard (2...40).contains(name.count), name.split(separator: " ").count <= 4, name.contains(where: \.isLetter), !junk.contains(name.lowercased()) else { continue }
            found.append(.init(.topic, name, weight: 0.7, how: "metadata"))
        }
        return found
    }

    static func looksLikePerson(_ name: String) -> Bool {
        let words = name.split(separator: " ")
        guard (2...4).contains(words.count), name.count <= 48, !name.contains(where: { $0.isNumber || "@/|_:".contains($0) }) else { return false }
        return words.allSatisfy { $0.first?.isUppercase == true || ["de", "van", "von", "der", "den", "la", "da", "di", "bin", "al"].contains($0.lowercased()) }
    }

    // MARK: Its words

    static let junk: Set<String> = Set([
        "sign in", "log in", "sign up", "login", "cookie", "cookies", "cookie policy", "privacy policy", "terms", "terms of service", "menu", "home",
        "search", "share", "skip", "subscribe", "newsletter", "javascript", "loading", "contact", "about", "help", "settings", "read more", "next",
        "previous", "copyright", "all rights reserved", "advertisement", "comments", "reply", "download", "language", "english", "untitled", "page",
        "website", "web", "article", "blog", "post", "news", "today", "yesterday", "minutes", "hours", "days", "times", "people", "things", "way",
        "time", "year", "years", "day", "week", "month", "part", "lot", "example", "number", "use", "work", "case", "end", "new", "none", "error",
        "link", "links", "content", "main content", "image", "images", "video", "view", "views", "likes", "table", "figure", "section", "author",
        "authors", "abstract", "introduction", "conclusion", "references", "code", "file", "files", "issue", "issues", "pull requests", "actions",
        "projects", "insights", "readme", "license", "star", "stars", "fork", "forks", "branches", "tags", "commits", "message", "messages", "name",
        "email", "password", "account", "user", "users", "something", "anything", "everything", "thing", "someone", "question", "answer", "text",
        "search results", "hotel search results", "google accounts", "room availability", "view article", "api", "apis", "hub", "launch hn", "show hn",
        "ask hn", "job application", "dashboard", "overview", "getting started", "blog post", "paper page", "verification", "just a moment",
    ].map(EntityMention.key))

    /// Names the system's tagger has never met and takes for places or people.
    static let known: [String: EntityKind] = {
        let names: [EntityKind: [String]] = [
            .organization: ["OpenAI", "Anthropic", "Google DeepMind", "DeepMind", "Mistral", "Mistral AI", "Cohere", "Hugging Face", "Vercel", "Supabase", "Cloudflare",
                            "Nvidia", "Perplexity", "xAI", "DeepSeek", "Databricks", "Snowflake", "Stripe", "Notion", "Figma", "Linear", "Replit", "LangChain", "Together AI",
                            "Fireworks AI", "Groq", "Cerebras", "Prime Intellect", "Browserbase", "Meta AI", "Ai2", "Y Combinator", "Modal", "Pinecone"],
            .product: ["Claude", "Claude Code", "ChatGPT", "GPT", "Gemini", "Google Gemini", "Codex", "Cursor", "Copilot", "GitHub Copilot", "Llama", "Qwen", "Kimi", "Grok",
                       "Midjourney", "Stable Diffusion", "Kubernetes", "Docker", "Postgres", "PostgreSQL", "Redis", "SQLite", "PyTorch", "TensorFlow", "vLLM", "Ollama",
                       "Slack", "Obsidian", "TypeScript", "JavaScript", "Python", "Rust", "Swift", "React", "Next.js", "Playwright", "Gemma", "Hermes", "Opus", "Sonnet"],
            .topic: ["RAG", "LLM", "LLMs", "RLHF", "DPO", "GRPO", "PPO", "MCP", "Model Context Protocol", "MoE", "AGI", "AI", "ML", "NLP", "GPU", "GPUs", "RL", "SFT", "LoRA", "KV cache"],
        ]
        return names.reduce(into: [:]) { made, entry in for name in entry.value { made[EntityMention.key(name)] = entry.key } }
    }()

    /// How much of a page is read for names: past it a page repeats itself.
    static let readLength = 16_000

    static func fromWords(_ source: Source) -> [EntityMention] {
        let title = source.title
        let text = title + ".\n" + source.about + ".\n" + String(source.body.prefix(readLength))
        guard text.count > 12 else { return [] }
        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass])
        tagger.string = text
        let options: NLTagger.Options = [.omitWhitespace, .joinNames]
        var names: [String: (kind: EntityKind, name: String, count: Int)] = [:]
        var phrases: [String: (name: String, count: Int, words: Int)] = [:]
        var run: [(text: String, tag: NLTag)] = []

        func endRun() {
            defer { run.removeAll() }
            // Adjectives lead and a noun ends it: "sparse attention", not "sparse".
            while let last = run.last, last.tag != .noun { run.removeLast() }
            guard !run.isEmpty else { return }
            let words = run.suffix(3).map(\.text)
            guard words.count > 1 || words[0].count > 3 else { return }
            let name = words.joined(separator: " ")
            let key = EntityMention.key(name)
            guard key.count <= 44, !junk.contains(key) else { return }
            phrases[key, default: (name, 0, words.count)].count += 1
        }

        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameTypeOrLexicalClass, options: options) { tag, range in
            let word = String(text[range])
            switch tag {
            case .personalName?, .organizationName?, .placeName?:
                endRun()
                let name = word.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
                let key = EntityMention.key(name)
                guard (2...60).contains(name.count), !name.contains("\n"), name.first?.isUppercase == true || name.first?.isNumber == true, !junk.contains(key) else { break }
                let kind: EntityKind = known[key] ?? (tag == .personalName ? .person : tag == .organizationName ? .organization : .place)
                // A lone first name is anybody.
                if kind == .person, !name.contains(" ") { break }
                names["\(kind.rawValue)|\(key)", default: (kind, name, 0)].count += 1
            case .noun?, .adjective?:
                let clean = word.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } && word.count > 1
                if clean, !Embedder.common.contains(word.lowercased()) { run.append((word, tag!)) } else { endRun() }
            default: endRun()
            }
            return true
        }
        endRun()

        let titleKey = EntityMention.key(title)
        // A title alone, every word of it capitalized, reads as names to the tagger: "Claude Code" becomes a person.
        let prose = source.body.count > 200
        var found: [EntityMention] = []
        for (kind, name, count) in names.values {
            let named = titleKey.contains(EntityMention.key(name))
            guard prose ? count > 1 || named && kind != .person : kind != .person && named, name.count > 2 || count > 2 else { continue }
            found.append(.init(kind, name, weight: min(0.85, 0.25 + 0.12 * log2(Double(count) + 1) + (named ? 0.3 : 0)), how: "words"))
        }
        found = found.sorted { $0.weight > $1.weight }.prefix(12).map { $0 }
        let scored = phrases.compactMap { key, phrase -> EntityMention? in
            let named = titleKey.contains(key)
            // Said once in passing isn't what a page is about; a single common word needs saying often.
            guard phrase.words > 1 ? phrase.count > 1 || named : phrase.count > 3 || named && phrase.count > 1 else { return nil }
            let weight = 0.15 + 0.1 * log2(Double(phrase.count) + 1) + (named ? 0.25 : 0) + (phrase.words > 1 ? 0.1 : 0)
            return EntityMention(known[key] ?? .topic, phrase.name, weight: min(0.65, weight), how: "words")
        }
        found += scored.sorted { ($0.weight, $1.key) > ($1.weight, $0.key) }.prefix(8)
        return found
    }
}

/// A page in pieces small enough to be found and quoted on their own.
public enum Passages {
    static let length = 900, most = 80

    public static func split(_ text: String) -> [String] {
        var pieces: [String] = [], current = ""
        func end() {
            let piece = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if piece.count > 40 { pieces.append(piece) }
            current = ""
        }
        for paragraph in text.split(whereSeparator: \.isNewline) {
            var rest = Substring(paragraph.trimmingCharacters(in: .whitespaces))
            if current.count + rest.count > length { end() }
            while rest.count > length {
                let window = rest.prefix(length)
                let cut = window.lastIndex(where: { ".!?。".contains($0) }).map { rest.index(after: $0) }
                    ?? window.lastIndex(of: " ") ?? window.endIndex
                pieces.append(rest[..<cut].trimmingCharacters(in: .whitespaces))
                rest = rest[cut...].drop(while: \.isWhitespace)
                if pieces.count >= most { return pieces }
            }
            if !rest.isEmpty { current += (current.isEmpty ? "" : "\n") + rest }
            if pieces.count >= most { return pieces }
        }
        end()
        return pieces
    }
}
