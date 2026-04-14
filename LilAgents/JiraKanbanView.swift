import AppKit

// MARK: - Jira Ticket Model

private struct JiraTicket {
    let key: String
    let summary: String
    let status: String
    let priority: String
    let agentLabel: String

    var agentName: String {
        // Extract name from "agent-macgyver" style labels
        let raw = agentLabel
            .replacingOccurrences(of: "agent-", with: "")
            .lowercased()
        switch raw {
        case "clawrence": return "Clawrence"
        case "minuel":    return "Minuel"
        case "clawrice":  return "Clawrice"
        case "macgyver":  return "MacGyver"
        case "clawdia":   return "Clawdia"
        case "jensen":    return "Jensen"
        default:          return raw.capitalized
        }
    }
}

// MARK: - Dynamic Status Helpers

/// Returns a deterministic tint color based on the status name.
private func statusTintColor(for status: String) -> NSColor {
    let lower = status.lowercased()
    if lower.contains("done") || lower.contains("closed") || lower.contains("resolved") {
        return NSColor(red: 0.4, green: 0.8, blue: 0.45, alpha: 1.0)   // green
    } else if lower.contains("progress") {
        return NSColor(red: 0.95, green: 0.75, blue: 0.3, alpha: 1.0)  // amber
    } else if lower.contains("review") {
        return NSColor(red: 0.65, green: 0.45, blue: 0.85, alpha: 1.0) // purple
    } else if lower.contains("email") {
        return NSColor(red: 0.35, green: 0.6, blue: 0.95, alpha: 1.0)  // blue
    } else if lower.contains("to do") || lower.contains("open") || lower.contains("backlog") {
        return NSColor(red: 0.55, green: 0.75, blue: 0.95, alpha: 1.0) // light blue
    } else {
        return NSColor(red: 0.6, green: 0.6, blue: 0.65, alpha: 1.0)   // neutral gray
    }
}

/// Returns a background tint (low alpha) for a status column.
private func statusBgTint(for status: String) -> NSColor {
    return statusTintColor(for: status).withAlphaComponent(0.08)
}

/// Returns a sort priority for column ordering.
/// Lower values appear first. "To Do"-like statuses come first, "Done"-like last.
private func statusSortPriority(for status: String) -> Int {
    let lower = status.lowercased()
    if lower.contains("to do") || lower.contains("open") || lower.contains("backlog") {
        return 0
    } else if lower.contains("done") || lower.contains("closed") || lower.contains("resolved") {
        return 2
    } else {
        return 1
    }
}

/// Sorts status strings: to-do-like first, then alphabetical middle, done-like last.
private func sortedStatuses(_ statuses: [String]) -> [String] {
    return statuses.sorted { a, b in
        let pa = statusSortPriority(for: a)
        let pb = statusSortPriority(for: b)
        if pa != pb { return pa < pb }
        return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
    }
}

// MARK: - View Mode Enum

private enum KanbanViewMode: Int {
    case kanban = 0
    case projects = 1
}

// MARK: - Project Model

private struct JiraProject {
    let key: String
    let name: String
    var ticketCount: Int = 0
    var doneCount: Int = 0
}

// MARK: - Work Product Model

private struct WorkProduct {
    enum Kind { case commit, pr }
    let kind: Kind
    let title: String
    let status: String?  // for PRs: open, merged, closed
    let url: String?     // for PRs
}

// MARK: - Jira Kanban View

class JiraKanbanView: NSView {
    private let theme: PopoverTheme
    private let columnContainer = NSStackView()
    private var tickets: [JiraTicket] = []
    private var isLoading = false

    private let agentFilterPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let ticketCountLabel = NSTextField(labelWithString: "")

    // View mode toggle
    private var viewMode: KanbanViewMode = .kanban
    private let viewModeControl = NSSegmentedControl()
    private let projectsContainer = NSScrollView()
    private var projectsStack = NSStackView()
    private var projects: [JiraProject] = []
    private var projectFilter: String?  // When set, Kanban shows only this project's tickets

    // Detail panel
    private var detailPanel: NSView?
    private var detailDivider: NSView?
    private var selectedTicket: JiraTicket?
    private var columnTrailing: NSLayoutConstraint?
    private var commentStack: NSStackView?
    private var commentInput: NSTextField?
    private var outputsStack: NSStackView?

    /// When set, the filter dropdown defaults to this agent on first load.
    var defaultAgent: String?

    /// Called when a ticket card is clicked. Parameters: (ticketKey, summary).
    var onAssignWork: ((String, String) -> Void)?

    /// Called to send a message to a specific agent (for @mentions in comments)
    var onMentionAgent: ((String, String) -> Void)?

    private static let agentNames = ["All Agents", "Clawrence", "Minuel", "Clawrice", "MacGyver", "Clawdia", "Jensen"]
    private static let agents = ["clawrence", "minuel", "clawrice", "macgyver", "clawdia", "jensen"]

    private static let jiraScript: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/.claude/scripts/jira.sh"
    }()

    /// The currently selected agent filter (lowercase), or nil for all agents.
    private var selectedAgentFilter: String? {
        let index = agentFilterPopUp.indexOfSelectedItem
        if index <= 0 { return nil }
        return Self.agents[index - 1]
    }

    // MARK: - Init

    init(frame: NSRect, theme: PopoverTheme, agentFilter: String? = nil) {
        self.theme = theme
        super.init(frame: frame)
        self.defaultAgent = agentFilter
        setupViews()
        applyDefaultAgent()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Public

    func reload() {
        guard !isLoading else { return }
        isLoading = true
        tickets = []
        renderColumns()

        let agentsToFetch: [String]
        if let filtered = selectedAgentFilter {
            agentsToFetch = [filtered]
        } else {
            agentsToFetch = Self.agents
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            var allTickets: [JiraTicket] = []

            for agent in agentsToFetch {
                let parsed = self.fetchTickets(for: agent)
                allTickets.append(contentsOf: parsed)
            }

            DispatchQueue.main.async {
                self.tickets = allTickets
                self.isLoading = false
                self.updateTicketCount()
                self.renderColumns()
            }
        }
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

        let headerLabel = NSTextField(labelWithString: "KANBAN BOARD")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        // Agent filter dropdown
        agentFilterPopUp.removeAllItems()
        agentFilterPopUp.addItems(withTitles: Self.agentNames)
        agentFilterPopUp.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        agentFilterPopUp.isBordered = false
        agentFilterPopUp.target = self
        agentFilterPopUp.action = #selector(agentFilterChanged)
        agentFilterPopUp.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(agentFilterPopUp)

        // View mode segmented control (Board / Projects)
        viewModeControl.segmentCount = 2
        viewModeControl.setLabel("Board", forSegment: 0)
        viewModeControl.setLabel("Projects", forSegment: 1)
        viewModeControl.setWidth(55, forSegment: 0)
        viewModeControl.setWidth(60, forSegment: 1)
        viewModeControl.selectedSegment = 0
        viewModeControl.segmentStyle = .rounded
        viewModeControl.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        viewModeControl.target = self
        viewModeControl.action = #selector(viewModeChanged)
        viewModeControl.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(viewModeControl)

        // Ticket count label
        ticketCountLabel.font = NSFont.systemFont(ofSize: 9, weight: .regular)
        ticketCountLabel.textColor = theme.textDim
        ticketCountLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(ticketCountLabel)

        let refreshButton = NSButton(title: "", target: self, action: #selector(refreshTapped))
        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")
        refreshButton.imagePosition = .imageOnly
        refreshButton.isBordered = false
        refreshButton.contentTintColor = theme.accentColor
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(refreshButton)

        // Column container (Kanban view)
        columnContainer.orientation = .horizontal
        columnContainer.spacing = 6
        columnContainer.distribution = .fillEqually
        columnContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(columnContainer)

        // Projects container (Projects view)
        projectsStack = NSStackView()
        projectsStack.orientation = .vertical
        projectsStack.spacing = 8
        projectsStack.alignment = .leading
        projectsStack.translatesAutoresizingMaskIntoConstraints = false

        projectsContainer.translatesAutoresizingMaskIntoConstraints = false
        projectsContainer.hasVerticalScroller = true
        projectsContainer.scrollerStyle = .overlay
        projectsContainer.drawsBackground = false
        let projectsClip = JiraKanbanFlippedClip()
        projectsClip.drawsBackground = false
        projectsClip.documentView = projectsStack
        projectsContainer.contentView = projectsClip
        projectsContainer.isHidden = true
        addSubview(projectsContainer)

        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 28),

            headerLabel.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 12),
            headerLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            agentFilterPopUp.leadingAnchor.constraint(equalTo: headerLabel.trailingAnchor, constant: 8),
            agentFilterPopUp.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            agentFilterPopUp.widthAnchor.constraint(lessThanOrEqualToConstant: 120),

            viewModeControl.leadingAnchor.constraint(equalTo: agentFilterPopUp.trailingAnchor, constant: 8),
            viewModeControl.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            ticketCountLabel.leadingAnchor.constraint(equalTo: viewModeControl.trailingAnchor, constant: 8),
            ticketCountLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            refreshButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -8),
            refreshButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 20),
            refreshButton.heightAnchor.constraint(equalToConstant: 20),

            columnContainer.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 6),
            columnContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            columnContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            columnContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),

            projectsContainer.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 6),
            projectsContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            projectsContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            projectsContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),

            projectsStack.leadingAnchor.constraint(equalTo: projectsContainer.leadingAnchor),
            projectsStack.trailingAnchor.constraint(equalTo: projectsContainer.trailingAnchor),
        ])
    }

    // MARK: - Actions

    @objc private func refreshTapped() {
        reload()
    }

    @objc private func agentFilterChanged() {
        projectFilter = nil
        reload()
    }

    @objc private func viewModeChanged() {
        viewMode = KanbanViewMode(rawValue: viewModeControl.selectedSegment) ?? .kanban
        switch viewMode {
        case .kanban:
            projectsContainer.isHidden = true
            columnContainer.isHidden = false
            renderColumns()
        case .projects:
            closeDetail()
            columnContainer.isHidden = true
            projectsContainer.isHidden = false
            loadProjects()
        }
    }

    @objc private func projectCardClicked(_ gesture: NSClickGestureRecognizer) {
        guard let card = gesture.view else { return }
        let projectKey = card.accessibilityIdentifier()
        guard !projectKey.isEmpty else { return }
        projectFilter = projectKey
        viewMode = .kanban
        viewModeControl.selectedSegment = 0
        projectsContainer.isHidden = true
        columnContainer.isHidden = false
        renderColumns()
        updateTicketCount()
    }

    @objc private func ticketCardClicked(_ gesture: NSClickGestureRecognizer) {
        guard let card = gesture.view else { return }
        let key = card.accessibilityIdentifier()
        guard !key.isEmpty else { return }
        if let ticket = tickets.first(where: { $0.key == key }) {
            showDetail(for: ticket)
        }
    }

    private func showDetail(for ticket: JiraTicket) {
        closeDetail()
        selectedTicket = ticket

        // Divider line between columns and detail
        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor(white: 0.92, alpha: 1.0).cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(divider)
        detailDivider = divider

        // Detail panel (right side)
        let panel = NSView()
        panel.wantsLayer = true
        panel.layer?.backgroundColor = NSColor.white.cgColor
        panel.layer?.cornerRadius = 10
        panel.layer?.borderWidth = 0.5
        panel.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        panel.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        panel.layer?.shadowOffset = CGSize(width: 0, height: 1)
        panel.layer?.shadowRadius = 3
        panel.layer?.shadowOpacity = 1
        panel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(panel)
        detailPanel = panel

        // Shrink columns to make room
        if let ct = columnTrailing {
            ct.isActive = false
        }
        let ct = columnContainer.trailingAnchor.constraint(equalTo: leadingAnchor, constant: bounds.width * 0.58)
        ct.isActive = true
        columnTrailing = ct

        NSLayoutConstraint.activate([
            divider.topAnchor.constraint(equalTo: columnContainer.topAnchor),
            divider.bottomAnchor.constraint(equalTo: columnContainer.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.leadingAnchor.constraint(equalTo: columnContainer.trailingAnchor, constant: 3),

            panel.topAnchor.constraint(equalTo: columnContainer.topAnchor),
            panel.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 3),
            panel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            panel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])

        // --- Header row ---
        let closeBtn = NSButton(title: "\u{2715}", target: self, action: #selector(closeDetailTapped))
        closeBtn.isBordered = false
        closeBtn.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        closeBtn.contentTintColor = NSColor(white: 0.4, alpha: 1)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(closeBtn)

        let keyLabel = NSTextField(labelWithString: ticket.key)
        keyLabel.font = NSFont.systemFont(ofSize: 13, weight: .bold)
        keyLabel.textColor = NSColor(white: 0.15, alpha: 1)
        keyLabel.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(keyLabel)

        let workBtn = NSButton(title: "Work on it", target: self, action: #selector(assignSelectedTicket))
        workBtn.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        workBtn.isBordered = false
        workBtn.wantsLayer = true
        workBtn.layer?.cornerRadius = 6
        workBtn.layer?.backgroundColor = theme.accentColor.cgColor
        workBtn.contentTintColor = .white
        workBtn.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(workBtn)

        NSLayoutConstraint.activate([
            closeBtn.topAnchor.constraint(equalTo: panel.topAnchor, constant: 8),
            closeBtn.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -8),
            closeBtn.widthAnchor.constraint(equalToConstant: 18),
            closeBtn.heightAnchor.constraint(equalToConstant: 18),
            keyLabel.topAnchor.constraint(equalTo: panel.topAnchor, constant: 8),
            keyLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            workBtn.centerYAnchor.constraint(equalTo: keyLabel.centerYAnchor),
            workBtn.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -6),
            workBtn.heightAnchor.constraint(equalToConstant: 20),
            workBtn.widthAnchor.constraint(equalToConstant: 70),
        ])

        // --- Title ---
        let titleLabel = NSTextField(wrappingLabelWithString: ticket.summary)
        titleLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        titleLabel.textColor = NSColor(white: 0.25, alpha: 1)
        titleLabel.maximumNumberOfLines = 3
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: keyLabel.bottomAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
        ])

        // --- Properties card ---
        let propsCard = NSView()
        propsCard.wantsLayer = true
        propsCard.layer?.cornerRadius = 10
        propsCard.layer?.backgroundColor = NSColor.white.cgColor
        propsCard.layer?.borderWidth = 0.5
        propsCard.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        propsCard.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        propsCard.layer?.shadowOffset = CGSize(width: 0, height: 1)
        propsCard.layer?.shadowRadius = 3
        propsCard.layer?.shadowOpacity = 1
        propsCard.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(propsCard)

        let statusRow = makePropertyRow(icon: "circle.fill", label: "Status", value: ticket.status, color: statusTintColor(for: ticket.status))
        let priorityRow = makePropertyRow(icon: "flag.fill", label: "Priority", value: ticket.priority, color: priorityColor(ticket.priority))
        let agentRow = makePropertyRow(icon: "person.fill", label: "Agent", value: ticket.agentName, color: agentColor(ticket.agentName))

        let propsStack = NSStackView(views: [statusRow, priorityRow, agentRow])
        propsStack.orientation = .vertical
        propsStack.spacing = 4
        propsStack.alignment = .leading
        propsStack.translatesAutoresizingMaskIntoConstraints = false
        propsCard.addSubview(propsStack)

        NSLayoutConstraint.activate([
            propsCard.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            propsCard.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            propsCard.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),

            propsStack.topAnchor.constraint(equalTo: propsCard.topAnchor, constant: 6),
            propsStack.leadingAnchor.constraint(equalTo: propsCard.leadingAnchor, constant: 8),
            propsStack.trailingAnchor.constraint(equalTo: propsCard.trailingAnchor, constant: -8),
            propsStack.bottomAnchor.constraint(equalTo: propsCard.bottomAnchor, constant: -6),
        ])

        // --- Move-To status buttons ---
        let moveLabel = NSTextField(labelWithString: "MOVE TO")
        moveLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        moveLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        moveLabel.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(moveLabel)

        let statusNames = ["To Do", "In Progress", "In Review", "Done"]
        let moveStack = NSStackView()
        moveStack.orientation = .horizontal
        moveStack.spacing = 4
        moveStack.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(moveStack)

        for status in statusNames {
            let btn = NSButton(title: status, target: self, action: #selector(statusButtonClicked(_:)))
            btn.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
            btn.isBordered = false
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 6
            let tint = statusTintColor(for: status)
            let isCurrent = ticket.status.lowercased() == status.lowercased()
            btn.layer?.backgroundColor = isCurrent ? tint.withAlphaComponent(0.25).cgColor : tint.withAlphaComponent(0.1).cgColor
            btn.contentTintColor = tint
            btn.tag = statusNames.firstIndex(of: status) ?? 0
            btn.toolTip = status
            moveStack.addArrangedSubview(btn)
        }

        NSLayoutConstraint.activate([
            moveLabel.topAnchor.constraint(equalTo: propsCard.bottomAnchor, constant: 10),
            moveLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            moveStack.topAnchor.constraint(equalTo: moveLabel.bottomAnchor, constant: 4),
            moveStack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            moveStack.trailingAnchor.constraint(lessThanOrEqualTo: panel.trailingAnchor, constant: -12),
        ])

        // --- Comments section ---
        let commentsLabel = NSTextField(labelWithString: "COMMENTS")
        commentsLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        commentsLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        commentsLabel.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(commentsLabel)

        let cStack = NSStackView()
        cStack.orientation = .vertical
        cStack.spacing = 4
        cStack.alignment = .leading
        cStack.translatesAutoresizingMaskIntoConstraints = false
        commentStack = cStack

        let commentsScroll = NSScrollView()
        commentsScroll.translatesAutoresizingMaskIntoConstraints = false
        commentsScroll.hasVerticalScroller = true
        commentsScroll.scrollerStyle = .overlay
        commentsScroll.drawsBackground = false
        let commentsClip = JiraKanbanFlippedClip()
        commentsClip.drawsBackground = false
        commentsClip.documentView = cStack
        commentsScroll.contentView = commentsClip
        panel.addSubview(commentsScroll)

        // Comment input
        let inputField = NSTextField()
        inputField.placeholderString = "Add comment... (use @agent to mention)"
        inputField.font = NSFont.systemFont(ofSize: 10)
        inputField.isBordered = true
        inputField.translatesAutoresizingMaskIntoConstraints = false
        inputField.target = self
        inputField.action = #selector(sendComment)
        panel.addSubview(inputField)
        commentInput = inputField

        // --- Outputs section ---
        let outputsLabel = NSTextField(labelWithString: "OUTPUTS")
        outputsLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        outputsLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        outputsLabel.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(outputsLabel)

        let oStack = NSStackView()
        oStack.orientation = .vertical
        oStack.spacing = 4
        oStack.alignment = .leading
        oStack.translatesAutoresizingMaskIntoConstraints = false
        outputsStack = oStack

        let outputsScroll = NSScrollView()
        outputsScroll.translatesAutoresizingMaskIntoConstraints = false
        outputsScroll.hasVerticalScroller = true
        outputsScroll.scrollerStyle = .overlay
        outputsScroll.drawsBackground = false
        let outputsClip = JiraKanbanFlippedClip()
        outputsClip.drawsBackground = false
        outputsClip.documentView = oStack
        outputsScroll.contentView = outputsClip
        panel.addSubview(outputsScroll)

        // Loading placeholder for outputs
        let outputsLoading = NSTextField(labelWithString: "Loading outputs...")
        outputsLoading.font = NSFont.systemFont(ofSize: 9)
        outputsLoading.textColor = theme.textDim
        oStack.addArrangedSubview(outputsLoading)

        NSLayoutConstraint.activate([
            commentsLabel.topAnchor.constraint(equalTo: moveStack.bottomAnchor, constant: 10),
            commentsLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),

            commentsScroll.topAnchor.constraint(equalTo: commentsLabel.bottomAnchor, constant: 4),
            commentsScroll.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            commentsScroll.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
            commentsScroll.bottomAnchor.constraint(equalTo: inputField.topAnchor, constant: -4),

            cStack.leadingAnchor.constraint(equalTo: commentsScroll.leadingAnchor),
            cStack.trailingAnchor.constraint(equalTo: commentsScroll.trailingAnchor),

            inputField.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            inputField.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
            inputField.bottomAnchor.constraint(equalTo: outputsLabel.topAnchor, constant: -8),
            inputField.heightAnchor.constraint(equalToConstant: 24),

            outputsLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),

            outputsScroll.topAnchor.constraint(equalTo: outputsLabel.bottomAnchor, constant: 4),
            outputsScroll.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            outputsScroll.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
            outputsScroll.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -8),
            outputsScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 60),
            outputsScroll.heightAnchor.constraint(lessThanOrEqualToConstant: 120),

            oStack.leadingAnchor.constraint(equalTo: outputsScroll.leadingAnchor),
            oStack.trailingAnchor.constraint(equalTo: outputsScroll.trailingAnchor),
        ])

        // Load comments and outputs in background
        loadComments(for: ticket.key)
        loadOutputs(for: ticket.key)
    }

    @objc private func closeDetailTapped() {
        closeDetail()
    }

    private func closeDetail() {
        detailPanel?.removeFromSuperview()
        detailPanel = nil
        detailDivider?.removeFromSuperview()
        detailDivider = nil
        selectedTicket = nil
        commentStack = nil
        commentInput = nil
        outputsStack = nil

        if let ct = columnTrailing {
            ct.isActive = false
            columnTrailing = nil
        }
        // Restore original trailing constraint
        let original = columnContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6)
        original.isActive = true
        columnTrailing = original
    }

    @objc private func assignSelectedTicket() {
        guard let ticket = selectedTicket else { return }
        onAssignWork?(ticket.key, ticket.summary)
    }

    @objc private func statusButtonClicked(_ sender: NSButton) {
        guard let ticket = selectedTicket else { return }
        let statusNames = ["To Do", "In Progress", "In Review", "Done"]
        let jiraTransitions = ["To Do": "11", "In Progress": "21", "In Review": "31", "Done": "41"]
        guard sender.tag < statusNames.count else { return }
        let targetStatus = statusNames[sender.tag]
        guard let transitionId = jiraTransitions[targetStatus] else { return }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let script = Self.jiraScript
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script, "transition", ticket.key, transitionId]
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            try? process.run()
            process.waitUntilExit()

            DispatchQueue.main.async {
                self?.closeDetail()
                self?.reload()
            }
        }
    }

    /// Moves a ticket to a new status column via drag-and-drop
    private func moveTicket(key: String, toStatus targetStatus: String) {
        guard let ticket = tickets.first(where: { $0.key == key }) else { return }
        // Don't move to the same status
        if ticket.status.lowercased() == targetStatus.lowercased() { return }

        let jiraTransitions = ["To Do": "11", "In Progress": "21", "In Review": "31", "Done": "41"]
        // Try exact match first, then case-insensitive
        let transitionId = jiraTransitions[targetStatus] ?? jiraTransitions.first(where: { $0.key.lowercased() == targetStatus.lowercased() })?.value
        guard let tId = transitionId else { return }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let script = Self.jiraScript
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script, "transition", key, tId]
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            try? process.run()
            process.waitUntilExit()

            DispatchQueue.main.async {
                self?.closeDetail()
                self?.reload()
            }
        }
    }

    @objc private func sendComment() {
        guard let ticket = selectedTicket,
              let input = commentInput,
              !input.stringValue.trimmingCharacters(in: .whitespaces).isEmpty else { return }

        let text = input.stringValue
        input.stringValue = ""

        // Check for @mentions
        let mentionPattern = try? NSRegularExpression(pattern: "@(\\w+)", options: [])
        let matches = mentionPattern?.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text)) ?? []
        for match in matches {
            if let range = Range(match.range(at: 1), in: text) {
                let mentioned = String(text[range]).lowercased()
                if Self.agents.contains(mentioned) {
                    onMentionAgent?(mentioned, "Re \(ticket.key): \(text)")
                }
            }
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let script = Self.jiraScript
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script, "comment", ticket.key, text]
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            try? process.run()
            process.waitUntilExit()

            DispatchQueue.main.async {
                self?.loadComments(for: ticket.key)
            }
        }
    }

    private func loadComments(for ticketKey: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let script = Self.jiraScript
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script, "get", ticketKey]

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            try? process.run()
            process.waitUntilExit()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""

            // Parse comments from output — look for lines like "Comment by Author (date): text"
            var comments: [(author: String, text: String)] = []
            let lines = output.components(separatedBy: "\n")
            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("Comment by ") {
                    if let colonIdx = trimmed.range(of: "): ") {
                        let authorPart = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 11)..<colonIdx.lowerBound])
                        let text = String(trimmed[colonIdx.upperBound...])
                        // Strip date in parens from author
                        let author = authorPart.components(separatedBy: " (").first ?? authorPart
                        comments.append((author: author, text: text))
                    }
                }
            }

            DispatchQueue.main.async {
                guard let self = self, let stack = self.commentStack else { return }
                stack.arrangedSubviews.forEach { $0.removeFromSuperview() }

                if comments.isEmpty {
                    let empty = NSTextField(labelWithString: "No comments yet")
                    empty.font = NSFont.systemFont(ofSize: 9)
                    empty.textColor = self.theme.textDim
                    stack.addArrangedSubview(empty)
                } else {
                    for comment in comments.suffix(10) {
                        let bubble = self.makeCommentBubble(author: comment.author, text: comment.text)
                        stack.addArrangedSubview(bubble)
                    }
                }
            }
        }
    }

    private func makeCommentBubble(author: String, text: String) -> NSView {
        let bubble = NSView()
        bubble.wantsLayer = true
        bubble.layer?.cornerRadius = 10
        bubble.layer?.backgroundColor = NSColor.white.cgColor
        bubble.layer?.borderWidth = 0.5
        bubble.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        bubble.translatesAutoresizingMaskIntoConstraints = false

        let authorLabel = NSTextField(labelWithString: author)
        authorLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        authorLabel.textColor = NSColor(white: 0.3, alpha: 1)
        authorLabel.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(authorLabel)

        let textLabel = NSTextField(wrappingLabelWithString: text)
        textLabel.font = NSFont.systemFont(ofSize: 10)
        textLabel.textColor = NSColor(white: 0.2, alpha: 1)
        textLabel.maximumNumberOfLines = 5
        textLabel.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(textLabel)

        NSLayoutConstraint.activate([
            authorLabel.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 4),
            authorLabel.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 6),
            authorLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -6),
            textLabel.topAnchor.constraint(equalTo: authorLabel.bottomAnchor, constant: 2),
            textLabel.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 6),
            textLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -6),
            textLabel.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -4),
        ])

        return bubble
    }

    private func makePropertyRow(icon: String, label: String, value: String, color: NSColor) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.image = NSImage(systemSymbolName: icon, accessibilityDescription: label)
        iconView.contentTintColor = color
        iconView.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(iconView)

        let labelField = NSTextField(labelWithString: label)
        labelField.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        labelField.textColor = NSColor(white: 0.5, alpha: 1)
        labelField.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(labelField)

        let valueField = NSTextField(labelWithString: value)
        valueField.font = NSFont.systemFont(ofSize: 9, weight: .semibold)
        valueField.textColor = color
        valueField.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(valueField)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 18),
            iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 12),
            iconView.heightAnchor.constraint(equalToConstant: 12),
            labelField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 4),
            labelField.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            labelField.widthAnchor.constraint(equalToConstant: 50),
            valueField.leadingAnchor.constraint(equalTo: labelField.trailingAnchor, constant: 4),
            valueField.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            valueField.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor),
        ])

        return row
    }

    private func priorityColor(_ priority: String) -> NSColor {
        switch priority.lowercased() {
        case "highest", "critical": return NSColor(red: 0.85, green: 0.15, blue: 0.15, alpha: 1)
        case "high":                return NSColor(red: 0.9, green: 0.45, blue: 0.2, alpha: 1)
        case "medium":              return NSColor(red: 0.85, green: 0.7, blue: 0.2, alpha: 1)
        case "low":                 return NSColor(red: 0.4, green: 0.7, blue: 0.4, alpha: 1)
        case "lowest":              return NSColor(red: 0.5, green: 0.6, blue: 0.7, alpha: 1)
        default:                    return NSColor(white: 0.5, alpha: 1)
        }
    }

    private func applyDefaultAgent() {
        guard let agent = defaultAgent else { return }
        let lowered = agent.lowercased()
        if let idx = Self.agents.firstIndex(of: lowered) {
            agentFilterPopUp.selectItem(at: idx + 1) // +1 because index 0 is "All Agents"
        }
    }

    private func updateTicketCount() {
        let displayTickets: [JiraTicket]
        if let pf = projectFilter {
            displayTickets = tickets.filter { $0.key.hasPrefix(pf + "-") }
        } else {
            displayTickets = tickets
        }
        let count = displayTickets.count
        let filterNote = projectFilter != nil ? " [\(projectFilter!)]" : ""
        ticketCountLabel.stringValue = "\(count) ticket\(count == 1 ? "" : "s")\(filterNote)"
    }

    // MARK: - Rendering

    private func renderColumns() {
        columnContainer.arrangedSubviews.forEach { $0.removeFromSuperview() }

        // Apply project filter if set
        let displayTickets: [JiraTicket]
        if let pf = projectFilter {
            displayTickets = tickets.filter { $0.key.hasPrefix(pf + "-") }
        } else {
            displayTickets = tickets
        }

        // Group tickets by their actual Jira status
        var grouped: [String: [JiraTicket]] = [:]
        for ticket in displayTickets {
            grouped[ticket.status, default: []].append(ticket)
        }

        let orderedStatuses = sortedStatuses(Array(grouped.keys))

        for status in orderedStatuses {
            let colTickets = grouped[status] ?? []
            let colView = makeColumn(status: status, tickets: colTickets)
            columnContainer.addArrangedSubview(colView)
        }

        // If no tickets at all and not loading, show nothing (empty board)
        // If loading, renderColumns is called with empty tickets already
    }

    private func makeColumn(status: String, tickets: [JiraTicket]) -> NSView {
        let tintColor = statusTintColor(for: status)
        let bgTint = statusBgTint(for: status)

        let container = KanbanDropColumn(statusName: status)
        container.wantsLayer = true
        container.layer?.cornerRadius = 10
        container.layer?.backgroundColor = bgTint.cgColor
        container.translatesAutoresizingMaskIntoConstraints = false

        // Wire up drag-and-drop handler
        container.onTicketDropped = { [weak self] ticketKey, targetStatus in
            self?.moveTicket(key: ticketKey, toStatus: targetStatus)
        }

        // Column header
        let header = NSView()
        header.wantsLayer = true
        header.layer?.backgroundColor = tintColor.withAlphaComponent(0.12).cgColor
        header.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(header)

        let titleLabel = NSTextField(labelWithString: status.uppercased())
        titleLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        titleLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)

        // Count badge
        let countBadge = NSTextField(labelWithString: "\(tickets.count)")
        countBadge.font = NSFont.systemFont(ofSize: 8, weight: .bold)
        countBadge.textColor = theme.popoverBg
        countBadge.alignment = .center
        countBadge.wantsLayer = true
        countBadge.layer?.cornerRadius = 7
        countBadge.layer?.backgroundColor = tintColor.withAlphaComponent(0.7).cgColor
        countBadge.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(countBadge)

        // Scroll view for cards
        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        container.addSubview(scrollView)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 4
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false

        let clip = JiraKanbanFlippedClip()
        clip.drawsBackground = false
        clip.documentView = stack
        scrollView.contentView = clip

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: container.topAnchor),
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 26),

            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 8),
            titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: countBadge.leadingAnchor, constant: -4),

            countBadge.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -8),
            countBadge.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            countBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 14),
            countBadge.heightAnchor.constraint(equalToConstant: 14),

            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),

            stack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])

        if tickets.isEmpty {
            let emptyLabel = NSTextField(labelWithString: isLoading ? "Loading..." : "No tickets")
            emptyLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
            emptyLabel.textColor = theme.textDim
            emptyLabel.alignment = .center
            emptyLabel.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(emptyLabel)
        } else {
            for ticket in tickets {
                let card = makeTicketCard(ticket)
                stack.addArrangedSubview(card)
                card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
        }

        return container
    }

    private func makeTicketCard(_ ticket: JiraTicket) -> NSView {
        let card = KanbanHoverCardView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = NSColor.white.cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.translatesAutoresizingMaskIntoConstraints = false

        // Store ticket key for click handler
        card.setAccessibilityIdentifier(ticket.key)
        let clickGesture = NSClickGestureRecognizer(target: self, action: #selector(ticketCardClicked(_:)))
        card.addGestureRecognizer(clickGesture)

        // Ticket key (bold)
        let keyLabel = NSTextField(labelWithString: ticket.key)
        keyLabel.font = NSFont.systemFont(ofSize: 10, weight: .bold)
        keyLabel.textColor = NSColor(white: 0.15, alpha: 1.0)
        keyLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(keyLabel)

        // Summary (11pt, 2 lines max)
        let summaryLabel = NSTextField(wrappingLabelWithString: ticket.summary)
        summaryLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        summaryLabel.textColor = NSColor(white: 0.3, alpha: 1.0)
        summaryLabel.maximumNumberOfLines = 2
        summaryLabel.lineBreakMode = .byTruncatingTail
        summaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(summaryLabel)

        // Agent label pill
        let pill = NSView()
        pill.wantsLayer = true
        pill.layer?.cornerRadius = 6
        pill.layer?.backgroundColor = NSColor(white: 0.94, alpha: 1.0).cgColor
        pill.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(pill)

        let agentDot = NSView()
        agentDot.wantsLayer = true
        agentDot.layer?.cornerRadius = 3
        agentDot.layer?.backgroundColor = agentColor(ticket.agentName).cgColor
        agentDot.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(agentDot)

        let agentNameLabel = NSTextField(labelWithString: ticket.agentName)
        agentNameLabel.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        agentNameLabel.textColor = NSColor(white: 0.4, alpha: 1.0)
        agentNameLabel.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(agentNameLabel)

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 70),

            keyLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),
            keyLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            keyLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),

            summaryLabel.topAnchor.constraint(equalTo: keyLabel.bottomAnchor, constant: 2),
            summaryLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            summaryLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),

            pill.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
            pill.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            pill.heightAnchor.constraint(equalToConstant: 14),

            agentDot.widthAnchor.constraint(equalToConstant: 6),
            agentDot.heightAnchor.constraint(equalToConstant: 6),
            agentDot.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 5),
            agentDot.centerYAnchor.constraint(equalTo: pill.centerYAnchor),

            agentNameLabel.leadingAnchor.constraint(equalTo: agentDot.trailingAnchor, constant: 4),
            agentNameLabel.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            agentNameLabel.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -6),
        ])

        return card
    }

    // MARK: - Data Fetching

    private func fetchTickets(for agent: String) -> [JiraTicket] {
        let script = Self.jiraScript
        guard FileManager.default.fileExists(atPath: script) else { return [] }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script, "my-tickets", agent]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return []
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8), !output.isEmpty else { return [] }

        return parseTickets(from: output, agentLabel: "agent-\(agent)")
    }

    private func parseTickets(from output: String, agentLabel: String) -> [JiraTicket] {
        // Parse lines like:
        //   BMS-42 [In Progress] (High) -- Summary text here
        var results: [JiraTicket] = []
        let lines = output.components(separatedBy: "\n")

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // Match: KEY [Status] (Priority) -- Summary
            // Pattern: starts with a project key like "BMS-42"
            guard let bracketOpen = trimmed.range(of: " ["),
                  let bracketClose = trimmed.range(of: "] "),
                  bracketClose.lowerBound > bracketOpen.upperBound else { continue }

            let key = String(trimmed[trimmed.startIndex..<bracketOpen.lowerBound])
            // Validate it looks like a ticket key (LETTERS-DIGITS)
            guard key.contains("-"),
                  key.rangeOfCharacter(from: .decimalDigits) != nil else { continue }

            let status = String(trimmed[bracketOpen.upperBound..<bracketClose.lowerBound])

            // Extract priority from (Priority)
            var priority = "Medium"
            let afterBracket = trimmed[bracketClose.upperBound...]
            if let parenOpen = afterBracket.range(of: "("),
               let parenClose = afterBracket.range(of: ")", range: parenOpen.upperBound..<afterBracket.endIndex) {
                priority = String(afterBracket[parenOpen.upperBound..<parenClose.lowerBound])
            }

            // Extract summary after the dash separator
            var summary = ""
            if let dashRange = trimmed.range(of: " \u{2014} ", range: bracketClose.upperBound..<trimmed.endIndex) {
                summary = String(trimmed[dashRange.upperBound...])
            } else if let dashRange = trimmed.range(of: " -- ", range: bracketClose.upperBound..<trimmed.endIndex) {
                summary = String(trimmed[dashRange.upperBound...])
            } else {
                // Fallback: everything after ") "
                if let parenClose = trimmed.range(of: ") ", range: bracketClose.upperBound..<trimmed.endIndex) {
                    summary = String(trimmed[parenClose.upperBound...])
                }
            }

            results.append(JiraTicket(
                key: key,
                summary: summary,
                status: status,
                priority: priority,
                agentLabel: agentLabel
            ))
        }

        return results
    }

    // MARK: - Projects View

    private func loadProjects() {
        let agentsToFetch: [String]
        if let filtered = selectedAgentFilter {
            agentsToFetch = [filtered]
        } else {
            agentsToFetch = Self.agents
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            var allProjects: [String: JiraProject] = [:]

            for agent in agentsToFetch {
                let script = Self.jiraScript
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/bash")
                process.arguments = [script, "projects", agent]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = Pipe()
                try? process.run()
                process.waitUntilExit()

                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8) ?? ""

                for line in output.components(separatedBy: "\n") {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    // Parse "KEY — Name" or "KEY -- Name"
                    var parts: [String]?
                    if trimmed.contains(" \u{2014} ") {
                        parts = trimmed.components(separatedBy: " \u{2014} ")
                    } else if trimmed.contains(" -- ") {
                        parts = trimmed.components(separatedBy: " -- ")
                    }
                    guard let p = parts, p.count >= 2 else { continue }
                    let key = p[0].trimmingCharacters(in: .whitespaces)
                    let name = p[1...].joined(separator: " -- ").trimmingCharacters(in: .whitespaces)
                    guard !key.isEmpty, key.rangeOfCharacter(from: .letters) != nil else { continue }
                    if allProjects[key] == nil {
                        allProjects[key] = JiraProject(key: key, name: name)
                    }
                }
            }

            // Compute ticket counts from already loaded tickets
            let currentTickets = self.tickets
            var result = Array(allProjects.values)

            for i in 0..<result.count {
                let prefix = result[i].key + "-"
                let projectTickets = currentTickets.filter { $0.key.hasPrefix(prefix) }
                result[i].ticketCount = projectTickets.count
                result[i].doneCount = projectTickets.filter {
                    let lower = $0.status.lowercased()
                    return lower.contains("done") || lower.contains("closed") || lower.contains("resolved")
                }.count
            }

            // Also discover projects from ticket keys that were not returned by the projects command
            var discoveredKeys = Set(result.map { $0.key })
            for ticket in currentTickets {
                if let dashRange = ticket.key.range(of: "-") {
                    let projectKey = String(ticket.key[..<dashRange.lowerBound])
                    if !discoveredKeys.contains(projectKey) {
                        discoveredKeys.insert(projectKey)
                        let prefix = projectKey + "-"
                        let projectTickets = currentTickets.filter { $0.key.hasPrefix(prefix) }
                        let doneCount = projectTickets.filter {
                            let lower = $0.status.lowercased()
                            return lower.contains("done") || lower.contains("closed") || lower.contains("resolved")
                        }.count
                        result.append(JiraProject(key: projectKey, name: projectKey, ticketCount: projectTickets.count, doneCount: doneCount))
                    }
                }
            }

            result.sort { $0.key < $1.key }

            DispatchQueue.main.async {
                self.projects = result
                self.renderProjects()
            }
        }
    }

    private func renderProjects() {
        projectsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if projects.isEmpty {
            let empty = NSTextField(labelWithString: "No projects found")
            empty.font = NSFont.systemFont(ofSize: 11)
            empty.textColor = theme.textDim
            empty.translatesAutoresizingMaskIntoConstraints = false
            projectsStack.addArrangedSubview(empty)
            return
        }

        // Grid: 2 cards per row using horizontal stacks
        var row: [JiraProject] = []
        for project in projects {
            row.append(project)
            if row.count == 2 {
                let rowStack = makeProjectRow(row)
                projectsStack.addArrangedSubview(rowStack)
                rowStack.widthAnchor.constraint(equalTo: projectsStack.widthAnchor).isActive = true
                row = []
            }
        }
        if !row.isEmpty {
            let rowStack = makeProjectRow(row)
            projectsStack.addArrangedSubview(rowStack)
            rowStack.widthAnchor.constraint(equalTo: projectsStack.widthAnchor).isActive = true
        }
    }

    private func makeProjectRow(_ projects: [JiraProject]) -> NSStackView {
        let rowStack = NSStackView()
        rowStack.orientation = .horizontal
        rowStack.spacing = 8
        rowStack.distribution = .fillEqually
        rowStack.translatesAutoresizingMaskIntoConstraints = false

        for project in projects {
            let card = makeProjectCard(project)
            rowStack.addArrangedSubview(card)
        }

        return rowStack
    }

    private func makeProjectCard(_ project: JiraProject) -> NSView {
        let card = KanbanHoverCardView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = NSColor.white.cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.translatesAutoresizingMaskIntoConstraints = false
        card.setAccessibilityIdentifier(project.key)

        let click = NSClickGestureRecognizer(target: self, action: #selector(projectCardClicked(_:)))
        card.addGestureRecognizer(click)

        // Project key
        let keyLabel = NSTextField(labelWithString: project.key)
        keyLabel.font = NSFont.systemFont(ofSize: 12, weight: .bold)
        keyLabel.textColor = theme.accentColor
        keyLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(keyLabel)

        // Project name
        let nameLabel = NSTextField(labelWithString: project.name)
        nameLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        nameLabel.textColor = NSColor(white: 0.35, alpha: 1)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.maximumNumberOfLines = 1
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)

        // Ticket count
        let countText = "\(project.ticketCount) ticket\(project.ticketCount == 1 ? "" : "s")"
        let countLabel = NSTextField(labelWithString: countText)
        countLabel.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        countLabel.textColor = NSColor(white: 0.5, alpha: 1)
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(countLabel)

        // Progress bar background
        let progressBg = NSView()
        progressBg.wantsLayer = true
        progressBg.layer?.cornerRadius = 2
        progressBg.layer?.backgroundColor = NSColor(white: 0.9, alpha: 1).cgColor
        progressBg.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(progressBg)

        // Progress bar fill
        let progressFill = NSView()
        progressFill.wantsLayer = true
        progressFill.layer?.cornerRadius = 2
        progressFill.layer?.backgroundColor = NSColor(red: 0.4, green: 0.8, blue: 0.45, alpha: 1.0).cgColor
        progressFill.translatesAutoresizingMaskIntoConstraints = false
        progressBg.addSubview(progressFill)

        let ratio: CGFloat = project.ticketCount > 0 ? CGFloat(project.doneCount) / CGFloat(project.ticketCount) : 0

        // Done/total label
        let doneText = "\(project.doneCount)/\(project.ticketCount) done"
        let doneLabel = NSTextField(labelWithString: doneText)
        doneLabel.font = NSFont.systemFont(ofSize: 8, weight: .medium)
        doneLabel.textColor = NSColor(white: 0.55, alpha: 1)
        doneLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(doneLabel)

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 80),

            keyLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            keyLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),

            nameLabel.topAnchor.constraint(equalTo: keyLabel.bottomAnchor, constant: 2),
            nameLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            nameLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),

            countLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            countLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),

            progressBg.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            progressBg.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            progressBg.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            progressBg.heightAnchor.constraint(equalToConstant: 4),

            progressFill.topAnchor.constraint(equalTo: progressBg.topAnchor),
            progressFill.bottomAnchor.constraint(equalTo: progressBg.bottomAnchor),
            progressFill.leadingAnchor.constraint(equalTo: progressBg.leadingAnchor),
            progressFill.widthAnchor.constraint(equalTo: progressBg.widthAnchor, multiplier: max(0.01, ratio)),

            doneLabel.bottomAnchor.constraint(equalTo: progressBg.topAnchor, constant: -3),
            doneLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ])

        return card
    }

    // MARK: - Work Products (Outputs)

    private func loadOutputs(for ticketKey: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var products: [WorkProduct] = []

            // 1. Git commits mentioning the ticket key
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let workspace = "\(home)/Desktop/lil-agents"

            let gitProcess = Process()
            gitProcess.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            gitProcess.arguments = ["log", "--oneline", "--all", "--grep=\(ticketKey)"]
            gitProcess.currentDirectoryURL = URL(fileURLWithPath: workspace)
            let gitPipe = Pipe()
            gitProcess.standardOutput = gitPipe
            gitProcess.standardError = Pipe()
            try? gitProcess.run()
            gitProcess.waitUntilExit()

            let gitData = gitPipe.fileHandleForReading.readDataToEndOfFile()
            let gitOutput = String(data: gitData, encoding: .utf8) ?? ""
            for line in gitOutput.components(separatedBy: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { continue }
                products.append(WorkProduct(kind: .commit, title: trimmed, status: nil, url: nil))
            }

            // 2. GitHub PRs mentioning the ticket key (if gh is available)
            let ghProcess = Process()
            ghProcess.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            ghProcess.arguments = ["gh", "pr", "list", "--search", ticketKey, "--json", "number,title,state,url", "--limit", "10"]
            ghProcess.currentDirectoryURL = URL(fileURLWithPath: workspace)
            let ghPipe = Pipe()
            ghProcess.standardOutput = ghPipe
            ghProcess.standardError = Pipe()
            try? ghProcess.run()
            ghProcess.waitUntilExit()

            if ghProcess.terminationStatus == 0 {
                let ghData = ghPipe.fileHandleForReading.readDataToEndOfFile()
                if let jsonArray = try? JSONSerialization.jsonObject(with: ghData) as? [[String: Any]] {
                    for pr in jsonArray {
                        let title = pr["title"] as? String ?? "PR"
                        let state = (pr["state"] as? String ?? "open").lowercased()
                        let url = pr["url"] as? String
                        let number = pr["number"] as? Int
                        let displayTitle = number != nil ? "#\(number!) \(title)" : title
                        products.append(WorkProduct(kind: .pr, title: displayTitle, status: state, url: url))
                    }
                }
            }

            DispatchQueue.main.async {
                self?.renderOutputs(products)
            }
        }
    }

    private func renderOutputs(_ products: [WorkProduct]) {
        guard let stack = outputsStack else { return }
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if products.isEmpty {
            let empty = NSTextField(labelWithString: "No linked outputs")
            empty.font = NSFont.systemFont(ofSize: 9)
            empty.textColor = theme.textDim
            stack.addArrangedSubview(empty)
            return
        }

        for product in products.prefix(15) {
            let card = makeOutputCard(product)
            stack.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func makeOutputCard(_ product: WorkProduct) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = NSColor.white.cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        // Type icon
        let iconName = product.kind == .commit ? "arrow.triangle.branch" : "arrow.triangle.pull"
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: iconName, accessibilityDescription: product.kind == .commit ? "Commit" : "Pull Request")
        icon.contentTintColor = product.kind == .commit ? NSColor(white: 0.4, alpha: 1) : theme.accentColor
        icon.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(icon)

        // Title
        let maxLen = 60
        let displayTitle = product.title.count > maxLen ? String(product.title.prefix(maxLen)) + "..." : product.title
        let titleLabel = NSTextField(labelWithString: displayTitle)
        titleLabel.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        titleLabel.textColor = NSColor(white: 0.2, alpha: 1)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 26),
            icon.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 6),
            icon.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 12),
            icon.heightAnchor.constraint(equalToConstant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 5),
            titleLabel.centerYAnchor.constraint(equalTo: card.centerYAnchor),
        ])

        // Status badge for PRs
        if let status = product.status, product.kind == .pr {
            let badgeColor: NSColor
            switch status {
            case "merged": badgeColor = NSColor(red: 0.65, green: 0.45, blue: 0.85, alpha: 1)
            case "closed": badgeColor = NSColor(red: 0.85, green: 0.25, blue: 0.25, alpha: 1)
            default:       badgeColor = NSColor(red: 0.4, green: 0.8, blue: 0.45, alpha: 1)
            }

            let badge = NSTextField(labelWithString: status.uppercased())
            badge.font = NSFont.systemFont(ofSize: 7, weight: .bold)
            badge.textColor = badgeColor
            badge.wantsLayer = true
            badge.layer?.cornerRadius = 3
            badge.layer?.backgroundColor = badgeColor.withAlphaComponent(0.12).cgColor
            badge.alignment = .center
            badge.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(badge)

            NSLayoutConstraint.activate([
                badge.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -6),
                badge.centerYAnchor.constraint(equalTo: card.centerYAnchor),
                badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 36),
                badge.heightAnchor.constraint(equalToConstant: 14),
                titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -4),
            ])
        } else {
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -6).isActive = true
        }

        // If PR, clicking copies URL to clipboard
        if let url = product.url, product.kind == .pr {
            card.toolTip = "Click to copy URL: \(url)"
            card.setAccessibilityIdentifier("pr-url:\(url)")
            let click = NSClickGestureRecognizer(target: self, action: #selector(outputCardClicked(_:)))
            card.addGestureRecognizer(click)
        }

        return card
    }

    @objc private func outputCardClicked(_ gesture: NSClickGestureRecognizer) {
        guard let card = gesture.view else { return }
        let identifier = card.accessibilityIdentifier()
        guard identifier.hasPrefix("pr-url:") else { return }
        let url = String(identifier.dropFirst("pr-url:".count))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
    }

    // MARK: - Agent Colors

    private func agentColor(_ name: String) -> NSColor {
        switch name.lowercased() {
        case "clawrence": return NSColor(red: 0.2, green: 0.25, blue: 0.45, alpha: 1.0)
        case "minuel":    return NSColor(red: 0.85, green: 0.35, blue: 0.15, alpha: 1.0)
        case "clawrice":  return NSColor(red: 0.15, green: 0.55, blue: 0.35, alpha: 1.0)
        case "macgyver":  return NSColor(red: 0.55, green: 0.25, blue: 0.65, alpha: 1.0)
        case "clawdia":   return NSColor(red: 0.75, green: 0.2, blue: 0.45, alpha: 1.0)
        case "jensen":    return NSColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1.0)
        default:          return NSColor(white: 0.5, alpha: 1.0)
        }
    }
}

// MARK: - Hover Card View

// Custom pasteboard type for Kanban drag-and-drop
private let kanbanTicketPasteboardType = NSPasteboard.PasteboardType("com.lilagents.kanban-ticket")

private class KanbanHoverCardView: NSView {
    private var dragStartPoint: NSPoint?
    private var isDragging = false

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp], owner: self))
    }
    override func mouseEntered(with event: NSEvent) {
        guard !isDragging else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            layer?.backgroundColor = NSColor(white: 0.975, alpha: 1.0).cgColor
        }
        layer?.shadowRadius = 5
        layer?.shadowOpacity = 1
    }
    override func mouseExited(with event: NSEvent) {
        guard !isDragging else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            layer?.backgroundColor = NSColor.white.cgColor
        }
        layer?.shadowRadius = 3
        layer?.shadowOpacity = 1
    }

    override func mouseDown(with event: NSEvent) {
        dragStartPoint = convert(event.locationInWindow, from: nil)
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startPoint = dragStartPoint else { return }
        let currentPoint = convert(event.locationInWindow, from: nil)
        let dx = abs(currentPoint.x - startPoint.x)
        let dy = abs(currentPoint.y - startPoint.y)

        // Only start drag after 5px threshold
        if dx > 5 || dy > 5 {
            isDragging = true
            let ticketKey = accessibilityIdentifier()
            guard !ticketKey.isEmpty else { return }

            let pasteboardItem = NSPasteboardItem()
            pasteboardItem.setString(ticketKey, forType: kanbanTicketPasteboardType)

            let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
            draggingItem.setDraggingFrame(bounds, contents: snapshot())
            beginDraggingSession(with: [draggingItem], event: event, source: self)
            dragStartPoint = nil
        }
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
        dragStartPoint = nil
        super.mouseUp(with: event)
    }

    /// Captures a snapshot of this view for the drag image
    private func snapshot() -> NSImage {
        let image = NSImage(size: bounds.size)
        image.lockFocus()
        if let ctx = NSGraphicsContext.current?.cgContext {
            layer?.render(in: ctx)
        }
        image.unlockFocus()
        return image
    }
}

extension KanbanHoverCardView: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        return context == .withinApplication ? .move : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        isDragging = false
    }
}

// MARK: - Drop Target Column

private class KanbanDropColumn: NSView {
    let statusName: String
    var onTicketDropped: ((String, String) -> Void)? // (ticketKey, targetStatus)
    private var isHighlighted = false

    init(statusName: String) {
        self.statusName = statusName
        super.init(frame: .zero)
        registerForDraggedTypes([kanbanTicketPasteboardType])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        isHighlighted = true
        layer?.borderWidth = 2
        layer?.borderColor = statusTintColor(for: statusName).withAlphaComponent(0.6).cgColor
        return .move
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        isHighlighted = false
        layer?.borderWidth = 0
        layer?.borderColor = nil
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        return .move
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        return true
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isHighlighted = false
        layer?.borderWidth = 0
        layer?.borderColor = nil

        guard let ticketKey = sender.draggingPasteboard.string(forType: kanbanTicketPasteboardType) else { return false }
        onTicketDropped?(ticketKey, statusName)
        return true
    }
}

// MARK: - Flipped Clip View

private class JiraKanbanFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
