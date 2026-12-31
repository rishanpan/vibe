# Phase 3 Engineering Brief: Native Forgen Local Sidecar & Free Online Asset Finder

## Context
Vibe (`0.1.0-dev`) is a Godot 4.8 C++ fork at `/workspace/vibe`.
Phase 2 delivered the OpenRouter client, Agent Orchestrator, and Editor Tool Bridge.
Forgen is a companion TypeScript/Node.js procedural 3D model & terrain generator that exports GLB files with LODs and Godot-ready packs.

## Goal
Integrate Forgen natively as a bundled local Node.js sidecar so Vibe's Builder (and the user) can generate custom 3D models and terrains on demand, AND add a Free Online Asset Finder with automatic license tracking and post-fetch asset modification.

## Deliverables

### 1. Forgen Local Sidecar Manager (`modules/vibe_ai/forgen_bridge.{h,cpp}`)
- Manages a local Node.js child process running the bundled Forgen engine on `127.0.0.1:<ephemeral_port>` with a per-session random auth token (or connects to a user-configured `vibe/ai/forgen_url`).
- Health checks, graceful shutdown on editor exit, crash auto-restart with backoff.
- Exposes async C++ & Agent Tool Bridge methods:
  - `forgen_generate(prompt, category, detail_level, reference_images)` -> returns job ID.
  - Streams live progress events (percentage, stage label, ETA) into the AI Dock progress bar with working Cancel support.
  - On completion, downloads the generated `.glb` + LODs into `res://assets/generated/<slug>/`, triggers `EditorFileSystem::get_singleton()->scan()`, and generates a ready-to-instance `.tscn` wrapper with collision shapes and LOD visibility ranges configured.

### 2. Free Online Asset Finder (`modules/vibe_ai/asset_finder.{h,cpp}`)
- Unified search & download client supporting:
  - **Poly Haven** API (HDRIs, PBR textures, 3D models — CC0)
  - **ambientCG** API (PBR materials — CC0)
  - **Kenney** asset packs index (CC0)
  - **OpenGameArt** (filtered to CC0 / CC-BY)
  - **Sketchfab** (filtered strictly to downloadable Creative Commons licenses)
  - **Freesound** (filtered strictly to CC0 / CC-BY audio)
- Strict license gate: never downloads non-redistributable or unknown-license assets.
- Automatic attribution tracker: appends every downloaded asset to `res://CREDITS.json` and regenerates `res://CREDITS.md` with asset path, title, author, source URL, license SPDX ID, and modification log.

### 3. Post-Fetch Asset Modifier Tool (`modules/vibe_ai/asset_modifier.{h,cpp}`)
- Allows the Builder agent to adapt any fetched or generated asset to fit the scene:
  - Metric rescaling (normalize bounding box height/length in meters) and pivot grounding (`y = 0`).
  - Material overrides (e.g., applying clearcoat automotive paint, wet asphalt roughness, emissive headlights/windows, or stylized flat shading).
  - Automatic collision shape generation (convex hull / trimesh / box).

### 4. Assets Workspace Tab (Shared Across Vibe Mode & Advanced Mode)
- In **Vibe Mode**: read-only visual gallery of Forgen-generated and free CC0/CC assets with license badges and feedback actions ("Ask AI to regenerate / swap") — zero manual editing controls.
- In **Advanced Mode**: full manual import/material/inspector controls alongside the AI drawer (matching `docs/vibe-ui-1.png` / `docs/vibe-ui-2.png`).
- Tabbed browser inside the AI Dock: **Generate (Forgen)** | **Free Libraries** | **Project Credits**.
- Shows live thumbnails, license badges (`CC0`, `CC-BY`), one-click "Import to Scene", and Forgen live progress bar.

## Constraints
- Everything runs locally (no cloud GPU dependencies).
- Keep all Godot 4.8 internal APIs intact.
- Must compile cleanly for Linux and Windows x86_64.

## Acceptance Test
1. Start Vibe; verify Forgen sidecar starts automatically on localhost and reports healthy.
2. Generate a 3D sports car and a palm tree via Forgen from the AI Dock, observe live progress updates, and verify `.glb` + `.tscn` auto-import cleanly into `res://assets/generated/`.
3. Search and download a CC0 wet-asphalt PBR texture from ambientCG and a CC0 ocean ambience loop from Freesound; verify both appear in `res://assets/library/` and are accurately logged in `res://CREDITS.md`.
4. Run `asset_modifier` to rescale the car to 4.5m length and apply a clearcoat red material; verify it renders cleanly in a Godot 3D scene.
