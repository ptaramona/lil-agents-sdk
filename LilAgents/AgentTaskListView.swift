import AppKit

/// Embedded task list view that shows Jira tickets for a specific agent.
/// Designed to fit inside the popover, replacing the terminal view when toggled.
class AgentTaskListView: NSView {
    private let agentName: String
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let headerLabel = NSTextField(labelWithString: "")
    private let refreshButton = NSButton()
    private let loadingLabel = NSTextField(labelWithString: "Loading tasks...")
    private var kanbanView: NSView?
    private var tickets: [JiraTicket] = []
    private var isLoading = false

    /// Called when user clicks a ticket to assign work. Passes the ticket key and summary.
    var onAssignWork: ((String, String) -> Void)?

    struct JiraTicket {
        let key: String
        let summary: String
        let status: String
        let priority: String

        var isDone: Bool {
            let s = status.lowercased()
            return s.contains("done") || s.contains("closed") || s.contains("resolved")
        }

        var sortOrder: Int {
            if isDone { return 99 }
            let s = status.lowercased()
            if s.contains("progress") { return 0 }
            if s.contains("review") { return 1 }
            if s.contains("qa") { return 2 }
            return 3
        }
    }

    init(frame: NSRect, agentName: String, theme: PopoverTheme) {
        self.agentName = agentName
        self.theme = theme
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func setupViews() {
        wantsLayer = true

        // Header bar
        let headerBar = NSView()
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = theme.inputBg.cgColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)

        headerLabel.stringValue = "\(agentName.uppercased()) TASKS"
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        refreshButton.bezelStyle = .inline
        refreshButton.isBordered = false
        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")
        refreshButton.contentTintColor = theme.textDim
        refreshButton.target = self
        refreshButton.action = #selector(reload)
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(refreshButton)

        // Loading indicator
        loadingLabel.font = .systemFont(ofSize: 11, weight: .regular)
        loadingLabel.textColor = theme.textDim
        loadingLabel.alignment = .center
        loadingLabel.isHidden = true
        loadingLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(loadingLabel)

        // Scroll area
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        addSubview(scrollView)

        stackView.orientation = .vertical
        stackView.spacing = 4
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let clipView = NSClipView()
        clipView.drawsBackground = false
        clipView.documentView = stackView
        scrollView.contentView = clipView

        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 28),

            headerLabel.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 12),
            headerLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            refreshButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -10),
            refreshButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 20),
            refreshButton.heightAnchor.constraint(equalToConstant: 20),

            loadingLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            loadingLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            scrollView.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            stackView.topAnchor.constraint(equalTo: clipView.topAnchor),
            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    @objc func reload() {
        guard !isLoading else { return }
        isLoading = true
        loadingLabel.isHidden = false
        scrollView.isHidden = true

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let tickets = self.fetchJiraTickets()
            DispatchQueue.main.async {
                self.tickets = tickets
                self.isLoading = false
                self.loadingLabel.isHidden = true
                self.scrollView.isHidden = false
                self.renderTickets()
            }
        }
    }

    private func fetchJiraTickets() -> [JiraTicket] {
        let scriptPath = NSHomeDirectory() + "/.claude/scripts/jira.sh"
        guard FileManager.default.fileExists(atPath: scriptPath) else {
            return []
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [scriptPath, "my-tickets", agentName]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let output = String(data: data, encoding: .utf8) else { return [] }
            return parseJiraOutput(output)
        } catch {
            return []
        }
    }

    private func parseJiraOutput(_ output: String) -> [JiraTicket] {
        var tickets: [JiraTicket] = []

        let pattern = #"^\s+([A-Z]+-\d+)\s+\[([^\]]+)\]\s+\(([^)]+)\)\s+—\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .anchorsMatchLines) else {
            return []
        }

        let range = NSRange(output.startIndex..., in: output)
        let matches = regex.matches(in: output, range: range)

        for match in matches {
            guard match.numberOfRanges >= 5,
                  let keyRange = Range(match.range(at: 1), in: output),
                  let statusRange = Range(match.range(at: 2), in: output),
                  let priorityRange = Range(match.range(at: 3), in: output),
                  let summaryRange = Range(match.range(at: 4), in: output) else { continue }

            tickets.append(JiraTicket(
                key: String(output[keyRange]),
                summary: String(output[summaryRange]),
                status: String(output[statusRange]),
                priority: String(output[priorityRange])
            ))
        }

        // Sort: active tickets first (in progress, review, qa), then todo, then done last
        tickets.sort { $0.sortOrder < $1.sortOrder }

        return tickets
    }

    private func renderTickets() {
        // Remove previous kanban view if any
        kanbanView?.removeFromSuperview()
        kanbanView = nil

        if tickets.isEmpty {
            scrollView.isHidden = false
            stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
            let empty = NSTextField(labelWithString: "No Jira tasks assigned.")
            empty.font = .systemFont(ofSize: 11, weight: .regular)
            empty.textColor = theme.textDim
            stackView.addArrangedSubview(empty)
            return
        }

        // Group tickets by their actual Jira status, preserving order of first appearance
        var statusOrder: [String] = []
        var grouped: [String: [JiraTicket]] = [:]
        for ticket in tickets {
            let status = ticket.status
            if grouped[status] == nil {
                statusOrder.append(status)
                grouped[status] = []
            }
            grouped[status]!.append(ticket)
        }

        // Use a flipped scroll view so content starts at the top
        scrollView.isHidden = true
        let kanbanScroll = NSScrollView()
        kanbanScroll.translatesAutoresizingMaskIntoConstraints = false
        kanbanScroll.hasVerticalScroller = true
        kanbanScroll.scrollerStyle = .overlay
        kanbanScroll.hasHorizontalScroller = false
        kanbanScroll.drawsBackground = false
        addSubview(kanbanScroll)
        kanbanView = kanbanScroll

        NSLayoutConstraint.activate([
            kanbanScroll.topAnchor.constraint(equalTo: scrollView.topAnchor),
            kanbanScroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            kanbanScroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            kanbanScroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])

        // Flipped container so content anchors to top
        let flippedDoc = FlippedView()
        flippedDoc.translatesAutoresizingMaskIntoConstraints = false

        let flippedClip = FlippedClipView()
        flippedClip.drawsBackground = false
        flippedClip.documentView = flippedDoc
        kanbanScroll.contentView = flippedClip

        // Horizontal column layout
        let columns = NSStackView()
        columns.orientation = .horizontal
        columns.spacing = 4
        columns.alignment = .top
        columns.distribution = .fillEqually
        columns.translatesAutoresizingMaskIntoConstraints = false
        flippedDoc.addSubview(columns)

        NSLayoutConstraint.activate([
            flippedDoc.leadingAnchor.constraint(equalTo: flippedClip.leadingAnchor),
            flippedDoc.trailingAnchor.constraint(equalTo: flippedClip.trailingAnchor),

            columns.topAnchor.constraint(equalTo: flippedDoc.topAnchor),
            columns.leadingAnchor.constraint(equalTo: flippedDoc.leadingAnchor),
            columns.trailingAnchor.constraint(equalTo: flippedDoc.trailingAnchor),
            columns.bottomAnchor.constraint(equalTo: flippedDoc.bottomAnchor),
        ])

        for status in statusOrder {
            guard let colTickets = grouped[status], !colTickets.isEmpty else { continue }
            let color = statusColor(status)
            let title = "\(status.uppercased()) (\(colTickets.count))"
            let col = makeKanbanColumn(title: title, tickets: colTickets, color: color)
            columns.addArrangedSubview(col)
        }
    }

    private func makeKanbanColumn(title: String, tickets: [JiraTicket], color: NSColor) -> NSView {
        let col = NSView()
        col.translatesAutoresizingMaskIntoConstraints = false

        // Column header
        let header = NSTextField(labelWithString: title)
        header.font = NSFont.systemFont(ofSize: 8.5, weight: .bold)
        header.textColor = color
        header.translatesAutoresizingMaskIntoConstraints = false
        col.addSubview(header)

        // Vertical strip for color accent
        let strip = NSView()
        strip.wantsLayer = true
        strip.layer?.backgroundColor = color.withAlphaComponent(0.3).cgColor
        strip.layer?.cornerRadius = 1
        strip.translatesAutoresizingMaskIntoConstraints = false
        col.addSubview(strip)

        // Card stack
        let cardStack = NSStackView()
        cardStack.orientation = .vertical
        cardStack.spacing = 3
        cardStack.alignment = .leading
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        col.addSubview(cardStack)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: col.topAnchor, constant: 2),
            header.leadingAnchor.constraint(equalTo: col.leadingAnchor, constant: 4),
            header.trailingAnchor.constraint(equalTo: col.trailingAnchor, constant: -2),

            strip.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 3),
            strip.leadingAnchor.constraint(equalTo: col.leadingAnchor),
            strip.widthAnchor.constraint(equalToConstant: 2),
            strip.bottomAnchor.constraint(lessThanOrEqualTo: col.bottomAnchor),

            cardStack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            cardStack.leadingAnchor.constraint(equalTo: strip.trailingAnchor, constant: 3),
            cardStack.trailingAnchor.constraint(equalTo: col.trailingAnchor, constant: -2),
            cardStack.bottomAnchor.constraint(lessThanOrEqualTo: col.bottomAnchor),
        ])

        if tickets.isEmpty {
            let empty = NSTextField(labelWithString: "—")
            empty.font = .systemFont(ofSize: 9, weight: .regular)
            empty.textColor = theme.textDim.withAlphaComponent(0.4)
            cardStack.addArrangedSubview(empty)
        } else {
            for (i, ticket) in tickets.enumerated() {
                let card = createKanbanCard(ticket, index: self.tickets.firstIndex(where: { $0.key == ticket.key }) ?? i)
                cardStack.addArrangedSubview(card)
                card.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true
            }
        }

        return col
    }

    private func createKanbanCard(_ ticket: JiraTicket, index: Int) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 5
        card.layer?.backgroundColor = theme.inputBg.cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = theme.accentColor.withAlphaComponent(0.15).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        // Ticket key
        let keyLabel = NSTextField(labelWithString: ticket.key)
        keyLabel.font = NSFont.systemFont(ofSize: 8, weight: .bold)
        keyLabel.textColor = theme.accentColor
        keyLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(keyLabel)

        // Status badge
        let statusLabel = NSTextField(labelWithString: ticket.status.uppercased())
        statusLabel.font = NSFont.systemFont(ofSize: 6.5, weight: .semibold)
        statusLabel.textColor = statusColor(ticket.status)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(statusLabel)

        // Summary (compact)
        let summaryLabel = NSTextField(wrappingLabelWithString: ticket.summary)
        summaryLabel.font = .systemFont(ofSize: 9, weight: .regular)
        summaryLabel.textColor = ticket.isDone ? theme.textDim : theme.textPrimary
        summaryLabel.maximumNumberOfLines = 2
        summaryLabel.lineBreakMode = .byTruncatingTail
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(summaryLabel)

        // Play button for non-done tickets
        var workBtn: NSButton?
        if !ticket.isDone {
            let btn = NSButton(frame: .zero)
            btn.bezelStyle = .inline
            btn.isBordered = false
            btn.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Work on this")
            btn.contentTintColor = theme.accentColor
            btn.tag = index
            btn.target = self
            btn.action = #selector(workOnTicket(_:))
            btn.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(btn)
            workBtn = btn
        }

        var constraints = [
            keyLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 4),
            keyLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 5),

            statusLabel.centerYAnchor.constraint(equalTo: keyLabel.centerYAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: keyLabel.trailingAnchor, constant: 3),

            summaryLabel.topAnchor.constraint(equalTo: keyLabel.bottomAnchor, constant: 2),
            summaryLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 5),
            summaryLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -5),
            summaryLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -4),
        ]

        if let btn = workBtn {
            constraints += [
                btn.widthAnchor.constraint(equalToConstant: 14),
                btn.heightAnchor.constraint(equalToConstant: 14),
                btn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -4),
                btn.centerYAnchor.constraint(equalTo: keyLabel.centerYAnchor),
            ]
        }

        NSLayoutConstraint.activate(constraints)
        return card
    }

    private func createTicketCard(_ ticket: JiraTicket, index: Int) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = theme.inputBg.cgColor
        card.layer?.borderWidth = 0.5

        card.layer?.borderColor = ticket.isDone
            ? NSColor(white: 0.90, alpha: 0.4).cgColor
            : theme.accentColor.withAlphaComponent(0.2).cgColor
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1

        card.translatesAutoresizingMaskIntoConstraints = false

        // Status dot
        let statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 3.5
        statusDot.layer?.backgroundColor = statusColor(ticket.status).cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(statusDot)

        // Ticket key
        let keyLabel = NSTextField(labelWithString: ticket.key)
        keyLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        keyLabel.textColor = theme.accentColor
        keyLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(keyLabel)

        // Status text
        let statusText = NSTextField(labelWithString: ticket.status.uppercased())
        statusText.font = NSFont.systemFont(ofSize: 8, weight: .medium)
        statusText.textColor = statusColor(ticket.status)
        statusText.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(statusText)

        // "Work on this" button (only for non-done tickets)
        var workBtn: NSButton?
        if !ticket.isDone {
            let btn = NSButton(frame: .zero)
            btn.bezelStyle = .inline
            btn.isBordered = false
            btn.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Work on this")
            btn.contentTintColor = theme.accentColor
            btn.toolTip = "Assign \(agentName) to work on \(ticket.key)"
            btn.tag = index
            btn.target = self
            btn.action = #selector(workOnTicket(_:))
            btn.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(btn)
            workBtn = btn
        }

        // Summary
        let summaryLabel = NSTextField(wrappingLabelWithString: ticket.summary)
        summaryLabel.font = .systemFont(ofSize: 10.5, weight: .regular)
        summaryLabel.textColor = ticket.isDone ? theme.textDim : theme.textPrimary
        summaryLabel.maximumNumberOfLines = 2
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(summaryLabel)

        var constraints = [
            statusDot.widthAnchor.constraint(equalToConstant: 7),
            statusDot.heightAnchor.constraint(equalToConstant: 7),
            statusDot.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            statusDot.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),

            keyLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 6),
            keyLabel.centerYAnchor.constraint(equalTo: statusDot.centerYAnchor),

            statusText.leadingAnchor.constraint(equalTo: keyLabel.trailingAnchor, constant: 8),
            statusText.centerYAnchor.constraint(equalTo: statusDot.centerYAnchor),

            summaryLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            summaryLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            summaryLabel.topAnchor.constraint(equalTo: statusDot.bottomAnchor, constant: 4),
            summaryLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
        ]

        if let btn = workBtn {
            constraints += [
                btn.widthAnchor.constraint(equalToConstant: 20),
                btn.heightAnchor.constraint(equalToConstant: 20),
                btn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
                btn.centerYAnchor.constraint(equalTo: statusDot.centerYAnchor),
            ]
        }

        NSLayoutConstraint.activate(constraints)

        return card
    }

    @objc private func workOnTicket(_ sender: NSButton) {
        let idx = sender.tag
        guard idx < tickets.count else { return }
        let ticket = tickets[idx]
        onAssignWork?(ticket.key, ticket.summary)
    }

    // MARK: - Helpers

    private func statusColor(_ status: String) -> NSColor {
        let s = status.lowercased()
        if s.contains("done") || s.contains("closed") || s.contains("resolved") {
            return NSColor(red: 0.2, green: 0.7, blue: 0.3, alpha: 1.0)
        }
        if s.contains("progress") {
            return NSColor(red: 0.95, green: 0.6, blue: 0.1, alpha: 1.0)
        }
        if s.contains("review") {
            return NSColor(red: 0.3, green: 0.55, blue: 0.95, alpha: 1.0)
        }
        if s.contains("qa") {
            return NSColor(red: 0.65, green: 0.4, blue: 0.9, alpha: 1.0)
        }
        return NSColor(white: 0.55, alpha: 1.0)
    }

    private func priorityShort(_ priority: String) -> String {
        let p = priority.lowercased()
        if p.contains("critical") || p.contains("highest") { return "CRIT" }
        if p.contains("high") { return "HIGH" }
        if p.contains("low") || p.contains("lowest") { return "LOW" }
        return "MED"
    }

    private func priorityColor(_ priority: String) -> NSColor {
        let p = priority.lowercased()
        if p.contains("critical") || p.contains("highest") { return NSColor(red: 0.9, green: 0.2, blue: 0.15, alpha: 1.0) }
        if p.contains("high") { return NSColor(red: 0.95, green: 0.5, blue: 0.15, alpha: 1.0) }
        if p.contains("low") || p.contains("lowest") { return NSColor(white: 0.5, alpha: 1.0) }
        return NSColor(red: 0.3, green: 0.6, blue: 0.95, alpha: 1.0)
    }
}

// MARK: - Flipped views for top-anchored scroll content

private class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}
