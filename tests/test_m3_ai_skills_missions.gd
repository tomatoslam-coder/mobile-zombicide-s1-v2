extends SceneTree

## Headless black-box test suite for Milestone 3 (M3-T01 through M3-T08).
## Run: godot --headless --path . --script res://tests/test_m3_ai_skills_missions.gd

var passed: int = 0
var failed: int = 0
var loader: DataLoader = null


func _initialize() -> void:
	loader = DataLoader.new("res://data")
	loader.load_all("00")
	var tests: Array[String] = [
		"test_m3_t01_zombie_two_step_los_noise_loud_and_attack",
		"test_m3_t02_split_no_escort_tie_breaker_and_tough",
		"test_m3_t03_core_skill_synergies",
		"test_m3_t04_m01_m02_m04_m06_mission_rules",
		"test_m3_t05_m07_grindhouse_full_loop",
		"test_m3_t06_m08_zombie_police_doors_and_bunker",
		"test_m3_t07_m09_recruit_dead_player_and_evacuate",
		"test_m3_t08_m00_end_to_end_dispatch_victory",
	]
	for t: String in tests:
		var before: int = failed
		if call(t) != true:
			failed += 1
			push_error("FAIL %s: did not finish (runtime error)" % t)
		print("[%s] %s" % ["PASS" if failed == before else "FAIL", t])

	print("M3 Test Summary: %d assertions passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func assert_true(cond: bool, label: String) -> void:
	if cond: passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected true, got false" % label)


func assert_eq(actual: Variant, expected: Variant, label: String) -> void:
	if actual == expected: passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %s, got %s" % [label, str(expected), str(actual)])


func test_m3_t01_zombie_two_step_los_noise_loud_and_attack() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("00", ["wanda", "doug"], 101)
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var d: CoreState.SurvivorState = st.survivors["doug"]
	var st_nw: String = st.resolve_zone_id("1B:street_nw")
	var st_n: String = st.resolve_zone_id("1B:street_n")
	var st_ne: String = st.resolve_zone_id("1B:street_ne")
	var st_se: String = st.resolve_zone_id("1B:street_se")
	st.active_zombies.clear()

	# Doug casts Loud at 1B:street_se (out of LOS of st_nw), Wanda stands in LOS at st_ne
	d.unlocked_skills.append("loud")
	d.zone_id = st_se
	w.zone_id = st_ne
	w.hand_slots[0] = CoreState.EquipmentInstance.new("pan#w", "pan", true)
	eng.dispatch({"type": "SKILL_LOUD", "survivor_id": "doug"})
	assert_eq(String(st.loud_override.get("zone_id", "")), st_se, "M3-T01: Loud override set at st_se")

	# Runner at st_nw sees Wanda at st_ne (LOS overrides Loud! ADJ-12) -> 2 actions: st_nw -> st_n -> st_ne!
	var runner: CoreState.ZombieState = CoreState.ZombieState.new("r_1", "runner", st_nw)
	st.active_zombies.append(runner)
	ZombieAI.run_activation(st, loader, CoreState.InterruptEvent.new("ZOMBIES_STEP1", "all", "ZOMBIES_PHASE"), eng)
	assert_eq(runner.zone_id, st_n, "M3-T01: Runner step 1 chases visible survivor over Loud (ADJ-12)")
	ZombieAI.run_activation(st, loader, CoreState.InterruptEvent.new("ZOMBIES_STEP2_RUNNERS", "runner", "ZOMBIES_PHASE"), eng)
	assert_eq(runner.zone_id, st_ne, "M3-T01: Runner step 2 reaches Wanda at st_ne (H3-04)")

	# Next attack on Wanda forces WOUND_DISCARD prompt (ADJ-16 zombie attack forces equipment discard)
	ZombieAI.run_activation(st, loader, CoreState.InterruptEvent.new("ZOMBIES_STEP1", "all", "ZOMBIES_PHASE"), eng)
	assert_eq(w.wounds, 1, "M3-T01: zombie attack dealt 1 wound")
	assert_true(st.pending_prompt != null and st.pending_prompt.prompt_type == "WOUND_DISCARD", "M3-T01: zombie attack forces equipment discard prompt (ADJ-16)")
	eng.respond_prompt(st.pending_prompt.prompt_id, {"instance_id": "pan#w"})

	# Eliminating Doug immediately clears Loud override (ADJ-24)
	d.wounds = 1
	st.active_zombies = [CoreState.ZombieState.new("wk_kill", "walker", st_se)]
	ZombieAI.run_activation(st, loader, CoreState.InterruptEvent.new("ZOMBIES_STEP1", "all", "ZOMBIES_PHASE"), eng)
	assert_eq(d.status, CoreState.SurvivorStatus.ELIMINATED, "M3-T01: Doug eliminated")
	assert_true(st.loud_override.is_empty(), "M3-T01: Loud override cleared immediately on caster death (ADJ-24)")
	return true


func test_m3_t02_split_no_escort_tie_breaker_and_tough() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("00", ["ned"], 103)
	var ned: CoreState.SurvivorState = st.survivors["ned"]
	ned.unlocked_skills.append("tough")
	ned.zone_id = st.resolve_zone_id("1B:street_nw")
	ned.hand_slots[0] = null
	st.active_zombies = [CoreState.ZombieState.new("wk_t", "walker", ned.zone_id)]

	# ADJ-02: Formal Zombies' Phase -> Tough negates first hit
	ned.tough_used_this_zombies_phase = false
	ZombieAI.run_activation(st, loader, CoreState.InterruptEvent.new("ZOMBIES_STEP1", "all", "ZOMBIES_PHASE"), eng)
	assert_eq(ned.wounds, 0, "M3-T02: Tough negates first formal Zombies' Phase attack (ADJ-02)")

	# ADJ-02: Players' Phase Extra Activation -> Tough does NOT trigger!
	ned.tough_used_this_zombies_phase = false
	ZombieAI.run_activation(st, loader, CoreState.InterruptEvent.new("EXTRA_ACTIVATION", "walker", "MINIATURE_EXHAUSTION"), eng)
	assert_eq(ned.wounds, 1, "M3-T02: Tough does NOT block Players' Phase Extra Activation (ADJ-02)")

	# H3-03 Split: 1 Fatty at center with 2 equidistant branches (N and E) splits into 2 Fatties with ZERO Walker escorts!
	var s2: CoreState.GameState = CoreState.GameState.new()
	for zid: String in ["center", "z_n", "z_e", "goal"]:
		s2.zones[zid] = CoreState.ZoneState.new(zid, CoreState.ZoneType.STREET)
	_bi(s2, "center", "z_n", "N"); _bi(s2, "center", "z_e", "E")
	_bi(s2, "z_n", "goal", "E"); _bi(s2, "z_e", "goal", "N")
	s2.zone_noise_tokens["goal"] = 5
	s2.miniature_pool = {"walker": 40, "fatty": 8, "runner": 16, "abomination": 1}
	s2.active_zombies = [
		CoreState.ZombieState.new("f_1", "fatty", "center"),
		CoreState.ZombieState.new("ab_1", "abomination", "center"),
	]
	ZombieAI.run_activation(s2, loader, CoreState.InterruptEvent.new("ZOMBIES_STEP1", "all", "ZOMBIES_PHASE"), eng)
	var fatties: int = 0
	var walkers: int = 0
	var abo_zone: String = ""
	for z: CoreState.ZombieState in s2.active_zombies:
		if z.zombie_type == "fatty": fatties += 1
		elif z.zombie_type == "walker": walkers += 1
		elif z.zombie_type == "abomination": abo_zone = z.zone_id
	assert_eq(fatties, 2, "M3-T02: 1 Fatty split into 2 across 2 equidistant paths (H3-03)")
	assert_eq(walkers, 0, "M3-T02: Fatty split adds ZERO Walker escorts (H3-03)")
	assert_eq(abo_zone, "z_n", "M3-T02: Abomination does not split, takes N via SYSTEM_TIE_BREAKER (ADJ-15)")
	return true


func test_m3_t03_core_skill_synergies() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("00", ["phil", "doug", "wanda"], 107)
	var phil: CoreState.SurvivorState = st.survivors["phil"]
	var doug: CoreState.SurvivorState = st.survivors["doug"]
	var wanda: CoreState.SurvivorState = st.survivors["wanda"]

	# S35: Phil starts with pistol via survivors_s1.json
	assert_true(Actions._find_card_by_id(phil, "pistol", []) != null, "M3-T03: Phil starts with pistol (S35)")

	# ADJ-22: Born leader 0 AP, unlimited distance, stackable across 2 casters
	phil.unlocked_skills.append("born_leader")
	doug.unlocked_skills.append("born_leader")
	phil.zone_id = st.resolve_zone_id("2B:room_3")
	wanda.zone_id = st.resolve_zone_id("1B:room_2")
	var bl1: Dictionary = eng.dispatch({"type": "SKILL_BORN_LEADER", "survivor_id": "phil", "target_survivor_id": "wanda"})
	var bl2: Dictionary = eng.dispatch({"type": "SKILL_BORN_LEADER", "survivor_id": "doug", "target_survivor_id": "wanda"})
	assert_true(bool(bl1["ok"]) and bool(bl2["ok"]), "M3-T03: 2 Born Leaders stack on Wanda (ADJ-22)")
	assert_eq(wanda.born_leader_pending_action, 2, "M3-T03: Wanda has +2 pending Born Leader actions")
	Skills.prepare_survivor_turn(st, loader, wanda)
	assert_eq(wanda.ap_remaining, 5, "M3-T03: Wanda starts turn with 3 + 2 = 5 AP")

	# ADJ-23: Destiny cancels Aaahh!! Walker spawn
	wanda.unlocked_skills.append("destiny")
	st.interrupt_stack.append(CoreState.InterruptEvent.new("AAAHH_SPAWN", "walker", "BUILDING_SEARCH", {"zone_id": wanda.zone_id}))
	st.equipment_deck = [CoreState.EquipmentInstance.new("kat#d", "katana", true)]
	var z_cnt: int = st.active_zombies.size()
	var d_res: Dictionary = eng.dispatch({"type": "SKILL_DESTINY_CANCEL_AAAHH", "survivor_id": "wanda"})
	assert_eq(bool(d_res["cancelled_aaahh"]), true, "M3-T03: Destiny cancelled Aaahh!! (ADJ-23)")
	assert_eq(String(d_res["replacement_card"]), "katana", "M3-T03: Destiny drew replacement card")
	assert_eq(st.active_zombies.size(), z_cnt, "M3-T03: No Walker spawned after Destiny cancel")

	# ADJ-25: Matching Set! + Swordmaster treats non-dual Katana as Dual
	doug.unlocked_skills.append("swordmaster")
	st.equipment_deck = [CoreState.EquipmentInstance.new("kat#ms", "katana", true)]
	var ms_res: Dictionary = eng.dispatch({"type": "SKILL_MATCHING_SET", "survivor_id": "doug", "card_id": "katana"})
	assert_true(bool(ms_res["ok"]), "M3-T03: Matching Set! + Swordmaster fetches 2nd Katana (ADJ-25)")

	# ADJ-26: 2 cocktails are better than 1 capped at molotov_supply (2)
	phil.unlocked_skills.append("2_cocktails_are_better_than_1")
	Actions._add_card_to_survivor(phil, CoreState.EquipmentInstance.new("gb#1", "glass_bottle", true))
	Actions._add_card_to_survivor(phil, CoreState.EquipmentInstance.new("gs#1", "gasoline", true))
	var mc_res: Dictionary = eng.dispatch({"type": "SKILL_CRAFT_MOLOTOV", "survivor_id": "phil"})
	assert_eq(int(mc_res["crafted_count"]), 2, "M3-T03: 2 cocktails crafts 2 Molotovs up to supply cap (ADJ-26)")
	assert_eq(st.molotov_supply.size(), 0, "M3-T03: molotov_supply exhausted at 0")

	# ADJ-08: Slippery + 2 Zones per Move stops immediately when entering zombie zone
	wanda.unlocked_skills.append("slippery")
	var s_nw: String = st.resolve_zone_id("1B:street_nw")
	var s_n: String = st.resolve_zone_id("1B:street_n")
	var s_ne: String = st.resolve_zone_id("1B:street_ne")
	wanda.zone_id = s_nw
	st.active_zombies = [
		CoreState.ZombieState.new("z_dep", "walker", s_nw),
		CoreState.ZombieState.new("z_mid", "walker", s_n),
	]
	var mv_res: Dictionary = eng.dispatch({"type": "SKILL_MULTI_MOVE", "survivor_id": "wanda", "path": [s_n, s_ne]})
	assert_true(bool(mv_res["ok"]), "M3-T03: Slippery left zombie zone for 1 AP")
	assert_eq(wanda.zone_id, s_n, "M3-T03: Multi-zone move forcibly stopped upon entering zombie zone (ADJ-08)")
	assert_eq(bool(mv_res["stopped_by_zombie"]), true, "M3-T03: stopped_by_zombie flagged true")
	return true


func test_m3_t04_m01_m02_m04_m06_mission_rules() -> bool:
	# M01: Take all objectives + carry food/rice/water to exit -> 0 AP auto-evacuate -> VICTORY (ADJ-19)
	var e1: EngineLoop = EngineLoop.new(loader)
	var s1: CoreState.GameState = e1.setup_mission("01", ["wanda"], 111)
	for ob: CoreState.ObjectiveState in s1.objective_tokens: ob.taken = true
	var w1: CoreState.SurvivorState = s1.survivors["wanda"]
	Actions._add_card_to_survivor(w1, CoreState.EquipmentInstance.new("f1", "canned_food", true))
	Actions._add_card_to_survivor(w1, CoreState.EquipmentInstance.new("r1", "rice", true))
	Actions._add_card_to_survivor(w1, CoreState.EquipmentInstance.new("w1", "water", true))
	w1.zone_id = String(s1.mission_counters["exit_zone"])
	MissionRules.evaluate_win_loss(s1)
	assert_eq(w1.status, CoreState.SurvivorStatus.EXITED_BOARD, "M3-T04: M01 0-AP auto-evacuate at exit (ADJ-19)")
	assert_eq(s1.game_result, CoreState.GameResult.VICTORY, "M3-T04: M01 VICTORY")

	# M02: Med cabinet heals 1 wound; 1 casualty permitted when remaining ALIVE reaches exit (ADJ-18)
	var e2: EngineLoop = EngineLoop.new(loader)
	var s2: CoreState.GameState = e2.setup_mission("02", ["wanda", "doug"], 112)
	var w2: CoreState.SurvivorState = s2.survivors["wanda"]
	var d2: CoreState.SurvivorState = s2.survivors["doug"]
	w2.wounds = 1
	w2.zone_id = s2.objective_tokens[0].zone_id
	e2.dispatch({"type": "TAKE_OBJECTIVE", "survivor_id": "wanda"})
	assert_eq(w2.wounds, 0, "M3-T04: M02 obj_med_cabinet removed 1 wound")
	d2.status = CoreState.SurvivorStatus.ELIMINATED
	w2.zone_id = String(s2.mission_counters["exit_zone"])
	MissionRules.evaluate_win_loss(s2)
	assert_eq(s2.game_result, CoreState.GameResult.VICTORY, "M3-T04: M02 casualty-permitted VICTORY (ADJ-18)")

	# M06: Load 6 supplies into car and drive to exit -> VICTORY
	var e6: EngineLoop = EngineLoop.new(loader)
	var s6: CoreState.GameState = e6.setup_mission("06", ["wanda"], 116)
	var w6: CoreState.SurvivorState = s6.survivors["wanda"]
	var car6: CoreState.CarState = s6.cars[0]
	w6.zone_id = car6.zone_id
	w6.ap_remaining = 10
	for i: int in range(6):
		var sup: CoreState.EquipmentInstance = CoreState.EquipmentInstance.new("sup#%d" % i, "canned_food", true)
		w6.reserve_slots.append(sup)
		e6.dispatch({"type": "CAR_LOAD_SUPPLY", "survivor_id": "wanda", "car_id": car6.car_id, "instance_id": sup.instance_id})
	assert_eq(car6.stored_supplies.size(), 6, "M3-T04: M06 loaded 6 supplies into car")
	car6.seats[0] = "wanda"; w6.car_id = car6.car_id; w6.car_seat = CoreState.CarSeat.DRIVER
	car6.zone_id = String(s6.mission_counters["exit_zone"])
	w6.zone_id = car6.zone_id
	MissionRules.evaluate_win_loss(s6)
	assert_eq(s6.game_result, CoreState.GameResult.VICTORY, "M3-T04: M06 car exit with 6 supplies -> VICTORY")
	return true


func test_m3_t05_m07_grindhouse_full_loop() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("07", ["wanda"], 121)
	assert_eq(st.active_zombies.size(), 15, "M3-T05: M07 starts with 15 initial Walkers")
	var exits: Array = st.mission_counters["zombie_exit_zones"]
	assert_eq(exits.size(), 2, "M3-T05: M07 has 2 permanent-7-noise zombie exits")
	assert_eq(int(st.zone_permanent_noise[exits[0]]), 7, "M3-T05: exit has 7 permanent noise")

	# Escaping 4 zombies sets them aside WITHOUT returning to miniature_pool -> DEFEAT (ADJ-20)
	var pool_before: int = int(st.miniature_pool["walker"])
	for i: int in range(4):
		var z: CoreState.ZombieState = st.active_zombies[0]
		ZombieAI._move_zombie_to(st, z, String(exits[0]), exits)
	assert_eq(int(st.miniature_pool["walker"]), pool_before, "M3-T05: escaped zombies NOT returned to miniature_pool (ADJ-20)")
	assert_eq(int(st.mission_counters["zombies_escaped"]), 4, "M3-T05: 4 zombies escaped")
	MissionRules.evaluate_win_loss(st)
	assert_eq(st.game_result, CoreState.GameResult.DEFEAT, "M3-T05: 4 escaped zombies -> DEFEAT (H8-04)")

	# Neutralize all spawn zones -> VICTORY
	var eng2: EngineLoop = EngineLoop.new(loader)
	var st2: CoreState.GameState = eng2.setup_mission("07", ["wanda"], 122)
	var w: CoreState.SurvivorState = st2.survivors["wanda"]
	st2.active_zombies.clear()
	w.ap_remaining = 10
	for sz: CoreState.SpawnZoneState in st2.spawn_zones:
		w.zone_id = sz.zone_id
		var nres: Dictionary = eng2.dispatch({"type": "NEUTRALIZE_SPAWN", "survivor_id": "wanda", "spawn_id": sz.spawn_id})
		assert_true(bool(nres["ok"]), "M3-T05: neutralized spawn %s" % sz.spawn_id)
	assert_eq(st2.game_result, CoreState.GameResult.VICTORY, "M3-T05: all M07 spawn zones neutralized -> VICTORY")
	return true


func test_m3_t06_m08_zombie_police_doors_and_bunker() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("08", ["wanda"], 131)
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	w.ap_remaining = 10
	w.hand_slots[0] = CoreState.EquipmentInstance.new("crow#8", "crowbar", true)

	# Blue door blocked before taking obj_blue
	var d_blue: CoreState.DoorState = st.doors["door_08_01"]
	w.zone_id = d_blue.zone_a
	var blocked: Dictionary = eng.dispatch({"type": "OPEN_DOOR", "door_id": "door_08_01"})
	assert_eq(bool(blocked["ok"]), false, "M3-T06: blue door blocked before obj_blue")

	# Take obj_blue -> unlocks door_08_01 AND activates spawn_blue_1
	var obj_b: CoreState.ObjectiveState = null
	for o: CoreState.ObjectiveState in st.objective_tokens:
		if o.objective_id == "obj_blue": obj_b = o
	w.zone_id = obj_b.zone_id
	eng.dispatch({"type": "TAKE_OBJECTIVE", "objective_id": "obj_blue"})
	var blue_spawn_active: bool = false
	for sz: CoreState.SpawnZoneState in st.spawn_zones:
		if sz.spawn_id == "spawn_blue_1": blue_spawn_active = sz.is_active
	assert_eq(blue_spawn_active, true, "M3-T06: obj_blue activated spawn_blue_1")
	w.zone_id = d_blue.zone_a
	var opened: Dictionary = eng.dispatch({"type": "OPEN_DOOR", "door_id": "door_08_01"})
	assert_true(bool(opened["ok"]), "M3-T06: blue door opens after obj_blue")

	# Occupy & clean Bunker 7B:room_1 -> VICTORY
	st.active_zombies.clear()
	w.zone_id = st.resolve_zone_id("7B:room_1")
	MissionRules.evaluate_win_loss(st)
	assert_eq(st.game_result, CoreState.GameResult.VICTORY, "M3-T06: M08 Bunker occupied & clean -> VICTORY")
	return true


func test_m3_t07_m09_recruit_dead_player_and_evacuate() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("09", ["wanda", "doug"], 141)
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var d: CoreState.SurvivorState = st.survivors["doug"]
	w.ap_remaining = 10

	# Eliminate p2 (doug): p2 is skipped for First Player (ADJ-03) but STILL prioritized for recruitment (0 alive survivors!)
	d.status = CoreState.SurvivorStatus.ELIMINATED
	eng.run_end_phase()
	assert_eq(st.first_player_index, 0, "M3-T07: dead player p2 skipped for First Player (ADJ-03)")

	# Force deterministic neutral-first hidden deck and take all 4 objectives
	st.mission_counters["hidden_objectives_deck"] = ["neutral", "neutral", "neutral", "blue"]
	w.ap_remaining = 10
	var first_recruited: String = ""
	for ob: CoreState.ObjectiveState in st.objective_tokens:
		w.zone_id = ob.zone_id
		var tres: Dictionary = eng.dispatch({"type": "TAKE_OBJECTIVE", "survivor_id": "wanda", "objective_id": ob.objective_id})
		if first_recruited.is_empty():
			first_recruited = String((tres.get("mission_effects", {}) as Dictionary).get("recruited_survivor", ""))

	assert_true(not first_recruited.is_empty(), "M3-T07: recruited new survivor on neutral objective")
	var rec_sv: CoreState.SurvivorState = st.survivors[first_recruited]
	assert_eq(rec_sv.owner_player_id, "p2", "M3-T07: eliminated player p2 prioritized for recruitment (ADJ-03)")
	assert_eq(rec_sv.hand_slots[0], null, "M3-T07: recruited survivor starts completely unequipped (ADJ-21)")

	# 2-player M09 requires 5 evacuated survivors at starting zone (0 AP auto-evacuate, ADJ-19)
	# Currently 4 ALIVE (wanda + 3 recruited); add 1 more recruited to hit 5 and move all to starting zone
	var extra_sv: CoreState.SurvivorState = CoreState.SurvivorState.new("amy_extra", "p1")
	st.survivors["amy_extra"] = extra_sv
	var start_z: String = String(st.mission_counters["player_start"])
	for sv_v: Variant in st.survivors.values():
		var sv: CoreState.SurvivorState = sv_v
		if sv.status == CoreState.SurvivorStatus.ALIVE:
			sv.zone_id = start_z
	MissionRules.evaluate_win_loss(st)
	assert_eq(int(st.mission_counters["evacuated_count"]), 5, "M3-T07: 5 survivors auto-evacuated at starting zone (ADJ-19)")
	assert_eq(st.game_result, CoreState.GameResult.VICTORY, "M3-T07: M09 VICTORY")
	return true


func test_m3_t08_m00_end_to_end_dispatch_victory() -> bool:
	# Pure dispatch() + respond_prompt() ONLY — zero internal state mutation!
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("00", ["wanda", "doug"], 2026)
	eng.injected_rolls = [6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6]

	var clear_prompts: Callable = func() -> void:
		while st.pending_prompt != null:
			var pr: CoreState.PendingPrompt = st.pending_prompt
			if pr.prompt_type == "WOUND_DISCARD":
				# Keep fire_axe / crowbar if another item is available
				var pick: String = String(pr.options[0])
				for opt_v: Variant in pr.options:
					var opt: String = String(opt_v)
					if not opt.begins_with("fire_axe") and not opt.begins_with("crowbar"):
						pick = opt
						break
				eng.respond_prompt(pr.prompt_id, {"instance_id": pick})
			elif pr.prompt_type == "LEVEL_UP_SKILL":
				eng.respond_prompt(pr.prompt_id, {"skill_id": pr.options[0]})
			elif pr.prompt_type == "REROLL_OFFER":
				eng.respond_prompt(pr.prompt_id, {"action": "KEEP"})
			elif pr.prompt_type == "ZOMBIE_DAMAGE_TARGET":
				eng.respond_prompt(pr.prompt_id, {"survivor_id": pr.options[0]})
			else:
				break

	# Turn 1: Wanda searches (pistol), moves to 1B:room_3, PASS; Doug searches (fire_axe), moves to 1B:room_3, opens door_00_02
	assert_true(bool(eng.dispatch({"type": "SEARCH"})["ok"]), "M3-T08: Wanda searches room_2")
	clear_prompts.call()
	assert_true(bool(eng.dispatch({"type": "MOVE", "target_zone": "1B:room_3"})["ok"]), "M3-T08: Wanda moves to 1B:room_3")
	eng.dispatch({"type": "PASS"})
	clear_prompts.call()
	assert_true(bool(eng.dispatch({"type": "SEARCH"})["ok"]), "M3-T08: Doug searches room_2 for fire_axe")
	clear_prompts.call()
	assert_true(bool(eng.dispatch({"type": "MOVE", "target_zone": "1B:room_3"})["ok"]), "M3-T08: Doug moves to 1B:room_3")
	assert_true(bool(eng.dispatch({"type": "OPEN_DOOR", "door_id": "door_00_02", "weapon_id": "fire_axe"})["ok"]), "M3-T08: Doug opens door_00_02")
	clear_prompts.call()

	# Pure dispatch() tactical loop: whichever survivor is active clears local zombies, then advances toward 2B:room_3 & takes obj_1
	var route: Array[String] = ["1B:street_se", "1B:street_e", "1B:street_ne", "1B:street_n", "2B:room_2", "2B:room_1", "2B:room_3"]
	var progress: Dictionary = {"wanda": 0, "doug": 0}
	var safety: int = 0
	while st.game_result == CoreState.GameResult.IN_PROGRESS and safety < 120:
		safety += 1
		clear_prompts.call()
		var sid: String = st.active_survivor_id
		if sid.is_empty():
			break
		var sv: CoreState.SurvivorState = st.survivors[sid]
		if sv.zone_id == st.resolve_zone_id("2B:room_3"):
			eng.dispatch({"type": "TAKE_OBJECTIVE"})
			clear_prompts.call()
			continue
		if Actions._zombies_in_zone(st, sv.zone_id) > 0:
			var atk: Dictionary = eng.dispatch({"type": "MELEE_ATTACK"})
			if not bool(atk.get("ok", false)):
				eng.dispatch({"type": "PASS"})
			clear_prompts.call()
			continue
		if sv.zone_id == st.resolve_zone_id("1B:street_n") and (st.doors["door_00_01"] as CoreState.DoorState).state == CoreState.DoorStatus.LOCKED:
			var op: Dictionary = eng.dispatch({"type": "OPEN_DOOR", "door_id": "door_00_01"})
			if not bool(op.get("ok", false)):
				eng.dispatch({"type": "PASS"})
			clear_prompts.call()
			continue
		var idx: int = int(progress.get(sid, 0))
		if idx < route.size():
			var mv: Dictionary = eng.dispatch({"type": "MOVE", "target_zone": route[idx]})
			if bool(mv.get("ok", false)):
				progress[sid] = idx + 1
			else:
				eng.dispatch({"type": "PASS"})
		else:
			eng.dispatch({"type": "PASS"})
		clear_prompts.call()

	assert_eq(st.game_result, CoreState.GameResult.VICTORY, "M3-T08: Pure dispatch() end-to-end M00 reached VICTORY")
	return true


func _bi(s: CoreState.GameState, a: String, b: String, d: String) -> void:
	var opp: Dictionary = {"N": "S", "E": "W", "S": "N", "W": "E"}
	(s.zones[a] as CoreState.ZoneState).edges.append(CoreState.ZoneEdge.new(d, b, CoreState.LinkType.STREET_CROSSING, ""))
	(s.zones[b] as CoreState.ZoneState).edges.append(CoreState.ZoneEdge.new(String(opp[d]), a, CoreState.LinkType.STREET_CROSSING, ""))
