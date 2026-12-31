import Foundation

/// How much memory Cra was using shortly before a crash, for the report that is sent. macOS's own report
/// doesn't say, so running out of memory looked like any other crash. The numbers are the last ones Cra's
/// performance recorder wrote in the session that crashed (`Perf/blackbox.previous.json`): megabytes for each
/// kind of process and how old they were, never a site, a tab or a time of day.
public struct CrashMemory: Equatable, Sendable {
    /// Megabytes by kind of process: Cra itself, and its page, GPU and utility helpers together.
    public var megabytes: [PerfProcessKind: Int]
    /// The recorder writes at most once a minute, and only when something moved: seconds from then to the crash.
    public var secondsBefore: Int

    /// The parts of a black box this needs, so a change to the rest of PerfReport can't lose the numbers.
    public struct Session: Decodable, Sendable {
        struct Info: Decodable, Sendable { var startedAt: Date }
        struct Group: Decodable, Sendable {
            var kind: String
            var footprintBytes: Int64
            var available: Bool
        }
        var generatedAt: Date
        var session: Info
        var processes: [Group]

        public static func read(_ data: Data) -> Session? { try? PerfReport.decoder.decode(Session.self, from: data) }
    }

    /// Cra's start as the recorder has it and as macOS has it differ by the time Cra took to get going.
    static let launchTolerance: TimeInterval = 120

    /// Nil unless `last` is the session that crashed, with numbers from before it did: no numbers are
    /// better than another session's. `thisLaunch` is when the Cra that asks started; a helper that crashed since
    /// then isn't the last session's.
    public static func of(crashBody body: [String: Any], last: Session?, thisLaunch: Date) -> CrashMemory? {
        guard let last, let crashed = date(body["captureTime"]), crashed < thisLaunch,
              last.session.startedAt.isAtOrBefore(crashed), last.generatedAt.isAtOrBefore(crashed) else { return nil }
        if body["procName"] as? String == "Cra" {
            guard let launched = date(body["procLaunch"]),
                  abs(launched.timeIntervalSince(last.session.startedAt)) <= launchTolerance else { return nil }
        }
        var megabytes: [PerfProcessKind: Int] = [:]
        for g in last.processes where g.available && g.footprintBytes > 0 {
            guard let kind = PerfProcessKind(rawValue: g.kind), kind != .other else { continue }
            megabytes[kind, default: 0] += Int(g.footprintBytes >> 20)
        }
        guard megabytes[.browser] != nil else { return nil }
        return CrashMemory(megabytes: megabytes, secondsBefore: Int(crashed.timeIntervalSince(last.generatedAt)))
    }

    /// As it goes in the report's `craMemory`.
    var json: [String: Int] {
        var out = ["secondsBefore": secondsBefore]
        for (kind, mb) in megabytes {
            switch kind {
            case .browser: out["craMB"] = mb
            case .renderer: out["pagesMB"] = mb
            case .gpu: out["gpuMB"] = mb
            case .utility: out["utilityMB"] = mb
            case .other: break
            }
        }
        return out
    }

    /// "2026-11-10 12:00:00.0000 +0100", as macOS writes times in an .ips.
    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSS Z"
        return f.date(from: text)
    }
}
