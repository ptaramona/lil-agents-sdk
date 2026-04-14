import AppKit

class TaskBoardWindow {
    static let shared = TaskBoardWindow()

    private var window: NSWindow?
    private var taskView: TaskBoardView?

    func toggle() {
        if let win = window, win.isVisible {
            win.orderOut(nil)
        } else {
            show()
        }
    }

    func show() {
        if window == nil {
            createWindow()
        }
        taskView?.reload()
        window?.center()
        window?.orderFrontRegardless()
        window?.makeKey()
    }

    private func createWindow() {
        let width: CGFloat = 720
        let height: CGFloat = 560

        let win = KeyableWindow(
            contentRect: CGRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Task Board"
        win.isOpaque = false
        win.backgroundColor = NSColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 0.98)
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.appearance = NSAppearance(named: .darkAqua)
        win.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 15)
        win.collectionBehavior = [.canJoinAllSpaces, .stationary]
        win.minSize = NSSize(width: 360, height: 400)

        let view = TaskBoardView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        view.autoresizingMask = [.width, .height]
        win.contentView = view

        window = win
        taskView = view
    }
}

// MARK: - Task Model

struct TaskItem {
    enum Status: String {
        case assigned = "assigned"
        case inProgress = "in_progress"
        case done = "done"
        case flagged = "flagged"
    }

    enum Priority: Int, Comparable {
        case critical = 0, high = 1, medium = 2, low = 3
        static func < (lhs: Priority, rhs: Priority) -> Bool { lhs.rawValue < rhs.rawValue }

        var label: String {
            switch self {
            case .critical: return "CRIT"
            case .high: return "HIGH"
            case .medium: return "MED"
            case .low: return "LOW"
            }
        }

        var color: NSColor {
            switch self {
            case .critical: return NSColor(red: 1.0, green: 0.2, blue: 0.2, alpha: 1.0)
            case .high: return NSColor(red: 1.0, green: 0.55, blue: 0.2, alpha: 1.0)
            case .medium: return NSColor(red: 0.3, green: 0.7, blue: 1.0, alpha: 1.0)
            case .low: return NSColor(white: 0.5, alpha: 1.0)
            }
        }
    }

    var agent: String
    var task: String
    var status: Status
    var priority: Priority
    var date: String
}

// MARK: - Task Board View

class TaskBoardView: NSView {
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let kanbanContainer = NSView()
    private let headerLabel = NSTextField(labelWithString: "")
    private let addButton = NSButton()
    private var tasks: [TaskItem] = []
    private var isKanbanMode = true

    private static let boardPath: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/.claude/taskboard.json"
    }()

    override init(frame: NSRect) {
        super.init(frame: frame)
        setupViews()
        reload()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
        reload()
    }

    private func setupViews() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1.0).cgColor

        // Header
        let headerBar = NSView(frame: .zero)
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = NSColor(red: 0.12, green: 0.12, blue: 0.13, alpha: 1.0).cgColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)

        headerLabel.stringValue = "TASK BOARD"
        headerLabel.font = NSFont(name: "SFMono-Bold", size: 11) ?? .monospacedSystemFont(ofSize: 11, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.8, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        addButton.title = "+ Add Task"
        addButton.bezelStyle = .recessed
        addButton.font = .monospacedSystemFont(ofSize: 10, weight: .medium)
        addButton.contentTintColor = NSColor(red: 0.3, green: 0.8, blue: 0.4, alpha: 1.0)
        addButton.target = self
        addButton.action = #selector(addTask)
        addButton.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(addButton)

        // Tab buttons
        let tabBar = NSView(frame: .zero)
        tabBar.wantsLayer = true
        tabBar.layer?.backgroundColor = NSColor(red: 0.1, green: 0.1, blue: 0.11, alpha: 1.0).cgColor
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tabBar)

        let tabStack = NSStackView()
        tabStack.orientation = .horizontal
        tabStack.spacing = 2
        tabStack.translatesAutoresizingMaskIntoConstraints = false
        tabBar.addSubview(tabStack)

        for (i, title) in ["All", "Active", "Done", "Flagged"].enumerated() {
            let btn = NSButton(title: title, target: self, action: #selector(filterTapped(_:)))
            btn.bezelStyle = .recessed
            btn.font = .monospacedSystemFont(ofSize: 10, weight: .medium)
            btn.tag = i
            btn.contentTintColor = NSColor(white: 0.65, alpha: 1.0)
            tabStack.addArrangedSubview(btn)
        }

        // View mode toggle (List vs Kanban)
        let modeBtn = NSButton(title: "Kanban", target: self, action: #selector(toggleViewMode))
        modeBtn.bezelStyle = .recessed
        modeBtn.font = .monospacedSystemFont(ofSize: 10, weight: .medium)
        modeBtn.contentTintColor = NSColor(red: 0.3, green: 0.7, blue: 1.0, alpha: 1.0)
        modeBtn.translatesAutoresizingMaskIntoConstraints = false
        tabBar.addSubview(modeBtn)

        // Scroll area (list mode)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        addSubview(scrollView)

        stackView.orientation = .vertical
        stackView.spacing = 6
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let clipView = TaskBoardFlippedClip()
        clipView.drawsBackground = false
        clipView.documentView = stackView
        scrollView.contentView = clipView

        // Kanban container (3-column layout)
        kanbanContainer.translatesAutoresizingMaskIntoConstraints = false
        kanbanContainer.isHidden = false
        addSubview(kanbanContainer)

        // List mode hidden by default (kanban is default)
        scrollView.isHidden = true

        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 36),

            headerLabel.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 14),
            headerLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            addButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -10),
            addButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            tabBar.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
            tabBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: 30),

            tabStack.leadingAnchor.constraint(equalTo: tabBar.leadingAnchor, constant: 10),
            tabStack.centerYAnchor.constraint(equalTo: tabBar.centerYAnchor),

            modeBtn.trailingAnchor.constraint(equalTo: tabBar.trailingAnchor, constant: -10),
            modeBtn.centerYAnchor.constraint(equalTo: tabBar.centerYAnchor),

            scrollView.topAnchor.constraint(equalTo: tabBar.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),

            kanbanContainer.topAnchor.constraint(equalTo: tabBar.bottomAnchor, constant: 6),
            kanbanContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            kanbanContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            kanbanContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),

            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    private var currentFilter = 0

    @objc private func filterTapped(_ sender: NSButton) {
        currentFilter = sender.tag
        renderTasks()
    }

    @objc private func toggleViewMode() {
        isKanbanMode = !isKanbanMode
        renderTasks()
    }

    // MARK: - Data

    func reload() {
        loadTasks()
        renderTasks()
    }

    private func loadTasks() {
        let path = Self.boardPath
        guard FileManager.default.fileExists(atPath: path),
              let data = FileManager.default.contents(atPath: path),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            tasks = []
            return
        }
        tasks = arr.compactMap { dict in
            guard let agent = dict["agent"] as? String,
                  let task = dict["task"] as? String,
                  let statusRaw = dict["status"] as? String,
                  let status = TaskItem.Status(rawValue: statusRaw) else { return nil }
            let priorityRaw = dict["priority"] as? Int ?? 2
            let priority = TaskItem.Priority(rawValue: priorityRaw) ?? .medium
            let date = dict["date"] as? String ?? ""
            return TaskItem(agent: agent, task: task, status: status, priority: priority, date: date)
        }
        tasks.sort { $0.priority < $1.priority }
    }

    private func saveTasks() {
        let arr: [[String: Any]] = tasks.map { t in
            ["agent": t.agent, "task": t.task, "status": t.status.rawValue,
             "priority": t.priority.rawValue, "date": t.date]
        }
        if let data = try? JSONSerialization.data(withJSONObject: arr, options: .prettyPrinted) {
            FileManager.default.createFile(atPath: Self.boardPath, contents: data)
        }
    }

    private func renderTasks() {
        if isKanbanMode {
            scrollView.isHidden = true
            kanbanContainer.isHidden = false
            renderKanban()
        } else {
            scrollView.isHidden = false
            kanbanContainer.isHidden = true
            renderList()
        }
    }

    private func renderList() {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let filtered: [TaskItem]
        switch currentFilter {
        case 1: filtered = tasks.filter { $0.status == .assigned || $0.status == .inProgress }
        case 2: filtered = tasks.filter { $0.status == .done }
        case 3: filtered = tasks.filter { $0.status == .flagged }
        default: filtered = tasks
        }

        if filtered.isEmpty {
            let empty = NSTextField(labelWithString: "No tasks yet. Click + Add Task to create one.")
            empty.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            empty.textColor = NSColor(white: 0.4, alpha: 1.0)
            stackView.addArrangedSubview(empty)
            return
        }

        for (i, task) in filtered.enumerated() {
            let card = createTaskCard(task, index: tasks.firstIndex(where: { $0.task == task.task && $0.agent == task.agent }) ?? i)
            stackView.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        }
    }

    // MARK: - Kanban View

    private func renderKanban() {
        kanbanContainer.subviews.forEach { $0.removeFromSuperview() }

        let columns: [(title: String, statuses: [TaskItem.Status], color: NSColor)] = [
            ("TODO", [.assigned], NSColor(white: 0.5, alpha: 1.0)),
            ("IN PROGRESS", [.inProgress], NSColor(red: 1.0, green: 0.7, blue: 0.2, alpha: 1.0)),
            ("DONE", [.done], NSColor(red: 0.3, green: 0.8, blue: 0.3, alpha: 1.0)),
        ]

        let colStack = NSStackView()
        colStack.orientation = .horizontal
        colStack.spacing = 6
        colStack.distribution = .fillEqually
        colStack.translatesAutoresizingMaskIntoConstraints = false
        kanbanContainer.addSubview(colStack)

        NSLayoutConstraint.activate([
            colStack.topAnchor.constraint(equalTo: kanbanContainer.topAnchor),
            colStack.leadingAnchor.constraint(equalTo: kanbanContainer.leadingAnchor),
            colStack.trailingAnchor.constraint(equalTo: kanbanContainer.trailingAnchor),
            colStack.bottomAnchor.constraint(equalTo: kanbanContainer.bottomAnchor),
        ])

        for (colIdx, col) in columns.enumerated() {
            let colView = NSView()
            colView.wantsLayer = true
            colView.layer?.cornerRadius = 10
            colView.layer?.backgroundColor = NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0).cgColor
            colView.translatesAutoresizingMaskIntoConstraints = false

            // Column header
            let colHeader = NSView()
            colHeader.wantsLayer = true
            colHeader.layer?.backgroundColor = NSColor(red: 0.14, green: 0.14, blue: 0.15, alpha: 1.0).cgColor
            colHeader.translatesAutoresizingMaskIntoConstraints = false
            colView.addSubview(colHeader)

            let titleLabel = NSTextField(labelWithString: col.title)
            titleLabel.font = .monospacedSystemFont(ofSize: 9, weight: .bold)
            titleLabel.textColor = col.color
            titleLabel.translatesAutoresizingMaskIntoConstraints = false
            colHeader.addSubview(titleLabel)

            let colTasks = tasks.filter { col.statuses.contains($0.status) }
            let countLabel = NSTextField(labelWithString: "\(colTasks.count)")
            countLabel.font = .monospacedSystemFont(ofSize: 9, weight: .medium)
            countLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
            countLabel.translatesAutoresizingMaskIntoConstraints = false
            colHeader.addSubview(countLabel)

            // Scrollable task list per column
            let colScroll = NSScrollView()
            colScroll.translatesAutoresizingMaskIntoConstraints = false
            colScroll.hasVerticalScroller = true
            colScroll.scrollerStyle = .overlay
            colScroll.drawsBackground = false
            colView.addSubview(colScroll)

            let colStack2 = NSStackView()
            colStack2.orientation = .vertical
            colStack2.spacing = 4
            colStack2.alignment = .leading
            colStack2.translatesAutoresizingMaskIntoConstraints = false

            let clip = TaskBoardFlippedClip()
            clip.drawsBackground = false
            clip.documentView = colStack2
            colScroll.contentView = clip

            NSLayoutConstraint.activate([
                colHeader.topAnchor.constraint(equalTo: colView.topAnchor),
                colHeader.leadingAnchor.constraint(equalTo: colView.leadingAnchor),
                colHeader.trailingAnchor.constraint(equalTo: colView.trailingAnchor),
                colHeader.heightAnchor.constraint(equalToConstant: 26),

                titleLabel.leadingAnchor.constraint(equalTo: colHeader.leadingAnchor, constant: 8),
                titleLabel.centerYAnchor.constraint(equalTo: colHeader.centerYAnchor),

                countLabel.trailingAnchor.constraint(equalTo: colHeader.trailingAnchor, constant: -8),
                countLabel.centerYAnchor.constraint(equalTo: colHeader.centerYAnchor),

                colScroll.topAnchor.constraint(equalTo: colHeader.bottomAnchor, constant: 4),
                colScroll.leadingAnchor.constraint(equalTo: colView.leadingAnchor, constant: 4),
                colScroll.trailingAnchor.constraint(equalTo: colView.trailingAnchor, constant: -4),
                colScroll.bottomAnchor.constraint(equalTo: colView.bottomAnchor, constant: -4),

                colStack2.leadingAnchor.constraint(equalTo: colScroll.leadingAnchor),
                colStack2.trailingAnchor.constraint(equalTo: colScroll.trailingAnchor),
            ])

            for task in colTasks {
                let idx = tasks.firstIndex(where: { $0.task == task.task && $0.agent == task.agent }) ?? 0
                let miniCard = createKanbanCard(task, index: idx, columnIndex: colIdx)
                colStack2.addArrangedSubview(miniCard)
                miniCard.widthAnchor.constraint(equalTo: colStack2.widthAnchor).isActive = true
            }

            if colTasks.isEmpty {
                let empty = NSTextField(labelWithString: "Drop here")
                empty.font = .monospacedSystemFont(ofSize: 9, weight: .regular)
                empty.textColor = NSColor(white: 0.3, alpha: 1.0)
                empty.alignment = .center
                colStack2.addArrangedSubview(empty)
            }

            colStack.addArrangedSubview(colView)
        }

        // Flagged row at bottom
        let flagged = tasks.filter { $0.status == .flagged }
        if !flagged.isEmpty {
            let flagLabel = NSTextField(labelWithString: "FLAGGED (\(flagged.count))")
            flagLabel.font = .monospacedSystemFont(ofSize: 9, weight: .bold)
            flagLabel.textColor = NSColor(red: 1.0, green: 0.25, blue: 0.25, alpha: 1.0)
            flagLabel.translatesAutoresizingMaskIntoConstraints = false
            kanbanContainer.addSubview(flagLabel)
            // Position below columns is handled by the fixed column layout
        }
    }

    private func createKanbanCard(_ task: TaskItem, index: Int, columnIndex: Int) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 6
        card.layer?.backgroundColor = NSColor(red: 0.16, green: 0.16, blue: 0.17, alpha: 1.0).cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor(white: 0.22, alpha: 0.5).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        // Priority dot + agent
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3
        dot.layer?.backgroundColor = task.priority.color.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(dot)

        let agentLabel = NSTextField(labelWithString: task.agent.prefix(3).uppercased())
        agentLabel.font = .monospacedSystemFont(ofSize: 8, weight: .bold)
        agentLabel.textColor = agentColor(task.agent)
        agentLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(agentLabel)

        // Task text
        let taskLabel = NSTextField(wrappingLabelWithString: task.task)
        taskLabel.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        taskLabel.textColor = NSColor(white: 0.8, alpha: 1.0)
        taskLabel.maximumNumberOfLines = 2
        taskLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(taskLabel)

        // Move buttons (left/right arrows to change column)
        let moveStack = NSStackView()
        moveStack.orientation = .horizontal
        moveStack.spacing = 2
        moveStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(moveStack)

        if columnIndex > 0 {
            let leftBtn = NSButton()
            leftBtn.bezelStyle = .inline
            leftBtn.isBordered = false
            leftBtn.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Move left")
            leftBtn.contentTintColor = NSColor(white: 0.5, alpha: 1.0)
            leftBtn.target = self
            leftBtn.action = #selector(moveTaskLeft(_:))
            leftBtn.tag = index
            moveStack.addArrangedSubview(leftBtn)
        }
        if columnIndex < 2 {
            let rightBtn = NSButton()
            rightBtn.bezelStyle = .inline
            rightBtn.isBordered = false
            rightBtn.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Move right")
            rightBtn.contentTintColor = NSColor(white: 0.5, alpha: 1.0)
            rightBtn.target = self
            rightBtn.action = #selector(moveTaskRight(_:))
            rightBtn.tag = index
            moveStack.addArrangedSubview(rightBtn)
        }

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),
            dot.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 6),
            dot.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),

            agentLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 4),
            agentLabel.centerYAnchor.constraint(equalTo: dot.centerYAnchor),

            moveStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -4),
            moveStack.centerYAnchor.constraint(equalTo: dot.centerYAnchor),

            taskLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 6),
            taskLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -6),
            taskLabel.topAnchor.constraint(equalTo: dot.bottomAnchor, constant: 3),
            taskLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
        ])

        return card
    }

    @objc private func moveTaskLeft(_ sender: NSButton) {
        let idx = sender.tag
        guard idx < tasks.count else { return }
        switch tasks[idx].status {
        case .inProgress: tasks[idx].status = .assigned
        case .done:       tasks[idx].status = .inProgress
        default: break
        }
        saveTasks()
        renderTasks()
    }

    @objc private func moveTaskRight(_ sender: NSButton) {
        let idx = sender.tag
        guard idx < tasks.count else { return }
        switch tasks[idx].status {
        case .assigned:   tasks[idx].status = .inProgress
        case .inProgress: tasks[idx].status = .done
        default: break
        }
        saveTasks()
        renderTasks()
    }

    private func createTaskCard(_ task: TaskItem, index: Int) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10

        let bgAlpha: CGFloat = task.status == .done ? 0.4 : 0.8
        card.layer?.backgroundColor = NSColor(red: 0.14, green: 0.14, blue: 0.15, alpha: bgAlpha).cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = (task.status == .flagged
            ? NSColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 0.5)
            : NSColor(white: 0.2, alpha: 0.5)).cgColor

        card.translatesAutoresizingMaskIntoConstraints = false
        card.heightAnchor.constraint(greaterThanOrEqualToConstant: 54).isActive = true

        // Priority badge
        let badge = NSTextField(labelWithString: task.priority.label)
        badge.font = .monospacedSystemFont(ofSize: 8, weight: .bold)
        badge.textColor = task.priority.color
        badge.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(badge)

        // Agent name
        let agentLabel = NSTextField(labelWithString: task.agent.uppercased())
        agentLabel.font = .monospacedSystemFont(ofSize: 9, weight: .bold)
        agentLabel.textColor = agentColor(task.agent)
        agentLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(agentLabel)

        // Task text
        let taskLabel = NSTextField(wrappingLabelWithString: task.task)
        taskLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        taskLabel.textColor = task.status == .done ? NSColor(white: 0.45, alpha: 1.0) : NSColor(white: 0.85, alpha: 1.0)
        taskLabel.maximumNumberOfLines = 3
        taskLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(taskLabel)

        // Status indicator
        let statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.layer?.backgroundColor = statusColor(task.status).cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(statusDot)

        // Status button (cycle through states)
        let statusBtn = NSButton(title: statusLabel(task.status), target: self, action: #selector(cycleStatus(_:)))
        statusBtn.bezelStyle = .recessed
        statusBtn.font = .monospacedSystemFont(ofSize: 9, weight: .medium)
        statusBtn.contentTintColor = statusColor(task.status)
        statusBtn.tag = index
        statusBtn.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(statusBtn)

        // Delete button
        let deleteBtn = NSButton(title: "×", target: self, action: #selector(deleteTask(_:)))
        deleteBtn.bezelStyle = .recessed
        deleteBtn.font = .systemFont(ofSize: 14, weight: .medium)
        deleteBtn.contentTintColor = NSColor(white: 0.4, alpha: 1.0)
        deleteBtn.tag = index
        deleteBtn.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(deleteBtn)

        NSLayoutConstraint.activate([
            badge.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            badge.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),

            agentLabel.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 8),
            agentLabel.centerYAnchor.constraint(equalTo: badge.centerYAnchor),

            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),
            statusDot.trailingAnchor.constraint(equalTo: statusBtn.leadingAnchor, constant: -4),
            statusDot.centerYAnchor.constraint(equalTo: badge.centerYAnchor),

            statusBtn.trailingAnchor.constraint(equalTo: deleteBtn.leadingAnchor, constant: -4),
            statusBtn.centerYAnchor.constraint(equalTo: badge.centerYAnchor),

            deleteBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            deleteBtn.centerYAnchor.constraint(equalTo: badge.centerYAnchor),

            taskLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            taskLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            taskLabel.topAnchor.constraint(equalTo: badge.bottomAnchor, constant: 4),
            taskLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
        ])

        return card
    }

    // MARK: - Actions

    @objc private func cycleStatus(_ sender: NSButton) {
        let idx = sender.tag
        guard idx < tasks.count else { return }
        switch tasks[idx].status {
        case .assigned:   tasks[idx].status = .inProgress
        case .inProgress: tasks[idx].status = .done
        case .done:       tasks[idx].status = .assigned
        case .flagged:    tasks[idx].status = .assigned
        }
        saveTasks()
        renderTasks()
    }

    @objc private func deleteTask(_ sender: NSButton) {
        let idx = sender.tag
        guard idx < tasks.count else { return }
        tasks.remove(at: idx)
        saveTasks()
        renderTasks()
    }

    @objc private func addTask() {
        let alert = NSAlert()
        alert.messageText = "New Task"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 100))

        let agentPopup = NSPopUpButton(frame: NSRect(x: 0, y: 70, width: 320, height: 25))
        agentPopup.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        for name in ["Clawrence", "Minuel", "Clawrice", "MacGyver", "Clawdia", "Jensen"] {
            agentPopup.addItem(withTitle: name)
        }
        container.addSubview(agentPopup)

        let taskField = NSTextField(frame: NSRect(x: 0, y: 35, width: 320, height: 25))
        taskField.placeholderString = "Task description..."
        taskField.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        container.addSubview(taskField)

        let priorityPopup = NSPopUpButton(frame: NSRect(x: 0, y: 5, width: 320, height: 25))
        priorityPopup.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        for p in ["Critical", "High", "Medium", "Low"] {
            priorityPopup.addItem(withTitle: p)
        }
        priorityPopup.selectItem(at: 2) // default Medium
        container.addSubview(priorityPopup)

        alert.accessoryView = container
        alert.window.initialFirstResponder = taskField

        let response = alert.runModal()
        if response == .alertFirstButtonReturn, !taskField.stringValue.isEmpty {
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let priority = TaskItem.Priority(rawValue: priorityPopup.indexOfSelectedItem) ?? .medium
            let newTask = TaskItem(
                agent: agentPopup.titleOfSelectedItem ?? "Clawrence",
                task: taskField.stringValue,
                status: .assigned,
                priority: priority,
                date: dateFormatter.string(from: Date())
            )
            tasks.append(newTask)
            tasks.sort { $0.priority < $1.priority }
            saveTasks()
            renderTasks()
        }
    }

    // MARK: - Helpers

    private func agentColor(_ name: String) -> NSColor {
        switch name.lowercased() {
        case "clawrence": return NSColor(white: 0.75, alpha: 1.0)
        case "minuel":    return NSColor(red: 0.4, green: 0.65, blue: 1.0, alpha: 1.0)
        case "clawrice":  return NSColor(red: 0.72, green: 0.45, blue: 1.0, alpha: 1.0)
        case "macgyver":  return NSColor(red: 0.3, green: 0.9, blue: 0.4, alpha: 1.0)
        case "clawdia":   return NSColor(red: 1.0, green: 0.4, blue: 0.65, alpha: 1.0)
        case "jensen":    return NSColor(red: 1.0, green: 0.3, blue: 0.3, alpha: 1.0)
        default:          return NSColor(white: 0.6, alpha: 1.0)
        }
    }

    private func statusColor(_ status: TaskItem.Status) -> NSColor {
        switch status {
        case .assigned:   return NSColor(white: 0.5, alpha: 1.0)
        case .inProgress: return NSColor(red: 1.0, green: 0.7, blue: 0.2, alpha: 1.0)
        case .done:       return NSColor(red: 0.3, green: 0.8, blue: 0.3, alpha: 1.0)
        case .flagged:    return NSColor(red: 1.0, green: 0.25, blue: 0.25, alpha: 1.0)
        }
    }

    private func statusLabel(_ status: TaskItem.Status) -> String {
        switch status {
        case .assigned:   return "TODO"
        case .inProgress: return "IN PROG"
        case .done:       return "DONE"
        case .flagged:    return "FLAGGED"
        }
    }
}

private class TaskBoardFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
