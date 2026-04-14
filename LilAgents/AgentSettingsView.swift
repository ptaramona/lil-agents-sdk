import AppKit
import Foundation

/// Full agent configuration editor, persisted to ~/.claude/agent-settings/{agentName}.json.
class AgentSettingsView: NSView {
    private let agentName: String
    private let agentDisplayName: String
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private var fullSettings: [String: Any] = [:]
    private let settingsFilePath: String

    private(set) var transcriptView: RunTranscriptView?
    var onSettingChanged: ((String, Bool) -> Void)?

    // MARK: - Tracked UI elements

    private var modelPopUp: NSPopUpButton?
    private var workspaceField: NSTextField?
    private var envRows: [(key: NSTextField, value: NSTextField, showButton: NSButton?, rotateButton: NSButton?, lockIcon: NSTextField?, versionBadge: NSTextField?, container: NSView)] = []
    private var envStackView: NSStackView?
    private var claudeMdTextView: NSTextView?
    private var agentDefTextView: NSTextView?
    private var autoStartCheckbox: NSButton?
    private var toolApprovalCheckbox: NSButton?
    private var maxTokensField: NSTextField?

    // History panel
    private var historyPanel: NSView?
    private var historyDivider: NSView?
    private var historyScrollTrailing: NSLayoutConstraint?

    private static let modelOptions = ["claude-opus-4-6", "claude-sonnet-4-6", "claude-haiku-4-5"]
    private static let sensitivePatterns = ["SECRET", "TOKEN", "API_KEY", "PASSWORD", "CREDENTIAL"]

    init(frame: NSRect, agentName: String, displayName: String, theme: PopoverTheme) {
        self.agentName = agentName
        self.agentDisplayName = displayName
        self.theme = theme
        let dir = NSHomeDirectory() + "/.claude/agent-settings"
        self.settingsFilePath = dir + "/\(agentName).json"
        super.init(frame: frame)
        ensureDirectoryExists(dir)
        loadSettings()
        setupViews()
        buildSections()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Public (backward-compatible)

    func setting(_ key: String) -> Bool {
        return fullSettings[key] as? Bool ?? true
    }

    // MARK: - Setup

    private var headerBar: NSView!

    private func setupViews() {
        wantsLayer = true

        let hBar = NSView()
        hBar.wantsLayer = true
        hBar.layer?.backgroundColor = theme.inputBg.cgColor
        hBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hBar)
        headerBar = hBar

        let headerLabel = NSTextField(labelWithString: "\(agentDisplayName.uppercased()) SETTINGS")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        hBar.addSubview(headerLabel)

        // History button in header
        let historyBtn = NSButton(title: "History", target: self, action: #selector(toggleHistoryPanel(_:)))
        historyBtn.translatesAutoresizingMaskIntoConstraints = false
        historyBtn.controlSize = .small
        historyBtn.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        historyBtn.bezelStyle = .rounded
        historyBtn.wantsLayer = true
        historyBtn.layer?.cornerRadius = 6
        hBar.addSubview(historyBtn)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        addSubview(scrollView)

        stackView.orientation = .vertical
        stackView.spacing = 8
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let clipView = SettingsFlippedClip()
        clipView.drawsBackground = false
        clipView.documentView = stackView
        scrollView.contentView = clipView

        let scrollTrailing = scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)
        historyScrollTrailing = scrollTrailing

        NSLayoutConstraint.activate([
            hBar.topAnchor.constraint(equalTo: topAnchor),
            hBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            hBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            hBar.heightAnchor.constraint(equalToConstant: 28),

            headerLabel.leadingAnchor.constraint(equalTo: hBar.leadingAnchor, constant: 12),
            headerLabel.centerYAnchor.constraint(equalTo: hBar.centerYAnchor),

            historyBtn.trailingAnchor.constraint(equalTo: hBar.trailingAnchor, constant: -12),
            historyBtn.centerYAnchor.constraint(equalTo: hBar.centerYAnchor),

            scrollView.topAnchor.constraint(equalTo: hBar.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollTrailing,
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    // MARK: - Sections

    private func buildSections() {
        buildModelSection()
        buildWorkspaceSection()
        buildEnvVarsSection()
        buildInstructionsSection()
        buildAdvancedSection()
        buildNotificationsSection()
        buildIntegrationsSection()
        buildTranscriptsSection()
        buildExportImportSection()
    }

    // ── 1. Model ──

    private func buildModelSection() {
        let card = makeCard(title: "MODEL")

        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.translatesAutoresizingMaskIntoConstraints = false
        popup.controlSize = .small
        popup.font = NSFont.systemFont(ofSize: 11)
        popup.removeAllItems()
        popup.addItems(withTitles: Self.modelOptions)

        let savedModel = fullSettings["model"] as? String ?? Self.modelOptions[0]
        if let idx = Self.modelOptions.firstIndex(of: savedModel) {
            popup.selectItem(at: idx)
        }
        popup.target = self
        popup.action = #selector(modelChanged(_:))
        modelPopUp = popup

        card.addSubview(popup)
        let prev = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            popup.topAnchor.constraint(equalTo: prev, constant: 8),
            popup.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            popup.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            popup.heightAnchor.constraint(equalToConstant: 22),
        ])
        setLastRowAnchor(popup.bottomAnchor, for: card)
        finalizeCard(card)
    }

    @objc private func modelChanged(_ sender: NSPopUpButton) {
        guard let title = sender.selectedItem?.title else { return }
        fullSettings["model"] = title
        saveSettings()
    }

    // ── 2. Workspace ──

    private func buildWorkspaceSection() {
        let card = makeCard(title: "WORKSPACE")

        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)

        let field = NSTextField()
        field.translatesAutoresizingMaskIntoConstraints = false
        field.font = NSFont.systemFont(ofSize: 11)
        field.textColor = theme.textPrimary
        field.backgroundColor = theme.inputBg
        field.isBordered = true
        field.isEditable = true
        field.placeholderString = "/path/to/workspace"
        field.stringValue = fullSettings["workspace"] as? String ?? ""
        field.cell?.lineBreakMode = .byTruncatingMiddle
        field.delegate = self
        field.identifier = NSUserInterfaceItemIdentifier("workspacePath")
        workspaceField = field
        row.addSubview(field)

        let browseBtn = NSButton(title: "Browse", target: self, action: #selector(browseWorkspace(_:)))
        browseBtn.translatesAutoresizingMaskIntoConstraints = false
        browseBtn.controlSize = .small
        browseBtn.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        browseBtn.bezelStyle = .rounded
        browseBtn.wantsLayer = true
        browseBtn.layer?.cornerRadius = 6
        row.addSubview(browseBtn)

        let prev = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: prev, constant: 8),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            row.heightAnchor.constraint(equalToConstant: 24),

            field.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            field.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            field.heightAnchor.constraint(equalToConstant: 22),

            browseBtn.leadingAnchor.constraint(equalTo: field.trailingAnchor, constant: 6),
            browseBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            browseBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            browseBtn.widthAnchor.constraint(equalToConstant: 60),
        ])
        setLastRowAnchor(row.bottomAnchor, for: card)
        finalizeCard(card)
    }

    @objc private func browseWorkspace(_ sender: NSButton) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Select workspace directory"
        if let current = workspaceField?.stringValue, !current.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: current)
        }
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.workspaceField?.stringValue = url.path
            self?.fullSettings["workspace"] = url.path
            self?.saveSettings()
        }
    }

    // ── 3. Environment Variables ──

    private func buildEnvVarsSection() {
        let card = makeCard(title: "ENVIRONMENT VARIABLES")

        let envStack = NSStackView()
        envStack.orientation = .vertical
        envStack.spacing = 4
        envStack.alignment = .leading
        envStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(envStack)
        envStackView = envStack

        let prev = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            envStack.topAnchor.constraint(equalTo: prev, constant: 8),
            envStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            envStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ])

        // Load existing env vars — decode secrets if needed
        if let savedEnv = fullSettings["envVars"] as? [[String: String]] {
            for pair in savedEnv {
                let k = pair["key"] ?? ""
                var v = pair["value"] ?? ""
                // Decode XOR-obfuscated secrets
                if Self.isSensitiveKey(k), let encoded = pair["encoded"], encoded == "1" {
                    v = decodeSecret(v)
                }
                addEnvRow(key: k, value: v)
            }
        }

        let addBtn = NSButton(title: "Add Variable", target: self, action: #selector(addEnvVariable(_:)))
        addBtn.translatesAutoresizingMaskIntoConstraints = false
        addBtn.controlSize = .small
        addBtn.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        addBtn.bezelStyle = .rounded
        addBtn.wantsLayer = true
        addBtn.layer?.cornerRadius = 6
        card.addSubview(addBtn)

        NSLayoutConstraint.activate([
            addBtn.topAnchor.constraint(equalTo: envStack.bottomAnchor, constant: 6),
            addBtn.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
        ])
        setLastRowAnchor(addBtn.bottomAnchor, for: card)
        finalizeCard(card)
    }

    private func addEnvRow(key: String, value: String) {
        guard let envStack = envStackView else { return }

        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let isSensitive = Self.isSensitiveKey(key)
        let rowIndex = envRows.count

        // Lock icon for sensitive vars
        var lockLabel: NSTextField? = nil
        if isSensitive {
            let lock = NSTextField(labelWithString: "\u{1F512}")
            lock.font = NSFont.systemFont(ofSize: 9)
            lock.translatesAutoresizingMaskIntoConstraints = false
            lock.toolTip = "Sensitive variable"
            row.addSubview(lock)
            lockLabel = lock
        }

        let keyField = NSTextField()
        keyField.translatesAutoresizingMaskIntoConstraints = false
        keyField.font = NSFont.systemFont(ofSize: 11)
        keyField.textColor = theme.textPrimary
        keyField.backgroundColor = theme.inputBg
        keyField.isBordered = true
        keyField.isEditable = true
        keyField.placeholderString = "KEY"
        keyField.stringValue = key
        keyField.delegate = self
        keyField.identifier = NSUserInterfaceItemIdentifier("envKey")
        row.addSubview(keyField)

        let valueField = NSTextField()
        valueField.translatesAutoresizingMaskIntoConstraints = false
        valueField.font = NSFont.systemFont(ofSize: 11)
        valueField.textColor = theme.textPrimary
        valueField.backgroundColor = theme.inputBg
        valueField.isBordered = true
        valueField.isEditable = true
        valueField.placeholderString = "VALUE"
        valueField.stringValue = value
        valueField.delegate = self
        valueField.identifier = NSUserInterfaceItemIdentifier("envValue")
        row.addSubview(valueField)

        // Version badge
        let versions = fullSettings["envVarVersions"] as? [String: Int] ?? [:]
        let ver = versions[key] ?? 1
        let versionBadge = NSTextField(labelWithString: "v\(ver)")
        versionBadge.font = NSFont.systemFont(ofSize: 8, weight: .medium)
        versionBadge.textColor = theme.textDim
        versionBadge.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(versionBadge)

        var showBtn: NSButton? = nil
        if isSensitive && !value.isEmpty {
            valueField.stringValue = String(repeating: "\u{2022}", count: min(value.length, 20))
            valueField.tag = 1  // 1 = masked
            let eyeButton = NSButton(title: "Show", target: self, action: #selector(toggleEnvVisibility(_:)))
            eyeButton.translatesAutoresizingMaskIntoConstraints = false
            eyeButton.controlSize = .mini
            eyeButton.font = NSFont.systemFont(ofSize: 9)
            eyeButton.bezelStyle = .rounded
            eyeButton.identifier = NSUserInterfaceItemIdentifier("envShow_\(rowIndex)")
            row.addSubview(eyeButton)
            showBtn = eyeButton
        }

        // Rotate button for sensitive vars
        var rotateBtn: NSButton? = nil
        if isSensitive {
            let rb = NSButton(title: "Rotate", target: self, action: #selector(rotateEnvSecret(_:)))
            rb.translatesAutoresizingMaskIntoConstraints = false
            rb.controlSize = .mini
            rb.font = NSFont.systemFont(ofSize: 9)
            rb.bezelStyle = .rounded
            rb.identifier = NSUserInterfaceItemIdentifier("envRotate_\(rowIndex)")
            row.addSubview(rb)
            rotateBtn = rb
        }

        let deleteBtn = NSButton(title: "x", target: self, action: #selector(deleteEnvRow(_:)))
        deleteBtn.translatesAutoresizingMaskIntoConstraints = false
        deleteBtn.controlSize = .mini
        deleteBtn.font = NSFont.systemFont(ofSize: 10, weight: .bold)
        deleteBtn.bezelStyle = .rounded
        deleteBtn.identifier = NSUserInterfaceItemIdentifier("envDelete_\(rowIndex)")
        row.addSubview(deleteBtn)

        // Layout: [lock?] [key 25%] [value flex] [version] [show?] [rotate?] [delete]
        let lockWidth: CGFloat = lockLabel != nil ? 16 : 0

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 24),

            deleteBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            deleteBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            deleteBtn.widthAnchor.constraint(equalToConstant: 20),

            keyField.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            keyField.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.25),
            keyField.heightAnchor.constraint(equalToConstant: 20),

            valueField.leadingAnchor.constraint(equalTo: keyField.trailingAnchor, constant: 4),
            valueField.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            valueField.heightAnchor.constraint(equalToConstant: 20),

            versionBadge.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            versionBadge.widthAnchor.constraint(equalToConstant: 20),
        ])

        if let lock = lockLabel {
            NSLayoutConstraint.activate([
                lock.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                lock.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                lock.widthAnchor.constraint(equalToConstant: 14),
                keyField.leadingAnchor.constraint(equalTo: lock.trailingAnchor, constant: 2),
            ])
        } else {
            keyField.leadingAnchor.constraint(equalTo: row.leadingAnchor).isActive = true
        }

        // Chain from right: deleteBtn <- rotateBtn? <- showBtn? <- versionBadge <- valueField
        var rightAnchor = deleteBtn.leadingAnchor
        var rightSpacing: CGFloat = -2

        if let rb = rotateBtn {
            NSLayoutConstraint.activate([
                rb.trailingAnchor.constraint(equalTo: rightAnchor, constant: rightSpacing),
                rb.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                rb.widthAnchor.constraint(equalToConstant: 42),
            ])
            rightAnchor = rb.leadingAnchor
            rightSpacing = -2
        }

        if let sb = showBtn {
            NSLayoutConstraint.activate([
                sb.trailingAnchor.constraint(equalTo: rightAnchor, constant: rightSpacing),
                sb.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                sb.widthAnchor.constraint(equalToConstant: 36),
            ])
            rightAnchor = sb.leadingAnchor
            rightSpacing = -2
        }

        NSLayoutConstraint.activate([
            versionBadge.trailingAnchor.constraint(equalTo: rightAnchor, constant: rightSpacing),
            valueField.trailingAnchor.constraint(equalTo: versionBadge.leadingAnchor, constant: -2),
        ])

        envStack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: envStack.widthAnchor).isActive = true

        envRows.append((key: keyField, value: valueField, showButton: showBtn, rotateButton: rotateBtn, lockIcon: lockLabel, versionBadge: versionBadge, container: row))
    }

    @objc private func addEnvVariable(_ sender: NSButton) {
        addEnvRow(key: "", value: "")
    }

    @objc private func toggleEnvVisibility(_ sender: NSButton) {
        guard let idStr = sender.identifier?.rawValue,
              let idxStr = idStr.split(separator: "_").last,
              let idx = Int(idxStr),
              idx < envRows.count else { return }
        let entry = envRows[idx]
        let valueField = entry.value
        if valueField.tag == 1 {
            // Currently masked -> show real value
            if let savedEnv = fullSettings["envVars"] as? [[String: String]], idx < savedEnv.count {
                var val = savedEnv[idx]["value"] ?? ""
                let k = savedEnv[idx]["key"] ?? ""
                if Self.isSensitiveKey(k), let encoded = savedEnv[idx]["encoded"], encoded == "1" {
                    val = decodeSecret(val)
                }
                valueField.stringValue = val
            }
            valueField.tag = 0
            sender.title = "Hide"
        } else {
            // Currently shown -> mask
            let val = valueField.stringValue
            valueField.stringValue = String(repeating: "\u{2022}", count: min(val.count, 20))
            valueField.tag = 1
            sender.title = "Show"
            // Save the real value first
            saveEnvVarsFromUI(overrideIndex: idx, overrideValue: val)
        }
    }

    @objc private func rotateEnvSecret(_ sender: NSButton) {
        guard let idStr = sender.identifier?.rawValue,
              let idxStr = idStr.split(separator: "_").last,
              let idx = Int(idxStr),
              idx < envRows.count else { return }
        let entry = envRows[idx]
        let k = entry.key.stringValue
        // Clear value and mark as needing update
        entry.value.stringValue = ""
        entry.value.placeholderString = "NEEDS UPDATE"
        entry.value.tag = 0
        // Increment version
        var versions = fullSettings["envVarVersions"] as? [String: Int] ?? [:]
        let current = versions[k] ?? 1
        versions[k] = current + 1
        fullSettings["envVarVersions"] = versions
        entry.versionBadge?.stringValue = "v\(current + 1)"
        saveEnvVarsFromUI()
    }

    @objc private func deleteEnvRow(_ sender: NSButton) {
        guard let idStr = sender.identifier?.rawValue,
              let idxStr = idStr.split(separator: "_").last,
              let idx = Int(idxStr),
              idx < envRows.count else { return }
        let entry = envRows[idx]
        entry.container.removeFromSuperview()
        envRows.remove(at: idx)
        // Re-index remaining buttons
        for (i, row) in envRows.enumerated() {
            row.showButton?.identifier = NSUserInterfaceItemIdentifier("envShow_\(i)")
            row.rotateButton?.identifier = NSUserInterfaceItemIdentifier("envRotate_\(i)")
            if let deleteBtn = row.container.subviews.first(where: { ($0 as? NSButton)?.identifier?.rawValue.hasPrefix("envDelete") == true }) as? NSButton {
                deleteBtn.identifier = NSUserInterfaceItemIdentifier("envDelete_\(i)")
            }
        }
        saveEnvVarsFromUI()
    }

    private func saveEnvVarsFromUI(overrideIndex: Int? = nil, overrideValue: String? = nil) {
        let savedEnv = fullSettings["envVars"] as? [[String: String]] ?? []
        var envList: [[String: String]] = []
        var versions = fullSettings["envVarVersions"] as? [String: Int] ?? [:]
        for (i, row) in envRows.enumerated() {
            let k = row.key.stringValue
            var v = row.value.stringValue
            // If masked, use saved value (decoded)
            if row.value.tag == 1 {
                if let oi = overrideIndex, oi == i, let ov = overrideValue {
                    v = ov
                } else if i < savedEnv.count {
                    var sv = savedEnv[i]["value"] ?? v
                    let sk = savedEnv[i]["key"] ?? ""
                    if Self.isSensitiveKey(sk), let enc = savedEnv[i]["encoded"], enc == "1" {
                        sv = decodeSecret(sv)
                    }
                    v = sv
                }
            }
            if !k.isEmpty || !v.isEmpty {
                // Check if value changed for versioning
                let oldVal = oldPlaintextValue(for: k, at: i, savedEnv: savedEnv)
                if !oldVal.isEmpty && oldVal != v && !v.isEmpty {
                    let cur = versions[k] ?? 1
                    versions[k] = cur + 1
                    row.versionBadge?.stringValue = "v\(cur + 1)"
                } else if versions[k] == nil && !k.isEmpty {
                    versions[k] = 1
                }
                // Encode sensitive values with XOR obfuscation
                if Self.isSensitiveKey(k) && !v.isEmpty {
                    envList.append(["key": k, "value": encodeSecret(v), "encoded": "1"])
                } else {
                    envList.append(["key": k, "value": v])
                }
            }
        }
        fullSettings["envVars"] = envList
        fullSettings["envVarVersions"] = versions
        saveSettings()
    }

    /// Get old plaintext value from saved env for change detection
    private func oldPlaintextValue(for key: String, at index: Int, savedEnv: [[String: String]]) -> String {
        guard index < savedEnv.count else { return "" }
        let entry = savedEnv[index]
        guard entry["key"] == key else { return "" }
        var val = entry["value"] ?? ""
        if Self.isSensitiveKey(key), let enc = entry["encoded"], enc == "1" {
            val = decodeSecret(val)
        }
        return val
    }

    private static func isSensitiveKey(_ key: String) -> Bool {
        let upper = key.uppercased()
        return sensitivePatterns.contains(where: { upper.contains($0) })
    }

    // MARK: - XOR Obfuscation

    /// XOR encode a secret using a key derived from the agent name.
    /// This is NOT real encryption — it is simple obfuscation to avoid plaintext at rest.
    func encodeSecret(_ value: String) -> String {
        let keyBytes = xorKeyBytes()
        let valueBytes = Array(value.utf8)
        var result = [UInt8]()
        for (i, b) in valueBytes.enumerated() {
            result.append(b ^ keyBytes[i % keyBytes.count])
        }
        return Data(result).base64EncodedString()
    }

    /// XOR decode a secret (symmetric — same operation as encode).
    func decodeSecret(_ encoded: String) -> String {
        guard let data = Data(base64Encoded: encoded) else { return encoded }
        let keyBytes = xorKeyBytes()
        let encodedBytes = Array(data)
        var result = [UInt8]()
        for (i, b) in encodedBytes.enumerated() {
            result.append(b ^ keyBytes[i % keyBytes.count])
        }
        return String(bytes: result, encoding: .utf8) ?? encoded
    }

    private func xorKeyBytes() -> [UInt8] {
        // Derive a stable key from the agent name
        let seed = "lil-agents-\(agentName)-settings-key"
        return Array(seed.utf8)
    }

    // ── 4. Instructions ──

    private func buildInstructionsSection() {
        let card = makeCard(title: "INSTRUCTIONS")

        // CLAUDE.md
        let claudeMdLabel = makeSectionSubheader("CLAUDE.md")
        card.addSubview(claudeMdLabel)
        let prev1 = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            claudeMdLabel.topAnchor.constraint(equalTo: prev1, constant: 8),
            claudeMdLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
        ])
        setLastRowAnchor(claudeMdLabel.bottomAnchor, for: card)

        let claudeMdPath = resolveClaudeMdPath()
        let claudeMdContent = loadFileContents(claudeMdPath)
        let (claudeScroll, claudeTV) = makeTextEditor(content: claudeMdContent)
        claudeMdTextView = claudeTV
        card.addSubview(claudeScroll)
        let prev2 = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            claudeScroll.topAnchor.constraint(equalTo: prev2, constant: 4),
            claudeScroll.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            claudeScroll.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            claudeScroll.heightAnchor.constraint(equalToConstant: 120),
        ])
        setLastRowAnchor(claudeScroll.bottomAnchor, for: card)

        let saveClaude = NSButton(title: "Save CLAUDE.md", target: self, action: #selector(saveClaudeMd(_:)))
        saveClaude.translatesAutoresizingMaskIntoConstraints = false
        saveClaude.controlSize = .small
        saveClaude.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        saveClaude.bezelStyle = .rounded
        saveClaude.wantsLayer = true
        saveClaude.layer?.cornerRadius = 6
        card.addSubview(saveClaude)
        let prev3 = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            saveClaude.topAnchor.constraint(equalTo: prev3, constant: 4),
            saveClaude.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ])
        setLastRowAnchor(saveClaude.bottomAnchor, for: card)

        // Agent Definition
        let agentDefLabel = makeSectionSubheader("Agent Definition")
        card.addSubview(agentDefLabel)
        let prev4 = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            agentDefLabel.topAnchor.constraint(equalTo: prev4, constant: 12),
            agentDefLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
        ])
        setLastRowAnchor(agentDefLabel.bottomAnchor, for: card)

        let agentDefPath = NSHomeDirectory() + "/.claude/agents/\(agentName).md"
        let agentDefContent = loadFileContents(agentDefPath)
        let (agentScroll, agentTV) = makeTextEditor(content: agentDefContent)
        agentDefTextView = agentTV
        card.addSubview(agentScroll)
        let prev5 = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            agentScroll.topAnchor.constraint(equalTo: prev5, constant: 4),
            agentScroll.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            agentScroll.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            agentScroll.heightAnchor.constraint(equalToConstant: 120),
        ])
        setLastRowAnchor(agentScroll.bottomAnchor, for: card)

        let saveAgent = NSButton(title: "Save Agent Definition", target: self, action: #selector(saveAgentDef(_:)))
        saveAgent.translatesAutoresizingMaskIntoConstraints = false
        saveAgent.controlSize = .small
        saveAgent.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        saveAgent.bezelStyle = .rounded
        saveAgent.wantsLayer = true
        saveAgent.layer?.cornerRadius = 6
        card.addSubview(saveAgent)
        let prev6 = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            saveAgent.topAnchor.constraint(equalTo: prev6, constant: 4),
            saveAgent.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ])
        setLastRowAnchor(saveAgent.bottomAnchor, for: card)

        finalizeCard(card)
    }

    private func resolveClaudeMdPath() -> String {
        if let ws = fullSettings["workspace"] as? String, !ws.isEmpty {
            return ws + "/CLAUDE.md"
        }
        return Bundle.main.bundlePath.components(separatedBy: "/").dropLast().joined(separator: "/") + "/CLAUDE.md"
    }

    @objc private func saveClaudeMd(_ sender: NSButton) {
        guard let tv = claudeMdTextView else { return }
        let path = resolveClaudeMdPath()
        try? tv.string.write(toFile: path, atomically: true, encoding: .utf8)
    }

    @objc private func saveAgentDef(_ sender: NSButton) {
        guard let tv = agentDefTextView else { return }
        let path = NSHomeDirectory() + "/.claude/agents/\(agentName).md"
        ensureDirectoryExists(NSHomeDirectory() + "/.claude/agents")
        try? tv.string.write(toFile: path, atomically: true, encoding: .utf8)
    }

    // ── 5. Advanced ──

    private func buildAdvancedSection() {
        let card = makeCard(title: "ADVANCED")

        // Auto-start on launch
        let autoStart = NSButton(checkboxWithTitle: "Auto-start on launch", target: self, action: #selector(advancedToggled(_:)))
        autoStart.translatesAutoresizingMaskIntoConstraints = false
        autoStart.font = NSFont.systemFont(ofSize: 11)
        autoStart.state = (fullSettings["autoStartOnLaunch"] as? Bool ?? false) ? .on : .off
        autoStart.identifier = NSUserInterfaceItemIdentifier("autoStartOnLaunch")
        autoStartCheckbox = autoStart
        card.addSubview(autoStart)

        let prev1 = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            autoStart.topAnchor.constraint(equalTo: prev1, constant: 8),
            autoStart.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
        ])
        setLastRowAnchor(autoStart.bottomAnchor, for: card)

        // Allow tool use without approval
        let toolApproval = NSButton(checkboxWithTitle: "Allow tool use without approval", target: self, action: #selector(advancedToggled(_:)))
        toolApproval.translatesAutoresizingMaskIntoConstraints = false
        toolApproval.font = NSFont.systemFont(ofSize: 11)
        toolApproval.state = (fullSettings["allowToolUseWithoutApproval"] as? Bool ?? false) ? .on : .off
        toolApproval.identifier = NSUserInterfaceItemIdentifier("allowToolUseWithoutApproval")
        toolApprovalCheckbox = toolApproval
        card.addSubview(toolApproval)

        let prev2 = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            toolApproval.topAnchor.constraint(equalTo: prev2, constant: 6),
            toolApproval.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
        ])
        setLastRowAnchor(toolApproval.bottomAnchor, for: card)

        // Max tokens
        let tokensRow = NSView()
        tokensRow.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(tokensRow)

        let tokensLabel = NSTextField(labelWithString: "Max tokens")
        tokensLabel.font = NSFont.systemFont(ofSize: 11)
        tokensLabel.textColor = theme.textPrimary
        tokensLabel.translatesAutoresizingMaskIntoConstraints = false
        tokensRow.addSubview(tokensLabel)

        let tokensField = NSTextField()
        tokensField.translatesAutoresizingMaskIntoConstraints = false
        tokensField.font = NSFont.systemFont(ofSize: 11)
        tokensField.textColor = theme.textPrimary
        tokensField.backgroundColor = theme.inputBg
        tokensField.isBordered = true
        tokensField.isEditable = true
        tokensField.placeholderString = "4096"
        if let saved = fullSettings["maxTokens"] as? Int {
            tokensField.stringValue = "\(saved)"
        }
        tokensField.delegate = self
        tokensField.identifier = NSUserInterfaceItemIdentifier("maxTokens")
        maxTokensField = tokensField
        tokensRow.addSubview(tokensField)

        let prev3 = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            tokensRow.topAnchor.constraint(equalTo: prev3, constant: 8),
            tokensRow.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            tokensRow.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            tokensRow.heightAnchor.constraint(equalToConstant: 22),

            tokensLabel.leadingAnchor.constraint(equalTo: tokensRow.leadingAnchor),
            tokensLabel.centerYAnchor.constraint(equalTo: tokensRow.centerYAnchor),
            tokensLabel.widthAnchor.constraint(equalToConstant: 80),

            tokensField.leadingAnchor.constraint(equalTo: tokensLabel.trailingAnchor, constant: 4),
            tokensField.trailingAnchor.constraint(equalTo: tokensRow.trailingAnchor),
            tokensField.centerYAnchor.constraint(equalTo: tokensRow.centerYAnchor),
            tokensField.heightAnchor.constraint(equalToConstant: 20),
        ])
        setLastRowAnchor(tokensRow.bottomAnchor, for: card)
        finalizeCard(card)
    }

    @objc private func advancedToggled(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue else { return }
        let value = sender.state == .on
        fullSettings[key] = value
        saveSettings()
        onSettingChanged?(key, value)
    }

    // ── 6. Notifications (kept from original) ──

    private func buildNotificationsSection() {
        let card = makeCard(title: "NOTIFICATIONS")
        addToggleRow(to: card, label: "Notify on completion", key: "notifyOnCompletion")
        addToggleRow(to: card, label: "Notify on errors", key: "notifyOnErrors")
        addToggleRow(to: card, label: "Sound enabled", key: "soundEnabled")
        finalizeCard(card)
    }

    // ── 7. Integrations (kept from original) ──

    private func buildIntegrationsSection() {
        let card = makeCard(title: "INTEGRATIONS")

        // n8n
        let n8nConfig = readN8nConfig()
        addLabelRow(to: card, label: "n8n URL", value: n8nConfig ?? "Not configured")
        addStatusRow(to: card, label: "n8n", isGreen: n8nConfig != nil)

        // Jira
        let jiraPath = NSHomeDirectory() + "/.claude/scripts/jira.sh"
        let jiraExists = FileManager.default.fileExists(atPath: jiraPath)
        addStatusRow(to: card, label: "Jira", isGreen: jiraExists)

        // Auto Mode
        addToggleRow(to: card, label: "Run autonomously", key: "autoMode")
        addDescriptionRow(to: card, text: "When enabled, the agent runs without pausing for permission on each tool call.")
        finalizeCard(card)
    }

    // ── 8. Transcripts (kept from original) ──

    private func buildTranscriptsSection() {
        let card = makeCard(title: "RUN TRANSCRIPTS")
        let tv = RunTranscriptView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), theme: theme)
        tv.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(tv)
        transcriptView = tv
        NSLayoutConstraint.activate([
            tv.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            tv.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            tv.topAnchor.constraint(equalTo: lastRowAnchor(for: card), constant: 8),
            tv.heightAnchor.constraint(equalToConstant: 300),
        ])
        setLastRowAnchor(tv.bottomAnchor, for: card)
        finalizeCard(card)
    }

    // ── 9. Export / Import ──

    private func buildExportImportSection() {
        let card = makeCard(title: "CONFIG MANAGEMENT")

        addDescriptionRow(to: card, text: "Export or import agent configuration as a ZIP archive containing settings, agent definition, and CLAUDE.md.")

        let btnRow = NSView()
        btnRow.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(btnRow)

        let exportBtn = NSButton(title: "Export Config", target: self, action: #selector(exportConfig(_:)))
        exportBtn.translatesAutoresizingMaskIntoConstraints = false
        exportBtn.controlSize = .small
        exportBtn.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        exportBtn.bezelStyle = .rounded
        exportBtn.wantsLayer = true
        exportBtn.layer?.cornerRadius = 6
        btnRow.addSubview(exportBtn)

        let importBtn = NSButton(title: "Import Config", target: self, action: #selector(importConfig(_:)))
        importBtn.translatesAutoresizingMaskIntoConstraints = false
        importBtn.controlSize = .small
        importBtn.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        importBtn.bezelStyle = .rounded
        importBtn.wantsLayer = true
        importBtn.layer?.cornerRadius = 6
        btnRow.addSubview(importBtn)

        let prevAnchor = lastRowAnchor(for: card)
        NSLayoutConstraint.activate([
            btnRow.topAnchor.constraint(equalTo: prevAnchor, constant: 8),
            btnRow.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            btnRow.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            btnRow.heightAnchor.constraint(equalToConstant: 24),

            exportBtn.leadingAnchor.constraint(equalTo: btnRow.leadingAnchor),
            exportBtn.centerYAnchor.constraint(equalTo: btnRow.centerYAnchor),

            importBtn.leadingAnchor.constraint(equalTo: exportBtn.trailingAnchor, constant: 8),
            importBtn.centerYAnchor.constraint(equalTo: btnRow.centerYAnchor),
        ])
        setLastRowAnchor(btnRow.bottomAnchor, for: card)
        finalizeCard(card)
    }

    @objc private func exportConfig(_ sender: NSButton) {
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = "\(agentName)-config.zip"
        savePanel.allowedContentTypes = [.zip]
        savePanel.message = "Choose where to save the config export"
        savePanel.begin { [weak self] response in
            guard response == .OK, let url = savePanel.url, let self = self else { return }
            self.performExport(to: url)
        }
    }

    private func performExport(to zipURL: URL) {
        let fm = FileManager.default
        let tmpDir = NSTemporaryDirectory() + "lil-agents-export-\(UUID().uuidString)"
        ensureDirectoryExists(tmpDir)

        // Copy settings JSON
        if fm.fileExists(atPath: settingsFilePath) {
            try? fm.copyItem(atPath: settingsFilePath, toPath: tmpDir + "/\(agentName).json")
        }
        // Copy agent definition
        let agentDefPath = NSHomeDirectory() + "/.claude/agents/\(agentName).md"
        if fm.fileExists(atPath: agentDefPath) {
            try? fm.copyItem(atPath: agentDefPath, toPath: tmpDir + "/\(agentName).md")
        }
        // Copy CLAUDE.md
        let claudePath = resolveClaudeMdPath()
        if fm.fileExists(atPath: claudePath) {
            try? fm.copyItem(atPath: claudePath, toPath: tmpDir + "/CLAUDE.md")
        }

        // Create ZIP using shell
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-j", zipURL.path, "\(tmpDir)/\(agentName).json", "\(tmpDir)/\(agentName).md", "\(tmpDir)/CLAUDE.md"]
        process.currentDirectoryURL = URL(fileURLWithPath: tmpDir)
        try? process.run()
        process.waitUntilExit()

        // Cleanup
        try? fm.removeItem(atPath: tmpDir)
    }

    @objc private func importConfig(_ sender: NSButton) {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = false
        openPanel.allowedContentTypes = [.zip]
        openPanel.message = "Select a config ZIP to import"
        openPanel.begin { [weak self] response in
            guard response == .OK, let url = openPanel.url, let self = self else { return }
            self.confirmAndImport(from: url)
        }
    }

    private func confirmAndImport(from zipURL: URL) {
        let alert = NSAlert()
        alert.messageText = "Import Configuration?"
        alert.informativeText = "This will overwrite the current settings and agent definition for \(agentDisplayName). This cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Import")
        alert.addButton(withTitle: "Cancel")
        let result = alert.runModal()
        guard result == .alertFirstButtonReturn else { return }
        performImport(from: zipURL)
    }

    private func performImport(from zipURL: URL) {
        let fm = FileManager.default
        let tmpDir = NSTemporaryDirectory() + "lil-agents-import-\(UUID().uuidString)"
        ensureDirectoryExists(tmpDir)

        // Unzip
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-o", zipURL.path, "-d", tmpDir]
        try? process.run()
        process.waitUntilExit()

        // Copy settings JSON
        let jsonSrc = tmpDir + "/\(agentName).json"
        if fm.fileExists(atPath: jsonSrc) {
            try? fm.removeItem(atPath: settingsFilePath)
            try? fm.copyItem(atPath: jsonSrc, toPath: settingsFilePath)
        }
        // Copy agent definition
        let mdSrc = tmpDir + "/\(agentName).md"
        let mdDst = NSHomeDirectory() + "/.claude/agents/\(agentName).md"
        if fm.fileExists(atPath: mdSrc) {
            ensureDirectoryExists(NSHomeDirectory() + "/.claude/agents")
            try? fm.removeItem(atPath: mdDst)
            try? fm.copyItem(atPath: mdSrc, toPath: mdDst)
        }

        // Cleanup
        try? fm.removeItem(atPath: tmpDir)

        // Reload
        loadSettings()
        rebuildUI()
    }

    // MARK: - Version History

    private func historyDir() -> String {
        return NSHomeDirectory() + "/.claude/agent-settings/history/\(agentName)"
    }

    private func saveHistorySnapshot() {
        let dir = historyDir()
        ensureDirectoryExists(dir)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = formatter.string(from: Date())
        let path = dir + "/\(timestamp).json"

        guard let data = try? JSONSerialization.data(withJSONObject: fullSettings, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))

        // Prune to max 20
        pruneHistory()
    }

    private func pruneHistory() {
        let dir = historyDir()
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: dir) else { return }
        let jsonFiles = files.filter { $0.hasSuffix(".json") }.sorted()
        if jsonFiles.count > 20 {
            let toDelete = jsonFiles.prefix(jsonFiles.count - 20)
            for file in toDelete {
                try? fm.removeItem(atPath: dir + "/\(file)")
            }
        }
    }

    private func listHistoryRevisions() -> [(filename: String, date: String)] {
        let dir = historyDir()
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
        let jsonFiles = files.filter { $0.hasSuffix(".json") }.sorted().reversed()
        return jsonFiles.map { file in
            let name = file.replacingOccurrences(of: ".json", with: "")
            let displayDate = name.replacingOccurrences(of: "_", with: " ")
            return (filename: file, date: displayDate)
        }
    }

    @objc private func toggleHistoryPanel(_ sender: NSButton) {
        if historyPanel != nil {
            closeHistoryPanel()
        } else {
            showHistoryPanel()
        }
    }

    private func showHistoryPanel() {
        closeHistoryPanel()

        // Shrink scroll view to make room
        historyScrollTrailing?.constant = -(bounds.width * 0.38 + 12)

        // Divider
        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor(white: 0.92, alpha: 1.0).cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(divider)
        historyDivider = divider

        // Panel
        let panel = NSView()
        panel.wantsLayer = true
        panel.layer?.backgroundColor = NSColor.white.cgColor
        panel.layer?.cornerRadius = 10
        panel.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        panel.layer?.borderWidth = 0.5
        panel.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        panel.layer?.shadowOffset = CGSize(width: 0, height: 1)
        panel.layer?.shadowRadius = 3
        panel.layer?.shadowOpacity = 1
        panel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(panel)
        historyPanel = panel

        NSLayoutConstraint.activate([
            divider.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 4),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.leadingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: 3),

            panel.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 4),
            panel.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 3),
            panel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            panel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])

        // Header
        let closeBtn = NSButton(title: "\u{2715}", target: self, action: #selector(closeHistoryTapped))
        closeBtn.isBordered = false
        closeBtn.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        closeBtn.contentTintColor = theme.textDim
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(closeBtn)

        let titleLabel = NSTextField(labelWithString: "VERSION HISTORY")
        titleLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        titleLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            closeBtn.topAnchor.constraint(equalTo: panel.topAnchor, constant: 6),
            closeBtn.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -6),
            closeBtn.widthAnchor.constraint(equalToConstant: 18),
            closeBtn.heightAnchor.constraint(equalToConstant: 18),

            titleLabel.topAnchor.constraint(equalTo: panel.topAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 10),
        ])

        // Revisions list
        let revScroll = NSScrollView()
        revScroll.translatesAutoresizingMaskIntoConstraints = false
        revScroll.hasVerticalScroller = true
        revScroll.scrollerStyle = .overlay
        revScroll.drawsBackground = false
        panel.addSubview(revScroll)

        let revStack = NSStackView()
        revStack.orientation = .vertical
        revStack.spacing = 4
        revStack.alignment = .leading
        revStack.translatesAutoresizingMaskIntoConstraints = false

        let revClip = SettingsFlippedClip()
        revClip.drawsBackground = false
        revClip.documentView = revStack
        revScroll.contentView = revClip

        NSLayoutConstraint.activate([
            revScroll.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            revScroll.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 6),
            revScroll.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -6),
            revScroll.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -6),
            revStack.leadingAnchor.constraint(equalTo: revScroll.leadingAnchor),
            revStack.trailingAnchor.constraint(equalTo: revScroll.trailingAnchor),
        ])

        let revisions = listHistoryRevisions()
        if revisions.isEmpty {
            let emptyLabel = NSTextField(labelWithString: "No history yet")
            emptyLabel.font = NSFont.systemFont(ofSize: 10)
            emptyLabel.textColor = theme.textDim
            emptyLabel.translatesAutoresizingMaskIntoConstraints = false
            revStack.addArrangedSubview(emptyLabel)
        } else {
            for rev in revisions {
                let row = NSView()
                row.translatesAutoresizingMaskIntoConstraints = false

                let dateLabel = NSTextField(labelWithString: rev.date)
                dateLabel.font = NSFont.systemFont(ofSize: 10)
                dateLabel.textColor = theme.textPrimary
                dateLabel.translatesAutoresizingMaskIntoConstraints = false
                row.addSubview(dateLabel)

                let restoreBtn = NSButton(title: "Restore", target: self, action: #selector(restoreRevision(_:)))
                restoreBtn.translatesAutoresizingMaskIntoConstraints = false
                restoreBtn.controlSize = .mini
                restoreBtn.font = NSFont.systemFont(ofSize: 9)
                restoreBtn.bezelStyle = .rounded
                restoreBtn.identifier = NSUserInterfaceItemIdentifier("restore_\(rev.filename)")
                row.addSubview(restoreBtn)

                NSLayoutConstraint.activate([
                    row.heightAnchor.constraint(equalToConstant: 22),
                    dateLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 4),
                    dateLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                    restoreBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -4),
                    restoreBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                ])

                revStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: revStack.widthAnchor).isActive = true
            }
        }
    }

    @objc private func closeHistoryTapped() {
        closeHistoryPanel()
    }

    private func closeHistoryPanel() {
        historyPanel?.removeFromSuperview()
        historyPanel = nil
        historyDivider?.removeFromSuperview()
        historyDivider = nil
        historyScrollTrailing?.constant = -8
    }

    @objc private func restoreRevision(_ sender: NSButton) {
        guard let idStr = sender.identifier?.rawValue else { return }
        let filename = String(idStr.dropFirst("restore_".count))
        let path = historyDir() + "/\(filename)"
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { return }

        // Copy revision to main settings
        try? fm.removeItem(atPath: settingsFilePath)
        try? fm.copyItem(atPath: path, toPath: settingsFilePath)

        loadSettings()
        rebuildUI()
        closeHistoryPanel()
    }

    // MARK: - Rebuild UI

    private func rebuildUI() {
        // Clear all sections
        for view in stackView.arrangedSubviews {
            stackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        envRows.removeAll()
        envStackView = nil
        cardRowBottomAnchors.removeAll()
        modelPopUp = nil
        workspaceField = nil
        claudeMdTextView = nil
        agentDefTextView = nil
        autoStartCheckbox = nil
        toolApprovalCheckbox = nil
        maxTokensField = nil
        transcriptView = nil
        buildSections()
    }

    // MARK: - Card Helpers

    private func makeCard(title: String) -> NSView {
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

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        titleLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.tag = 999
        card.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ])

        return card
    }

    private var cardRowBottomAnchors: [ObjectIdentifier: NSLayoutYAxisAnchor] = [:]

    private func lastRowAnchor(for card: NSView) -> NSLayoutYAxisAnchor {
        if let anchor = cardRowBottomAnchors[ObjectIdentifier(card)] {
            return anchor
        }
        if let titleView = card.subviews.first(where: { $0.tag == 999 }) {
            return titleView.bottomAnchor
        }
        return card.topAnchor
    }

    private func setLastRowAnchor(_ anchor: NSLayoutYAxisAnchor, for card: NSView) {
        cardRowBottomAnchors[ObjectIdentifier(card)] = anchor
    }

    private func addToggleRow(to card: NSView, label: String, key: String) {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)

        let labelField = NSTextField(labelWithString: label)
        labelField.font = NSFont.systemFont(ofSize: 11)
        labelField.textColor = theme.textPrimary
        labelField.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(labelField)

        let toggle = NSSwitch()
        toggle.translatesAutoresizingMaskIntoConstraints = false
        toggle.controlSize = .mini
        toggle.state = setting(key) ? .on : .off
        toggle.target = self
        toggle.action = #selector(toggleChanged(_:))
        toggle.identifier = NSUserInterfaceItemIdentifier(key)
        row.addSubview(toggle)

        let prevAnchor = lastRowAnchor(for: card)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: prevAnchor, constant: 8),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            row.heightAnchor.constraint(equalToConstant: 20),

            labelField.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            labelField.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            toggle.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            toggle.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        setLastRowAnchor(row.bottomAnchor, for: card)
    }

    private func addLabelRow(to card: NSView, label: String, value: String) {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)

        let labelField = NSTextField(labelWithString: label)
        labelField.font = NSFont.systemFont(ofSize: 11)
        labelField.textColor = theme.textPrimary
        labelField.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(labelField)

        let valueField = NSTextField(labelWithString: value)
        valueField.font = NSFont.systemFont(ofSize: 11)
        valueField.textColor = theme.textDim
        valueField.lineBreakMode = .byTruncatingMiddle
        valueField.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(valueField)

        let prevAnchor = lastRowAnchor(for: card)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: prevAnchor, constant: 8),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            row.heightAnchor.constraint(equalToConstant: 16),

            labelField.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            labelField.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            labelField.widthAnchor.constraint(equalToConstant: 70),

            valueField.leadingAnchor.constraint(equalTo: labelField.trailingAnchor, constant: 4),
            valueField.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            valueField.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        setLastRowAnchor(row.bottomAnchor, for: card)
    }

    private func addDescriptionRow(to card: NSView, text: String) {
        let descField = NSTextField(wrappingLabelWithString: text)
        descField.font = NSFont.systemFont(ofSize: 10)
        descField.textColor = theme.textDim
        descField.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(descField)

        let prevAnchor = lastRowAnchor(for: card)

        NSLayoutConstraint.activate([
            descField.topAnchor.constraint(equalTo: prevAnchor, constant: 4),
            descField.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            descField.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ])

        setLastRowAnchor(descField.bottomAnchor, for: card)
    }

    private func addStatusRow(to card: NSView, label: String, isGreen: Bool) {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)

        let labelField = NSTextField(labelWithString: label)
        labelField.font = NSFont.systemFont(ofSize: 11)
        labelField.textColor = theme.textPrimary
        labelField.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(labelField)

        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = isGreen ? theme.successColor.cgColor : theme.errorColor.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(dot)

        let statusText = NSTextField(labelWithString: isGreen ? "Connected" : "Not configured")
        statusText.font = NSFont.systemFont(ofSize: 11)
        statusText.textColor = theme.textDim
        statusText.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(statusText)

        let prevAnchor = lastRowAnchor(for: card)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: prevAnchor, constant: 8),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            row.heightAnchor.constraint(equalToConstant: 16),

            labelField.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            labelField.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            labelField.widthAnchor.constraint(equalToConstant: 70),

            dot.leadingAnchor.constraint(equalTo: labelField.trailingAnchor, constant: 4),
            dot.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),

            statusText.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            statusText.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        setLastRowAnchor(row.bottomAnchor, for: card)
    }

    private func finalizeCard(_ card: NSView) {
        let prevAnchor = lastRowAnchor(for: card)
        prevAnchor.constraint(equalTo: card.bottomAnchor, constant: -8).isActive = true

        stackView.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    // MARK: - UI Factories

    private func makeSectionSubheader(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text.uppercased())
        label.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        label.textColor = NSColor(white: 0.45, alpha: 1.0)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func makeTextEditor(content: String) -> (NSScrollView, NSTextView) {
        let sv = NSScrollView()
        sv.translatesAutoresizingMaskIntoConstraints = false
        sv.hasVerticalScroller = true
        sv.scrollerStyle = .overlay
        sv.borderType = .bezelBorder
        sv.drawsBackground = false

        let tv = NSTextView()
        tv.isEditable = true
        tv.isSelectable = true
        tv.allowsUndo = true
        tv.isRichText = false
        tv.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        tv.textColor = theme.textPrimary
        tv.backgroundColor = theme.inputBg
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        tv.string = content

        sv.documentView = tv
        return (sv, tv)
    }

    // MARK: - Toggle Action

    @objc private func toggleChanged(_ sender: NSSwitch) {
        guard let key = sender.identifier?.rawValue else { return }
        let value = sender.state == .on
        fullSettings[key] = value
        saveSettings()
        onSettingChanged?(key, value)
    }

    // MARK: - Persistence

    private func ensureDirectoryExists(_ path: String) {
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    private func loadSettings() {
        guard let data = FileManager.default.contents(atPath: settingsFilePath),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        fullSettings = dict
    }

    private func saveSettings() {
        guard let data = try? JSONSerialization.data(withJSONObject: fullSettings, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: URL(fileURLWithPath: settingsFilePath))
        // Save history snapshot
        saveHistorySnapshot()
    }

    // MARK: - File I/O

    private func loadFileContents(_ path: String) -> String {
        guard let data = FileManager.default.contents(atPath: path),
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }

    // MARK: - Config Readers

    private func readN8nConfig() -> String? {
        let path = NSHomeDirectory() + "/.claude/n8n-config.json"
        guard let data = FileManager.default.contents(atPath: path),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let url = dict["url"] as? String else {
            return nil
        }
        return url
    }
}

// MARK: - NSTextFieldDelegate

extension AgentSettingsView: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField,
              let id = field.identifier?.rawValue else { return }

        if id == "workspacePath" {
            fullSettings["workspace"] = field.stringValue
            saveSettings()
        } else if id == "maxTokens" {
            if let val = Int(field.stringValue), val > 0 {
                fullSettings["maxTokens"] = val
            } else {
                fullSettings.removeValue(forKey: "maxTokens")
            }
            saveSettings()
        } else if id == "envKey" || id == "envValue" {
            saveEnvVarsFromUI()
        }
    }
}

// MARK: - String length helper

private extension String {
    var length: Int { count }
}

private class SettingsFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
