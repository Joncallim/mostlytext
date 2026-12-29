import AppKit
import os

/// AppKit imports init() as nonfailing, but a panel service timeout can leave
/// us with a nil object. Casting after initialization lets Swift assume success.
/// Ask for the same Objective-C initializer through its failable contract.
@MainActor
@objc private protocol FilePanelInitializing: AnyObject {
    init?()
}

extension NSSavePanel: FilePanelInitializing {}

@MainActor
struct NativeFilePanels {
    var openType: NSOpenPanel.Type = NSOpenPanel.self
    var saveType: NSSavePanel.Type = NSSavePanel.self

    func makeOpenPanel() -> NSOpenPanel? {
        make(openType)
    }

    func makeSavePanel() -> NSSavePanel? {
        make(saveType)
    }

    private func make<Panel: FilePanelInitializing>(_ type: Panel.Type) -> Panel? {
        guard let panel = type.init() else {
            Logger(subsystem: "com.joncallim.MacDown2", category: "FilePanel")
                .error("The system could not create a file panel. The command was cancelled.")
            return nil
        }
        return panel
    }
}
