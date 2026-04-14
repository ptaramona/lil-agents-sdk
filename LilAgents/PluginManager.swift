import AppKit

// MARK: - Plugin Architecture
// Extensible plugin system for the Command Center.
// Plugins are JSON files in ~/.claude/plugins/ that register commands,
// panels, and actions. Each plugin can be enabled/disabled at runtime.

// MARK: - Plugin Model

struct PluginDefinition: Codable {
    let id: String
    let name: String
    let description: String
    let version: String
    let author: String?
    let icon: String?                    // SF Symbol name
    let commands: [PluginCommand]?       // Command palette entries
    let actions: [PluginAction]?         // Shell actions
    let schedule: PluginSchedule?        // Recurring actions

    struct PluginCommand: Codable {
        let id: String
        let title: String
        let subtitle: String?
        let icon: String?
        let category: String?
        let action: String              // "shell:<script>" or "open:<url>" or "panel:<name>"
    }

    struct PluginAction: Codable {
        let id: String
        let trigger: String             // "on_start", "on_message", "on_idle", "manual"
        let script: String              // Shell command to execute
        let timeout: Int?               // Max seconds
    }

    struct PluginSchedule: Codable {
        let interval: Int               // Seconds between runs
        let script: String
    }
}

// MARK: - Plugin Runtime State

class PluginInstance {
    let definition: PluginDefinition
    var isEnabled: Bool
    private var scheduleTimer: DispatchSourceTimer?

    init(definition: PluginDefinition, isEnabled: Bool = true) {
        self.definition = definition
        self.isEnabled = isEnabled
    }

    func startSchedule() {
        guard isEnabled, let schedule = definition.schedule else { return }
        stopSchedule()

        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + .seconds(schedule.interval), repeating: .seconds(schedule.interval))
        timer.setEventHandler { [weak self] in
            self?.runScript(schedule.script)
        }
        timer.resume()
        scheduleTimer = timer
    }

    func stopSchedule() {
        scheduleTimer?.cancel()
        scheduleTimer = nil
    }

    func runScript(_ script: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", script]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
    }
}

// MARK: - Plugin Manager (Singleton)

class PluginManager {
    static let shared = PluginManager()

    private(set) var plugins: [String: PluginInstance] = [:]
    private let pluginDir: URL
    private let stateFile: URL

    var onPluginsChanged: (() -> Void)?

    private init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        pluginDir = home.appendingPathComponent(".claude/plugins")
        stateFile = pluginDir.appendingPathComponent(".plugin-state.json")
        ensureDirectory()
        loadPlugins()
    }

    // MARK: - Directory Setup

    private func ensureDirectory() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: pluginDir.path) {
            try? fm.createDirectory(at: pluginDir, withIntermediateDirectories: true)
        }
    }

    // MARK: - Load Plugins

    func loadPlugins() {
        let fm = FileManager.default
        plugins.removeAll()

        // Load enabled/disabled state
        let enabledState = loadState()

        guard let files = try? fm.contentsOfDirectory(at: pluginDir, includingPropertiesForKeys: nil) else { return }

        for file in files where file.pathExtension == "json" && !file.lastPathComponent.hasPrefix(".") {
            guard let data = try? Data(contentsOf: file),
                  let def = try? JSONDecoder().decode(PluginDefinition.self, from: data) else { continue }

            let enabled = enabledState[def.id] ?? true
            let instance = PluginInstance(definition: def, isEnabled: enabled)
            plugins[def.id] = instance

            if enabled {
                // Run on_start actions
                if let actions = def.actions {
                    for action in actions where action.trigger == "on_start" {
                        instance.runScript(action.script)
                    }
                }
                instance.startSchedule()
            }
        }

        onPluginsChanged?()
    }

    // MARK: - Enable / Disable

    func setEnabled(_ pluginId: String, enabled: Bool) {
        guard let instance = plugins[pluginId] else { return }
        instance.isEnabled = enabled

        if enabled {
            instance.startSchedule()
        } else {
            instance.stopSchedule()
        }

        saveState()
        onPluginsChanged?()
    }

    // MARK: - Command Palette Integration

    func commandPaletteEntries() -> [CommandPaletteView.Command] {
        var cmds: [CommandPaletteView.Command] = []

        for (_, instance) in plugins where instance.isEnabled {
            guard let commands = instance.definition.commands else { continue }

            for cmd in commands {
                let action = cmd.action
                cmds.append(CommandPaletteView.Command(
                    id: "plugin-\(instance.definition.id)-\(cmd.id)",
                    icon: cmd.icon ?? instance.definition.icon ?? "puzzlepiece.extension",
                    title: cmd.title,
                    subtitle: cmd.subtitle ?? instance.definition.name,
                    category: cmd.category ?? "Plugin",
                    action: {
                        PluginManager.executeAction(action)
                    }
                ))
            }
        }

        return cmds
    }

    // MARK: - Action Execution

    static func executeAction(_ action: String) {
        if action.hasPrefix("shell:") {
            let script = String(action.dropFirst(6))
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = ["-c", script]
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            try? process.run()
        } else if action.hasPrefix("open:") {
            let urlStr = String(action.dropFirst(5))
            if let url = URL(string: urlStr) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    // MARK: - State Persistence

    private func loadState() -> [String: Bool] {
        guard let data = try? Data(contentsOf: stateFile),
              let state = try? JSONDecoder().decode([String: Bool].self, from: data) else { return [:] }
        return state
    }

    private func saveState() {
        var state: [String: Bool] = [:]
        for (id, instance) in plugins {
            state[id] = instance.isEnabled
        }
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: stateFile)
        }
    }

    // MARK: - Install Example Plugin

    func installExamplePlugins() {
        let fm = FileManager.default

        // Only install if no plugins exist yet
        let existing = (try? fm.contentsOfDirectory(at: pluginDir, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasPrefix(".") } ?? []
        guard existing.isEmpty else { return }

        let healthCheck = PluginDefinition(
            id: "agent-health-check",
            name: "Agent Health Check",
            description: "Monitors agent heartbeat files and alerts on stale agents",
            version: "1.0",
            author: "System",
            icon: "heart.text.square",
            commands: [
                PluginDefinition.PluginCommand(
                    id: "check-health",
                    title: "Check Agent Health",
                    subtitle: "Run health check now",
                    icon: "heart.text.square",
                    category: "Plugin",
                    action: "shell:~/.claude/scripts/agent-regression-test.sh health"
                )
            ],
            actions: [
                PluginDefinition.PluginAction(
                    id: "startup-check",
                    trigger: "on_start",
                    script: "echo 'Health check plugin loaded' >> /tmp/lil-agents-plugins.log",
                    timeout: 10
                )
            ],
            schedule: nil
        )

        let jiraSync = PluginDefinition(
            id: "jira-sync",
            name: "Jira Sync",
            description: "Periodically syncs Jira ticket status",
            version: "1.0",
            author: "System",
            icon: "ticket.fill",
            commands: [
                PluginDefinition.PluginCommand(
                    id: "sync-now",
                    title: "Sync Jira Now",
                    subtitle: "Force sync tickets",
                    icon: "arrow.clockwise",
                    category: "Plugin",
                    action: "shell:~/.claude/scripts/jira.sh my-tickets clawrence"
                )
            ],
            actions: nil,
            schedule: PluginDefinition.PluginSchedule(
                interval: 300,
                script: "~/.claude/scripts/jira.sh my-tickets clawrence > /dev/null 2>&1"
            )
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        if let data = try? encoder.encode(healthCheck) {
            try? data.write(to: pluginDir.appendingPathComponent("agent-health-check.json"))
        }
        if let data = try? encoder.encode(jiraSync) {
            try? data.write(to: pluginDir.appendingPathComponent("jira-sync.json"))
        }

        loadPlugins()
    }
}

// MARK: - Plugin Manager View

class PluginManagerView: NSView {
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stack = NSStackView()

    init(frame: NSRect, theme: PopoverTheme) {
        self.theme = theme
        super.init(frame: frame)
        setupViews()
        reload()

        PluginManager.shared.onPluginsChanged = { [weak self] in
            DispatchQueue.main.async { self?.reload() }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    func reload() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        renderPlugins()
    }

    // MARK: - Setup

    private func setupViews() {
        wantsLayer = true

        // Header
        let header = NSView()
        header.wantsLayer = true
        header.layer?.backgroundColor = theme.inputBg.cgColor
        header.translatesAutoresizingMaskIntoConstraints = false
        addSubview(header)

        let titleLabel = NSTextField(labelWithString: "PLUGINS")
        titleLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        titleLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)

        let countLabel = NSTextField(labelWithString: "")
        countLabel.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        countLabel.textColor = theme.textDim
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.identifier = NSUserInterfaceItemIdentifier("pluginCount")
        header.addSubview(countLabel)

        let reloadBtn = NSButton(title: "", target: self, action: #selector(reloadPlugins))
        reloadBtn.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Reload")
        reloadBtn.imagePosition = .imageOnly
        reloadBtn.isBordered = false
        reloadBtn.contentTintColor = theme.accentColor
        reloadBtn.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(reloadBtn)

        // Scroll
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        addSubview(scrollView)

        stack.orientation = .vertical
        stack.spacing = 6
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false

        let clip = PluginFlippedClip()
        clip.drawsBackground = false
        clip.documentView = stack
        scrollView.contentView = clip

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 32),

            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 12),
            titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            countLabel.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 8),
            countLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            reloadBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -8),
            reloadBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            reloadBtn.widthAnchor.constraint(equalToConstant: 20),
            reloadBtn.heightAnchor.constraint(equalToConstant: 20),

            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stack.widthAnchor.constraint(equalTo: scrollView.widthAnchor),
        ])
    }

    // MARK: - Render

    private func renderPlugins() {
        let plugins = PluginManager.shared.plugins.values.sorted { $0.definition.name < $1.definition.name }

        // Update count
        if let countLabel = subviews.first?.subviews.first(where: { $0.identifier?.rawValue == "pluginCount" }) as? NSTextField {
            let enabled = plugins.filter { $0.isEnabled }.count
            countLabel.stringValue = "\(enabled)/\(plugins.count) active"
        }

        if plugins.isEmpty {
            let emptyLabel = NSTextField(labelWithString: "No plugins installed.\nAdd .json files to ~/.claude/plugins/")
            emptyLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            emptyLabel.textColor = theme.textDim
            emptyLabel.alignment = .center
            emptyLabel.maximumNumberOfLines = 3
            emptyLabel.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(emptyLabel)

            // Install examples button
            let installBtn = NSButton(title: "Install Example Plugins", target: self, action: #selector(installExamples))
            installBtn.font = NSFont.systemFont(ofSize: 11, weight: .medium)
            installBtn.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(installBtn)
            return
        }

        for plugin in plugins {
            let card = makePluginCard(plugin)
            stack.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -16).isActive = true
        }
    }

    private func makePluginCard(_ plugin: PluginInstance) -> NSView {
        let def = plugin.definition
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = (plugin.isEnabled ? theme.inputBg : NSColor(white: 0.95, alpha: 0.3)).cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor(white: 0.8, alpha: 0.5).cgColor
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.translatesAutoresizingMaskIntoConstraints = false

        // Icon
        let iconView = NSImageView()
        iconView.image = NSImage(systemSymbolName: def.icon ?? "puzzlepiece.extension", accessibilityDescription: nil)
        iconView.contentTintColor = plugin.isEnabled ? theme.accentColor : theme.textDim
        iconView.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(iconView)

        // Name
        let nameLabel = NSTextField(labelWithString: def.name)
        nameLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        nameLabel.textColor = plugin.isEnabled ? theme.textPrimary : theme.textDim
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)

        // Version
        let versionLabel = NSTextField(labelWithString: "v\(def.version)")
        versionLabel.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        versionLabel.textColor = theme.textDim
        versionLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(versionLabel)

        // Description
        let descLabel = NSTextField(wrappingLabelWithString: def.description)
        descLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        descLabel.textColor = theme.textDim
        descLabel.maximumNumberOfLines = 2
        descLabel.lineBreakMode = .byTruncatingTail
        descLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        descLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(descLabel)

        // Toggle switch
        let toggle = NSSwitch()
        toggle.state = plugin.isEnabled ? .on : .off
        toggle.target = self
        toggle.action = #selector(pluginToggled(_:))
        toggle.identifier = NSUserInterfaceItemIdentifier(def.id)
        toggle.controlSize = .mini
        toggle.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(toggle)

        // Stats line
        let cmdCount = def.commands?.count ?? 0
        let actionCount = def.actions?.count ?? 0
        let hasSchedule = def.schedule != nil
        var statsText = "\(cmdCount) cmd\(cmdCount == 1 ? "" : "s")"
        if actionCount > 0 { statsText += " · \(actionCount) action\(actionCount == 1 ? "" : "s")" }
        if hasSchedule { statsText += " · scheduled" }

        let statsLabel = NSTextField(labelWithString: statsText)
        statsLabel.font = NSFont.systemFont(ofSize: 9, weight: .regular)
        statsLabel.textColor = theme.textDim.withAlphaComponent(0.7)
        statsLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(statsLabel)

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 72),

            iconView.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            iconView.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            nameLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),

            versionLabel.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 6),
            versionLabel.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),

            toggle.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            toggle.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),

            descLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            descLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
            descLabel.trailingAnchor.constraint(equalTo: toggle.leadingAnchor, constant: -8),

            statsLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            statsLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
        ])

        return card
    }

    // MARK: - Actions

    @objc private func pluginToggled(_ sender: NSSwitch) {
        guard let pluginId = sender.identifier?.rawValue else { return }
        PluginManager.shared.setEnabled(pluginId, enabled: sender.state == .on)
        reload()
    }

    @objc private func reloadPlugins() {
        PluginManager.shared.loadPlugins()
    }

    @objc private func installExamples() {
        PluginManager.shared.installExamplePlugins()
    }
}

// MARK: - Flipped Clip

private class PluginFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
