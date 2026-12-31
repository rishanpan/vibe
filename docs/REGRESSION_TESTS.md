# Vibe Regression & Acceptance Tests

Run these prompts through Vibe's AI loop at every phase milestone to verify end-to-end regressions, asset generation, lighting, gameplay AI, and playtest stability.

---

## Test 1 — 3D FPS Horror Exploration (Primary Acceptance Test)
- **Prompt:** `a 3D FPS exploration game where you're being hunted by an unknown entity, horror theme`
- **Required capabilities:**
  - First-person controller (`CharacterBody3D` + `Camera3D` + `SpotLight3D` flashlight toggle)
  - Dark foggy explorable level (`WorldEnvironment` fog + CC0 dark textures/HDRI from Asset Finder, logged in `CREDITS.md`)
  - Hunting unknown entity (Forgen-generated 3D GLB model loaded at runtime) with patrol / chase / lose-track AI states
  - Basic fail state overlay + restart when caught
- **0.1.2-dev Baseline (`deepseek/deepseek-v4.1-flash-1214`):**
  - Scripts validated: 5/5 passed (`main.gd`, `player.gd`, `entity.gd`, `level.gd`, `vibe_glb_loader.gd`), 0 errors
  - Playtest: PASS (65 frames, 23 FPS under software OpenGL)
  - Assets: Forgen GLB creature (`unknown_horror_entity_creature`, 5,604 tris) + ambientCG CC0 `Concrete 049` logged in `CREDITS.md`
  - Screenshots: `docs/horror-test/shot_01_start.png`, `shot_02_mid.png`, `shot_03_end.png`
  - Known follow-ups for 0.1.3:
    1. ambientCG currently downloads its 512px sphere preview JPG rather than unpacking the 1K PBR map ZIP (causes tiled sphere look on walls; Poly Haven Diffuse JPGs tile cleanly).
    2. Sculta procedural meshes export Z-up; add automatic Z-up -> Y-up rotation in `vibe_glb_loader.gd` / Forgen exporter.
    3. Wire Godot `NavigationRegion3D` + `NavigationAgent3D` mesh baking for obstacle-avoiding chase paths and CC0 ambient horror audio (Freesound API key / procedural audio generator).

## Test 2 — Beach Island + Forgen Palm + CC0 Sand (Phase 3 Integration Test)
- **Prompt:** Sunny 3D beach island exploration scene with Forgen-generated `tropical palm tree` GLB + Poly Haven CC0 sand texture + HUD.
- **0.1.2-dev Baseline (`deepseek/deepseek-v4.1-flash-1214`):**
  - Result: PASS (`ok=true`, 2 iterations, $0.0160 total spend)
  - Assets: Forgen `tropical_palm_tree` (8,560 tris, LOD0+LOD1) + Poly Haven CC0 `aerial_sand.jpg` logged in `CREDITS.md`
  - Screenshot: `docs/vibe-0.1.2-e2e-scene.png`


## Test 3 — Photorealistic Medieval Castle & Exploration Game (Upcoming Worldbuilding Benchmark)
- **Prompt:** `a photorealistic medieval castle on a hill with landscape, foliage and a small game where you explore it`
- **Target capabilities (Terrain3D + Master Material + Auto LOD + Modular Kitbash phases):**
  - Sculpted hill landscape with layered rock/grass/dirt landscape material and instanced foliage
  - Photorealistic modular medieval castle (keep, curtain walls, towers, gatehouse) with medium & small detail passes
  - Vibe Master Material PBR shaders + Poly Haven HDRI + ACES/GI lighting + Auto LOD visibility ranges
  - Playable exploration loop with objectives/interactables and atmospheric spatial audio
