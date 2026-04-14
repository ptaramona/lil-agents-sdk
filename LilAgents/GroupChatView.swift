import AppKit
import QuartzCore

// MARK: - Group Chat Message Model

struct GroupChatMessage {
    enum MessageType {
        case user           // Paul's messages — bold/primary
        case leader         // Clawrence's delegations/responses
        case agentReply     // Agent reply to Paul
        case agentToAgent   // Agent-to-agent coordination
        case system         // Routing info, summaries
    }

    let sender: String          // "paul", "clawrence", "macgyver", etc.
    let displayName: String     // "Paul", "Clawrence", "MacGyver"
    let text: String
    let type: MessageType
    let timestamp: Date
    let targetAgent: String?    // For @mentions
}

// MARK: - Group Chat View

/// Multi-agent group chat view for Clawrence's tab.
/// Routes messages through Clawrence's session — he delegates via Agent tool.
class GroupChatView: NSView {

    // Agent colors + initials
    private static let agentColors: [String: NSColor] = [
        "paul":      NSColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1.0),
        "clawrence": NSColor(red: 0.2, green: 0.25, blue: 0.45, alpha: 1.0),
        "minuel":    NSColor(red: 0.85, green: 0.35, blue: 0.15, alpha: 1.0),
        "clawrice":  NSColor(red: 0.15, green: 0.55, blue: 0.35, alpha: 1.0),
        "macgyver":  NSColor(red: 0.55, green: 0.25, blue: 0.65, alpha: 1.0),
        "clawdia":   NSColor(red: 0.75, green: 0.2, blue: 0.45, alpha: 1.0),
        "jensen":    NSColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1.0),
    ]
    private static let agentInitials: [String: String] = [
        "paul": "PT", "clawrence": "CL", "minuel": "MN", "clawrice": "CR",
        "macgyver": "MG", "clawdia": "CD", "jensen": "JN"
    ]
    private static let agentDisplayNames: [String: String] = [
        "paul": "Paul", "clawrence": "Clawrence", "minuel": "Minuel",
        "clawrice": "Clawrice", "macgyver": "MacGyver", "clawdia": "Clawdia",
        "jensen": "Jensen"
    ]
    private static let agentNames = ["clawrence", "minuel", "clawrice", "macgyver", "clawdia", "jensen"]
    private static let mentionOptions: [(id: String, label: String, desc: String)] = [
        ("channel", "@channel", "Broadcast to all agents"),
        ("clawrence", "@Clawrence", "Strategy & orchestration"),
        ("minuel", "@Minuel", "Support & operations"),
        ("clawrice", "@Clawrice", "Research & analytics"),
        ("macgyver", "@MacGyver", "Engineering & DevOps"),
        ("clawdia", "@Clawdia", "Marketing & sales"),
        ("jensen", "@Jensen", "Security & auditing"),
    ]

    // UI Components
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    let inputField = NSTextField()
    private var inputContainerRef: NSView?
    private var mentionPopup: NSView?
    private var onlineLabel: NSTextField?

    // State
    private var messages: [GroupChatMessage] = []
    private var currentStreamingSender = "clawrence"
    private var currentStreamingText = ""
    private var currentStreamBubble: NSView?
    private var isStreaming = false
    private var typingIndicatorWrapper: NSView?
    private var onlineCheckTimer: Timer?

    // Theme
    var themeOverride: PopoverTheme?
    private var theme: PopoverTheme {
        themeOverride ?? PopoverTheme.current
    }

    // Callbacks
    var onSendMessage: ((String) -> Void)?
    var onSummarize: (() -> Void)?

    // MARK: - Init

    override init(frame: NSRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Setup

    private func setupViews() {
        let t = theme
        wantsLayer = true
        layer?.backgroundColor = t.popoverBg.cgColor

        let padding: CGFloat = 10
        let inputHeight: CGFloat = 36

        // Header with summary button
        let headerHeight: CGFloat = 32
        let headerBar = NSView(frame: NSRect(x: 0, y: frame.height - headerHeight, width: frame.width, height: headerHeight))
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = t.inputBg.cgColor
        headerBar.autoresizingMask = [.width, .minYMargin]
        addSubview(headerBar)

        let groupLabel = NSTextField(labelWithString: "GROUP CHAT")
        groupLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        groupLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        groupLabel.frame = NSRect(x: 12, y: 8, width: 100, height: 16)
        headerBar.addSubview(groupLabel)

        let olLabel = NSTextField(labelWithString: "\(Self.countOnlineAgents()) agents online")
        olLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        olLabel.textColor = t.textDim
        olLabel.sizeToFit()
        olLabel.frame.origin = NSPoint(x: 90, y: 8)
        headerBar.addSubview(olLabel)
        self.onlineLabel = olLabel

        // Refresh online count every 10 seconds
        onlineCheckTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let count = Self.countOnlineAgents()
            self.onlineLabel?.stringValue = "\(count) agent\(count == 1 ? "" : "s") online"
            self.onlineLabel?.sizeToFit()
        }

        let summaryBtn = NSButton(title: "Summarize", target: self, action: #selector(summarizeTapped))
        summaryBtn.bezelStyle = .inline
        summaryBtn.isBordered = false
        summaryBtn.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        summaryBtn.contentTintColor = t.accentColor
        summaryBtn.sizeToFit()
        summaryBtn.frame.origin = NSPoint(x: frame.width - summaryBtn.frame.width - 12, y: 6)
        summaryBtn.autoresizingMask = [.minXMargin]
        headerBar.addSubview(summaryBtn)

        // Scroll area
        scrollView.frame = NSRect(
            x: 0, y: inputHeight + 12,
            width: frame.width,
            height: frame.height - inputHeight - 12 - headerHeight
        )
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear

        stackView.orientation = .vertical
        stackView.spacing = 4
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let clipView = NSClipView()
        clipView.drawsBackground = false
        clipView.documentView = stackView
        scrollView.contentView = clipView
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: clipView.leadingAnchor, constant: padding),
            stackView.widthAnchor.constraint(equalTo: clipView.widthAnchor, constant: -padding * 2),
        ])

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
        inputContainer.layer?.borderWidth = 0.5
        inputContainer.layer?.borderColor = NSColor(white: 0.90, alpha: 0.6).cgColor
        addSubview(inputContainer)
        inputContainerRef = inputContainer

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
        paddedCell.placeholderAttributedString = NSAttributedString(
            string: "@channel or @agent to target, or just type...",
            attributes: [.font: t.font, .foregroundColor: t.textDim]
        )
        inputField.cell = paddedCell
        inputField.target = self
        inputField.action = #selector(inputSubmitted)
        inputField.delegate = self
        inputContainer.addSubview(inputField)

        // Welcome message
        addSystemMessage("Group chat active. Use @channel to broadcast, @agent to target, or just type for Clawrence to route.")
    }

    // MARK: - Input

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

    @objc private func inputSubmitted() {
        let text = inputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        inputField.stringValue = ""
        dismissMentionPopup()

        let target = parseTarget(text)

        // Route through coordinator for real multi-agent chat
        isStreaming = true
        currentStreamingText = ""
        currentStreamBubble = nil
        GroupChatCoordinator.shared.activeView = self
        GroupChatCoordinator.shared.send(message: text, from: "paul", target: target)
    }

    @objc private func summarizeTapped() {
        isStreaming = true
        currentStreamingText = ""
        currentStreamBubble = nil
        GroupChatCoordinator.shared.activeView = self
        GroupChatCoordinator.shared.send(message: "Give me a summary of recent group chat activity — what was discussed, who handled what, any blockers.", from: "paul", target: "clawrence")
    }

    // MARK: - Message Wrapping

    private func parseTarget(_ text: String) -> String? {
        let lower = text.lowercased()
        if lower.hasPrefix("@channel") { return "channel" }
        for name in Self.agentNames {
            if lower.hasPrefix("@\(name)") { return name }
        }
        return nil
    }

    private func wrapForGroupChat(_ text: String) -> String {
        let target = parseTarget(text)

        if target == "channel" {
            return """
            [GROUP CHAT — BROADCAST to ALL AGENTS]
            Paul says to @channel: \(text.replacingOccurrences(of: "@channel", with: "").trimmingCharacters(in: .whitespaces))

            Route this to ALL relevant agents. Use the Agent tool to delegate to each agent that needs to act. Show your routing decision first, then delegate. Format your response clearly indicating which agent you're dispatching to.
            """
        } else if let agent = target {
            let displayName = Self.agentDisplayNames[agent] ?? agent
            let cleanText = text.replacingOccurrences(of: "@\(agent)", with: "", options: .caseInsensitive).trimmingCharacters(in: .whitespaces)
            return """
            [GROUP CHAT — TARGETED to @\(displayName)]
            Paul says to @\(displayName): \(cleanText)

            Route this message to \(displayName) using the Agent tool. Show the routing, then delegate.
            """
        } else {
            return """
            [GROUP CHAT — SMART ROUTE]
            Paul says: \(text)

            As the group chat dispatcher, determine which agent(s) this task belongs to. Show your routing decision (e.g. "Routing to @MacGyver" or "This touches @Jensen and @Clawdia — looping both in"). Then use the Agent tool to delegate to the appropriate agent(s). If this is a general question or strategy matter, handle it yourself.
            """
        }
    }

    // MARK: - Public API (called by GroupChatCoordinator)

    /// Append a user message bubble (called by coordinator, not by local input)
    func appendUserMessage(_ msg: GroupChatMessage) {
        appendMessage(msg)
    }

    /// Show typing indicator for a specific agent
    func showAgentTyping(_ agentName: String) {
        hideTypingIndicator()
        let displayName = Self.agentDisplayNames[agentName] ?? agentName.capitalized
        addSystemMessage("\(displayName) is typing...")
    }

    /// Append streaming text from a specific agent (coordinator-driven)
    func appendStreamingText(_ text: String, sender: String) {
        currentStreamingSender = sender
        currentStreamingText += text

        if let bubble = currentStreamBubble {
            updateStreamBubble(bubble, text: currentStreamingText)
        } else {
            // Remove the "is typing..." system message
            if let last = stackView.arrangedSubviews.last {
                // Check if it's a system typing indicator
                for sub in last.subviews {
                    if let tf = sub as? NSTextField, tf.stringValue.contains("is typing...") {
                        last.removeFromSuperview()
                        break
                    }
                }
            }
            let bubble = makeAgentBubble(sender: sender, text: currentStreamingText)
            stackView.addArrangedSubview(bubble)
            currentStreamBubble = bubble
            scrollToBottom()
        }
    }

    /// Legacy streaming (from WalkerCharacter DM routing — kept for compatibility)
    func appendStreamingText(_ text: String) {
        appendStreamingText(text, sender: currentStreamingSender)
    }

    func endStreaming() {
        isStreaming = false
        currentStreamBubble = nil
        currentStreamingText = ""
    }

    /// Replay a message from transcript (no scroll animation)
    func appendReplayMessage(_ msg: GroupChatMessage) {
        messages.append(msg)
        let row: NSView
        switch msg.type {
        case .user: row = makeUserRow(msg)
        case .leader: row = makeAgentRow(msg, isLeader: true)
        case .agentReply: row = makeAgentRow(msg, isLeader: false)
        case .agentToAgent: row = makeAgentToAgentRow(msg)
        case .system: row = makeSystemRow(msg.text)
        }
        stackView.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }

    func appendToolUse(toolName: String, summary: String) {
        // When Clawrence uses Agent tool, show routing message
        if toolName.lowercased() == "agent" || toolName.contains("Agent") {
            // Extract agent name from summary if possible
            var targetAgent = "agent"
            for name in Self.agentNames {
                if summary.lowercased().contains(name) {
                    targetAgent = name
                    break
                }
            }
            let displayName = Self.agentDisplayNames[targetAgent] ?? targetAgent.capitalized
            addSystemMessage("Routing to @\(displayName)...")
        } else {
            // Other tool use — show as Clawrence activity
            let row = makeToolRow(icon: "wrench.fill", text: "\(toolName): \(summary)", color: theme.textDim)
            stackView.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
            scrollToBottom()
        }
    }

    func appendToolResult(summary: String, isError: Bool) {
        // Agent results appear as agent replies
        if !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Try to identify which agent responded
            var respondingAgent = "clawrence"
            for name in Self.agentNames where name != "clawrence" {
                if summary.lowercased().contains(name) {
                    respondingAgent = name
                    break
                }
            }

            // Only show if it's meaningful content (not just status)
            if summary.count > 20 {
                let msg = GroupChatMessage(
                    sender: respondingAgent,
                    displayName: Self.agentDisplayNames[respondingAgent] ?? respondingAgent.capitalized,
                    text: summary,
                    type: .agentReply,
                    timestamp: Date(),
                    targetAgent: nil
                )
                appendMessage(msg)
            }
        }
    }

    func appendError(_ text: String) {
        let t = theme
        let row = makeToolRow(icon: "exclamationmark.triangle.fill", text: text, color: t.errorColor)
        stackView.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        scrollToBottom()
    }

    func showTypingIndicator() {
        guard typingIndicatorWrapper == nil else { return }
        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false

        let dot1 = makeDot(delay: 0)
        let dot2 = makeDot(delay: 0.15)
        let dot3 = makeDot(delay: 0.3)

        wrapper.addSubview(dot1)
        wrapper.addSubview(dot2)
        wrapper.addSubview(dot3)

        NSLayoutConstraint.activate([
            wrapper.heightAnchor.constraint(equalToConstant: 24),
            dot1.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 12),
            dot1.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
            dot2.leadingAnchor.constraint(equalTo: dot1.trailingAnchor, constant: 4),
            dot2.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
            dot3.leadingAnchor.constraint(equalTo: dot2.trailingAnchor, constant: 4),
            dot3.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
        ])

        stackView.addArrangedSubview(wrapper)
        wrapper.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        typingIndicatorWrapper = wrapper
        scrollToBottom()
    }

    func hideTypingIndicator() {
        typingIndicatorWrapper?.removeFromSuperview()
        typingIndicatorWrapper = nil
    }

    func clearChat() {
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        messages.removeAll()
        addSystemMessage("Group chat cleared. Use @channel to broadcast, @agent to target, or just type.")
    }

    // MARK: - Message Rendering

    private func appendMessage(_ msg: GroupChatMessage) {
        messages.append(msg)

        let row: NSView
        switch msg.type {
        case .user:
            row = makeUserRow(msg)
        case .leader:
            row = makeAgentRow(msg, isLeader: true)
        case .agentReply:
            row = makeAgentRow(msg, isLeader: false)
        case .agentToAgent:
            row = makeAgentToAgentRow(msg)
        case .system:
            row = makeSystemRow(msg.text)
        }

        stackView.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        scrollToBottom()
    }

    // MARK: - User Message Row

    private func makeUserRow(_ msg: GroupChatMessage) -> NSView {
        let t = theme
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        // Right-aligned user bubble (like DM)
        let bubble = NSView()
        bubble.wantsLayer = true
        bubble.layer?.cornerRadius = 14
        bubble.layer?.backgroundColor = t.accentColor.cgColor
        bubble.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(bubble)

        let label = NSTextField(wrappingLabelWithString: msg.text)
        label.font = t.font
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(label)

        // Timestamp + target indicator
        let timeStr = Self.formatTime(msg.timestamp)
        var targetText = ""
        if let target = msg.targetAgent {
            if target == "channel" {
                targetText = " to @channel"
            } else {
                targetText = " to @\(Self.agentDisplayNames[target] ?? target)"
            }
        }

        let metaLabel = NSTextField(labelWithString: timeStr + targetText)
        metaLabel.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        metaLabel.textColor = t.textDim
        metaLabel.alignment = .right
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(metaLabel)
        NSLayoutConstraint.activate([
            metaLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            metaLabel.bottomAnchor.constraint(equalTo: row.bottomAnchor),
        ])

        let bottomPad: CGFloat = 16

        NSLayoutConstraint.activate([
            bubble.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            bubble.topAnchor.constraint(equalTo: row.topAnchor, constant: 4),
            bubble.widthAnchor.constraint(lessThanOrEqualTo: row.widthAnchor, multiplier: 0.8),

            label.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -8),

            row.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: bottomPad + 4),
        ])

        return row
    }

    // MARK: - Agent Message Row

    private func makeAgentRow(_ msg: GroupChatMessage, isLeader: Bool) -> NSView {
        let t = theme
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let agentColor = Self.agentColors[msg.sender] ?? t.textDim
        let initials = Self.agentInitials[msg.sender] ?? "??"

        // Avatar circle
        let avatar = NSView()
        avatar.wantsLayer = true
        avatar.layer?.cornerRadius = 14
        avatar.layer?.backgroundColor = agentColor.withAlphaComponent(0.15).cgColor
        avatar.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(avatar)

        let initialsLabel = NSTextField(labelWithString: initials)
        initialsLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        initialsLabel.textColor = agentColor
        initialsLabel.alignment = .center
        initialsLabel.translatesAutoresizingMaskIntoConstraints = false
        avatar.addSubview(initialsLabel)

        // Name label
        let nameLabel = NSTextField(labelWithString: msg.displayName)
        nameLabel.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        nameLabel.textColor = agentColor
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(nameLabel)

        // Timestamp next to name
        let timeLabel = NSTextField(labelWithString: Self.formatTime(msg.timestamp))
        timeLabel.font = NSFont.systemFont(ofSize: 9, weight: .regular)
        timeLabel.textColor = t.textDim
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(timeLabel)

        var lastNameAnchor = nameLabel.trailingAnchor

        // Role badge for leader
        if isLeader {
            let badge = NSTextField(labelWithString: "LEADER")
            badge.font = NSFont.systemFont(ofSize: 8, weight: .bold)
            badge.textColor = t.textDim
            badge.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(badge)
            NSLayoutConstraint.activate([
                badge.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 6),
                badge.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            ])
            lastNameAnchor = badge.trailingAnchor
        }

        NSLayoutConstraint.activate([
            timeLabel.leadingAnchor.constraint(equalTo: lastNameAnchor, constant: 6),
            timeLabel.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
        ])

        // Message bubble
        let bubble = NSView()
        bubble.wantsLayer = true
        bubble.layer?.cornerRadius = 12
        bubble.layer?.backgroundColor = t.inputBg.cgColor
        if isLeader {
            bubble.layer?.borderWidth = 0.5
            bubble.layer?.borderColor = agentColor.withAlphaComponent(0.2).cgColor
        }
        bubble.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(bubble)

        let textLabel = NSTextField(wrappingLabelWithString: msg.text)
        textLabel.font = t.font
        textLabel.textColor = t.textPrimary
        textLabel.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(textLabel)

        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            avatar.topAnchor.constraint(equalTo: row.topAnchor, constant: 4),
            avatar.widthAnchor.constraint(equalToConstant: 28),
            avatar.heightAnchor.constraint(equalToConstant: 28),

            initialsLabel.centerXAnchor.constraint(equalTo: avatar.centerXAnchor),
            initialsLabel.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),

            nameLabel.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8),
            nameLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 4),

            bubble.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8),
            bubble.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
            bubble.widthAnchor.constraint(lessThanOrEqualTo: row.widthAnchor, multiplier: 0.85, constant: -36),

            textLabel.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 10),
            textLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -10),
            textLabel.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 6),
            textLabel.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -6),

            row.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: 4),
        ])

        return row
    }

    // MARK: - Agent-to-Agent Row (de-emphasized)

    private func makeAgentToAgentRow(_ msg: GroupChatMessage) -> NSView {
        let t = theme
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.alphaValue = 0.6  // De-emphasized

        let agentColor = Self.agentColors[msg.sender] ?? t.textDim
        let initials = Self.agentInitials[msg.sender] ?? "??"

        let initialsLabel = NSTextField(labelWithString: initials)
        initialsLabel.font = NSFont.systemFont(ofSize: 8, weight: .bold)
        initialsLabel.textColor = agentColor
        initialsLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(initialsLabel)

        let textLabel = NSTextField(wrappingLabelWithString: msg.text)
        textLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        textLabel.textColor = t.textDim
        textLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(textLabel)

        NSLayoutConstraint.activate([
            initialsLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 4),
            initialsLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 2),

            textLabel.leadingAnchor.constraint(equalTo: initialsLabel.trailingAnchor, constant: 6),
            textLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            textLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 2),

            row.bottomAnchor.constraint(equalTo: textLabel.bottomAnchor, constant: 2),
        ])

        return row
    }

    // MARK: - System Row

    private func makeSystemRow(_ text: String) -> NSView {
        let t = theme
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        label.textColor = t.textDim
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(label)

        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: row.centerXAnchor),
            label.topAnchor.constraint(equalTo: row.topAnchor, constant: 6),
            row.bottomAnchor.constraint(equalTo: label.bottomAnchor, constant: 6),
            label.widthAnchor.constraint(lessThanOrEqualTo: row.widthAnchor, constant: -20),
        ])

        return row
    }

    // MARK: - Streaming Bubble

    private func makeAgentBubble(sender: String, text: String) -> NSView {
        let t = theme
        let agentColor = Self.agentColors[sender] ?? t.textDim
        let initials = Self.agentInitials[sender] ?? "CL"
        let displayName = Self.agentDisplayNames[sender] ?? "Clawrence"

        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        // Avatar
        let avatar = NSView()
        avatar.wantsLayer = true
        avatar.layer?.cornerRadius = 14
        avatar.layer?.backgroundColor = agentColor.withAlphaComponent(0.15).cgColor
        avatar.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(avatar)

        let iLabel = NSTextField(labelWithString: initials)
        iLabel.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        iLabel.textColor = agentColor
        iLabel.alignment = .center
        iLabel.translatesAutoresizingMaskIntoConstraints = false
        avatar.addSubview(iLabel)

        let nameLabel = NSTextField(labelWithString: displayName)
        nameLabel.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        nameLabel.textColor = agentColor
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(nameLabel)

        let bubble = NSView()
        bubble.wantsLayer = true
        bubble.layer?.cornerRadius = 12
        bubble.layer?.backgroundColor = t.inputBg.cgColor
        bubble.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(bubble)

        let textLabel = NSTextField(wrappingLabelWithString: text)
        textLabel.font = t.font
        textLabel.textColor = t.textPrimary
        textLabel.tag = 999  // Tag for finding during updates
        textLabel.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(textLabel)

        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            avatar.topAnchor.constraint(equalTo: row.topAnchor, constant: 4),
            avatar.widthAnchor.constraint(equalToConstant: 28),
            avatar.heightAnchor.constraint(equalToConstant: 28),

            iLabel.centerXAnchor.constraint(equalTo: avatar.centerXAnchor),
            iLabel.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),

            nameLabel.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8),
            nameLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 4),

            bubble.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8),
            bubble.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
            bubble.widthAnchor.constraint(lessThanOrEqualTo: row.widthAnchor, multiplier: 0.85, constant: -36),

            textLabel.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 10),
            textLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -10),
            textLabel.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 6),
            textLabel.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -6),

            row.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: 4),
        ])

        return row
    }

    private func updateStreamBubble(_ bubble: NSView, text: String) {
        // Find the text label by tag
        func findLabel(in view: NSView) -> NSTextField? {
            if let tf = view as? NSTextField, tf.tag == 999 { return tf }
            for sub in view.subviews {
                if let found = findLabel(in: sub) { return found }
            }
            return nil
        }
        if let label = findLabel(in: bubble) {
            label.stringValue = text
        }
        scrollToBottom()
    }

    // MARK: - Helpers

    func addSystemMessage(_ text: String) {
        let msg = GroupChatMessage(
            sender: "system", displayName: "System", text: text,
            type: .system, timestamp: Date(), targetAgent: nil
        )
        appendMessage(msg)
    }

    private func detectSpeaker(from text: String) {
        // Try to detect agent name from response patterns like "Routing to @MacGyver"
        let lower = text.lowercased()
        for name in Self.agentNames where name != "clawrence" {
            if lower.contains("routing to @\(name)") || lower.contains("delegating to \(name)") {
                // Don't change speaker mid-stream — Clawrence is narrating
                break
            }
        }
    }

    private func makeToolRow(icon: String, text: String, color: NSColor) -> NSView {
        let t = theme
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        iconView.contentTintColor = color
        iconView.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(iconView)

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        label.textColor = t.textDim
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(label)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 20),
            iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),
            iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 12),
            iconView.heightAnchor.constraint(equalToConstant: 12),
            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        return row
    }

    private func makeDot(delay: Double) -> NSView {
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3
        dot.layer?.backgroundColor = theme.textDim.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),
        ])

        let bounce = CABasicAnimation(keyPath: "transform.translation.y")
        bounce.fromValue = 0
        bounce.toValue = -4
        bounce.duration = 0.35
        bounce.autoreverses = true
        bounce.repeatCount = .infinity
        bounce.beginTime = CACurrentMediaTime() + delay
        dot.layer?.add(bounce, forKey: "bounce")

        return dot
    }

    /// Format timestamp as "3:42 PM" for display in bubbles
    private static func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }

    /// Count online agents from heartbeat files (stale > 5 min = offline)
    static func countOnlineAgents() -> Int {
        let heartbeatDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/heartbeats")
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: heartbeatDir, includingPropertiesForKeys: nil
        ) else { return 6 } // Default fallback

        let staleThreshold: TimeInterval = 300 // 5 minutes
        var online = 0

        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let timestamp = json["timestamp"] as? String
            else { continue }

            let iso = ISO8601DateFormatter()
            if let date = iso.date(from: timestamp),
               Date().timeIntervalSince(date) < staleThreshold {
                online += 1
            }
        }

        return max(online, 0)
    }

    private func scrollToBottom() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let contentHeight = self.stackView.fittingSize.height
            let visibleHeight = self.scrollView.contentView.bounds.height
            if contentHeight > visibleHeight {
                let point = NSPoint(x: 0, y: contentHeight - visibleHeight)
                self.scrollView.contentView.scroll(to: point)
                self.scrollView.reflectScrolledClipView(self.scrollView.contentView)
            }
        }
    }
}

// MARK: - Mention Autocomplete

extension GroupChatView: NSTextFieldDelegate {

    func controlTextDidChange(_ obj: Notification) {
        let text = inputField.stringValue
        // Check if user just typed @ or is mid-mention
        if let atRange = findActiveMention(in: text) {
            let query = String(text[atRange]).lowercased()
            let filtered = Self.mentionOptions.filter { option in
                query.isEmpty || option.id.hasPrefix(query) || option.label.lowercased().hasPrefix("@\(query)")
            }
            if !filtered.isEmpty {
                showMentionPopup(options: filtered)
            } else {
                dismissMentionPopup()
            }
        } else {
            dismissMentionPopup()
        }
    }

    /// Finds the text after the last `@` if the cursor is right after it (no space after @)
    private func findActiveMention(in text: String) -> Range<String.Index>? {
        guard let atIdx = text.lastIndex(of: "@") else { return nil }
        let afterAt = text.index(after: atIdx)
        // Only trigger if @ is at start or preceded by a space
        if atIdx != text.startIndex {
            let before = text.index(before: atIdx)
            if !text[before].isWhitespace { return nil }
        }
        // Everything after @ up to end (no space means still typing the mention)
        let remaining = text[afterAt...]
        if remaining.contains(" ") { return nil }
        return afterAt..<text.endIndex
    }

    private func showMentionPopup(options: [(id: String, label: String, desc: String)]) {
        dismissMentionPopup()

        let t = theme
        let rowHeight: CGFloat = 32
        let popupWidth: CGFloat = 220
        let popupHeight = CGFloat(options.count) * rowHeight + 8

        // Position above the input field
        guard let inputContainer = inputContainerRef else { return }
        let popupX = inputContainer.frame.origin.x
        let popupY = inputContainer.frame.maxY + 4

        let popup = NSView(frame: NSRect(x: popupX, y: popupY, width: popupWidth, height: popupHeight))
        popup.wantsLayer = true
        popup.layer?.cornerRadius = 10
        popup.layer?.backgroundColor = t.inputBg.cgColor
        popup.layer?.borderWidth = 0.5
        popup.layer?.borderColor = t.popoverBorder.cgColor
        popup.layer?.shadowColor = NSColor.black.withAlphaComponent(0.2).cgColor
        popup.layer?.shadowOffset = NSSize(width: 0, height: 2)
        popup.layer?.shadowRadius = 8
        popup.layer?.shadowOpacity = 1

        for (i, option) in options.enumerated() {
            let y = popupHeight - CGFloat(i + 1) * rowHeight - 4
            let row = NSButton(frame: NSRect(x: 4, y: y, width: popupWidth - 8, height: rowHeight))
            row.bezelStyle = .inline
            row.isBordered = false
            row.wantsLayer = true
            row.layer?.cornerRadius = 6
            row.tag = i

            // Attributed title: bold label + dim description
            let attrStr = NSMutableAttributedString()
            attrStr.append(NSAttributedString(string: option.label, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: t.textPrimary
            ]))
            attrStr.append(NSAttributedString(string: "  \(option.desc)", attributes: [
                .font: NSFont.systemFont(ofSize: 10, weight: .regular),
                .foregroundColor: t.textDim
            ]))
            row.attributedTitle = attrStr
            row.alignment = .left
            row.target = self
            row.action = #selector(mentionSelected(_:))
            popup.addSubview(row)
        }

        addSubview(popup)
        mentionPopup = popup
    }

    private func dismissMentionPopup() {
        mentionPopup?.removeFromSuperview()
        mentionPopup = nil
    }

    @objc private func mentionSelected(_ sender: NSButton) {
        let idx = sender.tag
        let options = Self.mentionOptions.filter { option in
            let text = inputField.stringValue
            if let range = findActiveMention(in: text) {
                let query = String(text[range]).lowercased()
                return query.isEmpty || option.id.hasPrefix(query) || option.label.lowercased().hasPrefix("@\(query)")
            }
            return true
        }
        guard idx < options.count else { return }
        let selected = options[idx]

        // Replace @partial with the full mention
        var text = inputField.stringValue
        if let atIdx = text.lastIndex(of: "@") {
            text = String(text[..<atIdx])
        }
        inputField.stringValue = text + selected.label + " "
        dismissMentionPopup()

        // Re-focus and move cursor to end
        window?.makeFirstResponder(inputField)
        if let editor = inputField.currentEditor() {
            editor.selectedRange = NSRange(location: inputField.stringValue.count, length: 0)
        }
    }
}
