import AppKit

// MARK: - Group Chat Coordinator
// Manages real multi-agent group chat — shared transcript, session routing, turn management.
// Also bridges to the file-based message bus at ~/.claude/group-chat/messages.jsonl
// so CLI agents can participate in the group chat.

class GroupChatCoordinator {
    static let shared = GroupChatCoordinator()

    // Agent registry
    struct AgentRegistration {
        let name: String
        let displayName: String
        let color: NSColor
        weak var character: WalkerCharacter?
        var session: (any AgentSession)? { character?.session }
    }

    private(set) var agents: [String: AgentRegistration] = [:]

    // Shared transcript (capped)
    private(set) var transcript: [GroupChatMessage] = []
    private let maxTranscriptMessages = 60

    // Active group chat view (whichever agent's popover has group chat open)
    weak var activeView: GroupChatView?

    // Turn management
    private var pendingAgents: [String] = []
    private var isProcessingTurn = false
    private var currentUserMessage = ""
    private var currentAgentStreamText = ""
    private var currentStreamingAgent: String?

    // Saved session callbacks — restored after group chat turn
    private var savedCallbacks: [String: SavedCallbacks] = [:]

    struct SavedCallbacks {
        let onText: ((String) -> Void)?
        let onError: ((String) -> Void)?
        let onToolUse: ((String, [String: Any]) -> Void)?
        let onToolResult: ((String, Bool) -> Void)?
        let onTurnComplete: (() -> Void)?
        let onProcessExit: (() -> Void)?
    }

    // File bus — bridge to CLI agents
    private let fileBusQueue = DispatchQueue(label: "com.lilagents.groupchat.filebus")
    private var fileBusTimer: DispatchSourceTimer?
    private var lastReadLineCount: Int = 0

    private var messagesFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/group-chat/messages.jsonl")
    }

    private var chatDirURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/group-chat")
    }

    private static let agentDisplayNames: [String: String] = [
        "paul": "Paul", "clawrence": "Clawrence", "minuel": "Minuel",
        "clawrice": "Clawrice", "macgyver": "MacGyver", "clawdia": "Clawdia",
        "jensen": "Jensen", "system": "System"
    ]

    // Notification badge
    private(set) var unreadCLIMessageCount: Int = 0
    var onUnreadCountChanged: ((Int) -> Void)?

    private init() {
        ensureChatDirectory()
        loadRecentHistory()
        startFileBusPolling()
    }

    // MARK: - Registration

    func register(name: String, displayName: String, color: NSColor, character: WalkerCharacter) {
        agents[name] = AgentRegistration(name: name, displayName: displayName, color: color, character: character)
    }

    // MARK: - Send Message

    func send(message: String, from sender: String = "paul", target: String?) {
        let targetAgent = target

        // Add user message to transcript
        let userMsg = GroupChatMessage(
            sender: sender,
            displayName: "Paul",
            text: message,
            type: .user,
            timestamp: Date(),
            targetAgent: targetAgent
        )
        appendToTranscript(userMsg)

        DispatchQueue.main.async { [weak self] in
            self?.activeView?.appendUserMessage(userMsg)
        }

        // Determine target agents
        let targetAgents: [String]
        if targetAgent == "channel" {
            targetAgents = Array(agents.keys).sorted()
        } else if let specific = targetAgent {
            targetAgents = [specific]
        } else {
            // Smart route: ask Clawrence to decide, or default to him
            targetAgents = ["clawrence"]
        }

        // Strip the @mention prefix from the message for cleaner context
        var cleanMessage = message
        if let atIdx = message.firstIndex(of: "@") {
            let afterAt = message[message.index(after: atIdx)...]
            if let spaceIdx = afterAt.firstIndex(of: " ") {
                cleanMessage = String(afterAt[afterAt.index(after: spaceIdx)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        if cleanMessage.isEmpty { cleanMessage = message }

        currentUserMessage = cleanMessage
        pendingAgents = targetAgents
        isProcessingTurn = true

        dispatchNext()
    }

    // MARK: - Dispatch

    private func dispatchNext() {
        guard !pendingAgents.isEmpty else {
            isProcessingTurn = false
            return
        }

        let agentName = pendingAgents.removeFirst()
        guard let reg = agents[agentName] else {
            dispatchNext()
            return
        }

        // Ensure session exists and is running
        guard let character = reg.character else {
            dispatchNext()
            return
        }

        ensureSession(for: character)

        guard let session = character.session else {
            DispatchQueue.main.async { [weak self] in
                self?.activeView?.addSystemMessage("\(reg.displayName) is unavailable.")
            }
            dispatchNext()
            return
        }

        currentStreamingAgent = agentName
        currentAgentStreamText = ""

        // Save existing callbacks
        savedCallbacks[agentName] = SavedCallbacks(
            onText: session.onText,
            onError: session.onError,
            onToolUse: session.onToolUse,
            onToolResult: session.onToolResult,
            onTurnComplete: session.onTurnComplete,
            onProcessExit: session.onProcessExit
        )

        // Wire group chat callbacks
        wireGroupCallbacks(for: agentName, session: session)

        // Build context-injected prompt
        let contextMessage = buildContextPrompt(for: agentName, userMessage: currentUserMessage)

        DispatchQueue.main.async { [weak self] in
            self?.activeView?.showAgentTyping(agentName)
        }

        session.send(message: contextMessage)
    }

    private func ensureSession(for character: WalkerCharacter) {
        if character.session == nil {
            let newSession = AgentProvider.current.createSession(agentName: character.agentName)
            character.session = newSession
            character.wireSessionForDM(newSession)
            newSession.start()

            // Load history
            if let name = character.agentName, let claudeSession = newSession as? ClaudeSession {
                let saved = ChatHistoryManager.shared.load(agentName: name)
                if !saved.isEmpty {
                    claudeSession.loadHistory(saved)
                }
            }
        } else if let session = character.session, !session.isRunning {
            session.start()
        }
    }

    // MARK: - Context Building

    private func buildContextPrompt(for agentName: String, userMessage: String) -> String {
        let reg = agents[agentName]
        let displayName = reg?.displayName ?? agentName.capitalized

        // Recent transcript (last 20 messages)
        let recent = transcript.suffix(20)
        var context = """
        [GROUP CHAT — You are \(displayName) in a multi-agent team chat with Paul (the user)]
        You are in a live group conversation. Other agents may have already responded.

        Recent conversation:
        """

        for msg in recent {
            let sender = msg.displayName
            let preview = String(msg.text.prefix(300))
            context += "\n[\(sender)]: \(preview)"
        }

        context += """

        ---
        Paul's latest message to you: \(userMessage)

        Respond naturally and concisely as \(displayName). Stay in your lane — focus on your area of expertise. If this isn't in your domain, say so briefly and suggest who should handle it. Do NOT use the Agent tool — you are responding directly in the group chat.
        """

        return context
    }

    // MARK: - Group Chat Callbacks

    private func wireGroupCallbacks(for agentName: String, session: any AgentSession) {
        let displayName = agents[agentName]?.displayName ?? agentName.capitalized

        session.onText = { [weak self] text in
            guard let self = self else { return }
            self.currentAgentStreamText += text
            DispatchQueue.main.async {
                self.activeView?.appendStreamingText(text, sender: agentName)
            }
        }

        session.onTurnComplete = { [weak self] in
            guard let self = self else { return }
            let finalText = self.currentAgentStreamText

            // Add completed message to transcript
            let msg = GroupChatMessage(
                sender: agentName,
                displayName: displayName,
                text: finalText,
                type: .agentReply,
                timestamp: Date(),
                targetAgent: nil
            )
            self.appendToTranscript(msg)

            DispatchQueue.main.async {
                self.activeView?.endStreaming()
            }

            // Restore original callbacks
            self.restoreCallbacks(for: agentName, session: session)

            // Dispatch to next agent if broadcast
            self.currentStreamingAgent = nil
            self.dispatchNext()
        }

        session.onError = { [weak self] text in
            DispatchQueue.main.async {
                self?.activeView?.appendError("[\(displayName)] \(text)")
            }
            // Still proceed to next agent
            self?.restoreCallbacks(for: agentName, session: session)
            self?.currentStreamingAgent = nil
            self?.dispatchNext()
        }

        session.onToolUse = { [weak self] toolName, input in
            DispatchQueue.main.async {
                self?.activeView?.appendToolUse(toolName: toolName, summary: "\(displayName) using \(toolName)")
            }
        }

        session.onToolResult = { [weak self] summary, isError in
            // Tool results are part of the agent's turn — don't show raw results
            // The agent will summarize in their response text
        }

        session.onProcessExit = { [weak self] in
            DispatchQueue.main.async {
                self?.activeView?.appendError("\(displayName) session ended unexpectedly.")
            }
            self?.restoreCallbacks(for: agentName, session: session)
            self?.currentStreamingAgent = nil
            self?.dispatchNext()
        }
    }

    private func restoreCallbacks(for agentName: String, session: any AgentSession) {
        guard let saved = savedCallbacks[agentName] else { return }
        session.onText = saved.onText
        session.onError = saved.onError
        session.onToolUse = saved.onToolUse
        session.onToolResult = saved.onToolResult
        session.onTurnComplete = saved.onTurnComplete
        session.onProcessExit = saved.onProcessExit
        savedCallbacks.removeValue(forKey: agentName)
    }

    // MARK: - Transcript

    private func appendToTranscript(_ msg: GroupChatMessage, writeToFile: Bool = true) {
        transcript.append(msg)
        if transcript.count > maxTranscriptMessages {
            transcript.removeFirst(transcript.count - maxTranscriptMessages)
        }
        // Persist to file bus so CLI agents can see it
        // Skip writing when the message was just read FROM the file bus (prevents duplicates)
        if writeToFile {
            writeToFileBus(msg)
        }
    }

    func clearTranscript() {
        transcript.removeAll()
    }

    /// Replay existing transcript into a view (when opening group chat)
    func replayTranscript(into view: GroupChatView) {
        for msg in transcript {
            view.appendReplayMessage(msg)
        }
    }

    // MARK: - File Bus (CLI Agent Bridge)

    /// Reset unread count (called when user opens group chat)
    func markCLIMessagesRead() {
        unreadCLIMessageCount = 0
        onUnreadCountChanged?(0)
    }

    private func ensureChatDirectory() {
        let fm = FileManager.default
        let dir = chatDirURL.path
        if !fm.fileExists(atPath: dir) {
            try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        }
        let cursorsDir = chatDirURL.appendingPathComponent("cursors").path
        if !fm.fileExists(atPath: cursorsDir) {
            try? fm.createDirectory(atPath: cursorsDir, withIntermediateDirectories: true)
        }
        // Touch messages file
        let messagesPath = messagesFileURL.path
        if !fm.fileExists(atPath: messagesPath) {
            fm.createFile(atPath: messagesPath, contents: nil)
        }
        // Initialize line count to current file length (don't replay old messages)
        if let data = try? String(contentsOf: messagesFileURL, encoding: .utf8) {
            lastReadLineCount = data.components(separatedBy: "\n").filter { !$0.isEmpty }.count
        }
    }

    /// Load recent messages from JSONL on app launch (last 30 messages)
    private func loadRecentHistory() {
        guard let data = try? String(contentsOf: messagesFileURL, encoding: .utf8) else { return }
        let lines = data.components(separatedBy: "\n").filter { !$0.isEmpty }
        let recentLines = lines.suffix(30)

        for line in recentLines {
            guard let jsonData = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                  let sender = json["sender"] as? String,
                  let message = json["message"] as? String,
                  let timestamp = json["timestamp"] as? String
            else { continue }

            let target = json["target"] as? String
            let displayName = Self.agentDisplayNames[sender] ?? sender.capitalized

            let msgType: GroupChatMessage.MessageType
            if sender == "paul" {
                msgType = .user
            } else if sender == "system" {
                msgType = .system
            } else if sender == "clawrence" {
                msgType = .leader
            } else {
                msgType = .agentReply
            }

            let iso = ISO8601DateFormatter()
            let date = iso.date(from: timestamp) ?? Date()

            let chatMsg = GroupChatMessage(
                sender: sender,
                displayName: displayName,
                text: message,
                type: msgType,
                timestamp: date,
                targetAgent: target
            )
            transcript.append(chatMsg)
        }

        // Cap transcript
        if transcript.count > maxTranscriptMessages {
            transcript.removeFirst(transcript.count - maxTranscriptMessages)
        }

        // Set line count so polling doesn't re-process these
        lastReadLineCount = lines.count
    }

    /// Write a message to the JSONL file so CLI agents can see it
    func writeToFileBus(_ msg: GroupChatMessage) {
        fileBusQueue.async { [weak self] in
            guard let self = self else { return }

            let iso8601 = ISO8601DateFormatter()
            let timestamp = iso8601.string(from: msg.timestamp)
            let id = "\(Int(msg.timestamp.timeIntervalSince1970 * 1000))"

            // Escape the message text for JSON
            let escapedText = msg.text
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
                .replacingOccurrences(of: "\t", with: "\\t")

            let targetJSON: String
            if let target = msg.targetAgent {
                targetJSON = "\"\(target)\""
            } else {
                targetJSON = "null"
            }

            let line = "{\"id\":\"\(id)\",\"sender\":\"\(msg.sender)\",\"message\":\"\(escapedText)\",\"target\":\(targetJSON),\"timestamp\":\"\(timestamp)\",\"source\":\"app\"}\n"

            if let data = line.data(using: .utf8) {
                if let handle = try? FileHandle(forWritingTo: self.messagesFileURL) {
                    handle.seekToEndOfFile()
                    handle.write(data)
                    handle.closeFile()
                    self.lastReadLineCount += 1
                }
            }
        }
    }

    /// Poll the messages file for new messages from CLI agents
    private func startFileBusPolling() {
        let timer = DispatchSource.makeTimerSource(queue: fileBusQueue)
        timer.schedule(deadline: .now() + 3, repeating: 3.0)
        timer.setEventHandler { [weak self] in
            self?.checkFileBusForNewMessages()
        }
        timer.resume()
        fileBusTimer = timer
    }

    private func checkFileBusForNewMessages() {
        guard let data = try? String(contentsOf: messagesFileURL, encoding: .utf8) else { return }

        let lines = data.components(separatedBy: "\n").filter { !$0.isEmpty }
        guard lines.count > lastReadLineCount else { return }

        let newLines = Array(lines[lastReadLineCount...])
        lastReadLineCount = lines.count

        for line in newLines {
            guard let jsonData = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                  let source = json["source"] as? String,
                  source == "cli",  // Only process messages from CLI agents
                  let sender = json["sender"] as? String,
                  let message = json["message"] as? String
            else { continue }

            let target = json["target"] as? String
            let displayName = Self.agentDisplayNames[sender] ?? sender.capitalized

            let msgType: GroupChatMessage.MessageType
            if sender == "paul" || sender == "system" {
                msgType = .system
            } else {
                msgType = .agentToAgent
            }

            let chatMsg = GroupChatMessage(
                sender: sender,
                displayName: displayName,
                text: message,
                type: msgType,
                timestamp: Date(),
                targetAgent: target
            )

            // writeToFile: false — this message came FROM the file bus,
            // don't write it back (fixes duplicate message bug CS-6)
            appendToTranscript(chatMsg, writeToFile: false)

            // Track unread CLI messages
            self.unreadCLIMessageCount += 1

            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.activeView?.appendReplayMessage(chatMsg)
                self.onUnreadCountChanged?(self.unreadCLIMessageCount)
            }
        }
    }
}
