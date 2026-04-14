import AppKit

// MARK: - Skill Model

private struct SkillInfo {
    let name: String
    let description: String
    let source: String       // e.g. "local" or "github.com/user/repo"
    let path: String         // filesystem path
    let content: String      // full SKILL.md content
    let icon: String         // SF Symbol name
}

// MARK: - Skills View (Master-Detail)

/// Paperclip-style skills manager: left list + right detail panel.
class AgentSkillsView: NSView {
    private let agentName: String
    private let agentDisplayName: String
    private let theme: PopoverTheme

    // Data
    private var skills: [SkillInfo] = []
    private var filteredSkills: [SkillInfo] = []
    private var selectedIndex: Int = -1

    // Left panel
    private let listStack = NSStackView()
    private let listScroll = NSScrollView()
    private var countLabel: NSTextField!
    private var filterField: NSTextField!
    private var addField: NSTextField!

    // Right panel
    private let detailScroll = NSScrollView()
    private let detailStack = NSStackView()

    // Divider
    private let divider = NSView()

    init(frame: NSRect, agentName: String, displayName: String, theme: PopoverTheme) {
        self.agentName = agentName
        self.agentDisplayName = displayName
        self.theme = theme
        super.init(frame: frame)
        setupViews()
        loadSkills()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Setup

    private func setupViews() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        layer?.shadowOffset = CGSize(width: 0, height: 1)
        layer?.shadowRadius = 3
        layer?.shadowOpacity = 1

        let panelBg = theme.inputBg
        let fieldBg = NSColor(white: 0.96, alpha: 1.0)
        let borderClr = NSColor(white: 0.90, alpha: 1.0)
        let textPrimary = theme.textPrimary
        let textDim = theme.textDim

        // ── LEFT PANEL ──

        let leftPanel = NSView()
        leftPanel.translatesAutoresizingMaskIntoConstraints = false
        leftPanel.wantsLayer = true
        leftPanel.layer?.backgroundColor = panelBg.cgColor
        addSubview(leftPanel)

        // Header: "Skills" + count + refresh + add buttons
        let headerRow = NSView()
        headerRow.translatesAutoresizingMaskIntoConstraints = false
        leftPanel.addSubview(headerRow)

        let titleLabel = NSTextField(labelWithString: "SKILLS")
        titleLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        titleLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerRow.addSubview(titleLabel)

        countLabel = NSTextField(labelWithString: "0 available")
        countLabel.font = .systemFont(ofSize: 11, weight: .regular)
        countLabel.textColor = textDim
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        headerRow.addSubview(countLabel)

        let refreshBtn = makeIconButton(icon: "arrow.clockwise", color: textDim, action: #selector(refreshSkills))
        headerRow.addSubview(refreshBtn)

        // Filter field
        filterField = NSTextField()
        filterField.translatesAutoresizingMaskIntoConstraints = false
        filterField.font = .systemFont(ofSize: 11)
        filterField.textColor = textPrimary
        filterField.backgroundColor = fieldBg
        filterField.isBordered = false
        filterField.isBezeled = false
        filterField.focusRingType = .none
        filterField.wantsLayer = true
        filterField.layer?.cornerRadius = 6
        filterField.layer?.backgroundColor = fieldBg.cgColor
        filterField.placeholderAttributedString = NSAttributedString(
            string: "  Filter skills",
            attributes: [.foregroundColor: textDim, .font: NSFont.systemFont(ofSize: 11)]
        )
        filterField.target = self
        filterField.action = #selector(filterChanged)
        leftPanel.addSubview(filterField)

        // Add skill field
        let addRow = NSView()
        addRow.translatesAutoresizingMaskIntoConstraints = false
        leftPanel.addSubview(addRow)

        addField = NSTextField()
        addField.translatesAutoresizingMaskIntoConstraints = false
        addField.font = .systemFont(ofSize: 10)
        addField.textColor = textPrimary
        addField.backgroundColor = fieldBg
        addField.isBordered = false
        addField.isBezeled = false
        addField.focusRingType = .none
        addField.wantsLayer = true
        addField.layer?.cornerRadius = 4
        addField.layer?.backgroundColor = fieldBg.cgColor
        addField.placeholderAttributedString = NSAttributedString(
            string: "  Paste path, GitHub URL, or skills.sh",
            attributes: [.foregroundColor: textDim, .font: NSFont.systemFont(ofSize: 10)]
        )
        addField.target = self
        addField.action = #selector(addSkillTapped)
        addRow.addSubview(addField)

        let addLabel = NSButton()
        addLabel.title = "Add"
        addLabel.bezelStyle = .inline
        addLabel.isBordered = false
        addLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        addLabel.contentTintColor = theme.accentColor
        addLabel.target = self
        addLabel.action = #selector(addSkillTapped)
        addLabel.translatesAutoresizingMaskIntoConstraints = false
        addRow.addSubview(addLabel)

        // Separator
        let sep = NSView()
        sep.wantsLayer = true
        sep.layer?.backgroundColor = borderClr.cgColor
        sep.translatesAutoresizingMaskIntoConstraints = false
        leftPanel.addSubview(sep)

        // Skill list scroll
        listScroll.translatesAutoresizingMaskIntoConstraints = false
        listScroll.hasVerticalScroller = true
        listScroll.scrollerStyle = .overlay
        listScroll.hasHorizontalScroller = false
        listScroll.drawsBackground = false
        leftPanel.addSubview(listScroll)

        listStack.orientation = .vertical
        listStack.spacing = 4
        listStack.alignment = .leading
        listStack.translatesAutoresizingMaskIntoConstraints = false

        let listClip = SkillsFlippedClip()
        listClip.drawsBackground = false
        listClip.documentView = listStack
        listScroll.contentView = listClip

        // ── DIVIDER ──
        divider.wantsLayer = true
        divider.layer?.backgroundColor = borderClr.cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(divider)

        // ── RIGHT PANEL (detail) ──
        let rightPanel = NSView()
        rightPanel.translatesAutoresizingMaskIntoConstraints = false
        rightPanel.wantsLayer = true
        rightPanel.layer?.backgroundColor = NSColor.white.cgColor
        rightPanel.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        rightPanel.layer?.shadowOffset = CGSize(width: 0, height: 1)
        rightPanel.layer?.shadowRadius = 3
        rightPanel.layer?.shadowOpacity = 1
        addSubview(rightPanel)

        detailScroll.translatesAutoresizingMaskIntoConstraints = false
        detailScroll.hasVerticalScroller = true
        detailScroll.scrollerStyle = .overlay
        detailScroll.drawsBackground = false
        rightPanel.addSubview(detailScroll)

        detailStack.orientation = .vertical
        detailStack.spacing = 8
        detailStack.alignment = .leading
        detailStack.translatesAutoresizingMaskIntoConstraints = false

        let detailClip = SkillsFlippedClip()
        detailClip.drawsBackground = false
        detailClip.documentView = detailStack
        detailScroll.contentView = detailClip

        // ── LAYOUT ──
        let leftWidth: CGFloat = 220

        NSLayoutConstraint.activate([
            // Left panel
            leftPanel.topAnchor.constraint(equalTo: topAnchor),
            leftPanel.leadingAnchor.constraint(equalTo: leadingAnchor),
            leftPanel.bottomAnchor.constraint(equalTo: bottomAnchor),
            leftPanel.widthAnchor.constraint(equalToConstant: leftWidth),

            // Header
            headerRow.topAnchor.constraint(equalTo: leftPanel.topAnchor, constant: 12),
            headerRow.leadingAnchor.constraint(equalTo: leftPanel.leadingAnchor, constant: 14),
            headerRow.trailingAnchor.constraint(equalTo: leftPanel.trailingAnchor, constant: -10),
            headerRow.heightAnchor.constraint(equalToConstant: 36),

            titleLabel.leadingAnchor.constraint(equalTo: headerRow.leadingAnchor),
            titleLabel.topAnchor.constraint(equalTo: headerRow.topAnchor),

            countLabel.leadingAnchor.constraint(equalTo: headerRow.leadingAnchor),
            countLabel.bottomAnchor.constraint(equalTo: headerRow.bottomAnchor),

            refreshBtn.trailingAnchor.constraint(equalTo: headerRow.trailingAnchor),
            refreshBtn.topAnchor.constraint(equalTo: headerRow.topAnchor),
            refreshBtn.widthAnchor.constraint(equalToConstant: 20),
            refreshBtn.heightAnchor.constraint(equalToConstant: 20),

            // Filter
            filterField.topAnchor.constraint(equalTo: headerRow.bottomAnchor, constant: 8),
            filterField.leadingAnchor.constraint(equalTo: leftPanel.leadingAnchor, constant: 10),
            filterField.trailingAnchor.constraint(equalTo: leftPanel.trailingAnchor, constant: -10),
            filterField.heightAnchor.constraint(equalToConstant: 24),

            // Add row
            addRow.topAnchor.constraint(equalTo: filterField.bottomAnchor, constant: 6),
            addRow.leadingAnchor.constraint(equalTo: leftPanel.leadingAnchor, constant: 10),
            addRow.trailingAnchor.constraint(equalTo: leftPanel.trailingAnchor, constant: -10),
            addRow.heightAnchor.constraint(equalToConstant: 22),

            addField.leadingAnchor.constraint(equalTo: addRow.leadingAnchor),
            addField.trailingAnchor.constraint(equalTo: addLabel.leadingAnchor, constant: -6),
            addField.centerYAnchor.constraint(equalTo: addRow.centerYAnchor),
            addField.heightAnchor.constraint(equalToConstant: 20),

            addLabel.trailingAnchor.constraint(equalTo: addRow.trailingAnchor),
            addLabel.centerYAnchor.constraint(equalTo: addRow.centerYAnchor),

            // Separator
            sep.topAnchor.constraint(equalTo: addRow.bottomAnchor, constant: 8),
            sep.leadingAnchor.constraint(equalTo: leftPanel.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: leftPanel.trailingAnchor),
            sep.heightAnchor.constraint(equalToConstant: 0.5),

            // List
            listScroll.topAnchor.constraint(equalTo: sep.bottomAnchor),
            listScroll.leadingAnchor.constraint(equalTo: leftPanel.leadingAnchor),
            listScroll.trailingAnchor.constraint(equalTo: leftPanel.trailingAnchor),
            listScroll.bottomAnchor.constraint(equalTo: leftPanel.bottomAnchor),

            listStack.leadingAnchor.constraint(equalTo: listScroll.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: listScroll.trailingAnchor),

            // Divider
            divider.topAnchor.constraint(equalTo: topAnchor),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: leftPanel.trailingAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),

            // Right panel
            rightPanel.topAnchor.constraint(equalTo: topAnchor),
            rightPanel.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            rightPanel.trailingAnchor.constraint(equalTo: trailingAnchor),
            rightPanel.bottomAnchor.constraint(equalTo: bottomAnchor),

            detailScroll.topAnchor.constraint(equalTo: rightPanel.topAnchor, constant: 12),
            detailScroll.leadingAnchor.constraint(equalTo: rightPanel.leadingAnchor, constant: 14),
            detailScroll.trailingAnchor.constraint(equalTo: rightPanel.trailingAnchor, constant: -14),
            detailScroll.bottomAnchor.constraint(equalTo: rightPanel.bottomAnchor, constant: -12),

            detailStack.leadingAnchor.constraint(equalTo: detailScroll.leadingAnchor),
            detailStack.trailingAnchor.constraint(equalTo: detailScroll.trailingAnchor),
        ])
    }

    // MARK: - Load Skills

    private func loadSkills() {
        skills = []
        let skillsDir = NSHomeDirectory() + "/.claude/skills"
        let fm = FileManager.default

        guard let entries = try? fm.contentsOfDirectory(atPath: skillsDir) else {
            countLabel.stringValue = "0 available"
            showEmptyDetail()
            return
        }

        for entry in entries.sorted() {
            let skillPath = skillsDir + "/" + entry
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: skillPath, isDirectory: &isDir), isDir.boolValue else { continue }

            let skillMdPath = skillPath + "/SKILL.md"
            let content = (try? String(contentsOfFile: skillMdPath, encoding: .utf8)) ?? ""

            // Parse frontmatter for name/description
            let (name, description) = parseFrontmatter(content)

            // Detect source (check for .git or source file)
            let source = detectSource(skillPath)

            // Pick icon based on name
            let icon = iconForSkill(entry)

            skills.append(SkillInfo(
                name: name.isEmpty ? entry : name,
                description: description,
                source: source,
                path: skillPath,
                content: content,
                icon: icon
            ))
        }

        // Also load agent-specific capabilities from their .md definition
        let agentSkills = loadAgentCapabilities()
        skills = agentSkills + skills

        filteredSkills = skills
        countLabel.stringValue = "\(skills.count) available"
        renderList()

        if !skills.isEmpty {
            selectSkill(at: 0)
        } else {
            showEmptyDetail()
        }
    }

    private func loadAgentCapabilities() -> [SkillInfo] {
        let mdPath = NSHomeDirectory() + "/.claude/agents/\(agentName).md"
        guard let content = try? String(contentsOfFile: mdPath, encoding: .utf8) else { return [] }

        var capabilities: [SkillInfo] = []
        var currentTitle = ""
        var currentItems: [String] = []
        let lines = content.components(separatedBy: "\n")
        var inFrontmatter = false
        var pastFrontmatter = false

        // Sections to skip (not skills)
        let skipPrefixes = ["## Role", "## Your", "## Communication", "## Guidelines", "## Jira", "## Team", "## Auto"]

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" && !pastFrontmatter {
                inFrontmatter = !inFrontmatter
                if !inFrontmatter { pastFrontmatter = true }
                continue
            }
            if inFrontmatter || !pastFrontmatter { continue }

            if skipPrefixes.contains(where: { trimmed.hasPrefix($0) }) {
                if !currentTitle.isEmpty && !currentItems.isEmpty {
                    capabilities.append(SkillInfo(
                        name: currentTitle,
                        description: currentItems.joined(separator: "\n"),
                        source: "agent definition",
                        path: mdPath,
                        content: currentItems.joined(separator: "\n"),
                        icon: iconForSkill(currentTitle.lowercased())
                    ))
                }
                currentTitle = ""
                currentItems = []
                continue
            }

            if trimmed.hasPrefix("## ") {
                if !currentTitle.isEmpty && !currentItems.isEmpty {
                    capabilities.append(SkillInfo(
                        name: currentTitle,
                        description: currentItems.prefix(3).joined(separator: ", "),
                        source: "agent definition",
                        path: mdPath,
                        content: currentItems.joined(separator: "\n"),
                        icon: iconForSkill(currentTitle.lowercased())
                    ))
                }
                currentTitle = String(trimmed.dropFirst(3))
                currentItems = []
            } else if trimmed.hasPrefix("- ") {
                let item = String(trimmed.dropFirst(2)).replacingOccurrences(of: "**", with: "")
                if item.count < 120 { currentItems.append(item) }
            } else if trimmed.hasPrefix("### ") {
                currentItems.append(String(trimmed.dropFirst(4)))
            }
        }

        if !currentTitle.isEmpty && !currentItems.isEmpty {
            capabilities.append(SkillInfo(
                name: currentTitle,
                description: currentItems.prefix(3).joined(separator: ", "),
                source: "agent definition",
                path: mdPath,
                content: currentItems.joined(separator: "\n"),
                icon: iconForSkill(currentTitle.lowercased())
            ))
        }

        return capabilities
    }

    private func parseFrontmatter(_ content: String) -> (String, String) {
        let lines = content.components(separatedBy: "\n")
        var inFM = false
        var name = ""
        var desc = ""
        var inDesc = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" {
                if inFM { break }
                inFM = true
                continue
            }
            if !inFM { continue }

            if trimmed.hasPrefix("name:") {
                name = trimmed.replacingOccurrences(of: "name:", with: "").trimmingCharacters(in: .whitespaces)
                inDesc = false
            } else if trimmed.hasPrefix("description:") {
                let inline = trimmed.replacingOccurrences(of: "description:", with: "").trimmingCharacters(in: .whitespaces)
                if inline == ">" || inline == "|" {
                    inDesc = true
                } else {
                    desc = inline
                    inDesc = false
                }
            } else if inDesc && !trimmed.isEmpty && !trimmed.contains(":") {
                desc += (desc.isEmpty ? "" : " ") + trimmed
            } else {
                inDesc = false
            }
        }
        return (name, desc)
    }

    private func detectSource(_ path: String) -> String {
        let fm = FileManager.default
        // Check for .source file or .git
        let sourcePath = path + "/.source"
        if let sourceContent = try? String(contentsOfFile: sourcePath, encoding: .utf8) {
            return sourceContent.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if fm.fileExists(atPath: path + "/.git") {
            return "local git"
        }
        return "local"
    }

    private func iconForSkill(_ name: String) -> String {
        switch name {
        case let n where n.contains("memory"): return "brain"
        case let n where n.contains("doc"): return "doc.text"
        case let n where n.contains("test"): return "checkmark.circle"
        case let n where n.contains("deploy"): return "arrow.up.circle"
        case let n where n.contains("security"): return "shield"
        case let n where n.contains("design"): return "paintbrush"
        case let n where n.contains("data"): return "chart.bar"
        default: return "puzzlepiece.extension"
        }
    }

    // MARK: - Render List

    private func renderList() {
        listStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let selectedBg = theme.accentColor.withAlphaComponent(0.1)
        let textPrimary = theme.textPrimary
        let textDim = theme.textDim

        for (index, skill) in filteredSkills.enumerated() {
            let row = SkillHoverCardView()
            row.wantsLayer = true
            row.layer?.cornerRadius = 10
            row.layer?.borderWidth = 0.5
            row.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
            row.layer?.backgroundColor = (index == selectedIndex ? selectedBg : NSColor.white).cgColor
            row.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
            row.layer?.shadowOffset = CGSize(width: 0, height: 1)
            row.layer?.shadowRadius = 3
            row.layer?.shadowOpacity = 1
            row.translatesAutoresizingMaskIntoConstraints = false
            row.identifier = NSUserInterfaceItemIdentifier("skill-\(index)")

            // Icon
            let iconView = NSImageView()
            iconView.image = NSImage(systemSymbolName: skill.icon, accessibilityDescription: skill.name)
            iconView.contentTintColor = textDim
            iconView.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(iconView)

            // Name
            let nameLabel = NSTextField(labelWithString: skill.name)
            nameLabel.font = .systemFont(ofSize: 12, weight: .medium)
            nameLabel.textColor = textPrimary
            nameLabel.lineBreakMode = .byTruncatingTail
            nameLabel.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(nameLabel)

            // Chevron
            let chevron = NSImageView()
            chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
            chevron.contentTintColor = NSColor(white: 0.7, alpha: 1.0)
            chevron.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(chevron)

            // Optional SKILL.md indicator
            if !skill.content.isEmpty {
                let fileIcon = NSImageView()
                fileIcon.image = NSImage(systemSymbolName: "doc.text.fill", accessibilityDescription: "Has SKILL.md")
                fileIcon.contentTintColor = NSColor(white: 0.4, alpha: 1.0)
                fileIcon.translatesAutoresizingMaskIntoConstraints = false
                row.addSubview(fileIcon)

                NSLayoutConstraint.activate([
                    fileIcon.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -4),
                    fileIcon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                    fileIcon.widthAnchor.constraint(equalToConstant: 10),
                    fileIcon.heightAnchor.constraint(equalToConstant: 10),
                ])
            }

            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: 36),

                iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
                iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                iconView.widthAnchor.constraint(equalToConstant: 16),
                iconView.heightAnchor.constraint(equalToConstant: 16),

                nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
                nameLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -8),

                chevron.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -10),
                chevron.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                chevron.widthAnchor.constraint(equalToConstant: 8),
                chevron.heightAnchor.constraint(equalToConstant: 12),
            ])

            // Click handler
            let click = NSClickGestureRecognizer(target: self, action: #selector(skillRowClicked(_:)))
            row.addGestureRecognizer(click)

            listStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
        }
    }

    // MARK: - Detail Panel

    private func selectSkill(at index: Int) {
        selectedIndex = index
        renderList() // update selection highlight

        guard index >= 0, index < filteredSkills.count else {
            showEmptyDetail()
            return
        }

        let skill = filteredSkills[index]
        detailStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let textPrimary = theme.textPrimary
        let textDim = theme.textDim
        let borderClr = NSColor(white: 0.92, alpha: 1.0)

        // Skill icon + name
        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.spacing = 10
        headerRow.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.image = NSImage(systemSymbolName: skill.icon, accessibilityDescription: skill.name)
        iconView.contentTintColor = textPrimary
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 22).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 22).isActive = true
        headerRow.addArrangedSubview(iconView)

        let nameLabel = NSTextField(labelWithString: skill.name)
        nameLabel.font = .systemFont(ofSize: 18, weight: .bold)
        nameLabel.textColor = textPrimary
        headerRow.addArrangedSubview(nameLabel)

        detailStack.addArrangedSubview(headerRow)

        // Description
        if !skill.description.isEmpty {
            let descLabel = NSTextField(wrappingLabelWithString: skill.description)
            descLabel.font = .systemFont(ofSize: 12, weight: .regular)
            descLabel.textColor = textDim
            descLabel.translatesAutoresizingMaskIntoConstraints = false
            detailStack.addArrangedSubview(descLabel)
            descLabel.widthAnchor.constraint(equalTo: detailStack.widthAnchor).isActive = true
        }

        // Source info
        addSpacer(8)

        addMetaRow(label: "SOURCE", value: skill.source, icon: "link")
        addMetaRow(label: "PATH", value: skill.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), icon: "folder")

        // Separator
        let sep = NSView()
        sep.wantsLayer = true
        sep.layer?.backgroundColor = borderClr.cgColor
        sep.translatesAutoresizingMaskIntoConstraints = false
        detailStack.addArrangedSubview(sep)
        sep.widthAnchor.constraint(equalTo: detailStack.widthAnchor).isActive = true
        sep.heightAnchor.constraint(equalToConstant: 0.5).isActive = true

        // SKILL.md content
        if !skill.content.isEmpty {
            let mdHeader = NSTextField(labelWithString: "SKILL.md")
            mdHeader.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
            mdHeader.textColor = textPrimary
            mdHeader.translatesAutoresizingMaskIntoConstraints = false
            detailStack.addArrangedSubview(mdHeader)

            // Strip frontmatter for display
            let displayContent = stripFrontmatter(skill.content)

            let contentLabel = NSTextField(wrappingLabelWithString: displayContent)
            contentLabel.font = .systemFont(ofSize: 11, weight: .regular)
            contentLabel.textColor = NSColor(white: 0.35, alpha: 1.0)
            contentLabel.translatesAutoresizingMaskIntoConstraints = false
            detailStack.addArrangedSubview(contentLabel)
            contentLabel.widthAnchor.constraint(equalTo: detailStack.widthAnchor).isActive = true
        } else {
            let noContent = NSTextField(labelWithString: "No SKILL.md found in this skill directory.")
            noContent.font = .systemFont(ofSize: 11, weight: .regular)
            noContent.textColor = textDim
            detailStack.addArrangedSubview(noContent)
        }
    }

    private func showEmptyDetail() {
        detailStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let msg = NSTextField(labelWithString: "Select a skill to view details")
        msg.font = .systemFont(ofSize: 12, weight: .regular)
        msg.textColor = theme.textDim
        msg.translatesAutoresizingMaskIntoConstraints = false
        detailStack.addArrangedSubview(msg)
    }

    private func addMetaRow(label: String, value: String, icon: String) {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false

        let labelText = NSTextField(labelWithString: label)
        labelText.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        labelText.textColor = NSColor(white: 0.45, alpha: 1.0)
        labelText.setContentHuggingPriority(.required, for: .horizontal)
        row.addArrangedSubview(labelText)

        let iconView = NSImageView()
        iconView.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        iconView.contentTintColor = theme.textDim
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 12).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 12).isActive = true
        row.addArrangedSubview(iconView)

        let valueText = NSTextField(labelWithString: value)
        valueText.font = .systemFont(ofSize: 11, weight: .medium)
        valueText.textColor = theme.textPrimary
        valueText.lineBreakMode = .byTruncatingMiddle
        row.addArrangedSubview(valueText)

        detailStack.addArrangedSubview(row)
    }

    private func addSpacer(_ height: CGFloat) {
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.heightAnchor.constraint(equalToConstant: height).isActive = true
        detailStack.addArrangedSubview(spacer)
    }

    private func stripFrontmatter(_ content: String) -> String {
        let lines = content.components(separatedBy: "\n")
        var result: [String] = []
        var inFM = false
        var pastFM = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" && !pastFM {
                inFM = !inFM
                if !inFM { pastFM = true }
                continue
            }
            if !inFM && pastFM {
                result.append(line)
            } else if !inFM && !pastFM {
                result.append(line)
            }
        }

        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Helpers

    private func makeIconButton(icon: String, color: NSColor, action: Selector) -> NSButton {
        let btn = NSButton()
        btn.bezelStyle = .inline
        btn.isBordered = false
        btn.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        btn.contentTintColor = color
        btn.target = self
        btn.action = action
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    // MARK: - Actions

    @objc private func skillRowClicked(_ gesture: NSClickGestureRecognizer) {
        guard let row = gesture.view,
              let idStr = row.identifier?.rawValue,
              let idx = Int(idStr.replacingOccurrences(of: "skill-", with: "")) else { return }
        selectSkill(at: idx)
    }

    @objc private func filterChanged() {
        let query = filterField.stringValue.lowercased().trimmingCharacters(in: .whitespaces)
        if query.isEmpty {
            filteredSkills = skills
        } else {
            filteredSkills = skills.filter {
                $0.name.lowercased().contains(query) || $0.description.lowercased().contains(query)
            }
        }
        selectedIndex = -1
        renderList()
        if !filteredSkills.isEmpty {
            selectSkill(at: 0)
        } else {
            showEmptyDetail()
        }
    }

    @objc private func refreshSkills() {
        loadSkills()
    }

    @objc private func addSkillTapped() {
        let input = addField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !input.isEmpty else { return }

        // Ensure skills directory exists
        let skillsDir = NSHomeDirectory() + "/.claude/skills"
        let fm = FileManager.default
        if !fm.fileExists(atPath: skillsDir) {
            try? fm.createDirectory(atPath: skillsDir, withIntermediateDirectories: true)
        }

        if input.contains("github.com") || input.hasPrefix("http") {
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
                process.arguments = ["clone", input]
                process.currentDirectoryURL = URL(fileURLWithPath: skillsDir)
                try? process.run()
                process.waitUntilExit()

                DispatchQueue.main.async { [weak self] in
                    self?.addField.stringValue = ""
                    self?.loadSkills()
                }
            }
        } else {
            // Local path — symlink into skills dir
            let name = (input as NSString).lastPathComponent
            let dest = skillsDir + "/" + name
            try? FileManager.default.createSymbolicLink(atPath: dest, withDestinationPath: input)
            addField.stringValue = ""
            loadSkills()
        }
    }
}

// MARK: - Hover Card View

private class SkillHoverCardView: NSView {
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

// MARK: - Flipped Clip

private class SkillsFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
