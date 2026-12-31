# Vibe 0.1.9-dev Progress Checkpoint

## Continued from the interrupted 0.1.9 work
- Uncommitted work found: terrain-following cobble ribbon in `kits/castle_kit.gd`, ridged mountain ranges + alpine rock/snow blending in `vibe_terrain.gd`, new `vibe_trees.gd`, impostor renders in `assets/trees/`, and a first `castle_01.png`.
- The prepared Poly Haven CC0 trees (opacity baked into leaf alpha, MASK) were in `/tmp/vibe-019-castle/assets/trees` and `/workspace/vibe019-assets/baked`: island_tree_01/02/03, jacaranda_tree, fir_sapling_medium. The castle scene script is `/tmp/vibe-019-castle/main.gd`.
- A leftover castle_02 capture from that work finished at 03:45 and showed two problems: distant impostor trees rendered as thin pale vertical streaks, and the far mountains read as white icy shards.

## Fixes
- Impostor billboard shader normalized the camera-right axis and lost the instance scale, so every impostor was 1 m wide. It now multiplies by the instance's horizontal scale.
- `vibe_trees.gd` loads models from `res://vibe_kit/assets/trees` (falls back to `res://assets/trees`). Geometry buffers are committed as `.bin.gz` (largest 86 MB, under GitHub's 100 MB limit) and unpacked once into `user://vibe_trees/`.
- Mountains: fewer ridged octaves and rounded ridge tops, rock starts at 30 m, snow line raised to 104 m and limited to flatter faces, fog pushed back (150-900 m).
- castle_01 camera moved back down the path so the cobble path is in frame.

## Tree, river and grass pass (continued)
- Reviewed castle_01/castle_02 again. The pale yellow-green crowns in castle_02 are mostly the distant impostors: their source renders are themselves pale (mean ~122,125,70) while the scanned leaf textures are ~91,99,33. The earlier unshaded * 0.82 change did not correct the hue.
- Impostor shader: grades the render in linear space toward a deeper olive green with mild contrast.
- Scanned leaf materials: backlight lowered (0.10,0.13,0.05 -> 0.035,0.06,0.018), slight albedo tint, specular off.
- River: the plane used the ocean shader (turquoise shallows + caustics), hence flat cyan. New `VibeRenderPreset.make_river_material()` follows the carved centre line for a depth tint, adds flow ripples, sky reflection at grazing angles and broken bank foam. Demo scene switched to it.
- castle_01 foreground: extra dense grass carpet + meadow_grass_3d clumps on the near hillside, grass_tint set as a Color (sRGB-correct) and shifted greener.
- First re-capture of castle_02 overshot: crowns went saturated lime and the river too dark/blue. Softened the grade and lifted the river depth colour.
- Note: sidecars/forgen/engine/* is imported by the tracked sidecars/forgen/server.mjs and was shipped inside the 0.1.8 release zips, so it belongs in the repo.

## Screenshots and builds
- Screenshots (1920x1080 Vulkan Forward+ on llvmpipe):
  - `docs/0.1.9/beach.png`
  - `docs/0.1.9/castle_01.png`, `docs/0.1.9/castle_02.png`
  - `docs/0.1.9/city_driving_01.png`, `docs/0.1.9/city_driving_02.png`
- Builds: Compiled `Vibe 0.1.9-dev` for Linux (`Vibe-0.1.9-dev-linux.zip`) and Windows (`Vibe-0.1.9-dev-windows.zip`). Both include the new tree assets and their Poly Haven credit in `THIRD_PARTY_ASSETS/NOTICE`.
