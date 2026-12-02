class_name ThemedPanelDecor
extends Control

## Reusable themed panel decoration overlay.
## Reacts live to UiThemeManager changes and loads per-theme 2x2 pixel-art sheets
## from res://assets/sprites/ui/decor/ (with crisp theme-specific procedural fallback).
## Safe to attach to both Panel and PanelContainer (mouse_filter = IGNORE, zero layout impact).

const DECOR_PATHS := {
	"CYBER_CYAN": "res://assets/sprites/ui/decor/decor_cyber_cyan.png",
	"SOLAR_GOLD": "res://assets/sprites/ui/decor/decor_solar_gold.png",
	"CRIMSON_SYNTH": "res://assets/sprites/ui/decor/decor_crimson_synth.png",
	"EMERALD_MATRIX": "res://assets/sprites/ui/decor/decor_emerald_matrix.png",
}

@export var corner_size: float = 28.0
@export var show_top_divider: bool = true
@export var show_bottom_accent: bool = false
@export var inset: float = 3.0

var _theme_id: String = "CYBER_CYAN"
var _sheet_tex: Texture2D = null
var _theme_cb: Callable

static var _tex_cache: Dictionary = {}


static func attach(panel: Control, top_divider: bool = true, p_corner_size: float = 28.0, bottom_accent: bool = false) -> ThemedPanelDecor:
	if panel == null:
		return null
	var existing := panel.get_node_or_null("ThemedPanelDecor") as ThemedPanelDecor
	if existing != null:
		existing.show_top_divider = top_divider
		existing.corner_size = p_corner_size
		existing.show_bottom_accent = bottom_accent
		existing.refresh_theme()
		return existing
	var decor := ThemedPanelDecor.new()
	decor.name = "ThemedPanelDecor"
	decor.show_top_divider = top_divider
	decor.corner_size = p_corner_size
	decor.show_bottom_accent = bottom_accent
	panel.add_child(decor)
	return decor


static func clear_cache() -> void:
	_tex_cache.clear()


static func decor_path_for(theme_id: String) -> String:
	return str(DECOR_PATHS.get(theme_id, DECOR_PATHS["CYBER_CYAN"]))


static func _load_theme_sheet(theme_id: String) -> Texture2D:
	if _tex_cache.has(theme_id):
		return _tex_cache[theme_id] as Texture2D
	var path := decor_path_for(theme_id)
	var tex: Texture2D = null
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var vault := tree.root.get_node_or_null("AssetVault")
		if vault != null and vault.has_method("get_texture"):
			tex = vault.call("get_texture", path) as Texture2D
	if tex == null and ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_tex_cache[theme_id] = tex
	return tex


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	clip_contents = false
	z_index = 0
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_theme_cb = Callable(self, "_on_theme_changed")
	UiThemeManager.subscribe(_theme_cb)
	refresh_theme()
	var p := get_parent() as Control
	if p != null and not p.resized.is_connected(queue_redraw):
		p.resized.connect(queue_redraw)


func _exit_tree() -> void:
	if _theme_cb.is_valid():
		UiThemeManager.unsubscribe(_theme_cb)


func _on_theme_changed(_theme_id_new: String) -> void:
	refresh_theme()


func refresh_theme() -> void:
	_theme_id = UiThemeManager.get_theme_id()
	_sheet_tex = _load_theme_sheet(_theme_id)
	queue_redraw()


func has_custom_texture() -> bool:
	return _sheet_tex != null


func _outer_rect() -> Rect2:
	var p := get_parent() as Control
	if p != null:
		return Rect2(-position, p.size)
	return Rect2(Vector2.ZERO, size)


func _draw() -> void:
	var r := _outer_rect()
	if r.size.x < 24.0 or r.size.y < 24.0:
		return
	var pal := UiThemeManager.palette(_theme_id)
	var accent: Color = pal.get("accent", Color(0.22, 0.88, 1.0)) as Color
	var accent_soft: Color = pal.get("accent_soft", Color(0.18, 0.72, 0.94, 0.82)) as Color

	if _sheet_tex != null:
		_draw_textured_decor(r, accent)
	else:
		_draw_procedural_decor(r, accent, accent_soft)


func _draw_textured_decor(r: Rect2, _accent: Color) -> void:
	var tw := float(_sheet_tex.get_width())
	var th := float(_sheet_tex.get_height())
	if tw < 4.0 or th < 4.0:
		return
	# Per-theme 256x128 sheet layout:
	#   (0, 0, tw*0.25, th*0.5)        -> square corner L-bracket (64x64)
	#   (tw*0.25, 0, tw*0.25, th*0.5)  -> square paired emblem (64x64)
	#   (0, th*0.5, tw, th*0.5)        -> full-width horizontal header divider (256x64, 4:1)
	var half_h := th * 0.5
	var q_w := tw * 0.25
	var corner_src := Rect2(0.0, 0.0, q_w, half_h)
	var emblem_src := Rect2(q_w, 0.0, q_w, half_h)
	var divider_src := Rect2(0.0, half_h, tw, half_h)

	var cs := clampf(corner_size, 18.0, minf(r.size.x * 0.25, r.size.y * 0.35))
	var x0 := r.position.x + inset
	var y0 := r.position.y + inset
	var x1 := r.end.x - inset
	var y1 := r.end.y - inset

	# 4 mirrored corners using explicit canvas transforms for exact alignment
	draw_texture_rect_region(_sheet_tex, Rect2(x0, y0, cs, cs), corner_src, Color.WHITE)

	draw_set_transform(Vector2(x1, y0), 0.0, Vector2(-1.0, 1.0))
	draw_texture_rect_region(_sheet_tex, Rect2(0.0, 0.0, cs, cs), corner_src, Color.WHITE)

	draw_set_transform(Vector2(x0, y1), 0.0, Vector2(1.0, -1.0))
	draw_texture_rect_region(_sheet_tex, Rect2(0.0, 0.0, cs, cs), corner_src, Color.WHITE)

	draw_set_transform(Vector2(x1, y1), 0.0, Vector2(-1.0, -1.0))
	draw_texture_rect_region(_sheet_tex, Rect2(0.0, 0.0, cs, cs), corner_src, Color.WHITE)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Wide horizontal header divider preserving exact native aspect ratio (zero squishing)
	if show_top_divider and r.size.x >= cs * 3.8:
		var div_aspect := divider_src.size.x / maxf(divider_src.size.y, 1.0)
		var avail_w := maxf(r.size.x - cs * 2.4, 96.0)
		var div_w := clampf(r.size.x * 0.44, 112.0, minf(avail_w, 200.0))
		var div_h := div_w / div_aspect
		var cx := r.position.x + (r.size.x - div_w) * 0.5
		var cy := y0 - div_h * 0.5 + 2.0
		draw_texture_rect_region(_sheet_tex, Rect2(cx, cy, div_w, div_h), divider_src, Color.WHITE)

	# Centered themed bottom emblem (1:1 square)
	if show_bottom_accent and r.size.x >= cs * 3.5:
		var emb_s := clampf(cs * 0.85, 18.0, 26.0)
		var ex := r.position.x + (r.size.x - emb_s) * 0.5
		var ey := y1 - emb_s * 0.5 - 1.0
		draw_texture_rect_region(_sheet_tex, Rect2(ex, ey, emb_s, emb_s), emblem_src, Color.WHITE)


func _draw_procedural_decor(r: Rect2, accent: Color, accent_soft: Color) -> void:
	var cs := clampf(corner_size, 14.0, minf(r.size.x * 0.22, r.size.y * 0.30))
	var x0 := r.position.x + inset
	var y0 := r.position.y + inset
	var x1 := r.end.x - inset
	var y1 := r.end.y - inset
	var glow := Color(accent.r, accent.g, accent.b, 0.24)
	var bright := accent.lerp(Color.WHITE, 0.35)

	# 4 corner brackets tailored by active theme
	var corners := [
		{"origin": Vector2(x0, y0), "dx": 1.0, "dy": 1.0},
		{"origin": Vector2(x1, y0), "dx": -1.0, "dy": 1.0},
		{"origin": Vector2(x0, y1), "dx": 1.0, "dy": -1.0},
		{"origin": Vector2(x1, y1), "dx": -1.0, "dy": -1.0},
	]

	for c in corners:
		var o: Vector2 = c["origin"]
		var dx: float = c["dx"]
		var dy: float = c["dy"]
		match _theme_id:
			"SOLAR_GOLD":
				# Beveled gold diamond corners + filigree double-line
				var p1 := o + Vector2(dx * cs, 0.0)
				var p2 := o + Vector2(0.0, dy * cs)
				draw_line(o, p1, accent, 2.5)
				draw_line(o, p2, accent, 2.5)
				draw_line(o + Vector2(dx * 5.0, dy * 5.0), o + Vector2(dx * (cs * 0.65), dy * 5.0), accent_soft, 1.5)
				draw_line(o + Vector2(dx * 5.0, dy * 5.0), o + Vector2(dx * 5.0, dy * (cs * 0.65)), accent_soft, 1.5)
				var d_ctr := o + Vector2(dx * 4.5, dy * 4.5)
				var d_pts := PackedVector2Array([
					d_ctr + Vector2(0, -3.5), d_ctr + Vector2(3.5, 0),
					d_ctr + Vector2(0, 3.5), d_ctr + Vector2(-3.5, 0),
				])
				draw_colored_polygon(d_pts, bright)
			"CRIMSON_SYNTH":
				# Synthwave angled chamfer + twin neon ticks
				var p1 := o + Vector2(dx * cs, 0.0)
				var p2 := o + Vector2(0.0, dy * cs)
				draw_line(o, p1, glow, 5.0)
				draw_line(o, p2, glow, 5.0)
				draw_line(o, p1, accent, 2.5)
				draw_line(o, p2, accent, 2.5)
				draw_line(o + Vector2(dx * 6.0, dy * 2.0), o + Vector2(dx * 2.0, dy * 6.0), bright, 2.0)
				draw_rect(Rect2(o + Vector2(dx * (cs - 4.0) - (0.0 if dx > 0 else 4.0), dy * 4.0 - (0.0 if dy > 0 else 2.0)), Vector2(4.0, 2.0)), bright)
			"EMERALD_MATRIX":
				# Digital matrix pixel cells + bracket
				var p1 := o + Vector2(dx * cs, 0.0)
				var p2 := o + Vector2(0.0, dy * cs)
				draw_line(o, p1, accent, 2.0)
				draw_line(o, p2, accent, 2.0)
				for i in range(3):
					var px := o.x + dx * (4.0 + i * 5.0) - (0.0 if dx > 0 else 3.0)
					var py := o.y + dy * 4.0 - (0.0 if dy > 0 else 3.0)
					draw_rect(Rect2(px, py, 3.0, 3.0), bright if i == 0 else accent_soft)
			_:
				# CYBER_CYAN: crisp tech L-brackets + glowing node
				var p1 := o + Vector2(dx * cs, 0.0)
				var p2 := o + Vector2(0.0, dy * cs)
				draw_line(o, p1, glow, 5.0)
				draw_line(o, p2, glow, 5.0)
				draw_line(o, p1, accent, 2.2)
				draw_line(o, p2, accent, 2.2)
				var node_pos := o + Vector2(dx * 4.0, dy * 4.0)
				draw_rect(Rect2(node_pos - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), bright)

	# Top themed header divider crest
	if show_top_divider and r.size.x >= 160.0:
		var mid_x := r.position.x + r.size.x * 0.5
		var span := minf(r.size.x * 0.28, 120.0)
		var ty := y0 + 1.0
		draw_line(Vector2(mid_x - span, ty), Vector2(mid_x + span, ty), glow, 4.0)
		draw_line(Vector2(mid_x - span, ty), Vector2(mid_x - 10.0, ty), accent_soft, 1.8)
		draw_line(Vector2(mid_x + 10.0, ty), Vector2(mid_x + span, ty), accent_soft, 1.8)
		var crest := PackedVector2Array([
			Vector2(mid_x - 7.0, ty),
			Vector2(mid_x, ty - 4.0),
			Vector2(mid_x + 7.0, ty),
			Vector2(mid_x, ty + 4.0),
		])
		draw_colored_polygon(crest, bright)

	# Optional subtle bottom bar
	if show_bottom_accent and r.size.x >= 160.0:
		var mid_x := r.position.x + r.size.x * 0.5
		var span := minf(r.size.x * 0.18, 74.0)
		draw_line(Vector2(mid_x - span, y1 - 1.0), Vector2(mid_x + span, y1 - 1.0), accent_soft, 2.0)
