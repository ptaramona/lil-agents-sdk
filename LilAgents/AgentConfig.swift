import AppKit

// MARK: - AgentConfig Model

struct AgentConfig: Codable, Identifiable {
    var id: String
    var displayName: String
    var color: String          // hex color e.g. "#FF6B35"
    var provider: String       // "claude", "codex", "copilot"
    var videoName: String      // bundled video asset name e.g. "walk-businessman-01"
    var workingVideoName: String?
    var active: Bool

    var nsColor: NSColor {
        NSColor(hex: color) ?? .gray
    }
}

struct AgentConfigFile: Codable {
    var version: Int = 1
    var agents: [AgentConfig]
}

// MARK: - NSColor Hex Extension

extension NSColor {
    convenience init?(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let rgb = UInt64(h, radix: 16) else { return nil }
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255.0,
            green: CGFloat((rgb >> 8) & 0xFF) / 255.0,
            blue: CGFloat(rgb & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    var hexString: String {
        guard let rgb = usingColorSpace(.sRGB) else { return "#808080" }
        return String(format: "#%02X%02X%02X",
                      Int(rgb.redComponent * 255),
                      Int(rgb.greenComponent * 255),
                      Int(rgb.blueComponent * 255))
    }
}

// MARK: - ConfigManager Singleton

class ConfigManager {
    static let shared = ConfigManager()

    private let configDir = NSHomeDirectory() + "/.lilagents"
    private var configPath: String { configDir + "/agents.json" }

    static let defaults: [AgentConfig] = [
        AgentConfig(id: "agent-1", displayName: "Agent 1", color: "#333333", provider: "claude", videoName: "walk-businessman-01", workingVideoName: "clawrence-working", active: true),
        AgentConfig(id: "agent-2", displayName: "Agent 2", color: "#3373D9", provider: "claude", videoName: "walk-minuel-01", workingVideoName: "minuel-working", active: true),
        AgentConfig(id: "agent-3", displayName: "Agent 3", color: "#8C40A6", provider: "claude", videoName: "walk-clawrice-01", workingVideoName: "clawrice-working", active: true),
        AgentConfig(id: "agent-4", displayName: "Agent 4", color: "#269959", provider: "claude", videoName: "walk-macgyver-01", workingVideoName: "macgyver-working", active: true),
        AgentConfig(id: "agent-5", displayName: "Agent 5", color: "#D94090", provider: "claude", videoName: "walk-clawdia-01", workingVideoName: "clawdia-working", active: true),
        AgentConfig(id: "agent-6", displayName: "Agent 6", color: "#E68C26", provider: "claude", videoName: "walk-jensen-01", workingVideoName: "jensen-working", active: true),
    ]

    var needsSetup: Bool {
        !FileManager.default.fileExists(atPath: configPath)
    }

    func load() -> [AgentConfig] {
        guard let data = FileManager.default.contents(atPath: configPath),
              let file = try? JSONDecoder().decode(AgentConfigFile.self, from: data) else {
            return Self.defaults
        }
        return file.agents
    }

    func save(_ agents: [AgentConfig]) {
        let file = AgentConfigFile(version: 1, agents: agents)
        guard let data = try? JSONEncoder().encode(file) else { return }
        if let json = try? JSONSerialization.jsonObject(with: data),
           let pretty = try? JSONSerialization.data(withJSONObject: json, options: .prettyPrinted) {
            try? FileManager.default.createDirectory(atPath: configDir, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: configPath, contents: pretty)
        }
    }
}
