# Horror kit progress

## Checkpoint 2026-12-31 01:30 (Suriname time)
- Branch horror-kit, last commit e17a4c3. Quality pass is uncommitted.
- Done before this checkpoint: screaming mouth cut into the face with cavity and teeth, eyelid opening, dead-skin triplanar shader with mottling, CC0 environment textures, jumpscare camera hold and re-aim so the face fills the frame, HUD hidden in playtests.
- Latest local captures: /workspace/horror-kit-src/shots_j (1920x1080, llvmpipe Vulkan Forward+).
- Honest state: jumpscare face is the strongest shot but the chin is blown out white, eyes are plain black circles, mouth is a clean oval. Distant shots (01, 02, 03, 05) show a small, thin, mannequin-like figure. Not yet creepy enough.
- Next: torn mouth edge (applied), thicker limbs and stronger ribs (applied), milky staring eyes, fix chin blowout, restage distant shots closer and partly lit, scarier scream audio, then MSI captures.

## Checkpoint 2026-12-31 ~02:10 (Suriname time)
- Eyeballs moved forward into the socket opening; new shaders/dead_eye.gdshader gives milky, bloodshot eyes with a dark pupil (UV-based, front of eye at u=0.75 after import).
- Skin detail normal/wrinkle strength increased; socket darkening reduced so the eyes read.
- Torn mouth edge restored, limbs less spindly, ribs stronger.
- Demo project set to Forward+; volumetric fog, SSAO, SDFGI and TAA enabled in the demo environment. Skin shader writes SSS_STRENGTH (no render_mode needed; 'subsurface_scattering' render mode is invalid).
- Jumpscare under-light reduced and moved to the side to stop the chin blowing out.
- Shots 1 and 3 staged closer; ceiling lurk closer; hiding shot pins the creature.
- Latest captures: /workspace/horror-kit-src/shots_k.
- Honest state: jumpscare face now has staring eyes and textured skin, darker, chin no longer blown out. Distant shots are now too dark: creature reads mostly as a silhouette, shot 3 is backlit. Not done: light the distant creature enough to read the face, sound pass, MSI capture, commit.

## Checkpoint 2026-12-31 ~02:05 (Suriname time)
- Found why distant shots were dark: the presence FX resets the flashlight to its own base energy (4.2), so per-shot flashlight levels were ignored, and shots 1 and 3 aimed the beam ~8-14 degrees off the creature. Shots now set base_flashlight_energy and aim at the head. Jumpscare keeps its own lower level.
- Shot 3 pulled back so the head is no longer cut by the ceiling beam; the face, ribs and long fingers now read.
- Ceiling lurk turned to face the player and placed beyond the near beam (z=-7.6). Note: disabling the creature's physics also stops its pose update, so wall-crawl orientation is lost; physics is re-enabled at the start of shots 1-4.
- Eyes enlarged (radius 0.0118 -> 0.0148), mouth opening widened (0.027x0.046 -> 0.034x0.060) with teeth spread to match. Small improvement, not a big one.
- Jumpscare stinger got a torn vocal scream layer (falling pitch, growl, rasp).
- MSI is not connected right now, so captures are llvmpipe Vulkan Forward+ on the box.
- Latest captures: /workspace/horror-kit-src/shots_u.
- Honest state: jumpscare is the strongest: staring milky eyes, open mouth with teeth, matte mottled skin, dark. Distant shots read as a gaunt figure but small and dim; ceiling shot is a dark clinging shape. Still not clearly "truly scary".

## Checkpoint 2026-12-31 ~02:20 (Suriname time, after two interruptions)
- Since the last note: skull sculpt added (heavy brow ridge, sunken temples, jutting cheekbones over hollow cheeks, pinched nose), eyes enlarged (0.0148 -> 0.0172) and moved further forward, eyelids opened wider, mouth opening enlarged (0.034x0.060 -> 0.040x0.072) with longer irregular teeth. Captures: /workspace/horror-kit-src/shots_w. Result: bigger screaming mouth, but the jumpscare face got darker and the eyes nearly vanished under the brow.
- Next applied, not yet captured: skin tint lifted (0.40 -> 0.56) so lit skin reads pale dead rather than charcoal, deeper wrinkle/crease detail with less grain noise, socket darkening eased (0.80 -> 0.62), eyes brighter/milkier, jumpscare face light raised 3.0 -> 5.0 and moved further to the side.
- Backup of the pre-sculpt state: /workspace/horror-kit-src/bak_pre_w.
- Megascans (/workspace/megascans) inspected: castle stone wall, mossy cliff, forest dirt, ruin arch. Local copies extracted to /workspace/horror-kit-src/ms (outside the repo). Not used yet; the demo already uses CC0 concrete/tile/rust/metal sets.
- The shared engine binary /workspace/vibe/bin is being rebuilt by other work, so captures use a private copy at /workspace/horror-kit-src/bin/godot.

## Checkpoint 2026-12-31 ~02:27 (Suriname time)
- shots_x reviewed: jumpscare face has staring milky eyes, screaming mouth with teeth, stringy hair; still smooth-ish grey skin. Distant shots dim; shot 3 backlit-looking.
- Flicker floor raised 0.05 -> 0.42 so the beam never drops to black.
- Added side hair strands falling past the jaw. Jumpscare arms raised beside the head (still read as spread wide).
- shots_y: shot 3 creature's head sits in shadow under the ceiling with only eye glints; ceiling shot moved too close and got cut off; hiding shot darker. Reverted ceiling and hiding staging; shot 3 now aims the beam at the head with energy 9.
- Megascans castle stone wall copied locally to assets/megascans_local (gitignored) and used for the bunker walls when present, falling back to CC0 concrete.
- MSI still not connected; captures are llvmpipe Vulkan Forward+ on the box.

## Checkpoint 2026-12-31 ~02:32 (Suriname time)
- shots_a1 reviewed: Megascans castle stone walls read well (real block texture). Hiding shot shows a readable hunched silhouette in the doorway. Jumpscare: staring milky eyes, screaming mouth with teeth, cracked skin, stringy hair; arms still spread wide rather than reaching at the lens. Shot 3: face lit but smooth, eyes small glints, mouth a dark hole.
- Limited idle head jitter so the face stays toward camera; moved shot 3 closer (shots_a2). Result: shot 3 face fell into shadow, beam lit the wall beside it. Reverted shot 3 staging to a1; kept the jitter limit.
- shots_a3: tried turning the jumpscare arms inward to reach at the lens; one arm bent up awkwardly, so reverted to the spread pose. Shot 3 back to the a1 staging with the jitter limit, face lit again.
- 02:35: final captures keep getting killed by the box OOM killer while other work on the shared box spikes memory. Retrying.

## Checkpoint 2026-12-31 ~02:40 (Suriname time) - final
- Final captures: /workspace/horror-kit-src/shots_final (5 shots, 1920x1080, Vulkan Forward+, llvmpipe on the box; MSI still not connected). Several earlier attempts were killed by the box OOM killer while other work spiked memory.
- Copied to docs/horror-kit/. Tests: TEST SUMMARY: failures=0.
- Honest state: jumpscare is the strongest shot (staring milky eyes, screaming mouth with teeth, cracked mottled skin, stringy hair), but the arms spread sideways instead of reaching for the lens and the skin is still a bit smooth. Shot 3 shows the gaunt body, ribs and open mouth, but the face is smooth and the eyes are small glints. Shot 1 peek is a creepy contorted pose with the face small. Ceiling lurk is a dark clinging shape, hard to read. Hiding shot is a readable hunched silhouette. Megascans stone walls give the bunker real surface detail. Overall clearly better and creepier than before, but not yet "truly scary" in every shot.

## Pass: reaching claws, face detail, ceiling rim, audio clip (~03:15 Paramaribo)

- Jumpscare arms use two-bone IK toward the camera. Both clawed hands enter the frame. The screen-left hand was in shadow and read as a fist, so a left fill light was added and that hand is rolled so the claws face the lens. The right claw reaches toward the camera cleanly; the left claw is visible but still reads a bit stringy and points more downward.
- Face: deeper cheek hollows and stronger cheekbones, darker sockets, cracked-lip vertex colour, stronger wrinkle/vein normals, and shader drag lines on the face. Milky eyes are brighter and glossier so they catch the flashlight. Shot 3 is framed tighter (fov 46) so the face is larger. Detail reads best in the jumpscare close-up; shot 3 is still softer.
- Ceiling lurk: cold rim spot from behind the creature so the hanging body and limbs separate from the ceiling.
- Audio: stinger node is created by trigger_jumpscare. Clip has a continuous drone, whisper and creak during the stalk, and a spike at the jumpscare. 10s MP4 with audio: docs/horror-kit/jumpscare_clip.mp4. Rendered on llvmpipe Vulkan Forward+, 1152x648, 24 fps.
- Tests: failures=0.
- Captures are llvmpipe Vulkan Forward+ on the box; the MSI was not used.

## Pass: animated jumpscare clip, cleaner claws, level eyes (~04:10 Paramaribo)

- The clip was a slideshow because clip mode turned off the creature's physics process, and the pose is only updated there. Clip mode now leaves the creature updating, and a scripted timeline drives the shot:
  - 0-2.6 s the stalker leans out around the doorway jamb, holds, then pulls back behind it by about 6 s.
  - The camera creeps slowly toward the doorway with a walking bob and handheld sway, and the flashlight dips now and then, more often after the creak.
  - At 6.6 s the stalker lunges out of the dark toward the lens over about 0.55 s, the claws sweep in from a half-reached pose, and the camera shakes and settles.
- Recorded with Movie Maker at fixed 24 fps, 1152x648 (the window stayed at the project size). The original audio track (drone, whisper, creak, stinger at 6.6 s) is copied over unchanged.
- Frame-to-frame difference stays above zero for the whole clip (lowest 1.8), so there are no frozen stretches.
- Screen-left hand: the extra -1.7 rad roll on that hand twisted the wrist. With the roll removed both hands use the same aim, and the replacement claws (4 long separated fingers per hand, built onto the Hand bones) read as clawed hands on both sides.
- Eyes: the jumpscare head roll went from 14 degrees to 3, so the eyes sit level and the pupils line up. The eye shader was left as it was; moving the iris centre to u=0.25 put the pupils on the back of the eyeballs.
- Re-captured 04_jumpscare_lunge.png. Tests: failures=0.

## Pass: Mist/Fog Horror Rework (~19:50 Paramaribo)
- Reworked Vibe Horror Kit for Silent Hill-style mist/fog horror where the monster remains ominous, shadowed, and hidden at the edge of visibility (~8–15 m).
- Added `fog_atmosphere.gd` (`VibeFogAtmosphere`) + `shaders/rolling_mist.gdshader`: Forward+ volumetric fog with forward-scattering anisotropy, exponential depth + height fog, layered animated 3D-noise `FogVolume`s, and dim cold moonlight.
- Extended `horror_creature.gd` + `shaders/dead_eye.gdshader`: added `presence_mode = "hidden_in_fog"`, darkened matte silhouette shading, dynamic tapetum-lucidum eye glint catching the flashlight beam through fog, `footstep_landed` signal, and 5 new mist-stalking poses (`FOG_LURK`, `FOG_PEEK_TREE`, `FOG_CROSSING`, `FOG_RETREAT`, `FOG_SPLIT_REVEAL`).
- Extended `scare_director.gd`: added mist-stalking state machine (`CIRCLE_OUTSIDE`, `APPROACH_UNSEEN`, `FREEZE_OBSERVED`, `RETREAT_LIT`, `PRE_MOVE_SILENCE`, `RARE_LUNGE`) with pre-move dead-silence audio ducking and tension pacing.
- Extended `horror_audio.gd`: added heavy irregular 3D leaf/gravel footsteps (`play_forest_footstep_3d`), 3D twig snaps behind player (`play_twig_snap_3d`), nocturnal forest wind (`create_forest_wind_player`), and split-second reveal stinger (`play_fog_reveal_stinger`).
- Exposed `add_fog_atmosphere` and `add_horror_entity` (`presence: "hidden_in_fog"` + visibility/eye glint params) in `horror_kit.gd`, `horror_kit_tools.json`, and `horror_kit_bridge.h`.
- Added `demo/mist_forest.tscn` & `demo/mist_forest_demo.gd` built with Poly Haven CC0 forest assets.
- Captured 5x 1920x1080 Vulkan Forward+ stills in `docs/horror-kit/mist/` (`01_eyes_in_the_fog.png`, `02_silhouette_between_trees.png`, `03_footsteps_empty_fog.png`, `04_flashlight_retreat.png`, `05_split_second_reveal.png`).
- Tests: 23/23 passing (`TEST SUMMARY: failures=0`). Next: render 24s first-person clip with 3D-spatialized audio mix and run video frame review.

## Checkpoint 20:20 (Paramaribo) — review fixes in progress
- Review notes: shot 02 silhouette too dark/invisible, eyes orange, faint scanline/grid.
- Done: presence shader scanlines removed, grain now fine per-pixel and weaker; eye glint colour changed to pale cold blue-white.
- v4 stills (/workspace/horror-kit-src/mist_shots_v4): backlight too strong (volumetric 3.2) washed out shots 02/04. Backlight reduced to volumetric 2.1 at z=-18.4; shot 02 creature moved closer (z=-9.6), shot 04 moved closer. Next: recapture v5.
- Old clip render (pre-fix look) was stopped; clip will be re-rendered after stills are approved.
- Note: origin/horror-kit is still at 6ba80c2; e0bcd46 is local only, will push.
- 20:35 v5 stills captured and copied to docs/horror-kit/mist: shot 02 now shows a tall dark silhouette against backlit blue fog; eyes measure cold blue (was green/yellow). Scanline row-difference energy roughly halved vs v3. Shot 04 shows the retreating shape on the right, still dim.

## Checkpoint 21:40 (Paramaribo) — clip creature missing in middle beats
- Backlit-fog silhouette, pale eyes and reduced grain fixes are committed and pushed as 1124b6e (origin/horror-kit = 1124b6e).
- Debug run: during 8-16 s the creature was visible in the tree and on screen, but the clip had walked the player ~4 m forward, dragging the creature (placed relative to the player) deep toward the gate where it faded into the fog. Fix: slower creep, and the eyes/crossing/retreat beats use the still staging positions (creature around z = -9.2..-9.6).
- Added --mist-seg START END DIR: pre-rolls the timeline without drawing, then saves PNG frames, so the clip renders in segments that survive interruptions.
- Segment spot checks: eyes + pale eyes at frame 210, crossing silhouette at 300, retreat at 356, retreat gone by 378, empty trail at 62, reveal at 456. First captured frame of each segment was black; fixed by skipping the first drawn callback.
- 21:40 Paramaribo: clip segment frames 0-59 rendered; 60/480 frames on disk in /workspace/horror-kit-src/mist_segments.
- 21:45 Paramaribo: clip segment frames 60-119 rendered; 120/480 frames on disk in /workspace/horror-kit-src/mist_segments.
- 21:49 Paramaribo: clip segment frames 120-179 rendered; 180/480 frames on disk in /workspace/horror-kit-src/mist_segments.
- 21:54 Paramaribo: clip segment frames 180-239 rendered; 240/480 frames on disk in /workspace/horror-kit-src/mist_segments.
- 21:59 Paramaribo: clip segment frames 240-299 rendered; 300/480 frames on disk in /workspace/horror-kit-src/mist_segments.
- 22:04 Paramaribo: clip segment frames 300-359 rendered; 360/480 frames on disk in /workspace/horror-kit-src/mist_segments.
- 22:09 Paramaribo: clip segment frames 360-419 rendered; 420/480 frames on disk in /workspace/horror-kit-src/mist_segments.
- 22:14 Paramaribo: clip segment frames 420-479 rendered; 480/480 frames on disk in /workspace/horror-kit-src/mist_segments.

## Checkpoint 22:18 (Paramaribo) — mist clip finished
- Rendered all 480 frames as eight 60-frame segments (--mist-seg), encoding each segment and concatenating them.
- Clip: docs/horror-kit/mist/mist_clip.mp4, 24 s, 1152x648, 20 fps, H.264 + AAC stereo mix.
- The first one or two frames of each segment were captured before the volumetric fog settled. In this encode those frames were replaced with blends of their neighbours; frame 0 repeats frame 1. Future segment runs now render six frames before the requested start without saving them.
- Frame review: opening empty trail, pale eyes in fog, dark silhouette crossing between trees, retreat into fog, silent empty pause, and a brief dark reveal. The creature's facial detail is hidden throughout. Tests: failures=0.

## Checkpoint 23:15 (Paramaribo) — mist clip v2 in progress
- Goal: varied mist clip (docs/horror-kit/mist/mist_clip_v2.mp4) answering the review of mist_clip.mp4.
- Done so far (uncommitted): new 26 s timeline in demo/mist_forest_demo.gd (walk with glances and near trunks, hand curling round a trunk, synced footsteps, low eyes, fast crossing, look back with a still shape behind that is gone on the second look, dark walk, silence, hunched reveal, hard cut to black). New creature poses FOG_LOW_CRAWL and FOG_HUNCH_LUNGE. Segment mode now holds the first frame for 18 drawn frames before saving. Volumetric fog filter on, froxel volume 192x128, to reduce vertical fog streaks. Clip-only near trunks added.
- Probe frames in /workspace/horror-kit-src/v2work/probe1 and probe2. Low eyes read well. Hand was hidden behind the trunk (reach target was on the far side); moved the target to the camera side. Look-back figure was fully lit and too clear, and that view is blown out bright; moved it further back and dimmed the beam.
- Backups of the pre-v2 scripts: /workspace/horror-kit-src/v2work/backup.

## Checkpoint 00:40 (Paramaribo) — mist v2 visibility pass and audio rebuild
- Owner feedback on v1: audio sucks, creature a bit too visible. v2 now keeps the creature to glimpses.
- Look-back: a new trunk hides the body; only an arm/hand edge shows beside it.
- Reveal: split-second from 23.75 to the cut at 24.75, farther away, dimmer, partly behind a new trunk on the right. Probes show pale eyes and a dark partial shape, not the full body or face.
- The reveal trunk hid the low-eyes beat, and moving the crawler left of it showed the whole crouched body. The crawler now stands deeper in the fog (8.4 m ahead) with a dimmer beam, so only the two eyes read.
- Hand on the trunk and the crossing shape still read as partial glimpses.
- Old partial v2 frames moved to /workspace/horror-kit-src/mist_v2_segments_old. Full 520-frame render restarted with render_segments_v2.sh.
- Audio rebuild started in /workspace/horror-kit-src/mix_mist_audio_v3.py (all synthesized).
- 00:35 Paramaribo: mist v2 segment frames 0-59 rendered; 60/520 frames on disk in /workspace/horror-kit-src/mist_v2_segments.
- 00:37 Paramaribo: resumed after interruption. HEAD 6288cbd committed, not pushed (remote horror-kit is at 4df89f4). Render still running, segment 60-120 started 00:35.
- Soundtrack mastered: /workspace/horror-kit-src/mist_clip_v2_audio.wav, 26.0 s, 48 kHz stereo. ebur128 integrated -16.1 LUFS, LRA 6.4 LU, true peak -1.3 dBTP. astats sample peak -1.51 dBFS, no samples at full scale. All layers synthesized by tools/mix_mist_clip_v2_audio.py, credited in CREDITS.md.
- Opening frames 0-59: dark trail, flashlight cone, near trunks passing. Fog settled from frame 0 (mean brightness ~28.4).
- 00:40 Paramaribo: mist v2 segment frames 60-119 rendered; 120/520 frames on disk in /workspace/horror-kit-src/mist_v2_segments.
- 00:46 Paramaribo: mist v2 segment frames 120-179 rendered; 180/520 frames on disk in /workspace/horror-kit-src/mist_v2_segments.
- 00:53 Paramaribo: mist v2 segment frames 180-239 rendered; 240/520 frames on disk in /workspace/horror-kit-src/mist_v2_segments.
- 00:56 Paramaribo: 240/520 frames rendered. Hand glimpse reads around frames 90-110. Low eyes are a small pale pair with the body lost in fog (frames 196, 210).
- 00:58 Paramaribo: mist v2 segment frames 240-299 rendered; 300/520 frames on disk in /workspace/horror-kit-src/mist_v2_segments.
- 01:01 Paramaribo: mist v2 segment frames 300-359 rendered; 360/520 frames on disk in /workspace/horror-kit-src/mist_v2_segments.
- 01:08 Paramaribo: mist v2 segment frames 360-419 rendered; 420/520 frames on disk in /workspace/horror-kit-src/mist_v2_segments.
- 01:14 Paramaribo: mist v2 segment frames 420-479 rendered; 480/520 frames on disk in /workspace/horror-kit-src/mist_v2_segments.
- 01:18 Paramaribo: mist v2 segment frames 480-519 rendered; 495/520 frames on disk in /workspace/horror-kit-src/mist_v2_segments.
- 01:20 Paramaribo: resumed after interruption. HEAD 7247ddc committed, not pushed. All 520 frames accounted for: frames 0-494 rendered, and frames 495-519 were the intended black after the cut at 24.75 s; the segment script deleted them because a black PNG is under 10 KB. They will be recreated as black frames for the encode.

## Checkpoint 01:22 (Paramaribo) — mist clip v2 encoded
- Frames 495-519 recreated as black (hard cut at 24.75 s). Encoded 520 frames at 20 fps with the mastered soundtrack.
- Clip: docs/horror-kit/mist/mist_clip_v2.mp4, 26.0 s, 1152x648, 20 fps, H.264 + AAC stereo.
- Contact sheet: docs/horror-kit/mist/mist_clip_v2_contact_1fps.png (one frame per second).
- Encoded audio: ebur128 integrated -16.1 LUFS, LRA 6.4 LU, true peak -1.0 dBTP. astats sample peak -1.02 dBFS, RMS about -14.6 dB, no clipping. Envelope autocorrelation at 1-8 s lags stays near zero.
- Segment boundaries show no fog-settle jump. Tests: failures=0.
- Review notes: creature stays to glimpses (hand on the trunk, small low eyes, a thin arm edge on the look back, eyes at the reveal). Long stretches from about 6-13 s and 18-23 s still share the same dark centred flashlight glow. The crossing is faint, and the reveal reads mostly as two eyes rather than a hunched lurch.

## Checkpoint 03:58 (Paramaribo) — mist clip v3 in progress
- Resumed after interruption. HEAD bc9278a (mist v2). Scene changes for v3 are in sidecars/vibe_kit/horror/demo/mist_forest_demo.gd, not committed yet.
- Varied beats added for 6-13 s and 18-23 s: walking sweep across trunks, crouch behind a fallen log, low eyes, side glance crossing, look up into branches, footprints, flashlight flicker.
- Low eyes were missing because the crawl pose drops the head bone under the ground after about 10 s. The glints are now anchored to the crawler body, larger (radius 0.115) and brighter, and the log is hidden early in that beat. Probes at 9.5 s and 10.2 s show two pale eyes low in the fog.
- Crossing at 12.0 s shows a dark shape with long limbs moving through the beam.
- Look-up branches and the crouch log read. Footprints at 19.8 s read as one giant paw with a branch across them, so the print meshes were rebuilt as a trail of smaller long narrow prints. Probe pending.
- Reveal at 24.2-24.5 s shows pale eyes and a faint thin vertical shape under them, still mostly fog.
- Opening fog: streak_soften_px is 3.2 (v2 was 1.6). Brightened opening still shows distant trunks and faint vertical fog texture.
- 04:05 Paramaribo: mist v3 segment frames 0-59 rendered; 60/520 frames on disk in /workspace/horror-kit-src/mist_v3_segments.

- 04:05 (Paramaribo) — mist clip v3: scene committed and pushed as 1c384f1. Full render running via /workspace/horror-kit-src/render_segments_v3.sh into /workspace/horror-kit-src/mist_v3_segments. Segment 0-60 complete (60 frames).
- 04:10 Paramaribo: mist v3 segment frames 60-119 rendered; 120/520 frames on disk in /workspace/horror-kit-src/mist_v3_segments.
- 04:15 Paramaribo: mist v3 segment frames 120-179 rendered; 180/520 frames on disk in /workspace/horror-kit-src/mist_v3_segments.
- 04:15 (Paramaribo) — mist clip v3: segments through 120-180 complete (180 frames).
- 04:22 Paramaribo: mist v3 segment frames 180-239 rendered; 240/520 frames on disk in /workspace/horror-kit-src/mist_v3_segments.
- 04:26 Paramaribo: mist v3 segment frames 240-299 rendered; 300/520 frames on disk in /workspace/horror-kit-src/mist_v3_segments.
- 04:26 (Paramaribo) — mist clip v3: segments through 240-300 complete (300 frames).
- 04:28 Paramaribo: mist v3 segment frames 300-359 rendered; 360/520 frames on disk in /workspace/horror-kit-src/mist_v3_segments.
- 04:32 Paramaribo: mist v3 segment frames 360-419 rendered; 420/520 frames on disk in /workspace/horror-kit-src/mist_v3_segments.
- 04:37 Paramaribo: mist v3 segment frames 420-479 rendered; 480/520 frames on disk in /workspace/horror-kit-src/mist_v3_segments.
- 04:41 Paramaribo: mist v3 segment frames 480-519 rendered; 495/520 frames on disk in /workspace/horror-kit-src/mist_v3_segments.

- 04:52 Paramaribo: mist v3 first encode reviewed. 21-23 s still shared one side-beam view. Held a flashlight dropout around 22 s and looked up into the branches from 22.4 s until just before the reveal. Probe6/probe7 checked. Re-rendering frames 420-519.
- 04:56 Paramaribo: mist v3 segment frames 420-479 rendered; 480/520 frames on disk in /workspace/horror-kit-src/mist_v3_segments.
- 05:00 Paramaribo: mist v3 segment frames 480-519 rendered; 495/520 frames on disk in /workspace/horror-kit-src/mist_v3_segments.

## Checkpoint 05:01 (Paramaribo) — mist clip v3 encoded
- Frames 420-519 re-rendered after the late-beat change. Frames 437-445 (about 21.85-22.25 s) darkened in post to a dropout, because lowering the flashlight energy alone barely changed the frame.
- Frames 495-519 recreated as black after the cut at 24.75 s.
- Clip: docs/horror-kit/mist/mist_clip_v3.mp4, 26.0 s, 1152x648, 20 fps, H.264 + AAC stereo, rebuilt v2 soundtrack.
- Contact sheet: docs/horror-kit/mist/mist_clip_v3_contact_1fps.png.
- Loudness: ebur128 integrated -16.1 LUFS, LRA 6.4 LU, true peak -1.0 dBFS. astats sample peak -1.02 dBFS, RMS about -14.6 dB.
- Tests: TEST SUMMARY: failures=0.
- Review: crouch log, low eyes, crossing around 12.0 s, look-up branches, footprint trail, 22 s dropout, 23 s look up the trunk, and a foggy reveal with eyes and a thin hunched shape. Opening fog streaks are softer than v2 but not gone. The crossing is brief and easy to miss on a 1 fps sheet.
