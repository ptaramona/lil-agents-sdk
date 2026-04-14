import AVFoundation
import AppKit
import CoreImage
import UserNotifications

// MARK: - HoverButton (toolbar icon with hover highlight)

class HoverButton: NSButton {
    var hoverColor: NSColor?
    private var hoverTrackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = hoverTrackingArea { removeTrackingArea(ta) }
        let ta = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp], owner: self)
        addTrackingArea(ta)
        hoverTrackingArea = ta
    }

    override func mouseEntered(with event: NSEvent) {
        animator().alphaValue = 1.0
    }

    override func mouseExited(with event: NSEvent) {
        animator().alphaValue = 0.7
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        alphaValue = 0.7
    }
}

// MARK: - PopoverArrowView (downward-pointing triangle anchor)

class PopoverArrowView: NSView {
    var fillColor: NSColor = .white
    var strokeColor: NSColor = .gray

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 0, y: bounds.height))
        path.line(to: NSPoint(x: bounds.width / 2, y: 0))
        path.line(to: NSPoint(x: bounds.width, y: bounds.height))
        path.close()

        fillColor.setFill()
        path.fill()

        strokeColor.setStroke()
        path.lineWidth = 1.0
        path.stroke()
    }
}

class WalkerCharacter {
    let videoName: String
    // Safe optional — all access sites use guard let or optional chaining
    var window: NSWindow?
    var playerLayer: AVPlayerLayer!
    var queuePlayer: AVQueuePlayer!
    var looper: AVPlayerLooper!

    // Chroma key (green screen) support
    var useChromaKey = false
    var videoOutput: AVPlayerItemVideoOutput?
    var chromaKeyLayer: CALayer?
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var chromaKeyCubeData: Data?
    private var cachedChromaFilter: CIFilter?
    private var cachedWorkingChromaFilter: CIFilter?

    var videoWidth: CGFloat = 1080
    var videoHeight: CGFloat = 1920
    var displayScale: CGFloat = 1.0
    var displayHeight: CGFloat { 200 * displayScale }
    var displayWidth: CGFloat { displayHeight * (videoWidth / videoHeight) }

    // Walk timing (per-character, from frame analysis)
    var videoDuration: CFTimeInterval = 10.0
    var accelStart: CFTimeInterval = 3.0
    var fullSpeedStart: CFTimeInterval = 3.75
    var decelStart: CFTimeInterval = 7.5
    var walkStop: CFTimeInterval = 8.25
    var walkAmountRange: ClosedRange<CGFloat> = 0.25...0.5
    var yOffset: CGFloat = 0
    var flipXOffset: CGFloat = 0
    var characterColor: NSColor = .gray

    // Walk state
    var walkStartTime: CFTimeInterval = 0
    var positionProgress: CGFloat = 0.0
    var isWalking = false
    var isPaused = true
    var pauseEndTime: CFTimeInterval = 0
    var goingRight = true
    var walkStartPos: CGFloat = 0.0
    var walkEndPos: CGFloat = 0.0
    var currentTravelDistance: CGFloat = 500.0
    // Walk endpoints stored in pixels for consistent speed across screen switches
    var walkStartPixel: CGFloat = 0.0
    var walkEndPixel: CGFloat = 0.0

    // Onboarding
    var isOnboarding = false

    // Popover state
    var isIdleForPopover = false
    var popoverWindow: NSWindow?
    var terminalView: TerminalView?
    var skillsView: AgentSkillsView?
    var cronView: AgentCronView?
    var quickCommandsView: AgentQuickCommandsView?
    var gitView: AgentGitView?
    var activityView: AgentActivityView?
    var n8nView: AgentN8nView?
    var handoffView: AgentHandoffView?
    var settingsView: AgentSettingsView?
    var searchView: AgentSearchView?
    var pinnedView: PinnedMessagesView?
    var teamStatusView: TeamStatusView?
    var calendarView: AgentCalendarView?
    var groupChatView: GroupChatView?
    var chatModeToggle: NSView?
    var groupChatBadge: NSView?
    var commandPaletteView: CommandPaletteView?
    var inboxView: InboxView?
    var orgChartView: OrgChartView?
    var kanbanView: JiraKanbanView?
    var budgetView: BudgetDashboardView?
    var dashboardView: DashboardView?
    var inboxButton: NSButton?
    var orgChartButton: NSButton?
    var isGroupChatMode = false
    var statusLabel: NSTextField?
    var statusPillView: NSView?
    private var lastBreathStatus: String?
    private var breatheTimer: Timer?
    private var breathePhase: Double = 0
    var todoButton: NSButton?
    var skillsButton: NSButton?
    var cronButton: NSButton?
    var commandsButton: NSButton?
    var gitButton: NSButton?
    var activityButton: NSButton?
    var teamStatusButton: NSButton?
    var n8nButton: NSButton?
    var handoffButton: NSButton?
    var settingsButton: NSButton?
    var chatButton: NSButton?
    var searchButton: NSButton?
    var backButton: NSButton?
    var dashboardButton: NSButton?
    enum PopoverPanel { case chat, tasks, skills, cron, commands, git, n8n, activity, handoff, settings, search, pinned, teamStatus, calendar, inbox, budget, dashboard, orgChart }
    var activePanel: PopoverPanel = .chat
    var session: (any AgentSession)?
    var clickOutsideMonitor: Any?
    var escapeKeyMonitor: Any?
    var currentStreamingText = ""
    weak var controller: LilAgentsController?
    var themeOverride: PopoverTheme?
    var isAgentBusy: Bool { session?.isBusy ?? false }

    // Working animation state
    var workingVideoName: String?
    var workingCropTopFraction: CGFloat = 0  // fraction of top to crop (e.g. 0.2 = remove top 20%)
    var workingPlayer: AVQueuePlayer?
    var workingPlayerLayer: AVPlayerLayer?
    var workingChromaKeyLayer: CALayer?
    var workingVideoOutput: AVPlayerItemVideoOutput?
    var workingChromaKeyCubeData: Data?
    private var workingAsset: AVAsset?
    private var reversedWorkingAsset: AVAsset?
    private var workingDuration: CFTimeInterval = 10.0
    enum WorkingState { case idle, sittingDown, working, standingUp }
    var workingState: WorkingState = .idle
    private var wasAgentBusy = false
    private var workingLoopStart: CFTimeInterval = 0  // last ~2s of video = typing loop
    private var workingLoopEnd: CFTimeInterval = 0
    var workingLoopDuration: CFTimeInterval = 2.0  // configurable per character
    private var workingEndObserver: Any?
    private var standUpEndObserver: Any?

    // Notification badge state (Feature 7)
    var hasUnreadError = false
    var hasUnreadTaskChange = false
    private var taskBadgeDot: NSView?
    var thinkingBubbleWindow: NSWindow?
    var badgeWindow: NSWindow?  // kept for cleanup in updateBadge()

    // Unread message indicator
    var hasUnreadMessages = false
    private var unreadDotWindow: NSWindow?

    // Remember last panel per agent
    private var lastPanel: PopoverPanel = .chat

    // Character definition (for menu display)
    var displayName: String = ""
    var agentName: String?
    var agentTitle: String = "" // e.g. "CTO", "CSO"
    var isOffline: Bool = false

    var rightSidebarView: CommandCenterSidebar?
    var rightSidebarSeparator: NSView?
    var leftSidebarView: NSView?
    var activeIndicatorBar: NSView?
    var activeIndicatorBarExtra: NSView?
    private var recentActivityEntries: [(String, String)] = [] // (time, summary)

    var popoverSize: NSSize {
        return NSSize(width: 780, height: 580)
    }

    // Command Center layout constants
    static let sidebarWidth: CGFloat = 56
    static let rightSidebarWidth: CGFloat = 190

    init(videoName: String) {
        self.videoName = videoName
    }

    // MARK: - Setup

    func setup() {
        // Support both .mov and .mp4
        let videoURL: URL? = Bundle.main.url(forResource: videoName, withExtension: "mov")
            ?? Bundle.main.url(forResource: videoName, withExtension: "mp4")
        guard let videoURL = videoURL else {
            print("Video \(videoName) not found (.mov or .mp4)")
            return
        }

        let asset = AVAsset(url: videoURL)

        // Detect actual video duration
        let assetDuration = CMTimeGetSeconds(asset.duration)
        if assetDuration > 0 {
            videoDuration = assetDuration
        }

        // Detect actual video dimensions
        if let track = asset.tracks(withMediaType: .video).first {
            let size = track.naturalSize.applying(track.preferredTransform)
            videoWidth = abs(size.width)
            videoHeight = abs(size.height)
        }

        queuePlayer = AVQueuePlayer()
        let playerItem = AVPlayerItem(asset: asset)

        if useChromaKey {
            // For chroma key: use regular player (not looper) so video output stays attached
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            let output = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
            playerItem.add(output)
            videoOutput = output
            queuePlayer.replaceCurrentItem(with: playerItem)

            // Prevent the player from entering "ended" state when video finishes.
            // This keeps the item always ready to seek and play again.
            queuePlayer.actionAtItemEnd = .none

            // Pre-compute the chroma key cube data once
            chromaKeyCubeData = buildChromaKeyCubeData()
        } else {
            // For transparent .mov files: use AVPlayerLooper as before
            looper = AVPlayerLooper(player: queuePlayer, templateItem: playerItem)
        }

        playerLayer = AVPlayerLayer(player: queuePlayer)
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = NSColor.clear.cgColor
        playerLayer.frame = CGRect(x: 0, y: 0, width: displayWidth, height: displayHeight)

        // For chroma key, hide player layer and use a filtered layer instead
        if useChromaKey {
            playerLayer.isHidden = true
            let ckLayer = CALayer()
            ckLayer.frame = CGRect(x: 0, y: 0, width: displayWidth, height: displayHeight)
            ckLayer.contentsGravity = .resizeAspect
            ckLayer.backgroundColor = NSColor.clear.cgColor
            chromaKeyLayer = ckLayer
        }

        guard let screen = NSScreen.main else { return }
        let dockTopY = screen.visibleFrame.origin.y
        let bottomPadding = displayHeight * 0.15
        let y = dockTopY - bottomPadding + yOffset

        let contentRect = CGRect(x: 0, y: y, width: displayWidth, height: displayHeight)
        let win = NSWindow(
            contentRect: contentRect,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        win.level = .statusBar
        win.ignoresMouseEvents = false
        win.collectionBehavior = [.canJoinAllSpaces, .stationary]

        let hostView = CharacterContentView(frame: CGRect(x: 0, y: 0, width: displayWidth, height: displayHeight))
        hostView.character = self
        hostView.wantsLayer = true
        hostView.layer?.backgroundColor = NSColor.clear.cgColor
        hostView.layer?.addSublayer(playerLayer)
        if let ckLayer = chromaKeyLayer {
            hostView.layer?.addSublayer(ckLayer)
        }

        win.contentView = hostView
        win.orderFrontRegardless()
        window = win
    }

    // MARK: - Working Animation

    func setupWorkingVideo() {
        guard let name = workingVideoName else { return }
        let videoURL = Bundle.main.url(forResource: name, withExtension: "mov")
            ?? Bundle.main.url(forResource: name, withExtension: "mp4")
        guard let videoURL = videoURL else {
            print("Working video \(name) not found")
            return
        }

        let asset = AVAsset(url: videoURL)
        workingAsset = asset
        workingDuration = CMTimeGetSeconds(asset.duration)

        // The typing loop is the last N seconds of the video (configurable per character)
        workingLoopEnd = workingDuration
        workingLoopStart = max(workingDuration - workingLoopDuration, workingDuration * 0.5)

        workingPlayer = AVQueuePlayer()
        let playerItem = AVPlayerItem(asset: asset)

        if useChromaKey {
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            let output = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
            playerItem.add(output)
            workingVideoOutput = output
            workingPlayer?.replaceCurrentItem(with: playerItem)
            workingPlayer?.actionAtItemEnd = .none
            workingChromaKeyCubeData = chromaKeyCubeData ?? buildChromaKeyCubeData()

            let ckLayer = CALayer()
            ckLayer.frame = CGRect(x: 0, y: 0, width: displayWidth, height: displayHeight)
            ckLayer.contentsGravity = .resizeAspect
            ckLayer.backgroundColor = NSColor.clear.cgColor
            ckLayer.isHidden = true
            workingChromaKeyLayer = ckLayer
            window?.contentView?.layer?.addSublayer(ckLayer)
        }

        // Pre-generate reversed video in background for smooth stand-up animation
        generateReversedVideo(from: videoURL)
    }

    /// Pre-generates a reversed copy of the working video for smooth stand-up playback
    private func generateReversedVideo(from sourceURL: URL) {
        let agentId = agentName ?? videoName
        let tempDir = FileManager.default.temporaryDirectory
        let reversedURL = tempDir.appendingPathComponent("\(agentId)-working-reversed.mp4")

        // If already generated (from a previous launch), just load it
        if FileManager.default.fileExists(atPath: reversedURL.path) {
            self.reversedWorkingAsset = AVAsset(url: reversedURL)
            return
        }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            let asset = AVAsset(url: sourceURL)

            guard let videoTrack = asset.tracks(withMediaType: .video).first else {
                print("No video track found for reversal")
                return
            }

            let reader: AVAssetReader
            do {
                reader = try AVAssetReader(asset: asset)
            } catch {
                print("Failed to create asset reader: \(error)")
                return
            }

            let outputSettings: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            let readerOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: outputSettings)
            readerOutput.alwaysCopiesSampleData = false
            reader.add(readerOutput)

            // Read all frames forward
            reader.startReading()
            var sampleBuffers: [(CMSampleBuffer, CMTime)] = []
            while let sample = readerOutput.copyNextSampleBuffer() {
                let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                sampleBuffers.append((sample, pts))
            }
            reader.cancelReading()

            guard !sampleBuffers.isEmpty else {
                print("No frames extracted for reversal")
                return
            }

            // Set up writer
            let naturalSize = videoTrack.naturalSize
            let transform = videoTrack.preferredTransform
            let isPortrait = transform.a == 0 && transform.d == 0
            let outputSize = isPortrait
                ? CGSize(width: naturalSize.height, height: naturalSize.width)
                : naturalSize

            let writer: AVAssetWriter
            do {
                // Remove any partial file
                try? FileManager.default.removeItem(at: reversedURL)
                writer = try AVAssetWriter(url: reversedURL, fileType: .mp4)
            } catch {
                print("Failed to create asset writer: \(error)")
                return
            }

            let writerSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: Int(outputSize.width),
                AVVideoHeightKey: Int(outputSize.height),
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 5_000_000,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
                ]
            ]
            let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: writerSettings)
            writerInput.transform = transform
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: writerInput,
                sourcePixelBufferAttributes: nil
            )
            writer.add(writerInput)
            writer.startWriting()
            writer.startSession(atSourceTime: .zero)

            // Write frames in reverse order with forward timestamps
            let frameCount = sampleBuffers.count
            let frameDuration = CMTimeGetSeconds(asset.duration) / Double(frameCount)

            for (i, (sample, _)) in sampleBuffers.reversed().enumerated() {
                guard let imageBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                let pts = CMTime(seconds: Double(i) * frameDuration, preferredTimescale: 600)

                while !writerInput.isReadyForMoreMediaData {
                    Thread.sleep(forTimeInterval: 0.01)
                }
                adaptor.append(imageBuffer, withPresentationTime: pts)
            }

            writerInput.markAsFinished()
            let semaphore = DispatchSemaphore(value: 0)
            writer.finishWriting {
                semaphore.signal()
            }
            semaphore.wait()

            if writer.status == .completed {
                DispatchQueue.main.async {
                    self.reversedWorkingAsset = AVAsset(url: reversedURL)
                }
            } else {
                print("Failed to write reversed video: \(writer.error?.localizedDescription ?? "unknown")")
            }
        }
    }

    func startWorking() {
        guard workingState == .idle, let player = workingPlayer else { return }

        workingState = .sittingDown

        // Stop walking
        isWalking = false
        isPaused = true
        queuePlayer.pause()

        // Show working layer on top first, then hide walk layers after a frame renders
        workingChromaKeyLayer?.isHidden = false

        // Seek and start playing the sit-down video
        let item = player.currentItem
        item?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero, completionHandler: nil)
        player.playImmediately(atRate: 1.0)

        // Hide walk layers immediately — working layer is already shown above
        playerLayer.isHidden = true
        chromaKeyLayer?.isHidden = true

        // When sit-down finishes (reaches end), transition to looping work state
        let endTime = CMTime(seconds: workingLoopStart, preferredTimescale: 600)
        workingEndObserver = player.addBoundaryTimeObserver(
            forTimes: [NSValue(time: endTime)],
            queue: .main
        ) { [weak self] in
            self?.enterWorkingLoop()
        }
    }

    private func enterWorkingLoop() {
        guard let player = workingPlayer else { return }

        // Remove the sit-down observer
        if let obs = workingEndObserver {
            player.removeTimeObserver(obs)
            workingEndObserver = nil
        }

        workingState = .working

        // Loop the last portion of the video (typing segment)
        let loopStart = CMTime(seconds: workingLoopStart, preferredTimescale: 600)
        let loopEnd = CMTime(seconds: workingLoopEnd, preferredTimescale: 600)

        // Use a boundary observer at the end to seek back to loop start
        workingEndObserver = player.addBoundaryTimeObserver(
            forTimes: [NSValue(time: loopEnd)],
            queue: .main
        ) { [weak self] in
            guard let self = self, self.workingState == .working else { return }
            player.seek(to: loopStart, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    func stopWorking() {
        guard workingState == .working || workingState == .sittingDown,
              let player = workingPlayer else { return }

        // Remove loop observer
        if let obs = workingEndObserver {
            player.removeTimeObserver(obs)
            workingEndObserver = nil
        }

        workingState = .standingUp

        // Use pre-generated reversed video for smooth playback
        if let reversedAsset = reversedWorkingAsset {
            let reversedItem = AVPlayerItem(asset: reversedAsset)

            if useChromaKey {
                // Attach video output for chroma key rendering
                let attrs: [String: Any] = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ]
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
                reversedItem.add(output)
                workingVideoOutput = output
            }

            player.replaceCurrentItem(with: reversedItem)
            player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            player.actionAtItemEnd = .none
            player.playImmediately(atRate: 1.0)

            // Watch for reaching the end (stand up complete)
            let endTime = CMTime(seconds: workingDuration - 0.2, preferredTimescale: 600)
            standUpEndObserver = player.addBoundaryTimeObserver(
                forTimes: [NSValue(time: endTime)],
                queue: .main
            ) { [weak self] in
                self?.finishStandingUp()
            }
        } else {
            // Fallback: fast reverse if reversed video not ready yet
            player.rate = -2.5
            let checkInterval = CMTime(seconds: 0.05, preferredTimescale: 600)
            standUpEndObserver = player.addPeriodicTimeObserver(
                forInterval: checkInterval,
                queue: .main
            ) { [weak self] time in
                guard let self = self else { return }
                if CMTimeGetSeconds(time) <= 0.15 {
                    self.finishStandingUp()
                }
            }
        }
    }

    private func finishStandingUp() {
        guard let player = workingPlayer else { return }

        // Remove observers
        if let obs = standUpEndObserver {
            player.removeTimeObserver(obs)
            standUpEndObserver = nil
        }

        workingState = .idle
        player.pause()

        // Reload the original forward video for next time
        if let originalAsset = workingAsset {
            let newItem = AVPlayerItem(asset: originalAsset)
            if useChromaKey {
                let attrs: [String: Any] = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ]
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
                newItem.add(output)
                workingVideoOutput = output
            }
            player.replaceCurrentItem(with: newItem)
            player.actionAtItemEnd = .none
        }

        // Show walk layers first, then hide working layer after walk frame renders
        playerLayer.isHidden = useChromaKey
        chromaKeyLayer?.isHidden = false

        // Resume normal walk cycle
        enterPause()

        // Hide working layer after a short delay so walk frame is already visible
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.workingChromaKeyLayer?.isHidden = true
        }
    }

    /// Render the working video's chroma-keyed frame
    func renderWorkingChromaFrame() {
        guard workingState != .idle,
              let output = workingVideoOutput,
              let ckLayer = workingChromaKeyLayer,
              let cubeData = workingChromaKeyCubeData else { return }

        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time),
              let pixelBuffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)

        if cachedWorkingChromaFilter == nil {
            guard let f = CIFilter(name: "CIColorCube") else { return }
            f.setValue(64, forKey: "inputCubeDimension")
            f.setValue(cubeData, forKey: "inputCubeData")
            cachedWorkingChromaFilter = f
        }
        guard let cubeFilter = cachedWorkingChromaFilter else { return }
        cubeFilter.setValue(ciImage, forKey: kCIInputImageKey)

        guard let outputImage = cubeFilter.outputImage else { return }

        // Optionally crop top of frame to remove overlays (e.g. security camera watermark)
        var renderRect = outputImage.extent
        if workingCropTopFraction > 0 {
            let cropHeight = renderRect.height * (1.0 - workingCropTopFraction)
            renderRect = CGRect(x: renderRect.origin.x, y: renderRect.origin.y, width: renderRect.width, height: cropHeight)
        }

        guard let cgImage = ciContext.createCGImage(outputImage, from: renderRect) else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ckLayer.contents = cgImage
        ckLayer.contentsGravity = .resizeAspect
        CATransaction.commit()
    }

    /// Check if agent busy state changed and trigger working animation transitions
    func updateWorkingAnimation() {
        let busy = isAgentBusy
        defer { wasAgentBusy = busy }

        if busy && !wasAgentBusy && workingVideoName != nil {
            // Agent just became busy — start working animation
            startWorking()
        } else if !busy && wasAgentBusy && workingState != .idle {
            // Agent just finished — stand up
            stopWorking()
        }
    }

    // MARK: - Chroma Key Rendering

    /// Called each display link tick to render chroma-keyed frame
    func updateChromaKeyFrame() {
        // Skip walking chroma render when in working state — working has its own renderer
        guard workingState == .idle else { return }
        guard useChromaKey,
              let output = videoOutput,
              let ckLayer = chromaKeyLayer,
              let cubeData = chromaKeyCubeData else { return }

        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time),
              let pixelBuffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)

        if cachedChromaFilter == nil {
            guard let f = CIFilter(name: "CIColorCube") else { return }
            f.setValue(64, forKey: "inputCubeDimension")
            f.setValue(cubeData, forKey: "inputCubeData")
            cachedChromaFilter = f
        }
        guard let filter = cachedChromaFilter else { return }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        guard let filtered = filter.outputImage else { return }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        guard let cgImage = ciContext.createCGImage(filtered, from: CGRect(x: 0, y: 0, width: width, height: height)) else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ckLayer.contents = cgImage
        CATransaction.commit()
    }

    /// Pre-compute the CIColorCube data that maps green to transparent with aggressive edge removal
    private func buildChromaKeyCubeData() -> Data {
        let cubeSize = 64
        let count = cubeSize * cubeSize * cubeSize * 4
        var cubeData = [Float](repeating: 0, count: count)

        var offset = 0
        for z in 0..<cubeSize {
            let blue = Float(z) / Float(cubeSize - 1)
            for y in 0..<cubeSize {
                let green = Float(y) / Float(cubeSize - 1)
                for x in 0..<cubeSize {
                    let red = Float(x) / Float(cubeSize - 1)

                    let greenDominance = green - max(red, blue)
                    var alpha: Float = 1.0

                    // Core green: fully transparent (very aggressive)
                    if greenDominance > 0.03 && green > 0.15 && red < 0.7 && blue < 0.7 {
                        if greenDominance > 0.10 {
                            alpha = 0.0
                        } else {
                            // Tight soft edge
                            let t = (greenDominance - 0.03) / 0.07
                            alpha = max(1.0 - t, 0.0)
                        }
                    }

                    // Catch green spill on edges (green tint on character edges)
                    if green > 0.3 && greenDominance > 0.01 && red < 0.65 && blue < 0.65 {
                        let spillStrength = greenDominance / max(green, 0.001)
                        if spillStrength > 0.10 {
                            let t = min((spillStrength - 0.10) / 0.10, 1.0)
                            alpha = min(alpha, 1.0 - t)
                        }
                    }

                    // Extra: catch dark/muted greens (shadows on green screen floor)
                    if green > 0.1 && greenDominance > 0.02 && green < 0.5 && red < 0.4 && blue < 0.4 {
                        alpha = 0.0
                    }

                    alpha = max(min(alpha, 1.0), 0.0)

                    // Premultiplied alpha
                    cubeData[offset]     = red * alpha
                    cubeData[offset + 1] = green * alpha
                    cubeData[offset + 2] = blue * alpha
                    cubeData[offset + 3] = alpha
                    offset += 4
                }
            }
        }

        return Data(bytes: cubeData, count: count * MemoryLayout<Float>.size)
    }

    // MARK: - Unread Message Dot (disabled)

    func showUnreadDot() {
        // Disabled — no floating dot
    }

    func hideUnreadDot() {
        hasUnreadMessages = false
        unreadDotWindow?.orderOut(nil)
        unreadDotWindow = nil
    }

    // MARK: - Right-Click Context Menu

    func handleRightClick(at location: NSPoint) {
        let menu = NSMenu()
        menu.addItem(withTitle: "Copy Last Response", action: #selector(contextCopyLastResponse), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Clear Chat", action: #selector(contextClearChat), keyEquivalent: "").target = self
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Restart Agent", action: #selector(contextRestartAgent), keyEquivalent: "").target = self
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Export Chat", action: #selector(exportChat), keyEquivalent: "").target = self
        guard let contentView = window?.contentView else { return }
        NSMenu.popUpContextMenu(menu, with: NSApp.currentEvent ?? NSEvent(), for: contentView)
    }

    @objc private func contextCopyLastResponse() {
        guard let history = session?.history else { return }
        if let last = history.last(where: { $0.role == .assistant }) {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(last.text, forType: .string)
        }
    }

    @objc private func contextClearChat() {
        terminalView?.clearChat()
        session?.clearHistory()
    }

    @objc private func contextRestartAgent() {
        session?.terminate()
        session = nil
        terminalView?.clearChat()
        // Session will be recreated on next popover open
    }

    // MARK: - Click Handling & Popover

    func handleClick() {
        if isOnboarding {
            openOnboardingPopover()
            return
        }
        if isIdleForPopover {
            closePopover()
        } else {
            openPopover()
        }
    }

    private func openOnboardingPopover() {
        showingCompletion = false
        hideBubble()

        isIdleForPopover = true
        isWalking = false
        isPaused = true
        queuePlayer.pause()
        queuePlayer.seek(to: .zero)

        if popoverWindow == nil {
            createPopoverWindow()
        }

        // Show static welcome message instead of Claude terminal
        terminalView?.inputField.isEditable = false
        terminalView?.inputField.placeholderString = ""
        let welcome = """
        hey! we're your lil dock agents.

        click any of us to open a Claude AI chat. we'll walk around while you work and let you know when Claude's thinking.

        check the menu bar icon (top right) for themes, sounds, and more options.

        click anywhere outside to dismiss, then click us again to start chatting.
        """
        terminalView?.appendStreamingText(welcome)
        terminalView?.endStreaming()

        updatePopoverPosition()
        popoverWindow?.orderFrontRegardless()

        // Set up click-outside to dismiss and complete onboarding
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            self?.closeOnboarding()
        }
        escapeKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.closeOnboarding(); return nil }
            return event
        }
    }

    private func closeOnboarding() {
        if let monitor = clickOutsideMonitor { NSEvent.removeMonitor(monitor); clickOutsideMonitor = nil }
        if let monitor = escapeKeyMonitor { NSEvent.removeMonitor(monitor); escapeKeyMonitor = nil }
        popoverWindow?.orderOut(nil)
        popoverWindow = nil
        terminalView = nil
        isIdleForPopover = false
        isOnboarding = false
        isPaused = true
        pauseEndTime = CACurrentMediaTime() + Double.random(in: 1.0...3.0)
        queuePlayer.seek(to: .zero)
        controller?.completeOnboarding()
    }

    func openPopover() {
        // Close any other open popover
        if let siblings = controller?.characters {
            for sibling in siblings where sibling !== self && sibling.isIdleForPopover {
                sibling.closePopover()
            }
        }

        isIdleForPopover = true
        isWalking = false
        isPaused = true
        queuePlayer.pause()
        queuePlayer.seek(to: .zero)

        // Always clear any bubble (thinking or completion) when popover opens
        showingCompletion = false
        hideBubble()

        if session == nil {
            let newSession = AgentProvider.current.createSession(agentName: agentName)
            session = newSession
            wireSession(newSession)
            newSession.start()

            // Load persisted chat history (Feature 1)
            if let name = agentName, let claudeSession = newSession as? ClaudeSession {
                let saved = ChatHistoryManager.shared.load(agentName: name)
                if !saved.isEmpty {
                    claudeSession.loadHistory(saved)
                }
            }
        }

        if popoverWindow == nil || popoverWindow?.frame.width != popoverSize.width {
            popoverWindow?.orderOut(nil)
            popoverWindow = nil
            createPopoverWindow()
        }

        if let terminal = terminalView, let session = session, !session.history.isEmpty {
            terminal.replayHistory(session.history)
        }

        // Force exact size before showing (prevents Auto Layout drift)
        if let pop = popoverWindow, pop.frame.size != popoverSize {
            pop.setContentSize(popoverSize)
        }
        updatePopoverPosition()

        // Clear unread indicator
        hideUnreadDot()

        // Scale-up animation on open
        if let pop = popoverWindow {
            pop.alphaValue = 0
            pop.orderFrontRegardless()
            pop.makeKey()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                pop.animator().alphaValue = 1.0
            }
        }

        // Restore last panel
        if lastPanel != .chat {
            switchToPanel(lastPanel)
        } else if let terminal = terminalView {
            popoverWindow?.makeFirstResponder(terminal.inputField)
        }

        // Remove old monitors before adding new ones
        removeEventMonitors()

        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, let popover = self.popoverWindow, let window = self.window else { return }
            let popoverFrame = popover.frame
            let charFrame = window.frame
            if !popoverFrame.contains(NSEvent.mouseLocation) && !charFrame.contains(NSEvent.mouseLocation) {
                self.closePopover()
            }
        }

        escapeKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.closePopover()
                return nil
            }
            // Cmd+number shortcuts for panel switching
            if event.modifierFlags.contains(.command) {
                switch event.charactersIgnoringModifiers {
                case "1": self?.switchToPanel(.chat);     return nil
                case "2": self?.switchToPanel(.tasks);    return nil
                case "3": self?.switchToPanel(.git);      return nil
                case "4": self?.switchToPanel(.activity); return nil
                case "5": self?.switchToPanel(.settings); return nil
                case "f": self?.switchToPanel(.search);   return nil
                case "k": self?.toggleCommandPalette();    return nil
                default: break
                }
            }
            return event
        }
    }

    func closePopover() {
        guard isIdleForPopover else { return }

        popoverWindow?.orderOut(nil)
        removeEventMonitors()

        isIdleForPopover = false

        // If still waiting for a response, show thinking bubble immediately
        // If completion came while popover was open, show completion bubble
        if showingCompletion {
            // Reset expiry so user gets the full 3s from now
            completionBubbleExpiry = CACurrentMediaTime() + 3.0
            showBubble(text: currentPhrase, isCompletion: true)
        } else if isAgentBusy {
            // Force a fresh phrase pick and show immediately
            currentPhrase = ""
            lastPhraseUpdate = 0
            updateThinkingPhrase()
            showBubble(text: currentPhrase, isCompletion: false)
        }

        let delay = Double.random(in: 2.0...5.0)
        pauseEndTime = CACurrentMediaTime() + delay
    }

    private func removeEventMonitors() {
        if let monitor = clickOutsideMonitor {
            NSEvent.removeMonitor(monitor)
            clickOutsideMonitor = nil
        }
        if let monitor = escapeKeyMonitor {
            NSEvent.removeMonitor(monitor)
            escapeKeyMonitor = nil
        }
    }

    var resolvedTheme: PopoverTheme {
        (themeOverride ?? PopoverTheme.current).withCharacterColor(characterColor).withCustomFont()
    }

    func createPopoverWindow() {
        let t = resolvedTheme
        let popoverWidth: CGFloat = popoverSize.width
        let popoverHeight: CGFloat = popoverSize.height
        let arrowHeight: CGFloat = 8
        let totalHeight: CGFloat = popoverHeight + arrowHeight
        let sideW = Self.sidebarWidth
        let rightW = Self.rightSidebarWidth
        let centerW = popoverWidth - sideW - rightW

        let win = KeyableWindow(
            contentRect: CGRect(x: 0, y: 0, width: popoverWidth, height: totalHeight),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 10)
        win.collectionBehavior = [.canJoinAllSpaces, .stationary]
        win.appearance = NSAppearance(named: .aqua)
        win.contentMinSize = NSSize(width: popoverWidth, height: totalHeight)
        win.contentMaxSize = NSSize(width: popoverWidth, height: totalHeight)

        let container = NSView(frame: NSRect(x: 0, y: arrowHeight, width: popoverWidth, height: popoverHeight))
        container.wantsLayer = true
        container.layer?.backgroundColor = t.popoverBg.cgColor
        container.layer?.cornerRadius = 14
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 0.5
        container.layer?.borderColor = NSColor(white: 0.90, alpha: 0.3).cgColor
        container.translatesAutoresizingMaskIntoConstraints = false

        // ════════════════════════════════════════════════
        // LEFT ICON SIDEBAR (dark, 48px wide, scrollable)
        // ════════════════════════════════════════════════
        let sidebar = NSView(frame: NSRect(x: 0, y: 0, width: sideW, height: popoverHeight))
        sidebar.wantsLayer = true
        sidebar.layer?.backgroundColor = t.sidebarBg.cgColor
        container.addSubview(sidebar)
        leftSidebarView = sidebar

        // Icon container (flipped so Y=0 is top; reserves bottom 54px for settings+export)
        let sidebarBottomReserved: CGFloat = 54
        let sidebarIconContainer = SidebarFlippedContainer(frame: NSRect(x: 0, y: sidebarBottomReserved, width: sideW, height: popoverHeight - sidebarBottomReserved))
        sidebarIconContainer.wantsLayer = true
        sidebar.addSubview(sidebarIconContainer)

        // Agent-colored active tint for sidebar (white for dark agents like Clawrence)
        let sidebarActiveTint: NSColor = {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            characterColor.usingColorSpace(.sRGB)?.getRed(&r, green: &g, blue: &b, alpha: nil)
            let brightness = r * 0.299 + g * 0.587 + b * 0.114
            return brightness < 0.35 ? NSColor.white : characterColor
        }()

        // Sidebar icons — vertical, top to bottom (into scrollable container)
        let iconBtnSize: CGFloat = 26
        let iconGap: CGFloat = 8
        var iconY: CGFloat = 8  // start from top with padding (flipped clip, so Y grows downward)

        func addSidebarIcon(_ symbol: String, tooltip: String, action: Selector) -> NSButton {
            let btn = HoverButton(frame: NSRect(x: (sideW - iconBtnSize) / 2, y: iconY, width: iconBtnSize, height: iconBtnSize))
            btn.bezelStyle = .inline
            btn.isBordered = false
            let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)?.withSymbolConfiguration(config)
            btn.contentTintColor = t.sidebarIconColor
            btn.hoverColor = sidebarActiveTint
            btn.target = self
            btn.action = action
            btn.toolTip = tooltip
            sidebarIconContainer.addSubview(btn)
            iconY += iconBtnSize + iconGap
            return btn
        }

        func addSidebarCustomIcon(_ assetName: String, tooltip: String, action: Selector) -> NSButton {
            let btn = HoverButton(frame: NSRect(x: (sideW - iconBtnSize) / 2, y: iconY, width: iconBtnSize, height: iconBtnSize))
            btn.bezelStyle = .inline
            btn.isBordered = false
            if let img = NSImage(named: assetName) {
                img.isTemplate = true
                img.size = NSSize(width: 16, height: 16)
                btn.image = img
            }
            btn.contentTintColor = t.sidebarIconColor
            btn.hoverColor = sidebarActiveTint
            btn.imageScaling = .scaleProportionallyDown
            btn.target = self
            btn.action = action
            btn.toolTip = tooltip
            sidebarIconContainer.addSubview(btn)
            iconY += iconBtnSize + iconGap
            return btn
        }

        func addSidebarSpacer(_ height: CGFloat = 14) {
            iconY += height
        }

        // Core navigation
        let dashBtn = addSidebarCustomIcon("DashboardIcon", tooltip: "Dashboard", action: #selector(toggleDashboardPanel))
        dashBtn.image?.size = NSSize(width: 15, height: 15)
        dashboardButton = dashBtn

        let chatBtn = addSidebarIcon("ellipsis.bubble", tooltip: "Chat", action: #selector(goToChat))
        chatButton = chatBtn

        inboxButton = addSidebarIcon("tray.fill", tooltip: "Inbox", action: #selector(showInbox))

        let todoBtn = addSidebarCustomIcon("JiraIcon", tooltip: "Jira tasks", action: #selector(toggleTaskPanel))
        todoButton = todoBtn

        let cmdsBtn = addSidebarIcon("bolt.fill", tooltip: "Quick commands", action: #selector(toggleCommandsPanel))
        commandsButton = cmdsBtn

        addSidebarSpacer()

        // Tools
        let skillsBtn = addSidebarIcon("sparkles", tooltip: "Skills", action: #selector(toggleSkillsPanel))
        let skillsConfig = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        skillsBtn.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "Skills")?.withSymbolConfiguration(skillsConfig)
        skillsButton = skillsBtn

        let gitBtn = addSidebarCustomIcon("GitHubIcon", tooltip: "Git", action: #selector(toggleGitPanel))
        if let img = gitBtn.image { img.size = NSSize(width: 18, height: 18) }
        gitButton = gitBtn

        let n8nBtn = addSidebarCustomIcon("N8nIcon", tooltip: "n8n Workflows", action: #selector(toggleN8nPanel))
        if let img = n8nBtn.image { img.size = NSSize(width: 18, height: 18) }
        n8nButton = n8nBtn

        let cronBtn = addSidebarIcon("clock.arrow.2.circlepath", tooltip: "Scheduled jobs", action: #selector(toggleCronPanel))
        cronButton = cronBtn

        addSidebarSpacer()

        // Collaboration
        let tsBtn = addSidebarIcon("person.3.fill", tooltip: "Team Status", action: #selector(showTeamOverview))
        teamStatusButton = tsBtn

        // Clawrence-only icons
        if agentName == "clawrence" {
            addSidebarSpacer()
            let orgBtn = addSidebarCustomIcon("OrgChartIcon", tooltip: "Org Chart", action: #selector(toggleOrgChartPanel))
            if let img = orgBtn.image { img.size = NSSize(width: 18, height: 18) }
            orgChartButton = orgBtn
            let calBtn = addSidebarIcon("calendar", tooltip: "Calendar", action: #selector(showCalendarView))
            let calConfig = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)
            calBtn.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "Calendar")?.withSymbolConfiguration(calConfig)
            let budgetBtn = addSidebarIcon("dollarsign.circle", tooltip: "Budget", action: #selector(showBudget))
            let budgetConfig = NSImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            budgetBtn.image = NSImage(systemSymbolName: "dollarsign.circle", accessibilityDescription: "Budget")?.withSymbolConfiguration(budgetConfig)
        }

        // Bottom-pinned icons: export + settings
        let bottomIconSize: CGFloat = iconBtnSize
        let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)

        let settingsBtn = HoverButton(frame: NSRect(x: (sideW - bottomIconSize) / 2, y: 10, width: bottomIconSize, height: bottomIconSize))
        settingsBtn.bezelStyle = .inline
        settingsBtn.isBordered = false
        settingsBtn.image = NSImage(systemSymbolName: "gear", accessibilityDescription: "Settings")?.withSymbolConfiguration(config)
        settingsBtn.contentTintColor = t.sidebarIconColor
        settingsBtn.hoverColor = sidebarActiveTint
        settingsBtn.target = self
        settingsBtn.action = #selector(toggleSettingsPanel)
        settingsBtn.toolTip = "Settings"
        sidebar.addSubview(settingsBtn)
        settingsButton = settingsBtn

        let exportBtn = HoverButton(frame: NSRect(x: (sideW - bottomIconSize) / 2, y: 10 + bottomIconSize + iconGap, width: bottomIconSize, height: bottomIconSize))
        exportBtn.bezelStyle = .inline
        exportBtn.isBordered = false
        exportBtn.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Export")?.withSymbolConfiguration(config)
        exportBtn.contentTintColor = t.sidebarIconColor
        exportBtn.hoverColor = sidebarActiveTint
        exportBtn.target = self
        exportBtn.action = #selector(exportChat)
        exportBtn.toolTip = "Export chat"
        sidebar.addSubview(exportBtn)

        // Back button reference (not used in command center layout)
        backButton = nil

        // ════════════════════════════════════════════════
        // CENTER COLUMN (content area — no title bar, info is in right sidebar)
        // ════════════════════════════════════════════════

        // Hidden status label (still updated by updateStatusLabel for right sidebar sync)
        let statusPill = NSView(frame: .zero)
        statusPill.isHidden = true
        container.addSubview(statusPill)
        let sLabel = NSTextField(labelWithString: "● ready")
        sLabel.isHidden = true
        statusPill.addSubview(sLabel)
        statusLabel = sLabel
        statusPillView = statusPill

        // DM/Group toggle for Clawrence — floating at top of center column
        let toggleBarHeight: CGFloat = agentName == "clawrence" ? 30 : 0
        if agentName == "clawrence" {
            let pillWidth: CGFloat = 120
            let pillHeight: CGFloat = 22
            let togglePill = NSView(frame: NSRect(x: sideW + (centerW - pillWidth) / 2, y: popoverHeight - pillHeight - 4, width: pillWidth, height: pillHeight))
            togglePill.wantsLayer = true
            togglePill.layer?.cornerRadius = pillHeight / 2
            togglePill.layer?.backgroundColor = t.inputBg.cgColor
            togglePill.layer?.borderWidth = 0.5
            togglePill.layer?.borderColor = NSColor(white: 0.92, alpha: 0.5).cgColor

            let dmBtn = NSButton(frame: NSRect(x: 2, y: 2, width: pillWidth / 2 - 2, height: pillHeight - 4))
            dmBtn.bezelStyle = .inline
            dmBtn.isBordered = false
            dmBtn.title = "DM"
            dmBtn.font = NSFont.systemFont(ofSize: 10, weight: .bold)
            dmBtn.wantsLayer = true
            dmBtn.layer?.cornerRadius = (pillHeight - 4) / 2
            dmBtn.layer?.backgroundColor = NSColor.white.cgColor
            dmBtn.layer?.borderWidth = 1
            dmBtn.layer?.borderColor = NSColor(white: 0.82, alpha: 0.6).cgColor
            dmBtn.contentTintColor = NSColor(white: 0.15, alpha: 1.0)
            dmBtn.tag = 0
            dmBtn.target = self
            dmBtn.action = #selector(chatModeChanged(_:))
            togglePill.addSubview(dmBtn)

            let grpBtn = NSButton(frame: NSRect(x: pillWidth / 2, y: 2, width: pillWidth / 2 - 2, height: pillHeight - 4))
            grpBtn.bezelStyle = .inline
            grpBtn.isBordered = false
            grpBtn.title = "Group"
            grpBtn.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
            grpBtn.wantsLayer = true
            grpBtn.layer?.cornerRadius = (pillHeight - 4) / 2
            grpBtn.layer?.backgroundColor = NSColor(white: 0.96, alpha: 0.5).cgColor
            grpBtn.contentTintColor = t.textDim
            grpBtn.tag = 1
            grpBtn.target = self
            grpBtn.action = #selector(chatModeChanged(_:))
            togglePill.addSubview(grpBtn)

            // Unread badge dot on Group button
            let badgeDot = NSView(frame: NSRect(x: pillWidth - 10, y: pillHeight - 10, width: 8, height: 8))
            badgeDot.wantsLayer = true
            badgeDot.layer?.cornerRadius = 4
            badgeDot.layer?.backgroundColor = NSColor(red: 0.9, green: 0.25, blue: 0.2, alpha: 1.0).cgColor
            badgeDot.isHidden = true
            togglePill.addSubview(badgeDot)
            groupChatBadge = badgeDot

            // Wire coordinator badge updates
            GroupChatCoordinator.shared.onUnreadCountChanged = { [weak self] count in
                DispatchQueue.main.async {
                    // Only show badge when not in group chat mode
                    self?.groupChatBadge?.isHidden = count == 0 || (self?.isGroupChatMode ?? false)
                }
            }

            container.addSubview(togglePill)
            chatModeToggle = togglePill
        }

        // Content frame for all panel views — full height (minus toggle bar for Clawrence)
        let contentFrame = NSRect(x: sideW, y: 0, width: centerW, height: popoverHeight - toggleBarHeight)

        // White background for center content area
        let centerBg = NSView(frame: contentFrame)
        centerBg.wantsLayer = true
        centerBg.layer?.backgroundColor = NSColor.white.cgColor
        centerBg.autoresizingMask = [.width, .height]
        container.addSubview(centerBg)

        let terminal = TerminalView(frame: contentFrame)
        terminal.characterColor = characterColor
        terminal.characterName = displayName
        terminal.themeOverride = themeOverride
        terminal.autoresizingMask = [.width, .height]
        terminal.onSendMessage = { [weak self] message in
            self?.session?.send(message: message)
            self?.activityView?.addEntry(type: .message, summary: message)
            self?.logActivity(summary: "Sent: \(String(message.prefix(60)))")
            self?.terminalView?.showTypingIndicator()
        }
        container.addSubview(terminal)

        // Group chat view (Clawrence only)
        if agentName == "clawrence" {
            let gc = GroupChatView(frame: contentFrame)
            gc.themeOverride = themeOverride
            gc.autoresizingMask = [.width, .height]
            gc.isHidden = true
            container.addSubview(gc)
            groupChatView = gc
        }

        // All panel views (hidden by default)
        let skills = AgentSkillsView(frame: contentFrame, agentName: agentName ?? displayName.lowercased(), displayName: displayName, theme: t)
        skills.autoresizingMask = [.width, .height]
        skills.isHidden = true
        container.addSubview(skills)

        let cron = AgentCronView(frame: contentFrame, agentName: agentName ?? displayName.lowercased(), theme: t)
        cron.autoresizingMask = [.width, .height]
        cron.isHidden = true
        container.addSubview(cron)

        let cmds = AgentQuickCommandsView(frame: contentFrame, agentName: agentName ?? displayName.lowercased(), displayName: displayName, theme: t)
        cmds.autoresizingMask = [.width, .height]
        cmds.isHidden = true
        container.addSubview(cmds)

        let git = AgentGitView(frame: contentFrame, agentName: agentName ?? displayName.lowercased(), theme: t)
        git.autoresizingMask = [.width, .height]
        git.isHidden = true
        container.addSubview(git)

        let n8n = AgentN8nView(frame: contentFrame, agentName: agentName ?? displayName.lowercased(), theme: t)
        n8n.autoresizingMask = [.width, .height]
        n8n.isHidden = true
        container.addSubview(n8n)

        let activity = AgentActivityView(frame: contentFrame, displayName: displayName, theme: t)
        activity.autoresizingMask = [.width, .height]
        activity.isHidden = true
        container.addSubview(activity)

        let ho = AgentHandoffView(frame: contentFrame, agentName: agentName ?? displayName.lowercased(), displayName: displayName, theme: t)
        ho.autoresizingMask = [.width, .height]
        ho.isHidden = true
        container.addSubview(ho)

        let settings = AgentSettingsView(frame: contentFrame, agentName: agentName ?? displayName.lowercased(), displayName: displayName, theme: t)
        settings.autoresizingMask = [.width, .height]
        settings.isHidden = true
        container.addSubview(settings)

        let search = AgentSearchView(frame: contentFrame, displayName: displayName, theme: t)
        search.autoresizingMask = [.width, .height]
        search.isHidden = true
        container.addSubview(search)

        let pinned = PinnedMessagesView(frame: contentFrame, displayName: displayName, theme: t)
        pinned.autoresizingMask = [.width, .height]
        pinned.isHidden = true
        container.addSubview(pinned)

        // Clawrence-only panels
        var teamStatus: TeamStatusView?
        var calView: AgentCalendarView?
        // Inbox — available to all agents
        let ibx = InboxView(frame: contentFrame)
        ibx.autoresizingMask = [.width, .height]
        ibx.isHidden = true
        container.addSubview(ibx)
        inboxView = ibx

        // Jira Kanban — available to all agents
        let kb = JiraKanbanView(frame: contentFrame, theme: t, agentFilter: agentName)
        kb.autoresizingMask = [.width, .height]
        kb.isHidden = true
        container.addSubview(kb)
        kanbanView = kb
        kb.onAssignWork = { [weak self] key, summary in
            self?.switchToPanel(.chat)
            self?.session?.send(message: "Work on Jira ticket \(key): \(summary). Transition it to In Progress and start working on it now.")
        }

        // Budget — available to all agents
        let bv = BudgetDashboardView(frame: contentFrame, theme: t)
        bv.autoresizingMask = [.width, .height]
        bv.isHidden = true
        container.addSubview(bv)
        budgetView = bv

        if agentName == "clawrence" {
            let ts = TeamStatusView(frame: contentFrame, theme: t)
            ts.autoresizingMask = [.width, .height]
            ts.isHidden = true
            container.addSubview(ts)
            teamStatus = ts

            let cv = AgentCalendarView(frame: contentFrame, theme: t)
            cv.autoresizingMask = [.width, .height]
            cv.isHidden = true
            container.addSubview(cv)
            calView = cv

            let org = OrgChartView(frame: contentFrame, agentName: agentName ?? "clawrence", displayName: displayName, theme: t)
            org.autoresizingMask = [.width, .height]
            org.isHidden = true
            container.addSubview(org)
            orgChartView = org

            // Wire up org chart handoff
            org.onHandoff = { [weak self] targetAgent, targetName, context in
                guard let self = self else { return }
                self.session?.send(message: "Hand off to \(targetName): \(context)")
            }
        }

        // Dashboard (available to all agents)
        let dv = DashboardView(frame: contentFrame, agentName: agentName ?? displayName.lowercased(), displayName: displayName, theme: t)
        dv.autoresizingMask = [.width, .height]
        dv.isHidden = true
        container.addSubview(dv)
        dashboardView = dv

        // Handoff moved to Org Chart page, Team Status has its own page
        // Point activityView to the dashboard's embedded one so entries show there
        if let embeddedActivity = dv.activityView {
            activityView = embeddedActivity
        }

        // ════════════════════════════════════════════════
        // RIGHT SIDEBAR (agent details, team roster)
        // ════════════════════════════════════════════════
        let rightSidebar = CommandCenterSidebar(
            frame: NSRect(x: sideW + centerW, y: 0, width: rightW, height: popoverHeight),
            theme: t,
            characterColor: characterColor,
            displayName: displayName,
            agentName: agentName
        )
        container.addSubview(rightSidebar)
        rightSidebarView = rightSidebar

        // Vertical separator between center and right sidebar
        let rightSep = NSView(frame: NSRect(x: sideW + centerW - 0.5, y: 0, width: 1, height: popoverHeight))
        rightSep.wantsLayer = true
        rightSep.layer?.backgroundColor = NSColor(white: 0.90, alpha: 0.3).cgColor
        container.addSubview(rightSep)
        rightSidebarSeparator = rightSep

        // Start with dashboard visible (hide chat which was old default)
        dv.isHidden = false
        terminal.isHidden = true
        chatModeToggle?.isHidden = true  // DM/Group toggle only visible on Chat page

        // ════════════════════════════════════════════════
        // OUTER WRAPPER + ARROW
        // ════════════════════════════════════════════════
        let outerView = NSView(frame: NSRect(x: 0, y: 0, width: popoverWidth, height: totalHeight))
        outerView.addSubview(container)

        let arrowWidth: CGFloat = 12
        let arrow = PopoverArrowView(frame: NSRect(
            x: (popoverWidth - arrowWidth) / 2, y: 0,
            width: arrowWidth, height: arrowHeight
        ))
        arrow.fillColor = t.popoverBg
        arrow.strokeColor = NSColor(white: 0.90, alpha: 0.3)
        outerView.addSubview(arrow)

        win.contentView = outerView

        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: outerView.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: outerView.trailingAnchor),
            container.topAnchor.constraint(equalTo: outerView.topAnchor),
            container.bottomAnchor.constraint(equalTo: outerView.bottomAnchor, constant: -arrowHeight),
            container.widthAnchor.constraint(equalToConstant: popoverWidth),
            container.heightAnchor.constraint(equalToConstant: popoverHeight),
        ])

        popoverWindow = win
        terminalView = terminal
        skillsView = skills
        cronView = cron
        quickCommandsView = cmds
        gitView = git
        n8nView = n8n
        activityView = activity
        handoffView = ho
        settingsView = settings
        searchView = search
        pinnedView = pinned
        teamStatusView = teamStatus
        calendarView = calView
        activePanel = .dashboard

        // Wire up quick commands: send the command in the background without switching pages
        cmds.onRunCommand = { [weak self] command in
            self?.session?.send(message: command)
            // Show a brief "Sent!" toast on the commands view
            self?.showCommandSentToast(in: cmds)
        }
        cmds.onCreateJiraTicket = { [weak self] in
            self?.showJiraQuickCreate()
        }

        // Wire up handoff: send context to the target agent via Clawrence as coordinator
        ho.onHandoff = { [weak self] targetAgent, targetName, context in
            guard let self = self else { return }
            self.switchToPanel(.chat)
            self.session?.send(message: "Hand off the following to \(targetName) (\(targetAgent)): \(context). Coordinate with them to ensure a smooth transition.")
        }

    }

    // MARK: - Panel Switching

    private func switchToPanel(_ panel: PopoverPanel) {
        let t = resolvedTheme
        let wasPanel = activePanel

        // If tapping same panel, go back to chat
        let target: PopoverPanel = (wasPanel == panel && panel != .chat) ? .chat : panel

        activePanel = target
        lastPanel = target

        let allPanelViews: [NSView?] = [terminalView, kanbanView, skillsView, cronView,
            quickCommandsView, gitView, n8nView, activityView, handoffView,
            settingsView, searchView, pinnedView, teamStatusView, calendarView,
            inboxView, budgetView, dashboardView, orgChartView]

        // Hide all panels
        for v in allPanelViews { v?.isHidden = true }
        groupChatView?.isHidden = true
        chatModeToggle?.isHidden = true

        // Reset all sidebar button tints and remove active indicator
        let allButtons = [chatButton, todoButton, skillsButton, cronButton, commandsButton,
                          gitButton, n8nButton, activityButton, handoffButton,
                          settingsButton, searchButton, dashboardButton, orgChartButton, teamStatusButton, inboxButton]
        for btn in allButtons { btn?.contentTintColor = t.sidebarIconColor }
        activeIndicatorBar?.removeFromSuperview()
        activeIndicatorBar = nil
        activeIndicatorBarExtra?.removeFromSuperview()
        activeIndicatorBarExtra = nil

        // Resolve target view and button
        let targetView = viewForPanel(target)
        let targetButton = buttonForPanel(target)

        // Ensure all panels have opaque white backgrounds for the center column
        for v in allPanelViews {
            if let v = v {
                v.wantsLayer = true
                if v.layer?.backgroundColor == nil {
                    v.layer?.backgroundColor = NSColor.white.cgColor
                }
            }
        }

        // Show/hide right sidebar — only visible on Dashboard
        let showRightSidebar = (target == .dashboard)
        rightSidebarView?.isHidden = !showRightSidebar
        rightSidebarSeparator?.isHidden = !showRightSidebar

        // Resize all panels to fill available width
        let sideW = Self.sidebarWidth
        let rightW = showRightSidebar ? Self.rightSidebarWidth : 0
        let newCenterW = popoverSize.width - sideW - rightW
        let ph = popoverSize.height
        let toggleBarHeight: CGFloat = (agentName == "clawrence") ? 28 : 0
        let newFrame = NSRect(x: sideW, y: 0, width: newCenterW, height: ph - toggleBarHeight)

        for v in allPanelViews {
            v?.frame = newFrame
        }
        terminalView?.frame = newFrame
        groupChatView?.frame = newFrame

        // Reposition DM/Group toggle pill to center of new width
        if let toggle = chatModeToggle {
            let pillWidth = toggle.frame.width
            let pillX = sideW + (newCenterW - pillWidth) / 2
            toggle.frame.origin.x = pillX
        }

        // Show target panel with cross-fade
        targetView?.alphaValue = 0
        targetView?.isHidden = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            targetView?.animator().alphaValue = 1.0
        }
        // Agent-colored active tint (white for dark agents)
        let activeTint: NSColor = {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            characterColor.usingColorSpace(.sRGB)?.getRed(&r, green: &g, blue: &b, alpha: nil)
            let brightness = r * 0.299 + g * 0.587 + b * 0.114
            return brightness < 0.35 ? NSColor.white : characterColor
        }()
        targetButton?.contentTintColor = activeTint

        // Show/hide back button based on active panel
        backButton?.isHidden = (target == .chat)

        // Add rounded background pill + left-edge bar on the active sidebar button
        if let btn = targetButton, let sidebar = leftSidebarView {
            let btnInSidebar = btn.superview?.convert(btn.frame, to: sidebar) ?? btn.frame

            // Background pill behind the icon
            let pillInset: CGFloat = 4
            let pillRect = btnInSidebar.insetBy(dx: -pillInset, dy: -pillInset)
            let pill = NSView(frame: pillRect)
            pill.wantsLayer = true
            pill.layer?.cornerRadius = 8
            pill.layer?.backgroundColor = activeTint.withAlphaComponent(0.15).cgColor
            sidebar.addSubview(pill, positioned: .below, relativeTo: btn.superview)

            // Left-edge accent bar
            let barHeight: CGFloat = 20
            let barY = btnInSidebar.midY - barHeight / 2
            let bar = NSView(frame: NSRect(x: 0, y: barY, width: 3, height: barHeight))
            bar.wantsLayer = true
            bar.layer?.cornerRadius = 1.5
            bar.layer?.backgroundColor = activeTint.cgColor
            sidebar.addSubview(bar)

            // Store pill as the indicator (bar is a child detail)
            activeIndicatorBar = pill
            activeIndicatorBarExtra = bar
        }

        // Panel-specific actions
        switch target {
        case .chat:
            // Show DM/Group toggle if this agent has it (Clawrence)
            chatModeToggle?.isHidden = false
            if isGroupChatMode {
                // In group mode: show group chat, hide terminal
                terminalView?.isHidden = true
                groupChatView?.isHidden = false
                popoverWindow?.makeFirstResponder(groupChatView?.inputField)
            } else {
                // In DM mode: show terminal, hide group chat
                groupChatView?.isHidden = true
                if let terminal = terminalView {
                    popoverWindow?.makeFirstResponder(terminal.inputField)
                }
            }
        case .tasks:    kanbanView?.reload()
        case .cron:     cronView?.reload()
        case .git:      gitView?.reload()
        case .n8n:      n8nView?.reload()
        case .activity:
            hasUnreadError = false
        case .teamStatus: updateTeamStatusPanel()
        case .calendar: calendarView?.reload()
        case .inbox: inboxView?.reload()
        case .budget: budgetView?.reload()
        case .dashboard: dashboardView?.reload()
        default: break
        }

    }

    private func viewForPanel(_ panel: PopoverPanel) -> NSView? {
        switch panel {
        case .chat: return terminalView
        case .tasks: return kanbanView
        case .skills: return skillsView
        case .cron: return cronView
        case .commands: return quickCommandsView
        case .git: return gitView
        case .n8n: return n8nView
        case .activity: return activityView
        case .handoff: return handoffView
        case .settings: return settingsView
        case .search: return searchView
        case .pinned: return pinnedView
        case .teamStatus: return teamStatusView
        case .calendar: return calendarView
        case .inbox: return inboxView
        case .budget: return budgetView
        case .dashboard: return dashboardView
        case .orgChart: return orgChartView
        }
    }

    private func buttonForPanel(_ panel: PopoverPanel) -> NSButton? {
        switch panel {
        case .tasks: return todoButton
        case .skills: return skillsButton
        case .cron: return cronButton
        case .commands: return commandsButton
        case .git: return gitButton
        case .n8n: return n8nButton
        case .activity: return activityButton
        case .handoff: return handoffButton
        case .settings: return settingsButton
        case .search: return searchButton
        case .chat: return chatButton
        case .dashboard: return dashboardButton
        case .orgChart: return orgChartButton
        case .teamStatus: return teamStatusButton
        case .inbox: return inboxButton
        default: return nil
        }
    }

    @objc private func chatModeChanged(_ sender: NSButton) {
        let t = resolvedTheme
        let isGroup = sender.tag == 1
        isGroupChatMode = isGroup

        // Update toggle pill appearance — active gets white bg + border, inactive is clear
        if let pill = sender.superview {
            for sub in pill.subviews {
                if let btn = sub as? NSButton {
                    let active = (btn.tag == 1) == isGroup
                    btn.layer?.backgroundColor = active ? NSColor.white.cgColor : NSColor.clear.cgColor
                    btn.layer?.borderWidth = active ? 1 : 0
                    btn.layer?.borderColor = active ? NSColor(white: 0.82, alpha: 0.6).cgColor : nil
                    btn.contentTintColor = active ? NSColor(white: 0.15, alpha: 1.0) : t.textDim
                    btn.font = NSFont.systemFont(ofSize: 10, weight: active ? .bold : .semibold)
                }
            }
        }

        // Show/hide terminal vs group chat
        terminalView?.isHidden = isGroup
        groupChatView?.isHidden = !isGroup
        chatModeToggle?.isHidden = false  // Toggle always visible in chat mode

        if isGroup {
            // Set this view as active for the coordinator and replay transcript
            if let gc = groupChatView {
                GroupChatCoordinator.shared.activeView = gc
            }
            // Clear unread badge
            GroupChatCoordinator.shared.markCLIMessagesRead()
            groupChatBadge?.isHidden = true
            popoverWindow?.makeFirstResponder(groupChatView?.inputField)
        } else {
            if let terminal = terminalView {
                popoverWindow?.makeFirstResponder(terminal.inputField)
            }
        }
    }

    // MARK: - Command Palette

    private func toggleCommandPalette() {
        if let palette = commandPaletteView {
            if palette.isHidden {
                palette.configure(commands: buildCommandList())
                palette.activate()
            } else {
                palette.dismiss()
            }
            return
        }

        // First time — create the palette
        guard let container = popoverWindow?.contentView else { return }
        let palette = CommandPaletteView(frame: container.bounds)
        palette.autoresizingMask = [.width, .height]
        palette.onDismiss = { [weak self] in
            self?.commandPaletteView?.isHidden = true
        }
        container.addSubview(palette, positioned: .above, relativeTo: nil)
        commandPaletteView = palette

        palette.configure(commands: buildCommandList())
        palette.activate()
    }

    private func buildCommandList() -> [CommandPaletteView.Command] {
        var cmds: [CommandPaletteView.Command] = []

        // Navigation
        let panels: [(String, String, PopoverPanel)] = [
            ("message.fill", "Chat", .chat),
            ("checkmark.circle", "Tasks", .tasks),
            ("star.fill", "Skills", .skills),
            ("clock.arrow.circlepath", "Cron Jobs", .cron),
            ("terminal", "Commands", .commands),
            ("arrow.triangle.branch", "Git", .git),
            ("server.rack", "N8N Dashboard", .n8n),
            ("chart.line.uptrend.xyaxis", "Activity", .activity),
            ("arrow.right.arrow.left", "Handoff", .handoff),
            ("gearshape", "Settings", .settings),
            ("magnifyingglass", "Search", .search),
            ("person.3.fill", "Team Status", .teamStatus),
            ("calendar", "Calendar", .calendar),
            ("tray.fill", "Inbox", .inbox),
            ("dollarsign.circle", "Budget & Costs", .budget),
            ("square.grid.2x2", "Dashboard", .dashboard),
            ("person.3.sequence", "Org Chart", .orgChart),
        ]

        for (icon, title, panel) in panels {
            cmds.append(.init(
                id: "nav-\(title.lowercased())",
                icon: icon,
                title: title,
                subtitle: "Go to panel",
                category: "Navigation",
                action: { [weak self] in self?.switchToPanel(panel) }
            ))
        }

        // Agent commands
        let agents = ["clawrence", "minuel", "clawrice", "macgyver", "clawdia", "jensen"]
        let agentDisplayNames = ["Clawrence", "Minuel", "Clawrice", "MacGyver", "Clawdia", "Jensen"]
        let agentIcons = ["crown.fill", "headset", "brain.head.profile", "wrench.and.screwdriver.fill", "megaphone.fill", "shield.checkered"]

        for (i, agent) in agents.enumerated() {
            cmds.append(.init(
                id: "agent-\(agent)",
                icon: agentIcons[i],
                title: "@\(agentDisplayNames[i])",
                subtitle: "Message in group chat",
                category: "Agent",
                action: { [weak self] in
                    self?.switchToPanel(.chat)
                    if self?.agentName == "clawrence" {
                        self?.isGroupChatMode = true
                        self?.groupChatView?.isHidden = false
                        self?.terminalView?.isHidden = true
                        self?.groupChatView?.inputField.stringValue = "@\(agentDisplayNames[i]) "
                        self?.popoverWindow?.makeFirstResponder(self?.groupChatView?.inputField)
                    }
                }
            ))
        }

        // Actions
        cmds.append(.init(
            id: "action-group-chat",
            icon: "bubble.left.and.bubble.right.fill",
            title: "Group Chat",
            subtitle: "Switch to group chat",
            category: "Action",
            action: { [weak self] in
                self?.switchToPanel(.chat)
                self?.isGroupChatMode = true
                self?.groupChatView?.isHidden = false
                self?.terminalView?.isHidden = true
            }
        ))

        cmds.append(.init(
            id: "action-clear-chat",
            icon: "trash",
            title: "Clear Chat",
            subtitle: "Clear current conversation",
            category: "Action",
            action: { [weak self] in
                self?.terminalView?.clearChat()
            }
        ))

        cmds.append(.init(
            id: "action-export",
            icon: "square.and.arrow.up",
            title: "Export Chat",
            subtitle: "Save conversation to file",
            category: "Action",
            action: { [weak self] in
                self?.switchToPanel(.chat)
            }
        ))

        // Jira quick actions
        cmds.append(.init(
            id: "jira-create",
            icon: "plus.circle.fill",
            title: "Create Jira Ticket",
            subtitle: "Quick-create a task",
            category: "Jira",
            action: { [weak self] in
                self?.showJiraQuickCreate()
            }
        ))

        cmds.append(.init(
            id: "jira-my-tickets",
            icon: "ticket.fill",
            title: "My Tickets",
            subtitle: "View Kanban board",
            category: "Jira",
            action: { [weak self] in
                self?.switchToPanel(.tasks)
            }
        ))

        // Plugin-registered commands
        cmds.append(contentsOf: PluginManager.shared.commandPaletteEntries())

        return cmds
    }

    @objc private func goHome() { switchToPanel(.dashboard) }
    @objc private func goToChat() { switchToPanel(.chat) }
    @objc private func toggleTaskPanel() { switchToPanel(.tasks) }
    @objc private func toggleSkillsPanel() { switchToPanel(.skills) }
    @objc private func toggleCronPanel() { switchToPanel(.cron) }
    @objc private func toggleCommandsPanel() { switchToPanel(.commands) }
    @objc private func toggleGitPanel() { switchToPanel(.git) }
    @objc private func toggleN8nPanel() { switchToPanel(.n8n) }
    @objc private func toggleActivityPanel() { switchToPanel(.activity) }
    @objc private func toggleTeamStatusPanel() { switchToPanel(.teamStatus) }
    @objc private func toggleHandoffPanel() { switchToPanel(.handoff) }
    @objc private func toggleSettingsPanel() { switchToPanel(.settings) }
    @objc private func toggleSearchPanel() { switchToPanel(.search) }
    @objc private func showInbox() { switchToPanel(.inbox) }
    @objc private func showBudget() { switchToPanel(.budget) }
    @objc private func toggleDashboardPanel() { switchToPanel(.dashboard) }
    @objc private func toggleOrgChartPanel() { switchToPanel(.orgChart) }

    private func showCommandSentToast(in parentView: NSView) {
        let toast = NSView(frame: NSRect(x: 0, y: 0, width: 160, height: 36))
        toast.wantsLayer = true
        toast.layer?.cornerRadius = 18
        toast.layer?.backgroundColor = NSColor(red: 0.2, green: 0.75, blue: 0.4, alpha: 1.0).cgColor
        toast.layer?.shadowColor = NSColor.black.withAlphaComponent(0.15).cgColor
        toast.layer?.shadowOffset = CGSize(width: 0, height: 2)
        toast.layer?.shadowRadius = 6
        toast.layer?.shadowOpacity = 1

        let checkmark = NSTextField(labelWithString: "\u{2713}  Command Sent!")
        checkmark.font = .systemFont(ofSize: 12, weight: .semibold)
        checkmark.textColor = .white
        checkmark.alignment = .center
        checkmark.translatesAutoresizingMaskIntoConstraints = false
        toast.addSubview(checkmark)
        NSLayoutConstraint.activate([
            checkmark.centerXAnchor.constraint(equalTo: toast.centerXAnchor),
            checkmark.centerYAnchor.constraint(equalTo: toast.centerYAnchor),
        ])

        toast.frame.origin = CGPoint(
            x: (parentView.bounds.width - 160) / 2,
            y: parentView.bounds.height / 2 - 18
        )
        toast.alphaValue = 0
        parentView.addSubview(toast)

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            toast.animator().alphaValue = 1.0
        }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.3
                    toast.animator().alphaValue = 0
                }) {
                    toast.removeFromSuperview()
                }
            }
        }
    }

    private func showJiraQuickCreate() {
        let panel = JiraTicketCreatePanel(agentName: agentName ?? "clawrence")
        panel.onCreateTicket = { [weak self] project, summary, description, assignee, priority, issueType in
            let desc = description.isEmpty ? "Created from Command Center" : description
            DispatchQueue.global(qos: .userInitiated).async {
                let script = "\(NSHomeDirectory())/.claude/scripts/jira.sh"
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/bash")
                process.arguments = [script, "create", assignee, project, summary, desc, issueType]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                try? process.run()
                process.waitUntilExit()

                DispatchQueue.main.async {
                    self?.activityView?.addEntry(type: .response, summary: "Jira ticket created: \(summary) → @\(assignee)")
                    let gcScript = "\(NSHomeDirectory())/.claude/scripts/group-chat.sh"
                    let notify = Process()
                    notify.executableURL = URL(fileURLWithPath: "/bin/bash")
                    notify.arguments = [gcScript, "send", "paul", "Created Jira ticket: \(summary) → assigned to @\(assignee)", "channel"]
                    try? notify.run()
                }
            }
        }
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func showTeamOverview() {
        switchToPanel(.teamStatus)
        // Also fire the deadline prompt into chat so the agent thinks about upcoming work
        session?.send(message: "Show me our upcoming deadlines and scheduled tasks for the next 7 days across all agents.")
    }

    @objc private func showCalendarView() {
        switchToPanel(.calendar)
    }


    @objc private func exportChat() {
        guard let history = session?.history, !history.isEmpty else { return }
        let md = TerminalView.exportAsMarkdown(agentName: displayName, messages: history)

        // Copy to clipboard
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(md, forType: .string)

        // Also offer save dialog
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(displayName.lowercased())-chat-\(DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .none).replacingOccurrences(of: "/", with: "-")).md"
        panel.title = "Export Chat"
        panel.message = "Chat copied to clipboard. Save to file?"
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 20)
        if panel.runModal() == .OK, let url = panel.url {
            try? md.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Updates the team status panel with current agent states from the controller
    private func updateTeamStatusPanel() {
        guard let chars = controller?.characters else { return }
        var states: [AgentState] = []
        for char in chars {
            let status: AgentStatus
            if char.isOffline { status = .offline }
            else if char.isAgentBusy { status = .busy }
            else if char.session != nil { status = .ready }
            else { status = .idle }

            let lastActivity = char.activityView?.lastEntryTime()
            let currentTask: String? = char.isAgentBusy ? char.currentPhrase : nil

            states.append(AgentState(
                id: char.agentName ?? "",
                displayName: char.displayName,
                title: char.agentTitle,
                color: char.characterColor,
                status: status,
                lastActivity: lastActivity,
                currentTask: currentTask
            ))
        }
        teamStatusView?.updateAgentStates(states)
        rightSidebarView?.updateTeamStates(states)
    }

    func updateStatusLabel() {
        guard let sLabel = statusLabel, let pill = statusPillView else { return }
        if isOffline {
            sLabel.stringValue = "● offline"
            sLabel.textColor = NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0)
            pill.layer?.backgroundColor = NSColor(red: 1.0, green: 0.92, blue: 0.91, alpha: 1.0).cgColor
        } else if isAgentBusy {
            let streak = completedTaskCount > 0 ? " (\(completedTaskCount))" : ""
            sLabel.stringValue = "● working\(streak)"
            sLabel.textColor = NSColor(red: 0.7, green: 0.55, blue: 0.1, alpha: 1.0)
            pill.layer?.backgroundColor = NSColor(red: 1.0, green: 0.97, blue: 0.88, alpha: 1.0).cgColor
        } else if session != nil {
            let streak = completedTaskCount > 0 ? " (\(completedTaskCount))" : ""
            sLabel.stringValue = "● ready\(streak)"
            sLabel.textColor = NSColor(red: 0.2, green: 0.55, blue: 0.3, alpha: 1.0)
            pill.layer?.backgroundColor = NSColor(red: 0.9, green: 0.96, blue: 0.9, alpha: 1.0).cgColor
        } else {
            sLabel.stringValue = "● idle"
            sLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
            pill.layer?.backgroundColor = NSColor(white: 0.93, alpha: 1.0).cgColor
        }
        // Resize pill to fit text
        sLabel.sizeToFit()
        let pillWidth = max(sLabel.frame.width + 20, 60)
        pill.frame.size.width = pillWidth
        pill.frame.origin.x = pill.superview!.frame.width - pillWidth - 12
        sLabel.frame = NSRect(x: 0, y: 3, width: pillWidth, height: 18)
        sLabel.alignment = .center

        // Breathe animation — timer-based alpha pulse (bypasses Core Animation issues)
        if isOffline {
            breatheTimer?.invalidate()
            breatheTimer = nil
            pill.alphaValue = 1.0
        } else if breatheTimer == nil {
            breathePhase = 0
            breatheTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
                guard let self = self, let pill = self.statusPillView else { return }
                self.breathePhase += 0.03
                // Sine wave: oscillates between 0.55 and 1.0 over ~2.8s
                let alpha = 0.775 + 0.225 * cos(self.breathePhase * 2.0 * .pi / 2.8)
                pill.alphaValue = CGFloat(alpha)
            }
        }

        updateBadge()

        // Sync right sidebar status
        rightSidebarView?.updateStatus(
            sLabel.stringValue.replacingOccurrences(of: "● ", with: ""),
            isBusy: isAgentBusy,
            isOffline: isOffline
        )
    }

    /// Public entry point for the GroupChatCoordinator to wire DM callbacks on a new session.
    func wireSessionForDM(_ session: any AgentSession) {
        wireSession(session)
    }

    private func wireSession(_ session: any AgentSession, providerName: String = AgentProvider.current.displayName) {
        session.onText = { [weak self] text in
            guard let self = self else { return }
            if self.isGroupChatMode {
                self.groupChatView?.hideTypingIndicator()
                self.groupChatView?.appendStreamingText(text)
            } else {
                self.terminalView?.hideTypingIndicator()
                self.terminalView?.appendStreamingText(text)
            }
            self.currentStreamingText += text
            if self.isOffline {
                self.isOffline = false
                self.updateStatusLabel()
            }
        }

        session.onTurnComplete = { [weak self] in
            guard let self = self else { return }
            if self.isGroupChatMode {
                self.groupChatView?.hideTypingIndicator()
                self.groupChatView?.endStreaming()
            } else {
                self.terminalView?.hideTypingIndicator()
                self.terminalView?.endStreaming()
            }
            self.playCompletionSound()
            self.showCompletionBubble()
            if !self.isIdleForPopover { self.showUnreadDot() }

            // Activity log
            let preview = String(self.currentStreamingText.prefix(80)).components(separatedBy: "\n").first ?? "Response completed"
            self.activityView?.addEntry(type: .response, summary: preview)
            self.logActivity(summary: preview)

            // Persist chat history (Feature 1)
            if let name = self.agentName, let history = self.session?.history {
                ChatHistoryManager.shared.save(agentName: name, history: history)
            }

            // macOS notification if popover is not visible
            if self.popoverWindow?.isVisible != true {
                self.sendNotification(title: "\(self.displayName) finished", body: preview)
            }
        }

        session.onError = { [weak self] text in
            guard let self = self else { return }
            if self.isGroupChatMode {
                self.groupChatView?.hideTypingIndicator()
                self.groupChatView?.appendError(text)
            } else {
                self.terminalView?.hideTypingIndicator()
                self.terminalView?.appendError(text)
            }
            self.isOffline = true
            self.updateStatusLabel()
            self.activityView?.addEntry(type: .error, summary: text)
            self.logActivity(summary: "Error: \(String(text.prefix(60)))")

            self.hasUnreadError = true

            // Always notify on errors
            self.sendNotification(title: "\(self.displayName) — Error", body: text)
        }

        session.onToolUse = { [weak self] toolName, input in
            guard let self = self else { return }
            let summary = self.formatToolInput(input)
            if self.isGroupChatMode {
                self.groupChatView?.appendToolUse(toolName: toolName, summary: summary)
            } else {
                self.terminalView?.appendToolUse(toolName: toolName, summary: summary)
            }
            self.activityView?.addEntry(type: .toolUse, summary: "\(toolName): \(summary)")
            self.logActivity(summary: "\(toolName): \(String(summary.prefix(50)))")
        }

        session.onToolResult = { [weak self] summary, isError in
            guard let self = self else { return }
            if self.isGroupChatMode {
                self.groupChatView?.appendToolResult(summary: summary, isError: isError)
            } else {
                self.terminalView?.appendToolResult(summary: summary, isError: isError)
            }
        }

        session.onProcessExit = { [weak self] in
            guard let self = self else { return }
            if self.isGroupChatMode {
                self.groupChatView?.endStreaming()
                self.groupChatView?.appendError("\(providerName) session ended.")
            } else {
                self.terminalView?.endStreaming()
                self.terminalView?.appendError("\(providerName) session ended.")
            }
            self.activityView?.addEntry(type: .error, summary: "\(providerName) session ended")
            self.logActivity(summary: "\(providerName) session ended")
        }
    }

    private func logActivity(summary: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        let time = formatter.string(from: Date())
        recentActivityEntries.append((time, summary))
        if recentActivityEntries.count > 10 { recentActivityEntries.removeFirst() }
        rightSidebarView?.updateActivity(recentActivityEntries)
    }

    private func sendNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = String(body.prefix(120))
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - Expression Badge (disabled)

    func updateBadge() {
        badgeWindow?.orderOut(nil)
    }

    private func formatToolInput(_ input: [String: Any]) -> String {
        if let cmd = input["command"] as? String { return cmd }
        if let path = input["file_path"] as? String { return path }
        if let pattern = input["pattern"] as? String { return pattern }
        return input.keys.sorted().prefix(3).joined(separator: ", ")
    }

    func updatePopoverPosition() {
        guard let popover = popoverWindow, isIdleForPopover else { return }
        guard let screen = NSScreen.main else { return }
        guard let window = window else { return }

        // Clamp size in case Auto Layout expanded the window
        let expectedSize = popoverSize
        if popover.frame.size != expectedSize {
            popover.setContentSize(expectedSize)
        }

        let charFrame = window.frame
        let popoverSize = expectedSize
        var x = charFrame.midX - popoverSize.width / 2
        let y = charFrame.maxY - 15

        let screenFrame = screen.frame
        x = max(screenFrame.minX + 4, min(x, screenFrame.maxX - popoverSize.width - 4))
        let clampedY = min(y, screenFrame.maxY - popoverSize.height - 4)

        popover.setFrameOrigin(NSPoint(x: x, y: clampedY))
    }

    // MARK: - Thinking Bubble

    private static let defaultThinkingPhrases = [
        "hmm...", "thinking...", "one sec...", "ok hold on",
        "let me check", "working on it", "almost...", "bear with me",
        "on it!", "gimme a sec", "brb", "processing...",
        "hang tight", "just a moment", "figuring it out",
        "crunching...", "reading...", "looking..."
    ]

    private static let defaultCompletionPhrases = [
        "done!", "all set!", "ready!", "here you go", "got it!",
        "finished!", "ta-da!", "voila!"
    ]

    // Per-character phrase overrides
    var customThinkingPhrases: [String]?
    var customCompletionPhrases: [String]?

    private var thinkingPhrases: [String] { customThinkingPhrases ?? Self.defaultThinkingPhrases }
    private var completionPhrases: [String] { customCompletionPhrases ?? Self.defaultCompletionPhrases }

    private var lastPhraseUpdate: CFTimeInterval = 0
    var currentPhrase = ""
    var completionBubbleExpiry: CFTimeInterval = 0
    var showingCompletion = false

    private static let bubbleH: CGFloat = 26
    private var phraseAnimating = false

    func updateThinkingBubble() {
        let now = CACurrentMediaTime()

        // Keep status label in sync
        if isIdleForPopover { updateStatusLabel() }

        if showingCompletion {
            if now >= completionBubbleExpiry {
                showingCompletion = false
                hideBubble()
                return
            }
            if isIdleForPopover {
                // Dismiss completion when popover is open
                showingCompletion = false
                hideBubble()
                return
            } else {
                showBubble(text: currentPhrase, isCompletion: true)
            }
            return
        }

        if isAgentBusy && !isIdleForPopover {
            let oldPhrase = currentPhrase
            updateThinkingPhrase()
            if currentPhrase != oldPhrase && !oldPhrase.isEmpty && !phraseAnimating {
                animatePhraseChange(to: currentPhrase, isCompletion: false)
            } else if !phraseAnimating {
                showBubble(text: currentPhrase, isCompletion: false)
            }
        } else if !showingCompletion {
            hideBubble()
        }
    }

    private func hideBubble() {
        if thinkingBubbleWindow?.isVisible ?? false {
            thinkingBubbleWindow?.orderOut(nil)
        }
    }

    private func animatePhraseChange(to newText: String, isCompletion: Bool) {
        guard let win = thinkingBubbleWindow, win.isVisible,
              let label = win.contentView?.viewWithTag(100) as? NSTextField else {
            showBubble(text: newText, isCompletion: isCompletion)
            return
        }
        phraseAnimating = true

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            ctx.allowsImplicitAnimation = true
            label.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            self?.showBubble(text: newText, isCompletion: isCompletion)
            label.alphaValue = 0.0
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                ctx.allowsImplicitAnimation = true
                label.animator().alphaValue = 1.0
            }, completionHandler: {
                self?.phraseAnimating = false
            })
        })
    }

    func showBubble(text: String, isCompletion: Bool) {
        let t = resolvedTheme
        guard let window = window else { return }
        if thinkingBubbleWindow == nil {
            createThinkingBubble()
        }

        let h = Self.bubbleH
        let padding: CGFloat = 16
        let font = t.bubbleFont
        let textSize = (text as NSString).size(withAttributes: [.font: font])
        let bubbleW = max(ceil(textSize.width) + padding * 2, 48)

        let charFrame = window.frame
        let x = charFrame.midX - bubbleW / 2
        let y = charFrame.origin.y + charFrame.height * 0.88
        thinkingBubbleWindow?.setFrame(CGRect(x: x, y: y, width: bubbleW, height: h), display: false)

        let borderColor = isCompletion ? t.bubbleCompletionBorder.cgColor : t.bubbleBorder.cgColor
        let textColor = isCompletion ? t.bubbleCompletionText : t.bubbleText

        if let container = thinkingBubbleWindow?.contentView {
            container.frame = NSRect(x: 0, y: 0, width: bubbleW, height: h)
            container.layer?.backgroundColor = t.bubbleBg.cgColor
            container.layer?.cornerRadius = t.bubbleCornerRadius
            container.layer?.borderColor = borderColor
            if let label = container.viewWithTag(100) as? NSTextField {
                label.font = font
                let lineH = ceil(textSize.height)
                let labelY = round((h - lineH) / 2) - 1
                label.frame = NSRect(x: 0, y: labelY, width: bubbleW, height: lineH + 2)
                label.stringValue = text
                label.textColor = textColor
            }
        }

        if !(thinkingBubbleWindow?.isVisible ?? false) {
            thinkingBubbleWindow?.alphaValue = 1.0
            thinkingBubbleWindow?.orderFrontRegardless()
        }
    }

    private func updateThinkingPhrase() {
        let now = CACurrentMediaTime()
        if currentPhrase.isEmpty || now - lastPhraseUpdate > Double.random(in: 3.0...5.0) {
            var next = thinkingPhrases.randomElement() ?? "..."
            while next == currentPhrase && thinkingPhrases.count > 1 {
                next = thinkingPhrases.randomElement() ?? "..."
            }
            currentPhrase = next
            lastPhraseUpdate = now
        }
    }

    func showCompletionBubble() {
        currentPhrase = completionPhrases.randomElement() ?? "done!"
        showingCompletion = true
        completionBubbleExpiry = CACurrentMediaTime() + 3.0
        lastPhraseUpdate = 0
        phraseAnimating = false
        if !isIdleForPopover {
            showBubble(text: currentPhrase, isCompletion: true)
        }
    }

    private func createThinkingBubble() {
        let t = resolvedTheme
        let w: CGFloat = 80
        let h = Self.bubbleH
        let win = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: w, height: h),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 5)
        win.ignoresMouseEvents = true
        win.collectionBehavior = [.canJoinAllSpaces, .stationary]

        let container = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        container.wantsLayer = true
        container.layer?.backgroundColor = t.bubbleBg.cgColor
        container.layer?.cornerRadius = t.bubbleCornerRadius
        container.layer?.borderWidth = 1
        container.layer?.borderColor = t.bubbleBorder.cgColor

        let font = t.bubbleFont
        let lineH = ceil(("Xg" as NSString).size(withAttributes: [.font: font]).height)
        let labelY = round((h - lineH) / 2) - 1

        let label = NSTextField(labelWithString: "")
        label.font = font
        label.textColor = t.bubbleText
        label.alignment = .center
        label.drawsBackground = false
        label.isBordered = false
        label.isEditable = false
        label.frame = NSRect(x: 0, y: labelY, width: w, height: lineH + 2)
        label.tag = 100
        container.addSubview(label)

        win.contentView = container
        thinkingBubbleWindow = win
    }

    // MARK: - Completion Sound

    static var soundsEnabled = true
    var assignedSoundIndex: Int = -1 // Per-agent sound, set during init
    var completedTaskCount: Int = 0   // Streak counter

    private static let completionSounds: [(name: String, ext: String)] = [
        ("ping-aa", "mp3"), ("ping-bb", "mp3"), ("ping-cc", "mp3"),
        ("ping-dd", "mp3"), ("ping-ee", "mp3"), ("ping-ff", "mp3"),
        ("ping-gg", "mp3"), ("ping-hh", "mp3"), ("ping-jj", "m4a")
    ]
    private static var lastSoundIndex: Int = -1

    func playCompletionSound() {
        guard Self.soundsEnabled else { return }
        completedTaskCount += 1

        // Use per-agent sound if assigned, otherwise random
        let idx: Int
        if assignedSoundIndex >= 0 && assignedSoundIndex < Self.completionSounds.count {
            idx = assignedSoundIndex
        } else {
            var pick: Int
            repeat {
                pick = Int.random(in: 0..<Self.completionSounds.count)
            } while pick == Self.lastSoundIndex && Self.completionSounds.count > 1
            Self.lastSoundIndex = pick
            idx = pick
        }

        let s = Self.completionSounds[idx]
        if let url = Bundle.main.url(forResource: s.name, withExtension: s.ext, subdirectory: "Sounds"),
           let sound = NSSound(contentsOf: url, byReference: true) {
            sound.play()
        }
    }

    // MARK: - Walking

    func startWalk() {
        // Don't start walking if in a working animation
        guard workingState == .idle else { return }

        isPaused = false
        isWalking = true
        walkStartTime = CACurrentMediaTime()

        if positionProgress > 0.85 {
            goingRight = false
        } else if positionProgress < 0.15 {
            goingRight = true
        } else {
            goingRight = Bool.random()
        }

        walkStartPos = positionProgress
        // Walk a fixed pixel distance (~200-325px) regardless of screen width.
        let referenceWidth: CGFloat = 500.0
        let walkPixels = CGFloat.random(in: walkAmountRange) * referenceWidth
        let walkAmount = currentTravelDistance > 0 ? walkPixels / currentTravelDistance : 0.3
        if goingRight {
            walkEndPos = min(walkStartPos + walkAmount, 1.0)
        } else {
            walkEndPos = max(walkStartPos - walkAmount, 0.0)
        }
        // Store pixel positions so walk speed stays consistent if screen changes mid-walk
        walkStartPixel = walkStartPos * currentTravelDistance
        walkEndPixel = walkEndPos * currentTravelDistance

        let minSeparation: CGFloat = 0.12
        if let siblings = controller?.characters {
            for sibling in siblings where sibling !== self {
                let sibPos = sibling.positionProgress
                if abs(walkEndPos - sibPos) < minSeparation {
                    if goingRight {
                        walkEndPos = max(walkStartPos, sibPos - minSeparation)
                    } else {
                        walkEndPos = min(walkStartPos, sibPos + minSeparation)
                    }
                }
            }
        }

        updateFlip()
        queuePlayer.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        queuePlayer.play()
    }

    func enterPause() {
        isWalking = false
        isPaused = true
        queuePlayer.pause()
        // Seek to just past zero so the first frame shows (idle pose)
        queuePlayer.seek(to: CMTime(seconds: 0.1, preferredTimescale: 600),
                         toleranceBefore: .zero, toleranceAfter: .zero)
        let delay = Double.random(in: 5.0...12.0)
        pauseEndTime = CACurrentMediaTime() + delay
    }

    func updateFlip() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if goingRight {
            playerLayer.transform = CATransform3DIdentity
            chromaKeyLayer?.transform = CATransform3DIdentity
            workingChromaKeyLayer?.transform = CATransform3DIdentity
        } else {
            playerLayer.transform = CATransform3DMakeScale(-1, 1, 1)
            chromaKeyLayer?.transform = CATransform3DMakeScale(-1, 1, 1)
            workingChromaKeyLayer?.transform = CATransform3DMakeScale(-1, 1, 1)
        }
        playerLayer.frame = CGRect(x: 0, y: 0, width: displayWidth, height: displayHeight)
        chromaKeyLayer?.frame = CGRect(x: 0, y: 0, width: displayWidth, height: displayHeight)
        workingChromaKeyLayer?.frame = CGRect(x: 0, y: 0, width: displayWidth, height: displayHeight)
        CATransaction.commit()
    }

    var currentFlipCompensation: CGFloat {
        goingRight ? 0 : flipXOffset
    }

    func movementPosition(at videoTime: CFTimeInterval) -> CGFloat {
        let dIn = fullSpeedStart - accelStart
        let dLin = decelStart - fullSpeedStart
        let dOut = walkStop - decelStart

        if dIn <= 0 || dOut <= 0 { return videoTime >= walkStop ? 1.0 : 0.0 }

        let v = 1.0 / (dIn / 2.0 + dLin + dOut / 2.0)

        if videoTime <= accelStart {
            return 0.0
        } else if videoTime <= fullSpeedStart {
            let t = videoTime - accelStart
            return CGFloat(v * t * t / (2.0 * dIn))
        } else if videoTime <= decelStart {
            let easeInDist = v * dIn / 2.0
            let t = videoTime - fullSpeedStart
            return CGFloat(easeInDist + v * t)
        } else if videoTime <= walkStop {
            let easeInDist = v * dIn / 2.0
            let linearDist = v * dLin
            let t = videoTime - decelStart
            return CGFloat(easeInDist + linearDist + v * (t - t * t / (2.0 * dOut)))
        } else {
            return 1.0
        }
    }

    // MARK: - Frame Update

    func update(dockX: CGFloat, dockWidth: CGFloat, dockTopY: CGFloat) {
        guard let window = window else { return }
        currentTravelDistance = max(dockWidth - displayWidth, 0)

        // Check for working animation state transitions
        updateWorkingAnimation()

        // If in a working animation state, stay in place and render working frames
        if workingState != .idle {
            let travelDistance = currentTravelDistance
            let x = dockX + travelDistance * positionProgress + currentFlipCompensation
            let bottomPadding = displayHeight * 0.15
            let y = dockTopY - bottomPadding + yOffset
            window.setFrameOrigin(NSPoint(x: x, y: y))

            if useChromaKey {
                renderWorkingChromaFrame()
            }

            updateThinkingBubble()
            return
        }

        if isIdleForPopover {
            let travelDistance = currentTravelDistance
            let x = dockX + travelDistance * positionProgress + currentFlipCompensation
            let bottomPadding = displayHeight * 0.15
            let y = dockTopY - bottomPadding + yOffset
            window.setFrameOrigin(NSPoint(x: x, y: y))
            updatePopoverPosition()
            updateThinkingBubble()
            return
        }

        let now = CACurrentMediaTime()

        if isPaused {
            if now >= pauseEndTime {
                startWalk()
            } else {
                let travelDistance = max(dockWidth - displayWidth, 0)
                let x = dockX + travelDistance * positionProgress + currentFlipCompensation
                let bottomPadding = displayHeight * 0.15
                let y = dockTopY - bottomPadding + yOffset
                window.setFrameOrigin(NSPoint(x: x, y: y))
                return
            }
        }

        if isWalking {
            let elapsed = now - walkStartTime
            let videoTime = min(elapsed, videoDuration)
            let travelDistance = currentTravelDistance

            // Interpolate in pixel space for consistent speed across screen changes
            let walkNorm = elapsed >= videoDuration ? 1.0 : movementPosition(at: videoTime)
            let currentPixel = walkStartPixel + (walkEndPixel - walkStartPixel) * walkNorm

            // Convert pixel position back to progress for the current screen
            if travelDistance > 0 {
                positionProgress = min(max(currentPixel / travelDistance, 0), 1)
            }

            if elapsed >= videoDuration {
                walkEndPos = positionProgress
                enterPause()
                return
            }

            let x = dockX + travelDistance * positionProgress + currentFlipCompensation
            let bottomPadding = displayHeight * 0.15
            let y = dockTopY - bottomPadding + yOffset
            window.setFrameOrigin(NSPoint(x: x, y: y))
        }

        updateThinkingBubble()
    }
}

// MARK: - Sidebar Flipped Container (icons laid out top-to-bottom)
private class SidebarFlippedContainer: NSView {
    override var isFlipped: Bool { true }
}
