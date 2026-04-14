import AppKit

/// Shows scheduled jobs for an agent — both launchd persistent jobs and active Claude cron tasks.
class AgentCronView: NSView {
    private let agentName: String
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let refreshButton = NSButton()

    // Inline form state
    private var formPanel: NSView?
    private var isFormVisible = false

    // Form fields (kept as ivars so addJobTapped/createJob can access them)
    private var labelField: NSTextField?
    private var scriptField: NSTextField?
    private var intervalField: NSTextField?
    private var unitPopup: NSPopUpButton?
    private var hourField: NSTextField?
    private var minuteField: NSTextField?

    // Webhook form fields
    private var triggerSegment: NSSegmentedControl?
    private var cronFieldsContainer: NSView?
    private var webhookFieldsContainer: NSView?
    private var webhookURLField: NSTextField?
    private var authPopup: NSPopUpButton?
    private var tokenSecretField: NSTextField?
    private var tokenSecretContainer: NSView?
    private var generatedToken: String = ""

    struct CronJob {
        let name: String
        let schedule: String
        let description: String
        let source: String // "launchd", "claude", "webhook"
        let isActive: Bool
        let webhookURL: String? // non-nil for webhook jobs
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

        // Header
        let headerBar = NSView()
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = theme.inputBg.cgColor
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)

        let headerLabel = NSTextField(labelWithString: "SCHEDULED JOBS")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        let addButton = NSButton()
        addButton.bezelStyle = .inline
        addButton.isBordered = false
        addButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "Add job")
        addButton.contentTintColor = theme.textDim
        addButton.target = self
        addButton.action = #selector(addJobTapped)
        addButton.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(addButton)

        refreshButton.bezelStyle = .inline
        refreshButton.isBordered = false
        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")
        refreshButton.contentTintColor = theme.textDim
        refreshButton.target = self
        refreshButton.action = #selector(reload)
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(refreshButton)

        // Scroll area
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        addSubview(scrollView)

        stackView.orientation = .vertical
        stackView.spacing = 6
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let clipView = CronFlippedClip()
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

            addButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -10),
            addButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            addButton.widthAnchor.constraint(equalToConstant: 20),
            addButton.heightAnchor.constraint(equalToConstant: 20),

            refreshButton.trailingAnchor.constraint(equalTo: addButton.leadingAnchor, constant: -6),
            refreshButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 20),
            refreshButton.heightAnchor.constraint(equalToConstant: 20),

            scrollView.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    // MARK: - Token Generation

    private func generateToken() -> String {
        return String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(32)).lowercased()
    }

    private func maskedToken(_ token: String) -> String {
        if token.count > 8 {
            return String(token.prefix(8)) + "..."
        }
        return token
    }

    // MARK: - Inline New Job Form

    @objc private func addJobTapped() {
        if isFormVisible {
            hideForm()
        } else {
            showForm()
        }
    }

    private func showForm() {
        guard formPanel == nil else { return }
        isFormVisible = true
        generatedToken = generateToken()

        let panel = NSView()
        panel.wantsLayer = true
        panel.layer?.cornerRadius = 10
        panel.layer?.backgroundColor = NSColor.white.cgColor
        panel.layer?.borderWidth = 0.5
        panel.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        panel.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        panel.layer?.shadowOffset = CGSize(width: 0, height: 1)
        panel.layer?.shadowRadius = 3
        panel.layer?.shadowOpacity = 1
        panel.translatesAutoresizingMaskIntoConstraints = false

        // --- Trigger type segmented control ---
        let segment = NSSegmentedControl(labels: ["Cron Schedule", "Webhook Trigger"], trackingMode: .selectOne, target: self, action: #selector(triggerTypeChanged(_:)))
        segment.selectedSegment = 0
        segment.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        segment.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(segment)
        self.triggerSegment = segment

        // --- Job label field ---
        let lField = NSTextField()
        lField.placeholderString = "Job label (e.g. com.claude.my-task)"
        lField.font = .systemFont(ofSize: 11)
        lField.textColor = theme.textPrimary
        lField.backgroundColor = NSColor(white: 0.96, alpha: 1.0)
        lField.drawsBackground = true
        lField.isBordered = true
        lField.isEditable = true
        lField.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(lField)
        self.labelField = lField

        // --- Script path field ---
        let sField = NSTextField()
        sField.placeholderString = "Script path (e.g. ~/.claude/scripts/my-task.sh)"
        sField.font = .systemFont(ofSize: 11)
        sField.textColor = theme.textPrimary
        sField.backgroundColor = NSColor(white: 0.96, alpha: 1.0)
        sField.drawsBackground = true
        sField.isBordered = true
        sField.isEditable = true
        sField.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(sField)
        self.scriptField = sField

        // --- Cron fields container ---
        let cronContainer = NSView()
        cronContainer.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(cronContainer)
        self.cronFieldsContainer = cronContainer

        buildCronFields(in: cronContainer)

        // --- Webhook fields container (hidden by default) ---
        let webhookContainer = NSView()
        webhookContainer.translatesAutoresizingMaskIntoConstraints = false
        webhookContainer.isHidden = true
        panel.addSubview(webhookContainer)
        self.webhookFieldsContainer = webhookContainer

        buildWebhookFields(in: webhookContainer)

        // --- Action buttons ---
        let createBtn = NSButton(title: "Create", target: self, action: #selector(createJobFromForm))
        createBtn.bezelStyle = .inline
        createBtn.isBordered = true
        createBtn.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        createBtn.contentTintColor = theme.accentColor
        createBtn.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(createBtn)

        let cancelBtn = NSButton(title: "Cancel", target: self, action: #selector(cancelForm))
        cancelBtn.bezelStyle = .inline
        cancelBtn.isBordered = true
        cancelBtn.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        cancelBtn.contentTintColor = theme.textDim
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(cancelBtn)

        // --- Layout ---
        NSLayoutConstraint.activate([
            // Segmented control
            segment.topAnchor.constraint(equalTo: panel.topAnchor, constant: 10),
            segment.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 10),
            segment.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -10),

            // Label field
            lField.topAnchor.constraint(equalTo: segment.bottomAnchor, constant: 8),
            lField.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 10),
            lField.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -10),
            lField.heightAnchor.constraint(equalToConstant: 22),

            // Script path field
            sField.topAnchor.constraint(equalTo: lField.bottomAnchor, constant: 6),
            sField.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 10),
            sField.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -10),
            sField.heightAnchor.constraint(equalToConstant: 22),

            // Cron fields container
            cronContainer.topAnchor.constraint(equalTo: sField.bottomAnchor, constant: 4),
            cronContainer.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            cronContainer.trailingAnchor.constraint(equalTo: panel.trailingAnchor),

            // Webhook fields container (overlaps cron container, only one visible at a time)
            webhookContainer.topAnchor.constraint(equalTo: sField.bottomAnchor, constant: 4),
            webhookContainer.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            webhookContainer.trailingAnchor.constraint(equalTo: panel.trailingAnchor),

            // Action buttons — anchored to whichever container is taller
            createBtn.topAnchor.constraint(greaterThanOrEqualTo: cronContainer.bottomAnchor, constant: 10),
            createBtn.topAnchor.constraint(greaterThanOrEqualTo: webhookContainer.bottomAnchor, constant: 10),
            createBtn.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -10),
            createBtn.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -10),

            cancelBtn.centerYAnchor.constraint(equalTo: createBtn.centerYAnchor),
            cancelBtn.trailingAnchor.constraint(equalTo: createBtn.leadingAnchor, constant: -8),
        ])

        self.formPanel = panel

        // Insert at the top of the stack view
        stackView.insertArrangedSubview(panel, at: 0)
        panel.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    private func buildCronFields(in container: NSView) {
        // --- Preset buttons row ---
        let presetStack = NSStackView()
        presetStack.orientation = .horizontal
        presetStack.spacing = 6
        presetStack.translatesAutoresizingMaskIntoConstraints = false

        let presetLabel = NSTextField(labelWithString: "PRESETS")
        presetLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        presetLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        presetLabel.translatesAutoresizingMaskIntoConstraints = false
        presetStack.addArrangedSubview(presetLabel)

        let presetTitles = ["Every 30m", "Hourly", "Daily 9am", "Weekdays 9am"]
        for (index, title) in presetTitles.enumerated() {
            let btn = NSButton(title: title, target: self, action: #selector(presetTapped(_:)))
            btn.bezelStyle = .inline
            btn.isBordered = true
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 6
            btn.font = NSFont.systemFont(ofSize: 9, weight: .medium)
            btn.contentTintColor = theme.accentColor
            btn.tag = index
            btn.translatesAutoresizingMaskIntoConstraints = false
            presetStack.addArrangedSubview(btn)
        }
        container.addSubview(presetStack)

        // --- Schedule section ---
        let schedTitle = NSTextField(labelWithString: "SCHEDULE")
        schedTitle.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        schedTitle.textColor = NSColor(white: 0.45, alpha: 1.0)
        schedTitle.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(schedTitle)

        // Interval row: "Every [N] [minutes|hours]"
        let intervalLabel = NSTextField(labelWithString: "Every")
        intervalLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        intervalLabel.textColor = theme.textPrimary
        intervalLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(intervalLabel)

        let iField = NSTextField()
        iField.placeholderString = "30"
        iField.font = .systemFont(ofSize: 11)
        iField.textColor = theme.textPrimary
        iField.backgroundColor = NSColor(white: 0.96, alpha: 1.0)
        iField.drawsBackground = true
        iField.isBordered = true
        iField.isEditable = true
        iField.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(iField)
        self.intervalField = iField

        let uPopup = NSPopUpButton()
        uPopup.addItems(withTitles: ["minutes", "hours"])
        uPopup.font = .systemFont(ofSize: 11)
        uPopup.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(uPopup)
        self.unitPopup = uPopup

        // Daily at row: "Daily at HH : MM"
        let dailyLabel = NSTextField(labelWithString: "Daily at")
        dailyLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        dailyLabel.textColor = theme.textPrimary
        dailyLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(dailyLabel)

        let hField = NSTextField()
        hField.placeholderString = "HH"
        hField.font = .systemFont(ofSize: 11)
        hField.textColor = theme.textPrimary
        hField.backgroundColor = NSColor(white: 0.96, alpha: 1.0)
        hField.drawsBackground = true
        hField.isBordered = true
        hField.isEditable = true
        hField.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(hField)
        self.hourField = hField

        let colonLabel = NSTextField(labelWithString: ":")
        colonLabel.font = NSFont.systemFont(ofSize: 11, weight: .bold)
        colonLabel.textColor = theme.textPrimary
        colonLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(colonLabel)

        let mField = NSTextField()
        mField.placeholderString = "MM"
        mField.font = .systemFont(ofSize: 11)
        mField.textColor = theme.textPrimary
        mField.backgroundColor = NSColor(white: 0.96, alpha: 1.0)
        mField.drawsBackground = true
        mField.isBordered = true
        mField.isEditable = true
        mField.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(mField)
        self.minuteField = mField

        NSLayoutConstraint.activate([
            // Presets row
            presetStack.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            presetStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            presetStack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -10),

            // Schedule title
            schedTitle.topAnchor.constraint(equalTo: presetStack.bottomAnchor, constant: 8),
            schedTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),

            // Interval row
            intervalLabel.topAnchor.constraint(equalTo: schedTitle.bottomAnchor, constant: 6),
            intervalLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            intervalLabel.widthAnchor.constraint(equalToConstant: 36),

            iField.centerYAnchor.constraint(equalTo: intervalLabel.centerYAnchor),
            iField.leadingAnchor.constraint(equalTo: intervalLabel.trailingAnchor, constant: 4),
            iField.widthAnchor.constraint(equalToConstant: 50),
            iField.heightAnchor.constraint(equalToConstant: 22),

            uPopup.centerYAnchor.constraint(equalTo: intervalLabel.centerYAnchor),
            uPopup.leadingAnchor.constraint(equalTo: iField.trailingAnchor, constant: 4),
            uPopup.widthAnchor.constraint(equalToConstant: 80),

            // Daily at row
            dailyLabel.topAnchor.constraint(equalTo: intervalLabel.bottomAnchor, constant: 6),
            dailyLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            dailyLabel.widthAnchor.constraint(equalToConstant: 50),

            hField.centerYAnchor.constraint(equalTo: dailyLabel.centerYAnchor),
            hField.leadingAnchor.constraint(equalTo: dailyLabel.trailingAnchor, constant: 4),
            hField.widthAnchor.constraint(equalToConstant: 36),
            hField.heightAnchor.constraint(equalToConstant: 22),

            colonLabel.centerYAnchor.constraint(equalTo: dailyLabel.centerYAnchor),
            colonLabel.leadingAnchor.constraint(equalTo: hField.trailingAnchor, constant: 2),

            mField.centerYAnchor.constraint(equalTo: dailyLabel.centerYAnchor),
            mField.leadingAnchor.constraint(equalTo: colonLabel.trailingAnchor, constant: 2),
            mField.widthAnchor.constraint(equalToConstant: 36),
            mField.heightAnchor.constraint(equalToConstant: 22),

            dailyLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
        ])
    }

    private func buildWebhookFields(in container: NSView) {
        // Webhook URL label
        let urlTitle = NSTextField(labelWithString: "WEBHOOK URL")
        urlTitle.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        urlTitle.textColor = NSColor(white: 0.45, alpha: 1.0)
        urlTitle.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(urlTitle)

        // Webhook URL field (read-only, monospaced)
        let urlField = NSTextField(labelWithString: "http://localhost:8787/hooks/\(agentName)/...")
        urlField.font = NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
        urlField.textColor = theme.textPrimary
        urlField.backgroundColor = NSColor(white: 0.96, alpha: 1.0)
        urlField.drawsBackground = true
        urlField.isBordered = true
        urlField.isEditable = false
        urlField.isSelectable = true
        urlField.lineBreakMode = .byTruncatingTail
        urlField.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(urlField)
        self.webhookURLField = urlField

        // Copy URL button
        let copyURLBtn = NSButton()
        copyURLBtn.bezelStyle = .inline
        copyURLBtn.isBordered = false
        copyURLBtn.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy URL")
        copyURLBtn.contentTintColor = theme.textDim
        copyURLBtn.target = self
        copyURLBtn.action = #selector(copyWebhookURL)
        copyURLBtn.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(copyURLBtn)

        // Auth method label
        let authLabel = NSTextField(labelWithString: "AUTH METHOD")
        authLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        authLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        authLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(authLabel)

        // Auth popup
        let aPopup = NSPopUpButton()
        aPopup.addItems(withTitles: ["None", "Bearer Token", "HMAC SHA-256"])
        aPopup.font = .systemFont(ofSize: 11)
        aPopup.target = self
        aPopup.action = #selector(authMethodChanged(_:))
        aPopup.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(aPopup)
        self.authPopup = aPopup

        // Token/secret container (hidden by default)
        let tsContainer = NSView()
        tsContainer.translatesAutoresizingMaskIntoConstraints = false
        tsContainer.isHidden = true
        container.addSubview(tsContainer)
        self.tokenSecretContainer = tsContainer

        // Token/secret field (monospaced, masked)
        let tsField = NSTextField(labelWithString: maskedToken(generatedToken))
        tsField.font = NSFont.monospacedSystemFont(ofSize: 8, weight: .regular)
        tsField.textColor = theme.textPrimary
        tsField.backgroundColor = NSColor(white: 0.96, alpha: 1.0)
        tsField.drawsBackground = true
        tsField.isBordered = true
        tsField.isEditable = false
        tsField.isSelectable = true
        tsField.translatesAutoresizingMaskIntoConstraints = false
        tsContainer.addSubview(tsField)
        self.tokenSecretField = tsField

        // Copy token button
        let copyTokenBtn = NSButton()
        copyTokenBtn.bezelStyle = .inline
        copyTokenBtn.isBordered = false
        copyTokenBtn.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy token")
        copyTokenBtn.contentTintColor = theme.textDim
        copyTokenBtn.target = self
        copyTokenBtn.action = #selector(copyToken)
        copyTokenBtn.translatesAutoresizingMaskIntoConstraints = false
        tsContainer.addSubview(copyTokenBtn)

        // Regenerate button
        let regenBtn = NSButton(title: "Regenerate", target: self, action: #selector(regenerateToken))
        regenBtn.bezelStyle = .inline
        regenBtn.isBordered = true
        regenBtn.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        regenBtn.contentTintColor = theme.accentColor
        regenBtn.translatesAutoresizingMaskIntoConstraints = false
        tsContainer.addSubview(regenBtn)

        NSLayoutConstraint.activate([
            // URL title
            urlTitle.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
            urlTitle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),

            // URL field + copy button
            urlField.topAnchor.constraint(equalTo: urlTitle.bottomAnchor, constant: 4),
            urlField.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            urlField.trailingAnchor.constraint(equalTo: copyURLBtn.leadingAnchor, constant: -4),
            urlField.heightAnchor.constraint(equalToConstant: 22),

            copyURLBtn.centerYAnchor.constraint(equalTo: urlField.centerYAnchor),
            copyURLBtn.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            copyURLBtn.widthAnchor.constraint(equalToConstant: 20),
            copyURLBtn.heightAnchor.constraint(equalToConstant: 20),

            // Auth label
            authLabel.topAnchor.constraint(equalTo: urlField.bottomAnchor, constant: 8),
            authLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),

            // Auth popup
            aPopup.topAnchor.constraint(equalTo: authLabel.bottomAnchor, constant: 4),
            aPopup.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            aPopup.widthAnchor.constraint(equalToConstant: 150),

            // Token/secret container
            tsContainer.topAnchor.constraint(equalTo: aPopup.bottomAnchor, constant: 6),
            tsContainer.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            tsContainer.trailingAnchor.constraint(equalTo: container.trailingAnchor),

            tsField.topAnchor.constraint(equalTo: tsContainer.topAnchor),
            tsField.leadingAnchor.constraint(equalTo: tsContainer.leadingAnchor, constant: 10),
            tsField.trailingAnchor.constraint(equalTo: copyTokenBtn.leadingAnchor, constant: -4),
            tsField.heightAnchor.constraint(equalToConstant: 20),

            copyTokenBtn.centerYAnchor.constraint(equalTo: tsField.centerYAnchor),
            copyTokenBtn.trailingAnchor.constraint(equalTo: tsContainer.trailingAnchor, constant: -10),
            copyTokenBtn.widthAnchor.constraint(equalToConstant: 20),
            copyTokenBtn.heightAnchor.constraint(equalToConstant: 20),

            regenBtn.topAnchor.constraint(equalTo: tsField.bottomAnchor, constant: 4),
            regenBtn.leadingAnchor.constraint(equalTo: tsContainer.leadingAnchor, constant: 10),
            regenBtn.bottomAnchor.constraint(equalTo: tsContainer.bottomAnchor),

            // Bottom anchor — when tsContainer is hidden, aPopup is the bottom
            tsContainer.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -6),
            aPopup.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -6),
        ])
    }

    // MARK: - Webhook Form Actions

    @objc private func triggerTypeChanged(_ sender: NSSegmentedControl) {
        let isWebhook = sender.selectedSegment == 1
        cronFieldsContainer?.isHidden = isWebhook
        webhookFieldsContainer?.isHidden = !isWebhook

        if isWebhook {
            updateWebhookURL()
        }
    }

    @objc private func authMethodChanged(_ sender: NSPopUpButton) {
        // 0 = None, 1 = Bearer Token, 2 = HMAC SHA-256
        let showTokenField = sender.indexOfSelectedItem > 0
        tokenSecretContainer?.isHidden = !showTokenField
        if showTokenField {
            tokenSecretField?.stringValue = maskedToken(generatedToken)
        }
    }

    @objc private func copyWebhookURL() {
        let label = labelField?.stringValue.trimmingCharacters(in: .whitespaces) ?? ""
        let jobLabel = label.isEmpty ? "job" : label.replacingOccurrences(of: " ", with: "-").lowercased()
        let url = "http://localhost:8787/hooks/\(agentName)/\(jobLabel)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
    }

    @objc private func copyToken() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(generatedToken, forType: .string)
    }

    @objc private func regenerateToken() {
        generatedToken = generateToken()
        tokenSecretField?.stringValue = maskedToken(generatedToken)
    }

    private func updateWebhookURL() {
        let label = labelField?.stringValue.trimmingCharacters(in: .whitespaces) ?? ""
        let jobLabel = label.isEmpty ? "..." : label.replacingOccurrences(of: " ", with: "-").lowercased()
        webhookURLField?.stringValue = "http://localhost:8787/hooks/\(agentName)/\(jobLabel)"
    }

    private func hideForm() {
        if let panel = formPanel {
            panel.removeFromSuperview()
        }
        formPanel = nil
        isFormVisible = false
        labelField = nil
        scriptField = nil
        intervalField = nil
        unitPopup = nil
        hourField = nil
        minuteField = nil
        triggerSegment = nil
        cronFieldsContainer = nil
        webhookFieldsContainer = nil
        webhookURLField = nil
        authPopup = nil
        tokenSecretField = nil
        tokenSecretContainer = nil
    }

    @objc private func cancelForm() {
        hideForm()
    }

    @objc private func presetTapped(_ sender: NSButton) {
        // Clear all schedule fields first
        intervalField?.stringValue = ""
        hourField?.stringValue = ""
        minuteField?.stringValue = ""
        unitPopup?.selectItem(at: 0)

        switch sender.tag {
        case 0: // Every 30m
            intervalField?.stringValue = "30"
            unitPopup?.selectItem(at: 0) // minutes
        case 1: // Hourly
            intervalField?.stringValue = "1"
            unitPopup?.selectItem(at: 1) // hours
        case 2: // Daily 9am
            hourField?.stringValue = "9"
            minuteField?.stringValue = "00"
        case 3: // Weekdays 9am
            hourField?.stringValue = "9"
            minuteField?.stringValue = "00"
        default:
            break
        }
    }

    @objc private func createJobFromForm() {
        let isWebhook = triggerSegment?.selectedSegment == 1

        if isWebhook {
            createWebhookJob()
        } else {
            createCronJob()
        }
    }

    private func createCronJob() {
        guard let labelField = labelField,
              let scriptField = scriptField,
              let intervalField = intervalField,
              let unitPopup = unitPopup,
              let hourField = hourField,
              let minuteField = minuteField else { return }

        let label = labelField.stringValue.trimmingCharacters(in: .whitespaces)
        let script = scriptField.stringValue.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "~", with: NSHomeDirectory())
        guard !label.isEmpty, !script.isEmpty else { return }

        // Build plist dictionary
        var plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": ["/bin/bash", "-l", "-c", script],
            "StandardOutPath": NSHomeDirectory() + "/Library/Logs/\(label).log",
            "StandardErrorPath": NSHomeDirectory() + "/Library/Logs/\(label).err.log",
        ]

        // Schedule: prefer daily-at if hour is filled, otherwise use interval
        let hourStr = hourField.stringValue.trimmingCharacters(in: .whitespaces)
        let minStr = minuteField.stringValue.trimmingCharacters(in: .whitespaces)
        if let hour = Int(hourStr) {
            let minute = Int(minStr) ?? 0
            plist["StartCalendarInterval"] = ["Hour": hour, "Minute": minute]
        } else {
            let intervalVal = Int(intervalField.stringValue) ?? 30
            let multiplier = (unitPopup.indexOfSelectedItem == 1) ? 3600 : 60
            plist["StartInterval"] = intervalVal * multiplier
        }

        // Write plist
        let plistPath = NSHomeDirectory() + "/Library/LaunchAgents/\(label).plist"
        (plist as NSDictionary).write(toFile: plistPath, atomically: true)

        // Load it
        let loadProcess = Process()
        loadProcess.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        loadProcess.arguments = ["load", plistPath]
        loadProcess.standardOutput = Pipe()
        loadProcess.standardError = Pipe()
        try? loadProcess.run()
        loadProcess.waitUntilExit()

        hideForm()
        reload()
    }

    private func createWebhookJob() {
        guard let labelField = labelField,
              let scriptField = scriptField,
              let authPopup = authPopup else { return }

        let label = labelField.stringValue.trimmingCharacters(in: .whitespaces)
        let script = scriptField.stringValue.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "~", with: NSHomeDirectory())
        guard !label.isEmpty, !script.isEmpty else { return }

        let jobLabel = label.replacingOccurrences(of: " ", with: "-").lowercased()
        let url = "http://localhost:8787/hooks/\(agentName)/\(jobLabel)"

        // Determine auth type
        let authIndex = authPopup.indexOfSelectedItem
        let authType: String
        switch authIndex {
        case 1: authType = "bearer"
        case 2: authType = "hmac"
        default: authType = "none"
        }

        // Build JSON
        let formatter = ISO8601DateFormatter()
        var webhookData: [String: Any] = [
            "label": jobLabel,
            "script": script,
            "url": url,
            "auth": authType,
            "created": formatter.string(from: Date()),
        ]

        if authType != "none" {
            webhookData["token"] = generatedToken
        }

        // Ensure directory exists
        let webhookDir = NSHomeDirectory() + "/.claude/webhooks/\(agentName)"
        let fm = FileManager.default
        try? fm.createDirectory(atPath: webhookDir, withIntermediateDirectories: true)

        // Write JSON file
        let filePath = webhookDir + "/\(jobLabel).json"
        if let jsonData = try? JSONSerialization.data(withJSONObject: webhookData, options: [.prettyPrinted, .sortedKeys]) {
            fm.createFile(atPath: filePath, contents: jsonData)
        }

        hideForm()
        reload()
    }

    // MARK: - Webhook Job Storage

    private func webhooksDirectory() -> String {
        return NSHomeDirectory() + "/.claude/webhooks/\(agentName)"
    }

    private func scanWebhookJobs() -> [CronJob] {
        var jobs: [CronJob] = []
        let fm = FileManager.default
        let dir = webhooksDirectory()

        guard let files = try? fm.contentsOfDirectory(atPath: dir) else { return [] }

        for file in files where file.hasSuffix(".json") {
            let fullPath = dir + "/" + file
            guard let data = fm.contents(atPath: fullPath),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

            let label = dict["label"] as? String ?? file
            let url = dict["url"] as? String ?? ""
            let script = dict["script"] as? String ?? ""
            let scriptName = (script as NSString).lastPathComponent
            let auth = dict["auth"] as? String ?? "none"
            let authBadge = auth == "none" ? "" : " [\(auth)]"

            jobs.append(CronJob(
                name: label,
                schedule: String(url.suffix(60)) + authBadge,
                description: scriptName,
                source: "webhook",
                isActive: true,
                webhookURL: url
            ))
        }

        return jobs
    }

    // MARK: - Job List

    @objc func reload() {
        // Preserve form panel if visible
        let formWasVisible = isFormVisible

        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        // Re-insert form panel at top if it was visible
        if formWasVisible, let panel = formPanel {
            stackView.addArrangedSubview(panel)
            panel.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        }

        var jobs: [CronJob] = []

        // 1. Scan launchd plists for claude/agent-related jobs
        jobs += scanLaunchdJobs()

        // 2. Read user crontab entries
        jobs += scanCrontab()

        // 3. Scan for cron scripts in ~/.claude/scripts/
        jobs += scanCronScripts()

        // 4. Scan webhook jobs
        jobs += scanWebhookJobs()

        if jobs.isEmpty {
            let empty = NSTextField(labelWithString: "No scheduled jobs found.")
            empty.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            empty.textColor = theme.textDim
            stackView.addArrangedSubview(empty)

            // Add info about Claude's native cron
            addInfoCard()
        } else {
            for job in jobs {
                addJobCard(job)
            }
            addInfoCard()
        }
    }

    /// Get set of currently loaded launchd labels
    private func loadedLaunchdLabels() -> Set<String> {
        var labels = Set<String>()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["list"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8) {
                for line in output.components(separatedBy: "\n") {
                    let cols = line.split(separator: "\t")
                    if cols.count >= 3 {
                        labels.insert(String(cols[2]))
                    }
                }
            }
        } catch { NSLog("Error listing launchd labels: %@", error.localizedDescription) }
        return labels
    }

    private func scanLaunchdJobs() -> [CronJob] {
        var jobs: [CronJob] = []
        let launchAgentsPath = NSHomeDirectory() + "/Library/LaunchAgents"
        let fm = FileManager.default
        let loadedLabels = loadedLaunchdLabels()

        guard let files = try? fm.contentsOfDirectory(atPath: launchAgentsPath) else { return [] }

        for file in files where file.contains("claude") || file.contains("agent") || file.contains("standup") || file.contains("lil-agents") {
            let fullPath = launchAgentsPath + "/" + file
            guard let dict = NSDictionary(contentsOfFile: fullPath) else { continue }

            let label = dict["Label"] as? String ?? file
            var schedule = "Unknown schedule"
            var isActive = true

            // Parse schedule from StartCalendarInterval
            if let cal = dict["StartCalendarInterval"] as? [String: Any] {
                let hour = cal["Hour"] as? Int ?? 0
                let minute = cal["Minute"] as? Int ?? 0
                schedule = String(format: "Daily at %d:%02d", hour, minute)
                if let weekday = cal["Weekday"] as? Int {
                    let days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
                    if weekday < days.count {
                        schedule = "\(days[weekday]) at \(String(format: "%d:%02d", hour, minute))"
                    }
                }
            } else if let interval = dict["StartInterval"] as? Int {
                if interval < 60 {
                    schedule = "Every \(interval)s"
                } else if interval < 3600 {
                    schedule = "Every \(interval / 60)m"
                } else {
                    schedule = "Every \(interval / 3600)h"
                }
            }

            if let disabled = dict["Disabled"] as? Bool, disabled {
                isActive = false
            } else {
                // Cross-reference with launchctl to see if actually loaded
                isActive = loadedLabels.contains(label)
            }

            // Get the script being run
            var description = label
            if let args = dict["ProgramArguments"] as? [String], let last = args.last {
                let scriptName = (last as NSString).lastPathComponent
                description = scriptName
            }

            jobs.append(CronJob(
                name: label,
                schedule: schedule,
                description: description,
                source: "launchd",
                isActive: isActive,
                webhookURL: nil
            ))
        }

        return jobs
    }

    private func scanCrontab() -> [CronJob] {
        var jobs: [CronJob] = []
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/crontab")
        process.arguments = ["-l"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let output = String(data: data, encoding: .utf8) else { return [] }
            for line in output.components(separatedBy: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
                // Parse cron schedule (first 5 fields) and command
                let parts = trimmed.split(separator: " ", maxSplits: 5)
                guard parts.count >= 6 else { continue }
                let schedule = parts[0..<5].joined(separator: " ")
                let command = String(parts[5])
                let scriptName = (command as NSString).lastPathComponent
                jobs.append(CronJob(
                    name: scriptName,
                    schedule: schedule,
                    description: String(command.prefix(80)),
                    source: "crontab",
                    isActive: true,
                    webhookURL: nil
                ))
            }
        } catch { NSLog("Error reading crontab: %@", error.localizedDescription) }
        return jobs
    }

    private func scanCronScripts() -> [CronJob] {
        var jobs: [CronJob] = []
        let scriptsPath = NSHomeDirectory() + "/.claude/scripts"
        let fm = FileManager.default

        guard let files = try? fm.contentsOfDirectory(atPath: scriptsPath) else { return [] }

        for file in files {
            let lower = file.lowercased()
            // Look for scripts that suggest scheduled execution
            if lower.contains("standup") || lower.contains("cron") || lower.contains("daily") ||
               lower.contains("nightly") || lower.contains("scheduled") || lower.contains("backup") {
                if file == "morning-standup.sh" {
                    // Already captured via launchd, but note the script
                    continue
                }
                jobs.append(CronJob(
                    name: file,
                    schedule: "Manual / on-demand",
                    description: file,
                    source: "script",
                    isActive: true,
                    webhookURL: nil
                ))
            }
        }

        return jobs
    }

    private func addJobCard(_ job: CronJob) {
        let card = CronHoverCardView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = NSColor.white.cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.translatesAutoresizingMaskIntoConstraints = false

        // Type icon (clock for cron, antenna for webhook)
        let isWebhook = job.source == "webhook"
        let iconName = isWebhook ? "antenna.radiowaves.left.and.right" : "clock"
        let iconView = NSImageView()
        iconView.image = NSImage(systemSymbolName: iconName, accessibilityDescription: isWebhook ? "Webhook" : "Cron")
        iconView.contentTintColor = theme.accentColor
        iconView.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(iconView)

        // Status dot
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = (job.isActive
            ? NSColor(red: 0.2, green: 0.75, blue: 0.3, alpha: 1.0)
            : NSColor(white: 0.5, alpha: 1.0)).cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(dot)

        // Schedule label (or URL for webhook)
        let scheduleText: String
        if isWebhook, let url = job.webhookURL {
            // Truncate URL for display
            if url.count > 45 {
                scheduleText = String(url.prefix(45)) + "..."
            } else {
                scheduleText = url
            }
        } else {
            scheduleText = job.schedule
        }

        let scheduleLabel = NSTextField(labelWithString: scheduleText)
        scheduleLabel.font = isWebhook
            ? NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
            : NSFont.systemFont(ofSize: 10, weight: .semibold)
        scheduleLabel.textColor = theme.accentColor
        scheduleLabel.lineBreakMode = .byTruncatingTail
        scheduleLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(scheduleLabel)

        // Source badge
        let sourceBadge = NSTextField(labelWithString: job.source.uppercased())
        sourceBadge.font = NSFont.systemFont(ofSize: 8, weight: .bold)
        sourceBadge.textColor = theme.textDim
        sourceBadge.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(sourceBadge)

        // Description
        let descLabel = NSTextField(wrappingLabelWithString: job.description)
        descLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        descLabel.textColor = theme.textPrimary
        descLabel.maximumNumberOfLines = 2
        descLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(descLabel)

        var constraints = [
            card.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            iconView.widthAnchor.constraint(equalToConstant: 14),
            iconView.heightAnchor.constraint(equalToConstant: 14),
            iconView.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            iconView.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),

            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),
            dot.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 4),
            dot.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),

            scheduleLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            scheduleLabel.centerYAnchor.constraint(equalTo: dot.centerYAnchor),

            sourceBadge.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            sourceBadge.centerYAnchor.constraint(equalTo: dot.centerYAnchor),

            scheduleLabel.trailingAnchor.constraint(lessThanOrEqualTo: sourceBadge.leadingAnchor, constant: -4),

            descLabel.topAnchor.constraint(equalTo: dot.bottomAnchor, constant: 4),
            descLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            descLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ]

        // Add Copy URL button for webhook jobs
        if isWebhook, let url = job.webhookURL {
            let copyBtn = NSButton()
            copyBtn.bezelStyle = .inline
            copyBtn.isBordered = false
            copyBtn.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy URL")
            copyBtn.contentTintColor = theme.textDim
            copyBtn.translatesAutoresizingMaskIntoConstraints = false
            // Use a tag-based approach: store the URL in the button's identifier
            copyBtn.identifier = NSUserInterfaceItemIdentifier(url)
            copyBtn.target = self
            copyBtn.action = #selector(copyCardURL(_:))
            card.addSubview(copyBtn)

            constraints.append(contentsOf: [
                copyBtn.topAnchor.constraint(equalTo: descLabel.bottomAnchor, constant: 4),
                copyBtn.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
                copyBtn.widthAnchor.constraint(equalToConstant: 20),
                copyBtn.heightAnchor.constraint(equalToConstant: 20),
                copyBtn.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
            ])
        } else {
            constraints.append(
                descLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8)
            )
        }

        NSLayoutConstraint.activate(constraints)

        stackView.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    @objc private func copyCardURL(_ sender: NSButton) {
        guard let url = sender.identifier?.rawValue else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
    }

    private func addInfoCard() {
        let info = NSView()
        info.wantsLayer = true
        info.layer?.cornerRadius = 10
        info.layer?.backgroundColor = theme.accentColor.withAlphaComponent(0.08).cgColor
        info.layer?.borderWidth = 0.5
        info.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        info.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(wrappingLabelWithString: "Claude Code also supports session cron jobs via /loop (e.g., \"/loop 5m check build status\"). These only run while a Claude session is active and auto-expire after 3 days.")
        label.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        label.textColor = theme.textDim
        label.translatesAutoresizingMaskIntoConstraints = false
        info.addSubview(label)

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: info.topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: info.bottomAnchor, constant: -8),
            label.leadingAnchor.constraint(equalTo: info.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: info.trailingAnchor, constant: -10),
        ])

        stackView.addArrangedSubview(info)
        info.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }
}

private class CronHoverCardView: NSView {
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

private class CronFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
