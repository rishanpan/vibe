class_name VibeHorrorKit
extends RefCounted

## High-level plug-in facade for Vibe AI games.
## Matches the clean static helper pattern of VibeRenderPreset / VibeAudio / VibeGLB.
##
## Usage in any AI-generated Vibe horror game:
##   var entity = VibeHorrorKit.add_horror_entity(self, {"position": Vector3(0, 0, -12), "freeze_when_watched": false})
##   var director = VibeHorrorKit.configure_scare_director(self, player, cam, flashlight, entity, {"aggression": 0.75})
##   VibeHorrorKit.add_hiding_spot(self, Transform3D(Basis.IDENTITY, Vector3(-4, 0, -5)), "closet")

static func add_horror_entity(parent: Node, config: Dictionary = {}) -> VibeHorrorCreature:
	var entity := VibeHorrorCreature.new()
	entity.name = String(config.get("name", "HorrorEntity"))
	if config.has("model_path"):
		entity.model_path = String(config["model_path"])
	if config.has("walk_speed"):
		entity.walk_speed = float(config["walk_speed"])
	if config.has("sprint_speed"):
		entity.sprint_speed = float(config["sprint_speed"])
	if config.has("sight_range"):
		entity.sight_range = float(config["sight_range"])
	if config.has("hearing_range"):
		entity.hearing_range = float(config["hearing_range"])
	if config.has("freeze_when_watched"):
		entity.freeze_when_watched = bool(config["freeze_when_watched"])
	if config.has("stutter_movement"):
		entity.stutter_movement = bool(config["stutter_movement"])
	parent.add_child(entity)
	if config.has("position"):
		var p = config["position"]
		if p is Vector3:
			entity.global_position = p
		elif p is Array and p.size() >= 3:
			entity.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
	return entity


static func configure_scare_director(
	parent: Node,
	player: Node3D,
	camera: Camera3D,
	flashlight: SpotLight3D,
	creature: VibeHorrorCreature,
	config: Dictionary = {}
) -> VibeScareDirector:
	var fx := VibeHorrorPresenceFX.new()
	fx.name = "VibeHorrorPresenceFX"
	parent.add_child(fx)

	var director := VibeScareDirector.new()
	director.name = "VibeScareDirector"
	parent.add_child(director)
	director.bind_actors(player, camera, flashlight, creature, fx)
	director.configure(config)

	if config.has("cover_points") and config["cover_points"] is Array:
		for cp in config["cover_points"]:
			if cp is Dictionary and cp.has("pos"):
				var pv = cp["pos"]
				var v3: Vector3 = pv if pv is Vector3 else Vector3(float(pv[0]), float(pv[1]), float(pv[2]))
				var nv = cp.get("normal", Vector3.UP)
				var n3: Vector3 = nv if nv is Vector3 else Vector3(float(nv[0]), float(nv[1]), float(nv[2]))
				director.register_cover_point(v3, String(cp.get("kind", "corner")), n3, float(cp.get("peek_side", 1.0)))
	return director


static func add_hiding_spot(parent: Node, xform: Transform3D, kind: String = "closet") -> VibeHidingSpot:
	var spot := VibeHidingSpot.new()
	spot.name = "HidingSpot_%s" % kind.capitalize()
	spot.spot_kind = kind
	parent.add_child(spot)
	spot.global_transform = xform
	return spot
