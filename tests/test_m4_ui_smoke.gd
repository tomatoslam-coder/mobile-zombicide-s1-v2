extends SceneTree

## Headless UI smoke test for Milestone 4 (scenes/main_whitebox.tscn + scripts/ui/*).
## Run: godot --headless --path . --script res://tests/test_m4_ui_smoke.gd

var passed: int = 0
var failed: int = 0
var scene_root: Node3D = null
var hud: HudController = null


func _initialize() -> void:
	await _run_all()
	print("M4 UI Smoke Summary: %d assertions passed, %d failed" % [passed, failed])
	if is_instance_valid(scene_root):
		scene_root.queue_free()
		await process_frame
	quit(1 if failed > 0 else 0)


func _run_all() -> void:
	await process_frame
	var packed: PackedScene = load("res://scenes/main_whitebox.tscn") as PackedScene
	assert_true(packed != null, "M4-S01: main_whitebox.tscn loads cleanly")
	if packed == null:
		return
	scene_root = packed.instantiate() as Node3D
	root.add_child(scene_root)
	await process_frame
	hud = scene_root.get_node("HudLayer/HudRoot") as HudController
	assert_true(hud != null and hud.engine != null, "M4-S01: HudController and EngineLoop initialized")
	assert_true(hud.board_view != null and hud.piece_renderer != null, "M4-S01: BoardView3D & PieceRenderer3D bound")

	var tests: Array[String] = [
		"_test_missions_board_and_standees",
		"_test_font_floor_and_zero_emoji",
		"_test_camera_deadzone_and_zoom_clamp",
		"_test_dice_reroll_modal_flow",
		"_test_draw_cards_and_overflow_modal_flow",
		"_test_inventory_craft_sniper_and_molotov",
		"_test_wound_target_and_discard_modal_flow",
		"_test_level_up_modal_flow",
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
		assert_eq(hud.engine.state.mission_id, mid, "M4-S02: loaded mission M%s" % mid)
		assert_true(hud.board_view.board_layer.get_child_count() > 0, "M4-S02: M%s 2.5D board zones rendered" % mid)
		assert_true(hud.piece_renderer.get_piece_count() > 0, "M4-S02: M%s standees rendered" % mid)
	hud.load_mission("00", ["wanda", "doug"], 2026)
	return true


func _test_font_floor_and_zero_emoji() -> bool:
	var min_seen: int = 999
	var emoji_found: bool = false
	for node: Node in hud.find_children("*", "Control", true, false):
		if node is Label or node is Button:
			var c: Control = node as Control
			var fs: int = c.get_theme_font_size("font_size")
			if fs < min_seen:
				min_seen = fs
			var txt: String = (node as Label).text if node is Label else (node as Button).text
			for i: int in range(txt.length()):
				var code: int = txt.unicode_at(i)
				if code >= 0x1F300:
					emoji_found = true
	assert_true(min_seen >= 16, "M4-S03: all UI font sizes >= 16px (min=%d)" % min_seen)
	assert_eq(emoji_found, false, "M4-S03: zero Emoji across UI tree")
	return true


func _test_camera_deadzone_and_zoom_clamp() -> bool:
	var bv: BoardView3D = hud.board_view
	var before: Vector3 = bv.target_focus
	var moved_small: bool = bv.handle_pointer_drag(Vector2(5.0, 2.0))
	assert_eq(moved_small, false, "M4-S04: <8px drag ignored by deadzone")
	assert_eq(bv.target_focus, before, "M4-S04: camera focus unchanged inside deadzone")
	var moved_big: bool = bv.handle_pointer_drag(Vector2(24.0, 0.0))
	assert_eq(moved_big, true, "M4-S04: >=8px drag pans camera")
	bv.handle_zoom(-500.0)
	assert_eq(bv.target_zoom, BoardView3D.MIN_ZOOM, "M4-S04: zoom clamps at MIN_ZOOM")
	bv.handle_zoom(500.0)
	assert_eq(bv.target_zoom, BoardView3D.MAX_ZOOM, "M4-S04: zoom clamps at MAX_ZOOM")
	return true


func _test_dice_reroll_modal_flow() -> bool:
	hud.load_mission("00", ["wanda"], 31)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var st_a: String = st.resolve_zone_id("1B:street_nw")
	var st_b: String = st.resolve_zone_id("1B:street_n")
	w.zone_id = st_a
	w.hand_slots[0] = CoreState.EquipmentInstance.new("pis#u", "pistol", true)
	w.reserve_slots[0] = CoreState.EquipmentInstance.new("poa#u", "plenty_of_ammo", true)
	st.active_zombies = [CoreState.ZombieState.new("z_u1", "walker", st_b)]
	hud.engine.injected_rolls = [1, 6]

	var res: Dictionary = hud.submit_command({"type": "RANGED_ATTACK", "target_zone": st_b, "weapon_id": "pistol"})
	assert_true(bool(res["ok"]), "M4-S05: ranged attack dispatched")
	assert_true(hud.modal_combat.is_modal_open(), "M4-S05: dice reroll modal opened")
	assert_true(st.pending_prompt != null and st.pending_prompt.prompt_type == "REROLL_OFFER", "M4-S05: REROLL_OFFER active")
	var pid: String = st.pending_prompt.prompt_id
	var r2: Dictionary = hud.submit_prompt(pid, {"action": "REROLL"})
	assert_true(bool(r2["ok"]), "M4-S05: reroll prompt responded cleanly")
	assert_eq(st.pending_prompt, null, "M4-S05: prompt cleared after reroll")
	assert_eq(st.active_zombies.size(), 0, "M4-S05: walker killed via UI reroll loop")
	return true


func _test_draw_cards_and_overflow_modal_flow() -> bool:
	hud.load_mission("00", ["wanda"], 32)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	w.hand_slots = [CoreState.EquipmentInstance.new("p1", "pan", true), CoreState.EquipmentInstance.new("p2", "katana", true)]
	w.reserve_slots = [
		CoreState.EquipmentInstance.new("fl1", "flashlight", true),
		CoreState.EquipmentInstance.new("fl2", "flashlight", true),
		CoreState.EquipmentInstance.new("w1", "water", true),
	]
	st.equipment_deck = [
		CoreState.EquipmentInstance.new("r1", "rice", true),
		CoreState.EquipmentInstance.new("cf1", "canned_food", true),
		CoreState.EquipmentInstance.new("bat1", "baseball_bat", true),
	]
	var sres: Dictionary = hud.submit_command({"type": "SEARCH"})
	assert_true(bool(sres["ok"]), "M4-S06: search dispatched with full bag")
	assert_true(hud.modal_combat.is_modal_open(), "M4-S06: draw cards modal opened")
	assert_true(st.pending_prompt != null and st.pending_prompt.prompt_type == "WOUND_DISCARD", "M4-S06: overflow discard prompt active")
	var pid: String = st.pending_prompt.prompt_id
	var dres: Dictionary = hud.submit_prompt(pid, {"instance_id": st.pending_prompt.options[0]})
	assert_true(bool(dres["ok"]), "M4-S06: overflow discard resolved via respond_prompt")
	assert_eq(st.pending_prompt, null, "M4-S06: prompt cleared cleanly")
	return true


func _test_inventory_craft_sniper_and_molotov() -> bool:
	hud.load_mission("00", ["wanda"], 33)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	w.hand_slots = [CoreState.EquipmentInstance.new("rf#1", "rifle", true), CoreState.EquipmentInstance.new("sc#1", "scope", true)]
	w.reserve_slots = [CoreState.EquipmentInstance.new("gs#1", "gasoline", true), CoreState.EquipmentInstance.new("gb#1", "glass_bottle", true), null]
	hud.modal_inv_dmg.show_inventory_modal(st, hud.engine.loader, w)
	assert_true(hud.modal_inv_dmg.is_modal_open(), "M4-S07: inventory/craft modal opened")

	var cs: Dictionary = hud.submit_command({"type": "REORGANIZE_TRADE", "free_op": true, "craft_recipe_id": "craft_sniper_rifle"})
	assert_true(bool(cs["ok"]), "M4-S07: Sniper Rifle crafted via dispatch")
	var cm: Dictionary = hud.submit_command({"type": "SKILL_CRAFT_MOLOTOV"})
	assert_true(bool(cm["ok"]), "M4-S07: Molotov crafted via dispatch")
	assert_true(Actions._find_card_by_id(w, "sniper_rifle", []) != null, "M4-S07: sniper_rifle in inventory")
	assert_true(Actions._find_card_by_id(w, "molotov", []) != null, "M4-S07: molotov in inventory")
	hud.modal_inv_dmg.close_modal()
	return true


func _test_wound_target_and_discard_modal_flow() -> bool:
	hud.load_mission("00", ["wanda", "doug"], 34)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	var d: CoreState.SurvivorState = st.survivors["doug"]
	var z_here: String = st.resolve_zone_id("1B:room_2")
	w.zone_id = z_here; d.zone_id = z_here
	w.hand_slots[0] = CoreState.EquipmentInstance.new("pan#wd", "pan", true)
	st.active_zombies = [CoreState.ZombieState.new("z_att", "walker", z_here)]

	ZombieAI.run_activation(st, hud.engine.loader, CoreState.InterruptEvent.new("ZOMBIES_STEP1", "all", "ZOMBIES_PHASE"), hud.engine)
	hud._sync_pending_prompt_modal()
	assert_true(st.pending_prompt != null and st.pending_prompt.prompt_type == "ZOMBIE_DAMAGE_TARGET", "M4-S08: multi-survivor damage target prompt active")
	assert_true(hud.modal_inv_dmg.is_modal_open(), "M4-S08: tactical wound target modal opened")
	hud.submit_prompt(st.pending_prompt.prompt_id, {"survivor_id": "wanda"})
	assert_true(st.pending_prompt != null and st.pending_prompt.prompt_type == "WOUND_DISCARD", "M4-S08: transitioned to WOUND_DISCARD")
	hud.submit_prompt(st.pending_prompt.prompt_id, {"instance_id": "pan#wd"})
	assert_eq(st.pending_prompt, null, "M4-S08: wound discard resolved cleanly")
	return true


func _test_level_up_modal_flow() -> bool:
	hud.load_mission("00", ["wanda"], 35)
	var st: CoreState.GameState = hud.engine.state
	var w: CoreState.SurvivorState = st.survivors["wanda"]
	Combat.award_xp(st, hud.engine.loader, w, 19, hud.engine)
	hud._sync_pending_prompt_modal()
	assert_true(st.pending_prompt != null and st.pending_prompt.prompt_type == "LEVEL_UP_SKILL", "M4-S09: LEVEL_UP_SKILL prompt active")
	assert_true(hud.modal_combat.is_modal_open(), "M4-S09: LV UP modal opened")
	var pick: String = String(st.pending_prompt.options[0])
	hud.submit_prompt(st.pending_prompt.prompt_id, {"skill_id": pick})
	assert_eq(st.pending_prompt, null, "M4-S09: LV UP prompt cleared")
	assert_true(pick in w.unlocked_skills, "M4-S09: chosen skill unlocked via respond_prompt")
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
