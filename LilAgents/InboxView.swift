import AppKit

// MARK: - Inbox Notification Model

struct InboxItem {
    enum ItemType {
        case chat
        case agentAlert
        case agentOnline
        case jira
    }

    let id: String
    let type: ItemType
    let title: String
    let subtitle: String
    let timestamp: Date
    var isRead: Bool

    var iconName: String {
        switch type {
        case .chat:        return "bubble.left.and.bubble.right.fill"
        case .agentAlert:  return "exclamationmark.triangle.fill"
        case .agentOnline: return "circle.fill"
        case .jira:        return "ticket.fill"
        }
    }

    var iconColor: NSColor {
        switch type {
        case .chat:        return NSColor.systemBlue
        case .agentAlert:  return NSColor(red: 0.95, green: 0.7, blue: 0.2, alpha: 1.0) // amber
        case .agentOnline: return NSColor(red: 0.3, green: 0.78, blue: 0.4, alpha: 1.0) // green
        case .jira:        return NSColor(red: 0.0, green: 0.47, blue: 0.84, alpha: 1.0)
        }
    }

    var iconSize: CGFloat {
        switch type {
        case .agentOnline: return 8
        default:           return 14
        }
    }
}

// MARK: - Inbox View

/// Centralized notification/inbox panel for the Command Center.
/// Displays a scrollable feed of notifications from group chat, heartbeats, and Jira.
class InboxView: NSView {

    private let scrollView = NSScrollView()
    private let contentStack = NSStackView()
    private var items: [InboxItem] = []

    // Callbacks
    var onItemTapped: ((InboxItem) -> Void)?

    // MARK: - Colors

    private let cardBg = NSColor.white
    private let unreadBorderColor = NSColor(red: 0.25, green: 0.52, blue: 0.96, alpha: 1.0)
    private let headerBg = NSColor(white: 0.97, alpha: 1.0)
    private let titleColor = NSColor(white: 0.15, alpha: 1.0)
    private let subtitleColor = NSColor(white: 0.45, alpha: 1.0)
    private let timestampColor = NSColor(white: 0.55, alpha: 1.0)
    private let sectionHeaderColor = NSColor(white: 0.45, alpha: 1.0)

    // MARK: - Init

    override init(frame: NSRect) {
        super.init(frame: frame)
        setupViews()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Setup

    private func setupViews() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor

        // Header bar
        let headerBar = NSView()
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = headerBg.cgColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)

        let headerLabel = NSTextField(labelWithString: "INBOX")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        let markAllButton = makeHeaderButton(title: "Mark all read", action: #selector(markAllReadTapped))
        headerBar.addSubview(markAllButton)

        let clearButton = makeHeaderButton(title: "Clear all", action: #selector(clearAllTapped))
        headerBar.addSubview(clearButton)

        let refreshButton = NSButton(title: "", target: self, action: #selector(refreshTapped))
        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")
        refreshButton.imagePosition = .imageOnly
        refreshButton.isBordered = false
        refreshButton.contentTintColor = NSColor(white: 0.4, alpha: 1.0)
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(refreshButton)

        // Scroll area
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        addSubview(scrollView)

        contentStack.orientation = .vertical
        contentStack.spacing = 0
        contentStack.alignment = .leading
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        let clipView = InboxFlippedClip()
        clipView.drawsBackground = false
        clipView.documentView = contentStack
        scrollView.contentView = clipView

        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 32),

            headerLabel.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 12),
            headerLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            refreshButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -8),
            refreshButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 20),
            refreshButton.heightAnchor.constraint(equalToConstant: 20),

            clearButton.trailingAnchor.constraint(equalTo: refreshButton.leadingAnchor, constant: -6),
            clearButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            markAllButton.trailingAnchor.constraint(equalTo: clearButton.leadingAnchor, constant: -6),
            markAllButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            scrollView.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    private func makeHeaderButton(title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        button.isBordered = false
        button.contentTintColor = NSColor.systemBlue
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    // MARK: - Actions

    @objc private func markAllReadTapped() {
        for i in items.indices {
            items[i].isRead = true
        }
        rebuild()
    }

    @objc private func clearAllTapped() {
        items.removeAll()
        rebuild()
    }

    @objc private func refreshTapped() {
        reload()
    }

    // MARK: - Public API

    /// Re-reads all data sources and rebuilds the view.
    func reload() {
        items.removeAll()
        loadGroupChatMessages()
        loadHeartbeatAlerts()
        loadJiraPlaceholder()

        // Sort newest first
        items.sort { $0.timestamp > $1.timestamp }
        rebuild()
    }

    // MARK: - Data Loading

    private func loadGroupChatMessages() {
        let messagesURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/group-chat/messages.jsonl")

        guard let data = try? String(contentsOf: messagesURL, encoding: .utf8) else { return }
        let lines = data.components(separatedBy: "\n").filter { !$0.isEmpty }

        // Load last 30 messages
        let recentLines = lines.suffix(30)
        let iso = ISO8601DateFormatter()

        for line in recentLines {
            guard let jsonData = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                  let sender = json["sender"] as? String,
                  let message = json["message"] as? String
            else { continue }

            let timestampStr = json["timestamp"] as? String
            let date = timestampStr.flatMap { iso.date(from: $0) } ?? Date()

            let displayName = Self.agentDisplayNames[sender] ?? sender.capitalized
            let preview = message.count > 120 ? String(message.prefix(120)) + "..." : message

            let item = InboxItem(
                id: "chat-\(json["id"] as? String ?? UUID().uuidString)",
                type: .chat,
                title: displayName,
                subtitle: preview,
                timestamp: date,
                isRead: false
            )
            items.append(item)
        }
    }

    private func loadHeartbeatAlerts() {
        let heartbeatDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/heartbeats")

        guard let files = try? FileManager.default.contentsOfDirectory(
            at: heartbeatDir, includingPropertiesForKeys: nil
        ) else { return }

        let staleThreshold: TimeInterval = 300 // 5 minutes
        let iso = ISO8601DateFormatter()

        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let timestamp = json["timestamp"] as? String,
                  let agent = json["agent"] as? String
            else { continue }

            guard let date = iso.date(from: timestamp) else { continue }
            let elapsed = Date().timeIntervalSince(date)
            let displayName = Self.agentDisplayNames[agent] ?? agent.capitalized

            if elapsed > staleThreshold {
                // Stale heartbeat -- agent may be down
                let minutes = Int(elapsed / 60)
                let item = InboxItem(
                    id: "alert-\(agent)",
                    type: .agentAlert,
                    title: "\(displayName) -- No Heartbeat",
                    subtitle: "Last seen \(minutes) min ago. Agent may need restart.",
                    timestamp: date,
                    isRead: false
                )
                items.append(item)
            } else {
                // Agent is online
                let item = InboxItem(
                    id: "online-\(agent)",
                    type: .agentOnline,
                    title: "\(displayName) Online",
                    subtitle: "Heartbeat active",
                    timestamp: date,
                    isRead: true
                )
                items.append(item)
            }
        }
    }

    private func loadJiraPlaceholder() {
        let item = InboxItem(
            id: "jira-placeholder",
            type: .jira,
            title: "Jira Integration",
            subtitle: "Connect Jira for ticket updates",
            timestamp: Date.distantPast,
            isRead: true
        )
        items.append(item)
    }

    // MARK: - Rendering

    private func rebuild() {
        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if items.isEmpty {
            let empty = makeEmptyState()
            contentStack.addArrangedSubview(empty)
            empty.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
            return
        }

        // Group by time bucket
        let calendar = Calendar.current
        let now = Date()
        let startOfToday = calendar.startOfDay(for: now)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday)!

        var todayItems: [InboxItem] = []
        var yesterdayItems: [InboxItem] = []
        var earlierItems: [InboxItem] = []

        for item in items {
            if item.timestamp == Date.distantPast {
                earlierItems.append(item)
            } else if item.timestamp >= startOfToday {
                todayItems.append(item)
            } else if item.timestamp >= startOfYesterday {
                yesterdayItems.append(item)
            } else {
                earlierItems.append(item)
            }
        }

        if !todayItems.isEmpty {
            addSection(title: "Today", items: todayItems)
        }
        if !yesterdayItems.isEmpty {
            addSection(title: "Yesterday", items: yesterdayItems)
        }
        if !earlierItems.isEmpty {
            addSection(title: "Earlier", items: earlierItems)
        }
    }

    private func addSection(title: String, items: [InboxItem]) {
        // Section header
        let header = makeSectionHeader(title: title, count: items.filter { !$0.isRead }.count)
        contentStack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        // Cards
        for item in items {
            let card = makeCard(for: item)
            contentStack.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        }
    }

    private func makeSectionHeader(title: String, count: Int) -> NSView {
        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false
        wrapper.wantsLayer = true

        let label = NSTextField(labelWithString: title.uppercased())
        label.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        label.textColor = sectionHeaderColor
        label.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(label)

        NSLayoutConstraint.activate([
            wrapper.heightAnchor.constraint(equalToConstant: 28),
            label.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 14),
            label.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
        ])

        if count > 0 {
            let badge = NSTextField(labelWithString: "\(count)")
            badge.font = NSFont.systemFont(ofSize: 9, weight: .bold)
            badge.textColor = .white
            badge.alignment = .center
            badge.wantsLayer = true
            badge.layer?.backgroundColor = unreadBorderColor.cgColor
            badge.layer?.cornerRadius = 10
            badge.translatesAutoresizingMaskIntoConstraints = false
            wrapper.addSubview(badge)

            NSLayoutConstraint.activate([
                badge.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 6),
                badge.centerYAnchor.constraint(equalTo: label.centerYAnchor),
                badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 16),
                badge.heightAnchor.constraint(equalToConstant: 16),
            ])
        }

        return wrapper
    }

    private func makeCard(for item: InboxItem) -> NSView {
        let outerWrapper = NSView()
        outerWrapper.translatesAutoresizingMaskIntoConstraints = false
        outerWrapper.wantsLayer = true

        // Card with padding from edges
        let card = InboxHoverCardView()
        card.wantsLayer = true
        card.layer?.backgroundColor = cardBg.cgColor
        card.layer?.cornerRadius = 10
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.translatesAutoresizingMaskIntoConstraints = false
        outerWrapper.addSubview(card)

        // Unread indicator -- subtle blue left border
        if !item.isRead {
            let unreadBar = NSView()
            unreadBar.wantsLayer = true
            unreadBar.layer?.backgroundColor = unreadBorderColor.cgColor
            unreadBar.layer?.cornerRadius = 1.5
            unreadBar.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(unreadBar)

            NSLayoutConstraint.activate([
                unreadBar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 0),
                unreadBar.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),
                unreadBar.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
                unreadBar.widthAnchor.constraint(equalToConstant: 3),
            ])
        }

        // Icon
        let iconView = NSImageView()
        if let img = NSImage(systemSymbolName: item.iconName, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: item.iconSize, weight: .medium)
            iconView.image = img.withSymbolConfiguration(config)
        }
        iconView.contentTintColor = item.iconColor
        iconView.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(iconView)

        // Title
        let titleLabel = NSTextField(labelWithString: item.title)
        titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = titleColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(titleLabel)

        // Timestamp
        let timeLabel = NSTextField(labelWithString: formatTimestamp(item.timestamp))
        timeLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        timeLabel.textColor = timestampColor
        timeLabel.alignment = .right
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(timeLabel)

        // Subtitle
        let subtitleLabel = NSTextField(labelWithString: item.subtitle)
        subtitleLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.textColor = subtitleColor
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.maximumNumberOfLines = 2
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(subtitleLabel)

        let iconLeading: CGFloat = item.isRead ? 10 : 14 // extra space for unread bar
        let iconWidth: CGFloat = item.type == .agentOnline ? 12 : 20

        NSLayoutConstraint.activate([
            // Outer wrapper padding
            card.topAnchor.constraint(equalTo: outerWrapper.topAnchor, constant: 3),
            card.bottomAnchor.constraint(equalTo: outerWrapper.bottomAnchor, constant: -3),
            card.leadingAnchor.constraint(equalTo: outerWrapper.leadingAnchor, constant: 10),
            card.trailingAnchor.constraint(equalTo: outerWrapper.trailingAnchor, constant: -10),

            // Icon
            iconView.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: iconLeading),
            iconView.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            iconView.widthAnchor.constraint(equalToConstant: iconWidth),
            iconView.heightAnchor.constraint(equalToConstant: iconWidth),

            // Title row
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: timeLabel.leadingAnchor, constant: -8),

            // Timestamp
            timeLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            timeLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

            // Subtitle
            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitleLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            subtitleLabel.bottomAnchor.constraint(lessThanOrEqualTo: card.bottomAnchor, constant: -10),
        ])

        return outerWrapper
    }

    private func makeEmptyState() -> NSView {
        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView()
        if let img = NSImage(systemSymbolName: "tray", accessibilityDescription: "Empty inbox") {
            let config = NSImage.SymbolConfiguration(pointSize: 28, weight: .light)
            icon.image = img.withSymbolConfiguration(config)
        }
        icon.contentTintColor = NSColor(white: 0.7, alpha: 1.0)
        icon.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(icon)

        let label = NSTextField(labelWithString: "No notifications")
        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = NSColor(white: 0.5, alpha: 1.0)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(label)

        let sublabel = NSTextField(labelWithString: "Agent activity and messages will appear here")
        sublabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        sublabel.textColor = NSColor(white: 0.6, alpha: 1.0)
        sublabel.alignment = .center
        sublabel.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(sublabel)

        NSLayoutConstraint.activate([
            wrapper.heightAnchor.constraint(equalToConstant: 160),

            icon.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
            icon.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 40),

            label.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
            label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 12),

            sublabel.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
            sublabel.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 4),
        ])

        return wrapper
    }

    // MARK: - Helpers

    private static let agentDisplayNames: [String: String] = [
        "paul": "Paul", "clawrence": "Clawrence", "minuel": "Minuel",
        "clawrice": "Clawrice", "macgyver": "MacGyver", "clawdia": "Clawdia",
        "jensen": "Jensen", "system": "System"
    ]

    private func formatTimestamp(_ date: Date) -> String {
        if date == Date.distantPast { return "" }

        let now = Date()
        let elapsed = now.timeIntervalSince(date)

        if elapsed < 60 {
            return "just now"
        } else if elapsed < 3600 {
            let min = Int(elapsed / 60)
            return "\(min)m ago"
        } else if elapsed < 86400 {
            let hr = Int(elapsed / 3600)
            return "\(hr)h ago"
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "MMM d"
            return formatter.string(from: date)
        }
    }
}

// MARK: - Hover Card View

private class InboxHoverCardView: NSView {
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp], owner: self))
    }
    override func mouseEntered(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            layer?.backgroundColor = NSColor(white: 0.975, alpha: 1.0).cgColor
        }
        layer?.shadowRadius = 5
        layer?.shadowOpacity = 1
    }
    override func mouseExited(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            layer?.backgroundColor = NSColor.white.cgColor
        }
        layer?.shadowRadius = 3
        layer?.shadowOpacity = 1
    }
}

// MARK: - Flipped Clip View

private class InboxFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
