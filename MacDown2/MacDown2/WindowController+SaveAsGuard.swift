import FileCore
import Foundation

extension WindowController {
    /// Save As must not take over a file that another window has open.
    func installSaveAsGuard() {
        model.isOpenInAnotherWindow = { [weak self, weak coordinator] url in
            guard let coordinator else { return false }
            return coordinator.controllerForDocument(url: url, excluding: self) != nil
                || coordinator.isReservedForLaunch(url)
        }
    }
}

extension WindowCoordinator {
    /// Save As checks its destination before writing. Publishing a
    /// session afterwards is too late to protect the older file.
    func isReservedForLaunch(_ destination: URL) -> Bool {
        func matches(_ url: URL) -> Bool {
            PhysicalFileIdentity.matches(url, destination)
        }
        return admittingLaunchFiles.contains(where: matches)
            || launchSession?.tabs.contains { $0.fileURL.map(matches) == true } == true
            || deferredWelcomeFiles?.records.contains { $0.fileURL.map(matches) == true } == true
    }
}
