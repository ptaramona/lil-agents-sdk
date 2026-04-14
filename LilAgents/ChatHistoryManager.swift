import Foundation

// MARK: - ChatHistoryManager

/// Persists chat history to disk so agent sessions survive app restart.
/// History is stored as JSON at ~/.claude/agent-history/{agentName}.json
class ChatHistoryManager {

    static let shared = ChatHistoryManager()

    // MARK: - Constants

    private static let maxMessages = 200
    private static let debounceInterval: TimeInterval = 2.0

    // MARK: - Private State

    private let fileQueue = DispatchQueue(label: "com.lilagents.chathistory.fileio")
    private var pendingSaves: [String: DispatchWorkItem] = [:]

    private var historyDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/agent-history")
    }

    private init() {}

    // MARK: - Public API

    /// Saves the chat history for a given agent. Writes are debounced to avoid
    /// excessive disk I/O -- at most one write per 2 seconds per agent.
    func save(agentName: String, history: [AgentMessage]) {
        let trimmed = Array(history.suffix(Self.maxMessages))

        fileQueue.async { [weak self] in
            guard let self = self else { return }
            self.pendingSaves[agentName]?.cancel()
            let workItem = DispatchWorkItem { [weak self] in
                self?.writeHistoryToDisk(agentName: agentName, history: trimmed)
                self?.pendingSaves.removeValue(forKey: agentName)
            }
            self.pendingSaves[agentName] = workItem
            self.fileQueue.asyncAfter(
                deadline: .now() + Self.debounceInterval,
                execute: workItem
            )
        }
    }

    /// Loads the persisted chat history for a given agent. Returns an empty
    /// array if no history file exists or if the file cannot be parsed.
    /// Reads directly on the calling thread to avoid potential sync deadlocks.
    func load(agentName: String) -> [AgentMessage] {
        return readHistoryFromDisk(agentName: agentName)
    }

    /// Removes the persisted history file for a given agent.
    func clear(agentName: String) {
        fileQueue.async { [weak self] in
            guard let self = self else { return }
            let fileURL = self.fileURL(for: agentName)
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    // MARK: - Private Helpers

    private func fileURL(for agentName: String) -> URL {
        let sanitized = agentName
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ".", with: "_")
        return historyDirectory.appendingPathComponent("\(sanitized).json")
    }

    private func ensureDirectoryExists() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: historyDirectory.path) {
            try? fm.createDirectory(
                at: historyDirectory,
                withIntermediateDirectories: true,
                attributes: nil
            )
        }
    }

    // MARK: Role Mapping

    private func roleToString(_ role: AgentMessage.Role) -> String {
        switch role {
        case .user:       return "user"
        case .assistant:  return "assistant"
        case .error:      return "error"
        case .toolUse:    return "toolUse"
        case .toolResult: return "toolResult"
        }
    }

    private func stringToRole(_ string: String) -> AgentMessage.Role? {
        switch string {
        case "user":       return .user
        case "assistant":  return .assistant
        case "error":      return .error
        case "toolUse":    return .toolUse
        case "toolResult": return .toolResult
        default:           return nil
        }
    }

    // MARK: Disk I/O (always called on fileQueue)

    private func writeHistoryToDisk(agentName: String, history: [AgentMessage]) {
        ensureDirectoryExists()

        let payload: [[String: String]] = history.map { message in
            [
                "role": roleToString(message.role),
                "text": message.text
            ]
        }

        guard let data = try? JSONSerialization.data(
            withJSONObject: payload,
            options: [.prettyPrinted, .sortedKeys]
        ) else {
            return
        }

        let fileURL = fileURL(for: agentName)
        try? data.write(to: fileURL, options: .atomic)
    }

    private func readHistoryFromDisk(agentName: String) -> [AgentMessage] {
        let fileURL = fileURL(for: agentName)

        guard let data = try? Data(contentsOf: fileURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [[String: String]]
        else {
            return []
        }

        return json.compactMap { entry in
            guard let roleString = entry["role"],
                  let role = stringToRole(roleString),
                  let text = entry["text"]
            else {
                return nil
            }
            return AgentMessage(role: role, text: text)
        }
    }
}
