# LilAgents SDK

Animated AI agent characters that live on your macOS dock. Each agent runs a CLI-based
AI provider (Claude Code, OpenAI Codex, or GitHub Copilot) in a popover terminal.

## Quick Start

1. Open `lil-agents.xcodeproj` in Xcode
2. Build and run (Cmd+R)
3. First launch opens the setup wizard — name your agents, pick colors, choose providers
4. Save & Launch — characters appear on your dock

## Requirements

- macOS Sonoma 14.0+
- Xcode 15+
- At least one AI CLI installed:
  - [Claude Code](https://docs.anthropic.com/en/docs/claude-code) (`claude`)
  - [OpenAI Codex](https://github.com/openai/codex) (`codex`)
  - [GitHub Copilot CLI](https://github.com/github/gh-copilot) (`gh copilot`)

## Configuration

Agent config lives at `~/.lilagents/agents.json`. The setup wizard creates this on first run.
You can also edit it manually — see `agents.example.json` for the format.

### Config Fields

| Field | Description |
|-------|-------------|
| `id` | Unique agent identifier |
| `displayName` | Name shown in UI |
| `color` | Hex color for agent chrome (e.g., `#FF6B35`) |
| `provider` | `claude`, `codex`, or `copilot` |
| `videoName` | Bundled walking video asset name |
| `workingVideoName` | Optional working animation asset name |
| `active` | Whether this agent spawns on launch |

### Adding Custom Characters

1. Drop your walking animation video (.mp4 or .mov) into `LilAgents/` and add to the Xcode target
2. Add an entry to your `~/.lilagents/agents.json` with the video filename (without extension)
3. Relaunch the app

## Architecture

- `LilAgentsApp.swift` — Entry point, menu bar setup, wizard routing
- `LilAgentsController.swift` — Spawns and manages characters from config
- `AgentConfig.swift` — Config model + ConfigManager (reads/writes ~/.lilagents/agents.json)
- `SetupWizardView.swift` — First-run setup wizard (SwiftUI)
- `WalkerCharacter.swift` — Character window, animation, popover management
- `ClaudeSession.swift` / `CodexSession.swift` / `CopilotSession.swift` — AI CLI communication
- `TerminalView.swift` — Terminal UI in the character popover

## Re-configuring

Menu bar icon → Agent Settings (or Cmd+,) reopens the setup wizard.
