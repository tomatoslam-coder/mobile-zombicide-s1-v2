class_name DataLoader
extends RefCounted

## Dynamic JSON loader, indexer, and schema validator for Mobile Zombicide S1 v2.
## Zero UI dependencies; reads all definitions from res://data/*.json.

var base_dir: String = "res://data"

var ruleset: Dictionary = {}
var equipment_raw: Dictionary = {}
var equipment_items: Array = []
var derived_items: Array = []
var equipment_by_id: Dictionary = {}
var crafting_recipes: Array = []

var spawn_raw: Dictionary = {}
var spawn_cards_by_id: Dictionary = {}

var survivors_raw: Dictionary = {}
var survivors_by_id: Dictionary = {}

var tiles_raw: Dictionary = {}
var tiles_by_id: Dictionary = {}

var missions_by_id: Dictionary = {}
var last_errors: Array[String] = []


func _init(p_base_dir: String = "res://data") -> void:
	base_dir = p_base_dir


func load_all(default_mission_id: String = "00") -> bool:
	last_errors.clear()
	ruleset = _load_json_first(["ruleset_s1.json"])
	equipment_raw = _load_json_first(["equipment_s1.json", "equipment_s1_v2.json"])
	spawn_raw = _load_json_first(["spawn_s1.json"])
	survivors_raw = _load_json_first(["survivors_s1.json"])
	tiles_raw = _load_json_first(["zombicide_s1_tiles.json", "tiles_s1.json"])

	if not last_errors.is_empty():
		return false

	_index_equipment()
	_index_spawn_cards()
	_index_survivors()
	_index_tiles()

	if not default_mission_id.is_empty():
		load_mission(default_mission_id)

	var report: Dictionary = validate()
	return bool(report.get("ok", false))


func load_mission(mission_id: String) -> Dictionary:
	var padded: String = mission_id.pad_zeros(2) if mission_id.length() < 2 else mission_id
	var file_name: String = "mission_s1_m%s.json" % padded
	var data: Dictionary = _load_json_file(base_dir.path_join(file_name))
	if data.is_empty():
		return {}
	var mid: String = String(data.get("mission_id", padded))
	missions_by_id[mid] = data
	return data


func get_equipment_def(card_id: String) -> Dictionary:
	return equipment_by_id.get(card_id, {})


func get_spawn_card(card_id: int) -> Dictionary:
	return spawn_cards_by_id.get(card_id, {})


func get_tile_def(tile_id: String) -> Dictionary:
	return tiles_by_id.get(tile_id, {})


func get_survivor_def(survivor_id: String) -> Dictionary:
	return survivors_by_id.get(survivor_id, {})


func get_mission_def(mission_id: String) -> Dictionary:
	if missions_by_id.has(mission_id):
		return missions_by_id[mission_id]
	return load_mission(mission_id)


func validate() -> Dictionary:
	var errors: Array[String] = last_errors.duplicate()
	var stats: Dictionary = {
		"equipment_physical_total": 0,
		"equipment_type_count": equipment_items.size(),
		"derived_item_count": derived_items.size(),
		"spawn_card_count": spawn_cards_by_id.size(),
		"survivor_count": survivors_by_id.size(),
		"tile_count": tiles_by_id.size(),
	}

	_validate_equipment(errors, stats)
	_validate_spawn_deck(errors)
	_validate_tiles(errors)
	_validate_missions(errors)

	last_errors = errors
	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"stats": stats,
	}


func _load_json_first(candidates: Array[String]) -> Dictionary:
	for rel_name: String in candidates:
		var path: String = base_dir.path_join(rel_name)
		if FileAccess.file_exists(path):
			return _load_json_file(path)
	last_errors.append("Missing required JSON file (tried: %s)" % ", ".join(candidates))
	return {}


func _load_json_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		last_errors.append("File not found: %s" % path)
		return {}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		last_errors.append("Failed to open file: %s" % path)
		return {}
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		last_errors.append("Invalid JSON root (expected Object): %s" % path)
		return {}
	return parsed as Dictionary


func _index_equipment() -> void:
	equipment_items = equipment_raw.get("items", [])
	derived_items = equipment_raw.get("derived_items", [])
	crafting_recipes = equipment_raw.get("crafting_recipes", [])
	equipment_by_id.clear()
	for item_v: Variant in equipment_items:
		var item: Dictionary = item_v
		equipment_by_id[String(item.get("id", ""))] = item
	for derived_v: Variant in derived_items:
		var derived: Dictionary = derived_v
		equipment_by_id[String(derived.get("id", ""))] = derived


func _index_spawn_cards() -> void:
	spawn_cards_by_id.clear()
	var cards: Array = spawn_raw.get("cards", [])
	for card_v: Variant in cards:
		var card: Dictionary = card_v
		var cid: int = int(card.get("id", -1))
		spawn_cards_by_id[cid] = card


func _index_survivors() -> void:
	survivors_by_id.clear()
	var list: Array = survivors_raw.get("survivors", [])
	for sv_v: Variant in list:
		var sv: Dictionary = sv_v
		survivors_by_id[String(sv.get("id", ""))] = sv


func _index_tiles() -> void:
	tiles_by_id.clear()
	var raw_tiles: Variant = tiles_raw.get("tiles", {})
	if typeof(raw_tiles) == TYPE_DICTIONARY:
		var dict_tiles: Dictionary = raw_tiles
		for tid_v: Variant in dict_tiles.keys():
			var tid: String = String(tid_v)
			tiles_by_id[tid] = dict_tiles[tid]
	elif typeof(raw_tiles) == TYPE_ARRAY:
		var arr_tiles: Array = raw_tiles
		for t_v: Variant in arr_tiles:
			var t: Dictionary = t_v
			var tid: String = String(t.get("tile_id", t.get("id", "")))
			tiles_by_id[tid] = t


func _validate_equipment(errors: Array[String], stats: Dictionary) -> void:
	var total_cards: int = 0
	for item_v: Variant in equipment_items:
		var item: Dictionary = item_v
		var item_id: String = String(item.get("id", ""))
		var cnt: int = int(item.get("count", 0))
		if cnt <= 0:
			errors.append("Equipment '%s' has non-positive count: %d" % [item_id, cnt])
		total_cards += cnt
		if bool(item.get("starting_pool", false)):
			var spc: int = int(item.get("starting_pool_count", 0))
			if spc <= 0 or spc > cnt:
				errors.append("Equipment '%s' invalid starting_pool_count=%d (count=%d)" % [item_id, spc, cnt])
		if bool(item.get("can_open_door", false)) and not item.has("open_door_noisy"):
			errors.append("Equipment '%s' missing open_door_noisy field" % item_id)

	stats["equipment_physical_total"] = total_cards
	if total_cards != 62:
		errors.append("Expected 62 physical equipment cards, got %d" % total_cards)

	var fire_axe: Dictionary = equipment_by_id.get("fire_axe", {})
	if fire_axe.is_empty() or not bool(fire_axe.get("open_door_noisy", false)):
		errors.append("ADJ-27 violation: fire_axe.open_door_noisy must be true")

	var sniper: Dictionary = equipment_by_id.get("sniper_rifle", {})
	if sniper.is_empty() or not bool(sniper.get("virtual", false)):
		errors.append("ADJ-31 violation: virtual derived item sniper_rifle missing")


func _validate_spawn_deck(errors: Array[String]) -> void:
	if spawn_cards_by_id.size() != 42:
		errors.append("Expected 42 zombie spawn cards, got %d" % spawn_cards_by_id.size())
	for expected_id: int in range(1, 43):
		if not spawn_cards_by_id.has(expected_id):
			errors.append("Missing zombie spawn card id=%d (must be contiguous 1..42)" % expected_id)


func _validate_tiles(errors: Array[String]) -> void:
	if tiles_by_id.is_empty():
		errors.append("Tiles database is empty")
		return
	for tid_v: Variant in tiles_by_id.keys():
		var tid: String = String(tid_v)
		var tile: Dictionary = tiles_by_id[tid]
		if not tile.has("zones") or typeof(tile["zones"]) != TYPE_ARRAY:
			errors.append("Tile '%s' missing zones array" % tid)


func _validate_missions(errors: Array[String]) -> void:
	for mid_v: Variant in missions_by_id.keys():
		var mid: String = String(mid_v)
		var mission: Dictionary = missions_by_id[mid]
		var layout: Array = mission.get("layout", [])
		for entry_v: Variant in layout:
			var entry: Dictionary = entry_v
			var tid: String = String(entry.get("tile_id", ""))
			if not tiles_by_id.has(tid):
				errors.append("Mission '%s' references unknown tile '%s'" % [mid, tid])
