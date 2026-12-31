# Vibe — The AI Game engine: Architecture & Implementation Plan

Version: `0.1.0-dev`
Engine Core: Godot 4.8 (MIT) — internal Godot APIs, class names, and GDExtension ABI preserved for 100% plugin and ecosystem compatibility.

---

## 1. Product Vision & Principles

Vibe is a desktop game engine built on top of Godot 4.8 where users create complete, playable 3D and 2D games from natural-language ideas and visual references without writing code.

Core principles:
1. **Local-first execution**: The engine, agent loop, scene/script generation, audio synthesis, playtesting, and asset processing run locally on the user's machine (Windows 10/11 and Linux). Only user authentication/account security (Clerk) and model inference (user's own OpenRouter key) touch the network.
2. **Zero API breakage**: Internal Godot class names (`Node3D`, `CharacterBody3D`, `RenderingServer`, GDExtension headers, `project.godot` schema) remain unchanged so standard Godot plugins, shaders, and documentation work seamlessly.
3. **Closed-loop quality**: Every generated game goes through an automated build -> playtest -> visual/functional check loop until acceptance criteria are met, rather than stopping at a one-shot code dump.
4. **Honest visuals**: High-end realism relies on Godot's proven Forward+ renderer (SDFGI, VoxelGI, SSR, SSIL, volumetric fog, soft PCF shadows, ACES Filmic tonemapping, clearcoat PBR materials) rather than custom ray-tracing pipelines.

---

## 2. High-Level System Architecture

```
+-----------------------------------------------------------------------------+
|                        Vibe Desktop Editor (Godot 4.8 C++)                  |
|  +-----------------------+  +--------------------+  +--------------------+  |
|  | Vibe AI Dock          |  | Storyboard Editor  |  | Visual Preset &    |  |
|  | (modules/vibe_ai)     |  | (Acts/Scenes/Beats)|  | Asset Inspector    |  |
|  +-----------+-----------+  +---------+----------+  +---------+----------+  |
|              |                        |                       |             |
|              v                        v                       v             |
|  +-----------------------------------------------------------------------+  |
|  | Vibe Agent Orchestrator (C++ / GDScript harness + JSON Tool Bridge)   |  |
|  |  Idea -> Planner -> Designer -> Builder -> Tester/Player -> Checker   |  |
|  +----+----------------------+----------------------+---------------+----+  |
|       |                      |                      |               |       |
+-------|----------------------|----------------------|---------------|-------+
        | HTTPS (BYOK)         | Local HTTP / IPC     | Local CLI     | HTTPS
        v                      v                      v               v
+---------------+   +----------------------+   +------------+   +-----------+
| OpenRouter    |   | Forgen Local Sidecar |   | Piper TTS  |   | Free CC0/ |
| API (any LLM  |   | (Bundled Node.js)    |   | & Audio    |   | CC Asset  |
| / VLM model)  |   | Procedural 3D -> GLB |   | Synth      |   | Providers |
+---------------+   | + LODs + .tscn       |   +------------+   +-----------+
                    +----------------------+
                                                                +-----------+
                                                                | Clerk Auth|
                                                                | (Google   |
                                                                |  Sign-In) |
                                                                +-----------+
```

---

## 3. Subsystem Design


### 3.0 Dual Editor Modes: Vibe Mode & Advanced Mode
Vibe provides two workspace modes with **identical underlying power** operating on the exact same Godot project files (`project.godot`, `.tscn`, `.gd`, `.tres`):

1. **Vibe Mode (Default — Fully AI-Driven, Zero Manual Editing)**:
   - Designed for users who do not want to touch any manual game-engine controls.
   - Hides all manual editing tools: standard Godot docks (Scene tree, FileSystem, Inspector, Node, History, Output), gizmos, and standard main-screen tabs (`2D`, `3D`, `Script`, `AssetLib`).
   - The user only describes their idea, reviews and approves or redirects Storyboard beats and AI checkpoints, gives feedback in chat, and plays/watches the game; the AI performs all building and edits.
   - Presents four focused surfaces:
     - **AI Chat & Checkpoints**: Natural-language prompt & feedback chat, reference image attachments, Approve / Redirect checkpoint controls, and live `Planner -> Designer -> Builder -> Tester -> Checker` progress.
     - **Game Viewer / Playtest View**: Large interactive viewport for watching and playtesting the generated game.
     - **Storyboard (Review & Approve)**: Visual overview of Acts, Scenes, Beats, sketch frames, and dialogue where users approve or redirect story beats in plain language (see `docs/vibe-ui-2.png`).
     - **Assets (Review & Request)**: Read-only gallery of AI-generated (Forgen) and free CC0/CC library assets with license badges and one-click "Ask AI to regenerate / swap" feedback.
2. **Advanced Mode (Manual Editing + AI)**:
   - All manual editing lives exclusively here. Restores the full, unmodified Godot 4.8 editor UI — every Godot dock, inspector, shader editor, animation editor, and main-screen tab (`2D`, `3D`, `Script`, `Game`, `AssetLib`) — **plus** Vibe's AI dock, Storyboard tab, and Assets tab (see `docs/vibe-ui-1.png` and `docs/vibe-ui-2.png`).
3. **Instant Switching**:
   - Controlled by Editor Setting `vibe/ui/mode` (`"vibe"` | `"advanced"`, default `"vibe"`) and a prominent top-toolbar toggle button (`Vibe Mode` / `Advanced Mode`).
   - Switching modes never restarts the editor, never alters project files, and preserves the active AI run and scene state.

Visual reference mockups are stored at `docs/vibe-ui-1.png` (3D viewport + AI dock + step progress) and `docs/vibe-ui-2.png` (Storyboard node graph + AI dock + Inspector).

### 3.1 Closed-Loop AI Game Creation Pipeline (`modules/vibe_ai`)
The agent harness runs an explicit, inspectable state machine persisted per project under `.vibe/runs/<run_id>/`:

1. **Idea Intake**: Captures the user's prompt, target visual preset (Stylized/Voxel -> Mid-poly -> Realistic), genre, controls, and optional reference images.
2. **Planner**: Produces a structured `plan.json` covering game loop, mechanics, scenes, asset manifest (which assets to generate via Forgen vs fetch from free libraries), audio list, entity AI behaviors, and testable acceptance checks.
3. **Designer**: Expands `plan.json` into concrete scene graphs, level layouts, lighting/environment presets, material palettes, UI wireframes, and (for singleplayer games) Storyboard beats.
4. **Builder**: Uses deterministic editor tools exposed by `modules/vibe_ai` to:
   - Generate or fetch and import 3D/2D assets and audio.
   - Author `.tscn` scenes, `.tres` materials/environments, and `.gd` scripts.
   - Wire input maps, physics layers, collisions, navigation meshes, and entity AI trees.
   - Run static script validation (`--check-only` / GDScript parser) and fix any compile errors immediately before moving on.
5. **Tester / Player (AI Playtester)**:
   - Launches the generated game in an instrumented test runner with scripted + LLM-guided inputs (movement, steering, jumping, camera sweeps, triggers).
   - Captures runtime logs, FPS/frame-time telemetry, physics/collision errors, and multi-angle viewport screenshots at key gameplay moments.
6. **Checker**:
   - Feeds captured screenshots, telemetry, and error logs into a vision-capable model via OpenRouter alongside the original idea and reference images.
   - Scores visual fidelity, lighting, asset scale/placement, gameplay responsiveness, and error count.
   - Either marks the milestone **PASS** or emits targeted, minimal repair tickets back to **Builder** (with a configurable max-iteration budget and cost cap).

### 3.2 Native Storyboarding (Singleplayer)
- Stored as clean version-controlled JSON/Resource files under `res://storyboards/`.
- Hierarchy: **Campaign / Game -> Acts -> Scenes -> Beats -> Missions / Objectives**.
- Each beat holds: location/level ref, camera framing notes, optional sketch frame image (generated or user-drawn), character dialogue lines (with speaker + voice profile for Piper TTS), branching flags, and trigger conditions.
- Fully editable in a dedicated **Storyboard** editor tab with drag-and-drop beat ordering and clean UI transitions.
- **Storyboard -> Engine Compiler**: The Planner and Builder translate beats directly into level triggers, cutscene `AnimationPlayer` / `Camera3D` tracks, dialogue resource tables, and quest state machines.

### 3.3 Forgen Integration — Recommendation: **Bundled Local Node.js Sidecar**

We evaluated two integration options for embedding Forgen natively inside Vibe:

| Criterion | Option A: Bundled Local Node.js Sidecar (Recommended) | Option B: Port Forgen to C++ / GDScript |
|---|---|---|
| Parallel development with Forgen | **100% shared codebase** — every Forgen realism/template/terrain improvement lands in Vibe immediately via version bump | Permanent double-maintenance; every Forgen update must be manually ported |
| Time to ship | Fast (1 phase to integrate process manager + HTTP/IPC client + auto-import) | Months of reimplementation (Three.js/CSG/parametric geometry/terrain/GLB exporter) |
| Stability & memory isolation | Crashes or heavy mesh jobs stay isolated in the child process; cancellable cleanly | Mesh generation spikes can freeze or crash the main Godot editor |
| Godot compatibility | Forgen already exports GLB with LODs and Godot-ready packs | Must rebuild GLB/LOD pipeline from scratch |
| Offline / local-first | Runs on `127.0.0.1:<ephemeral_port>` with bundled Node runtime; zero cloud GPU needed | Runs in-process |

**Decision**: **Option A — Bundled Local Node.js Sidecar**.
- Vibe's installer bundles a slim Node.js runtime + the Forgen engine package (`forgen-sidecar/`).
- `VibeForgenBridge` in `modules/vibe_ai` launches Forgen on `127.0.0.1` (ephemeral port + per-session bearer token), monitors health, streams live generation progress (percentage, stage, ETA, cancel) directly into the Vibe AI dock, and imports resulting `.glb` + LOD meshes into `res://assets/generated/<asset_id>/` with automatic Godot `ResourceImporterScene` reimport and collision/material setup.
- Users can also point `vibe/ai/forgen_url` to a remote Forgen server if desired.

### 3.4 Free Online Asset Finder & License Tracker
- Unified `AssetFinder` service querying free, redistributable sources:
  - **3D & Textures**: Poly Haven (CC0), ambientCG (CC0), Kenney (CC0), Sketchfab (filtered strictly to downloadable Creative Commons licenses), OpenGameArt (CC0 / CC-BY).
  - **Audio**: Freesound (filtered strictly to CC0 / CC-BY), OpenGameArt audio.
- Every downloaded asset is automatically recorded in `res://CREDITS.json` and `res://CREDITS.md` with source URL, author, license SPDX ID, and modification notes.
- **Modify-after-fetch**: Downloaded models and textures can be automatically scaled to metric units, re-centered, re-textured, or kitbashed by the Builder (e.g., applying clearcoat car paint shaders or wet-road roughness maps) so mixed assets match the scene's art direction.

### 3.5 Sound & Music Pipeline
- **3D Spatial Audio**: Uses Godot's `AudioStreamPlayer3D`, audio buses (Master, SFX, Voice, Music, Ambience), reverb zones, and Doppler for vehicles/helicopters.
- **CC0 Libraries**: Indexed search via AssetFinder for footsteps, engine loops, sirens, crashes, ocean waves, and ambient beds.
- **Procedural SFX**: Lightweight built-in synthesizer for UI clicks, impacts, engine pitch modulation, skid/tire screech, and whooshes when no sample fits.
- **Voice (Piper TTS)**: Bundled local Piper ONNX TTS binary for offline character dialogue generated directly from Storyboard beats into `.wav` / `.ogg`.
- **Adaptive Music**: Layered stem player (`VibeMusicDirector`) that crossfades intensity layers (exploration -> chase -> slow-motion jump) driven by gameplay state.

### 3.6 Custom Entity AI
- Built-in reusable Godot nodes/resources under `addons/vibe_runtime/` (auto-installed into Vibe projects):
  - **Behavior Trees**: Composable Selector, Sequence, Decorator, and Action nodes edited visually or authored by the Builder.
  - **Utility AI**: Score-based decision curves for pedestrians, traffic, police pursuit, and wildlife.
  - **Navigation**: Automatic `NavigationRegion3D` baking, road-lane spline graphs for traffic vehicles, and crowd avoidance (`NavigationAgent3D`).

### 3.7 Visual Presets (Minecraft-style to Convincingly Realistic)
One-click and AI-selectable `WorldEnvironment` + post-processing + material presets:
1. **Voxel / Stylized**: Crisp pixel/flat shading, directional sun shadows, subtle atmospheric haze, high FPS.
2. **Clean Stylized / Indie**: Soft directional lighting, bloom, stylized color grading, clean outlines or matte PBR.
3. **Realistic Daylight / Golden Hour**: Forward+ renderer, ACES Filmic tonemapping, physical sun/sky (`PhysicalSkyMaterial`), SDFGI/VoxelGI, volumetric fog, SSAO/SSIL, soft PCF shadows, auto-exposure.
4. **Realistic Wet / Night Urban**: Screen-space reflections (SSR), wet-asphalt roughness/normal maps, emissive neon/headlights, volumetric searchlights, clearcoat automotive shaders, rain/splash GPU particles.

### 3.8 Native OpenRouter Connector
- Stored strictly in local `EditorSettings` (`vibe/ai/openrouter_api_key`, never inside project files or git repos).
- Supports any OpenRouter model slug, per-role model routing (e.g., fast model for Builder tool calls, vision model for Checker), streaming responses, structured JSON tool calling, retry/backoff, and a live token/USD spend meter per run.

### 3.9 Authentication (Google Login via Clerk)
- Desktop OAuth PKCE flow: Vibe opens the system browser to the Clerk-hosted Google sign-in page, receives the callback on a temporary `http://127.0.0.1:<port>/callback` listener, exchanges for a session token, and stores the refresh token in the OS credential vault (Windows Credential Manager / Linux Secret Service).
- The thin auth backend stores only account identity and security state; all game projects, assets, and AI runs remain 100% local.

### 3.10 UI Polish & Animations
- Clean, restrained motion in the editor UI: smooth dock transitions, progress bars with stage/ETA/cancel, subtle hover/focus feedback, and clear status badges — built using Godot `Tween` helpers with cubic ease-out curves and a "Reduce Motion" preference.

### 3.11 Windows 10/11 Desktop Installer
- Cross-compiled Windows x86_64 editor (`vibe.windows.editor.x86_64.exe`) packaged with the bundled Forgen sidecar, Piper TTS binary, and default runtime templates into an Inno Setup / NSIS Windows 10/11 installer (`VibeSetup-<version>-x64.exe`) with Start Menu shortcuts, `.vibe` / `project.godot` file associations, and clean uninstaller.

---

## 4. Phased Roadmap & Acceptance Tests

| Phase | Scope | Acceptance Tests |
|---|---|---|
| **Phase 1 (Complete)** | Fork Godot 4.8-stable, MIT NOTICE, flat 2D logo/icons/splash, editor & PM rebrand (`0.1.0-dev`), `modules/vibe_ai` dock + OpenRouter settings scaffold, Linux smoke build, Windows x86_64 cross-compile, Architecture & Phase 2-3 briefs. | `--version` outputs `Vibe 0.1.0-dev`; rebranded Project Manager launches & screenshots cleanly; Windows `.exe` compiles with Vibe metadata & icon. |
| **Phase 2** | Native OpenRouter HTTP/streaming client, Agent Orchestrator state machine (Idea -> Planner -> Designer -> Builder -> Tester -> Checker), Godot Editor Tool Bridge (scene/script/resource manipulation + validation), clean animated AI Dock UI. | From a single text prompt ("Build a playable 3D coin collector with jump, timer, and score UI"), Vibe plans, builds, playtests, screenshots, checks, and passes with 0 script errors. |
| **Phase 3** | Native Forgen local Node sidecar integration (live progress, cancel, GLB+LOD auto-import) + Free Online Asset Finder (Poly Haven, ambientCG, Kenney, Sketchfab CC, Freesound, OpenGameArt) with automatic `CREDITS.md` license tracking and post-fetch material/scale modification. | Generate a custom 3D car & palm tree via built-in Forgen, fetch a CC0 wet-asphalt PBR texture from ambientCG, verify auto-import into `res://assets/` and license entry in `CREDITS.md`. |
| **Phase 4** | Storyboard Editor (Acts/Scenes/Beats/Missions, sketch frames, dialogue, Storyboard -> Level/Cutscene/Quest compiler) + Audio Pipeline (Piper TTS, procedural SFX, CC0 audio, adaptive music) + Custom Entity AI (Behavior Trees, Utility AI, Navigation/Traffic/Crowds). | Author a 3-beat singleplayer mission in Storyboard; compile into playable level with voiced NPC dialogue (Piper TTS), patrolling AI entities, and adaptive music transitions. |
| **Phase 5** | Visual Presets (Voxel -> Realistic Golden Hour / Wet Night), vehicle physics/suspension/particles/slow-mo kit, Clerk Google Sign-In desktop PKCE flow, Windows 10/11 installer packaging. | **Acceptance Suite**: (1) Playable Minecraft-style voxel world; (2) Realistic city block with drivable cars & traffic; (3) Playable beach-city drive featuring kitbashed buildings/palms/cars, clearcoat paint, crowds, traffic, golden hour -> wet reflective roads with police heli searchlight, suspension lean, crashes, particles, and slow-mo ramp jumps. |


---

## Upcoming Phase Additions — Photoreal Worldbuilding & External AI Control (UE 5.8 Parity)

Inspired by modern Unreal Engine 5.8 workflows (Lumen GI, Master Materials, Landscape Sculpt + Foliage, Nanite LODs, MCP Editor Control, and Modular Castle Kitbashing), the following systems are scheduled for upcoming phases:

1. **MIT Terrain3D Plugin Integration (AI-Drivable Landscape & Foliage):**
   - Bundle the MIT-licensed `Terrain3D` GDExtension for heightmap sculpting, layered slope/height landscape materials, and GPU-instanced foliage painting.
   - Expose AI tools (`sculpt_terrain`, `paint_landscape_layer`, `scatter_foliage`) so the Builder can craft hills, valleys, cliffs, and dense foliage automatically.
2. **Vibe Master Material (`vibe_master_material.gdshader`):**
   - Unified PBR master shader with clean parameter sliders: Albedo Tint, UV Scale / World Triplanar toggle, Roughness Min/Max, Normal Intensity, AO Strength, Wetness/Moss/Dust height blend, and Emissive Boost.
3. **Auto LOD & Visibility Ranges (Nanite Substitute):**
   - Automatic multi-LOD mesh decimation (`LOD0`/`LOD1`/`LOD2`) via Forgen/meshoptimizer + Godot `visibility_range_begin` / `visibility_range_end` / `visibility_range_fade_mode` + HLOD clustering for high-poly scenes.
4. **Vibe MCP Server (`vibe-mcp`):**
   - Local Model Context Protocol server bridging external AI clients (ChatGPT, Claude, Cursor) directly to `VibeEditorToolBridge` so external agents can inspect, build, and playtest Vibe projects live.
5. **Modular Kitbash Castle Environment Builder:**
   - Multi-pass procedural environment pipeline: (Pass 1) Macro blockout & hill terrain, (Pass 2) Modular architectural kitbashing (walls, towers, battlements, arches, gates), (Pass 3) Medium props (torches, banners, carts, barrels), (Pass 4) Small detail dressing (debris, foliage, moss, decals).
