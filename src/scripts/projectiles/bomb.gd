extends Node2D

## Бомба мортиры: навес + урон по площади. Размер от уровня.

const Z_PROJECTILE := 25
const Z_DECOR := 10
const EXPLOSION_SCENE := preload("res://src/scenes/projectiles/bomb_explosion.tscn")

@export var max_speed: float = 480.0
@export var min_flight_time: float = 0.4
@export var max_flight_time: float = 1.5
@export var arc_height: float = 140.0
@export var arc_dist_factor: float = 0.18
@export var lead_factor: float = 0.3
@export var hit_radius: float = 36.0
@export var stuck_lifetime: float = 2.5
## Сколько секунд воронка плавно гаснет после взрыва.
@export var crater_fade_time: float = 2.5
## Вращение в полёте (рад/сек). Эмиттер шлейфа — child, крутится вместе с бомбой.
@export var spin_speed: float = 10.0

var dhp: float = 0.0
var mhp: float = 0.0
var amp: float = 0.0
var splash_radius: float = 90.0
var accuracy: float = 1.0
var level: int = 1
var _target: Enemy = null
var _from: Vector2 = Vector2.ZERO
var _to: Vector2 = Vector2.ZERO
var _arc: float = 0.0
var _duration: float = 0.6
var _elapsed: float = 0.0
var _prev: Vector2 = Vector2.ZERO
var _last_dir: Vector2 = Vector2(0, -1)
var _flying: bool = true

@onready var sprite: Sprite2D = $Sprite2D
@onready var trail: GPUParticles2D = get_node_or_null("GPUParticles2D") as GPUParticles2D
@onready var crater: Sprite2D = get_node_or_null("BombCrater") as Sprite2D


func launch(from_global: Vector2, target: Enemy, p_dhp: float = 0.0, p_mhp: float = 0.0, p_amp: float = 0.0, acc: float = 1.0, lvl: int = 1, splash: float = 90.0) -> void:
	global_position = from_global
	_from = from_global
	_prev = from_global
	dhp = p_dhp
	mhp = p_mhp
	amp = p_amp
	accuracy = maxf(acc, 0.05)
	level = lvl
	splash_radius = splash
	_target = target
	_flying = true
	_elapsed = 0.0
	rotation = 0.0
	z_index = Z_PROJECTILE
	_apply_level_look()
	if crater != null:
		crater.visible = false
		crater.modulate.a = 1.0
	if trail != null:
		trail.emitting = true
		# local_coords: false - not to drug particles
		trail.local_coords = false

	_to = _aim(from_global, target, 0.7)
	_finalize()
	_to = _aim(from_global, target, _duration)
	_finalize()


func _apply_level_look() -> void:
	if sprite == null and has_node("Sprite2D"):
		sprite = $Sprite2D
	if sprite == null:
		return
	var s := 0.85 + (level - 1) * 0.3
	sprite.scale = Vector2(s, s)
	match level:
		1:
			sprite.modulate = Color(1.0, 0.85, 0.5)
		2:
			sprite.modulate = Color(1.0, 0.55, 0.25)
		_:
			sprite.modulate = Color(1.0, 0.3, 0.15)


func _finalize() -> void:
	var dist := _from.distance_to(_to)
	_duration = clampf(dist / maxf(max_speed, 1.0), min_flight_time, max_flight_time)
	_arc = minf(arc_height, dist * arc_dist_factor)


func _aim(from: Vector2, target: Enemy, flight_t: float) -> Vector2:
	if not is_instance_valid(target):
		return from + Vector2(0, -350)
	var p := target.global_position
	var lead_spd: float = target.get_lead_speed() if target.has_method("get_lead_speed") else target.move_speed
	p.y += lead_spd * flight_t * lead_factor
	var miss := 50.0 / (accuracy * accuracy)
	p.x += randf_range(-miss, miss)
	if p.y > from.y - 16.0:
		p.y = from.y - 48.0
	return p


func _point(u: float) -> Vector2:
	u = clampf(u, 0.0, 1.0)
	var p := _from.lerp(_to, u)
	p.y -= _arc * sin(PI * u)
	return p


func _process(delta: float) -> void:
	if not _flying:
		return

	_elapsed += delta
	var u := clampf(_elapsed / maxf(_duration, 0.001), 0.0, 1.0)
	var pos := _point(u)
	var d := pos - _prev
	_prev = pos
	global_position = pos
	if d.length_squared() > 0.2:
		_last_dir = d
	# Крутим всю бомбу (Sprite + GPUParticles2D child со смещением вверх).
	rotation += spin_speed * delta

	if _try_hit():
		return
	if u >= 1.0:
		_detonate(null)


func _try_hit() -> bool:
	if is_instance_valid(_target) and _target._alive:
		if global_position.distance_to(_target.global_position) <= hit_radius:
			_detonate(_target)
			return true
	for node in get_tree().get_nodes_in_group("enemies"):
		var e := node as Enemy
		if e and e._alive and global_position.distance_to(e.global_position) <= hit_radius:
			_detonate(e)
			return true
	return false


## Взрыв: FX + урон + воронка, бомба сразу исчезает.
func _detonate(primary: Enemy) -> void:
	if not _flying:
		return
	_flying = false
	_explode(primary)
	_detach_trail()
	_leave_crater()
	queue_free()


func _explode(primary: Enemy) -> void:
	var origin := global_position
	_spawn_explosion(origin)
	for node in get_tree().get_nodes_in_group("enemies"):
		var e := node as Enemy
		if e == null or not e._alive:
			continue
		if origin.distance_to(e.global_position) <= splash_radius:
			e.take_damage(dhp, mhp, amp, _last_dir)
			if e.has_method("apply_slow"):
				e.apply_slow(float(level))


func _spawn_explosion(at: Vector2) -> void:
	var fx: Node2D = EXPLOSION_SCENE.instantiate()
	var parent := get_tree().current_scene
	if parent == null:
		parent = get_parent()
	if parent == null:
		return
	parent.add_child(fx)
	fx.global_position = at
	fx.z_index = 25#Z_DECOR
	var particles := fx.get_node_or_null("GPUParticles2D") as GPUParticles2D
	if particles != null:
		particles.emitting = true
		particles.finished.connect(fx.queue_free)
	else:
		# fallback если сцена без частиц
		fx.queue_free.call_deferred()


## Переносит BombCrater в сцену, показывает и плавно гасит по альфе.
func _leave_crater() -> void:
	if crater == null:
		return
	var parent := get_tree().current_scene
	if parent == null:
		parent = get_parent()
	if parent == null:
		return
	var world_pos := crater.global_position
	# Сброс поворота родителя, чтобы воронка лежала ровно на поле.
	var world_rot := 0.0
	remove_child(crater)
	parent.add_child(crater)
	crater.global_position = world_pos
	crater.rotation = world_rot
	crater.z_index = 0#Z_DECOR
	crater.visible = true
	crater.modulate.a = 1.0
	var fade := maxf(crater_fade_time, 0.05)
	var tw := crater.create_tween()
	tw.tween_property(crater, "modulate:a", 0.0, fade)
	tw.finished.connect(crater.queue_free)


func _detach_trail() -> void:
	if trail == null:
		return

	var particles := trail
	var parent := get_tree().current_scene
	if parent == null:
		parent = get_parent()
	if parent == null:
		return

	# Подключаем удаление до остановки эмиссии:
	# finished сработает, когда последние частицы закончат Lifetime.
	if not particles.finished.is_connected(particles.queue_free):
		particles.finished.connect(particles.queue_free, CONNECT_ONE_SHOT)

	# local_coords = false: уже выпущенные частицы находятся в мировых
	# координатах и после отделения не должны следовать за бомбой.
	particles.reparent(parent, true)
	particles.top_level = true
	particles.global_rotation = 0.0
	particles.emitting = false		
