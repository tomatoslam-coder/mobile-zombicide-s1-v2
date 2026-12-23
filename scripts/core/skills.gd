class_name Skills
extends RefCounted

## HOOK-05: Season 1 Skills Registry (S01..S35) and override hooks.
## Data-driven from survivors_s1.json; zero character-name hardcoding; zero UI dependencies.


static func apply_setup_skills(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState) -> void:
	# S35: Starts with a [Equipment] — Setup only (never on M09 recruit, ADJ-21)
	var sdef: Dictionary = loader.get_survivor_def(sv.survivor_id)
	for eq_v: Variant in sdef.get("starting_equipment", []):
		var cid: String = String(eq_v)
		var pulled: CoreState.EquipmentInstance = _pull_card_from_deck(state, cid)
		if pulled == null:
			pulled = CoreState.EquipmentInstance.new("%s#start_%s" % [cid, sv.survivor_id], cid, true)
		Actions._add_card_to_survivor(sv, pulled)
	if "ninja" in sv.unlocked_skills:
		sv.ninja_silent_active = true
	_ensure_hoard_slots(sv)


static func prepare_survivor_turn(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState) -> void:
	# ADJ-24: Clear Loud override at start of caster's next turn
	if not state.loud_override.is_empty() and String(state.loud_override.get("caster_survivor_id", "")) == sv.survivor_id:
		state.loud_override.clear()
	_ensure_hoard_slots(sv)

	var tier: int = Combat.tier_for_xp(loader, sv.xp)
	var tkey: String = DeckManager.DANGER_KEYS[tier]
	var base_ap: int = int((loader.ruleset.get("danger_levels", {}).get("tiers", {}).get(tkey, {}) as Dictionary).get("ap", 3))
	# Note: Yellow tier already raises base_ap from 3 -> 4; born_leader_pending_action stacks (ADJ-22)
	sv.ap_remaining = base_ap + sv.born_leader_pending_action
	sv.born_leader_pending_action = 0

	sv.free_actions_remaining = {
		"move": _count_skill(sv, "plus_1_free_move_action"),
		"combat": _count_skill(sv, "plus_1_free_combat_action"),
		"melee": _count_skill(sv, "plus_1_free_melee_action"),
		"ranged": _count_skill(sv, "plus_1_free_ranged_action"),
		"search": _count_skill(sv, "plus_1_free_search_action"),
	}


static func has_dual_for_weapon(sv: CoreState.SurvivorState, loader: DataLoader, card_id: String) -> bool:
	var wdef: Dictionary = loader.get_equipment_def(card_id)
	if wdef.is_empty() or String(wdef.get("category", "")) != "weapon":
		return false
	if bool(wdef.get("dual", false)):
		return true
	# ADJ-25: Ambidextrous / Gunslinger / Swordmaster treat weapons as having Dual symbol
	if "ambidextrous" in sv.unlocked_skills:
		return true
	var has_melee: bool = false
	var has_ranged: bool = false
	for p_v: Variant in wdef.get("profiles", []):
		var m: String = String((p_v as Dictionary).get("mode", ""))
		if m == "melee": has_melee = true
		elif m == "ranged": has_ranged = true
	if has_ranged and ("gunslinger" in sv.unlocked_skills):
		return true
	if has_melee and ("swordmaster" in sv.unlocked_skills):
		return true
	return false


static func get_combat_modifiers(sv: CoreState.SurvivorState, mode: String) -> Dictionary:
	var bonus_dice: int = _count_skill(sv, "plus_1_die_combat")
	var bonus_roll: int = _count_skill(sv, "plus_1_to_dice_roll_combat")
	var bonus_dmg: int = 0
	if mode == "melee":
		bonus_dice += _count_skill(sv, "plus_1_die_melee")
		bonus_roll += _count_skill(sv, "plus_1_to_dice_roll_melee")
		bonus_dmg += _count_skill(sv, "plus_1_damage_melee")
	else:
		bonus_dice += _count_skill(sv, "plus_1_die_ranged")
		bonus_roll += _count_skill(sv, "plus_1_to_dice_roll_ranged")
		bonus_dmg += _count_skill(sv, "plus_1_damage_ranged")
	return {
		"bonus_dice": bonus_dice,
		"bonus_roll": bonus_roll,
		"bonus_damage": bonus_dmg,
		"free_target": "sniper" in sv.unlocked_skills,
		"extra_range": _count_skill(sv, "plus_1_max_range"),
	}


static func max_move_zones(sv: CoreState.SurvivorState) -> int:
	var z: int = 2 if ("2_zones_per_move_action" in sv.unlocked_skills) else 1
	z += _count_skill(sv, "plus_1_zone_per_move")
	return z


static func can_handle_command(cmd_type: String) -> bool:
	return cmd_type in [
		"SKILL_BORN_LEADER", "SKILL_LOUD", "SKILL_MEDIC", "SKILL_LOCK_IT_DOWN",
		"SKILL_NINJA_TOGGLE", "SKILL_DESTINY_CANCEL_AAAHH", "SKILL_MATCHING_SET",
		"SKILL_CRAFT_MOLOTOV", "SKILL_MULTI_MOVE", "SKILL_HOLD_YOUR_NOSE",
	]


static func execute_skill_command(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, cmd: Dictionary, engine: Object) -> Dictionary:
	if sv == null or sv.status != CoreState.SurvivorStatus.ALIVE:
		return {"ok": false, "error": "SURVIVOR_NOT_ALIVE"}
	var ctype: String = String(cmd.get("type", ""))
	match ctype:
		"SKILL_BORN_LEADER": return _do_born_leader(state, sv, cmd)
		"SKILL_LOUD": return _do_loud(state, sv)
		"SKILL_MEDIC": return _do_medic(state, sv, cmd)
		"SKILL_LOCK_IT_DOWN": return _do_lock_it_down(state, sv, cmd)
		"SKILL_NINJA_TOGGLE":
			if not ("ninja" in sv.unlocked_skills): return {"ok": false, "error": "SKILL_NOT_UNLOCKED"}
			sv.ninja_silent_active = not sv.ninja_silent_active
			return {"ok": true, "ninja_silent_active": sv.ninja_silent_active}
		"SKILL_DESTINY_CANCEL_AAAHH": return _do_destiny_cancel_aaahh(state, loader, sv, engine)
		"SKILL_MATCHING_SET": return _do_matching_set(state, loader, sv, cmd, engine)
		"SKILL_CRAFT_MOLOTOV": return _do_craft_molotov(state, loader, sv)
		"SKILL_MULTI_MOVE": return _do_multi_move(state, sv, cmd)
		"SKILL_HOLD_YOUR_NOSE": return _do_hold_your_nose(state, loader, sv, engine)
		_: return {"ok": false, "error": "UNKNOWN_SKILL_COMMAND"}


static func _do_born_leader(state: CoreState.GameState, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	# ADJ-22: 0 AP, once per turn, no distance/LOS limit, stackable across multiple Born Leaders
	if not ("born_leader" in sv.unlocked_skills):
		return {"ok": false, "error": "SKILL_NOT_UNLOCKED"}
	if sv.once_per_turn_skills_used.has("born_leader"):
		return {"ok": false, "error": "SKILL_ALREADY_USED_THIS_TURN"}
	var tid: String = String(cmd.get("target_survivor_id", ""))
	var target: CoreState.SurvivorState = state.survivors.get(tid, null)
	if target == null or target.status != CoreState.SurvivorStatus.ALIVE or target.survivor_id == sv.survivor_id:
		return {"ok": false, "error": "INVALID_BORN_LEADER_TARGET"}
	sv.once_per_turn_skills_used["born_leader"] = true
	target.born_leader_pending_action += 1
	return {"ok": true, "target_survivor_id": tid, "pending_actions": target.born_leader_pending_action}


static func _do_loud(state: CoreState.GameState, sv: CoreState.SurvivorState) -> Dictionary:
	# ADJ-24: 0 AP, once per turn, sets loud_override; cleared on next turn or caster death
	if not ("loud" in sv.unlocked_skills):
		return {"ok": false, "error": "SKILL_NOT_UNLOCKED"}
	if sv.once_per_turn_skills_used.has("loud"):
		return {"ok": false, "error": "SKILL_ALREADY_USED_THIS_TURN"}
	sv.once_per_turn_skills_used["loud"] = true
	state.loud_override = {"zone_id": sv.zone_id, "caster_survivor_id": sv.survivor_id}
	return {"ok": true, "loud_override": state.loud_override}


static func _do_medic(state: CoreState.GameState, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	if not ("medic" in sv.unlocked_skills):
		return {"ok": false, "error": "SKILL_NOT_UNLOCKED"}
	if sv.once_per_turn_skills_used.has("medic"):
		return {"ok": false, "error": "SKILL_ALREADY_USED_THIS_TURN"}
	var tid: String = String(cmd.get("target_survivor_id", sv.survivor_id))
	var target: CoreState.SurvivorState = state.survivors.get(tid, null)
	if target == null or target.status != CoreState.SurvivorStatus.ALIVE or target.zone_id != sv.zone_id:
		return {"ok": false, "error": "INVALID_MEDIC_TARGET"}
	if target.wounds <= 0:
		return {"ok": false, "error": "NO_WOUNDS_TO_HEAL"}
	sv.once_per_turn_skills_used["medic"] = true
	remove_one_wound(state, target)
	return {"ok": true, "healed_survivor_id": tid, "wounds": target.wounds}


static func _do_lock_it_down(state: CoreState.GameState, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	# S32 + ADJ-10: 1 AP, forbidden in car
	if not ("lock_it_down" in sv.unlocked_skills):
		return {"ok": false, "error": "SKILL_NOT_UNLOCKED"}
	if sv.car_seat != CoreState.CarSeat.NONE:
		return {"ok": false, "error": "FORBIDDEN_IN_CAR"}
	if sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}
	var door: CoreState.DoorState = state.doors.get(String(cmd.get("door_id", "")), null)
	if door == null or door.state != CoreState.DoorStatus.OPEN:
		return {"ok": false, "error": "DOOR_NOT_OPEN"}
	if door.zone_a != sv.zone_id and door.zone_b != sv.zone_id:
		return {"ok": false, "error": "DOOR_NOT_ADJACENT"}
	sv.ap_remaining -= 1
	door.state = CoreState.DoorStatus.LOCKED
	return {"ok": true, "door_id": door.door_id}


static func _do_destiny_cancel_aaahh(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, engine: Object) -> Dictionary:
	# ADJ-23: 0 AP once per turn; discards drawn Aaahh!!, cancels Walker spawn, draws replacement card
	if not ("destiny" in sv.unlocked_skills):
		return {"ok": false, "error": "SKILL_NOT_UNLOCKED"}
	if sv.once_per_turn_skills_used.has("destiny"):
		return {"ok": false, "error": "SKILL_ALREADY_USED_THIS_TURN"}
	var cancelled: bool = false
	for i: int in range(state.interrupt_stack.size() - 1, -1, -1):
		if state.interrupt_stack[i].event_type == "AAAHH_SPAWN":
			state.interrupt_stack.remove_at(i)
			cancelled = true
			break
	sv.once_per_turn_skills_used["destiny"] = true
	var replacement: CoreState.EquipmentInstance = DeckManager.draw_equipment(state, loader, engine.rng)
	var rep_id: String = ""
	if replacement != null:
		Actions._add_card_to_survivor(sv, replacement)
		rep_id = replacement.card_id
	return {"ok": true, "cancelled_aaahh": cancelled, "replacement_card": rep_id}


static func _do_matching_set(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, cmd: Dictionary, engine: Object) -> Dictionary:
	# ADJ-25: 0 AP; works for native Dual AND weapons treated as Dual via Ambidextrous/Gunslinger/Swordmaster
	if not ("matching_set" in sv.unlocked_skills):
		return {"ok": false, "error": "SKILL_NOT_UNLOCKED"}
	var cid: String = String(cmd.get("card_id", ""))
	if not has_dual_for_weapon(sv, loader, cid):
		return {"ok": false, "error": "WEAPON_NOT_DUAL_ELIGIBLE"}
	var second: CoreState.EquipmentInstance = _pull_card_from_deck(state, cid)
	if second == null:
		return {"ok": false, "error": "NO_MATCHING_CARD_IN_DECK"}
	DeckManager._shuffle_array(state.equipment_deck, engine.rng)
	Actions._add_card_to_survivor(sv, second)
	return {"ok": true, "matched_card": cid, "instance_id": second.instance_id}


static func _do_craft_molotov(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState) -> Dictionary:
	# ADJ-26: 2_cocktails_are_better_than_1 grants min(2, molotov_supply.size())
	var glass: CoreState.EquipmentInstance = Actions._find_card_by_id(sv, "glass_bottle", [])
	var gas: CoreState.EquipmentInstance = Actions._find_card_by_id(sv, "gasoline", [])
	if glass == null or gas == null:
		return {"ok": false, "error": "MISSING_CRAFT_INGREDIENT"}
	if state.molotov_supply.is_empty():
		return {"ok": false, "error": "CRAFT_SUPPLY_EMPTY"}
	var want: int = 2 if ("2_cocktails_are_better_than_1" in sv.unlocked_skills) else 1
	var give: int = mini(want, state.molotov_supply.size())
	Actions._remove_card_by_instance(sv, glass.instance_id)
	Actions._remove_card_by_instance(sv, gas.instance_id)
	state.equipment_discard.append(glass)
	state.equipment_discard.append(gas)
	var crafted_ids: Array[String] = []
	for _i: int in range(give):
		var m: CoreState.EquipmentInstance = state.molotov_supply.pop_front()
		Actions._add_card_to_survivor(sv, m)
		crafted_ids.append(m.instance_id)
	return {"ok": true, "crafted_count": give, "instance_ids": crafted_ids}


static func _do_multi_move(state: CoreState.GameState, sv: CoreState.SurvivorState, cmd: Dictionary) -> Dictionary:
	# ADJ-08: Slippery exempts departure extra AP, but entering ANY zombie zone immediately stops Move!
	if sv.car_seat != CoreState.CarSeat.NONE:
		return {"ok": false, "error": "FORBIDDEN_IN_CAR"}
	var raw_path: Array = cmd.get("path", [])
	var max_steps: int = max_move_zones(sv)
	if raw_path.is_empty() or raw_path.size() > max_steps:
		return {"ok": false, "error": "INVALID_MOVE_PATH_LENGTH"}
	var z_start: int = Actions._zombies_in_zone(state, sv.zone_id)
	var cost: int = 1 + (0 if ("slippery" in sv.unlocked_skills) else z_start)
	var use_free: bool = bool(cmd.get("use_free_move", false)) and int(sv.free_actions_remaining.get("move", 0)) > 0 and (cost == 1)
	if not use_free and sv.ap_remaining < cost:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}

	var prev: String = sv.zone_id
	var resolved_path: Array[String] = []
	for step_v: Variant in raw_path:
		var nxt: String = state.resolve_zone_id(String(step_v))
		if not Topology.can_walk(state, prev, nxt):
			return {"ok": false, "error": "ILLEGAL_MOVE_EDGE"}
		resolved_path.append(nxt)
		prev = nxt

	if use_free:
		sv.free_actions_remaining["move"] = int(sv.free_actions_remaining["move"]) - 1
	else:
		sv.ap_remaining -= cost

	var stopped_by_zombie: bool = false
	for step_z: String in resolved_path:
		sv.zone_id = step_z
		if Actions._zombies_in_zone(state, step_z) > 0:
			stopped_by_zombie = true
			break
	return {"ok": true, "zone_id": sv.zone_id, "stopped_by_zombie": stopped_by_zombie}


static func _do_hold_your_nose(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, engine: Object) -> Dictionary:
	if not ("hold_your_nose" in sv.unlocked_skills):
		return {"ok": false, "error": "SKILL_NOT_UNLOCKED"}
	if not sv.killed_zombie_this_turn or sv.has_searched_this_turn or Actions._zombies_in_zone(state, sv.zone_id) > 0:
		return {"ok": false, "error": "HOLD_YOUR_NOSE_PRECONDITION_FAILED"}
	sv.has_searched_this_turn = true
	var card: CoreState.EquipmentInstance = DeckManager.draw_equipment(state, loader, engine.rng)
	var drawn_id: String = ""
	if card != null:
		Actions._add_card_to_survivor(sv, card)
		drawn_id = card.card_id
	return {"ok": true, "drawn": drawn_id}


static func remove_one_wound(state: CoreState.GameState, sv: CoreState.SurvivorState) -> bool:
	if sv.wounds <= 0:
		return false
	sv.wounds -= 1
	for i: int in range(sv.reserve_slots.size()):
		if sv.reserve_slots[i] != null and sv.reserve_slots[i].card_id == "wounded":
			state.wounded_supply.append(sv.reserve_slots[i])
			sv.reserve_slots[i] = null
			return true
	for i: int in range(sv.hand_slots.size()):
		if sv.hand_slots[i] != null and sv.hand_slots[i].card_id == "wounded":
			state.wounded_supply.append(sv.hand_slots[i])
			sv.hand_slots[i] = null
			return true
	return true


static func _pull_card_from_deck(state: CoreState.GameState, card_id: String) -> CoreState.EquipmentInstance:
	for i: int in range(state.equipment_deck.size()):
		if state.equipment_deck[i].card_id == card_id:
			var c: CoreState.EquipmentInstance = state.equipment_deck[i]
			state.equipment_deck.remove_at(i)
			return c
	return null


static func _count_skill(sv: CoreState.SurvivorState, skill_id: String) -> int:
	var c: int = 0
	for sk: String in sv.unlocked_skills:
		if sk == skill_id: c += 1
	return c


static func _ensure_hoard_slots(sv: CoreState.SurvivorState) -> void:
	var want: int = 4 if ("hoard" in sv.unlocked_skills) else 3
	while sv.reserve_slots.size() < want:
		sv.reserve_slots.append(null)
