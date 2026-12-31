class_name VibeHidingSpot
extends Area3D

## Reusable horror hiding spot (closet, locker, or under-bed).
## Players inside are concealed from creature line-of-sight unless seen entering.

signal player_entered_hiding(spot: VibeHidingSpot)
signal player_exited_hiding(spot: VibeHidingSpot)

@export_enum("closet", "under_bed", "locker") var spot_kind: String = "closet"
@export var hide_offset: Vector3 = Vector3(0.0, 1.15, 0.0)
@export var exit_offset: Vector3 = Vector3(0.0, 0.0, 1.35)
@export var peek_look_dir: Vector3 = Vector3(0.0, 0.0, 1.0)

var is_occupied: bool = false
var _occupant: Node3D = null
var _saved_pos: Vector3 = Vector3.ZERO
var _breath_timer: float = 0.0


func _ready() -> void:
	add_to_group("vibe_hiding_spots")
	if spot_kind == "under_bed":
		hide_offset = Vector3(0.0, 0.38, 0.0)
	if get_child_count() == 0:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.6, 2.2, 1.6)
		cs.shape = box
		cs.position = Vector3(0.0, 1.1, 0.0)
		add_child(cs)


func toggle_hide(player: Node3D) -> bool:
	if is_occupied and _occupant == player:
		exit_hide()
		return false
	elif not is_occupied:
		enter_hide(player)
		return true
	return false


func enter_hide(player: Node3D) -> void:
	if is_occupied or not player:
		return
	is_occupied = true
	_occupant = player
	_saved_pos = player.global_position
	player.global_position = global_transform * Vector3(hide_offset.x, 0.0, hide_offset.z)
	player.set_meta("vibe_hidden", true)
	player.set_meta("vibe_hiding_spot", self)
	emit_signal("player_entered_hiding", self)


func exit_hide() -> void:
	if not is_occupied:
		return
	if _occupant and is_instance_valid(_occupant):
		_occupant.global_position = global_transform * exit_offset
		_occupant.set_meta("vibe_hidden", false)
		_occupant.remove_meta("vibe_hiding_spot")
	is_occupied = false
	_occupant = null
	emit_signal("player_exited_hiding", self)


func _process(delta: float) -> void:
	if not is_occupied:
		return
	_breath_timer -= delta
	if _breath_timer <= 0.0:
		_breath_timer = 1.65
		# Subtle nervous heartbeat/breath cue while concealed
		VibeHorrorAudio.play_heartbeat(self, 0.45)
