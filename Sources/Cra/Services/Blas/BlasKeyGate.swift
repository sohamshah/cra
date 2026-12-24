import AppKit
import CraCore

/// Holds the start until the key of the saved sign-ins can be read (SavedKeyGate), or the user decides.
@MainActor
enum BlasKeyGate {
    static func waitUntilOpen() {
        guard ForkIdentity.isRunning, SafeStorage.usesKeychain else { return }
        while true {
            let (status, secret) = SafeStorage.readSecret()
            let gate = SavedKeyGate(usesKeychain: true, status: status, hasSecret: secret != nil)
            guard gate != .open else { return }
            CraLog.note("blas: the key of the saved sign-ins is \(gate) (\(status))")
            let alert = NSAlert()
            alert.alertStyle = .warning
            if gate == .refused {
                alert.messageText = "Blas needs the key to your saved sign-ins"
                alert.informativeText = "Your sign-ins and passwords are encrypted with a key in your Keychain, and macOS didn't hand it out. It asks once after each new version of Blas. Enter your Mac password and choose Always Allow.\n\nNothing was changed."
                alert.addButton(withTitle: "Try Again")
            } else {
                alert.messageText = "The key to your saved sign-ins is gone"
                alert.informativeText = "They were encrypted with a key in your Keychain, and it isn't there any more. Restore the Keychain item “\(SafeStorage.service)” to keep them. If you go on without it, you have to sign in to your sites again."
                alert.addButton(withTitle: "Quit")
            }
            alert.addButton(withTitle: gate == .refused ? "Quit" : "Go On Without Them")
            NSApp.activate(ignoringOtherApps: true)
            let first = alert.runModal() == .alertFirstButtonReturn
            switch (gate, first) {
            case (.refused, true): continue
            case (.missing, false): return
            default: exit(0)
            }
        }
    }
}
