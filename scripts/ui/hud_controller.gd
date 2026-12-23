class_name HudController
extends Control

## Thin-layer landscape (1280x720) HUD controller.
## Read-only view of engine.state; ALL game mutations go strictly through
## engine.dispatch() and engine.respond_prompt(). Zero Emoji; all fonts >= 16px.

var engine: EngineLoop = null
var board_view: BoardView3D = null
var piece_renderer: PieceRenderer3D = null
var modal_combat: ModalCombatCards = null
var modal_inv_dmg: ModalInventoryDamage = null

var interaction_mode: String = "move" # "move" | "attack" | "drive"
var _top_bar: PanelContainer = null
var _phase_label: Label = null
var _progress_label: Label = null
var _portrait_row: HBoxContainer = null
var _fast_btn: Button = null
var _debug_panel: PanelContainer = null
var _log_label: Label = null
var _sidebar_box: VBoxContainer = null
var _context_popup: PanelContainer = null
var _context_box: VBoxContainer = null
var _toast_label: Label = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = AssetResolver.build_whitebox_theme()
	_bind_scene_nodes()
	_build_hud_layout()
	load_mission("00")


func _bind_scene_nodes() -> void:
	var root_3d: Node = get_tree().current_scene if get_tree() != null and get_tree().current_scene != null else get_parent().get_parent()
	if root_3d != null:
		board_view = root_3d.get_node_or_null("BoardView3D") as BoardView3D
		piece_renderer = root_3d.get_node_or_null("PieceRenderer3D") as PieceRenderer3D
	if board_view != null and piece_renderer != null:
		piece_renderer.bind_board(board_view)
		if not board_view.zone_clicked.is_connected(_on_zone_clicked):
			board_view.zone_clicked.connect(_on_zone_clicked)
			board_view.door_clicked.connect(_on_door_clicked)
			board_view.objective_clicked.connect(_on_objective_clicked)
			board_view.car_clicked.connect(_on_car_clicked)
			board_view.spawn_clicked.connect(_on_spawn_clicked)
			board_view.survivor_clicked.connect(_on_survivor_clicked)
		if not piece_renderer.tour_step_started.is_connected(_on_tour_step):
			piece_renderer.tour_step_started.connect(_on_tour_step)
			piece_renderer.tour_finished.connect(_on_tour_finished)

	modal_combat = ModalCombatCards.new()
	modal_combat.name = "ModalCombatCards"
	add_child(modal_combat)
	modal_combat.prompt_responded.connect(submit_prompt)
	modal_combat.skill_command_requested.connect(submit_command)
	modal_combat.modal_closed.connect(refresh_all)

	modal_inv_dmg = ModalInventoryDamage.new()
	modal_inv_dmg.name = "ModalInventoryDamage"
	add_child(modal_inv_dmg)
	modal_inv_dmg.prompt_responded.connect(submit_prompt)
	modal_inv_dmg.command_requested.connect(_on_inv_command)
	modal_inv_dmg.modal_closed.connect(refresh_all)


func load_mission(mission_id: String, survivor_ids: Array[String] = [], rng_seed: int = 2026) -> void:
	var loader: DataLoader = DataLoader.new("res://data")
	loader.load_all(mission_id)
	engine = EngineLoop.new(loader)
	var svs: Array[String] = []
	if not survivor_ids.is_empty():
		svs = survivor_ids
	elif mission_id == "09":
		svs = ["wanda"]
	else:
		svs = ["wanda", "doug", "amy", "phil"]
	engine.setup_mission(mission_id, svs, rng_seed)
	interaction_mode = "move"
	_hide_context_menu()
	if modal_combat != null: modal_combat.close_modal()
	if modal_inv_dmg != null: modal_inv_dmg.close_modal()
	if board_view != null:
		board_view.rebuild_board(engine.state)
	refresh_all()


func submit_command(cmd: Dictionary) -> Dictionary:
	if engine == null:
		return {"ok": false, "error": "NO_ENGINE"}
	_hide_context_menu()
	var prev_log_n: int = engine.event_log.size()
	var res: Dictionary = engine.dispatch(cmd)
	if not bool(res.get("ok", false)):
		_show_toast("無法執行: %s" % String(res.get("error", "UNKNOWN")))
		refresh_all()
		return res

	var ctype: String = String(cmd.get("type", ""))
	if ctype in ["MELEE_ATTACK", "RANGED_ATTACK"]:
		var rolls: Array = res.get("rolls", [])
		var outcomes: Array[String] = []
		for k_v: Variant in res.get("killed", []): outcomes.append("擊殺 %s" % String(k_v))
		for w_v: Variant in res.get("wounded_survivors", []): outcomes.append("誤傷 %s" % String(w_v))
		var title: String = "近戰攻擊結果" if ctype == "MELEE_ATTACK" else "遠程射擊結果"
		if bool(res.get("molotov", false)):
			title = "Molotov 燃燒彈殲滅!"
		modal_combat.show_dice_modal(title, rolls, 4, 1, outcomes, engine.state.pending_prompt)
	elif ctype == "SEARCH":
		var sv: CoreState.SurvivorState = engine.state.survivors.get(engine.state.active_survivor_id, null)
		if sv != null:
			modal_combat.show_draw_cards_modal(engine.state, engine.loader, sv, res.get("drawn", []), int(res.get("aaahh_triggered", 0)), engine.state.pending_prompt)
	elif engine.state.pending_prompt != null:
		_sync_pending_prompt_modal()

	# Enqueue sequential Spawn Camera Tour if new spawns happened
	var new_spawns: Array[Dictionary] = []
	for i: int in range(prev_log_n, engine.event_log.size()):
		var ev: Dictionary = engine.event_log[i]
		if String(ev.get("type", "")) in ["BUILDING_REVEAL", "ZOMBIE_SPAWN", "AAAHH_SPAWN"]:
			new_spawns.append(ev)
	if not new_spawns.is_empty() and piece_renderer != null:
		piece_renderer.enqueue_spawn_tour(new_spawns)

	interaction_mode = "move"
	refresh_all()
	return res


func submit_prompt(prompt_id: String, choice: Dictionary) -> Dictionary:
	if engine == null:
		return {"ok": false, "error": "NO_ENGINE"}
	var res: Dictionary = engine.respond_prompt(prompt_id, choice)
	if not bool(res.get("ok", false)):
		_show_toast("回應無效: %s" % String(res.get("error", "")))
		return res
	if engine.state.pending_prompt != null:
		_sync_pending_prompt_modal()
	else:
		modal_combat.close_modal()
		modal_inv_dmg.close_modal()
	refresh_all()
	return res


func refresh_all() -> void:
	if engine == null or engine.state == null:
		return
	var st: CoreState.GameState = engine.state
	_refresh_top_bar(st)
	_refresh_sidebar(st)
	if board_view != null:
		board_view.refresh_tokens(st)
		_refresh_board_highlights(st)
	if piece_renderer != null:
		piece_renderer.sync_pieces(st)
	if _debug_panel != null and _debug_panel.visible:
		_refresh_debug_log()


func _build_hud_layout() -> void:
	# 1. Top-left compact bar (~75% width, height <= 56px)
	_top_bar = PanelContainer.new()
	_top_bar.name = "TopBar"
	_top_bar.anchor_left = 0.0; _top_bar.anchor_right = 0.755
	_top_bar.anchor_top = 0.0; _top_bar.anchor_bottom = 0.0
	_top_bar.offset_left = 8; _top_bar.offset_top = 8
	_top_bar.offset_right = -4; _top_bar.offset_bottom = 60
	add_child(_top_bar)

	var tb_row: HBoxContainer = HBoxContainer.new()
	tb_row.add_theme_constant_override("separation", 10)
	_top_bar.add_child(tb_row)

	_phase_label = _make_label("第 1 回合 | 玩家階段", 18, Color(0.96, 0.98, 1.0))
	tb_row.add_child(_phase_label)
	_progress_label = _make_label("X: 0/1", 18, Color(1.0, 0.88, 0.45))
	tb_row.add_child(_progress_label)

	_portrait_row = HBoxContainer.new()
	_portrait_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_row.add_theme_constant_override("separation", 6)
	tb_row.add_child(_portrait_row)

	_fast_btn = _make_button("[快進 >>]", 16)
	_fast_btn.toggle_mode = true
	_fast_btn.toggled.connect(func(on: bool) -> void:
		if piece_renderer != null:
			piece_renderer.fast_forward = on
			if on: piece_renderer.skip_tour()
	)
	tb_row.add_child(_fast_btn)

	var dbg_btn: Button = _make_button("[測試]", 16)
	dbg_btn.pressed.connect(func() -> void:
		_debug_panel.visible = not _debug_panel.visible
		if _debug_panel.visible: _refresh_debug_log()
	)
	tb_row.add_child(dbg_btn)

	# 2. Right fixed character sidebar (~24% width, 100% height)
	var side_panel: PanelContainer = PanelContainer.new()
	side_panel.name = "RightSidebar"
	side_panel.anchor_left = 0.76; side_panel.anchor_right = 1.0
	side_panel.anchor_top = 0.0; side_panel.anchor_bottom = 1.0
	side_panel.offset_left = 0; side_panel.offset_top = 8
	side_panel.offset_right = -8; side_panel.offset_bottom = -8
	add_child(side_panel)

	var side_scroll: ScrollContainer = ScrollContainer.new()
	side_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_panel.add_child(side_scroll)

	_sidebar_box = VBoxContainer.new()
	_sidebar_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sidebar_box.add_theme_constant_override("separation", 8)
	side_scroll.add_child(_sidebar_box)

	# 3. Collapsible Debug Drawer (below TopBar)
	_debug_panel = PanelContainer.new()
	_debug_panel.name = "DebugDrawer"
	_debug_panel.visible = false
	_debug_panel.anchor_left = 0.0; _debug_panel.anchor_right = 0.52
	_debug_panel.anchor_top = 0.0; _debug_panel.anchor_bottom = 0.0
	_debug_panel.offset_left = 8; _debug_panel.offset_top = 66
	_debug_panel.offset_right = 0; _debug_panel.offset_bottom = 320
	add_child(_debug_panel)
	_build_debug_drawer()

	# 4. Context floating menu (4-action menu / weapon picker / car menu)
	_context_popup = PanelContainer.new()
	_context_popup.name = "ContextMenu"
	_context_popup.visible = false
	_context_popup.anchor_left = 0.28; _context_popup.anchor_right = 0.28
	_context_popup.anchor_top = 0.60; _context_popup.anchor_bottom = 0.60
	_context_popup.offset_left = -150; _context_popup.offset_right = 170
	_context_popup.offset_top = -120; _context_popup.offset_bottom = 120
	add_child(_context_popup)
	_context_box = VBoxContainer.new()
	_context_box.add_theme_constant_override("separation", 6)
	_context_popup.add_child(_context_box)

	# 5. Floating toast message (bottom-left)
	_toast_label = _make_label("", 18, Color(1.0, 0.85, 0.45))
	_toast_label.anchor_left = 0.02; _toast_label.anchor_right = 0.72
	_toast_label.anchor_top = 0.92; _toast_label.anchor_bottom = 0.98
	add_child(_toast_label)


func _build_debug_drawer() -> void:
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_debug_panel.add_child(vb)
	vb.add_child(_make_label("測試抽屜 — 切換關卡 M00-M10", 18, Color(0.85, 0.92, 1.0)))

	var mgrid: GridContainer = GridContainer.new()
	mgrid.columns = 6
	for m_i: int in range(11):
		var mid: String = "%02d" % m_i
		var mb: Button = _make_button("M%s" % mid, 16)
		mb.pressed.connect(func() -> void: load_mission(mid))
		mgrid.add_child(mb)
	vb.add_child(mgrid)

	var tools: HBoxContainer = HBoxContainer.new()
	var xp_btn: Button = _make_button("測試升級 (+19 XP)", 16)
	xp_btn.pressed.connect(func() -> void:
		if engine != null and engine.state.survivors.has(engine.state.active_survivor_id):
			Combat.award_xp(engine.state, engine.loader, engine.state.survivors[engine.state.active_survivor_id], 19, engine)
			_sync_pending_prompt_modal()
			refresh_all()
	)
	tools.add_child(xp_btn)
	vb.add_child(tools)

	_log_label = _make_label("", 16, Color(0.82, 0.86, 0.90))
	vb.add_child(_log_label)


func _refresh_top_bar(st: CoreState.GameState) -> void:
	var p_txt: String = "第 %d 回合 | 玩家階段" % st.turn_number
	if st.game_result == CoreState.GameResult.VICTORY: p_txt = "任務勝利 (VICTORY)"
	elif st.game_result == CoreState.GameResult.DEFEAT: p_txt = "任務失敗 (DEFEAT)"
	elif st.current_phase != CoreState.Phase.PLAYERS_PHASE: p_txt = "第 %d 回合 | 喪屍階段" % st.turn_number
	_phase_label.text = p_txt

	var taken: int = 0
	for ob: CoreState.ObjectiveState in st.objective_tokens:
		if ob.taken: taken += 1
	var prog: String = "M%s" % st.mission_id
	if not st.objective_tokens.is_empty(): prog += " | X:%d/%d" % [taken, st.objective_tokens.size()]
	if st.mission_id == "06": prog += " | 物資:%d/6" % int(st.mission_counters.get("evacuated_supplies", 0))
	if st.mission_id == "07": prog += " | 逃逸:%d/4" % int(st.mission_counters.get("zombies_escaped", 0))
	_progress_label.text = prog

	for ch: Node in _portrait_row.get_children(): ch.queue_free()
	for sid_v: Variant in st.survivors.keys():
		var sid: String = String(sid_v)
		var sv: CoreState.SurvivorState = st.survivors[sid]
		var tag: String = sid.substr(0, 4).to_upper()
		if sv.status == CoreState.SurvivorStatus.ELIMINATED: tag += "[亡]"
		elif sv.status == CoreState.SurvivorStatus.EXITED_BOARD: tag += "[撤]"
		elif sv.activated_this_turn: tag += "[完]"
		else: tag += "(%d)" % sv.ap_remaining
		var pb: Button = _make_button(tag, 16)
		pb.disabled = sv.status != CoreState.SurvivorStatus.ALIVE or sv.activated_this_turn
		pb.pressed.connect(func() -> void:
			submit_command({"type": "SELECT_SURVIVOR", "survivor_id": sid})
			if board_view != null: board_view.focus_zone(sv.zone_id)
		)
		_portrait_row.add_child(pb)


func _refresh_sidebar(st: CoreState.GameState) -> void:
	for ch: Node in _sidebar_box.get_children(): ch.queue_free()
	var sv: CoreState.SurvivorState = st.survivors.get(st.active_survivor_id, null)
	if sv == null:
		_sidebar_box.add_child(_make_label("無啟用中倖存者", 20, Color(0.8, 0.8, 0.8)))
		return

	var tier: int = Combat.tier_for_xp(engine.loader, sv.xp)
	_sidebar_box.add_child(_make_label("%s" % sv.survivor_id.to_upper(), 24, Color.WHITE))
	_sidebar_box.add_child(_make_label("%s | XP: %d | 傷口: %d/2" % [AssetResolver.danger_label(tier), sv.xp, sv.wounds], 18, AssetResolver.danger_color(tier)))

	var dots: String = "AP: " + "O ".repeat(maxi(0, sv.ap_remaining)) + "(%d)" % sv.ap_remaining
	_sidebar_box.add_child(_make_label(dots, 20, Color(0.55, 0.95, 0.65)))

	# Free action badges (only shown when > 0)
	var badges: Array[String] = []
	if int(sv.free_actions_remaining.get("move", 0)) > 0: badges.append("[免移x%d]" % int(sv.free_actions_remaining["move"]))
	if int(sv.free_actions_remaining.get("search", 0)) > 0: badges.append("[免搜x%d]" % int(sv.free_actions_remaining["search"]))
	if int(sv.free_actions_remaining.get("combat", 0)) > 0: badges.append("[免戰x%d]" % int(sv.free_actions_remaining["combat"]))
	if sv.born_leader_pending_action > 0: badges.append("[+1贈送x%d]" % sv.born_leader_pending_action)
	if not badges.is_empty():
		_sidebar_box.add_child(_make_label(" ".join(badges), 16, Color(1.0, 0.86, 0.32)))

	# Hand slots (2) + Dual x2 indicator
	_sidebar_box.add_child(_make_label("手槽 (2 格)", 18, Color(0.80, 0.90, 1.0)))
	var h0: CoreState.EquipmentInstance = sv.hand_slots[0]
	var h1: CoreState.EquipmentInstance = sv.hand_slots[1]
	if h0 != null and h1 != null and h0.card_id == h1.card_id and Skills.has_dual_for_weapon(sv, engine.loader, h0.card_id):
		_sidebar_box.add_child(_make_label("[DUAL x2骰]", 18, Color(1.0, 0.85, 0.25)))
	for i: int in range(sv.hand_slots.size()):
		_sidebar_box.add_child(_make_slot_panel(sv.hand_slots[i], "手%d" % (i + 1)))

	# Backpack slots (3 or 4)
	_sidebar_box.add_child(_make_label("背包 (%d 格)" % sv.reserve_slots.size(), 18, Color(0.80, 0.90, 1.0)))
	for i: int in range(sv.reserve_slots.size()):
		_sidebar_box.add_child(_make_slot_panel(sv.reserve_slots[i], "背%d" % (i + 1)))

	# Unlocked skills
	_sidebar_box.add_child(_make_label("已解鎖技能", 18, Color(0.80, 0.90, 1.0)))
	for sk: String in sv.unlocked_skills:
		var sb: Button = _make_button(sk.replace("_", " "), 16)
		sb.pressed.connect(func() -> void: _show_toast("%s: %s" % [sk, AssetResolver.skill_description(sk)]))
		_sidebar_box.add_child(sb)


func _make_slot_panel(inst: CoreState.EquipmentInstance, prefix: String) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	var is_wound: bool = inst != null and inst.card_id == "wounded"
	pc.add_theme_stylebox_override("panel", AssetResolver.make_card_style(
		Color(0.36, 0.10, 0.12) if is_wound else Color(0.14, 0.17, 0.23),
		Color(0.95, 0.25, 0.25) if is_wound else Color(0.35, 0.42, 0.54)
	))
	var txt: String = "%s: (空)" % prefix
	if is_wound:
		txt = "%s: [傷口卡]" % prefix
	elif inst != null:
		var def: Dictionary = engine.loader.get_equipment_def(inst.card_id)
		txt = "%s: %s" % [prefix, String(def.get("name", inst.card_id))]
		if not inst.is_loaded:
			txt += " [遠程需裝彈]" if inst.card_id == "ma_shotgun" else " [需裝彈]"
	pc.add_child(_make_label(txt, 16, Color.WHITE))
	return pc


func _refresh_board_highlights(st: CoreState.GameState) -> void:
	var sv: CoreState.SurvivorState = st.survivors.get(st.active_survivor_id, null)
	if sv == null or sv.status != CoreState.SurvivorStatus.ALIVE or st.pending_prompt != null:
		board_view.set_highlights({}, "move")
		return
	var hl: Dictionary = {}
	if interaction_mode == "move" and sv.car_seat == CoreState.CarSeat.NONE and sv.ap_remaining > 0:
		var z_here: int = Actions._zombies_in_zone(st, sv.zone_id)
		var cost: int = 1 + (0 if "slippery" in sv.unlocked_skills else z_here)
		if sv.ap_remaining >= cost and st.zones.has(sv.zone_id):
			for e: CoreState.ZoneEdge in (st.zones[sv.zone_id] as CoreState.ZoneState).edges:
				if Topology.can_walk(st, sv.zone_id, e.target_zone_id):
					hl[e.target_zone_id] = "%d AP" % cost
	elif interaction_mode == "attack":
		for zid_v: Variant in st.zones.keys():
			var zid: String = String(zid_v)
			var los: Dictionary = Topology.check_los(st, sv.zone_id, zid)
			if bool(los["visible"]) and int(los["distance"]) <= 3:
				hl[zid] = "射距 %d" % int(los["distance"])
	elif interaction_mode == "drive" and sv.car_seat == CoreState.CarSeat.DRIVER:
		for e: CoreState.ZoneEdge in (st.zones[sv.zone_id] as CoreState.ZoneState).edges:
			if Topology.can_drive(st, sv.zone_id, e.target_zone_id):
				hl[e.target_zone_id] = "駕駛 1AP"
	board_view.set_highlights(hl, interaction_mode)


func _on_zone_clicked(zid: String) -> void:
	if engine == null or engine.state.pending_prompt != null: return
	if interaction_mode == "move":
		submit_command({"type": "MOVE", "target_zone": zid})
	elif interaction_mode == "attack":
		var mode: String = "MELEE_ATTACK" if zid == (engine.state.survivors[engine.state.active_survivor_id] as CoreState.SurvivorState).zone_id else "RANGED_ATTACK"
		submit_command({"type": mode, "target_zone": zid})
	elif interaction_mode == "drive":
		submit_command({"type": "CAR_DRIVE", "path": [zid]})


func _on_door_clicked(door_id: String) -> void:
	var d: CoreState.DoorState = engine.state.doors.get(door_id, null)
	if d == null: return
	if d.state == CoreState.DoorStatus.LOCKED:
		submit_command({"type": "OPEN_DOOR", "door_id": door_id})
	else:
		var sv: CoreState.SurvivorState = engine.state.survivors.get(engine.state.active_survivor_id, null)
		if sv != null and "lock_it_down" in sv.unlocked_skills:
			submit_command({"type": "SKILL_LOCK_IT_DOWN", "door_id": door_id})


func _on_objective_clicked(obj_id: String) -> void:
	submit_command({"type": "TAKE_OBJECTIVE", "objective_id": obj_id})


func _on_car_clicked(car_id: String) -> void:
	var sv: CoreState.SurvivorState = engine.state.survivors.get(engine.state.active_survivor_id, null)
	if sv == null: return
	var btns: Array[Dictionary] = []
	if sv.car_seat == CoreState.CarSeat.NONE:
		btns.append({"label": "上車 (1 AP)", "fn": func() -> void: submit_command({"type": "CAR_ENTER", "car_id": car_id})})
		btns.append({"label": "搜車 (1 AP)", "fn": func() -> void: submit_command({"type": "SEARCH", "car_id": car_id})})
	else:
		btns.append({"label": "駕駛 (選街道)", "fn": func() -> void: interaction_mode = "drive"; _hide_context_menu(); refresh_all()})
		btns.append({"label": "換位 (1 AP)", "fn": func() -> void: submit_command({"type": "CAR_CHANGE_SEAT"})})
		btns.append({"label": "落車 (1 AP)", "fn": func() -> void: submit_command({"type": "CAR_EXIT"})})
	_open_context_menu("車輛操作", btns)


func _on_spawn_clicked(spawn_id: String) -> void:
	submit_command({"type": "NEUTRALIZE_SPAWN", "spawn_id": spawn_id})


func _on_survivor_clicked(_sid: String) -> void:
	var sv: CoreState.SurvivorState = engine.state.survivors.get(engine.state.active_survivor_id, null)
	if sv == null: return
	var btns: Array[Dictionary] = [
		{"label": "攻擊", "fn": func() -> void: interaction_mode = "attack"; _hide_context_menu(); refresh_all()},
		{"label": "搜索", "fn": func() -> void: submit_command({"type": "SEARCH"})},
		{"label": "重整 / 交換", "fn": func() -> void: _hide_context_menu(); modal_inv_dmg.show_inventory_modal(engine.state, engine.loader, sv)},
		{"label": "裝彈 (1 AP)", "fn": func() -> void: submit_command({"type": "RELOAD"})},
		{"label": "製造噪音 (1 AP)", "fn": func() -> void: submit_command({"type": "MAKE_NOISE"})},
		{"label": "結束本角行動", "fn": func() -> void: submit_command({"type": "PASS"})},
	]
	_open_context_menu("角色行動 — %s" % sv.survivor_id.to_upper(), btns)


func _on_inv_command(cmd: Dictionary) -> void:
	submit_command(cmd)
	var sv: CoreState.SurvivorState = engine.state.survivors.get(engine.state.active_survivor_id, null)
	if sv != null and modal_inv_dmg.is_modal_open():
		modal_inv_dmg.show_inventory_modal(engine.state, engine.loader, sv)


func _sync_pending_prompt_modal() -> void:
	var pr: CoreState.PendingPrompt = engine.state.pending_prompt
	if pr == null: return
	match pr.prompt_type:
		"REROLL_OFFER", "DAMAGE_ALLOCATION":
			modal_combat.show_dice_modal("戰鬥判定", pr.payload.get("rolls", []), int(pr.payload.get("accuracy", 4)), int(pr.payload.get("damage", 1)), [], pr)
		"LEVEL_UP_SKILL":
			modal_combat.show_level_up_modal(pr)
		"WOUND_DISCARD":
			modal_inv_dmg.show_wound_discard_modal(engine.state, engine.loader, pr)
		"ZOMBIE_DAMAGE_TARGET":
			modal_inv_dmg.show_zombie_damage_target_modal(engine.state, pr)


func _open_context_menu(title: String, btns: Array[Dictionary]) -> void:
	for ch: Node in _context_box.get_children(): ch.queue_free()
	_context_box.add_child(_make_label(title, 18, Color(1.0, 0.90, 0.55)))
	for binfo: Dictionary in btns:
		var b: Button = _make_button(String(binfo["label"]), 18)
		b.pressed.connect(binfo["fn"] as Callable)
		_context_box.add_child(b)
	var cancel: Button = _make_button("取消", 16)
	cancel.pressed.connect(_hide_context_menu)
	_context_box.add_child(cancel)
	_context_popup.visible = true


func _hide_context_menu() -> void:
	if _context_popup != null: _context_popup.visible = false


func _on_tour_step(entry: Dictionary) -> void:
	var zid: String = String(entry.get("zone_id", ""))
	var cid: int = int(entry.get("card_id", 0))
	modal_combat.show_spawn_tour_banner("刷怪導覽 | 區域 %s | 卡 #%d" % [zid, cid])


func _on_tour_finished() -> void:
	modal_combat.hide_spawn_tour_banner()


func _refresh_debug_log() -> void:
	var lines: Array[String] = []
	var start: int = maxi(0, engine.event_log.size() - 5)
	for i: int in range(start, engine.event_log.size()):
		lines.append(str(engine.event_log[i]))
	_log_label.text = "\n".join(lines)


func _show_toast(msg: String) -> void:
	if _toast_label != null: _toast_label.text = msg


func _make_label(txt: String, fsize: int, col: Color) -> Label:
	var l: Label = Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", maxi(AssetResolver.MIN_FONT_SIZE, fsize))
	l.add_theme_color_override("font_color", col)
	return l


func _make_button(txt: String, fsize: int) -> Button:
	var b: Button = Button.new()
	b.text = txt
	b.add_theme_font_size_override("font_size", maxi(AssetResolver.MIN_FONT_SIZE, fsize))
	return b
