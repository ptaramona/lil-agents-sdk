import AppKit
import Foundation

/// Calendar view with Day/Week toggle, agent filter pills, and clickable day headers.
class AgentCalendarView: NSView {
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let contentStack = NSStackView()
    private let headerStack = NSStackView()
    private var selectedAgent: String = "all"
    private var viewMode: ViewMode = .week
    private var selectedDayIndex: Int = -1  // -1 = today
    private var filterBar: NSView?
    private var cachedEvents: [CalendarEvent] = []

    enum ViewMode { case day, week }

    struct CalendarEvent {
        let name: String
        let time: String
        let agent: String
        let type: EventType
        let daysOfWeek: [Int]
        let isRecurring: Bool
        var status: String?  // "Running", "Completed", etc.

        enum EventType { case cron, jira }

        init(name: String, time: String, agent: String, type: EventType, daysOfWeek: [Int], isRecurring: Bool = false, status: String? = nil) {
            self.name = name
            self.time = time
            self.agent = agent
            self.type = type
            self.daysOfWeek = daysOfWeek
            self.isRecurring = isRecurring
            self.status = status
        }
    }

    private static let agentColors: [String: NSColor] = [
        "clawrence": NSColor(red: 0.35, green: 0.6, blue: 0.95, alpha: 1.0),   // bright blue
        "minuel":    NSColor(red: 0.95, green: 0.75, blue: 0.3, alpha: 1.0),    // amber
        "clawrice":  NSColor(red: 0.65, green: 0.45, blue: 0.85, alpha: 1.0),   // purple
        "macgyver":  NSColor(red: 0.4, green: 0.8, blue: 0.45, alpha: 1.0),     // green
        "clawdia":   NSColor(red: 0.95, green: 0.4, blue: 0.55, alpha: 1.0),    // pink
        "jensen":    NSColor(red: 0.95, green: 0.6, blue: 0.25, alpha: 1.0),    // orange
    ]

    static func agentColor(for agent: String) -> NSColor {
        agentColors[agent.lowercased()] ?? NSColor.systemGray
    }

    init(frame: NSRect, theme: PopoverTheme) {
        self.theme = theme
        let calendar = Calendar.current
        self.selectedDayIndex = calendar.component(.weekday, from: Date()) - 1
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func setupViews() {
        wantsLayer = true

        headerStack.orientation = .vertical
        headerStack.spacing = 8
        headerStack.alignment = .leading
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerStack)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        addSubview(scrollView)

        contentStack.orientation = .vertical
        contentStack.spacing = 0
        contentStack.alignment = .leading
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        let clipView = FlippedClipView()
        clipView.drawsBackground = false
        clipView.documentView = contentStack
        scrollView.contentView = clipView

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            headerStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            headerStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            scrollView.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: clipView.topAnchor),
            contentStack.leadingAnchor.constraint(equalTo: clipView.leadingAnchor),
            contentStack.widthAnchor.constraint(equalTo: clipView.widthAnchor),
        ])
    }

    // MARK: - Reload

    func reload() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let events = self.fetchAllEvents()
            DispatchQueue.main.async {
                self.cachedEvents = events
                self.buildUI(events: events)
            }
        }
    }

    private func buildUI(events: [CalendarEvent]) {
        headerStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        // ── Title row: "Team calendar" + Day/Week toggle ──
        let titleRow = NSView()
        titleRow.translatesAutoresizingMaskIntoConstraints = false

        let calendar = Calendar.current
        let now = Date()
        let weekday = calendar.component(.weekday, from: now)
        let weekStart = calendar.date(byAdding: .day, value: -(weekday - 1), to: calendar.startOfDay(for: now))!
        let weekEnd = calendar.date(byAdding: .day, value: 6, to: weekStart)!
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        let weekRange = "\(fmt.string(from: weekStart)) – \(fmt.string(from: weekEnd)), \(calendar.component(.year, from: now))"

        let title = NSTextField(labelWithString: "TEAM CALENDAR")
        title.font = .systemFont(ofSize: 9, weight: .bold)
        title.textColor = NSColor(white: 0.45, alpha: 1.0)
        title.translatesAutoresizingMaskIntoConstraints = false
        titleRow.addSubview(title)

        let subtitleText = viewMode == .week ? "Week of \(weekRange)" : "Cron schedules & Jira deadlines"
        let subtitle = NSTextField(labelWithString: subtitleText)
        subtitle.font = .systemFont(ofSize: 10, weight: .regular)
        subtitle.textColor = theme.textDim
        subtitle.translatesAutoresizingMaskIntoConstraints = false
        titleRow.addSubview(subtitle)

        // Day/Week toggle
        let toggle = makeViewModeToggle()
        toggle.translatesAutoresizingMaskIntoConstraints = false
        titleRow.addSubview(toggle)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: titleRow.topAnchor),
            title.leadingAnchor.constraint(equalTo: titleRow.leadingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 1),
            subtitle.leadingAnchor.constraint(equalTo: titleRow.leadingAnchor),
            subtitle.bottomAnchor.constraint(equalTo: titleRow.bottomAnchor),
            toggle.centerYAnchor.constraint(equalTo: titleRow.centerYAnchor),
            toggle.trailingAnchor.constraint(equalTo: titleRow.trailingAnchor),
        ])

        headerStack.addArrangedSubview(titleRow)
        titleRow.widthAnchor.constraint(equalTo: headerStack.widthAnchor).isActive = true

        // ── Agent filter pills ──
        let agents = Array(Set(events.map { $0.agent })).sorted()
        let pillScroll = NSScrollView()
        pillScroll.translatesAutoresizingMaskIntoConstraints = false
        pillScroll.hasHorizontalScroller = false
        pillScroll.hasVerticalScroller = false
        pillScroll.drawsBackground = false

        let btnStack = NSStackView()
        btnStack.orientation = .horizontal
        btnStack.spacing = 6
        btnStack.translatesAutoresizingMaskIntoConstraints = false

        let allBtn = makeFilterButton("All (\(events.count))", tag: "all")
        btnStack.addArrangedSubview(allBtn)
        for agent in agents {
            let count = events.filter { $0.agent == agent }.count
            let displayName = agent.prefix(1).uppercased() + agent.dropFirst()
            btnStack.addArrangedSubview(makeFilterButton(displayName, tag: agent))
        }

        pillScroll.documentView = btnStack
        pillScroll.heightAnchor.constraint(equalToConstant: 30).isActive = true
        headerStack.addArrangedSubview(pillScroll)
        pillScroll.widthAnchor.constraint(equalTo: headerStack.widthAnchor).isActive = true

        // ── Day selector row (always shown) ──
        let dayRow = makeDaySelector()
        headerStack.addArrangedSubview(dayRow)
        dayRow.widthAnchor.constraint(equalTo: headerStack.widthAnchor).isActive = true

        // ── Content ──
        let filtered = selectedAgent == "all" ? events : events.filter { $0.agent == selectedAgent }

        if viewMode == .day {
            buildDayList(events: filtered)
        } else {
            buildWeekGrid(events: filtered)
        }
    }

    // MARK: - View Mode Toggle

    private func makeViewModeToggle() -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 10
        container.layer?.backgroundColor = NSColor(white: 0.94, alpha: 1).cgColor

        let dayBtn = NSButton(frame: NSRect(x: 2, y: 2, width: 42, height: 24))
        dayBtn.bezelStyle = .inline
        dayBtn.isBordered = false
        dayBtn.title = "Day"
        dayBtn.font = .systemFont(ofSize: 10, weight: .medium)
        dayBtn.wantsLayer = true
        dayBtn.target = self
        dayBtn.action = #selector(switchToDay)
        if viewMode == .day {
            dayBtn.layer?.cornerRadius = 8
            dayBtn.layer?.backgroundColor = theme.accentColor.cgColor
            dayBtn.contentTintColor = .white
        } else {
            dayBtn.contentTintColor = theme.textDim
        }
        container.addSubview(dayBtn)

        let weekBtn = NSButton(frame: NSRect(x: 44, y: 2, width: 50, height: 24))
        weekBtn.bezelStyle = .inline
        weekBtn.isBordered = false
        weekBtn.title = "Week"
        weekBtn.font = .systemFont(ofSize: 10, weight: .medium)
        weekBtn.wantsLayer = true
        weekBtn.target = self
        weekBtn.action = #selector(switchToWeek)
        if viewMode == .week {
            weekBtn.layer?.cornerRadius = 8
            weekBtn.layer?.backgroundColor = theme.accentColor.cgColor
            weekBtn.contentTintColor = .white
        } else {
            weekBtn.contentTintColor = theme.textDim
        }
        container.addSubview(weekBtn)

        container.translatesAutoresizingMaskIntoConstraints = false
        container.widthAnchor.constraint(equalToConstant: 96).isActive = true
        container.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return container
    }

    @objc private func switchToDay() {
        viewMode = .day
        buildUI(events: cachedEvents)
    }

    @objc private func switchToWeek() {
        viewMode = .week
        buildUI(events: cachedEvents)
    }

    // MARK: - Day Selector

    private func makeDaySelector() -> NSView {
        let row = NSView()
        row.wantsLayer = true
        row.layer?.cornerRadius = 10
        row.layer?.borderWidth = 0.5
        row.layer?.borderColor = NSColor(white: 0.90, alpha: 1).cgColor
        row.layer?.backgroundColor = NSColor.white.cgColor
        row.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        row.layer?.shadowOffset = CGSize(width: 0, height: 1)
        row.layer?.shadowRadius = 3
        row.layer?.shadowOpacity = 1
        row.translatesAutoresizingMaskIntoConstraints = false

        let calendar = Calendar.current
        let now = Date()
        let todayIdx = calendar.component(.weekday, from: now) - 1
        let weekday = calendar.component(.weekday, from: now)
        let weekStart = calendar.date(byAdding: .day, value: -(weekday - 1), to: calendar.startOfDay(for: now))!

        let dayNames = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
        let colWidth: CGFloat = 70

        // Previous week button
        let prevBtn = NSButton(frame: NSRect(x: 4, y: 4, width: 28, height: 28))
        prevBtn.bezelStyle = .inline
        prevBtn.isBordered = false
        prevBtn.title = "‹"
        prevBtn.font = .systemFont(ofSize: 16, weight: .medium)
        prevBtn.contentTintColor = theme.textDim
        row.addSubview(prevBtn)

        var x: CGFloat = 36
        for dayIdx in 0..<7 {
            let date = calendar.date(byAdding: .day, value: dayIdx, to: weekStart)!
            let dayNum = calendar.component(.day, from: date)
            let isToday = dayIdx == todayIdx
            let isSelected = dayIdx == selectedDayIndex

            let cell = NSView(frame: NSRect(x: x, y: 2, width: colWidth, height: 44))
            cell.wantsLayer = true

            if isSelected && viewMode == .day {
                cell.layer?.cornerRadius = 8
                cell.layer?.backgroundColor = theme.accentColor.cgColor
            }

            // Vertical separator between days
            if dayIdx > 0 {
                let vSep = NSView(frame: NSRect(x: 0, y: 4, width: 0.5, height: 36))
                vSep.wantsLayer = true
                vSep.layer?.backgroundColor = NSColor(white: 0.92, alpha: 1).cgColor
                cell.addSubview(vSep)
            }

            let nameLabel = NSTextField(labelWithString: dayNames[dayIdx])
            nameLabel.font = .systemFont(ofSize: 9, weight: .semibold)
            nameLabel.textColor = isSelected && viewMode == .day ? .white : theme.textDim
            nameLabel.alignment = .center
            nameLabel.frame = NSRect(x: 0, y: 24, width: colWidth, height: 14)
            cell.addSubview(nameLabel)

            let numLabel = NSTextField(labelWithString: "\(dayNum)")
            numLabel.font = .systemFont(ofSize: 14, weight: isToday ? .bold : .medium)
            numLabel.textColor = isSelected && viewMode == .day ? .white : (isToday ? theme.accentColor : theme.textPrimary)
            numLabel.alignment = .center
            numLabel.frame = NSRect(x: 0, y: 4, width: colWidth, height: 20)
            cell.addSubview(numLabel)

            // Click handler
            let click = NSClickGestureRecognizer(target: self, action: #selector(dayTapped(_:)))
            cell.addGestureRecognizer(click)
            cell.identifier = NSUserInterfaceItemIdentifier("\(dayIdx)")

            row.addSubview(cell)
            x += colWidth + 4
        }

        // Next week button
        let nextBtn = NSButton(frame: NSRect(x: x + 4, y: 4, width: 28, height: 28))
        nextBtn.bezelStyle = .inline
        nextBtn.isBordered = false
        nextBtn.title = "›"
        nextBtn.font = .systemFont(ofSize: 16, weight: .medium)
        nextBtn.contentTintColor = theme.textDim
        row.addSubview(nextBtn)

        row.heightAnchor.constraint(equalToConstant: 48).isActive = true
        return row
    }

    @objc private func dayTapped(_ sender: NSClickGestureRecognizer) {
        guard let tag = sender.view?.identifier?.rawValue, let idx = Int(tag) else { return }
        selectedDayIndex = idx
        viewMode = .day
        buildUI(events: cachedEvents)
    }

    // MARK: - Day List View

    private func buildDayList(events: [CalendarEvent]) {
        let dayEvents = events.filter { $0.daysOfWeek.contains(selectedDayIndex) }
            .sorted { $0.time < $1.time }

        if dayEvents.isEmpty {
            let empty = NSTextField(labelWithString: "No events scheduled")
            empty.font = .systemFont(ofSize: 11, weight: .regular)
            empty.textColor = theme.textDim
            empty.alignment = .center
            empty.translatesAutoresizingMaskIntoConstraints = false
            let wrapper = NSView()
            wrapper.translatesAutoresizingMaskIntoConstraints = false
            wrapper.addSubview(empty)
            NSLayoutConstraint.activate([
                empty.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
                empty.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 30),
                empty.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -30),
            ])
            contentStack.addArrangedSubview(wrapper)
            wrapper.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
            return
        }

        for event in dayEvents {
            let row = makeDayEventRow(event)
            contentStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        }

        // Footer: count + running
        let footer = NSView()
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.wantsLayer = true
        footer.layer?.backgroundColor = NSColor(white: 0.97, alpha: 1).cgColor
        footer.layer?.cornerRadius = 10

        let leftLabel = NSTextField(labelWithString: "\(dayEvents.count) scheduled today")
        leftLabel.font = .systemFont(ofSize: 10, weight: .medium)
        leftLabel.textColor = theme.textDim
        leftLabel.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(leftLabel)

        let runningCount = dayEvents.filter { $0.isRecurring }.count
        let rightLabel = NSTextField(labelWithString: "\(runningCount) running now")
        rightLabel.font = .systemFont(ofSize: 10, weight: .medium)
        rightLabel.textColor = theme.accentColor
        rightLabel.alignment = .right
        rightLabel.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(rightLabel)

        NSLayoutConstraint.activate([
            leftLabel.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 16),
            leftLabel.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            rightLabel.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -16),
            rightLabel.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            footer.heightAnchor.constraint(equalToConstant: 32),
        ])

        contentStack.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    private func makeDayEventRow(_ event: CalendarEvent) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let agentColor = Self.agentColor(for: event.agent)

        // Separator line at top
        let sep = NSView()
        sep.wantsLayer = true
        sep.layer?.backgroundColor = NSColor(white: 0.9, alpha: 1).cgColor
        sep.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(sep)

        // Color dot
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = agentColor.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(dot)

        // Time column
        let timeLabel = NSTextField(labelWithString: event.isRecurring ? "Every\n\(event.time.replacingOccurrences(of: "Every ", with: ""))" : event.time)
        timeLabel.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        timeLabel.textColor = theme.textDim
        timeLabel.maximumNumberOfLines = 2
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(timeLabel)

        // Name + agent
        let nameLabel = NSTextField(labelWithString: event.name)
        nameLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        nameLabel.textColor = event.type == .jira ? agentColor : theme.textPrimary
        nameLabel.maximumNumberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(nameLabel)

        let agentLabel = NSTextField(labelWithString: event.agent.prefix(1).uppercased() + event.agent.dropFirst())
        agentLabel.font = .systemFont(ofSize: 10, weight: .regular)
        agentLabel.textColor = theme.textDim
        agentLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(agentLabel)

        // Status pill
        let statusText = event.isRecurring ? "Running" : (event.status ?? (event.type == .jira ? "Due" : "Scheduled"))
        let statusPill = NSView()
        statusPill.wantsLayer = true
        statusPill.layer?.cornerRadius = 6
        statusPill.translatesAutoresizingMaskIntoConstraints = false

        let statusLabel = NSTextField(labelWithString: statusText)
        statusLabel.font = .systemFont(ofSize: 9, weight: .medium)
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusPill.addSubview(statusLabel)

        switch statusText {
        case "Running":
            statusPill.layer?.backgroundColor = NSColor(red: 0.9, green: 0.96, blue: 0.9, alpha: 1).cgColor
            statusLabel.textColor = NSColor(red: 0.15, green: 0.55, blue: 0.25, alpha: 1)
        case "Completed":
            statusPill.layer?.backgroundColor = NSColor(red: 0.93, green: 0.96, blue: 0.93, alpha: 1).cgColor
            statusLabel.textColor = NSColor(red: 0.2, green: 0.5, blue: 0.3, alpha: 1)
        case "Due":
            statusPill.layer?.backgroundColor = agentColor.withAlphaComponent(0.1).cgColor
            statusLabel.textColor = agentColor
        default:
            statusPill.layer?.backgroundColor = NSColor(white: 0.93, alpha: 1).cgColor
            statusLabel.textColor = theme.textDim
        }

        row.addSubview(statusPill)

        NSLayoutConstraint.activate([
            sep.topAnchor.constraint(equalTo: row.topAnchor),
            sep.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            sep.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
            sep.heightAnchor.constraint(equalToConstant: 0.5),

            dot.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            dot.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),

            timeLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            timeLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            timeLabel.widthAnchor.constraint(equalToConstant: 55),

            nameLabel.leadingAnchor.constraint(equalTo: timeLabel.trailingAnchor, constant: 12),
            nameLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusPill.leadingAnchor, constant: -8),

            agentLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            agentLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
            agentLabel.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -12),

            statusPill.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
            statusPill.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: statusPill.leadingAnchor, constant: 10),
            statusLabel.trailingAnchor.constraint(equalTo: statusPill.trailingAnchor, constant: -10),
            statusLabel.topAnchor.constraint(equalTo: statusPill.topAnchor, constant: 4),
            statusLabel.bottomAnchor.constraint(equalTo: statusPill.bottomAnchor, constant: -4),

            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 52),
        ])

        return row
    }

    // MARK: - Week Grid View

    private func buildWeekGrid(events: [CalendarEvent]) {
        let grid = buildCalendarGrid(events: events)
        contentStack.addArrangedSubview(grid)
        grid.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    private func buildCalendarGrid(events: [CalendarEvent]) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 10
        container.layer?.borderWidth = 0.5
        container.layer?.borderColor = NSColor(white: 0.90, alpha: 1).cgColor
        container.layer?.backgroundColor = NSColor.white.cgColor
        container.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        container.layer?.shadowOffset = CGSize(width: 0, height: 1)
        container.layer?.shadowRadius = 3
        container.layer?.shadowOpacity = 1
        container.translatesAutoresizingMaskIntoConstraints = false

        let dayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let calendar = Calendar.current
        let today = calendar.component(.weekday, from: Date()) - 1

        let colCount = 7
        var columns: [NSView] = []

        for dayIdx in 0..<colCount {
            let col = NSView()
            col.wantsLayer = true
            col.translatesAutoresizingMaskIntoConstraints = false

            let isToday = dayIdx == today

            // Day header with background
            let headerBg = NSView()
            headerBg.wantsLayer = true
            headerBg.layer?.backgroundColor = isToday
                ? theme.accentColor.withAlphaComponent(0.08).cgColor
                : NSColor(white: 0.96, alpha: 1).cgColor
            headerBg.translatesAutoresizingMaskIntoConstraints = false
            col.addSubview(headerBg)

            let headerText = isToday ? "● \(dayNames[dayIdx])" : dayNames[dayIdx]
            let header = NSTextField(labelWithString: headerText)
            header.font = .systemFont(ofSize: 9, weight: isToday ? .bold : .semibold)
            header.textColor = isToday ? theme.accentColor : theme.textDim
            header.alignment = .center
            header.translatesAutoresizingMaskIntoConstraints = false
            headerBg.addSubview(header)

            NSLayoutConstraint.activate([
                headerBg.topAnchor.constraint(equalTo: col.topAnchor),
                headerBg.leadingAnchor.constraint(equalTo: col.leadingAnchor),
                headerBg.trailingAnchor.constraint(equalTo: col.trailingAnchor),
                headerBg.heightAnchor.constraint(equalToConstant: 24),
                header.centerXAnchor.constraint(equalTo: headerBg.centerXAnchor),
                header.centerYAnchor.constraint(equalTo: headerBg.centerYAnchor),
            ])

            // Separator below header
            let sep = NSView()
            sep.wantsLayer = true
            sep.layer?.backgroundColor = NSColor(white: 0.92, alpha: 1).cgColor
            sep.translatesAutoresizingMaskIntoConstraints = false
            col.addSubview(sep)
            NSLayoutConstraint.activate([
                sep.topAnchor.constraint(equalTo: headerBg.bottomAnchor),
                sep.leadingAnchor.constraint(equalTo: col.leadingAnchor),
                sep.trailingAnchor.constraint(equalTo: col.trailingAnchor),
                sep.heightAnchor.constraint(equalToConstant: 0.5),
            ])

            let dayEvents = events.filter { $0.daysOfWeek.contains(dayIdx) }
            var lastAnchor = sep.bottomAnchor

            for event in dayEvents {
                let card = makeEventCard(event)
                col.addSubview(card)
                NSLayoutConstraint.activate([
                    card.topAnchor.constraint(equalTo: lastAnchor, constant: 3),
                    card.leadingAnchor.constraint(equalTo: col.leadingAnchor, constant: 2),
                    card.trailingAnchor.constraint(equalTo: col.trailingAnchor, constant: -2),
                ])
                lastAnchor = card.bottomAnchor
            }

            lastAnchor.constraint(equalTo: col.bottomAnchor, constant: -8).isActive = true
            columns.append(col)
        }

        for (i, col) in columns.enumerated() {
            container.addSubview(col)
            NSLayoutConstraint.activate([
                col.topAnchor.constraint(equalTo: container.topAnchor),
                col.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            if i == 0 {
                col.leadingAnchor.constraint(equalTo: container.leadingAnchor).isActive = true
            } else {
                col.leadingAnchor.constraint(equalTo: columns[i-1].trailingAnchor).isActive = true
                col.widthAnchor.constraint(equalTo: columns[0].widthAnchor).isActive = true

                // Vertical border between columns
                let vSep = NSView()
                vSep.wantsLayer = true
                vSep.layer?.backgroundColor = NSColor(white: 0.92, alpha: 1).cgColor
                vSep.translatesAutoresizingMaskIntoConstraints = false
                container.addSubview(vSep)
                NSLayoutConstraint.activate([
                    vSep.widthAnchor.constraint(equalToConstant: 0.5),
                    vSep.topAnchor.constraint(equalTo: container.topAnchor),
                    vSep.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                    vSep.leadingAnchor.constraint(equalTo: col.leadingAnchor),
                ])
            }
            if i == colCount - 1 {
                col.trailingAnchor.constraint(equalTo: container.trailingAnchor).isActive = true
            }
        }

        container.heightAnchor.constraint(greaterThanOrEqualToConstant: 100).isActive = true
        return container
    }

    private func makeEventCard(_ event: CalendarEvent) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 6
        let tint = Self.agentColor(for: event.agent)
        card.layer?.backgroundColor = tint.withAlphaComponent(0.1).cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = tint.withAlphaComponent(0.3).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = NSTextField(labelWithString: event.name)
        nameLabel.font = .systemFont(ofSize: 8.5, weight: .semibold)
        nameLabel.textColor = theme.textPrimary
        nameLabel.maximumNumberOfLines = 2
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)

        let timeLabel = NSTextField(labelWithString: event.time)
        timeLabel.font = .systemFont(ofSize: 8, weight: .medium)
        timeLabel.textColor = tint
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(timeLabel)

        NSLayoutConstraint.activate([
            nameLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 3),
            nameLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 3),
            nameLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -3),
            timeLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
            timeLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 3),
            timeLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -3),
        ])

        return card
    }

    // MARK: - Filter

    private func makeFilterButton(_ title: String, tag: String) -> NSView {
        let isSelected = tag == selectedAgent
        let pill = NSView()
        pill.wantsLayer = true
        pill.layer?.cornerRadius = 12
        pill.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 10, weight: isSelected ? .bold : .medium)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(label)

        if isSelected {
            pill.layer?.backgroundColor = theme.accentColor.cgColor
            label.textColor = .white
        } else {
            pill.layer?.backgroundColor = NSColor.clear.cgColor
            pill.layer?.borderWidth = 0.5
            pill.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
            label.textColor = theme.textPrimary
        }

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: pill.topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -5),
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(filterPillTapped(_:)))
        pill.addGestureRecognizer(click)
        pill.identifier = NSUserInterfaceItemIdentifier(tag)

        return pill
    }

    @objc private func filterPillTapped(_ sender: NSClickGestureRecognizer) {
        guard let tag = sender.view?.identifier?.rawValue else { return }
        selectedAgent = tag
        buildUI(events: cachedEvents)
    }

    // MARK: - Data Fetching

    private func fetchAllEvents() -> [CalendarEvent] {
        var events: [CalendarEvent] = []
        let agents = ["clawrence", "minuel", "clawrice", "macgyver", "clawdia", "jensen"]

        events += scanLaunchdCrons()

        for agent in agents {
            events += fetchJiraEvents(agent: agent)
        }

        return events
    }

    private func scanLaunchdCrons() -> [CalendarEvent] {
        var events: [CalendarEvent] = []
        let dir = NSHomeDirectory() + "/Library/LaunchAgents"

        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
        for file in files where file.hasSuffix(".plist") {
            let path = dir + "/" + file
            guard let dict = NSDictionary(contentsOfFile: path),
                  let label = dict["Label"] as? String else { continue }

            let lower = label.lowercased()
            guard lower.contains("claude") || lower.contains("agent") || lower.contains("lil") else { continue }

            var timeStr = ""
            var agent = "system"
            var isRecurring = false

            if let cal = dict["StartCalendarInterval"] as? [String: Any] {
                let hour = cal["Hour"] as? Int ?? 0
                let minute = cal["Minute"] as? Int ?? 0
                timeStr = formatTime(hour: hour, minute: minute)
            } else if let intervals = dict["StartCalendarInterval"] as? [[String: Any]], let first = intervals.first {
                let hour = first["Hour"] as? Int ?? 0
                let minute = first["Minute"] as? Int ?? 0
                timeStr = formatTime(hour: hour, minute: minute)
            } else if let interval = dict["StartInterval"] as? Int {
                let hours = interval / 3600
                timeStr = hours > 0 ? "Every \(hours)h" : "Every \(interval/60)m"
                isRecurring = true
            } else {
                continue
            }

            for a in ["clawrence", "minuel", "clawrice", "macgyver", "clawdia", "jensen"] {
                if lower.contains(a) { agent = a; break }
            }

            let name = label
                .replacingOccurrences(of: "com.claude.", with: "")
                .replacingOccurrences(of: "com.lilagents.", with: "")
                .replacingOccurrences(of: "-", with: " ")

            events.append(CalendarEvent(
                name: name,
                time: timeStr,
                agent: agent,
                type: .cron,
                daysOfWeek: [0, 1, 2, 3, 4, 5, 6],
                isRecurring: isRecurring
            ))
        }

        return events
    }

    private func fetchJiraEvents(agent: String) -> [CalendarEvent] {
        let envPath = NSHomeDirectory() + "/.claude/scripts/jira-env.sh"
        guard let envData = try? String(contentsOfFile: envPath, encoding: .utf8) else { return [] }

        var email = "", token = "", baseUrl = ""
        for line in envData.components(separatedBy: "\n") {
            if line.contains("JIRA_EMAIL=") { email = line.components(separatedBy: "\"").dropFirst().first.map { String($0) } ?? "" }
            if line.contains("JIRA_API_TOKEN=") { token = line.components(separatedBy: "\"").dropFirst().first.map { String($0) } ?? "" }
            if line.contains("JIRA_BASE_URL=") { baseUrl = line.components(separatedBy: "\"").dropFirst().first.map { String($0) } ?? "" }
        }

        guard !email.isEmpty, !token.isEmpty, !baseUrl.isEmpty else { return [] }

        let jql = "labels = agent-\(agent) AND duedate is not EMPTY AND status != Done ORDER BY duedate ASC"
        let payload: [String: Any] = ["jql": jql, "fields": ["summary", "duedate", "status"], "maxResults": 20]
        guard let payloadData = try? JSONSerialization.data(withJSONObject: payload) else { return [] }

        guard let url = URL(string: "\(baseUrl)/rest/api/3/search/jql") else { return [] }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let authString = "\(email):\(token)"
        if let authData = authString.data(using: .utf8) {
            request.setValue("Basic \(authData.base64EncodedString())", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = payloadData

        let semaphore = DispatchSemaphore(value: 0)
        var events: [CalendarEvent] = []

        URLSession.shared.dataTask(with: request) { data, _, _ in
            defer { semaphore.signal() }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let issues = json["issues"] as? [[String: Any]] else { return }

            let calendar = Calendar.current
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"

            let now = Date()
            let wd = calendar.component(.weekday, from: now)
            guard let weekStart = calendar.date(byAdding: .day, value: -(wd - 1), to: calendar.startOfDay(for: now)),
                  let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart) else { return }

            for issue in issues {
                let fields = issue["fields"] as? [String: Any] ?? [:]
                guard let dueDateStr = fields["duedate"] as? String,
                      let dueDate = dateFormatter.date(from: dueDateStr) else { continue }

                guard dueDate >= weekStart && dueDate < weekEnd else { continue }

                let dayOfWeek = calendar.component(.weekday, from: dueDate) - 1
                let summary = fields["summary"] as? String ?? "Untitled"
                let key = issue["key"] as? String ?? ""
                let statusObj = fields["status"] as? [String: Any]
                let statusName = statusObj?["name"] as? String

                events.append(CalendarEvent(
                    name: "\(key): \(summary)",
                    time: "Due",
                    agent: agent,
                    type: .jira,
                    daysOfWeek: [dayOfWeek],
                    status: statusName
                ))
            }
        }.resume()

        semaphore.wait()
        return events
    }

    private func formatTime(hour: Int, minute: Int) -> String {
        let period = hour >= 12 ? "PM" : "AM"
        let h = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour)
        return String(format: "%d:%02d %@", h, minute, period)
    }
}

/// A flipped clip view so document content pins to the top instead of the bottom.
private class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}
