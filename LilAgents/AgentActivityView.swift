import AppKit
import Foundation

enum ActivityType {
    case message
    case response
    case toolUse
    case error
}

struct ActivityEntry {
    let timestamp: Date
    let type: ActivityType
    let summary: String
}

/// Shows a chronological log of recent agent activity inside a popover panel.
class AgentActivityView: NSView {
    private let agentDisplayName: String
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private var entries: [ActivityEntry] = []
    private var emptyLabel: NSTextField?
    private var chartContainer: NSView?
    private static let maxEntries = 50
    private static let chartHeight: CGFloat = 30
    private static let chartHours = 12

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f
    }()

    init(frame: NSRect, displayName: String, theme: PopoverTheme) {
        self.agentDisplayName = displayName
        self.theme = theme
        super.init(frame: frame)
        setupViews()
        showEmptyState()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Public

    func addEntry(type: ActivityType, summary: String) {
        let entry = ActivityEntry(timestamp: Date(), type: type, summary: summary)
        entries.append(entry)
        if entries.count > Self.maxEntries {
            entries.removeFirst(entries.count - Self.maxEntries)
        }
        rebuild()
    }

    func clearEntries() {
        entries.removeAll()
        rebuild()
    }

    /// Returns a human-readable string for the most recent activity time
    func lastEntryTime() -> String? {
        guard let last = entries.last else { return nil }
        return Self.timeFormatter.string(from: last.timestamp)
    }

    /// Returns the last N entries as (time, summary) tuples for the right sidebar
    func recentEntries(count: Int = 5) -> [(String, String)] {
        return entries.suffix(count).map { entry in
            (Self.timeFormatter.string(from: entry.timestamp), entry.summary)
        }
    }

    // MARK: - Setup

    private func setupViews() {
        wantsLayer = true

        // Header
        let headerBar = NSView()
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = theme.inputBg.cgColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)

        let headerLabel = NSTextField(labelWithString: "\(agentDisplayName.uppercased()) ACTIVITY")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        // Chart section
        let chart = makeChartSection()
        chart.translatesAutoresizingMaskIntoConstraints = false
        chart.isHidden = true
        addSubview(chart)
        chartContainer = chart

        // Scroll area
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

        let clipView = ActivityFlippedClip()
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

            chart.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 4),
            chart.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            chart.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),

            scrollView.topAnchor.constraint(equalTo: chart.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    // MARK: - Rendering

    private func rebuild() {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        emptyLabel = nil
        updateChartSection()

        if entries.isEmpty {
            showEmptyState()
            return
        }

        for entry in entries.reversed() {
            stackView.addArrangedSubview(makeRow(for: entry))
        }
    }

    private func showEmptyState() {
        let label = NSTextField(labelWithString: "No activity yet.")
        label.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        label.textColor = theme.textDim
        label.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(label)
        emptyLabel = label
    }

    private func makeRow(for entry: ActivityEntry) -> NSView {
        let row = ActivityHoverCardView()
        row.wantsLayer = true
        row.layer?.cornerRadius = 10
        row.layer?.backgroundColor = NSColor.white.cgColor
        row.layer?.borderWidth = 0.5
        row.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        row.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        row.layer?.shadowOffset = CGSize(width: 0, height: 1)
        row.layer?.shadowRadius = 3
        row.layer?.shadowOpacity = 1
        row.translatesAutoresizingMaskIntoConstraints = false

        // Colored dot
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 2
        dot.layer?.backgroundColor = dotColor(for: entry.type).cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(dot)

        // Timestamp
        let timeString = Self.timeFormatter.string(from: entry.timestamp)
        let timeLabel = NSTextField(labelWithString: timeString)
        timeLabel.font = NSFont.systemFont(ofSize: 9, weight: .regular)
        timeLabel.textColor = theme.textDim
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(timeLabel)

        // Summary
        let summaryLabel = NSTextField(labelWithString: entry.summary)
        summaryLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        summaryLabel.textColor = theme.textPrimary
        summaryLabel.maximumNumberOfLines = 2
        summaryLabel.lineBreakMode = .byTruncatingTail
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        summaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        row.addSubview(summaryLabel)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),

            dot.widthAnchor.constraint(equalToConstant: 4),
            dot.heightAnchor.constraint(equalToConstant: 4),
            dot.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),
            dot.centerYAnchor.constraint(equalTo: timeLabel.centerYAnchor),

            timeLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            timeLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 6),
            timeLabel.widthAnchor.constraint(equalToConstant: 52),

            summaryLabel.leadingAnchor.constraint(equalTo: timeLabel.trailingAnchor, constant: 4),
            summaryLabel.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -8),
            summaryLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 6),
            summaryLabel.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -6),
        ])

        return row
    }

    // MARK: - Chart Section

    private func makeChartSection() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.wantsLayer = true
        container.layer?.cornerRadius = 10
        container.layer?.backgroundColor = NSColor.white.cgColor
        container.layer?.borderWidth = 0.5
        container.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        container.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        container.layer?.shadowOffset = CGSize(width: 0, height: 1)
        container.layer?.shadowRadius = 3
        container.layer?.shadowOpacity = 1
        container.heightAnchor.constraint(equalToConstant: Self.chartHeight + 18).isActive = true

        // Compute hourly buckets for the last 12 hours
        let now = Date()
        let calendar = Calendar.current
        var buckets: [[ActivityType: Int]] = Array(repeating: [:], count: Self.chartHours)

        for entry in entries {
            let hoursAgo = calendar.dateComponents([.hour], from: entry.timestamp, to: now).hour ?? Self.chartHours
            let bucketIndex = Self.chartHours - 1 - min(hoursAgo, Self.chartHours - 1)
            if bucketIndex >= 0 && bucketIndex < Self.chartHours {
                buckets[bucketIndex][entry.type, default: 0] += 1
            }
        }

        let maxCount = max(buckets.map { $0.values.reduce(0, +) }.max() ?? 1, 1)

        // Draw stacked bars
        let barAreaWidth: CGFloat = bounds.width - 16 // 8pt padding each side
        let barWidth: CGFloat = max(2, (barAreaWidth / CGFloat(Self.chartHours)) - 2)
        let barSpacing: CGFloat = (barAreaWidth - barWidth * CGFloat(Self.chartHours)) / CGFloat(max(Self.chartHours - 1, 1))
        let typeOrder: [ActivityType] = [.message, .response, .toolUse, .error]

        for (i, bucket) in buckets.enumerated() {
            let total = bucket.values.reduce(0, +)
            let x = CGFloat(i) * (barWidth + barSpacing)

            if total == 0 {
                // Flat gray placeholder bar
                let bar = NSView(frame: NSRect(x: x, y: Self.chartHeight - 2, width: barWidth, height: 2))
                bar.wantsLayer = true
                bar.layer?.backgroundColor = theme.textDim.withAlphaComponent(0.2).cgColor
                bar.layer?.cornerRadius = 1
                container.addSubview(bar)
            } else {
                let totalHeight = (CGFloat(total) / CGFloat(maxCount)) * Self.chartHeight
                var yOffset: CGFloat = Self.chartHeight - totalHeight
                for actType in typeOrder {
                    guard let count = bucket[actType], count > 0 else { continue }
                    let segmentHeight = (CGFloat(count) / CGFloat(maxCount)) * Self.chartHeight
                    let bar = NSView(frame: NSRect(x: x, y: yOffset, width: barWidth, height: segmentHeight))
                    bar.wantsLayer = true
                    bar.layer?.backgroundColor = dotColor(for: actType).cgColor
                    bar.layer?.cornerRadius = 1
                    container.addSubview(bar)
                    yOffset += segmentHeight
                }
            }
        }

        // Stats row
        let msgCount = entries.filter { $0.type == .message }.count
        let resCount = entries.filter { $0.type == .response }.count
        let toolCount = entries.filter { $0.type == .toolUse }.count
        let errCount = entries.filter { $0.type == .error }.count
        let statsText = "Messages: \(msgCount)  |  Responses: \(resCount)  |  Tools: \(toolCount)  |  Errors: \(errCount)"
        let statsLabel = NSTextField(labelWithString: statsText)
        statsLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        statsLabel.textColor = theme.textDim
        statsLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(statsLabel)

        NSLayoutConstraint.activate([
            statsLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            statsLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: Self.chartHeight + 4),
        ])

        return container
    }

    private func updateChartSection() {
        chartContainer?.subviews.forEach { $0.removeFromSuperview() }
        guard let container = chartContainer else { return }
        container.isHidden = entries.isEmpty

        // Recompute and repopulate the chart container
        let fresh = makeChartSection()
        for sub in fresh.subviews {
            sub.removeFromSuperview()
            container.addSubview(sub)
        }
        // Copy frame-based bar subviews and autolayout subviews are transferred above
    }

    private func dotColor(for type: ActivityType) -> NSColor {
        switch type {
        case .message:  return NSColor.systemBlue
        case .response: return NSColor.systemGreen
        case .toolUse:  return NSColor.systemOrange
        case .error:    return NSColor.systemRed
        }
    }
}

private class ActivityHoverCardView: NSView {
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp], owner: self))
    }
    override func mouseEntered(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            layer?.backgroundColor = NSColor(white: 0.975, alpha: 1.0).cgColor
        }
        layer?.shadowRadius = 5
    }
    override func mouseExited(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            layer?.backgroundColor = NSColor.white.cgColor
        }
        layer?.shadowRadius = 3
    }
}

private class ActivityFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
