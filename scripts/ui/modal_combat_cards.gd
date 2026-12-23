class_name ModalCombatCards
extends Control

## Centered modal overlays for Dice Resolution (+Reroll/+Damage Allocation),
## Equipment Draw Cards (+Flashlight multi-draw/+Matching Set/+Destiny/+Overflow),
## Spawn Tour Banner, and Level-Up Skill Picker. All fonts >= 16px, zero Emoji.

signal prompt_responded(prompt_id: String, choice: Dictionary)
signal skill_command_requested(cmd: Dictionary)
signal modal_closed()

var _backdrop: PanelContainer = null
var _content_box: VBoxContainer = null
var _spawn_banner: PanelContainer = null
var _spawn_label: Label = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_shell()


func _build_shell() -> void:
	if _backdrop != null:
		return
	_backdrop = PanelContainer.new()
	_backdrop.name = "CenterModal"
	_backdrop.visible = false
	_backdrop.set_anchors_preset(Control.PRESET_CENTER)
	_backdrop.custom_minimum_size = Vector2(640, 260)
	_backdrop.offset_left = -320
	_backdrop.offset_right = 320
	_backdrop.offset_top = -180
	_backdrop.offset_bottom = 180
	_backdrop.add_theme_stylebox_override("panel", AssetResolver.make_card_style(Color(0.08, 0.10, 0.14, 0.96), Color(0.55, 0.70, 0.90)))
	add_child(_backdrop)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_backdrop.add_child(scroll)

	_content_box = VBoxContainer.new()
	_content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_content_box)

	_spawn_banner = PanelContainer.new()
	_spawn_banner.name = "SpawnTourBanner"
	_spawn_banner.visible = false
	_spawn_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_spawn_banner.offset_left = -240
	_spawn_banner.offset_right = 240
	_spawn_banner.offset_top = 66
	_spawn_banner.offset_bottom = 132
	_spawn_banner.add_theme_stylebox_override("panel", AssetResolver.make_card_style(Color(0.45, 0.10, 0.12, 0.95), Color(0.95, 0.40, 0.35)))
	add_child(_spawn_banner)

	_spawn_label = _make_label("", 22, Color(1.0, 0.96, 0.92))
	_spawn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spawn_banner.add_child(_spawn_label)


func show_dice_modal(title: String, rolls: Array, accuracy: int, damage: int, outcomes: Array[String], prompt: CoreState.PendingPrompt) -> void:
	_open_modal()
	_content_box.add_child(_make_label(title, 24, Color(1.0, 0.92, 0.65)))

	var dice_row: HBoxContainer = HBoxContainer.new()
	dice_row.add_theme_constant_override("separation", 10)
	_content_box.add_child(dice_row)

	for i: int in range(rolls.size()):
		var rv: int = int(rolls[i])
		var hit: bool = rv >= accuracy
		var card: PanelContainer = PanelContainer.new()
		card.custom_minimum_size = Vector2(110, 96)
		card.add_theme_stylebox_override("panel", AssetResolver.make_card_style(
			Color(0.14, 0.34, 0.20) if hit else Color(0.28, 0.14, 0.16),
			Color(0.88, 0.78, 0.25) if hit else Color(0.65, 0.32, 0.34)
		))
		var vb: VBoxContainer = VBoxContainer.new()
		vb.add_child(_make_label(str(rv), 28, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
		var out_txt: String = outcomes[i] if i < outcomes.size() else ("命中 (%d傷)" % damage if hit else "MISS")
		vb.add_child(_make_label(out_txt, 16, Color(0.94, 0.96, 0.98), HORIZONTAL_ALIGNMENT_CENTER))
		card.add_child(vb)
		dice_row.add_child(card)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	_content_box.add_child(btn_row)

	if prompt != null and prompt.prompt_type == "REROLL_OFFER":
		var left: int = int(prompt.payload.get("rerolls_left", 1))
		var r_btn: Button = _make_button("重擲 (彈藥重擲 / 餘 %d 次)" % left, 20)
		r_btn.pressed.connect(func() -> void: prompt_responded.emit(prompt.prompt_id, {"action": "REROLL"}))
		btn_row.add_child(r_btn)
		var k_btn: Button = _make_button("確認結算", 20)
		k_btn.pressed.connect(func() -> void: prompt_responded.emit(prompt.prompt_id, {"action": "KEEP"}))
		btn_row.add_child(k_btn)
	elif prompt != null and prompt.prompt_type == "DAMAGE_ALLOCATION":
		_content_box.add_child(_make_label("請點選本優先層目標分配命中:", 18, Color(0.95, 0.85, 0.55)))
		for opt_v: Variant in prompt.options:
			var oid: String = String(opt_v)
			var t_btn: Button = _make_button("分配命中 -> %s" % oid, 18)
			t_btn.pressed.connect(func() -> void: prompt_responded.emit(prompt.prompt_id, {"target_id": oid}))
			btn_row.add_child(t_btn)
	else:
		var ok_btn: Button = _make_button("確認", 20)
		ok_btn.pressed.connect(close_modal)
		btn_row.add_child(ok_btn)


func show_draw_cards_modal(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, drawn_ids: Array, aaahh_cnt: int, overflow_prompt: CoreState.PendingPrompt) -> void:
	_open_modal()
	_content_box.add_child(_make_label("搜索結果 (抽卡 %d 張)" % (drawn_ids.size() + aaahh_cnt), 24, Color(0.75, 0.92, 1.0)))

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_content_box.add_child(row)

	for cid_v: Variant in drawn_ids:
		var cid: String = String(cid_v)
		var cdef: Dictionary = loader.get_equipment_def(cid)
		row.add_child(_make_equipment_card_box(cid, cdef))
		if "matching_set" in sv.unlocked_skills and Skills.has_dual_for_weapon(sv, loader, cid):
			var ms_btn: Button = _make_button("Matching Set! 檢索第 2 把 %s" % String(cdef.get("name", cid)), 18)
			ms_btn.pressed.connect(func() -> void: skill_command_requested.emit({"type": "SKILL_MATCHING_SET", "survivor_id": sv.survivor_id, "card_id": cid}))
			_content_box.add_child(ms_btn)

	if aaahh_cnt > 0:
		_content_box.add_child(_make_label("翻出 Aaahh!! x%d (生成行屍)" % aaahh_cnt, 20, Color(1.0, 0.45, 0.42)))
		if "destiny" in sv.unlocked_skills and not sv.once_per_turn_skills_used.has("destiny"):
			var d_btn: Button = _make_button("Destiny 棄掉重抽 (取消 Aaahh!!)", 18)
			d_btn.pressed.connect(func() -> void: skill_command_requested.emit({"type": "SKILL_DESTINY_CANCEL_AAAHH", "survivor_id": sv.survivor_id}))
			_content_box.add_child(d_btn)

	if overflow_prompt != null and overflow_prompt.prompt_type == "WOUND_DISCARD":
		_content_box.add_child(_make_label("背包已滿，請點選 1 張裝備棄置:", 18, Color(1.0, 0.80, 0.40)))
		var drow: HBoxContainer = HBoxContainer.new()
		drow.add_theme_constant_override("separation", 8)
		_content_box.add_child(drow)
		for opt_v: Variant in overflow_prompt.options:
			var iid: String = String(opt_v)
			var db: Button = _make_button("棄置 %s" % iid, 18)
			db.pressed.connect(func() -> void: prompt_responded.emit(overflow_prompt.prompt_id, {"instance_id": iid}))
			drow.add_child(db)
	else:
		var ok_btn: Button = _make_button("收下", 20)
		ok_btn.pressed.connect(close_modal)
		_content_box.add_child(ok_btn)


func show_level_up_modal(prompt: CoreState.PendingPrompt) -> void:
	_open_modal()
	var tier_str: String = String(prompt.payload.get("tier", "orange")).to_upper()
	var sid: String = String(prompt.payload.get("survivor_id", ""))
	_content_box.add_child(_make_label("LV UP! %s 升級至 %s 等級" % [sid.to_upper(), tier_str], 26, Color(1.0, 0.84, 0.25)))
	_content_box.add_child(_make_label("請選擇 1 項新技能立即解鎖:", 18, Color(0.92, 0.95, 1.0)))

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_content_box.add_child(row)
	for opt_v: Variant in prompt.options:
		var sk: String = String(opt_v)
		var btn: Button = _make_button("%s\n%s" % [sk.replace("_", " "), AssetResolver.skill_description(sk)], 18)
		btn.custom_minimum_size = Vector2(180, 96)
		btn.pressed.connect(func() -> void: prompt_responded.emit(prompt.prompt_id, {"skill_id": sk}))
		row.add_child(btn)


func show_spawn_tour_banner(text: String) -> void:
	_build_shell()
	_spawn_label.text = text
	_spawn_banner.visible = true


func hide_spawn_tour_banner() -> void:
	if _spawn_banner != null:
		_spawn_banner.visible = false


func close_modal() -> void:
	if _backdrop != null:
		_backdrop.visible = false
	modal_closed.emit()


func is_modal_open() -> bool:
	return _backdrop != null and _backdrop.visible


func _open_modal() -> void:
	_build_shell()
	for ch: Node in _content_box.get_children():
		ch.queue_free()
	_backdrop.visible = true


func _make_equipment_card_box(cid: String, cdef: Dictionary) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	pc.custom_minimum_size = Vector2(170, 120)
	pc.add_theme_stylebox_override("panel", AssetResolver.make_card_style(Color(0.14, 0.19, 0.27), Color(0.55, 0.72, 0.92)))
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_child(_make_label(String(cdef.get("name", cid)), 20, Color(1.0, 0.96, 0.80)))
	var profs: Array = cdef.get("profiles", [])
	if not profs.is_empty():
		var p: Dictionary = profs[0]
		vb.add_child(_make_label("射程 %s-%s | 骰 %s | %s+ | 傷 %s" % [
			str(p.get("range_min", 0)), str(p.get("range_max", 0)),
			str(p.get("dice", "-")), str(p.get("accuracy", "-")), str(p.get("damage", "-"))
		], 16, Color(0.88, 0.92, 0.98)))
	else:
		vb.add_child(_make_label(String(cdef.get("category", "item")).to_upper(), 16, Color(0.80, 0.88, 0.95)))
	pc.add_child(vb)
	return pc


func _make_label(txt: String, fsize: int, col: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l: Label = Label.new()
	l.text = txt
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", maxi(AssetResolver.MIN_FONT_SIZE, fsize))
	l.add_theme_color_override("font_color", col)
	return l


func _make_button(txt: String, fsize: int) -> Button:
	var b: Button = Button.new()
	b.text = txt
	b.add_theme_font_size_override("font_size", maxi(AssetResolver.MIN_FONT_SIZE, fsize))
	return b
