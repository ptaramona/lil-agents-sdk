import AppKit
import Foundation

/// Provides search functionality across an agent's chat history. Panel style matches AgentSkillsView.
class AgentSearchView: NSView, NSTextFieldDelegate {
    private let displayName: String
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let searchField = NSTextField()
    private var debounceTimer: Timer?

    /// Set the messages to search through
    var messages: [(role: String, text: String, timestamp: Date)] = []

    /// Called when user clicks a result — passes the index
    var onSelectResult: ((Int) -> Void)?

    init(frame: NSRect, displayName: String, theme: PopoverTheme) {
        self.displayName = displayName
        self.theme = theme
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    deinit {
        debounceTimer?.invalidate()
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

        let headerLabel = NSTextField(labelWithString: "\(displayName.uppercased()) SEARCH")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

        // Search field container (pill shape)
        let searchContainer = NSView()
        searchContainer.wantsLayer = true
        searchContainer.layer?.cornerRadius = 12
        searchContainer.layer?.backgroundColor = theme.inputBg.cgColor
        searchContainer.layer?.borderColor = theme.separatorColor.cgColor
        searchContainer.layer?.borderWidth = 1
        searchContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(searchContainer)

        // Magnifying glass icon
        let searchIcon = NSTextField(labelWithString: "\u{1F50D}")
        if let magnifyingGlass = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search") {
            let imageAttachment = NSTextAttachment()
            imageAttachment.image = magnifyingGlass
            let iconString = NSAttributedString(attachment: imageAttachment)
            let iconField = NSTextField(labelWithString: "")
            iconField.attributedStringValue = iconString
            iconField.textColor = theme.textDim
            searchIcon.removeFromSuperview()
        }
        let iconLabel = NSTextField(labelWithString: "")
        iconLabel.translatesAutoresizingMaskIntoConstraints = false
        let iconImage = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        if let img = iconImage {
            let cell = NSImageView(image: img)
            cell.contentTintColor = theme.textDim
            cell.translatesAutoresizingMaskIntoConstraints = false
            searchContainer.addSubview(cell)
            NSLayoutConstraint.activate([
                cell.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor, constant: 10),
                cell.centerYAnchor.constraint(equalTo: searchContainer.centerYAnchor),
                cell.widthAnchor.constraint(equalToConstant: 14),
                cell.heightAnchor.constraint(equalToConstant: 14),
            ])
        }

        // Search text field
        searchField.placeholderString = "Search messages..."
        searchField.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        searchField.textColor = theme.textPrimary
        searchField.backgroundColor = .clear
        searchField.isBordered = false
        searchField.focusRingType = .none
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchContainer.addSubview(searchField)

        // Scroll area for results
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

        let clipView = SearchFlippedClip()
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

            searchContainer.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 8),
            searchContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            searchContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            searchContainer.heightAnchor.constraint(equalToConstant: 28),

            searchField.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor, constant: 28),
            searchField.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor, constant: -10),
            searchField.centerYAnchor.constraint(equalTo: searchContainer.centerYAnchor),

            scrollView.topAnchor.constraint(equalTo: searchContainer.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])

        showPlaceholder("Type to search...")
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ obj: Notification) {
        debounceTimer?.invalidate()
        debounceTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
            self?.performSearch()
        }
    }

    // MARK: - Search

    private func performSearch() {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespaces)

        clearResults()

        if query.isEmpty {
            showPlaceholder("Type to search...")
            return
        }

        let lowerQuery = query.lowercased()
        var matchFound = false

        for (index, message) in messages.enumerated() {
            let lowerText = message.text.lowercased()
            guard let range = lowerText.range(of: lowerQuery) else { continue }
            matchFound = true
            addResultCard(message: message, matchRange: range, query: query, index: index)
        }

        if !matchFound {
            showPlaceholder("No results")
        }
    }

    private func clearResults() {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
    }

    private func showPlaceholder(_ text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        label.textColor = theme.textDim
        label.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(label)
    }

    // MARK: - Result Cards

    private func addResultCard(message: (role: String, text: String, timestamp: Date), matchRange: Range<String.Index>, query: String, index: Int) {
        let card = SearchResultCard(
            message: message,
            matchRange: matchRange,
            query: query,
            index: index,
            theme: theme
        )
        card.onTap = { [weak self] idx in
            self?.onSelectResult?(idx)
        }
        card.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }
}

// MARK: - SearchResultCard

private class SearchResultCard: NSView {
    var onTap: ((Int) -> Void)?
    private let index: Int

    init(message: (role: String, text: String, timestamp: Date), matchRange: Range<String.Index>, query: String, index: Int, theme: PopoverTheme) {
        self.index = index
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = theme.inputBg.cgColor
        layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        layer?.shadowOffset = CGSize(width: 0, height: 1)
        layer?.shadowRadius = 3
        layer?.shadowOpacity = 1

        // Role dot
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = (message.role == "user"
            ? NSColor.systemBlue
            : NSColor.systemGreen).cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dot)

        // Snippet with bold match
        let snippet = buildSnippet(text: message.text, matchRange: matchRange, query: query, theme: theme)
        let snippetField = NSTextField(labelWithAttributedString: snippet)
        snippetField.maximumNumberOfLines = 2
        snippetField.lineBreakMode = .byTruncatingTail
        snippetField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(snippetField)

        // Timestamp
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        let timeLabel = NSTextField(labelWithString: formatter.string(from: message.timestamp))
        timeLabel.font = NSFont.systemFont(ofSize: 9, weight: .regular)
        timeLabel.textColor = theme.textDim
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(timeLabel)

        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            dot.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),

            snippetField.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            snippetField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            snippetField.topAnchor.constraint(equalTo: topAnchor, constant: 8),

            timeLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            timeLabel.topAnchor.constraint(equalTo: snippetField.bottomAnchor, constant: 4),
            timeLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func buildSnippet(text: String, matchRange: Range<String.Index>, query: String, theme: PopoverTheme) -> NSAttributedString {
        // Extract a window around the match
        let fullText = text
        let matchStart = matchRange.lowerBound
        let matchEnd = matchRange.upperBound

        // Show some context around the match
        let contextChars = 40
        let snippetStart = fullText.index(matchStart, offsetBy: -contextChars, limitedBy: fullText.startIndex) ?? fullText.startIndex
        let snippetEnd = fullText.index(matchEnd, offsetBy: contextChars, limitedBy: fullText.endIndex) ?? fullText.endIndex
        var snippetText = String(fullText[snippetStart..<snippetEnd])

        if snippetStart > fullText.startIndex { snippetText = "..." + snippetText }
        if snippetEnd < fullText.endIndex { snippetText = snippetText + "..." }

        let attributed = NSMutableAttributedString(string: snippetText, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .regular),
            .foregroundColor: theme.textPrimary,
        ])

        // Bold the matching portion
        let lowerSnippet = snippetText.lowercased()
        let lowerQuery = query.lowercased()
        var searchStart = lowerSnippet.startIndex
        while let found = lowerSnippet.range(of: lowerQuery, range: searchStart..<lowerSnippet.endIndex) {
            let nsRange = NSRange(found, in: snippetText)
            attributed.addAttribute(.font, value: NSFont.systemFont(ofSize: 11, weight: .bold), range: nsRange)
            attributed.addAttribute(.foregroundColor, value: theme.accentColor, range: nsRange)
            searchStart = found.upperBound
        }

        return attributed
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        onTap?(index)
    }

    // Hover highlight
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow],
            owner: self, userInfo: nil
        )
        addTrackingArea(trackingArea!)
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = layer?.backgroundColor?.copy(alpha: 0.8)
    }

    override func mouseExited(with event: NSEvent) {
        // Reset handled by next draw cycle
    }
}

private class SearchFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
