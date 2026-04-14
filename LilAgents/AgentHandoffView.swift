import AppKit

/// Shows a list of other agents the current agent can hand off work to.
class AgentHandoffView: NSView {
    private let agentName: String
    private let agentDisplayName: String
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let contextField = NSTextField()

    /// Fires (targetAgentName, targetDisplayName, context) when the user clicks Send.
    var onHandoff: ((String, String, String) -> Void)?

    private struct AgentInfo {
        let id: String
        let name: String
        let role: String
        let color: NSColor
    }

    private static let allAgents: [AgentInfo] = [
        AgentInfo(id: "clawrence", name: "Clawrence", role: "Chief Strategy Officer",
                  color: NSColor(calibratedRed: 0.35, green: 0.38, blue: 0.48, alpha: 1)),
        AgentInfo(id: "minuel", name: "Minuel", role: "Chief Support Officer",
                  color: NSColor(calibratedRed: 0.2, green: 0.5, blue: 0.9, alpha: 1)),
        AgentInfo(id: "clawrice", name: "Clawrice", role: "Chief Intelligence Officer",
                  color: NSColor(calibratedRed: 0.55, green: 0.35, blue: 0.75, alpha: 1)),
        AgentInfo(id: "macgyver", name: "MacGyver", role: "Chief Technology Officer",
                  color: NSColor(calibratedRed: 0.2, green: 0.6, blue: 0.35, alpha: 1)),
        AgentInfo(id: "clawdia", name: "Clawdia", role: "Chief Marketing Officer",
                  color: NSColor(calibratedRed: 0.85, green: 0.3, blue: 0.5, alpha: 1)),
        AgentInfo(id: "jensen", name: "Jensen", role: "Chief Security Officer",
                  color: NSColor(calibratedRed: 0.75, green: 0.2, blue: 0.2, alpha: 1)),
    ]

    init(frame: NSRect, agentName: String, displayName: String, theme: PopoverTheme) {
        self.agentName = agentName
        self.agentDisplayName = displayName
        self.theme = theme
        super.init(frame: frame)
        setupViews()
        loadAgents()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func setupViews() {
        wantsLayer = true

        // Header
        let headerBar = NSView()
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = theme.inputBg.cgColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)

        let headerLabel = NSTextField(labelWithString: "\(agentDisplayName.uppercased()) HANDOFF")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        // Context input area
        let contextLabel = NSTextField(labelWithString: "What to hand off:")
        contextLabel.font = NSFont.systemFont(ofSize: 9.5, weight: .medium)
        contextLabel.textColor = theme.textDim
        contextLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contextLabel)

        contextField.translatesAutoresizingMaskIntoConstraints = false
        contextField.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        contextField.textColor = theme.textPrimary
        contextField.backgroundColor = theme.inputBg
        contextField.isBezeled = true
        contextField.bezelStyle = .roundedBezel
        contextField.placeholderString = "Describe the task or context..."
        contextField.focusRingType = .none
        addSubview(contextField)

        // Scroll area
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        addSubview(scrollView)

        stackView.orientation = .vertical
        stackView.spacing = 4
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let clipView = HandoffFlippedClip()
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

            contextLabel.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 8),
            contextLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),

            contextField.topAnchor.constraint(equalTo: contextLabel.bottomAnchor, constant: 4),
            contextField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            contextField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            contextField.heightAnchor.constraint(equalToConstant: 24),

            scrollView.topAnchor.constraint(equalTo: contextField.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    private func loadAgents() {
        let others = Self.allAgents.filter { $0.id != agentName }
        if others.isEmpty {
            addEmptyLabel("No agents available for handoff.")
            return
        }
        for agent in others {
            addAgentCard(agent)
        }
    }

    private func addAgentCard(_ agent: AgentInfo) {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = theme.inputBg.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        // Left color dot
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = agent.color.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(dot)

        // Agent name
        let nameLabel = NSTextField(labelWithString: agent.name)
        nameLabel.font = NSFont.systemFont(ofSize: 11, weight: .bold)
        nameLabel.textColor = theme.textPrimary
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)

        // Role
        let roleLabel = NSTextField(labelWithString: agent.role)
        roleLabel.font = NSFont.systemFont(ofSize: 9.5, weight: .regular)
        roleLabel.textColor = theme.textDim
        roleLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(roleLabel)

        // Send button
        let sendButton = NSButton()
        sendButton.bezelStyle = .inline
        sendButton.isBordered = false
        sendButton.image = NSImage(systemSymbolName: "arrow.right.circle", accessibilityDescription: "Send")
        sendButton.contentTintColor = theme.accentColor
        sendButton.imageScaling = .scaleProportionallyUpOrDown
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        sendButton.target = self
        sendButton.action = #selector(sendTapped(_:))
        sendButton.tag = Self.allAgents.firstIndex(where: { $0.id == agent.id }) ?? 0
        card.addSubview(sendButton)

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 40),

            dot.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            dot.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),

            nameLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            nameLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),

            roleLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            roleLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),

            sendButton.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            sendButton.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 20),
            sendButton.heightAnchor.constraint(equalToConstant: 20),
        ])

        stackView.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    @objc private func sendTapped(_ sender: NSButton) {
        let index = sender.tag
        guard index >= 0, index < Self.allAgents.count else { return }
        let target = Self.allAgents[index]
        let context = contextField.stringValue
        onHandoff?(target.id, target.name, context)
    }

    private func addEmptyLabel(_ text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        label.textColor = theme.textDim
        stackView.addArrangedSubview(label)
    }
}

private class HandoffFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
