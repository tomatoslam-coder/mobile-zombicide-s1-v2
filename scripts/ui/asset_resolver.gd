class_name AssetResolver
extends RefCounted

## Extensible art resolver for M4.1 whitebox and M5 drop-in art packs.
## Checks res://assets/{category}/{id}.{png,jpg,webp} first; falls back to
## high-contrast procedural whitebox standees. Includes weapon range query helpers.

const MIN_FONT_SIZE: int = 20
const ASSET_EXTS: Array[String] = ["png", "jpg", "webp"]

const PALETTE: Dictionary = {
	"survivors": Color(0.16, 0.58, 0.96),
	"walker": Color(0.28, 0.72, 0.30),
	"runner": Color(0.95, 0.80, 0.16),
	"fatty": Color(0.92, 0.48, 0.12),
	"abomination": Color(0.76, 0.10, 0.14),
	"street": Color(0.24, 0.26, 0.30),
	"building": Color(0.38, 0.33, 0.27),
	"equipment": Color(0.22, 0.30, 0.42),
	"spawn": Color(0.52, 0.14, 0.16),
}

static var _tex_cache: Dictionary = {}


static func resolve_texture(category: String, asset_id: String, fallback_color: Color = Color.TRANSPARENT) -> Texture2D:
	var key: String = "%s/%s" % [category, asset_id]
	if _tex_cache.has(key):
		return _tex_cache[key]

	for ext: String in ASSET_EXTS:
		var path: String = "res://assets/%s/%s.%s" % [category, asset_id, ext]
		if ResourceLoader.exists(path):
			var loaded: Resource = ResourceLoader.load(path)
			if loaded is Texture2D:
				_tex_cache[key] = loaded
				return loaded as Texture2D

	var col: Color = fallback_color
	if col.a <= 0.01:
		col = PALETTE.get(asset_id, PALETTE.get(category, Color(0.45, 0.48, 0.55)))
	var gen: Texture2D = _make_standee_texture(col, category == "tiles")
	_tex_cache[key] = gen
	return gen


static func weapon_attack_options(sv: CoreState.SurvivorState, loader: DataLoader, dist: int) -> Array[Dictionary]:
	var opts: Array[Dictionary] = []
	var extra_r: int = int(Skills.get_combat_modifiers(sv, "ranged").get("extra_range", 0))
	for i: int in range(sv.hand_slots.size()):
		var inst: CoreState.EquipmentInstance = sv.hand_slots[i]
		if inst == null or inst.card_id == "wounded":
			continue
		var wdef: Dictionary = loader.get_equipment_def(inst.card_id)
		var rprofs: Array = wdef.get("reload_profiles", [])
		for p_v: Variant in wdef.get("profiles", []):
			var p: Dictionary = p_v
			var mode: String = String(p.get("mode", "melee"))
			var needs_r: bool = (mode in rprofs) or (bool(wdef.get("reload", false)) and rprofs.is_empty())
			if needs_r and not inst.is_loaded:
				continue
			var rmin: int = int(p.get("range_min", 0))
			var rmax: int = int(p.get("range_max", 0)) + (extra_r if mode == "ranged" else 0)
			if dist >= rmin and dist <= rmax:
				opts.append({
					"hand_index": i, "weapon_id": inst.card_id, "name": String(wdef.get("name", inst.card_id)),
					"mode": mode, "dice": p.get("dice", 1), "accuracy": p.get("accuracy", 4),
					"damage": p.get("damage", 1), "free_target": bool(wdef.get("free_target_selection", false)),
				})
	return opts


static func door_opener_options(sv: CoreState.SurvivorState, loader: DataLoader) -> Array[Dictionary]:
	var opts: Array[Dictionary] = []
	var seen: Dictionary = {}
	for inst: CoreState.EquipmentInstance in sv.hand_slots:
		if inst == null or seen.has(inst.card_id):
			continue
		var wdef: Dictionary = loader.get_equipment_def(inst.card_id)
		if bool(wdef.get("can_open_door", false)):
			seen[inst.card_id] = true
			opts.append({
				"weapon_id": inst.card_id,
				"name": String(wdef.get("name", inst.card_id)),
				"noisy": bool(wdef.get("open_door_noisy", false)),
			})
	return opts


static func danger_color(danger_level: int) -> Color:
	match danger_level:
		CoreState.DangerLevel.YELLOW: return Color(0.92, 0.78, 0.16)
		CoreState.DangerLevel.ORANGE: return Color(0.95, 0.48, 0.14)
		CoreState.DangerLevel.RED: return Color(0.90, 0.22, 0.20)
		_: return Color(0.24, 0.60, 0.96)


static func danger_label(danger_level: int) -> String:
	match danger_level:
		CoreState.DangerLevel.YELLOW: return "YELLOW"
		CoreState.DangerLevel.ORANGE: return "ORANGE"
		CoreState.DangerLevel.RED: return "RED"
		_: return "BLUE"


static func zombie_display_name(ztype: String) -> String:
	match ztype:
		"walker": return "行屍"
		"runner": return "奔跑者"
		"fatty": return "胖子"
		"abomination": return "憎惡"
		_: return ztype


static func skill_description(skill_id: String) -> String:
	var table: Dictionary = {
		"2_zones_per_move_action": "每次移動可前進 1-2 格（進怪區仍停步）",
		"plus_1_action": "每回合行動點上限 +1",
		"plus_1_free_move_action": "每回合免費獲得 1 次移動行動",
		"plus_1_free_combat_action": "每回合免費獲得 1 次戰鬥行動",
		"plus_1_free_search_action": "每回合免費獲得 1 次搜索（總搜索仍限 1 次）",
		"plus_1_zone_per_move": "每次移動最大格數 +1",
		"slippery": "離開有喪屍區域免除額外 AP（進怪區仍停步）",
		"matching_set": "抽中雙持武器時可由牌庫檢索第 2 張同名卡",
		"ambidextrous": "視全部近戰與遠程武器皆具備 Dual 屬性",
		"gunslinger": "視全部遠程武器皆具備 Dual 屬性",
		"swordmaster": "視全部近戰武器皆具備 Dual 屬性",
		"sniper": "遠程攻擊可自由指定目標區內任意目標",
		"born_leader": "0 AP 贈送任意隊友額外 +1 行動（可疊加）",
		"tough": "正式喪屍階段每回合抵銷首次喪屍攻擊傷害",
		"medic": "0 AP 移除同區一名倖存者 1 張傷口卡",
		"starts_with_a_pistol": "開局即持有 1 把手槍",
		"loud": "0 AP 令自身所在區成為全圖最高噪音",
		"destiny": "0 AP 每回合 1 次重抽裝備卡（可取消 Aaahh!!）",
		"hoard": "後備背包格增至 4 格（總上限 6 格）",
		"lock_it_down": "1 AP 關閉相鄰已開門（車內不可用）",
	}
	return String(table.get(skill_id, skill_id.replace("_", " ")))


static func build_whitebox_theme() -> Theme:
	var th: Theme = Theme.new()
	th.default_font_size = 24

	var panel_sb: StyleBoxFlat = StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.10, 0.12, 0.16, 0.95)
	panel_sb.border_color = Color(0.36, 0.44, 0.56, 1.0)
	panel_sb.set_border_width_all(2)
	panel_sb.set_corner_radius_all(6)
	panel_sb.set_content_margin_all(8)
	th.set_stylebox("panel", "PanelContainer", panel_sb)

	var btn_norm: StyleBoxFlat = StyleBoxFlat.new()
	btn_norm.bg_color = Color(0.18, 0.24, 0.34, 1.0)
	btn_norm.border_color = Color(0.50, 0.62, 0.78, 1.0)
	btn_norm.set_border_width_all(2)
	btn_norm.set_corner_radius_all(6)
	btn_norm.set_content_margin_all(8)
	th.set_stylebox("normal", "Button", btn_norm)

	var btn_hov: StyleBoxFlat = btn_norm.duplicate()
	btn_hov.bg_color = Color(0.28, 0.36, 0.50, 1.0)
	btn_hov.border_color = Color(0.82, 0.90, 1.0, 1.0)
	th.set_stylebox("hover", "Button", btn_hov)

	var btn_dis: StyleBoxFlat = btn_norm.duplicate()
	btn_dis.bg_color = Color(0.13, 0.14, 0.17, 0.75)
	btn_dis.border_color = Color(0.25, 0.27, 0.30, 0.75)
	th.set_stylebox("disabled", "Button", btn_dis)

	th.set_font_size("font_size", "Label", 24)
	th.set_font_size("font_size", "Button", 24)
	th.set_font_size("font_size", "RichTextLabel", 24)
	th.set_color("font_color", "Label", Color(0.96, 0.97, 0.99))
	th.set_color("font_color", "Button", Color(0.97, 0.98, 1.0))
	return th


static func make_card_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	return sb


static func make_label(txt: String, fsize: int, col: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l: Label = Label.new()
	l.text = txt
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", maxi(MIN_FONT_SIZE, fsize))
	l.add_theme_color_override("font_color", col)
	return l


static func make_button(txt: String, fsize: int) -> Button:
	var b: Button = Button.new()
	b.text = txt
	b.add_theme_font_size_override("font_size", maxi(MIN_FONT_SIZE, fsize))
	return b


static func make_slot_panel(inst: CoreState.EquipmentInstance, prefix: String, loader: DataLoader) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	var is_wound: bool = inst != null and inst.card_id == "wounded"
	pc.add_theme_stylebox_override("panel", make_card_style(
		Color(0.38, 0.10, 0.12) if is_wound else Color(0.14, 0.17, 0.23),
		Color(0.95, 0.25, 0.25) if is_wound else Color(0.35, 0.42, 0.54)
	))
	var txt: String = "%s: (空)" % prefix
	if is_wound: txt = "%s: [傷口卡]" % prefix
	elif inst != null:
		var def: Dictionary = loader.get_equipment_def(inst.card_id)
		txt = "%s: %s" % [prefix, String(def.get("name", inst.card_id))]
		if not inst.is_loaded: txt += " [遠程需裝彈]" if inst.card_id == "ma_shotgun" else " [需裝彈]"
	pc.add_child(make_label(txt, 24, Color.WHITE))
	return pc


static func _make_standee_texture(base_col: Color, is_tile: bool) -> ImageTexture:
	var w: int = 64
	var h: int = 64 if is_tile else 96
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var border_col: Color = base_col.lightened(0.4)
	for y: int in range(h):
		for x: int in range(w):
			if not is_tile and (x < 4 or x >= w - 4 or y < 4 or y >= h - 4):
				continue
			var on_edge: bool = (x <= 7 or x >= w - 8 or y <= 7 or y >= h - 8) if not is_tile else (x <= 1 or x >= w - 2 or y <= 1 or y >= h - 2)
			img.set_pixel(x, y, border_col if on_edge else base_col)
	return ImageTexture.create_from_image(img)
