class_name Actions
extends RefCounted

## HOOK-01: Core player actions (H1-01..H1-14) and in-car restrictions (ADJ-10).
## Zero UI dependencies; 100% data-driven from res://data/*.json.


static func execute(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, cmd: Dictionary, engine: Object) -> Dictionary:
	if sv == null or sv.status != CoreState.SurvivorStatus.ALIVE:
		return {"ok": false, "error": "SURVIVOR_NOT_ALIVE"}
	var ctype: String = String(cmd.get("type", ""))
	match ctype:
		"MOVE": return _do_move(state, sv, cmd)
		"SEARCH": return _do_search(state, loader, sv, cmd, engine)
		"OPEN_DOOR": return _do_open_door(state, loader, sv, cmd)
		"REORGANIZE_TRADE": return _do_reorganize_trade(state, loader, sv, cmd)
		"MELEE_ATTACK", "RANGED_ATTACK": return Combat.resolve_attack(state, loader, sv, cmd, engine)
		"CAR_ENTER": return _do_car_enter(state, sv, cmd)
		"CAR_EXIT": return _do_car_exit(state, sv)
		"CAR_CHANGE_SEAT": return _do_car_change_seat(state, sv, cmd)
		"CAR_DRIVE": return _do_car_drive(state, loader, sv, cmd, engine)
		"TAKE_OBJECTIVE": return _do_take_objective(state, loader, sv, cmd, engine)
		"MAKE_NOISE": return _do_make_noise(state, sv)
		"RELOAD": return _do_reload(state, loader, sv, cmd)
		"PASS", "END_SURVIVOR_TURN":
			sv.ap_remaining = 0
			sv.activated_this_turn = true
			return {"ok": true, "ended_survivor": sv.survivor_id}
		_:
			return {"ok": false, "error": "UNKNOWN_COMMAND"}


static func _do_move(state: CoreState.GameState, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	if sv.car_seat != CoreState.CarSeat.NONE:
		return {"ok": false, "error": "FORBIDDEN_IN_CAR"}
	var dest: String = state.resolve_zone_id(String(cmd.get("target_zone", "")))
	if not Topology.can_walk(state, sv.zone_id, dest):
		return {"ok": false, "error": "ILLEGAL_MOVE_EDGE"}
	var z_cnt: int = _zombies_in_zone(state, sv.zone_id)
	var cost: int = 1 + (0 if "slippery" in sv.unlocked_skills else z_cnt)
	if sv.ap_remaining < cost:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}
	sv.ap_remaining -= cost
	sv.zone_id = dest
	return {"ok": true, "zone_id": dest, "ap_cost": cost}


static func _do_search(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, cmd: Dictionary, engine: Object) -> Dictionary:
	if sv.has_searched_this_turn:
		return {"ok": false, "error": "ALREADY_SEARCHED_THIS_TURN"}
	if sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}
	if _zombies_in_zone(state, sv.zone_id) > 0:
		return {"ok": false, "error": "ZOMBIES_IN_ZONE"}
	var no_search: Array = state.mission_special_rules.get("no_search_zones", [])
	for ns_v: Variant in no_search:
		if state.resolve_zone_id(String(ns_v)) == sv.zone_id:
			return {"ok": false, "error": "ZONE_NOT_SEARCHABLE"}

	var mode: String = String(cmd.get("search_mode", "auto"))
	var car: CoreState.CarState = _find_car_in_zone(state, sv.zone_id, String(cmd.get("car_id", "")))
	if mode == "auto":
		if car != null and car.car_type == "pimpmobile" and not car.pimpmobile_searched:
			mode = "pimpmobile"
		elif car != null and car.car_type == "police_car":
			mode = "police_car"
		else:
			mode = "building"

	var drawn_ids: Array[String] = []
	var aaahh_triggered: int = 0
	var interrupted: bool = false

	if mode == "pimpmobile":
		if car == null or car.car_type != "pimpmobile":
			return {"ok": false, "error": "NO_PIMPMOBILE_IN_ZONE"}
		if car.pimpmobile_searched:
			return {"ok": false, "error": "PIMPMOBILE_ALREADY_SEARCHED"}
		sv.ap_remaining -= 1
		sv.has_searched_this_turn = true
		car.pimpmobile_searched = true
		var pcard: CoreState.EquipmentInstance = DeckManager.draw_pimpmobile(state, engine.rng)
		if pcard != null:
			_add_card_to_survivor(sv, pcard)
			drawn_ids.append(pcard.card_id)
	elif mode == "police_car":
		if car == null or car.car_type != "police_car":
			return {"ok": false, "error": "NO_POLICE_CAR_IN_ZONE"}
		sv.ap_remaining -= 1
		sv.has_searched_this_turn = true
		while true:
			var card: CoreState.EquipmentInstance = DeckManager.draw_equipment(state, loader, engine.rng)
			if card == null:
				break
			var cdef: Dictionary = loader.get_equipment_def(card.card_id)
			var cat: String = String(cdef.get("category", ""))
			if cat == "event":
				state.equipment_discard.append(card)
				state.interrupt_stack.append(CoreState.InterruptEvent.new("AAAHH_SPAWN", "walker", "POLICE_CAR_SEARCH", {"zone_id": sv.zone_id}))
				aaahh_triggered += 1
				interrupted = true
				break
			elif cat == "weapon":
				_add_card_to_survivor(sv, card)
				drawn_ids.append(card.card_id)
				break
			else:
				state.equipment_discard.append(card)
	else:
		var z: CoreState.ZoneState = state.zones.get(sv.zone_id, null)
		if z == null or z.zone_type != CoreState.ZoneType.BUILDING or not z.is_searchable:
			return {"ok": false, "error": "ZONE_NOT_SEARCHABLE"}
		sv.ap_remaining -= 1
		sv.has_searched_this_turn = true
		var draw_cnt: int = 1 + _count_flashlights(sv, loader)
		for _i: int in range(draw_cnt):
			var card: CoreState.EquipmentInstance = DeckManager.draw_equipment(state, loader, engine.rng)
			if card == null:
				break
			var cdef: Dictionary = loader.get_equipment_def(card.card_id)
			if String(cdef.get("category", "")) == "event":
				state.equipment_discard.append(card)
				state.interrupt_stack.append(CoreState.InterruptEvent.new("AAAHH_SPAWN", "walker", "BUILDING_SEARCH", {"zone_id": sv.zone_id}))
				aaahh_triggered += 1
			else:
				_add_card_to_survivor(sv, card)
				drawn_ids.append(card.card_id)

	_check_inventory_overflow(state, loader, sv, engine)
	return {"ok": true, "mode": mode, "drawn": drawn_ids, "aaahh_triggered": aaahh_triggered, "interrupted": interrupted}


static func _do_open_door(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	if sv.car_seat != CoreState.CarSeat.NONE:
		return {"ok": false, "error": "FORBIDDEN_IN_CAR"}
	if sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}
	var door_id: String = String(cmd.get("door_id", ""))
	var door: CoreState.DoorState = state.doors.get(door_id, null)
	if door == null:
		return {"ok": false, "error": "UNKNOWN_DOOR"}
	if door.state == CoreState.DoorStatus.OPEN:
		return {"ok": false, "error": "DOOR_ALREADY_OPEN"}
	if door.zone_a != sv.zone_id and door.zone_b != sv.zone_id:
		return {"ok": false, "error": "DOOR_NOT_ADJACENT"}
	if not door.unlock_condition.is_empty() and not _is_objective_taken(state, door.unlock_condition):
		return {"ok": false, "error": "DOOR_LOCKED_BY_OBJECTIVE"}

	var w_def: Dictionary = _find_door_opener(sv, loader, String(cmd.get("weapon_id", "")))
	if w_def.is_empty():
		return {"ok": false, "error": "NO_DOOR_OPENING_WEAPON"}

	sv.ap_remaining -= 1
	if bool(w_def.get("open_door_noisy", false)) and not sv.ninja_silent_active:
		state.zone_noise_tokens[sv.zone_id] = int(state.zone_noise_tokens.get(sv.zone_id, 0)) + 1

	var opened_doors: Array[String] = [door.door_id]
	door.state = CoreState.DoorStatus.OPEN
	if not door.linked_door_id.is_empty() and state.doors.has(door.linked_door_id):
		var linked: CoreState.DoorState = state.doors[door.linked_door_id]
		if linked.state != CoreState.DoorStatus.OPEN:
			linked.state = CoreState.DoorStatus.OPEN
			opened_doors.append(linked.door_id)

	var revealed_buildings: Array[String] = []
	for did: String in opened_doors:
		var d: CoreState.DoorState = state.doors[did]
		for zid: String in [d.zone_a, d.zone_b]:
			var z: CoreState.ZoneState = state.zones.get(zid, null)
			if z != null and z.zone_type == CoreState.ZoneType.BUILDING and state.buildings.has(z.building_id):
				var bc: CoreState.BuildingCompartment = state.buildings[z.building_id]
				if not bc.has_been_opened:
					bc.has_been_opened = true
					revealed_buildings.append(bc.building_id)
					# Push rooms in reverse so LIFO pops in ascending zone_id order
					for i: int in range(bc.zone_ids.size() - 1, -1, -1):
						state.interrupt_stack.append(CoreState.InterruptEvent.new("BUILDING_REVEAL", "", "OPEN_DOOR", {"zone_id": bc.zone_ids[i], "building_id": bc.building_id}))

	return {"ok": true, "opened_doors": opened_doors, "revealed_buildings": revealed_buildings}


static func _do_reorganize_trade(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	var is_free: bool = bool(cmd.get("free_op", false))
	if not is_free and sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}

	if cmd.has("craft_recipe_id"):
		var cres: Dictionary = _craft_item(state, loader, sv, String(cmd["craft_recipe_id"]))
		if not bool(cres.get("ok", false)):
			return cres
		if not is_free:
			sv.ap_remaining -= 1
		return cres

	if cmd.has("trade_partner_id"):
		var pid: String = String(cmd["trade_partner_id"])
		var partner: CoreState.SurvivorState = state.survivors.get(pid, null)
		if partner == null or partner.status != CoreState.SurvivorStatus.ALIVE or partner.zone_id != sv.zone_id:
			return {"ok": false, "error": "INVALID_TRADE_PARTNER"}
		for gid_v: Variant in cmd.get("give_ids", []):
			var card: CoreState.EquipmentInstance = _remove_card_by_instance(sv, String(gid_v))
			if card != null and card.card_id != "wounded":
				_add_card_to_survivor(partner, card)
		for tid_v: Variant in cmd.get("take_ids", []):
			var card2: CoreState.EquipmentInstance = _remove_card_by_instance(partner, String(tid_v))
			if card2 != null and card2.card_id != "wounded":
				_add_card_to_survivor(sv, card2)

	if cmd.has("equip_instance_id"):
		var eid: String = String(cmd["equip_instance_id"])
		var target_hand: int = clampi(int(cmd.get("hand_index", 0)), 0, 1)
		var card3: CoreState.EquipmentInstance = _remove_card_by_instance(sv, eid)
		if card3 != null:
			var prev: CoreState.EquipmentInstance = sv.hand_slots[target_hand]
			sv.hand_slots[target_hand] = card3
			if prev != null:
				_add_card_to_survivor(sv, prev)

	if not is_free:
		sv.ap_remaining -= 1
	return {"ok": true}


static func _craft_item(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, recipe_id: String) -> Dictionary:
	var recipe: Dictionary = {}
	for r_v: Variant in loader.crafting_recipes:
		var r: Dictionary = r_v
		if String(r.get("id", "")) == recipe_id:
			recipe = r
			break
	if recipe.is_empty():
		return {"ok": false, "error": "UNKNOWN_RECIPE"}

	var inputs: Array = recipe.get("inputs", [])
	var found: Array[CoreState.EquipmentInstance] = []
	for req_v: Variant in inputs:
		var req_id: String = String(req_v)
		var inst: CoreState.EquipmentInstance = _find_card_by_id(sv, req_id, found)
		if inst == null:
			return {"ok": false, "error": "MISSING_CRAFT_INGREDIENT"}
		found.append(inst)

	var out_id: String = String(recipe.get("output", ""))
	var out_def: Dictionary = loader.get_equipment_def(out_id)
	var crafted: CoreState.EquipmentInstance = null
	if String(out_def.get("source_special", "")) == "crafted":
		if state.molotov_supply.is_empty():
			return {"ok": false, "error": "CRAFT_SUPPLY_EMPTY"}
		crafted = state.molotov_supply.pop_front()
	else:
		crafted = CoreState.EquipmentInstance.new("%s#crafted" % out_id, out_id, true)
		crafted.is_combined_sniper = bool(out_def.get("virtual", false))

	for ing: CoreState.EquipmentInstance in found:
		_remove_card_by_instance(sv, ing.instance_id)
		if bool(recipe.get("consume_inputs", true)):
			state.equipment_discard.append(ing)
	_add_card_to_survivor(sv, crafted)
	return {"ok": true, "crafted": out_id, "instance_id": crafted.instance_id}


static func _do_car_enter(state: CoreState.GameState, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	if sv.car_seat != CoreState.CarSeat.NONE:
		return {"ok": false, "error": "ALREADY_IN_CAR"}
	if sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}
	if _zombies_in_zone(state, sv.zone_id) > 0:
		return {"ok": false, "error": "ZOMBIES_IN_ZONE"}
	var car: CoreState.CarState = _find_car_in_zone(state, sv.zone_id, String(cmd.get("car_id", "")))
	if car == null:
		return {"ok": false, "error": "NO_CAR_IN_ZONE"}
	var seat_idx: int = int(cmd.get("seat_index", -1))
	if seat_idx < 0 or seat_idx >= car.seats.size() or not car.seats[seat_idx].is_empty():
		seat_idx = car.seats.find("")
	if seat_idx < 0:
		return {"ok": false, "error": "CAR_FULL"}
	sv.ap_remaining -= 1
	car.seats[seat_idx] = sv.survivor_id
	sv.car_id = car.car_id
	sv.car_seat = seat_idx + 1
	return {"ok": true, "car_id": car.car_id, "seat": sv.car_seat}


static func _do_car_exit(state: CoreState.GameState, sv: CoreState.SurvivorState) -> Dictionary:
	if sv.car_seat == CoreState.CarSeat.NONE:
		return {"ok": false, "error": "NOT_IN_CAR"}
	if sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}
	var car: CoreState.CarState = _get_car_by_id(state, sv.car_id)
	if car != null:
		var idx: int = car.seats.find(sv.survivor_id)
		if idx >= 0:
			car.seats[idx] = ""
	sv.ap_remaining -= 1
	sv.car_id = ""
	sv.car_seat = CoreState.CarSeat.NONE
	return {"ok": true}


static func _do_car_change_seat(state: CoreState.GameState, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	if sv.car_seat == CoreState.CarSeat.NONE:
		return {"ok": false, "error": "NOT_IN_CAR"}
	if sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}
	var car: CoreState.CarState = _get_car_by_id(state, sv.car_id)
	if car == null:
		return {"ok": false, "error": "NO_CAR_FOUND"}
	var target_idx: int = int(cmd.get("seat_index", -1))
	if target_idx < 0 or target_idx >= car.seats.size() or not car.seats[target_idx].is_empty():
		target_idx = car.seats.find("")
	if target_idx < 0:
		return {"ok": false, "error": "NO_EMPTY_SEAT"}
	var cur_idx: int = car.seats.find(sv.survivor_id)
	if cur_idx >= 0:
		car.seats[cur_idx] = ""
	car.seats[target_idx] = sv.survivor_id
	sv.car_seat = target_idx + 1
	sv.ap_remaining -= 1
	return {"ok": true, "seat": sv.car_seat}


static func _do_car_drive(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, cmd: Dictionary, engine: Object) -> Dictionary:
	if sv.car_seat != CoreState.CarSeat.DRIVER:
		return {"ok": false, "error": "MUST_BE_DRIVER"}
	if sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}
	if not bool(state.mission_special_rules.get("allow_driving", false)):
		return {"ok": false, "error": "DRIVING_NOT_ALLOWED"}
	var car: CoreState.CarState = _get_car_by_id(state, sv.car_id)
	if car == null or not car.is_drivable:
		return {"ok": false, "error": "CAR_NOT_DRIVABLE"}
	var raw_path: Array = cmd.get("path", [])
	if raw_path.size() < 1 or raw_path.size() > 2:
		return {"ok": false, "error": "INVALID_DRIVE_DISTANCE"}

	var path: Array[String] = []
	var prev: String = car.zone_id
	for step_v: Variant in raw_path:
		var nxt: String = state.resolve_zone_id(String(step_v))
		if not Topology.can_drive(state, prev, nxt):
			return {"ok": false, "error": "ILLEGAL_DRIVE_EDGE"}
		path.append(nxt)
		prev = nxt

	sv.ap_remaining -= 1
	var ram_results: Array[Dictionary] = []
	var zones_hit: Array[String] = [car.zone_id]
	zones_hit.append_array(path)
	for step_z: String in path:
		car.zone_id = step_z
		for seat_sid: String in car.seats:
			if not seat_sid.is_empty() and state.survivors.has(seat_sid):
				(state.survivors[seat_sid] as CoreState.SurvivorState).zone_id = step_z
	for hz: String in zones_hit:
		ram_results.append(Combat.resolve_car_ram(state, loader, sv, car, hz, engine))
	return {"ok": true, "zone_id": car.zone_id, "ram_results": ram_results}


static func _do_take_objective(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, cmd: Dictionary, engine: Object) -> Dictionary:
	if sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}
	var want_id: String = String(cmd.get("objective_id", ""))
	for obj: CoreState.ObjectiveState in state.objective_tokens:
		if not obj.taken and obj.zone_id == sv.zone_id and (want_id.is_empty() or obj.objective_id == want_id):
			sv.ap_remaining -= 1
			obj.taken = true
			Combat.award_xp(state, loader, sv, obj.xp_reward, engine)
			return {"ok": true, "objective_id": obj.objective_id, "xp_reward": obj.xp_reward}
	return {"ok": false, "error": "NO_OBJECTIVE_IN_ZONE"}


static func _do_make_noise(state: CoreState.GameState, sv: CoreState.SurvivorState) -> Dictionary:
	if sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}
	sv.ap_remaining -= 1
	state.zone_noise_tokens[sv.zone_id] = int(state.zone_noise_tokens.get(sv.zone_id, 0)) + 1
	return {"ok": true, "noise": state.zone_noise_tokens[sv.zone_id]}


static func _do_reload(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	if sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}
	var want_id: String = String(cmd.get("weapon_id", ""))
	var reloaded: Array[String] = []
	var target_cid: String = ""
	for inst: CoreState.EquipmentInstance in sv.hand_slots:
		if inst == null or inst.is_loaded:
			continue
		var wdef: Dictionary = loader.get_equipment_def(inst.card_id)
		if bool(wdef.get("reload", false)) and (want_id.is_empty() or inst.card_id == want_id):
			if target_cid.is_empty() or inst.card_id == target_cid:
				target_cid = inst.card_id
				inst.is_loaded = true
				reloaded.append(inst.instance_id)
	if reloaded.is_empty():
		return {"ok": false, "error": "NO_UNLOADED_WEAPON"}
	sv.ap_remaining -= 1
	return {"ok": true, "reloaded": reloaded}


static func _zombies_in_zone(state: CoreState.GameState, zid: String) -> int:
	var c: int = 0
	for z: CoreState.ZombieState in state.active_zombies:
		if z.zone_id == zid: c += 1
	return c


static func _find_car_in_zone(state: CoreState.GameState, zid: String, want_id: String) -> CoreState.CarState:
	for car: CoreState.CarState in state.cars:
		if not car.exited_board and car.zone_id == zid and (want_id.is_empty() or car.car_id == want_id):
			return car
	return null


static func _get_car_by_id(state: CoreState.GameState, cid: String) -> CoreState.CarState:
	for car: CoreState.CarState in state.cars:
		if car.car_id == cid: return car
	return null


static func _count_flashlights(sv: CoreState.SurvivorState, loader: DataLoader) -> int:
	var c: int = 0
	for inst: CoreState.EquipmentInstance in sv.hand_slots + sv.reserve_slots:
		if inst != null and String(loader.get_equipment_def(inst.card_id).get("effect", "")) == "draw_1_extra_card_when_searching":
			c += 1
	return c


static func _find_door_opener(sv: CoreState.SurvivorState, loader: DataLoader, want_id: String) -> Dictionary:
	for inst: CoreState.EquipmentInstance in sv.hand_slots:
		if inst == null: continue
		if not want_id.is_empty() and inst.card_id != want_id: continue
		var wdef: Dictionary = loader.get_equipment_def(inst.card_id)
		if bool(wdef.get("can_open_door", false)): return wdef
	return {}


static func _is_objective_taken(state: CoreState.GameState, obj_id: String) -> bool:
	for o: CoreState.ObjectiveState in state.objective_tokens:
		if o.objective_id == obj_id and o.taken: return true
	return false


static func _add_card_to_survivor(sv: CoreState.SurvivorState, card: CoreState.EquipmentInstance) -> void:
	for i: int in range(sv.hand_slots.size()):
		if sv.hand_slots[i] == null:
			sv.hand_slots[i] = card
			return
	for i: int in range(sv.reserve_slots.size()):
		if sv.reserve_slots[i] == null:
			sv.reserve_slots[i] = card
			return
	sv.reserve_slots.append(card)


static func _find_card_by_id(sv: CoreState.SurvivorState, cid: String, skip: Array[CoreState.EquipmentInstance]) -> CoreState.EquipmentInstance:
	for inst: CoreState.EquipmentInstance in sv.hand_slots + sv.reserve_slots:
		if inst != null and inst.card_id == cid and not (inst in skip): return inst
	return null


static func _remove_card_by_instance(sv: CoreState.SurvivorState, iid: String) -> CoreState.EquipmentInstance:
	for i: int in range(sv.hand_slots.size()):
		if sv.hand_slots[i] != null and sv.hand_slots[i].instance_id == iid:
			var c: CoreState.EquipmentInstance = sv.hand_slots[i]
			sv.hand_slots[i] = null
			return c
	for i: int in range(sv.reserve_slots.size()):
		if sv.reserve_slots[i] != null and sv.reserve_slots[i].instance_id == iid:
			var c2: CoreState.EquipmentInstance = sv.reserve_slots[i]
			sv.reserve_slots[i] = null
			return c2
	return null


static func _check_inventory_overflow(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, engine: Object) -> void:
	var max_slots: int = int(loader.ruleset.get("inventory", {}).get("max_slots", 5)) + (1 if "hoard" in sv.unlocked_skills else 0)
	var carried: int = 0
	var non_wounds: Array[String] = []
	for inst: CoreState.EquipmentInstance in sv.hand_slots + sv.reserve_slots:
		if inst != null:
			carried += 1
			if inst.card_id != "wounded": non_wounds.append(inst.instance_id)
	if carried > max_slots and not non_wounds.is_empty():
		state.pending_prompt = CoreState.PendingPrompt.new(engine.next_prompt_id("inv"), "WOUND_DISCARD", sv.survivor_id, non_wounds, {"survivor_id": sv.survivor_id, "reason": "inventory_overflow"})
