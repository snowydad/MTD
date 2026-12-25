class_name GameData
extends RefCounted

## Читает TSV/JSON из assets/data/. Править таблицы, не код.

const ENEMIES_PATH := "res://assets/data/enemies.tsv"
const ECONOMY_PATH := "res://assets/data/economy.tsv"
const UNITS_DIR := "res://assets/data/units/"
## Базовые файлы юнитов (не апгрейды): units/archer.json и т.п.
const UNIT_BASE_NAMES := ["archer", "mage", "cannon"]
## Новая кузница (buy-once):
const FORGE_UPGRADES_PATH := "res://assets/data/forge_upgrades_new.tsv"
const FORGE_ORDER_PATH := "res://assets/data/forge_order.tsv"
const FORGE_STRINGS_PATH := "res://assets/data/forge_strings.tsv"
## Юнит → уровень мета-прогресса, с которого он открыт в бою.
const UNIT_OPEN_DEFAULTS := {"archer": 1, "mage": 2, "cannon": 3}

static var _enemies: Dictionary = {}
static var _economy: Dictionary = {}
static var _units: Dictionary = {}
## id → { id, category, cost, icon, name_ru, name_en, desc_ru, desc_en, max_rank }
static var _forge: Dictionary = {}
## Глобальный порядок id (из forge_order.tsv).
static var _forge_order: Array = []
## category → Array[id] в порядке сверху вниз.
static var _forge_by_category: Dictionary = {}
## unit → open_level (meta progress)
static var _unit_open: Dictionary = {}
static var _loaded: bool = false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_enemies = {}
	_economy = {}
	_forge = {}
	_forge_order = []
	_unit_open = {}
	_load_enemies()
	_load_economy()
	_load_units()
	_load_forge()


static func reload() -> void:
	_loaded = false
	_ensure()


static func _load_enemies() -> void:
	if not FileAccess.file_exists(ENEMIES_PATH):
		push_error("GameData: нет " + ENEMIES_PATH)
		return
	var f := FileAccess.open(ENEMIES_PATH, FileAccess.READ)
	if f == null:
		return
	f.get_line()
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var c := line.split("\t")
		if c.size() < 9:
			continue
		var t := c[0].strip_edges().to_lower()
		_enemies[t] = {
			"max_hp": float(c[1]),
			"max_ap": float(c[2]),
			"max_mp": float(c[3]),
			"move_speed": float(c[4]),
			"damage_to_wall": float(c[5]),
			"gold_reward": int(c[6]),
			"zigzag_amplitude": float(c[7]),
			"zigzag_frequency": float(c[8]),
			"wall_attack": float(c[9]) if c.size() >= 10 else 0.0,
			"attack_speed": float(c[10]) if c.size() >= 11 else 1.0,
			"attack_moment": float(c[11]) if c.size() >= 12 else 0.25,
		}
	f.close()
	print("GameData: enemies ", _enemies.keys())


static func _load_economy() -> void:
	if not FileAccess.file_exists(ECONOMY_PATH):
		push_error("GameData: нет " + ECONOMY_PATH)
		return
	var f := FileAccess.open(ECONOMY_PATH, FileAccess.READ)
	if f == null:
		return
	f.get_line()
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var c := line.split("\t")
		if c.size() < 2:
			continue
		_economy[c[0].strip_edges()] = c[1].strip_edges()
	f.close()
	print("GameData: economy ", _economy)


static func enemy_stats(type: String) -> Dictionary:
	_ensure()
	return _enemies.get(type.to_lower(), {})


static func gold_for(type: String) -> int:
	var s := enemy_stats(type)
	if s.has("gold_reward"):
		return int(s["gold_reward"])
	return 0


static func apply_to_enemy(enemy: Node, type: String) -> void:
	## Без typehint Enemy — иначе цикл class_name GameData ↔ Enemy.
	var s := enemy_stats(type)
	if s.is_empty() or enemy == null:
		return
	enemy.set("max_hp", float(s["max_hp"]))
	enemy.set("max_ap", float(s.get("max_ap", 0.0)))
	enemy.set("max_mp", float(s.get("max_mp", 0.0)))
	enemy.set("move_speed", float(s["move_speed"]))
	enemy.set("damage_to_wall", float(s["damage_to_wall"]))
	enemy.set("gold_reward", int(s["gold_reward"]))
	enemy.set("zigzag_amplitude", float(s["zigzag_amplitude"]))
	enemy.set("zigzag_frequency", float(s["zigzag_frequency"]))
	enemy.set("wall_attack", float(s.get("wall_attack", 0.0)))
	enemy.set("attack_speed", float(s.get("attack_speed", 1.0)))
	enemy.set("attack_moment", float(s.get("attack_moment", 0.25)))
	enemy.set("hp", float(s["max_hp"]))
	enemy.set("ap", float(s.get("max_ap", 0.0)))
	enemy.set("mp", float(s.get("max_mp", 0.0)))


static func _load_units() -> void:
	_units = {} 
	for tname in ["archer", "mage", "cannon"]:
		var path: String = UNITS_DIR + tname + ".json"
		if not FileAccess.file_exists(path):
			push_error("GameData: нет " + path)
			continue
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			push_error("GameData: не удалось открыть " + path)
			continue
		var data = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(data) != TYPE_DICTIONARY:
			push_error("GameData: " + path + " — ожидался объект")
			continue
		_units[tname] = {}
		for lv_key in data.keys():
			var st = data[lv_key]
			if typeof(st) != TYPE_DICTIONARY:
				continue
			# legacy "damage" → dhp if dhp missing
			var dhp_v := float(st.get("dhp", st.get("damage", 0.0)))
			_units[tname][str(lv_key)] = {
				"dhp": dhp_v,
				"mhp": float(st.get("mhp", 0.0)),
				"amp": float(st.get("amp", 0.0)),
				"attack_speed": float(st.get("attack_speed", 1.0)),
				"range": float(st.get("range", 300.0)),
				"splash_radius": float(st.get("splash_radius", 0.0)),
			}
	print("GameData: units ", _units.keys())


static func unit_stats(type: String, level: int = 1) -> Dictionary:
	_ensure()
	var tname := type.to_lower()
	if not _units.has(tname):
		return {}
	var levels: Dictionary = _units[tname]
	var key := str(level)
	if levels.has(key):
		return levels[key]
	var best := 0
	for k in levels.keys():
		var lv := int(k)
		if lv <= level and lv > best:
			best = lv
	if best > 0:
		return levels[str(best)]
	return {}


static func perk_cost_base() -> int:
	_ensure()
	return int(_economy.get("perk_cost", "50"))


static func perk_cost_step() -> int:
	_ensure()
	return int(_economy.get("perk_cost_step", "5"))


static func perk_bonus() -> float:
	_ensure()
	return float(_economy.get("perk_bonus", "0.10"))


static func perk_cost() -> int:
	return perk_cost_base()


static func unit_cost_step() -> int:
	_ensure()
	return int(_economy.get("unit_cost_step", "6"))


static func unit_cost_base(type: String) -> int:
	_ensure()
	var t := type.to_lower()
	var key := "unit_cost_%s" % t
	if t == "cannon" or t == "mortar":
		key = "unit_cost_mortar"
	return int(_economy.get(key, "6"))


static func start_gems_value() -> int:
	_ensure()
	return int(_economy.get("start_gems_value", "10"))


static func star_pct_1() -> float:
	_ensure()
	return float(_economy.get("star_pct_1", "40"))


static func star_pct_2() -> float:
	_ensure()
	return float(_economy.get("star_pct_2", "70"))


static func star_pct_3() -> float:
	_ensure()
	return float(_economy.get("star_pct_3", "99"))


static func gems_star_1() -> int:
	_ensure()
	return int(_economy.get("gems_star_1", "6"))


static func gems_star_2() -> int:
	_ensure()
	return int(_economy.get("gems_star_2", "8"))


static func gems_star_3() -> int:
	_ensure()
	return int(_economy.get("gems_star_3", "10"))


static func gems_perfect_bonus() -> int:
	_ensure()
	return int(_economy.get("gems_perfect_bonus", "3"))


static func gems_upgrade_1_to_2() -> int:
	_ensure()
	return int(_economy.get("gems_upgrade_1_to_2", "2"))


static func gems_upgrade_2_to_3() -> int:
	_ensure()
	return int(_economy.get("gems_upgrade_2_to_3", "4"))


static func stars_for_wall_pct(pct: float) -> int:
	## 1–40 → 1★, 41–70 → 2★, 71–99 → 3★, 100 → 3★ (+ perfect отдельно)
	if pct <= 0.0:
		return 0
	if pct <= star_pct_1():
		return 1
	if pct <= star_pct_2():
		return 2
	return 3


static func gems_for_stars(stars: int) -> int:
	match clampi(stars, 0, 3):
		1:
			return gems_star_1()
		2:
			return gems_star_2()
		3:
			return gems_star_3()
		_:
			return 0


static func _load_forge() -> void:
	_forge = {}
	_forge_order = []
	_forge_by_category = {}
	_unit_open = UNIT_OPEN_DEFAULTS.duplicate()

	## 1) cost/icon из forge_upgrades_new.tsv
	if FileAccess.file_exists(FORGE_UPGRADES_PATH):
		var f := FileAccess.open(FORGE_UPGRADES_PATH, FileAccess.READ)
		if f != null:
			f.get_line()  # header
			while not f.eof_reached():
				var line := f.get_line().strip_edges()
				if line.is_empty() or line.begins_with("#"):
					continue
				var c := line.split("\t")
				if c.size() < 3:
					continue
				var id := c[0].strip_edges()
				var category := c[1].strip_edges().to_lower()
				if category == "mortar":
					category = "cannon"
				var cost := int(c[2])
				var icon := id
				if c.size() >= 4:
					icon = c[3].strip_edges()
				_forge[id] = {
					"id": id,
					"category": category,
					"unit": category,  ## совместимость со старым кодом
					"cost": cost,
					"cost_base": cost,
					"cost_step": 0,
					"icon": icon,
					"max_rank": 1,
					"unlock_level": 1,
					"name_ru": id,
					"name_en": id,
					"desc_ru": "",
					"desc_en": "",
					"label": id,
				}
			f.close()
	else:
		push_warning("GameData: нет " + FORGE_UPGRADES_PATH)

	## 2) порядок из forge_order.tsv (источник истины для порядка и категорий)
	if FileAccess.file_exists(FORGE_ORDER_PATH):
		var fo := FileAccess.open(FORGE_ORDER_PATH, FileAccess.READ)
		if fo != null:
			fo.get_line()
			while not fo.eof_reached():
				var line := fo.get_line().strip_edges()
				if line.is_empty() or line.begins_with("#"):
					continue
				var c := line.split("\t")
				if c.size() < 2:
					continue
				var category := c[0].strip_edges().to_lower()
				if category == "mortar":
					category = "cannon"
				var id := c[1].strip_edges()
				if not _forge.has(id):
					## id есть в order, но нет в upgrades — создаём заглушку
					_forge[id] = {
						"id": id,
						"category": category,
						"unit": category,
						"cost": 50,
						"cost_base": 50,
						"cost_step": 0,
						"icon": id,
						"max_rank": 1,
						"unlock_level": 1,
						"name_ru": id,
						"name_en": id,
						"desc_ru": "",
						"desc_en": "",
						"label": id,
					}
				else:
					_forge[id]["category"] = category
					_forge[id]["unit"] = category
				_forge_order.append(id)
				if not _forge_by_category.has(category):
					_forge_by_category[category] = []
				_forge_by_category[category].append(id)
			fo.close()
	else:
		## fallback: порядок как в upgrades-файле
		for id in _forge.keys():
			_forge_order.append(id)
			var cat := str(_forge[id].get("category", "archer"))
			if not _forge_by_category.has(cat):
				_forge_by_category[cat] = []
			_forge_by_category[cat].append(id)

	## 3) строки из forge_strings.tsv — ПОСЛЕ order, чтобы все id получили name/desc
	_apply_forge_strings()

	## 4) игровые параметры апгрейдов: units/<id>.json (свободный JSON, формат A)
	_load_forge_params()
	print("GameData: forge ", _forge_order, " by_cat ", _forge_by_category.keys(), " unit_open ", _unit_open)


static func _apply_forge_strings() -> void:
	## name_ru/en + desc_ru/en из forge_strings.tsv.
	if not FileAccess.file_exists(FORGE_STRINGS_PATH):
		push_warning("GameData: нет " + FORGE_STRINGS_PATH)
		return
	var fs := FileAccess.open(FORGE_STRINGS_PATH, FileAccess.READ)
	if fs == null:
		return
	fs.get_line()  # header
	var applied := 0
	while not fs.eof_reached():
		var line := fs.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var c := line.split("\t")
		if c.size() < 2:
			continue
		var id := c[0].strip_edges()
		if not _forge.has(id):
			push_warning("GameData: forge_strings id не найден в upgrades/order: " + id)
			continue
		var e: Dictionary = _forge[id]
		e["name_ru"] = c[1].strip_edges() if c.size() > 1 else id
		e["name_en"] = c[2].strip_edges() if c.size() > 2 else e["name_ru"]
		e["desc_ru"] = c[3].strip_edges() if c.size() > 3 else ""
		e["desc_en"] = c[4].strip_edges() if c.size() > 4 else e["desc_ru"]
		e["label"] = e["name_en"]
		applied += 1
	fs.close()
	print("GameData: forge_strings applied ", applied)


static func _load_forge_params() -> void:
	## Для каждого id кузницы, если есть units/<id>.json и это не база юнита — кладём в entry["params"].
	for id in _forge.keys():
		var sid := str(id)
		if sid in UNIT_BASE_NAMES:
			continue
		var path := UNITS_DIR + sid + ".json"
		if not FileAccess.file_exists(path):
			_forge[sid]["params"] = {}
			continue
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			_forge[sid]["params"] = {}
			continue
		var data = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(data) != TYPE_DICTIONARY:
			push_warning("GameData: %s — ожидался объект JSON" % path)
			_forge[sid]["params"] = {}
			continue
		_forge[sid]["params"] = data
		print("GameData: forge params ", sid, " → ", data)


static func forge_params(id: String) -> Dictionary:
	## Игровые параметры апгрейда из units/<id>.json (пустой Dictionary, если файла нет).
	_ensure()
	var u: Dictionary = _forge.get(id, {})
	if u.is_empty():
		return {}
	var p = u.get("params", {})
	if typeof(p) != TYPE_DICTIONARY:
		return {}
	return (p as Dictionary).duplicate(true)


static func forge_upgrade_ids() -> Array:
	_ensure()
	return _forge_order.duplicate()


static func forge_categories() -> Array:
	_ensure()
	return _forge_by_category.keys()


static func forge_ids_for_category(category: String) -> Array:
	_ensure()
	var cat := category.to_lower()
	if cat == "mortar":
		cat = "cannon"
	return (_forge_by_category.get(cat, []) as Array).duplicate()


static func forge_upgrade(id: String) -> Dictionary:
	_ensure()
	return _forge.get(id, {})


static func forge_cost(id: String, current_rank: int = 0) -> int:
	## Buy-once: цена одна. current_rank >= 1 → уже куплено → 0.
	var u := forge_upgrade(id)
	if u.is_empty():
		return 0
	if current_rank >= int(u.get("max_rank", 1)):
		return 0
	return int(u.get("cost", u.get("cost_base", 50)))


static func forge_display_name(id: String, lang: String = "en") -> String:
	var u := forge_upgrade(id)
	if u.is_empty():
		return id
	if lang == "ru":
		return str(u.get("name_ru", u.get("name_en", id)))
	return str(u.get("name_en", u.get("name_ru", id)))


static func forge_description(id: String, lang: String = "en") -> String:
	var u := forge_upgrade(id)
	if u.is_empty():
		return ""
	if lang == "ru":
		return str(u.get("desc_ru", u.get("desc_en", "")))
	return str(u.get("desc_en", u.get("desc_ru", "")))


## Индекс апгрейда внутри категории (0 = верхний). -1 если нет.
static func forge_index_in_category(id: String) -> int:
	var u := forge_upgrade(id)
	if u.is_empty():
		return -1
	var cat := str(u.get("category", ""))
	var arr: Array = _forge_by_category.get(cat, [])
	return arr.find(id)


## Предыдущий id в той же категории (для sequential unlock). "" если первый.
static func forge_previous_in_category(id: String) -> String:
	var idx := forge_index_in_category(id)
	if idx <= 0:
		return ""
	var u := forge_upgrade(id)
	var cat := str(u.get("category", ""))
	var arr: Array = _forge_by_category.get(cat, [])
	return str(arr[idx - 1])


static func forge_multiplier_for_unit(unit: String, ranks: Dictionary) -> Dictionary:
	## Пока новые апгрейды не дают range/fire_rate множители.
	## Оставляем API, чтобы unit.gd не падал.
	_ensure()
	return {"range": 1.0, "fire_rate": 1.0}


static func unit_open_level(unit: String) -> int:
	_ensure()
	var t := unit.to_lower()
	if t == "mortar":
		t = "cannon"
	return int(_unit_open.get(t, 1))


## Уровень меты, с которого открыта категория кузницы (archer/mage/cannon).
## wall/extra — с 1-го уровня.
static func forge_category_open_level(category: String) -> int:
	var cat := category.to_lower()
	if cat == "mortar":
		cat = "cannon"
	if cat in ["archer", "mage", "cannon"]:
		return unit_open_level(cat)
	return 1


static func is_unit_open(unit: String, meta_level: int) -> bool:
	## Юнит доступен в бою / forge, если прогресс >= open_level.
	return meta_level >= unit_open_level(unit)
