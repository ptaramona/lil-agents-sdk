import AppKit
import SwiftUI

class SetupWizardController {
    private var window: NSWindow?
    var onComplete: (() -> Void)?

    func show(isFirstRun: Bool = false) {
        let wizard = SetupWizardView(onSave: { [weak self] agents in
            ConfigManager.shared.save(agents)
            self?.window?.close()
            self?.onComplete?()
        })

        let hostingView = NSHostingView(rootView: wizard)
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 600),
            styleMask: isFirstRun ? [.titled] : [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        w.title = "Welcome to LilAgents"
        w.contentView = hostingView
        w.center()
        w.isReleasedWhenClosed = false
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }
}
