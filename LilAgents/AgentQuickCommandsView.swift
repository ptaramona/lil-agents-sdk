import AppKit

/// Shows preset quick command buttons for an agent inside a popover panel.
class AgentQuickCommandsView: NSView {
    private let agentName: String
    private let agentDisplayName: String
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()

    var onRunCommand: ((String) -> Void)?
    var onCreateJiraTicket: (() -> Void)?

    struct QuickCommand {
        let name: String
        let icon: String
        let description: String
        let command: String
    }

    init(frame: NSRect, agentName: String, displayName: String, theme: PopoverTheme) {
        self.agentName = agentName
        self.agentDisplayName = displayName
        self.theme = theme
        super.init(frame: frame)
        setupViews()
        loadCommands()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private static let customCommandsDir: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/.claude/agent-commands"
    }()

    private func customCommandsPath() -> String {
        return "\(Self.customCommandsDir)/\(agentName).json"
    }

    private func loadCustomCommands() -> [QuickCommand] {
        let path = customCommandsPath()
        guard let data = FileManager.default.contents(atPath: path),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: String]] else { return [] }
        return arr.compactMap { dict in
            guard let name = dict["name"], let command = dict["command"] else { return nil }
            return QuickCommand(
                name: name,
                icon: dict["icon"] ?? "star",
                description: dict["description"] ?? command,
                command: command
            )
        }
    }

    private func saveCustomCommands(_ commands: [QuickCommand]) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: Self.customCommandsDir) {
            try? fm.createDirectory(atPath: Self.customCommandsDir, withIntermediateDirectories: true)
        }
        let arr: [[String: String]] = commands.map { cmd in
            ["name": cmd.name, "icon": cmd.icon, "description": cmd.description, "command": cmd.command]
        }
        if let data = try? JSONSerialization.data(withJSONObject: arr, options: .prettyPrinted) {
            fm.createFile(atPath: customCommandsPath(), contents: data)
        }
    }

    private func setupViews() {
        wantsLayer = true

        // Header
        let headerBar = NSView()
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = theme.inputBg.cgColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)

        let headerLabel = NSTextField(labelWithString: "\(agentDisplayName.uppercased()) COMMANDS")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        // Add custom command button
        let addBtn = NSButton()
        addBtn.bezelStyle = .inline
        addBtn.isBordered = false
        addBtn.image = NSImage(systemSymbolName: "plus.circle", accessibilityDescription: "Add command")
        addBtn.contentTintColor = theme.accentColor
        addBtn.target = self
        addBtn.action = #selector(addCustomCommand)
        addBtn.toolTip = "Add custom command"
        addBtn.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(addBtn)

        NSLayoutConstraint.activate([
            addBtn.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -10),
            addBtn.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            addBtn.widthAnchor.constraint(equalToConstant: 20),
            addBtn.heightAnchor.constraint(equalToConstant: 20),
        ])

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

        let clipView = QuickCommandsFlippedClip()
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

            scrollView.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    private func loadCommands() {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let builtIn = buildCommandList()
        let custom = loadCustomCommands()
        let commands = builtIn + custom

        if commands.isEmpty {
            addEmptyLabel("No commands available.")
            return
        }

        if !custom.isEmpty {
            let label = NSTextField(labelWithString: "BUILT-IN")
            label.font = NSFont.systemFont(ofSize: 9, weight: .bold)
            label.textColor = theme.textDim
            stackView.addArrangedSubview(label)
        }

        for cmd in builtIn {
            addCommandCard(cmd)
        }

        if !custom.isEmpty {
            let label = NSTextField(labelWithString: "CUSTOM")
            label.font = NSFont.systemFont(ofSize: 9, weight: .bold)
            label.textColor = theme.textDim
            stackView.addArrangedSubview(label)
            for cmd in custom {
                addCommandCard(cmd)
            }
        }
    }

    @objc private func addCustomCommand() {
        let alert = NSAlert()
        alert.messageText = "New Custom Command"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 70))

        let nameField = NSTextField(frame: NSRect(x: 0, y: 42, width: 320, height: 22))
        nameField.placeholderString = "Command name..."
        nameField.font = .systemFont(ofSize: 11, weight: .medium)
        container.addSubview(nameField)

        let cmdField = NSTextField(frame: NSRect(x: 0, y: 8, width: 320, height: 22))
        cmdField.placeholderString = "Prompt text to send..."
        cmdField.font = .systemFont(ofSize: 11, weight: .regular)
        container.addSubview(cmdField)

        alert.accessoryView = container
        alert.window.initialFirstResponder = nameField

        let response = alert.runModal()
        if response == .alertFirstButtonReturn,
           !nameField.stringValue.isEmpty, !cmdField.stringValue.isEmpty {
            var custom = loadCustomCommands()
            custom.append(QuickCommand(
                name: nameField.stringValue,
                icon: "star.fill",
                description: cmdField.stringValue,
                command: cmdField.stringValue
            ))
            saveCustomCommands(custom)
            loadCommands()
        }
    }

    private func buildCommandList() -> [QuickCommand] {
        // Default commands for all agents
        var commands: [QuickCommand] = [
            QuickCommand(
                name: "Status Update",
                icon: "info.circle",
                description: "Give me a brief status update on what you're working on and any blockers.",
                command: "Give me a brief status update on what you're working on and any blockers."
            ),
            QuickCommand(
                name: "Run Tests",
                icon: "checkmark.circle",
                description: "Run the test suite and report any failures.",
                command: "Run the test suite and report any failures."
            ),
            QuickCommand(
                name: "Review Code",
                icon: "eye",
                description: "Review your recent changes for bugs, security issues, and code quality.",
                command: "Review your recent changes for bugs, security issues, and code quality."
            ),
            QuickCommand(
                name: "Summarize Progress",
                icon: "doc.text",
                description: "Summarize what you've accomplished today with links to commits and PRs.",
                command: "Summarize what you've accomplished today with links to commits and PRs."
            ),
            QuickCommand(
                name: "Create Jira Ticket",
                icon: "plus.rectangle.on.rectangle",
                description: "Create a new Jira ticket with a summary, description, and assignee.",
                command: "__jira_create__"
            ),
        ]

        // Agent-specific commands
        let lowerName = agentName.lowercased()
        switch lowerName {
        case "clawrence":
            commands.append(QuickCommand(
                name: "Team Standup",
                icon: "person.3",
                description: "Run a standup: check each agent's status, Jira tickets, and blockers. Give me the full picture.",
                command: "Run a standup: check each agent's status, Jira tickets, and blockers. Give me the full picture."
            ))
        case "macgyver":
            commands.append(QuickCommand(
                name: "Deploy Staging",
                icon: "arrow.up.circle",
                description: "Prepare and deploy the current branch to staging environment.",
                command: "Prepare and deploy the current branch to staging environment."
            ))
            commands.append(QuickCommand(
                name: "Fix Build",
                icon: "wrench",
                description: "Check the CI pipeline, identify any build failures, and fix them.",
                command: "Check the CI pipeline, identify any build failures, and fix them."
            ))
        case "jensen":
            commands.append(QuickCommand(
                name: "Security Scan",
                icon: "shield",
                description: "Run a security audit on recent changes. Check for vulnerabilities, exposed secrets, and OWASP issues.",
                command: "Run a security audit on recent changes. Check for vulnerabilities, exposed secrets, and OWASP issues."
            ))
            commands.append(QuickCommand(
                name: "Audit Logs",
                icon: "lock.doc",
                description: "Review recent git activity across all repos for suspicious or unauthorized changes.",
                command: "Review recent git activity across all repos for suspicious or unauthorized changes."
            ))
        case "clawrice":
            commands.append(QuickCommand(
                name: "Data Report",
                icon: "chart.bar",
                description: "Generate a data summary report from our latest analytics.",
                command: "Generate a data summary report from our latest analytics."
            ))
        case "clawdia":
            commands.append(QuickCommand(
                name: "Draft Post",
                icon: "pencil",
                description: "Draft a social media or blog post based on our latest product updates.",
                command: "Draft a social media or blog post based on our latest product updates."
            ))
        case "minuel":
            commands.append(QuickCommand(
                name: "Check Tickets",
                icon: "ticket",
                description: "Review all open support tickets and prioritize by urgency.",
                command: "Review all open support tickets and prioritize by urgency."
            ))
        default:
            break
        }

        return commands
    }

    private func addCommandCard(_ command: QuickCommand) {
        let card = CommandCardView(command: command, theme: theme) { [weak self] cmd in
            if cmd == "__jira_create__" {
                self?.onCreateJiraTicket?()
            } else {
                self?.onRunCommand?(cmd)
            }
        }
        card.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    private func addEmptyLabel(_ text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        label.textColor = theme.textDim
        stackView.addArrangedSubview(label)
    }
}

// MARK: - CommandCardView

private class CommandCardView: NSView {
    private let command: AgentQuickCommandsView.QuickCommand
    private let theme: PopoverTheme
    private let onClick: (String) -> Void
    private var trackingArea: NSTrackingArea?

    init(command: AgentQuickCommandsView.QuickCommand, theme: PopoverTheme, onClick: @escaping (String) -> Void) {
        self.command = command
        self.theme = theme
        self.onClick = onClick
        super.init(frame: .zero)
        setupCard()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func setupCard() {
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = theme.inputBg.cgColor

        // Icon
        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        if let img = NSImage(systemSymbolName: command.icon, accessibilityDescription: command.name) {
            iconView.image = img
        }
        iconView.contentTintColor = theme.accentColor
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        // Name label
        let nameLabel = NSTextField(labelWithString: command.name)
        nameLabel.font = NSFont.systemFont(ofSize: 11, weight: .bold)
        nameLabel.textColor = theme.textPrimary
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(nameLabel)

        // Description label
        let descLabel = NSTextField(labelWithString: command.description)
        descLabel.font = NSFont.systemFont(ofSize: 9.5, weight: .regular)
        descLabel.textColor = theme.textDim
        descLabel.maximumNumberOfLines = 1
        descLabel.lineBreakMode = .byTruncatingTail
        descLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(descLabel)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),

            descLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            descLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
            descLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            descLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInActiveApp],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea!)
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.borderWidth = 0.5
        layer?.borderColor = theme.accentColor.withAlphaComponent(0.5).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.borderWidth = 0
        layer?.borderColor = nil
    }

    override func mouseDown(with event: NSEvent) {
        layer?.backgroundColor = theme.accentColor.withAlphaComponent(0.15).cgColor
    }

    override func mouseUp(with event: NSEvent) {
        layer?.backgroundColor = theme.inputBg.cgColor
        let location = convert(event.locationInWindow, from: nil)
        if bounds.contains(location) {
            onClick(command.command)
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

private class QuickCommandsFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
