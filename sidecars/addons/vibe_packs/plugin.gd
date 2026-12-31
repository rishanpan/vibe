@tool
extends EditorPlugin

## Adds a "Packs" dock listing the built-in CC0 asset packs.
## Copy sidecars/addons/vibe_packs and sidecars/vibe_kit into the project's
## addons/ and res://vibe_kit/ folders, then enable the plugin in Project Settings.

const VibePacks := preload("res://vibe_kit/vibe_packs.gd")

var _dock: VBoxContainer
var _pack_select: OptionButton
var _search: LineEdit
var _list: ItemList
var _status: Label
var _results: Array = []


func _enter_tree() -> void:
	_dock = VBoxContainer.new()
	_dock.name = "Packs"

	var top := HBoxContainer.new()
	_pack_select = OptionButton.new()
	_pack_select.item_selected.connect(func(_i): _refresh())
	top.add_child(_pack_select)
	_search = LineEdit.new()
	_search.placeholder_text = "Search packs"
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_t): _refresh())
	top.add_child(_search)
	var reload := Button.new()
	reload.text = "Reload"
	reload.pressed.connect(_reload_packs)
	top.add_child(reload)
	_dock.add_child(top)

	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_activated.connect(_on_activated)
	_dock.add_child(_list)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dock.add_child(_status)

	add_control_to_dock(DOCK_SLOT_RIGHT_BL, _dock)
	_reload_packs()


func _exit_tree() -> void:
	if _dock:
		remove_control_from_docks(_dock)
		_dock.queue_free()


func _reload_packs() -> void:
	_pack_select.clear()
	_pack_select.add_item("All packs")
	_pack_select.set_item_metadata(0, "")
	var packs: Array = VibePacks.list_packs()
	for p in packs:
		_pack_select.add_item("%s (%d)" % [p["name"], int(p["asset_count"])])
		_pack_select.set_item_metadata(_pack_select.item_count - 1, p["id"])
	if packs.is_empty():
		_status.text = "No packs found in %s. Run: python3 scripts/fetch_packs.py" % VibePacks.packs_root()
	_refresh()


func _refresh() -> void:
	_list.clear()
	var pid := ""
	if _pack_select.selected >= 0:
		pid = String(_pack_select.get_item_metadata(_pack_select.selected))
	_results = VibePacks.find_assets(_search.text, pid)
	for a in _results:
		_list.add_item("%s  -  %s / %s" % [a.get("name", ""), a.get("pack", ""), a.get("type", "")])
	if not _results.is_empty() or _pack_select.item_count > 1:
		_status.text = "%d assets. Double-click a model to add it to the open scene." % _results.size()


func _on_activated(index: int) -> void:
	if index < 0 or index >= _results.size():
		return
	var a: Dictionary = _results[index]
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		_status.text = "Open a scene first."
		return
	var node: Node = null
	if String(a.get("type", "")) == "material":
		var mesh := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(2, 2)
		mesh.mesh = plane
		mesh.material_override = VibePacks.make_material(a)
		node = mesh
	else:
		node = VibePacks.instantiate_model(a)
	if node == null:
		_status.text = "Could not load %s" % a.get("path", "")
		return
	node.name = String(a.get("name", "Asset")).validate_node_name()
	root.add_child(node)
	node.owner = root
	_status.text = "Added %s (%s, %s)" % [a.get("name", ""), a.get("license", ""), a.get("author", "")]
