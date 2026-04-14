import AppKit

class LilAgentsController {
    var characters: [WalkerCharacter] = []
    private var displayLink: CVDisplayLink?
    var debugWindow: NSWindow?
    var pinnedScreenIndex: Int = -1
    private var lastDebugLog: CFTimeInterval = 0
    private static let onboardingKey = "hasCompletedOnboarding"

    /// All available character configs. To add a new character, drop a .mov or .mp4 file
    /// in Resources and add an entry here. Characters without video files are skipped at runtime.
    static let characterConfigs: [(videoName: String, displayName: String, color: NSColor, accelStart: CFTimeInterval, fullSpeedStart: CFTimeInterval, decelStart: CFTimeInterval, walkStop: CFTimeInterval, walkRange: ClosedRange<CGFloat>, yOffset: CGFloat, flipXOffset: CGFloat, chromaKey: Bool, agentName: String?, scale: CGFloat)] = [
        // Clawrence — Chief Strategy Officer (Orchestration, QA, Finance) — black/gray
        ("walk-businessman-01", "Clawrence",
         NSColor(red: 0.2, green: 0.2, blue: 0.2, alpha: 1.0),
         2.0, 2.5, 8.0, 8.5, 0.4...0.65, 10, 0, true, "clawrence", 1.0),
        // Minuel — Chief Support Officer (Support, Admin, Operations) — blue
        ("walk-minuel-01", "Minuel",
         NSColor(red: 0.2, green: 0.45, blue: 0.85, alpha: 1.0),
         2.0, 2.5, 8.0, 8.5, 0.4...0.65, 10, 0, true, "minuel", 1.0),
        // Clawrice — Chief Intelligence Officer (Research, Data, Analytics) — purple
        ("walk-clawrice-01", "Clawrice",
         NSColor(red: 0.55, green: 0.25, blue: 0.65, alpha: 1.0),
         2.0, 2.5, 8.0, 8.5, 0.4...0.65, 10, 0, true, "clawrice", 1.0),
        // MacGyver — Chief Technology Officer (Engineering, IT, DevOps) — green
        ("walk-macgyver-01", "MacGyver",
         NSColor(red: 0.15, green: 0.6, blue: 0.35, alpha: 1.0),
         2.0, 2.5, 8.0, 8.5, 0.4...0.65, 10, 0, true, "macgyver", 1.0),
        // Clawdia — Chief Marketing Officer (Marketing, Sales, Outreach) — pink
        ("walk-clawdia-01", "Clawdia",
         NSColor(red: 0.85, green: 0.25, blue: 0.55, alpha: 1.0),
         2.0, 2.5, 8.0, 8.5, 0.4...0.65, 16, 0, true, "clawdia", 0.92),
        // Jensen — Chief Security Officer (Security, Auditing, Accountability) — orange
        ("walk-jensen-01", "Jensen",
         NSColor(red: 0.9, green: 0.55, blue: 0.15, alpha: 1.0),
         2.0, 2.5, 8.0, 8.5, 0.4...0.65, 17, 0, true, "jensen", 1.0),
    ]

    private func debugLog(_ msg: String) {
        let logPath = NSHomeDirectory() + "/Desktop/lilagents-debug.log"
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
        debugLog("start() called with \(Self.characterConfigs.count) configs")
        for (i, config) in Self.characterConfigs.enumerated() {
            // Only add if the video file actually exists in the bundle (.mov or .mp4)
            guard Bundle.main.url(forResource: config.videoName, withExtension: "mov") != nil
               || Bundle.main.url(forResource: config.videoName, withExtension: "mp4") != nil else {
                continue
            }

            let char = WalkerCharacter(videoName: config.videoName)
            char.displayName = config.displayName
            char.accelStart = config.accelStart
            char.fullSpeedStart = config.fullSpeedStart
            char.decelStart = config.decelStart
            char.walkStop = config.walkStop
            char.walkAmountRange = config.walkRange
            char.yOffset = config.yOffset
            char.flipXOffset = config.flipXOffset
            char.characterColor = config.color
            char.useChromaKey = config.chromaKey
            char.agentName = config.agentName
            char.displayScale = config.scale

            // Agent title abbreviations and per-agent sounds
            switch config.agentName {
            case "clawrence": char.agentTitle = "CSO";   char.assignedSoundIndex = 0
            case "minuel":    char.agentTitle = "CSptO";  char.assignedSoundIndex = 1
            case "clawrice":  char.agentTitle = "CIO";   char.assignedSoundIndex = 2
            case "macgyver":  char.agentTitle = "CTO";   char.assignedSoundIndex = 3
            case "clawdia":   char.agentTitle = "CMO";   char.assignedSoundIndex = 4
            case "jensen":    char.agentTitle = "CSecO";  char.assignedSoundIndex = 5
            default: break
            }

            // Per-character thinking/completion phrases and theme
            Self.applyPersonality(to: char)

            // Working animation video (sit down + laptop)
            switch config.agentName {
            case "minuel":    char.workingVideoName = "minuel-working"
            case "clawrence": char.workingVideoName = "clawrence-working"
            case "macgyver":  char.workingVideoName = "macgyver-working"
            case "jensen":    char.workingVideoName = "jensen-working"
            case "clawrice":
                char.workingVideoName = "clawrice-working"
                char.workingLoopDuration = 4.0
            case "clawdia":
                char.workingVideoName = "clawdia-working"
                char.workingLoopDuration = 4.0
            default: break
            }

            // Spread initial positions evenly
            let total = CGFloat(Self.characterConfigs.count)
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
            if let name = char.agentName {
                GroupChatCoordinator.shared.register(
                    name: name,
                    displayName: char.displayName,
                    color: char.characterColor,
                    character: char
                )
            }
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

    // MARK: - Per-Agent Personality

    private static func applyPersonality(to char: WalkerCharacter) {
        switch char.agentName {
        case "clawrence":
            char.customThinkingPhrases = [
                "delegating...", "reviewing...", "checking the pipeline...",
                "running QA...", "crunching numbers...", "strategizing...",
                "coordinating...", "assessing ROI...", "prioritizing...",
                "orchestrating...", "evaluating...", "aligning the team..."
            ]
            char.customCompletionPhrases = [
                "approved.", "ship it.", "pipeline clear.", "QA passed.",
                "numbers check out.", "team aligned.", "green light."
            ]
            char.themeOverride = Self.themeClawrence

        case "minuel":
            char.customThinkingPhrases = [
                "filing...", "organizing...", "checking SLAs...",
                "drafting SOP...", "routing ticket...", "documenting...",
                "scheduling...", "triaging...", "updating records...",
                "generating report...", "tracking vendor...", "on hold..."
            ]
            char.customCompletionPhrases = [
                "filed!", "documented.", "SLA met.", "ticket resolved.",
                "report ready.", "all organized.", "ops smooth."
            ]
            char.themeOverride = Self.themeMinuel

        case "clawrice":
            char.customThinkingPhrases = [
                "researching...", "analyzing data...", "cross-referencing...",
                "triangulating sources...", "running regression...", "mining...",
                "detecting patterns...", "validating hypothesis...", "querying...",
                "scoring confidence...", "building model...", "deep diving..."
            ]
            char.customCompletionPhrases = [
                "findings ready.", "data verified.", "high confidence.",
                "pattern confirmed.", "report compiled.", "intelligence delivered."
            ]
            char.themeOverride = Self.themeClawrice

        case "macgyver":
            char.customThinkingPhrases = [
                "compiling...", "debugging...", "refactoring...",
                "deploying...", "running tests...", "optimizing...",
                "scaling...", "patching...", "migrating...",
                "building...", "pushing...", "benchmarking..."
            ]
            char.customCompletionPhrases = [
                "deployed.", "tests pass.", "build green.", "shipped!",
                "merged.", "zero errors.", "optimized."
            ]
            char.themeOverride = Self.themeMacGyver

        case "clawdia":
            char.customThinkingPhrases = [
                "drafting copy...", "A/B testing...", "optimizing hooks...",
                "crafting pitch...", "segmenting audience...", "designing campaign...",
                "writing sequence...", "scoring leads...", "brainstorming...",
                "analyzing funnel...", "boosting reach...", "engaging..."
            ]
            char.customCompletionPhrases = [
                "copy ready!", "campaign live.", "pitch polished.",
                "content shipped.", "leads flowing.", "engagement up!"
            ]
            char.themeOverride = Self.themeClawdia

        case "jensen":
            char.customThinkingPhrases = [
                "auditing...", "something's off...", "checking receipts...",
                "verifying claims...", "scanning for vulns...", "reviewing evidence...",
                "cross-checking...", "trust but verify...", "flagging...",
                "running compliance...", "inspecting...", "sniffing around..."
            ]
            char.customCompletionPhrases = [
                "audit complete.", "flagged.", "violation found.", "all clear.",
                "evidence logged.", "reported to Clawrence.", "clean pass."
            ]
            char.themeOverride = Self.themeJensen

        default:
            break
        }
    }

    // MARK: - Per-Agent Themes (Light Mode)

    private static let defaultFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    private static let defaultFontBold = NSFont.systemFont(ofSize: 13, weight: .semibold)
    private static let defaultTitleFont = NSFont.systemFont(ofSize: 11, weight: .bold)

    // Clawrence — clean white with subtle gray accents
    private static let themeClawrence = PopoverTheme(
        name: "Clawrence",
        popoverBg: NSColor.white.withAlphaComponent(0.99),
        popoverBorder: NSColor(white: 0.82, alpha: 0.4),
        popoverBorderWidth: 1,
        popoverCornerRadius: 14,
        titleBarBg: NSColor(white: 0.98, alpha: 1.0),
        titleText: NSColor(white: 0.2, alpha: 1.0),
        titleFont: defaultTitleFont,
        titleFormat: .uppercase,
        separatorColor: NSColor(white: 0.9, alpha: 0.5),
        font: defaultFont,
        fontBold: defaultFontBold,
        textPrimary: NSColor(white: 0.12, alpha: 1.0),
        textDim: NSColor(white: 0.5, alpha: 1.0),
        accentColor: NSColor(red: 0.35, green: 0.37, blue: 0.45, alpha: 1.0),
        errorColor: NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0),
        successColor: NSColor(red: 0.2, green: 0.65, blue: 0.35, alpha: 1.0),
        inputBg: NSColor(white: 0.96, alpha: 1.0),
        inputCornerRadius: 18,
        bubbleBg: NSColor(white: 0.97, alpha: 0.98),
        bubbleBorder: NSColor(white: 0.82, alpha: 0.35),
        bubbleText: NSColor(white: 0.3, alpha: 1.0),
        bubbleCompletionBorder: NSColor(red: 0.2, green: 0.75, blue: 0.35, alpha: 0.5),
        bubbleCompletionText: NSColor(red: 0.15, green: 0.6, blue: 0.25, alpha: 1.0),
        bubbleFont: .systemFont(ofSize: 10, weight: .medium),
        bubbleCornerRadius: 12,
        sidebarBg: PopoverTheme.defaultSidebarBg, sidebarIconColor: PopoverTheme.defaultSidebarIcon,
        sidebarActiveTint: PopoverTheme.defaultSidebarActive, rightSidebarBg: PopoverTheme.defaultRightSidebarBg
    )

    // Minuel — clean white with light blue accents
    private static let themeMinuel = PopoverTheme(
        name: "Minuel",
        popoverBg: NSColor.white.withAlphaComponent(0.99),
        popoverBorder: NSColor(red: 0.4, green: 0.6, blue: 0.9, alpha: 0.3),
        popoverBorderWidth: 1,
        popoverCornerRadius: 14,
        titleBarBg: NSColor(white: 0.98, alpha: 1.0),
        titleText: NSColor(red: 0.2, green: 0.45, blue: 0.85, alpha: 1.0),
        titleFont: defaultTitleFont,
        titleFormat: .uppercase,
        separatorColor: NSColor(red: 0.4, green: 0.6, blue: 0.9, alpha: 0.15),
        font: defaultFont,
        fontBold: defaultFontBold,
        textPrimary: NSColor(white: 0.12, alpha: 1.0),
        textDim: NSColor(white: 0.5, alpha: 1.0),
        accentColor: NSColor(red: 0.2, green: 0.45, blue: 0.85, alpha: 1.0),
        errorColor: NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0),
        successColor: NSColor(red: 0.2, green: 0.65, blue: 0.35, alpha: 1.0),
        inputBg: NSColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1.0),
        inputCornerRadius: 18,
        bubbleBg: NSColor(red: 0.95, green: 0.97, blue: 1.0, alpha: 0.98),
        bubbleBorder: NSColor(red: 0.4, green: 0.6, blue: 0.9, alpha: 0.25),
        bubbleText: NSColor(white: 0.3, alpha: 1.0),
        bubbleCompletionBorder: NSColor(red: 0.2, green: 0.75, blue: 0.35, alpha: 0.5),
        bubbleCompletionText: NSColor(red: 0.15, green: 0.6, blue: 0.25, alpha: 1.0),
        bubbleFont: .systemFont(ofSize: 10, weight: .medium),
        bubbleCornerRadius: 12,
        sidebarBg: PopoverTheme.defaultSidebarBg, sidebarIconColor: PopoverTheme.defaultSidebarIcon,
        sidebarActiveTint: PopoverTheme.defaultSidebarActive, rightSidebarBg: PopoverTheme.defaultRightSidebarBg
    )

    // Clawrice — clean white with light purple accents
    private static let themeClawrice = PopoverTheme(
        name: "Clawrice",
        popoverBg: NSColor.white.withAlphaComponent(0.99),
        popoverBorder: NSColor(red: 0.6, green: 0.45, blue: 0.85, alpha: 0.3),
        popoverBorderWidth: 1,
        popoverCornerRadius: 14,
        titleBarBg: NSColor(white: 0.98, alpha: 1.0),
        titleText: NSColor(red: 0.5, green: 0.3, blue: 0.75, alpha: 1.0),
        titleFont: defaultTitleFont,
        titleFormat: .uppercase,
        separatorColor: NSColor(red: 0.6, green: 0.45, blue: 0.85, alpha: 0.15),
        font: defaultFont,
        fontBold: defaultFontBold,
        textPrimary: NSColor(white: 0.12, alpha: 1.0),
        textDim: NSColor(white: 0.5, alpha: 1.0),
        accentColor: NSColor(red: 0.55, green: 0.3, blue: 0.78, alpha: 1.0),
        errorColor: NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0),
        successColor: NSColor(red: 0.2, green: 0.65, blue: 0.35, alpha: 1.0),
        inputBg: NSColor(red: 0.97, green: 0.96, blue: 0.99, alpha: 1.0),
        inputCornerRadius: 18,
        bubbleBg: NSColor(red: 0.97, green: 0.96, blue: 1.0, alpha: 0.98),
        bubbleBorder: NSColor(red: 0.6, green: 0.45, blue: 0.85, alpha: 0.25),
        bubbleText: NSColor(white: 0.3, alpha: 1.0),
        bubbleCompletionBorder: NSColor(red: 0.2, green: 0.75, blue: 0.35, alpha: 0.5),
        bubbleCompletionText: NSColor(red: 0.15, green: 0.6, blue: 0.25, alpha: 1.0),
        bubbleFont: .systemFont(ofSize: 10, weight: .medium),
        bubbleCornerRadius: 12,
        sidebarBg: PopoverTheme.defaultSidebarBg, sidebarIconColor: PopoverTheme.defaultSidebarIcon,
        sidebarActiveTint: PopoverTheme.defaultSidebarActive, rightSidebarBg: PopoverTheme.defaultRightSidebarBg
    )

    // MacGyver — clean white with light green accents
    private static let themeMacGyver = PopoverTheme(
        name: "MacGyver",
        popoverBg: NSColor.white.withAlphaComponent(0.99),
        popoverBorder: NSColor(red: 0.25, green: 0.7, blue: 0.45, alpha: 0.3),
        popoverBorderWidth: 1,
        popoverCornerRadius: 14,
        titleBarBg: NSColor(white: 0.98, alpha: 1.0),
        titleText: NSColor(red: 0.15, green: 0.55, blue: 0.3, alpha: 1.0),
        titleFont: defaultTitleFont,
        titleFormat: .uppercase,
        separatorColor: NSColor(red: 0.25, green: 0.7, blue: 0.45, alpha: 0.15),
        font: defaultFont,
        fontBold: defaultFontBold,
        textPrimary: NSColor(white: 0.12, alpha: 1.0),
        textDim: NSColor(white: 0.5, alpha: 1.0),
        accentColor: NSColor(red: 0.15, green: 0.6, blue: 0.35, alpha: 1.0),
        errorColor: NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0),
        successColor: NSColor(red: 0.15, green: 0.65, blue: 0.3, alpha: 1.0),
        inputBg: NSColor(red: 0.96, green: 0.99, blue: 0.97, alpha: 1.0),
        inputCornerRadius: 18,
        bubbleBg: NSColor(red: 0.96, green: 0.99, blue: 0.97, alpha: 0.98),
        bubbleBorder: NSColor(red: 0.25, green: 0.7, blue: 0.45, alpha: 0.25),
        bubbleText: NSColor(white: 0.3, alpha: 1.0),
        bubbleCompletionBorder: NSColor(red: 0.15, green: 0.7, blue: 0.3, alpha: 0.5),
        bubbleCompletionText: NSColor(red: 0.1, green: 0.55, blue: 0.25, alpha: 1.0),
        bubbleFont: .systemFont(ofSize: 10, weight: .medium),
        bubbleCornerRadius: 12,
        sidebarBg: PopoverTheme.defaultSidebarBg, sidebarIconColor: PopoverTheme.defaultSidebarIcon,
        sidebarActiveTint: PopoverTheme.defaultSidebarActive, rightSidebarBg: PopoverTheme.defaultRightSidebarBg
    )

    // Clawdia — clean white with light pink accents
    private static let themeClawdia = PopoverTheme(
        name: "Clawdia",
        popoverBg: NSColor.white.withAlphaComponent(0.99),
        popoverBorder: NSColor(red: 0.9, green: 0.4, blue: 0.55, alpha: 0.3),
        popoverBorderWidth: 1,
        popoverCornerRadius: 14,
        titleBarBg: NSColor(white: 0.98, alpha: 1.0),
        titleText: NSColor(red: 0.8, green: 0.25, blue: 0.45, alpha: 1.0),
        titleFont: defaultTitleFont,
        titleFormat: .uppercase,
        separatorColor: NSColor(red: 0.9, green: 0.4, blue: 0.55, alpha: 0.15),
        font: defaultFont,
        fontBold: defaultFontBold,
        textPrimary: NSColor(white: 0.12, alpha: 1.0),
        textDim: NSColor(white: 0.5, alpha: 1.0),
        accentColor: NSColor(red: 0.85, green: 0.25, blue: 0.5, alpha: 1.0),
        errorColor: NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0),
        successColor: NSColor(red: 0.2, green: 0.65, blue: 0.35, alpha: 1.0),
        inputBg: NSColor(red: 0.99, green: 0.96, blue: 0.97, alpha: 1.0),
        inputCornerRadius: 18,
        bubbleBg: NSColor(red: 1.0, green: 0.96, blue: 0.98, alpha: 0.98),
        bubbleBorder: NSColor(red: 0.9, green: 0.4, blue: 0.55, alpha: 0.25),
        bubbleText: NSColor(white: 0.3, alpha: 1.0),
        bubbleCompletionBorder: NSColor(red: 0.2, green: 0.75, blue: 0.35, alpha: 0.5),
        bubbleCompletionText: NSColor(red: 0.15, green: 0.6, blue: 0.25, alpha: 1.0),
        bubbleFont: .systemFont(ofSize: 10, weight: .medium),
        bubbleCornerRadius: 12,
        sidebarBg: PopoverTheme.defaultSidebarBg, sidebarIconColor: PopoverTheme.defaultSidebarIcon,
        sidebarActiveTint: PopoverTheme.defaultSidebarActive, rightSidebarBg: PopoverTheme.defaultRightSidebarBg
    )

    // Jensen — clean white with light orange accents
    private static let themeJensen = PopoverTheme(
        name: "Jensen",
        popoverBg: NSColor.white.withAlphaComponent(0.99),
        popoverBorder: NSColor(red: 0.9, green: 0.6, blue: 0.25, alpha: 0.3),
        popoverBorderWidth: 1,
        popoverCornerRadius: 14,
        titleBarBg: NSColor(white: 0.98, alpha: 1.0),
        titleText: NSColor(red: 0.85, green: 0.5, blue: 0.12, alpha: 1.0),
        titleFont: defaultTitleFont,
        titleFormat: .uppercase,
        separatorColor: NSColor(red: 0.9, green: 0.6, blue: 0.25, alpha: 0.15),
        font: defaultFont,
        fontBold: defaultFontBold,
        textPrimary: NSColor(white: 0.12, alpha: 1.0),
        textDim: NSColor(white: 0.5, alpha: 1.0),
        accentColor: NSColor(red: 0.9, green: 0.55, blue: 0.15, alpha: 1.0),
        errorColor: NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0),
        successColor: NSColor(red: 0.2, green: 0.65, blue: 0.35, alpha: 1.0),
        inputBg: NSColor(red: 0.99, green: 0.97, blue: 0.95, alpha: 1.0),
        inputCornerRadius: 18,
        bubbleBg: NSColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 0.98),
        bubbleBorder: NSColor(red: 0.9, green: 0.6, blue: 0.25, alpha: 0.25),
        bubbleText: NSColor(white: 0.3, alpha: 1.0),
        bubbleCompletionBorder: NSColor(red: 0.2, green: 0.75, blue: 0.35, alpha: 0.5),
        bubbleCompletionText: NSColor(red: 0.15, green: 0.6, blue: 0.25, alpha: 1.0),
        bubbleFont: .systemFont(ofSize: 10, weight: .medium),
        bubbleCornerRadius: 12,
        sidebarBg: PopoverTheme.defaultSidebarBg, sidebarIconColor: PopoverTheme.defaultSidebarIcon,
        sidebarActiveTint: PopoverTheme.defaultSidebarActive, rightSidebarBg: PopoverTheme.defaultRightSidebarBg
    )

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
                let logPath = NSHomeDirectory() + "/Desktop/lilagents-debug.log"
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
