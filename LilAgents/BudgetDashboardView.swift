import AppKit

// MARK: - Budget Report Models

private struct AgentBudgetInfo {
    let name: String
    let spentCents: Double
    let budgetCents: Double
    let pct: Double
    let status: String
    let paused: Bool
    let eventCount: Int
    let lastEvent: String
}

private struct ModelCostInfo {
    let name: String
    let spentCents: Double
    let color: NSColor
}

private struct ProviderCostInfo {
    let name: String
    let spentCents: Double
}

// Provider quota JSON format (read from ~/.claude/provider-quotas.json):
// {
//   "anthropic": {
//     "requests_used": 450,
//     "requests_limit": 1000,
//     "tokens_used": 80000,
//     "tokens_limit": 100000,
//     "yesterday_avg_requests": 400
//   },
//   "openai": {
//     "requests_used": 100,
//     "requests_limit": 500,
//     "tokens_used": 20000,
//     "tokens_limit": 50000,
//     "yesterday_avg_requests": 90
//   }
// }
private struct ProviderQuotaInfo {
    let name: String
    let requestsUsed: Int
    let requestsLimit: Int
    let tokensUsed: Int
    let tokensLimit: Int
    let yesterdayAvgRequests: Int
}

private struct BudgetReport {
    let month: String
    let agents: [AgentBudgetInfo]
    let totalSpentCents: Double
    let totalBudgetCents: Double
    let modelCosts: [ModelCostInfo]
    let providerCosts: [ProviderCostInfo]
}

// MARK: - Date Range Selection

private enum BudgetDateRange: Int, CaseIterable {
    case today = 0
    case week = 1
    case mtd = 2
    case ytd = 3

    var label: String {
        switch self {
        case .today: return "Today"
        case .week: return "Week"
        case .mtd: return "MTD"
        case .ytd: return "YTD"
        }
    }
}

// MARK: - Budget Dashboard View

class BudgetDashboardView: NSView {
    private let theme: PopoverTheme
    private let contentStack = NSStackView()
    private var isLoading = false
    private var report: BudgetReport?
    private var selectedDateRange: BudgetDateRange = .mtd
    private var providerQuotas: [ProviderQuotaInfo] = []

    private static let budgetScript: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/.claude/scripts/budget-tracker.sh"
    }()

    private static let providerQuotasPath: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/.claude/provider-quotas.json"
    }()

    // Model bar chart colors
    private static let modelColors: [String: NSColor] = [
        "claude-opus-4-6":   NSColor(red: 0.30, green: 0.50, blue: 0.90, alpha: 1.0),  // blue
        "claude-sonnet-4-6": NSColor(red: 0.60, green: 0.35, blue: 0.80, alpha: 1.0),  // purple
        "claude-haiku-4-5":  NSColor(red: 0.30, green: 0.70, blue: 0.45, alpha: 1.0),  // green
    ]

    // Agent display colors
    private static let agentColors: [String: NSColor] = [
        "clawrence": NSColor(red: 0.55, green: 0.75, blue: 0.95, alpha: 1.0),
        "minuel":    NSColor(red: 0.95, green: 0.55, blue: 0.65, alpha: 1.0),
        "clawrice":  NSColor(red: 0.65, green: 0.85, blue: 0.65, alpha: 1.0),
        "macgyver":  NSColor(red: 0.95, green: 0.75, blue: 0.3, alpha: 1.0),
        "clawdia":   NSColor(red: 0.85, green: 0.65, blue: 0.95, alpha: 1.0),
        "jensen":    NSColor(red: 0.75, green: 0.75, blue: 0.75, alpha: 1.0),
    ]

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

    // MARK: - Public

    func reload() {
        guard !isLoading else { return }
        isLoading = true
        renderContent()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let report = self.fetchReport()
            let quotas = self.fetchProviderQuotas()

            DispatchQueue.main.async {
                self.report = report
                self.providerQuotas = quotas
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

        let headerLabel = NSTextField(labelWithString: "BUDGET & COSTS")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        // Date range segmented control
        let dateRangeControl = NSSegmentedControl(
            labels: BudgetDateRange.allCases.map { $0.label },
            trackingMode: .selectOne,
            target: self,
            action: #selector(dateRangeChanged(_:))
        )
        dateRangeControl.selectedSegment = selectedDateRange.rawValue
        dateRangeControl.segmentStyle = .capsule
        dateRangeControl.controlSize = .mini
        dateRangeControl.font = NSFont.systemFont(ofSize: 8, weight: .medium)
        dateRangeControl.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(dateRangeControl)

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

        let clip = BudgetFlippedClip()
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

            dateRangeControl.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            dateRangeControl.trailingAnchor.constraint(equalTo: refreshButton.leadingAnchor, constant: -6),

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

    @objc private func dateRangeChanged(_ sender: NSSegmentedControl) {
        if let range = BudgetDateRange(rawValue: sender.selectedSegment) {
            selectedDateRange = range
            // When the budget-tracker.sh supports date range args, pass selectedDateRange here.
            // For now, re-fetch with the same data and display the selected range label.
            reload()
        }
    }

    @objc private func setBudgetTapped() {
        let alert = NSAlert()
        alert.messageText = "Set Agent Budget"
        alert.informativeText = "Enter agent name and monthly budget in cents (e.g. 5000 = $50.00):"
        alert.addButton(withTitle: "Set")
        alert.addButton(withTitle: "Cancel")

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 56))

        let agentField = NSTextField(frame: NSRect(x: 0, y: 30, width: 300, height: 24))
        agentField.placeholderString = "Agent name (e.g. clawrence)"
        container.addSubview(agentField)

        let budgetField = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        budgetField.placeholderString = "Budget in cents (e.g. 5000)"
        container.addSubview(budgetField)

        alert.accessoryView = container

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            let agent = agentField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let budget = budgetField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !agent.isEmpty, !budget.isEmpty, Int(budget) != nil else { return }

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                _ = self?.runScript(args: ["set-budget", agent, budget])
                DispatchQueue.main.async {
                    self?.reload()
                }
            }
        }
    }

    // MARK: - Rendering

    private func renderContent() {
        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if isLoading {
            let loadingLabel = NSTextField(labelWithString: "Loading budget data...")
            loadingLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            loadingLabel.textColor = theme.textDim
            loadingLabel.translatesAutoresizingMaskIntoConstraints = false
            contentStack.addArrangedSubview(loadingLabel)
            return
        }

        guard let report = report else {
            let errorLabel = NSTextField(labelWithString: "Could not load budget data. Check that budget-tracker.sh exists.")
            errorLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            errorLabel.textColor = theme.errorColor
            errorLabel.translatesAutoresizingMaskIntoConstraints = false
            contentStack.addArrangedSubview(errorLabel)
            return
        }

        // Date range indicator
        let rangeLabel = NSTextField(labelWithString: "Showing: \(selectedDateRange.label)")
        rangeLabel.font = NSFont.systemFont(ofSize: 8, weight: .medium)
        rangeLabel.textColor = theme.textDim
        rangeLabel.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(rangeLabel)

        renderSummaryRow(report)
        renderSeparator()

        // Cost by Model section
        renderSectionHeader("COST BY MODEL")
        renderModelCostBar(report)
        renderSeparator()

        // Cost by Provider section
        renderSectionHeader("COST BY PROVIDER")
        renderProviderCosts(report)
        renderSeparator()

        // Provider Quotas section
        renderSectionHeader("PROVIDER QUOTAS")
        renderProviderQuotas()
        renderSeparator()

        // Agent cards
        renderSectionHeader("AGENTS")
        for agent in report.agents {
            renderAgentCard(agent)
        }

        renderSeparator()

        let setBudgetButton = makeActionButton(title: "Set Budget", action: #selector(setBudgetTapped))
        contentStack.addArrangedSubview(setBudgetButton)
    }

    private func renderSectionHeader(_ title: String) {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        label.textColor = NSColor(white: 0.45, alpha: 1.0)
        label.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(label)
    }

    private func renderSummaryRow(_ report: BudgetReport) {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 12
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false

        let totalSpent = String(format: "$%.2f", report.totalSpentCents / 100.0)
        row.addArrangedSubview(makeSummaryCell(title: "Total Spend", value: totalSpent))

        let budgetPct: String
        if report.totalBudgetCents > 0 {
            budgetPct = String(format: "%.1f%%", (report.totalSpentCents / report.totalBudgetCents) * 100.0)
        } else {
            budgetPct = "N/A"
        }
        row.addArrangedSubview(makeSummaryCell(title: "Budget Used", value: budgetPct))

        let activeCount = report.agents.filter { !$0.paused }.count
        row.addArrangedSubview(makeSummaryCell(title: "Active Agents", value: "\(activeCount)"))

        contentStack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    private func makeSummaryCell(title: String, value: String) -> NSView {
        let cell = NSView()
        cell.wantsLayer = true
        cell.layer?.cornerRadius = 10
        cell.layer?.backgroundColor = NSColor.white.cgColor
        cell.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        cell.layer?.borderWidth = 0.5
        cell.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        cell.layer?.shadowOffset = CGSize(width: 0, height: 1)
        cell.layer?.shadowRadius = 3
        cell.layer?.shadowOpacity = 1
        cell.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        titleLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(titleLabel)

        let valueLabel = NSTextField(labelWithString: value)
        valueLabel.font = NSFont.systemFont(ofSize: 13, weight: .bold)
        valueLabel.textColor = theme.textPrimary
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(valueLabel)

        NSLayoutConstraint.activate([
            cell.heightAnchor.constraint(equalToConstant: 42),
            titleLabel.topAnchor.constraint(equalTo: cell.topAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            valueLabel.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -6),
            valueLabel.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
        ])

        return cell
    }

    // MARK: - Cost by Model (Stacked Bar Chart)

    private func renderModelCostBar(_ report: BudgetReport) {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = NSColor.white.cgColor
        card.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.translatesAutoresizingMaskIntoConstraints = false

        let models = report.modelCosts
        let totalModelCost = models.reduce(0.0) { $0 + $1.spentCents }

        // Stacked bar background
        let barBg = NSView()
        barBg.wantsLayer = true
        barBg.layer?.cornerRadius = 3
        barBg.layer?.backgroundColor = theme.popoverBg.withAlphaComponent(0.5).cgColor
        barBg.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(barBg)

        // Create stacked segments inside barBg
        // We build them left-to-right using a running offset tracked via constraints
        var previousTrailing: NSLayoutXAxisAnchor = barBg.leadingAnchor
        var segmentViews: [NSView] = []

        for model in models {
            let fraction = totalModelCost > 0 ? CGFloat(model.spentCents / totalModelCost) : 0
            guard fraction > 0 else { continue }

            let segment = NSView()
            segment.wantsLayer = true
            segment.layer?.backgroundColor = model.color.cgColor
            segment.translatesAutoresizingMaskIntoConstraints = false
            barBg.addSubview(segment)

            NSLayoutConstraint.activate([
                segment.leadingAnchor.constraint(equalTo: previousTrailing),
                segment.topAnchor.constraint(equalTo: barBg.topAnchor),
                segment.bottomAnchor.constraint(equalTo: barBg.bottomAnchor),
                segment.widthAnchor.constraint(equalTo: barBg.widthAnchor, multiplier: fraction),
            ])

            // Round corners on first and last segments
            if model.name == models.first?.name {
                segment.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
                segment.layer?.cornerRadius = 3
            }
            if model.name == models.last?.name {
                segment.layer?.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
                segment.layer?.cornerRadius = 3
            }

            previousTrailing = segment.trailingAnchor
            segmentViews.append(segment)
        }

        // Legend rows below the bar
        let legendStack = NSStackView()
        legendStack.orientation = .vertical
        legendStack.spacing = 3
        legendStack.alignment = .leading
        legendStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(legendStack)

        for model in models {
            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 6
            row.alignment = .centerY
            row.translatesAutoresizingMaskIntoConstraints = false

            let colorDot = NSView()
            colorDot.wantsLayer = true
            colorDot.layer?.cornerRadius = 3
            colorDot.layer?.backgroundColor = model.color.cgColor
            colorDot.translatesAutoresizingMaskIntoConstraints = false
            colorDot.widthAnchor.constraint(equalToConstant: 6).isActive = true
            colorDot.heightAnchor.constraint(equalToConstant: 6).isActive = true
            row.addArrangedSubview(colorDot)

            let nameLabel = NSTextField(labelWithString: model.name)
            nameLabel.font = NSFont.systemFont(ofSize: 9, weight: .medium)
            nameLabel.textColor = theme.textPrimary
            nameLabel.translatesAutoresizingMaskIntoConstraints = false
            row.addArrangedSubview(nameLabel)

            let costStr = String(format: "$%.2f", model.spentCents / 100.0)
            let pctStr: String
            if totalModelCost > 0 {
                pctStr = String(format: " (%.0f%%)", (model.spentCents / totalModelCost) * 100.0)
            } else {
                pctStr = ""
            }
            let costLabel = NSTextField(labelWithString: "\(costStr)\(pctStr)")
            costLabel.font = NSFont.monospacedSystemFont(ofSize: 9, weight: .medium)
            costLabel.textColor = theme.textDim
            costLabel.translatesAutoresizingMaskIntoConstraints = false
            row.addArrangedSubview(costLabel)

            legendStack.addArrangedSubview(row)
        }

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: CGFloat(56 + models.count * 16)),

            barBg.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            barBg.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            barBg.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            barBg.heightAnchor.constraint(equalToConstant: 6),

            legendStack.topAnchor.constraint(equalTo: barBg.bottomAnchor, constant: 8),
            legendStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            legendStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ])

        contentStack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    // MARK: - Cost by Provider

    private func renderProviderCosts(_ report: BudgetReport) {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false

        for provider in report.providerCosts {
            let card = NSView()
            card.wantsLayer = true
            card.layer?.cornerRadius = 10
            card.layer?.backgroundColor = NSColor.white.cgColor
            card.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
            card.layer?.borderWidth = 0.5
            card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
            card.layer?.shadowOffset = CGSize(width: 0, height: 1)
            card.layer?.shadowRadius = 3
            card.layer?.shadowOpacity = 1
            card.translatesAutoresizingMaskIntoConstraints = false

            let nameLabel = NSTextField(labelWithString: provider.name)
            nameLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
            nameLabel.textColor = theme.textPrimary
            nameLabel.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(nameLabel)

            let costStr = String(format: "$%.2f", provider.spentCents / 100.0)
            let costLabel = NSTextField(labelWithString: costStr)
            costLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)
            costLabel.textColor = theme.textPrimary
            costLabel.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(costLabel)

            NSLayoutConstraint.activate([
                card.heightAnchor.constraint(equalToConstant: 42),
                nameLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),
                nameLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
                costLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
                costLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            ])

            row.addArrangedSubview(card)
        }

        contentStack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    // MARK: - Provider Quotas

    private func renderProviderQuotas() {
        if providerQuotas.isEmpty {
            let placeholder = NSView()
            placeholder.wantsLayer = true
            placeholder.layer?.cornerRadius = 10
            placeholder.layer?.backgroundColor = NSColor.white.cgColor
            placeholder.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
            placeholder.layer?.borderWidth = 0.5
            placeholder.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
            placeholder.layer?.shadowOffset = CGSize(width: 0, height: 1)
            placeholder.layer?.shadowRadius = 3
            placeholder.layer?.shadowOpacity = 1
            placeholder.translatesAutoresizingMaskIntoConstraints = false

            let msgLabel = NSTextField(labelWithString: "No quota data -- run provider-monitor to enable")
            msgLabel.font = NSFont.systemFont(ofSize: 9, weight: .regular)
            msgLabel.textColor = theme.textDim
            msgLabel.translatesAutoresizingMaskIntoConstraints = false
            placeholder.addSubview(msgLabel)

            NSLayoutConstraint.activate([
                placeholder.heightAnchor.constraint(equalToConstant: 32),
                msgLabel.centerYAnchor.constraint(equalTo: placeholder.centerYAnchor),
                msgLabel.leadingAnchor.constraint(equalTo: placeholder.leadingAnchor, constant: 10),
            ])

            contentStack.addArrangedSubview(placeholder)
            placeholder.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
            return
        }

        for quota in providerQuotas {
            renderQuotaCard(quota)
        }
    }

    private func renderQuotaCard(_ quota: ProviderQuotaInfo) {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = NSColor.white.cgColor
        card.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.translatesAutoresizingMaskIntoConstraints = false

        // Status calculation
        let requestPct = quota.requestsLimit > 0 ? Double(quota.requestsUsed) / Double(quota.requestsLimit) : 0
        let tokenPct = quota.tokensLimit > 0 ? Double(quota.tokensUsed) / Double(quota.tokensLimit) : 0
        let maxPct = max(requestPct, tokenPct)

        let statusColor: NSColor
        if maxPct > 0.9 {
            statusColor = theme.errorColor
        } else if maxPct > 0.7 {
            statusColor = NSColor(red: 0.95, green: 0.75, blue: 0.3, alpha: 1.0)
        } else {
            statusColor = theme.successColor
        }

        // Status dot
        let statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.layer?.backgroundColor = statusColor.cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(statusDot)

        // Provider name
        let nameLabel = NSTextField(labelWithString: quota.name.capitalized)
        nameLabel.font = NSFont.systemFont(ofSize: 10, weight: .bold)
        nameLabel.textColor = theme.textPrimary
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)

        // Trend indicator
        let trendStr: String
        if quota.yesterdayAvgRequests > 0 {
            if quota.requestsUsed > quota.yesterdayAvgRequests {
                trendStr = "^ up"
            } else if quota.requestsUsed < quota.yesterdayAvgRequests {
                trendStr = "v down"
            } else {
                trendStr = "- flat"
            }
        } else {
            trendStr = "-- no trend"
        }
        let trendLabel = NSTextField(labelWithString: trendStr)
        trendLabel.font = NSFont.systemFont(ofSize: 8, weight: .medium)
        trendLabel.textColor = theme.textDim
        trendLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(trendLabel)

        // Requests usage bar
        let reqLabel = NSTextField(labelWithString: "Requests: \(quota.requestsUsed)/\(quota.requestsLimit)")
        reqLabel.font = NSFont.monospacedSystemFont(ofSize: 8, weight: .medium)
        reqLabel.textColor = theme.textDim
        reqLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(reqLabel)

        let reqBarBg = NSView()
        reqBarBg.wantsLayer = true
        reqBarBg.layer?.cornerRadius = 2
        reqBarBg.layer?.backgroundColor = theme.popoverBg.withAlphaComponent(0.5).cgColor
        reqBarBg.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(reqBarBg)

        let reqBarFill = NSView()
        reqBarFill.wantsLayer = true
        reqBarFill.layer?.cornerRadius = 2
        reqBarFill.layer?.backgroundColor = statusColor.cgColor
        reqBarFill.translatesAutoresizingMaskIntoConstraints = false
        reqBarBg.addSubview(reqBarFill)

        let safeReqPct = CGFloat(min(requestPct, 1.0))

        // Tokens usage bar
        let tokLabel = NSTextField(labelWithString: "Tokens: \(quota.tokensUsed)/\(quota.tokensLimit)")
        tokLabel.font = NSFont.monospacedSystemFont(ofSize: 8, weight: .medium)
        tokLabel.textColor = theme.textDim
        tokLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(tokLabel)

        let tokBarBg = NSView()
        tokBarBg.wantsLayer = true
        tokBarBg.layer?.cornerRadius = 2
        tokBarBg.layer?.backgroundColor = theme.popoverBg.withAlphaComponent(0.5).cgColor
        tokBarBg.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(tokBarBg)

        let tokBarFill = NSView()
        tokBarFill.wantsLayer = true
        tokBarFill.layer?.cornerRadius = 2
        tokBarFill.layer?.backgroundColor = statusColor.cgColor
        tokBarFill.translatesAutoresizingMaskIntoConstraints = false
        tokBarBg.addSubview(tokBarFill)

        let safeTokPct = CGFloat(min(tokenPct, 1.0))

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 88),

            statusDot.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            statusDot.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),

            nameLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 6),
            nameLabel.centerYAnchor.constraint(equalTo: statusDot.centerYAnchor),

            trendLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            trendLabel.centerYAnchor.constraint(equalTo: statusDot.centerYAnchor),

            reqLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            reqLabel.topAnchor.constraint(equalTo: statusDot.bottomAnchor, constant: 8),

            reqBarBg.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            reqBarBg.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            reqBarBg.topAnchor.constraint(equalTo: reqLabel.bottomAnchor, constant: 3),
            reqBarBg.heightAnchor.constraint(equalToConstant: 4),

            reqBarFill.leadingAnchor.constraint(equalTo: reqBarBg.leadingAnchor),
            reqBarFill.topAnchor.constraint(equalTo: reqBarBg.topAnchor),
            reqBarFill.bottomAnchor.constraint(equalTo: reqBarBg.bottomAnchor),
            reqBarFill.widthAnchor.constraint(equalTo: reqBarBg.widthAnchor, multiplier: max(safeReqPct, 0.001)),

            tokLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            tokLabel.topAnchor.constraint(equalTo: reqBarBg.bottomAnchor, constant: 5),

            tokBarBg.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            tokBarBg.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            tokBarBg.topAnchor.constraint(equalTo: tokLabel.bottomAnchor, constant: 3),
            tokBarBg.heightAnchor.constraint(equalToConstant: 4),

            tokBarFill.leadingAnchor.constraint(equalTo: tokBarBg.leadingAnchor),
            tokBarFill.topAnchor.constraint(equalTo: tokBarBg.topAnchor),
            tokBarFill.bottomAnchor.constraint(equalTo: tokBarBg.bottomAnchor),
            tokBarFill.widthAnchor.constraint(equalTo: tokBarBg.widthAnchor, multiplier: max(safeTokPct, 0.001)),
        ])

        contentStack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    // MARK: - Agent Cards

    private func renderAgentCard(_ agent: AgentBudgetInfo) {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = NSColor.white.cgColor
        card.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.translatesAutoresizingMaskIntoConstraints = false

        // Agent name row with colored dot
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = (Self.agentColors[agent.name] ?? theme.accentColor).cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(dot)

        let nameLabel = NSTextField(labelWithString: agent.name.uppercased())
        nameLabel.font = NSFont.systemFont(ofSize: 10, weight: .bold)
        nameLabel.textColor = theme.textPrimary
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)

        // Status pill
        let statusPill = makeStatusPill(agent.status)
        card.addSubview(statusPill)

        // Progress bar background
        let progressBg = NSView()
        progressBg.wantsLayer = true
        progressBg.layer?.cornerRadius = 2
        progressBg.layer?.backgroundColor = theme.popoverBg.withAlphaComponent(0.5).cgColor
        progressBg.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(progressBg)

        // Progress bar fill
        let progressFill = NSView()
        progressFill.wantsLayer = true
        progressFill.layer?.cornerRadius = 2
        progressFill.translatesAutoresizingMaskIntoConstraints = false
        progressBg.addSubview(progressFill)

        let fillPct = min(agent.pct / 100.0, 1.0)
        let fillColor: NSColor
        if agent.pct < 60 {
            fillColor = theme.successColor
        } else if agent.pct < 80 {
            fillColor = NSColor(red: 0.95, green: 0.75, blue: 0.3, alpha: 1.0)
        } else {
            fillColor = theme.errorColor
        }
        progressFill.layer?.backgroundColor = fillColor.cgColor

        // Spend text
        let spentStr = String(format: "$%.2f", agent.spentCents / 100.0)
        let budgetStr = agent.budgetCents > 0 ? String(format: "$%.2f", agent.budgetCents / 100.0) : "No limit"
        let spendLabel = NSTextField(labelWithString: "\(spentStr) / \(budgetStr)")
        spendLabel.font = NSFont.monospacedSystemFont(ofSize: 9, weight: .medium)
        spendLabel.textColor = theme.textDim
        spendLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(spendLabel)

        // Last event timestamp
        let lastEventStr = agent.lastEvent.isEmpty ? "No events" : relativeTime(agent.lastEvent)
        let lastEventLabel = NSTextField(labelWithString: "Last: \(lastEventStr)")
        lastEventLabel.font = NSFont.systemFont(ofSize: 8, weight: .regular)
        lastEventLabel.textColor = theme.textDim
        lastEventLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(lastEventLabel)

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 68),

            dot.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            dot.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),

            nameLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            nameLabel.centerYAnchor.constraint(equalTo: dot.centerYAnchor),

            statusPill.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            statusPill.centerYAnchor.constraint(equalTo: dot.centerYAnchor),

            progressBg.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            progressBg.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            progressBg.topAnchor.constraint(equalTo: dot.bottomAnchor, constant: 8),
            progressBg.heightAnchor.constraint(equalToConstant: 4),

            progressFill.leadingAnchor.constraint(equalTo: progressBg.leadingAnchor),
            progressFill.topAnchor.constraint(equalTo: progressBg.topAnchor),
            progressFill.bottomAnchor.constraint(equalTo: progressBg.bottomAnchor),
            progressFill.widthAnchor.constraint(equalTo: progressBg.widthAnchor, multiplier: CGFloat(fillPct)),

            spendLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            spendLabel.topAnchor.constraint(equalTo: progressBg.bottomAnchor, constant: 5),

            lastEventLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            lastEventLabel.topAnchor.constraint(equalTo: progressBg.bottomAnchor, constant: 5),
        ])

        contentStack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    private func makeStatusPill(_ status: String) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 10
        container.translatesAutoresizingMaskIntoConstraints = false

        let color: NSColor
        let label: String
        switch status {
        case "ok":
            color = theme.successColor
            label = "OK"
        case "warning":
            color = NSColor(red: 0.95, green: 0.75, blue: 0.3, alpha: 1.0)
            label = "WARNING"
        case "exceeded":
            color = theme.errorColor
            label = "EXCEEDED"
        case "paused":
            color = theme.errorColor
            label = "PAUSED"
        default:
            color = theme.textDim
            label = status.uppercased()
        }

        container.layer?.backgroundColor = color.withAlphaComponent(0.15).cgColor

        let text = NSTextField(labelWithString: label)
        text.font = NSFont.systemFont(ofSize: 8, weight: .bold)
        text.textColor = color
        text.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(text)

        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            text.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            text.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
            text.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2),
        ])

        return container
    }

    private func renderSeparator() {
        let sep = NSView()
        sep.wantsLayer = true
        sep.layer?.backgroundColor = NSColor(white: 0.92, alpha: 1.0).cgColor
        sep.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(sep)
        NSLayoutConstraint.activate([
            sep.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            sep.heightAnchor.constraint(equalToConstant: 0.5),
        ])
    }

    private func makeActionButton(title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        button.contentTintColor = theme.accentColor
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    // MARK: - Data Fetching

    private func fetchReport() -> BudgetReport? {
        let output = runScript(args: ["report"])
        guard let output = output, !output.isEmpty else { return nil }
        return parseReport(from: output)
    }

    private func fetchProviderQuotas() -> [ProviderQuotaInfo] {
        let path = Self.providerQuotasPath
        guard FileManager.default.fileExists(atPath: path),
              let data = FileManager.default.contents(atPath: path),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else {
            return []
        }

        var quotas: [ProviderQuotaInfo] = []
        for (name, info) in obj {
            quotas.append(ProviderQuotaInfo(
                name: name,
                requestsUsed: info["requests_used"] as? Int ?? 0,
                requestsLimit: info["requests_limit"] as? Int ?? 0,
                tokensUsed: info["tokens_used"] as? Int ?? 0,
                tokensLimit: info["tokens_limit"] as? Int ?? 0,
                yesterdayAvgRequests: info["yesterday_avg_requests"] as? Int ?? 0
            ))
        }
        // Stable sort: anthropic first, then alphabetical
        quotas.sort { a, b in
            if a.name == "anthropic" { return true }
            if b.name == "anthropic" { return false }
            return a.name < b.name
        }
        return quotas
    }

    private func runScript(args: [String]) -> String? {
        let script = Self.budgetScript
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

    private func parseReport(from json: String) -> BudgetReport? {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let month = obj["month"] as? String ?? ""
        let totalSpent = obj["total_spent_cents"] as? Double ?? 0
        let totalBudget = obj["total_budget_cents"] as? Double ?? 0
        let agentsDict = obj["agents"] as? [String: [String: Any]] ?? [:]

        // Preserve agent order
        let agentOrder = ["clawrence", "minuel", "clawrice", "macgyver", "clawdia", "jensen"]
        var agents: [AgentBudgetInfo] = []

        for name in agentOrder {
            guard let info = agentsDict[name] else { continue }
            agents.append(AgentBudgetInfo(
                name: name,
                spentCents: info["spent_cents"] as? Double ?? 0,
                budgetCents: info["budget_cents"] as? Double ?? 0,
                pct: info["pct"] as? Double ?? 0,
                status: info["status"] as? String ?? "ok",
                paused: info["paused"] as? Bool ?? false,
                eventCount: info["event_count"] as? Int ?? 0,
                lastEvent: info["last_event"] as? String ?? ""
            ))
        }

        // Parse per-model cost breakdown from JSON if available,
        // otherwise estimate from total spend (70% opus, 20% sonnet, 10% haiku)
        let modelCosts: [ModelCostInfo]
        if let byModel = obj["by_model"] as? [String: Double], !byModel.isEmpty {
            modelCosts = [
                ModelCostInfo(name: "claude-opus-4-6",
                              spentCents: byModel["claude-opus-4-6"] ?? 0,
                              color: Self.modelColors["claude-opus-4-6"]!),
                ModelCostInfo(name: "claude-sonnet-4-6",
                              spentCents: byModel["claude-sonnet-4-6"] ?? 0,
                              color: Self.modelColors["claude-sonnet-4-6"]!),
                ModelCostInfo(name: "claude-haiku-4-5",
                              spentCents: byModel["claude-haiku-4-5"] ?? 0,
                              color: Self.modelColors["claude-haiku-4-5"]!),
            ]
        } else {
            // Default estimated distribution
            modelCosts = [
                ModelCostInfo(name: "claude-opus-4-6",
                              spentCents: totalSpent * 0.70,
                              color: Self.modelColors["claude-opus-4-6"]!),
                ModelCostInfo(name: "claude-sonnet-4-6",
                              spentCents: totalSpent * 0.20,
                              color: Self.modelColors["claude-sonnet-4-6"]!),
                ModelCostInfo(name: "claude-haiku-4-5",
                              spentCents: totalSpent * 0.10,
                              color: Self.modelColors["claude-haiku-4-5"]!),
            ]
        }

        // Parse per-provider cost breakdown from JSON if available,
        // otherwise attribute all spend to Anthropic
        let providerCosts: [ProviderCostInfo]
        if let byProvider = obj["by_provider"] as? [String: Double], !byProvider.isEmpty {
            var costs: [ProviderCostInfo] = []
            for (name, cents) in byProvider {
                costs.append(ProviderCostInfo(name: name, spentCents: cents))
            }
            costs.sort { $0.spentCents > $1.spentCents }
            providerCosts = costs
        } else {
            providerCosts = [
                ProviderCostInfo(name: "Anthropic", spentCents: totalSpent),
                ProviderCostInfo(name: "OpenAI", spentCents: 0),
            ]
        }

        return BudgetReport(
            month: month,
            agents: agents,
            totalSpentCents: totalSpent,
            totalBudgetCents: totalBudget,
            modelCosts: modelCosts,
            providerCosts: providerCosts
        )
    }

    // MARK: - Time Formatting

    private func relativeTime(_ dateString: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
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

private class BudgetFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
