import AppKit

// MARK: - Approval Model

struct ApprovalRequest {
    let id: String
    let agent: String
    let type: String
    let title: String
    let description: String
    let status: String
    let created: String
    let resolved: String?
    let resolvedBy: String?
    let decisionNote: String?

    var typeIcon: String {
        switch type {
        case "hire":            return "person.badge.plus"
        case "config-change":   return "gearshape"
        case "budget-override": return "dollarsign.circle"
        case "deploy":          return "arrow.up.circle"
        case "escalation":      return "exclamationmark.triangle"
        case "custom":          return "questionmark.circle"
        default:                return "questionmark.circle"
        }
    }

    var typeColor: NSColor {
        switch type {
        case "hire":            return NSColor(red: 0.25, green: 0.52, blue: 0.96, alpha: 1.0)
        case "config-change":   return NSColor(red: 0.55, green: 0.42, blue: 0.80, alpha: 1.0)
        case "budget-override": return NSColor(red: 0.78, green: 0.54, blue: 0.08, alpha: 1.0)
        case "deploy":          return NSColor(red: 0.18, green: 0.62, blue: 0.44, alpha: 1.0)
        case "escalation":      return NSColor(red: 0.85, green: 0.30, blue: 0.22, alpha: 1.0)
        case "custom":          return NSColor(red: 0.45, green: 0.45, blue: 0.50, alpha: 1.0)
        default:                return NSColor(red: 0.45, green: 0.45, blue: 0.50, alpha: 1.0)
        }
    }

    var statusColor: NSColor {
        switch status {
        case "approved": return NSColor(red: 0.18, green: 0.62, blue: 0.44, alpha: 1.0)
        case "rejected": return NSColor(red: 0.85, green: 0.30, blue: 0.22, alpha: 1.0)
        default:         return NSColor(red: 0.78, green: 0.54, blue: 0.08, alpha: 1.0)
        }
    }

    /// Relative time string from ISO 8601 created date
    var timeAgo: String {
        let formatter = ISO8601DateFormatter()
        guard let date = formatter.date(from: created) else { return created }
        let elapsed = Date().timeIntervalSince(date)
        if elapsed < 60 { return "just now" }
        if elapsed < 3600 { return "\(Int(elapsed / 60))m ago" }
        if elapsed < 86400 { return "\(Int(elapsed / 3600))h ago" }
        let days = Int(elapsed / 86400)
        return "\(days)d ago"
    }

    static func parse(json: [String: Any]) -> ApprovalRequest? {
        guard let id = json["id"] as? String,
              let agent = json["agent"] as? String,
              let type = json["type"] as? String,
              let title = json["title"] as? String,
              let description = json["description"] as? String,
              let status = json["status"] as? String,
              let created = json["created"] as? String
        else { return nil }
        return ApprovalRequest(
            id: id, agent: agent, type: type,
            title: title, description: description, status: status,
            created: created,
            resolved: json["resolved"] as? String,
            resolvedBy: json["resolved_by"] as? String,
            decisionNote: json["decision_note"] as? String
        )
    }
}

// MARK: - Approval Queue View

class ApprovalQueueView: NSView {

    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let contentStack = NSStackView()
    private var requests: [ApprovalRequest] = []
    private var filterStatus: String = "pending"
    private var segmentedControl: NSSegmentedControl?
    private var badgeLabel: NSTextField?

    private static let scriptPath = NSHomeDirectory() + "/.claude/scripts/approval-gate.sh"

    // MARK: - Init

    init(frame: NSRect, theme: PopoverTheme) {
        self.theme = theme
        super.init(frame: frame)
        setupViews()
        reload()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: - Setup

    private func setupViews() {
        wantsLayer = true
        layer?.backgroundColor = theme.rightSidebarBg.cgColor

        // Header bar
        let headerBar = NSView()
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = theme.titleBarBg.withAlphaComponent(0.5).cgColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)

        let headerLabel = NSTextField(labelWithString: "APPROVALS")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = theme.textDim
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        // Pending count badge
        let badge = NSTextField(labelWithString: "0")
        badge.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        badge.textColor = .white
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.backgroundColor = theme.accentColor.cgColor
        badge.layer?.cornerRadius = 8
        badge.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(badge)
        self.badgeLabel = badge

        // Refresh button
        let refreshButton = NSButton(title: "", target: self, action: #selector(refreshTapped))
        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")
        refreshButton.imagePosition = .imageOnly
        refreshButton.isBordered = false
        refreshButton.contentTintColor = theme.textDim
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(refreshButton)

        // Segmented filter control
        let segments = NSSegmentedControl(labels: ["Pending", "Approved", "Rejected", "All"], trackingMode: .selectOne, target: self, action: #selector(filterChanged(_:)))
        segments.selectedSegment = 0
        segments.segmentStyle = .texturedSquare
        segments.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        segments.translatesAutoresizingMaskIntoConstraints = false
        addSubview(segments)
        self.segmentedControl = segments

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

        let clipView = ApprovalFlippedClip()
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

            badge.leadingAnchor.constraint(equalTo: headerLabel.trailingAnchor, constant: 6),
            badge.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 16),
            badge.heightAnchor.constraint(equalToConstant: 16),

            refreshButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -8),
            refreshButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 20),
            refreshButton.heightAnchor.constraint(equalToConstant: 20),

            segments.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 6),
            segments.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            segments.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            segments.heightAnchor.constraint(equalToConstant: 24),

            scrollView.topAnchor.constraint(equalTo: segments.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    // MARK: - Actions

    @objc private func refreshTapped() {
        reload()
    }

    @objc private func filterChanged(_ sender: NSSegmentedControl) {
        switch sender.selectedSegment {
        case 0: filterStatus = "pending"
        case 1: filterStatus = "approved"
        case 2: filterStatus = "rejected"
        case 3: filterStatus = "all"
        default: filterStatus = "pending"
        }
        reload()
    }

    // MARK: - Public API

    func reload() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let items = self.loadRequests(status: self.filterStatus)
            let pendingCount = self.countPending()
            DispatchQueue.main.async {
                self.requests = items
                self.badgeLabel?.stringValue = "\(pendingCount)"
                self.badgeLabel?.isHidden = pendingCount == 0
                self.rebuild()
            }
        }
    }

    // MARK: - Data Loading

    private func loadRequests(status: String) -> [ApprovalRequest] {
        let homeDir = NSHomeDirectory()
        let pendingDir = homeDir + "/.claude/approvals/pending"
        let resolvedDir = homeDir + "/.claude/approvals/resolved"
        var results: [ApprovalRequest] = []
        let fm = FileManager.default

        // Load from pending dir
        if status == "pending" || status == "all" {
            if let files = try? fm.contentsOfDirectory(atPath: pendingDir) {
                for file in files where file.hasSuffix(".json") {
                    let path = pendingDir + "/" + file
                    if let data = fm.contents(atPath: path),
                       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let req = ApprovalRequest.parse(json: json) {
                        results.append(req)
                    }
                }
            }
        }

        // Load from resolved dir
        if status == "approved" || status == "rejected" || status == "all" {
            if let files = try? fm.contentsOfDirectory(atPath: resolvedDir) {
                for file in files where file.hasSuffix(".json") {
                    let path = resolvedDir + "/" + file
                    if let data = fm.contents(atPath: path),
                       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let req = ApprovalRequest.parse(json: json) {
                        if status == "all" || req.status == status {
                            results.append(req)
                        }
                    }
                }
            }
        }

        // Sort newest first
        results.sort { $0.created > $1.created }
        return results
    }

    private func countPending() -> Int {
        let pendingDir = NSHomeDirectory() + "/.claude/approvals/pending"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: pendingDir)) ?? []
        return files.filter { $0.hasSuffix(".json") }.count
    }

    // MARK: - Rendering

    private func rebuild() {
        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if requests.isEmpty {
            let empty = makeEmptyState()
            contentStack.addArrangedSubview(empty)
            empty.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
            return
        }

        for request in requests {
            let card = makeCard(for: request)
            contentStack.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        }
    }

    private func makeCard(for request: ApprovalRequest) -> NSView {
        let outerWrapper = NSView()
        outerWrapper.translatesAutoresizingMaskIntoConstraints = false

        let card = NSView()
        card.wantsLayer = true
        card.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.85).cgColor
        card.layer?.cornerRadius = 10
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor(white: 0.92, alpha: 1.0).cgColor
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.translatesAutoresizingMaskIntoConstraints = false
        outerWrapper.addSubview(card)

        // Type icon
        let iconView = NSImageView()
        if let img = NSImage(systemSymbolName: request.typeIcon, accessibilityDescription: request.type) {
            let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
            iconView.image = img.withSymbolConfiguration(config)
        }
        iconView.contentTintColor = request.typeColor
        iconView.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(iconView)

        // Title (bold)
        let titleLabel = NSTextField(labelWithString: request.title)
        titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = theme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(titleLabel)

        // Agent name pill
        let agentPill = makePill(
            text: request.agent,
            bgColor: request.typeColor.withAlphaComponent(0.12),
            textColor: request.typeColor
        )
        card.addSubview(agentPill)

        // Time ago
        let timeLabel = NSTextField(labelWithString: request.timeAgo)
        timeLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        timeLabel.textColor = theme.textDim
        timeLabel.alignment = .right
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(timeLabel)

        // Description (2 lines max)
        let descLabel = NSTextField(labelWithString: request.description)
        descLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        descLabel.textColor = theme.textDim
        descLabel.lineBreakMode = .byTruncatingTail
        descLabel.maximumNumberOfLines = 2
        descLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        descLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(descLabel)

        // Bottom row: either action buttons or status pill
        var bottomView: NSView

        if request.status == "pending" {
            let buttonRow = NSStackView()
            buttonRow.orientation = .horizontal
            buttonRow.spacing = 8
            buttonRow.translatesAutoresizingMaskIntoConstraints = false

            let approveBtn = makeActionButton(
                title: "Approve",
                color: NSColor(red: 0.18, green: 0.62, blue: 0.44, alpha: 1.0),
                requestId: request.id,
                isApprove: true
            )
            let rejectBtn = makeActionButton(
                title: "Reject",
                color: NSColor(red: 0.85, green: 0.30, blue: 0.22, alpha: 1.0),
                requestId: request.id,
                isApprove: false
            )
            buttonRow.addArrangedSubview(approveBtn)
            buttonRow.addArrangedSubview(rejectBtn)
            bottomView = buttonRow
        } else {
            let statusRow = NSStackView()
            statusRow.orientation = .horizontal
            statusRow.spacing = 8
            statusRow.translatesAutoresizingMaskIntoConstraints = false

            let statusPill = makePill(
                text: request.status.uppercased(),
                bgColor: request.statusColor.withAlphaComponent(0.12),
                textColor: request.statusColor
            )
            statusRow.addArrangedSubview(statusPill)

            if let note = request.decisionNote, !note.isEmpty {
                let noteLabel = NSTextField(labelWithString: note)
                noteLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
                noteLabel.textColor = theme.textDim
                noteLabel.lineBreakMode = .byTruncatingTail
                noteLabel.maximumNumberOfLines = 1
                noteLabel.translatesAutoresizingMaskIntoConstraints = false
                statusRow.addArrangedSubview(noteLabel)
            }
            bottomView = statusRow
        }

        bottomView.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(bottomView)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: outerWrapper.topAnchor, constant: 4),
            card.bottomAnchor.constraint(equalTo: outerWrapper.bottomAnchor, constant: -4),
            card.leadingAnchor.constraint(equalTo: outerWrapper.leadingAnchor, constant: 10),
            card.trailingAnchor.constraint(equalTo: outerWrapper.trailingAnchor, constant: -10),

            // Icon
            iconView.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            iconView.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22),

            // Title
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: timeLabel.leadingAnchor, constant: -6),

            // Agent pill
            agentPill.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            agentPill.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),

            // Time
            timeLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            timeLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 11),

            // Description
            descLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            descLabel.topAnchor.constraint(equalTo: agentPill.bottomAnchor, constant: 4),
            descLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),

            // Bottom row
            bottomView.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            bottomView.topAnchor.constraint(equalTo: descLabel.bottomAnchor, constant: 8),
            bottomView.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
        ])

        return outerWrapper
    }

    // MARK: - Components

    private func makePill(text: String, bgColor: NSColor, textColor: NSColor) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = bgColor.cgColor
        container.layer?.cornerRadius = 4
        container.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 9, weight: .semibold)
        label.textColor = textColor
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2),
        ])

        return container
    }

    private func makeActionButton(title: String, color: NSColor, requestId: String, isApprove: Bool) -> NSButton {
        let handler = ApprovalActionHandler(requestId: requestId, isApprove: isApprove, parentView: self)
        let button = NSButton(title: title, target: handler, action: #selector(ApprovalActionHandler.performAction))
        button.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.backgroundColor = color.withAlphaComponent(0.12).cgColor
        button.layer?.cornerRadius = 4
        button.contentTintColor = color
        button.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            button.heightAnchor.constraint(equalToConstant: 24),
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 64),
        ])

        // Prevent handler from being deallocated
        objc_setAssociatedObject(button, "handler", handler, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        return button
    }

    private func makeEmptyState() -> NSView {
        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView()
        if let img = NSImage(systemSymbolName: "checkmark.shield", accessibilityDescription: "No approvals") {
            let config = NSImage.SymbolConfiguration(pointSize: 28, weight: .light)
            icon.image = img.withSymbolConfiguration(config)
        }
        icon.contentTintColor = theme.textDim.withAlphaComponent(0.5)
        icon.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(icon)

        let label = NSTextField(labelWithString: "No approval requests")
        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = theme.textDim
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(label)

        let sublabel = NSTextField(labelWithString: "Agent requests requiring sign-off appear here")
        sublabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        sublabel.textColor = theme.textDim.withAlphaComponent(0.7)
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

    // MARK: - Script Execution

    fileprivate func runApprovalAction(requestId: String, isApprove: Bool) {
        let action = isApprove ? "approve" : "reject"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/bash")
            task.arguments = [Self.scriptPath, action, requestId]

            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe

            do {
                try task.run()
                task.waitUntilExit()
            } catch {
                // Script execution failed silently
            }

            DispatchQueue.main.async {
                self?.reload()
            }
        }
    }
}

// MARK: - Action Handler

private class ApprovalActionHandler: NSObject {
    let requestId: String
    let isApprove: Bool
    weak var parentView: ApprovalQueueView?

    init(requestId: String, isApprove: Bool, parentView: ApprovalQueueView) {
        self.requestId = requestId
        self.isApprove = isApprove
        self.parentView = parentView
    }

    @objc func performAction() {
        parentView?.runApprovalAction(requestId: requestId, isApprove: isApprove)
    }
}

// MARK: - Flipped Clip View

private class ApprovalFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
