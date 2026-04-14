import AppKit

/// Lets Clawrence dispatch a task to multiple agents in parallel.
/// Unlike AgentHandoffView (1-to-1), this supports multi-select via checkboxes.
class MultiDispatchView: NSView {
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let taskField = NSTextField()
    private var checkboxes: [NSButton] = []

    /// Fires (selectedAgentIDs, taskDescription) when the user clicks Dispatch.
    var onDispatch: (([String], String) -> Void)?

    private struct AgentInfo {
        let id: String
        let name: String
        let role: String
        let color: NSColor
    }

    private static let dispatchableAgents: [AgentInfo] = [
        AgentInfo(id: "minuel", name: "Minuel", role: "CSptO - Support, Operations",
                  color: NSColor(calibratedRed: 0.2, green: 0.5, blue: 0.9, alpha: 1)),
        AgentInfo(id: "clawrice", name: "Clawrice", role: "CIO - Research, Analytics",
                  color: NSColor(calibratedRed: 0.55, green: 0.35, blue: 0.75, alpha: 1)),
        AgentInfo(id: "macgyver", name: "MacGyver", role: "CTO - Engineering, DevOps",
                  color: NSColor(calibratedRed: 0.2, green: 0.6, blue: 0.35, alpha: 1)),
        AgentInfo(id: "clawdia", name: "Clawdia", role: "CMO - Marketing, Sales",
                  color: NSColor(calibratedRed: 0.85, green: 0.3, blue: 0.5, alpha: 1)),
        AgentInfo(id: "jensen", name: "Jensen", role: "CSecO - Security, Audit",
                  color: NSColor(calibratedRed: 0.75, green: 0.2, blue: 0.2, alpha: 1)),
    ]

    init(frame: NSRect, theme: PopoverTheme) {
        self.theme = theme
        super.init(frame: frame)
        setupViews()
        loadAgents()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Layout

    private func setupViews() {
        wantsLayer = true

        // Header bar
        let headerBar = NSView()
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = theme.inputBg.cgColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)

        let headerLabel = NSTextField(labelWithString: "MULTI-DISPATCH")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        // Task input label
        let taskLabel = NSTextField(labelWithString: "Task:")
        taskLabel.font = NSFont.systemFont(ofSize: 9.5, weight: .medium)
        taskLabel.textColor = theme.textDim
        taskLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(taskLabel)

        // Task input field
        taskField.translatesAutoresizingMaskIntoConstraints = false
        taskField.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        taskField.textColor = theme.textPrimary
        taskField.backgroundColor = theme.inputBg
        taskField.isBezeled = true
        taskField.bezelStyle = .roundedBezel
        taskField.placeholderString = "Describe the work to distribute..."
        taskField.focusRingType = .none
        addSubview(taskField)

        // Select All / Clear buttons row
        let buttonRow = NSStackView()
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(buttonRow)

        let selectAllButton = makeTextButton(title: "Select All", action: #selector(selectAllTapped))
        let clearButton = makeTextButton(title: "Clear", action: #selector(clearTapped))
        buttonRow.addArrangedSubview(selectAllButton)
        buttonRow.addArrangedSubview(clearButton)

        // Scroll area for agent list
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

        let clipView = DispatchFlippedClip()
        clipView.drawsBackground = false
        clipView.documentView = stackView
        scrollView.contentView = clipView

        // Dispatch button
        let dispatchButton = NSButton()
        dispatchButton.title = "Dispatch to Selected"
        dispatchButton.bezelStyle = .rounded
        dispatchButton.wantsLayer = true
        dispatchButton.layer?.cornerRadius = 10
        dispatchButton.layer?.backgroundColor = theme.accentColor.cgColor
        dispatchButton.contentTintColor = .white
        dispatchButton.font = NSFont.systemFont(ofSize: 11, weight: .bold)
        dispatchButton.isBordered = false
        dispatchButton.translatesAutoresizingMaskIntoConstraints = false
        dispatchButton.target = self
        dispatchButton.action = #selector(dispatchTapped)
        addSubview(dispatchButton)

        NSLayoutConstraint.activate([
            // Header bar
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 28),

            headerLabel.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 12),
            headerLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            // Task label
            taskLabel.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 8),
            taskLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),

            // Task field
            taskField.topAnchor.constraint(equalTo: taskLabel.bottomAnchor, constant: 4),
            taskField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            taskField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            taskField.heightAnchor.constraint(equalToConstant: 24),

            // Select All / Clear row
            buttonRow.topAnchor.constraint(equalTo: taskField.bottomAnchor, constant: 8),
            buttonRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),

            // Scroll view (agent list)
            scrollView.topAnchor.constraint(equalTo: buttonRow.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: dispatchButton.topAnchor, constant: -8),

            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),

            // Dispatch button
            dispatchButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            dispatchButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            dispatchButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            dispatchButton.heightAnchor.constraint(equalToConstant: 30),
        ])
    }

    private func loadAgents() {
        for agent in Self.dispatchableAgents {
            addAgentCard(agent)
        }
    }

    // MARK: - Agent Cards

    private func addAgentCard(_ agent: AgentInfo) {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = theme.inputBg.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        // Checkbox
        let checkbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(checkboxToggled(_:)))
        checkbox.translatesAutoresizingMaskIntoConstraints = false
        checkbox.state = .off
        card.addSubview(checkbox)
        checkboxes.append(checkbox)

        // Color dot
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

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 40),

            checkbox.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            checkbox.centerYAnchor.constraint(equalTo: card.centerYAnchor),

            dot.leadingAnchor.constraint(equalTo: checkbox.trailingAnchor, constant: 6),
            dot.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),

            nameLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            nameLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),

            roleLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            roleLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
        ])

        stackView.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    // MARK: - Helpers

    private func makeTextButton(title: String, action: Selector) -> NSButton {
        let button = NSButton()
        button.title = title
        button.bezelStyle = .inline
        button.isBordered = false
        button.font = NSFont.systemFont(ofSize: 9.5, weight: .medium)
        button.contentTintColor = theme.accentColor
        button.target = self
        button.action = action
        return button
    }

    // MARK: - Actions

    @objc private func checkboxToggled(_ sender: NSButton) {
        // Checkbox state is toggled automatically by NSButton;
        // no additional handling needed beyond the default toggle.
    }

    @objc private func selectAllTapped() {
        for checkbox in checkboxes {
            checkbox.state = .on
        }
    }

    @objc private func clearTapped() {
        for checkbox in checkboxes {
            checkbox.state = .off
        }
    }

    @objc private func dispatchTapped() {
        var selectedIDs: [String] = []
        for (index, checkbox) in checkboxes.enumerated() {
            if checkbox.state == .on {
                selectedIDs.append(Self.dispatchableAgents[index].id)
            }
        }
        guard !selectedIDs.isEmpty else { return }
        let task = taskField.stringValue
        guard !task.isEmpty else { return }
        onDispatch?(selectedIDs, task)
    }
}

private class DispatchFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
