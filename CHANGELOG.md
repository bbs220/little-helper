# Changelog

All notable changes to **LittleHelper** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [1.3.0] - Unreleased

### ✨ Added
- **Multi-Line Prompt Box & Request Cancel**: Upgraded the dock prompt input to an auto-expanding multi-line `TextEdit` (`Enter` to send, `Shift+Enter` for newline) and turned `Send` into a `Stop` button while requests are active.
- **Prompt History Recall**: Cycle through previously sent prompts using `Up`/`Down` on an empty prompt (or `Alt+Up`/`Alt+Down` anytime) while preserving your active draft.
- **Per-Message Actions (`Retry`, `Copy`, `Edit`)**: Added clickable message actions underneath chat turns, including a `Retry` action (with `circle_arrow.svg`) on replies, errors, and cancelled requests that regenerates without duplicating chat history, plus `Copy` and user-turn `Edit`.
- **Prompt Tooltip Toggle**: Added a `Show prompt keyboard shortcut tooltips` checkbox under In-Engine Settings so users can hide hover tooltips on the prompt box and input controls while typing.
- **Markdown-to-BBCode Renderer & Native Code Cards**: Added `markdown_renderer.gd` and native Godot Editor `CodeEdit` cards (`CodeHighlighter` + editor theme colors + header `Copy` / `Apply` / `Save` toolbar) so AI responses render clean headings, lists, inline code, links, and syntax-highlighted code blocks instead of raw Markdown or ragged `[bgcolor]` boxes.
- **Message Timestamps & Visibility Toggle**: Added inline relative timestamps (`2s ago`, `4m ago`, `5h ago`, `2d ago`) beside both User and AI action icons with desktop hover tooltips, mobile-friendly tap-to-toggle full date/time (`December 2nd at 3:30 PM`), persistent unix timestamps in chat history, and a `Show message timestamps` toggle in In-Engine Settings.
- **Empty-State Starter Prompts**: Added clickable wrapping starter chips (`Explain @script`, `Inspect @tree`, `Check @logs`, `/help`) under the greeting message that auto-hide once chatting begins.
- **Removable Context Chips Bar**: Added a wrapping `ContextChipsBar` above `PromptInput` for `+` menu context/file attachments (`@script`, `@node`, `@tree`, `@docs`, `@logs`, project files) with one-click remove buttons, automatic context injection on send, and chip restoration on `[Edit]`.
- **Token-by-Token Streaming Responses**: Added zero-dependency `HTTPClient` + `StreamParser` (`stream_parser.gd`) SSE/NDJSON streaming across OpenAI, Anthropic, Gemini (`:streamGenerateContent?alt=sse`), DeepSeek, Ollama, and Custom endpoints, updating the active `LittleHelper` bubble live and promoting completed replies into full native code cards (with partial-reply preservation on Stop and automatic fallback for non-streaming `application/json` endpoints).
- **Inline Wave-Dots Thinking Indicator & Clean AI Bubbles**: Moved active thinking out of the top `HeaderBox` into a compact inline AI bubble with 3 animated wave ellipsis dots (`• • •`) that seamlessly expands into streamed output on the first token, and replaced per-bubble `LittleHelper` headers with the `LittleHelper` mascot icon and title in the top dock header.
- **`@` Project File Search Autocomplete**: Typing `@` queries (e.g. `@player` or `@file`) now fuzzy-searches `res://` project source/scene/config files (skipping hidden dot-dirs, `.uid`, and `.import`), includes `@Browse...`, and attaches selected files straight into `ContextChipsBar`.
- **Collapsible Thinking Block**: Extracted exposed model reasoning (`reasoning_content`/`reasoning`, Anthropic `thinking_delta`, Gemini `part.thought` with `includeThoughts: true`, Ollama `message.thinking`, and split `<think>...</think>` tags) into a streaming thinking section inside `AiBubble` that auto-collapses into a toggleable `▸ Thinking` block and persists across history reloads.
- **In-Engine Agent Tool Calling**: Added `ToolAgent` (`tool_agent.gd`) and multi-turn tool calling inside `LittleHelperLLMClient` wired to all 25 `LittleHelperToolRegistry` tools across OpenAI, Anthropic, Gemini, DeepSeek, Ollama, and Custom endpoints, with automatic execution for read/inspect tools, inline `Allow` / `Allow All` / `Deny` confirmation cards for mutating/code-exec tools, collapsible `Tools` activity logs inside `AiBubble`, HTTP 400 fallback for non-tool models, and an `Enable agent tool calling` toggle in Settings.
- **Project-Wide Text Search (`search_project`)**: Added a safe read-only `ToolRegistry` tool for both In-Engine Agent and MCP Bridge to search text or regex patterns across `.gd`, `.tscn`, `.tres`, and config files under `res://` (skipping `.godot/`, `.uid`, `.import`).
- **Multi-File Script Turn Checkpoints & Revert**: Snapshots pre-edit contents whenever `write_script` or `patch_script` runs during an agent turn, adding a 1-click `Revert Turn (N)` button in chat to restore modified scripts and remove newly created scripts alongside Godot's scene `UndoRedo`.
- **Multiple Saved Chat Threads & Configurable Context Window**: Added persistent multi-thread sessions under `user://little_helper/threads/` (up to `20` auto-titled threads, `60` saved messages per thread, header switcher dropdown + `+` New Chat + rename/delete) with a configurable `LLM Context Window` (`4`/`8`/`12`/`16` messages, default `8`) and a `Clear All Saved Chats...` confirmation action in Settings; auto-migrates legacy `user://little_helper_chat_history.json` and `user://little_helper_settings.cfg` into `user://little_helper/`.

### 🔧 Changed
- **Chat Bubble Layout (Right User / Left AI)**: Replaced the flat single-stream `ChatHistory` label with a `ScrollContainer` (`ChatScroll`) and `MessageList` using subtle Godot-themed right-aligned User bubbles, left-aligned LittleHelper bubbles, compact centered notices, and ghost icon-only message actions (`Edit`, `Retry`, `Copy`), plus deepened recessed `ChatScroll` / `SettingsScroll` backgrounds contrasted against elevated composer and Settings inputs.
- **`[Apply to Script]` Diff Guard & Revert**: Clicking `[Apply to Script]` now opens a confirmation diff preview (`+added` / `-removed` lines, partial-snippet warning) before modifying the open script, syncs the Script Editor buffer, and includes a 1-click `[Revert]` link in chat.
- **Clean-Replace Auto-Updater**: `plugin_updater.gd` now validates ZIP contents before extraction and prunes obsolete/deleted files and empty directories inside `addons/LittleHelper/` (preserving active `.uid`/`.import` sidecars).
- **Version & Metadata Sync**: Bumped version to `1.3.0` and made `demo.gd` and `mcp_bridge.js` read the version dynamically from `plugin.cfg` so release metadata stays in sync automatically.

---

## [1.2.0] - 2026-12-01

### 🚀 Highlights
- **Session Token Usage Stats**: Track normalized per-turn and cumulative session token usage across OpenAI, Anthropic, Gemini, DeepSeek, Ollama, and Custom endpoints, plus active chat history token estimates directly from the dock header.
- **Thinking / Reasoning Level Dropdown**: Added a `Thinking / Reasoning Level` selector (`Default`, `Off / Minimal`, `Low`, `Medium`, `High`) in Settings mapped to Gemini (`thinkingConfig`), OpenAI reasoning models (`reasoning_effort`), Anthropic extended thinking, and Ollama (`think`).
- **Simplified 2-Mode Selector**: Removed `Dual Mode` and the redundant MCP enable checkbox, leaving a clean 2-option `Operating Mode` dropdown (`In-Engine Chat` vs `External Agent (MCP Bridge)`) that directly controls whether the TCP bridge server runs.
- **In-Engine 1-Click Updater**: Check for updates and download/extract the latest release directly inside the dock Settings drawer via Godot 4's native `ZIPReader`.
- **PascalCase Addon Restructure**: Renamed addon root directory to `addons/LittleHelper/` following Godot's standard addon naming convention.
- **Defensive Startup Diagnosis**: Automatic guard detecting legacy lowercase `addons/little_helper/` folders to alert users and prevent duplicate class conflicts.
- **Hybrid Clean Namespacing**: Internal tool modules now use preload-only architecture to prevent polluting the user's "Create New Node" dialog, while core APIs retain clean `LittleHelper*` prefixes.
- **Editor Command Palette Integration**: Registered Godot Command Palette shortcuts (<kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>P</kbd>) to quickly focus the dock, open settings, or check for updates.
- **Default Demo Scene**: Added a lightweight `addons/LittleHelper/demo/demo.tscn` so launching the project with <kbd>F5</kbd> runs cleanly without missing scene errors.

---

### ✨ Added
- **Plugin Updates Drawer**: Added a dedicated update checker in the dock Settings panel that queries GitHub Releases and performs in-engine replacement of plugin files.
- **Godot Command Palette Actions**:
  - `LittleHelper: Focus Dock`: Immediately focuses the dock prompt input.
  - `LittleHelper: Open Settings`: Opens the settings overlay panel.
  - `LittleHelper: Check for Updates`: Triggers GitHub release verification.
- **Legacy Folder Warning Guard**: Detects leftover `addons/little_helper/` directories on startup and pops up an advisory dialog.
- **Default Main Scene**: Created `addons/LittleHelper/demo/demo.tscn` and registered `run/main_scene="res://addons/LittleHelper/demo/demo.tscn"` in `project.godot`.

### 🔧 Changed
- **Modular Dock Architecture**: Split `little_helper_dock.gd` into focused, single-purpose modules (`icon_loader.gd`, `plugin_updater.gd`, `slash_commands.gd`, `dock_settings.gd`) so every script stays compact and easy to maintain.
- **Folder Casing**: Standardized root addon folder to `addons/LittleHelper/` and release archive to `LittleHelper.zip`.
- **Namespace Cleanliness**: Removed global `class_name` definitions from internal scripts (`scene_tools.gd`, `node_tools.gd`, `project_tools.gd`, `code_tools.gd`, `tool_utils.gd`) to keep the user's project namespace 100% clean.
- **Settings Typography**: Removed hardcoded small font overrides in settings drawer so custom instructions and updater elements scale naturally with Godot's editor theme and HiDPI displays.
- **Release Packaging**: Added exclusions (`-x "*.DS_Store" "*Thumbs.db"`) in `.github/workflows/release.yml`.

---

## [1.1.0] - 2026-11-16

### 🚀 Highlights
- **Modern Prompt & Context System**: Streamlined prompt bar with intelligent `@` mentions (`@script`, `@node`, `@tree`, `@docs`, `@logs`) and a `+` attach menu for files, scenes, and actions.
- **Custom Line Iconography**: Completely replaced all emojis across the dock with clean, professional white-stroke line SVGs from SVG Repo.
- **Expanded Tool Suite (24 Tools)**: Added `write_script`, `patch_script`, `get_documentation`, and `create_resource` for full script lifecycle and resource instantiation with Undo/Redo.
- **Interactive Code Actions**: Generated code blocks now feature one-click `[Copy]`, `[Apply to Script]`, and `[Save as File]` buttons directly in the chat stream.
- **Updated Model Support**: Automatic sanitization for Google Gemini models and updated defaults to modern Gemini models (`gemini-flash-lite-latest`, `gemini-3.1-flash-lite`).

---

### ✨ Added
- **`@` Context Mentions Palette**: Type `@` anywhere in the prompt to open an inline autocomplete picker:
  - `@script`: Injects the active GDScript currently open in Godot's Script Editor.
  - `@node`: Injects selected node properties, class, and hierarchy path.
  - `@tree`: Injects active scene tree structure.
  - `@docs`: References engine ClassDB documentation standards.
  - `@logs`: Injects recent Godot debug and error logs.
- **`+` Attach Button & File Browser**:
  - Popup menu with quick shortcuts to attach context or trigger actions.
  - Built-in `FileDialog` to attach any `.gd`, `.tscn`, `.tres`, or data file from `res://` directly into prompts.
- **4 New MCP & Engine Tools**:
  - `write_script`: Programmatically create or update `.gd` scripts, rescan the editor filesystem, and open in the Script Editor.
  - `patch_script`: Perform surgical targeted search-and-replace edits on GDScript files without rewriting entire scripts.
  - `get_documentation`: Inspect Godot 4 class hierarchies, methods, signatures, properties, and signals from `ClassDB`.
  - `create_resource`: Instantiate Resources (e.g., `BoxShape3D`, `StandardMaterial3D`, `BoxMesh`), configure properties, and attach them to nodes or save to `.tres` with full Undo/Redo.
- **New In-Engine Slash Commands**:
  - `/doc <class>[.<symbol>]`: Look up Godot 4 API documentation directly in the dock.
  - `/script`: Inspect the active GDScript open in the editor.
- **Interactive Code Actions**: Clickable action links (`[Copy]`, `[Apply to Script]`, `[Save as File]`) injected into AI GDScript response blocks.
- **Custom Instructions & Persona**: Custom prompt/persona setting field in settings panel, injected into system prompts.
- **Persistent Chat History**: Automatically saves and restores conversation history (`user://little_helper_chat_history.json`).
- **Vector Iconography**: Added clean white-stroke line SVGs (`plus.svg`, `script.svg`, `node.svg`, `tree.svg`, `book.svg`, `terminal.svg`, `folder.svg`, `bolt.svg`, `copy.svg`).

### 🔧 Changed
- Replaced ambiguous toggle pill buttons with a clean, modern prompt bar (`Ask anything, @ to mention, / for actions`).
- Enhanced autocomplete navigation: <kbd>↑</kbd> / <kbd>↓</kbd> to navigate, <kbd>Tab</kbd> or <kbd>Enter</kbd> to apply token.
- Sanitized Google Gemini model requests to strip accidental `models/` prefixes and updated default model to `gemini-flash-lite-latest`.
- Updated release packaging workflow to attach POSIX `.zip` archives directly via `softprops/action-gh-release@v3` (Node 24).

### 🐛 Fixed
- Fixed untyped variant warnings and syntax issues in Godot 4.8 beta.
- Fixed 404 API error on Google Gemini caused by deprecated 1.5 model IDs on `v1beta`.

---

## [1.0.0] - 2026-10-24

### Initial Release
- **In-Engine AI Chat**: Direct LLM pair-programming inside Godot dock supporting OpenAI, Anthropic Claude, Google Gemini, DeepSeek, and local Ollama.
- **External Agent MCP Bridge**: Built-in Model Context Protocol server exposing 20 core Godot tools to external IDEs (Antigravity, Cursor, Claude Desktop).
- **Scene & Node Hierarchy Tools**: `get_selected_nodes`, `get_scene_tree`, `inspect_node`, `select_node`, `add_node`, `remove_node`, `instantiate_scene`, `reparent_node`, `set_node_property`, `connect_signal`, `attach_script`.
- **Project & Lifecycle Tools**: `save_scene`, `open_scene`, `run_project`, `stop_project`, `get_debug_logs`, `project_setting`, `execute_code`.
- **Slash Commands**: Command palette with `/help`, `/tree`, `/inspect`, `/selected`, `/select`, `/run`, `/stop`, `/logs`, `/setting`, `/eval`, `/save`, `/open`, `/remove`, `/tools`, `/clear`.
