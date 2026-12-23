class_name ZombieAI
extends RefCounted

## HOOK-03: Zombie activation (H3-01..H3-05), Effective Noise, LOS-first targeting,
## splitting without Fatty escorts, SYSTEM_TIE_BREAKER, Tough boundary, and M07 exits.
## Zero UI dependencies; strictly adheres to SPEC_LOCK.md (ADJ-02/12/13/14/15/16/20/24).


static func run_activation(state: CoreState.GameState, loader: DataLoader, ev: CoreState.InterruptEvent, engine: Object) -> Dictionary:
	var is_formal: bool = ev.source == "ZOMBIES_PHASE"
	var filter_type: String = ev.zombie_type
	var passes: int = 2 if (ev.event_type == "EXTRA_ACTIVATION" and filter_type == "runner") else 1
	var total_attacks: int = 0
	var total_moves: int = 0
	var total_splits: int = 0

	for _p: int in range(passes):
		if state.game_result != CoreState.GameResult.IN_PROGRESS:
			break
		var eligible: Array[CoreState.ZombieState] = _collect_eligible(state, filter_type)
		for z: CoreState.ZombieState in eligible:
			z.has_attacked_this_step = false

		# Substep 1: All attacks resolve before any movement (H3-01)
		total_attacks += _run_attack_substep(state, loader, eligible, is_formal, engine)
		if state.game_result != CoreState.GameResult.IN_PROGRESS or state.pending_prompt != null:
			break

		# Substep 2: Movement & Splitting sorted by SYSTEM_TIE_BREAKER zone_id ascending (H3-02, H3-03, ADJ-15)
		var mres: Dictionary = _run_move_substep(state, loader, eligible, engine)
		total_moves += int(mres["moves"])
		total_splits += int(mres["splits"])

	return {"ok": true, "attacks": total_attacks, "moves": total_moves, "splits": total_splits}


static func effective_noise(state: CoreState.GameState, zone_id: String) -> int:
	var zid: String = state.resolve_zone_id(zone_id)
	var base: int = int(state.zone_noise_tokens.get(zid, 0)) + int(state.zone_permanent_noise.get(zid, 0))
	for sv_v: Variant in state.survivors.values():
		var sv: CoreState.SurvivorState = sv_v
		if sv.status == CoreState.SurvivorStatus.ALIVE and sv.zone_id == zid and not sv.ninja_silent_active:
			base += 1
	if not state.loud_override.is_empty() and String(state.loud_override.get("zone_id", "")) == zid:
		base += 1000000
	return base


static func compute_target_zones(state: CoreState.GameState, from_zone: String) -> Array[String]:
	var visible_sv_zones: Dictionary = {}
	for sv_v: Variant in state.survivors.values():
		var sv: CoreState.SurvivorState = sv_v
		if sv.status != CoreState.SurvivorStatus.ALIVE or sv.zone_id.is_empty():
			continue
		if visible_sv_zones.has(sv.zone_id):
			continue
		var los: Dictionary = Topology.check_los(state, from_zone, sv.zone_id)
		if bool(los.get("visible", false)):
			visible_sv_zones[sv.zone_id] = effective_noise(state, sv.zone_id)

	# Priority 1: Visible ALIVE survivors — ALWAYS overrides Loud (ADJ-12), tie-break by Effective Noise (ADJ-13)
	if not visible_sv_zones.is_empty():
		return _max_noise_zones(visible_sv_zones)

	# Priority 2: Loudest zone on entire board (including permanent noise & Loud override)
	var noise_map: Dictionary = {}
	for zid_v: Variant in state.zones.keys():
		var zid: String = String(zid_v)
		var n: int = effective_noise(state, zid)
		if n > 0:
			noise_map[zid] = n
	return _max_noise_zones(noise_map)


static func resume_damage_target_prompt(state: CoreState.GameState, loader: DataLoader, prompt: CoreState.PendingPrompt, choice: Dictionary, engine: Object) -> Dictionary:
	var target_id: String = String(choice.get("survivor_id", ""))
	if not (target_id in prompt.options):
		return {"ok": false, "error": "INVALID_SURVIVOR_TARGET"}
	var p: Dictionary = prompt.payload
	var target_sv: CoreState.SurvivorState = state.survivors[target_id]
	var is_formal: bool = bool(p.get("is_formal", true))
	var remaining: int = int(p.get("remaining_attacks", 1)) - 1
	state.pending_prompt = null
	_apply_single_zombie_hit(state, loader, target_sv, is_formal, engine)
	if remaining > 0 and state.pending_prompt == null:
		var alive_here: Array[CoreState.SurvivorState] = _alive_survivors_in_zone(state, String(p["zone_id"]))
		if alive_here.size() == 1:
			for _i: int in range(remaining):
				if alive_here[0].status == CoreState.SurvivorStatus.ALIVE and state.pending_prompt == null:
					_apply_single_zombie_hit(state, loader, alive_here[0], is_formal, engine)
		elif alive_here.size() > 1:
			var opts: Array = []
			for sv: CoreState.SurvivorState in alive_here:
				opts.append(sv.survivor_id)
			p["remaining_attacks"] = remaining
			state.pending_prompt = CoreState.PendingPrompt.new(engine.next_prompt_id("zdm"), "ZOMBIE_DAMAGE_TARGET", opts[0], opts, p)
	return {"ok": true}


static func _run_attack_substep(state: CoreState.GameState, loader: DataLoader, eligible: Array[CoreState.ZombieState], is_formal: bool, engine: Object) -> int:
	var by_zone: Dictionary = {}
	for z: CoreState.ZombieState in eligible:
		if not by_zone.has(z.zone_id):
			by_zone[z.zone_id] = []
		(by_zone[z.zone_id] as Array).append(z)

	var zids: Array[String] = []
	for k_v: Variant in by_zone.keys():
		zids.append(String(k_v))
	zids.sort()

	var attacks: int = 0
	for zid: String in zids:
		var alive_here: Array[CoreState.SurvivorState] = _alive_survivors_in_zone(state, zid)
		if alive_here.is_empty():
			continue
		var attackers: Array = by_zone[zid]
		# All zombies in zone consume their action attacking (Feeding Frenzy overkill, H3-01)
		for z_v: Variant in attackers:
			(z_v as CoreState.ZombieState).has_attacked_this_step = true
		attacks += attackers.size()

		if alive_here.size() == 1:
			var target: CoreState.SurvivorState = alive_here[0]
			for _i: int in range(attackers.size()):
				if target.status != CoreState.SurvivorStatus.ALIVE:
					break
				_apply_single_zombie_hit(state, loader, target, is_formal, engine)
				if state.pending_prompt != null:
					return attacks
		else:
			var opts: Array = []
			for sv: CoreState.SurvivorState in alive_here:
				opts.append(sv.survivor_id)
			state.pending_prompt = CoreState.PendingPrompt.new(
				engine.next_prompt_id("zdm"), "ZOMBIE_DAMAGE_TARGET", opts[0], opts,
				{"zone_id": zid, "remaining_attacks": attackers.size(), "is_formal": is_formal}
			)
			return attacks
	return attacks


static func _apply_single_zombie_hit(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, is_formal: bool, engine: Object) -> void:
	# ADJ-02: Tough negates first zombie attack ONLY during formal Zombies' Phase
	if is_formal and ("tough" in sv.unlocked_skills) and not sv.tough_used_this_zombies_phase:
		sv.tough_used_this_zombies_phase = true
		return
	Combat.apply_wounds_to_survivor(state, loader, sv, 1, true, false, engine)
	# ADJ-24: Clearing Loud override immediately upon caster elimination
	if sv.status == CoreState.SurvivorStatus.ELIMINATED and String(state.loud_override.get("caster_survivor_id", "")) == sv.survivor_id:
		state.loud_override.clear()


static func _run_move_substep(state: CoreState.GameState, loader: DataLoader, eligible: Array[CoreState.ZombieState], engine: Object) -> Dictionary:
	var groups: Dictionary = {}
	for z: CoreState.ZombieState in eligible:
		if z.has_attacked_this_step:
			continue
		if not groups.has(z.zone_id):
			groups[z.zone_id] = {}
		var by_type: Dictionary = groups[z.zone_id]
		if not by_type.has(z.zombie_type):
			by_type[z.zombie_type] = []
		(by_type[z.zombie_type] as Array).append(z)

	var zids: Array[String] = []
	for k_v: Variant in groups.keys():
		zids.append(String(k_v))
	zids.sort()

	var moves: int = 0
	var splits: int = 0
	var zombie_exits: Array = state.mission_counters.get("zombie_exit_zones", [])
	var zrules: Dictionary = loader.ruleset.get("zombies", {})

	for zid: String in zids:
		var targets: Array[String] = compute_target_zones(state, zid)
		if targets.is_empty():
			continue
		var branches: Array[String] = Topology.get_zombie_next_steps(state, zid, targets)
		if branches.is_empty():
			continue

		var by_type: Dictionary = groups[zid]
		var tkeys: Array[String] = []
		for tk_v: Variant in by_type.keys():
			tkeys.append(String(tk_v))
		tkeys.sort()

		for ztype: String in tkeys:
			var grp: Array = by_type[ztype]
			var can_split: bool = bool((zrules.get(ztype, {}) as Dictionary).get("can_split", true))
			if branches.size() == 1 or not can_split:
				var dest: String = branches[0]
				for z_v: Variant in grp:
					_move_zombie_to(state, z_v as CoreState.ZombieState, dest, zombie_exits)
					moves += 1
			else:
				splits += 1
				var k: int = branches.size()
				var n: int = grp.size()
				var per_b: int = int(ceili(float(n) / float(k)))
				var needed: int = k * per_b - n
				var all_z: Array[CoreState.ZombieState] = []
				for z_v: Variant in grp:
					all_z.append(z_v as CoreState.ZombieState)
				var placed: int = 0
				for _i: int in range(needed):
					var avail: int = int(state.miniature_pool.get(ztype, 0))
					if avail <= 0:
						break
					state.miniature_pool[ztype] = avail - 1
					var nz: CoreState.ZombieState = CoreState.ZombieState.new(engine.next_zombie_uid(ztype), ztype, zid)
					state.active_zombies.append(nz)
					all_z.append(nz)
					placed += 1
				# Round-robin across SYSTEM_TIE_BREAKER ordered branches (ADJ-15)
				for idx: int in range(all_z.size()):
					_move_zombie_to(state, all_z[idx], branches[idx % k], zombie_exits)
					moves += 1
				if placed < needed:
					state.interrupt_stack.append(CoreState.InterruptEvent.new("EXTRA_ACTIVATION", ztype, "MINIATURE_EXHAUSTION"))

	return {"moves": moves, "splits": splits}


static func _move_zombie_to(state: CoreState.GameState, z: CoreState.ZombieState, dest: String, zombie_exits: Array) -> void:
	z.zone_id = dest
	if dest in zombie_exits:
		# ADJ-20: M07 escaped zombie set aside WITHOUT returning to miniature_pool
		var idx: int = state.active_zombies.find(z)
		if idx >= 0:
			state.active_zombies.remove_at(idx)
		state.mission_counters["zombies_escaped"] = int(state.mission_counters.get("zombies_escaped", 0)) + 1


static func _collect_eligible(state: CoreState.GameState, filter_type: String) -> Array[CoreState.ZombieState]:
	var out: Array[CoreState.ZombieState] = []
	for z: CoreState.ZombieState in state.active_zombies:
		if filter_type == "all" or z.zombie_type == filter_type:
			out.append(z)
	return out


static func _alive_survivors_in_zone(state: CoreState.GameState, zid: String) -> Array[CoreState.SurvivorState]:
	var out: Array[CoreState.SurvivorState] = []
	for sv_v: Variant in state.survivors.values():
		var sv: CoreState.SurvivorState = sv_v
		if sv.status == CoreState.SurvivorStatus.ALIVE and sv.zone_id == zid:
			out.append(sv)
	out.sort_custom(func(a: CoreState.SurvivorState, b: CoreState.SurvivorState) -> bool: return a.survivor_id < b.survivor_id)
	return out


static func _max_noise_zones(noise_map: Dictionary) -> Array[String]:
	var best: int = -1
	var out: Array[String] = []
	for zid_v: Variant in noise_map.keys():
		var zid: String = String(zid_v)
		var val: int = int(noise_map[zid])
		if val > best:
			best = val
			out = [zid]
		elif val == best:
			out.append(zid)
	out.sort()
	return out
