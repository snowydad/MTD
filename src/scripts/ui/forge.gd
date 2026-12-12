extends Control

const META := "res://src/scenes/ui/meta_map.tscn"
const FORGE_DIR := "res://assets/sprites/ui/forge/"
const UI_DIR := "res://assets/sprites/ui/"
const BW_SHADER_PATH := "res://src/scenes/b&w.gdshader"

const CATEGORY_DEFS: Array = [
	{"key": "archer", "tex": "category_archer.png"},
	{"key": "mage", "tex": "category_mage.png"},
	{"key": "cannon", "tex": "category_mortar.png"},
	{"key": "wall", "tex": "category_wall.png"},
	{"key": "extra", "tex": "category_5.png"},
]

const SLOT_SIZE := Vector2(176, 176)
const SLOT_SEP := 14

var frame: CanvasLayer
var title_rect: TextureRect
var categories_row: HBoxContainer
var scroll: ScrollContainer
var columns_row: HBoxContainer
var upgrade_title: Label
var upgrade_desc: Label
var upgrade_btn: TextureButton
var upgrade_btn_label: Label

var _slots: Dictionary = {}
var _selected_id: String = ""
var _bw_mat: ShaderMaterial
var _tex_cache: Dictionary = {}
var _built: bool = false


func _ready() -> void:
	_resolve_nodes()
	_setup_bw_material()

	if frame != null and frame.has_signal("back_pressed"):
		frame.back_pressed.connect(func(): get_tree().change_scene_to_file(META))

	_setup_static_textures()
	_build_all()
	_clear_selection()

	if upgrade_btn:
		if not upgrade_btn.pressed.is_connected(_on_upgrade_pressed):
			upgrade_btn.pressed.connect(_on_upgrade_pressed)

	var pd := _pd()
	if pd != null:
		if pd.has_signal("gold_changed"):
			pd.gold_changed.connect(func(_v): _refresh_visuals())
		if pd.has_signal("forge_changed"):
			pd.forge_changed.connect(_refresh_visuals)
		if pd.has_signal("progress_changed"):
			pd.progress_changed.connect(_refresh_visuals)
	_refresh_visuals()
	print("Forge ready: categories=", categories_row.get_child_count() if categories_row else -1,
		" columns=", columns_row.get_child_count() if columns_row else -1,
		" slots=", _slots.size())


func _resolve_nodes() -> void:
	frame = get_node_or_null("UIFrame") as CanvasLayer
	title_rect = _find_tex("Title")
	categories_row = _find_hbox("Categories")
	scroll = get_node_or_null("Scroll") as ScrollContainer
	if scroll == null:
		scroll = get_node_or_null("%Scroll") as ScrollContainer
	columns_row = get_node_or_null("Scroll/Columns") as HBoxContainer
	if columns_row == null:
		columns_row = get_node_or_null("%Columns") as HBoxContainer
	upgrade_title = _find_label("UpgradeTitle")
	upgrade_desc = _find_label("UpgradeDesc")
	upgrade_btn = get_node_or_null("Bottom/BottomMargin/VBox/UpgradeBtn") as TextureButton
	if upgrade_btn == null:
		upgrade_btn = get_node_or_null("%UpgradeBtn") as TextureButton
	upgrade_btn_label = null
	if upgrade_btn:
		upgrade_btn_label = upgrade_btn.get_node_or_null("UpgradeBtnLabel") as Label


func _find_tex(name: String) -> TextureRect:
	var n := get_node_or_null(name)
	if n == null:
		n = get_node_or_null("%" + name)
	return n as TextureRect


func _find_hbox(name: String) -> HBoxContainer:
	var n := get_node_or_null(name)
	if n == null:
		n = get_node_or_null("%" + name)
	return n as HBoxContainer


func _find_label(name: String) -> Label:
	var n := find_child(name, true, false)
	return n as Label


func _setup_bw_material() -> void:
	_bw_mat = null
	if ResourceLoader.exists(BW_SHADER_PATH):
		var sh: Shader = load(BW_SHADER_PATH)
		if sh:
			_bw_mat = ShaderMaterial.new()
			_bw_mat.shader = sh
			_bw_mat.set_shader_parameter("grayscale", 1.0)


func _pd() -> Node:
	var n := get_node_or_null("/root/ProgressData")
	if n:
		return n
	return get_tree().root.get_node_or_null("ProgressData")


func _lang() -> String:
	var pd := _pd()
	if pd != null and "language" in pd:
		return str(pd.language)
	return "en"


func _tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	if ResourceLoader.exists(path):
		var t: Texture2D = load(path)
		_tex_cache[path] = t
		return t
	_tex_cache[path] = null
	return null


func _setup_static_textures() -> void:
	if title_rect:
		var t := _tex(UI_DIR + "title_orange.png")
		if t:
			title_rect.texture = t
	if upgrade_btn:
		var g := _tex(UI_DIR + "button_green_big.png")
		if g:
			upgrade_btn.texture_normal = g
			upgrade_btn.ignore_texture_size = true
			upgrade_btn.stretch_mode = TextureButton.STRETCH_SCALE
			upgrade_btn.custom_minimum_size = Vector2(520, 110)


func _build_all() -> void:
	_build_categories()
	_build_columns()
	_built = true


func _build_categories() -> void:
	## Щиты уже в сцене (CatArcher/CatMage/...). Здесь только ч/б для закрытых юнитов.
	if categories_row == null:
		push_warning("Forge: Categories node missing")
		return
	var pd := _pd()
	var meta_lv := 1
	if pd:
		meta_lv = int(pd.max_unlocked_level)

	## Порядок детей = CATEGORY_DEFS
	var kids := categories_row.get_children()
	for i in range(mini(kids.size(), CATEGORY_DEFS.size())):
		var key := str(CATEGORY_DEFS[i]["key"])
		var node: CanvasItem = kids[i] as CanvasItem
		if node == null:
			continue
		if key in ["archer", "mage", "cannon"] and pd and _bw_mat:
			if GameData.is_unit_open(key, meta_lv):
				node.material = null
			else:
				node.material = _bw_mat
		else:
			node.material = null


func _build_columns() -> void:
	if columns_row == null:
		push_warning("Forge: Columns node missing")
		return
	for c in columns_row.get_children():
		c.queue_free()
	_slots.clear()

	var max_rows := 5
	var ids_by_cat: Dictionary = {}
	for def in CATEGORY_DEFS:
		var key := str(def["key"])
		var ids: Array = []
		if ClassDB.class_exists("GameData") or true:
			ids = GameData.forge_ids_for_category(key)
		ids_by_cat[key] = ids
		max_rows = maxi(max_rows, ids.size())

	print("Forge columns: ", ids_by_cat, " max_rows=", max_rows)

	## Ширина контента под 5 колонок
	var content_w := 5 * int(SLOT_SIZE.x) + 4 * SLOT_SEP + 40
	columns_row.custom_minimum_size = Vector2(content_w, max_rows * (SLOT_SIZE.y + SLOT_SEP))
	columns_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns_row.add_theme_constant_override("separation", SLOT_SEP)

	for def in CATEGORY_DEFS:
		var key := str(def["key"])
		var col := VBoxContainer.new()
		col.custom_minimum_size = Vector2(SLOT_SIZE.x, 0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", SLOT_SEP)

		var ids: Array = ids_by_cat[key]
		for i in range(max_rows):
			if i < ids.size():
				col.add_child(_make_slot(str(ids[i])))
			else:
				col.add_child(_make_placeholder())
		columns_row.add_child(col)


func _make_placeholder() -> Control:
	var placeholder := Panel.new()
	placeholder.custom_minimum_size = SLOT_SIZE
	placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.18, 0.2, 0.24, 1)
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.28, 0.3, 0.35, 1)
	placeholder.add_theme_stylebox_override("panel", sb)
	return placeholder


func _make_slot(id: String) -> Control:
	var root := Panel.new()
	root.custom_minimum_size = SLOT_SIZE
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.25, 0.27, 0.32, 1)
	sb.set_corner_radius_all(14)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.4, 0.42, 0.48, 1)
	root.add_theme_stylebox_override("panel", sb)

	var glow := TextureRect.new()
	glow.name = "Glow"
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.offset_left = -12
	glow.offset_top = -12
	glow.offset_right = 12
	glow.offset_bottom = 12
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.visible = false
	var glow_tex := _tex(FORGE_DIR + "selected_glow.png")
	if glow_tex == null:
		glow_tex = _tex(UI_DIR + "btn_glow.png")
	if glow_tex:
		glow.texture = glow_tex
	root.add_child(glow)

	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 12
	icon.offset_top = 12
	icon.offset_right = -12
	icon.offset_bottom = -12
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(icon)

	var cost_label := Label.new()
	cost_label.name = "Cost"
	cost_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	cost_label.offset_top = -42
	cost_label.offset_bottom = -6
	cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cost_label.add_theme_font_size_override("font_size", 28)
	cost_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.25, 1))
	cost_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	cost_label.add_theme_constant_override("outline_size", 6)
	cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cost_label)

	var btn := Button.new()
	btn.flat = true
	btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	btn.pressed.connect(_on_slot_pressed.bind(id))
	root.add_child(btn)

	_slots[id] = {"root": root, "icon": icon, "glow": glow, "cost": cost_label}
	_apply_slot_visual(id)
	return root


func _icon_paths(id: String, locked: bool) -> PackedStringArray:
	var u: Dictionary = GameData.forge_upgrade(id)
	var icon_key := str(u.get("icon", id))
	var paths := PackedStringArray()
	if locked:
		paths.append(FORGE_DIR + "%s_locked.png" % icon_key)
		paths.append(FORGE_DIR + "_locked.png")
	else:
		paths.append(FORGE_DIR + "%s_available.png" % icon_key)
		paths.append(FORGE_DIR + "_available.png")
	return paths


func _load_first_tex(paths: PackedStringArray) -> Texture2D:
	for p in paths:
		var t := _tex(p)
		if t:
			return t
	return null


func _apply_slot_visual(id: String) -> void:
	if not _slots.has(id):
		return
	var slot: Dictionary = _slots[id]
	var icon: TextureRect = slot["icon"]
	var glow: TextureRect = slot["glow"]
	var cost_label: Label = slot["cost"]

	var pd := _pd()
	var owned := false
	var unlocked := true
	var cost := 0
	if pd:
		if pd.has_method("forge_is_owned"):
			owned = bool(pd.forge_is_owned(id))
		elif pd.has_method("forge_rank"):
			owned = int(pd.forge_rank(id)) >= 1
		if pd.has_method("forge_is_unlocked"):
			unlocked = bool(pd.forge_is_unlocked(id))
		if pd.has_method("forge_next_cost"):
			cost = int(pd.forge_next_cost(id))

	var locked := (not unlocked) and (not owned)
	var u: Dictionary = GameData.forge_upgrade(id)
	var cat := str(u.get("category", ""))
	if cat in ["archer", "mage", "cannon"] and pd:
		if not GameData.is_unit_open(cat, int(pd.max_unlocked_level)):
			locked = true

	var tex := _load_first_tex(_icon_paths(id, locked))
	icon.texture = tex
	icon.material = null
	if locked and _bw_mat and (tex == null or str(tex.resource_path).ends_with("_available.png")):
		icon.material = _bw_mat

	glow.visible = (_selected_id == id)
	cost_label.text = "" if (owned or locked or cost <= 0) else str(cost)


func _clear_selection() -> void:
	_selected_id = ""
	if upgrade_title:
		upgrade_title.text = "Выберите апгрейд" if _lang() == "ru" else "Pick the upgrade"
	if upgrade_desc:
		upgrade_desc.text = ""
	if upgrade_btn:
		upgrade_btn.visible = true
		upgrade_btn.disabled = true
		upgrade_btn.material = _bw_mat
	if upgrade_btn_label:
		upgrade_btn_label.text = "Upgrade"
	for id in _slots.keys():
		(_slots[id]["glow"] as TextureRect).visible = false


func _on_slot_pressed(id: String) -> void:
	_selected_id = id
	for sid in _slots.keys():
		(_slots[sid]["glow"] as TextureRect).visible = (sid == id)
	_update_bottom_panel()


func _update_bottom_panel() -> void:
	if _selected_id.is_empty():
		_clear_selection()
		return
	var id := _selected_id
	var lang := _lang()
	if upgrade_title:
		upgrade_title.text = GameData.forge_display_name(id, lang)
	if upgrade_desc:
		upgrade_desc.text = GameData.forge_description(id, lang)

	var pd := _pd()
	var owned := false
	var unlocked := false
	var can := false
	var cost := 0
	if pd:
		if pd.has_method("forge_is_owned"):
			owned = bool(pd.forge_is_owned(id))
		if pd.has_method("forge_is_unlocked"):
			unlocked = bool(pd.forge_is_unlocked(id))
		if pd.has_method("can_buy_forge"):
			can = bool(pd.can_buy_forge(id))
		if pd.has_method("forge_next_cost"):
			cost = int(pd.forge_next_cost(id))

	if upgrade_btn == null:
		return
	upgrade_btn.visible = true
	if owned:
		upgrade_btn.disabled = true
		upgrade_btn.material = _bw_mat
		if upgrade_btn_label:
			upgrade_btn_label.text = "Куплено" if lang == "ru" else "Owned"
	elif not unlocked:
		upgrade_btn.disabled = true
		upgrade_btn.material = _bw_mat
		if upgrade_btn_label:
			upgrade_btn_label.text = "Locked"
	elif not can:
		upgrade_btn.disabled = true
		upgrade_btn.material = _bw_mat
		if upgrade_btn_label:
			upgrade_btn_label.text = str(cost)
	else:
		upgrade_btn.disabled = false
		upgrade_btn.material = null
		if upgrade_btn_label:
			upgrade_btn_label.text = str(cost) if cost > 0 else "Upgrade"


func _on_upgrade_pressed() -> void:
	if _selected_id.is_empty():
		return
	var pd := _pd()
	if pd == null or not pd.has_method("buy_forge"):
		return
	if pd.buy_forge(_selected_id):
		_refresh_visuals()
		_update_bottom_panel()


func _refresh_visuals() -> void:
	## Не пересобираем дерево каждый раз — только визуалы + щиты (open state).
	if not _built:
		_build_all()
		return
	_build_categories()
	for id in _slots.keys():
		_apply_slot_visual(id)
	if not _selected_id.is_empty():
		_update_bottom_panel()
