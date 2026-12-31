# Phase 2 Engineering Brief: Native OpenRouter Client, Agent Harness & Editor Tool Bridge

## Context
Vibe (`0.1.0-dev`) is a Godot 4.8 C++ fork located at `/workspace/vibe`.
Phase 1 established:
- Rebranded editor & project manager ("Vibe — The AI Game engine")
- Flat 2D branding assets under `branding/`
- `modules/vibe_ai/` C++ module with `VibeAIPlugin`, an "AI" dock, and local `EditorSettings` keys:
  - `vibe/ai/openrouter_api_key`
  - `vibe/ai/openrouter_base_url`
  - `vibe/ai/default_model`
  - `vibe/ai/forgen_url`
  - `vibe/ui/mode` (`"vibe"` default | `"advanced"`) with toolbar toggle scaffold
- UI reference mockups in `docs/vibe-ui-1.png` and `docs/vibe-ui-2.png`

## Goal
Implement the core end-to-end AI game-building loop inside `modules/vibe_ai/` so a user can type a game idea in the AI Dock, attach optional reference images, and watch Vibe run **Idea -> Planner -> Designer -> Builder -> Tester/Player -> Checker** locally until the game builds and passes checks with zero manual coding.

## Deliverables

### 1. Native OpenRouter Connector (`modules/vibe_ai/openrouter_client.{h,cpp}`)
- Uses Godot's `HTTPRequest` / `HTTPClient` with TLS.
- Reads `vibe/ai/openrouter_api_key` and `vibe/ai/openrouter_base_url` from `EditorSettings` at call time (never writes keys to disk inside the project).
- Supports:
  - Chat completions with streaming SSE token callbacks.
  - Structured JSON tool/function calling.
  - Multimodal image inputs (base64 PNG/JPEG) for reference images and Checker screenshots.
  - Per-role model overrides (Planner, Designer, Builder, Checker) with fallback to `vibe/ai/default_model`.
  - Token usage + estimated USD cost accumulator and clean cancellation.

### 2. Deterministic Editor Tool Bridge (`modules/vibe_ai/editor_tool_bridge.{h,cpp}`)
Expose safe, atomic JSON-callable tools restricted strictly to `res://`:
- `list_files`, `read_file`, `write_file`, `delete_file`
- `create_scene`, `add_node`, `set_node_property`, `attach_script`, `save_scene`
- `set_project_setting`, `add_input_action`
- `validate_scripts` (parses all `.gd` scripts and returns exact file/line syntax or type errors)
- `run_playtest` (launches the project in a child process with an instrumented playtest harness, feeds scripted inputs, captures stdout/stderr, FPS metrics, and viewport PNG screenshots to `.vibe/runs/<id>/shots/`)

### 3. Agent Orchestrator State Machine (`modules/vibe_ai/agent_orchestrator.{h,cpp}`)
- Implements the 6-stage loop: `IDLE -> PLANNING -> DESIGNING -> BUILDING -> TESTING -> CHECKING -> DONE / FAILED`.
- Persists run state, plan JSON, tool call logs, screenshots, and Checker verdict to `.vibe/runs/<run_id>/`.
- Enforces configurable max repair iterations (default 5) and max USD budget cap per run.
- Checker compares captured playtest screenshots + logs against the original idea and reference images, returning either `PASS` or a prioritized list of concrete fixes for the Builder.

### 4. Dual-Mode Workspace (Vibe Mode vs Advanced Mode) & Animated AI Dock UI
- Reference `docs/vibe-ui-1.png` and `docs/vibe-ui-2.png` for visual layout, dark palette, and step-progress styling.
- **Vibe Mode (default — fully AI-driven, zero manual editing)**: No manual editing tools, no gizmos, no scene tree, no inspector. The user ONLY describes their game, approves or redirects AI checkpoints & Storyboard beats, gives feedback in chat, and plays/watches the game in the large Game Viewer/Playtest canvas. The AI performs all building and edits.
- **Advanced Mode**: All manual editing lives here — full unmodified Godot 4.8 editor UI plus the AI dock, Storyboard, and Assets tabs.
- Instant toolbar toggle + `vibe/ui/mode` editor setting; identical project files and full power in both modes.

### 4b. Polished, Animated AI Dock UI (`modules/vibe_ai/vibe_ai_plugin.{h,cpp}`)
- Clean, modern dark UI matching Vibe's obsidian (`#0E1116`) and electric mint (`#10E5A0`) identity.
- Prompt input box + drag/paste reference image strip + visual preset selector (Voxel / Stylized / Realistic).
- Live stage stepper (`Plan -> Design -> Build -> Test -> Check`), smooth `Tween` progress bar, live log stream, cost badge, and Pause / Cancel controls.
- Settings drawer for OpenRouter API key, per-role models, and budget cap.

## Constraints
- Keep all Godot 4.8 internal API names intact.
- Zero hardcoded API keys, zero network calls except to the user-configured OpenRouter endpoint.
- Must compile cleanly on both Linux (`platform=linuxbsd target=editor`) and Windows cross-compile (`platform=windows target=editor`).

## Acceptance Test
1. Compile Linux and Windows editors with zero errors.
2. Open a fresh empty project in Vibe, enter the prompt: *"Create a playable 3D coin collector arena with third-person movement, jump, rotating coins, score HUD, and a 60-second countdown timer."*
3. Verify the orchestrator completes Plan -> Design -> Build -> Test -> Check, produces 0 GDScript errors, captures playtest screenshots showing the player, coins, and HUD, and reaches `PASS`.
