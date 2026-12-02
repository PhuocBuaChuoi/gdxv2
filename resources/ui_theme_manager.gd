class_name UiThemeManager
extends RefCounted

## Manages 4 cohesive Cyber UI Accent Themes persisted in user://save_data.cfg
## and dynamically styles cyber_theme.tres / editor_theme.tres + HUD overlays.

const SAVE_PATH := "user://save_data.cfg"
const CYBER_THEME_PATH := "res://resources/cyber_theme.tres"
const EDITOR_THEME_PATH := "res://resources/editor_theme.tres"

const THEMES: Array[String] = ["CYBER_CYAN", "SOLAR_GOLD", "CRIMSON_SYNTH", "EMERALD_MATRIX"]

const PALETTES := {
	"CYBER_CYAN": {
		"name_key": "theme_cyber_cyan",
		"accent": Color(0.22, 0.88, 1.0, 1.0),
		"accent_soft": Color(0.18, 0.72, 0.94, 0.82),
		"bg_dark": Color(0.035, 0.065, 0.13, 0.92),
		"btn_bg": Color(0.06, 0.11, 0.20, 0.94),
		"btn_hover": Color(0.10, 0.20, 0.34, 0.98),
		"stage_bg": "FOREST",
	},
	"SOLAR_GOLD": {
		"name_key": "theme_solar_gold",
		"accent": Color(1.0, 0.78, 0.24, 1.0),
		"accent_soft": Color(0.92, 0.64, 0.18, 0.84),
		"bg_dark": Color(0.09, 0.06, 0.035, 0.93),
		"btn_bg": Color(0.14, 0.095, 0.05, 0.95),
		"btn_hover": Color(0.22, 0.15, 0.075, 0.98),
		"stage_bg": "BRIGHT",
	},
	"CRIMSON_SYNTH": {
		"name_key": "theme_crimson_synth",
		"accent": Color(1.0, 0.28, 0.56, 1.0),
		"accent_soft": Color(0.86, 0.22, 0.52, 0.84),
		"bg_dark": Color(0.08, 0.035, 0.10, 0.93),
		"btn_bg": Color(0.13, 0.06, 0.16, 0.95),
		"btn_hover": Color(0.22, 0.10, 0.26, 0.98),
		"stage_bg": "NEON_CITY",
	},
	"EMERALD_MATRIX": {
		"name_key": "theme_emerald_matrix",
		"accent": Color(0.20, 0.94, 0.62, 1.0),
		"accent_soft": Color(0.16, 0.74, 0.48, 0.84),
		"bg_dark": Color(0.025, 0.08, 0.075, 0.93),
		"btn_bg": Color(0.045, 0.13, 0.115, 0.95),
		"btn_hover": Color(0.08, 0.22, 0.185, 0.98),
		"stage_bg": "GLACIER",
	},
}

static var _loaded: bool = false
static var _current: String = "CYBER_CYAN"
static var _listeners: Array[Callable] = []


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		var saved := str(cfg.get_value("settings", "ui_theme", "CYBER_CYAN"))
		if THEMES.has(saved):
			_current = saved


static func subscribe(cb: Callable) -> void:
	if not _listeners.has(cb):
		_listeners.append(cb)


static func unsubscribe(cb: Callable) -> void:
	_listeners.erase(cb)


static func get_theme_id() -> String:
	_ensure_loaded()
	return _current


static func palette(theme_id: String = "") -> Dictionary:
	var tid := theme_id if theme_id != "" else get_theme_id()
	return (PALETTES.get(tid, PALETTES["CYBER_CYAN"]) as Dictionary).duplicate()


static func accent_color() -> Color:
	return palette().get("accent", Color(0.22, 0.88, 1.0)) as Color


static func stage_backdrop() -> String:
	return str(palette().get("stage_bg", "FOREST"))


static func set_theme(theme_id: String, persist: bool = true) -> void:
	_ensure_loaded()
	var target := theme_id if THEMES.has(theme_id) else "CYBER_CYAN"
	_current = target
	_apply_to_themes(target)
	if persist:
		var cfg := ConfigFile.new()
		cfg.load(SAVE_PATH)
		cfg.set_value("settings", "ui_theme", _current)
		cfg.save(SAVE_PATH)
	var alive: Array[Callable] = []
	for cb in _listeners:
		if cb.is_valid():
			alive.append(cb)
			cb.call(_current)
	_listeners = alive


static func cycle_theme() -> String:
	var cur := get_theme_id()
	var idx := THEMES.find(cur)
	var next_id := THEMES[(idx + 1) % THEMES.size()]
	set_theme(next_id, true)
	return next_id


static func apply_saved_theme() -> void:
	_apply_to_themes(get_theme_id())


static func _apply_to_themes(tid: String) -> void:
	var pal := palette(tid)
	var accent: Color = pal["accent"]
	var accent_soft: Color = pal["accent_soft"]
	var bg_dark: Color = pal["bg_dark"]
	var btn_bg: Color = pal["btn_bg"]
	var btn_hover: Color = pal["btn_hover"]

	for tpath: String in [CYBER_THEME_PATH, EDITOR_THEME_PATH]:
		if not ResourceLoader.exists(tpath):
			continue
		var th := load(tpath) as Theme
		if th == null:
			continue
		for p_type: String in ["Panel", "PanelContainer"]:
			var sb := th.get_stylebox("panel", p_type)
			if sb is StyleBoxFlat:
				var f := sb as StyleBoxFlat
				f.bg_color = bg_dark
				f.border_color = accent_soft
		var bn := th.get_stylebox("normal", "Button")
		if bn is StyleBoxFlat:
			(bn as StyleBoxFlat).bg_color = btn_bg
			(bn as StyleBoxFlat).border_color = accent_soft
		for state_name: String in ["hover", "focus"]:
			var bh := th.get_stylebox(state_name, "Button")
			if bh is StyleBoxFlat:
				(bh as StyleBoxFlat).bg_color = btn_hover
				(bh as StyleBoxFlat).border_color = accent
		var s_fill := th.get_stylebox("grabber_area", "HSlider")
		if s_fill is StyleBoxFlat:
			(s_fill as StyleBoxFlat).bg_color = accent
