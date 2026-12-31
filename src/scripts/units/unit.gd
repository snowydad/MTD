class_name Unit
extends Node2D

const Z_UNITS := 40
const Z_UNIT_JUMP := 45

## Базовый юнит на стене.
## Статы из assets/data/units/<unit>.json. После приземления ищет врагов и стреляет.
## Мерж: 3 одинаковых → 1 следующего уровня.
## Spine: idle loop; attack one-shot с задержкой вылета снаряда (attack_moment).

enum UnitType { ARCHER, MAGE, CANNON }

signal landed(unit: Unit)

@export var unit_type: UnitType = UnitType.ARCHER
@export var level: int = 1

var dhp: float = 0.0  # урон по HP
var mhp: float = 0.0  # урон по MP (маг. защита)
var amp: float = 0.0  # урон по AP (броня)
var attack_speed: float = 1.0
var attack_range: float = 300.0
var splash_radius: float = 0.0
var accuracy: float = 1.0

## Параметры критического удара лучника из archer_crit.json.
var crit_chance: float = 0.0
var crit_multiplier: float = 1.0
## Кузница archer_double_shot: залп по двум целям сразу.
var double_shot: bool = false
## Кузница archer_dot (Горящие стрелы): DOT по HP, без лимита времени.
var burn_dot: bool = false
## Урон горением в секунду (archer_dot.json → dhp_per_sec).
var burn_dhp_per_sec: float = 2.0
## Бронебойность: множитель amp (урон по AP) из archer_armor_break.json.
var armor_break_amp_mul: float = 1.0
## Маг: магический урон (mhp) → прямой урон по HP с множителем (0 = выкл.).
var magic_hp_mul: float = 0.0

var slot_index: int = -1
var target_global: Vector2 = Vector2.ZERO

@export_group("Jump")
@export var gravity: float = 3200.0
@export var jump_duration: float = 0.55
@export var shift_duration: float = 0.28

@export_group("Combat")
@export var projectile_scene: PackedScene
@export var arrow_flight_time: float = 0.45
## Точка вылета снаряда относительно unit. Задавай в СЦЕНЕ юнита (archer/mage/mortar.tscn), не в скрипте — иначе общее для всех.
@export var muzzle_offset: Vector2 = Vector2(0, -40)
## Секунды от начала attack до появления снаряда. Тоже per-scene.
@export var attack_moment: float = 0.0

@export_group("Spine")
@export var spine_idle_animation: String = "idle"
@export var spine_attack_animation: String = "attack"

var _flying: bool = false
var _velocity: Vector2 = Vector2.ZERO
var _flight_time: float = 0.0
var _flight_max: float = 0.0
var _landed: bool = false
var _attack_cd: float = 0.0

## Идёт цикл атаки (кулдаун периода); снаряд ждёт attack_moment.
var _attacking: bool = false
var _attack_timer: float = 0.0
var _shot_done: bool = false
## Уже вернулись в idle после клипа attack (не ждём весь period).
var _attack_anim_finished: bool = false
var _pending_target: Enemy = null

## Занят мержем (не брать в новую тройку). Во время паузы ещё стреляет.
var merge_locked: bool = false
## Сейчас съезжается — не атакует.
var is_merging: bool = false

@onready var sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var spine = get_node_or_null("SpineSprite")

var _spine_state = null
var _current_spine_animation: String = ""


func _ready() -> void:
	_init_spine()


func setup(type: UnitType, lvl: int = 1) -> void:
	unit_type = type
	level = lvl
	_apply_stats()
	_apply_visual_level()
	_landed = false
	_attack_cd = 0.15
	_attacking = false
	_attack_timer = 0.0
	_shot_done = false
	_attack_anim_finished = false
	_pending_target = null
	_init_spine()
	_play_spine_idle()


func _init_spine() -> void:
	if spine == null:
		spine = get_node_or_null("SpineSprite")
	if spine == null:
		_spine_state = null
		return
	if spine.has_method("get_animation_state"):
		_spine_state = spine.get_animation_state()
	# Скрыть статичный спрайт, если есть Spine.
	if sprite != null:
		sprite.visible = false


func _type_key() -> String:
	match unit_type:
		UnitType.ARCHER:
			return "archer"
		UnitType.MAGE:
			return "mage"
		UnitType.CANNON:
			return "cannon"
	return "archer"


func _apply_stats() -> void:
	## Статы из assets/data/units/<unit>.json по type+level, затем глобальные перки.
	var base: Dictionary = GameData.unit_stats(_type_key(), level)
	if base.is_empty():
		push_warning("GameData: нет статов %s lv%d" % [_type_key(), level])
		return

	dhp = float(base.get("dhp", base.get("damage", 0.0)))
	mhp = float(base.get("mhp", 0.0))
	amp = float(base.get("amp", 0.0))
	attack_speed = float(base.get("attack_speed", 1.0))
	attack_range = float(base.get("range", 300.0))
	splash_radius = float(base.get("splash_radius", 0.0))
	accuracy = 1.0

	# По умолчанию крит / бронебойность / меткость / double_shot / burn / magic_hp выключены — только после покупки в кузнице.
	crit_chance = 0.0
	crit_multiplier = 1.0
	armor_break_amp_mul = 1.0
	magic_hp_mul = 0.0
	double_shot = false
	burn_dot = false
	burn_dhp_per_sec = 2.0
	var forge_accuracy_mul := 1.0

	# Мета-апгрейды кузницы — из ProgressData + units/<id>.json.
	var pd := _progress()
	if unit_type == UnitType.ARCHER and pd != null and pd.has_method("forge_rank"):
		if int(pd.forge_rank("archer_crit")) > 0:
			var crit_params: Dictionary = GameData.forge_params("archer_crit")
			crit_chance = clampf(float(crit_params.get("chance", 0.0)), 0.0, 1.0)
			crit_multiplier = maxf(float(crit_params.get("damage_multiplier", 1.0)), 1.0)
		if int(pd.forge_rank("archer_armor_break")) > 0:
			var ab_params: Dictionary = GameData.forge_params("archer_armor_break")
			armor_break_amp_mul = maxf(float(ab_params.get("amp_multiplier", 1.0)), 1.0)
			amp *= armor_break_amp_mul
		if int(pd.forge_rank("archer_accuracy")) > 0:
			var acc_params: Dictionary = GameData.forge_params("archer_accuracy")
			forge_accuracy_mul = maxf(float(acc_params.get("accuracy_multiplier", 1.0)), 1.0)
		if int(pd.forge_rank("archer_damage")) > 0:
			var dmg_params: Dictionary = GameData.forge_params("archer_damage")
			var dhp_mul := maxf(float(dmg_params.get("dhp_multiplier", 1.0)), 1.0)
			dhp *= dhp_mul
		if int(pd.forge_rank("archer_double_shot")) > 0:
			double_shot = true
		if int(pd.forge_rank("archer_dot")) > 0:
			burn_dot = true
			var dot_params: Dictionary = GameData.forge_params("archer_dot")
			burn_dhp_per_sec = maxf(float(dot_params.get("dhp_per_sec", 2.0)), 0.0)

	# Мортира: радиус AoE ×1.5 (cannon_aoe).
	if unit_type == UnitType.CANNON and pd != null and pd.has_method("forge_rank"):
		if int(pd.forge_rank("cannon_aoe")) > 0:
			var aoe_params: Dictionary = GameData.forge_params("cannon_aoe")
			var splash_mul := maxf(float(aoe_params.get("splash_multiplier", 1.0)), 1.0)
			splash_radius *= splash_mul

	# Маг: магический урон → HP с множителем, игнор AP/MP (mage_magic_hp).
	if unit_type == UnitType.MAGE and pd != null and pd.has_method("forge_rank"):
		if int(pd.forge_rank("mage_magic_hp")) > 0:
			var mh_params: Dictionary = GameData.forge_params("mage_magic_hp")
			magic_hp_mul = maxf(float(mh_params.get("hp_multiplier", 2.0)), 1.0)

	if pd != null and pd.has_method("unit_forge_multipliers"):
		var fm: Dictionary = pd.unit_forge_multipliers(_type_key())
		attack_range *= float(fm.get("range", 1.0))
		attack_speed *= float(fm.get("fire_rate", 1.0))

	# Боевые перки волны (main).
	var tree := get_tree()
	if tree == null:
		accuracy *= forge_accuracy_mul
		return
	var main := tree.get_first_node_in_group("game_main") as Node
	if main != null and main.has_method("get_perk_multipliers"):
		var m: Dictionary = main.get_perk_multipliers()
		var dmul := float(m.get("damage", 1.0))
		dhp *= dmul
		mhp *= dmul
		amp *= dmul
		attack_range *= float(m.get("range", 1.0))
		attack_speed *= float(m.get("speed", 1.0))
		accuracy = float(m.get("accuracy", 1.0))
	# Forge accuracy после перка волны (перк задаёт базу, кузница множит).
	accuracy *= forge_accuracy_mul


func _apply_visual_level() -> void:
	if sprite == null:
		return
	# Пока нет отдельных спрайтов — масштаб + лёгкий tint
	var s := 1.0 + (level - 1) * 0.28
	sprite.scale = Vector2(s, s)
	match level:
		1:
			sprite.modulate = Color.WHITE
		2:
			sprite.modulate = Color(1.15, 1.05, 0.75)
		_:
			sprite.modulate = Color(1.25, 0.95, 0.55)
	if spine != null:
		var ss := 0.6 * (1.0 + (level - 1) * 0.12)
		spine.scale = Vector2(ss, ss)
		match level:
			1:
				spine.modulate = Color.WHITE
			2:
				spine.modulate = Color(1.15, 1.05, 0.75)
			_:
				spine.modulate = Color(1.25, 0.95, 0.55)


func upgrade_to_level(new_level: int) -> void:
	level = new_level
	_apply_stats()
	_apply_visual_level()
	print("Unit upgraded → Lv.%d  dhp=%.1f mhp=%.1f amp=%.1f range=%.0f" % [level, dhp, mhp, amp, attack_range])


func play_spawn_jump(from_global: Vector2, to_global: Vector2) -> void:
	global_position = from_global
	target_global = to_global
	z_index = Z_UNIT_JUMP
	_landed = false
	_attacking = false
	_pending_target = null

	var T := jump_duration
	var dx := to_global.x - from_global.x
	var dy := to_global.y - from_global.y
	_velocity = Vector2(dx / T, (dy / T) - 0.5 * gravity * T)
	_flight_time = 0.0
	_flight_max = T
	_flying = true
	_play_spine_idle()


func _process(delta: float) -> void:
	if _flying:
		_flight_time += delta
		_velocity.y += gravity * delta
		global_position += _velocity * delta
		if _flight_time >= _flight_max:
			_flying = false
			global_position = target_global
			z_index = Z_UNITS
			_landed = true
			landed.emit(self)
			_play_spine_idle()
		return

	if not _landed:
		return
	if is_merging:
		return

	if _attacking:
		_process_attack(delta)
		return

	_attack_cd -= delta
	if _attack_cd <= 0.0:
		var target := _find_target()
		if target != null:
			_begin_attack(target)
		else:
			_play_spine_idle()


func _begin_attack(target: Enemy) -> void:
	_attacking = true
	_attack_timer = 0.0
	_shot_done = false
	_attack_anim_finished = false
	_pending_target = target
	_play_spine_attack()
	# Если moment = 0 — стреляем сразу.
	if attack_moment <= 0.0:
		_release_shot()


func _attack_anim_duration() -> float:
	## Длительность клипа attack из Spine; иначе fallback после moment.
	if spine != null and spine.has_method("get_skeleton"):
		var sk = spine.get_skeleton()
		if sk != null and sk.has_method("get_data"):
			var data = sk.get_data()
			if data != null and data.has_method("find_animation"):
				var anim = data.find_animation(spine_attack_animation)
				if anim != null:
					if "duration" in anim:
						return maxf(float(anim.duration), 0.05)
					if anim.has_method("get_duration"):
						return maxf(float(anim.get_duration()), 0.05)
	return maxf(attack_moment + 0.2, 0.4)


func _process_attack(delta: float) -> void:
	_attack_timer += delta
	var period := 1.0 / maxf(attack_speed, 0.05)
	var moment := clampf(attack_moment, 0.0, period)
	var anim_len := minf(_attack_anim_duration(), period)

	if not _shot_done and _attack_timer >= moment:
		_release_shot()

	# Сразу после клипа attack → idle (не зависать на последнем кадре до конца period).
	if not _attack_anim_finished and _attack_timer >= anim_len:
		_attack_anim_finished = true
		_play_spine_idle()

	# Конец fire-rate периода — можно начинать следующую атаку.
	if _attack_timer >= period:
		_attacking = false
		_pending_target = null
		_attack_cd = 0.001
		if not _attack_anim_finished:
			_attack_anim_finished = true
			_play_spine_idle()


func _release_shot() -> void:
	if _shot_done:
		return
	_shot_done = true
	var target := _pending_target
	if target == null or not is_instance_valid(target) or not target._alive:
		# Цель пропала — ищем новую в радиусе; иначе цикл без выстрела.
		target = _find_target()
		if target == null:
			return
	_fire_at(target)
	# Double shot: вторая стрела во вторую ближайшую цель в радиусе.
	if double_shot and unit_type == UnitType.ARCHER:
		var second := _find_second_target(target)
		if second != null:
			_fire_at(second)


func move_to_slot(to_global: Vector2) -> void:
	if _flying or is_merging:
		return
	target_global = to_global
	var tween := create_tween()
	tween.set_ease(Tween.EASE_IN_OUT)
	tween.set_trans(Tween.TRANS_QUAD)
	tween.tween_property(self, "global_position", to_global, shift_duration)


func is_ready_on_wall() -> bool:
	return _landed and not _flying and not merge_locked and not is_merging


func _find_target() -> Enemy:
	var best: Enemy = null
	var best_d := attack_range
	for node in get_tree().get_nodes_in_group("enemies"):
		var e := node as Enemy
		if e == null or not e._alive:
			continue
		var d := global_position.distance_to(e.global_position)
		if d <= best_d:
			best_d = d
			best = e
	return best


## Вторая цель для double shot: ближайшая живая в радиусе, кроме exclude.
func _find_second_target(exclude: Enemy) -> Enemy:
	var best: Enemy = null
	var best_d := attack_range
	for node in get_tree().get_nodes_in_group("enemies"):
		var e := node as Enemy
		if e == null or not e._alive or e == exclude:
			continue
		var d := global_position.distance_to(e.global_position)
		if d <= best_d:
			best_d = d
			best = e
	return best


func _fire_at(target: Enemy) -> void:
	if projectile_scene == null:
		push_warning("Unit: projectile_scene not set")
		return
	var proj = projectile_scene.instantiate()
	var parent := get_parent()
	while parent and parent.name != "World":
		parent = parent.get_parent()
	if parent == null:
		parent = get_tree().current_scene
	parent.add_child(proj)
	var from := global_position + muzzle_offset
	match unit_type:
		UnitType.ARCHER:
			var is_crit := crit_chance > 0.0 and randf() < crit_chance
			var shot_dhp := dhp * crit_multiplier if is_crit else dhp
			proj.launch(from, target, shot_dhp, mhp, amp, accuracy, arrow_flight_time, splash_radius, is_crit)
			if burn_dot and proj.has_method("set_burn"):
				proj.set_burn(burn_dhp_per_sec)
		UnitType.MAGE:
			# С апгрейдом mage_magic_hp: mhp → прямой урон по HP * mul (игнор AP/MP).
			var shot_dhp := dhp
			var shot_mhp := mhp
			var shot_direct := 0.0
			if magic_hp_mul > 0.0:
				shot_direct = mhp * magic_hp_mul
				shot_mhp = 0.0
			if proj.has_method("launch"):
				# fireball.launch(..., direct_hp) — 8-й аргумент опционален.
				proj.launch(from, target, shot_dhp, shot_mhp, amp, accuracy, level, shot_direct)
		UnitType.CANNON:
			proj.launch(from, target, dhp, mhp, amp, accuracy, level, splash_radius)
		_:
			proj.launch(from, target, dhp, mhp, amp, accuracy)


func _play_spine_idle() -> void:
	_play_spine_animation(spine_idle_animation, true)


func _play_spine_attack() -> void:
	_play_spine_animation(spine_attack_animation, false)


func _play_spine_animation(animation_name: String, loop: bool) -> void:
	if _spine_state == null:
		_init_spine()
	if _spine_state == null:
		return
	if loop and _current_spine_animation == animation_name:
		return
	_spine_state.set_animation(animation_name, loop, 0)
	_current_spine_animation = animation_name


func _progress() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	return tree.root.get_node_or_null("ProgressData")
