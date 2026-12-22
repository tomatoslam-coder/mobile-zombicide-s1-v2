extends SceneTree

## Headless black-box test suite for Milestone 2 (M2-T00 through M2-T08).
## Run: godot --headless --path . --script res://tests/test_m2_loop_combat_decks.gd

var passed: int = 0
var failed: int = 0
var loader: DataLoader = null


func _initialize() -> void:
	loader = DataLoader.new("res://data")
	loader.load_all("00")
	var tests: Array[String] = [
		"test_m2_t00_data_v2_integrity_lock",
		"test_m2_t01_master_loop_ap_and_danger_level",
		"test_m2_t02_door_noise_smashed_and_linked_doors",
		"test_m2_t03_search_flashlight_aaahh_and_cars",
		"test_m2_t04_car_restrictions_drive_and_ram",
		"test_m2_t05_ranged_priority_friendly_fire_and_ma_shotgun",
		"test_m2_t06_plenty_of_ammo_and_molotov",
		"test_m2_t07_reshuffle_abomination_and_manhole_dual_exhaustion",
		"test_m2_t08_pending_prompt_block_and_resume",
	]
	for t: String in tests:
		var before: int = failed
		if call(t) != true:
			failed += 1
			push_error("FAIL %s: did not finish (runtime error)" % t)
		print("[%s] %s" % ["PASS" if failed == before else "FAIL", t])

	print("M2 Test Summary: %d assertions passed, %d failed" % [passed, failed])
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


func test_m2_t00_data_v2_integrity_lock() -> bool:
	var rs_text: String = JSON.stringify(loader.ruleset)
	assert_eq(String(loader.ruleset["zombies"]["abomination"]["on_duplicate_spawn"]), "extra_activation_same_type", "M2-T00: abomination overflow ADJ-33")
	assert_true("ma_shotgun" in rs_text and not ("mas_shotgun" in rs_text), "M2-T00: ma_shotgun canonical ID")
	assert_true("glass_bottle" in rs_text and not ("glass_bottles" in rs_text), "M2-T00: glass_bottle canonical ID")

	assert_eq(bool(loader.get_equipment_def("fire_axe")["open_door_noisy"]), true, "M2-T00: fire_axe noisy ADJ-27")
	assert_eq(loader.get_equipment_def("ma_shotgun")["reload_profiles"], ["ranged"], "M2-T00: ma_shotgun reload_profiles ADJ-29")
	assert_eq(bool(loader.get_equipment_def("sniper_rifle")["virtual"]), true, "M2-T00: sniper_rifle virtual ADJ-31")

	var m04: Dictionary = loader.get_mission_def("04")
	var m06: Dictionary = loader.get_mission_def("06")
	var m07: Dictionary = loader.get_mission_def("07")
	var m09: Dictionary = loader.get_mission_def("09")
	assert_eq((m04["doors"] as Array).size(), 10, "M2-T00: m04 has 10 doors")
	assert_true((m04["doors"] as Array).any(func(d: Dictionary) -> bool: return String(d["id"]) == "door_04_10"), "M2-T00: m04 has door_04_10")
	assert_eq((m06["spawn_zones"] as Array).size(), 4, "M2-T00: m06 has 4 spawn_zones")
	var smashed_cnt: int = 0
	for d_v: Variant in m06["doors"]:
		if bool((d_v as Dictionary).get("smashed_door", false)): smashed_cnt += 1
	assert_eq(smashed_cnt, 2, "M2-T00: m06 has 2 smashed doors")
	var linked_ok: bool = true
	for d_v: Variant in m07["doors"]:
		if String((d_v as Dictionary).get("linked_door_id", "")).is_empty(): linked_ok = false
	assert_true(linked_ok, "M2-T00: m07 all doors have linked_door_id")
	assert_eq(bool(m09["special_rules"]["dead_player_still_eligible_for_recruit"]), true, "M2-T00: m09 dead_player_still_eligible_for_recruit")
	return true


func test_m2_t01_master_loop_ap_and_danger_level() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("00", ["wanda", "doug"], 42)
	assert_eq(st.turn_number, 1, "M2-T01: starts at turn 1")
	assert_eq(st.first_player_index, 0, "M2-T01: first_player_index == 0")
	assert_eq(eng.get_global_danger_level(), CoreState.DangerLevel.BLUE, "M2-T01: initial BLUE")

	# Noise created in Turn 1 cleared in End Phase; permanent noise kept
	st.zone_permanent_noise[st.resolve_zone_id("1B:room_2")] = 7
	eng.dispatch({"type": "MAKE_NOISE"})
	assert_eq(int(st.zone_noise_tokens.get(st.resolve_zone_id("1B:room_2"), 0)), 1, "M2-T01: noise added")

	# Award 7 XP to wanda -> Yellow (+1 AP immediately, danger level YELLOW)
	var wanda: CoreState.SurvivorState = st.survivors["wanda"]
	var ap_before: int = wanda.ap_remaining
	Combat.award_xp(st, loader, wanda, 7, eng)
	assert_eq(wanda.ap_remaining, ap_before + 1, "M2-T01: Yellow grants immediate +1 AP")
	assert_eq(eng.get_global_danger_level(), CoreState.DangerLevel.YELLOW, "M2-T01: global danger YELLOW")

	# ADJ-01: EXITED_BOARD still counts toward highest_in_game_survivor; ELIMINATED drops it
	wanda.status = CoreState.SurvivorStatus.EXITED_BOARD
	assert_eq(eng.get_global_danger_level(), CoreState.DangerLevel.YELLOW, "M2-T01: EXITED_BOARD keeps YELLOW (ADJ-01)")
	wanda.status = CoreState.SurvivorStatus.ALIVE

	# End both survivors' turns -> runs Zombies Phase + End Phase -> Turn 2, first_player_index == 1
	eng.dispatch({"type": "PASS", "survivor_id": "wanda"})
	eng.dispatch({"type": "PASS", "survivor_id": "doug"})
	assert_eq(st.turn_number, 2, "M2-T01: advanced to turn 2")
	assert_eq(st.first_player_index, 1, "M2-T01: first_player_index rotated clockwise to 1")
	assert_true(st.zone_noise_tokens.is_empty(), "M2-T01: non-permanent noise cleared in End Phase")
	assert_eq(int(st.zone_permanent_noise.get(st.resolve_zone_id("1B:room_2"), 0)), 7, "M2-T01: permanent noise preserved")
	return true


func test_m2_t02_door_noise_smashed_and_linked_doors() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("00", ["wanda"], 7)
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	w.zone_id = st.resolve_zone_id("1B:room_3")
	w.hand_slots[0] = CoreState.EquipmentInstance.new("axe#1", "fire_axe", true)

	# 1B is starting building -> already opened (ADJ-17); opening door_00_02 produces +1 noise (ADJ-27) & NO reveal spawn
	var r1: Dictionary = eng.dispatch({"type": "OPEN_DOOR", "door_id": "door_00_02", "weapon_id": "fire_axe"})
	assert_true(bool(r1["ok"]), "M2-T02: Fire Axe opens door_00_02")
	assert_eq(int(st.zone_noise_tokens.get(w.zone_id, 0)), 1, "M2-T02: Fire Axe open door adds 1 noise (ADJ-27)")
	assert_eq((r1["revealed_buildings"] as Array).size(), 0, "M2-T02: starting building does not re-spawn (ADJ-17)")

	# Move to 2B:street_n with Crowbar -> silent open door & reveals 2B building (4 rooms)
	w.zone_id = st.resolve_zone_id("2B:street_n")
	w.hand_slots[0] = CoreState.EquipmentInstance.new("crow#1", "crowbar", true)
	var r2: Dictionary = eng.dispatch({"type": "OPEN_DOOR", "door_id": "door_00_01", "weapon_id": "crowbar"})
	assert_true(bool(r2["ok"]), "M2-T02: Crowbar opens door_00_01")
	assert_eq(int(st.zone_noise_tokens.get(w.zone_id, 0)), 0, "M2-T02: Crowbar open door is silent")
	assert_eq((r2["revealed_buildings"] as Array).size(), 1, "M2-T02: unopened 2B building revealed")

	# M07 linked door test: opening door_07_01 simultaneously opens door_07_02
	var eng7: EngineLoop = EngineLoop.new(loader)
	var st7: CoreState.GameState = eng7.setup_mission("07", ["wanda"], 9)
	var w7: CoreState.SurvivorState = st7.survivors["wanda"]
	var d1: CoreState.DoorState = st7.doors["door_07_01"]
	w7.zone_id = d1.zone_a
	w7.hand_slots[0] = CoreState.EquipmentInstance.new("crow#7", "crowbar", true)
	var r7: Dictionary = eng7.dispatch({"type": "OPEN_DOOR", "door_id": "door_07_01"})
	assert_true(bool(r7["ok"]), "M2-T02: M07 opens door_07_01")
	assert_eq((st7.doors["door_07_02"] as CoreState.DoorState).state, CoreState.DoorStatus.OPEN, "M2-T02: M07 linked door_07_02 opens simultaneously")
	return true


func test_m2_t03_search_flashlight_aaahh_and_cars() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("00", ["wanda"], 11)
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	w.reserve_slots[0] = CoreState.EquipmentInstance.new("fl#1", "flashlight", true)
	w.reserve_slots[1] = CoreState.EquipmentInstance.new("fl#2", "flashlight", true)
	# Stack deck: [canned_food, aaahh, katana] -> 2 flashlights draw 3; aaahh spawns 1 walker & does NOT interrupt 3rd draw (ADJ-30)
	st.equipment_deck = [
		CoreState.EquipmentInstance.new("cf#t", "canned_food", true),
		CoreState.EquipmentInstance.new("ah#t", "aaahh", true),
		CoreState.EquipmentInstance.new("kt#t", "katana", true),
	]
	var z_before: int = st.active_zombies.size()
	var res: Dictionary = eng.dispatch({"type": "SEARCH"})
	assert_true(bool(res["ok"]), "M2-T03: building search with 2 flashlights succeeds")
	assert_eq(res["drawn"], ["canned_food", "katana"], "M2-T03: drew all 3 cards without aaahh interrupting (ADJ-30)")
	assert_eq(int(res["aaahh_triggered"]), 1, "M2-T03: aaahh triggered once")
	assert_eq(st.active_zombies.size(), z_before + 1, "M2-T03: aaahh spawned 1 walker")

	# Police Car search: aaahh forces immediate interrupt
	w.has_searched_this_turn = false
	w.zone_id = st.resolve_zone_id("1B:street_nw")
	st.cars.append(CoreState.CarState.new("pc_1", "police_car", w.zone_id, true))
	st.equipment_deck = [
		CoreState.EquipmentInstance.new("wtr#t", "water", true),
		CoreState.EquipmentInstance.new("ah#p", "aaahh", true),
		CoreState.EquipmentInstance.new("shot#t", "shotgun", true),
	]
	var pres: Dictionary = eng.dispatch({"type": "SEARCH", "search_mode": "police_car"})
	assert_true(bool(pres["ok"]), "M2-T03: police car search ran")
	assert_eq(bool(pres["interrupted"]), true, "M2-T03: police car search interrupted by aaahh (ADJ-30)")
	assert_eq((pres["drawn"] as Array).size(), 0, "M2-T03: did not draw shotgun after aaahh interrupt")

	# Pimpmobile search: only once per game
	w.has_searched_this_turn = false
	w.ap_remaining = 3
	st.active_zombies.clear()
	st.cars.append(CoreState.CarState.new("pm_1", "pimpmobile", w.zone_id, true))
	var pm1: Dictionary = eng.dispatch({"type": "SEARCH", "search_mode": "pimpmobile", "car_id": "pm_1"})
	assert_true(bool(pm1["ok"]), "M2-T03: pimpmobile 1st search succeeds")
	assert_eq((pm1["drawn"] as Array).size(), 1, "M2-T03: drew 1 unique pimpmobile weapon")
	w.has_searched_this_turn = false
	var pm2: Dictionary = eng.dispatch({"type": "SEARCH", "search_mode": "pimpmobile", "car_id": "pm_1"})
	assert_eq(bool(pm2["ok"]), false, "M2-T03: pimpmobile 2nd search rejected")
	return true


func test_m2_t04_car_restrictions_drive_and_ram() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("03", ["wanda"], 13)
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var st_a: String = st.resolve_zone_id("1B:street_nw")
	var st_b: String = st.resolve_zone_id("1B:street_n")
	w.zone_id = st_a
	w.ap_remaining = 10
	st.active_zombies.clear()
	var car: CoreState.CarState = CoreState.CarState.new("car_t", "police_car", st_a, true)
	st.cars.append(car)

	var ent: Dictionary = eng.dispatch({"type": "CAR_ENTER", "car_id": "car_t", "seat_index": 0})
	assert_true(bool(ent["ok"]), "M2-T04: enter driver seat")
	# ADJ-10: MOVE and OPEN_DOOR forbidden in car
	assert_eq(bool(eng.dispatch({"type": "MOVE", "target_zone": st_b})["ok"]), false, "M2-T04: MOVE forbidden in car (ADJ-10)")
	assert_eq(bool(eng.dispatch({"type": "OPEN_DOOR", "door_id": "door_03_01"})["ok"]), false, "M2-T04: OPEN_DOOR forbidden in car (ADJ-10)")

	# RELOAD allowed in car (ADJ-10)
	var saw: CoreState.EquipmentInstance = CoreState.EquipmentInstance.new("saw#1", "sawed_off_shotgun", false)
	w.hand_slots[0] = saw
	assert_true(bool(eng.dispatch({"type": "RELOAD", "weapon_id": "sawed_off_shotgun"})["ok"]), "M2-T04: RELOAD allowed in car (ADJ-10)")
	assert_eq(saw.is_loaded, true, "M2-T04: weapon reloaded in car")

	# CAR_DRIVE 1 street with 1 walker in destination; injected roll [5] -> 4+ kills walker (H2-05)
	st.active_zombies.append(CoreState.ZombieState.new("z_ram", "walker", st_b))
	eng.injected_rolls = [5]
	var drv: Dictionary = eng.dispatch({"type": "CAR_DRIVE", "path": [st_b]})
	assert_true(bool(drv["ok"]), "M2-T04: CAR_DRIVE succeeds")
	assert_eq(car.zone_id, st_b, "M2-T04: car moved to destination")
	assert_eq(w.zone_id, st_b, "M2-T04: driver moved with car")
	assert_eq(st.active_zombies.size(), 0, "M2-T04: Car Ram killed walker on 5 (H2-05)")
	return true


func test_m2_t05_ranged_priority_friendly_fire_and_ma_shotgun() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("00", ["wanda", "doug"], 17)
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var d: CoreState.SurvivorState = st.survivors["doug"]
	var st_a: String = st.resolve_zone_id("1B:street_nw")
	var st_b: String = st.resolve_zone_id("1B:street_n")
	w.zone_id = st_a
	w.ap_remaining = 5
	d.zone_id = st_b
	d.hand_slots[0] = CoreState.EquipmentInstance.new("bat#d", "baseball_bat", true)
	st.active_zombies.clear()
	st.active_zombies.append(CoreState.ZombieState.new("z_w", "walker", st_b))

	# Friendly fire with 1-damage Pistol -> hits Doug first, 1 Wound, NO forced equipment discard (ADJ-16)
	w.hand_slots[0] = CoreState.EquipmentInstance.new("pis#1", "pistol", true)
	eng.injected_rolls = [5]
	var r1: Dictionary = eng.dispatch({"type": "RANGED_ATTACK", "target_zone": st_b, "weapon_id": "pistol"})
	assert_true(bool(r1["ok"]), "M2-T05: ranged shot resolved")
	assert_eq(d.wounds, 1, "M2-T05: friendly fire hit survivor before walker (H2-03)")
	assert_eq(st.pending_prompt, null, "M2-T05: friendly fire does NOT force equipment discard (ADJ-16)")
	assert_eq(st.active_zombies.size(), 1, "M2-T05: walker untouched when 1 hit consumed by survivor")

	# 2-Damage Ma's Shotgun ranged -> deals 2 Wounds to Doug (eliminates!) and sets is_loaded=false (ADJ-11, ADJ-29)
	d.wounds = 0
	var ma: CoreState.EquipmentInstance = CoreState.EquipmentInstance.new("ma#1", "ma_shotgun", true)
	w.hand_slots[0] = ma
	eng.injected_rolls = [4, 1]
	eng.dispatch({"type": "RANGED_ATTACK", "target_zone": st_b, "weapon_id": "ma_shotgun"})
	assert_eq(d.status, CoreState.SurvivorStatus.ELIMINATED, "M2-T05: 2-damage friendly fire deals 2 wounds & eliminates (ADJ-11)")
	assert_eq(ma.is_loaded, false, "M2-T05: ma_shotgun ranged sets is_loaded=false")

	# ADJ-29: Ma's Shotgun unloaded can STILL perform melee attack!
	st.active_zombies.append(CoreState.ZombieState.new("z_m", "walker", st_a))
	eng.injected_rolls = [4]
	var rm: Dictionary = eng.dispatch({"type": "MELEE_ATTACK", "target_zone": st_a, "weapon_id": "ma_shotgun"})
	assert_true(bool(rm["ok"]), "M2-T05: unloaded ma_shotgun can still melee (ADJ-29)")
	assert_eq(st.active_zombies.size(), 1, "M2-T05: melee killed walker in st_a")
	return true


func test_m2_t06_plenty_of_ammo_and_molotov() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("00", ["wanda", "doug"], 19)
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var d: CoreState.SurvivorState = st.survivors["doug"]
	var st_a: String = st.resolve_zone_id("1B:street_nw")
	var st_b: String = st.resolve_zone_id("1B:street_n")
	w.zone_id = st_a
	d.zone_id = st_b
	w.ap_remaining = 6
	st.active_zombies.clear()
	st.active_zombies.append(CoreState.ZombieState.new("z_1", "walker", st_b))

	# 2 Plenty of Ammo -> 2 rerolls on Pistol (ADJ-28)
	w.hand_slots[0] = CoreState.EquipmentInstance.new("pis#a", "pistol", true)
	w.reserve_slots[0] = CoreState.EquipmentInstance.new("poa#1", "plenty_of_ammo", true)
	w.reserve_slots[1] = CoreState.EquipmentInstance.new("poa#2", "plenty_of_ammo", true)
	eng.injected_rolls = [1, 2, 5] # initial miss, 1st reroll miss, 2nd reroll hit!
	var r_p: Dictionary = eng.dispatch({"type": "RANGED_ATTACK", "target_zone": st_b, "weapon_id": "pistol", "auto_reroll_count": 2})
	assert_true(bool(r_p["ok"]), "M2-T06: pistol used 2 Plenty of Ammo rerolls")
	assert_eq(d.wounds, 1, "M2-T06: 2nd reroll hit succeeded (ADJ-28)")

	# Plenty of Ammo does NOT apply to submachine_gun (ADJ-28)
	w.hand_slots[0] = CoreState.EquipmentInstance.new("smg#1", "submachine_gun", true)
	eng.injected_rolls = [1, 1, 1]
	var r_smg: Dictionary = eng.dispatch({"type": "RANGED_ATTACK", "target_zone": st_b, "weapon_id": "submachine_gun"})
	assert_eq(st.pending_prompt, null, "M2-T06: Plenty of Ammo does NOT trigger on submachine_gun (ADJ-28)")
	assert_true(bool(r_smg["ok"]), "M2-T06: smg resolved without reroll offer")

	# Molotov supply cap 2 (ADJ-26), noisy=true (ADJ-27), unconditional kill Abomination + survivor (H2-04, ADJ-11)
	assert_eq(st.molotov_supply.size(), 2, "M2-T06: molotov_supply starts at 2 (ADJ-26)")
	st.active_zombies.append(CoreState.ZombieState.new("z_abo", "abomination", st_b))
	w.hand_slots[0] = st.molotov_supply.pop_front()
	var n_before: int = int(st.zone_noise_tokens.get(st_a, 0))
	var r_mol: Dictionary = eng.dispatch({"type": "RANGED_ATTACK", "target_zone": st_b, "weapon_id": "molotov"})
	assert_true(bool(r_mol["ok"]), "M2-T06: molotov throw succeeded")
	assert_eq(int(st.zone_noise_tokens.get(st_a, 0)), n_before + 1, "M2-T06: molotov adds 1 noise (ADJ-27)")
	assert_eq(st.active_zombies.size(), 0, "M2-T06: molotov killed Abomination and Walker (H2-04)")
	assert_eq(d.status, CoreState.SurvivorStatus.ELIMINATED, "M2-T06: molotov unconditionally eliminated survivor (ADJ-11)")
	assert_eq(st.molotov_supply.size(), 2, "M2-T06: thrown molotov returned to supply, never search deck")
	return true


func test_m2_t07_reshuffle_abomination_and_manhole_dual_exhaustion() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("00", ["wanda"], 23)
	# Reshuffle exclusion check: discard has pan, molotov, katana -> only katana reshuffles into draw pile
	st.equipment_deck.clear()
	st.equipment_discard = [
		CoreState.EquipmentInstance.new("pan#x", "pan", true),
		CoreState.EquipmentInstance.new("mol#x", "molotov", true),
		CoreState.EquipmentInstance.new("kat#x", "katana", true),
	]
	var drawn: CoreState.EquipmentInstance = DeckManager.draw_equipment(st, loader, eng.rng)
	assert_eq(drawn.card_id, "katana", "M2-T07: reshuffle only returns non-excluded cards")
	assert_eq(st.equipment_deck.size(), 0, "M2-T07: pan and molotov excluded from reshuffle")

	# ADJ-33: Abomination already on board (pool==0) -> duplicate spawn pushes ABOMINATION Extra Activation
	st.miniature_pool["abomination"] = 0
	st.interrupt_stack.clear()
	eng.event_log.clear()
	DeckManager.resolve_spawn_card(st, loader, 36, st.resolve_zone_id("2B:street_se"), CoreState.DangerLevel.BLUE, Callable(eng, "next_zombie_uid"))
	eng.process_interrupts()
	assert_true(eng.event_log.any(func(e: Dictionary) -> bool: return e["type"] == "EXTRA_ACTIVATION" and e["zombie_type"] == "abomination"), "M2-T07: duplicate Abomination triggers Extra Activation (ADJ-33)")

	# ADJ-32 & ADJ-34: Dual manhole (1C ROT 180 + 1B ROT 0 -> manhole_count == 2) + Fatty/Walker dual exhaustion -> LIFO Walker before Fatty
	var dual_cfg: Dictionary = {
		"mission_id": "syn_mh", "layout": [{"tile_id": "1C", "grid_pos": [0, 0], "rotation_deg": 180}, {"tile_id": "1B", "grid_pos": [0, 1], "rotation_deg": 0}],
		"doors": [], "player_start": {"tile_id": "1B", "zone_id": "room_2"},
	}
	var st2: CoreState.GameState = Topology.build_board(dual_cfg, loader.tiles_by_id)
	eng.state = st2
	var sv2: CoreState.SurvivorState = CoreState.SurvivorState.new("wanda", "p1")
	sv2.zone_id = st2.resolve_zone_id("1B:room_2")
	st2.survivors["wanda"] = sv2
	# Card #41 Orange = 1 Fatty per manhole; merged 1B:street_n has manhole_count=2 -> needs 2 Fatties + 4 Walkers
	st2.miniature_pool = {"walker": 2, "fatty": 1, "runner": 16, "abomination": 1}
	eng.event_log.clear()
	DeckManager.resolve_spawn_card(st2, loader, 41, "", CoreState.DangerLevel.ORANGE, Callable(eng, "next_zombie_uid"))
	eng.process_interrupts()
	var ea_order: Array[String] = []
	for ev: Dictionary in eng.event_log:
		if ev["type"] == "EXTRA_ACTIVATION":
			ea_order.append(String(ev["zombie_type"]))
	assert_eq(ea_order, ["walker", "fatty"], "M2-T07: Fatty+Walker dual exhaustion executes Walker BEFORE Fatty via LIFO (ADJ-32, ADJ-34)")
	assert_eq(st2.active_zombies.size(), 3, "M2-T07: placed all remaining 1 Fatty + 2 Walkers before exhaustion")
	return true


func test_m2_t08_pending_prompt_block_and_resume() -> bool:
	var eng: EngineLoop = EngineLoop.new(loader)
	var st: CoreState.GameState = eng.setup_mission("00", ["wanda"], 29)
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var st_a: String = st.resolve_zone_id("1B:street_nw")
	var st_b: String = st.resolve_zone_id("1B:street_n")
	w.zone_id = st_a
	w.hand_slots[0] = CoreState.EquipmentInstance.new("pis#p", "pistol", true)
	w.reserve_slots[0] = CoreState.EquipmentInstance.new("poa#p", "plenty_of_ammo", true)
	st.active_zombies.clear()
	st.active_zombies.append(CoreState.ZombieState.new("z_p", "walker", st_b))

	# Roll [1] with Plenty of Ammo -> pauses with REROLL_OFFER PendingPrompt
	eng.injected_rolls = [1, 6]
	var r1: Dictionary = eng.dispatch({"type": "RANGED_ATTACK", "target_zone": st_b, "weapon_id": "pistol"})
	assert_true(bool(r1["paused"]), "M2-T08: paused on REROLL_OFFER prompt")
	assert_true(st.pending_prompt != null and st.pending_prompt.prompt_type == "REROLL_OFFER", "M2-T08: REROLL_OFFER active")

	# Normal dispatch must be rejected while prompt is active
	var blocked: Dictionary = eng.dispatch({"type": "MAKE_NOISE"})
	assert_eq(bool(blocked["ok"]), false, "M2-T08: dispatch rejected while PendingPrompt active")
	assert_eq(String(blocked["error"]), "PENDING_PROMPT_ACTIVE", "M2-T08: exact error code PENDING_PROMPT_ACTIVE")

	# Respond REROLL -> rolls [6], kills walker, clears prompt cleanly
	var pid: String = st.pending_prompt.prompt_id
	var r2: Dictionary = eng.respond_prompt(pid, {"action": "REROLL"})
	assert_true(bool(r2["ok"]), "M2-T08: respond_prompt succeeds")
	assert_eq(st.pending_prompt, null, "M2-T08: pending_prompt cleared cleanly")
	assert_eq(st.active_zombies.size(), 0, "M2-T08: reroll hit killed walker")
	return true
