# Working on FileCaddy (for coding agents)

- **When unsure, follow [mactoolbox.app](https://mactoolbox.app)** (Toolbox for Mac by Nikhil Barik): the same model (pay-once Mac tool pack, $19/1 Mac, Dodo Payments as merchant of record, MCP for AI apps). Check how it handles a page, policy, price, wording or feature before deciding something new.

- **Add a tool:** one file in `Sources/FitTools/<Category>/` implementing `FileTool` (with `Options`
  and presets), one line in `ToolRegistry.all`, and its form in `ToolForms.fields(for:)`. That's all:
  the app, `filecaddy` and the MCP server pick it up from those three places.
- **Option keys** must match the tool's `Options` exactly (`ToolFormsTests` checks), and may not be
  `files`, `preset` or `outputFolder` (reserved for CLI/MCP arguments).
- **Never print to stdout** from FitCore or FitTools: `filecaddy mcp` uses stdout for the protocol.
- **Tests:** `swift test` (FitCore runs on Linux too; FitTools and the app need macOS).
  `python3 scripts/smoke_ai.py "$(swift build --show-bin-path)/filecaddy"` drives the real binary:
  CLI `--json`, a full MCP session and `connect`.
- **AI app paths and formats** live in `Sources/FitCore/AIClients.swift`; keep `docs/AI.md` in step.
- Docs: `docs/AI.md` (CLI, MCP, AI apps), `docs/ARCHITECTURE.md`, `docs/TOOLS.md`, `docs/RELEASING.md`.
