class_name MissionRules
extends RefCounted

## HOOK-08: Data-driven Mission Special Rules (M00..M10), objective side-effects,
## 0-AP auto-evacuation, M06 supplies, M07 Grindhouse, M08 Bunker, M09 recruitment,
## and global win/loss evaluation (H8-01..H8-06, ADJ-03/18/19/20/21).


static func setup_mission_rules(state: CoreState.GameState, mcfg: Dictionary, rng: RandomNumberGenerator) -> void:
	state.zone_permanent_noise.clear()
	state.mission_counters.clear()
	state.mission_counters["zombies_escaped"] = 0
	state.mission_counters["evacuated_count"] = 0
	state.mission_counters["evacuated_supplies"] = 0
	state.mission_counters["m01_supplies_evacuated"] = false
	state.mission_counters["zombie_exit_zones"] = []
	state.mission_counters["win_conditions"] = mcfg.get("win_conditions", []).duplicate(true)
	state.mission_counters["lose_conditions"] = mcfg.get("lose_conditions", []).duplicate(true)
	state.mission_counters["objectives_meta"] = {}

	for ob_v: Variant in mcfg.get("objectives", []):
		var ob: Dictionary = ob_v
		(state.mission_counters["objectives_meta"] as Dictionary)[String(ob.get("id", ""))] = ob.duplicate(true)

	# Permanent noise & M07 zombie exits
	var z_exits: Array[String] = []
	for pnz_v: Variant in mcfg.get("permanent_noise_zones", []):
		var pnz: Dictionary = pnz_v
		var zid: String = state.resolve_zone_id("%s:%s" % [String(pnz.get("tile_id", "")), String(pnz.get("zone_id", ""))])
		state.zone_permanent_noise[zid] = int(pnz.get("noise_tokens", 7))
		if bool(pnz.get("is_zombie_exit", false)):
			z_exits.append(zid)
	state.mission_counters["zombie_exit_zones"] = z_exits

	# No-search zones (M06)
	var ns_list: Array[String] = []
	for nsz_v: Variant in mcfg.get("no_search_zones", []):
		var nsz: Dictionary = nsz_v
		ns_list.append(state.resolve_zone_id("%s:%s" % [String(nsz.get("tile_id", "")), String(nsz.get("zone_id", ""))]))
	if not ns_list.is_empty():
		state.mission_special_rules["no_search_zones"] = ns_list

	# Exit zone / Bunker zone / Player start
	for key: String in ["exit_zone", "bunker_zone", "player_start"]:
		var zd: Variant = mcfg.get(key, null)
		if typeof(zd) == TYPE_DICTIONARY and not (zd as Dictionary).is_empty():
			var d: Dictionary = zd
			state.mission_counters[key] = state.resolve_zone_id("%s:%s" % [String(d.get("tile_id", "")), String(d.get("zone_id", ""))])

	# M09 hidden objectives pool (3 neutral + 1 blue)
	var hpool: Dictionary = mcfg.get("special_rules", {}).get("hidden_objectives_pool", {})
	if not hpool.is_empty():
		var deck: Array[String] = []
		for _i: int in range(int(hpool.get("neutral_recruit_survivor", 0))): deck.append("neutral")
		for _j: int in range(int(hpool.get("marked_blue_no_recruit", 0))): deck.append("blue")
		DeckManager._shuffle_array(deck, rng)
		state.mission_counters["hidden_objectives_deck"] = deck


static func can_handle_command(cmd_type: String) -> bool:
	return cmd_type in ["NEUTRALIZE_SPAWN", "CAR_LOAD_SUPPLY", "CAR_UNLOAD_SUPPLY"]


static func execute_mission_command(state: CoreState.GameState, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	if sv == null or sv.status != CoreState.SurvivorStatus.ALIVE:
		return {"ok": false, "error": "SURVIVOR_NOT_ALIVE"}
	match String(cmd.get("type", "")):
		"NEUTRALIZE_SPAWN": return _do_neutralize_spawn(state, sv, cmd)
		"CAR_LOAD_SUPPLY": return _do_car_load_supply(state, sv, cmd)
		"CAR_UNLOAD_SUPPLY": return _do_car_unload_supply(state, sv, cmd)
		_: return {"ok": false, "error": "UNKNOWN_MISSION_COMMAND"}


static func on_objective_taken(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, obj_id: String, rng: RandomNumberGenerator, cmd: Dictionary = {}) -> Dictionary:
	var meta: Dictionary = (state.mission_counters.get("objectives_meta", {}) as Dictionary).get(obj_id, {})
	var effects: Dictionary = {"objective_id": obj_id}

	# M02: Medicine cabinet removes 1 wound
	if String(meta.get("effect", "")) == "remove_one_wound":
		Skills.remove_one_wound(state, sv)
		effects["healed"] = true

	# M08: Unlock doors by color & activate spawn zones by color
	var unlock_color: String = String(meta.get("unlocks_door_color", ""))
	if not unlock_color.is_empty():
		var unlocked_doors: Array[String] = []
		for d_v: Variant in state.doors.values():
			var d: CoreState.DoorState = d_v
			if d.color == unlock_color:
				d.unlock_condition = ""
				unlocked_doors.append(d.door_id)
		effects["unlocked_doors"] = unlocked_doors

	var act_spawn_color: String = String(meta.get("activates_spawn_color", ""))
	if not act_spawn_color.is_empty():
		var activated_spawns: Array[String] = []
		for sz: CoreState.SpawnZoneState in state.spawn_zones:
			if sz.color == act_spawn_color:
				sz.is_active = true
				activated_spawns.append(sz.spawn_id)
		effects["activated_spawns"] = activated_spawns

	# M09: Hidden objectives (neutral recruits unequipped survivor for fewest-survivor player, including 0-survivor players, ADJ-03/21)
	if state.mission_counters.has("hidden_objectives_deck"):
		var hdeck: Array = state.mission_counters["hidden_objectives_deck"]
		if not hdeck.is_empty():
			var revealed: String = String(hdeck.pop_front())
			effects["hidden_revealed"] = revealed
			if revealed == "neutral":
				var recruited: String = _recruit_m09_survivor(state, loader, sv.zone_id, rng, String(cmd.get("recruit_player_id", "")))
				effects["recruited_survivor"] = recruited
	return effects


static func check_auto_evacuate(state: CoreState.GameState) -> void:
	var wins: Array = state.mission_counters.get("win_conditions", [])
	var exit_z: String = String(state.mission_counters.get("exit_zone", ""))
	var start_z: String = String(state.mission_counters.get("player_start", ""))

	for wc_v: Variant in wins:
		var wc: Dictionary = wc_v
		var wtype: String = String(wc.get("type", ""))
		if wtype == "escape_exit_zone" and not exit_z.is_empty():
			var need_objs: bool = _has_win_type(wins, "take_all_objectives")
			if need_objs and not _all_required_objectives_taken(state):
				continue
			var need_items: bool = bool(wc.get("carry_required_items", false))
			var req_items: Array = _get_required_items(wins)
			for sv_v: Variant in state.survivors.values():
				var sv: CoreState.SurvivorState = sv_v
				if sv.status == CoreState.SurvivorStatus.ALIVE and sv.zone_id == exit_z:
					if not need_items or _survivor_has_all_items(sv, req_items):
						sv.status = CoreState.SurvivorStatus.EXITED_BOARD
						sv.zone_id = ""
						state.mission_counters["evacuated_count"] = int(state.mission_counters.get("evacuated_count", 0)) + 1
						if need_items:
							state.mission_counters["m01_supplies_evacuated"] = true
		elif wtype == "load_supplies_in_cars_and_exit" and not exit_z.is_empty():
			for car: CoreState.CarState in state.cars:
				if car.exited_board or car.zone_id != exit_z:
					continue
				var has_alive: bool = false
				for seat_sid: String in car.seats:
					if not seat_sid.is_empty() and state.survivors.has(seat_sid):
						var ps: CoreState.SurvivorState = state.survivors[seat_sid]
						if ps.status == CoreState.SurvivorStatus.ALIVE:
							has_alive = true
				if has_alive:
					car.exited_board = true
					state.mission_counters["evacuated_supplies"] = int(state.mission_counters.get("evacuated_supplies", 0)) + car.stored_supplies.size()
					for seat_sid: String in car.seats:
						if not seat_sid.is_empty() and state.survivors.has(seat_sid):
							var ps2: CoreState.SurvivorState = state.survivors[seat_sid]
							if ps2.status == CoreState.SurvivorStatus.ALIVE:
								ps2.status = CoreState.SurvivorStatus.EXITED_BOARD
								ps2.zone_id = ""
								ps2.car_id = ""
								ps2.car_seat = CoreState.CarSeat.NONE
								state.mission_counters["evacuated_count"] = int(state.mission_counters.get("evacuated_count", 0)) + 1
		elif wtype == "evacuate_to_starting_zone" and not start_z.is_empty():
			if not _all_required_objectives_taken(state):
				continue
			for sv_v: Variant in state.survivors.values():
				var sv: CoreState.SurvivorState = sv_v
				if sv.status == CoreState.SurvivorStatus.ALIVE and sv.zone_id == start_z:
					sv.status = CoreState.SurvivorStatus.EXITED_BOARD
					sv.zone_id = ""
					state.mission_counters["evacuated_count"] = int(state.mission_counters.get("evacuated_count", 0)) + 1


static func evaluate_win_loss(state: CoreState.GameState) -> void:
	check_auto_evacuate(state)

	# 1. Check VICTORY first (SPEC_LOCK H8-06)
	var wins: Array = state.mission_counters.get("win_conditions", [])
	if not wins.is_empty():
		var all_met: bool = true
		for wc_v: Variant in wins:
			if not _check_single_win(state, wc_v as Dictionary):
				all_met = false
				break
		if all_met:
			state.game_result = CoreState.GameResult.VICTORY
			state.current_phase = CoreState.Phase.GAME_OVER
			return

	# 2. Check mission-specific DEFEAT (e.g., M07 4 escaped zombies, ADJ-20)
	for lc_v: Variant in state.mission_counters.get("lose_conditions", []):
		var lc: Dictionary = lc_v
		if String(lc.get("type", "")) == "zombies_escaped":
			if int(state.mission_counters.get("zombies_escaped", 0)) >= int(lc.get("threshold", 4)):
				state.game_result = CoreState.GameResult.DEFEAT
				state.current_phase = CoreState.Phase.GAME_OVER
				return


static func _check_single_win(state: CoreState.GameState, wc: Dictionary) -> bool:
	var wtype: String = String(wc.get("type", ""))
	match wtype:
		"take_all_objectives":
			return _all_required_objectives_taken(state)
		"collect_required_items":
			if bool(state.mission_counters.get("m01_supplies_evacuated", false)):
				return true
			var req: Array = wc.get("items", [])
			for sv_v: Variant in state.survivors.values():
				var sv: CoreState.SurvivorState = sv_v
				if sv.status == CoreState.SurvivorStatus.ALIVE and _survivor_has_all_items(sv, req):
					return true
			return false
		"escape_exit_zone":
			if bool(wc.get("all_survivors", false)):
				# ADJ-18: All remaining ALIVE survivors reached Exit (casualties permitted)
				var alive_on_board: int = _count_alive(state)
				var evac: int = int(state.mission_counters.get("evacuated_count", 0))
				return alive_on_board == 0 and evac >= 1
			return int(state.mission_counters.get("evacuated_count", 0)) >= int(wc.get("min_survivors", 1))
		"any_survivor_reach_danger_level":
			var thr: int = int(wc.get("xp_threshold", 43))
			for sv_v: Variant in state.survivors.values():
				var sv: CoreState.SurvivorState = sv_v
				if sv.status == CoreState.SurvivorStatus.ALIVE and sv.xp >= thr:
					return true
			return false
		"all_survivors_clear_same_spawn_zone":
			var alive_svs: Array[CoreState.SurvivorState] = []
			for sv_v: Variant in state.survivors.values():
				var sv: CoreState.SurvivorState = sv_v
				if sv.status == CoreState.SurvivorStatus.ALIVE: alive_svs.append(sv)
			if alive_svs.is_empty(): return false
			var zid: String = alive_svs[0].zone_id
			for sv: CoreState.SurvivorState in alive_svs:
				if sv.zone_id != zid: return false
			var is_spawn: bool = false
			for sz: CoreState.SpawnZoneState in state.spawn_zones:
				if sz.zone_id == zid: is_spawn = true
			return is_spawn and Actions._zombies_in_zone(state, zid) == 0
		"load_supplies_in_cars_and_exit":
			var min_sup: int = int(wc.get("min_supply_cards", 6))
			return int(state.mission_counters.get("evacuated_supplies", 0)) >= min_sup and int(state.mission_counters.get("evacuated_count", 0)) >= 1
		"neutralize_all_spawn_zones":
			if state.spawn_zones.is_empty(): return false
			for sz: CoreState.SpawnZoneState in state.spawn_zones:
				if sz.is_active: return false
			return true
		"occupy_and_clean_zone":
			var bz: String = state.resolve_zone_id("%s:%s" % [String(wc.get("tile_id", "")), String(wc.get("zone_id", ""))])
			if Actions._zombies_in_zone(state, bz) > 0: return false
			var cnt: int = 0
			for sv_v: Variant in state.survivors.values():
				var sv: CoreState.SurvivorState = sv_v
				if sv.status == CoreState.SurvivorStatus.ALIVE and sv.zone_id == bz: cnt += 1
			return cnt >= int(wc.get("min_survivors", 1))
		"evacuate_to_starting_zone":
			var by_p: Dictionary = wc.get("required_by_players", {})
			var p_cnt: int = maxi(1, state.player_order.size())
			var need: int = int(by_p.get(str(p_cnt), 4))
			return int(state.mission_counters.get("evacuated_count", 0)) >= need
		_:
			return false


static func _do_neutralize_spawn(state: CoreState.GameState, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	if sv.ap_remaining < 1: return {"ok": false, "error": "NOT_ENOUGH_AP"}
	if Actions._zombies_in_zone(state, sv.zone_id) > 0: return {"ok": false, "error": "ZOMBIES_IN_ZONE"}
	var want_id: String = String(cmd.get("spawn_id", ""))
	for sz: CoreState.SpawnZoneState in state.spawn_zones:
		if sz.is_active and sz.zone_id == sv.zone_id and (want_id.is_empty() or sz.spawn_id == want_id):
			sv.ap_remaining -= 1
			sz.is_active = false
			return {"ok": true, "neutralized_spawn_id": sz.spawn_id}
	return {"ok": false, "error": "NO_ACTIVE_SPAWN_IN_ZONE"}


static func _do_car_load_supply(state: CoreState.GameState, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	if sv.ap_remaining < 1: return {"ok": false, "error": "NOT_ENOUGH_AP"}
	var car: CoreState.CarState = Actions._find_car_in_zone(state, sv.zone_id, String(cmd.get("car_id", "")))
	if car == null: return {"ok": false, "error": "NO_CAR_IN_ZONE"}
	var iid: String = String(cmd.get("instance_id", ""))
	var card: CoreState.EquipmentInstance = Actions._remove_card_by_instance(sv, iid)
	if card == null: return {"ok": false, "error": "CARD_NOT_FOUND"}
	sv.ap_remaining -= 1
	car.stored_supplies.append(card)
	return {"ok": true, "car_id": car.car_id, "stored_count": car.stored_supplies.size()}


static func _do_car_unload_supply(state: CoreState.GameState, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	if sv.ap_remaining < 1: return {"ok": false, "error": "NOT_ENOUGH_AP"}
	var car: CoreState.CarState = Actions._find_car_in_zone(state, sv.zone_id, String(cmd.get("car_id", "")))
	if car == null or car.stored_supplies.is_empty(): return {"ok": false, "error": "NO_SUPPLY_IN_CAR"}
	var card: CoreState.EquipmentInstance = car.stored_supplies.pop_back()
	sv.ap_remaining -= 1
	Actions._add_card_to_survivor(sv, card)
	return {"ok": true, "unloaded": card.card_id}


static func _recruit_m09_survivor(state: CoreState.GameState, loader: DataLoader, zone_id: String, rng: RandomNumberGenerator, preferred_pid: String) -> String:
	var best_pid: String = preferred_pid
	if best_pid.is_empty() or not (best_pid in state.player_order):
		var min_cnt: int = 999
		for pid: String in state.player_order:
			var cnt: int = 0
			for sv_v: Variant in state.survivors.values():
				var sv: CoreState.SurvivorState = sv_v
				if sv.owner_player_id == pid and sv.status == CoreState.SurvivorStatus.ALIVE: cnt += 1
			if cnt < min_cnt:
				min_cnt = cnt
				best_pid = pid

	var unused: Array[String] = []
	for sid_v: Variant in loader.survivors_by_id.keys():
		var sid: String = String(sid_v)
		if not state.survivors.has(sid): unused.append(sid)
	unused.sort()
	if unused.is_empty():
		return ""
	var picked_sid: String = unused[rng.randi_range(0, unused.size() - 1)]
	# ADJ-21: Recruited survivor starts COMPLETELY UNEQUIPPED (no Starts with a [Equipment])
	var nsv: CoreState.SurvivorState = CoreState.SurvivorState.new(picked_sid, best_pid)
	nsv.zone_id = zone_id
	var sdef: Dictionary = loader.get_survivor_def(picked_sid)
	for bsk_v: Variant in sdef.get("skills", {}).get("blue", []):
		nsv.unlocked_skills.append(String(bsk_v))
	state.survivors[picked_sid] = nsv
	return picked_sid


static func _all_required_objectives_taken(state: CoreState.GameState) -> bool:
	var metas: Dictionary = state.mission_counters.get("objectives_meta", {})
	for ob: CoreState.ObjectiveState in state.objective_tokens:
		var m: Dictionary = metas.get(ob.objective_id, {})
		if bool(m.get("required_for_win", true)) and not ob.taken:
			return false
	return true


static func _has_win_type(wins: Array, t: String) -> bool:
	for wc_v: Variant in wins:
		if String((wc_v as Dictionary).get("type", "")) == t: return true
	return false


static func _get_required_items(wins: Array) -> Array:
	for wc_v: Variant in wins:
		var wc: Dictionary = wc_v
		if String(wc.get("type", "")) == "collect_required_items":
			return wc.get("items", [])
	return []


static func _survivor_has_all_items(sv: CoreState.SurvivorState, req: Array) -> bool:
	var owned: Dictionary = {}
	for inst: CoreState.EquipmentInstance in sv.hand_slots + sv.reserve_slots:
		if inst != null: owned[inst.card_id] = true
	for r_v: Variant in req:
		if not owned.has(String(r_v)): return false
	return true


static func _count_alive(state: CoreState.GameState) -> int:
	var c: int = 0
	for sv_v: Variant in state.survivors.values():
		if (sv_v as CoreState.SurvivorState).status == CoreState.SurvivorStatus.ALIVE: c += 1
	return c
