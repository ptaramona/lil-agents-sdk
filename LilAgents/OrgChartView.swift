import AppKit

// MARK: - Org Chart View

/// Visual organization chart showing the 6-agent team hierarchy.
/// Clawrence at the top, five direct reports below, connected by lines.
/// Includes embedded handoff section below the chart.
/// Animated dots travel the connection paths during handoffs.
/// Supports interactive pan/zoom: scroll-to-zoom, click-and-drag panning,
/// and floating zoom control buttons.
class OrgChartView: NSView {

    private let theme: PopoverTheme
    private let agentName: String
    private let displayName: String
    private var canvas: OrgChartCanvas?

    /// The clip view that hosts the zoomable canvas
    private let zoomClipView = NSView()

    /// Embedded handoff view below the org chart
    private(set) var handoffView: AgentHandoffView?

    /// Callback when a handoff is triggered
    var onHandoff: ((String, String, String) -> Void)?

    // Zoom/pan state
    private var currentScale: CGFloat = 1.0
    private var currentTranslation: CGPoint = .zero
    private var isDragging: Bool = false
    private var lastDragPoint: NSPoint = .zero

    private let minScale: CGFloat = 0.3
    private let maxScale: CGFloat = 2.0

    // Agent definitions
    fileprivate struct AgentNode {
        let id: String
        let name: String
        let initials: String
        let role: String
        let color: NSColor
        var isOnline: Bool
    }

    private var leader: AgentNode = AgentNode(
        id: "clawrence", name: "Clawrence", initials: "CL", role: "CSO",
        color: NSColor(red: 0.2, green: 0.25, blue: 0.45, alpha: 1.0), isOnline: false
    )

    private var reports: [AgentNode] = [
        AgentNode(id: "minuel", name: "Minuel", initials: "MI", role: "COO",
                  color: NSColor(red: 0.85, green: 0.35, blue: 0.15, alpha: 1.0), isOnline: false),
        AgentNode(id: "clawrice", name: "Clawrice", initials: "CR", role: "CIO",
                  color: NSColor(red: 0.15, green: 0.55, blue: 0.35, alpha: 1.0), isOnline: false),
        AgentNode(id: "macgyver", name: "MacGyver", initials: "MG", role: "CTO",
                  color: NSColor(red: 0.55, green: 0.25, blue: 0.65, alpha: 1.0), isOnline: false),
        AgentNode(id: "clawdia", name: "Clawdia", initials: "CD", role: "CMO",
                  color: NSColor(red: 0.75, green: 0.2, blue: 0.45, alpha: 1.0), isOnline: false),
        AgentNode(id: "jensen", name: "Jensen", initials: "JN", role: "CISO",
                  color: NSColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1.0), isOnline: false),
    ]

    // Layout constants
    private let cardWidth: CGFloat = 130
    private let cardHeight: CGFloat = 90
    private let headerHeight: CGFloat = 28
    private let topPadding: CGFloat = 16
    private let verticalGap: CGFloat = 50
    private let cardSpacing: CGFloat = 16
    private let lineColor = NSColor(white: 0.92, alpha: 1.0)
    private let chartHeight: CGFloat = 280  // fixed height for the org chart area
    private let handoffHeaderHeight: CGFloat = 28

    // Zoom controls
    private var zoomControlStack: NSStackView?

    // MARK: - Init

    init(frame: NSRect, agentName: String, displayName: String, theme: PopoverTheme) {
        self.theme = theme
        self.agentName = agentName
        self.displayName = displayName
        super.init(frame: frame)
        wantsLayer = true
        setupLayout()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Setup

    private func setupLayout() {
        // -- Org Chart Header --
        let headerBar = NSView()
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = theme.inputBg.cgColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)

        let headerLabel = NSTextField(labelWithString: "ORGANIZATION CHART")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        let refreshButton = NSButton(title: "", target: self, action: #selector(refreshTapped))
        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")
        refreshButton.imagePosition = .imageOnly
        refreshButton.isBordered = false
        refreshButton.contentTintColor = theme.accentColor
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(refreshButton)

        // -- Zoom/Pan Clip View (replaces NSScrollView) --
        zoomClipView.wantsLayer = true
        zoomClipView.layer?.masksToBounds = true
        zoomClipView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(zoomClipView)

        // -- Zoom Controls (floating overlay in top-right) --
        let zoomStack = buildZoomControls()
        zoomStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(zoomStack)
        zoomControlStack = zoomStack

        // -- Separator --
        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor(white: 0.92, alpha: 1.0).cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(separator)

        // -- Handoff Section --
        let ho = AgentHandoffView(
            frame: NSRect(x: 0, y: 0, width: bounds.width, height: 200),
            agentName: agentName,
            displayName: displayName,
            theme: theme
        )
        ho.translatesAutoresizingMaskIntoConstraints = false
        ho.onHandoff = { [weak self] targetAgent, targetName, context in
            self?.animateHandoff(from: self?.agentName ?? "", to: targetAgent)
            self?.onHandoff?(targetAgent, targetName, context)
        }
        addSubview(ho)
        handoffView = ho

        NSLayoutConstraint.activate([
            // Header
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: headerHeight),

            headerLabel.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 12),
            headerLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            refreshButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -8),
            refreshButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 20),
            refreshButton.heightAnchor.constraint(equalToConstant: 20),

            // Zoom/pan clip area
            zoomClipView.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
            zoomClipView.leadingAnchor.constraint(equalTo: leadingAnchor),
            zoomClipView.trailingAnchor.constraint(equalTo: trailingAnchor),
            zoomClipView.heightAnchor.constraint(equalToConstant: chartHeight),

            // Zoom controls (top-right of clip view, offset inside)
            zoomStack.topAnchor.constraint(equalTo: zoomClipView.topAnchor, constant: 6),
            zoomStack.trailingAnchor.constraint(equalTo: zoomClipView.trailingAnchor, constant: -6),

            // Separator
            separator.topAnchor.constraint(equalTo: zoomClipView.bottomAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),

            // Handoff section fills the rest
            ho.topAnchor.constraint(equalTo: separator.bottomAnchor),
            ho.leadingAnchor.constraint(equalTo: leadingAnchor),
            ho.trailingAnchor.constraint(equalTo: trailingAnchor),
            ho.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    // MARK: - Zoom Controls

    private func buildZoomControls() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 2
        stack.wantsLayer = true
        stack.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.95).cgColor
        stack.layer?.cornerRadius = 6
        stack.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        stack.layer?.borderWidth = 0.5
        stack.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        stack.layer?.shadowOffset = CGSize(width: 0, height: 1)
        stack.layer?.shadowRadius = 3
        stack.layer?.shadowOpacity = 1
        stack.edgeInsets = NSEdgeInsets(top: 3, left: 3, bottom: 3, right: 3)

        let zoomIn = makeZoomButton(
            symbol: "plus.magnifyingglass",
            action: #selector(zoomInTapped),
            tooltip: "Zoom In"
        )
        let zoomOut = makeZoomButton(
            symbol: "minus.magnifyingglass",
            action: #selector(zoomOutTapped),
            tooltip: "Zoom Out"
        )
        let fitAll = makeZoomButton(
            symbol: "arrow.up.left.and.arrow.down.right",
            action: #selector(fitTapped),
            tooltip: "Fit All"
        )

        stack.addArrangedSubview(zoomIn)
        stack.addArrangedSubview(zoomOut)
        stack.addArrangedSubview(fitAll)

        return stack
    }

    private func makeZoomButton(symbol: String, action: Selector, tooltip: String) -> NSButton {
        let btn = NSButton(title: "", target: self, action: action)
        btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        btn.imagePosition = .imageOnly
        btn.isBordered = false
        btn.contentTintColor = theme.accentColor
        btn.toolTip = tooltip
        btn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 24),
            btn.heightAnchor.constraint(equalToConstant: 24),
        ])
        return btn
    }

    @objc private func zoomInTapped() {
        let newScale = min(currentScale * 1.25, maxScale)
        // Zoom centered on view center
        let center = NSPoint(x: zoomClipView.bounds.midX, y: zoomClipView.bounds.midY)
        applyZoom(to: newScale, centeredAt: center)
    }

    @objc private func zoomOutTapped() {
        let newScale = max(currentScale / 1.25, minScale)
        let center = NSPoint(x: zoomClipView.bounds.midX, y: zoomClipView.bounds.midY)
        applyZoom(to: newScale, centeredAt: center)
    }

    @objc private func fitTapped() {
        guard let canvas = canvas else { return }
        let canvasSize = canvas.bounds.size
        let clipSize = zoomClipView.bounds.size
        guard canvasSize.width > 0, canvasSize.height > 0 else { return }

        let scaleX = clipSize.width / canvasSize.width
        let scaleY = clipSize.height / canvasSize.height
        let fitScale = min(scaleX, scaleY, 1.0) // don't upscale beyond 1x
        let clampedScale = max(min(fitScale, maxScale), minScale)

        currentScale = clampedScale
        // Center the content
        let scaledWidth = canvasSize.width * clampedScale
        let scaledHeight = canvasSize.height * clampedScale
        currentTranslation = CGPoint(
            x: (clipSize.width - scaledWidth) / 2,
            y: (clipSize.height - scaledHeight) / 2
        )
        applyTransform()
    }

    // MARK: - Zoom/Pan Logic

    private func applyZoom(to newScale: CGFloat, centeredAt point: NSPoint) {
        // point is in zoomClipView coordinates.
        // We want the content under `point` to stay under `point` after scaling.
        let contentXBefore = (point.x - currentTranslation.x) / currentScale
        let contentYBefore = (point.y - currentTranslation.y) / currentScale

        currentScale = newScale

        currentTranslation.x = point.x - contentXBefore * currentScale
        currentTranslation.y = point.y - contentYBefore * currentScale

        applyTransform()
    }

    private func applyTransform() {
        guard let canvas = canvas else { return }
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, currentTranslation.x, currentTranslation.y, 0)
        t = CATransform3DScale(t, currentScale, currentScale, 1)
        canvas.layer?.transform = t
        // Keep the canvas frame anchored at origin so transform works from top-left
        canvas.frame.origin = .zero
    }

    // MARK: - Mouse Events for Pan/Zoom

    override func scrollWheel(with event: NSEvent) {
        // Only handle if the event is inside the zoomClipView area
        let locationInSelf = convert(event.locationInWindow, from: nil)
        guard zoomClipView.frame.contains(locationInSelf) else {
            super.scrollWheel(with: event)
            return
        }

        // Trackpad pinch (magnification) comes as phase-based events with deltaY
        // Mouse scroll wheel also uses deltaY
        // We detect pinch via the momentumPhase or by checking if it's a
        // trackpad gesture (event has phase != .none).

        let zoomSensitivity: CGFloat = 0.03
        let scrollDelta = event.deltaY
        guard scrollDelta != 0 else { return }

        let factor = 1.0 - scrollDelta * zoomSensitivity
        let newScale = max(min(currentScale * factor, maxScale), minScale)

        let locationInClip = zoomClipView.convert(event.locationInWindow, from: nil)
        applyZoom(to: newScale, centeredAt: locationInClip)
    }

    override func magnify(with event: NSEvent) {
        let locationInSelf = convert(event.locationInWindow, from: nil)
        guard zoomClipView.frame.contains(locationInSelf) else {
            super.magnify(with: event)
            return
        }

        let newScale = max(min(currentScale * (1.0 + event.magnification), maxScale), minScale)
        let locationInClip = zoomClipView.convert(event.locationInWindow, from: nil)
        applyZoom(to: newScale, centeredAt: locationInClip)
    }

    override func mouseDown(with event: NSEvent) {
        let locationInSelf = convert(event.locationInWindow, from: nil)
        if zoomClipView.frame.contains(locationInSelf) {
            isDragging = true
            lastDragPoint = event.locationInWindow
        } else {
            super.mouseDown(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging else {
            super.mouseDragged(with: event)
            return
        }
        let current = event.locationInWindow
        let dx = current.x - lastDragPoint.x
        let dy = current.y - lastDragPoint.y
        lastDragPoint = current

        // In a flipped coordinate system, window Y increases upward but
        // the clip view is flipped, so we negate dy for natural panning.
        currentTranslation.x += dx
        currentTranslation.y -= dy
        applyTransform()
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging {
            isDragging = false
        } else {
            super.mouseUp(with: event)
        }
    }

    // MARK: - Actions

    @objc private func refreshTapped() {
        reload()
    }

    // MARK: - Public

    func reload() {
        leader.isOnline = checkHeartbeat(leader.id)
        for i in reports.indices {
            reports[i].isOnline = checkHeartbeat(reports[i].id)
        }
        rebuildContent()
    }

    // MARK: - Content

    private func rebuildContent() {
        let reportCount = CGFloat(reports.count)
        let totalReportsWidth = reportCount * cardWidth + (reportCount - 1) * cardSpacing
        let canvasWidth = max(totalReportsWidth + 40, bounds.width)
        let canvasHeight = topPadding + cardHeight + verticalGap + cardHeight + 30

        // Remove old canvas
        canvas?.removeFromSuperview()

        let c = OrgChartCanvas(
            frame: NSRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight),
            theme: theme,
            leader: leader,
            reports: reports,
            cardWidth: cardWidth,
            cardHeight: cardHeight,
            topPadding: topPadding,
            verticalGap: verticalGap,
            cardSpacing: cardSpacing,
            lineColor: lineColor
        )
        c.wantsLayer = true
        // Anchor at layer origin for clean CATransform3D
        c.layer?.anchorPoint = CGPoint(x: 0, y: 0)
        zoomClipView.addSubview(c)
        canvas = c

        // Re-apply current transform
        applyTransform()
    }

    // MARK: - Handoff Animation

    /// Animates a colored dot traveling the connection path from one agent to another.
    func animateHandoff(from sourceId: String, to targetId: String) {
        guard let canvas = canvas else { return }

        // Find source and target agent colors and indices
        let allAgents = [leader] + reports
        guard let source = allAgents.first(where: { $0.id == sourceId }),
              let target = allAgents.first(where: { $0.id == targetId }) else { return }

        // Build the path from source to target through Clawrence
        let path = buildHandoffPath(from: sourceId, to: targetId, canvasWidth: canvas.bounds.width)
        guard !path.isEmpty else { return }

        // Create the animated dot
        let dotSize: CGFloat = 10
        let dot = NSView(frame: NSRect(x: 0, y: 0, width: dotSize, height: dotSize))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = dotSize / 2
        dot.layer?.backgroundColor = source.color.cgColor

        // Add a glow effect
        dot.shadow = NSShadow()
        dot.layer?.shadowColor = source.color.cgColor
        dot.layer?.shadowOffset = .zero
        dot.layer?.shadowRadius = 6
        dot.layer?.shadowOpacity = 0.8

        canvas.addSubview(dot)

        // Create a trailing dot (slightly delayed, smaller)
        let trailDot = NSView(frame: NSRect(x: 0, y: 0, width: 6, height: 6))
        trailDot.wantsLayer = true
        trailDot.layer?.cornerRadius = 3
        trailDot.layer?.backgroundColor = target.color.cgColor
        trailDot.layer?.shadowColor = target.color.cgColor
        trailDot.layer?.shadowOffset = .zero
        trailDot.layer?.shadowRadius = 4
        trailDot.layer?.shadowOpacity = 0.6
        trailDot.shadow = NSShadow()
        canvas.addSubview(trailDot)

        // Animate along the path using keyframe animation
        let totalDuration: TimeInterval = 1.2
        let pointCount = path.count

        func animateDot(_ view: NSView, delay: TimeInterval, size: CGFloat) {
            view.frame = NSRect(
                x: path[0].x - size / 2,
                y: path[0].y - size / 2,
                width: size,
                height: size
            )

            let stepDuration = totalDuration / Double(pointCount - 1)

            func moveToNextPoint(_ index: Int) {
                guard index < pointCount else {
                    // Animation complete -- pulse at destination then remove
                    NSAnimationContext.runAnimationGroup({ ctx in
                        ctx.duration = 0.3
                        view.animator().alphaValue = 0
                        let grow = size * 2
                        view.animator().frame = NSRect(
                            x: path[pointCount - 1].x - grow / 2,
                            y: path[pointCount - 1].y - grow / 2,
                            width: grow,
                            height: grow
                        )
                    }, completionHandler: {
                        view.removeFromSuperview()
                    })
                    return
                }

                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = stepDuration
                    ctx.timingFunction = CAMediaTimingFunction(name: .linear)
                    view.animator().frame = NSRect(
                        x: path[index].x - size / 2,
                        y: path[index].y - size / 2,
                        width: size,
                        height: size
                    )
                }, completionHandler: {
                    moveToNextPoint(index + 1)
                })
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                moveToNextPoint(1)
            }
        }

        animateDot(dot, delay: 0, size: dotSize)
        animateDot(trailDot, delay: 0.15, size: 6)
    }

    /// Builds a series of points from source agent to target agent through the hub (Clawrence).
    private func buildHandoffPath(from sourceId: String, to targetId: String, canvasWidth: CGFloat) -> [NSPoint] {
        let leaderCenterX = canvasWidth / 2
        let leaderBottomY = topPadding + cardHeight
        let midY = leaderBottomY + verticalGap / 2

        let reportCount = CGFloat(reports.count)
        let totalReportsWidth = reportCount * cardWidth + (reportCount - 1) * cardSpacing
        let reportsStartX = (canvasWidth - totalReportsWidth) / 2
        let reportTopY = leaderBottomY + verticalGap

        func reportCenterX(for id: String) -> CGFloat? {
            guard let idx = reports.firstIndex(where: { $0.id == id }) else { return nil }
            return reportsStartX + CGFloat(idx) * (cardWidth + cardSpacing) + cardWidth / 2
        }

        var points: [NSPoint] = []
        let steps = 30  // smoothness

        // Case 1: Leader -> Report
        if sourceId == leader.id, let targetX = reportCenterX(for: targetId) {
            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                if t < 0.33 {
                    let subT = t / 0.33
                    points.append(NSPoint(x: leaderCenterX, y: leaderBottomY + (midY - leaderBottomY) * subT))
                } else if t < 0.66 {
                    let subT = (t - 0.33) / 0.33
                    points.append(NSPoint(x: leaderCenterX + (targetX - leaderCenterX) * subT, y: midY))
                } else {
                    let subT = (t - 0.66) / 0.34
                    points.append(NSPoint(x: targetX, y: midY + (reportTopY - midY) * subT))
                }
            }
        }
        // Case 2: Report -> Leader
        else if targetId == leader.id, let sourceX = reportCenterX(for: sourceId) {
            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                if t < 0.33 {
                    let subT = t / 0.33
                    points.append(NSPoint(x: sourceX, y: reportTopY - (reportTopY - midY) * subT))
                } else if t < 0.66 {
                    let subT = (t - 0.33) / 0.33
                    points.append(NSPoint(x: sourceX + (leaderCenterX - sourceX) * subT, y: midY))
                } else {
                    let subT = (t - 0.66) / 0.34
                    points.append(NSPoint(x: leaderCenterX, y: midY - (midY - leaderBottomY) * subT))
                }
            }
        }
        // Case 3: Report -> Report (goes up through hub, then down)
        else if let sourceX = reportCenterX(for: sourceId),
                let targetX = reportCenterX(for: targetId) {
            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                if t < 0.2 {
                    // Go up from source to midY
                    let subT = t / 0.2
                    points.append(NSPoint(x: sourceX, y: reportTopY - (reportTopY - midY) * subT))
                } else if t < 0.4 {
                    // Go horizontally to leader center
                    let subT = (t - 0.2) / 0.2
                    points.append(NSPoint(x: sourceX + (leaderCenterX - sourceX) * subT, y: midY))
                } else if t < 0.6 {
                    // Go up to leader, then back down
                    let subT = (t - 0.4) / 0.2
                    let peakY = leaderBottomY
                    let goUp = subT < 0.5
                    if goUp {
                        let s = subT / 0.5
                        points.append(NSPoint(x: leaderCenterX, y: midY - (midY - peakY) * s))
                    } else {
                        let s = (subT - 0.5) / 0.5
                        points.append(NSPoint(x: leaderCenterX, y: peakY + (midY - peakY) * s))
                    }
                } else if t < 0.8 {
                    // Go horizontally to target
                    let subT = (t - 0.6) / 0.2
                    points.append(NSPoint(x: leaderCenterX + (targetX - leaderCenterX) * subT, y: midY))
                } else {
                    // Go down to target
                    let subT = (t - 0.8) / 0.2
                    points.append(NSPoint(x: targetX, y: midY + (reportTopY - midY) * subT))
                }
            }
        }

        return points
    }

    // MARK: - Heartbeat Check

    private func checkHeartbeat(_ agentId: String) -> Bool {
        let homeDir = FileManager.default.homeDirectoryForCurrentUser
        let path = homeDir.appendingPathComponent(".claude/heartbeats/\(agentId).json")
        let fm = FileManager.default

        guard fm.fileExists(atPath: path.path) else { return false }

        do {
            let attrs = try fm.attributesOfItem(atPath: path.path)
            if let modified = attrs[.modificationDate] as? Date {
                return Date().timeIntervalSince(modified) < 120
            }
        } catch {}
        return false
    }

    // MARK: - Resize

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        rebuildContent()
    }
}

// MARK: - Org Chart Canvas (the zoomable document view)

private class OrgChartCanvas: NSView {

    private let theme: PopoverTheme
    private let leader: OrgChartView.AgentNode
    private let reports: [OrgChartView.AgentNode]
    private let cardWidth: CGFloat
    private let cardHeight: CGFloat
    private let topPadding: CGFloat
    private let verticalGap: CGFloat
    private let cardSpacing: CGFloat
    private let lineColor: NSColor

    override var isFlipped: Bool { true }

    init(frame: NSRect, theme: PopoverTheme,
         leader: OrgChartView.AgentNode, reports: [OrgChartView.AgentNode],
         cardWidth: CGFloat, cardHeight: CGFloat,
         topPadding: CGFloat, verticalGap: CGFloat,
         cardSpacing: CGFloat, lineColor: NSColor) {
        self.theme = theme
        self.leader = leader
        self.reports = reports
        self.cardWidth = cardWidth
        self.cardHeight = cardHeight
        self.topPadding = topPadding
        self.verticalGap = verticalGap
        self.cardSpacing = cardSpacing
        self.lineColor = lineColor
        super.init(frame: frame)
        wantsLayer = true
        buildCards()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Drawing (connection lines)

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawConnectionLines()
    }

    private func drawConnectionLines() {
        let canvasWidth = bounds.width
        let leaderCenterX = canvasWidth / 2
        let leaderBottomY = topPadding + cardHeight

        let reportCount = CGFloat(reports.count)
        let totalReportsWidth = reportCount * cardWidth + (reportCount - 1) * cardSpacing
        let reportsStartX = (canvasWidth - totalReportsWidth) / 2
        let reportTopY = leaderBottomY + verticalGap

        lineColor.setStroke()

        let midY = leaderBottomY + verticalGap / 2
        let cornerRadius: CGFloat = 8

        for i in 0..<reports.count {
            let reportCenterX = reportsStartX + CGFloat(i) * (cardWidth + cardSpacing) + cardWidth / 2
            let path = NSBezierPath()
            path.lineWidth = 1.0

            // Vertical drop from leader bottom to midY
            path.move(to: NSPoint(x: leaderCenterX, y: leaderBottomY))

            if abs(reportCenterX - leaderCenterX) < 1.0 {
                // Directly below: straight line
                path.line(to: NSPoint(x: leaderCenterX, y: reportTopY))
            } else {
                // L-shaped path with rounded corners
                let goingRight = reportCenterX > leaderCenterX

                // Vertical segment from leader down, stopping short for corner
                path.line(to: NSPoint(x: leaderCenterX, y: midY - cornerRadius))

                // Rounded corner: vertical to horizontal
                let corner1End = NSPoint(x: leaderCenterX + (goingRight ? cornerRadius : -cornerRadius), y: midY)
                path.curve(
                    to: corner1End,
                    controlPoint1: NSPoint(x: leaderCenterX, y: midY),
                    controlPoint2: NSPoint(x: leaderCenterX, y: midY)
                )

                // Horizontal segment, stopping short for second corner
                path.line(to: NSPoint(x: reportCenterX - (goingRight ? cornerRadius : -cornerRadius), y: midY))

                // Rounded corner: horizontal to vertical
                let corner2End = NSPoint(x: reportCenterX, y: midY + cornerRadius)
                path.curve(
                    to: corner2End,
                    controlPoint1: NSPoint(x: reportCenterX, y: midY),
                    controlPoint2: NSPoint(x: reportCenterX, y: midY)
                )

                // Vertical segment down to report
                path.line(to: NSPoint(x: reportCenterX, y: reportTopY))
            }

            path.stroke()
        }
    }

    // MARK: - Cards

    private func buildCards() {
        let canvasWidth = bounds.width

        // Leader card (top center)
        let leaderX = (canvasWidth - cardWidth) / 2
        let leaderY = topPadding
        let leaderCard = makeCard(for: leader)
        leaderCard.frame = NSRect(x: leaderX, y: leaderY, width: cardWidth, height: cardHeight)
        addSubview(leaderCard)

        // Report cards (row below)
        let reportCount = CGFloat(reports.count)
        let totalWidth = reportCount * cardWidth + (reportCount - 1) * cardSpacing
        let startX = (canvasWidth - totalWidth) / 2
        let reportY = leaderY + cardHeight + verticalGap

        for (i, agent) in reports.enumerated() {
            let x = startX + CGFloat(i) * (cardWidth + cardSpacing)
            let card = makeCard(for: agent)
            card.frame = NSRect(x: x, y: reportY, width: cardWidth, height: cardHeight)
            addSubview(card)
        }
    }

    private func makeCard(for agent: OrgChartView.AgentNode) -> NSView {
        let card = NSView(frame: NSRect(x: 0, y: 0, width: cardWidth, height: cardHeight))
        card.wantsLayer = true
        card.layer?.backgroundColor = NSColor.white.cgColor
        card.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.cornerRadius = 10
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1

        // Avatar circle with Claude logo (top center of card)
        let avatarSize: CGFloat = 32
        let avatarX = (cardWidth - avatarSize) / 2
        let avatarY: CGFloat = 10
        let avatar = NSView(frame: NSRect(x: avatarX, y: avatarY, width: avatarSize, height: avatarSize))
        avatar.wantsLayer = true
        avatar.layer?.cornerRadius = avatarSize / 2
        avatar.layer?.masksToBounds = true
        avatar.layer?.backgroundColor = agent.color.cgColor
        card.addSubview(avatar)

        let logoView = NSImageView(frame: NSRect(x: 0, y: 0, width: avatarSize, height: avatarSize))
        logoView.image = NSImage(named: "ClaudeLogo")
        logoView.imageScaling = .scaleAxesIndependently
        avatar.addSubview(logoView)

        // Agent name
        let nameLabel = NSTextField(labelWithString: agent.name)
        nameLabel.font = NSFont.systemFont(ofSize: 13, weight: .bold)
        nameLabel.textColor = NSColor(white: 0.15, alpha: 1.0)
        nameLabel.alignment = .center
        nameLabel.frame = NSRect(x: 2, y: avatarY + avatarSize + 5, width: cardWidth - 4, height: 17)
        card.addSubview(nameLabel)

        // Role title
        let roleLabel = NSTextField(labelWithString: agent.role)
        roleLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        roleLabel.textColor = NSColor(white: 0.5, alpha: 1.0)
        roleLabel.alignment = .center
        roleLabel.frame = NSRect(x: 2, y: avatarY + avatarSize + 22, width: cardWidth - 4, height: 15)
        card.addSubview(roleLabel)

        // Status dot (top-right corner) — uses agent's own color
        let dotSize: CGFloat = 8
        let statusDot = NSView(frame: NSRect(x: cardWidth - dotSize - 6, y: 6, width: dotSize, height: dotSize))
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = dotSize / 2
        statusDot.layer?.backgroundColor = agent.color.cgColor
        card.addSubview(statusDot)

        return card
    }
}
