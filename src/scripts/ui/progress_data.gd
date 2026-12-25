extends Node

## Сохранение прогресса: user://mtd_progress.cfg

const SAVE_PATH := "user://mtd_progress.cfg"

var gold: int = 0
## Мета-валюта кузницы (Forge).
var gems: int = 0
## Максимальный открытый номер уровня (1 = только первый).
var max_unlocked_level: int = 1
var selected_level: int = 1
var sfx_on: bool = true
var music_on: bool = true
var language: String = "en"  # en | ru
var player_id: String = ""

## id апгрейда кузницы → купленный ранг (0 = не куплен).
var forge_ranks: Dictionary = {}
## global level_id → лучшие звёзды 0..3
var level_stars: Dictionary = {}
## global level_id → true, если был clear на 100% wall HP
var level_perfect: Dictionary = {}

signal gold_changed(value: int)
signal gems_changed(value: int)
signal progress_changed
signal forge_changed


func _ready() -> void:
	if player_id.is_empty():
		player_id = _make_player_id()
	load_save()


func _make_player_id() -> String:
	return "MTD-%s" % str(Time.get_unix_time_from_system()).sha256_text().substr(0, 12).to_upper()


func max_level_available() -> int:
	return WaveData.max_level()


func is_unlocked(level_id: int) -> bool:
	## Строго последовательно: только 1..max_unlocked_level
	return level_id >= 1 and level_id <= max_unlocked_level and level_id <= max_level_available()


func select_level(level_id: int) -> void:
	if not is_unlocked(level_id):
		return
	selected_level = level_id
	save()
	progress_changed.emit()


func unlock_through(level_id: int) -> void:
	var cap := max_level_available()
	var n := clampi(level_id, 1, cap)
	if n > max_unlocked_level:
		max_unlocked_level = n
	if selected_level < max_unlocked_level:
		selected_level = max_unlocked_level
	save()
	progress_changed.emit()


func add_gold(amount: int) -> void:
	gold = maxi(0, gold + amount)
	gold_changed.emit(gold)
	save()


func set_gold(value: int) -> void:
	gold = maxi(0, value)
	gold_changed.emit(gold)
	save()


func add_gems(amount: int) -> void:
	gems = maxi(0, gems + amount)
	gems_changed.emit(gems)
	save()


func set_gems(value: int) -> void:
	gems = maxi(0, value)
	gems_changed.emit(gems)
	save()


func get_level_stars(level_id: int) -> int:
	return int(level_stars.get(level_id, 0))


func is_level_perfect(level_id: int) -> bool:
	return bool(level_perfect.get(level_id, false))


## Пороги/награды звёзд (не из economy.tsv — файл не трогаем).
const STAR_PCT_1 := 40.0
const STAR_PCT_2 := 70.0
const GEMS_STAR_1 := 6
const GEMS_STAR_2 := 8
const GEMS_STAR_3 := 10
const GEMS_PERFECT_BONUS := 3
const GEMS_UPGRADE_1_TO_2 := 2
const GEMS_UPGRADE_2_TO_3 := 4


func stars_for_wall_pct(pct: float) -> int:
	## 1–40 → 1★, 41–70 → 2★, 71–99 → 3★, 100 → 3★ (+ perfect отдельно)
	if pct <= 0.0:
		return 0
	if pct <= STAR_PCT_1:
		return 1
	if pct <= STAR_PCT_2:
		return 2
	return 3


func gems_for_stars(stars: int) -> int:
	if stars <= 0:
		return 0
	if stars == 1:
		return GEMS_STAR_1
	if stars == 2:
		return GEMS_STAR_2
	return GEMS_STAR_3


## Результат прохождения: звёзды по % HP стены + гемы (первый раз / улучшение).
## Возвращает { stars, perfect, gems_gained, prev_stars }
func apply_level_result(level_id: int, wall_hp_pct: float) -> Dictionary:
	var stars := stars_for_wall_pct(wall_hp_pct)
	var perfect := wall_hp_pct >= 99.999
	var prev_stars := get_level_stars(level_id)
	var prev_perfect := is_level_perfect(level_id)
	var gems_gained := 0

	if stars > prev_stars:
		if prev_stars <= 0:
			## Первый раз — полная награда за достигнутую звезду
			gems_gained += gems_for_stars(stars)
		else:
			## Улучшение: только дельты 1→2 и 2→3
			if prev_stars < 2 and stars >= 2:
				gems_gained += GEMS_UPGRADE_1_TO_2
			if prev_stars < 3 and stars >= 3:
				gems_gained += GEMS_UPGRADE_2_TO_3
		level_stars[level_id] = stars

	if perfect and not prev_perfect:
		gems_gained += GEMS_PERFECT_BONUS
		level_perfect[level_id] = true

	if gems_gained > 0:
		add_gems(gems_gained)
	else:
		save()
		progress_changed.emit()

	return {
		"stars": stars,
		"perfect": perfect,
		"gems_gained": gems_gained,
		"prev_stars": prev_stars,
	}


func forge_rank(id: String) -> int:
	return int(forge_ranks.get(id, 0))


func forge_is_owned(id: String) -> bool:
	return forge_rank(id) >= 1


func forge_is_unlocked(id: String) -> bool:
	var u: Dictionary = GameData.forge_upgrade(id)
	if u.is_empty():
		return false
	return max_unlocked_level >= int(u.get("unlock_level", 1))


func forge_is_maxed(id: String) -> bool:
	var u: Dictionary = GameData.forge_upgrade(id)
	if u.is_empty():
		return true
	return forge_rank(id) >= int(u.get("max_rank", 0))


func forge_next_cost(id: String) -> int:
	if forge_is_maxed(id):
		return 0
	return GameData.forge_cost(id, forge_rank(id))


func can_buy_forge(id: String) -> bool:
	if not forge_is_unlocked(id):
		return false
	if forge_is_maxed(id):
		return false
	return gems >= forge_next_cost(id)


func buy_forge(id: String) -> bool:
	if not can_buy_forge(id):
		return false
	var cost := forge_next_cost(id)
	gems = maxi(0, gems - cost)
	forge_ranks[id] = forge_rank(id) + 1
	gems_changed.emit(gems)
	forge_changed.emit()
	progress_changed.emit()
	save()
	return true


func unit_forge_multipliers(unit_type: String) -> Dictionary:
	return GameData.forge_multiplier_for_unit(unit_type, forge_ranks)


func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "gold", gold)
	cfg.set_value("progress", "gems", gems)
	cfg.set_value("progress", "max_unlocked_level", max_unlocked_level)
	cfg.set_value("progress", "selected_level", selected_level)
	cfg.set_value("settings", "sfx_on", sfx_on)
	cfg.set_value("settings", "music_on", music_on)
	cfg.set_value("settings", "language", language)
	cfg.set_value("player", "id", player_id)
	var parts: PackedStringArray = PackedStringArray()
	for k in forge_ranks.keys():
		var r := int(forge_ranks[k])
		if r > 0:
			parts.append("%s:%d" % [str(k), r])
	cfg.set_value("forge", "ranks", ",".join(parts))
	## stars: "1:3,2:1,..."
	var star_parts: PackedStringArray = PackedStringArray()
	for k in level_stars.keys():
		var s := int(level_stars[k])
		if s > 0:
			star_parts.append("%d:%d" % [int(k), s])
	cfg.set_value("levels", "stars", ",".join(star_parts))
	## perfect: "1,5,12"
	var perf: PackedStringArray = PackedStringArray()
	for k in level_perfect.keys():
		if bool(level_perfect[k]):
			perf.append(str(int(k)))
	cfg.set_value("levels", "perfect", ",".join(perf))
	cfg.save(SAVE_PATH)


func load_save() -> void:
	var cfg := ConfigFile.new()
	var start_gems := int(GameData.start_gems_value())
	if cfg.load(SAVE_PATH) != OK:
		gems = start_gems
		save()
		gold_changed.emit(gold)
		gems_changed.emit(gems)
		progress_changed.emit()
		forge_changed.emit()
		return
	gold = int(cfg.get_value("progress", "gold", 0))
	if cfg.has_section_key("progress", "gems"):
		gems = int(cfg.get_value("progress", "gems", 0))
	else:
		gems = start_gems
	max_unlocked_level = int(cfg.get_value("progress", "max_unlocked_level", 1))
	selected_level = int(cfg.get_value("progress", "selected_level", 1))
	sfx_on = bool(cfg.get_value("settings", "sfx_on", true))
	music_on = bool(cfg.get_value("settings", "music_on", true))
	language = str(cfg.get_value("settings", "language", "en"))
	player_id = str(cfg.get_value("player", "id", player_id))
	max_unlocked_level = maxi(1, max_unlocked_level)
	selected_level = clampi(selected_level, 1, maxi(max_unlocked_level, 1))
	forge_ranks = {}
	var ranks_str := str(cfg.get_value("forge", "ranks", ""))
	if not ranks_str.is_empty():
		for part in ranks_str.split(","):
			var kv := part.strip_edges().split(":")
			if kv.size() >= 2:
				forge_ranks[str(kv[0])] = int(kv[1])
	level_stars = {}
	var stars_str := str(cfg.get_value("levels", "stars", ""))
	if not stars_str.is_empty():
		for part in stars_str.split(","):
			var kv := part.strip_edges().split(":")
			if kv.size() >= 2:
				level_stars[int(kv[0])] = int(kv[1])
	level_perfect = {}
	var perf_str := str(cfg.get_value("levels", "perfect", ""))
	if not perf_str.is_empty():
		for part in perf_str.split(","):
			var id_s := part.strip_edges()
			if id_s.is_valid_int():
				level_perfect[int(id_s)] = true
	gold_changed.emit(gold)
	gems_changed.emit(gems)
	progress_changed.emit()
	forge_changed.emit()
