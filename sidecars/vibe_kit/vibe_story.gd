class_name VibeStoryRuntime
extends Node

# Vibe 0.1.5 Narrative & Storytelling Runtime
# Loads res://storyboards/main.json (Acts, Scenes, Beats, Objectives, Dialogue, Notes/Audio Logs),
# renders cinematic subtitles + objective HUD + inspectable notes, and reports story pass status.

var storyboard: Dictionary = {}
var current_scene_idx: int = 0
var beats_fired: Array[String] = []
var notes_discovered: Array[String] = []

var hud_layer: CanvasLayer = null
var obj_label: Label = null
var speaker_label: Label = null
var subtitle_label: Label = null
var note_panel: PanelContainer = null
var note_title_label: Label = null
var note_body_label: Label = null

func load_storyboard(res_path: String = "res://storyboards/main.json") -> bool:
	var abs_p := ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(abs_p):
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(abs_p))
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	storyboard = parsed
	return true

func attach_hud(parent: Node) -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.name = "VibeStoryHUD"
	hud_layer.layer = 10

	# Top-left Objective & Act Tracker
	var top_panel := PanelContainer.new()
	top_panel.position = Vector2(18, 16)
	var sb_top := StyleBoxFlat.new()
	sb_top.bg_color = Color(0.05, 0.06, 0.09, 0.72)
	sb_top.border_color = Color(0.75, 0.65, 0.42, 0.55)
	sb_top.border_width_left = 3
	sb_top.corner_radius_top_right = 6
	sb_top.corner_radius_bottom_right = 6
	sb_top.content_margin_left = 12
	sb_top.content_margin_right = 14
	sb_top.content_margin_top = 8
	sb_top.content_margin_bottom = 8
	top_panel.add_theme_stylebox_override("panel", sb_top)
	obj_label = Label.new()
	obj_label.add_theme_font_size_override("font_size", 15)
	obj_label.add_theme_color_override("font_color", Color(0.95, 0.94, 0.90))
	top_panel.add_child(obj_label)
	hud_layer.add_child(top_panel)

	# Bottom-center Cinematic Dialogue & Subtitles Bar
	var sub_panel := PanelContainer.new()
	sub_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	sub_panel.offset_left = 180
	sub_panel.offset_right = -180
	sub_panel.offset_top = -94
	sub_panel.offset_bottom = -18
	var sb_sub := StyleBoxFlat.new()
	sb_sub.bg_color = Color(0.04, 0.05, 0.07, 0.78)
	sb_sub.corner_radius_top_left = 8
	sb_sub.corner_radius_top_right = 8
	sb_sub.corner_radius_bottom_left = 8
	sb_sub.corner_radius_bottom_right = 8
	sb_sub.content_margin_left = 18
	sb_sub.content_margin_right = 18
	sb_sub.content_margin_top = 10
	sb_sub.content_margin_bottom = 10
	sub_panel.add_theme_stylebox_override("panel", sb_sub)

	var vb := VBoxContainer.new()
	speaker_label = Label.new()
	speaker_label.add_theme_font_size_override("font_size", 13)
	speaker_label.add_theme_color_override("font_color", Color(0.92, 0.76, 0.42))
	vb.add_child(speaker_label)

	subtitle_label = Label.new()
	subtitle_label.add_theme_font_size_override("font_size", 16)
	subtitle_label.add_theme_color_override("font_color", Color(0.96, 0.96, 0.96))
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(subtitle_label)
	sub_panel.add_child(vb)
	hud_layer.add_child(sub_panel)

	# Inspectable Note / Audio Log Modal (hidden until triggered)
	note_panel = PanelContainer.new()
	note_panel.visible = false
	note_panel.position = Vector2(920, 16)
	note_panel.custom_minimum_size = Vector2(340, 120)
	note_panel.add_theme_stylebox_override("panel", sb_top)
	var nvb := VBoxContainer.new()
	note_title_label = Label.new()
	note_title_label.add_theme_font_size_override("font_size", 14)
	note_title_label.add_theme_color_override("font_color", Color(0.95, 0.80, 0.45))
	nvb.add_child(note_title_label)
	note_body_label = Label.new()
	note_body_label.add_theme_font_size_override("font_size", 13)
	note_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nvb.add_child(note_body_label)
	note_panel.add_child(nvb)
	hud_layer.add_child(note_panel)

	parent.add_child(hud_layer)
	fire_scene_beat(0)

func fire_scene_beat(scene_idx: int) -> void:
	var scenes: Array = storyboard.get("scenes", [])
	var title := String(storyboard.get("title", "Vibe Story"))
	if scenes.is_empty():
		if obj_label:
			obj_label.text = title.to_upper() + "  |  Explore the world"
		return
	current_scene_idx = clampi(scene_idx, 0, scenes.size() - 1)
	var sc: Dictionary = scenes[current_scene_idx]
	var sc_id := String(sc.get("id", "scene_" + str(current_scene_idx + 1)))
	if not beats_fired.has(sc_id):
		beats_fired.append(sc_id)
	var obj := String(sc.get("objective", "Continue"))
	if obj_label:
		obj_label.text = title.to_upper() + "  —  " + String(sc.get("title", sc_id)) + "\nOBJECTIVE: " + obj

	var dlg_raw = sc.get("dialogue", "")
	var line := ""
	if typeof(dlg_raw) == TYPE_ARRAY and dlg_raw.size() > 0:
		line = String(dlg_raw[0])
	else:
		line = String(dlg_raw)
	if not line.is_empty():
		show_dialogue_line(line)

func show_dialogue_line(line: String) -> void:
	var speaker := "NARRATOR"
	var text := line
	var colon := line.find(":")
	if colon > 0 and colon < 26:
		speaker = line.substr(0, colon).strip_edges().to_upper()
		text = line.substr(colon + 1).strip_edges()
	if speaker_label:
		speaker_label.text = speaker
	if subtitle_label:
		subtitle_label.text = text

func trigger_note(title: String, body: String) -> void:
	if not notes_discovered.has(title):
		notes_discovered.append(title)
	if note_panel:
		note_panel.visible = true
	if note_title_label:
		note_title_label.text = "FIELD LOG: " + title
	if note_body_label:
		note_body_label.text = body

func report_story_pass() -> Dictionary:
	var acts: Array = storyboard.get("acts", [])
	var scenes: Array = storyboard.get("scenes", [])
	return {
		"ok": beats_fired.size() > 0,
		"title": String(storyboard.get("title", "")),
		"acts": acts.size(),
		"scenes": scenes.size(),
		"beats_fired": beats_fired,
		"notes_discovered": notes_discovered.size(),
	}
