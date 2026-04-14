import AppKit
import Foundation

/// Shows starred/pinned messages for an agent. Panel style matches AgentSkillsView.
class PinnedMessagesView: NSView {
    private let displayName: String
    private let theme: PopoverTheme
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()

    struct PinnedMessage {
        let text: String
        let timestamp: Date
        let role: String // "user" or "assistant"
    }

    /// The pinned messages to display
    var pinnedMessages: [PinnedMessage] = [] {
        didSet { reloadMessages() }
    }

    /// Called when user clicks unpin — passes the index
    var onUnpin: ((Int) -> Void)?

    init(frame: NSRect, displayName: String, theme: PopoverTheme) {
        self.displayName = displayName
        self.theme = theme
        super.init(frame: frame)
        setupViews()
        reloadMessages()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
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

        let headerLabel = NSTextField(labelWithString: "\(displayName.uppercased()) PINNED")
        headerLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        headerLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)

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

        let clipView = PinnedFlippedClip()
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

            scrollView.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
        ])
    }

    // MARK: - Reload

    private func reloadMessages() {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if pinnedMessages.isEmpty {
            let emptyLabel = NSTextField(wrappingLabelWithString:
                "No pinned messages yet. Hover over a message and click the pin icon to save it.")
            emptyLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            emptyLabel.textColor = theme.textDim
            emptyLabel.translatesAutoresizingMaskIntoConstraints = false
            stackView.addArrangedSubview(emptyLabel)
            return
        }

        for (index, message) in pinnedMessages.enumerated() {
            let card = PinnedMessageCard(message: message, index: index, theme: theme)
            card.onUnpin = { [weak self] idx in
                self?.onUnpin?(idx)
            }
            card.translatesAutoresizingMaskIntoConstraints = false
            stackView.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        }
    }
}

// MARK: - PinnedMessageCard

private class PinnedMessageCard: NSView {
    var onUnpin: ((Int) -> Void)?
    private let index: Int
    private let theme: PopoverTheme
    private let unpinButton: NSButton

    init(message: PinnedMessagesView.PinnedMessage, index: Int, theme: PopoverTheme) {
        self.index = index
        self.theme = theme

        self.unpinButton = NSButton()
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

        // Message text
        let textField = NSTextField(wrappingLabelWithString: message.text)
        textField.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        textField.textColor = theme.textPrimary
        textField.maximumNumberOfLines = 4
        textField.lineBreakMode = .byTruncatingTail
        textField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textField)

        // Timestamp
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        let timeLabel = NSTextField(labelWithString: formatter.string(from: message.timestamp))
        timeLabel.font = NSFont.systemFont(ofSize: 9, weight: .regular)
        timeLabel.textColor = theme.textDim
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(timeLabel)

        // Unpin button (pin.slash icon, hidden by default, shown on hover)
        if let pinSlashImage = NSImage(systemSymbolName: "pin.slash", accessibilityDescription: "Unpin") {
            unpinButton.image = pinSlashImage
            unpinButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
        } else {
            unpinButton.title = "Unpin"
            unpinButton.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        }
        unpinButton.bezelStyle = .inline
        unpinButton.isBordered = false
        unpinButton.contentTintColor = theme.textDim
        unpinButton.target = self
        unpinButton.action = #selector(unpinTapped)
        unpinButton.alphaValue = 0
        unpinButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(unpinButton)

        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            dot.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),

            textField.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            textField.trailingAnchor.constraint(equalTo: unpinButton.leadingAnchor, constant: -6),
            textField.topAnchor.constraint(equalTo: topAnchor, constant: 8),

            timeLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            timeLabel.topAnchor.constraint(equalTo: textField.bottomAnchor, constant: 4),
            timeLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            unpinButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            unpinButton.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            unpinButton.widthAnchor.constraint(equalToConstant: 20),
            unpinButton.heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    @objc private func unpinTapped() {
        onUnpin?(index)
    }

    // MARK: - Hover tracking (show/hide unpin button)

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
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            unpinButton.animator().alphaValue = 1
        }
    }

    override func mouseExited(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            unpinButton.animator().alphaValue = 0
        }
    }
}

private class PinnedFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}
