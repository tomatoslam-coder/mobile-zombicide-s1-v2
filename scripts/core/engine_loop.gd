class_name EngineLoop
extends RefCounted

## CORE: Master State Loop, LIFO interrupt_stack, PendingPrompt pause/resume,
## deterministic RNG/dice injection, global danger level, and win/loss evaluation.
## Zero UI dependencies; exposes M3 hooks (zombie_ai_runner, skills_hook, mission_rules_hook).

var state: CoreState.GameState = null
var loader: DataLoader = null
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var injected_rolls: Array[int] = []
var event_log: Array[Dictionary] = []

# M3 extensible hooks
var zombie_ai_runner: Callable = Callable()
var skills_hook: Callable = Callable()
var mission_rules_hook: Callable = Callable()

var _uid_counter: int = 0
var _prompt_counter: int = 0


func _init(p_loader: DataLoader = null) -> void:
	loader = p_loader if p_loader != null else DataLoader.new("res://data")
	if loader.tiles_by_id.is_empty():
		loader.load_all("00")


func setup_mission(mission_id: String, survivor_ids: Array[String], rng_seed: int = 12345) -> CoreState.GameState:
	rng.seed = rng_seed
	injected_rolls.clear()
	event_log.clear()
	_uid_counter = 0
	_prompt_counter = 0

	var mcfg: Dictionary = loader.get_mission_def(mission_id)
	state = Topology.build_board(mcfg, loader.tiles_by_id)
	state.current_phase = CoreState.Phase.SETUP
	state.turn_number = 0
	state.game_result = CoreState.GameResult.IN_PROGRESS

	# Mark any pre_opened_buildings (ADJ-17)
	for pre_v: Variant in mcfg.get("pre_opened_buildings", []):
		var pre_id: String = String(pre_v)
		if state.buildings.has(pre_id):
			(state.buildings[pre_id] as CoreState.BuildingCompartment).has_been_opened = true

	var deck_res: Dictionary = DeckManager.init_decks(state, loader, mcfg, rng)
	var starting_pool: Array = deck_res.get("starting_pool", [])
	MissionRules.setup_mission_rules(state, mcfg, rng)
	_setup_spawns_objectives_cars_zombies(mcfg)
	_setup_survivors(mcfg, survivor_ids, starting_pool)

	state.current_phase = CoreState.Phase.PLAYERS_PHASE
	state.turn_number = 1
	state.first_player_index = 0
	state.active_player_index = 0
	_activate_next_survivor()
	return state


func dispatch(cmd: Dictionary) -> Dictionary:
	if state == null:
		return {"ok": false, "error": "NOT_INITIALIZED"}
	if state.pending_prompt != null:
		return {"ok": false, "error": "PENDING_PROMPT_ACTIVE", "pending_prompt": state.pending_prompt}
	if state.game_result != CoreState.GameResult.IN_PROGRESS:
		return {"ok": false, "error": "GAME_OVER"}

	var ctype: String = String(cmd.get("type", ""))
	if ctype == "SELECT_SURVIVOR":
		var sid: String = String(cmd.get("survivor_id", ""))
		var sv: CoreState.SurvivorState = state.survivors.get(sid, null)
		if sv == null or sv.status != CoreState.SurvivorStatus.ALIVE or sv.activated_this_turn:
			return {"ok": false, "error": "CANNOT_SELECT_SURVIVOR"}
		state.active_survivor_id = sid
		_prepare_survivor_ap(sv)
		return {"ok": true, "active_survivor_id": sid}

	var active_sid: String = String(cmd.get("survivor_id", state.active_survivor_id))
	var actor: CoreState.SurvivorState = state.survivors.get(active_sid, null)
	if actor == null:
		return {"ok": false, "error": "NO_ACTIVE_SURVIVOR"}
	state.active_survivor_id = active_sid

	var res: Dictionary
	if Skills.can_handle_command(ctype):
		res = Skills.execute_skill_command(state, loader, actor, cmd, self)
	elif MissionRules.can_handle_command(ctype):
		res = MissionRules.execute_mission_command(state, actor, cmd)
	else:
		res = Actions.execute(state, loader, actor, cmd, self)
	if not bool(res.get("ok", false)):
		return res
	if ctype == "TAKE_OBJECTIVE":
		res["mission_effects"] = MissionRules.on_objective_taken(state, loader, actor, String(res.get("objective_id", "")), rng, cmd)

	if state.pending_prompt == null:
		_post_step_finalize(actor)
	res["pending_prompt"] = state.pending_prompt
	res["phase"] = state.current_phase
	res["game_result"] = state.game_result
	return res


func respond_prompt(prompt_id: String, choice: Dictionary) -> Dictionary:
	if state == null or state.pending_prompt == null:
		return {"ok": false, "error": "NO_PENDING_PROMPT"}
	if state.pending_prompt.prompt_id != prompt_id:
		return {"ok": false, "error": "PROMPT_ID_MISMATCH"}

	var prompt: CoreState.PendingPrompt = state.pending_prompt
	var res: Dictionary = {"ok": true}
	match prompt.prompt_type:
		"REROLL_OFFER":
			res = Combat.resume_reroll_prompt(state, loader, prompt, choice, self)
		"DAMAGE_ALLOCATION":
			res = Combat.resume_allocation_prompt(state, loader, prompt, choice, self)
		"ZOMBIE_DAMAGE_TARGET":
			res = ZombieAI.resume_damage_target_prompt(state, loader, prompt, choice, self)
		"WOUND_DISCARD":
			res = _resolve_wound_discard(prompt, choice)
		"LEVEL_UP_SKILL":
			res = _resolve_level_up_skill(prompt, choice)
		_:
			return {"ok": false, "error": "UNKNOWN_PROMPT_TYPE"}

	if not bool(res.get("ok", false)):
		return res
	if state.pending_prompt == null:
		var actor: CoreState.SurvivorState = state.survivors.get(state.active_survivor_id, null)
		_post_step_finalize(actor)
	res["pending_prompt"] = state.pending_prompt
	res["game_result"] = state.game_result
	return res


func push_interrupt(ev: CoreState.InterruptEvent) -> void:
	state.interrupt_stack.append(ev)


func process_interrupts() -> void:
	while not state.interrupt_stack.is_empty() and state.pending_prompt == null and state.game_result == CoreState.GameResult.IN_PROGRESS:
		var ev: CoreState.InterruptEvent = state.interrupt_stack.pop_back()
		match ev.event_type:
			"BUILDING_REVEAL":
				var zid: String = String(ev.payload.get("zone_id", ""))
				var cid: int = DeckManager.draw_zombie_card(state, rng)
				if cid > 0:
					var sres: Dictionary = DeckManager.resolve_spawn_card(state, loader, cid, zid, get_global_danger_level(), Callable(self, "next_zombie_uid"))
					event_log.append({"type": "BUILDING_REVEAL", "zone_id": zid, "card_id": cid, "result": sres})
			"AAAHH_SPAWN":
				var azid: String = String(ev.payload.get("zone_id", ""))
				var ares: Dictionary = DeckManager.spawn_zombies_in_zone(state, loader, azid, "walker", 1, false, Callable(self, "next_zombie_uid"))
				event_log.append({"type": "AAAHH_SPAWN", "zone_id": azid, "result": ares})
			"EXTRA_ACTIVATION":
				if zombie_ai_runner.is_valid():
					zombie_ai_runner.call(state, ev)
				else:
					ZombieAI.run_activation(state, loader, ev, self)
				event_log.append({"type": "EXTRA_ACTIVATION", "zombie_type": ev.zombie_type, "source": ev.source})
		_check_win_loss()


func get_global_danger_level() -> int:
	var max_xp: int = 0
	for sv_v: Variant in state.survivors.values():
		var sv: CoreState.SurvivorState = sv_v
		# ADJ-01: highest_in_game_survivor includes ALIVE and EXITED_BOARD; excludes ELIMINATED
		if sv.status == CoreState.SurvivorStatus.ALIVE or sv.status == CoreState.SurvivorStatus.EXITED_BOARD:
			if sv.xp > max_xp:
				max_xp = sv.xp
	return Combat.tier_for_xp(loader, max_xp)


func run_zombies_phase() -> void:
	for sv_v: Variant in state.survivors.values():
		(sv_v as CoreState.SurvivorState).tough_used_this_zombies_phase = false

	state.current_phase = CoreState.Phase.ZOMBIES_ACTIVATION_STEP1
	var ev1: CoreState.InterruptEvent = CoreState.InterruptEvent.new("ZOMBIES_STEP1", "all", "ZOMBIES_PHASE")
	if zombie_ai_runner.is_valid():
		zombie_ai_runner.call(state, ev1)
	else:
		ZombieAI.run_activation(state, loader, ev1, self)
	process_interrupts()
	_check_win_loss()
	if state.game_result != CoreState.GameResult.IN_PROGRESS or state.pending_prompt != null:
		return

	state.current_phase = CoreState.Phase.ZOMBIES_ACTIVATION_RUNNERS_STEP2
	var ev2: CoreState.InterruptEvent = CoreState.InterruptEvent.new("ZOMBIES_STEP2_RUNNERS", "runner", "ZOMBIES_PHASE")
	if zombie_ai_runner.is_valid():
		zombie_ai_runner.call(state, ev2)
	else:
		ZombieAI.run_activation(state, loader, ev2, self)
	process_interrupts()
	_check_win_loss()
	if state.game_result != CoreState.GameResult.IN_PROGRESS or state.pending_prompt != null:
		return

	state.current_phase = CoreState.Phase.ZOMBIES_SPAWN
	for sz: CoreState.SpawnZoneState in state.spawn_zones:
		if not sz.is_active or state.game_result != CoreState.GameResult.IN_PROGRESS or state.pending_prompt != null:
			continue
		var cid: int = DeckManager.draw_zombie_card(state, rng)
		if cid > 0:
			var sres: Dictionary = DeckManager.resolve_spawn_card(state, loader, cid, sz.zone_id, get_global_danger_level(), Callable(self, "next_zombie_uid"))
			event_log.append({"type": "ZOMBIE_SPAWN", "zone_id": sz.zone_id, "card_id": cid, "result": sres})
			process_interrupts()


func run_end_phase() -> void:
	state.current_phase = CoreState.Phase.END_PHASE
	state.zone_noise_tokens.clear()

	for sv_v: Variant in state.survivors.values():
		var sv: CoreState.SurvivorState = sv_v
		if sv.status != CoreState.SurvivorStatus.ALIVE:
			continue
		sv.activated_this_turn = false
		sv.has_searched_this_turn = false
		sv.killed_zombie_this_turn = false
		sv.once_per_turn_skills_used.clear()
		for inst: CoreState.EquipmentInstance in sv.hand_slots + sv.reserve_slots:
			if inst != null:
				inst.is_loaded = true

	# ADJ-03: Advance first_player_index clockwise to next player owning >=1 ALIVE survivor
	if not state.player_order.is_empty():
		var n: int = state.player_order.size()
		for step: int in range(1, n + 1):
			var cand_idx: int = (state.first_player_index + step) % n
			if _player_has_alive_survivor(state.player_order[cand_idx]):
				state.first_player_index = cand_idx
				break

	state.turn_number += 1
	state.current_phase = CoreState.Phase.PLAYERS_PHASE
	state.active_player_index = state.first_player_index
	_activate_next_survivor()


func roll_d6() -> int:
	if not injected_rolls.is_empty():
		return injected_rolls.pop_front()
	return rng.randi_range(1, 6)


func next_zombie_uid(ztype: String) -> String:
	_uid_counter += 1
	return "%s_%d" % [ztype, _uid_counter]


func next_prompt_id(prefix: String) -> String:
	_prompt_counter += 1
	return "%s_%d" % [prefix, _prompt_counter]


func _post_step_finalize(actor: CoreState.SurvivorState) -> void:
	process_interrupts()
	_check_win_loss()
	if state.game_result != CoreState.GameResult.IN_PROGRESS or state.pending_prompt != null:
		return
	if state.current_phase != CoreState.Phase.PLAYERS_PHASE:
		_resume_zombies_phase_after_prompt()
		return
	if actor != null and actor.status == CoreState.SurvivorStatus.ALIVE and actor.ap_remaining <= 0:
		actor.activated_this_turn = true
	if _all_alive_activated():
		run_zombies_phase()
		if state.game_result == CoreState.GameResult.IN_PROGRESS and state.pending_prompt == null:
			run_end_phase()
	elif actor == null or actor.activated_this_turn or actor.status != CoreState.SurvivorStatus.ALIVE:
		_activate_next_survivor()


func _resume_zombies_phase_after_prompt() -> void:
	if state.current_phase == CoreState.Phase.ZOMBIES_ACTIVATION_STEP1:
		state.current_phase = CoreState.Phase.ZOMBIES_ACTIVATION_RUNNERS_STEP2
		var ev2: CoreState.InterruptEvent = CoreState.InterruptEvent.new("ZOMBIES_STEP2_RUNNERS", "runner", "ZOMBIES_PHASE")
		if zombie_ai_runner.is_valid(): zombie_ai_runner.call(state, ev2)
		else: ZombieAI.run_activation(state, loader, ev2, self)
		process_interrupts()
		_check_win_loss()
		if state.game_result != CoreState.GameResult.IN_PROGRESS or state.pending_prompt != null:
			return
	if state.current_phase == CoreState.Phase.ZOMBIES_ACTIVATION_RUNNERS_STEP2:
		state.current_phase = CoreState.Phase.ZOMBIES_SPAWN
		for sz: CoreState.SpawnZoneState in state.spawn_zones:
			if not sz.is_active or state.game_result != CoreState.GameResult.IN_PROGRESS or state.pending_prompt != null:
				continue
			var cid: int = DeckManager.draw_zombie_card(state, rng)
			if cid > 0:
				var sres: Dictionary = DeckManager.resolve_spawn_card(state, loader, cid, sz.zone_id, get_global_danger_level(), Callable(self, "next_zombie_uid"))
				event_log.append({"type": "ZOMBIE_SPAWN", "zone_id": sz.zone_id, "card_id": cid, "result": sres})
				process_interrupts()
	if state.game_result == CoreState.GameResult.IN_PROGRESS and state.pending_prompt == null:
		run_end_phase()


func _check_win_loss() -> void:
	if mission_rules_hook.is_valid():
		mission_rules_hook.call(state)
	else:
		MissionRules.evaluate_win_loss(state)
	if state.game_result != CoreState.GameResult.IN_PROGRESS:
		state.current_phase = CoreState.Phase.GAME_OVER
		return

	var alive_cnt: int = 0
	for sv_v: Variant in state.survivors.values():
		if (sv_v as CoreState.SurvivorState).status == CoreState.SurvivorStatus.ALIVE:
			alive_cnt += 1
	if alive_cnt == 0:
		state.game_result = CoreState.GameResult.DEFEAT
		state.current_phase = CoreState.Phase.GAME_OVER


func _resolve_wound_discard(prompt: CoreState.PendingPrompt, choice: Dictionary) -> Dictionary:
	var sv: CoreState.SurvivorState = state.survivors[String(prompt.payload["survivor_id"])]
	var iid: String = String(choice.get("instance_id", ""))
	if not (iid in prompt.options):
		return {"ok": false, "error": "INVALID_DISCARD_CHOICE"}
	var removed: CoreState.EquipmentInstance = Actions._remove_card_by_instance(sv, iid)
	if removed != null:
		state.equipment_discard.append(removed)
	state.pending_prompt = null
	return {"ok": true, "discarded": iid}


func _resolve_level_up_skill(prompt: CoreState.PendingPrompt, choice: Dictionary) -> Dictionary:
	var sv: CoreState.SurvivorState = state.survivors[String(prompt.payload["survivor_id"])]
	var skill: String = String(choice.get("skill_id", ""))
	if not (skill in prompt.options):
		return {"ok": false, "error": "INVALID_SKILL_CHOICE"}
	if not (skill in sv.unlocked_skills):
		sv.unlocked_skills.append(skill)
	state.pending_prompt = null
	return {"ok": true, "unlocked_skill": skill}


func _setup_spawns_objectives_cars_zombies(mcfg: Dictionary) -> void:
	state.spawn_zones.clear()
	for sz_v: Variant in mcfg.get("spawn_zones", []):
		var sz: Dictionary = sz_v
		var zid: String = state.resolve_zone_id("%s:%s" % [String(sz.get("tile_id", "")), String(sz.get("zone_id", ""))])
		state.spawn_zones.append(CoreState.SpawnZoneState.new(String(sz.get("id", "")), zid, String(sz.get("color", "red")), bool(sz.get("active", true))))

	state.objective_tokens.clear()
	for ob_v: Variant in mcfg.get("objectives", []):
		var ob: Dictionary = ob_v
		var ozid: String = state.resolve_zone_id("%s:%s" % [String(ob.get("tile_id", "")), String(ob.get("zone_id", ""))])
		state.objective_tokens.append(CoreState.ObjectiveState.new(String(ob.get("id", "")), ozid, String(ob.get("color", "red")), int(ob.get("xp_reward", 5))))

	state.cars.clear()
	var allow_drv: bool = bool(mcfg.get("special_rules", {}).get("allow_driving", false))
	for v_v: Variant in mcfg.get("vehicles", []):
		var v: Dictionary = v_v
		var vzid: String = state.resolve_zone_id("%s:%s" % [String(v.get("tile_id", "")), String(v.get("zone_id", ""))])
		state.cars.append(CoreState.CarState.new(String(v.get("id", "")), String(v.get("type", "police_car")), vzid, bool(v.get("drivable", allow_drv))))

	state.active_zombies.clear()
	for iz_v: Variant in mcfg.get("initial_zombies", []):
		var iz: Dictionary = iz_v
		var zzid: String = state.resolve_zone_id("%s:%s" % [String(iz.get("tile_id", "")), String(iz.get("zone_id", ""))])
		DeckManager.spawn_zombies_in_zone(state, loader, zzid, String(iz.get("zombie_type", "walker")), int(iz.get("count", 1)), false, Callable(self, "next_zombie_uid"))


func _setup_survivors(mcfg: Dictionary, survivor_ids: Array[String], starting_pool: Array) -> void:
	state.survivors.clear()
	state.player_order.clear()
	var ps: Dictionary = mcfg.get("player_start", {})
	var start_zid: String = state.resolve_zone_id("%s:%s" % [String(ps.get("tile_id", "")), String(ps.get("zone_id", ""))])
	for i: int in range(survivor_ids.size()):
		var sid: String = survivor_ids[i]
		var pid: String = "p%d" % (i + 1)
		state.player_order.append(pid)
		var sv: CoreState.SurvivorState = CoreState.SurvivorState.new(sid, pid)
		sv.zone_id = start_zid
		var sdef: Dictionary = loader.get_survivor_def(sid)
		for bsk_v: Variant in sdef.get("skills", {}).get("blue", []):
			sv.unlocked_skills.append(String(bsk_v))
		if not starting_pool.is_empty():
			var idx: int = rng.randi_range(0, starting_pool.size() - 1)
			sv.hand_slots[0] = starting_pool[idx]
			starting_pool.remove_at(idx)
		Skills.apply_setup_skills(state, loader, sv)
		state.survivors[sid] = sv


func _activate_next_survivor() -> void:
	var n: int = state.player_order.size()
	for offset: int in range(n):
		var pid: String = state.player_order[(state.first_player_index + offset) % n]
		for sv_v: Variant in state.survivors.values():
			var sv: CoreState.SurvivorState = sv_v
			if sv.owner_player_id == pid and sv.status == CoreState.SurvivorStatus.ALIVE and not sv.activated_this_turn:
				state.active_player_index = (state.first_player_index + offset) % n
				state.active_survivor_id = sv.survivor_id
				_prepare_survivor_ap(sv)
				return
	state.active_survivor_id = ""


func _prepare_survivor_ap(sv: CoreState.SurvivorState) -> void:
	Skills.prepare_survivor_turn(state, loader, sv)


func _all_alive_activated() -> bool:
	for sv_v: Variant in state.survivors.values():
		var sv: CoreState.SurvivorState = sv_v
		if sv.status == CoreState.SurvivorStatus.ALIVE and not sv.activated_this_turn:
			return false
	return true


func _player_has_alive_survivor(pid: String) -> bool:
	for sv_v: Variant in state.survivors.values():
		var sv: CoreState.SurvivorState = sv_v
		if sv.owner_player_id == pid and sv.status == CoreState.SurvivorStatus.ALIVE:
			return true
	return false
