# FileCaddy for AI apps and scripts

Every FileCaddy tool can be used by AI apps (over MCP) and by scripts (the `filecaddy` command),
with the same engine and guarantees as the app: files are processed on the Mac and never uploaded,
originals are never changed, compress results are never larger, and every file ends as done,
skipped or failed with a reason.

The design follows [Toolbox for Mac](https://mactoolbox.app/mcp) (MCP server inside the app,
Settings › Agents with Connect buttons and per-tool switches, a status tool, results in Downloads)
and [ToolBox](https://github.com/AlexHenin/ToolBox) (one tool registry for GUI, CLI and MCP).
One description of each tool drives all three surfaces:
the tool (`FitTools`, `ToolRegistry`) and its form fields (`ToolForms`) become the app's settings
form, `filecaddy describe --json`, and the MCP tool's input schema (`ToolSchema` in FitCore).
A new tool or option appears everywhere at once.

## Where it lives

| Piece | File |
|---|---|
| Tool → JSON Schema (from form fields + real defaults) | `Sources/FitCore/ToolSchema.swift` |
| Run with JSON arguments, result JSON, suggest, rename | `Sources/FitCore/AgentBridge.swift` |
| MCP server (stdio, JSON-RPC 2.0) | `Sources/FitCore/MCPServer.swift` |
| AI app catalog: config paths and formats, connect/disconnect | `Sources/FitCore/AIClients.swift` |
| Licence rules shared by app, CLI and MCP | `Sources/FitCore/LicenseRules.swift` |
| Every tool for AI, command path, version | `Sources/FitTools/AgentCatalog.swift` |
| The command | `Sources/filecaddy/main.swift` |
| Settings › AI apps | `Sources/FitApp/Views/AISettingsView.swift` |
| Tests (run on Linux too) | `Tests/FitCoreTests/AIAccessTests.swift`, `scripts/smoke_ai.py` (real binary) |

The app ships the command at `FileCaddy.app/Contents/Helpers/filecaddy` (signed with the app).
Settings › AI apps can add `/usr/local/bin/filecaddy` for Terminal.

## The command

Add `--json` to any command for one JSON value on stdout.

| Command | JSON |
|---|---|
| `filecaddy list` | `[{id, title, description, categories, accepts}]` |
| `filecaddy describe <tool>` | `{id, title, description, aiDescription, categories, accepts, combinesFiles, neverLarger, presets: [{name, detail}], defaults, inputSchema}` |
| `filecaddy targets` | `[{id, name, bytes, label, detail}]` |
| `filecaddy suggest <files…>` | `{files: [{path, kind, bytes}], tools: [{id, title, description}]}` |
| `filecaddy run <tool> … <files…>` | `{ok, tool, summary, items: [{inputs, status, outputs, inputBytes, outputBytes, notes, detail, text, reason, suggestion}]}` |
| `filecaddy rename … <files…>` | `{applied, renamed, wouldRename, entries: [{from, to, change, problem}]}` |
| `filecaddy connect [<app> \| --all]` | status of every AI app, or what was changed |
| `filecaddy status` | `{version, command, aiAccess, licence: {state, note}, toolsAvailable, turnedOff, resultsFolder}` |
| `filecaddy version` | `{version, command}` |
| `filecaddy help <tool>` | same as `describe` |

Errors with `--json`: `{"ok": false, "error": "…", "suggestion": "…"}` on stdout.

Exit codes: `0` done, `1` a file or the command failed, `2` usage error, `3` the tool needs
a FileCaddy licence, and this Mac isn't activated (every tool needs one).

```bash
filecaddy run compress-video --fit-under discord ~/Movies/clip.mov --json
filecaddy run convert-images --preset JPG --out ~/Desktop/jpgs ~/Pictures/iPhone --json
filecaddy run compress-pdf --set fitUnder='"5 MB"' contract.pdf --json
```

## MCP server

`filecaddy mcp` speaks MCP over stdio (newline-delimited JSON-RPC 2.0); AI apps start it as a child
process. No network port. Protocol versions 2025-11-25, 2025-06-18, 2025-03-26 and 2024-11-05.

- **One MCP tool per FileCaddy tool**, snake_case (`compress_video`, `merge_pdfs`, …), plus aliases
  such as `heic_to_jpg`, plus `filecaddy_status` and `suggest_tools` (read-only) and `rename_files`
  (previews unless `apply: true`).
- **Input:** `files` (absolute paths of files or folders, required), optional `preset` and
  `outputFolder`, and every option of the tool at the top level (`fitUnder`, `quality`, …) with
  types, enums, ranges, defaults and descriptions from the form.
- **Web addresses:** tools that take links (`download_video`, `web_to_pdf`; `acceptsLinks` on the
  tool) also take `https://…` addresses in `files`, and so does `filecaddy run download-video
  https://…`. Their results go to Downloads, and their MCP tools are marked `openWorldHint`. These
  two tools are the only ones that go online, and only to the address given (Download Video also
  fetches its downloader, yt-dlp, from GitHub the first time, and Deno for YouTube on a Mac without
  Deno or Node.js). Progress messages carry what the tool
  is doing ("Getting the downloader (one-time, about 35 MB)…"); the CLI prints them to stderr.
- **Output:** the `run --json` shape as `structuredContent` (with `outputSchema`) and as text.
  `isError` when nothing succeeded. Progress notifications when the client sends a `progressToken`;
  `notifications/cancelled` stops the run.
- **Results folder:** a dated folder in Downloads (`~/Downloads/FileCaddy/2026-12-01`) unless the
  AI app passes `outputFolder`; Settings can switch this to "next to the originals".
- **Switches** (Settings › AI apps, stored in `~/Library/Application Support/FileCaddy/agents.json`):
  "Allow AI apps to use FileCaddy" and one switch per tool. Read on every request, so changes apply
  without restarting the AI app; a switched-off tool answers with how to turn it back on.
- **Two heavy jobs at a time** (`RunGate`), so a batch from an AI app doesn't make the Mac sluggish.
- **Licence:** every tool, including `rename_files`, needs a licence on this Mac; the error says how to get one.
  The CLI and MCP server only read the licence; activation happens in the app.

Safety: tools only read the files they're given and write new files next to them (or in
`outputFolder`); they never overwrite or delete. `rename-files` renames in place, so it previews by
default and is marked destructive. Only connect AI apps you trust: they can ask FileCaddy to read any
file your account can read, and they see the results (file names, sizes, extracted text) and may
send them to their AI service.

## AI apps

Settings › AI apps (or `filecaddy connect`) adds FileCaddy to these apps. It edits only FileCaddy's
entry, keeps a copy of the original file (`<name>.filecaddy-backup`), and won't rewrite files with
comments (JSONC) or one-line YAML sections; those get copy-paste steps instead.

Checked against each vendor's documentation on 1 December 2026. **A** = read the vendor's own docs;
**B** = vendor docs seen through search, re-check when an app updates.

| App | Config | Shape | |
|---|---|---|---|
| Claude (desktop) | `~/Library/Application Support/Claude/claude_desktop_config.json` | `mcpServers` | A/B |
| Claude Code | `~/.claude.json` (user scope; same as `claude mcp add --scope user`) | `mcpServers` | A |
| ChatGPT desktop / Codex (app, CLI, IDE) | `~/.codex/config.toml` | `[mcp_servers.filecaddy]` | B |
| Cursor | `~/.cursor/mcp.json` | `mcpServers` + `type: stdio` | B |
| VS Code + GitHub Copilot, Copilot CLI | `~/.copilot/mcp-config.json` | `mcpServers` + `type`, `tools: ["*"]` | A |
| Windsurf / Devin Desktop | `~/.config/devin/mcp_config.json` (or legacy `~/.codeium/windsurf/mcp_config.json`) | `mcpServers` | B |
| Zed | `~/.config/zed/settings.json` | `context_servers` | A |
| Google Antigravity | `~/.gemini/config/mcp_config.json` | `mcpServers` | B |
| Gemini CLI | `~/.gemini/settings.json` | `mcpServers` | A |
| Qwen Code | `~/.qwen/settings.json` | `mcpServers` | A |
| Kiro (IDE and CLI, formerly Amazon Q CLI) | `~/.kiro/settings/mcp.json` | `mcpServers` | B |
| JetBrains Junie | `~/.junie/mcp/mcp.json` | `mcpServers` | B |
| Cline | `~/.cline/data/settings/cline_mcp_settings.json` (or the VS Code extension's) | `mcpServers` + `disabled`, `autoApprove` | B |
| Kilo Code | `~/.config/kilo/kilo.json` | `mcp` (command array) | A |
| opencode | `~/.config/opencode/opencode.json` | `mcp` (command array) | B |
| Amp | `~/.config/amp/settings.json` | `amp.mcpServers` | B |
| Augment | `~/.augment/settings.json` | `mcpServers` | B |
| Continue | `~/.continue/config.yaml` | `mcpServers:` YAML list | A |
| Goose | `~/.config/goose/config.yaml` | `extensions:` | A |
| LM Studio | `~/.lmstudio/mcp.json` | `mcpServers` | B |
| Warp | `~/.warp/.mcp.json` | `mcpServers` | B |
| BoltAI | `~/.boltai/mcp.json` | `mcpServers` | B |
| JetBrains AI Assistant, Raycast, Trae, Jan, Msty Studio, Cherry Studio | their own settings (steps and snippet in the app) | | B |
| Perplexity (Mac app) | can't run local MCP servers | | B |

Roo Code is left out (shut down in May 2026). Sources are listed in the PR that added this.
