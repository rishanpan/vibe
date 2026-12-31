# Vibe 0.1.8-dev Progress Checkpoint

- **Photographic Foliage Color Grading & Linear-vs-sRGB Backlight Fix**:
  - Identified and fixed the root cause of neon/cartoon-bright green foliage across `vibe_foliage_cards.gd`, `vibe_palm.gd`, and `vibe_megascans.gd`: passing sRGB floats as raw linear `Vector3` to `: source_color` uniforms plus over-bright linear `BACKLIGHT` values caused ACES Filmic to clip foliage into glowing neon green.
  - Switched all `: source_color` shader parameters to `Color`, lowered foliage subsurface `BACKLIGHT` to photographic levels, added per-cluster canopy AO darkening (`AO`) and muted olive/autumn-ochre variation in `LEAF_SHADER` and `GRASS_SHADER`, and regenerated `leaf_cluster_alpha.png` and `palm_frond_alpha.png` with photographic desaturated European Beech/Highland Oak and coastal palm palettes.
  - Audited Batch 2 USD trees (`tree_european_beech_01_usd.zip` and `tree_baltic_pine_01_usd.zip`, including `Branches.USD`): confirmed via OpenUSD (`pxr`) that Fab's USD-only downloads contain zero texture files and only flat `diffuseColor` placeholder shaders. Combined real CC0 photoscanned Poly Haven trees (`island_tree_01`, `island_tree_02`) with the converted Megaplants USD->GLB trunks and photographic desaturated canopies.
- **Castle Landscape & Material Upgrades (`castle_01.png`, `castle_02.png`)**:
  - `kits/castle_kit.gd`: Replaced flat brown hoardings/drawbridge with a procedural weathered medieval oak plank shader (grain, plank seams, subtle moss) and replaced flat red banners with a woven weathered crimson-burgundy linen cloth shader with gold embroidered border and wind flutter.
  - Restored and extended the sweeping 520m x 520m highland landscape: layered distant alpine mountain ranges with exposed Megascans `cliff_rock_surface`, cinematic blue-grey aerial perspective haze, curving valley river and stone bridge, mossy weathered cobblestone winding hill path, Megascans `stone_ruin` arch, `boulder_mossy` outcrops, `meadow_grass_3d`, `wildflowers` poppies, and dense muted highland forest impostors.
- **Beach & City Polish**:
  - `beach.png`: Photographic desaturated tropical palms, Megascans `palm_or_tropical`, `dune_grass`, `driftwood`, warm golden-cream `sand_rippled` + `sand_wet`, and clean turquoise-to-azure ocean.
  - `city_driving_01.png`, `city_driving_02.png`: Natural silhouetted sunset palms and warmer golden beachfront sand strip.
- **Screenshots (1920x1080 Vulkan Forward+ on llvmpipe — MSI RTX 4050 offline)**:
  - `docs/0.1.8/beach.png`
  - `docs/0.1.8/castle_01.png`, `docs/0.1.8/castle_02.png`
  - `docs/0.1.8/city_driving_01.png`, `docs/0.1.8/city_driving_02.png`
- **Builds**: Compiled `Vibe 0.1.8-dev` for Linux (`Vibe-0.1.8-dev-linux.zip`) and Windows (`Vibe-0.1.8-dev-windows.zip`).
