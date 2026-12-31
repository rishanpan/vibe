# Vibe 0.1.7-dev Progress Checkpoint

- **Megascans Pipeline (Batch 1 + Batch 2 — 16/16 assets integrated end-to-end, all Fab Standard License, gitignored under `res://assets/megascans/`)**:
  - Upgraded `sidecars/vibe_kit/vibe_megascans.gd` to import `.zip` archives and local folders directly, detect all Fab/Quixel PBR naming conventions (`_B`, `_B-O` Albedo+Opacity, `_N`, `_ORM`, `_ORT`, `_H`), prefer `standard/*_nonUE.gltf` for Megaplants, preserve relative `.bin` and `Textures/` paths, auto-normalize UE centimeter-scale glTFs (0.01x) and Z-up foliage cards to Godot Y-up meters, and enforce the strict Fab license gate (rejects UE-Only / Reference-Only).
  - Converted Batch 2 Megaplants USD trees (`tree_broadleaf` European Beech & `tree_pine` Baltic Pine) to clean `.glb` meshes via OpenUSD (`pxr`) + `trimesh` and added `VibeFoliageCards.build_megaplant_tree()`.
  - Integrated all 16 assets across demo scenes: `sand_rippled`, `sand_wet`, `meadow_grass_surface`, `forest_dirt`, `castle_stone_wall`, `cliff_rock_surface`, `boulder_mossy`, `cliff_rock_3d`, `driftwood`, `stone_ruin`, `meadow_grass_3d`, `wildflowers`, `dune_grass`, `palm_or_tropical`, `tree_broadleaf`, `tree_pine`.
- **Visual & Kit Upgrades**:
  - `vibe_terrain.gd`: Full multi-layer 2K PBR (Albedo + Normal + ORM), true world-space triplanar projection on steep cliff rock, dedicated wet shoreline sand blending, and albedo calibration tints.
  - `vibe_render_preset.gd`: Fixed ocean horizon grazing white-out (proper dielectric water IOR/roughness + distance normal fade + calm horizon blend).
  - `vibe_foliage_cards.gd` & botanical textures: Added `scatter_megascan_multimesh()`, `scatter_distant_forest()`, `build_megaplant_tree()`, and upgraded `leaf_cluster_alpha.png` & `palm_frond_alpha.png` to finer, fuller silhouettes.
  - `kits/castle_kit.gd`: Weathered linear-calibrated dark slate shingle roof shader and darker oak timber hoardings.
  - `modules/vibe_ai/agent_orchestrator.cpp`: Updated Builder prompt so the AI loop prioritizes `VibeMegascans`, triplanar terrain, wet-sand blending, and distant hill forests automatically from plain prompts.
- **Screenshots (1920x1080 Vulkan Forward+ on llvmpipe — MSI RTX 4050 offline)**:
  - `docs/0.1.7/beach.png`
  - `docs/0.1.7/castle_01.png`, `docs/0.1.7/castle_02.png`
  - `docs/0.1.7/city_driving_01.png`, `docs/0.1.7/city_driving_02.png`
- **Builds**: Compiled `Vibe 0.1.7-dev` for Linux (`Vibe-0.1.7-dev-linux.zip`) and Windows (`Vibe-0.1.7-dev-windows.zip`).
