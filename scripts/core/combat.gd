class_name Combat
extends RefCounted

## HOOK-02: Combat resolution (H2-01..H2-05), unified on_zombie_killed pipeline,
## ranged targeting priority, friendly fire (ADJ-11/16), reroll offers (ADJ-28),
## Ma's Shotgun reload binding (ADJ-29), Molotov (H2-04), and Car Ram (H2-05).


static func resolve_attack(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, cmd: Dictionary, engine: Object) -> Dictionary:
	var mode: String = "melee" if String(cmd.get("type", "")) == "MELEE_ATTACK" else "ranged"
	var target_zone: String = state.resolve_zone_id(String(cmd.get("target_zone", sv.zone_id)))
	if not state.zones.has(target_zone):
		return {"ok": false, "error": "INVALID_TARGET_ZONE"}

	var slot_idx: int = _find_hand_weapon(sv, loader, String(cmd.get("weapon_id", "")), int(cmd.get("hand_index", -1)), mode)
	if slot_idx < 0:
		return {"ok": false, "error": "NO_VALID_WEAPON_IN_HAND"}

	var w_inst: CoreState.EquipmentInstance = sv.hand_slots[slot_idx]
	var w_def: Dictionary = loader.get_equipment_def(w_inst.card_id)
	var prof: Dictionary = _get_profile(w_def, mode)
	if prof.is_empty():
		return {"ok": false, "error": "WEAPON_MODE_UNSUPPORTED"}

	var reload_profs: Array = w_def.get("reload_profiles", [])
	var needs_reload_for_mode: bool = (mode in reload_profs) or (bool(w_def.get("reload", false)) and reload_profs.is_empty())
	if needs_reload_for_mode and not w_inst.is_loaded:
		return {"ok": false, "error": "WEAPON_NEEDS_RELOAD"}

	var los: Dictionary = Topology.check_los(state, sv.zone_id, target_zone)
	var dist: int = int(los.get("distance", -1))
	if not bool(los.get("visible", false)) or dist < int(prof.get("range_min", 0)) or dist > int(prof.get("range_max", 0)):
		return {"ok": false, "error": "TARGET_OUT_OF_RANGE_OR_LOS"}

	if sv.ap_remaining < 1:
		return {"ok": false, "error": "NOT_ENOUGH_AP"}

	# Molotov unconditional kill-all (H2-04, ADJ-11, ADJ-27)
	if str(prof.get("damage", "")) == "kill_all":
		return _resolve_molotov(state, loader, sv, slot_idx, w_inst, prof, target_zone)

	# Dual-wield check (H2-01)
	var other_idx: int = 1 - slot_idx
	var other_inst: CoreState.EquipmentInstance = sv.hand_slots[other_idx]
	var is_dual: bool = bool(w_def.get("dual", false)) and other_inst != null and other_inst.card_id == w_inst.card_id
	if is_dual and needs_reload_for_mode and not other_inst.is_loaded:
		is_dual = false
	if cmd.has("dual") and not bool(cmd["dual"]):
		is_dual = false

	sv.ap_remaining -= 1
	if needs_reload_for_mode:
		w_inst.is_loaded = false
		if is_dual and other_inst != null:
			other_inst.is_loaded = false

	if bool(prof.get("noisy", false)) and not sv.ninja_silent_active:
		state.zone_noise_tokens[sv.zone_id] = int(state.zone_noise_tokens.get(sv.zone_id, 0)) + 1

	var dice_cnt: int = int(prof.get("dice", 1)) * (2 if is_dual else 1)
	var acc: int = int(prof.get("accuracy", 4))
	var dmg: int = int(prof.get("damage", 1))
	var rolls: Array[int] = _roll_dice(engine, dice_cnt)
	var hits: int = _count_hits(rolls, acc)
	var rerolls_avail: int = _count_reroll_cards(sv, loader, w_inst.card_id) if mode == "ranged" else 0
	var free_target: bool = mode == "melee" or bool(w_def.get("free_target_selection", false))
	var target_order: Array = cmd.get("target_order", [])

	if rerolls_avail > 0 and hits < dice_cnt:
		if cmd.has("auto_reroll_count"):
			var max_r: int = mini(int(cmd["auto_reroll_count"]), rerolls_avail)
			for _r: int in range(max_r):
				rolls = _roll_dice(engine, dice_cnt)
				hits = _count_hits(rolls, acc)
				rerolls_avail -= 1
		else:
			var payload: Dictionary = {
				"survivor_id": sv.survivor_id, "target_zone": target_zone, "mode": mode,
				"dice_cnt": dice_cnt, "accuracy": acc, "damage": dmg, "rolls": rolls,
				"hits": hits, "rerolls_left": rerolls_avail, "free_target": free_target,
				"target_order": target_order, "prompt_allocation": bool(cmd.get("prompt_allocation", false)),
			}
			state.pending_prompt = CoreState.PendingPrompt.new(engine.next_prompt_id("reroll"), "REROLL_OFFER", sv.survivor_id, ["REROLL", "KEEP"], payload)
			return {"ok": true, "paused": true, "rolls": rolls, "hits": hits, "pending_prompt": state.pending_prompt}

	var out: Dictionary = finalize_hits(state, loader, sv, target_zone, mode, hits, dmg, free_target, target_order, [], bool(cmd.get("prompt_allocation", false)), engine, rolls)
	out["accuracy"] = acc
	out["damage"] = dmg
	return out


static func resume_reroll_prompt(state: CoreState.GameState, loader: DataLoader, prompt: CoreState.PendingPrompt, choice: Dictionary, engine: Object) -> Dictionary:
	var p: Dictionary = prompt.payload
	var sv: CoreState.SurvivorState = state.survivors[String(p["survivor_id"])]
	var action: String = String(choice.get("action", "KEEP"))
	var rolls: Array[int] = []
	for r_v: Variant in p["rolls"]:
		rolls.append(int(r_v))
	var hits: int = int(p["hits"])
	var rerolls_left: int = int(p["rerolls_left"])

	if action == "REROLL" and rerolls_left > 0:
		rolls = _roll_dice(engine, int(p["dice_cnt"]))
		hits = _count_hits(rolls, int(p["accuracy"]))
		rerolls_left -= 1
		if rerolls_left > 0 and hits < int(p["dice_cnt"]):
			p["rolls"] = rolls
			p["hits"] = hits
			p["rerolls_left"] = rerolls_left
			state.pending_prompt = CoreState.PendingPrompt.new(engine.next_prompt_id("reroll"), "REROLL_OFFER", sv.survivor_id, ["REROLL", "KEEP"], p)
			return {"ok": true, "paused": true, "rolls": rolls, "accuracy": int(p["accuracy"]), "damage": int(p["damage"]), "hits": hits, "pending_prompt": state.pending_prompt}

	state.pending_prompt = null
	var out: Dictionary = finalize_hits(state, loader, sv, String(p["target_zone"]), String(p["mode"]), hits, int(p["damage"]), bool(p["free_target"]), p["target_order"], [], bool(p["prompt_allocation"]), engine, rolls)
	out["accuracy"] = int(p["accuracy"])
	out["damage"] = int(p["damage"])
	return out


static func resolve_car_ram(state: CoreState.GameState, loader: DataLoader, driver: CoreState.SurvivorState, car: CoreState.CarState, zone_id: String, engine: Object) -> Dictionary:
	var zid: String = state.resolve_zone_id(zone_id)
	var ram_cfg: Dictionary = loader.ruleset.get("combat", {}).get("car_ram", {})
	var acc: int = int(ram_cfg.get("accuracy", 4))
	var dmg: int = int(ram_cfg.get("damage", 1))
	var excl: Array[String] = []
	for seat_sid: String in car.seats:
		if not seat_sid.is_empty():
			excl.append(seat_sid)

	var actor_cnt: int = 0
	for z: CoreState.ZombieState in state.active_zombies:
		if z.zone_id == zid:
			actor_cnt += 1
	for sv_v: Variant in state.survivors.values():
		var sv: CoreState.SurvivorState = sv_v
		if sv.status == CoreState.SurvivorStatus.ALIVE and sv.zone_id == zid and not (sv.survivor_id in excl):
			actor_cnt += 1

	if actor_cnt == 0:
		return {"ok": true, "rolls": [], "hits": 0, "killed": [], "wounded_survivors": []}
	var rolls: Array[int] = _roll_dice(engine, actor_cnt)
	var hits: int = _count_hits(rolls, acc)
	return finalize_hits(state, loader, driver, zid, "ranged", hits, dmg, false, [], excl, false, engine, rolls)


static func finalize_hits(
	state: CoreState.GameState,
	loader: DataLoader,
	killer: CoreState.SurvivorState,
	target_zone: String,
	mode: String,
	hits_left: int,
	dmg: int,
	free_target: bool,
	target_order: Array,
	exclude_svs: Array[String],
	prompt_alloc: bool,
	engine: Object,
	rolls: Array[int] = []
) -> Dictionary:
	var killed: Array[String] = []
	var wounded_svs: Array[String] = []
	var zrules: Dictionary = loader.ruleset.get("zombies", {})
	var order_idx: int = 0

	while hits_left > 0:
		var tier_cands: Array[Dictionary] = _next_target_tier(state, killer, target_zone, mode, free_target, exclude_svs)
		if tier_cands.is_empty():
			break

		var chosen: Dictionary = {}
		if order_idx < target_order.size():
			var want_id: String = String(target_order[order_idx])
			for c: Dictionary in tier_cands:
				if String(c["id"]) == want_id:
					chosen = c
					order_idx += 1
					break

		if chosen.is_empty():
			if prompt_alloc and tier_cands.size() > 1 and hits_left < tier_cands.size():
				var opts: Array = []
				for c: Dictionary in tier_cands:
					opts.append(String(c["id"]))
				var payload: Dictionary = {
					"killer_id": killer.survivor_id, "target_zone": target_zone, "mode": mode,
					"hits_left": hits_left, "damage": dmg, "free_target": free_target,
					"exclude_svs": exclude_svs, "rolls": rolls, "killed": killed, "wounded_survivors": wounded_svs,
				}
				state.pending_prompt = CoreState.PendingPrompt.new(engine.next_prompt_id("alloc"), "DAMAGE_ALLOCATION", killer.survivor_id, opts, payload)
				return {"ok": true, "paused": true, "rolls": rolls, "killed": killed, "wounded_survivors": wounded_svs, "pending_prompt": state.pending_prompt}
			chosen = tier_cands[0]

		hits_left -= 1
		if String(chosen["kind"]) == "survivor":
			var victim: CoreState.SurvivorState = chosen["ref"]
			apply_wounds_to_survivor(state, loader, victim, dmg, false, false, engine)
			wounded_svs.append(victim.survivor_id)
		else:
			var z: CoreState.ZombieState = chosen["ref"]
			var min_d: int = int((zrules.get(z.zombie_type, {}) as Dictionary).get("min_damage", 1))
			if dmg >= min_d:
				on_zombie_killed(state, loader, killer, z, engine)
				killed.append(z.zombie_id)
			elif not free_target and mode == "ranged":
				# Unkillable Tier 3 Fatty/Abomination absorbs all remaining ranged hits (H2-03)
				hits_left = 0

	return {"ok": true, "paused": state.pending_prompt != null, "rolls": rolls, "accuracy": -1, "damage": dmg, "killed": killed, "wounded_survivors": wounded_svs}


static func resume_allocation_prompt(state: CoreState.GameState, loader: DataLoader, prompt: CoreState.PendingPrompt, choice: Dictionary, engine: Object) -> Dictionary:
	var p: Dictionary = prompt.payload
	var killer: CoreState.SurvivorState = state.survivors[String(p["killer_id"])]
	var chosen_id: String = String(choice.get("target_id", ""))
	if not (chosen_id in prompt.options):
		return {"ok": false, "error": "INVALID_TARGET_CHOICE"}
	state.pending_prompt = null
	var excl: Array[String] = []
	for e_v: Variant in p.get("exclude_svs", []):
		excl.append(String(e_v))
	return finalize_hits(state, loader, killer, String(p["target_zone"]), String(p["mode"]), int(p["hits_left"]), int(p["damage"]), bool(p["free_target"]), [chosen_id], excl, true, engine, [])


static func on_zombie_killed(state: CoreState.GameState, loader: DataLoader, killer: CoreState.SurvivorState, zombie: CoreState.ZombieState, engine: Object) -> void:
	var idx: int = state.active_zombies.find(zombie)
	if idx >= 0:
		state.active_zombies.remove_at(idx)
	state.miniature_pool[zombie.zombie_type] = int(state.miniature_pool.get(zombie.zombie_type, 0)) + 1
	var xp_gain: int = int((loader.ruleset.get("zombies", {}).get(zombie.zombie_type, {}) as Dictionary).get("xp", 1))
	killer.killed_zombie_this_turn = true
	award_xp(state, loader, killer, xp_gain, engine)


static func award_xp(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, amount: int, engine: Object) -> void:
	var old_tier: int = tier_for_xp(loader, sv.xp)
	sv.xp += amount
	var new_tier: int = tier_for_xp(loader, sv.xp)
	if new_tier <= old_tier:
		return
	var sv_def: Dictionary = loader.get_survivor_def(sv.survivor_id)
	var skills_map: Dictionary = sv_def.get("skills", {})
	var tier_names: Array[String] = ["blue", "yellow", "orange", "red"]
	for t: int in range(old_tier + 1, new_tier + 1):
		var tname: String = tier_names[t]
		if t == CoreState.DangerLevel.YELLOW:
			sv.ap_remaining += 1
		var opts: Array = skills_map.get(tname, [])
		if opts.size() == 1:
			var sk: String = String(opts[0])
			if not (sk in sv.unlocked_skills):
				sv.unlocked_skills.append(sk)
		elif opts.size() > 1 and engine != null:
			state.pending_prompt = CoreState.PendingPrompt.new(engine.next_prompt_id("lvl"), "LEVEL_UP_SKILL", sv.survivor_id, opts.duplicate(), {"survivor_id": sv.survivor_id, "tier": tname})


static func apply_wounds_to_survivor(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, count: int, is_zombie_attack: bool, is_unconditional: bool, engine: Object) -> Dictionary:
	var inv_cfg: Dictionary = loader.ruleset.get("inventory", {})
	var max_w: int = int(inv_cfg.get("max_wounds", 2))
	if is_unconditional:
		sv.wounds = max_w
	else:
		sv.wounds += count
		for _i: int in range(count):
			var w_card: CoreState.EquipmentInstance = state.wounded_supply.pop_front() if not state.wounded_supply.is_empty() else CoreState.EquipmentInstance.new("wounded_extra", "wounded", true)
			_place_wound_card(sv, w_card)

	if sv.wounds >= max_w:
		_eliminate_survivor(state, sv)
		return {"eliminated": true}

	# ADJ-16: Zombie attack forces discard of 1 equipment if any; friendly fire only discards if over max_slots
	var non_wounds: Array[String] = _list_non_wound_ids(sv)
	var total_cards: int = _count_carried_cards(sv)
	var max_slots: int = int(inv_cfg.get("max_slots", 5)) + (1 if "hoard" in sv.unlocked_skills else 0)
	if (is_zombie_attack and not non_wounds.is_empty()) or (total_cards > max_slots and not non_wounds.is_empty()):
		if engine != null:
			state.pending_prompt = CoreState.PendingPrompt.new(engine.next_prompt_id("wdisc"), "WOUND_DISCARD", sv.survivor_id, non_wounds, {"survivor_id": sv.survivor_id, "reason": "zombie_attack" if is_zombie_attack else "overflow"})
	return {"eliminated": false}


static func tier_for_xp(loader: DataLoader, xp: int) -> int:
	var tiers: Dictionary = loader.ruleset.get("danger_levels", {}).get("tiers", {})
	if xp >= int((tiers.get("red", {}) as Dictionary).get("min_xp", 43)): return CoreState.DangerLevel.RED
	if xp >= int((tiers.get("orange", {}) as Dictionary).get("min_xp", 19)): return CoreState.DangerLevel.ORANGE
	if xp >= int((tiers.get("yellow", {}) as Dictionary).get("min_xp", 7)): return CoreState.DangerLevel.YELLOW
	return CoreState.DangerLevel.BLUE


static func _resolve_molotov(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, slot_idx: int, w_inst: CoreState.EquipmentInstance, prof: Dictionary, target_zone: String) -> Dictionary:
	sv.ap_remaining -= 1
	if bool(prof.get("noisy", true)) and not sv.ninja_silent_active:
		state.zone_noise_tokens[sv.zone_id] = int(state.zone_noise_tokens.get(sv.zone_id, 0)) + 1
	sv.hand_slots[slot_idx] = null
	state.molotov_supply.append(w_inst)

	var killed: Array[String] = []
	var z_list: Array[CoreState.ZombieState] = []
	for z: CoreState.ZombieState in state.active_zombies:
		if z.zone_id == target_zone:
			z_list.append(z)
	for z: CoreState.ZombieState in z_list:
		on_zombie_killed(state, loader, sv, z, null)
		killed.append(z.zombie_id)

	var elim_svs: Array[String] = []
	for s_v: Variant in state.survivors.values():
		var victim: CoreState.SurvivorState = s_v
		if victim.status == CoreState.SurvivorStatus.ALIVE and victim.zone_id == target_zone:
			apply_wounds_to_survivor(state, loader, victim, 2, false, true, null)
			elim_svs.append(victim.survivor_id)
	return {"ok": true, "molotov": true, "killed": killed, "eliminated_survivors": elim_svs}


static func _next_target_tier(state: CoreState.GameState, killer: CoreState.SurvivorState, zid: String, mode: String, free_target: bool, excl: Array[String]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if free_target or mode == "melee":
		for z: CoreState.ZombieState in state.active_zombies:
			if z.zone_id == zid:
				out.append({"kind": "zombie", "id": z.zombie_id, "ref": z})
		return out
	# Tier 1: Other ALIVE survivors (H2-03)
	for s_v: Variant in state.survivors.values():
		var s: CoreState.SurvivorState = s_v
		if s.status == CoreState.SurvivorStatus.ALIVE and s.zone_id == zid and s.survivor_id != killer.survivor_id and not (s.survivor_id in excl):
			out.append({"kind": "survivor", "id": s.survivor_id, "ref": s})
	if not out.is_empty():
		return out
	# Tier 2: Walkers -> Tier 3: Fatty/Abomination -> Tier 4: Runners
	for group: Array in [["walker"], ["fatty", "abomination"], ["runner"]]:
		for z: CoreState.ZombieState in state.active_zombies:
			if z.zone_id == zid and (z.zombie_type in group):
				out.append({"kind": "zombie", "id": z.zombie_id, "ref": z})
		if not out.is_empty():
			return out
	return out


static func _find_hand_weapon(sv: CoreState.SurvivorState, loader: DataLoader, want_id: String, want_idx: int, mode: String) -> int:
	if want_idx >= 0 and want_idx < sv.hand_slots.size() and sv.hand_slots[want_idx] != null:
		return want_idx
	for i: int in range(sv.hand_slots.size()):
		var inst: CoreState.EquipmentInstance = sv.hand_slots[i]
		if inst == null:
			continue
		if not want_id.is_empty() and inst.card_id != want_id:
			continue
		if not _get_profile(loader.get_equipment_def(inst.card_id), mode).is_empty():
			return i
	return -1


static func _get_profile(w_def: Dictionary, mode: String) -> Dictionary:
	for p_v: Variant in w_def.get("profiles", []):
		var p: Dictionary = p_v
		if String(p.get("mode", "")) == mode:
			return p
	return {}


static func _count_reroll_cards(sv: CoreState.SurvivorState, loader: DataLoader, weapon_id: String) -> int:
	var cnt: int = 0
	var all_slots: Array[CoreState.EquipmentInstance] = []
	all_slots.append_array(sv.hand_slots)
	all_slots.append_array(sv.reserve_slots)
	for inst: CoreState.EquipmentInstance in all_slots:
		if inst == null:
			continue
		var def: Dictionary = loader.get_equipment_def(inst.card_id)
		if String(def.get("effect", "")) == "reroll_all_dice_for_listed_weapons":
			if weapon_id in def.get("applies_to", []):
				cnt += 1
	return cnt


static func _roll_dice(engine: Object, n: int) -> Array[int]:
	var res: Array[int] = []
	for _i: int in range(n):
		res.append(int(engine.roll_d6()))
	return res


static func _count_hits(rolls: Array[int], acc: int) -> int:
	var h: int = 0
	for r: int in rolls:
		if r >= acc:
			h += 1
	return h


static func _place_wound_card(sv: CoreState.SurvivorState, w_card: CoreState.EquipmentInstance) -> void:
	for i: int in range(sv.reserve_slots.size()):
		if sv.reserve_slots[i] == null:
			sv.reserve_slots[i] = w_card
			return
	for i: int in range(sv.hand_slots.size()):
		if sv.hand_slots[i] == null:
			sv.hand_slots[i] = w_card
			return
	sv.reserve_slots.append(w_card)


static func _list_non_wound_ids(sv: CoreState.SurvivorState) -> Array[String]:
	var out: Array[String] = []
	for inst: CoreState.EquipmentInstance in sv.hand_slots:
		if inst != null and inst.card_id != "wounded":
			out.append(inst.instance_id)
	for inst: CoreState.EquipmentInstance in sv.reserve_slots:
		if inst != null and inst.card_id != "wounded":
			out.append(inst.instance_id)
	return out


static func _count_carried_cards(sv: CoreState.SurvivorState) -> int:
	var c: int = 0
	for inst: CoreState.EquipmentInstance in sv.hand_slots:
		if inst != null: c += 1
	for inst: CoreState.EquipmentInstance in sv.reserve_slots:
		if inst != null: c += 1
	return c


static func _eliminate_survivor(state: CoreState.GameState, sv: CoreState.SurvivorState) -> void:
	sv.status = CoreState.SurvivorStatus.ELIMINATED
	sv.zone_id = ""
	sv.car_id = ""
	sv.car_seat = CoreState.CarSeat.NONE
	sv.ap_remaining = 0
	for i: int in range(sv.hand_slots.size()):
		if sv.hand_slots[i] != null:
			if sv.hand_slots[i].card_id == "wounded": state.wounded_supply.append(sv.hand_slots[i])
			else: state.equipment_discard.append(sv.hand_slots[i])
			sv.hand_slots[i] = null
	for i: int in range(sv.reserve_slots.size()):
		if sv.reserve_slots[i] != null:
			if sv.reserve_slots[i].card_id == "wounded": state.wounded_supply.append(sv.reserve_slots[i])
			else: state.equipment_discard.append(sv.reserve_slots[i])
			sv.reserve_slots[i] = null
