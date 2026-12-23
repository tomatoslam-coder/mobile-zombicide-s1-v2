class_name HudController
extends Control

## Thin-layer landscape (1280x720) HUD controller (M4.1).
## Read-only view of engine.state; ALL mutations go strictly through
## engine.dispatch() and engine.respond_prompt(). Zero Emoji; enlarged mobile fonts.

var engine: EngineLoop = null
var board_view: BoardView3D = null
var piece_renderer: PieceRenderer3D = null
var modal_combat: ModalCombatCards = null
var modal_inv_dmg: ModalInventoryDamage = null

var interaction_mode: String = "move" # "move" | "attack" | "drive"
var last_attack_highlights: Dictionary = {}
var _top_bar: Panel = null
var _phase_label: Label = null
var _progress_label: Label = null
var _portrait_row: HBoxContainer = null
var _fast_btn: Button = null
var _debug_panel: PanelContainer = null
var _log_label: Label = null
var _sidebar_box: VBoxContainer = null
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
	modal_combat.modal_closed.connect(_on_any_modal_closed)

	modal_inv_dmg = ModalInventoryDamage.new()
	modal_inv_dmg.name = "ModalInventoryDamage"
	add_child(modal_inv_dmg)
	modal_inv_dmg.prompt_responded.connect(submit_prompt)
	modal_inv_dmg.command_requested.connect(_on_inv_command)
	modal_inv_dmg.modal_closed.connect(_on_any_modal_closed)


func load_mission(mission_id: String, survivor_ids: Array[String] = [], rng_seed: int = 2026) -> void:
	var loader: DataLoader = DataLoader.new("res://data")
	loader.load_all(mission_id)
	engine = EngineLoop.new(loader)
	var svs: Array[String] = []
	if not survivor_ids.is_empty(): svs = survivor_ids
	elif mission_id == "09": svs = ["wanda"]
	else: svs = ["wanda", "doug", "amy", "phil"]
	engine.setup_mission(mission_id, svs, rng_seed)
	interaction_mode = "move"
	if modal_combat != null: modal_combat.close_modal()
	if modal_inv_dmg != null: modal_inv_dmg.close_modal()
	if board_view != null: board_view.rebuild_board(engine.state)
	refresh_all()


func submit_command(cmd: Dictionary) -> Dictionary:
	if engine == null: return {"ok": false, "error": "NO_ENGINE"}
	_hide_context_menu()
	var prev_log_n: int = engine.event_log.size()
	var res: Dictionary = engine.dispatch(cmd)
	if not bool(res.get("ok", false)):
		_show_toast("無法執行: %s" % String(res.get("error", "UNKNOWN")))
		refresh_all()
		return res

	var ctype: String = String(cmd.get("type", ""))
	if ctype in ["MELEE_ATTACK", "RANGED_ATTACK"]:
		var acc: int = int(res.get("accuracy", 4))
		var dmg: int = int(res.get("damage", 1))
		if engine.state.pending_prompt != null and engine.state.pending_prompt.prompt_type == "REROLL_OFFER":
			acc = int(engine.state.pending_prompt.payload.get("accuracy", acc))
			dmg = int(engine.state.pending_prompt.payload.get("damage", dmg))
		var outcomes: Array[String] = []
		for k_v: Variant in res.get("killed", []):
			outcomes.append("擊殺 %s" % AssetResolver.zombie_display_name(String(k_v).split("_")[0]))
		for w_v: Variant in res.get("wounded_survivors", []):
			outcomes.append("誤傷 %s" % String(w_v).to_upper())
		var title: String = "Molotov 燃燒彈殲滅" if bool(res.get("molotov", false)) else ("近戰攻擊" if ctype == "MELEE_ATTACK" else "遠程射擊")
		modal_combat.show_dice_modal(title, res.get("rolls", []), acc, dmg, outcomes, engine.state.pending_prompt)
	elif ctype == "SEARCH":
		var sv: CoreState.SurvivorState = engine.state.survivors.get(engine.state.active_survivor_id, null)
		if sv != null:
			modal_combat.show_draw_cards_modal(engine.state, engine.loader, sv, res.get("drawn", []), int(res.get("aaahh_triggered", 0)), engine.state.pending_prompt)
	elif engine.state.pending_prompt != null:
		_sync_pending_prompt_modal()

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
	if engine == null: return {"ok": false, "error": "NO_ENGINE"}
	var res: Dictionary = engine.respond_prompt(prompt_id, choice)
	if not bool(res.get("ok", false)):
		_show_toast("回應無效: %s" % String(res.get("error", "")))
		return res
	if engine.state.pending_prompt != null:
		_sync_pending_prompt_modal()
	else:
		modal_combat.close_modal()
		modal_inv_dmg.close_modal()
		if board_view != null: board_view.block_input_for_frames(2)
	refresh_all()
	return res


func refresh_all() -> void:
	if engine == null or engine.state == null: return
	var st: CoreState.GameState = engine.state
	_refresh_top_bar(st)
	_refresh_sidebar(st)
	if board_view != null:
		board_view.refresh_tokens(st)
		_refresh_board_highlights(st)
		_sync_board_input_lock()
	if piece_renderer != null:
		piece_renderer.sync_pieces(st)
	if _debug_panel != null and _debug_panel.visible:
		_refresh_debug_log()


func is_context_menu_open() -> bool:
	return modal_combat != null and modal_combat.is_modal_open()


func trigger_sidebar_name_menu() -> void:
	if engine != null: _on_survivor_clicked(engine.state.active_survivor_id)


func _build_hud_layout() -> void:
	_top_bar = Panel.new()
	_top_bar.name = "TopBar"
	_top_bar.anchor_left = 0.0; _top_bar.anchor_right = 0.705
	_top_bar.anchor_top = 0.0; _top_bar.anchor_bottom = 0.0
	_top_bar.offset_left = 8; _top_bar.offset_top = 4; _top_bar.offset_right = -4; _top_bar.offset_bottom = 64
	_top_bar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_top_bar.clip_contents = true
	_top_bar.add_theme_stylebox_override("panel", AssetResolver.make_card_style(Color(0.10, 0.12, 0.16, 0.95), Color(0.36, 0.44, 0.56, 1.0)))
	add_child(_top_bar)

	var tb_row: HBoxContainer = HBoxContainer.new()
	tb_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tb_row.offset_left = 8; tb_row.offset_right = -8; tb_row.offset_top = 0; tb_row.offset_bottom = 0
	tb_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	tb_row.add_theme_constant_override("separation", 6)
	_top_bar.add_child(tb_row)
	_phase_label = AssetResolver.make_label("第 1 回合 | 玩家階段", 20, Color(0.96, 0.98, 1.0))
	_phase_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_phase_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tb_row.add_child(_phase_label)
	_progress_label = AssetResolver.make_label("X: 0/1", 20, Color(1.0, 0.88, 0.45))
	_progress_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_progress_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	tb_row.add_child(_progress_label)
	_portrait_row = HBoxContainer.new()
	_portrait_row.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_portrait_row.add_theme_constant_override("separation", 4)
	tb_row.add_child(_portrait_row)

	_fast_btn = AssetResolver.make_button("[快進 >>]", 20)
	_fast_btn.toggle_mode = true
	_fast_btn.toggled.connect(func(on: bool) -> void:
		if piece_renderer != null:
			piece_renderer.fast_forward = on
			if on: piece_renderer.skip_tour()
	)
	tb_row.add_child(_fast_btn)
	var dbg_btn: Button = AssetResolver.make_button("[測試]", 20)
	dbg_btn.pressed.connect(func() -> void:
		_debug_panel.visible = not _debug_panel.visible
		if _debug_panel.visible: _refresh_debug_log()
		_sync_board_input_lock()
	)
	tb_row.add_child(dbg_btn)

	var side_panel: PanelContainer = PanelContainer.new()
	side_panel.name = "RightSidebar"
	side_panel.anchor_left = 0.71; side_panel.anchor_right = 1.0
	side_panel.anchor_top = 0.0; side_panel.anchor_bottom = 1.0
	side_panel.offset_left = 0; side_panel.offset_top = 8; side_panel.offset_right = -8; side_panel.offset_bottom = -8
	add_child(side_panel)

	var side_scroll: ScrollContainer = ScrollContainer.new()
	side_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_panel.add_child(side_scroll)
	_sidebar_box = VBoxContainer.new()
	_sidebar_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sidebar_box.add_theme_constant_override("separation", 8)
	side_scroll.add_child(_sidebar_box)

	_debug_panel = PanelContainer.new()
	_debug_panel.name = "DebugDrawer"
	_debug_panel.visible = false
	_debug_panel.anchor_left = 0.0; _debug_panel.anchor_right = 0.56
	_debug_panel.anchor_top = 0.0; _debug_panel.anchor_bottom = 0.0
	_debug_panel.offset_left = 8; _debug_panel.offset_top = 78; _debug_panel.offset_right = 0; _debug_panel.offset_bottom = 360
	add_child(_debug_panel)
	_build_debug_drawer()

	_toast_label = AssetResolver.make_label("", 24, Color(1.0, 0.88, 0.45))
	_toast_label.anchor_left = 0.02; _toast_label.anchor_right = 0.69
	_toast_label.anchor_top = 0.90; _toast_label.anchor_bottom = 0.98
	add_child(_toast_label)


func _build_debug_drawer() -> void:
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_debug_panel.add_child(vb)
	vb.add_child(AssetResolver.make_label("測試抽屜 — 切換關卡 M00-M10", 24, Color(0.86, 0.94, 1.0)))
	var mgrid: GridContainer = GridContainer.new()
	mgrid.columns = 6
	for m_i: int in range(11):
		var mid: String = "%02d" % m_i
		var mb: Button = AssetResolver.make_button("M%s" % mid, 22)
		mb.pressed.connect(func() -> void: load_mission(mid))
		mgrid.add_child(mb)
	vb.add_child(mgrid)
	var xp_btn: Button = AssetResolver.make_button("測試升級 (+19 XP)", 22)
	xp_btn.pressed.connect(func() -> void:
		if engine != null and engine.state.survivors.has(engine.state.active_survivor_id):
			Combat.award_xp(engine.state, engine.loader, engine.state.survivors[engine.state.active_survivor_id], 19, engine)
			_sync_pending_prompt_modal()
			refresh_all()
	)
	vb.add_child(xp_btn)
	_log_label = AssetResolver.make_label("", 20, Color(0.84, 0.88, 0.92))
	vb.add_child(_log_label)


func _refresh_top_bar(st: CoreState.GameState) -> void:
	var p_txt: String = "第 %d 回合 | 玩家階段" % st.turn_number
	if st.game_result == CoreState.GameResult.VICTORY: p_txt = "任務勝利"
	elif st.game_result == CoreState.GameResult.DEFEAT: p_txt = "任務失敗"
	elif st.current_phase != CoreState.Phase.PLAYERS_PHASE: p_txt = "第 %d 回合 | 喪屍階段" % st.turn_number
	_phase_label.text = p_txt

	var taken: int = 0
	for ob: CoreState.ObjectiveState in st.objective_tokens:
		if ob.taken: taken += 1
	var prog: String = "M%s" % st.mission_id
	if not st.objective_tokens.is_empty(): prog += " X:%d/%d" % [taken, st.objective_tokens.size()]
	if st.mission_id == "06": prog += " 物資:%d/6" % int(st.mission_counters.get("evacuated_supplies", 0))
	if st.mission_id == "07": prog += " 逃逸:%d/4" % int(st.mission_counters.get("zombies_escaped", 0))
	_progress_label.text = prog

	for ch: Node in _portrait_row.get_children(): ch.queue_free()
	for sid_v: Variant in st.survivors.keys():
		var sid: String = String(sid_v)
		var sv: CoreState.SurvivorState = st.survivors[sid]
		var tag: String = sid.substr(0, 3).to_upper()
		if sv.status == CoreState.SurvivorStatus.ELIMINATED: tag += "[亡]"
		elif sv.status == CoreState.SurvivorStatus.EXITED_BOARD: tag += "[撤]"
		elif sv.activated_this_turn: tag += "[完]"
		else: tag += "(%d)" % sv.ap_remaining
		var pb: Button = AssetResolver.make_button(tag, 20)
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
		_sidebar_box.add_child(AssetResolver.make_label("無啟用中倖存者", 26, Color(0.8, 0.8, 0.8)))
		return

	var name_btn: Button = AssetResolver.make_button("%s [選單]" % sv.survivor_id.to_upper(), 32)
	name_btn.pressed.connect(func() -> void: _on_survivor_clicked(sv.survivor_id))
	_sidebar_box.add_child(name_btn)

	var tier: int = Combat.tier_for_xp(engine.loader, sv.xp)
	_sidebar_box.add_child(AssetResolver.make_label("%s | XP:%d | 傷口:%d/2" % [AssetResolver.danger_label(tier), sv.xp, sv.wounds], 24, AssetResolver.danger_color(tier)))
	_sidebar_box.add_child(AssetResolver.make_label("AP: %s(%d)" % ["O ".repeat(maxi(0, sv.ap_remaining)), sv.ap_remaining], 26, Color(0.55, 0.96, 0.66)))

	var badges: Array[String] = []
	if int(sv.free_actions_remaining.get("move", 0)) > 0: badges.append("[免移x%d]" % int(sv.free_actions_remaining["move"]))
	if int(sv.free_actions_remaining.get("search", 0)) > 0: badges.append("[免搜x%d]" % int(sv.free_actions_remaining["search"]))
	if int(sv.free_actions_remaining.get("combat", 0)) > 0: badges.append("[免戰x%d]" % int(sv.free_actions_remaining["combat"]))
	if sv.born_leader_pending_action > 0: badges.append("[+1贈送x%d]" % sv.born_leader_pending_action)
	if not badges.is_empty(): _sidebar_box.add_child(AssetResolver.make_label(" ".join(badges), 22, Color(1.0, 0.86, 0.32)))

	_sidebar_box.add_child(AssetResolver.make_label("手槽 (2 格)", 24, Color(0.82, 0.92, 1.0)))
	var h0: CoreState.EquipmentInstance = sv.hand_slots[0]
	var h1: CoreState.EquipmentInstance = sv.hand_slots[1]
	if h0 != null and h1 != null and h0.card_id == h1.card_id and Skills.has_dual_for_weapon(sv, engine.loader, h0.card_id):
		_sidebar_box.add_child(AssetResolver.make_label("[DUAL x2骰]", 24, Color(1.0, 0.86, 0.25)))
	for i: int in range(sv.hand_slots.size()): _sidebar_box.add_child(AssetResolver.make_slot_panel(sv.hand_slots[i], "手%d" % (i + 1), engine.loader))

	_sidebar_box.add_child(AssetResolver.make_label("背包 (%d 格)" % sv.reserve_slots.size(), 24, Color(0.82, 0.92, 1.0)))
	for i: int in range(sv.reserve_slots.size()): _sidebar_box.add_child(AssetResolver.make_slot_panel(sv.reserve_slots[i], "背%d" % (i + 1), engine.loader))

	_sidebar_box.add_child(AssetResolver.make_label("已解鎖技能", 24, Color(0.82, 0.92, 1.0)))
	for sk: String in sv.unlocked_skills:
		var sb: Button = AssetResolver.make_button(sk.replace("_", " "), 22)
		sb.pressed.connect(func() -> void: _show_toast("%s: %s" % [sk, AssetResolver.skill_description(sk)]))
		_sidebar_box.add_child(sb)


func _refresh_board_highlights(st: CoreState.GameState) -> void:
	var sv: CoreState.SurvivorState = st.survivors.get(st.active_survivor_id, null)
	last_attack_highlights.clear()
	if sv == null or sv.status != CoreState.SurvivorStatus.ALIVE or st.pending_prompt != null:
		board_view.set_highlights({}, "move")
		return
	var hl: Dictionary = {}
	if interaction_mode == "move" and sv.car_seat == CoreState.CarSeat.NONE and sv.ap_remaining > 0:
		var cost: int = 1 + (0 if "slippery" in sv.unlocked_skills else Actions._zombies_in_zone(st, sv.zone_id))
		if sv.ap_remaining >= cost and st.zones.has(sv.zone_id):
			for e: CoreState.ZoneEdge in (st.zones[sv.zone_id] as CoreState.ZoneState).edges:
				if Topology.can_walk(st, sv.zone_id, e.target_zone_id): hl[e.target_zone_id] = "%d AP" % cost
	elif interaction_mode == "attack":
		for zid_v: Variant in st.zones.keys():
			var zid: String = String(zid_v)
			var los: Dictionary = Topology.check_los(st, sv.zone_id, zid)
			if not bool(los["visible"]): continue
			var dist: int = int(los["distance"])
			if not AssetResolver.weapon_attack_options(sv, engine.loader, dist).is_empty():
				hl[zid] = "近戰" if dist == 0 else "射距 %d" % dist
		last_attack_highlights = hl.duplicate()
	elif interaction_mode == "drive" and sv.car_seat == CoreState.CarSeat.DRIVER:
		for e: CoreState.ZoneEdge in (st.zones[sv.zone_id] as CoreState.ZoneState).edges:
			if Topology.can_drive(st, sv.zone_id, e.target_zone_id): hl[e.target_zone_id] = "駕駛 1AP"
	board_view.set_highlights(hl, interaction_mode)


func _on_zone_clicked(zid: String) -> void:
	if engine == null or engine.state.pending_prompt != null or is_context_menu_open(): return
	var sv: CoreState.SurvivorState = engine.state.survivors.get(engine.state.active_survivor_id, null)
	if sv == null: return
	if interaction_mode == "move":
		if zid == sv.zone_id:
			_on_survivor_clicked(sv.survivor_id)
			return
		submit_command({"type": "MOVE", "target_zone": zid})
	elif interaction_mode == "attack":
		_handle_attack_target_click(sv, zid)
	elif interaction_mode == "drive":
		submit_command({"type": "CAR_DRIVE", "path": [zid]})


func _handle_attack_target_click(sv: CoreState.SurvivorState, zid: String) -> void:
	var los: Dictionary = Topology.check_los(engine.state, sv.zone_id, zid)
	if not bool(los["visible"]): _show_toast("無視野無法攻擊"); return
	var opts: Array[Dictionary] = AssetResolver.weapon_attack_options(sv, engine.loader, int(los["distance"]))
	if opts.is_empty(): _show_toast("超出武器射程"); return
	if opts.size() >= 2:
		var btns: Array[Dictionary] = []
		for o: Dictionary in opts:
			var cmd_t: String = "MELEE_ATTACK" if String(o["mode"]) == "melee" else "RANGED_ATTACK"
			var lbl: String = "%s (%s | 骰%s %s+ 傷%s)" % [String(o["name"]), "近戰" if cmd_t == "MELEE_ATTACK" else "遠程", str(o["dice"]), str(o["accuracy"]), str(o["damage"])]
			btns.append({"label": lbl, "fn": func() -> void: _dispatch_weapon_attack(sv, zid, cmd_t, o)})
		_open_context_menu("選擇攻擊武器", btns)
	else:
		var o: Dictionary = opts[0]
		_dispatch_weapon_attack(sv, zid, "MELEE_ATTACK" if String(o["mode"]) == "melee" else "RANGED_ATTACK", o)


func _dispatch_weapon_attack(sv: CoreState.SurvivorState, zid: String, cmd_t: String, opt: Dictionary) -> void:
	var is_sniper: bool = bool(opt.get("free_target", false)) or ("sniper" in sv.unlocked_skills)
	if cmd_t == "RANGED_ATTACK" and is_sniper:
		var z_here: Array[CoreState.ZombieState] = []
		for z: CoreState.ZombieState in engine.state.active_zombies:
			if z.zone_id == zid: z_here.append(z)
		if z_here.size() >= 2:
			var btns: Array[Dictionary] = []
			for z: CoreState.ZombieState in z_here:
				btns.append({"label": "狙擊 %s (%s)" % [AssetResolver.zombie_display_name(z.zombie_type), z.zombie_id], "fn": func() -> void:
					submit_command({"type": cmd_t, "target_zone": zid, "weapon_id": String(opt["weapon_id"]), "hand_index": int(opt["hand_index"]), "target_order": [z.zombie_id]})
				})
			_open_context_menu("狙擊指定目標", btns)
			return
	submit_command({"type": cmd_t, "target_zone": zid, "weapon_id": String(opt["weapon_id"]), "hand_index": int(opt["hand_index"])})


func _on_door_clicked(door_id: String) -> void:
	var d: CoreState.DoorState = engine.state.doors.get(door_id, null)
	var sv: CoreState.SurvivorState = engine.state.survivors.get(engine.state.active_survivor_id, null)
	if d == null or sv == null: return
	if d.state == CoreState.DoorStatus.LOCKED:
		var openers: Array[Dictionary] = AssetResolver.door_opener_options(sv, engine.loader)
		if openers.size() >= 2:
			var btns: Array[Dictionary] = []
			for op: Dictionary in openers:
				var tag: String = "有聲+1噪音" if bool(op["noisy"]) else "靜音"
				btns.append({"label": "用 %s 開門 (%s)" % [String(op["name"]), tag], "fn": func() -> void: submit_command({"type": "OPEN_DOOR", "door_id": door_id, "weapon_id": String(op["weapon_id"])})})
			_open_context_menu("選擇開門武器", btns)
		else:
			submit_command({"type": "OPEN_DOOR", "door_id": door_id})
	elif "lock_it_down" in sv.unlocked_skills:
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
	if engine.state.mission_id == "06":
		for inst: CoreState.EquipmentInstance in sv.hand_slots + sv.reserve_slots:
			if inst != null and inst.card_id in ["canned_food", "rice", "water"]:
				btns.append({"label": "裝載物資 %s (1 AP)" % inst.card_id, "fn": func() -> void: submit_command({"type": "CAR_LOAD_SUPPLY", "car_id": car_id, "instance_id": inst.instance_id})})
				break
		btns.append({"label": "卸下物資 (1 AP)", "fn": func() -> void: submit_command({"type": "CAR_UNLOAD_SUPPLY", "car_id": car_id})})
	_open_context_menu("車輛操作", btns)


func _on_spawn_clicked(spawn_id: String) -> void:
	submit_command({"type": "NEUTRALIZE_SPAWN", "spawn_id": spawn_id})


func _on_survivor_clicked(_sid: String) -> void:
	var sv: CoreState.SurvivorState = engine.state.survivors.get(engine.state.active_survivor_id, null)
	if sv == null: return
	var btns: Array[Dictionary] = [
		{"label": "攻擊", "fn": func() -> void: interaction_mode = "attack"; _hide_context_menu(); refresh_all()},
		{"label": "搜索", "fn": func() -> void: submit_command({"type": "SEARCH"})},
		{"label": "重整 / 交換", "fn": func() -> void: _hide_context_menu(); modal_inv_dmg.show_inventory_modal(engine.state, engine.loader, sv); _sync_board_input_lock()},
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


func _on_any_modal_closed() -> void:
	if board_view != null: board_view.block_input_for_frames(2)
	refresh_all()


func _sync_pending_prompt_modal() -> void:
	var pr: CoreState.PendingPrompt = engine.state.pending_prompt
	if pr == null: return
	match pr.prompt_type:
		"REROLL_OFFER", "DAMAGE_ALLOCATION":
			modal_combat.show_dice_modal("戰鬥判定", pr.payload.get("rolls", []), int(pr.payload.get("accuracy", 4)), int(pr.payload.get("damage", 1)), [], pr)
		"LEVEL_UP_SKILL": modal_combat.show_level_up_modal(pr)
		"WOUND_DISCARD": modal_inv_dmg.show_wound_discard_modal(engine.state, engine.loader, pr)
		"ZOMBIE_DAMAGE_TARGET": modal_inv_dmg.show_zombie_damage_target_modal(engine.state, pr)
	_sync_board_input_lock()


func _sync_board_input_lock() -> void:
	if board_view == null: return
	board_view.ui_blocked = is_context_menu_open() or (modal_inv_dmg != null and modal_inv_dmg.is_modal_open()) or (_debug_panel != null and _debug_panel.visible)


func _open_context_menu(title: String, btns: Array[Dictionary]) -> void:
	modal_combat.show_context_menu(title, btns)
	_sync_board_input_lock()


func _hide_context_menu() -> void:
	if modal_combat != null: modal_combat.close_modal()
	if board_view != null:
		board_view.block_input_for_frames(2)
		_sync_board_input_lock()


func _on_tour_step(entry: Dictionary) -> void:
	modal_combat.show_spawn_tour_banner("刷怪導覽 | 區域 %s | 卡 #%d" % [String(entry.get("zone_id", "")), int(entry.get("card_id", 0))])


func _on_tour_finished() -> void:
	modal_combat.hide_spawn_tour_banner()


func _refresh_debug_log() -> void:
	var lines: Array[String] = []
	for i: int in range(maxi(0, engine.event_log.size() - 5), engine.event_log.size()): lines.append(str(engine.event_log[i]))
	_log_label.text = "\n".join(lines)


func _show_toast(msg: String) -> void:
	if _toast_label != null: _toast_label.text = msg
