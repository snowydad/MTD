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
var upgrade_btn_gem: TextureRect

var _slots: Dictionary = {}
var _selected_id: String = ""
var _bw_mat: ShaderMaterial
var _tex_cache: Dictionary = {}
var _built: bool = false
var _gem_tex: Texture2D


func _ready() -> void:
	# Подхватить свежие TSV/JSON (иначе _loaded кэш держит старые id без строк).
	GameData.reload()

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
		if pd.has_signal("gems_changed"):
			pd.gems_changed.connect(func(_v): _refresh_visuals())
		elif pd.has_signal("gold_changed"):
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
	upgrade_btn_gem = null
	if upgrade_btn:
		upgrade_btn_label = upgrade_btn.get_node_or_null("UpgradeBtnLabel") as Label
		_ensure_upgrade_btn_gem()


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
	## Пустое посадочное место без рамки (только для выравнивания колонок).
	var placeholder := Control.new()
	placeholder.custom_minimum_size = SLOT_SIZE
	placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return placeholder


func _make_slot(id: String) -> Control:
	## Без рамки. Иконка и glow — строго 1:1 (размер текстуры).
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.custom_minimum_size = SLOT_SIZE

	var glow := TextureRect.new()
	glow.name = "Glow"
	glow.expand_mode = TextureRect.EXPAND_KEEP_SIZE
	glow.stretch_mode = TextureRect.STRETCH_KEEP
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.visible = false
	var glow_tex := _tex(FORGE_DIR + "selected_glow.png")
	if glow_tex == null:
		glow_tex = _tex(UI_DIR + "btn_glow.png")
	if glow_tex:
		glow.texture = glow_tex
		glow.size = glow_tex.get_size()
	root.add_child(glow)

	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.expand_mode = TextureRect.EXPAND_KEEP_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(icon)

	## Цена: gem icon + число.
	var cost_row := HBoxContainer.new()
	cost_row.name = "CostRow"
	cost_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cost_row.add_theme_constant_override("separation", 4)
	cost_row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var cost_gem := TextureRect.new()
	cost_gem.name = "CostGem"
	cost_gem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cost_gem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	cost_gem.custom_minimum_size = Vector2(28, 28)
	cost_gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gt := _gem_texture()
	if gt:
		cost_gem.texture = gt
	cost_row.add_child(cost_gem)

	var cost_label := Label.new()
	cost_label.name = "Cost"
	cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cost_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cost_label.add_theme_font_size_override("font_size", 28)
	cost_label.add_theme_color_override("font_color", Color(0.55, 0.9, 1.0, 1))
	cost_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	cost_label.add_theme_constant_override("outline_size", 6)
	cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost_row.add_child(cost_label)
	root.add_child(cost_row)

	var btn := Button.new()
	btn.flat = true
	btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	btn.pressed.connect(_on_slot_pressed.bind(id))
	root.add_child(btn)

	_slots[id] = {
		"root": root,
		"icon": icon,
		"glow": glow,
		"cost": cost_label,
		"cost_row": cost_row,
		"cost_gem": cost_gem,
	}
	_apply_slot_visual(id)
	return root


func _gem_texture() -> Texture2D:
	if _gem_tex == null:
		_gem_tex = _tex(UI_DIR + "gem.png")
	return _gem_tex


func _ensure_upgrade_btn_gem() -> void:
	if upgrade_btn == null:
		return
	upgrade_btn_gem = upgrade_btn.get_node_or_null("UpgradeBtnGem") as TextureRect
	if upgrade_btn_gem != null:
		return
	upgrade_btn_gem = TextureRect.new()
	upgrade_btn_gem.name = "UpgradeBtnGem"
	upgrade_btn_gem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	upgrade_btn_gem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	upgrade_btn_gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	upgrade_btn_gem.visible = false
	var gt := _gem_texture()
	if gt:
		upgrade_btn_gem.texture = gt
	upgrade_btn.add_child(upgrade_btn_gem)
	## Слева от текста: фиксируем позицию при показе стоимости.
	upgrade_btn_gem.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	upgrade_btn_gem.offset_left = 36
	upgrade_btn_gem.offset_top = -22
	upgrade_btn_gem.offset_right = 80
	upgrade_btn_gem.offset_bottom = 22


func _set_upgrade_btn_cost(cost: int, show_gem: bool) -> void:
	if upgrade_btn_label:
		upgrade_btn_label.text = str(cost) if cost > 0 else "Upgrade"
	if upgrade_btn_gem:
		upgrade_btn_gem.visible = show_gem and cost > 0


func _layout_slot_1to1(root: Control, icon: TextureRect, glow: TextureRect, cost_row: Control) -> void:
	## Центрирует иконку/glow в native size, root = max(icon, glow).
	var icon_s := Vector2(SLOT_SIZE)
	if icon.texture:
		icon_s = icon.texture.get_size()
		icon.size = icon_s
	var glow_s := icon_s
	if glow.texture:
		glow_s = glow.texture.get_size()
		glow.size = glow_s
	var cell := Vector2(maxi(icon_s.x, glow_s.x), maxi(icon_s.y, glow_s.y))
	root.custom_minimum_size = cell
	root.size = cell
	icon.position = (cell - icon_s) * 0.5
	glow.position = (cell - glow_s) * 0.5
	## Цена (gem + число) под иконкой.
	cost_row.position = Vector2(0, cell.y - 4)
	cost_row.size = Vector2(cell.x, 36)


func _icon_paths(id: String, use_locked_tex: bool) -> PackedStringArray:
	## use_locked_tex=true → *_locked.png; иначе *_available.png
	var u: Dictionary = GameData.forge_upgrade(id)
	var icon_key := str(u.get("icon", id))
	var paths := PackedStringArray()
	if use_locked_tex:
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


func _slot_state(id: String) -> String:
	## Возвращает: "locked" | "available" | "purchased"
	var pd := _pd()
	var owned := false
	if pd:
		if pd.has_method("forge_is_owned"):
			owned = bool(pd.forge_is_owned(id))
		elif pd.has_method("forge_rank"):
			owned = int(pd.forge_rank(id)) >= 1
	if owned:
		return "purchased"

	## 1) Юнит категории ещё не открыт.
	var u: Dictionary = GameData.forge_upgrade(id)
	var cat := str(u.get("category", ""))
	if cat in ["archer", "mage", "cannon"]:
		var meta_lv := 1
		if pd:
			meta_lv = int(pd.max_unlocked_level)
		if not GameData.is_unit_open(cat, meta_lv):
			return "locked"

	## 2) Sequential: предыдущий в колонке не куплен.
	var prev := GameData.forge_previous_in_category(id)
	if not prev.is_empty():
		var prev_owned := false
		if pd and pd.has_method("forge_is_owned"):
			prev_owned = bool(pd.forge_is_owned(prev))
		elif pd and pd.has_method("forge_rank"):
			prev_owned = int(pd.forge_rank(prev)) >= 1
		if not prev_owned:
			return "locked"

	return "available"


func _apply_slot_visual(id: String) -> void:
	## 3 состояния:
	## 1) locked     → *_locked.png      (недоступна ни для чего)
	## 2) available  → *_available.png + b&w shader (можно купить)
	## 3) purchased  → *_available.png цветная (куплена)
	if not _slots.has(id):
		return
	var slot: Dictionary = _slots[id]
	var icon: TextureRect = slot["icon"]
	var glow: TextureRect = slot["glow"]
	var cost_label: Label = slot["cost"]

	var state := _slot_state(id)
	var pd := _pd()
	var cost := 0
	if pd and pd.has_method("forge_next_cost"):
		cost = int(pd.forge_next_cost(id))

	var cost_row: Control = slot.get("cost_row", cost_label) as Control
	var cost_gem: TextureRect = slot.get("cost_gem", null) as TextureRect

	match state:
		"locked":
			icon.texture = _load_first_tex(_icon_paths(id, true))
			icon.material = null
			cost_label.text = ""
			if cost_row:
				cost_row.visible = false
		"available":
			icon.texture = _load_first_tex(_icon_paths(id, false))
			icon.material = _bw_mat
			cost_label.text = str(cost) if cost > 0 else ""
			if cost_row:
				cost_row.visible = cost > 0
			if cost_gem:
				cost_gem.visible = cost > 0
		"purchased":
			icon.texture = _load_first_tex(_icon_paths(id, false))
			icon.material = null
			cost_label.text = ""
			if cost_row:
				cost_row.visible = false
		_:
			icon.texture = _load_first_tex(_icon_paths(id, true))
			icon.material = null
			cost_label.text = ""
			if cost_row:
				cost_row.visible = false

	glow.visible = (_selected_id == id)
	_layout_slot_1to1(slot["root"] as Control, icon, glow, cost_row if cost_row else cost_label)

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
	if upgrade_btn_gem:
		upgrade_btn_gem.visible = false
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
		if upgrade_btn_gem:
			upgrade_btn_gem.visible = false
	elif not unlocked:
		upgrade_btn.disabled = true
		upgrade_btn.material = _bw_mat
		if upgrade_btn_label:
			upgrade_btn_label.text = "Locked"
		if upgrade_btn_gem:
			upgrade_btn_gem.visible = false
	elif not can:
		upgrade_btn.disabled = true
		upgrade_btn.material = _bw_mat
		_set_upgrade_btn_cost(cost, true)
	else:
		upgrade_btn.disabled = false
		upgrade_btn.material = null
		_set_upgrade_btn_cost(cost, cost > 0)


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
