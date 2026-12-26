extends Node2D

func _progress() -> Node:
	return get_node_or_null("/root/ProgressData")


## Main — юниты, формация, общий заряд, HP башни, мерж ×3.

@onready var wave_label: Label = $UI/HUD/TopBar/WaveLabel
@onready var gold_label: Label = $UI/HUD/GoldLabel
@onready var btn_archer: Button = $UI/HUD/BottomBar/BtnArcher
@onready var btn_mage: Button = $UI/HUD/BottomBar/BtnMage
@onready var btn_cannon: Button = $UI/HUD/BottomBar/BtnCannon
@onready var tower_hp_bar: ProgressBar = $UI/HUD/TowerHP
var tower_hp_label: Label = null
@onready var perk_panel: HBoxContainer = $UI/HUD/PerkPanel
@onready var btn_perk_range: Button = $UI/HUD/PerkPanel/BtnPerkRange
@onready var btn_perk_speed: Button = $UI/HUD/PerkPanel/BtnPerkSpeed
@onready var btn_perk_damage: Button = $UI/HUD/PerkPanel/BtnPerkDamage
@onready var units_root: Node2D = $World/Units
@onready var wall: Sprite2D = $World/Wall
@onready var wave_manager: WaveManager = $World/WaveManager

const ARCHER_SCENE := preload("res://src/scenes/units/archer.tscn")
const MAGE_SCENE := preload("res://src/scenes/units/mage.tscn")
const MORTAR_SCENE := preload("res://src/scenes/units/mortar.tscn")

var units: Array[Unit] = []

@export_group("Formation")
@export var wall_y: float = 1960.0
## Игровое поле по X для мобов (кламп зигзага / отскока / спавна).
@export var field_x_min: float = 35.0
@export var field_x_max: float = 1090.0
@export var slot_spacing: float = 120.0
@export var max_units: int = 9

@export_group("Charge")
@export var fill_rate: float = 1.0
## Цены юнитов — assets/data/economy.tsv (unit_cost_*)
var cost_base_archer: int = 6
var cost_base_mage: int = 8
var cost_base_mortar: int = 10
var cost_step: int = 6

@export_group("Tower")
@export var tower_max_hp: float = 100.0

@export_group("Merge")
@export var merge_delay: float = 1.0
@export var merge_converge_time: float = 0.4

var charge: float = 0.0 # legacy helper; основной прогресс хранится отдельно для каждого типа
var unit_progress: Dictionary = {
	Unit.UnitType.ARCHER: 0.0,
	Unit.UnitType.MAGE: 0.0,
	Unit.UnitType.CANNON: 0.0
}
## Покупки по типам — своя прогрессия цены у каждого.
var bought_archer: int = 0
var bought_mage: int = 0
var bought_cannon: int = 0
var tower_hp: float = 100.0
var gold: int = 0
var _level_id: int = 1
var _victory_panel: Control = null
var _victory_label: Label = null
var _game_over_panel: Control = null
var _game_over: bool = false
var _game_over_gold_saved: bool = false
var _pause_panel: Control = null
var _paused: bool = false
var _merges_in_flight: int = 0
var _perk_panel_open: bool = false
var _time_scale_before_perk: float = 1.0
## Предстартовый бустер: оплата мета-золотом (ProgressData), ladder perk_cost в бою не трогаем.
var _prestart_perk: bool = false

## Перки: 3 из 7, оплата с gold. Цена: base, base+step… после покупки/skip.
var perk_cost: int = 50
var perk_cost_step: int = 5
var perk_bonus: float = 0.10
var perk_damage: float = 1.0
var perk_range: float = 1.0
var perk_speed: float = 1.0
var perk_accuracy: float = 1.0
var perk_gold: float = 1.0
## fill_rate и tower_max_hp растут на месте (export-базы * накопленные множители)
var _energy_mult: float = 1.0
var _base_fill_rate: float = 1.0
var _base_tower_max_hp: float = 100.0
## HP-перк: +N к max и текущему HP; в пуле только при HP < порога
@export_group("Perks")
## Замедление игры при открытой панели перков (1 = норма, 0.25 = x4 slow).
@export var perk_slowdown: float = 0.25
@export var hp_perk_amount: float = 10.0
@export var hp_perk_hp_threshold: float = 90.0
@export var hp_perk_chance: float = 0.5
## Текущие 3 предложения на панели
var _perk_offers: Array[String] = []
## Крестик «пропустить перк» (под панелью, через 1с реального времени).
var _btn_perk_skip: Button = null
var _perk_skip_gen: int = 0
@export var perk_skip_delay: float = 1.0
const PERK_POOL_BASE: Array[String] = [
	"range", "damage", "speed", "accuracy", "energy", "gold",
]


func _ready() -> void:
	# Main ALWAYS — UI/input; World PAUSABLE — стоп мобов/юнитов/снарядов
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("game_main")
	# Логическая и визуальная линия стены берутся из одного значения Inspector.
	#wall.position.y = wall_y
	print("MTD Prototype started")
	print("Viewport size: ", get_viewport().get_visible_rect().size)

	GameData.reload()
	# Уровень выбран на метакарте (WaveData.set_level уже мог быть вызван)
	var pd := _progress()
	if WaveData.current_level() < 1 and pd != null:
		WaveData.set_level(int(pd.selected_level))
	_level_id = maxi(WaveData.current_level(), 1)
	WaveData.set_level(_level_id)
	perk_cost = GameData.perk_cost_base()
	perk_cost_step = GameData.perk_cost_step()
	perk_bonus = GameData.perk_bonus()
	cost_step = GameData.unit_cost_step()
	cost_base_archer = GameData.unit_cost_base("archer")
	cost_base_mage = GameData.unit_cost_base("mage")
	cost_base_mortar = GameData.unit_cost_base("mortar")
	_base_fill_rate = fill_rate
	_base_tower_max_hp = tower_max_hp

	tower_hp = tower_max_hp
	_ensure_hp_label()
	_setup_hp_bar()
	_update_hp_bar()
	_update_gold_label()
	_ensure_victory_panel()
	_ensure_game_over_panel()
	_ensure_pause_panel()
	_ensure_pause_button()
	# Явно паузабельны: иначе при ALWAYS на предке не стопорятся
	var world := get_node_or_null("World")
	if world:
		world.process_mode = Node.PROCESS_MODE_PAUSABLE
	perk_panel.visible = false

	btn_archer.pressed.connect(_on_spawn_pressed.bind(Unit.UnitType.ARCHER))
	btn_mage.pressed.connect(_on_spawn_pressed.bind(Unit.UnitType.MAGE))
	btn_cannon.pressed.connect(_on_spawn_pressed.bind(Unit.UnitType.CANNON))

	btn_perk_range.pressed.connect(_on_perk_slot.bind(0))
	btn_perk_speed.pressed.connect(_on_perk_slot.bind(1))
	btn_perk_damage.pressed.connect(_on_perk_slot.bind(2))
	_ensure_perk_skip_button()

	if wave_manager:
		wave_manager.field_x_min = field_x_min
		wave_manager.field_x_max = field_x_max
		wave_manager.wave_started.connect(_on_wave_started)
		wave_manager.wave_spawn_complete.connect(_on_wave_spawn_complete)
		wave_manager.wave_cleared.connect(_on_wave_cleared)
		wave_manager.all_waves_complete.connect(_on_all_waves_complete)
		## Сначала предстартовый бустер (если хватает мета-золота), потом волны.
		call_deferred("_try_prestart_perk_or_start")

	_update_buttons()
	var enemies_root := $World/Enemies
	enemies_root.child_entered_tree.connect(_on_enemy_spawned_for_damage)


func _process(delta: float) -> void:
	if _game_over or _paused:
		return

	# Каждый открытый тип юнита накапливает прогресс до собственной цены.
	for t in [Unit.UnitType.ARCHER, Unit.UnitType.MAGE, Unit.UnitType.CANNON]:
		if not _is_unit_open(t):
			continue
		var cap := float(_cost_for(t))
		unit_progress[t] = minf(float(unit_progress[t]) + fill_rate * delta, cap)
	_update_buttons()


# ─── HP ───────────────────────────────────────────────────────────────────────


func _ensure_hp_label() -> void:
	## Лейбл абсолютного HP — из сцены или создаём в рантайме.
	tower_hp_label = get_node_or_null("UI/HUD/TowerHPLabel") as Label
	if tower_hp_label != null:
		return
	var hud := get_node_or_null("UI/HUD") as Control
	if hud == null or tower_hp_bar == null:
		return
	var lb := Label.new()
	lb.name = "TowerHPLabel"
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.add_theme_font_size_override("font_size", 28)
	lb.add_theme_color_override("font_outline_color", Color.BLACK)
	lb.add_theme_constant_override("outline_size", 5)
	hud.add_child(lb)
	# Повторяем якоря/отступы полоски HP
	lb.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	lb.offset_left = tower_hp_bar.offset_left
	lb.offset_right = tower_hp_bar.offset_right
	lb.offset_top = tower_hp_bar.offset_top
	lb.offset_bottom = tower_hp_bar.offset_bottom
	tower_hp_label = lb


func _setup_hp_bar() -> void:
	tower_hp_bar.min_value = 0.0
	tower_hp_bar.max_value = tower_max_hp
	tower_hp_bar.value = tower_hp
	tower_hp_bar.show_percentage = false


func _update_hp_bar() -> void:
	tower_hp_bar.max_value = tower_max_hp
	tower_hp_bar.value = clampf(tower_hp, 0.0, tower_max_hp)
	if tower_hp_label:
		tower_hp_label.text = "%d / %d" % [int(round(tower_hp)), int(round(tower_max_hp))]

	var ratio := tower_hp / tower_max_hp if tower_max_hp > 0.0 else 0.0
	var fill_style := StyleBoxFlat.new()
	fill_style.bg_color = Color(0.2, 0.85, 0.3) if ratio > 0.5 \
		else (Color(0.95, 0.75, 0.15) if ratio > 0.25 else Color(0.9, 0.2, 0.2))
	fill_style.set_corner_radius_all(6)
	tower_hp_bar.add_theme_stylebox_override("fill", fill_style)

	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.08, 0.08, 0.08, 1.0)
	bg_style.set_corner_radius_all(6)
	tower_hp_bar.add_theme_stylebox_override("background", bg_style)


func _on_enemy_reached_wall(enemy: Node2D) -> void:
	## Моб дошёл до линии атаки — урон наносится по wall_hit, не здесь.
	pass


func _on_enemy_wall_hit(enemy: Enemy, dmg: float) -> void:
	if _game_over or enemy == null:
		return
	tower_hp = maxf(tower_hp - dmg, 0.0)
	_update_hp_bar()
	print("Стена получила ", dmg, " урона. HP: ", tower_hp, "/", tower_max_hp)
	if tower_hp <= 0.0:
		_on_tower_destroyed()


func _on_tower_destroyed() -> void:
	_game_over = true
	print("=== GAME OVER: стена разрушена ===")
	if wave_manager:
		wave_manager.stop()
	btn_archer.disabled = true
	btn_mage.disabled = true
	btn_cannon.disabled = true
	wave_label.text = "GAME OVER"
	_show_game_over()


func _on_enemy_spawned_for_damage(node: Node) -> void:
	var e := node as Enemy
	if e == null:
		return
	if not e.reached_wall.is_connected(_on_enemy_reached_wall):
		e.reached_wall.connect(_on_enemy_reached_wall)
	if e.has_signal("wall_hit") and not e.wall_hit.is_connected(_on_enemy_wall_hit):
		e.wall_hit.connect(_on_enemy_wall_hit)
	if not e.died.is_connected(_on_enemy_died):
		e.died.connect(_on_enemy_died)


func _on_enemy_died(enemy: Enemy) -> void:
	if _game_over or enemy == null:
		return
	gold += int(round(float(enemy.gold_reward) * perk_gold))
	_update_gold_label()
	_try_show_perks()


func _update_gold_label() -> void:
	if gold_label:
		gold_label.text = str(gold)


func get_perk_multipliers() -> Dictionary:
	return {
		"damage": perk_damage,
		"range": perk_range,
		"speed": perk_speed,
		"accuracy": perk_accuracy,
	}


func _perk_title(kind: String) -> String:
	match kind:
		"range":
			return "Дальность"
		"damage":
			return "Сила"
		"speed":
			return "Скорость"
		"accuracy":
			return "Точность"
		"hp":
			return "Здоровье"
		"energy":
			return "Энергия"
		"gold":
			return "Золото"
	return kind


func _roll_perk_offers() -> void:
	var pool: Array[String] = PERK_POOL_BASE.duplicate()
	# HP: только если текущий HP < 90, с шансом 50%
	if tower_hp < hp_perk_hp_threshold and randf() < hp_perk_chance:
		pool.append("hp")
	pool.shuffle()
	_perk_offers = [pool[0], pool[1], pool[2]]


func _apply_perk_labels() -> void:
	var pct := int(round(perk_bonus * 100.0))
	var btns: Array[Button] = [btn_perk_range, btn_perk_speed, btn_perk_damage]
	for i in range(3):
		var kind := _perk_offers[i] if i < _perk_offers.size() else "range"
		if kind == "hp":
			btns[i].text = "%s\n+%d\n%d" % [_perk_title(kind), int(hp_perk_amount), perk_cost]
		else:
			btns[i].text = "%s\n+%d%%\n%d" % [_perk_title(kind), pct, perk_cost]


func _try_prestart_perk_or_start() -> void:
	## Перед стартом волн: если мета-золота хватает на perk_cost — выбор бустера.
	## Покупка списывает ProgressData.gold; ladder боевого perk_cost не меняется.
	var pd := _progress()
	var meta_gold := int(pd.gold) if pd != null else 0
	if meta_gold < perk_cost:
		print("Prestart perk: skip (meta_gold=", meta_gold, " < cost=", perk_cost, ")")
		_start_waves()
		return
	_prestart_perk = true
	_roll_perk_offers()
	_apply_perk_labels()
	_perk_panel_open = true
	perk_panel.visible = true
	_time_scale_before_perk = Engine.time_scale
	Engine.time_scale = maxf(perk_slowdown, 0.05)
	print("Prestart perk panel: meta_gold=", meta_gold, " cost=", perk_cost)
	_schedule_perk_skip_button()


func _start_waves() -> void:
	if wave_manager:
		wave_manager.start_sequence()


func _try_show_perks() -> void:
	## После килла, если battle gold >= текущей цены перка.
	if _game_over or _perk_panel_open or _prestart_perk:
		return
	if gold < perk_cost:
		return
	_roll_perk_offers()
	_apply_perk_labels()
	_perk_panel_open = true
	perk_panel.visible = true
	_time_scale_before_perk = Engine.time_scale
	Engine.time_scale = maxf(perk_slowdown, 0.05)
	print("Perk panel: gold=", gold, " cost=", perk_cost)
	_schedule_perk_skip_button()


func _on_perk_slot(slot: int) -> void:
	if slot < 0 or slot >= _perk_offers.size():
		_hide_perks()
		if _prestart_perk:
			_finish_prestart_perk()
		return
	_on_perk_chosen(_perk_offers[slot])


func _on_perk_chosen(kind: String) -> void:
	if _prestart_perk:
		_on_prestart_perk_chosen(kind)
		return
	if gold < perk_cost:
		_hide_perks()
		return
	gold -= perk_cost
	_update_gold_label()

	_apply_perk_effect(kind)

	perk_cost += perk_cost_step
	print("PERK ", kind, " cost_next=", perk_cost,
		" dmg=", perk_damage, " range=", perk_range, " spd=", perk_speed,
		" acc=", perk_accuracy, " gold=", gold, " energy=", fill_rate, " hp_max=", tower_max_hp)
	_refresh_all_unit_stats()
	_hide_perks()


func _on_prestart_perk_chosen(kind: String) -> void:
	var pd := _progress()
	var meta_gold := int(pd.gold) if pd != null else 0
	if meta_gold < perk_cost:
		print("Prestart perk: not enough meta gold (", meta_gold, ")")
		_hide_perks()
		_finish_prestart_perk()
		return
	if pd != null:
		pd.add_gold(-perk_cost)
	## Боевой ladder не трогаем — стоимость перков в уровне как была.
	_apply_perk_effect(kind)
	print("PRESTART PERK ", kind, " meta_spent=", perk_cost,
		" meta_left=", (pd.gold if pd else -1),
		" battle_perk_cost stays=", perk_cost,
		" dmg=", perk_damage, " range=", perk_range, " spd=", perk_speed)
	_refresh_all_unit_stats()
	_hide_perks()
	_finish_prestart_perk()


func _apply_perk_effect(kind: String) -> void:
	var b := 1.0 + perk_bonus
	match kind:
		"range":
			perk_range *= b
		"speed":
			perk_speed *= b
		"damage":
			perk_damage *= b
		"accuracy":
			perk_accuracy *= b
		"hp":
			# +10 только к текущему HP, потолок не меняется (80/100 → 90/100)
			var old_hp := tower_hp
			tower_hp = clampf(tower_hp + hp_perk_amount, 0.0, tower_max_hp)
			_update_hp_bar()
			print("HP perk: ", old_hp, "/", tower_max_hp, " → ", tower_hp, "/", tower_max_hp, " (+", hp_perk_amount, ")")
		"energy":
			_energy_mult *= b
			fill_rate = _base_fill_rate * _energy_mult
			print("Energy boost: fill_rate=", fill_rate, " (x", _energy_mult, ")")
		"gold":
			perk_gold *= b


func _finish_prestart_perk() -> void:
	_prestart_perk = false
	_start_waves()


func _hide_perks() -> void:
	_perk_panel_open = false
	perk_panel.visible = false
	_perk_offers.clear()
	_perk_skip_gen += 1
	if _btn_perk_skip != null:
		_btn_perk_skip.visible = false
	Engine.time_scale = _time_scale_before_perk if _time_scale_before_perk > 0.0 else 1.0


func _ensure_perk_skip_button() -> void:
	if _btn_perk_skip != null and is_instance_valid(_btn_perk_skip):
		return
	var hud := get_node_or_null("UI/HUD") as Control
	if hud == null:
		return
	var btn := Button.new()
	btn.name = "BtnPerkSkip"
	btn.text = "✕"
	btn.visible = false
	btn.custom_minimum_size = Vector2(96, 96)
	btn.add_theme_font_size_override("font_size", 52)
	btn.set_anchors_preset(Control.PRESET_CENTER)
	# Под панелью перков (панель ~ offset_bottom 100 от центра)
	btn.offset_left = -48.0
	btn.offset_right = 48.0
	btn.offset_top = 130.0
	btn.offset_bottom = 226.0
	btn.pressed.connect(_on_perk_skip)
	hud.add_child(btn)
	_btn_perk_skip = btn


func _schedule_perk_skip_button() -> void:
	_ensure_perk_skip_button()
	if _btn_perk_skip != null:
		_btn_perk_skip.visible = false
	_perk_skip_gen += 1
	var gen := _perk_skip_gen
	# 1с реального времени (ignore_time_scale), даже при slow-mo перков
	var t := get_tree().create_timer(perk_skip_delay, true, true)
	await t.timeout
	if gen != _perk_skip_gen:
		return
	if not _perk_panel_open or _game_over:
		return
	if _btn_perk_skip != null:
		_btn_perk_skip.visible = true


func _on_perk_skip() -> void:
	## Пропуск: gold не тратим. В бою цена следующей ступени += step; на предстарте ladder не трогаем.
	if not _perk_panel_open:
		return
	if _prestart_perk:
		print("PRESTART PERK skipped; meta gold kept; battle_perk_cost stays=", perk_cost)
		_hide_perks()
		_finish_prestart_perk()
		return
	print("PERK skipped; gold kept=", gold, " cost was ", perk_cost, " → ", perk_cost + perk_cost_step)
	perk_cost += perk_cost_step
	_hide_perks()


func _refresh_all_unit_stats() -> void:
	for u in units:
		if is_instance_valid(u):
			u._apply_stats()


func _on_wave_spawn_complete(wave_index: int) -> void:
	print("UI: spawn complete wave ", wave_index + 1)


func _on_wave_cleared(wave_index: int) -> void:
	print("UI: cleared wave ", wave_index + 1)


func _on_wave_started(wave_index: int, wave_name: String) -> void:
	var total := WaveData.wave_count()
	wave_label.text = "Ур.%d  %s / %d" % [_level_id, wave_name, total]
	print("UI: ", wave_label.text)


func _on_all_waves_complete() -> void:
	## Оставшееся HP стены → золото
	var hp_bonus := int(round(tower_hp))
	if hp_bonus > 0:
		gold += hp_bonus
		_update_gold_label()
	var max_hp := maxf(tower_max_hp, 1.0)
	var wall_pct := clampf(tower_hp / max_hp * 100.0, 0.0, 100.0)
	var result: Dictionary = {}
	var pd := _progress()
	if pd != null and pd.has_method("apply_level_result"):
		result = pd.apply_level_result(_level_id, wall_pct)
	print("=== LEVEL ", _level_id, " COMPLETE  gold=", gold, " (+", hp_bonus, " HP) stars=", result.get("stars", 0), " gems+", result.get("gems_gained", 0), " ===")
	wave_label.text = "Ур.%d — победа" % _level_id
	_show_victory(hp_bonus, result)


func _ensure_victory_panel() -> void:
	if _victory_panel != null and is_instance_valid(_victory_panel):
		return
	var hud := get_node_or_null("UI/HUD") as Control
	if hud == null:
		return
	var panel := PanelContainer.new()
	panel.name = "VictoryPanel"
	panel.visible = false
	panel.z_index = 100
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -280
	panel.offset_right = 280
	panel.offset_top = -160
	panel.offset_bottom = 160
	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 24)
	panel.add_child(vbox)
	var lb := Label.new()
	lb.name = "VictoryLabel"
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.add_theme_font_size_override("font_size", 42)
	lb.text = "Победа!"
	vbox.add_child(lb)
	var btn := Button.new()
	btn.name = "VictoryOk"
	btn.text = "OK"
	btn.custom_minimum_size = Vector2(200, 72)
	btn.add_theme_font_size_override("font_size", 36)
	btn.pressed.connect(_on_victory_ok)
	vbox.add_child(btn)
	hud.add_child(panel)
	_victory_panel = panel
	_victory_label = lb


func _show_victory(hp_bonus: int = 0, result: Dictionary = {}) -> void:
	_ensure_victory_panel()
	_ensure_game_over_panel()
	_ensure_pause_panel()
	_ensure_pause_button()
	var world := get_node_or_null("World")
	if world:
		world.process_mode = Node.PROCESS_MODE_PAUSABLE
	if _victory_label:
		var stars := int(result.get("stars", 0))
		var gems_g := int(result.get("gems_gained", 0))
		var star_s := "★".repeat(stars) if stars > 0 else "—"
		var lines: PackedStringArray = PackedStringArray()
		lines.append("Уровень %d пройден!" % _level_id)
		lines.append("Звёзды: %s" % star_s)
		if gems_g > 0:
			lines.append("Гемы +%d" % gems_g)
		if hp_bonus > 0:
			lines.append("HP стены +%d золота" % hp_bonus)
		lines.append("Золото: %d" % gold)
		_victory_label.text = "\n".join(lines)
	if _victory_panel:
		_victory_panel.visible = true


func _on_victory_ok() -> void:
	if _victory_panel:
		_victory_panel.visible = false
	# Мета-прогресс: открыть следующий уровень, золото боя → мета
	var cleared := WaveData.current_level()
	var next_lv := mini(cleared + 1, WaveData.max_level())
	_progress().unlock_through(next_lv)
	_progress().add_gold(gold)
	print("Victory: unlocked through ", next_lv, " meta_gold=", _progress().gold)
	get_tree().change_scene_to_file("res://src/scenes/ui/meta_map.tscn")



func _ensure_game_over_panel() -> void:
	if _game_over_panel != null and is_instance_valid(_game_over_panel):
		return
	var hud := get_node_or_null("UI/HUD") as Control
	if hud == null:
		return
	var panel := PanelContainer.new()
	panel.name = "GameOverPanel"
	panel.visible = false
	panel.z_index = 100
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -300
	panel.offset_right = 300
	panel.offset_top = -200
	panel.offset_bottom = 200
	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 20)
	panel.add_child(vbox)
	var lb := Label.new()
	lb.name = "GameOverLabel"
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.add_theme_font_size_override("font_size", 42)
	lb.text = "Game Over"
	vbox.add_child(lb)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	vbox.add_child(row)
	var btn_restart := Button.new()
	btn_restart.text = "Restart"
	btn_restart.custom_minimum_size = Vector2(200, 72)
	btn_restart.add_theme_font_size_override("font_size", 32)
	btn_restart.pressed.connect(_on_game_over_restart)
	row.add_child(btn_restart)
	var btn_quit := Button.new()
	btn_quit.text = "Quit"
	btn_quit.custom_minimum_size = Vector2(200, 72)
	btn_quit.add_theme_font_size_override("font_size", 32)
	btn_quit.pressed.connect(_on_game_over_quit)
	row.add_child(btn_quit)
	hud.add_child(panel)
	_game_over_panel = panel


func _show_game_over() -> void:
	_ensure_game_over_panel()
	_ensure_pause_panel()
	_ensure_pause_button()
	# Явно паузабельны: иначе при ALWAYS на предке не стопорятся
	var world := get_node_or_null("World")
	if world:
		world.process_mode = Node.PROCESS_MODE_PAUSABLE
	if not _game_over_gold_saved:
		_game_over_gold_saved = true
		var pd := _progress()
		if pd:
			pd.add_gold(gold)
			print("GameOver: +", gold, " meta_gold=", pd.gold)
	if _game_over_panel:
		_game_over_panel.visible = true


func _on_game_over_restart() -> void:
	# Тот же уровень, золото уже ушло в мету
	WaveData.set_level(_level_id)
	get_tree().change_scene_to_file("res://src/scenes/main.tscn")


func _on_game_over_quit() -> void:
	get_tree().change_scene_to_file("res://src/scenes/ui/meta_map.tscn")



func _ensure_pause_button() -> void:
	var hud := get_node_or_null("UI/HUD") as Control
	if hud == null:
		return
	if hud.get_node_or_null("BtnPause") != null:
		return
	var btn := Button.new()
	btn.name = "BtnPause"
	btn.text = "II"
	btn.custom_minimum_size = Vector2(72, 72)
	btn.add_theme_font_size_override("font_size", 28)
	btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	btn.offset_left = -100
	btn.offset_top = 24
	btn.offset_right = -24
	btn.offset_bottom = 96
	btn.z_index = 50
	btn.process_mode = Node.PROCESS_MODE_ALWAYS
	btn.pressed.connect(_on_pause_pressed)
	hud.add_child(btn)


func _ensure_pause_panel() -> void:
	if _pause_panel != null and is_instance_valid(_pause_panel):
		return
	var hud := get_node_or_null("UI/HUD") as Control
	if hud == null:
		return
	var panel := PanelContainer.new()
	panel.name = "PausePanel"
	panel.visible = false
	panel.z_index = 120
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -280
	panel.offset_right = 280
	panel.offset_top = -180
	panel.offset_bottom = 180
	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 20)
	panel.add_child(vbox)
	var lb := Label.new()
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.add_theme_font_size_override("font_size", 42)
	lb.text = "Пауза"
	vbox.add_child(lb)
	var btn_cont := Button.new()
	btn_cont.text = "Продолжить"
	btn_cont.custom_minimum_size = Vector2(280, 72)
	btn_cont.add_theme_font_size_override("font_size", 32)
	btn_cont.pressed.connect(_on_pause_continue)
	vbox.add_child(btn_cont)
	var btn_quit := Button.new()
	btn_quit.text = "Выйти"
	btn_quit.custom_minimum_size = Vector2(280, 72)
	btn_quit.add_theme_font_size_override("font_size", 32)
	btn_quit.pressed.connect(_on_pause_quit)
	vbox.add_child(btn_quit)
	hud.add_child(panel)
	_pause_panel = panel


func _on_pause_pressed() -> void:
	if _game_over:
		return
	if _paused:
		_on_pause_continue()
	else:
		_set_paused(true)


func _set_tree_pausable(node: Node) -> void:
	node.process_mode = Node.PROCESS_MODE_PAUSABLE
	for c in node.get_children():
		_set_tree_pausable(c)


func _set_paused(v: bool) -> void:
	_paused = v
	_ensure_pause_panel()
	if _pause_panel:
		_pause_panel.visible = v
		_pause_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	# Стоп всего дерева сцен (кроме ALWAYS-нод)
	get_tree().paused = v
	print("Pause: ", v, " tree.paused=", get_tree().paused)


func _on_pause_continue() -> void:
	_set_paused(false)


func _on_pause_quit() -> void:
	get_tree().paused = false
	_paused = false
	get_tree().change_scene_to_file("res://src/scenes/ui/meta_map.tscn")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_P:
			if _game_over:
				return
			_on_pause_pressed()
			get_viewport().set_input_as_handled()


func _go_next_level() -> void:
	## Золото и перки сохраняем. Стену и цены юнитов — сброс. Врагов чистим. HP полный.
	_clear_enemies()
	_clear_units()
	_reset_unit_prices()
	charge = 0.0
	for t in [Unit.UnitType.ARCHER, Unit.UnitType.MAGE, Unit.UnitType.CANNON]:
		unit_progress[t] = 0.0
	tower_hp = tower_max_hp
	_update_hp_bar()
	_update_buttons()

	var nxt := WaveData.next_level_id()
	_level_id = nxt
	WaveData.set_level(_level_id)
	print(">>> Start level ", _level_id, " (gold=", gold, ")")

	if wave_manager:
		wave_manager.restart_sequence()
	wave_label.text = "Ур.%d" % _level_id


func _clear_enemies() -> void:
	var root := get_node_or_null("World/Enemies")
	if root == null:
		return
	for c in root.get_children():
		c.queue_free()


func _clear_units() -> void:
	for u in units:
		if is_instance_valid(u):
			u.queue_free()
	units.clear()
	_merges_in_flight = 0


func _reset_unit_prices() -> void:
	bought_archer = 0
	bought_mage = 0
	bought_cannon = 0


# ─── Кнопки / спавн ───────────────────────────────────────────────────────────

func _bought_count(unit_type: Unit.UnitType) -> int:
	match unit_type:
		Unit.UnitType.ARCHER:
			return bought_archer
		Unit.UnitType.MAGE:
			return bought_mage
		Unit.UnitType.CANNON:
			return bought_cannon
	return 0


func _base_cost(unit_type: Unit.UnitType) -> int:
	match unit_type:
		Unit.UnitType.ARCHER:
			return cost_base_archer
		Unit.UnitType.MAGE:
			return cost_base_mage
		Unit.UnitType.CANNON:
			return cost_base_mortar
	return cost_base_archer


func _cost_for(unit_type: Unit.UnitType) -> int:
	## 1-я покупка = base, далее + cost_step за каждую уже купленную
	return _base_cost(unit_type) + cost_step * _bought_count(unit_type)


func _register_purchase(unit_type: Unit.UnitType) -> void:
	match unit_type:
		Unit.UnitType.ARCHER:
			bought_archer += 1
		Unit.UnitType.MAGE:
			bought_mage += 1
		Unit.UnitType.CANNON:
			bought_cannon += 1


func _unit_type_key(unit_type: Unit.UnitType) -> String:
	match unit_type:
		Unit.UnitType.MAGE:
			return "mage"
		Unit.UnitType.CANNON:
			return "cannon"
		_:
			return "archer"


func _meta_level() -> int:
	var pd := _progress()
	if pd != null:
		return int(pd.max_unlocked_level)
	return 1


func _is_unit_open(unit_type: Unit.UnitType) -> bool:
	return GameData.is_unit_open(_unit_type_key(unit_type), _meta_level())


func _max_open_unit_cost() -> int:
	var best := 0
	for t in [Unit.UnitType.ARCHER, Unit.UnitType.MAGE, Unit.UnitType.CANNON]:
		if _is_unit_open(t):
			best = maxi(best, _cost_for(t))
	return best


func _update_buttons() -> void:
	if _game_over:
		return
	_refresh_unit_button(btn_archer, "Лучник", Unit.UnitType.ARCHER)
	_refresh_unit_button(btn_mage, "Маг", Unit.UnitType.MAGE)
	_refresh_unit_button(btn_cannon, "Мортира", Unit.UnitType.CANNON)


func _refresh_unit_button(btn: Button, title: String, unit_type: Unit.UnitType) -> void:
	if btn == null:
		return
	## Сколько юнитов открыто по open_level — столько кнопок видно.
	if not _is_unit_open(unit_type):
		btn.visible = false
		btn.disabled = true
		return
	btn.visible = true
	var cost := _cost_for(unit_type)
	var filled := float(unit_progress[unit_type])
	## Шкала и прогресс каждого бара соответствуют цене своего юнита.
	if btn.has_method("set_charge_state"):
		btn.set_charge_state(filled, cost, cost)
		return
	## Старые текстовые кнопки (маг/мортира пока).
	if filled >= cost:
		btn.text = "%s\n%d" % [title, cost]
		btn.disabled = false
	else:
		btn.text = "%s\n%d/%d" % [title, int(filled), cost]
		btn.disabled = true


func _refresh_button(btn: Button, title: String, cost: int) -> void:
	## legacy helper
	var filled := int(charge)
	if filled >= cost:
		btn.text = "%s\n%d" % [title, cost]
		btn.disabled = false
	else:
		btn.text = "%s\n%d/%d" % [title, filled, cost]
		btn.disabled = true


func _on_spawn_pressed(unit_type: Unit.UnitType) -> void:
	if _game_over:
		return
	if not _is_unit_open(unit_type):
		return
	var cost := _cost_for(unit_type)
	if float(unit_progress[unit_type]) < float(cost):
		return
	if units.size() >= max_units:
		print("Стена заполнена")
		return
	## Цена покупки списывается со всех прогресс-баров; купленный обнуляется.
	for t in [Unit.UnitType.ARCHER, Unit.UnitType.MAGE, Unit.UnitType.CANNON]:
		unit_progress[t] = maxf(0.0, float(unit_progress[t]) - float(cost))
	unit_progress[unit_type] = 0.0
	_register_purchase(unit_type)
	_update_buttons()
	_spawn_unit(unit_type)


func _scene_for(unit_type: Unit.UnitType) -> PackedScene:
	match unit_type:
		Unit.UnitType.MAGE:
			return MAGE_SCENE
		Unit.UnitType.CANNON:
			return MORTAR_SCENE
		_:
			return ARCHER_SCENE


func _spawn_unit(unit_type: Unit.UnitType) -> void:
	var unit: Unit = _scene_for(unit_type).instantiate()
	units_root.add_child(unit)
	unit.setup(unit_type, 1)
	units.append(unit)
	unit.landed.connect(_on_unit_landed)

	var ordered := _formation_order()
	var slots := _compute_slots(ordered.size())
	var btn := _button_for_type(unit_type)
	var from_global: Vector2 = btn.get_global_rect().get_center()

	# Назначить слоты по формации; новый юнит прыгает в свой
	for i in range(ordered.size()):
		var u: Unit = ordered[i]
		u.slot_index = i
		if u == unit:
			unit.play_spawn_jump(from_global, slots[i])
		elif not u.merge_locked:
			u.move_to_slot(slots[i])

	print("Spawned ", Unit.UnitType.keys()[unit_type], " #", units.size())


func _on_unit_landed(_unit: Unit) -> void:
	# После посадки любого юнита проверяем, есть ли тройка для мержа
	_try_merge()


# ─── Merge ×3 ─────────────────────────────────────────────────────────────────

func _try_merge() -> void:
	if _game_over:
		return

	# Ищем первую тройку: один тип + один уровень, все уже на стене
	var groups: Dictionary = {}  # key "type_level" → Array[Unit]
	for u in units:
		if not is_instance_valid(u):
			continue
		if not u.is_ready_on_wall():
			continue
		var key := "%d_%d" % [u.unit_type, u.level]
		if not groups.has(key):
			groups[key] = [] as Array[Unit]
		groups[key].append(u)

	for key in groups:
		var group: Array = groups[key]
		while group.size() >= 3:
			var triple: Array[Unit] = [group[0], group[1], group[2]]
			group.remove_at(0)
			group.remove_at(0)
			group.remove_at(0)
			# Сразу лочим — в новую тройку не попадут, но ещё стреляют
			for u in triple:
				u.merge_locked = true
			_merges_in_flight += 1
			_run_merge(triple)
			# один мерж за вызов; остальные подхватятся после
			return


func _run_merge(triple: Array[Unit]) -> void:
	# 1 сек пауза — юниты продолжают стрелять
	await get_tree().create_timer(merge_delay).timeout

	if _game_over:
		_merges_in_flight -= 1
		return

	var alive: Array[Unit] = []
	for u in triple:
		if is_instance_valid(u):
			alive.append(u)
	if alive.size() < 3:
		for u in alive:
			u.merge_locked = false
			u.is_merging = false
		_merges_in_flight -= 1
		_try_merge()
		return

	# Съезд — атака выключается
	var center := Vector2.ZERO
	for u in alive:
		u.is_merging = true
		center += u.global_position
	center /= float(alive.size())

	var tweens_done := 0
	var total := alive.size()
	for u in alive:
		var tw := create_tween()
		tw.set_ease(Tween.EASE_IN)
		tw.set_trans(Tween.TRANS_BACK)
		tw.tween_property(u, "global_position", center, merge_converge_time)
		tw.finished.connect(func():
			tweens_done += 1
		)

	# Ждём съезд
	await get_tree().create_timer(merge_converge_time + 0.05).timeout

	if _game_over:
		_merges_in_flight -= 1
		return

	# Выживший — первый, остальные удаляем
	var survivor: Unit = alive[0]
	var new_level := survivor.level + 1

	for i in range(1, alive.size()):
		var dying := alive[i]
		units.erase(dying)
		dying.queue_free()

	survivor.upgrade_to_level(new_level)
	survivor.merge_locked = false
	survivor.is_merging = false
	survivor.target_global = center
	# Лёгкий «попап» масштаба
	if survivor.sprite:
		var base_scale := survivor.sprite.scale
		survivor.sprite.scale = base_scale * 1.35
		var pop := create_tween()
		pop.tween_property(survivor.sprite, "scale", base_scale, 0.2).set_ease(Tween.EASE_OUT)

	print("MERGE → %s Lv.%d  (осталось юнитов: %d)" % [
		Unit.UnitType.keys()[survivor.unit_type], survivor.level, units.size()
	])

	_reform_formation()
	_merges_in_flight -= 1

	# Возможно, после мержа снова есть тройка (например 6 лучников)
	_try_merge()


func _reform_formation() -> void:
	units = units.filter(func(u: Unit) -> bool: return is_instance_valid(u))
	var ordered := _formation_order()
	var slots := _compute_slots(ordered.size())
	for i in range(ordered.size()):
		var u: Unit = ordered[i]
		u.slot_index = i
		if not u.merge_locked:
			u.is_merging = false
			u.move_to_slot(slots[i])


# ─── Формация ─────────────────────────────────────────────────────────────────
# Слева направо: мортиры | маги | лучники | маги | мортиры
# Мортиры всегда по краям; при дисбалансе «лишние» уезжают в сторону, где их уже больше.

func _formation_order() -> Array[Unit]:
	var archers: Array[Unit] = []
	var mages: Array[Unit] = []
	var mortars: Array[Unit] = []
	for u in units:
		if not is_instance_valid(u):
			continue
		match u.unit_type:
			Unit.UnitType.MAGE:
				mages.append(u)
			Unit.UnitType.CANNON:
				mortars.append(u)
			_:
				archers.append(u)

	var left_m: Array[Unit] = []
	var right_m: Array[Unit] = []
	for m in mortars:
		if left_m.size() <= right_m.size():
			left_m.append(m)
		else:
			right_m.append(m)
	# «Мерж в сторону где больше» — если справа уже больше, новое ушло бы туда выше

	var left_g: Array[Unit] = []
	var right_g: Array[Unit] = []
	for g in mages:
		if left_g.size() <= right_g.size():
			left_g.append(g)
		else:
			right_g.append(g)

	var ordered: Array[Unit] = []
	# Край ← центр: reverse левых, чтобы крайний был самым левым
	var lm := left_m.duplicate()
	lm.reverse()
	var lg := left_g.duplicate()
	lg.reverse()
	ordered.append_array(lm)
	ordered.append_array(lg)
	ordered.append_array(archers)
	ordered.append_array(right_g)
	ordered.append_array(right_m)
	return ordered


func _compute_slots(count: int) -> Array[Vector2]:
	var slots: Array[Vector2] = []
	if count <= 0:
		return slots
	var total_width := (count - 1) * slot_spacing
	var center_x := wall.position.x
	var start_x := center_x - total_width * 0.5
	for i in range(count):
		slots.append(Vector2(start_x + i * slot_spacing, wall_y))
	return slots


func _button_for_type(unit_type: Unit.UnitType) -> Button:
	match unit_type:
		Unit.UnitType.ARCHER:
			return btn_archer
		Unit.UnitType.MAGE:
			return btn_mage
		Unit.UnitType.CANNON:
			return btn_cannon
	return btn_archer
