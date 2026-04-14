import AppKit

class LilAgentsController {
    var characters: [WalkerCharacter] = []
    private var displayLink: CVDisplayLink?
    var debugWindow: NSWindow?
    var pinnedScreenIndex: Int = -1
    private var lastDebugLog: CFTimeInterval = 0
    private static let onboardingKey = "hasCompletedOnboarding"

    private func debugLog(_ msg: String) {
        let logDir = NSHomeDirectory() + "/.lilagents/logs"
        let logPath = logDir + "/debug.log"
        try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
        let line = "\(msg)\n"
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: logPath) {
                if let fh = FileHandle(forWritingAtPath: logPath) {
                    fh.seekToEndOfFile()
                    fh.write(data)
                    fh.closeFile()
                }
            } else {
                FileManager.default.createFile(atPath: logPath, contents: data)
            }
        }
    }

    func start() {
        let configs = ConfigManager.shared.load().filter(\.active)
        debugLog("start() called with \(configs.count) active configs")
        for (i, config) in configs.enumerated() {
            // Only add if the video file actually exists in the bundle (.mov or .mp4)
            guard Bundle.main.url(forResource: config.videoName, withExtension: "mov") != nil
               || Bundle.main.url(forResource: config.videoName, withExtension: "mp4") != nil else {
                continue
            }

            let char = WalkerCharacter(videoName: config.videoName)
            char.displayName = config.displayName
            char.accelStart = 2.0
            char.fullSpeedStart = 2.5
            char.decelStart = 8.0
            char.walkStop = 8.5
            char.walkAmountRange = 0.4...0.65
            char.yOffset = 10
            char.flipXOffset = 0
            char.characterColor = config.nsColor
            char.useChromaKey = true
            char.agentName = config.id
            char.displayScale = 1.0

            // Generic thinking/completion phrases
            char.customThinkingPhrases = [
                "thinking...", "working...", "analyzing...", "processing...",
                "researching...", "building...", "checking...", "almost there..."
            ]
            char.customCompletionPhrases = [
                "done!", "finished.", "ready.", "complete.", "all set.", "here you go."
            ]

            // Working animation video from config
            char.workingVideoName = config.workingVideoName

            // Spread initial positions evenly
            let total = CGFloat(configs.count)
            char.positionProgress = (CGFloat(i) + 0.5) / total

            // Stagger pause times so they don't all start at once
            char.pauseEndTime = CACurrentMediaTime() + Double.random(in: 0.5...Double(i + 1) * 3.0)

            char.setup()
            char.setupWorkingVideo()
            characters.append(char)
        }

        characters.forEach { $0.controller = self }

        // Register all agents with the group chat coordinator
        for char in characters {
            let name = char.agentName ?? char.displayName
            GroupChatCoordinator.shared.register(
                name: name,
                displayName: char.displayName,
                color: char.characterColor,
                character: char
            )
        }

        setupDebugLine()
        startDisplayLink()
        setupKeyboardShortcuts()

        if !UserDefaults.standard.bool(forKey: Self.onboardingKey) {
            triggerOnboarding()
        }
    }

    private func triggerOnboarding() {
        guard let bruce = characters.first else { return }
        bruce.isOnboarding = true
        // Show "hi!" bubble after a short delay so the character is visible first
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            bruce.currentPhrase = "hi!"
            bruce.showingCompletion = true
            bruce.completionBubbleExpiry = CACurrentMediaTime() + 600 // stays until clicked
            bruce.showBubble(text: "hi!", isCompletion: true)
            bruce.playCompletionSound()
        }
    }

    func completeOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardingKey)
        characters.forEach { $0.isOnboarding = false }
    }

    // MARK: - Keyboard Shortcuts (Cmd+1 through Cmd+6)

    private func setupKeyboardShortcuts() {
        keyboardShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.modifierFlags.contains(.command),
                  let chars = event.charactersIgnoringModifiers,
                  let digit = Int(chars),
                  digit >= 1 && digit <= 6,
                  let self = self else { return event }

            let idx = digit - 1
            guard idx < self.characters.count else { return event }
            self.characters[idx].handleClick()
            return nil // consume the event
        }
    }

    // MARK: - Debug

    private func setupDebugLine() {
        let win = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 2),
                           styleMask: .borderless, backing: .buffered, defer: false)
        win.isOpaque = false
        win.backgroundColor = NSColor.red
        win.hasShadow = false
        win.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 10)
        win.ignoresMouseEvents = true
        win.collectionBehavior = [.canJoinAllSpaces, .stationary]
        win.orderOut(nil)
        debugWindow = win
    }

    private func updateDebugLine(dockX: CGFloat, dockWidth: CGFloat, dockTopY: CGFloat) {
        guard let win = debugWindow, win.isVisible else { return }
        win.setFrame(CGRect(x: dockX, y: dockTopY, width: dockWidth, height: 2), display: true)
    }

    // MARK: - Dock Geometry

    private func getDockIconArea(screenWidth: CGFloat) -> (x: CGFloat, width: CGFloat) {
        // Try reading dock plist directly (UserDefaults may not have access)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let dockPlistPath = "\(home)/Library/Preferences/com.apple.dock.plist"

        var tileSize: CGFloat = 48
        var persistentApps = 0
        var persistentOthers = 0
        var recentApps = 0
        var showRecents = true

        if let dockDict = NSDictionary(contentsOfFile: dockPlistPath) {
            if let ts = dockDict["tilesize"] as? Double { tileSize = CGFloat(ts) }
            persistentApps = (dockDict["persistent-apps"] as? [Any])?.count ?? 0
            persistentOthers = (dockDict["persistent-others"] as? [Any])?.count ?? 0
            if let sr = dockDict["show-recents"] as? Bool { showRecents = sr }
            if showRecents {
                recentApps = (dockDict["recent-apps"] as? [Any])?.count ?? 0
            }
        } else {
            // Fallback: use UserDefaults
            let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
            tileSize = CGFloat(dockDefaults?.double(forKey: "tilesize") ?? 48)
            if tileSize == 0 { tileSize = 48 }
            persistentApps = dockDefaults?.array(forKey: "persistent-apps")?.count ?? 0
            persistentOthers = dockDefaults?.array(forKey: "persistent-others")?.count ?? 0
            showRecents = dockDefaults?.bool(forKey: "show-recents") ?? true
            if showRecents {
                recentApps = dockDefaults?.array(forKey: "recent-apps")?.count ?? 0
            }
        }

        let totalIcons = persistentApps + persistentOthers + recentApps
        let slotWidth = tileSize * 1.25

        var dividers = 0
        if persistentApps > 0 && (persistentOthers > 0 || recentApps > 0) { dividers += 1 }
        if persistentOthers > 0 && recentApps > 0 { dividers += 1 }
        if showRecents && recentApps > 0 { dividers += 1 }

        let dividerWidth: CGFloat = 12.0
        var dockWidth = slotWidth * CGFloat(totalIcons) + CGFloat(dividers) * dividerWidth

        // If we still got 0 icons, fall back to using most of the screen
        if totalIcons == 0 {
            dockWidth = screenWidth * 0.7
        }

        // Small fudge factor for dock edge padding
        dockWidth *= 1.1
        let dockX = (screenWidth - dockWidth) / 2.0
        return (dockX, dockWidth)
    }

    // MARK: - Display Link

    private func startDisplayLink() {
        CVDisplayLinkCreateWithActiveCGDisplays(&displayLink)
        guard let displayLink = displayLink else { return }

        let callback: CVDisplayLinkOutputCallback = { _, _, _, _, _, userInfo -> CVReturn in
            guard let userInfo = userInfo else { return kCVReturnSuccess }
            let controller = Unmanaged<LilAgentsController>.fromOpaque(userInfo).takeUnretainedValue()
            DispatchQueue.main.async {
                controller.tick()
            }
            return kCVReturnSuccess
        }

        CVDisplayLinkSetOutputCallback(displayLink, callback,
                                       Unmanaged.passUnretained(self).toOpaque())
        CVDisplayLinkStart(displayLink)
    }

    var activeScreen: NSScreen? {
        if pinnedScreenIndex >= 0, pinnedScreenIndex < NSScreen.screens.count {
            return NSScreen.screens[pinnedScreenIndex]
        }
        return NSScreen.main
    }

    /// The dock lives on the screen where visibleFrame.origin.y > frame.origin.y (bottom dock)
    /// On screens without the dock, visibleFrame.origin.y == frame.origin.y
    private func screenHasDock(_ screen: NSScreen) -> Bool {
        return screen.visibleFrame.origin.y > screen.frame.origin.y
    }

    func tick() {
        guard let screen = activeScreen else { return }

        let screenWidth = screen.frame.width
        let dockX: CGFloat
        let dockWidth: CGFloat
        let dockTopY: CGFloat

        if screenHasDock(screen) {
            (dockX, dockWidth) = getDockIconArea(screenWidth: screenWidth)
            dockTopY = screen.visibleFrame.origin.y
        } else {
            let margin: CGFloat = 40.0
            dockX = screen.frame.origin.x + margin
            dockWidth = screenWidth - margin * 2
            dockTopY = screen.frame.origin.y
        }

        updateDebugLine(dockX: dockX, dockWidth: dockWidth, dockTopY: dockTopY)

        let activeChars = characters.filter { $0.window?.isVisible ?? false }

        for char in activeChars {
            char.update(dockX: dockX, dockWidth: dockWidth, dockTopY: dockTopY)
            char.updateChromaKeyFrame()
        }

        // Debug: log state every 10 seconds to file (off main thread, with rotation)
        let now = CACurrentMediaTime()
        if now - lastDebugLog > 10.0 {
            lastDebugLog = now
            var lines = ""
            for char in activeChars {
                lines += "[\(char.displayName)] pos=\(String(format: "%.3f", char.positionProgress)) walking=\(char.isWalking) paused=\(char.isPaused) idle=\(char.isIdleForPopover) working=\(char.workingState)\n"
            }
            let snapshot = lines
            DispatchQueue.global(qos: .utility).async {
                let logDir = NSHomeDirectory() + "/.lilagents/logs"
                try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
                let logPath = logDir + "/debug.log"
                // Rotate if > 1MB
                if let attrs = try? FileManager.default.attributesOfItem(atPath: logPath),
                   let size = attrs[.size] as? Int, size > 1_000_000 {
                    try? FileManager.default.removeItem(atPath: logPath)
                }
                if let data = snapshot.data(using: .utf8) {
                    if FileManager.default.fileExists(atPath: logPath) {
                        if let fh = FileHandle(forWritingAtPath: logPath) {
                            fh.seekToEndOfFile()
                            fh.write(data)
                            fh.closeFile()
                        }
                    } else {
                        FileManager.default.createFile(atPath: logPath, contents: data)
                    }
                }
            }
        }

        let sorted = activeChars.sorted { $0.positionProgress < $1.positionProgress }
        for (i, char) in sorted.enumerated() {
            char.window?.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + i)
        }
    }

    private var keyboardShortcutMonitor: Any?

    deinit {
        if let displayLink = displayLink {
            CVDisplayLinkStop(displayLink)
        }
        if let monitor = keyboardShortcutMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}
