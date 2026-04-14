import AppKit

/// Routines management panel.
/// Displays routines from ~/.claude/routines/routines.json as cards.
/// Supports create, edit, delete, trigger, and status toggling.
class RoutinesView: NSView {
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let headerLabel = NSTextField(labelWithString: "")
    private let refreshButton = NSButton()
    private let addButton = NSButton()
    private let loadingLabel = NSTextField(labelWithString: "Loading routines...")
    private var routines: [Routine] = []
    private var isLoading = false

    struct Routine {
        let id: String
        let title: String
        let description: String
        let agent: String
        let cron: String
        let status: String
        let created: String
        let lastTriggered: String?
        let runCount: Int
        let concurrency: String
    }

    init(frame: NSRect, theme: PopoverTheme) {
        self.theme = theme
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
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

        headerLabel.stringValue = "ROUTINES"
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        addButton.bezelStyle = .inline
        addButton.isBordered = false
        addButton.image = NSImage(systemSymbolName: "plus.circle", accessibilityDescription: "New Routine")
        addButton.contentTintColor = theme.accentColor
        addButton.target = self
        addButton.action = #selector(showNewRoutineDialog)
        addButton.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(addButton)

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
        stackView.spacing = 6
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let clipView = RoutineFlippedClipView()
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

            addButton.trailingAnchor.constraint(equalTo: refreshButton.leadingAnchor, constant: -6),
            addButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            addButton.widthAnchor.constraint(equalToConstant: 20),
            addButton.heightAnchor.constraint(equalToConstant: 20),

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

    // MARK: - Data Loading

    @objc func reload() {
        guard !isLoading else { return }
        isLoading = true
        loadingLabel.isHidden = false
        scrollView.isHidden = true

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let routines = self.fetchRoutines()
            DispatchQueue.main.async {
                self.routines = routines
                self.isLoading = false
                self.loadingLabel.isHidden = true
                self.scrollView.isHidden = false
                self.renderRoutines()
            }
        }
    }

    private func fetchRoutines() -> [Routine] {
        let routinesFile = NSHomeDirectory() + "/.claude/routines/routines.json"
        guard let data = FileManager.default.contents(atPath: routinesFile),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let routinesArray = json["routines"] as? [[String: Any]] else {
            return []
        }

        return routinesArray.compactMap { dict in
            guard let id = dict["id"] as? String,
                  let title = dict["title"] as? String,
                  let agent = dict["agent"] as? String,
                  let cron = dict["cron"] as? String,
                  let status = dict["status"] as? String,
                  let created = dict["created"] as? String else { return nil }
            let description = dict["description"] as? String ?? ""
            let lastTriggered = dict["last_triggered"] as? String
            let runCount = dict["run_count"] as? Int ?? 0
            let concurrency = dict["concurrency"] as? String ?? "skip_if_running"
            return Routine(id: id, title: title, description: description, agent: agent,
                           cron: cron, status: status, created: created,
                           lastTriggered: lastTriggered, runCount: runCount, concurrency: concurrency)
        }
    }

    // MARK: - Rendering

    private func renderRoutines() {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if routines.isEmpty {
            let empty = NSTextField(labelWithString: "No routines yet. Click + to create one.")
            empty.font = .systemFont(ofSize: 11, weight: .regular)
            empty.textColor = theme.textDim
            stackView.addArrangedSubview(empty)
            return
        }

        for routine in routines {
            let card = createRoutineCard(routine)
            stackView.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        }
    }

    private func createRoutineCard(_ routine: Routine) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 6
        card.layer?.backgroundColor = theme.inputBg.cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = theme.accentColor.withAlphaComponent(0.2).cgColor
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.translatesAutoresizingMaskIntoConstraints = false

        // Title
        let titleLabel = NSTextField(labelWithString: routine.title)
        titleLabel.font = .systemFont(ofSize: 11, weight: .bold)
        titleLabel.textColor = routine.status == "paused" ? theme.textDim : theme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(titleLabel)

        // Agent pill
        let agentPill = NSTextField(labelWithString: routine.agent.uppercased())
        agentPill.font = NSFont.systemFont(ofSize: 7.5, weight: .bold)
        agentPill.textColor = theme.accentColor
        agentPill.wantsLayer = true
        agentPill.layer?.cornerRadius = 4
        agentPill.layer?.backgroundColor = theme.accentColor.withAlphaComponent(0.12).cgColor
        agentPill.alignment = .center
        agentPill.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(agentPill)

        // Cron (human-readable)
        let cronHuman = humanReadableCron(routine.cron)
        let cronLabel = NSTextField(labelWithString: cronHuman)
        cronLabel.font = .systemFont(ofSize: 9, weight: .regular)
        cronLabel.textColor = theme.textDim
        cronLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(cronLabel)

        // Status indicator
        let statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 3
        statusDot.layer?.backgroundColor = routine.status == "active"
            ? NSColor(red: 0.3, green: 0.8, blue: 0.4, alpha: 1.0).cgColor
            : routine.status == "paused"
                ? NSColor(red: 0.9, green: 0.7, blue: 0.2, alpha: 1.0).cgColor
                : NSColor(white: 0.5, alpha: 1.0).cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(statusDot)

        // Run count and last triggered
        let lastStr = routine.lastTriggered ?? "never"
        let metaLabel = NSTextField(labelWithString: "Runs: \(routine.runCount)  |  Last: \(formatTimestamp(lastStr))")
        metaLabel.font = .systemFont(ofSize: 8.5, weight: .regular)
        metaLabel.textColor = theme.textDim
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(metaLabel)

        // Trigger Now button
        let triggerBtn = NSButton(frame: .zero)
        triggerBtn.bezelStyle = .inline
        triggerBtn.isBordered = false
        triggerBtn.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Trigger Now")
        triggerBtn.contentTintColor = theme.accentColor
        triggerBtn.target = self
        triggerBtn.action = #selector(triggerRoutine(_:))
        triggerBtn.identifier = NSUserInterfaceItemIdentifier("trigger-" + routine.id)
        triggerBtn.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(triggerBtn)

        // Status toggle button
        let toggleBtn = NSButton(frame: .zero)
        toggleBtn.bezelStyle = .inline
        toggleBtn.isBordered = false
        let toggleIcon = routine.status == "active" ? "pause.circle" : "play.circle"
        toggleBtn.image = NSImage(systemSymbolName: toggleIcon, accessibilityDescription: "Toggle Status")
        toggleBtn.contentTintColor = theme.textDim
        toggleBtn.target = self
        toggleBtn.action = #selector(toggleStatus(_:))
        toggleBtn.identifier = NSUserInterfaceItemIdentifier("toggle-" + routine.id + "-" + routine.status)
        toggleBtn.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(toggleBtn)

        // Delete button
        let deleteBtn = NSButton(frame: .zero)
        deleteBtn.bezelStyle = .inline
        deleteBtn.isBordered = false
        deleteBtn.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete")
        deleteBtn.contentTintColor = theme.errorColor.withAlphaComponent(0.6)
        deleteBtn.target = self
        deleteBtn.action = #selector(deleteRoutine(_:))
        deleteBtn.identifier = NSUserInterfaceItemIdentifier("del-" + routine.id)
        deleteBtn.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(deleteBtn)

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 58),

            statusDot.widthAnchor.constraint(equalToConstant: 6),
            statusDot.heightAnchor.constraint(equalToConstant: 6),
            statusDot.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            statusDot.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),

            titleLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 6),
            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 7),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: agentPill.leadingAnchor, constant: -6),

            agentPill.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            agentPill.widthAnchor.constraint(greaterThanOrEqualToConstant: 40),
            agentPill.heightAnchor.constraint(equalToConstant: 14),

            cronLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            cronLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),

            metaLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            metaLabel.topAnchor.constraint(equalTo: cronLabel.bottomAnchor, constant: 2),

            // Buttons on the right
            deleteBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -6),
            deleteBtn.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            deleteBtn.widthAnchor.constraint(equalToConstant: 16),
            deleteBtn.heightAnchor.constraint(equalToConstant: 16),

            toggleBtn.trailingAnchor.constraint(equalTo: deleteBtn.leadingAnchor, constant: -4),
            toggleBtn.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            toggleBtn.widthAnchor.constraint(equalToConstant: 16),
            toggleBtn.heightAnchor.constraint(equalToConstant: 16),

            triggerBtn.trailingAnchor.constraint(equalTo: toggleBtn.leadingAnchor, constant: -4),
            triggerBtn.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            triggerBtn.widthAnchor.constraint(equalToConstant: 16),
            triggerBtn.heightAnchor.constraint(equalToConstant: 16),

            agentPill.trailingAnchor.constraint(equalTo: triggerBtn.leadingAnchor, constant: -6),
        ])

        return card
    }

    // MARK: - Actions

    @objc private func triggerRoutine(_ sender: NSButton) {
        guard let rawId = sender.identifier?.rawValue, rawId.hasPrefix("trigger-") else { return }
        let routineId = String(rawId.dropFirst(8))
        runRoutinesScript(["trigger", routineId]) { [weak self] _ in
            DispatchQueue.main.async { self?.reload() }
        }
    }

    @objc private func toggleStatus(_ sender: NSButton) {
        guard let rawId = sender.identifier?.rawValue, rawId.hasPrefix("toggle-") else { return }
        let parts = String(rawId.dropFirst(7))
        // Format: {routine_id}-{current_status}
        let components = parts.components(separatedBy: "-")
        guard components.count >= 2 else { return }
        // Routine ID may contain dashes, status is last component
        let currentStatus = components.last!
        let routineId = components.dropLast().joined(separator: "-")
        let newStatus = currentStatus == "active" ? "paused" : "active"
        runRoutinesScript(["update", routineId, "--status", newStatus]) { [weak self] _ in
            DispatchQueue.main.async { self?.reload() }
        }
    }

    @objc private func deleteRoutine(_ sender: NSButton) {
        guard let rawId = sender.identifier?.rawValue, rawId.hasPrefix("del-") else { return }
        let routineId = String(rawId.dropFirst(4))

        let alert = NSAlert()
        alert.messageText = "Delete Routine?"
        alert.informativeText = "This cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            runRoutinesScript(["delete", routineId]) { [weak self] _ in
                DispatchQueue.main.async { self?.reload() }
            }
        }
    }

    @objc private func showNewRoutineDialog() {
        let alert = NSAlert()
        alert.messageText = "New Routine"
        alert.informativeText = "Enter routine details"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 120))

        let titleInput = NSTextField(frame: NSRect(x: 0, y: 96, width: 280, height: 24))
        titleInput.placeholderString = "Title (e.g. Security Audit)"
        container.addSubview(titleInput)

        let agentInput = NSTextField(frame: NSRect(x: 0, y: 68, width: 280, height: 24))
        agentInput.placeholderString = "Agent (e.g. jensen)"
        container.addSubview(agentInput)

        let cronInput = NSTextField(frame: NSRect(x: 0, y: 40, width: 280, height: 24))
        cronInput.placeholderString = "Cron (e.g. 0 9 * * 1 = Mon 9am)"
        container.addSubview(cronInput)

        let descInput = NSTextField(frame: NSRect(x: 0, y: 12, width: 280, height: 24))
        descInput.placeholderString = "Description (optional)"
        container.addSubview(descInput)

        alert.accessoryView = container

        if alert.runModal() == .alertFirstButtonReturn {
            let title = titleInput.stringValue
            let agent = agentInput.stringValue
            let cron = cronInput.stringValue
            let desc = descInput.stringValue

            guard !title.isEmpty, !agent.isEmpty, !cron.isEmpty else { return }

            var args = ["create", title, agent, cron]
            if !desc.isEmpty {
                args += ["--description", desc]
            }
            runRoutinesScript(args) { [weak self] _ in
                DispatchQueue.main.async { self?.reload() }
            }
        }
    }

    // MARK: - Helpers

    private func humanReadableCron(_ cron: String) -> String {
        let parts = cron.split(separator: " ")
        guard parts.count == 5 else { return cron }

        let minute = String(parts[0])
        let hour = String(parts[1])
        let dom = String(parts[2])
        let dow = String(parts[4])

        if cron == "* * * * *" { return "Every minute" }

        if minute != "*" && hour != "*" && dom == "*" && dow == "*" {
            return "Daily at \(hour):\(minute.padding(toLength: 2, withPad: "0", startingAt: 0))"
        }

        if minute != "*" && hour != "*" && dow != "*" && dom == "*" {
            let dayMap = ["0": "Sun", "1": "Mon", "2": "Tue", "3": "Wed", "4": "Thu", "5": "Fri", "6": "Sat"]
            let dayNames = dow.split(separator: ",").map { dayMap[String($0)] ?? String($0) }.joined(separator: ",")
            return "Weekly \(dayNames) at \(hour):\(minute.padding(toLength: 2, withPad: "0", startingAt: 0))"
        }

        if minute.contains("/") {
            let interval = minute.split(separator: "/").last ?? "?"
            return "Every \(interval) minutes"
        }

        if hour.contains("/") {
            let interval = hour.split(separator: "/").last ?? "?"
            return "Every \(interval) hours"
        }

        return cron
    }

    private func formatTimestamp(_ ts: String) -> String {
        if ts == "never" { return "never" }
        // Truncate ISO timestamp to date + time
        if ts.count > 16 {
            let idx = ts.index(ts.startIndex, offsetBy: 16)
            return String(ts[..<idx]).replacingOccurrences(of: "T", with: " ")
        }
        return ts
    }

    private func runRoutinesScript(_ args: [String], completion: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let scriptPath = NSHomeDirectory() + "/.claude/scripts/routines.sh"
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [scriptPath] + args

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()

            do {
                try process.run()
                process.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8)
                completion(output)
            } catch {
                completion(nil)
            }
        }
    }
}

// MARK: - Flipped clip view for top-anchored content

private class RoutineFlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}
