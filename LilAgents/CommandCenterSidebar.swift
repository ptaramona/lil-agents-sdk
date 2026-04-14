import AppKit

/// Right sidebar for the Command Center layout.
/// Shows agent details, stats, recent activity, and team roster with status dots.
class CommandCenterSidebar: NSView {
    private let theme: PopoverTheme
    private let agentColor: NSColor
    private let agentDisplayName: String
    private let agentRole: String
    private let scrollView = NSScrollView()
    private let contentStack = NSStackView()

    // Updatable elements
    private var statusDot: NSView?
    private var statusLabel: NSTextField?
    private var taskCountLabel: NSTextField?
    private var lastActiveLabel: NSTextField?
    private var statusPill: NSStackView?
    private var activityStack: NSStackView?
    private var teamStack: NSStackView?
    private var stuckAgentBanner: NSStackView?
    private var stuckAgentNames: [String] = []
    private var stuckDetailView: NSStackView?
    private var aboutStatsStack: NSStackView?

    // Collapsible section state
    private var sectionChevrons: [NSImageView] = []
    private var sectionContentViews: [NSView] = []

    private static let roleNames: [String: String] = [
        "clawrence": "Chief Strategy Officer",
        "minuel": "Chief Support Officer",
        "clawrice": "Chief Intelligence Officer",
        "macgyver": "Chief Technology Officer",
        "clawdia": "Chief Marketing Officer",
        "jensen": "Chief Security Officer"
    ]

    init(frame: NSRect, theme: PopoverTheme, characterColor: NSColor, displayName: String, agentName: String?) {
        self.theme = theme
        self.agentColor = characterColor
        self.agentDisplayName = displayName
        self.agentRole = Self.roleNames[agentName ?? ""] ?? "Agent"
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: - Public Updates

    func updateStatus(_ text: String, isBusy: Bool, isOffline: Bool) {
        statusLabel?.stringValue = text
        checkAgentHealth()
        let dotColor: NSColor
        let textColor: NSColor
        let pillBg: NSColor
        let pillBorder: NSColor
        let glowColor: NSColor

        if isOffline {
            // Red theme
            dotColor = NSColor(red: 0.82, green: 0.27, blue: 0.27, alpha: 1.0)   // #D14545
            textColor = NSColor(red: 0.70, green: 0.23, blue: 0.23, alpha: 1.0)   // #B33A3A
            pillBg = NSColor(red: 1.0, green: 0.94, blue: 0.94, alpha: 1.0)       // #FFF0F0
            pillBorder = NSColor(red: 0.96, green: 0.80, blue: 0.80, alpha: 1.0)  // #F5CCCC
            glowColor = dotColor
        } else if isBusy {
            // Amber theme
            dotColor = NSColor(red: 0.78, green: 0.54, blue: 0.08, alpha: 1.0)    // #C68A15
            textColor = NSColor(red: 0.57, green: 0.39, blue: 0.05, alpha: 1.0)   // #92640D
            pillBg = NSColor(red: 0.99, green: 0.95, blue: 0.84, alpha: 1.0)      // #FDF3D7
            pillBorder = NSColor(red: 0.96, green: 0.90, blue: 0.74, alpha: 1.0)  // #F5E6BC
            glowColor = dotColor
        } else {
            // Green theme
            dotColor = NSColor(red: 0.18, green: 0.62, blue: 0.44, alpha: 1.0)    // #2D9F6F
            textColor = NSColor(red: 0.11, green: 0.48, blue: 0.24, alpha: 1.0)   // #1B7A3D
            pillBg = NSColor(red: 0.9, green: 0.965, blue: 0.93, alpha: 1.0)      // #E6F6ED
            pillBorder = NSColor(red: 0.78, green: 0.91, blue: 0.83, alpha: 1.0)  // #C6E8D4
            glowColor = dotColor
        }

        statusDot?.layer?.backgroundColor = dotColor.cgColor
        statusLabel?.textColor = textColor
        statusPill?.layer?.backgroundColor = pillBg.cgColor
        statusPill?.layer?.borderColor = pillBorder.cgColor

        // Restart breathing glow with new color
        if let pill = statusPill, let dot = statusDot {
            addPillBreathingGlow(to: pill, dot: dot, glowColor: glowColor)
        }
    }

    func updateLastActive(_ text: String) {
        lastActiveLabel?.stringValue = text
    }

    func updateTaskCount(_ count: Int) {
        taskCountLabel?.stringValue = "\(count)"
    }

    func updateTeamStates(_ states: [AgentState]) {
        guard let stack = teamStack else { return }
        // Remove old agent rows
        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        for state in states {
            stack.addArrangedSubview(makeAgentRow(state))
        }
    }

    func updateActivity(_ entries: [(String, String)]) {
        guard let stack = activityStack else { return }
        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        if entries.isEmpty {
            let empty = makeLabel("Activity appears here as agents work", size: 10, color: NSColor(white: 0.7, alpha: 1.0))
            stack.addArrangedSubview(empty)
        } else {
            for (time, summary) in entries.suffix(12) {
                stack.addArrangedSubview(makeActivityRow(time: time, summary: summary))
            }
        }
    }

    // MARK: - Setup

    private func setupViews() {
        wantsLayer = true
        layer?.backgroundColor = theme.rightSidebarBg.cgColor

        // Fixed (non-scrolling) content stack for the sidebar
        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 16
        contentStack.edgeInsets = NSEdgeInsets(top: 16, left: 14, bottom: 16, right: 14)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentStack)

        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: topAnchor),
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        buildContent()
    }

    private func buildContent() {
        // ── Agent Avatar + Name ──
        let avatarRow = NSStackView()
        avatarRow.orientation = .horizontal
        avatarRow.alignment = .centerY
        avatarRow.spacing = 10

        let avatar = NSView(frame: NSRect(x: 0, y: 0, width: 36, height: 36))
        avatar.wantsLayer = true
        avatar.layer?.cornerRadius = 18
        avatar.layer?.backgroundColor = agentColor.cgColor
        avatar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            avatar.widthAnchor.constraint(equalToConstant: 36),
            avatar.heightAnchor.constraint(equalToConstant: 36),
        ])

        let initial = makeLabel(String(agentDisplayName.prefix(1)), size: 14, color: .white, weight: .bold)
        initial.alignment = .center
        initial.translatesAutoresizingMaskIntoConstraints = false
        avatar.addSubview(initial)
        NSLayoutConstraint.activate([
            initial.centerXAnchor.constraint(equalTo: avatar.centerXAnchor),
            initial.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),
        ])

        let nameStack = NSStackView()
        nameStack.orientation = .vertical
        nameStack.alignment = .leading
        nameStack.spacing = 1
        nameStack.addArrangedSubview(makeLabel(agentDisplayName, size: 13, color: theme.textPrimary, weight: .bold))
        nameStack.addArrangedSubview(makeLabel(agentRole, size: 11, color: NSColor(white: 0.55, alpha: 1.0)))

        avatarRow.addArrangedSubview(avatar)
        avatarRow.addArrangedSubview(nameStack)
        contentStack.addArrangedSubview(avatarRow)

        // ── Status pill — styled pill with breathing glow ──
        let greenBg = NSColor(red: 0.9, green: 0.965, blue: 0.93, alpha: 1.0)    // #E6F6ED
        let greenText = NSColor(red: 0.11, green: 0.48, blue: 0.24, alpha: 1.0)   // #1B7A3D
        let greenBorder = NSColor(red: 0.78, green: 0.91, blue: 0.83, alpha: 1.0) // #C6E8D4
        let greenDot = NSColor(red: 0.18, green: 0.62, blue: 0.44, alpha: 1.0)    // #2D9F6F

        let statusRow = NSStackView()
        statusRow.orientation = .horizontal
        statusRow.alignment = .centerY
        statusRow.spacing = 7
        statusRow.wantsLayer = true
        statusRow.edgeInsets = NSEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)
        statusRow.layer?.cornerRadius = 14
        statusRow.layer?.backgroundColor = greenBg.cgColor
        statusRow.layer?.borderWidth = 0.5
        statusRow.layer?.borderColor = greenBorder.cgColor

        let dot = NSView(frame: NSRect(x: 0, y: 0, width: 8, height: 8))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = greenDot.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),
        ])
        statusDot = dot

        let sLabel = makeLabel("ready", size: 13, color: greenText, weight: .semibold)
        statusLabel = sLabel

        statusRow.addArrangedSubview(dot)
        statusRow.addArrangedSubview(sLabel)
        statusPill = statusRow
        contentStack.addArrangedSubview(statusRow)

        // Breathing glow animation on the pill + dot
        addPillBreathingGlow(to: statusRow, dot: dot, glowColor: greenDot)

        // ── Separator ──
        contentStack.addArrangedSubview(makeSeparator())

        // ── Stats section ──
        let statsStack = NSStackView()
        statsStack.orientation = .vertical
        statsStack.alignment = .leading
        statsStack.spacing = 6
        statsStack.wantsLayer = true
        statsStack.layer?.backgroundColor = NSColor.white.cgColor
        statsStack.layer?.cornerRadius = 10
        statsStack.layer?.borderWidth = 0.5
        statsStack.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        statsStack.shadow = NSShadow()
        statsStack.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        statsStack.layer?.shadowOffset = CGSize(width: 0, height: 1)
        statsStack.layer?.shadowRadius = 3
        statsStack.layer?.shadowOpacity = 1
        statsStack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)

        let lastActive = makeStatRow(icon: "clock", label: "Last active", value: "just now")
        lastActiveLabel = lastActive.1
        statsStack.addArrangedSubview(lastActive.0)

        let tasks = makeStatRow(icon: "checklist", label: "Active tasks", value: "0")
        taskCountLabel = tasks.1
        statsStack.addArrangedSubview(tasks.0)

        statsStack.translatesAutoresizingMaskIntoConstraints = false
        aboutStatsStack = statsStack

        let aboutSection = makeCollapsibleSection(title: "ABOUT", content: statsStack)
        contentStack.addArrangedSubview(aboutSection)
        NSLayoutConstraint.activate([
            aboutSection.leadingAnchor.constraint(equalTo: contentStack.leadingAnchor, constant: 14),
            aboutSection.trailingAnchor.constraint(equalTo: contentStack.trailingAnchor, constant: -14),
        ])

        // ── Separator ──
        contentStack.addArrangedSubview(makeSeparator())

        // ── Recent Activity (scrollable) ──
        let actStack = NSStackView()
        actStack.orientation = .vertical
        actStack.alignment = .leading
        actStack.spacing = 8
        actStack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        actStack.addArrangedSubview(makeLabel("Activity appears here as agents work", size: 10, color: NSColor(white: 0.7, alpha: 1.0)))
        activityStack = actStack
        actStack.translatesAutoresizingMaskIntoConstraints = false

        // Wrap activity stack in a scroll view
        let actScrollView = NSScrollView()
        actScrollView.translatesAutoresizingMaskIntoConstraints = false
        actScrollView.hasVerticalScroller = true
        actScrollView.scrollerStyle = .overlay
        actScrollView.hasHorizontalScroller = false
        actScrollView.drawsBackground = false
        actScrollView.autohidesScrollers = true
        actScrollView.wantsLayer = true
        actScrollView.layer?.cornerRadius = 10
        actScrollView.layer?.backgroundColor = NSColor.white.cgColor
        actScrollView.layer?.borderWidth = 0.5
        actScrollView.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        actScrollView.shadow = NSShadow()
        actScrollView.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        actScrollView.layer?.shadowOffset = CGSize(width: 0, height: 1)
        actScrollView.layer?.shadowRadius = 3
        actScrollView.layer?.shadowOpacity = 1

        let actClip = SidebarFlippedClip()
        actClip.drawsBackground = false
        actClip.documentView = actStack
        actScrollView.contentView = actClip

        NSLayoutConstraint.activate([
            actStack.leadingAnchor.constraint(equalTo: actClip.leadingAnchor),
            actStack.trailingAnchor.constraint(equalTo: actClip.trailingAnchor),
        ])

        let activitySection = makeCollapsibleSection(title: "RECENT ACTIVITY", content: actScrollView)
        contentStack.addArrangedSubview(activitySection)
        NSLayoutConstraint.activate([
            activitySection.leadingAnchor.constraint(equalTo: contentStack.leadingAnchor, constant: 14),
            activitySection.trailingAnchor.constraint(equalTo: contentStack.trailingAnchor, constant: -14),
            activitySection.bottomAnchor.constraint(equalTo: contentStack.bottomAnchor, constant: -16),
        ])

        // Claude Squad section removed — now lives in the Dashboard center panel
    }

    // MARK: - Agent Health Check

    /// Reads heartbeat JSON files from ~/.claude/heartbeats/ and shows a warning
    /// banner if any agent's timestamp is more than 5 minutes stale.
    func checkAgentHealth() {
        let heartbeatDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/heartbeats")
        let staleThreshold: TimeInterval = 5 * 60 // 5 minutes

        var stuckNames: [String] = []

        guard let files = try? FileManager.default.contentsOfDirectory(
            at: heartbeatDir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        ) else {
            removeStuckBanner()
            return
        }

        let now = Date()
        let iso8601 = ISO8601DateFormatter()

        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let timestamp = json["timestamp"] as? String,
                  let date = iso8601.date(from: timestamp) else { continue }

            if now.timeIntervalSince(date) > staleThreshold {
                let name = (json["agent"] as? String)?.capitalized ?? file.deletingPathExtension().lastPathComponent
                stuckNames.append(name)
            }
        }

        if stuckNames.isEmpty {
            removeStuckBanner()
        } else {
            stuckAgentNames = stuckNames
            let message = stuckNames.count == 1
                ? "\(stuckNames[0]) unresponsive"
                : "\(stuckNames.count) agents stuck"
            showStuckBanner(message: message)
        }
    }

    private func showStuckBanner(message: String) {
        // Update existing banner text if already present
        if let banner = stuckAgentBanner {
            if let label = banner.arrangedSubviews.compactMap({ $0 as? NSTextField }).first {
                label.stringValue = message
            }
            return
        }

        // Build new banner
        let banner = NSStackView()
        banner.orientation = .horizontal
        banner.alignment = .centerY
        banner.spacing = 6
        banner.wantsLayer = true
        banner.edgeInsets = NSEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        banner.layer?.cornerRadius = 10
        banner.layer?.backgroundColor = NSColor(red: 0.99, green: 0.90, blue: 0.90, alpha: 1.0).cgColor  // red bg
        banner.layer?.borderWidth = 0.5
        banner.layer?.borderColor = NSColor(red: 0.93, green: 0.75, blue: 0.75, alpha: 1.0).cgColor       // red border

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Warning")
        icon.contentTintColor = NSColor(red: 0.85, green: 0.2, blue: 0.2, alpha: 1.0)
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 14),
            icon.heightAnchor.constraint(equalToConstant: 14),
        ])

        let label = makeLabel(message, size: 11, color: NSColor(red: 0.7, green: 0.15, blue: 0.15, alpha: 1.0), weight: .semibold)

        // Chevron to hint it's clickable
        let chevron = NSImageView()
        chevron.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Expand")
        chevron.contentTintColor = NSColor(red: 0.7, green: 0.15, blue: 0.15, alpha: 1.0)
        chevron.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            chevron.widthAnchor.constraint(equalToConstant: 10),
            chevron.heightAnchor.constraint(equalToConstant: 10),
        ])

        banner.addArrangedSubview(icon)
        banner.addArrangedSubview(label)
        banner.addArrangedSubview(chevron)

        // Click to expand/collapse detail
        let click = NSClickGestureRecognizer(target: self, action: #selector(stuckBannerTapped))
        banner.addGestureRecognizer(click)

        banner.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            banner.heightAnchor.constraint(equalToConstant: 28),
        ])

        // Insert at the end of the About stats stack (after "Active tasks" row)
        guard let stats = aboutStatsStack else { return }
        stats.addArrangedSubview(banner)
        NSLayoutConstraint.activate([
            banner.leadingAnchor.constraint(equalTo: stats.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: stats.trailingAnchor),
        ])

        stuckAgentBanner = banner
    }

    @objc private func stuckBannerTapped() {
        if let detail = stuckDetailView {
            // Collapse — remove detail
            aboutStatsStack?.removeArrangedSubview(detail)
            detail.removeFromSuperview()
            stuckDetailView = nil
        } else {
            // Expand — show stuck agent names below the banner
            guard let stats = aboutStatsStack else { return }
            let detail = NSStackView()
            detail.orientation = .vertical
            detail.alignment = .leading
            detail.spacing = 4
            detail.wantsLayer = true
            detail.layer?.cornerRadius = 6
            detail.layer?.backgroundColor = NSColor(red: 0.99, green: 0.93, blue: 0.93, alpha: 1.0).cgColor
            detail.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
            detail.translatesAutoresizingMaskIntoConstraints = false

            for name in stuckAgentNames {
                let row = NSStackView()
                row.orientation = .horizontal
                row.spacing = 6
                row.alignment = .centerY

                let dot = NSView()
                dot.wantsLayer = true
                dot.layer?.cornerRadius = 3
                dot.layer?.backgroundColor = NSColor(red: 0.85, green: 0.2, blue: 0.2, alpha: 1.0).cgColor
                dot.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    dot.widthAnchor.constraint(equalToConstant: 6),
                    dot.heightAnchor.constraint(equalToConstant: 6),
                ])

                let nameLabel = makeLabel(name, size: 10, color: NSColor(red: 0.5, green: 0.1, blue: 0.1, alpha: 1.0), weight: .medium)
                let statusLabel = makeLabel("unresponsive", size: 9, color: NSColor(red: 0.7, green: 0.3, blue: 0.3, alpha: 1.0), weight: .regular)

                row.addArrangedSubview(dot)
                row.addArrangedSubview(nameLabel)
                row.addArrangedSubview(statusLabel)
                detail.addArrangedSubview(row)
            }

            stats.addArrangedSubview(detail)
            NSLayoutConstraint.activate([
                detail.leadingAnchor.constraint(equalTo: stats.leadingAnchor),
                detail.trailingAnchor.constraint(equalTo: stats.trailingAnchor),
            ])
            stuckDetailView = detail
        }
    }

    private func removeStuckBanner() {
        guard let banner = stuckAgentBanner else { return }
        aboutStatsStack?.removeArrangedSubview(banner)
        banner.removeFromSuperview()
        stuckAgentBanner = nil

        // Also remove detail if open
        if let detail = stuckDetailView {
            aboutStatsStack?.removeArrangedSubview(detail)
            detail.removeFromSuperview()
            stuckDetailView = nil
        }
        stuckAgentNames = []
    }

    // MARK: - Helpers

    private func makeLabel(_ text: String, size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    private func makeSectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        label.textColor = NSColor(white: 0.45, alpha: 1.0)
        return label
    }

    /// Wraps a section title and content view in a collapsible container.
    /// Clicking the header row toggles the content visibility and rotates the chevron.
    private func makeCollapsibleSection(title: String, content: NSView) -> NSStackView {
        let container = NSStackView()
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 8
        container.translatesAutoresizingMaskIntoConstraints = false

        // Header row: chevron + title
        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 4
        headerRow.translatesAutoresizingMaskIntoConstraints = false

        let chevron = NSImageView()
        chevron.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Toggle section")
        chevron.contentTintColor = NSColor(white: 0.45, alpha: 1.0)
        chevron.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            chevron.widthAnchor.constraint(equalToConstant: 10),
            chevron.heightAnchor.constraint(equalToConstant: 10),
        ])

        let titleLabel = makeSectionTitle(title)

        headerRow.addArrangedSubview(chevron)
        headerRow.addArrangedSubview(titleLabel)

        // Make the header row clickable
        let sectionIndex = sectionContentViews.count
        sectionContentViews.append(content)
        sectionChevrons.append(chevron)

        let clickGesture = SectionClickGesture(target: self, action: #selector(sectionHeaderClicked(_:)))
        clickGesture.sectionIndex = sectionIndex
        headerRow.addGestureRecognizer(clickGesture)

        // Cursor change on hover
        let trackingArea = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: HeaderCursorTracker.shared,
            userInfo: nil
        )
        headerRow.addTrackingArea(trackingArea)

        container.addArrangedSubview(headerRow)
        container.addArrangedSubview(content)

        // Pin content to full width
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])

        return container
    }

    @objc private func sectionHeaderClicked(_ gesture: SectionClickGesture) {
        let index = gesture.sectionIndex
        guard index < sectionContentViews.count, index < sectionChevrons.count else { return }

        let content = sectionContentViews[index]
        let chevron = sectionChevrons[index]

        let willCollapse = !content.isHidden
        content.isHidden = willCollapse

        // Rotate chevron: down (0) = expanded, right (-90) = collapsed
        chevron.layer?.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        if willCollapse {
            chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Toggle section")
        } else {
            chevron.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Toggle section")
        }
    }

    private func makeSeparator() -> NSView {
        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false
        let sep = NSView()
        sep.wantsLayer = true
        sep.layer?.backgroundColor = NSColor(white: 0.92, alpha: 1.0).cgColor
        sep.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(sep)
        NSLayoutConstraint.activate([
            sep.heightAnchor.constraint(equalToConstant: 0.5),
            sep.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            sep.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
            wrapper.heightAnchor.constraint(equalToConstant: 0.5),
        ])
        return wrapper
    }

    private func makeStatRow(icon: String, label: String, value: String) -> (NSView, NSTextField) {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6

        let img = NSImageView()
        img.image = NSImage(systemSymbolName: icon, accessibilityDescription: label)
        img.contentTintColor = NSColor(white: 0.55, alpha: 1.0)
        img.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            img.widthAnchor.constraint(equalToConstant: 13),
            img.heightAnchor.constraint(equalToConstant: 13),
        ])

        let lbl = makeLabel(label, size: 11, color: NSColor(white: 0.45, alpha: 1.0))
        let val = makeLabel(value, size: 11, color: theme.textPrimary, weight: .semibold)

        // Spacer to push value right
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        row.addArrangedSubview(img)
        row.addArrangedSubview(lbl)
        row.addArrangedSubview(spacer)
        row.addArrangedSubview(val)

        return (row, val)
    }

    private func makeAgentRow(_ state: AgentState) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8

        // Avatar dot
        let dot = NSView(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 12
        dot.layer?.backgroundColor = state.color.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 24),
            dot.heightAnchor.constraint(equalToConstant: 24),
        ])

        let initial = makeLabel(String(state.displayName.prefix(1)), size: 9, color: .white, weight: .bold)
        initial.alignment = .center
        initial.translatesAutoresizingMaskIntoConstraints = false
        dot.addSubview(initial)
        NSLayoutConstraint.activate([
            initial.centerXAnchor.constraint(equalTo: dot.centerXAnchor),
            initial.centerYAnchor.constraint(equalTo: dot.centerYAnchor),
        ])

        // Name + role
        let info = NSStackView()
        info.orientation = .vertical
        info.alignment = .leading
        info.spacing = 0
        info.addArrangedSubview(makeLabel(state.displayName, size: 11, color: theme.textPrimary, weight: .semibold))
        info.addArrangedSubview(makeLabel(state.title, size: 10, color: NSColor(white: 0.6, alpha: 1.0)))

        // Status dot
        let statusDot = NSView(frame: NSRect(x: 0, y: 0, width: 7, height: 7))
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 3.5
        let dotColor: NSColor
        switch state.status {
        case .busy: dotColor = NSColor(red: 0.78, green: 0.54, blue: 0.08, alpha: 1.0)    // #C68A15
        case .offline: dotColor = NSColor(red: 0.82, green: 0.27, blue: 0.27, alpha: 1.0)  // #D14545
        case .ready: dotColor = NSColor(red: 0.18, green: 0.62, blue: 0.44, alpha: 1.0)    // #2D9F6F
        case .idle: dotColor = NSColor(red: 0.18, green: 0.62, blue: 0.44, alpha: 0.5)     // #2D9F6F at 50%
        }
        statusDot.layer?.backgroundColor = dotColor.cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 7),
            statusDot.heightAnchor.constraint(equalToConstant: 7),
        ])

        // Pulse animation for ready/idle (green) dots
        if state.status == .ready || state.status == .idle {
            addPulseAnimation(to: statusDot)
        }

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        row.addArrangedSubview(dot)
        row.addArrangedSubview(info)
        row.addArrangedSubview(spacer)
        row.addArrangedSubview(statusDot)

        return row
    }

    private func makeActivityRow(time: String, summary: String) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 6

        let actDot = NSView()
        actDot.wantsLayer = true
        actDot.layer?.cornerRadius = 2
        actDot.layer?.backgroundColor = agentColor.withAlphaComponent(0.5).cgColor
        actDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            actDot.widthAnchor.constraint(equalToConstant: 4),
            actDot.heightAnchor.constraint(equalToConstant: 4),
        ])

        let text = makeLabel(summary, size: 9, color: NSColor(white: 0.45, alpha: 1.0), weight: .regular)
        text.lineBreakMode = .byTruncatingTail
        text.maximumNumberOfLines = 1
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let timeLabel = makeLabel(time, size: 8, color: NSColor(white: 0.6, alpha: 1.0), weight: .regular)
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        // Wrap dot with vertical centering
        let dotWrapper = NSView()
        dotWrapper.translatesAutoresizingMaskIntoConstraints = false
        dotWrapper.addSubview(actDot)
        NSLayoutConstraint.activate([
            dotWrapper.widthAnchor.constraint(equalToConstant: 4),
            dotWrapper.heightAnchor.constraint(equalToConstant: 12),
            actDot.centerXAnchor.constraint(equalTo: dotWrapper.centerXAnchor),
            actDot.centerYAnchor.constraint(equalTo: dotWrapper.centerYAnchor),
        ])

        row.addArrangedSubview(dotWrapper)
        row.addArrangedSubview(text)
        row.addArrangedSubview(timeLabel)

        return row
    }

    private func addPillBreathingGlow(to pill: NSView, dot: NSView, glowColor: NSColor) {
        DispatchQueue.main.async {
            guard let pillLayer = pill.layer, let dotLayer = dot.layer else { return }

            // Pill: shadow bloom breathing (0 → 12px spread)
            pillLayer.shadowColor = glowColor.cgColor
            pillLayer.shadowOffset = .zero
            pillLayer.shadowRadius = 0
            pillLayer.shadowOpacity = 0

            let pillGroup = CAAnimationGroup()
            pillGroup.duration = 2.5
            pillGroup.autoreverses = true
            pillGroup.repeatCount = .infinity
            pillGroup.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

            let shadowRadius = CABasicAnimation(keyPath: "shadowRadius")
            shadowRadius.fromValue = 0
            shadowRadius.toValue = 16

            let shadowOpacity = CABasicAnimation(keyPath: "shadowOpacity")
            shadowOpacity.fromValue = 0
            shadowOpacity.toValue = 0.35

            pillGroup.animations = [shadowRadius, shadowOpacity]
            pillLayer.add(pillGroup, forKey: "pillBreathe")

            // Dot: scale + opacity breathing
            let dotGroup = CAAnimationGroup()
            dotGroup.duration = 2.5
            dotGroup.autoreverses = true
            dotGroup.repeatCount = .infinity
            dotGroup.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 1.0
            scale.toValue = 0.9

            let opacity = CABasicAnimation(keyPath: "opacity")
            opacity.fromValue = 1.0
            opacity.toValue = 0.65

            dotGroup.animations = [scale, opacity]
            dotLayer.add(dotGroup, forKey: "dotBreathe")
        }
    }

    private func addPulseAnimation(to view: NSView) {
        DispatchQueue.main.async {
            guard let layer = view.layer else { return }

            // Heartbeat: double-tap scale — bump, bump, rest
            let heartbeat = CAKeyframeAnimation(keyPath: "transform.scale")
            heartbeat.values =   [1.0, 1.35, 1.0, 1.2, 1.0, 1.0]
            heartbeat.keyTimes = [0,   0.1,  0.2, 0.3, 0.4, 1.0]
            heartbeat.duration = 1.6
            heartbeat.repeatCount = .infinity
            heartbeat.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(heartbeat, forKey: "heartbeat")
        }
    }
}

// MARK: - Flipped clip view for top-anchored scrolling

private class SidebarFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}

// MARK: - Flipped document view (top-anchored content)

private class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - Click gesture that carries a section index

private class SectionClickGesture: NSClickGestureRecognizer {
    var sectionIndex: Int = 0
}

// MARK: - Cursor tracker for section headers

private class HeaderCursorTracker: NSResponder {
    static let shared = HeaderCursorTracker()
    override func mouseEntered(with event: NSEvent) {
        NSCursor.pointingHand.push()
    }
    override func mouseExited(with event: NSEvent) {
        NSCursor.pop()
    }
}

// MARK: - TeamStatusView helper for default states

extension TeamStatusView {
    static func defaultAgentStates() -> [AgentState] {
        return [
            AgentState(id: "clawrence", displayName: "Clawrence", title: "CSO",
                       color: NSColor(red: 0.2, green: 0.2, blue: 0.2, alpha: 1.0),
                       status: .idle, lastActivity: nil, currentTask: nil),
            AgentState(id: "minuel", displayName: "Minuel", title: "CSptO",
                       color: NSColor(red: 0.2, green: 0.45, blue: 0.85, alpha: 1.0),
                       status: .idle, lastActivity: nil, currentTask: nil),
            AgentState(id: "clawrice", displayName: "Clawrice", title: "CIO",
                       color: NSColor(red: 0.55, green: 0.25, blue: 0.65, alpha: 1.0),
                       status: .idle, lastActivity: nil, currentTask: nil),
            AgentState(id: "macgyver", displayName: "MacGyver", title: "CTO",
                       color: NSColor(red: 0.15, green: 0.6, blue: 0.35, alpha: 1.0),
                       status: .idle, lastActivity: nil, currentTask: nil),
            AgentState(id: "clawdia", displayName: "Clawdia", title: "CMO",
                       color: NSColor(red: 0.85, green: 0.25, blue: 0.55, alpha: 1.0),
                       status: .idle, lastActivity: nil, currentTask: nil),
            AgentState(id: "jensen", displayName: "Jensen", title: "CSecO",
                       color: NSColor(red: 0.9, green: 0.55, blue: 0.15, alpha: 1.0),
                       status: .idle, lastActivity: nil, currentTask: nil),
        ]
    }
}
