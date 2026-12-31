# Vibe Horror Kit

A modular, reusable horror runtime & AI-director kit for **Vibe** (Godot 4.8). Designed so any horror game built in Vibe gets an organic rigged stalker creature, covert stalking & scare pacing, proximity dread FX, procedural horror audio, and hiding mechanics out of the box.

---

## Screenshots (Headless/Xvfb Playtest — Dark Facility Demo)

| Shot | Scenario | Preview |
|---|---|---|
| **Doorway Stalk** | Creature lurks half-concealed behind a dark recessed doorframe, clawed hand gripping the jamb — never idling in the open flashlight. | ![Doorway Peek](horror-kit/01_stalk_doorway_peek.png) |
| **Ceiling Lurk + Fake-out** | After a flashlight flicker & footsteps-behind fake-out, glancing up reveals the stalker clinging upside-down beside the ceiling vent. | ![Ceiling Lurk](horror-kit/02_ceiling_lurk_fakeout.png) |
| **Flashlight Detail** | 2.42 m gaunt, hunched humanoid sculpted from the CC0 MakeHuman base mesh (26,756 tris, 20-bone `Skeleton3D`, mottled wet skin, recessed light-reactive eye glints). | ![Flashlight Detail](horror-kit/03_creature_flashlight_closeup.png) |
| **Jumpscare Lunge** | Cooldown-gated full reveal: jaw unhinged wide, sunken eyes glinting, claws reaching toward the lens, stinger audio, FOV punch, chromatic aberration & radial blur. | ![Jumpscare Lunge](horror-kit/04_jumpscare_lunge.png) |
| **Closet Hiding** | Player concealed inside a closet (`VibeHidingSpot`) with slat vignette and heartbeat while the creature stalks past outside. | ![Closet Hiding](horror-kit/05_hiding_closet_peek.png) |

---

## Architecture & File Layout

```text
sidecars/vibe_kit/horror/
  assets/stalker_creature.glb      # 20-bone rigged gaunt humanoid (CC0 derived)
  tools/build_stalker_glb.py       # Reproducible Python mesh & rig builder
  shaders/horror_presence.gdshader # Vignette, film grain, scan noise, chromatic aberration, radial blur, hiding slit
  horror_creature.gd               # VibeHorrorCreature: 8 procedural skeleton states, LOS + hearing, light-reactive eye glints
  scare_director.gd                # VibeScareDirector: tension meter, CALM/BUILD_UP/PEAK/RELIEF pacing, covert cover points, fake-outs, jumpscares
  horror_presence_fx.gd            # VibeHorrorPresenceFX: post-FX shader, camera sway/shake/FOV punch, flashlight interference
  horror_audio.gd                  # VibeHorrorAudio: procedural 3D breathing, throat clicks, wet footsteps, sub-bass drone, heartbeat, fake-outs, stinger
  horror_hiding_spot.gd            # VibeHidingSpot: closet/locker/under-bed concealment
  horror_kit.gd                    # VibeHorrorKit: one-line plug-in facade
  CREDITS.md                       # CC0 / MIT license ledger
  demo/                            # Dark facility demo level + scripted --playtest capture harness
  tests/test_horror_kit.gd         # 16-assertion headless unit & integration test suite

modules/vibe_ai/kits/horror/
  horror_kit_tools.json            # Planner/Builder tool schemas (add_horror_entity, configure_scare_director)
  horror_kit_bridge.h              # Header-only C++ plug-in hook for VibeEditorToolBridge
```

---

## Quick Usage (GDScript)

```gdscript
var creature := VibeHorrorKit.add_horror_entity(self, {
    "name": "HollowStalker",
    "position": Vector3(-3.2, 0.0, -7.1),
    "stutter_movement": true,
    "freeze_when_watched": false,
})

var director := VibeHorrorKit.configure_scare_director(
    self, player, camera, flashlight, creature, {
        "aggression": 0.75,
        "jumpscare_cooldown": 22.0,
        "retreat_on_flashlight": true,
        "cover_points": [
            {"pos": Vector3(-2.35, 0.0, -6.45), "kind": "doorway", "peek_side": 1.0},
            {"pos": Vector3(-0.25, 3.15, -7.8), "kind": "ceiling", "normal": Vector3(0, -1, 0)},
            {"pos": Vector3(-2.6, 0.0, -17.5), "kind": "corner", "peek_side": 1.0},
        ],
    }
)

var closet := VibeHorrorKit.add_hiding_spot(
    self, Transform3D(Basis.IDENTITY, Vector3(1.85, 0.0, -3.4)), "closet"
)
```

### Creature Procedural Animation States (`VibeHorrorCreature.AnimState`)
- `IDLE_TWITCH` — hunched breathing, spasmodic head-tilt snaps (±52°), twitching elongated arms
- `STALK_PEEK` — leans torso, head, and clawed hand around a doorframe or corner while lower body stays in cover
- `WALK_STUTTER` — stop-motion stuttered lurching gait with wet 3D footsteps
- `SPRINT_ALL_FOURS` — quadrupedal spider-like gallop for high-speed pursuits
- `WALL_CRAWL` — aligns to wall or ceiling normals to cling upside-down beside rafters/vents
- `FROZEN_WATCHED` — optional freeze-when-watched mode with micro-twitches
- `JUMPSCARE_LUNGE` — eye-level crouch, jaw unhinged wide, claws thrust toward camera
- `RECOIL_RETREAT` — darts back behind cover if caught in the player's flashlight during `CALM` or `BUILD_UP`

---

## Plugging into `main` (`VibeEditorToolBridge`)

`modules/vibe_ai/kits/horror/horror_kit_bridge.h` is header-only and requires zero edits to existing files on this branch. To wire it into `main`:

1. In `modules/vibe_ai/editor_tool_bridge.cpp`, add:
   ```cpp
   #include "kits/horror/horror_kit_bridge.h"
   ```
2. Inside `VibeEditorToolBridge::set_project_root()`, after copying `sidecars/vibe_kit`:
   ```cpp
   VibeHorrorKitBridge::install_kit_files(project_root, src_kit);
   ```
3. Inside `VibeEditorToolBridge::get_tool_schemas()`:
   ```cpp
   Array horror_tools = VibeHorrorKitBridge::get_tool_schemas();
   for (int i = 0; i < horror_tools.size(); i++) {
       tools.push_back(horror_tools[i]);
   }
   ```
4. Inside `VibeEditorToolBridge::execute_tool()`:
   ```cpp
   if (VibeHorrorKitBridge::handles_tool(p_tool_name)) {
       return VibeHorrorKitBridge::execute_tool(p_tool_name, p_args, project_root);
   }
   ```
5. Optionally append `VibeHorrorKitBridge::get_planner_prompt_guidance()` to the Planner/Builder system prompt in `agent_orchestrator.cpp`.

---

## Running Tests & Playtest Capture

```bash
# 16-assertion headless unit & integration test suite
/workspace/vibe/bin/godot.linuxbsd.editor.x86_64 --headless \
  --path sidecars/vibe_kit/horror -s res://tests/test_horror_kit.gd

# Scripted visual playtest (captures all 5 screenshots via Xvfb)
xvfb-run -a -s "-screen 0 1280x720x24" /workspace/vibe/bin/godot.linuxbsd.editor.x86_64 \
  --path sidecars/vibe_kit/horror --rendering-driver opengl3 \
  --windowed --resolution 1280x720 -- --playtest --shot-dir=docs/horror-kit
```
