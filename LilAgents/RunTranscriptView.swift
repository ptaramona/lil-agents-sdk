import AppKit

// MARK: - Transcript Models

private struct TranscriptRun {
    let runId: String
    let agent: String
    let status: String
    let started: String
    let ended: String
    let summary: String
    let entries: Int

    var isActive: Bool { status == "active" }
}

private struct TranscriptEntry {
    let timestamp: String
    let type: String
    let content: String
}

// MARK: - Run Transcript View

class RunTranscriptView: NSView {
    private let theme: PopoverTheme
    private let agents = ["clawrence", "minuel", "clawrice", "macgyver", "clawdia", "jensen"]

    // UI elements
    private let agentSelector = NSPopUpButton()
    private let splitContainer = NSView()
    private let runListStack = NSStackView()
    private let transcriptStack = NSStackView()
    private let liveIndicator = NSView()
    private let liveLabel = NSTextField(labelWithString: "LIVE")

    // State
    private var selectedAgent = "macgyver"
    private var runs: [TranscriptRun] = []
    private var selectedRun: TranscriptRun?
    private var transcriptEntries: [TranscriptEntry] = []
    private var isLoading = false
    private var refreshTimer: Timer?
    private var transcriptScrollView: NSScrollView!

    private static let transcriptScript: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/.claude/scripts/run-transcript.sh"
    }()

    // MARK: - Init

    init(frame: NSRect, theme: PopoverTheme) {
        self.theme = theme
        super.init(frame: frame)
        setupViews()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    deinit {
        refreshTimer?.invalidate()
    }

    // MARK: - Public

    func reload() {
        guard !isLoading else { return }
        isLoading = true
        renderRunList()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let fetchedRuns = self.fetchRuns(agent: self.selectedAgent)

            DispatchQueue.main.async {
                self.runs = fetchedRuns
                self.isLoading = false
                self.renderRunList()

                // Auto-select first run if none selected
                if self.selectedRun == nil, let first = fetchedRuns.first {
                    self.selectRun(first)
                }

                self.updateRefreshTimer()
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

        let headerLabel = NSTextField(labelWithString: "RUN TRANSCRIPTS")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        // Agent selector
        agentSelector.removeAllItems()
        agentSelector.addItems(withTitles: agents)
        agentSelector.selectItem(withTitle: selectedAgent)
        agentSelector.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        agentSelector.target = self
        agentSelector.action = #selector(agentChanged)
        agentSelector.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(agentSelector)

        let refreshButton = NSButton(title: "", target: self, action: #selector(refreshTapped))
        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")
        refreshButton.imagePosition = .imageOnly
        refreshButton.isBordered = false
        refreshButton.contentTintColor = theme.accentColor
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(refreshButton)

        // Live indicator (pulsing green dot)
        liveIndicator.wantsLayer = true
        liveIndicator.layer?.cornerRadius = 4
        liveIndicator.layer?.backgroundColor = NSColor(red: 0.2, green: 0.8, blue: 0.3, alpha: 1.0).cgColor
        liveIndicator.translatesAutoresizingMaskIntoConstraints = false
        liveIndicator.isHidden = true
        headerBar.addSubview(liveIndicator)

        liveLabel.font = NSFont.systemFont(ofSize: 8, weight: .bold)
        liveLabel.textColor = NSColor(red: 0.2, green: 0.8, blue: 0.3, alpha: 1.0)
        liveLabel.translatesAutoresizingMaskIntoConstraints = false
        liveLabel.isHidden = true
        headerBar.addSubview(liveLabel)

        // Split: left = run list, right = transcript
        splitContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(splitContainer)

        // Left panel: run list
        let runListScroll = NSScrollView()
        runListScroll.translatesAutoresizingMaskIntoConstraints = false
        runListScroll.hasVerticalScroller = true
        runListScroll.scrollerStyle = .overlay
        runListScroll.drawsBackground = false
        splitContainer.addSubview(runListScroll)

        runListStack.orientation = .vertical
        runListStack.spacing = 4
        runListStack.alignment = .leading
        runListStack.translatesAutoresizingMaskIntoConstraints = false

        let runListClip = TranscriptFlippedClip()
        runListClip.drawsBackground = false
        runListClip.documentView = runListStack
        runListScroll.contentView = runListClip

        // Separator line
        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = theme.separatorColor.cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        splitContainer.addSubview(separator)

        // Right panel: transcript content
        transcriptScrollView = NSScrollView()
        transcriptScrollView.translatesAutoresizingMaskIntoConstraints = false
        transcriptScrollView.hasVerticalScroller = true
        transcriptScrollView.scrollerStyle = .overlay
        transcriptScrollView.drawsBackground = false
        splitContainer.addSubview(transcriptScrollView)

        transcriptStack.orientation = .vertical
        transcriptStack.spacing = 4
        transcriptStack.alignment = .leading
        transcriptStack.translatesAutoresizingMaskIntoConstraints = false

        let transcriptClip = TranscriptFlippedClip()
        transcriptClip.drawsBackground = false
        transcriptClip.documentView = transcriptStack
        transcriptScrollView.contentView = transcriptClip

        NSLayoutConstraint.activate([
            // Header
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 28),

            headerLabel.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 12),
            headerLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            agentSelector.leadingAnchor.constraint(equalTo: headerLabel.trailingAnchor, constant: 8),
            agentSelector.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            agentSelector.widthAnchor.constraint(equalToConstant: 100),

            liveIndicator.widthAnchor.constraint(equalToConstant: 8),
            liveIndicator.heightAnchor.constraint(equalToConstant: 8),
            liveIndicator.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            liveIndicator.leadingAnchor.constraint(equalTo: agentSelector.trailingAnchor, constant: 8),

            liveLabel.leadingAnchor.constraint(equalTo: liveIndicator.trailingAnchor, constant: 3),
            liveLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            refreshButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -8),
            refreshButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 20),
            refreshButton.heightAnchor.constraint(equalToConstant: 20),

            // Split container
            splitContainer.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 4),
            splitContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            splitContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            splitContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

            // Run list (left side, 35% width)
            runListScroll.topAnchor.constraint(equalTo: splitContainer.topAnchor),
            runListScroll.leadingAnchor.constraint(equalTo: splitContainer.leadingAnchor, constant: 4),
            runListScroll.bottomAnchor.constraint(equalTo: splitContainer.bottomAnchor),
            runListScroll.widthAnchor.constraint(equalTo: splitContainer.widthAnchor, multiplier: 0.35),

            runListStack.leadingAnchor.constraint(equalTo: runListScroll.leadingAnchor),
            runListStack.trailingAnchor.constraint(equalTo: runListScroll.trailingAnchor),

            // Separator
            separator.topAnchor.constraint(equalTo: splitContainer.topAnchor, constant: 4),
            separator.bottomAnchor.constraint(equalTo: splitContainer.bottomAnchor, constant: -4),
            separator.leadingAnchor.constraint(equalTo: runListScroll.trailingAnchor, constant: 2),
            separator.widthAnchor.constraint(equalToConstant: 1),

            // Transcript (right side)
            transcriptScrollView.topAnchor.constraint(equalTo: splitContainer.topAnchor),
            transcriptScrollView.leadingAnchor.constraint(equalTo: separator.trailingAnchor, constant: 4),
            transcriptScrollView.trailingAnchor.constraint(equalTo: splitContainer.trailingAnchor, constant: -4),
            transcriptScrollView.bottomAnchor.constraint(equalTo: splitContainer.bottomAnchor),

            transcriptStack.leadingAnchor.constraint(equalTo: transcriptScrollView.leadingAnchor),
            transcriptStack.trailingAnchor.constraint(equalTo: transcriptScrollView.trailingAnchor),
        ])
    }

    // MARK: - Actions

    @objc private func agentChanged() {
        selectedAgent = agentSelector.titleOfSelectedItem ?? "macgyver"
        selectedRun = nil
        transcriptEntries = []
        renderTranscript()
        reload()
    }

    @objc private func refreshTapped() {
        reload()
    }

    // MARK: - Rendering: Run List

    private func renderRunList() {
        runListStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if isLoading && runs.isEmpty {
            let label = NSTextField(labelWithString: "Loading...")
            label.font = NSFont.systemFont(ofSize: 10, weight: .regular)
            label.textColor = theme.textDim
            label.translatesAutoresizingMaskIntoConstraints = false
            runListStack.addArrangedSubview(label)
            return
        }

        if runs.isEmpty {
            let label = NSTextField(labelWithString: "No runs found")
            label.font = NSFont.systemFont(ofSize: 10, weight: .regular)
            label.textColor = theme.textDim
            label.translatesAutoresizingMaskIntoConstraints = false
            runListStack.addArrangedSubview(label)
            return
        }

        for run in runs {
            let row = makeRunRow(run)
            runListStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: runListStack.widthAnchor, constant: -4).isActive = true
        }
    }

    private func makeRunRow(_ run: TranscriptRun) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 6

        let isSelected = selectedRun?.runId == run.runId
        container.layer?.backgroundColor = isSelected
            ? theme.accentColor.withAlphaComponent(0.15).cgColor
            : theme.inputBg.cgColor
        container.translatesAutoresizingMaskIntoConstraints = false

        // Status dot
        let statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.layer?.backgroundColor = run.isActive
            ? NSColor(red: 0.2, green: 0.8, blue: 0.3, alpha: 1.0).cgColor
            : theme.textDim.withAlphaComponent(0.4).cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(statusDot)

        // Run ID
        let idLabel = NSTextField(labelWithString: run.runId)
        idLabel.font = NSFont.monospacedSystemFont(ofSize: 8, weight: .medium)
        idLabel.textColor = isSelected ? theme.accentColor : theme.textPrimary
        idLabel.lineBreakMode = .byTruncatingTail
        idLabel.maximumNumberOfLines = 1
        idLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(idLabel)

        // Time
        let timeStr = relativeTime(run.started)
        let timeLabel = NSTextField(labelWithString: timeStr)
        timeLabel.font = NSFont.systemFont(ofSize: 8, weight: .regular)
        timeLabel.textColor = theme.textDim
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(timeLabel)

        // Summary preview
        let summaryText = run.summary.isEmpty ? "\(run.entries) entries" : run.summary
        let summaryLabel = NSTextField(labelWithString: summaryText)
        summaryLabel.font = NSFont.systemFont(ofSize: 9, weight: .regular)
        summaryLabel.textColor = theme.textDim
        summaryLabel.lineBreakMode = .byTruncatingTail
        summaryLabel.maximumNumberOfLines = 1
        summaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(summaryLabel)

        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: 44),

            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),
            statusDot.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            statusDot.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),

            idLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 4),
            idLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            idLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -4),

            timeLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            timeLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),

            summaryLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
            summaryLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            summaryLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
        ])

        // Click gesture
        let click = NSClickGestureRecognizer(target: self, action: #selector(runRowClicked(_:)))
        container.addGestureRecognizer(click)
        container.toolTip = run.runId

        return container
    }

    @objc private func runRowClicked(_ gesture: NSClickGestureRecognizer) {
        guard let view = gesture.view, let runId = view.toolTip else { return }
        if let run = runs.first(where: { $0.runId == runId }) {
            selectRun(run)
        }
    }

    private func selectRun(_ run: TranscriptRun) {
        selectedRun = run
        renderRunList()
        updateLiveIndicator()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let entries = self.fetchTranscript(agent: run.agent, runId: run.runId)

            DispatchQueue.main.async {
                self.transcriptEntries = entries
                self.renderTranscript()
                self.scrollToBottom()
            }
        }
    }

    // MARK: - Rendering: Transcript

    private func renderTranscript() {
        transcriptStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if transcriptEntries.isEmpty {
            let label = NSTextField(labelWithString: selectedRun == nil ? "Select a run" : "No entries")
            label.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            label.textColor = theme.textDim
            label.translatesAutoresizingMaskIntoConstraints = false
            transcriptStack.addArrangedSubview(label)
            return
        }

        for entry in transcriptEntries {
            let entryView = makeEntryView(entry)
            transcriptStack.addArrangedSubview(entryView)
            entryView.widthAnchor.constraint(equalTo: transcriptStack.widthAnchor, constant: -4).isActive = true
        }
    }

    private func makeEntryView(_ entry: TranscriptEntry) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.translatesAutoresizingMaskIntoConstraints = false

        let ts = String(entry.timestamp.prefix(19))

        switch entry.type {
        case "system":
            // Gray italic
            container.layer?.cornerRadius = 4
            container.layer?.backgroundColor = theme.separatorColor.withAlphaComponent(0.15).cgColor

            let text = NSTextField(labelWithString: "\(ts)  \(entry.content)")
            text.font = NSFont.systemFont(ofSize: 9, weight: .regular)
            text.textColor = theme.textDim
            let italicDescriptor = text.font!.fontDescriptor.withSymbolicTraits(.italic)
            text.font = NSFont(descriptor: italicDescriptor, size: 9)
            text.lineBreakMode = .byWordWrapping
            text.maximumNumberOfLines = 0
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            text.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(text)

            NSLayoutConstraint.activate([
                text.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
                text.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
                text.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
                text.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
            ])

        case "error":
            // Red text
            container.layer?.cornerRadius = 6
            container.layer?.backgroundColor = theme.errorColor.withAlphaComponent(0.08).cgColor
            container.layer?.borderColor = theme.errorColor.withAlphaComponent(0.3).cgColor
            container.layer?.borderWidth = 0.5

            let text = NSTextField(labelWithString: "\(ts)  [ERROR] \(entry.content)")
            text.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
            text.textColor = theme.errorColor
            text.lineBreakMode = .byWordWrapping
            text.maximumNumberOfLines = 0
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            text.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(text)

            NSLayoutConstraint.activate([
                text.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
                text.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
                text.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
                text.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
            ])

        case "tool_use":
            // Dimmed with tool icon prefix
            let text = NSTextField(labelWithString: "\(ts)  \u{1F527} \(entry.content)")
            text.font = NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
            text.textColor = theme.textDim
            text.lineBreakMode = .byWordWrapping
            text.maximumNumberOfLines = 0
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            text.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(text)

            NSLayoutConstraint.activate([
                text.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
                text.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
                text.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
                text.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2),
            ])

        case "tool_result":
            // Indented result
            container.layer?.cornerRadius = 4
            container.layer?.backgroundColor = theme.inputBg.withAlphaComponent(0.5).cgColor

            let text = NSTextField(labelWithString: entry.content)
            text.font = NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
            text.textColor = theme.textDim.withAlphaComponent(0.8)
            text.lineBreakMode = .byWordWrapping
            text.maximumNumberOfLines = 0
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            text.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(text)

            NSLayoutConstraint.activate([
                text.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
                text.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
                text.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
                text.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
            ])

        default:
            // Normal message bubble
            container.layer?.cornerRadius = 10
            container.layer?.backgroundColor = theme.bubbleBg.cgColor
            container.layer?.borderColor = theme.bubbleBorder.cgColor
            container.layer?.borderWidth = 0.5

            let tsLabel = NSTextField(labelWithString: ts)
            tsLabel.font = NSFont.monospacedSystemFont(ofSize: 8, weight: .regular)
            tsLabel.textColor = theme.textDim
            tsLabel.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(tsLabel)

            let text = NSTextField(labelWithString: entry.content)
            text.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            text.textColor = theme.textPrimary
            text.lineBreakMode = .byWordWrapping
            text.maximumNumberOfLines = 0
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            text.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(text)

            NSLayoutConstraint.activate([
                tsLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
                tsLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),

                text.topAnchor.constraint(equalTo: tsLabel.bottomAnchor, constant: 2),
                text.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
                text.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
                text.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
            ])
        }

        return container
    }

    // MARK: - Live Indicator & Timer

    private func updateLiveIndicator() {
        let hasActive = selectedRun?.isActive == true
        liveIndicator.isHidden = !hasActive
        liveLabel.isHidden = !hasActive

        if hasActive {
            startPulse()
        } else {
            liveIndicator.layer?.removeAllAnimations()
        }
    }

    private func startPulse() {
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1.0
        pulse.toValue = 0.3
        pulse.duration = 0.8
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        liveIndicator.layer?.add(pulse, forKey: "pulse")
    }

    private func updateRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = nil

        let hasActive = runs.contains(where: { $0.isActive })
        if hasActive {
            refreshTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                // Refresh current transcript if active
                if let run = self.selectedRun, run.isActive {
                    DispatchQueue.global(qos: .userInitiated).async {
                        let entries = self.fetchTranscript(agent: run.agent, runId: run.runId)
                        DispatchQueue.main.async {
                            if entries.count != self.transcriptEntries.count {
                                self.transcriptEntries = entries
                                self.renderTranscript()
                                self.scrollToBottom()
                            }
                        }
                    }
                }
                // Also refresh run list
                DispatchQueue.global(qos: .userInitiated).async {
                    let fetchedRuns = self.fetchRuns(agent: self.selectedAgent)
                    DispatchQueue.main.async {
                        self.runs = fetchedRuns
                        self.renderRunList()
                        self.updateLiveIndicator()
                    }
                }
            }
        }
    }

    private func scrollToBottom() {
        guard let docView = transcriptScrollView.documentView else { return }
        let maxY = docView.frame.maxY - transcriptScrollView.contentView.bounds.height
        if maxY > 0 {
            transcriptScrollView.contentView.scroll(to: NSPoint(x: 0, y: maxY))
            transcriptScrollView.reflectScrolledClipView(transcriptScrollView.contentView)
        }
    }

    // MARK: - Data Fetching

    private func fetchRuns(agent: String) -> [TranscriptRun] {
        guard let output = runScript(args: ["list", agent, "--limit", "20"]) else { return [] }
        return parseRuns(from: output)
    }

    private func fetchTranscript(agent: String, runId: String) -> [TranscriptEntry] {
        guard let output = runScript(args: ["get", agent, runId]) else { return [] }
        return parseEntries(from: output)
    }

    private func runScript(args: [String]) -> String? {
        let script = Self.transcriptScript
        guard FileManager.default.fileExists(atPath: script) else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script] + args

        var env = ProcessInfo.processInfo.environment
        let extraPaths = ["/usr/local/bin", "/opt/homebrew/bin", "/usr/bin"]
        let currentPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = (extraPaths + [currentPath]).joined(separator: ":")
        process.environment = env

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return nil
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }

    private func parseRuns(from json: String) -> [TranscriptRun] {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let runsArray = obj["runs"] as? [[String: Any]] else {
            return []
        }

        return runsArray.map { r in
            TranscriptRun(
                runId: r["run_id"] as? String ?? "",
                agent: r["agent"] as? String ?? "",
                status: r["status"] as? String ?? "unknown",
                started: r["started"] as? String ?? "",
                ended: r["ended"] as? String ?? "",
                summary: r["summary"] as? String ?? "",
                entries: r["entries"] as? Int ?? 0
            )
        }
    }

    private func parseEntries(from json: String) -> [TranscriptEntry] {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entriesArray = obj["entries"] as? [[String: Any]] else {
            return []
        }

        return entriesArray.map { e in
            TranscriptEntry(
                timestamp: e["timestamp"] as? String ?? "",
                type: e["type"] as? String ?? "text",
                content: e["content"] as? String ?? ""
            )
        }
    }

    // MARK: - Time Formatting

    private func relativeTime(_ dateString: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        formatter.timeZone = TimeZone(identifier: "UTC")
        guard let date = formatter.date(from: dateString) else { return dateString.prefix(10).description }

        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return "just now" }
        if interval < 3600 { return "\(Int(interval / 60))m ago" }
        if interval < 86400 { return "\(Int(interval / 3600))h ago" }
        if interval < 604800 { return "\(Int(interval / 86400))d ago" }
        return "\(Int(interval / 604800))w ago"
    }
}

// MARK: - Flipped Clip View

private class TranscriptFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
