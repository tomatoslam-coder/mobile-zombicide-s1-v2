class_name DeckManager
extends RefCounted

## HOOK-06 & HOOK-07: Equipment deck, Zombie spawn deck, reshuffle exclusions,
## Fatty escorts, Abomination uniqueness, Extra Activation, and Manhole spawns.
## Zero UI dependencies; 100% data-driven from res://data/*.json.

const DANGER_KEYS: Array[String] = ["blue", "yellow", "orange", "red"]


static func init_decks(state: CoreState.GameState, loader: DataLoader, mission_cfg: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	state.equipment_deck.clear()
	state.equipment_discard.clear()
	state.pimpmobile_pool.clear()
	state.molotov_supply.clear()
	state.wounded_supply.clear()
	state.zombie_deck.clear()
	state.zombie_discard.clear()

	var rules_z: Dictionary = loader.ruleset.get("zombies", {})
	state.miniature_pool.clear()
	for zt_v: Variant in rules_z.keys():
		var zt: String = String(zt_v)
		state.miniature_pool[zt] = int((rules_z[zt] as Dictionary).get("miniature_limit", 0))

	var sp_rules: Dictionary = mission_cfg.get("special_rules", {})
	var exclude_start: Array = sp_rules.get("exclude_from_starting_equipment", [])
	var top_stack_ids: Array = sp_rules.get("equipment_deck_top_stack", [])
	var starting_pool: Array[CoreState.EquipmentInstance] = []
	var top_cards: Dictionary = {}

	for item_v: Variant in loader.equipment_items:
		var item: Dictionary = item_v
		var cid: String = String(item.get("id", ""))
		var total: int = int(item.get("count", 0))
		var sp_cnt: int = int(item.get("starting_pool_count", 0)) if bool(item.get("starting_pool", false)) else 0
		var src_spec: String = String(item.get("source_special", ""))
		var in_deck: bool = bool(item.get("in_search_deck", false))

		for idx: int in range(total):
			var inst: CoreState.EquipmentInstance = CoreState.EquipmentInstance.new("%s#%d" % [cid, idx + 1], cid, true)
			if src_spec == "pimpmobile":
				state.pimpmobile_pool.append(inst)
			elif src_spec == "crafted":
				state.molotov_supply.append(inst)
			elif idx < sp_cnt:
				if cid in exclude_start:
					if cid in top_stack_ids and not top_cards.has(cid):
						top_cards[cid] = inst
					elif in_deck:
						state.equipment_deck.append(inst)
				else:
					starting_pool.append(inst)
			elif in_deck:
				state.equipment_deck.append(inst)

	_shuffle_array(state.equipment_deck, rng)
	for i: int in range(top_stack_ids.size() - 1, -1, -1):
		var tcid: String = String(top_stack_ids[i])
		if top_cards.has(tcid):
			state.equipment_deck.push_front(top_cards[tcid])

	for w_i: int in range(6):
		state.wounded_supply.append(CoreState.EquipmentInstance.new("wounded#%d" % (w_i + 1), "wounded", true))

	var custom_zids: Array = sp_rules.get("zombie_deck_ids", [])
	if not custom_zids.is_empty():
		for zid_v: Variant in custom_zids:
			state.zombie_deck.append(int(zid_v))
	else:
		for cid: int in range(1, 43):
			if loader.spawn_cards_by_id.has(cid):
				state.zombie_deck.append(cid)
	_shuffle_array(state.zombie_deck, rng)
	return {"starting_pool": starting_pool}


static func draw_equipment(state: CoreState.GameState, loader: DataLoader, rng: RandomNumberGenerator) -> CoreState.EquipmentInstance:
	if state.equipment_deck.is_empty():
		reshuffle_equipment_discard(state, loader, rng)
	if state.equipment_deck.is_empty():
		return null
	return state.equipment_deck.pop_front()


static func reshuffle_equipment_discard(state: CoreState.GameState, loader: DataLoader, rng: RandomNumberGenerator) -> void:
	var excluded: Array = loader.ruleset.get("search", {}).get("reshuffle_excluded_cards", [])
	var kept_discard: Array[CoreState.EquipmentInstance] = []
	for card: CoreState.EquipmentInstance in state.equipment_discard:
		if card.card_id in excluded:
			kept_discard.append(card)
		else:
			card.is_loaded = true
			state.equipment_deck.append(card)
	state.equipment_discard = kept_discard
	_shuffle_array(state.equipment_deck, rng)


static func draw_pimpmobile(state: CoreState.GameState, rng: RandomNumberGenerator) -> CoreState.EquipmentInstance:
	if state.pimpmobile_pool.is_empty():
		return null
	var idx: int = rng.randi_range(0, state.pimpmobile_pool.size() - 1)
	var picked: CoreState.EquipmentInstance = state.pimpmobile_pool[idx]
	state.pimpmobile_pool.remove_at(idx)
	return picked


static func draw_zombie_card(state: CoreState.GameState, rng: RandomNumberGenerator) -> int:
	if state.zombie_deck.is_empty():
		if state.zombie_discard.is_empty():
			return -1
		for cid: int in state.zombie_discard:
			state.zombie_deck.append(cid)
		state.zombie_discard.clear()
		_shuffle_array(state.zombie_deck, rng)
	var drawn: int = state.zombie_deck.pop_front()
	state.zombie_discard.append(drawn)
	return drawn


static func resolve_spawn_card(
	state: CoreState.GameState,
	loader: DataLoader,
	card_id: int,
	target_zone_id: String,
	danger_level: int,
	next_zombie_uid: Callable
) -> Dictionary:
	var card: Dictionary = loader.get_spawn_card(card_id)
	if card.is_empty():
		return {"ok": false, "error": "UNKNOWN_SPAWN_CARD"}
	var dkey: String = DANGER_KEYS[clampi(danger_level, 0, 3)]
	var lvl: Dictionary = card.get("levels", {}).get(dkey, {})
	var ltype: String = String(lvl.get("type", "none"))
	var zt_v: Variant = lvl.get("zombie_type", null)
	var ztype: String = "" if zt_v == null else String(zt_v)
	var cnt: int = int(lvl.get("count", 0))
	var cond: String = String(card.get("spawn_condition", "")) if card.get("spawn_condition", null) != null else ""

	if ltype == "none":
		return {"ok": true, "effect": "none", "card_id": card_id}

	if ltype == "extra_activation":
		var active_lvls: Array = loader.ruleset.get("zombie_phase", {}).get("extra_activation", {}).get("active_danger_levels", ["yellow", "orange", "red"])
		if dkey in active_lvls:
			state.interrupt_stack.append(CoreState.InterruptEvent.new("EXTRA_ACTIVATION", ztype, "CARD_EXTRA_ACTIVATION", {"card_id": card_id}))
		return {"ok": true, "effect": "extra_activation", "zombie_type": ztype, "card_id": card_id}

	if cond == "manhole":
		return _resolve_manhole_spawn(state, loader, ztype, cnt, card_id, next_zombie_uid)

	var zid: String = state.resolve_zone_id(target_zone_id)
	var res: Dictionary = spawn_zombies_in_zone(state, loader, zid, ztype, cnt, true, next_zombie_uid)
	res["card_id"] = card_id
	return res


static func spawn_zombies_in_zone(
	state: CoreState.GameState,
	loader: DataLoader,
	zone_id: String,
	ztype: String,
	count: int,
	with_escort: bool,
	next_zombie_uid: Callable
) -> Dictionary:
	var zid: String = state.resolve_zone_id(zone_id)
	var zrules: Dictionary = loader.ruleset.get("zombies", {}).get(ztype, {})
	var exhausted: Dictionary = {}
	var spawned: Array[String] = []

	var placed_main: int = _place_type(state, zid, ztype, count, next_zombie_uid, spawned)
	if placed_main < count:
		exhausted[ztype] = true

	if with_escort:
		var esc_type_v: Variant = zrules.get("spawn_escort_type", null)
		var esc_cnt: int = int(zrules.get("spawn_escort_count", 0))
		if esc_type_v != null and esc_cnt > 0:
			var esc_type: String = String(esc_type_v)
			var total_esc: int = count * esc_cnt
			var placed_esc: int = _place_type(state, zid, esc_type, total_esc, next_zombie_uid, spawned)
			if placed_esc < total_esc:
				exhausted[esc_type] = true

	_push_exhaustion_interrupts(state, loader, exhausted)
	return {"ok": true, "effect": "spawn", "spawned": spawned, "exhausted": exhausted.keys()}


static func _resolve_manhole_spawn(
	state: CoreState.GameState,
	loader: DataLoader,
	ztype: String,
	count_per_mh: int,
	card_id: int,
	next_zombie_uid: Callable
) -> Dictionary:
	var active_tiles: Dictionary = {}
	for sv_v: Variant in state.survivors.values():
		var sv: CoreState.SurvivorState = sv_v
		if sv.status == CoreState.SurvivorStatus.ALIVE and state.zones.has(sv.zone_id):
			for tid: String in (state.zones[sv.zone_id] as CoreState.ZoneState).tile_ids:
				active_tiles[tid] = true

	var mh_zones: Array[String] = []
	for zid_v: Variant in state.zones.keys():
		var zid: String = String(zid_v)
		var z: CoreState.ZoneState = state.zones[zid]
		if z.manhole_count <= 0:
			continue
		var on_active: bool = false
		for tid: String in z.tile_ids:
			if active_tiles.has(tid):
				on_active = true
				break
		if on_active:
			mh_zones.append(zid)
	mh_zones.sort()

	var zrules: Dictionary = loader.ruleset.get("zombies", {}).get(ztype, {})
	var esc_type_v: Variant = zrules.get("spawn_escort_type", null)
	var esc_cnt: int = int(zrules.get("spawn_escort_count", 0))
	var exhausted: Dictionary = {}
	var spawned: Array[String] = []

	for zid: String in mh_zones:
		var z: CoreState.ZoneState = state.zones[zid]
		var total_main: int = count_per_mh * z.manhole_count
		var placed_main: int = _place_type(state, zid, ztype, total_main, next_zombie_uid, spawned)
		if placed_main < total_main:
			exhausted[ztype] = true
		if esc_type_v != null and esc_cnt > 0:
			var esc_type: String = String(esc_type_v)
			var total_esc: int = total_main * esc_cnt
			var placed_esc: int = _place_type(state, zid, esc_type, total_esc, next_zombie_uid, spawned)
			if placed_esc < total_esc:
				exhausted[esc_type] = true

	_push_exhaustion_interrupts(state, loader, exhausted)
	return {"ok": true, "effect": "manhole", "card_id": card_id, "zones": mh_zones, "spawned": spawned, "exhausted": exhausted.keys()}


static func _place_type(state: CoreState.GameState, zid: String, ztype: String, count: int, next_uid: Callable, spawned_out: Array[String]) -> int:
	var avail: int = int(state.miniature_pool.get(ztype, 0))
	var to_place: int = mini(avail, count)
	for _i: int in range(to_place):
		state.miniature_pool[ztype] = int(state.miniature_pool[ztype]) - 1
		var uid: String = String(next_uid.call(ztype))
		state.active_zombies.append(CoreState.ZombieState.new(uid, ztype, zid))
		spawned_out.append(uid)
	return to_place


static func _push_exhaustion_interrupts(state: CoreState.GameState, loader: DataLoader, exhausted: Dictionary) -> void:
	if exhausted.is_empty():
		return
	var exec_order: Array = loader.ruleset.get("zombie_phase", {}).get("miniature_exhaustion", {}).get("dual_exhaustion_order", ["walker", "fatty"])
	var ordered: Array[String] = []
	for t_v: Variant in exec_order:
		var t: String = String(t_v)
		if exhausted.has(t):
			ordered.append(t)
	var extra_keys: Array[String] = []
	for k_v: Variant in exhausted.keys():
		var k: String = String(k_v)
		if not (k in ordered):
			extra_keys.append(k)
	extra_keys.sort()
	ordered.append_array(extra_keys)
	# LIFO stack: push in reverse execution order so first in exec_order pops first (ADJ-32)
	for i: int in range(ordered.size() - 1, -1, -1):
		state.interrupt_stack.append(CoreState.InterruptEvent.new("EXTRA_ACTIVATION", ordered[i], "MINIATURE_EXHAUSTION"))


static func _shuffle_array(arr: Array, rng: RandomNumberGenerator) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
