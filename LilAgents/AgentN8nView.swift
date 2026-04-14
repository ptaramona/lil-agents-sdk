
import AppKit
import Foundation

/// n8n dashboard — shows summary stats, execution health bar, and a button to open the editor.
class AgentN8nView: NSView {
    private let agentName: String
    private let theme: PopoverTheme
    private let contentStack = NSStackView()
    private let loadingLabel = NSTextField(labelWithString: "Loading...")
    private var isLoading = false
    private var allWorkflows: [WorkflowInfo] = []
    private var workflowCardsStack: NSStackView?
    private var searchField: NSSearchField?

    struct WorkflowInfo {
        var id: String
        var name: String
        var active: Bool
        var webhookId: String?
    }

    struct DashboardStats {
        var totalWorkflows: Int = 0
        var activeWorkflows: Int = 0
        var executions24h: Int = 0
        var successes24h: Int = 0
        var failures24h: Int = 0
        var latestFailureReason: String?
        var latestFailureWorkflow: String?
        var workflows: [WorkflowInfo] = []
    }

    init(frame: NSRect, agentName: String, theme: PopoverTheme) {
        self.agentName = agentName
        self.theme = theme
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func setupViews() {
        wantsLayer = true

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.scrollerStyle = .overlay
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        // Flipped clip view for top-anchored content
        let clipView = FlippedClipView()
        clipView.drawsBackground = false
        scrollView.contentView = clipView

        contentStack.orientation = .vertical
        contentStack.spacing = 12
        contentStack.alignment = .leading
        contentStack.edgeInsets = NSEdgeInsets(top: 16, left: 0, bottom: 16, right: 0)
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        let docView = FlippedView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(contentStack)
        scrollView.documentView = docView

        loadingLabel.font = .systemFont(ofSize: 11, weight: .regular)
        loadingLabel.textColor = theme.textDim
        loadingLabel.alignment = .center
        loadingLabel.isHidden = true
        loadingLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(loadingLabel)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: docView.topAnchor),
            contentStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor, constant: 14),
            contentStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor, constant: -12),
            contentStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
            docView.widthAnchor.constraint(equalTo: scrollView.widthAnchor),

            loadingLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            loadingLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    // MARK: - Data

    private func readConfig() -> (url: String, apiKey: String)? {
        let configPath = NSHomeDirectory() + "/.claude/n8n-config.json"
        guard let data = FileManager.default.contents(atPath: configPath),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let url = (json["baseUrl"] as? String) ?? (json["url"] as? String),
              let apiKey = json["apiKey"] as? String else {
            return nil
        }
        return (url.trimmingCharacters(in: CharacterSet(charactersIn: "/")), apiKey)
    }

    private func curlJSON(url: String, apiKey: String) -> [String: Any]? {
        guard let reqUrl = URL(string: url) else { NSLog("n8n: bad URL: \(url)"); return nil }
        var request = URLRequest(url: reqUrl, timeoutInterval: 8)
        request.setValue(apiKey, forHTTPHeaderField: "X-N8N-API-KEY")

        let semaphore = DispatchSemaphore(value: 0)
        var result: [String: Any]?

        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error = error {
                NSLog("n8n: request error: \(error.localizedDescription)")
            } else if let data = data {
                result = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            }
            semaphore.signal()
        }.resume()

        semaphore.wait()
        return result
    }

    private func fetchStats() -> DashboardStats {
        guard let config = readConfig() else { return DashboardStats() }
        var stats = DashboardStats()

        if let json = curlJSON(url: "\(config.url)/api/v1/workflows?limit=250", apiKey: config.apiKey),
           let items = json["data"] as? [[String: Any]] {
            stats.totalWorkflows = items.count
            stats.activeWorkflows = items.filter { $0["active"] as? Bool == true }.count
            stats.workflows = items.map { item in
                let id = (item["id"] as? String) ?? (item["id"] as? Int).map { String($0) } ?? "?"
                let name = (item["name"] as? String) ?? "Unnamed"
                let active = (item["active"] as? Bool) ?? false
                // Try to extract webhook ID from nodes
                var webhookId: String? = nil
                if let nodes = item["nodes"] as? [[String: Any]] {
                    for node in nodes {
                        if (node["type"] as? String)?.contains("webhook") == true,
                           let params = node["parameters"] as? [String: Any],
                           let path = params["path"] as? String {
                            webhookId = path
                            break
                        }
                    }
                }
                return WorkflowInfo(id: id, name: name, active: active, webhookId: webhookId)
            }
        }

        let cutoff = Date().addingTimeInterval(-86400)
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fmtFallback = ISO8601DateFormatter()

        if let json = curlJSON(url: "\(config.url)/api/v1/executions?limit=250", apiKey: config.apiKey),
           let items = json["data"] as? [[String: Any]] {
            let recent = items.filter { item in
                guard let started = item["startedAt"] as? String,
                      let date = fmt.date(from: started) ?? fmtFallback.date(from: started) else { return false }
                return date > cutoff
            }
            stats.executions24h = recent.count
            stats.successes24h = recent.filter { ($0["status"] as? String) == "success" }.count
            stats.failures24h = recent.filter { ($0["status"] as? String) == "error" }.count

            if let lastFail = recent.first(where: { ($0["status"] as? String) == "error" }) {
                let execId = lastFail["id"] as? String ?? (lastFail["id"] as? Int).map { String($0) } ?? "?"
                stats.latestFailureReason = "Execution \(execId) failed"
            }
        }

        return stats
    }

    // MARK: - Reload

    @objc func reload() {
        guard !isLoading else { return }
        isLoading = true
        loadingLabel.stringValue = "Loading..."
        loadingLabel.isHidden = false
        contentStack.isHidden = true

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let stats = self.fetchStats()
            DispatchQueue.main.async {
                self.isLoading = false
                self.loadingLabel.isHidden = true
                self.contentStack.isHidden = false
                self.render(stats)
            }
        }
    }

    // MARK: - Render

    private func render(_ stats: DashboardStats) {
        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        guard readConfig() != nil else {
            addSetupCard()
            return
        }

        // ── Title row: n8n badge + title + "Open editor" button ──
        let titleRow = NSStackView()
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = 8
        titleRow.translatesAutoresizingMaskIntoConstraints = false

        // n8n badge
        let badge = NSView()
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 10
        badge.layer?.backgroundColor = NSColor(red: 0.85, green: 0.30, blue: 0.25, alpha: 1.0).cgColor
        badge.translatesAutoresizingMaskIntoConstraints = false
        let badgeLabel = NSTextField(labelWithString: "n8n")
        badgeLabel.font = .systemFont(ofSize: 10, weight: .bold)
        badgeLabel.textColor = .white
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(badgeLabel)
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: 38),
            badge.heightAnchor.constraint(equalToConstant: 38),
            badgeLabel.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            badgeLabel.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
        ])

        let titleStack = NSStackView()
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 1
        let title = NSTextField(labelWithString: "Workflows")
        title.font = .systemFont(ofSize: 14, weight: .bold)
        title.textColor = theme.textPrimary
        let subtitle = NSTextField(labelWithString: "Automation dashboard")
        subtitle.font = .systemFont(ofSize: 10, weight: .regular)
        subtitle.textColor = theme.textDim
        titleStack.addArrangedSubview(title)
        titleStack.addArrangedSubview(subtitle)

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        // Open editor button
        let openBtn = NSButton()
        openBtn.bezelStyle = .rounded
        openBtn.title = "Open editor"
        openBtn.font = .systemFont(ofSize: 11, weight: .medium)
        openBtn.image = NSImage(systemSymbolName: "arrow.up.right", accessibilityDescription: nil)
        openBtn.imagePosition = .imageTrailing
        openBtn.target = self
        openBtn.action = #selector(openN8nEditor)
        openBtn.translatesAutoresizingMaskIntoConstraints = false

        titleRow.addArrangedSubview(badge)
        titleRow.addArrangedSubview(titleStack)
        titleRow.addArrangedSubview(spacer)
        titleRow.addArrangedSubview(openBtn)
        contentStack.addArrangedSubview(titleRow)
        titleRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        // ── Stat cards row ──
        let topRow = NSStackView(views: [
            makeStatCard("\(stats.totalWorkflows)", label: "TOTAL", color: theme.textPrimary),
            makeStatCard("\(stats.activeWorkflows)", label: "ACTIVE", color: NSColor(red: 0.13, green: 0.72, blue: 0.45, alpha: 1)),
            makeStatCard("\(stats.executions24h)", label: "RUNS 24H", color: NSColor(red: 0.10, green: 0.56, blue: 0.85, alpha: 1)),
            makeStatCard("\(stats.failures24h)", label: "FAILED", color: stats.failures24h > 0 ? NSColor(red: 0.90, green: 0.25, blue: 0.20, alpha: 1) : theme.textDim),
        ])
        topRow.orientation = .horizontal
        topRow.distribution = .fillEqually
        topRow.spacing = 6
        topRow.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(topRow)
        topRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        // ── Execution health bar ──
        let healthSection = NSView()
        healthSection.translatesAutoresizingMaskIntoConstraints = false

        let healthTitle = NSTextField(labelWithString: "Execution health")
        healthTitle.font = .systemFont(ofSize: 11, weight: .medium)
        healthTitle.textColor = theme.textPrimary
        healthTitle.translatesAutoresizingMaskIntoConstraints = false
        healthSection.addSubview(healthTitle)

        let total24h = max(stats.executions24h, 1)
        let successRate = Double(stats.successes24h) / Double(total24h) * 100.0
        let rateLabel = NSTextField(labelWithString: String(format: "%.1f%%  success", successRate))
        rateLabel.font = .systemFont(ofSize: 11, weight: .medium)
        rateLabel.textColor = NSColor(red: 0.13, green: 0.72, blue: 0.45, alpha: 1)
        rateLabel.alignment = .right
        rateLabel.translatesAutoresizingMaskIntoConstraints = false
        healthSection.addSubview(rateLabel)

        // Health bar
        let barHeight: CGFloat = 10
        let barBg = NSView()
        barBg.wantsLayer = true
        barBg.layer?.cornerRadius = barHeight / 2
        barBg.layer?.backgroundColor = NSColor(white: 0.9, alpha: 1).cgColor
        barBg.translatesAutoresizingMaskIntoConstraints = false
        healthSection.addSubview(barBg)

        let successBar = NSView()
        successBar.wantsLayer = true
        successBar.layer?.cornerRadius = barHeight / 2
        successBar.layer?.backgroundColor = NSColor(red: 0.13, green: 0.72, blue: 0.45, alpha: 1).cgColor
        successBar.translatesAutoresizingMaskIntoConstraints = false
        barBg.addSubview(successBar)

        let failBar = NSView()
        failBar.wantsLayer = true
        failBar.layer?.backgroundColor = NSColor(red: 0.92, green: 0.35, blue: 0.32, alpha: 1).cgColor
        failBar.translatesAutoresizingMaskIntoConstraints = false
        barBg.addSubview(failBar)

        let successFraction = CGFloat(stats.successes24h) / CGFloat(total24h)
        let failFraction = CGFloat(stats.failures24h) / CGFloat(total24h)

        NSLayoutConstraint.activate([
            healthTitle.topAnchor.constraint(equalTo: healthSection.topAnchor),
            healthTitle.leadingAnchor.constraint(equalTo: healthSection.leadingAnchor),
            rateLabel.topAnchor.constraint(equalTo: healthSection.topAnchor),
            rateLabel.trailingAnchor.constraint(equalTo: healthSection.trailingAnchor),

            barBg.topAnchor.constraint(equalTo: healthTitle.bottomAnchor, constant: 6),
            barBg.leadingAnchor.constraint(equalTo: healthSection.leadingAnchor),
            barBg.trailingAnchor.constraint(equalTo: healthSection.trailingAnchor),
            barBg.heightAnchor.constraint(equalToConstant: barHeight),

            successBar.topAnchor.constraint(equalTo: barBg.topAnchor),
            successBar.bottomAnchor.constraint(equalTo: barBg.bottomAnchor),
            successBar.leadingAnchor.constraint(equalTo: barBg.leadingAnchor),
            successBar.widthAnchor.constraint(equalTo: barBg.widthAnchor, multiplier: successFraction),

            failBar.topAnchor.constraint(equalTo: barBg.topAnchor),
            failBar.bottomAnchor.constraint(equalTo: barBg.bottomAnchor),
            failBar.leadingAnchor.constraint(equalTo: successBar.trailingAnchor),
            failBar.widthAnchor.constraint(equalTo: barBg.widthAnchor, multiplier: failFraction),
        ])

        // Legend row
        let inactiveCount = stats.totalWorkflows - stats.activeWorkflows
        let legendRow = NSStackView()
        legendRow.orientation = .horizontal
        legendRow.spacing = 16
        legendRow.translatesAutoresizingMaskIntoConstraints = false


        legendRow.addArrangedSubview(makeLegendItem(NSColor(red: 0.13, green: 0.72, blue: 0.45, alpha: 1), "Success \(stats.successes24h)"))
        legendRow.addArrangedSubview(makeLegendItem(NSColor(red: 0.92, green: 0.35, blue: 0.32, alpha: 1), "Failed \(stats.failures24h)"))
        legendRow.addArrangedSubview(makeLegendItem(NSColor(white: 0.8, alpha: 1), "Inactive \(inactiveCount)"))

        healthSection.addSubview(legendRow)
        NSLayoutConstraint.activate([
            legendRow.topAnchor.constraint(equalTo: barBg.bottomAnchor, constant: 8),
            legendRow.leadingAnchor.constraint(equalTo: healthSection.leadingAnchor),
            legendRow.bottomAnchor.constraint(equalTo: healthSection.bottomAnchor),
        ])

        contentStack.addArrangedSubview(healthSection)
        healthSection.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        // ── Latest failure card ──
        if let reason = stats.latestFailureReason {
            let failCard = NSView()
            failCard.wantsLayer = true
            failCard.layer?.cornerRadius = 10
            failCard.layer?.backgroundColor = NSColor(red: 1.0, green: 0.93, blue: 0.93, alpha: 1).cgColor
            failCard.translatesAutoresizingMaskIntoConstraints = false

            let warningIcon = NSTextField(labelWithString: "⚠")
            warningIcon.font = .systemFont(ofSize: 14)
            warningIcon.translatesAutoresizingMaskIntoConstraints = false
            failCard.addSubview(warningIcon)

            let failLabel = NSTextField(labelWithString: "Latest failure: \(reason)")
            failLabel.font = .systemFont(ofSize: 10, weight: .medium)
            failLabel.textColor = NSColor(red: 0.90, green: 0.25, blue: 0.20, alpha: 1)
            failLabel.maximumNumberOfLines = 2
            failLabel.lineBreakMode = .byTruncatingTail
            failLabel.translatesAutoresizingMaskIntoConstraints = false
            failCard.addSubview(failLabel)

            NSLayoutConstraint.activate([
                warningIcon.leadingAnchor.constraint(equalTo: failCard.leadingAnchor, constant: 10),
                warningIcon.centerYAnchor.constraint(equalTo: failCard.centerYAnchor),
                failLabel.leadingAnchor.constraint(equalTo: warningIcon.trailingAnchor, constant: 6),
                failLabel.trailingAnchor.constraint(equalTo: failCard.trailingAnchor, constant: -10),
                failLabel.topAnchor.constraint(equalTo: failCard.topAnchor, constant: 10),
                failLabel.bottomAnchor.constraint(equalTo: failCard.bottomAnchor, constant: -10),
            ])

            contentStack.addArrangedSubview(failCard)
            failCard.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        }

        // ── Workflows section ──
        let wfHeader = NSStackView()
        wfHeader.orientation = .horizontal
        wfHeader.alignment = .centerY
        wfHeader.spacing = 8
        wfHeader.translatesAutoresizingMaskIntoConstraints = false

        let wfTitle = NSTextField(labelWithString: "Workflows")
        wfTitle.font = .systemFont(ofSize: 13, weight: .bold)
        wfTitle.textColor = theme.textPrimary

        let wfCount = NSTextField(labelWithString: "\(stats.workflows.count)")
        wfCount.font = .systemFont(ofSize: 10, weight: .semibold)
        wfCount.textColor = theme.textDim
        wfCount.wantsLayer = true
        wfCount.layer?.backgroundColor = NSColor(white: 0.93, alpha: 1.0).cgColor
        wfCount.layer?.cornerRadius = 8
        wfCount.alignment = .center
        wfCount.translatesAutoresizingMaskIntoConstraints = false
        wfCount.widthAnchor.constraint(equalToConstant: 24).isActive = true

        let wfSpacer = NSView()
        wfSpacer.translatesAutoresizingMaskIntoConstraints = false
        wfSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        wfHeader.addArrangedSubview(wfTitle)
        wfHeader.addArrangedSubview(wfCount)
        wfHeader.addArrangedSubview(wfSpacer)
        contentStack.addArrangedSubview(wfHeader)
        wfHeader.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        // Search field
        let search = NSSearchField()
        search.placeholderString = "Search workflows..."
        search.font = .systemFont(ofSize: 11)
        search.translatesAutoresizingMaskIntoConstraints = false
        search.target = self
        search.action = #selector(workflowSearchChanged(_:))
        search.sendsSearchStringImmediately = true
        search.wantsLayer = true
        search.focusRingType = .none
        searchField = search
        contentStack.addArrangedSubview(search)
        search.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        // Store workflows for filtering
        allWorkflows = stats.workflows

        // Workflow cards container
        let cardsStack = NSStackView()
        cardsStack.orientation = .vertical
        cardsStack.spacing = 8
        cardsStack.alignment = .leading
        cardsStack.translatesAutoresizingMaskIntoConstraints = false
        workflowCardsStack = cardsStack
        contentStack.addArrangedSubview(cardsStack)
        cardsStack.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        // Render initial cards
        renderWorkflowCards(stats.workflows)
    }

    private func makeLegendItem(_ color: NSColor, _ text: String) -> NSView {
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = color.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 8).isActive = true
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 10, weight: .regular)
        label.textColor = theme.textDim
        let stack = NSStackView(views: [dot, label])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.alignment = .centerY
        return stack
    }

    private func makeStatCard(_ value: String, label: String, color: NSColor) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = theme.inputBg.cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor(white: 0.88, alpha: 0.8).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        let valueLabel = NSTextField(labelWithString: value)
        valueLabel.font = .systemFont(ofSize: 20, weight: .bold)
        valueLabel.textColor = color
        valueLabel.alignment = .center
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(valueLabel)

        let nameLabel = NSTextField(labelWithString: label)
        nameLabel.font = .systemFont(ofSize: 8, weight: .semibold)
        nameLabel.textColor = theme.textDim
        nameLabel.alignment = .center
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)

        NSLayoutConstraint.activate([
            valueLabel.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            valueLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            nameLabel.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            nameLabel.topAnchor.constraint(equalTo: valueLabel.bottomAnchor, constant: 2),
            nameLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
        ])

        return card
    }

    private func addSetupCard() {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = theme.inputBg.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: "Connect n8n")
        titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = theme.textPrimary
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(titleLabel)

        let descLabel = NSTextField(wrappingLabelWithString: "Create ~/.claude/n8n-config.json with:\n{\"baseUrl\": \"http://localhost:5678\", \"apiKey\": \"...\"}")
        descLabel.font = .monospacedSystemFont(ofSize: 9.5, weight: .regular)
        descLabel.textColor = theme.textDim
        descLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(descLabel)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            descLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            descLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            descLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            descLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
        ])

        contentStack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    @objc private func openN8nEditor() {
        guard let config = readConfig() else { return }
        if let url = URL(string: config.url) {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Workflow Card Helpers

    private func makeWorkflowCard(_ workflow: WorkflowInfo) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.backgroundColor = NSColor(white: 0.97, alpha: 1.0).cgColor
        card.layer?.cornerRadius = 10
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor(white: 0.88, alpha: 0.8).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        // ── Left side: status dot + name/webhook ──
        let statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.layer?.backgroundColor = (workflow.active
            ? NSColor(red: 0.18, green: 0.72, blue: 0.42, alpha: 1.0)
            : NSColor(white: 0.72, alpha: 1.0)).cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = NSTextField(labelWithString: workflow.name)
        nameLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        nameLabel.textColor = theme.textPrimary
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        let statusText = NSTextField(labelWithString: workflow.active ? "Active" : "Inactive")
        statusText.font = .systemFont(ofSize: 9, weight: .medium)
        statusText.textColor = workflow.active
            ? NSColor(red: 0.13, green: 0.6, blue: 0.35, alpha: 1.0)
            : NSColor(white: 0.55, alpha: 1.0)
        statusText.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(statusDot)
        card.addSubview(nameLabel)
        card.addSubview(statusText)

        // Webhook ID (if present)
        var webhookLabel: NSTextField?
        if let whId = workflow.webhookId, !whId.isEmpty {
            let wh = NSTextField(labelWithString: "webhook: \(whId)")
            wh.font = .monospacedSystemFont(ofSize: 9, weight: .regular)
            wh.textColor = theme.textDim
            wh.lineBreakMode = .byTruncatingTail
            wh.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(wh)
            webhookLabel = wh
        }

        // ── Right side: action buttons ──
        let btnStack = NSStackView()
        btnStack.orientation = .horizontal
        btnStack.spacing = 6
        btnStack.alignment = .centerY
        btnStack.translatesAutoresizingMaskIntoConstraints = false

        // Toggle button (activate/deactivate)
        let toggleBtn = NSButton()
        toggleBtn.bezelStyle = .inline
        toggleBtn.isBordered = false
        toggleBtn.wantsLayer = true
        toggleBtn.translatesAutoresizingMaskIntoConstraints = false
        toggleBtn.tag = Int(workflow.id) ?? 0

        if workflow.active {
            toggleBtn.title = "Deactivate"
            toggleBtn.font = .systemFont(ofSize: 10, weight: .medium)
            toggleBtn.contentTintColor = NSColor(red: 0.7, green: 0.45, blue: 0.05, alpha: 1.0)
            toggleBtn.layer?.backgroundColor = NSColor(red: 0.98, green: 0.93, blue: 0.82, alpha: 1.0).cgColor
            toggleBtn.layer?.borderWidth = 0.5
            toggleBtn.layer?.borderColor = NSColor(red: 0.92, green: 0.82, blue: 0.6, alpha: 1.0).cgColor
            toggleBtn.layer?.cornerRadius = 6
            toggleBtn.target = self
            toggleBtn.action = #selector(deactivateWorkflow(_:))
        } else {
            toggleBtn.title = "Activate"
            toggleBtn.font = .systemFont(ofSize: 10, weight: .medium)
            toggleBtn.contentTintColor = NSColor(red: 0.1, green: 0.5, blue: 0.28, alpha: 1.0)
            toggleBtn.layer?.backgroundColor = NSColor(red: 0.88, green: 0.96, blue: 0.90, alpha: 1.0).cgColor
            toggleBtn.layer?.borderWidth = 0.5
            toggleBtn.layer?.borderColor = NSColor(red: 0.72, green: 0.88, blue: 0.76, alpha: 1.0).cgColor
            toggleBtn.layer?.cornerRadius = 6
            toggleBtn.target = self
            toggleBtn.action = #selector(activateWorkflow(_:))
        }
        NSLayoutConstraint.activate([
            toggleBtn.heightAnchor.constraint(equalToConstant: 24),
            toggleBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 72),
        ])

        // Open button
        let openBtn = NSButton()
        openBtn.bezelStyle = .inline
        openBtn.isBordered = false
        openBtn.image = NSImage(systemSymbolName: "arrow.up.right.square", accessibilityDescription: "Open")
        openBtn.contentTintColor = theme.textDim
        openBtn.wantsLayer = true
        openBtn.layer?.cornerRadius = 6
        openBtn.layer?.backgroundColor = NSColor(white: 0.93, alpha: 1.0).cgColor
        openBtn.translatesAutoresizingMaskIntoConstraints = false
        openBtn.tag = Int(workflow.id) ?? 0
        openBtn.target = self
        openBtn.action = #selector(openWorkflow(_:))
        NSLayoutConstraint.activate([
            openBtn.widthAnchor.constraint(equalToConstant: 26),
            openBtn.heightAnchor.constraint(equalToConstant: 24),
        ])

        // Delete button
        let deleteBtn = NSButton()
        deleteBtn.bezelStyle = .inline
        deleteBtn.isBordered = false
        deleteBtn.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete")
        deleteBtn.contentTintColor = NSColor(red: 0.75, green: 0.3, blue: 0.3, alpha: 1.0)
        deleteBtn.wantsLayer = true
        deleteBtn.layer?.cornerRadius = 6
        deleteBtn.layer?.backgroundColor = NSColor(red: 0.98, green: 0.93, blue: 0.93, alpha: 1.0).cgColor
        deleteBtn.translatesAutoresizingMaskIntoConstraints = false
        deleteBtn.tag = Int(workflow.id) ?? 0
        deleteBtn.target = self
        deleteBtn.action = #selector(deleteWorkflow(_:))
        NSLayoutConstraint.activate([
            deleteBtn.widthAnchor.constraint(equalToConstant: 26),
            deleteBtn.heightAnchor.constraint(equalToConstant: 24),
        ])

        btnStack.addArrangedSubview(toggleBtn)
        btnStack.addArrangedSubview(openBtn)
        btnStack.addArrangedSubview(deleteBtn)
        card.addSubview(btnStack)

        // ── Layout ──
        let cardHeight: CGFloat = (webhookLabel != nil) ? 62 : 52
        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: cardHeight),

            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),
            statusDot.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            statusDot.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),

            nameLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 8),
            nameLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: btnStack.leadingAnchor, constant: -8),

            statusText.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            statusText.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),

            btnStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            btnStack.centerYAnchor.constraint(equalTo: card.centerYAnchor),
        ])

        if let wh = webhookLabel {
            NSLayoutConstraint.activate([
                wh.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
                wh.topAnchor.constraint(equalTo: statusText.bottomAnchor, constant: 1),
                wh.trailingAnchor.constraint(lessThanOrEqualTo: btnStack.leadingAnchor, constant: -8),
            ])
        }

        return card
    }

    // MARK: - Workflow Search & Rendering

    private func renderWorkflowCards(_ workflows: [WorkflowInfo]) {
        guard let cardsStack = workflowCardsStack else { return }
        cardsStack.arrangedSubviews.forEach { cardsStack.removeArrangedSubview($0); $0.removeFromSuperview() }

        if workflows.isEmpty {
            let empty = NSTextField(labelWithString: "No workflows found")
            empty.font = .systemFont(ofSize: 11, weight: .regular)
            empty.textColor = theme.textDim
            cardsStack.addArrangedSubview(empty)
        } else {
            for workflow in workflows {
                let card = makeWorkflowCard(workflow)
                cardsStack.addArrangedSubview(card)
                card.widthAnchor.constraint(equalTo: cardsStack.widthAnchor).isActive = true
            }
        }
    }

    @objc private func workflowSearchChanged(_ sender: NSSearchField) {
        let query = sender.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
        if query.isEmpty {
            renderWorkflowCards(allWorkflows)
        } else {
            let filtered = allWorkflows.filter {
                $0.name.lowercased().contains(query) ||
                ($0.webhookId?.lowercased().contains(query) ?? false)
            }
            renderWorkflowCards(filtered)
        }
    }

    // MARK: - Workflow Actions

    @objc private func openWorkflow(_ sender: NSButton) {
        guard let config = readConfig() else { return }
        let id = sender.tag
        if let url = URL(string: "\(config.url)/workflow/\(id)") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func activateWorkflow(_ sender: NSButton) {
        let id = String(sender.tag)
        toggleWorkflowActive(id: id, active: true)
    }

    @objc private func deactivateWorkflow(_ sender: NSButton) {
        let id = String(sender.tag)
        toggleWorkflowActive(id: id, active: false)
    }

    @objc private func deleteWorkflow(_ sender: NSButton) {
        let id = String(sender.tag)
        guard let config = readConfig() else { return }

        // Confirm before deleting
        let alert = NSAlert()
        alert.messageText = "Delete Workflow"
        alert.informativeText = "Are you sure you want to delete this workflow? This cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self = self else { return }
                self.apiRequest(url: "\(config.url)/api/v1/workflows/\(id)", method: "DELETE", apiKey: config.apiKey)
                DispatchQueue.main.async { self.reload() }
            }
        }
    }

    @objc private func deactivateAllWorkflows() {
        guard let config = readConfig() else { return }

        let alert = NSAlert()
        alert.messageText = "Deactivate All Workflows"
        alert.informativeText = "Are you sure you want to deactivate all active workflows?"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Deactivate All")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self = self else { return }
                let stats = self.fetchStats()
                for wf in stats.workflows where wf.active {
                    self.toggleWorkflowActive(id: wf.id, active: false)
                }
                DispatchQueue.main.async { self.reload() }
            }
        }
    }

    private func toggleWorkflowActive(id: String, active: Bool) {
        guard let config = readConfig() else { return }
        let body = "{\"active\": \(active)}"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            self.apiRequest(url: "\(config.url)/api/v1/workflows/\(id)", method: "PATCH", apiKey: config.apiKey, body: body)
            DispatchQueue.main.async { self.reload() }
        }
    }

    private func apiRequest(url: String, method: String, apiKey: String, body: String? = nil) {
        guard let reqUrl = URL(string: url) else { return }
        var request = URLRequest(url: reqUrl, timeoutInterval: 8)
        request.httpMethod = method
        request.setValue(apiKey, forHTTPHeaderField: "X-N8N-API-KEY")
        if let body = body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body.data(using: .utf8)
        }

        let semaphore = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { _, _, error in
            if let error = error {
                NSLog("n8n API error: \(error.localizedDescription)")
            }
            semaphore.signal()
        }.resume()
        semaphore.wait()
    }
}

// MARK: - Flipped Views for Scroll

private class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}
