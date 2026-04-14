import SwiftUI
import AppKit

@main
struct LilAgentsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: LilAgentsController?
    var statusItem: NSStatusItem?
    var wizardController: SetupWizardController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        if ConfigManager.shared.needsSetup {
            NSApp.setActivationPolicy(.regular)
            wizardController = SetupWizardController()
            wizardController?.onComplete = { [weak self] in
                NSApp.setActivationPolicy(.accessory)
                self?.wizardController = nil
                self?.launchApp()
            }
            wizardController?.show(isFirstRun: true)
        } else {
            launchApp()
        }
    }

    private func launchApp() {
        controller = LilAgentsController()
        controller?.start()
        setupMenuBar()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.characters.forEach { $0.session?.terminate() }
    }

    // MARK: - Menu Bar

    func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem?.button {
            button.image = NSImage(named: "MenuBarIcon") ?? NSImage(systemSymbolName: "figure.walk", accessibilityDescription: "lil agents")
        }

        let menu = NSMenu()
        menu.delegate = self
        statusItem?.menu = menu
    }

    private func rebuildMenu() {
        guard let menu = statusItem?.menu else { return }
        menu.removeAllItems()

        // Individual character toggles (using display names)
        if let chars = controller?.characters {
            for (i, char) in chars.enumerated() {
                let name = char.displayName.isEmpty ? "Agent \(i + 1)" : char.displayName
                let item = NSMenuItem(title: name, action: #selector(toggleCharacter(_:)), keyEquivalent: i < 9 ? "\(i + 1)" : "")
                item.tag = i
                item.state = (char.window?.isVisible ?? false) ? .on : .off
                menu.addItem(item)
            }
        }

        menu.addItem(NSMenuItem.separator())

        let taskBoardItem = NSMenuItem(title: "Task Board", action: #selector(openTaskBoard), keyEquivalent: "t")
        menu.addItem(taskBoardItem)

        menu.addItem(NSMenuItem.separator())

        let soundItem = NSMenuItem(title: "Sounds", action: #selector(toggleSounds(_:)), keyEquivalent: "")
        soundItem.state = WalkerCharacter.soundsEnabled ? .on : .off
        menu.addItem(soundItem)

        let settingsItem = NSMenuItem(title: "Agent Settings", action: #selector(openAgentSettings), keyEquivalent: ",")
        menu.addItem(settingsItem)

        // Provider submenu
        let providerItem = NSMenuItem(title: "Provider", action: #selector(submenuPlaceholder), keyEquivalent: "")
        let providerMenu = NSMenu()
        for (i, provider) in AgentProvider.allCases.enumerated() {
            let item = NSMenuItem(title: provider.displayName, action: #selector(switchProvider(_:)), keyEquivalent: "")
            item.tag = i
            item.state = provider == AgentProvider.current ? .on : .off
            providerMenu.addItem(item)
        }
        providerItem.submenu = providerMenu
        menu.addItem(providerItem)

        // Theme submenu
        let themeItem = NSMenuItem(title: "Style", action: #selector(submenuPlaceholder), keyEquivalent: "")
        let themeMenu = NSMenu()
        for (i, theme) in PopoverTheme.allThemes.enumerated() {
            let item = NSMenuItem(title: theme.name, action: #selector(switchTheme(_:)), keyEquivalent: "")
            item.tag = i
            item.state = PopoverTheme.current.name == theme.name ? .on : .off
            themeMenu.addItem(item)
        }
        themeItem.submenu = themeMenu
        menu.addItem(themeItem)

        // Display submenu
        let displayItem = NSMenuItem(title: "Display", action: #selector(submenuPlaceholder), keyEquivalent: "")
        let displayMenu = NSMenu()
        let autoItem = NSMenuItem(title: "Auto (Main Display)", action: #selector(switchDisplay(_:)), keyEquivalent: "")
        autoItem.tag = -1
        autoItem.state = (controller?.pinnedScreenIndex ?? -1) == -1 ? .on : .off
        displayMenu.addItem(autoItem)
        displayMenu.addItem(NSMenuItem.separator())
        for (i, screen) in NSScreen.screens.enumerated() {
            let name = screen.localizedName
            let item = NSMenuItem(title: name, action: #selector(switchDisplay(_:)), keyEquivalent: "")
            item.tag = i
            item.state = controller?.pinnedScreenIndex == i ? .on : .off
            displayMenu.addItem(item)
        }
        displayItem.submenu = displayMenu
        menu.addItem(displayItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q")
        menu.addItem(quitItem)
    }

    // MARK: - Menu Actions

    @objc func toggleCharacter(_ sender: NSMenuItem) {
        guard let chars = controller?.characters, sender.tag < chars.count else { return }
        let char = chars[sender.tag]
        if char.window?.isVisible ?? false {
            char.window?.orderOut(nil)
            char.queuePlayer.pause()
        } else {
            char.window?.orderFrontRegardless()
        }
    }

    @objc func switchTheme(_ sender: NSMenuItem) {
        let idx = sender.tag
        guard idx < PopoverTheme.allThemes.count else { return }
        PopoverTheme.current = PopoverTheme.allThemes[idx]

        controller?.characters.forEach { char in
            let wasOpen = char.isIdleForPopover
            if wasOpen { char.popoverWindow?.orderOut(nil) }
            char.popoverWindow = nil
            char.terminalView = nil
            char.thinkingBubbleWindow = nil
            if wasOpen {
                char.createPopoverWindow()
                if let session = char.session, !session.history.isEmpty {
                    char.terminalView?.replayHistory(session.history)
                }
                char.updatePopoverPosition()
                char.popoverWindow?.orderFrontRegardless()
                char.popoverWindow?.makeKey()
                if let terminal = char.terminalView {
                    char.popoverWindow?.makeFirstResponder(terminal.inputField)
                }
            }
        }
    }

    @objc func switchProvider(_ sender: NSMenuItem) {
        let idx = sender.tag
        let allProviders = AgentProvider.allCases
        guard idx < allProviders.count else { return }
        AgentProvider.current = allProviders[idx]

        controller?.characters.forEach { char in
            char.session?.terminate()
            char.session = nil
            if char.isIdleForPopover {
                char.closePopover()
            }
            char.popoverWindow?.orderOut(nil)
            char.popoverWindow = nil
            char.terminalView = nil
            char.thinkingBubbleWindow?.orderOut(nil)
            char.thinkingBubbleWindow = nil
        }
    }

    @objc func switchDisplay(_ sender: NSMenuItem) {
        controller?.pinnedScreenIndex = sender.tag
    }

    @objc func toggleSounds(_ sender: NSMenuItem) {
        WalkerCharacter.soundsEnabled.toggle()
    }

    @objc func openTaskBoard() {
        TaskBoardWindow.shared.toggle()
    }

    @objc func openAgentSettings() {
        wizardController = SetupWizardController()
        wizardController?.onComplete = { [weak self] in
            NSApp.setActivationPolicy(.accessory)
            self?.wizardController = nil
            self?.controller?.characters.forEach { $0.session?.terminate() }
            self?.controller?.characters.forEach { $0.window?.orderOut(nil) }
            self?.controller?.characters.removeAll()
            self?.controller?.start()
        }
        NSApp.setActivationPolicy(.regular)
        wizardController?.show()
    }

    @objc func submenuPlaceholder() {
        // Parent menu items with submenus; action not invoked directly.
    }

    @objc func quitApp() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }
}
