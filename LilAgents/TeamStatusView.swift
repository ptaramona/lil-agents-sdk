import AppKit

// MARK: - Agent State Model

enum AgentStatus {
    case idle
    case busy
    case offline
    case ready
}

struct AgentState {
    let id: String
    let displayName: String
    let title: String
    let color: NSColor
    let status: AgentStatus
    let lastActivity: String?
    let currentTask: String?
}

// MARK: - Team Status View

/// Shows a real-time status panel for all 6 agents, used by Clawrence (the orchestrator).
/// Displays agent cards with colored indicators, status, last activity, and current task.
class TeamStatusView: NSView {
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let summaryLabel = NSTextField(labelWithString: "")
    private var agentStates: [AgentState] = []

    private static let defaultAgents: [AgentState] = [
        AgentState(id: "clawrence", displayName: "Clawrence", title: "CSO",
                   color: NSColor(red: 0.2, green: 0.25, blue: 0.45, alpha: 1.0),
                   status: .idle, lastActivity: nil, currentTask: nil),
        AgentState(id: "minuel", displayName: "Minuel", title: "CSptO",
                   color: NSColor(red: 0.85, green: 0.35, blue: 0.15, alpha: 1.0),
                   status: .idle, lastActivity: nil, currentTask: nil),
        AgentState(id: "clawrice", displayName: "Clawrice", title: "CIO",
                   color: NSColor(red: 0.15, green: 0.55, blue: 0.35, alpha: 1.0),
                   status: .idle, lastActivity: nil, currentTask: nil),
        AgentState(id: "macgyver", displayName: "MacGyver", title: "CTO",
                   color: NSColor(red: 0.55, green: 0.25, blue: 0.65, alpha: 1.0),
                   status: .idle, lastActivity: nil, currentTask: nil),
        AgentState(id: "clawdia", displayName: "Clawdia", title: "CMO",
                   color: NSColor(red: 0.75, green: 0.2, blue: 0.45, alpha: 1.0),
                   status: .idle, lastActivity: nil, currentTask: nil),
        AgentState(id: "jensen", displayName: "Jensen", title: "CSecO",
                   color: NSColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1.0),
                   status: .idle, lastActivity: nil, currentTask: nil),
    ]

    // MARK: - Callbacks

    var onRefresh: (() -> Void)?

    // MARK: - Init

    init(frame: NSRect, theme: PopoverTheme) {
        self.theme = theme
        self.agentStates = Self.defaultAgents
        super.init(frame: frame)
        setupViews()
        rebuild()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Public

    func updateAgentStates(_ states: [AgentState]) {
        agentStates = states
        rebuild()
    }

    // MARK: - Setup

    private func setupViews() {
        wantsLayer = true

        // Header bar
        let headerBar = NSView()
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = theme.inputBg.cgColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)

        let headerLabel = NSTextField(labelWithString: "TEAM STATUS")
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

        // Summary label (X active, Y idle, Z offline)
        summaryLabel.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        summaryLabel.textColor = theme.textDim
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(summaryLabel)

        // Scroll area
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        addSubview(scrollView)

        stackView.orientation = .vertical
        stackView.spacing = 6
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let clipView = TeamStatusFlippedClip()
        clipView.drawsBackground = false
        clipView.documentView = stackView
        scrollView.contentView = clipView

        NSLayoutConstraint.activate([
            // Header
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 28),

            headerLabel.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 12),
            headerLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            refreshButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -8),
            refreshButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 20),
            refreshButton.heightAnchor.constraint(equalToConstant: 20),

            // Summary
            summaryLabel.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 6),
            summaryLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            summaryLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            // Scroll view
            scrollView.topAnchor.constraint(equalTo: summaryLabel.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    // MARK: - Actions

    @objc private func refreshTapped() {
        onRefresh?()
    }

    // MARK: - Rendering

    private func rebuild() {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        updateSummary()

        for agent in agentStates {
            let card = makeCard(for: agent)
            stackView.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        }
    }

    private func updateSummary() {
        let active = agentStates.filter { $0.status == .busy }.count
        let idle = agentStates.filter { $0.status == .idle || $0.status == .ready }.count
        let offline = agentStates.filter { $0.status == .offline }.count
        summaryLabel.stringValue = "\(active) active, \(idle) idle, \(offline) offline"
    }

    private func makeCard(for agent: AgentState) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.backgroundColor = theme.inputBg.cgColor
        card.layer?.cornerRadius = 6
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.translatesAutoresizingMaskIntoConstraints = false

        // Agent color dot with heartbeat pulse
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 5
        dot.layer?.backgroundColor = agent.color.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(dot)

        // Heartbeat: double opacity pulse
        let pulse = CAAnimationGroup()
        let beat1 = CABasicAnimation(keyPath: "opacity")
        beat1.fromValue = 1.0
        beat1.toValue = 0.3
        beat1.duration = 0.15
        beat1.beginTime = 0.0
        let beat1b = CABasicAnimation(keyPath: "opacity")
        beat1b.fromValue = 0.3
        beat1b.toValue = 1.0
        beat1b.duration = 0.15
        beat1b.beginTime = 0.15
        let beat2 = CABasicAnimation(keyPath: "opacity")
        beat2.fromValue = 1.0
        beat2.toValue = 0.4
        beat2.duration = 0.12
        beat2.beginTime = 0.35
        let beat2b = CABasicAnimation(keyPath: "opacity")
        beat2b.fromValue = 0.4
        beat2b.toValue = 1.0
        beat2b.duration = 0.12
        beat2b.beginTime = 0.47
        pulse.animations = [beat1, beat1b, beat2, beat2b]
        pulse.duration = 2.5
        pulse.repeatCount = .infinity
        dot.layer?.add(pulse, forKey: "heartbeat")

        // Agent name + title
        let nameLabel = NSTextField(labelWithString: "\(agent.displayName) (\(agent.title))")
        nameLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        nameLabel.textColor = theme.textPrimary
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)

        // Status indicator dot + text
        let statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 3
        statusDot.layer?.backgroundColor = statusColor(for: agent.status).cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(statusDot)

        let statusLabel = NSTextField(labelWithString: statusText(for: agent.status))
        statusLabel.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        statusLabel.textColor = statusColor(for: agent.status)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(statusLabel)

        // Last activity (optional, right-aligned on name row)
        let activityLabel = NSTextField(labelWithString: agent.lastActivity ?? "")
        activityLabel.font = NSFont.systemFont(ofSize: 9, weight: .regular)
        activityLabel.textColor = theme.textDim
        activityLabel.alignment = .right
        activityLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(activityLabel)

        // Current task (optional, second row)
        let hasTask = agent.currentTask != nil && !(agent.currentTask!.isEmpty)
        let taskText: String
        if let task = agent.currentTask, !task.isEmpty {
            taskText = task.count > 80 ? String(task.prefix(80)) + "..." : task
        } else {
            taskText = ""
        }

        let taskLabel = NSTextField(labelWithString: taskText)
        taskLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        taskLabel.textColor = theme.textDim
        taskLabel.lineBreakMode = .byTruncatingTail
        taskLabel.maximumNumberOfLines = 1
        taskLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        taskLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(taskLabel)

        let cardHeight: CGFloat = hasTask ? 52 : 34

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: cardHeight),

            // Agent color dot
            dot.widthAnchor.constraint(equalToConstant: 10),
            dot.heightAnchor.constraint(equalToConstant: 10),
            dot.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            dot.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),

            // Name
            nameLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            nameLabel.centerYAnchor.constraint(equalTo: dot.centerYAnchor),

            // Status dot
            statusDot.widthAnchor.constraint(equalToConstant: 6),
            statusDot.heightAnchor.constraint(equalToConstant: 6),
            statusDot.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 8),
            statusDot.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),

            // Status text
            statusLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 4),
            statusLabel.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),

            // Last activity (right side)
            activityLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            activityLabel.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),

            // Task label (second row)
            taskLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            taskLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            taskLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
        ])

        return card
    }

    // MARK: - Helpers

    private func statusColor(for status: AgentStatus) -> NSColor {
        switch status {
        case .idle:    return theme.textDim
        case .busy:    return theme.accentColor
        case .offline: return theme.errorColor
        case .ready:   return theme.successColor
        }
    }

    private func statusText(for status: AgentStatus) -> String {
        switch status {
        case .idle:    return "idle"
        case .busy:    return "busy"
        case .offline: return "offline"
        case .ready:   return "ready"
        }
    }
}

private class TeamStatusFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
