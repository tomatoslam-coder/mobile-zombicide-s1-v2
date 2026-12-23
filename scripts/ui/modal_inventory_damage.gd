class_name ModalInventoryDamage
extends Control

## Tactical RPG Wound/Damage Allocation & Discard Window + Reorganize/Trade/Craft Window.
## Full-screen MOUSE_FILTER_STOP dim backdrop prevents click-through to 3D board.
## Enlarged mobile fonts (22-34px), zero Emoji.

signal prompt_responded(prompt_id: String, choice: Dictionary)
signal command_requested(cmd: Dictionary)
signal modal_closed()

var _dim: ColorRect = null
var _panel: PanelContainer = null
var _box: VBoxContainer = null
var _partner_id: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_shell()


func _build_shell() -> void:
	if _panel != null:
		return
	_dim = ColorRect.new()
	_dim.name = "InvModalDim"
	_dim.visible = false
	_dim.color = Color(0.0, 0.0, 0.0, 0.58)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)

	_panel = PanelContainer.new()
	_panel.name = "InvDamageModal"
	_panel.visible = false
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(820, 480)
	_panel.offset_left = -410
	_panel.offset_right = 410
	_panel.offset_top = -240
	_panel.offset_bottom = 240
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", AssetResolver.make_card_style(Color(0.08, 0.10, 0.14, 0.98), Color(0.80, 0.58, 0.30)))
	add_child(_panel)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_child(scroll)

	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 12)
	scroll.add_child(_box)


func show_wound_discard_modal(state: CoreState.GameState, loader: DataLoader, prompt: CoreState.PendingPrompt, tough_negated: bool = false) -> void:
	_open()
	var sid: String = String(prompt.payload.get("survivor_id", ""))
	var reason: String = String(prompt.payload.get("reason", "zombie_attack"))
	_box.add_child(_make_label("受傷與裝備棄置 — %s" % sid.to_upper(), 32, Color(1.0, 0.55, 0.45)))

	var cols: HBoxContainer = HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	_box.add_child(cols)

	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if tough_negated:
		left.add_child(_make_label("[Tough 已抵銷 1 傷]", 26, Color(1.0, 0.86, 0.26)))
	elif reason == "zombie_attack":
		left.add_child(_make_label("來源: 喪屍咬傷 (1 傷)", 26, Color(1.0, 0.72, 0.65)))
		left.add_child(_make_label("規則 ADJ-16: 須自選棄置 1 張裝備換入傷口卡", 22, Color(0.90, 0.92, 0.96)))
	else:
		left.add_child(_make_label("來源: 背包超上限 (友軍誤傷免強棄裝備)", 26, Color(1.0, 0.86, 0.55)))
		left.add_child(_make_label("請棄置 1 張裝備以符合背包上限", 22, Color(0.90, 0.92, 0.96)))
	cols.add_child(left)

	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	right.add_child(_make_label("點選要棄置的裝備:", 24, Color(0.96, 0.92, 0.75)))
	for opt_v: Variant in prompt.options:
		var iid: String = String(opt_v)
		var cid: String = iid.split("#")[0]
		var cname: String = String(loader.get_equipment_def(cid).get("name", cid))
		var btn: Button = _make_button("棄置: %s" % cname, 24)
		btn.pressed.connect(func() -> void: prompt_responded.emit(prompt.prompt_id, {"instance_id": iid}))
		right.add_child(btn)
	cols.add_child(right)


func show_zombie_damage_target_modal(state: CoreState.GameState, prompt: CoreState.PendingPrompt) -> void:
	_open()
	var rem: int = int(prompt.payload.get("remaining_attacks", 1))
	_box.add_child(_make_label("戰棋分傷 — 待分配傷害: %d 點" % rem, 32, Color(1.0, 0.45, 0.40)))
	_box.add_child(_make_label("點選同區隊友承受 1 點喪屍傷害 (累計 >= 2 傷即時陣亡):", 22, Color(0.92, 0.94, 0.98)))

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_box.add_child(row)

	for opt_v: Variant in prompt.options:
		var sid: String = String(opt_v)
		var sv: CoreState.SurvivorState = state.survivors.get(sid, null)
		if sv == null:
			continue
		var lethal: bool = (sv.wounds + 1) >= 2
		var tag: String = "\n[致命: 陣亡]" if lethal else "\n受傷後將處理掉裝"
		var btn: Button = _make_button("%s\n傷口 %d/2%s" % [sid.to_upper(), sv.wounds, tag], 24)
		btn.custom_minimum_size = Vector2(210, 120)
		if lethal:
			btn.add_theme_color_override("font_color", Color(1.0, 0.42, 0.40))
		btn.pressed.connect(func() -> void: prompt_responded.emit(prompt.prompt_id, {"survivor_id": sid}))
		row.add_child(btn)


func show_inventory_modal(state: CoreState.GameState, loader: DataLoader, sv: CoreState.SurvivorState, partner_id: String = "") -> void:
	_open()
	_partner_id = partner_id
	_box.add_child(_make_label("重整 / 交易 / 合成 — %s" % sv.survivor_id.to_upper(), 32, Color(0.80, 0.94, 1.0)))

	var allies: Array[CoreState.SurvivorState] = []
	for s_v: Variant in state.survivors.values():
		var other: CoreState.SurvivorState = s_v
		if other.status == CoreState.SurvivorStatus.ALIVE and other.zone_id == sv.zone_id and other.survivor_id != sv.survivor_id:
			allies.append(other)
	if not allies.is_empty():
		var arow: HBoxContainer = HBoxContainer.new()
		arow.add_theme_constant_override("separation", 10)
		arow.add_child(_make_label("同區交換:", 24, Color(0.92, 0.94, 0.98)))
		var solo_btn: Button = _make_button("單人重整", 22)
		solo_btn.pressed.connect(func() -> void: show_inventory_modal(state, loader, sv, ""))
		arow.add_child(solo_btn)
		for al: CoreState.SurvivorState in allies:
			var ab: Button = _make_button("與 %s 交換" % al.survivor_id.to_upper(), 22)
			ab.pressed.connect(func() -> void: show_inventory_modal(state, loader, sv, al.survivor_id))
			arow.add_child(ab)
		_box.add_child(arow)

	var craft_row: HBoxContainer = HBoxContainer.new()
	craft_row.add_theme_constant_override("separation", 12)
	if Actions._find_card_by_id(sv, "rifle", []) != null and Actions._find_card_by_id(sv, "scope", []) != null:
		var sb: Button = _make_button("[合成 Sniper Rifle (0 AP)]", 24)
		sb.add_theme_color_override("font_color", Color(1.0, 0.88, 0.30))
		sb.pressed.connect(func() -> void:
			command_requested.emit({"type": "REORGANIZE_TRADE", "survivor_id": sv.survivor_id, "free_op": true, "craft_recipe_id": "craft_sniper_rifle"})
		)
		craft_row.add_child(sb)
	if Actions._find_card_by_id(sv, "gasoline", []) != null and Actions._find_card_by_id(sv, "glass_bottle", []) != null:
		var mb: Button = _make_button("[合成 Molotov (供應餘 %d/2)]" % state.molotov_supply.size(), 24)
		mb.disabled = state.molotov_supply.is_empty()
		mb.add_theme_color_override("font_color", Color(1.0, 0.82, 0.25))
		mb.pressed.connect(func() -> void:
			command_requested.emit({"type": "SKILL_CRAFT_MOLOTOV", "survivor_id": sv.survivor_id})
		)
		craft_row.add_child(mb)
	if craft_row.get_child_count() > 0:
		_box.add_child(craft_row)

	var cols: HBoxContainer = HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	_box.add_child(cols)
	cols.add_child(_build_survivor_slots_col(sv, loader, true))
	if not _partner_id.is_empty() and state.survivors.has(_partner_id):
		cols.add_child(_build_survivor_slots_col(state.survivors[_partner_id], loader, false))

	var close_btn: Button = _make_button("關閉", 26)
	close_btn.pressed.connect(close_modal)
	_box.add_child(close_btn)


func close_modal() -> void:
	if _dim != null: _dim.visible = false
	if _panel != null: _panel.visible = false
	modal_closed.emit()


func is_modal_open() -> bool:
	return _panel != null and _panel.visible


func _open() -> void:
	_build_shell()
	for ch: Node in _box.get_children():
		ch.queue_free()
	_dim.visible = true
	_panel.visible = true


func _build_survivor_slots_col(sv: CoreState.SurvivorState, loader: DataLoader, is_owner: bool) -> VBoxContainer:
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	col.add_child(_make_label("%s (手槽 2 / 背包 %d)" % [sv.survivor_id.to_upper(), sv.reserve_slots.size()], 24, Color(0.95, 0.96, 1.0)))

	for i: int in range(sv.hand_slots.size()):
		var inst: CoreState.EquipmentInstance = sv.hand_slots[i]
		var b: Button = _make_button("手槽 %d: %s" % [i + 1, _card_label(inst, loader)], 22)
		if inst != null and inst.card_id != "wounded" and not _partner_id.is_empty():
			if is_owner:
				b.pressed.connect(func() -> void: command_requested.emit({"type": "REORGANIZE_TRADE", "trade_partner_id": _partner_id, "give_ids": [inst.instance_id]}))
			else:
				b.pressed.connect(func() -> void: command_requested.emit({"type": "REORGANIZE_TRADE", "trade_partner_id": _partner_id, "take_ids": [inst.instance_id]}))
		col.add_child(b)

	for i: int in range(sv.reserve_slots.size()):
		var inst2: CoreState.EquipmentInstance = sv.reserve_slots[i]
		var b2: Button = _make_button("背包 %d: %s" % [i + 1, _card_label(inst2, loader)], 22)
		if inst2 != null and inst2.card_id != "wounded":
			if is_owner and _partner_id.is_empty():
				b2.pressed.connect(func() -> void: command_requested.emit({"type": "REORGANIZE_TRADE", "equip_instance_id": inst2.instance_id, "hand_index": 0}))
			elif is_owner:
				b2.pressed.connect(func() -> void: command_requested.emit({"type": "REORGANIZE_TRADE", "trade_partner_id": _partner_id, "give_ids": [inst2.instance_id]}))
			else:
				b2.pressed.connect(func() -> void: command_requested.emit({"type": "REORGANIZE_TRADE", "trade_partner_id": _partner_id, "take_ids": [inst2.instance_id]}))
		col.add_child(b2)
	return col


func _card_label(inst: CoreState.EquipmentInstance, loader: DataLoader) -> String:
	if inst == null: return "(空)"
	if inst.card_id == "wounded": return "[傷口卡]"
	return String(loader.get_equipment_def(inst.card_id).get("name", inst.card_id))


func _make_label(txt: String, fsize: int, col: Color) -> Label:
	var l: Label = Label.new()
	l.text = txt
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", maxi(AssetResolver.MIN_FONT_SIZE, fsize))
	l.add_theme_color_override("font_color", col)
	return l


func _make_button(txt: String, fsize: int) -> Button:
	var b: Button = Button.new()
	b.text = txt
	b.add_theme_font_size_override("font_size", maxi(AssetResolver.MIN_FONT_SIZE, fsize))
	return b
