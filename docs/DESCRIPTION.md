### Highlights

- **25 Live Engine Tools & Agent Mode:** Inspect and edit scenes, nodes, resources, scripts, project settings, ClassDB docs, and debug logs directly inside **In-Engine AI Chat** (with inline **Allow / Allow All / Deny** confirmation cards for edits) or from external MCP agents.
- **Real-Time Streaming & Thinking Logs:** Zero-dependency `HTTPClient` SSE/NDJSON streaming across OpenAI, Anthropic, Google Gemini, DeepSeek, Ollama, and Custom endpoints with an animated wave-dots indicator, partial-reply preservation on **Stop**, and collapsible `Thinking` & `Tools` logs.
- **Native Code Cards & Turn Checkpoints:** Syntax-highlighted Godot `CodeEdit` blocks (`Copy` / `Apply` diff preview + `[Revert]` / `Save`), plus automatic multi-file script checkpoints (`Revert Turn (N)`) alongside Godot's `EditorUndoRedoManager` (`Ctrl+Z` / `Ctrl+Y`).
- **Multi-Thread Chat & `@` Context Chips:** Save up to 20 named chat threads under `user://little_helper/threads/` with a configurable `4`/`8`/`12`/`16` API context window, `Clear All Saved Chats...`, fuzzy `@` project file search, `@script` / `@node` / `@tree` / `@docs` / `@logs` chips, and `Edit` / `Retry` / `Copy` actions.
- **Zero External Dependencies:** In-engine chat and streaming use Godot's native `HTTPClient` and `HTTPRequest`. No `pip install` or `npm install` needed.
- **Secure Credentials & 1-Click Updater:** API keys are stored exclusively in `user://little_helper/settings.cfg` (never in `res://`), and updates can be installed directly from the Settings drawer.

---

### Operating Modes

Open the **Settings** drawer inside the LittleHelper dock to switch workflows:

1. **In-Engine Chat:** Chat and run agentic workflows directly inside the Godot dock with token usage stats and configurable Thinking / Reasoning levels.
2. **External Agent (MCP Bridge):** Connect external AI coding agents (Antigravity, Cursor, Claude Desktop) to your running Godot editor over local TCP + Node.js stdio MCP with 1-click config copy.

---

### Supported Providers

- **Google Gemini** (with `Thinking / Reasoning Level` support)
- **Anthropic Claude** (with extended thinking support)
- **OpenAI** (including reasoning models)
- **DeepSeek**
- **Local & Offline (Ollama)** (with local thinking support)
- **Custom Endpoints** (any OpenAI-compatible API such as LM Studio, LocalAI, vLLM, or OpenRouter)

---

### Native Engine & MCP Tools (25)

#### Scene & Node Hierarchy

- `get_selected_nodes` – Inspect currently selected nodes in the editor.
- `get_scene_tree` – Traverse and visualize the active scene hierarchy with depth filtering.
- `inspect_node` – Read properties, export variables, scripts, and configuration warnings.
- `select_node` – Programmatically focus nodes in the scene tree and Inspector.
- `add_node` – Instantiate and attach child nodes with Undo/Redo support.
- `remove_node` – Safely delete nodes with Undo/Redo history.
- `instantiate_scene` – Instance `.tscn` packed scenes into the active hierarchy.
- `reparent_node` – Move nodes between parents without breaking transforms.
- `set_node_property` – Mutate node properties (vectors, colors, types) with Undo/Redo.
- `create_resource` – Create Resources (e.g. `BoxShape3D`, `StandardMaterial3D`, `BoxMesh`) and assign or save them with Undo/Redo.
- `connect_signal` – Wire signals between nodes with Undo/Redo.
- `attach_script` – Attach GDScript files to existing nodes with Undo/Redo.

#### Scene & Project Lifecycle

- `save_scene` – Save the active scene or all modified scenes.
- `open_scene` – Open scenes into the editor tab.
- `run_project` – Launch the main scene or a specific `.tscn` in debug mode.
- `stop_project` – Stop the running debug instance.
- `get_debug_logs` – Read and tail engine debug logs (`user://logs/godot.log`).
- `project_setting` – Query, search, or update settings in `project.godot`.
- `search_project` – Search text or regex patterns across `.gd`, `.tscn`, `.tres`, and config files under `res://`.

#### Reflection & Code Execution

- `get_class_info` – Query Godot's internal `ClassDB` for methods, properties, and signals.
- `get_documentation` – Fetch Godot 4 API documentation with exact method signatures and property types.
- `read_script` – Inspect script source code with optional line slicing.
- `write_script` – Create or overwrite complete GDScript files on disk and open them in the Script Editor.
- `patch_script` – Replace targeted code blocks or functions in existing scripts.
- `execute_code` – Dynamically evaluate GDScript expressions or snippets inside the editor.

---

### In-Dock Slash Commands & Command Palette

Type `/` in the dock prompt to access autocompleting editor shortcuts:

| Command | Description |
| :--- | :--- |
| `/help` | Show all commands and dock status |
| `/selected` | Inspect currently selected node(s) |
| `/select <path>` | Focus a node in the scene tree & Inspector |
| `/tree` | View full hierarchy of the open scene |
| `/inspect <path>` | Display properties, script, and transform |
| `/tools` | List all 25 registered engine & MCP tools |
| `/doc <class>[.<sym>]` | Fetch Godot 4 class/method API docs |
| `/script` | Inspect the active GDScript in Script Editor |
| `/save [all]` | Save current scene (or all open scenes) |
| `/open <path>` | Open a `.tscn` scene file |
| `/remove <path>` | Remove a node with Undo/Redo |
| `/run [path]` | Run main scene or custom scene in debug |
| `/stop` | Stop the running debug instance |
| `/logs [n]` | Tail recent lines from `godot.log` |
| `/setting <key> [val]` | Get, set, or search `ProjectSettings` |
| `/eval <code>` | Evaluate a GDScript snippet or expression |
| `/clear` | Clear current conversation |

Also available via Godot's Command Palette (`Ctrl+Shift+P`): `LittleHelper: Focus Dock`, `LittleHelper: Open Settings`, and `LittleHelper: Check for Updates`.

---

### Getting Started

1. Extract `LittleHelper` into your project's `addons/` directory:
   ```text
   res://addons/LittleHelper/
   ```
2. In the Godot editor, open **Project → Project Settings → Plugins** and enable **LittleHelper**.
3. The LittleHelper dock will appear in your editor docks (beside the Inspector or FileSystem).
4. Click the gear icon to open **Settings**, choose your provider (or local Ollama), paste your API key, and start chatting.

---

### Requirements & Compatibility

- **Godot Version:** 4.2+ (Tested through Godot 4.8 beta).
- **In-Engine AI Chat:** **Zero external dependencies.** Uses Godot's built-in `HTTPClient` & `HTTPRequest`.
- **MCP Bridge (Optional):** Requires [Node.js](https://nodejs.org/) (v18+) installed on your system only if you want to connect external coding agents (Cursor, Claude Desktop, Antigravity) via stdio MCP.

---

### License

Released under the **MIT License**. Free for personal and commercial game development.
