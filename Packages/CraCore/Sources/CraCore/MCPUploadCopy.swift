import Darwin
import Foundation

/// How big the files an agent uploads (`page_upload`) can be. Cra hands the page a private copy of each, so a file can't
/// change halfway through an upload. The limits were 16 MiB a file and 64 MiB a tab while every copy was written out
/// (discussion #2660: too little for Google Drive). A clone takes no time and no room, so they are 128 times that.
public enum MCPUploadLimits {
    public static let fileBytes: Int64 = 2 << 30
    public static let tabBytes: Int64 = 8 << 30
    /// What a written copy leaves free on the disk, unless the file is small.
    public static let reservedBytes: Int64 = 1 << 30
    public static let smallBytes: Int64 = 16 << 20

    /// Whether a file of `bytes` can be staged in a tab that holds `staged` already.
    public static func allows(bytes: Int64, staged: Int64) -> Bool {
        bytes >= 0 && bytes <= fileBytes && staged >= 0 && bytes <= tabBytes - staged
    }

    /// Whether a copy that can't be a clone fits on a disk with `free` bytes left (nil: unknown).
    public static func fits(bytes: Int64, free: Int64?) -> Bool {
        guard bytes > smallBytes, let free else { return true }
        return bytes <= free - reservedBytes
    }
}

/// The private copy of one file to upload: a clone where the disk can make one (APFS, same volume), else written out.
public enum MCPUploadCopy {
    public enum Way: Equatable, Sendable { case clone, written }
    public enum Failure: Error, Equatable { case create, read, write, changed, cancelled, diskFull }

    /// Copies the open file `source`, which had `size` bytes when it was allowed (`MCPUploadLimits`), to the new file
    /// `destination`, readable and writable by the user alone.
    /// `clones` false always writes, as for a file on another disk.
    public static func make(from source: Int32, size: Int64, to destination: String, clones: Bool = true,
                            isCancelled: () -> Bool = { false }) throws -> Way {
        var before = stat()
        guard fstat(source, &before) == 0 else { throw Failure.read }
        guard Int64(before.st_size) == size else { throw Failure.changed }
        if clones, fclonefileat(source, AT_FDCWD, destination, 0) == 0 {
            // A clone has the file's own flags and mode: a locked one could not be removed again.
            guard lchflags(destination, 0) == 0, chmod(destination, 0o600) == 0 else { throw Failure.create }
            var copy = stat()
            guard lstat(destination, &copy) == 0 else { throw Failure.read }
            guard copy.st_size == before.st_size else { throw Failure.changed }
            return .clone
        }
        let folder = URL(fileURLWithPath: destination).deletingLastPathComponent()
        let free = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity
        guard MCPUploadLimits.fits(bytes: Int64(before.st_size), free: free.map(Int64.init)) else { throw Failure.diskFull }
        let output = open(destination, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard output >= 0 else { throw Failure.create }
        defer { close(output) }
        var remaining = Int(before.st_size), buffer = [UInt8](repeating: 0, count: 1 << 18)
        while remaining > 0 {
            guard !isCancelled() else { throw Failure.cancelled }
            let count = read(source, &buffer, min(remaining, buffer.count))
            guard count > 0 else { throw Failure.changed }
            var offset = 0
            while offset < count {
                let written = buffer.withUnsafeBytes { write(output, $0.baseAddress!.advanced(by: offset), count - offset) }
                guard written > 0 else { throw errno == ENOSPC ? Failure.diskFull : Failure.write }
                offset += written
            }
            remaining -= count
        }
        var after = stat()
        guard fstat(source, &after) == 0, after.st_size == before.st_size,
              after.st_mtimespec.tv_sec == before.st_mtimespec.tv_sec,
              after.st_mtimespec.tv_nsec == before.st_mtimespec.tv_nsec else { throw Failure.changed }
        return .written
    }
}

/// Files an agent never hands to a page, whatever the page talked it into: keys and sign-ins, and Cra's own data.
public enum MCPUploadPlaces {
    /// In the home folder: a file, or a folder with everything in it.
    private static let refused = [
        ".ssh", ".gnupg", ".aws", "Library/Keychains",
        // Sign-ins command line tools keep.
        ".config/gh", ".config/hub", ".config/glab-cli", ".config/gcloud", ".config/op", ".config/git/credentials", ".azure", ".kube", ".docker/config.json",
        ".netrc", ".git-credentials", ".npmrc", ".yarnrc.yml", ".pypirc", ".cargo/credentials", ".cargo/credentials.toml", ".gem/credentials",
        ".pgpass", ".my.cnf", ".vault-token", ".terraform.d/credentials.tfrc.json", ".password-store",
        ".codex/auth.json", ".claude/.credentials.json", ".claude.json",
        // Other browsers: their cookies and saved passwords. Every one the import window lists is here (StoreTests).
        "Library/Cookies", "Library/Safari", "Library/Containers/com.apple.Safari",
    ] + ["Google/Chrome", "Google/Chrome Beta", "Google/Chrome Dev", "Google/Chrome Canary", "Chromium", "BraveSoftware", "Microsoft Edge",
         "Arc", "Dia", "Vivaldi", "com.operasoftware.Opera", "com.operasoftware.OperaGX", "Firefox", "zen", "LibreWolf", "Orion", "Crest",
         "com.ardia.browser", "com.phibrowser.Mac", "net.imput.helium", "Yab", "Fast"].map { "Library/Application Support/" + $0 }

    /// `exports`: the folders in Cra's data where the agent's own PDFs and downloads are saved, which it may pass on.
    public static func allows(_ path: String, home: String, dataFolders: [String], exports: [String]) -> Bool {
        let file = parts(path)
        guard !refused.contains(where: { file.starts(with: parts(home + "/" + $0)) }) else { return false }
        return !dataFolders.contains { file.starts(with: parts($0)) } || exports.contains {
            let folder = URL(fileURLWithPath: $0)
            return file.starts(with: parts(folder.deletingLastPathComponent().path) + [folder.lastPathComponent.lowercased()])
        }
    }

    /// Where an open file really is: a folder on its path can be swapped for a link between the check and the open.
    public static func allows(opened file: Int32, home: String, dataFolders: [String], exports: [String]) -> Bool {
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(file, F_GETPATH, &path) == 0 else { return false }
        return allows(String(cString: path), home: home, dataFolders: dataFolders, exports: exports)
    }

    /// The Mac's disks take upper and lower case as the same name.
    private static func parts(_ path: String) -> [String] {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().pathComponents
            .map { $0.precomposedStringWithCanonicalMapping.lowercased() }
    }
}
