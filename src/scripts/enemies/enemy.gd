class_name Enemy
extends Node2D

## Базовый враг. Движется вниз к стене, лёгкий зигзаг.

@export_group("Stats")
@export var max_hp: float = 30.0
## Броня (physical). Позже режет физ. урон.
@export var max_ap: float = 0.0
## Маг. защита. Позже режет маг. урон.
@export var max_mp: float = 0.0
@export var move_speed: float = 180.0
@export var damage_to_wall: float = 5.0
@export var gold_reward: int = 10
## Дистанция до стены (px) до линии Main.wall_y. 0 = вплотную.
@export var wall_attack: float = 0.0
## Период атаки стены (сек).
@export var attack_speed: float = 1.0
## Момент удара внутри цикла (сек от старта атаки) — под синхрон с анимацией.
@export var attack_moment: float = 0.25
## Полёт кинжала до стены (сек). 0 = урон сразу без полёта (мили).
@export var dagger_flight_time: float = 0.35
## Полных оборотов кинжала за полёт (визуал).
@export var dagger_spins: float = 2.0

@export_group("Zigzag")
@export var zigzag_amplitude: float = 40.0
@export var zigzag_frequency: float = 2.0

@export_group("Hit")
## Отбрасывание при попадании: пикселей на единицу урона (до масштаба по HP).
@export var hit_distance_per_damage: float = 1.0
## Опорный max_hp (гоблин=30): knockback = damage * hit_distance * sqrt(ref_hp / max_hp).
@export var knockback_ref_hp: float = 30.0
## Длительность визуального отскока.
@export var hit_out_duration: float = 0.07
@export var hit_return_duration: float = 0.16
## Время восстановления скорости после попадания.
@export var hit_speed_recovery_duration: float = 1.3

@export_group("Spine")
@export var spine_idle_animation: String = "idle"
@export var spine_walk_animation: String = "walk"
@export var spine_die_animation: String = "die"
@export var spine_attack_animation: String = "attack"
@export var spine_move_threshold: float = 5.0
## Если длительность die из Spine недоступна.
@export var die_fallback_duration: float = 0.8
## После die — гасим альфу (как стрелы в земле).
@export var die_fade_duration: float = 0.5

var hp: float = 30.0
var ap: float = 0.0
var mp: float = 0.0
var _wall_y: float = 0.0  # из Main через setup
var _stop_y: float = 0.0  # wall_y - wall_attack
var _field_x_min: float = 35.0
var _field_x_max: float = 1090.0
var _base_x: float = 0.0
var _base_y: float = 0.0
var _hit_offset: Vector2 = Vector2.ZERO
var _hit_tween: Tween = null
var _time: float = 0.0
var _alive: bool = true
var _dying: bool = false
var _freeze_left: float = 0.0
var _slow_left: float = 0.0
var _pre_freeze_modulate: Color = Color.WHITE
var _attacking: bool = false
var _attack_timer: float = 0.0
var _attack_damage_done: bool = false
var _dagger_templates: Array[Sprite2D] = []
var _dagger_throw_index: int = 0

## Горение (archer_dot): dhp/сек, без лимита времени, без отброса.
var _burning: bool = false
var _burn_dhp_per_sec: float = 0.0

var _current_speed: float = 0.0
var _speed_tween: Tween = null

var _spine_state = null
var _current_spine_animation: String = ""

signal reached_wall(enemy: Enemy)
## Урон по стене в момент удара (attack_moment).
signal wall_hit(enemy: Enemy, damage: float)
signal died(enemy: Enemy)


## Скорость для lead прицела снарядов (0 если стоит / бьёт стену).
func _field_x() -> float:
	return clampf(
		_base_x + sin(_time * zigzag_frequency * TAU) * zigzag_amplitude,
		_field_x_min,
		_field_x_max
	)


## Позиция с учётом отскока; X всегда внутри поля.
func _apply_position() -> void:
	var x := clampf(_field_x() + _hit_offset.x, _field_x_min, _field_x_max)
	global_position = Vector2(x, _base_y + _hit_offset.y)


func get_lead_speed() -> float:
	if not _alive or _dying or _attacking:
		return 0.0
	return _current_speed

@onready var sprite: Sprite2D = get_node_or_null("Sprite2D")
@onready var spine = get_node_or_null("SpineSprite")


func _ready() -> void:
	add_to_group("enemies")
	_cache_dagger_templates()

	if spine != null:
		_spine_state = spine.get_animation_state()

		# Скрываем старый Sprite2D, если используется Spine.
		if sprite != null:
			sprite.hide()

		_play_spine_animation(spine_idle_animation)
		_update_spine_animation()


func setup(spawn_pos: Vector2, wall_y: float, x_min: float = 35.0, x_max: float = 1090.0) -> void:
	global_position = spawn_pos
	_field_x_min = x_min
	_field_x_max = x_max
	_base_x = clampf(spawn_pos.x, _field_x_min, _field_x_max)
	_base_y = spawn_pos.y
	_hit_offset = Vector2.ZERO

	if _hit_tween and _hit_tween.is_running():
		_hit_tween.kill()
	_hit_tween = null

	_wall_y = wall_y
	# Останавливается за wall_attack пикселей до верха стены
	_stop_y = wall_y - wall_attack
	hp = max_hp
	ap = max_ap
	mp = max_mp
	_alive = true
	_dying = false
	_attacking = false
	_attack_timer = 0.0
	_attack_damage_done = false
	_freeze_left = 0.0
	_slow_left = 0.0
	_burning = false
	_burn_dhp_per_sec = 0.0
	_time = randf() * TAU

	_current_speed = move_speed
	modulate = Color(1, 1, 1, 1)

	if _speed_tween and _speed_tween.is_running():
		_speed_tween.kill()
	_speed_tween = null

	if not is_in_group("enemies"):
		add_to_group("enemies")

	_cache_dagger_templates()
	_update_spine_animation()


func _process(delta: float) -> void:
	if _dying:
		return
	if not _alive:
		return

	# Горение тикает всегда (и у стены, и в freeze), без knockback.
	_process_burn(delta)
	if not _alive or _dying:
		return

	if _attacking:
		_process_wall_attack(delta)
		return

	if _freeze_left > 0.0:
		_freeze_left -= delta
		if _freeze_left <= 0.0:
			_freeze_left = 0.0
			if _slow_left > 0.0:
				_current_speed = move_speed * 0.5
			else:
				_current_speed = move_speed
			_refresh_status_modulate()
			_update_spine_animation()
		# Полный стоп: не двигаем Y и не крутим зигзаг по X
		_apply_position()
		return

	if _slow_left > 0.0:
		_slow_left -= delta
		if _slow_left <= 0.0:
			_slow_left = 0.0
			_current_speed = move_speed
			_refresh_status_modulate()
			_update_spine_animation()

	_time += delta
	_base_y += _current_speed * delta

	_apply_position()

	_update_spine_animation()

	if not _attacking and _base_y >= _stop_y:
		_begin_wall_attack()


## Отскок от направления удара. Реальное смещение в _base_x/_base_y.
## X всегда внутри поля; по Y моб остаётся отброшенным (не пружинит назад).
## _hit_offset — только короткий визуальный «удар», потом схлопывается в base.
func hit(direction: Vector2, amount: float) -> void:
	if not _alive or _dying or amount <= 0.0:
		return

	if direction.length_squared() < 0.0001:
		return

	# knockback = damage * hit_distance_per_damage * sqrt(ref_hp / max_hp)
	# Гоблин (30): scale=1 → стрела L1 ≈ 12 px. Толще моб → меньше отброс.
	var hp_scale := sqrt(knockback_ref_hp / maxf(max_hp, 1.0))
	var impulse := direction.normalized() * amount * hit_distance_per_damage * hp_scale

	if _hit_tween and _hit_tween.is_running():
		_hit_tween.kill()
	_hit_tween = null

	if _attacking:
		_attacking = false
		_attack_timer = 0.0
		_attack_damage_done = false

	# Любой уже «зависший» offset вливаем в base, чтобы не терять прошлый отброс
	_base_x = clampf(_base_x + _hit_offset.x, _field_x_min, _field_x_max)
	_base_y += _hit_offset.y
	_hit_offset = Vector2.ZERO

	# Реальный отброс (Y сохраняется; X не выходит за поле)
	_base_x = clampf(_base_x + impulse.x, _field_x_min, _field_x_max)
	_base_y += impulse.y
	# Не проталкивать ниже линии атаки стены
	_base_y = minf(_base_y, _stop_y - 1.0)

	# Короткий визуальный punch только по направлению импульса, затем в ноль
	# (base уже сдвинут — визуально не откатывает моба назад по Y)
	var punch := impulse * 0.25
	punch.x = clampf(punch.x, _field_x_min - _base_x, _field_x_max - _base_x)
	_hit_tween = create_tween()
	_hit_tween.tween_property(
		self,
		"_hit_offset",
		punch,
		hit_out_duration
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hit_tween.tween_property(
		self,
		"_hit_offset",
		Vector2.ZERO,
		hit_return_duration
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

	_apply_position()

	if _speed_tween and _speed_tween.is_running():
		_speed_tween.kill()

	_current_speed = 0.0
	_update_spine_animation()

	if _freeze_left > 0.0:
		return

	var resume := move_speed * 0.5 if _slow_left > 0.0 else move_speed
	_speed_tween = create_tween()
	_speed_tween.tween_property(
		self,
		"_current_speed",
		resume,
		hit_speed_recovery_duration
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## Приоритет tint: freeze > burn > slow > normal. Горение не сбрасывается другими статусами.
func _refresh_status_modulate() -> void:
	var a := modulate.a
	if _freeze_left > 0.0:
		modulate = Color(0.55, 0.85, 1.0, a)
	elif _burning and _burn_dhp_per_sec > 0.0:
		modulate = Color(1.0, 0.55, 0.35, a)
	elif _slow_left > 0.0:
		modulate = Color(1.0, 0.75, 0.4, a)
	else:
		modulate = Color(1, 1, 1, a)


## Заморозка (маг): на duration сек скорость 0. Не снимает горение.
func apply_freeze(duration: float) -> void:
	if not _alive or _dying or duration <= 0.0:
		return
	_freeze_left = maxf(_freeze_left, duration)
	if _speed_tween and _speed_tween.is_running():
		_speed_tween.kill()
	_speed_tween = null
	_current_speed = 0.0
	_refresh_status_modulate()
	_update_spine_animation()


## Slowdown (мортира): speed/2 на duration сек.
func apply_slow(duration: float) -> void:
	if not _alive or _dying or duration <= 0.0:
		return
	_slow_left = maxf(_slow_left, duration)
	if _speed_tween and _speed_tween.is_running():
		_speed_tween.kill()
	_speed_tween = null
	# Freeze сильнее slow по скорости
	if _freeze_left > 0.0:
		_refresh_status_modulate()
		return
	_current_speed = move_speed * 0.5
	_refresh_status_modulate()
	_update_spine_animation()


## Горящие стрелы: урон по HP каждую секунду (без отброса), пока моб жив.
## Повторный хит берёт max(dhp_per_sec). Не снимается freeze/slow.
func apply_burn(dhp_per_sec: float) -> void:
	if not _alive or _dying or dhp_per_sec <= 0.0:
		return
	_burning = true
	_burn_dhp_per_sec = maxf(_burn_dhp_per_sec, dhp_per_sec)
	_refresh_status_modulate()


func _process_burn(delta: float) -> void:
	if not _burning or _burn_dhp_per_sec <= 0.0:
		return
	if not _alive or _dying:
		return
	# Плавный урон: dhp_per_sec * delta (без тик-интервала)
	hp -= _burn_dhp_per_sec * delta
	if hp <= 0.0:
		_start_die()




func _cache_dagger_templates() -> void:
	_dagger_templates.clear()
	for c in get_children():
		if c is Sprite2D and "dagger" in str(c.name).to_lower():
			var s := c as Sprite2D
			_dagger_templates.append(s)
			s.visible = false


func _do_wall_attack_strike() -> void:
	## Есть кинжалы в сцене → бросок; нет → мили (урон сразу).
	if _dagger_templates.is_empty():
		wall_hit.emit(self, damage_to_wall)
		return
	_throw_dagger()


func _throw_dagger() -> void:
	if _dagger_templates.is_empty():
		wall_hit.emit(self, damage_to_wall)
		return
	var tmpl: Sprite2D = _dagger_templates[_dagger_throw_index % _dagger_templates.size()]
	_dagger_throw_index += 1

	var world: Node = get_parent()
	if world == null:
		world = self

	var dagger: Sprite2D = tmpl.duplicate() as Sprite2D
	world.add_child(dagger)
	dagger.global_position = tmpl.global_position
	dagger.global_scale = tmpl.global_scale
	dagger.modulate = tmpl.modulate
	dagger.visible = true
	dagger.z_index = 20

	var target := Vector2(dagger.global_position.x, _wall_y)
	var flight := maxf(dagger_flight_time, 0.05)
	var start_rot := dagger.rotation
	# Кручение в сторону броска (вниз к стене)
	var spin_dir := 1.0 if tmpl.position.x >= 0.0 else -1.0
	var end_rot := start_rot + spin_dir * TAU * dagger_spins

	var tw := dagger.create_tween()
	tw.set_parallel(true)
	tw.tween_property(dagger, "global_position", target, flight).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(dagger, "rotation", end_rot, flight).set_trans(Tween.TRANS_LINEAR)
	tw.set_parallel(false)
	tw.tween_callback(func() -> void:
		if is_instance_valid(self) and _alive and not _dying:
			wall_hit.emit(self, damage_to_wall)
		if is_instance_valid(dagger):
			dagger.queue_free()
	)


func _begin_wall_attack() -> void:
	_attacking = true
	_current_speed = 0.0
	_base_y = _stop_y
	_attack_timer = 0.0
	_attack_damage_done = false
	if _speed_tween and _speed_tween.is_running():
		_speed_tween.kill()
	_speed_tween = null
	# Зафиксировать позицию на линии атаки
	_apply_position()
	reached_wall.emit(self)  # «дошёл» — без смерти; урон идёт через wall_hit
	_play_spine_animation_once(spine_attack_animation)
	_update_spine_animation()


func _process_wall_attack(delta: float) -> void:
	# Freeze ставит атаку на паузу (горение не сбрасываем)
	if _freeze_left > 0.0:
		_freeze_left -= delta
		if _freeze_left <= 0.0:
			_freeze_left = 0.0
			_refresh_status_modulate()
		_apply_position()
		return

	_attack_timer += delta
	var moment := clampf(attack_moment, 0.0, maxf(attack_speed, 0.01))
	if not _attack_damage_done and _attack_timer >= moment:
		_attack_damage_done = true
		_do_wall_attack_strike()

	if _attack_timer >= maxf(attack_speed, 0.05):
		_attack_timer = 0.0
		_attack_damage_done = false
		_play_spine_animation_once(spine_attack_animation)

	_apply_position()


## Урон по пулам: amp→AP, mhp→MP, dhp→HP.
## HP получает урон только если AP<=0 и MP<=0 (сначала все защиты).
## direct_hp — прямой урон по HP (игнор AP/MP), из mage_magic_hp.
func take_damage(
	dhp: float = 0.0,
	mhp: float = 0.0,
	amp: float = 0.0,
	impact_direction: Vector2 = Vector2.ZERO,
	is_crit: bool = false,
	direct_hp: float = 0.0
) -> void:
	if not _alive or _dying:
		return

	if is_crit:
		_show_crit_popup()

	#var total := maxf(dhp, 0.0) + maxf(mhp, 0.0) + maxf(amp, 0.0)
	var total := maxf(maxf(dhp, 0.0), maxf(maxf(mhp, 0.0), maxf(maxf(amp, 0.0), maxf(direct_hp, 0.0))))
	if total > 0.0:
		var dir := impact_direction
		if dir.length_squared() < 0.0001:
			dir = Vector2(0, -1)  # fallback: от стены вверх
		hit(dir, total)

	# 1) броня
	if amp > 0.0 and ap > 0.0:
		var used_ap := minf(ap, amp)
		ap -= used_ap
	# 2) маг. защита
	if mhp > 0.0 and mp > 0.0:
		var used_mp := minf(mp, mhp)
		mp -= used_mp
	# 3) HP — только когда обе защиты сняты
	if dhp > 0.0 and ap <= 0.0 and mp <= 0.0:
		hp -= dhp
	# 4) прямой урон по HP (игнор защит) — mage_magic_hp
	if direct_hp > 0.0:
		hp -= direct_hp

	if hp <= 0.0:
		_start_die()


func _show_crit_popup() -> void:
	var label := Label.new()
	label.name = "CritPopup"
	label.text = "CRIT!"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.position = Vector2(-55.0, -105.0)
	label.size = Vector2(110.0, 40.0)
	label.z_index = 100
	label.add_theme_font_size_override("font_size", 62)
	label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.18, 1.0))
	label.add_theme_color_override("font_outline_color", Color(0.12, 0.07, 0.02, 1.0))
	label.add_theme_constant_override("outline_size", 5)
	add_child(label)

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y - 55.0, 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.65).set_trans(Tween.TRANS_LINEAR)
	tween.set_parallel(false)
	tween.tween_callback(label.queue_free)


func _start_die() -> void:
	_alive = false
	_dying = true

	if _hit_tween and _hit_tween.is_running():
		_hit_tween.kill()
	if _speed_tween and _speed_tween.is_running():
		_speed_tween.kill()
	_current_speed = 0.0

	if is_in_group("enemies"):
		remove_from_group("enemies")

	_play_spine_animation_once(spine_die_animation)
	died.emit(self)

	var wait := _die_anim_duration()
	await get_tree().create_timer(wait).timeout
	if not is_instance_valid(self):
		return
	# Пропадание по альфе после анимации смерти
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, die_fade_duration)
	await fade.finished
	if is_instance_valid(self):
		queue_free()


func _die_anim_duration() -> float:
	if spine != null and spine.has_method("get_skeleton"):
		var sk = spine.get_skeleton()
		if sk != null and sk.has_method("get_data"):
			var data = sk.get_data()
			if data != null and data.has_method("find_animation"):
				var anim = data.find_animation(spine_die_animation)
				if anim != null:
					if "duration" in anim:
						return maxf(float(anim.duration), 0.05)
					if anim.has_method("get_duration"):
						return maxf(float(anim.get_duration()), 0.05)
	return die_fallback_duration


## Запускает Spine-анимацию, если она отличается от текущей (loop).
func _play_spine_animation(animation_name: String) -> void:
	if _spine_state == null:
		return

	if _current_spine_animation == animation_name:
		return

	_spine_state.set_animation(animation_name, true, 0)
	_current_spine_animation = animation_name


## One-shot (die) — всегда с loop=false.
func _play_spine_animation_once(animation_name: String) -> void:
	if _spine_state == null:
		return
	_spine_state.set_animation(animation_name, false, 0)
	_current_spine_animation = animation_name


## Выбирает анимацию в зависимости от текущей скорости.
func _update_spine_animation() -> void:
	if _spine_state == null or _dying or _attacking:
		return

	if _current_speed > spine_move_threshold:
		_play_spine_animation(spine_walk_animation)
	else:
		_play_spine_animation(spine_idle_animation)
