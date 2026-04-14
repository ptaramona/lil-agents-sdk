import AppKit

// MARK: - Jira Ticket Create Panel

/// A modern floating panel for creating Jira tickets, inspired by Linear's issue creation.
class JiraTicketCreatePanel: NSPanel {

    var onCreateTicket: ((String, String, String, String, String, String) -> Void)? // project, summary, description, assignee, priority, issueType

    private let agentName: String
    private let titleField = NSTextField()
    private let descriptionField = NSTextView()
    private let assigneeButton = NSPopUpButton()
    private let projectButton = NSPopUpButton()
    private let priorityButton = NSPopUpButton()
    private let issueTypeButton = NSPopUpButton()

    // Colors matching the HTML design
    private let panelBg = NSColor.white
    private let altBg = NSColor(red: 0.969, green: 0.976, blue: 0.984, alpha: 1.0) // #f7f9fb
    private let borderColor = NSColor(red: 0.867, green: 0.894, blue: 0.925, alpha: 1.0) // #dde4ec
    private let borderSoft = NSColor(red: 0.91, green: 0.933, blue: 0.961, alpha: 1.0) // #e8eef5
    private let textPrimary = NSColor(red: 0.118, green: 0.161, blue: 0.231, alpha: 1.0) // #1e293b
    private let textSecondary = NSColor(red: 0.278, green: 0.333, blue: 0.412, alpha: 1.0) // #475569
    private let textTertiary = NSColor(red: 0.58, green: 0.639, blue: 0.722, alpha: 1.0) // #94a3b8
    private let placeholder = NSColor(red: 0.69, green: 0.737, blue: 0.788, alpha: 1.0) // #b0bcc9
    private let accentBlue = NSColor(red: 0.29, green: 0.424, blue: 0.969, alpha: 1.0) // #4a6cf7
    private let accentBlueDark = NSColor(red: 0.231, green: 0.361, blue: 0.878, alpha: 1.0) // #3b5ce0
    private let greenColor = NSColor(red: 0.133, green: 0.773, blue: 0.369, alpha: 1.0) // #22c55e
    private let redColor = NSColor(red: 0.937, green: 0.267, blue: 0.267, alpha: 1.0) // #ef4444

    // Agent dot colors
    private static let agentDotColors: [String: NSColor] = [
        "Clawrence": NSColor(red: 0.173, green: 0.71, blue: 0.627, alpha: 1.0),  // teal
        "MacGyver": NSColor(red: 0.898, green: 0.529, blue: 0.231, alpha: 1.0),  // orange
        "Jensen": NSColor(red: 0.525, green: 0.447, blue: 0.91, alpha: 1.0),     // purple
        "Clawdia": NSColor(red: 0.878, green: 0.388, blue: 0.584, alpha: 1.0),   // pink
        "Minuel": NSColor(red: 0.353, green: 0.612, blue: 0.961, alpha: 1.0),    // blue
        "Clawrice": NSColor(red: 0.937, green: 0.267, blue: 0.267, alpha: 1.0),  // red
    ]

    init(agentName: String = "clawrence") {
        self.agentName = agentName
        let panelRect = NSRect(x: 0, y: 0, width: 580, height: 480)
        super.init(
            contentRect: panelRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isMovableByWindowBackground = true
        self.level = .floating
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.invalidateShadow()
        self.hidesOnDeactivate = true
        self.becomesKeyOnlyIfNeeded = false

        buildUI()
        center()

        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidResignKey(_:)),
            name: NSWindow.didResignKeyNotification, object: self
        )
    }

    // MARK: - Build UI

    private func buildUI() {
        guard let contentView = self.contentView else { return }
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = panelBg.cgColor
        contentView.layer?.cornerRadius = 16
        contentView.layer?.masksToBounds = true
        contentView.layer?.borderWidth = 0
        // Modal shadow via the panel itself
        self.invalidateShadow()

        // ═══ HEADER (breadcrumb bar) ═══
        let header = NSView()
        header.wantsLayer = true
        header.layer?.backgroundColor = altBg.cgColor
        header.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(header)

        let headerSep = NSView()
        headerSep.wantsLayer = true
        headerSep.layer?.backgroundColor = borderSoft.cgColor
        headerSep.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerSep)

        // Project pill
        stylePopup(projectButton, items: ["BMS"])
        projectButton.translatesAutoresizingMaskIntoConstraints = false
        projectButton.font = .systemFont(ofSize: 12, weight: .bold)
        projectButton.contentTintColor = accentBlue
        projectButton.layer?.backgroundColor = accentBlue.withAlphaComponent(0.06).cgColor
        projectButton.layer?.borderColor = accentBlue.withAlphaComponent(0.12).cgColor
        projectButton.layer?.cornerRadius = 5
        header.addSubview(projectButton)
        loadJiraProjects()

        let sepLabel = NSTextField(labelWithString: "›")
        sepLabel.font = .systemFont(ofSize: 14, weight: .regular)
        sepLabel.textColor = textTertiary
        sepLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(sepLabel)

        let pageLabel = NSTextField(labelWithString: "New issue")
        pageLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        pageLabel.textColor = textPrimary
        pageLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(pageLabel)

        let closeBtn = NSButton()
        closeBtn.bezelStyle = .inline
        closeBtn.isBordered = false
        closeBtn.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")
        closeBtn.contentTintColor = textTertiary
        closeBtn.target = self
        closeBtn.action = #selector(dismissPanel)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        closeBtn.wantsLayer = true
        closeBtn.layer?.cornerRadius = 6
        header.addSubview(closeBtn)

        // ═══ BODY ═══
        let body = NSView()
        body.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(body)

        // Title input
        titleField.translatesAutoresizingMaskIntoConstraints = false
        titleField.font = .systemFont(ofSize: 20, weight: .bold)
        titleField.textColor = textPrimary
        titleField.backgroundColor = .clear
        titleField.isBordered = false
        titleField.isBezeled = false
        titleField.focusRingType = .none
        titleField.placeholderAttributedString = NSAttributedString(
            string: "Issue title",
            attributes: [.foregroundColor: placeholder, .font: NSFont.systemFont(ofSize: 20, weight: .bold)]
        )
        body.addSubview(titleField)

        // Assignment row: "For [Agent] as [Type]"
        let forLabel = NSTextField(labelWithString: "For")
        forLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        forLabel.textColor = textTertiary
        forLabel.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(forLabel)

        stylePopup(assigneeButton, items: ["Clawrence", "MacGyver", "Minuel", "Clawrice", "Clawdia", "Jensen"])
        assigneeButton.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(assigneeButton)

        let asLabel = NSTextField(labelWithString: "as")
        asLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        asLabel.textColor = textTertiary
        asLabel.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(asLabel)

        stylePopup(issueTypeButton, items: ["Task", "Bug", "Feature", "Story"])
        issueTypeButton.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(issueTypeButton)

        // Description container with toolbar
        let descContainer = NSView()
        descContainer.wantsLayer = true
        descContainer.layer?.cornerRadius = 8
        descContainer.layer?.borderWidth = 1
        descContainer.layer?.borderColor = borderSoft.cgColor
        descContainer.layer?.backgroundColor = altBg.cgColor
        descContainer.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(descContainer)

        // Toolbar
        let toolbar = NSView()
        toolbar.wantsLayer = true
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        descContainer.addSubview(toolbar)

        let toolbarSep = NSView()
        toolbarSep.wantsLayer = true
        toolbarSep.layer?.backgroundColor = borderSoft.cgColor
        toolbarSep.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolbarSep)

        // Toolbar buttons
        let toolbarIcons = ["bold", "italic", "chevron.left.forwardslash.chevron.right",
                            "list.bullet", "checkmark.square",
                            "link", "paperclip", "at"]
        let toolbarStack = NSStackView()
        toolbarStack.orientation = .horizontal
        toolbarStack.spacing = 1
        toolbarStack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolbarStack)

        for (i, icon) in toolbarIcons.enumerated() {
            // Add separator after "code" (index 2) and after "checklist" (index 4)
            if i == 3 || i == 5 {
                let sep = NSView()
                sep.wantsLayer = true
                sep.layer?.backgroundColor = borderSoft.cgColor
                sep.translatesAutoresizingMaskIntoConstraints = false
                toolbarStack.addArrangedSubview(sep)
                NSLayoutConstraint.activate([
                    sep.widthAnchor.constraint(equalToConstant: 1),
                    sep.heightAnchor.constraint(equalToConstant: 14),
                ])
            }

            let btn = NSButton()
            btn.bezelStyle = .inline
            btn.isBordered = false
            btn.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            btn.contentTintColor = NSColor(red: 0.72, green: 0.773, blue: 0.827, alpha: 1.0)
            btn.translatesAutoresizingMaskIntoConstraints = false
            toolbarStack.addArrangedSubview(btn)
            NSLayoutConstraint.activate([
                btn.widthAnchor.constraint(equalToConstant: 28),
                btn.heightAnchor.constraint(equalToConstant: 26),
            ])
        }

        // Description text view
        let descScroll = NSScrollView()
        descScroll.translatesAutoresizingMaskIntoConstraints = false
        descScroll.hasVerticalScroller = true
        descScroll.scrollerStyle = .overlay
        descScroll.drawsBackground = false
        descScroll.borderType = .noBorder
        descContainer.addSubview(descScroll)

        descriptionField.isRichText = false
        descriptionField.font = .systemFont(ofSize: 13, weight: .regular)
        descriptionField.textColor = textPrimary
        descriptionField.backgroundColor = .clear
        descriptionField.insertionPointColor = accentBlue
        descriptionField.isVerticallyResizable = true
        descriptionField.isHorizontallyResizable = false
        descriptionField.textContainerInset = NSSize(width: 8, height: 8)
        descriptionField.textContainer?.widthTracksTextView = true
        descScroll.documentView = descriptionField

        // Placeholder for description
        let descPlaceholder = NSTextField(labelWithString: "Add description...")
        descPlaceholder.font = .systemFont(ofSize: 13, weight: .regular)
        descPlaceholder.textColor = placeholder
        descPlaceholder.translatesAutoresizingMaskIntoConstraints = false
        descPlaceholder.tag = 999
        descContainer.addSubview(descPlaceholder)

        // ═══ FOOTER ═══
        let footer = NSView()
        footer.wantsLayer = true
        footer.layer?.backgroundColor = altBg.cgColor
        footer.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(footer)

        let footerSep = NSView()
        footerSep.wantsLayer = true
        footerSep.layer?.backgroundColor = borderColor.cgColor
        footerSep.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(footerSep)

        // Status chip (Todo)
        let statusChip = makeStatusChip()
        statusChip.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(statusChip)

        // Priority popup
        stylePopup(priorityButton, items: ["No Priority", "Urgent", "High", "Medium", "Low"])
        priorityButton.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(priorityButton)

        // Discard button
        let discardBtn = NSButton()
        discardBtn.title = "Discard Draft"
        discardBtn.bezelStyle = .inline
        discardBtn.isBordered = false
        discardBtn.font = .systemFont(ofSize: 12, weight: .semibold)
        discardBtn.contentTintColor = redColor
        discardBtn.target = self
        discardBtn.action = #selector(dismissPanel)
        discardBtn.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(discardBtn)

        // Create button — gradient blue with shadow
        let createBtn = NSButton()
        createBtn.title = ""
        createBtn.bezelStyle = .rounded
        createBtn.isBordered = false
        createBtn.wantsLayer = true
        createBtn.layer?.cornerRadius = 8
        createBtn.layer?.backgroundColor = accentBlue.cgColor
        createBtn.shadow = NSShadow()
        createBtn.layer?.shadowColor = accentBlue.withAlphaComponent(0.3).cgColor
        createBtn.layer?.shadowOffset = CGSize(width: 0, height: 2)
        createBtn.layer?.shadowRadius = 8
        createBtn.layer?.shadowOpacity = 1
        createBtn.target = self
        createBtn.action = #selector(createTicket)
        createBtn.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(createBtn)

        // Create button content (checkmark + text)
        let createStack = NSStackView()
        createStack.orientation = .horizontal
        createStack.spacing = 6
        createStack.alignment = .centerY
        createStack.translatesAutoresizingMaskIntoConstraints = false
        createBtn.addSubview(createStack)
        // Stack doesn't need to intercept clicks — button handles them

        let checkIcon = NSImageView()
        checkIcon.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)
        checkIcon.contentTintColor = .white
        checkIcon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            checkIcon.widthAnchor.constraint(equalToConstant: 14),
            checkIcon.heightAnchor.constraint(equalToConstant: 14),
        ])
        createStack.addArrangedSubview(checkIcon)

        let createLabel = NSTextField(labelWithString: "Create Issue")
        createLabel.font = .systemFont(ofSize: 13, weight: .bold)
        createLabel.textColor = .white
        createStack.addArrangedSubview(createLabel)

        // ═══ LAYOUT ═══
        NSLayoutConstraint.activate([
            // Header
            header.topAnchor.constraint(equalTo: contentView.topAnchor),
            header.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 44),

            headerSep.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            headerSep.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            headerSep.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            headerSep.heightAnchor.constraint(equalToConstant: 1),

            projectButton.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 20),
            projectButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            sepLabel.leadingAnchor.constraint(equalTo: projectButton.trailingAnchor, constant: 8),
            sepLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            pageLabel.leadingAnchor.constraint(equalTo: sepLabel.trailingAnchor, constant: 8),
            pageLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            closeBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            closeBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            closeBtn.widthAnchor.constraint(equalToConstant: 30),
            closeBtn.heightAnchor.constraint(equalToConstant: 30),

            // Body
            body.topAnchor.constraint(equalTo: header.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            body.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            body.bottomAnchor.constraint(equalTo: footer.topAnchor),

            // Title
            titleField.topAnchor.constraint(equalTo: body.topAnchor, constant: 20),
            titleField.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            titleField.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            titleField.heightAnchor.constraint(equalToConstant: 28),

            // Assignment row
            forLabel.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 16),
            forLabel.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            forLabel.centerYAnchor.constraint(equalTo: assigneeButton.centerYAnchor),

            assigneeButton.leadingAnchor.constraint(equalTo: forLabel.trailingAnchor, constant: 8),
            assigneeButton.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 12),

            asLabel.leadingAnchor.constraint(equalTo: assigneeButton.trailingAnchor, constant: 8),
            asLabel.centerYAnchor.constraint(equalTo: assigneeButton.centerYAnchor),

            issueTypeButton.leadingAnchor.constraint(equalTo: asLabel.trailingAnchor, constant: 8),
            issueTypeButton.centerYAnchor.constraint(equalTo: assigneeButton.centerYAnchor),

            // Description container
            descContainer.topAnchor.constraint(equalTo: assigneeButton.bottomAnchor, constant: 16),
            descContainer.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            descContainer.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            descContainer.bottomAnchor.constraint(equalTo: body.bottomAnchor, constant: -16),

            toolbar.topAnchor.constraint(equalTo: descContainer.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: descContainer.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: descContainer.trailingAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 36),

            toolbarSep.bottomAnchor.constraint(equalTo: toolbar.bottomAnchor),
            toolbarSep.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor),
            toolbarSep.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor),
            toolbarSep.heightAnchor.constraint(equalToConstant: 1),

            toolbarStack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 10),
            toolbarStack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            descScroll.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            descScroll.leadingAnchor.constraint(equalTo: descContainer.leadingAnchor),
            descScroll.trailingAnchor.constraint(equalTo: descContainer.trailingAnchor),
            descScroll.bottomAnchor.constraint(equalTo: descContainer.bottomAnchor),

            descPlaceholder.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 12),
            descPlaceholder.leadingAnchor.constraint(equalTo: descContainer.leadingAnchor, constant: 14),

            // Footer
            footer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 48),

            footerSep.topAnchor.constraint(equalTo: footer.topAnchor),
            footerSep.leadingAnchor.constraint(equalTo: footer.leadingAnchor),
            footerSep.trailingAnchor.constraint(equalTo: footer.trailingAnchor),
            footerSep.heightAnchor.constraint(equalToConstant: 1),

            statusChip.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 20),
            statusChip.centerYAnchor.constraint(equalTo: footer.centerYAnchor),

            priorityButton.leadingAnchor.constraint(equalTo: statusChip.trailingAnchor, constant: 10),
            priorityButton.centerYAnchor.constraint(equalTo: footer.centerYAnchor),

            discardBtn.trailingAnchor.constraint(equalTo: createBtn.leadingAnchor, constant: -10),
            discardBtn.centerYAnchor.constraint(equalTo: footer.centerYAnchor),

            createBtn.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -20),
            createBtn.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            createBtn.heightAnchor.constraint(equalToConstant: 34),
            createBtn.widthAnchor.constraint(equalToConstant: 140),

            createStack.centerXAnchor.constraint(equalTo: createBtn.centerXAnchor),
            createStack.centerYAnchor.constraint(equalTo: createBtn.centerYAnchor),
        ])

        descriptionField.delegate = self
    }

    // MARK: - Helpers

    private func makeStatusChip() -> NSView {
        let chip = NSView()
        chip.wantsLayer = true
        chip.layer?.cornerRadius = 14
        chip.layer?.backgroundColor = greenColor.withAlphaComponent(0.08).cgColor
        chip.layer?.borderWidth = 1
        chip.layer?.borderColor = greenColor.withAlphaComponent(0.15).cgColor

        // Ring circle
        let ring = NSView()
        ring.wantsLayer = true
        ring.layer?.cornerRadius = 6
        ring.layer?.borderWidth = 2
        ring.layer?.borderColor = greenColor.cgColor
        ring.layer?.backgroundColor = NSColor.clear.cgColor
        ring.translatesAutoresizingMaskIntoConstraints = false
        chip.addSubview(ring)

        let label = NSTextField(labelWithString: "Todo")
        label.font = .systemFont(ofSize: 11.5, weight: .semibold)
        label.textColor = NSColor(red: 0.086, green: 0.639, blue: 0.243, alpha: 1.0)
        label.translatesAutoresizingMaskIntoConstraints = false
        chip.addSubview(label)

        NSLayoutConstraint.activate([
            ring.leadingAnchor.constraint(equalTo: chip.leadingAnchor, constant: 11),
            ring.centerYAnchor.constraint(equalTo: chip.centerYAnchor),
            ring.widthAnchor.constraint(equalToConstant: 12),
            ring.heightAnchor.constraint(equalToConstant: 12),

            label.leadingAnchor.constraint(equalTo: ring.trailingAnchor, constant: 5),
            label.centerYAnchor.constraint(equalTo: chip.centerYAnchor),
            label.trailingAnchor.constraint(equalTo: chip.trailingAnchor, constant: -11),

            chip.heightAnchor.constraint(equalToConstant: 28),
        ])

        return chip
    }

    private func stylePopup(_ popup: NSPopUpButton, items: [String]) {
        popup.removeAllItems()
        popup.addItems(withTitles: items)
        popup.font = .systemFont(ofSize: 12, weight: .semibold)
        popup.isBordered = false
        (popup.cell as? NSPopUpButtonCell)?.arrowPosition = .arrowAtBottom

        popup.wantsLayer = true
        popup.layer?.cornerRadius = 6
        popup.layer?.backgroundColor = panelBg.cgColor
        popup.layer?.borderWidth = 1
        popup.layer?.borderColor = borderColor.cgColor
        popup.contentTintColor = textPrimary
    }

    // MARK: - Actions

    private func loadJiraProjects() {
        let agent = agentName
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let jiraScript = NSHomeDirectory() + "/.claude/scripts/jira.sh"
            guard FileManager.default.fileExists(atPath: jiraScript) else { return }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/bash")
            proc.arguments = [jiraScript, "projects", agent]
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
            proc.environment = env
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = Pipe()
            try? proc.run()
            proc.waitUntilExit()

            guard let data = pipe.fileHandleForReading.readDataToEndOfFile() as Data?,
                  let output = String(data: data, encoding: .utf8) else { return }

            var projects: [String] = []
            for line in output.components(separatedBy: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty, !trimmed.hasPrefix("ERROR") else { continue }
                if let range = trimmed.range(of: " — ") {
                    projects.append(String(trimmed[trimmed.startIndex..<range.lowerBound]))
                } else {
                    let key = trimmed.components(separatedBy: " ").first ?? trimmed
                    if !key.isEmpty { projects.append(key) }
                }
            }

            guard !projects.isEmpty else { return }

            DispatchQueue.main.async {
                guard let self = self else { return }
                let current = self.projectButton.titleOfSelectedItem
                self.projectButton.removeAllItems()
                self.projectButton.addItems(withTitles: projects)
                if let current = current, projects.contains(current) {
                    self.projectButton.selectItem(withTitle: current)
                }
            }
        }
    }

    @objc private func windowDidResignKey(_ notification: Notification) {
        close()
    }

    @objc private func dismissPanel() {
        close()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func createTicket() {
        let summary = titleField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !summary.isEmpty else {
            titleField.becomeFirstResponder()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                titleField.layer?.borderWidth = 1
                titleField.layer?.borderColor = NSColor.systemRed.cgColor
            } completionHandler: { [weak self] in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    self?.titleField.layer?.borderWidth = 0
                }
            }
            return
        }

        let project = projectButton.titleOfSelectedItem ?? "BMS"
        let description = descriptionField.string.trimmingCharacters(in: .whitespaces)
        let assignee = (assigneeButton.titleOfSelectedItem ?? "Clawrence").lowercased()
        let priority = priorityButton.titleOfSelectedItem ?? "Medium"
        let issueType = issueTypeButton.titleOfSelectedItem ?? "Task"

        onCreateTicket?(project, summary, description, assignee, priority, issueType)
        close()
    }
}

// MARK: - NSTextViewDelegate (placeholder toggle)

extension JiraTicketCreatePanel: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        guard let cv = contentView else { return }
        if let placeholder = cv.viewWithTag(999) {
            placeholder.isHidden = !descriptionField.string.isEmpty
        }
    }
}
