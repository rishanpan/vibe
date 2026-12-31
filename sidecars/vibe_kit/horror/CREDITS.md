# Vibe Horror Kit — Third-Party Assets & Licenses

All assets bundled with the Vibe Horror Kit are verified **CC0 1.0 Universal (Public Domain)** or procedurally generated in-engine at runtime with zero restrictive licensing.

| Asset | Source | License | Notes |
|---|---|---|---|
| `assets/stalker_creature.glb` (deformed anatomical humanoid mesh & 20-bone rig) | Derived from MakeHuman Base Mesh (`base.obj`, https://github.com/makehumancommunity/makehuman/blob/master/makehuman/data/3dobjs/base.obj) | **CC0 1.0 Universal** (released CC0 Sept 2020; verified in MakeHuman `LICENSE.md` §C) | Parametrically sculpted into an emaciated, elongated-limb 2.42m humanoid with procedural wet-skin textures and a 20-bone glTF 2.0 skeleton by `tools/build_stalker_glb.py`. |
| Horror audio suite (`horror_audio.gd`: proximity breathing, throat clicks, wet footsteps, sub-bass drone, heartbeat, door creak, whisper, jumpscare stinger) | Procedurally synthesized in GDScript (`AudioStreamWAV` / `AudioEffectReverb`) | **MIT / Public Domain** (original Vibe engine runtime code) | Self-contained, zero external dependencies, freely redistributable in exported Vibe games. |
| Screen-space presence & jumpscare shader (`shaders/horror_presence.gdshader`) | Original Vibe Horror Kit shader | **MIT** (Vibe engine license) | Vignette, film grain, electromagnetic scan noise, chromatic aberration, radial blur, and hiding peek-slit mask. |
