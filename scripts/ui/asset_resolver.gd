class_name AssetResolver
extends RefCounted

## Extensible art resolver for M4 whitebox and M5 drop-in art packs.
## Checks res://assets/{category}/{id}.{png,jpg,webp} first; falls back to
## high-contrast procedural whitebox textures so M5 skinning requires zero code changes.

const MIN_FONT_SIZE: int = 16
const ASSET_EXTS: Array[String] = ["png", "jpg", "webp"]

const PALETTE: Dictionary = {
	"survivors": Color(0.18, 0.56, 0.92),
	"walker": Color(0.46, 0.68, 0.34),
	"runner": Color(0.92, 0.56, 0.16),
	"fatty": Color(0.76, 0.24, 0.24),
	"abomination": Color(0.58, 0.16, 0.72),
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


static func danger_color(danger_level: int) -> Color:
	match danger_level:
		CoreState.DangerLevel.YELLOW: return Color(0.88, 0.72, 0.14)
		CoreState.DangerLevel.ORANGE: return Color(0.90, 0.45, 0.12)
		CoreState.DangerLevel.RED: return Color(0.84, 0.18, 0.18)
		_: return Color(0.20, 0.52, 0.88)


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
	th.default_font_size = 18

	var panel_sb: StyleBoxFlat = StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.10, 0.12, 0.16, 0.94)
	panel_sb.border_color = Color(0.32, 0.38, 0.48, 1.0)
	panel_sb.set_border_width_all(2)
	panel_sb.set_corner_radius_all(6)
	panel_sb.set_content_margin_all(8)
	th.set_stylebox("panel", "PanelContainer", panel_sb)

	var btn_norm: StyleBoxFlat = StyleBoxFlat.new()
	btn_norm.bg_color = Color(0.18, 0.23, 0.31, 1.0)
	btn_norm.border_color = Color(0.45, 0.55, 0.70, 1.0)
	btn_norm.set_border_width_all(2)
	btn_norm.set_corner_radius_all(6)
	btn_norm.set_content_margin_all(8)
	th.set_stylebox("normal", "Button", btn_norm)

	var btn_hov: StyleBoxFlat = btn_norm.duplicate()
	btn_hov.bg_color = Color(0.26, 0.34, 0.46, 1.0)
	btn_hov.border_color = Color(0.75, 0.85, 1.0, 1.0)
	th.set_stylebox("hover", "Button", btn_hov)

	var btn_dis: StyleBoxFlat = btn_norm.duplicate()
	btn_dis.bg_color = Color(0.13, 0.14, 0.17, 0.75)
	btn_dis.border_color = Color(0.25, 0.27, 0.30, 0.75)
	th.set_stylebox("disabled", "Button", btn_dis)

	th.set_font_size("font_size", "Label", 18)
	th.set_font_size("font_size", "Button", 18)
	th.set_font_size("font_size", "RichTextLabel", 18)
	th.set_color("font_color", "Label", Color(0.95, 0.96, 0.98))
	th.set_color("font_color", "Button", Color(0.96, 0.97, 0.99))
	return th


static func make_card_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	return sb


static func _make_standee_texture(base_col: Color, is_tile: bool) -> ImageTexture:
	var w: int = 64
	var h: int = 64 if is_tile else 96
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var border_col: Color = base_col.lightened(0.35)
	for y: int in range(h):
		for x: int in range(w):
			if not is_tile and (x < 4 or x >= w - 4 or y < 4 or y >= h - 4):
				continue
			var on_edge: bool = (x <= 6 or x >= w - 7 or y <= 6 or y >= h - 7) if not is_tile else (x <= 1 or x >= w - 2 or y <= 1 or y >= h - 2)
			img.set_pixel(x, y, border_col if on_edge else base_col)
	return ImageTexture.create_from_image(img)
