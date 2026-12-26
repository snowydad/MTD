extends Control

const BATTLE_SCENE := "res://src/scenes/main.tscn"
const OPTIONS_SCENE := "res://src/scenes/ui/options.tscn"
const FORGE_SCENE := "res://src/scenes/ui/forge.tscn"
const COLLECTION_SCENE := "res://src/scenes/ui/collection.tscn"
const SHOP_SCENE := "res://src/scenes/ui/shop.tscn"

const LEVEL_BTN_SIZE := Vector2(140, 140)
const LEVEL_GAP := 20
const STAR_TEX_PATH := "res://assets/sprites/ui/star.png"
const STAR_ICON_SIZE := Vector2(28, 28)

## Порог долистывания: доля ширины страницы (0.2 = 20%).
const SNAP_RATIO := 0.22
## Скорость «резкого» свайпа (px/sec) — листает страницу.
const FLICK_VELOCITY := 900.0
## Длительность анимации snap (сек).
const SNAP_TIME := 0.28

@onready var levels_scroll: ScrollContainer = $Safe/VBox/LevelsScroll
@onready var levels_row: HBoxContainer = $Safe/VBox/LevelsScroll/LevelsRow
@onready var btn_battle: Button = $Safe/VBox/BtnBattle
@onready var btn_forge: Button = $Safe/VBox/BottomBar/BtnForge
@onready var btn_collection: Button = $Safe/VBox/BottomBar/BtnCollection
@onready var btn_shop: Button = $Safe/VBox/BottomBar/BtnShop
@onready var btn_options: Button = $Safe/VBox/BottomBar/BtnOptions
@onready var title_label: Label = $Safe/VBox/TopRow/Title
@onready var gold_label: Label = $Safe/VBox/TopRow/GoldLabel
@onready var gem_display: Node2D = $Gem2

var _dragging := false
var _drag_moved := false
var _drag_start_x := 0.0
var _drag_last_x := 0.0
var _drag_last_t_ms := 0
var _velocity_x := 0.0
var _scroll_at_drag_start := 0
var _page_index := 0
var _page_count := 0
var _page_width := 0.0
var _snap_tween: Tween = null
var _page_ids: Array = []  ## chapter id на каждую страницу


func _ready() -> void:
	btn_battle.pressed.connect(_on_battle)
	btn_forge.pressed.connect(func(): get_tree().change_scene_to_file(FORGE_SCENE))
	btn_collection.pressed.connect(func(): get_tree().change_scene_to_file(COLLECTION_SCENE))
	btn_shop.pressed.connect(func(): get_tree().change_scene_to_file(SHOP_SCENE))
	btn_options.pressed.connect(func(): get_tree().change_scene_to_file(OPTIONS_SCENE))
	ProgressData.gold_changed.connect(func(v): gold_label.text = str(v))
	if ProgressData.has_signal("gems_changed"):
		ProgressData.gems_changed.connect(_on_gems_changed)
	ProgressData.progress_changed.connect(_rebuild_levels)
	gold_label.text = str(ProgressData.gold)
	_refresh_gems_label()
	_setup_scroll()
	_rebuild_levels()
	call_deferred("_scroll_to_selected")


func _setup_scroll() -> void:
	if levels_scroll == null:
		return
	levels_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	levels_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	## Свой пейджинг вместо дефолтного скролла.
	levels_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	if not levels_scroll.gui_input.is_connected(_on_scroll_gui_input):
		levels_scroll.gui_input.connect(_on_scroll_gui_input)
	if not levels_scroll.resized.is_connected(_on_scroll_resized):
		levels_scroll.resized.connect(_on_scroll_resized)


func _on_scroll_resized() -> void:
	_refresh_page_width()
	_apply_page_widths()
	_snap_to_page(_page_index, false)


func _refresh_page_width() -> void:
	if levels_scroll == null:
		_page_width = 1.0
		return
	_page_width = maxf(levels_scroll.size.x, 1.0)


func _apply_page_widths() -> void:
	if levels_row == null:
		return
	_refresh_page_width()
	for c in levels_row.get_children():
		var page := c as Control
		if page == null:
			continue
		page.custom_minimum_size.x = _page_width
		page.size.x = _page_width


func _on_scroll_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_drag(mb.position.x)
			else:
				_end_drag()
			levels_scroll.accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_drag_to(mm.position.x)
		levels_scroll.accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_begin_drag(st.position.x)
		else:
			_end_drag()
		levels_scroll.accept_event()
	elif event is InputEventScreenDrag and _dragging:
		var sd := event as InputEventScreenDrag
		_drag_to(sd.position.x)
		levels_scroll.accept_event()


func _begin_drag(x: float) -> void:
	_kill_snap_tween()
	_dragging = true
	_drag_moved = false
	_drag_start_x = x
	_drag_last_x = x
	_drag_last_t_ms = Time.get_ticks_msec()
	_velocity_x = 0.0
	_scroll_at_drag_start = levels_scroll.scroll_horizontal if levels_scroll else 0


func _drag_to(x: float) -> void:
	if levels_scroll == null:
		return
	var now := Time.get_ticks_msec()
	var dt_ms := maxi(now - _drag_last_t_ms, 1)
	var dx := x - _drag_last_x
	## px/sec, направление: палец вправо → контент вправо → scroll уменьшается
	_velocity_x = (-dx) / (float(dt_ms) / 1000.0)
	_drag_last_x = x
	_drag_last_t_ms = now

	var total_dx := x - _drag_start_x
	if absf(total_dx) > 8.0:
		_drag_moved = true

	var target := _scroll_at_drag_start - int(total_dx)
	var max_scroll := _max_scroll()
	levels_scroll.scroll_horizontal = clampi(target, 0, max_scroll)


func _end_drag() -> void:
	if not _dragging:
		return
	_dragging = false
	if levels_scroll == null or _page_count <= 0:
		## Даже без страниц сбрасываем флаг, иначе клики по уровням навсегда блокируются.
		call_deferred("_reset_drag_moved")
		return

	var page_w := maxf(_page_width, 1.0)
	var cur := float(levels_scroll.scroll_horizontal)
	var base := float(_page_index) * page_w
	var delta := cur - base

	var target_page := _page_index
	## Резкий свайп
	if absf(_velocity_x) >= FLICK_VELOCITY:
		if _velocity_x > 0.0:
			target_page = _page_index + 1
		else:
			target_page = _page_index - 1
	## Дотянули дальше порога
	elif absf(delta) >= page_w * SNAP_RATIO:
		if delta > 0.0:
			target_page = _page_index + 1
		else:
			target_page = _page_index - 1
	## иначе остаёмся на текущей

	target_page = clampi(target_page, 0, maxi(_page_count - 1, 0))
	_snap_to_page(target_page, true)
	## _drag_moved блокирует _select на release свайпа; со следующего кадра клики снова работают.
	call_deferred("_reset_drag_moved")


func _reset_drag_moved() -> void:
	_drag_moved = false


func _max_scroll() -> int:
	if levels_scroll == null:
		return 0
	var content_w := 0.0
	if levels_row:
		content_w = levels_row.get_combined_minimum_size().x
	return maxi(0, int(content_w - levels_scroll.size.x))


func _kill_snap_tween() -> void:
	if _snap_tween != null and is_instance_valid(_snap_tween):
		_snap_tween.kill()
	_snap_tween = null


func _snap_to_page(page: int, animate: bool) -> void:
	if levels_scroll == null or _page_count <= 0:
		return
	_page_index = clampi(page, 0, _page_count - 1)
	_refresh_page_width()
	var target := int(round(float(_page_index) * _page_width))
	target = clampi(target, 0, _max_scroll())

	_kill_snap_tween()
	if not animate or SNAP_TIME <= 0.0:
		levels_scroll.scroll_horizontal = target
		return

	_snap_tween = create_tween()
	_snap_tween.set_trans(Tween.TRANS_CUBIC)
	_snap_tween.set_ease(Tween.EASE_OUT)
	_snap_tween.tween_property(levels_scroll, "scroll_horizontal", target, SNAP_TIME)


func _on_gems_changed(v: int) -> void:
	_set_gem_label_text(str(v))


func _refresh_gems_label() -> void:
	_set_gem_label_text(str(ProgressData.gems))


func _set_gem_label_text(t: String) -> void:
	if gem_display == null:
		return
	var lbl := gem_display.get_node_or_null("Label") as Label
	if lbl:
		lbl.text = t


func _rebuild_levels() -> void:
	for c in levels_row.get_children():
		c.queue_free()

	_page_ids = []
	_refresh_page_width()

	var chapters: Array = WaveData.all_chapter_ids()
	if chapters.is_empty():
		## Один набор без разбиения по файлам — всё на одной странице.
		chapters = [1]

	for ch in chapters:
		var page := _make_chapter_page(int(ch))
		levels_row.add_child(page)
		_page_ids.append(int(ch))

	_page_count = _page_ids.size()
	_apply_page_widths()

	## Индекс страницы по выбранному уровню.
	var sel_ch := WaveData.chapter_for_level(ProgressData.selected_level)
	_page_index = 0
	for i in range(_page_ids.size()):
		if int(_page_ids[i]) == sel_ch:
			_page_index = i
			break

	btn_battle.text = "To Battle!  (Lv %d)" % ProgressData.selected_level


func _make_chapter_page(chapter_id: int) -> Control:
	var page := MarginContainer.new()
	page.custom_minimum_size = Vector2(_page_width, LEVEL_BTN_SIZE.y + 80)
	page.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var chapter_box := VBoxContainer.new()
	chapter_box.alignment = BoxContainer.ALIGNMENT_CENTER
	chapter_box.add_theme_constant_override("separation", 12)
	page.add_child(chapter_box)

	var ch_title := Label.new()
	ch_title.text = "Глава %d" % chapter_id
	ch_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ch_title.add_theme_font_size_override("font_size", 36)
	ch_title.add_theme_color_override("font_color", Color(0.85, 0.88, 0.95))
	chapter_box.add_child(ch_title)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", LEVEL_GAP)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var ids: Array = WaveData.levels_in_chapter(chapter_id)
	if ids.is_empty() and chapter_id == 1:
		## Fallback: плоский список 1..max
		var n := ProgressData.max_level_available()
		for i in range(1, n + 1):
			ids.append(i)
	for lid in ids:
		row.add_child(_make_level_button(int(lid)))
	chapter_box.add_child(row)
	return page


func _make_level_button(level_id: int) -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(LEVEL_BTN_SIZE.x, LEVEL_BTN_SIZE.y + 28)
	box.add_theme_constant_override("separation", 2)

	var b := Button.new()
	b.custom_minimum_size = LEVEL_BTN_SIZE
	b.text = str(level_id)
	b.add_theme_font_size_override("font_size", 42)
	var unlocked := ProgressData.is_unlocked(level_id)
	b.disabled = not unlocked
	if not unlocked:
		b.modulate = Color(0.45, 0.45, 0.5)
	else:
		b.modulate = Color(0.35, 0.75, 1.0)
	if unlocked and level_id == ProgressData.selected_level:
		b.add_theme_stylebox_override("normal", _selected_style())
	b.pressed.connect(func(): _select(level_id))
	box.add_child(b)

	var stars := 0
	if ProgressData.has_method("get_level_stars"):
		stars = int(ProgressData.get_level_stars(level_id))
	box.add_child(_make_stars_row(stars, unlocked))
	return box


func _make_stars_row(stars: int, show_empty: bool) -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 4)
	var tex: Texture2D = null
	if ResourceLoader.exists(STAR_TEX_PATH):
		tex = load(STAR_TEX_PATH) as Texture2D
	var count := 3 if (stars > 0 or show_empty) else 0
	for i in range(count):
		var icon := TextureRect.new()
		icon.custom_minimum_size = STAR_ICON_SIZE
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if tex:
			icon.texture = tex
			## Пустые слоты — приглушённая звезда.
			if i >= stars:
				icon.modulate = Color(0.35, 0.35, 0.4, 0.85)
			else:
				icon.modulate = Color(1, 1, 1, 1)
		else:
			## Fallback, если star.png ещё не в проекте.
			var lb := Label.new()
			lb.text = "★" if i < stars else "☆"
			lb.add_theme_font_size_override("font_size", 22)
			lb.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2) if i < stars else Color(0.5, 0.5, 0.55))
			row.add_child(lb)
			continue
		row.add_child(icon)
	return row


func _selected_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.2, 0.45, 0.75)
	s.set_border_width_all(6)
	s.border_color = Color(1.0, 0.85, 0.2)
	s.set_corner_radius_all(12)
	return s


func _select(level_id: int) -> void:
	if _drag_moved:
		return
	ProgressData.select_level(level_id)
	_rebuild_levels()
	call_deferred("_scroll_to_selected")


func _scroll_to_selected() -> void:
	_refresh_page_width()
	_apply_page_widths()
	var sel_ch := WaveData.chapter_for_level(ProgressData.selected_level)
	var idx := 0
	for i in range(_page_ids.size()):
		if int(_page_ids[i]) == sel_ch:
			idx = i
			break
	_snap_to_page(idx, false)


func _on_battle() -> void:
	var lv := ProgressData.selected_level
	if not ProgressData.is_unlocked(lv):
		return
	WaveData.set_level(lv)
	get_tree().change_scene_to_file(BATTLE_SCENE)
