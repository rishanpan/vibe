class_name VibeHorrorPresenceFX
extends CanvasLayer

## Full-screen horror presence post-processing, camera sway/shake/FOV punch,
## and flashlight electromagnetic flicker when the creature is close.

var camera: Camera3D
var flashlight: SpotLight3D
var base_fov: float = 75.0
var base_flashlight_energy: float = 4.2

var dread_level: float = 0.0
var hiding_blend: float = 0.0
var jumpscare_punch: float = 0.0
var shake_trauma: float = 0.0
var fakeout_flicker_timer: float = 0.0

var _rect: ColorRect
var _mat: ShaderMaterial
var _time: float = 0.0
var _rng := RandomNumberGenerator.new()
var _base_cam_pos: Vector3 = Vector3.ZERO
var _has_base_cam_pos: bool = false


func _ready() -> void:
	layer = 50
	_rng.randomize()
	_rect = ColorRect.new()
	_rect.name = "HorrorPresenceOverlay"
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sh_path := _resolve_shader_path()
	var sh := Shader.new()
	if not sh_path.is_empty() and FileAccess.file_exists(sh_path):
		sh.code = FileAccess.get_file_as_string(sh_path)
	else:
		sh.code = "shader_type canvas_item; void fragment() { COLOR = vec4(0.0); }"
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_rect.material = _mat
	add_child(_rect)


func _resolve_shader_path() -> String:
	var candidates := [
		"res://vibe_kit/horror/shaders/horror_presence.gdshader",
		"res://horror/shaders/horror_presence.gdshader",
		"/workspace/vibe-horror/sidecars/vibe_kit/horror/shaders/horror_presence.gdshader",
		"/workspace/vibe/sidecars/vibe_kit/horror/shaders/horror_presence.gdshader",
	]
	for c in candidates:
		var abs_p: String = ProjectSettings.globalize_path(c) if c.begins_with("res://") else c
		if FileAccess.file_exists(abs_p):
			return abs_p
	return ""


func bind_rig(p_camera: Camera3D, p_flashlight: SpotLight3D = null) -> void:
	camera = p_camera
	flashlight = p_flashlight
	if camera:
		base_fov = camera.fov
		_base_cam_pos = camera.position
		_has_base_cam_pos = true
	if flashlight:
		base_flashlight_energy = flashlight.light_energy


func trigger_jumpscare_punch(duration: float = 0.85, intensity: float = 1.0) -> void:
	jumpscare_punch = clampf(intensity, 0.3, 1.0)
	shake_trauma = clampf(intensity, 0.5, 1.0)
	fakeout_flicker_timer = maxf(fakeout_flicker_timer, duration * 0.9)


func trigger_flashlight_flicker(duration: float = 1.4) -> void:
	fakeout_flicker_timer = maxf(fakeout_flicker_timer, duration)


func _process(delta: float) -> void:
	_time += delta
	jumpscare_punch = maxf(0.0, jumpscare_punch - delta * 1.15)
	shake_trauma = maxf(0.0, shake_trauma - delta * 1.35)
	fakeout_flicker_timer = maxf(0.0, fakeout_flicker_timer - delta)

	if _mat:
		_mat.set_shader_parameter("dread_intensity", clampf(dread_level, 0.0, 1.0))
		_mat.set_shader_parameter("jumpscare_punch", clampf(jumpscare_punch, 0.0, 1.0))
		_mat.set_shader_parameter("hiding_vignette", clampf(hiding_blend, 0.0, 1.0))
		_mat.set_shader_parameter("time_sec", _time)

	# Subtle camera sway + jumpscare shake & FOV punch
	if camera and is_instance_valid(camera):
		var sway_amp := 0.008 + 0.022 * dread_level
		var sway_x := sin(_time * (1.7 + dread_level * 2.5)) * sway_amp
		var sway_y := cos(_time * (2.3 + dread_level * 3.1)) * sway_amp * 0.75
		var shake := shake_trauma * shake_trauma
		var sx := _rng.randf_range(-1.0, 1.0) * 0.085 * shake
		var sy := _rng.randf_range(-1.0, 1.0) * 0.085 * shake
		if _has_base_cam_pos:
			camera.position = _base_cam_pos + Vector3(sway_x + sx, sway_y + sy, 0.0)
		var target_fov := base_fov - 12.0 * jumpscare_punch + 3.5 * dread_level
		camera.fov = lerpf(camera.fov, target_fov, clampf(delta * 14.0, 0.0, 1.0))

	# Flashlight electromagnetic flicker near creature or during fake-out
	if flashlight and is_instance_valid(flashlight) and flashlight.visible:
		var flicker_chance := dread_level * 0.35 + (0.65 if fakeout_flicker_timer > 0.0 else 0.0)
		if flicker_chance > 0.08:
			var n := sin(_time * 47.0) * sin(_time * 19.3) + _rng.randf_range(-0.35, 0.35)
			if n > (1.05 - flicker_chance * 0.9):
				# During the scare itself the light stutters but never blacks out,
				# otherwise the face is lost in the dark at the worst moment.
				# The stutter dims the beam but never drops it to black, so what the light
				# is on stays readable.
				var lo := 0.55 if jumpscare_punch > 0.05 else 0.42
				flashlight.light_energy = base_flashlight_energy * _rng.randf_range(lo, maxf(lo + 0.05, 0.32))
			else:
				flashlight.light_energy = lerpf(flashlight.light_energy, base_flashlight_energy * (1.0 - 0.18 * dread_level), clampf(delta * 20.0, 0.0, 1.0))
		else:
			flashlight.light_energy = lerpf(flashlight.light_energy, base_flashlight_energy, clampf(delta * 10.0, 0.0, 1.0))
