class_name VibeEntityInterface
extends Node3D

# Clean Entity Plug-In Interface for Vibe 0.1.5+
# Allows the parallel horror-kit branch (or custom AI modules) to register
# bespoke creature meshes, animations, and state machines without touching core files.

signal state_changed(new_state: String)
signal player_spotted(distance: float)

var ai_state: String = "PATROL"
var target_node: Node3D = null
var move_speed: float = 1.6

func setup_entity(glb_res_path: String, spawn_pos: Vector3) -> void:
	position = spawn_pos
	var glb_cls = load("res://vibe_kit/vibe_glb.gd")
	var model: Node3D = glb_cls.load_glb(glb_res_path)
	if model:
		model.name = "EntityModel"
		add_child(model)

func set_target(node: Node3D) -> void:
	target_node = node

func on_noise_heard(_noise_pos: Vector3, _loudness: float) -> void:
	if ai_state == "PATROL":
		ai_state = "INVESTIGATE"
		emit_signal("state_changed", ai_state)

func get_ai_state() -> String:
	return ai_state
