import AppKit
import Foundation

// MARK: - Data Models

private struct CommitInfo {
    let hash: String
    let message: String
    let timeAgo: String
    let agent: String        // agent initials (e.g. "CR", "MG")
    let agentName: String    // full agent name
    let repo: String         // repo name
    let additions: Int
    let deletions: Int
    let status: String       // "Passed", "Failed", "Running", "Pending", ""
}

private struct PRInfo {
    let number: Int
    let title: String
    let state: String        // "OPEN", "MERGED", "CLOSED"
    let author: String
    let repo: String
    let additions: Int
    let deletions: Int
    let reviewStatus: String // "Approved", "Changes requested", "Pending", ""
}

private struct ActionRun {
    let name: String
    let status: String       // "success", "failure", "in_progress", "queued"
    let conclusion: String
    let branch: String
    let timeAgo: String
    let repo: String
    let agent: String
}

// MARK: - Git View

/// Dashboard-style GitHub activity view showing commits, PRs, and actions across all agent repos.
class AgentGitView: NSView {
    private let agentName: String
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let loadingLabel = NSTextField(labelWithString: "Loading GitHub data...")
    private var isLoading = false

    private enum Tab { case commits, pullRequests, actions }
    private var selectedTab: Tab = .commits
    private var tabButtons: [NSButton] = []
    private var tabIndicator = NSView()

    // Data
    private var commits: [CommitInfo] = []
    private var pullRequests: [PRInfo] = []
    private var actionRuns: [ActionRun] = []
    private var totalCommits = 0
    private var openPRCount = 0
    private var reviewCount = 0
    private var failedCICount = 0

    // Agent color + initials mapping
    private static let agentInitials: [String: String] = [
        "clawrence": "CL", "minuel": "MN", "clawrice": "CR",
        "macgyver": "MG", "clawdia": "CD", "jensen": "JN"
    ]

    private static let agentColors: [String: NSColor] = [
        "clawrence": NSColor(red: 0.2, green: 0.25, blue: 0.45, alpha: 1.0),
        "minuel": NSColor(red: 0.85, green: 0.35, blue: 0.15, alpha: 1.0),
        "clawrice": NSColor(red: 0.15, green: 0.55, blue: 0.35, alpha: 1.0),
        "macgyver": NSColor(red: 0.55, green: 0.25, blue: 0.65, alpha: 1.0),
        "clawdia": NSColor(red: 0.75, green: 0.2, blue: 0.45, alpha: 1.0),
        "jensen": NSColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1.0),
    ]

    // Repos to scan
    private var repoDirs: [(name: String, path: String)] = []

    init(frame: NSRect, agentName: String, theme: PopoverTheme) {
        self.agentName = agentName
        self.theme = theme
        super.init(frame: frame)
        discoverRepos()
        setupViews()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Repo Discovery

    private func discoverRepos() {
        let desktop = NSHomeDirectory() + "/Desktop"
        let fm = FileManager.default
        repoDirs = []
        if let items = try? fm.contentsOfDirectory(atPath: desktop) {
            for item in items {
                let gitPath = desktop + "/\(item)/.git"
                if fm.fileExists(atPath: gitPath) {
                    repoDirs.append((name: item, path: desktop + "/\(item)"))
                }
            }
        }
        if repoDirs.isEmpty {
            repoDirs.append((name: "lil-agents", path: desktop + "/lil-agents"))
        }
    }

    // MARK: - View Setup

    private func setupViews() {
        wantsLayer = true

        loadingLabel.font = .systemFont(ofSize: 11, weight: .regular)
        loadingLabel.textColor = theme.textDim
        loadingLabel.alignment = .center
        loadingLabel.isHidden = true
        loadingLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(loadingLabel)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        addSubview(scrollView)

        stackView.orientation = .vertical
        stackView.spacing = 0
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let clipView = GitFlippedClipView()
        clipView.drawsBackground = false
        clipView.documentView = stackView
        scrollView.contentView = clipView

        NSLayoutConstraint.activate([
            loadingLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            loadingLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    private static var ghUser: String = {
        let pipe = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["bash", "-c", "gh auth status 2>&1 | grep 'Logged in' | sed 's/.*as //' | sed 's/ .*//'"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let user = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return user.isEmpty ? "unknown" : user
    }()

    // MARK: - Data Loading

    @objc func reload() {
        guard !isLoading else { return }
        isLoading = true
        loadingLabel.isHidden = false
        scrollView.isHidden = true

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            // 1. Get repo list (1 call)
            let reposJson = self.runShell(
                "gh repo list \(Self.ghUser) --limit 10 --json name --no-archived 2>/dev/null",
                in: NSHomeDirectory()
            )
            var repoNames: [String] = []
            if let data = reposJson.data(using: .utf8),
               let repos = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                repoNames = repos.compactMap { $0["name"] as? String }
            }

            // 2. Parallel fetch: commits, PRs, and runs for ALL repos at once
            var allCommits: [CommitInfo] = []
            var allPRs: [PRInfo] = []
            var allRuns: [ActionRun] = []
            let lock = NSLock()
            let group = DispatchGroup()

            for repoName in repoNames {
                let fullRepo = "\(Self.ghUser)/\(repoName)"

                // Commits — parallel (no per-commit stats, too slow)
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    let commitsJson = self.runShell(
                        "gh api repos/\(fullRepo)/commits?per_page=5 --jq '[.[] | {sha:.sha,msg:.commit.message,author:.commit.author.name,date:.commit.author.date}]' 2>/dev/null",
                        in: NSHomeDirectory()
                    )
                    if let data = commitsJson.data(using: .utf8),
                       let commits = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                        let parsed = commits.map { c -> CommitInfo in
                            let sha = String((c["sha"] as? String ?? "").prefix(7))
                            let msg = ((c["msg"] as? String ?? "").components(separatedBy: "\n").first ?? "")
                            let authorName = c["author"] as? String ?? ""
                            let agentName = self.guessAgent(from: authorName)
                            let initials = Self.agentInitials[agentName] ?? String(authorName.prefix(2)).uppercased()
                            return CommitInfo(
                                hash: sha, message: msg,
                                timeAgo: self.relativeTime(from: c["date"] as? String ?? ""),
                                agent: initials, agentName: agentName, repo: repoName,
                                additions: 0, deletions: 0, status: ""
                            )
                        }
                        lock.lock()
                        allCommits.append(contentsOf: parsed)
                        lock.unlock()
                    }
                    group.leave()
                }

                // PRs — parallel
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    let prJson = self.runShell(
                        "gh pr list --repo \(fullRepo) --state all --limit 5 --json number,title,state,author,additions,deletions,reviewDecision 2>/dev/null",
                        in: NSHomeDirectory()
                    )
                    if let data = prJson.data(using: .utf8),
                       let prs = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                        let parsed = prs.map { pr -> PRInfo in
                            let authorObj = pr["author"] as? [String: Any]
                            return PRInfo(
                                number: pr["number"] as? Int ?? 0,
                                title: pr["title"] as? String ?? "",
                                state: (pr["state"] as? String ?? "").uppercased(),
                                author: authorObj?["login"] as? String ?? "",
                                repo: repoName,
                                additions: pr["additions"] as? Int ?? 0,
                                deletions: pr["deletions"] as? Int ?? 0,
                                reviewStatus: pr["reviewDecision"] as? String ?? ""
                            )
                        }
                        lock.lock()
                        allPRs.append(contentsOf: parsed)
                        lock.unlock()
                    }
                    group.leave()
                }

                // Action runs — parallel
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    let runsJson = self.runShell(
                        "gh run list --repo \(fullRepo) --limit 3 --json name,status,conclusion,headBranch,createdAt 2>/dev/null",
                        in: NSHomeDirectory()
                    )
                    if let data = runsJson.data(using: .utf8),
                       let runs = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                        let parsed = runs.map { run -> ActionRun in
                            ActionRun(
                                name: run["name"] as? String ?? "",
                                status: run["status"] as? String ?? "",
                                conclusion: run["conclusion"] as? String ?? "",
                                branch: run["headBranch"] as? String ?? "",
                                timeAgo: self.relativeTime(from: run["createdAt"] as? String ?? ""),
                                repo: repoName,
                                agent: ""
                            )
                        }
                        lock.lock()
                        allRuns.append(contentsOf: parsed)
                        lock.unlock()
                    }
                    group.leave()
                }
            }

            group.wait()

            // Sort commits newest first
            allCommits.sort { $0.timeAgo < $1.timeAgo }

            let totalCommitCount = allCommits.count
            let openPRs = allPRs.filter { $0.state == "OPEN" }.count
            let reviews = allPRs.filter { !$0.reviewStatus.isEmpty && $0.state == "OPEN" }.count
            let failedCI = allRuns.filter { $0.conclusion == "failure" }.count

            DispatchQueue.main.async {
                self.isLoading = false
                self.loadingLabel.isHidden = true
                self.scrollView.isHidden = false
                self.commits = allCommits
                self.pullRequests = allPRs
                self.actionRuns = allRuns
                self.totalCommits = totalCommitCount
                self.openPRCount = openPRs
                self.reviewCount = reviews
                self.failedCICount = failedCI
                self.render()
            }
        }
    }

    private func guessAgent(from author: String) -> String {
        let lower = author.lowercased()
        for name in Self.agentInitials.keys {
            if lower.contains(name) { return name }
        }
        return "clawrence" // default
    }

    private func relativeTime(from isoDate: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = formatter.date(from: isoDate) ?? ISO8601DateFormatter().date(from: isoDate) else {
            return ""
        }
        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return "just now" }
        if interval < 3600 { return "\(Int(interval / 60))m ago" }
        if interval < 86400 { return "\(Int(interval / 3600))h ago" }
        if interval < 604800 { return "\(Int(interval / 86400))d ago" }
        return "\(Int(interval / 604800))w ago"
    }

    // MARK: - Shell Helpers

    private func runGit(_ arguments: [String], in directory: String) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: directory)
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch { return "" }
    }

    private func runShell(_ command: String, in directory: String) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-l", "-c", command]
        process.currentDirectoryURL = URL(fileURLWithPath: directory)
        // Ensure gh is findable even if login shell doesn't fully initialize
        var env = ProcessInfo.processInfo.environment
        let extraPaths = "/usr/local/bin:/opt/homebrew/bin"
        env["PATH"] = extraPaths + ":" + (env["PATH"] ?? "/usr/bin:/bin")
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return "" }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch { return "" }
    }

    // MARK: - Rendering

    private func render() {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        addHeader()
        addStatsRow()
        addTabBar()

        switch selectedTab {
        case .commits:     addCommitsList()
        case .pullRequests: addPRList()
        case .actions:     addActionsList()
        }

        addFooter()
    }

    // MARK: - Header

    private func addHeader() {
        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.wantsLayer = true

        // GitHub icon
        let iconBg = NSView()
        iconBg.wantsLayer = true
        iconBg.layer?.cornerRadius = 10
        iconBg.layer?.backgroundColor = NSColor.clear.cgColor
        iconBg.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(iconBg)

        // Use the page icon (gray bg + white Octocat) directly — no separate bg needed
        let iconImage = NSImageView()
        if let img = NSImage(named: "GitHubPageIcon") {
            iconImage.image = img
        } else {
            iconImage.image = NSImage(systemSymbolName: "chevron.left.forwardslash.chevron.right",
                                       accessibilityDescription: "GitHub")
        }
        iconImage.translatesAutoresizingMaskIntoConstraints = false
        iconBg.addSubview(iconImage)

        // Title
        let titleLabel = NSTextField(labelWithString: "GitHub")
        titleLabel.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        titleLabel.textColor = theme.textPrimary
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)

        // Subtitle
        let subtitleLabel = NSTextField(labelWithString: "Agent activity · @\(Self.ghUser)")
        subtitleLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.textColor = theme.textDim
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(subtitleLabel)

        // Open GitHub button
        let openBtn = NSButton(title: "Open GitHub", target: self, action: #selector(openGitHub))
        openBtn.bezelStyle = .rounded
        openBtn.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        openBtn.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(openBtn)

        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(equalToConstant: 56),

            iconBg.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 12),
            iconBg.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            iconBg.widthAnchor.constraint(equalToConstant: 36),
            iconBg.heightAnchor.constraint(equalToConstant: 36),

            iconImage.topAnchor.constraint(equalTo: iconBg.topAnchor),
            iconImage.bottomAnchor.constraint(equalTo: iconBg.bottomAnchor),
            iconImage.leadingAnchor.constraint(equalTo: iconBg.leadingAnchor),
            iconImage.trailingAnchor.constraint(equalTo: iconBg.trailingAnchor),

            titleLabel.leadingAnchor.constraint(equalTo: iconBg.trailingAnchor, constant: 10),
            titleLabel.topAnchor.constraint(equalTo: header.topAnchor, constant: 10),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),

            openBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12),
            openBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])

        stackView.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    // MARK: - Stats Row

    private func addStatsRow() {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.wantsLayer = true
        container.layer?.backgroundColor = theme.inputBg.cgColor

        let stats: [(String, Int, NSColor)] = [
            ("COMMITS", totalCommits, theme.textPrimary),
            ("OPEN PRS", openPRCount, NSColor(red: 0.7, green: 0.55, blue: 0.1, alpha: 1.0)),
            ("REVIEWS", reviewCount, theme.accentColor),
            ("FAILED", failedCICount, NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0)),
        ]

        var prevTrailing: NSLayoutXAxisAnchor = container.leadingAnchor
        var cardViews: [NSView] = []

        for (i, stat) in stats.enumerated() {
            let card = NSView()
            card.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(card)

            let numLabel = NSTextField(labelWithString: "\(stat.1)")
            numLabel.font = NSFont.systemFont(ofSize: 18, weight: .bold)
            numLabel.textColor = stat.2
            numLabel.alignment = .center
            numLabel.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(numLabel)

            let nameLabel = NSTextField(labelWithString: stat.0)
            nameLabel.font = NSFont.systemFont(ofSize: 8, weight: .medium)
            nameLabel.textColor = theme.textDim
            nameLabel.alignment = .center
            nameLabel.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(nameLabel)

            NSLayoutConstraint.activate([
                card.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
                card.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -8),
                card.leadingAnchor.constraint(equalTo: prevTrailing),

                numLabel.centerXAnchor.constraint(equalTo: card.centerXAnchor),
                numLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 4),

                nameLabel.centerXAnchor.constraint(equalTo: card.centerXAnchor),
                nameLabel.topAnchor.constraint(equalTo: numLabel.bottomAnchor, constant: 2),
            ])

            // Vertical separator
            if i < stats.count - 1 {
                let sep = NSView()
                sep.wantsLayer = true
                sep.layer?.backgroundColor = theme.textDim.withAlphaComponent(0.2).cgColor
                sep.translatesAutoresizingMaskIntoConstraints = false
                container.addSubview(sep)
                NSLayoutConstraint.activate([
                    sep.trailingAnchor.constraint(equalTo: card.trailingAnchor),
                    sep.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
                    sep.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12),
                    sep.widthAnchor.constraint(equalToConstant: 1),
                ])
            }

            prevTrailing = card.trailingAnchor
            cardViews.append(card)
        }

        // Equal widths
        for card in cardViews {
            card.widthAnchor.constraint(equalTo: container.widthAnchor, multiplier: 0.25).isActive = true
        }

        container.heightAnchor.constraint(equalToConstant: 58).isActive = true
        stackView.addArrangedSubview(container)
        container.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    // MARK: - Tab Bar

    private func addTabBar() {
        let tabBar = NSView()
        tabBar.wantsLayer = true
        tabBar.layer?.backgroundColor = theme.popoverBg.cgColor
        tabBar.translatesAutoresizingMaskIntoConstraints = false

        let tabs: [(String, Tab)] = [("Commits", .commits), ("Pull requests", .pullRequests), ("Actions", .actions)]
        tabButtons = []

        var prevTrailing = tabBar.leadingAnchor

        for (title, tab) in tabs {
            let btn = NSButton(title: title, target: self, action: #selector(tabTapped(_:)))
            btn.bezelStyle = .inline
            btn.isBordered = false
            btn.tag = tab == .commits ? 0 : (tab == .pullRequests ? 1 : 2)
            btn.font = NSFont.systemFont(ofSize: 12, weight: selectedTab == tab ? .semibold : .regular)
            btn.contentTintColor = selectedTab == tab ? theme.textPrimary : theme.textDim
            btn.translatesAutoresizingMaskIntoConstraints = false
            tabBar.addSubview(btn)
            tabButtons.append(btn)

            NSLayoutConstraint.activate([
                btn.leadingAnchor.constraint(equalTo: prevTrailing, constant: 16),
                btn.centerYAnchor.constraint(equalTo: tabBar.centerYAnchor),
            ])
            prevTrailing = btn.trailingAnchor

            // Underline for selected tab
            if selectedTab == tab {
                let underline = NSView()
                underline.wantsLayer = true
                underline.layer?.backgroundColor = theme.textPrimary.cgColor
                underline.translatesAutoresizingMaskIntoConstraints = false
                tabBar.addSubview(underline)
                NSLayoutConstraint.activate([
                    underline.leadingAnchor.constraint(equalTo: btn.leadingAnchor),
                    underline.trailingAnchor.constraint(equalTo: btn.trailingAnchor),
                    underline.bottomAnchor.constraint(equalTo: tabBar.bottomAnchor),
                    underline.heightAnchor.constraint(equalToConstant: 2),
                ])
            }
        }

        // Bottom border
        let border = NSView()
        border.wantsLayer = true
        border.layer?.backgroundColor = theme.textDim.withAlphaComponent(0.15).cgColor
        border.translatesAutoresizingMaskIntoConstraints = false
        tabBar.addSubview(border)
        NSLayoutConstraint.activate([
            border.leadingAnchor.constraint(equalTo: tabBar.leadingAnchor),
            border.trailingAnchor.constraint(equalTo: tabBar.trailingAnchor),
            border.bottomAnchor.constraint(equalTo: tabBar.bottomAnchor),
            border.heightAnchor.constraint(equalToConstant: 1),
        ])

        tabBar.heightAnchor.constraint(equalToConstant: 36).isActive = true
        stackView.addArrangedSubview(tabBar)
        tabBar.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    @objc private func tabTapped(_ sender: NSButton) {
        switch sender.tag {
        case 0: selectedTab = .commits
        case 1: selectedTab = .pullRequests
        case 2: selectedTab = .actions
        default: break
        }
        render()
    }

    @objc private func openGitHub() {
        NSWorkspace.shared.open(URL(string: "https://github.com/\(Self.ghUser)?tab=repositories")!)
    }

    // MARK: - Commits Tab

    private func addCommitsList() {
        if commits.isEmpty {
            addEmptyState("No commits found")
            return
        }
        for (i, commit) in commits.prefix(10).enumerated() {
            let row = makeCommitRow(commit, isLast: i == min(commits.count, 10) - 1)
            stackView.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        }
    }

    private func makeCommitRow(_ commit: CommitInfo, isLast: Bool) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.wantsLayer = true

        // Agent initials circle
        let circle = NSView()
        circle.wantsLayer = true
        circle.layer?.cornerRadius = 16
        let agentColor = Self.agentColors[commit.agentName] ?? NSColor.systemGray
        circle.layer?.backgroundColor = agentColor.withAlphaComponent(0.15).cgColor
        circle.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(circle)

        let initialsLabel = NSTextField(labelWithString: commit.agent)
        initialsLabel.font = NSFont.systemFont(ofSize: 10, weight: .bold)
        initialsLabel.textColor = agentColor
        initialsLabel.alignment = .center
        initialsLabel.translatesAutoresizingMaskIntoConstraints = false
        circle.addSubview(initialsLabel)

        // Commit message
        let msgText = commit.message.count > 50 ? String(commit.message.prefix(50)) + "..." : commit.message
        let msgLabel = NSTextField(labelWithString: msgText)
        msgLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        msgLabel.textColor = theme.textPrimary
        msgLabel.lineBreakMode = .byTruncatingTail
        msgLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(msgLabel)

        // Hash pill
        let hashPill = NSView()
        hashPill.wantsLayer = true
        hashPill.layer?.cornerRadius = 3
        hashPill.layer?.backgroundColor = NSColor(red: 0.15, green: 0.55, blue: 0.35, alpha: 0.12).cgColor
        hashPill.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(hashPill)

        let hashLabel = NSTextField(labelWithString: commit.hash)
        hashLabel.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
        hashLabel.textColor = NSColor(red: 0.15, green: 0.55, blue: 0.35, alpha: 1.0)
        hashLabel.translatesAutoresizingMaskIntoConstraints = false
        hashPill.addSubview(hashLabel)

        // Repo name
        let repoLabel = NSTextField(labelWithString: commit.repo)
        repoLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        repoLabel.textColor = theme.textDim
        repoLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(repoLabel)

        // Time ago (right-aligned)
        let timeLabel = NSTextField(labelWithString: commit.timeAgo)
        timeLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        timeLabel.textColor = theme.textDim
        timeLabel.alignment = .right
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(timeLabel)

        // Diff stats (right-aligned, below time)
        let diffLabel = NSTextField(labelWithString: "")
        if commit.additions > 0 || commit.deletions > 0 {
            let diff = NSMutableAttributedString()
            if commit.additions > 0 {
                diff.append(NSAttributedString(string: "+\(commit.additions)", attributes: [
                    .foregroundColor: NSColor(red: 0.2, green: 0.65, blue: 0.3, alpha: 1.0),
                    .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
                ]))
            }
            if commit.deletions > 0 {
                if diff.length > 0 { diff.append(NSAttributedString(string: "  ")) }
                diff.append(NSAttributedString(string: "-\(commit.deletions)", attributes: [
                    .foregroundColor: NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0),
                    .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
                ]))
            }
            diffLabel.attributedStringValue = diff
        }
        diffLabel.alignment = .right
        diffLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(diffLabel)

        // Bottom separator
        if !isLast {
            let sep = NSView()
            sep.wantsLayer = true
            sep.layer?.backgroundColor = theme.textDim.withAlphaComponent(0.1).cgColor
            sep.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(sep)
            NSLayoutConstraint.activate([
                sep.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 56),
                sep.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                sep.bottomAnchor.constraint(equalTo: row.bottomAnchor),
                sep.heightAnchor.constraint(equalToConstant: 1),
            ])
        }

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 72),

            circle.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
            circle.topAnchor.constraint(equalTo: row.topAnchor, constant: 12),
            circle.widthAnchor.constraint(equalToConstant: 32),
            circle.heightAnchor.constraint(equalToConstant: 32),

            initialsLabel.centerXAnchor.constraint(equalTo: circle.centerXAnchor),
            initialsLabel.centerYAnchor.constraint(equalTo: circle.centerYAnchor),

            msgLabel.leadingAnchor.constraint(equalTo: circle.trailingAnchor, constant: 10),
            msgLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 12),
            msgLabel.trailingAnchor.constraint(lessThanOrEqualTo: timeLabel.leadingAnchor, constant: -8),

            hashPill.leadingAnchor.constraint(equalTo: circle.trailingAnchor, constant: 10),
            hashPill.topAnchor.constraint(equalTo: msgLabel.bottomAnchor, constant: 4),

            hashLabel.leadingAnchor.constraint(equalTo: hashPill.leadingAnchor, constant: 5),
            hashLabel.trailingAnchor.constraint(equalTo: hashPill.trailingAnchor, constant: -5),
            hashLabel.topAnchor.constraint(equalTo: hashPill.topAnchor, constant: 1),
            hashLabel.bottomAnchor.constraint(equalTo: hashPill.bottomAnchor, constant: -1),

            repoLabel.leadingAnchor.constraint(equalTo: hashPill.trailingAnchor, constant: 8),
            repoLabel.centerYAnchor.constraint(equalTo: hashPill.centerYAnchor),

            timeLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
            timeLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 12),

            diffLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
            diffLabel.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -12),
        ])

        return row
    }

    // MARK: - PR Tab

    private func addPRList() {
        let openPRs = pullRequests.filter { $0.state == "OPEN" }
        if openPRs.isEmpty {
            addEmptyState("No open pull requests")
            return
        }
        for (i, pr) in openPRs.enumerated() {
            let row = makePRRow(pr, isLast: i == openPRs.count - 1)
            stackView.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        }
    }

    private func makePRRow(_ pr: PRInfo, isLast: Bool) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.wantsLayer = true

        // PR icon
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "arrow.triangle.pull", accessibilityDescription: "PR")
        icon.contentTintColor = NSColor(red: 0.2, green: 0.65, blue: 0.3, alpha: 1.0)
        icon.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(icon)

        // Title
        let titleLabel = NSTextField(labelWithString: pr.title)
        titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        titleLabel.textColor = theme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(titleLabel)

        // PR number + repo
        let metaLabel = NSTextField(labelWithString: "#\(pr.number) · \(pr.repo)")
        metaLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        metaLabel.textColor = theme.textDim
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(metaLabel)

        // Review status pill
        if !pr.reviewStatus.isEmpty {
            let reviewText = pr.reviewStatus == "APPROVED" ? "Approved" :
                            pr.reviewStatus == "CHANGES_REQUESTED" ? "Changes" : "Pending"
            let reviewColor = pr.reviewStatus == "APPROVED" ?
                NSColor(red: 0.2, green: 0.65, blue: 0.3, alpha: 1.0) :
                pr.reviewStatus == "CHANGES_REQUESTED" ?
                NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0) :
                theme.textDim

            let pill = makeStatusPill(reviewText, color: reviewColor)
            row.addSubview(pill)
            NSLayoutConstraint.activate([
                pill.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
                pill.topAnchor.constraint(equalTo: row.topAnchor, constant: 12),
            ])
        }

        // Diff stats
        let diffLabel = NSTextField(labelWithString: "")
        if pr.additions > 0 || pr.deletions > 0 {
            let diff = NSMutableAttributedString()
            diff.append(NSAttributedString(string: "+\(pr.additions)", attributes: [
                .foregroundColor: NSColor(red: 0.2, green: 0.65, blue: 0.3, alpha: 1.0),
                .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
            ]))
            diff.append(NSAttributedString(string: "  -\(pr.deletions)", attributes: [
                .foregroundColor: NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0),
                .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
            ]))
            diffLabel.attributedStringValue = diff
        }
        diffLabel.alignment = .right
        diffLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(diffLabel)

        if !isLast {
            let sep = NSView()
            sep.wantsLayer = true
            sep.layer?.backgroundColor = theme.textDim.withAlphaComponent(0.1).cgColor
            sep.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(sep)
            NSLayoutConstraint.activate([
                sep.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 44),
                sep.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                sep.bottomAnchor.constraint(equalTo: row.bottomAnchor),
                sep.heightAnchor.constraint(equalToConstant: 1),
            ])
        }

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 64),

            icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            icon.topAnchor.constraint(equalTo: row.topAnchor, constant: 16),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),

            titleLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            titleLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -80),

            metaLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            metaLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),

            diffLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
            diffLabel.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -10),
        ])

        return row
    }

    // MARK: - Actions Tab

    private func addActionsList() {
        if actionRuns.isEmpty {
            addEmptyState("No CI/CD runs found")
            return
        }
        for (i, run) in actionRuns.enumerated() {
            let row = makeActionRow(run, isLast: i == actionRuns.count - 1)
            stackView.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        }
    }

    private func makeActionRow(_ run: ActionRun, isLast: Bool) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.wantsLayer = true

        let isSuccess = run.conclusion == "success"
        let isFailed = run.conclusion == "failure"
        let isRunning = run.status == "in_progress"

        let iconName = isSuccess ? "checkmark.circle.fill" :
                       isFailed ? "xmark.circle.fill" :
                       isRunning ? "arrow.triangle.2.circlepath" : "clock"
        let iconColor = isSuccess ? NSColor(red: 0.2, green: 0.65, blue: 0.3, alpha: 1.0) :
                        isFailed ? NSColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 1.0) :
                        isRunning ? NSColor(red: 0.7, green: 0.55, blue: 0.1, alpha: 1.0) :
                        theme.textDim

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: iconName, accessibilityDescription: run.status)
        icon.contentTintColor = iconColor
        icon.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(icon)

        let nameLabel = NSTextField(labelWithString: run.name)
        nameLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        nameLabel.textColor = theme.textPrimary
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(nameLabel)

        let branchLabel = NSTextField(labelWithString: run.branch.isEmpty ? run.repo : "\(run.repo) · \(run.branch)")
        branchLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        branchLabel.textColor = theme.textDim
        branchLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(branchLabel)

        let statusText = isSuccess ? "Passed" : isFailed ? "Failed" : isRunning ? "Running" : "Queued"
        let pill = makeStatusPill(statusText, color: iconColor)
        row.addSubview(pill)

        if !isLast {
            let sep = NSView()
            sep.wantsLayer = true
            sep.layer?.backgroundColor = theme.textDim.withAlphaComponent(0.1).cgColor
            sep.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(sep)
            NSLayoutConstraint.activate([
                sep.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 44),
                sep.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                sep.bottomAnchor.constraint(equalTo: row.bottomAnchor),
                sep.heightAnchor.constraint(equalToConstant: 1),
            ])
        }

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 56),

            icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            icon.topAnchor.constraint(equalTo: row.topAnchor, constant: 14),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),

            nameLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            nameLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 10),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: pill.leadingAnchor, constant: -8),

            branchLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            branchLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 3),

            pill.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
            pill.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        return row
    }

    // MARK: - Footer

    private func addFooter() {
        let footer = NSView()
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.wantsLayer = true

        let countLabel = NSTextField(labelWithString: "\(totalCommits) commits this week")
        countLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        countLabel.textColor = theme.textPrimary
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(countLabel)

        let refreshBtn = NSButton(title: "Refresh", target: self, action: #selector(reload))
        refreshBtn.bezelStyle = .inline
        refreshBtn.isBordered = false
        refreshBtn.contentTintColor = theme.accentColor
        refreshBtn.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        refreshBtn.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(refreshBtn)

        NSLayoutConstraint.activate([
            footer.heightAnchor.constraint(equalToConstant: 36),

            countLabel.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 12),
            countLabel.centerYAnchor.constraint(equalTo: footer.centerYAnchor),

            refreshBtn.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -12),
            refreshBtn.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
        ])

        stackView.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    // MARK: - Helpers

    private func makeStatusPill(_ text: String, color: NSColor) -> NSView {
        let pill = NSView()
        pill.wantsLayer = true
        pill.layer?.cornerRadius = 4
        pill.layer?.backgroundColor = color.withAlphaComponent(0.1).cgColor
        pill.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        label.textColor = color
        label.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: pill.topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -2),
        ])

        return pill
    }

    private func addEmptyState(_ text: String) {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        label.textColor = theme.textDim
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: 60),
            label.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])

        stackView.addArrangedSubview(container)
        container.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }
}

// MARK: - Flipped Clip View (pins content to top)

private class GitFlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}
