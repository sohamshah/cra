import Foundation

/// What a crash report takes from the recorder (SharingService): CraCore's CrashMemory decides whether it is
/// about the session that crashed.
extension CrashMemory {
    /// The last session's numbers, as its black box was moved aside at launch. Reads the disk: not on the main thread.
    static func lastSession() -> Session? {
        (try? Data(contentsOf: PerfFiles(folder: AppPaths.file("Perf")).previousBlackBox)).flatMap(Session.read)
    }

    static func thisLaunch() -> Date { Date().addingTimeInterval(-Perf.secondsSinceLaunch(Perf.now())) }
}
