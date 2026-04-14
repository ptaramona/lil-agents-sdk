import AppKit
import QuartzCore

class PaddedTextFieldCell: NSTextFieldCell {
    private let inset = NSSize(width: 12, height: 6)
    var fieldBackgroundColor: NSColor?
    var fieldCornerRadius: CGFloat = 18

    override var focusRingType: NSFocusRingType {
        get { .none }
        set {}
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        if let bg = fieldBackgroundColor {
            let path = NSBezierPath(roundedRect: cellFrame, xRadius: fieldCornerRadius, yRadius: fieldCornerRadius)
            bg.setFill()
            path.fill()
        }
        drawInterior(withFrame: cellFrame, in: controlView)
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        let base = super.drawingRect(forBounds: rect)
        return base.insetBy(dx: inset.width, dy: inset.height)
    }

    private func configureEditor(_ textObj: NSText) {
        if let color = textColor {
            textObj.textColor = color
        }
        if let tv = textObj as? NSTextView {
            tv.insertionPointColor = textColor ?? .textColor
            tv.drawsBackground = false
            tv.backgroundColor = .clear
        }
        textObj.font = font
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        configureEditor(textObj)
        super.edit(withFrame: rect.insetBy(dx: inset.width, dy: inset.height), in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        configureEditor(textObj)
        super.select(withFrame: rect.insetBy(dx: inset.width, dy: inset.height), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
    }
}

// MARK: - Chat Bubble View

/// A rounded-rectangle bubble that wraps an NSTextView for rich text content.
class ChatBubbleView: NSView {
    let textView = NSTextView()
    var bubbleColor: NSColor = NSColor(white: 0.93, alpha: 1.0) {
        didSet { needsDisplay = true }
    }
    var cornerRadius: CGFloat = 14
    var isUserBubble = false

    /// The raw text content for copy functionality
    var rawText: String = ""

    // Copy + Pin buttons (visible on hover)
    private var copyButton: NSButton?
    private var pinButton: NSButton?
    private var isHovering = false
    private var trackingArea: NSTrackingArea?

    /// Called when pin is tapped — passes the raw text and role
    var onPin: ((String, String) -> Void)?
    var messageRole: String = "assistant"

    override init(frame: NSRect) {
        super.init(frame: frame)
        setupTextView()
        setupCopyButton()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupTextView()
        setupCopyButton()
    }

    private func setupTextView() {
        wantsLayer = true

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isRichText = true
        textView.textContainerInset = NSSize(width: 6, height: 4)
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textView)

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            textView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            textView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            textView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
        ])
    }

    private func setupCopyButton() {
        let btn = NSButton(frame: .zero)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.bezelStyle = .inline
        btn.isBordered = false
        btn.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy")
        btn.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
        btn.contentTintColor = .secondaryLabelColor
        btn.wantsLayer = true
        btn.layer?.cornerRadius = 4
        btn.layer?.backgroundColor = NSColor(white: 0.5, alpha: 0.15).cgColor
        btn.target = self
        btn.action = #selector(copyTapped)
        btn.alphaValue = 0
        btn.toolTip = "Copy message"
        addSubview(btn)

        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 16),
            btn.heightAnchor.constraint(equalToConstant: 16),
            btn.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            btn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
        ])
        copyButton = btn

        // Pin button
        let pin = NSButton(frame: .zero)
        pin.translatesAutoresizingMaskIntoConstraints = false
        pin.bezelStyle = .inline
        pin.isBordered = false
        pin.image = NSImage(systemSymbolName: "pin", accessibilityDescription: "Pin")
        pin.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
        pin.contentTintColor = .secondaryLabelColor
        pin.wantsLayer = true
        pin.layer?.cornerRadius = 4
        pin.layer?.backgroundColor = NSColor(white: 0.5, alpha: 0.15).cgColor
        pin.target = self
        pin.action = #selector(pinTapped)
        pin.alphaValue = 0
        pin.toolTip = "Pin message"
        addSubview(pin)

        NSLayoutConstraint.activate([
            pin.widthAnchor.constraint(equalToConstant: 16),
            pin.heightAnchor.constraint(equalToConstant: 16),
            pin.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            pin.trailingAnchor.constraint(equalTo: btn.leadingAnchor, constant: -4),
        ])
        pinButton = pin
    }

    @objc private func pinTapped() {
        onPin?(rawText, messageRole)
        // Flash to filled pin
        pinButton?.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "Pinned")
        pinButton?.contentTintColor = .systemOrange
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.pinButton?.image = NSImage(systemSymbolName: "pin", accessibilityDescription: "Pin")
            self?.pinButton?.contentTintColor = .secondaryLabelColor
        }
    }

    @objc private func copyTapped() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(rawText, forType: .string)

        // Flash to checkmark for 0.5s
        copyButton?.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "Copied")
        copyButton?.contentTintColor = .systemGreen
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.copyButton?.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy")
            self?.copyButton?.contentTintColor = .secondaryLabelColor
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            copyButton?.animator().alphaValue = 1
            pinButton?.animator().alphaValue = 1
        }
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            copyButton?.animator().alphaValue = 0
            pinButton?.animator().alphaValue = 0
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius)
        bubbleColor.setFill()
        path.fill()
        super.draw(dirtyRect)
    }
}

// MARK: - Typing Indicator View

/// An animated "..." dots view displayed while the agent is typing.
class TypingIndicatorView: NSView {
    private var dotLayers: [CALayer] = []
    private let dotSize: CGFloat = 6
    private let dotSpacing: CGFloat = 5
    var bubbleColor: NSColor = NSColor(white: 0.93, alpha: 1.0)
    var dotColor: NSColor = NSColor.secondaryLabelColor
    private let cornerRadius: CGFloat = 14

    override init(frame: NSRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true

        for i in 0..<3 {
            let dot = CALayer()
            dot.cornerRadius = dotSize / 2
            dot.backgroundColor = dotColor.cgColor
            let x = 14 + CGFloat(i) * (dotSize + dotSpacing)
            dot.frame = CGRect(x: x, y: 10, width: dotSize, height: dotSize)
            layer?.addSublayer(dot)
            dotLayers.append(dot)
        }
    }

    func startAnimating() {
        for (i, dot) in dotLayers.enumerated() {
            let anim = CAKeyframeAnimation(keyPath: "position.y")
            anim.values = [dot.position.y, dot.position.y - 3, dot.position.y]
            anim.keyTimes = [0, 0.4, 1.0]
            anim.duration = 0.6
            anim.beginTime = CACurrentMediaTime() + Double(i) * 0.15
            anim.repeatCount = .infinity
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dot.add(anim, forKey: "bounce")
        }
    }

    func stopAnimating() {
        for dot in dotLayers {
            dot.removeAllAnimations()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius)
        bubbleColor.setFill()
        path.fill()
        super.draw(dirtyRect)
    }
}

// MARK: - Terminal View (Chat Bubble Style)

class TerminalView: NSView {
    let scrollView = NSScrollView()
    let stackView = NSStackView()
    let inputField = NSTextField()
    var onSendMessage: ((String) -> Void)?

    private var currentAssistantText = ""
    private var isStreaming = false
    private var streamWrapperHeightConstraint: NSLayoutConstraint?
    private var currentStreamBubble: ChatBubbleView?
    private var typingIndicatorWrapper: NSView?
    private static let maxVisibleBubbles = 80

    // UI polish properties
    private var inputContainerRef: NSView?
    private var lastTimestampDate: Date?

    override init(frame: NSRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    var characterColor: NSColor?
    var characterName: String?
    var themeOverride: PopoverTheme?
    var theme: PopoverTheme {
        var t = themeOverride ?? PopoverTheme.current
        if let color = characterColor { t = t.withCharacterColor(color) }
        t = t.withCustomFont()
        return t
    }

    // MARK: - Setup

    private func setupViews() {
        let t = theme
        let inputHeight: CGFloat = 36
        let padding: CGFloat = 8

        // Scroll view for chat bubbles
        scrollView.frame = NSRect(
            x: 0, y: inputHeight + 4,
            width: frame.width,
            height: frame.height - inputHeight - 8
        )
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        stackView.orientation = .vertical
        stackView.spacing = 6
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let clipView = NSClipView()
        clipView.drawsBackground = false
        clipView.documentView = stackView
        scrollView.contentView = clipView
        addSubview(scrollView)

        // ── Input bar — 3 icons inside pill, send button outside ──
        let iconBtnSize: CGFloat = 22
        let sendBtnSize: CGFloat = 32
        let iconsLeftWidth: CGFloat = iconBtnSize * 3 + 8
        let inputContainer = NSView(frame: NSRect(
            x: padding, y: 6,
            width: frame.width - padding * 2 - sendBtnSize - 8,
            height: inputHeight
        ))
        inputContainer.autoresizingMask = [.width]
        inputContainer.wantsLayer = true
        inputContainer.layer?.cornerRadius = inputHeight / 2
        inputContainer.layer?.backgroundColor = t.inputBg.cgColor
        inputContainer.layer?.borderWidth = 1
        inputContainer.layer?.borderColor = NSColor(white: 0.82, alpha: 0.6).cgColor
        addSubview(inputContainer)
        inputContainerRef = inputContainer

        // Left-side icons inside the pill
        func makeInlineIcon(_ symbol: String, x: CGFloat, tooltip: String, action: Selector) -> NSButton {
            let btn = NSButton(frame: NSRect(x: x, y: (inputHeight - iconBtnSize) / 2, width: iconBtnSize, height: iconBtnSize))
            btn.bezelStyle = .inline
            btn.isBordered = false
            btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
            btn.contentTintColor = t.textDim
            btn.imageScaling = .scaleProportionallyDown
            btn.toolTip = tooltip
            btn.target = self
            btn.action = action
            return btn
        }

        let clipBtn = makeInlineIcon("paperclip", x: 8, tooltip: "Attach file", action: #selector(attachFile))
        inputContainer.addSubview(clipBtn)

        let camBtn = makeInlineIcon("camera", x: 8 + iconBtnSize, tooltip: "Screenshot", action: #selector(attachFile))
        inputContainer.addSubview(camBtn)

        let micBtn = makeInlineIcon("mic", x: 8 + iconBtnSize * 2, tooltip: "Voice", action: #selector(attachFile))
        inputContainer.addSubview(micBtn)

        // Send button outside the pill
        let sendBtn = NSButton(frame: NSRect(
            x: frame.width - padding - sendBtnSize, y: 8,
            width: sendBtnSize, height: sendBtnSize
        ))
        sendBtn.autoresizingMask = [.minXMargin]
        sendBtn.wantsLayer = true
        sendBtn.bezelStyle = .inline
        sendBtn.isBordered = false
        sendBtn.layer?.cornerRadius = 8
        sendBtn.layer?.backgroundColor = NSColor(white: 0.15, alpha: 1.0).cgColor
        sendBtn.image = NSImage(systemSymbolName: "paperplane.fill", accessibilityDescription: "Send")
        sendBtn.contentTintColor = NSColor(white: 0.85, alpha: 1.0)
        sendBtn.imageScaling = .scaleProportionallyDown
        sendBtn.target = self
        sendBtn.action = #selector(inputSubmitted)
        addSubview(sendBtn)

        // Text field after icons
        inputField.frame = NSRect(
            x: iconsLeftWidth, y: 0,
            width: inputContainer.frame.width - iconsLeftWidth - 4,
            height: inputHeight
        )
        inputField.autoresizingMask = [.width]
        inputField.focusRingType = .none
        let paddedCell = PaddedTextFieldCell(textCell: "")
        paddedCell.isEditable = true
        paddedCell.isScrollable = true
        paddedCell.font = t.font
        paddedCell.textColor = t.textPrimary
        paddedCell.drawsBackground = false
        paddedCell.isBezeled = false
        paddedCell.fieldBackgroundColor = nil
        paddedCell.fieldCornerRadius = inputHeight / 2
        let placeholder = characterName.map { "Message \($0)..." } ?? AgentProvider.current.inputPlaceholder
        paddedCell.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.font: t.font, .foregroundColor: t.textDim]
        )
        inputField.cell = paddedCell
        inputField.target = self
        inputField.action = #selector(inputSubmitted)
        inputField.delegate = self
        inputContainer.addSubview(inputField)

        // Constrain stackView width to the clip view's visible area, not the scroll view
        // This prevents chat content from pushing the window wider
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: clipView.leadingAnchor, constant: padding),
            stackView.widthAnchor.constraint(equalTo: clipView.widthAnchor, constant: -padding * 2),
        ])

    }


    // MARK: - Input

    @objc private func inputSubmitted() {
        let text = inputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        inputField.stringValue = ""

        appendUser(text)
        isStreaming = true
        currentAssistantText = ""
        currentStreamBubble = nil
        onSendMessage?(text)
    }

    @objc private func attachFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let paths = panel.urls.map { $0.path }.joined(separator: " ")
            guard let self = self else { return }
            if self.inputField.stringValue.isEmpty {
                self.inputField.stringValue = paths + " "
            } else {
                self.inputField.stringValue += " " + paths + " "
            }
            self.window?.makeFirstResponder(self.inputField)
            if let editor = self.inputField.currentEditor() {
                editor.selectedRange = NSRange(location: self.inputField.stringValue.count, length: 0)
            }
        }
    }

    // MARK: - Bubble Creation

    private func makeUserBubble(_ text: String) -> NSView {
        let t = theme
        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false

        let bubble = ChatBubbleView()
        bubble.isUserBubble = true
        bubble.bubbleColor = t.accentColor
        bubble.cornerRadius = 14
        bubble.translatesAutoresizingMaskIntoConstraints = false

        let attrs: [NSAttributedString.Key: Any] = [
            .font: t.font,
            .foregroundColor: NSColor.white
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        bubble.textView.textStorage?.setAttributedString(attrStr)
        bubble.rawText = text

        wrapper.addSubview(bubble)

        // Measure text with a separate layout manager so we get correct size
        // regardless of whether our view has been laid out yet
        let clipW = scrollView.contentView.bounds.width
        let availW = clipW > 40 ? clipW - 32 : 248  // 280 - 32 fallback
        let maxBubbleW = availW * 0.82

        let measureStorage = NSTextStorage(attributedString: attrStr)
        let measureContainer = NSTextContainer(containerSize: NSSize(width: max(maxBubbleW - 20, 60), height: .greatestFiniteMagnitude))
        measureContainer.lineFragmentPadding = 5
        let measureLayout = NSLayoutManager()
        measureLayout.addTextContainer(measureContainer)
        measureStorage.addLayoutManager(measureLayout)
        measureLayout.ensureLayout(for: measureContainer)
        let usedRect = measureLayout.usedRect(for: measureContainer)

        let bubbleW = min(max(usedRect.width + 24, 40), maxBubbleW)
        let bubbleH = max(usedRect.height + 16, 28)

        // Set explicit size — lessThanOrEqual doesn't work because NSTextView has no intrinsic width
        NSLayoutConstraint.activate([
            bubble.topAnchor.constraint(equalTo: wrapper.topAnchor),
            bubble.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            bubble.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            bubble.widthAnchor.constraint(equalToConstant: bubbleW),
        ])
        wrapper.heightAnchor.constraint(equalToConstant: bubbleH).isActive = true

        // Match the bubble's textView container to the measured width
        bubble.textView.textContainer?.containerSize = NSSize(width: max(bubbleW - 20, 60), height: .greatestFiniteMagnitude)

        return wrapper
    }

    private func makeAssistantBubble() -> ChatBubbleView {
        let t = theme
        let bubble = ChatBubbleView()
        bubble.isUserBubble = false
        bubble.bubbleColor = t.inputBg
        bubble.cornerRadius = 14
        bubble.translatesAutoresizingMaskIntoConstraints = false
        bubble.textView.linkTextAttributes = [
            .foregroundColor: t.accentColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ]
        return bubble
    }

    private func makeToolBubble(text: NSAttributedString) -> NSView {
        return makeToolCard(iconName: nil, iconColor: nil, text: text)
    }

    private func makeToolCard(iconName: String?, iconColor: NSColor?, text: NSAttributedString) -> NSView {
        let t = theme
        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false

        // Card background
        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = t.accentColor.withAlphaComponent(0.05).cgColor
        card.layer?.borderWidth = 0.5
        card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.06).cgColor
        card.layer?.shadowOffset = CGSize(width: 0, height: 1)
        card.layer?.shadowRadius = 3
        card.layer?.shadowOpacity = 1
        card.layer?.borderColor = t.accentColor.withAlphaComponent(0.2).cgColor
        wrapper.addSubview(card)

        var leadingAnchor = card.leadingAnchor
        let iconOffset: CGFloat = 8

        // Icon if provided
        if let iconName = iconName {
            let icon = NSImageView()
            icon.translatesAutoresizingMaskIntoConstraints = false
            icon.image = NSImage(systemSymbolName: iconName, accessibilityDescription: nil)
            icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
            icon.contentTintColor = iconColor ?? t.accentColor
            card.addSubview(icon)
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
                icon.centerYAnchor.constraint(equalTo: card.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 14),
                icon.heightAnchor.constraint(equalToConstant: 14),
            ])
            leadingAnchor = icon.trailingAnchor
        }

        let label = NSTextField(labelWithAttributedString: text)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byTruncatingTail
        card.addSubview(label)

        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            card.trailingAnchor.constraint(lessThanOrEqualTo: wrapper.trailingAnchor),
            card.topAnchor.constraint(equalTo: wrapper.topAnchor),
            card.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: iconName != nil ? 6 : 8),
            label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),
            label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
        ])

        return wrapper
    }

    func clearChat() {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        currentStreamBubble = nil
        streamWrapperHeightConstraint = nil
        currentAssistantText = ""
        isStreaming = false
    }

    // MARK: - Entry Animation

    private func animateEntryForView(_ view: NSView) {
        view.wantsLayer = true
        view.alphaValue = 0
        view.layer?.transform = CATransform3DMakeTranslation(0, 10, 0)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            ctx.allowsImplicitAnimation = true
            view.animator().alphaValue = 1
            view.layer?.transform = CATransform3DIdentity
        }
    }

    // MARK: - Timestamp Grouping

    private static let timestampFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.doesRelativeDateFormatting = true
        fmt.dateStyle = .short
        fmt.timeStyle = .short
        return fmt
    }()

    private func insertTimestampIfNeeded() {
        let now = Date()
        if let last = lastTimestampDate, now.timeIntervalSince(last) < 120 {
            return
        }
        lastTimestampDate = now
        let t = theme
        let label = NSTextField(labelWithString: Self.timestampFormatter.string(from: now))
        label.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        label.textColor = t.textDim
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        let pill = NSView()
        pill.wantsLayer = true
        pill.layer?.cornerRadius = 8
        pill.layer?.backgroundColor = t.popoverBg.withAlphaComponent(0.85).cgColor
        pill.translatesAutoresizingMaskIntoConstraints = false

        let wrapper = NSView()
        wrapper.wantsLayer = true
        wrapper.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(pill)
        wrapper.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
            label.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -4),
            pill.centerXAnchor.constraint(equalTo: label.centerXAnchor),
            pill.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            pill.widthAnchor.constraint(equalTo: label.widthAnchor, constant: 16),
            pill.heightAnchor.constraint(equalTo: label.heightAnchor, constant: 6),
        ])
        stackView.addArrangedSubview(wrapper)
        wrapper.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    // MARK: - Append Methods

    /// Remove oldest bubbles if we exceed the cap
    private func trimOldBubbles() {
        let views = stackView.arrangedSubviews
        let excess = views.count - Self.maxVisibleBubbles
        guard excess > 0 else { return }
        for i in 0..<excess {
            // Don't remove the active streaming bubble's wrapper
            if let streamBubble = currentStreamBubble, views[i] === streamBubble.superview {
                break
            }
            views[i].removeFromSuperview()
        }
    }

    func appendUser(_ text: String) {
        insertTimestampIfNeeded()
        let bubble = makeUserBubble(text)
        stackView.addArrangedSubview(bubble)
        bubble.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        animateEntryForView(bubble)
        scrollToBottom()
    }

    func appendStreamingText(_ text: String) {
        let t = theme
        var cleaned = text
        if currentAssistantText.isEmpty {
            cleaned = cleaned.replacingOccurrences(of: "^\n+", with: "", options: .regularExpression)
        }
        currentAssistantText += cleaned
        guard !cleaned.isEmpty else { return }

        if currentStreamBubble == nil {
            let bubble = makeAssistantBubble()
            let wrapper = NSView()
            wrapper.translatesAutoresizingMaskIntoConstraints = false
            wrapper.addSubview(bubble)
            NSLayoutConstraint.activate([
                bubble.topAnchor.constraint(equalTo: wrapper.topAnchor),
                bubble.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
                bubble.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
                bubble.widthAnchor.constraint(equalTo: wrapper.widthAnchor, multiplier: 0.88),
            ])
            stackView.addArrangedSubview(wrapper)
            wrapper.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
            let hc = wrapper.heightAnchor.constraint(equalToConstant: 28)
            hc.isActive = true
            streamWrapperHeightConstraint = hc
            currentStreamBubble = bubble
            animateEntryForView(wrapper)
        }

        if let bubble = currentStreamBubble {
            bubble.rawText = currentAssistantText
            bubble.textView.textStorage?.append(renderMarkdown(cleaned))

            // Resize wrapper to fit content — use clipView width with fallback
            let clipW = scrollView.contentView.bounds.width
            let availW = clipW > 40 ? clipW - 32 : 248
            let maxW = availW * 0.88
            bubble.textView.textContainer?.containerSize = NSSize(width: max(maxW - 20, 60), height: .greatestFiniteMagnitude)
            if let lm = bubble.textView.layoutManager, let tc = bubble.textView.textContainer {
                lm.ensureLayout(for: tc)
                let usedRect = lm.usedRect(for: tc)
                let bubbleH = max(usedRect.height + 16, 28)
                streamWrapperHeightConstraint?.constant = bubbleH
            }
        }
        scrollToBottom()
    }

    func endStreaming() {
        if isStreaming {
            isStreaming = false
            currentStreamBubble = nil
            streamWrapperHeightConstraint = nil
        }
    }

    func appendError(_ text: String) {
        let t = theme
        let attrs = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: t.errorColor
        ])
        let view = makeToolCard(iconName: "xmark.circle", iconColor: t.errorColor, text: attrs)
        stackView.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        animateEntryForView(view)
        scrollToBottom()
    }

    func appendToolUse(toolName: String, summary: String) {
        let t = theme
        endStreaming()
        currentStreamBubble = nil
        let block = NSMutableAttributedString()
        block.append(NSAttributedString(string: "\(toolName.uppercased()) ", attributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold), .foregroundColor: t.accentColor.withAlphaComponent(0.7)
        ]))
        block.append(NSAttributedString(string: summary, attributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: .regular), .foregroundColor: t.textDim
        ]))
        let view = makeToolCard(iconName: "wrench.and.screwdriver", iconColor: t.accentColor, text: block)
        stackView.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        animateEntryForView(view)
        scrollToBottom()
    }

    func appendToolResult(summary: String, isError: Bool) {
        let t = theme
        let color = isError ? t.errorColor : t.successColor
        let prefix = isError ? "FAIL " : "DONE "
        let iconName = isError ? "xmark.circle" : "checkmark.circle"
        let block = NSMutableAttributedString()
        block.append(NSAttributedString(string: prefix, attributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold), .foregroundColor: color.withAlphaComponent(0.7)
        ]))
        if !summary.isEmpty {
            block.append(NSAttributedString(string: summary, attributes: [
                .font: NSFont.systemFont(ofSize: 10, weight: .regular), .foregroundColor: t.textDim
            ]))
        }
        let view = makeToolCard(iconName: iconName, iconColor: color, text: block)
        stackView.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        animateEntryForView(view)
        scrollToBottom()
    }

    func replayHistory(_ messages: [AgentMessage]) {
        // Clear existing bubbles
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        currentStreamBubble = nil

        let t = theme
        for msg in messages {
            switch msg.role {
            case .user:
                appendUser(msg.text)
            case .assistant:
                currentAssistantText = ""
                isStreaming = true
                appendStreamingText(msg.text)
                endStreaming()
            case .error:
                appendError(msg.text)
            case .toolUse:
                let attrs = NSAttributedString(string: msg.text, attributes: [
                    .font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: t.accentColor.withAlphaComponent(0.7)
                ])
                let view = makeToolBubble(text: attrs)
                stackView.addArrangedSubview(view)
                view.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
            case .toolResult:
                let isErr = msg.text.hasPrefix("ERROR:")
                let attrs = NSAttributedString(string: msg.text, attributes: [
                    .font: NSFont.systemFont(ofSize: 10, weight: .medium),
                    .foregroundColor: isErr ? t.errorColor : t.successColor.withAlphaComponent(0.7)
                ])
                let view = makeToolBubble(text: attrs)
                stackView.addArrangedSubview(view)
                view.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
            }
        }
        scrollToBottom()
    }

    private func scrollToBottom() {
        trimOldBubbles()
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let contentH = self.stackView.fittingSize.height
            let scrollH = self.scrollView.contentView.bounds.height
            if contentH > scrollH {
                self.scrollView.contentView.scroll(to: NSPoint(x: 0, y: contentH - scrollH))
            }
        }
    }

    // MARK: - Chat Export

    /// Exports the given message history as a markdown string
    static func exportAsMarkdown(agentName: String, messages: [AgentMessage]) -> String {
        var md = "# Chat with \(agentName)\n"
        md += "_Exported \(DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .short))_\n\n"
        for msg in messages {
            switch msg.role {
            case .user:
                md += "**You:** \(msg.text)\n\n"
            case .assistant:
                md += "**\(agentName):** \(msg.text)\n\n"
            case .error:
                md += "> Error: \(msg.text)\n\n"
            case .toolUse:
                md += "_Tool: \(msg.text)_\n\n"
            case .toolResult:
                md += "_Result: \(msg.text)_\n\n"
            }
        }
        return md
    }

    // MARK: - Typing Indicator

    func showTypingIndicator() {
        guard typingIndicatorWrapper == nil else { return }
        let t = theme

        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false

        let indicator = TypingIndicatorView()
        indicator.bubbleColor = t.inputBg
        indicator.dotColor = t.textDim
        indicator.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(indicator)

        NSLayoutConstraint.activate([
            indicator.topAnchor.constraint(equalTo: wrapper.topAnchor),
            indicator.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            indicator.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            indicator.widthAnchor.constraint(equalToConstant: 52),
        ])
        wrapper.heightAnchor.constraint(equalToConstant: 26).isActive = true

        stackView.addArrangedSubview(wrapper)
        wrapper.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        typingIndicatorWrapper = wrapper

        indicator.startAnimating()
        scrollToBottom()
    }

    func hideTypingIndicator() {
        guard let wrapper = typingIndicatorWrapper else { return }
        if let indicator = wrapper.subviews.first as? TypingIndicatorView {
            indicator.stopAnimating()
        }
        wrapper.removeFromSuperview()
        typingIndicatorWrapper = nil
    }

    // MARK: - Markdown Rendering

    private func renderMarkdown(_ text: String) -> NSAttributedString {
        let t = theme
        let result = NSMutableAttributedString()
        let lines = text.components(separatedBy: "\n")
        var inCodeBlock = false
        var codeBlockLang = ""
        var codeLines: [String] = []

        for (i, line) in lines.enumerated() {
            let suffix = i < lines.count - 1 ? "\n" : ""

            if line.hasPrefix("```") {
                if inCodeBlock {
                    let codeText = codeLines.joined(separator: "\n")
                    let codeFont = NSFont.monospacedSystemFont(ofSize: t.font.pointSize - 1, weight: .regular)
                    result.append(NSAttributedString(string: codeText + "\n", attributes: [
                        .font: codeFont, .foregroundColor: t.textPrimary,
                        .backgroundColor: NSColor(white: 0.88, alpha: 0.5)
                    ]))
                    inCodeBlock = false
                    codeLines = []
                } else {
                    inCodeBlock = true
                    codeBlockLang = String(line.dropFirst(3))
                }
                continue
            }

            if inCodeBlock {
                codeLines.append(line)
                continue
            }

            if line.hasPrefix("### ") {
                result.append(NSAttributedString(string: String(line.dropFirst(4)) + suffix, attributes: [
                    .font: NSFont.systemFont(ofSize: t.font.pointSize, weight: .bold), .foregroundColor: t.accentColor
                ]))
            } else if line.hasPrefix("## ") {
                result.append(NSAttributedString(string: String(line.dropFirst(3)) + suffix, attributes: [
                    .font: NSFont.systemFont(ofSize: t.font.pointSize + 1, weight: .bold), .foregroundColor: t.accentColor
                ]))
            } else if line.hasPrefix("# ") {
                result.append(NSAttributedString(string: String(line.dropFirst(2)) + suffix, attributes: [
                    .font: NSFont.systemFont(ofSize: t.font.pointSize + 2, weight: .bold), .foregroundColor: t.accentColor
                ]))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                let content = String(line.dropFirst(2))
                result.append(NSAttributedString(string: "  \u{2022} ", attributes: [
                    .font: t.font, .foregroundColor: t.accentColor
                ]))
                result.append(renderInlineMarkdown(content + suffix, theme: t))
            } else {
                result.append(renderInlineMarkdown(line + suffix, theme: t))
            }
        }

        if inCodeBlock && !codeLines.isEmpty {
            let codeText = codeLines.joined(separator: "\n")
            let codeFont = NSFont.monospacedSystemFont(ofSize: t.font.pointSize - 1, weight: .regular)
            result.append(NSAttributedString(string: codeText + "\n", attributes: [
                .font: codeFont, .foregroundColor: t.textPrimary,
                .backgroundColor: NSColor(white: 0.88, alpha: 0.5)
            ]))
        }

        return result
    }

    private func renderInlineMarkdown(_ text: String, theme t: PopoverTheme) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var i = text.startIndex

        while i < text.endIndex {
            if text[i] == "`" {
                let afterTick = text.index(after: i)
                if afterTick < text.endIndex, let closeIdx = text[afterTick...].firstIndex(of: "`") {
                    let code = String(text[afterTick..<closeIdx])
                    let codeFont = NSFont.monospacedSystemFont(ofSize: t.font.pointSize - 0.5, weight: .medium)
                    result.append(NSAttributedString(string: code, attributes: [
                        .font: codeFont, .foregroundColor: t.accentColor,
                        .backgroundColor: NSColor(white: 0.88, alpha: 0.5)
                    ]))
                    i = text.index(after: closeIdx)
                    continue
                }
            }
            if text[i] == "*",
               text.index(after: i) < text.endIndex, text[text.index(after: i)] == "*" {
                let start = text.index(i, offsetBy: 2)
                if start < text.endIndex, let range = text.range(of: "**", range: start..<text.endIndex) {
                    let bold = String(text[start..<range.lowerBound])
                    result.append(NSAttributedString(string: bold, attributes: [
                        .font: t.fontBold, .foregroundColor: t.textPrimary
                    ]))
                    i = range.upperBound
                    continue
                }
            }
            if text[i] == "[" {
                let afterBracket = text.index(after: i)
                if afterBracket < text.endIndex,
                   let closeBracket = text[afterBracket...].firstIndex(of: "]") {
                    let parenStart = text.index(after: closeBracket)
                    if parenStart < text.endIndex && text[parenStart] == "(" {
                        let afterParen = text.index(after: parenStart)
                        if afterParen < text.endIndex,
                           let closeParen = text[afterParen...].firstIndex(of: ")") {
                            let linkText = String(text[afterBracket..<closeBracket])
                            let urlStr = String(text[afterParen..<closeParen])
                            var attrs: [NSAttributedString.Key: Any] = [
                                .font: t.font,
                                .foregroundColor: t.accentColor,
                                .underlineStyle: NSUnderlineStyle.single.rawValue
                            ]
                            if let url = URL(string: urlStr) {
                                attrs[.link] = url
                                attrs[.cursor] = NSCursor.pointingHand
                            }
                            result.append(NSAttributedString(string: linkText, attributes: attrs))
                            i = text.index(after: closeParen)
                            continue
                        }
                    }
                }
            }
            if text[i] == "h" {
                let remaining = String(text[i...])
                if remaining.hasPrefix("https://") || remaining.hasPrefix("http://") {
                    var j = i
                    while j < text.endIndex && !text[j].isWhitespace && text[j] != ")" && text[j] != ">" {
                        j = text.index(after: j)
                    }
                    let urlStr = String(text[i..<j])
                    var attrs: [NSAttributedString.Key: Any] = [
                        .font: t.font,
                        .foregroundColor: t.accentColor,
                        .underlineStyle: NSUnderlineStyle.single.rawValue
                    ]
                    if let url = URL(string: urlStr) {
                        attrs[.link] = url
                    }
                    result.append(NSAttributedString(string: urlStr, attributes: attrs))
                    i = j
                    continue
                }
            }
            result.append(NSAttributedString(string: String(text[i]), attributes: [
                .font: t.font, .foregroundColor: t.textPrimary
            ]))
            i = text.index(after: i)
        }
        return result
    }
}

// MARK: - NSTextFieldDelegate (Input Focus Glow)

extension TerminalView: NSTextFieldDelegate {
    func controlTextDidBeginEditing(_ obj: Notification) {
        let t = theme
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            self.inputContainerRef?.layer?.borderColor = t.accentColor.withAlphaComponent(0.4).cgColor
            self.inputContainerRef?.layer?.borderWidth = 1.5
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            self.inputContainerRef?.layer?.borderColor = NSColor(white: 0.82, alpha: 0.6).cgColor
            self.inputContainerRef?.layer?.borderWidth = 1
        }
    }
}
