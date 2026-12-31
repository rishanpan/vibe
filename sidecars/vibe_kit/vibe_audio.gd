class_name VibeAudio
extends Node

const BUS_REVERB := "HorrorReverb"

static func ensure_reverb_bus() -> void:
	if AudioServer.get_bus_index(BUS_REVERB) != -1:
		return
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, BUS_REVERB)
	var rev := AudioEffectReverb.new()
	rev.room_size = 0.85
	rev.damping = 0.55
	rev.wet = 0.45
	rev.dry = 0.75
	AudioServer.add_bus_effect(idx, rev)

static func _make_wav_stream(samples: PackedFloat32Array, sample_rate: int = 22050, loop: bool = false) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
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

static func start_horror_ambience(parent: Node) -> AudioStreamPlayer:
	ensure_reverb_bus()
	var sr := 22050
	var dur := 4.0
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(sr)
		var lfo := 0.75 + 0.25 * sin(TAU * 0.25 * t)
		var s := 0.28 * sin(TAU * 46.0 * t) + 0.16 * sin(TAU * 49.0 * t) + 0.08 * sin(TAU * 92.5 * t)
		buf[i] = s * lfo * 0.65
	var p := AudioStreamPlayer.new()
	p.name = "HorrorAmbience"
	p.stream = _make_wav_stream(buf, sr, true)
	p.bus = BUS_REVERB
	p.volume_db = -10.0
	parent.add_child(p)
	p.play()
	return p

static func attach_entity_sound(entity: Node3D) -> AudioStreamPlayer3D:
	ensure_reverb_bus()
	var sr := 22050
	var dur := 2.0
	var n := int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(sr)
		var pulse := 0.5 + 0.5 * sin(TAU * 0.5 * t)
		var growl := 0.35 * sin(TAU * 62.0 * t + 1.8 * sin(TAU * 14.0 * t))
		buf[i] = growl * pulse
	var p := AudioStreamPlayer3D.new()
	p.name = "EntitySpatialAudio"
	p.stream = _make_wav_stream(buf, sr, true)
	p.bus = BUS_REVERB
	p.max_distance = 28.0
	p.unit_size = 4.0
	p.volume_db = -4.0
	entity.add_child(p)
	p.play()
	return p

static func play_footstep(parent: Node, sprinting: bool = false) -> void:
	var sr := 22050
	var n := int(sr * 0.12)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in range(n):
		var t := float(i) / float(sr)
		var env := exp(-t * 28.0)
		buf[i] = (0.5 * sin(TAU * 85.0 * t) + 0.5 * rng.randf_range(-1.0, 1.0)) * env * (0.7 if sprinting else 0.4)
	var p := AudioStreamPlayer.new()
	p.stream = _make_wav_stream(buf, sr, false)
	p.bus = BUS_REVERB if AudioServer.get_bus_index(BUS_REVERB) != -1 else "Master"
	p.volume_db = -8.0 if sprinting else -13.0
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

static func play_heartbeat(parent: Node, urgency: float = 0.5) -> void:
	var sr := 22050
	var n := int(sr * 0.42)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(sr)
		var b1 := exp(-pow((t - 0.06) * 24.0, 2.0))
		var b2 := 0.75 * exp(-pow((t - 0.22) * 26.0, 2.0))
		buf[i] = sin(TAU * 52.0 * t) * (b1 + b2) * clampf(0.35 + urgency * 0.65, 0.2, 1.0)
	var p := AudioStreamPlayer.new()
	p.stream = _make_wav_stream(buf, sr, false)
	p.volume_db = lerpf(-16.0, -3.0, clampf(urgency, 0.0, 1.0))
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

static func play_stinger(parent: Node) -> void:
	ensure_reverb_bus()
	var sr := 22050
	var n := int(sr * 0.9)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(sr)
		var env := exp(-t * 2.8)
		buf[i] = (0.35 * sin(TAU * 110.0 * t) + 0.30 * sin(TAU * 116.5 * t) + 0.25 * sin(TAU * 233.0 * t)) * env
	var p := AudioStreamPlayer.new()
	p.stream = _make_wav_stream(buf, sr, false)
	p.bus = BUS_REVERB
	p.volume_db = -4.0
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

static func report_audio_pass(root: Node) -> Dictionary:
	var has_reverb := AudioServer.get_bus_index(BUS_REVERB) != -1
	var players_2d := 0
	var players_2d_playing := 0
	var players_3d := 0
	var players_3d_playing := 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AudioStreamPlayer:
			players_2d += 1
			if n.playing:
				players_2d_playing += 1
		elif n is AudioStreamPlayer3D:
			players_3d += 1
			if n.playing:
				players_3d_playing += 1
		for c in n.get_children():
			stack.append(c)
	return {
		"reverb_bus": has_reverb,
		"players_2d": players_2d,
		"players_2d_playing": players_2d_playing,
		"players_3d": players_3d,
		"players_3d_playing": players_3d_playing,
		"ok": has_reverb and players_2d > 0 and players_3d > 0
	}
