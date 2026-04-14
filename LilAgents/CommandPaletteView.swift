import AppKit

// MARK: - Command Palette (Cmd+K)
// Linear/Raycast-style command palette for quick navigation and actions.

class CommandPaletteView: NSView {

    struct Command {
        let id: String
        let icon: String          // SF Symbol name
        let title: String
        let subtitle: String
        let category: String      // "Navigation", "Agent", "Action"
        let action: () -> Void
    }

    // UI
    private let backdropView = NSView()
    private let paletteContainer = NSView()
    private let searchField = NSTextField()
    private let scrollView = NSScrollView()
    private let resultsStack = NSStackView()
    private var categoryLabels: [NSTextField] = []

    // State
    private var allCommands: [Command] = []
    private var filteredCommands: [Command] = []
    private var selectedIndex: Int = 0
    private var resultRows: [NSView] = []

    // Callback
    var onDismiss: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Setup

    private func setupViews() {
        wantsLayer = true

        // Semi-transparent backdrop
        backdropView.wantsLayer = true
        backdropView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.3).cgColor
        backdropView.frame = bounds
        backdropView.autoresizingMask = [.width, .height]
        addSubview(backdropView)

        // Click backdrop to dismiss
        let clickGesture = NSClickGestureRecognizer(target: self, action: #selector(dismiss))
        backdropView.addGestureRecognizer(clickGesture)

        // Palette container — centered, 380px wide
        let paletteW: CGFloat = 380
        let paletteH: CGFloat = 340
        let paletteX = (bounds.width - paletteW) / 2
        let paletteY = bounds.height - paletteH - 60  // Near top

        paletteContainer.frame = NSRect(x: paletteX, y: paletteY, width: paletteW, height: paletteH)
        paletteContainer.wantsLayer = true
        paletteContainer.layer?.backgroundColor = NSColor.white.cgColor
        paletteContainer.layer?.cornerRadius = 10
        paletteContainer.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        paletteContainer.layer?.shadowOffset = CGSize(width: 0, height: 1)
        paletteContainer.layer?.shadowRadius = 3
        paletteContainer.layer?.shadowOpacity = 1
        paletteContainer.layer?.borderWidth = 0.5
        paletteContainer.layer?.borderColor = NSColor(white: 0.90, alpha: 1.0).cgColor
        paletteContainer.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        addSubview(paletteContainer)

        // Search field
        let searchContainer = NSView(frame: NSRect(x: 0, y: paletteH - 44, width: paletteW, height: 44))
        searchContainer.wantsLayer = true
        searchContainer.layer?.backgroundColor = NSColor.white.cgColor
        paletteContainer.addSubview(searchContainer)

        // Search icon
        let searchIcon = NSImageView(frame: NSRect(x: 14, y: 12, width: 18, height: 18))
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        searchIcon.contentTintColor = NSColor(white: 0.55, alpha: 1)
        searchContainer.addSubview(searchIcon)

        searchField.frame = NSRect(x: 36, y: 4, width: paletteW - 80, height: 36)
        searchField.focusRingType = .none
        searchField.isBezeled = false
        searchField.drawsBackground = false
        searchField.font = NSFont.systemFont(ofSize: 14, weight: .regular)
        searchField.textColor = NSColor(white: 0.15, alpha: 1)
        searchField.placeholderString = "Type a command..."
        searchField.delegate = self
        searchContainer.addSubview(searchField)

        // Esc hint
        let escLabel = NSTextField(labelWithString: "esc")
        escLabel.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        escLabel.textColor = NSColor(white: 0.6, alpha: 1)
        escLabel.wantsLayer = true
        escLabel.layer?.backgroundColor = NSColor(white: 0.96, alpha: 1.0).cgColor
        escLabel.layer?.cornerRadius = 3
        escLabel.alignment = .center
        escLabel.frame = NSRect(x: paletteW - 40, y: 14, width: 28, height: 16)
        searchContainer.addSubview(escLabel)

        // Separator
        let sep = NSView(frame: NSRect(x: 0, y: paletteH - 45, width: paletteW, height: 1))
        sep.wantsLayer = true
        sep.layer?.backgroundColor = NSColor(white: 0.92, alpha: 1.0).cgColor
        paletteContainer.addSubview(sep)

        // Results scroll
        scrollView.frame = NSRect(x: 0, y: 0, width: paletteW, height: paletteH - 46)
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false

        resultsStack.orientation = .vertical
        resultsStack.spacing = 0
        resultsStack.alignment = .leading
        resultsStack.translatesAutoresizingMaskIntoConstraints = false

        let clipView = NSClipView()
        clipView.drawsBackground = false
        clipView.documentView = resultsStack
        scrollView.contentView = clipView
        paletteContainer.addSubview(scrollView)

        NSLayoutConstraint.activate([
            resultsStack.leadingAnchor.constraint(equalTo: clipView.leadingAnchor),
            resultsStack.widthAnchor.constraint(equalTo: clipView.widthAnchor),
        ])
    }

    // MARK: - Configure

    func configure(commands: [Command]) {
        allCommands = commands
        filteredCommands = commands
        selectedIndex = 0
        searchField.stringValue = ""
        renderResults()
    }

    func activate() {
        isHidden = false
        filteredCommands = allCommands
        selectedIndex = 0
        searchField.stringValue = ""
        renderResults()
        window?.makeFirstResponder(searchField)
    }

    // MARK: - Rendering

    private func renderResults() {
        resultsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        resultRows.removeAll()

        let grouped = Dictionary(grouping: filteredCommands, by: { $0.category })
        let categoryOrder = ["Navigation", "Agent", "Action", "Jira"]
        let sortedCategories = categoryOrder.filter { grouped[$0] != nil }
            + grouped.keys.filter { !categoryOrder.contains($0) }.sorted()

        var globalIndex = 0

        for category in sortedCategories {
            guard let commands = grouped[category] else { continue }

            // Category header
            let header = makeCategoryHeader(category)
            resultsStack.addArrangedSubview(header)
            header.widthAnchor.constraint(equalTo: resultsStack.widthAnchor).isActive = true

            for cmd in commands {
                let row = makeCommandRow(cmd, index: globalIndex)
                resultsStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: resultsStack.widthAnchor).isActive = true
                resultRows.append(row)
                globalIndex += 1
            }
        }

        updateSelection()
    }

    private func makeCategoryHeader(_ title: String) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let label = NSTextField(labelWithString: title.uppercased())
        label.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        label.textColor = NSColor(white: 0.45, alpha: 1.0)
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
        ])

        return container
    }

    private func makeCommandRow(_ cmd: Command, index: Int) -> NSView {
        let row = CommandRowView()
        row.commandIndex = index
        row.translatesAutoresizingMaskIntoConstraints = false
        row.wantsLayer = true
        row.layer?.cornerRadius = 6
        row.layer?.borderWidth = 0
        row.layer?.backgroundColor = NSColor.clear.cgColor
        row.heightAnchor.constraint(equalToConstant: 36).isActive = true

        // Icon
        let iconView = NSImageView()
        iconView.image = NSImage(systemSymbolName: cmd.icon, accessibilityDescription: nil)
        iconView.contentTintColor = NSColor(white: 0.4, alpha: 1)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(iconView)

        // Title
        let titleLabel = NSTextField(labelWithString: cmd.title)
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        titleLabel.textColor = NSColor(white: 0.15, alpha: 1)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(titleLabel)

        // Subtitle
        let subLabel = NSTextField(labelWithString: cmd.subtitle)
        subLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subLabel.textColor = NSColor(white: 0.55, alpha: 1)
        subLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(subLabel)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            titleLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            subLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            subLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        // Click handler
        let click = NSClickGestureRecognizer(target: self, action: #selector(rowClicked(_:)))
        row.addGestureRecognizer(click)

        return row
    }

    private func updateSelection() {
        for (i, row) in resultRows.enumerated() {
            if i == selectedIndex {
                row.layer?.backgroundColor = NSColor(red: 0.93, green: 0.95, blue: 1.0, alpha: 1.0).cgColor
            } else {
                row.layer?.backgroundColor = NSColor.clear.cgColor
            }
        }
    }

    // MARK: - Actions

    @objc private func rowClicked(_ gesture: NSClickGestureRecognizer) {
        guard let row = gesture.view as? CommandRowView else { return }
        let index = row.commandIndex
        guard index < filteredCommands.count else { return }
        executeCommand(at: index)
    }

    private func executeCommand(at index: Int) {
        guard index < filteredCommands.count else { return }
        let cmd = filteredCommands[index]
        dismiss()
        cmd.action()
    }

    @objc func dismiss() {
        isHidden = true
        onDismiss?()
    }

    // MARK: - Keyboard Navigation

    func handleKeyDown(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53: // Escape
            dismiss()
            return true
        case 125: // Down arrow
            if selectedIndex < resultRows.count - 1 {
                selectedIndex += 1
                updateSelection()
                scrollToSelected()
            }
            return true
        case 126: // Up arrow
            if selectedIndex > 0 {
                selectedIndex -= 1
                updateSelection()
                scrollToSelected()
            }
            return true
        case 36: // Return
            executeCommand(at: selectedIndex)
            return true
        default:
            return false
        }
    }

    private func scrollToSelected() {
        guard selectedIndex < resultRows.count else { return }
        let row = resultRows[selectedIndex]
        scrollView.contentView.scrollToVisible(row.frame)
    }
}

// MARK: - Command Row View (stores index, supports hover)

class CommandRowView: NSView {
    var commandIndex: Int = 0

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
    }
    override func mouseExited(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }
}

// MARK: - Search Delegate

extension CommandPaletteView: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        let query = searchField.stringValue.lowercased().trimmingCharacters(in: .whitespaces)

        if query.isEmpty {
            filteredCommands = allCommands
        } else {
            filteredCommands = allCommands.filter { cmd in
                cmd.title.lowercased().contains(query) ||
                cmd.subtitle.lowercased().contains(query) ||
                cmd.category.lowercased().contains(query)
            }
        }

        selectedIndex = 0
        renderResults()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(moveDown(_:)) {
            if selectedIndex < resultRows.count - 1 {
                selectedIndex += 1
                updateSelection()
                scrollToSelected()
            }
            return true
        } else if commandSelector == #selector(moveUp(_:)) {
            if selectedIndex > 0 {
                selectedIndex -= 1
                updateSelection()
                scrollToSelected()
            }
            return true
        } else if commandSelector == #selector(insertNewline(_:)) {
            executeCommand(at: selectedIndex)
            return true
        } else if commandSelector == #selector(cancelOperation(_:)) {
            dismiss()
            return true
        }
        return false
    }
}
