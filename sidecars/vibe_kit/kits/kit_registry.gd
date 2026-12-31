class_name VibeKitRegistry
extends RefCounted

# Vibe 0.1.5 Genre Starter Kits (one-prompt quality)
# Note: horror kit implementation lives on branch horror-kit (sidecars/vibe_kit/horror/);
# this registry provides the shared metadata & entity plug-in contract.

static func get_kits() -> Dictionary:
	return {
		"horror": {
			"render_preset": "horror",
			"forgen_assets": ["creepy dark horror humanoid stalker entity", "industrial lantern"],
			"polyhaven_assets": ["Concrete047A", "rusty_metal_02", "Barrel_01", "ammo_box", "Lantern_01"],
			"entity_interface": "res://vibe_kit/vibe_entity_interface.gd",
			"audio_bed": "HorrorReverb + procedural drone/footsteps/3D growl/heartbeat",
			"story_arc": "Act 1: Power Failure -> Act 2: Stalked in Sector 04 -> Act 3: Emergency Override",
		},
		"tropical_adventure": {
			"render_preset": "sunny_beach",
			"forgen_assets": ["tall tropical coconut palm tree", "tropical bush", "rock", "boulder cluster"],
			"polyhaven_assets": ["kloofendal_48d_partly_cloudy_puresky", "aerial_beach_01", "boulder_01", "anthurium_botany_01"],
			"audio_bed": "Ocean surf + coastal wind",
			"story_arc": "Act 1: Shipwrecked Cove -> Act 2: Coastal Ruins -> Act 3: Signal Beacon",
		},
		"medieval_fantasy": {
			"render_preset": "medieval_castle",
			"kit_script": "res://vibe_kit/kits/castle_kit.gd",
			"forgen_assets": ["tall alpine pine conifer tree", "broadleaf forest oak tree", "bush", "boulder cluster"],
			"polyhaven_assets": ["kloofendal_48d_partly_cloudy_puresky", "medieval_blocks_05", "aerial_grass_rock", "rock_wall_02", "cobblestone_floor_08", "Barrel_01", "Lantern_01", "boulder_01"],
			"audio_bed": "Highland wind + torch crackle + stone footsteps",
			"story_arc": "Act 1: The Hill Path -> Act 2: Outer Courtyard -> Act 3: The Sentinel's Keep",
		},
		"open_world_city": {
			"render_preset": "city_driving",
			"kit_script": "res://vibe_kit/kits/city_driving_kit.gd",
			"forgen_assets": ["red sports car roadster", "tall tropical coconut palm tree", "vintage street lamp post", "park bench"],
			"polyhaven_assets": ["kloofendal_48d_partly_cloudy_puresky", "asphalt_02", "concrete_floor_02"],
			"audio_bed": "Engine purr + coastal highway ambience",
			"story_arc": "Act 1: Sunset Boulevard -> Act 2: Downtown Overpass -> Act 3: Harbor Pier Finish",
		},
		"racing_driving": {
			"render_preset": "city_driving",
			"kit_script": "res://vibe_kit/kits/city_driving_kit.gd",
			"forgen_assets": ["red sports car roadster", "vintage street lamp post", "tall tropical coconut palm tree"],
			"polyhaven_assets": ["kloofendal_48d_partly_cloudy_puresky", "asphalt_02"],
			"audio_bed": "Engine rev + tire grip + checkpoint chime",
			"story_arc": "Act 1: Starting Grid -> Act 2: Coastal Hairpins -> Act 3: Checkered Flag",
		},
		"sci_fi": {
			"render_preset": "sci_fi",
			"forgen_assets": ["orbital rover", "survey drone", "robot humanoid"],
			"polyhaven_assets": ["rusty_metal_02", "Concrete047A"],
			"audio_bed": "Low reactor hum + airlock hiss",
			"story_arc": "Act 1: Orbital Drop -> Act 2: Relay Station -> Act 3: Launch Window",
		},
		"voxel_sandbox": {
			"render_preset": "cinematic",
			"forgen_assets": ["broadleaf forest oak tree", "rock"],
			"polyhaven_assets": ["aerial_grass_rock", "medieval_blocks_05"],
			"audio_bed": "Calm pastoral ambience + block placement clicks",
			"story_arc": "Act 1: First Shelter -> Act 2: Deep Cavern -> Act 3: Sky Citadel",
		},
	}

static func pick_kit(prompt: String) -> String:
	var p := prompt.to_lower()
	if p.contains("horror") or p.contains("scary") or p.contains("bunker") or p.contains("entity"):
		return "horror"
	if p.contains("castle") or p.contains("medieval") or p.contains("fantasy") or p.contains("knight"):
		return "medieval_fantasy"
	if p.contains("drive") or p.contains("driving") or p.contains("race") or p.contains("car") or p.contains("highway"):
		return "racing_driving"
	if p.contains("city") or p.contains("urban") or p.contains("downtown"):
		return "open_world_city"
	if p.contains("beach") or p.contains("island") or p.contains("tropical") or p.contains("ocean"):
		return "tropical_adventure"
	if p.contains("sci-fi") or p.contains("space") or p.contains("cyber") or p.contains("station"):
		return "sci_fi"
	if p.contains("voxel") or p.contains("minecraft") or p.contains("block"):
		return "voxel_sandbox"
	return "medieval_fantasy"
