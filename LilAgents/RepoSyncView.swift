import AppKit

// MARK: - Repo Status Model

private struct RepoStatus {
    let agent: String
    let repo: String
    let url: String
    let branch: String
    let lastCommitHash: String
    let lastCommitMessage: String
    let lastCommitAuthor: String
    let lastCommitTime: String
    let openPRs: Int
    let openIssues: Int
    let lastSync: String
    let recentCommits: [RepoCommit]
}

private struct RepoCommit {
    let hash: String
    let message: String
    let author: String
    let time: String
}

// MARK: - Repo Sync View

class RepoSyncView: NSView {
    private let theme: PopoverTheme
    private let agentName: String
    private let contentStack = NSStackView()
    private var isLoading = false
    private var repoStatus: RepoStatus?

    private static let repoSyncScript: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/.claude/scripts/repo-sync.sh"
    }()

    // MARK: - Init

    init(frame: NSRect, theme: PopoverTheme, agentName: String = "macgyver") {
        self.theme = theme
        self.agentName = agentName
        super.init(frame: frame)
        setupViews()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Public

    func reload() {
        guard !isLoading else { return }
        isLoading = true
        renderContent()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let status = self.fetchStatus()

            DispatchQueue.main.async {
                self.repoStatus = status
                self.isLoading = false
                self.renderContent()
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

        let headerLabel = NSTextField(labelWithString: "REPO SYNC")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        let refreshButton = NSButton(title: "", target: self, action: #selector(refreshTapped))
        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")
        refreshButton.imagePosition = .imageOnly
        refreshButton.isBordered = false
        refreshButton.contentTintColor = theme.accentColor
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(refreshButton)

        // Scroll view for content
        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        addSubview(scrollView)

        contentStack.orientation = .vertical
        contentStack.spacing = 8
        contentStack.alignment = .leading
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        let clip = RepoSyncFlippedClip()
        clip.drawsBackground = false
        clip.documentView = contentStack
        scrollView.contentView = clip

        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 28),

            headerLabel.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 12),
            headerLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            refreshButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -8),
            refreshButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 20),
            refreshButton.heightAnchor.constraint(equalToConstant: 20),

            scrollView.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),

            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    // MARK: - Actions

    @objc private func refreshTapped() {
        reload()
    }

    @objc private func linkRepoTapped() {
        let alert = NSAlert()
        alert.messageText = "Link GitHub Repository"
        alert.informativeText = "Enter the GitHub repository URL for \(agentName):"
        alert.addButton(withTitle: "Link")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        input.placeholderString = "https://github.com/owner/repo"
        alert.accessoryView = input

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            let url = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty else { return }
            performLink(url: url)
        }
    }

    @objc private func unlinkTapped() {
        let alert = NSAlert()
        alert.messageText = "Unlink Repository"
        alert.informativeText = "Remove the repo association for \(agentName)?"
        alert.addButton(withTitle: "Unlink")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            performUnlink()
        }
    }

    @objc private func syncNowTapped() {
        isLoading = true
        renderContent()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            _ = self.runScript(args: ["sync", self.agentName])
            let status = self.fetchStatus()

            DispatchQueue.main.async {
                self.repoStatus = status
                self.isLoading = false
                self.renderContent()
            }
        }
    }

    @objc private func openOnGitHub() {
        guard let url = repoStatus?.url, let nsURL = URL(string: url) else { return }
        NSWorkspace.shared.open(nsURL)
    }

    // MARK: - Rendering

    private func renderContent() {
        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if isLoading {
            let loadingLabel = NSTextField(labelWithString: "Loading...")
            loadingLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            loadingLabel.textColor = theme.textDim
            loadingLabel.translatesAutoresizingMaskIntoConstraints = false
            contentStack.addArrangedSubview(loadingLabel)
            return
        }

        guard let status = repoStatus else {
            renderUnlinkedState()
            return
        }

        renderLinkedState(status)
    }

    private func renderUnlinkedState() {
        let noRepoLabel = NSTextField(labelWithString: "No repo linked")
        noRepoLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        noRepoLabel.textColor = theme.textDim
        noRepoLabel.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(noRepoLabel)

        let linkButton = makeActionButton(title: "Link Repo", action: #selector(linkRepoTapped))
        contentStack.addArrangedSubview(linkButton)
    }

    private func renderLinkedState(_ status: RepoStatus) {
        // Repo name + branch
        let repoLine = NSTextField(labelWithString: "\(status.repo) \u{2022} \(status.branch)")
        repoLine.font = NSFont.systemFont(ofSize: 12, weight: .bold)
        repoLine.textColor = theme.textPrimary
        repoLine.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(repoLine)
        repoLine.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        // Last commit
        let commitLine = NSTextField(labelWithString: "\(status.lastCommitHash) \(status.lastCommitMessage)")
        commitLine.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        commitLine.textColor = theme.textDim
        commitLine.lineBreakMode = .byTruncatingTail
        commitLine.maximumNumberOfLines = 1
        commitLine.translatesAutoresizingMaskIntoConstraints = false
        commitLine.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        contentStack.addArrangedSubview(commitLine)
        commitLine.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        let commitTimeLine = NSTextField(labelWithString: "\(status.lastCommitAuthor) \u{2022} \(relativeTime(status.lastCommitTime))")
        commitTimeLine.font = NSFont.systemFont(ofSize: 9, weight: .regular)
        commitTimeLine.textColor = theme.textDim
        commitTimeLine.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(commitTimeLine)

        // Status badges row
        let badgeRow = NSStackView()
        badgeRow.orientation = .horizontal
        badgeRow.spacing = 8
        badgeRow.translatesAutoresizingMaskIntoConstraints = false

        badgeRow.addArrangedSubview(makeBadge(label: "\(status.openPRs) PRs", color: NSColor(red: 0.55, green: 0.75, blue: 0.95, alpha: 1.0)))
        badgeRow.addArrangedSubview(makeBadge(label: "\(status.openIssues) Issues", color: NSColor(red: 0.95, green: 0.75, blue: 0.3, alpha: 1.0)))

        contentStack.addArrangedSubview(badgeRow)

        // Separator
        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(sep)
        sep.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        // Recent commits header
        let commitsHeader = NSTextField(labelWithString: "RECENT COMMITS")
        commitsHeader.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        commitsHeader.textColor = NSColor(white: 0.45, alpha: 1.0)
        commitsHeader.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(commitsHeader)

        // Recent commits list
        if status.recentCommits.isEmpty {
            let noCommits = NSTextField(labelWithString: "No recent commits")
            noCommits.font = NSFont.systemFont(ofSize: 10, weight: .regular)
            noCommits.textColor = theme.textDim
            noCommits.translatesAutoresizingMaskIntoConstraints = false
            contentStack.addArrangedSubview(noCommits)
        } else {
            for commit in status.recentCommits {
                let commitView = makeCommitRow(commit)
                contentStack.addArrangedSubview(commitView)
                commitView.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
            }
        }

        // Action buttons row
        let sep2 = NSBox()
        sep2.boxType = .separator
        sep2.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(sep2)
        sep2.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        let buttonRow = NSStackView()
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 6
        buttonRow.translatesAutoresizingMaskIntoConstraints = false

        buttonRow.addArrangedSubview(makeActionButton(title: "Open on GitHub", action: #selector(openOnGitHub)))
        buttonRow.addArrangedSubview(makeActionButton(title: "Sync Now", action: #selector(syncNowTapped)))
        buttonRow.addArrangedSubview(makeActionButton(title: "Unlink", action: #selector(unlinkTapped), destructive: true))

        contentStack.addArrangedSubview(buttonRow)
    }

    // MARK: - UI Helpers

    private func makeBadge(label: String, color: NSColor) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 8
        container.layer?.backgroundColor = color.withAlphaComponent(0.15).cgColor
        container.translatesAutoresizingMaskIntoConstraints = false

        let text = NSTextField(labelWithString: label)
        text.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        text.textColor = color
        text.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(text)

        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            text.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            text.topAnchor.constraint(equalTo: container.topAnchor, constant: 3),
            text.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -3),
        ])

        return container
    }

    private func makeCommitRow(_ commit: RepoCommit) -> NSView {
        let row = NSView()
        row.wantsLayer = true
        row.layer?.cornerRadius = 6
        row.layer?.backgroundColor = theme.inputBg.cgColor
        row.translatesAutoresizingMaskIntoConstraints = false

        let hashLabel = NSTextField(labelWithString: commit.hash)
        hashLabel.font = NSFont.monospacedSystemFont(ofSize: 9, weight: .medium)
        hashLabel.textColor = theme.accentColor
        hashLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(hashLabel)

        let msgLabel = NSTextField(labelWithString: commit.message)
        msgLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        msgLabel.textColor = theme.textPrimary
        msgLabel.lineBreakMode = .byTruncatingTail
        msgLabel.maximumNumberOfLines = 1
        msgLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        msgLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(msgLabel)

        let metaLabel = NSTextField(labelWithString: "\(commit.author) \u{2022} \(relativeTime(commit.time))")
        metaLabel.font = NSFont.systemFont(ofSize: 8, weight: .regular)
        metaLabel.textColor = theme.textDim
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(metaLabel)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 42),

            hashLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 4),
            hashLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),

            msgLabel.topAnchor.constraint(equalTo: hashLabel.bottomAnchor, constant: 1),
            msgLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),
            msgLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8),

            metaLabel.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -4),
            metaLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8),
        ])

        return row
    }

    private func makeActionButton(title: String, action: Selector, destructive: Bool = false) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        button.contentTintColor = destructive ? theme.errorColor : theme.accentColor
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    // MARK: - Data Fetching

    private func fetchStatus() -> RepoStatus? {
        let output = runScript(args: ["status", agentName])
        guard let output = output, !output.isEmpty else { return nil }
        return parseStatus(from: output)
    }

    private func runScript(args: [String]) -> String? {
        let script = Self.repoSyncScript
        guard FileManager.default.fileExists(atPath: script) else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script] + args

        // Inherit PATH so git/gh are found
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

    private func parseStatus(from json: String) -> RepoStatus? {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        // If there is an error key, this is not a valid status
        if obj["error"] != nil { return nil }

        let lastCommit = obj["last_commit"] as? [String: Any] ?? [:]
        let commitsArray = obj["recent_commits"] as? [[String: Any]] ?? []

        let commits = commitsArray.map { c in
            RepoCommit(
                hash: c["hash"] as? String ?? "",
                message: c["message"] as? String ?? "",
                author: c["author"] as? String ?? "",
                time: c["time"] as? String ?? ""
            )
        }

        return RepoStatus(
            agent: obj["agent"] as? String ?? "",
            repo: obj["repo"] as? String ?? "",
            url: obj["url"] as? String ?? "",
            branch: obj["branch"] as? String ?? "unknown",
            lastCommitHash: lastCommit["hash"] as? String ?? "",
            lastCommitMessage: lastCommit["message"] as? String ?? "",
            lastCommitAuthor: lastCommit["author"] as? String ?? "",
            lastCommitTime: lastCommit["time"] as? String ?? "",
            openPRs: obj["open_prs"] as? Int ?? 0,
            openIssues: obj["open_issues"] as? Int ?? 0,
            lastSync: obj["last_sync"] as? String ?? "",
            recentCommits: commits
        )
    }

    // MARK: - Link / Unlink

    private func performLink(url: String) {
        isLoading = true
        renderContent()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            _ = self.runScript(args: ["link", self.agentName, url])
            let status = self.fetchStatus()

            DispatchQueue.main.async {
                self.repoStatus = status
                self.isLoading = false
                self.renderContent()
            }
        }
    }

    private func performUnlink() {
        isLoading = true
        renderContent()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            _ = self.runScript(args: ["unlink", self.agentName])

            DispatchQueue.main.async {
                self.repoStatus = nil
                self.isLoading = false
                self.renderContent()
            }
        }
    }

    // MARK: - Time Formatting

    private func relativeTime(_ dateString: String) -> String {
        // Parse git date format: "2026-03-29 10:30:00 -0700"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        guard let date = formatter.date(from: dateString) else { return dateString }

        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return "just now" }
        if interval < 3600 { return "\(Int(interval / 60))m ago" }
        if interval < 86400 { return "\(Int(interval / 3600))h ago" }
        if interval < 604800 { return "\(Int(interval / 86400))d ago" }
        return "\(Int(interval / 604800))w ago"
    }
}

// MARK: - Flipped Clip View

private class RepoSyncFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
