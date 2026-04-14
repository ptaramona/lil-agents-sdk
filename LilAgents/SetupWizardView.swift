import SwiftUI
import AppKit

struct SetupWizardView: View {
    @State private var agents: [AgentConfig] = ConfigManager.defaults
    var onSave: ([AgentConfig]) -> Void

    private let providerOptions = ["claude", "codex", "copilot"]

    var body: some View {
        VStack(spacing: 0) {
            // Header
            VStack(spacing: 8) {
                Text("Set Up Your Agents")
                    .font(.system(size: 24, weight: .bold))
                Text("Name your agents, pick their colors, and choose a provider for each one.")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
            .padding(.top, 24)
            .padding(.bottom, 16)

            Divider()

            // Agent list
            ScrollView {
                VStack(spacing: 12) {
                    ForEach($agents) { $agent in
                        AgentSetupRow(agent: $agent, providerOptions: providerOptions)
                    }
                }
                .padding(20)
            }

            Divider()

            // Footer
            HStack {
                Button("Add Agent") {
                    let newId = "agent-\(agents.count + 1)"
                    agents.append(AgentConfig(
                        id: newId, displayName: "", color: "#808080",
                        provider: "claude", videoName: "walk-businessman-01",
                        workingVideoName: nil, active: true
                    ))
                }
                Spacer()
                Button("Save & Launch") {
                    onSave(agents)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(agents.filter(\.active).isEmpty)
            }
            .padding(16)
        }
        .frame(width: 720, height: 600)
    }
}

struct AgentSetupRow: View {
    @Binding var agent: AgentConfig
    let providerOptions: [String]

    @State private var pickerColor: Color

    init(agent: Binding<AgentConfig>, providerOptions: [String]) {
        self._agent = agent
        self.providerOptions = providerOptions
        self._pickerColor = State(initialValue: Color(nsColor: NSColor(hex: agent.wrappedValue.color) ?? .gray))
    }

    var body: some View {
        HStack(spacing: 16) {
            Toggle("", isOn: $agent.active)
                .labelsHidden()
                .toggleStyle(.switch)

            ColorPicker("", selection: $pickerColor, supportsOpacity: false)
                .labelsHidden()
                .frame(width: 30)
                .onChange(of: pickerColor) { newColor in
                    if let ns = NSColor(newColor).usingColorSpace(.sRGB) {
                        agent.color = ns.hexString
                    }
                }

            TextField("Agent Name", text: $agent.displayName)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 200)

            Picker("", selection: $agent.provider) {
                ForEach(providerOptions, id: \.self) { p in
                    Text(p.capitalized).tag(p)
                }
            }
            .labelsHidden()
            .frame(width: 100)

            Text(agent.videoName.replacingOccurrences(of: "walk-", with: "").replacingOccurrences(of: "-01", with: ""))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .frame(width: 100)

            Spacer()
        }
        .padding(12)
        .background(agent.active ? Color(.controlBackgroundColor) : Color(.controlBackgroundColor).opacity(0.5))
        .cornerRadius(10)
        .opacity(agent.active ? 1.0 : 0.6)
    }
}
