import CraCore
import Foundation

/// Says what a tidy did, with a way back. Before, a run that found nothing ended like one that had failed: the button was gone.
@MainActor
enum BlasTidy {
    static func text(_ end: TidyTabsService.End) -> String {
        switch end {
        case .sorted(let tabs, let groups): "Sorted \(tabs) \(tabs == 1 ? "tab" : "tabs") into \(groups) \(groups == 1 ? "group" : "groups")"
        case .nothing: "No tabs here belong together"
        case .failed: "Could not sort your tabs"
        }
    }

    static func tell(_ end: TidyTabsService.End, space: UUID, store: SidebarStore, app: AppDelegate) {
        guard let window = app.mainWindows.first(where: { $0.focusedSpaceID == space && $0.window?.isVisible == true }) else { return }
        CraLog.note("blas: \(text(end))")
        let action: ShinyToast.Action? = switch end {
        case .sorted: .init(title: "Undo") { [weak store] in _ = store?.undoTidy() }
        case .failed: .init(title: "Try again") { [weak store] in if let store { TidyTabsService.shared.tidy(space, store: store) } }
        case .nothing: nil
        }
        window.showToast(text(end), action: action)
    }
}
