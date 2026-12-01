class_name CyberFxOverlay
extends Control

## Animated futuristic Cyber HUD chrome overlay: corner targeting brackets,
## scanning telemetry rails, light CRT scanlines, and ambient drifting motes.

const MOTE_COUNT := 18

var _t: float = 0.0
var _motes: Array[Dictionary] = []
var _accent: Color = Color(0.22, 0.88, 1.0, 1.0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_accent = UiThemeManager.accent_color()
	UiThemeManager.subscribe(Callable(self, "_on_theme_changed"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 202612
	for i in range(MOTE_COUNT):
		_motes.append({
			"nx": rng.randf(),
			"ny": rng.randf(),
			"vx": rng.randf_range(-0.012, 0.012),
			"vy": rng.randf_range(-0.022, -0.006),
			"sz": rng.randf_range(2.0, 4.5),
			"phase": rng.randf() * TAU,
		})


func _exit_tree() -> void:
	UiThemeManager.unsubscribe(Callable(self, "_on_theme_changed"))


func _on_theme_changed(_tid: String) -> void:
	_accent = UiThemeManager.accent_color()
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	for m in _motes:
		m["nx"] = fposmod(float(m["nx"]) + float(m["vx"]) * delta, 1.0)
		m["ny"] = fposmod(float(m["ny"]) + float(m["vy"]) * delta, 1.0)
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 16.0 or h <= 16.0:
		return

	var col_rail := Color(_accent.r, _accent.g, _accent.b, 0.24)
	var col_bright := Color(_accent.r, _accent.g, _accent.b, 0.72)

	# Very subtle scanline accents
	var band_col := Color(0.0, 0.0, 0.0, 0.032)
	var y_step := 6.0
	var yy := 0.0
	while yy < h:
		draw_line(Vector2(0.0, yy), Vector2(w, yy), band_col, 1.0)
		yy += y_step

	# Drifting ambient neon pixel motes
	for m in _motes:
		var pulse := 0.45 + 0.55 * sin(_t * 2.2 + float(m["phase"]))
		var pos := Vector2(float(m["nx"]) * w, float(m["ny"]) * h)
		var sz := float(m["sz"])
		draw_rect(Rect2(pos, Vector2(sz, sz)), Color(_accent.r, _accent.g, _accent.b, 0.14 * pulse), true)

	# Sleek outer telemetry corner brackets
	var pad := 14.0
	var arm := 26.0
	draw_polyline(PackedVector2Array([Vector2(pad, pad + arm), Vector2(pad, pad), Vector2(pad + arm, pad)]), col_bright, 2.0)
	draw_polyline(PackedVector2Array([Vector2(w - pad - arm, pad), Vector2(w - pad, pad), Vector2(w - pad, pad + arm)]), col_bright, 2.0)
	draw_polyline(PackedVector2Array([Vector2(pad, h - pad - arm), Vector2(pad, h - pad), Vector2(pad + arm, h - pad)]), col_bright, 2.0)
	draw_polyline(PackedVector2Array([Vector2(w - pad - arm, h - pad), Vector2(w - pad, h - pad), Vector2(w - pad, h - pad - arm)]), col_bright, 2.0)

	# Top & bottom telemetry lines with scanning pulse dot
	draw_line(Vector2(pad + arm + 16.0, pad + 3.0), Vector2(w - pad - arm - 16.0, pad + 3.0), col_rail, 1.0)
	draw_line(Vector2(pad + arm + 16.0, h - pad - 3.0), Vector2(w - pad - arm - 16.0, h - pad - 3.0), col_rail, 1.0)
	var scan_u := 0.5 + 0.5 * sin(_t * 0.65)
	var scan_x := lerpf(pad + arm + 24.0, w - pad - arm - 24.0, scan_u)
	draw_circle(Vector2(scan_x, pad + 3.0), 3.0, col_bright)
	draw_circle(Vector2(w - scan_x, h - pad - 3.0), 3.0, col_bright)
