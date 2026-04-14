import AppKit

/// Goal hierarchy tree view panel.
/// Displays goals from ~/.claude/goals/goals.json as an expandable tree.
/// Each goal shows status, title, linked task count, and supports sub-goals.
class GoalTreeView: NSView {
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let headerLabel = NSTextField(labelWithString: "")
    private let refreshButton = NSButton()
    private let addButton = NSButton()
    private let loadingLabel = NSTextField(labelWithString: "Loading goals...")
    private var goals: [Goal] = []
    private var expandedGoals: Set<String> = []
    private var isLoading = false
    private var detailView: NSView?

    struct Goal {
        let id: String
        let title: String
        let parentId: String?
        let status: String
        let created: String
        let linkedTasks: [String]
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

        headerLabel.stringValue = "GOALS"
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        addButton.bezelStyle = .inline
        addButton.isBordered = false
        addButton.image = NSImage(systemSymbolName: "plus.circle", accessibilityDescription: "Add Goal")
        addButton.contentTintColor = theme.accentColor
        addButton.target = self
        addButton.action = #selector(showAddGoalDialog)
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
        stackView.spacing = 2
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let clipView = GoalFlippedClipView()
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
        detailView?.removeFromSuperview()
        detailView = nil

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let goals = self.fetchGoals()
            DispatchQueue.main.async {
                self.goals = goals
                self.isLoading = false
                self.loadingLabel.isHidden = true
                self.scrollView.isHidden = false
                self.renderTree()
            }
        }
    }

    private func fetchGoals() -> [Goal] {
        let scriptPath = NSHomeDirectory() + "/.claude/scripts/goals.sh"
        guard FileManager.default.fileExists(atPath: scriptPath) else { return [] }

        let goalsFile = NSHomeDirectory() + "/.claude/goals/goals.json"
        guard let data = FileManager.default.contents(atPath: goalsFile),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let goalsArray = json["goals"] as? [[String: Any]] else {
            return []
        }

        return goalsArray.compactMap { dict in
            guard let id = dict["id"] as? String,
                  let title = dict["title"] as? String,
                  let status = dict["status"] as? String,
                  let created = dict["created"] as? String else { return nil }
            let parentId = dict["parent_id"] as? String
            let linkedTasks = dict["linked_tasks"] as? [String] ?? []
            return Goal(id: id, title: title, parentId: parentId, status: status, created: created, linkedTasks: linkedTasks)
        }
    }

    // MARK: - Tree Rendering

    private func renderTree() {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if goals.isEmpty {
            let empty = NSTextField(labelWithString: "No goals yet. Click + to create one.")
            empty.font = .systemFont(ofSize: 11, weight: .regular)
            empty.textColor = theme.textDim
            stackView.addArrangedSubview(empty)
            return
        }

        // Build tree: roots first, then children
        let roots = goals.filter { $0.parentId == nil || $0.parentId?.isEmpty == true }
        for root in roots {
            addGoalRow(root, depth: 0)
        }
    }

    private func addGoalRow(_ goal: Goal, depth: Int) {
        let row = createGoalRow(goal, depth: depth)
        stackView.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true

        // If expanded, add children
        let children = goals.filter { $0.parentId == goal.id }
        if !children.isEmpty && expandedGoals.contains(goal.id) {
            for child in children {
                addGoalRow(child, depth: depth + 1)
            }
        }
    }

    private func createGoalRow(_ goal: Goal, depth: Int) -> NSView {
        let row = NSView()
        row.wantsLayer = true
        row.layer?.cornerRadius = 4
        row.layer?.backgroundColor = theme.inputBg.withAlphaComponent(0.5).cgColor
        row.translatesAutoresizingMaskIntoConstraints = false

        let indent: CGFloat = CGFloat(depth) * 20.0

        // Expand/collapse chevron
        let children = goals.filter { $0.parentId == goal.id }
        let hasChildren = !children.isEmpty

        var chevronBtn: NSButton?
        if hasChildren {
            let btn = NSButton(frame: .zero)
            btn.bezelStyle = .inline
            btn.isBordered = false
            let isExpanded = expandedGoals.contains(goal.id)
            btn.image = NSImage(systemSymbolName: isExpanded ? "chevron.down" : "chevron.right",
                                accessibilityDescription: isExpanded ? "Collapse" : "Expand")
            btn.contentTintColor = theme.textDim
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.target = self
            btn.action = #selector(toggleExpand(_:))
            btn.identifier = NSUserInterfaceItemIdentifier(goal.id)
            row.addSubview(btn)
            chevronBtn = btn
        }

        // Status dot
        let statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.layer?.backgroundColor = statusColor(goal.status).cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(statusDot)

        // Status indicator (checkmark for completed)
        if goal.status == "completed" {
            statusDot.layer?.backgroundColor = NSColor.clear.cgColor
            let check = NSTextField(labelWithString: "v")
            check.font = NSFont.systemFont(ofSize: 8, weight: .bold)
            check.textColor = theme.successColor
            check.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(check)
            NSLayoutConstraint.activate([
                check.centerXAnchor.constraint(equalTo: statusDot.centerXAnchor),
                check.centerYAnchor.constraint(equalTo: statusDot.centerYAnchor),
            ])
        }

        // Title
        let titleLabel = NSTextField(labelWithString: goal.title)
        titleLabel.font = .systemFont(ofSize: 10.5, weight: .medium)
        titleLabel.textColor = goal.status == "completed" ? theme.textDim : theme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(titleLabel)

        // Task count badge
        let taskCount = goal.linkedTasks.count
        var taskBadge: NSTextField?
        if taskCount > 0 {
            let badge = NSTextField(labelWithString: "\(taskCount)")
            badge.font = NSFont.systemFont(ofSize: 8, weight: .bold)
            badge.textColor = theme.accentColor
            badge.wantsLayer = true
            badge.layer?.cornerRadius = 3
            badge.layer?.backgroundColor = theme.accentColor.withAlphaComponent(0.15).cgColor
            badge.alignment = .center
            badge.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(badge)
            taskBadge = badge
        }

        // Action buttons (visible on row)
        let subGoalBtn = NSButton(frame: .zero)
        subGoalBtn.bezelStyle = .inline
        subGoalBtn.isBordered = false
        subGoalBtn.image = NSImage(systemSymbolName: "plus.square", accessibilityDescription: "Add Sub-Goal")
        subGoalBtn.contentTintColor = theme.textDim
        subGoalBtn.target = self
        subGoalBtn.action = #selector(addSubGoal(_:))
        subGoalBtn.identifier = NSUserInterfaceItemIdentifier("sub-" + goal.id)
        subGoalBtn.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(subGoalBtn)

        let linkBtn = NSButton(frame: .zero)
        linkBtn.bezelStyle = .inline
        linkBtn.isBordered = false
        linkBtn.image = NSImage(systemSymbolName: "link", accessibilityDescription: "Link Task")
        linkBtn.contentTintColor = theme.textDim
        linkBtn.target = self
        linkBtn.action = #selector(linkTask(_:))
        linkBtn.identifier = NSUserInterfaceItemIdentifier("link-" + goal.id)
        linkBtn.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(linkBtn)

        // Click to show detail
        let clickGesture = NSClickGestureRecognizer(target: self, action: #selector(showGoalDetail(_:)))
        row.addGestureRecognizer(clickGesture)
        row.identifier = NSUserInterfaceItemIdentifier("row-" + goal.id)

        // Layout
        let chevronOffset = indent + 4
        var constraints: [NSLayoutConstraint] = [
            row.heightAnchor.constraint(equalToConstant: 28),

            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),
            statusDot.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            titleLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: subGoalBtn.leadingAnchor, constant: -4),

            subGoalBtn.widthAnchor.constraint(equalToConstant: 16),
            subGoalBtn.heightAnchor.constraint(equalToConstant: 16),
            subGoalBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            subGoalBtn.trailingAnchor.constraint(equalTo: linkBtn.leadingAnchor, constant: -4),

            linkBtn.widthAnchor.constraint(equalToConstant: 16),
            linkBtn.heightAnchor.constraint(equalToConstant: 16),
            linkBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            linkBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -6),
        ]

        if let chevron = chevronBtn {
            constraints += [
                chevron.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: chevronOffset),
                chevron.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                chevron.widthAnchor.constraint(equalToConstant: 14),
                chevron.heightAnchor.constraint(equalToConstant: 14),
                statusDot.leadingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: 4),
            ]
        } else {
            constraints.append(
                statusDot.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: chevronOffset + 14 + 4)
            )
        }

        constraints.append(titleLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 6))

        if let badge = taskBadge {
            constraints += [
                badge.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                badge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
                badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 16),
                badge.heightAnchor.constraint(equalToConstant: 14),
            ]
        }

        NSLayoutConstraint.activate(constraints)
        return row
    }

    // MARK: - Actions

    @objc private func toggleExpand(_ sender: NSButton) {
        guard let goalId = sender.identifier?.rawValue else { return }
        if expandedGoals.contains(goalId) {
            expandedGoals.remove(goalId)
        } else {
            expandedGoals.insert(goalId)
        }
        renderTree()
    }

    @objc private func showGoalDetail(_ gesture: NSClickGestureRecognizer) {
        guard let rowView = gesture.view,
              let rawId = rowView.identifier?.rawValue,
              rawId.hasPrefix("row-") else { return }
        let goalId = String(rawId.dropFirst(4))
        guard let goal = goals.first(where: { $0.id == goalId }) else { return }

        detailView?.removeFromSuperview()

        let detail = NSView()
        detail.wantsLayer = true
        detail.layer?.backgroundColor = theme.inputBg.cgColor
        detail.layer?.cornerRadius = 6
        detail.layer?.borderWidth = 0.5
        detail.layer?.borderColor = theme.accentColor.withAlphaComponent(0.3).cgColor
        detail.translatesAutoresizingMaskIntoConstraints = false
        addSubview(detail)
        detailView = detail

        let titleField = NSTextField(labelWithString: goal.title)
        titleField.font = .systemFont(ofSize: 12, weight: .bold)
        titleField.textColor = theme.textPrimary
        titleField.translatesAutoresizingMaskIntoConstraints = false
        detail.addSubview(titleField)

        let statusField = NSTextField(labelWithString: "Status: \(goal.status)")
        statusField.font = .systemFont(ofSize: 10, weight: .regular)
        statusField.textColor = statusColor(goal.status)
        statusField.translatesAutoresizingMaskIntoConstraints = false
        detail.addSubview(statusField)

        let parentStr = goal.parentId ?? "(root)"
        let parentField = NSTextField(labelWithString: "Parent: \(parentStr)")
        parentField.font = .systemFont(ofSize: 10, weight: .regular)
        parentField.textColor = theme.textDim
        parentField.translatesAutoresizingMaskIntoConstraints = false
        detail.addSubview(parentField)

        let tasksStr = goal.linkedTasks.isEmpty ? "(none)" : goal.linkedTasks.joined(separator: ", ")
        let tasksField = NSTextField(labelWithString: "Linked: \(tasksStr)")
        tasksField.font = .systemFont(ofSize: 10, weight: .regular)
        tasksField.textColor = theme.textDim
        tasksField.translatesAutoresizingMaskIntoConstraints = false
        detail.addSubview(tasksField)

        let closeBtn = NSButton(frame: .zero)
        closeBtn.bezelStyle = .inline
        closeBtn.isBordered = false
        closeBtn.image = NSImage(systemSymbolName: "xmark.circle", accessibilityDescription: "Close")
        closeBtn.contentTintColor = theme.textDim
        closeBtn.target = self
        closeBtn.action = #selector(closeDetail)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        detail.addSubview(closeBtn)

        NSLayoutConstraint.activate([
            detail.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            detail.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            detail.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            detail.heightAnchor.constraint(equalToConstant: 90),

            closeBtn.topAnchor.constraint(equalTo: detail.topAnchor, constant: 6),
            closeBtn.trailingAnchor.constraint(equalTo: detail.trailingAnchor, constant: -6),
            closeBtn.widthAnchor.constraint(equalToConstant: 16),
            closeBtn.heightAnchor.constraint(equalToConstant: 16),

            titleField.topAnchor.constraint(equalTo: detail.topAnchor, constant: 8),
            titleField.leadingAnchor.constraint(equalTo: detail.leadingAnchor, constant: 10),
            titleField.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -4),

            statusField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 4),
            statusField.leadingAnchor.constraint(equalTo: detail.leadingAnchor, constant: 10),

            parentField.topAnchor.constraint(equalTo: statusField.bottomAnchor, constant: 2),
            parentField.leadingAnchor.constraint(equalTo: detail.leadingAnchor, constant: 10),

            tasksField.topAnchor.constraint(equalTo: parentField.bottomAnchor, constant: 2),
            tasksField.leadingAnchor.constraint(equalTo: detail.leadingAnchor, constant: 10),
            tasksField.trailingAnchor.constraint(equalTo: detail.trailingAnchor, constant: -10),
        ])
    }

    @objc private func closeDetail() {
        detailView?.removeFromSuperview()
        detailView = nil
    }

    @objc private func showAddGoalDialog() {
        promptForInput(title: "New Goal", prompt: "Goal title:") { [weak self] title in
            guard let self = self, let title = title, !title.isEmpty else { return }
            self.runGoalsScript(["create", title]) { _ in
                DispatchQueue.main.async { self.reload() }
            }
        }
    }

    @objc private func addSubGoal(_ sender: NSButton) {
        guard let rawId = sender.identifier?.rawValue, rawId.hasPrefix("sub-") else { return }
        let parentId = String(rawId.dropFirst(4))

        promptForInput(title: "New Sub-Goal", prompt: "Sub-goal title:") { [weak self] title in
            guard let self = self, let title = title, !title.isEmpty else { return }
            self.expandedGoals.insert(parentId)
            self.runGoalsScript(["create", title, "--parent", parentId]) { _ in
                DispatchQueue.main.async { self.reload() }
            }
        }
    }

    @objc private func linkTask(_ sender: NSButton) {
        guard let rawId = sender.identifier?.rawValue, rawId.hasPrefix("link-") else { return }
        let goalId = String(rawId.dropFirst(5))

        promptForInput(title: "Link Task", prompt: "Jira task key (e.g. BMS-42):") { [weak self] taskKey in
            guard let self = self, let taskKey = taskKey, !taskKey.isEmpty else { return }
            self.runGoalsScript(["link-task", goalId, taskKey]) { _ in
                DispatchQueue.main.async { self.reload() }
            }
        }
    }

    // MARK: - Helpers

    private func statusColor(_ status: String) -> NSColor {
        switch status {
        case "active": return NSColor(red: 0.3, green: 0.8, blue: 0.4, alpha: 1.0)
        case "completed": return theme.successColor
        case "on_hold": return NSColor(white: 0.55, alpha: 1.0)
        default: return NSColor(white: 0.5, alpha: 1.0)
        }
    }

    private func runGoalsScript(_ args: [String], completion: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let scriptPath = NSHomeDirectory() + "/.claude/scripts/goals.sh"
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

    private func promptForInput(title: String, prompt: String, completion: @escaping (String?) -> Void) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = prompt
            alert.alertStyle = .informational
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")

            let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            input.placeholderString = "Enter value..."
            alert.accessoryView = input

            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                completion(input.stringValue)
            } else {
                completion(nil)
            }
        }
    }
}

// MARK: - Flipped clip view for top-anchored content

private class GoalFlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}
