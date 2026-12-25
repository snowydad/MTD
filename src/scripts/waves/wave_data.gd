class_name WaveData
extends RefCounted

## Уровни пачками по главам:
##   assets/data/levels/levels_001.tsv  (глава 1)
##   assets/data/levels/levels_002.tsv  (глава 2)
## В файле колонка level = ЛОКАЛЬНЫЙ номер 1..6 внутри главы.
## Глобальный id = (chapter - 1) * 6 + local_level.
## Грузим все levels_XXX.tsv, сортировка по XXX.

const LEVELS_DIR := "res://assets/data/levels/"
const LEVELS_PER_CHAPTER := 6
const LEGACY_LEVELS_FILE := "res://assets/data/levels.tsv"

static var _raw_rows: Array = []
## global level_id → true
static var _level_ids: Dictionary = {}
## global level_id → chapter_id
static var _level_chapter: Dictionary = {}
## chapter_id → Array[global level_id]
static var _chapter_levels: Dictionary = {}
static var _chapter_ids: Array = []
static var _file_loaded: bool = false

static var _waves: Array = []
static var _level_built: bool = false
static var _level_id: int = 1


static func levels_path() -> String:
	return LEVELS_DIR


static func level_path(_level_id_arg: int = -1) -> String:
	_ensure_file_loaded()
	var ch := chapter_for_level(_level_id_arg if _level_id_arg > 0 else _level_id)
	if ch > 0:
		return "%slevels_%03d.tsv" % [LEVELS_DIR, ch]
	return LEGACY_LEVELS_FILE


static func set_level(level_id: int) -> void:
	_level_id = maxi(level_id, 1)
	_level_built = false
	_waves = []
	_ensure_level_built()


static func current_level() -> int:
	return _level_id


static func max_level() -> int:
	_ensure_file_loaded()
	var n := 0
	for k in _level_ids.keys():
		n = maxi(n, int(k))
	return n


static func has_level(level_id: int) -> bool:
	_ensure_file_loaded()
	return _level_ids.has(level_id)


static func next_level_id() -> int:
	_ensure_file_loaded()
	var nxt := _level_id + 1
	if has_level(nxt):
		return nxt
	return _level_id


static func all_level_ids() -> Array:
	_ensure_file_loaded()
	var ids: Array = _level_ids.keys()
	ids.sort()
	return ids


static func levels_per_chapter() -> int:
	return LEVELS_PER_CHAPTER


static func chapter_count() -> int:
	_ensure_file_loaded()
	return _chapter_ids.size()


static func all_chapter_ids() -> Array:
	_ensure_file_loaded()
	return _chapter_ids.duplicate()


static func chapter_for_level(level_id: int) -> int:
	_ensure_file_loaded()
	if _level_chapter.has(level_id):
		return int(_level_chapter[level_id])
	## fallback по формуле
	if level_id < 1:
		return 0
	return int(ceili(float(level_id) / float(LEVELS_PER_CHAPTER)))


static func local_level_index(level_id: int) -> int:
	## 1..LEVELS_PER_CHAPTER внутри главы
	_ensure_file_loaded()
	var ch := chapter_for_level(level_id)
	if ch < 1:
		return level_id
	return level_id - (ch - 1) * LEVELS_PER_CHAPTER


static func global_level_id(chapter_id: int, local_level: int) -> int:
	return (chapter_id - 1) * LEVELS_PER_CHAPTER + local_level


static func levels_in_chapter(chapter_id: int) -> Array:
	_ensure_file_loaded()
	if not _chapter_levels.has(chapter_id):
		return []
	return (_chapter_levels[chapter_id] as Array).duplicate()


static func _list_chapter_files() -> Array:
	var found: Array = []
	var seen_chapters: Dictionary = {}
	var dir := DirAccess.open(LEVELS_DIR)
	if dir == null:
		return found
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir():
			var lower := fname.to_lower()
			if lower.begins_with("levels_") and lower.ends_with(".tsv"):
				var num_str := lower.trim_prefix("levels_").trim_suffix(".tsv")
				if num_str.is_valid_int():
					var ch := int(num_str)
					if ch >= 1 and not seen_chapters.has(ch):
						seen_chapters[ch] = true
						found.append({
							"chapter": ch,
							"path": LEVELS_DIR + fname,
						})
		fname = dir.get_next()
	dir.list_dir_end()
	found.sort_custom(func(a, b): return int(a["chapter"]) < int(b["chapter"]))
	return found


static func _ensure_file_loaded() -> void:
	if _file_loaded:
		return
	_file_loaded = true
	_raw_rows = []
	_level_ids = {}
	_level_chapter = {}
	_chapter_levels = {}
	_chapter_ids = []

	var files := _list_chapter_files()
	if files.is_empty():
		if FileAccess.file_exists(LEGACY_LEVELS_FILE):
			## Legacy: level column already global
			_load_one_file(LEGACY_LEVELS_FILE, 0)
		else:
			push_error("WaveData: нет levels_XXX.tsv в " + LEVELS_DIR)
		_finalize_chapters()
		return

	for entry in files:
		_load_one_file(str(entry["path"]), int(entry["chapter"]))
	_finalize_chapters()
	print("WaveData: глав=", _chapter_ids.size(), " уровней=", _level_ids.size(), " строк=", _raw_rows.size())


static func _row_key(lid: int, wid: int, sid: String, etype: String, delay: float, count: int, interval: float) -> String:
	return "%d|%d|%s|%s|%.4f|%d|%.4f" % [lid, wid, sid, etype, delay, count, interval]


static func _load_one_file(path: String, chapter_id: int) -> void:
	## chapter_id == 0 → legacy, level column already global
	if not FileAccess.file_exists(path):
		push_error("WaveData: нет файла " + path)
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("WaveData: не открыть " + path)
		return

	var header_line := f.get_line().strip_edges()
	if header_line.is_empty():
		f.close()
		push_error("WaveData: пустой TSV " + path)
		return

	var rows_here := 0
	var seen_keys: Dictionary = {}
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var cols := _parse_tsv_line(line)
		if cols.size() < 7:
			push_warning("WaveData: пропуск строки (мало колонок): " + line)
			continue

		var local_or_global := int(cols[0])
		var wid := int(cols[1])
		var sid := String(cols[2])
		var etype := String(cols[3]).to_lower()
		var delay := float(cols[4])
		var count := int(cols[5])
		var interval := float(cols[6])
		var x_min := 35.0
		var x_max := 1100.0
		if cols.size() >= 9:
			x_min = float(cols[7])
			x_max = float(cols[8])

		if local_or_global < 1 or wid < 1:
			push_warning("WaveData: пропуск строки (level/wave < 1): " + line)
			continue

		var lid: int
		var ch: int
		if chapter_id >= 1:
			## local 1..N → global
			var local_lv := local_or_global
			if local_lv < 1 or local_lv > LEVELS_PER_CHAPTER:
				push_warning("WaveData: local level %d вне 1..%d в %s" % [local_lv, LEVELS_PER_CHAPTER, path])
			lid = global_level_id(chapter_id, local_lv)
			ch = chapter_id
		else:
			lid = local_or_global
			ch = int(ceili(float(lid) / float(LEVELS_PER_CHAPTER)))

		var key := _row_key(lid, wid, sid, etype, delay, count, interval)
		if seen_keys.has(key):
			continue
		seen_keys[key] = true

		_level_ids[lid] = true
		_level_chapter[lid] = ch
		if not _chapter_levels.has(ch):
			_chapter_levels[ch] = []
		var arr: Array = _chapter_levels[ch]
		if not arr.has(lid):
			arr.append(lid)

		_raw_rows.append({
			"level": lid,
			"wave": wid,
			"subwave": sid,
			"type": etype,
			"delay": delay,
			"count": count,
			"interval": interval,
			"spawn_x_min": x_min,
			"spawn_x_max": x_max,
			"chapter": ch,
		})
		rows_here += 1

	f.close()
	print("WaveData: ", path, " chapter=", chapter_id, " строк=", rows_here)


static func _finalize_chapters() -> void:
	_chapter_ids = _chapter_levels.keys()
	_chapter_ids.sort()
	for ch in _chapter_ids:
		var arr: Array = _chapter_levels[ch]
		arr.sort()
		_chapter_levels[ch] = arr


static func _ensure_level_built() -> void:
	if _level_built:
		return
	_ensure_file_loaded()
	_level_built = true
	_waves = []

	var by_wave: Dictionary = {}

	for row in _raw_rows:
		if int(row["level"]) != _level_id:
			continue
		var wid: int = int(row["wave"])
		var sid: String = str(row["subwave"])

		if not by_wave.has(wid):
			by_wave[wid] = {
				"id": wid,
				"name": "Wave %d" % wid,
				"_subs": {},
			}

		var subs: Dictionary = by_wave[wid]["_subs"]
		if not subs.has(sid):
			subs[sid] = []
		subs[sid].append({
			"type": str(row["type"]),
			"delay": float(row["delay"]),
			"count": int(row["count"]),
			"interval": float(row["interval"]),
			"spawn_x_min": float(row["spawn_x_min"]),
			"spawn_x_max": float(row["spawn_x_max"]),
		})

	var ids: Array = by_wave.keys()
	ids.sort()
	for wid in ids:
		var w: Dictionary = by_wave[wid]
		var subs: Dictionary = w["_subs"]
		var sub_ids: Array = subs.keys()
		sub_ids.sort()
		var subwaves: Array = []
		for sid in sub_ids:
			subwaves.append({
				"id": str(sid),
				"entries": subs[sid],
			})
		_waves.append({
			"id": int(w["id"]),
			"name": str(w["name"]),
			"subwaves": subwaves,
		})

	print("WaveData: level ", _level_id, " → волн: ", _waves.size())


static func _parse_tsv_line(line: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for part in line.split("\t"):
		out.append(part.strip_edges())
	return out


static func reload() -> void:
	_file_loaded = false
	_level_built = false
	_raw_rows = []
	_level_ids = {}
	_level_chapter = {}
	_chapter_levels = {}
	_chapter_ids = []
	_waves = []
	_ensure_level_built()


static func wave_count() -> int:
	_ensure_level_built()
	return _waves.size()


static func get_wave(index: int) -> Dictionary:
	_ensure_level_built()
	if index < 0 or index >= _waves.size():
		return {}
	return _waves[index]


static func total_enemies_in_wave(wave: Dictionary) -> int:
	var total := 0
	for sw in wave.get("subwaves", []):
		for e in sw.get("entries", []):
			total += int(e.get("count", 0))
	return total
