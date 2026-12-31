class_name VibeHorrorAudio
extends Node

## Procedural & CC0-compatible horror audio suite for Vibe Horror Kit.
## Synthesizes spatial proximity breathing, organic throat clicks, wet footsteps,
## rising sub-bass drone, heartbeat, fake-outs (footsteps behind, door creak,
## whisper), and multi-layered jumpscare stingers.

const BUS_HORROR := "VibeHorrorReverb"

static func ensure_horror_bus() -> void:
	if AudioServer.get_bus_index(BUS_HORROR) != -1:
		return
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, BUS_HORROR)
	var rev := AudioEffectReverb.new()
	rev.room_size = 0.88
	rev.damping = 0.48
	rev.spread = 0.85
	rev.wet = 0.42
	rev.dry = 0.78
	AudioServer.add_bus_effect(idx, rev)
	var comp := AudioEffectCompressor.new()
	comp.threshold = -8.0
	comp.ratio = 4.0
	AudioServer.add_bus_effect(idx, comp)


static func _make_wav(samples: PackedFloat32Array, sr: int = 22050, loop: bool = false) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD if loop else AudioStreamWAV.LOOP_DISABLED
	wav.loop_end = samples.size()
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in range(samples.size()):
		var v := int(clampf(samples[i], -1.0, 1.0) * 32767.0)
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	wav.data = bytes
	return wav


static func create_sub_drone_player(parent: Node) -> AudioStreamPlayer:
	ensure_horror_bus()
	var sr := 22050
	var dur := 6.0
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1301
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		var env := 0.78 + 0.22 * sin(TAU * 0.1667 * t)
		# Beating sub-bass (36 Hz + 38.2 Hz) + eerie dark fifth (54 Hz) + filtered air rumble
		var sub := 0.42 * sin(TAU * 36.0 * t) + 0.30 * sin(TAU * 38.2 * t) + 0.14 * sin(TAU * 54.0 * t)
		var noise := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.965 + noise * 0.035
		buf[i] = clampf((sub * 0.65 + lp * 0.85) * env * 0.6, -1.0, 1.0)
	var p := AudioStreamPlayer.new()
	p.name = "HorrorSubDrone"
	p.stream = _make_wav(buf, sr, true)
	p.bus = BUS_HORROR
	p.volume_db = -24.0
	parent.add_child(p)
	p.play()
	return p


static func attach_creature_breathing(entity: Node3D) -> AudioStreamPlayer3D:
	ensure_horror_bus()
	var sr := 22050
	var dur := 3.6
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6661
	var bp1 := 0.0
	var bp2 := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		var phase := fmod(t, 3.6) / 3.6
		# Raspy inhale (0.0..0.42), tense pause, wet rattled exhale (0.50..0.95)
		var breath_env := 0.0
		if phase < 0.42:
			breath_env = sin(PI * phase / 0.42) * 0.72
		elif phase > 0.50 and phase < 0.95:
			breath_env = sin(PI * (phase - 0.50) / 0.45) * 0.95
		var raw := rng.randf_range(-1.0, 1.0)
		# Formant-like band-pass
		bp1 = bp1 * 0.82 + raw * 0.18
		bp2 = bp2 * 0.94 + bp1 * 0.06
		var rasp := bp1 - bp2
		# Wet throat rattle modulation
		var rattle := 0.65 + 0.35 * sin(TAU * 27.0 * t + 1.5 * sin(TAU * 4.5 * t))
		var vocal := 0.18 * sin(TAU * 78.0 * t + 2.2 * sin(TAU * 19.0 * t))
		buf[i] = clampf((rasp * 2.2 * rattle + vocal) * breath_env * 0.85, -1.0, 1.0)
	var p := AudioStreamPlayer3D.new()
	p.name = "CreatureBreathing3D"
	p.stream = _make_wav(buf, sr, true)
	p.bus = BUS_HORROR
	p.max_distance = 22.0
	p.unit_size = 3.2
	p.volume_db = -3.0
	entity.add_child(p)
	p.play()
	return p


static func attach_creature_clicking(entity: Node3D) -> AudioStreamPlayer3D:
	ensure_horror_bus()
	var sr := 22050
	var dur := 2.8
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9091
	# Irregular dry throat/bone clicks
	var click_times := [0.18, 0.29, 0.36, 1.05, 1.13, 1.82, 1.90, 1.97, 2.05]
	for ct in click_times:
		var start_i := int(ct * sr)
		var clen := int(0.028 * sr)
		var freq := rng.randf_range(950.0, 1650.0)
		for k in range(clen):
			var idx := start_i + k
			if idx >= n:
				break
			var kt := float(k) / float(sr)
			var env := exp(-kt * 165.0)
			var click := sin(TAU * freq * kt) * 0.55 + rng.randf_range(-0.45, 0.45)
			buf[idx] = clampf(buf[idx] + click * env * 0.72, -1.0, 1.0)
	var p := AudioStreamPlayer3D.new()
	p.name = "CreatureClicking3D"
	p.stream = _make_wav(buf, sr, true)
	p.bus = BUS_HORROR
	p.max_distance = 18.0
	p.unit_size = 2.6
	p.volume_db = -8.0
	entity.add_child(p)
	p.play()
	return p


static func play_wet_step_3d(parent: Node, world_pos: Vector3, volume_db: float = -4.0) -> void:
	ensure_horror_bus()
	var sr := 22050
	var n := int(sr * 0.19)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		var thud := sin(TAU * lerpf(95.0, 38.0, t / 0.19) * t) * exp(-t * 28.0) * 0.55
		var raw := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.72 + raw * 0.28
		var squelch := (raw - lp) * exp(-absf(t - 0.045) * 42.0) * 0.55
		buf[i] = clampf(thud + squelch, -1.0, 1.0)
	var p := AudioStreamPlayer3D.new()
	p.stream = _make_wav(buf, sr, false)
	p.bus = BUS_HORROR
	p.max_distance = 24.0
	p.unit_size = 3.5
	p.volume_db = volume_db
	parent.add_child(p)
	p.global_position = world_pos
	p.play()
	p.finished.connect(p.queue_free)


static func play_heartbeat(parent: Node, intensity: float = 0.6) -> void:
	var sr := 22050
	var n := int(sr * 0.42)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(sr)
		# Lub (0.0..0.14) + Dub (0.17..0.34)
		var lub := sin(TAU * 48.0 * t) * exp(-t * 26.0) * 0.85
		var dub := 0.0
		if t > 0.16:
			var dt := t - 0.16
			dub = sin(TAU * 58.0 * dt) * exp(-dt * 30.0) * 0.62
		buf[i] = clampf((lub + dub) * clampf(intensity, 0.2, 1.0), -1.0, 1.0)
	var p := AudioStreamPlayer.new()
	p.stream = _make_wav(buf, sr, false)
	p.volume_db = lerpf(-18.0, -3.0, clampf(intensity, 0.0, 1.0))
	parent.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


static func play_jumpscare_stinger(parent: Node) -> AudioStreamPlayer:
	ensure_horror_bus()
	var sr := 22050
	var dur := 1.85
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9999
	for i in range(n):
		var t := float(i) / float(sr)
		# 1. Sub-bass chest slam
		var slam := sin(TAU * lerpf(110.0, 28.0, minf(t * 2.2, 1.0)) * t) * exp(-t * 2.8) * 0.72
		# 2. Dissonant metallic tritone brass/bow screech
		var screech := (
			0.30 * sin(TAU * 311.0 * t + 3.0 * sin(TAU * 23.0 * t))
			+ 0.28 * sin(TAU * 440.0 * t + 2.5 * sin(TAU * 31.0 * t))
			+ 0.25 * sin(TAU * 622.0 * t)
			+ 0.22 * sin(TAU * 932.0 * t)
		) * exp(-t * 1.45)
		# 3. Distorted shriek noise transient
		var shriek := rng.randf_range(-1.0, 1.0) * (0.65 * exp(-t * 7.5) + 0.25 * exp(-t * 1.8))
		# 4. Torn vocal scream: a strained voice with a falling pitch, rough
		# growl from the throat and a breathy rasp, so it sounds like something
		# alive shrieking rather than a synth stab.
		var scream := 0.0
		if t > 0.04:
			var st := t - 0.04
			var f0 := lerpf(760.0, 330.0, clampf(st / 1.3, 0.0, 1.0)) * (1.0 + 0.035 * sin(TAU * 6.5 * st))
			var ph := TAU * f0 * st
			var voice := 0.0
			for h in range(1, 9):
				var fh := f0 * float(h)
				# formants around 800, 1400 and 2600 Hz give it a throat
				var form := exp(-pow((fh - 800.0) / 350.0, 2.0)) + 0.8 * exp(-pow((fh - 1450.0) / 400.0, 2.0)) + 0.6 * exp(-pow((fh - 2600.0) / 600.0, 2.0))
				voice += sin(ph * float(h) + float(h) * 0.7) * form / float(h) * 0.9
			var growl := 0.55 + 0.45 * sin(TAU * 38.0 * st + 2.0 * sin(TAU * 7.0 * st))
			var rasp := rng.randf_range(-1.0, 1.0) * 0.35
			var env := minf(st / 0.06, 1.0) * exp(-st * 1.1)
			scream = (voice * growl + rasp) * env * 0.55
		# Soft clip saturation for visceral punch
		var mix := (slam + screech * 0.6 + shriek * 0.45 + scream) * 1.35
		buf[i] = tanh(mix)
	var p := AudioStreamPlayer.new()
	p.name = "JumpscareStinger"
	p.stream = _make_wav(buf, sr, false)
	p.bus = BUS_HORROR
	p.volume_db = -1.0
	parent.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
	return p


static func play_fakeout_door_creak(parent: Node, world_pos: Vector3) -> void:
	ensure_horror_bus()
	var sr := 22050
	var dur := 1.4
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(sr)
		var env := sin(PI * t / dur)
		var f := lerpf(210.0, 480.0, t / dur) + 35.0 * sin(TAU * 9.0 * t)
		var s := 0.45 * sin(TAU * f * t) + 0.30 * sin(TAU * f * 1.49 * t) + 0.15 * sin(TAU * f * 2.03 * t)
		# Stick-slip impulse modulation
		var slip := 0.5 + 0.5 * sin(TAU * lerpf(16.0, 34.0, t / dur) * t)
		buf[i] = clampf(s * slip * env * 0.7, -1.0, 1.0)
	var p := AudioStreamPlayer3D.new()
	p.stream = _make_wav(buf, sr, false)
	p.bus = BUS_HORROR
	p.max_distance = 30.0
	p.volume_db = -3.0
	parent.add_child(p)
	p.global_position = world_pos
	p.play()
	p.finished.connect(p.queue_free)


static func play_fakeout_whisper(parent: Node, world_pos: Vector3) -> void:
	ensure_horror_bus()
	var sr := 22050
	var dur := 1.6
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var prev := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		var syllables := pow(0.5 + 0.5 * sin(TAU * 2.8 * t), 2.0) * sin(PI * t / dur)
		var raw := rng.randf_range(-1.0, 1.0)
		var hp := raw - prev * 0.88
		prev = raw
		buf[i] = clampf(hp * syllables * 0.55, -1.0, 1.0)
	var p := AudioStreamPlayer3D.new()
	p.stream = _make_wav(buf, sr, false)
	p.bus = BUS_HORROR
	p.max_distance = 18.0
	p.volume_db = -5.0
	parent.add_child(p)
	p.global_position = world_pos
	p.play()
	p.finished.connect(p.queue_free)


static func play_forest_footstep_3d(parent: Node, world_pos: Vector3, weight: float = 1.0, surface: String = "leaves") -> AudioStreamPlayer3D:
	## Heavy, irregular 3D-positional creature footstep on forest leaves or gravel.
	## Combines a deep sub-bass weight thud with granular crunch transients and subtle twig crackle.
	ensure_horror_bus()
	var sr := 22050
	var dur := 0.42
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var lp := 0.0
	var prev := 0.0
	var base_freq := rng.randf_range(54.0, 82.0)
	var gravel := (surface == "gravel")
	for i in range(n):
		var t := float(i) / float(sr)
		# Heavy footfall impact thud
		var thud_env := exp(-t * 16.0)
		var f := lerpf(base_freq * 1.6, base_freq * 0.65, minf(t / 0.14, 1.0))
		var thud := sin(TAU * f * t) * thud_env * 0.72 * weight
		# Granular crunch of dry leaves or gravel shifting under weight
		var crunch_env := pow(sin(PI * minf(t / 0.34, 1.0)), 1.4) * exp(-t * 5.2)
		var raw := rng.randf_range(-1.0, 1.0)
		var hp := raw - prev * (0.78 if gravel else 0.90)
		prev = raw
		lp = lp * 0.62 + hp * 0.38
		# Micro-crackle spikes (dry twigs / brittle leaves)
		var crackle := 0.0
		if rng.randf() < (0.018 if gravel else 0.012) and t > 0.02 and t < 0.28:
			crackle = rng.randf_range(-1.0, 1.0) * 0.85
		var crunch := (hp * (0.48 if gravel else 0.38) + lp * 0.35 + crackle) * crunch_env
		buf[i] = clampf(tanh((thud + crunch * 0.9) * 1.15), -1.0, 1.0)
	var p := AudioStreamPlayer3D.new()
	p.stream = _make_wav(buf, sr, false)
	p.bus = BUS_HORROR
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
	p.unit_size = 4.5
	p.max_distance = 28.0
	p.volume_db = lerpf(-7.0, 0.0, clampf(weight, 0.2, 1.4) - 0.2)
	parent.add_child(p)
	p.global_position = world_pos
	p.play()
	p.finished.connect(p.queue_free)
	return p


static func play_twig_snap_3d(parent: Node, world_pos: Vector3, intensity: float = 1.0) -> AudioStreamPlayer3D:
	## Sharp woody twig snap in 3D space (typically behind or flanking the player in the mist).
	ensure_horror_bus()
	var sr := 22050
	var dur := 0.32
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var prev := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		# Double-crack woody transient (0ms and 18ms)
		var env1 := exp(-t * 85.0)
		var env2 := exp(-maxf(t - 0.018, 0.0) * 65.0) if t >= 0.018 else 0.0
		var wood := sin(TAU * 1380.0 * t) * 0.5 + sin(TAU * 2640.0 * t) * 0.35 + sin(TAU * 620.0 * t) * 0.4
		var raw := rng.randf_range(-1.0, 1.0)
		var hp := raw - prev * 0.85
		prev = raw
		var snap := (wood * 0.65 + hp * 0.85) * (env1 + env2 * 0.65)
		# Brief dry leaf scatter tail
		var tail := hp * exp(-maxf(t - 0.03, 0.0) * 14.0) * 0.16 if t >= 0.03 else 0.0
		buf[i] = clampf(tanh((snap + tail) * 1.4 * intensity), -1.0, 1.0)
	var p := AudioStreamPlayer3D.new()
	p.stream = _make_wav(buf, sr, false)
	p.bus = BUS_HORROR
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
	p.unit_size = 5.0
	p.max_distance = 32.0
	p.volume_db = -2.0
	parent.add_child(p)
	p.global_position = world_pos
	p.play()
	p.finished.connect(p.queue_free)
	return p


static func create_forest_wind_player(parent: Node) -> AudioStreamPlayer:
	## Eerie nocturnal wind moving through pine branches (ducked right before the monster moves).
	ensure_horror_bus()
	var sr := 22050
	var dur := 6.0
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4091
	var lp1 := 0.0
	var lp2 := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		var gust := 0.52 + 0.34 * sin(TAU * t / dur) + 0.14 * sin(TAU * 2.0 * t / dur + 1.1)
		var raw := rng.randf_range(-1.0, 1.0)
		lp1 = lp1 * 0.94 + raw * 0.06
		lp2 = lp2 * 0.82 + (raw - lp1) * 0.18
		var howl := sin(TAU * (185.0 + 22.0 * sin(TAU * t / dur)) * t) * 0.08
		buf[i] = clampf((lp1 * 0.55 + lp2 * 0.42 + howl) * gust * 0.65, -1.0, 1.0)
	var p := AudioStreamPlayer.new()
	p.name = "HorrorForestWind"
	p.stream = _make_wav(buf, sr, true)
	p.bus = BUS_HORROR
	p.volume_db = -14.0
	parent.add_child(p)
	p.play()
	return p


static func play_fog_reveal_stinger(parent: Node) -> AudioStreamPlayer:
	## Stark, chilling split-second reveal sting: bowed-metal screech, deep sub drop, ragged hiss.
	ensure_horror_bus()
	var sr := 22050
	var dur := 1.45
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var prev := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		var sub := sin(TAU * lerpf(88.0, 31.0, minf(t / 0.45, 1.0)) * t) * exp(-t * 2.4) * 0.9
		var bow := (
			sin(TAU * (1040.0 + 28.0 * sin(TAU * 7.0 * t)) * t) * 0.45
			+ sin(TAU * 1495.0 * t) * 0.35
			+ sin(TAU * 2210.0 * t) * 0.25
		) * minf(t / 0.03, 1.0) * exp(-t * 2.8)
		var raw := rng.randf_range(-1.0, 1.0)
		var hp := raw - prev * 0.86
		prev = raw
		var hiss := hp * exp(-t * 3.6) * 0.48
		buf[i] = clampf(tanh((sub + bow * 0.7 + hiss) * 1.25), -1.0, 1.0)
	var p := AudioStreamPlayer.new()
	p.name = "FogRevealStinger"
	p.stream = _make_wav(buf, sr, false)
	p.bus = BUS_HORROR
	p.volume_db = -2.0
	parent.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
	return p
