import Foundation

public struct AssistantMessage: Codable, Sendable, Equatable {
    public enum Role: String, Codable, Sendable { case user, assistant }
    public var role: Role
    public var text: String
    public init(_ role: Role, _ text: String) { (self.role, self.text) = (role, text) }
}

public struct AssistantRequest: Sendable {
    public var system: String
    public var messages: [AssistantMessage]
    /// Whether it may look things up in the graph while answering.
    public var memory: Bool
    public init(system: String, messages: [AssistantMessage], memory: Bool) { (self.system, self.messages, self.memory) = (system, messages, memory) }
}

public enum AssistantEvent: Sendable, Equatable {
    case text(String)
    case thinking
    /// It is looking something up: the tool and what it asked for.
    case tool(String, String)
    /// What went before was withdrawn (another model answers instead): start the answer again.
    case restart
}

public enum AssistantError: Error, LocalizedError, Equatable {
    case notInstalled, signedOut(String), refused, tooLong, failed(String), noKey

    public var errorDescription: String? {
        switch self {
        case .notInstalled: "Claude Code isn't installed. Install it, or choose another model in Memex settings."
        case .signedOut(let detail): "Claude Code isn't signed in. Run claude in Terminal and sign in. \(detail)"
        case .refused: "The model declined to answer this."
        case .tooLong: "The answer was cut off: it reached the length limit."
        case .failed(let message): message
        case .noKey: "No API key is saved. Add one in Memex settings."
        }
    }
}

public protocol AssistantProvider: Sendable {
    /// Characters of page text and evidence it can take in.
    var room: Int { get }
    func stream(_ request: AssistantRequest) -> AsyncThrowingStream<AssistantEvent, Error>
}

extension AssistantProvider {
    /// The whole answer at once.
    public func answer(_ request: AssistantRequest) async throws -> String {
        var text = ""
        for try await event in stream(request) {
            switch event {
            case .text(let more): text += more
            case .restart: text = ""
            default: break
            }
        }
        return text
    }
}

/// Builds one message from the Messages API's stream, whether the API sent it or Claude Code passed it on. Blocks are
/// kept whole, thinking and its signature included: a tool loop has to send them back unchanged.
struct MessageStream {
    private(set) var blocks: [Int: [String: Any]] = [:]
    private var inputs: [Int: String] = [:]
    private(set) var stopReason: String?

    var content: [[String: Any]] { blocks.keys.sorted().compactMap { blocks[$0] } }
    var text: String { content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined() }

    mutating func take(_ event: [String: Any]) throws -> [AssistantEvent] {
        let index = event["index"] as? Int ?? 0
        switch event["type"] as? String {
        case "message_start":
            (blocks, inputs, stopReason) = ([:], [:], nil)
        case "content_block_start":
            guard let block = event["content_block"] as? [String: Any] else { break }
            blocks[index] = block
            switch block["type"] as? String {
            case "thinking", "redacted_thinking": return [.thinking]
            case "text": if let text = block["text"] as? String, !text.isEmpty { return [.text(text)] }
            default: break
            }
        case "content_block_delta":
            guard let delta = event["delta"] as? [String: Any] else { break }
            func append(_ key: String, _ more: Any?) {
                let before = blocks[index]?[key] as? String ?? ""
                blocks[index]?[key] = before + (more as? String ?? "")
            }
            switch delta["type"] as? String {
            case "text_delta":
                append("text", delta["text"])
                return [.text(delta["text"] as? String ?? "")]
            case "thinking_delta": append("thinking", delta["thinking"]); return [.thinking]
            case "signature_delta": append("signature", delta["signature"])
            case "input_json_delta": inputs[index, default: ""] += delta["partial_json"] as? String ?? ""
            default: break
            }
        case "content_block_stop":
            if let raw = inputs[index], blocks[index]?["type"] as? String == "tool_use" {
                // nil marks input that didn't parse; the loop answers it with an error rather than guessing.
                blocks[index]?["input"] = raw.isEmpty ? [String: Any]() : (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] ?? ["": "unreadable"]
            }
        case "message_delta":
            stopReason = (event["delta"] as? [String: Any])?["stop_reason"] as? String ?? stopReason
        case "error":
            let message = (event["error"] as? [String: Any])?["message"] as? String
            throw AssistantError.failed(message ?? "The model stopped with an error.")
        default: break
        }
        return []
    }

    var toolUses: [(id: String, name: String, input: [String: Any]?)] {
        content.compactMap { block in
            guard block["type"] as? String == "tool_use", let id = block["id"] as? String, let name = block["name"] as? String else { return nil }
            let input = block["input"] as? [String: Any]
            return (id, name, input?[""] == nil ? input ?? [:] : nil)
        }
    }

    static func detail(_ input: [String: Any]) -> String { (input["query"] ?? input["name"] ?? input["id"] ?? input["day"]).map { "\($0)" } ?? "" }
}

/// The user's own Claude Code, on their own plan: no key to keep. It runs with no tools but the graph's.
public struct ClaudeCodeProvider: AssistantProvider {
    public var executable: URL
    public var model: String?
    public var effort: String?
    /// The `memex` command and the data folder, for the lookups.
    public var memexCommand: URL?
    public var dataFolder: URL?
    public var room: Int { 160_000 }

    public init(executable: URL, model: String? = nil, effort: String? = nil, memexCommand: URL? = nil, dataFolder: URL? = nil) {
        (self.executable, self.model, self.effort, self.memexCommand, self.dataFolder) = (executable, model, effort, memexCommand, dataFolder)
    }

    /// Where its installers put it. A browser opened from the Dock has no shell PATH to search.
    public static func find(home: String = NSHomeDirectory()) -> URL? {
        ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.npm-global/bin/claude", "\(home)/.bun/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    func arguments(_ request: AssistantRequest) -> [String] {
        var list = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--tools", "", "--strict-mcp-config",
                    "--setting-sources", "", "--no-session-persistence", "--system-prompt", request.system]
        if let model, !model.isEmpty { list += ["--model", model] }
        if let effort, !effort.isEmpty { list += ["--effort", effort] }
        if request.memory, let memexCommand, let dataFolder {
            let config: [String: Any] = ["mcpServers": ["memex": ["command": memexCommand.path, "args": ["mcp", "--data", dataFolder.path]]]]
            if let data = try? JSONSerialization.data(withJSONObject: config) {
                list += ["--mcp-config", String(decoding: data, as: UTF8.self), "--allowedTools", MemoryTools.all.map { "mcp__memex__\($0.name)" }.joined(separator: ",")]
            }
        }
        return list
    }

    static func prompt(_ messages: [AssistantMessage]) -> String {
        guard messages.count > 1, let last = messages.last else { return messages.first?.text ?? "" }
        let before = messages.dropLast().map { "<\($0.role.rawValue)>\n\($0.text)\n</\($0.role.rawValue)>" }.joined(separator: "\n")
        return "<conversation_so_far>\n\(before)\n</conversation_so_far>\n\n\(last.text)"
    }

    public func stream(_ request: AssistantRequest) -> AsyncThrowingStream<AssistantEvent, Error> {
        AsyncThrowingStream { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments(request)
            // Away from any project: its folder is somewhere with nothing in it.
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("memex-assistant", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            process.currentDirectoryURL = folder
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "\(executable.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            for name in ["CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "CLAUDE_CODE_SSE_PORT"] { environment[name] = nil }
            process.environment = environment
            let input = Pipe(), output = Pipe(), errors = Pipe()
            (process.standardInput, process.standardOutput, process.standardError) = (input, output, errors)
            let task = Task.detached {
                do {
                    try process.run()
                    let prompt = Data(Self.prompt(request.messages).utf8)
                    // Written beside the reading: a long prompt fills the pipe before the first line comes back.
                    let writing = Task.detached { try? input.fileHandleForWriting.write(contentsOf: prompt); try? input.fileHandleForWriting.close() }
                    let complaint = Task.detached { errors.fileHandleForReading.readDataToEndOfFile() }
                    var message = MessageStream(), finished = false, said = false
                    for try await line in output.fileHandleForReading.bytes.lines {
                        guard let object = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { continue }
                        switch object["type"] as? String {
                        case "stream_event":
                            guard let event = object["event"] as? [String: Any] else { break }
                            // Words before a lookup and after it are two paragraphs.
                            if event["type"] as? String == "message_start", said { continuation.yield(.text("\n\n")); said = false }
                            for made in try message.take(event) { if case .text = made { said = true }; continuation.yield(made) }
                            if event["type"] as? String == "content_block_stop" {
                                let index = event["index"] as? Int ?? 0
                                if let block = message.blocks[index], block["type"] as? String == "tool_use", let name = block["name"] as? String {
                                    continuation.yield(.tool(name.replacingOccurrences(of: "mcp__memex__", with: ""), MessageStream.detail(block["input"] as? [String: Any] ?? [:])))
                                }
                            }
                        case "result":
                            finished = true
                            if object["is_error"] as? Bool == true {
                                let text = object["result"] as? String ?? (object["errors"] as? [String])?.first ?? "Claude Code stopped with an error."
                                throw text.localizedCaseInsensitiveContains("login") || text.localizedCaseInsensitiveContains("api key") ? AssistantError.signedOut(text) : AssistantError.failed(text)
                            }
                            if message.stopReason == "refusal" { throw AssistantError.refused }
                        default: break
                        }
                    }
                    await writing.value
                    process.waitUntilExit()
                    if !finished {
                        let text = String(decoding: await complaint.value, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                        throw AssistantError.failed(text.isEmpty ? "Claude Code stopped before it answered." : String(text.suffix(400)))
                    }
                    continuation.finish()
                } catch {
                    if process.isRunning { process.terminate() }
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason { task.cancel(); if process.isRunning { process.terminate() } }
            }
        }
    }
}

/// The Claude API with the user's own key.
public struct ClaudeAPIProvider: AssistantProvider {
    public static let defaultModel = "claude-opus-5-6"
    public static let models = ["claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5", "claude-fable-5-2"]

    var key: String
    var model: String
    var effort: String
    var tools: MemoryTools?
    var endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    var session: URLSession = .shared
    public var room: Int { 300_000 }
    static let mostTurns = 12

    public init(key: String, model: String = Self.defaultModel, effort: String = "medium", tools: MemoryTools? = nil) {
        (self.key, self.model, self.effort, self.tools) = (key, model, effort, tools)
    }

    /// Whether the API can hand a declined request to another model by itself.
    static func hasFallback(_ model: String) -> Bool { !model.contains("haiku") }

    func body(system: String, messages: [[String: Any]], memory: Bool) -> [String: Any] {
        var body: [String: Any] = [
            "model": model, "max_tokens": 32_000, "stream": true, "system": system, "messages": messages,
            "output_config": ["effort": effort], "cache_control": ["type": "ephemeral"],
        ]
        if Self.hasFallback(model) { body["fallbacks"] = "default" }
        if memory, tools != nil {
            body["tools"] = MemoryTools.all.map { ["name": $0.name, "description": $0.about, "input_schema": $0.schemaObject, "eager_input_streaming": true] as [String: Any] }
        }
        return body
    }

    func urlRequest(_ body: [String: Any]) throws -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 600)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        if Self.hasFallback(model) { request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private func open(_ request: URLRequest) async throws -> URLSession.AsyncBytes {
        for attempt in 0... {
            let (bytes, response) = try await session.bytes(for: request)
            let http = response as? HTTPURLResponse, status = http?.statusCode ?? 0
            if status == 200 { return bytes }
            var data = Data()
            for try await byte in bytes { data.append(byte); if data.count > 20_000 { break } }
            let message = (((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? [String: Any])?["message"] as? String
            guard [408, 409, 429, 500, 502, 503, 504, 529].contains(status), attempt < 3 else {
                throw AssistantError.failed(status == 401 ? "The API key wasn't accepted." : message ?? "The Claude API answered \(status).")
            }
            let wait = http?.value(forHTTPHeaderField: "retry-after").flatMap(Double.init) ?? pow(2, Double(attempt))
            try await Task.sleep(nanoseconds: UInt64(min(30, wait) * 1e9))
        }
        throw AssistantError.failed("The Claude API didn't answer.")
    }

    public func stream(_ request: AssistantRequest) -> AsyncThrowingStream<AssistantEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard !key.isEmpty else { throw AssistantError.noKey }
                    var messages: [[String: Any]] = request.messages.map { ["role": $0.role.rawValue, "content": $0.text] }
                    for _ in 0..<Self.mostTurns {
                        var message = MessageStream()
                        let bytes = try await open(urlRequest(body(system: request.system, messages: messages, memory: request.memory)))
                        for try await line in bytes.lines where line.hasPrefix("data:") {
                            guard let event = (try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8))) as? [String: Any] else { continue }
                            for made in try message.take(event) { continuation.yield(made) }
                        }
                        switch message.stopReason {
                        case "end_turn", "stop_sequence": continuation.finish(); return
                        case "refusal": throw AssistantError.refused
                        case "max_tokens", "model_context_window_exceeded": throw AssistantError.tooLong
                        case "pause_turn": messages.append(["role": "assistant", "content": message.content])
                        case "tool_use":
                            messages.append(["role": "assistant", "content": message.content])
                            var results: [[String: Any]] = []
                            for use in message.toolUses {
                                var result: [String: Any] = ["type": "tool_result", "tool_use_id": use.id]
                                if let input = use.input, let tools {
                                    continuation.yield(.tool(use.name, MessageStream.detail(input)))
                                    do { result["content"] = try await tools.run(use.name, input: input) } catch {
                                        result["content"] = error.localizedDescription
                                        result["is_error"] = true
                                    }
                                } else {
                                    result["content"] = "The input wasn't valid JSON. Send it again."
                                    result["is_error"] = true
                                }
                                results.append(result)
                            }
                            messages.append(["role": "user", "content": results])
                            if !message.text.isEmpty { continuation.yield(.text("\n\n")) }
                        case nil: throw AssistantError.failed("The connection ended before the answer did.")
                        case let other?: throw AssistantError.failed("The model stopped: \(other).")
                        }
                    }
                    throw AssistantError.failed("It kept looking things up without answering.")
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Any server that speaks the OpenAI chat format: Ollama and LM Studio on this Mac, or one elsewhere.
public struct ChatServerProvider: AssistantProvider {
    var base: URL
    var model: String
    var key: String
    var session: URLSession = .shared
    public var room: Int { 40_000 }

    public init(base: URL, model: String, key: String = "") { (self.base, self.model, self.key) = (base, model, key) }

    /// Whether what is asked stays on this Mac.
    public var isLocal: Bool { ["localhost", "127.0.0.1", "::1", "[::1]"].contains(base.host ?? "") }

    public func models() async throws -> [String] {
        var request = URLRequest(url: base.appendingPathComponent("models"), timeoutInterval: 4)
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "authorization") }
        let (data, _) = try await session.data(for: request)
        let list = ((try JSONSerialization.jsonObject(with: data)) as? [String: Any])?["data"] as? [[String: Any]] ?? []
        return list.compactMap { $0["id"] as? String }.sorted()
    }

    public func stream(_ request: AssistantRequest) -> AsyncThrowingStream<AssistantEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var http = URLRequest(url: base.appendingPathComponent("chat/completions"), timeoutInterval: 600)
                    http.httpMethod = "POST"
                    http.setValue("application/json", forHTTPHeaderField: "content-type")
                    if !key.isEmpty { http.setValue("Bearer \(key)", forHTTPHeaderField: "authorization") }
                    let messages = [["role": "system", "content": request.system]] + request.messages.map { ["role": $0.role.rawValue, "content": $0.text] }
                    http.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "stream": true, "messages": messages] as [String: Any])
                    let (bytes, response) = try await session.bytes(for: http)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else { throw AssistantError.failed("\(base.host ?? "The server") answered \(status) for \(model).") }
                    for try await line in bytes.lines where line.hasPrefix("data:") {
                        let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if data == "[DONE]" { break }
                        let object = (try? JSONSerialization.jsonObject(with: Data(data.utf8))) as? [String: Any]
                        let delta = (object?["choices"] as? [[String: Any]])?.first?["delta"] as? [String: Any]
                        if let text = delta?["content"] as? String, !text.isEmpty { continuation.yield(.text(text)) } else if delta?["reasoning_content"] != nil { continuation.yield(.thinking) }
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
