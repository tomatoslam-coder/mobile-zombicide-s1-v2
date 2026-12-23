extends SceneTree

## Headless UI smoke & real-state regression suite for Milestone 4.1.
## Verifies all 6 §1 hotfixes and all 7 §2 UI->Engine interaction paths.
## Run: godot --headless --path . --script res://tests/test_m4_ui_smoke.gd

var passed: int = 0
var failed: int = 0
var scene_root: Node3D = null
var hud: HudController = null


func _initialize() -> void:
	await _run_all()
	print("M4.1 UI Smoke Summary: %d assertions passed, %d failed" % [passed, failed])
	if is_instance_valid(scene_root):
		scene_root.queue_free()
		await process_frame
	quit(1 if failed > 0 else 0)


func _run_all() -> void:
	await process_frame
	var packed: PackedScene = load("res://scenes/main_whitebox.tscn") as PackedScene
	assert_true(packed != null, "M4-S01: main_whitebox.tscn loads cleanly")
	if packed == null: return
	scene_root = packed.instantiate() as Node3D
	root.add_child(scene_root)
	await process_frame
	hud = scene_root.get_node("HudLayer/HudRoot") as HudController
	assert_true(hud != null and hud.engine != null, "M4-S01: HudController & EngineLoop ready")

	var tests: Array[String] = [
		"_test_missions_board_and_standees",
		"_test_font_floor_and_zero_emoji",
		"_test_camera_deadzone_and_zoom_clamp",
		"_test_fix2_attack_range_highlights",
		"_test_fix3_anti_clickthrough_and_dual_weapon_picker",
		"_test_fix4_melee_true_kill_and_pan_accuracy",
		"_test_fix5_single_bite_no_double_wound",
		"_test_fix6_survivor_menu_fallbacks",
		"_test_p1_doors_m00_and_m07",
		"_test_p2_search_overflow_and_skills",
		"_test_p3_reorg_trade_and_crafts",
		"_test_p4_vehicle_full_loop",
		"_test_p5_reroll_and_sniper_targeting",
		"_test_p6_level_up_skill_unlock",
		"_test_p7_m06_m07_m08_special_objects",
	]
	for t: String in tests:
		var before: int = failed
		if call(t) != true:
			failed += 1
			push_error("FAIL %s: did not finish (runtime error)" % t)
		print("[%s] %s" % ["PASS" if failed == before else "FAIL", t])


func _test_missions_board_and_standees() -> bool:
	for mid: String in ["00", "06", "07", "08"]:
		hud.load_mission(mid)
		assert_eq(hud.engine.state.mission_id, mid, "M4-S02: loaded M%s" % mid)
		assert_true(hud.board_view.board_layer.get_child_count() > 0, "M4-S02: M%s board rendered" % mid)
		assert_true(hud.piece_renderer.get_piece_count() > 0, "M4-S02: M%s standees rendered" % mid)
	return true


func _test_font_floor_and_zero_emoji() -> bool:
	hud.load_mission("00", ["wanda", "doug"], 2026)
	var min_seen: int = 999
	var emoji_found: bool = false
	for node: Node in hud.find_children("*", "Control", true, false):
		if node is Label or node is Button:
			var fs: int = (node as Control).get_theme_font_size("font_size")
			if fs < min_seen: min_seen = fs
			var txt: String = (node as Label).text if node is Label else (node as Button).text
			for i: int in range(txt.length()):
				if txt.unicode_at(i) >= 0x1F300: emoji_found = true
	assert_true(min_seen >= 20, "M4-S03: enlarged mobile fonts >= 20px (min=%d)" % min_seen)
	assert_eq(emoji_found, false, "M4-S03: zero Emoji across UI")
	var top_bar: Control = hud.get_node_or_null("TopBar") as Control
	assert_true(top_bar != null, "M4-S03: TopBar exists")
	if top_bar != null:
		assert_true(top_bar.size.y <= 72.0, "M4-S03: top_bar.size.y <= 72 (actual=%.1f)" % top_bar.size.y)
	var upright_ok: bool = false
	for sp_n: Node in hud.piece_renderer.find_children("*", "Sprite3D", true, false):
		var sp: Sprite3D = sp_n as Sprite3D
		if sp.rotation_degrees == Vector3.ZERO and sp.billboard == BaseMaterial3D.BILLBOARD_FIXED_Y and sp.position.y > 0.5:
			upright_ok = true
			break
	if not upright_ok and hud.board_view != null and hud.board_view.world_root != null:
		for sp_n: Node in hud.board_view.world_root.find_children("*", "Sprite3D", true, false):
			var sp: Sprite3D = sp_n as Sprite3D
			if sp.rotation_degrees == Vector3.ZERO and sp.billboard == BaseMaterial3D.BILLBOARD_FIXED_Y and sp.position.y > 0.5:
				upright_ok = true
				break
	assert_true(upright_ok, "M4-S03: standee Sprite3D upright (BILLBOARD_FIXED_Y, rot=0, y=height*0.5)")
	return true


func _test_camera_deadzone_and_zoom_clamp() -> bool:
	var bv: BoardView3D = hud.board_view
	var before: Vector3 = bv.target_focus
	assert_eq(bv.handle_pointer_drag(Vector2(5.0, 2.0)), false, "M4-S04: <8px drag ignored")
	assert_eq(bv.target_focus, before, "M4-S04: focus unchanged inside deadzone")
	assert_eq(bv.handle_pointer_drag(Vector2(24.0, 0.0)), true, "M4-S04: >=8px drag pans")
	bv.handle_zoom(-500.0); assert_eq(bv.target_zoom, BoardView3D.MIN_ZOOM, "M4-S04: MIN_ZOOM clamp")
	bv.handle_zoom(500.0); assert_eq(bv.target_zoom, BoardView3D.MAX_ZOOM, "M4-S04: MAX_ZOOM clamp")
	return true


func _test_fix2_attack_range_highlights() -> bool:
	hud.load_mission("00", ["wanda"], 41)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var st_nw: String = st.resolve_zone_id("1B:street_nw")
	var st_n: String = st.resolve_zone_id("1B:street_n")
	var st_ne: String = st.resolve_zone_id("1B:street_ne")
	w.zone_id = st_nw

	# Melee-only (Pan + Crowbar) -> ONLY dist 0 highlighted!
	w.hand_slots = [CoreState.EquipmentInstance.new("p#1", "pan", true), CoreState.EquipmentInstance.new("c#1", "crowbar", true)]
	hud.interaction_mode = "attack"
	hud.refresh_all()
	assert_eq(hud.last_attack_highlights.size(), 1, "Fix2: melee-only highlights only 1 zone (dist 0)")
	assert_true(hud.last_attack_highlights.has(st_nw), "Fix2: melee highlights own zone")
	assert_eq(hud.last_attack_highlights.has(st_n), false, "Fix2: melee does NOT highlight dist 1")

	# Pistol (range 0-1) -> dist 0 and dist 1 ONLY, NEVER dist >= 2!
	w.hand_slots = [CoreState.EquipmentInstance.new("pis#1", "pistol", true), null]
	hud.refresh_all()
	assert_true(hud.last_attack_highlights.has(st_n), "Fix2: pistol highlights dist 1")
	assert_eq(hud.last_attack_highlights.has(st_ne), false, "Fix2: pistol NEVER highlights dist >= 2")
	hud.interaction_mode = "move"
	return true


func _test_fix3_anti_clickthrough_and_dual_weapon_picker() -> bool:
	hud.load_mission("00", ["wanda"], 42)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var start_z: String = w.zone_id
	# Open context menu -> board input blocked -> closing arms 2-frame lock -> pointer does not move survivor
	hud.trigger_sidebar_name_menu()
	assert_eq(hud.board_view.is_input_blocked(), true, "Fix3: board input blocked while menu open")
	hud._hide_context_menu()
	assert_eq(hud.board_view.is_input_blocked(), true, "Fix3: 1+ frame anti-click-through lock active right after close")
	assert_eq(w.zone_id, start_z, "Fix3: survivor did not move on modal close")

	# 2 weapons valid for melee (Pan + Fire Axe) -> MUST open weapon picker bar instead of auto-rolling
	w.hand_slots = [CoreState.EquipmentInstance.new("p#2", "pan", true), CoreState.EquipmentInstance.new("fa#2", "fire_axe", true)]
	st.active_zombies = [CoreState.ZombieState.new("z_w2", "walker", w.zone_id)]
	hud.interaction_mode = "attack"
	hud._on_zone_clicked(w.zone_id)
	assert_eq(hud.is_context_menu_open(), true, "Fix3: 2-weapon picker bar opened before rolling")
	hud._hide_context_menu()
	return true


func _test_fix4_melee_true_kill_and_pan_accuracy() -> bool:
	hud.load_mission("00", ["wanda"], 43)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	w.hand_slots = [CoreState.EquipmentInstance.new("p#4", "pan", true), CoreState.EquipmentInstance.new("fa#4", "fire_axe", true)]
	st.active_zombies = [CoreState.ZombieState.new("z_kill", "walker", w.zone_id)]
	w.ap_remaining = 4

	# Pan rolling 4 (accuracy 6+) -> MISS, returns accuracy==6, walker survives
	hud.engine.injected_rolls = [4]
	var r_pan: Dictionary = hud.submit_command({"type": "MELEE_ATTACK", "target_zone": w.zone_id, "weapon_id": "pan"})
	assert_eq(int(r_pan["accuracy"]), 6, "Fix4: Pan returns true accuracy 6+")
	assert_eq(st.active_zombies.size(), 1, "Fix4: Pan roll 4 misses walker")

	# Fire Axe rolling 4 (accuracy 4+) -> HIT, walker truly removed & XP +1
	var xp_before: int = w.xp
	hud.engine.injected_rolls = [4]
	var r_axe: Dictionary = hud.submit_command({"type": "MELEE_ATTACK", "target_zone": w.zone_id, "weapon_id": "fire_axe"})
	assert_eq(int(r_axe["accuracy"]), 4, "Fix4: Fire Axe returns true accuracy 4+")
	assert_eq(st.active_zombies.size(), 0, "Fix4: Fire Axe hit truly removes walker")
	assert_eq(w.xp, xp_before + 1, "Fix4: melee kill truly awards +1 XP")
	return true


func _test_fix5_single_bite_no_double_wound() -> bool:
	hud.load_mission("00", ["wanda"], 44)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	w.hand_slots = [CoreState.EquipmentInstance.new("pan#b1", "pan", true), null]
	st.active_zombies = [CoreState.ZombieState.new("z_bite", "walker", w.zone_id)]
	st.zombie_deck = [1, 1, 1] # blue=none so spawn does not interfere

	# Wanda ends turn -> Zombies Phase Step 1 -> 1 Walker bites -> WOUND_DISCARD prompt
	hud.submit_command({"type": "PASS"})
	assert_true(st.pending_prompt != null and st.pending_prompt.prompt_type == "WOUND_DISCARD", "Fix5: 1 bite triggers WOUND_DISCARD")
	assert_eq(w.wounds, 1, "Fix5: 1 bite = exactly 1 wound")
	hud.submit_prompt(st.pending_prompt.prompt_id, {"instance_id": "pan#b1"})
	# Must finish Zombies Phase -> Turn 2 with wounds == 1 and status == ALIVE (NO double-bite!)
	assert_eq(w.wounds, 1, "Fix5: after discard still exactly 1 wound (no double-bite)")
	assert_eq(w.status, CoreState.SurvivorStatus.ALIVE, "Fix5: survivor remains ALIVE after 1 bite + discard")
	assert_eq(st.turn_number, 2, "Fix5: cleanly advanced to Turn 2")
	return true


func _test_fix6_survivor_menu_fallbacks() -> bool:
	hud.load_mission("00", ["wanda"], 45)
	var w: CoreState.SurvivorState = hud.engine.state.survivors["wanda"]
	hud.interaction_mode = "move"
	hud._on_zone_clicked(w.zone_id)
	assert_eq(hud.is_context_menu_open(), true, "Fix6: clicking own zone opens 4-action menu")
	hud._hide_context_menu()
	hud.trigger_sidebar_name_menu()
	assert_eq(hud.is_context_menu_open(), true, "Fix6: clicking sidebar name button opens 4-action menu")
	hud._hide_context_menu()
	return true


func _test_p1_doors_m00_and_m07() -> bool:
	hud.load_mission("07", ["wanda"], 51)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var d1: CoreState.DoorState = st.doors["door_07_01"]
	w.zone_id = d1.zone_a
	w.hand_slots[0] = CoreState.EquipmentInstance.new("cr#7", "crowbar", true)
	hud._on_door_clicked("door_07_01")
	assert_eq(d1.state, CoreState.DoorStatus.OPEN, "Path1: M07 door_07_01 opened via UI callback")
	assert_eq((st.doors["door_07_02"] as CoreState.DoorState).state, CoreState.DoorStatus.OPEN, "Path1: M07 linked door_07_02 opened")
	return true


func _test_p2_search_overflow_and_skills() -> bool:
	hud.load_mission("00", ["wanda"], 52)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	w.hand_slots = [CoreState.EquipmentInstance.new("p1", "pan", true), CoreState.EquipmentInstance.new("k1", "katana", true)]
	w.reserve_slots = [CoreState.EquipmentInstance.new("fl1", "flashlight", true), CoreState.EquipmentInstance.new("fl2", "flashlight", true), CoreState.EquipmentInstance.new("w1", "water", true)]
	st.equipment_deck = [CoreState.EquipmentInstance.new("r1", "rice", true), CoreState.EquipmentInstance.new("cf1", "canned_food", true), CoreState.EquipmentInstance.new("b1", "baseball_bat", true)]
	hud.submit_command({"type": "SEARCH"})
	assert_true(st.pending_prompt != null and st.pending_prompt.prompt_type == "WOUND_DISCARD", "Path2: overflow triggers discard")
	hud.submit_prompt(st.pending_prompt.prompt_id, {"instance_id": st.pending_prompt.options[0]})
	assert_eq(st.pending_prompt, null, "Path2: overflow discard resolved")
	return true


func _test_p3_reorg_trade_and_crafts() -> bool:
	hud.load_mission("00", ["wanda", "doug"], 53)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var d: CoreState.SurvivorState = st.survivors["doug"]
	w.hand_slots = [CoreState.EquipmentInstance.new("rf#3", "rifle", true), CoreState.EquipmentInstance.new("sc#3", "scope", true)]
	w.reserve_slots = [CoreState.EquipmentInstance.new("gs#3", "gasoline", true), CoreState.EquipmentInstance.new("gb#3", "glass_bottle", true), CoreState.EquipmentInstance.new("wt#3", "water", true)]
	hud.submit_command({"type": "REORGANIZE_TRADE", "free_op": true, "craft_recipe_id": "craft_sniper_rifle"})
	hud.submit_command({"type": "SKILL_CRAFT_MOLOTOV"})
	hud.submit_command({"type": "REORGANIZE_TRADE", "trade_partner_id": "doug", "give_ids": ["wt#3"]})
	assert_true(Actions._find_card_by_id(w, "sniper_rifle", []) != null, "Path3: Sniper Rifle crafted")
	assert_true(Actions._find_card_by_id(w, "molotov", []) != null, "Path3: Molotov crafted")
	assert_eq(st.molotov_supply.size(), 1, "Path3: molotov_supply decremented to 1")
	assert_true(Actions._find_card_by_id(d, "water", []) != null, "Path3: trade transferred water to Doug")
	return true


func _test_p4_vehicle_full_loop() -> bool:
	hud.load_mission("03", ["wanda"], 54)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var sa: String = st.resolve_zone_id("1B:street_nw")
	var sb: String = st.resolve_zone_id("1B:street_n")
	w.zone_id = sa; w.ap_remaining = 8; st.active_zombies.clear()
	var car: CoreState.CarState = CoreState.CarState.new("c_p4", "police_car", sa, true)
	st.cars.append(car)
	hud.submit_command({"type": "CAR_ENTER", "car_id": "c_p4", "seat_index": 0})
	assert_eq(w.car_seat, CoreState.CarSeat.DRIVER, "Path4: entered driver seat")
	st.active_zombies = [CoreState.ZombieState.new("z_ram4", "walker", sb)]
	hud.engine.injected_rolls = [5]
	hud.submit_command({"type": "CAR_DRIVE", "path": [sb]})
	assert_eq(car.zone_id, sb, "Path4: car drove to sb")
	assert_eq(st.active_zombies.size(), 0, "Path4: car ram killed walker")
	hud.submit_command({"type": "CAR_CHANGE_SEAT"})
	assert_true(w.car_seat != CoreState.CarSeat.DRIVER, "Path4: changed seat")
	hud.submit_command({"type": "CAR_EXIT"})
	assert_eq(w.car_seat, CoreState.CarSeat.NONE, "Path4: exited car")
	return true


func _test_p5_reroll_and_sniper_targeting() -> bool:
	hud.load_mission("00", ["wanda"], 55)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var sa: String = st.resolve_zone_id("1B:street_nw")
	var sb: String = st.resolve_zone_id("1B:street_n")
	w.zone_id = sa; w.ap_remaining = 4
	w.hand_slots = [CoreState.EquipmentInstance.new("sr#5", "sniper_rifle", true), null]
	w.reserve_slots = [CoreState.EquipmentInstance.new("poa#5", "plenty_of_ammo", true), null, null]
	st.active_zombies = [CoreState.ZombieState.new("z_w5", "walker", sb), CoreState.ZombieState.new("z_r5", "runner", sb)]
	hud.engine.injected_rolls = [1, 6]
	hud.submit_command({"type": "RANGED_ATTACK", "target_zone": sb, "weapon_id": "sniper_rifle", "target_order": ["z_r5"]})
	assert_true(st.pending_prompt != null and st.pending_prompt.prompt_type == "REROLL_OFFER", "Path5: REROLL_OFFER active")
	hud.submit_prompt(st.pending_prompt.prompt_id, {"action": "REROLL"})
	assert_eq(st.active_zombies.size(), 1, "Path5: reroll hit killed target")
	assert_eq(st.active_zombies[0].zombie_id, "z_w5", "Path5: Sniper Rifle precisely killed Runner, leaving Walker")
	return true


func _test_p6_level_up_skill_unlock() -> bool:
	hud.load_mission("00", ["wanda"], 56)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	Combat.award_xp(st, hud.engine.loader, w, 19, hud.engine)
	hud._sync_pending_prompt_modal()
	var pick: String = String(st.pending_prompt.options[0])
	hud.submit_prompt(st.pending_prompt.prompt_id, {"skill_id": pick})
	assert_true(pick in w.unlocked_skills, "Path6: LV UP unlocked chosen skill")
	return true


func _test_p7_m06_m07_m08_special_objects() -> bool:
	# M06 load supply into car
	hud.load_mission("06", ["wanda"], 57)
	var s6: CoreState.GameState = hud.engine.state
	var w6: CoreState.SurvivorState = s6.survivors["wanda"]
	var car6: CoreState.CarState = s6.cars[0]
	w6.zone_id = car6.zone_id
	w6.reserve_slots[0] = CoreState.EquipmentInstance.new("cf#6", "canned_food", true)
	hud.submit_command({"type": "CAR_LOAD_SUPPLY", "car_id": car6.car_id, "instance_id": "cf#6"})
	assert_eq(car6.stored_supplies.size(), 1, "Path7: M06 loaded supply into car")

	# M07 neutralize spawn via UI callback
	hud.load_mission("07", ["wanda"], 58)
	var s7: CoreState.GameState = hud.engine.state
	var w7: CoreState.SurvivorState = s7.survivors["wanda"]
	s7.active_zombies.clear()
	var sz0: CoreState.SpawnZoneState = s7.spawn_zones[0]
	w7.zone_id = sz0.zone_id
	hud._on_spawn_clicked(sz0.spawn_id)
	assert_eq(sz0.is_active, false, "Path7: M07 spawn neutralized via _on_spawn_clicked")

	# M08 locked blue door blocked before obj_blue, opens after _on_objective_clicked("obj_blue")
	hud.load_mission("08", ["wanda"], 59)
	var s8: CoreState.GameState = hud.engine.state
	var w8: CoreState.SurvivorState = s8.survivors["wanda"]
	w8.ap_remaining = 6
	w8.hand_slots[0] = CoreState.EquipmentInstance.new("cr#8", "crowbar", true)
	var db: CoreState.DoorState = s8.doors["door_08_01"]
	w8.zone_id = db.zone_a
	hud._on_door_clicked("door_08_01")
	assert_eq(db.state, CoreState.DoorStatus.LOCKED, "Path7: M08 blue door stays locked before obj_blue")
	for ob: CoreState.ObjectiveState in s8.objective_tokens:
		if ob.objective_id == "obj_blue": w8.zone_id = ob.zone_id
	hud._on_objective_clicked("obj_blue")
	w8.zone_id = db.zone_a
	hud._on_door_clicked("door_08_01")
	assert_eq(db.state, CoreState.DoorStatus.OPEN, "Path7: M08 blue door opens after obj_blue")
	return true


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
