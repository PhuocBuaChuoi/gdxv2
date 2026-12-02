extends Control

## T8.05 — Bảng tổng kết hoàn thành màn: thời gian, số chết, sao, Màn tiếp + đa ngôn ngữ.

const SELECT_SCENE := "res://ui/level_select.tscn"
const PanelDecor = preload("res://ui/themed_panel_decor.gd")

var manager: Node = null
var _last_time: float = 0.0
var _last_deaths: int = 0
var _last_coins: int = 0
var _last_first_clear: bool = false
var _theme_cb: Callable

@onready var _card: Panel = get_node_or_null("Card") as Panel
@onready var _title: Label = get_node_or_null("PanelBox/Title") as Label
@onready var _time: Label = $PanelBox/TimeLabel
@onready var _deaths: Label = $PanelBox/DeathsLabel
@onready var _coins_row: Control = get_node_or_null("PanelBox/CoinsRow") as Control
@onready var _coins_lbl: Label = get_node_or_null("PanelBox/CoinsRow/CoinsLabel") as Label
@onready var _stars: Label = $PanelBox/StarsLabel
@onready var _next_btn: Button = get_node_or_null("PanelBox/NextBtn") as Button
@onready var _retry_btn: Button = get_node_or_null("PanelBox/RetryBtn") as Button
@onready var _menu_btn: Button = get_node_or_null("PanelBox/MenuBtn") as Button
@onready var _return_editor_btn: Button = get_node_or_null("PanelBox/ReturnEditorBtn") as Button


func _ready() -> void:
	if manager == null:
		manager = get_node_or_null("/root/LevelManager")
	visible = false
	if _card != null:
		PanelDecor.attach(_card, true, 28.0, true)
	if not Events.level_completed.is_connected(_on_level_completed):
		Events.level_completed.connect(_on_level_completed)
	LocalePack.subscribe(Callable(self, "_on_locale_changed"))
	_theme_cb = Callable(self, "_on_theme_changed")
	UiThemeManager.subscribe(_theme_cb)
	_apply_theme_visuals()
	_apply_locale()


func _exit_tree() -> void:
	if Events.level_completed.is_connected(_on_level_completed):
		Events.level_completed.disconnect(_on_level_completed)
	LocalePack.unsubscribe(Callable(self, "_on_locale_changed"))
	if _theme_cb.is_valid():
		UiThemeManager.unsubscribe(_theme_cb)


func _on_theme_changed(_theme_id: String) -> void:
	_apply_theme_visuals()


func _apply_theme_visuals() -> void:
	var pal := UiThemeManager.palette()
	var accent: Color = pal.get("accent", Color(0.32, 0.96, 1.0)) as Color
	var bg_dark: Color = pal.get("bg_dark", Color(0.04, 0.075, 0.145, 0.96)) as Color
	if _title != null:
		_title.add_theme_color_override("font_color", accent)
	if _card != null:
		var sb := _card.get_theme_stylebox("panel")
		if sb is StyleBoxFlat:
			var f := (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
			f.bg_color = bg_dark
			f.border_color = accent
			_card.add_theme_stylebox_override("panel", f)
	if _next_btn != null:
		var nb := _next_btn.get_theme_stylebox("normal")
		if nb is StyleBoxFlat:
			var nf := (nb as StyleBoxFlat).duplicate() as StyleBoxFlat
			nf.border_color = accent
			nf.bg_color = bg_dark.lightened(0.12)
			_next_btn.add_theme_stylebox_override("normal", nf)


func _on_locale_changed(_locale: String) -> void:
	_apply_locale()


func _apply_locale() -> void:
	if _title != null:
		_title.text = LocalePack.tr_key("win_title")
	if _next_btn != null:
		_next_btn.text = LocalePack.tr_key("win_next")
	if _retry_btn != null:
		_retry_btn.text = LocalePack.tr_key("win_retry")
	if _menu_btn != null:
		_menu_btn.text = LocalePack.tr_key("win_menu")
	if _return_editor_btn != null:
		_return_editor_btn.text = LocalePack.tr_key("win_return_editor")
	if _time != null:
		_time.text = LocalePack.tr_key("win_time", [fmt_time(_last_time)])
	if _deaths != null:
		_deaths.text = LocalePack.tr_key("win_deaths", [_last_deaths])
	if _coins_lbl != null:
		var coin_key := "win_coins_first_bonus" if _last_first_clear else "win_coins_earned"
		_coins_lbl.text = LocalePack.tr_key(coin_key, [_last_coins])


func _on_level_completed(level_index: int, deaths: int, time_taken: float) -> void:
	var level := _find_level_root()
	if level != null and int(level.get("level_index")) != level_index:
		return
	show_result(time_taken, deaths)


func _find_level_root() -> Node:
	var node: Node = get_parent()
	while node != null:
		if node.name == "LevelRoot" or node.has_method("get_player_positions"):
			return node
		node = node.get_parent()
	return null


static func stars_for(death_count: int) -> int:
	if death_count < 3:
		return 3
	if death_count < 6:
		return 2
	return 1


static func fmt_time(t: float) -> String:
	var total: int = int(t)
	return "%02d:%05.2f" % [total / 60, t - float(total / 60 * 60)]


func show_result(time_taken: float, death_count: int) -> int:
	_last_time = time_taken
	_last_deaths = death_count
	var stars := stars_for(death_count)
	var mgr: Node = manager if manager != null else get_node_or_null("/root/LevelManager")
	var playtesting := mgr != null and bool(mgr.get("is_playtest"))
	if mgr != null and not playtesting and mgr.get("last_coins_earned") != null and int(mgr.get("last_coins_earned")) > 0:
		_last_coins = int(mgr.get("last_coins_earned"))
		_last_first_clear = bool(mgr.get("last_first_clear_bonus"))
	elif not playtesting:
		_last_coins = 30 + (20 if stars == 3 else (10 if stars == 2 else 0))
		_last_first_clear = false
	else:
		_last_coins = 0
		_last_first_clear = false
	if _coins_row != null:
		_coins_row.visible = (not playtesting) and _last_coins > 0
	_apply_locale()
	_stars.text = "★".repeat(stars) + "☆".repeat(3 - stars)
	if _return_editor_btn != null:
		_return_editor_btn.visible = playtesting
	if _next_btn != null:
		_next_btn.visible = not playtesting
	if _menu_btn != null:
		_menu_btn.visible = not playtesting
	visible = true
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null and _last_coins > 0:
		audio.call("play_sfx", "coin")
	return stars


func _on_next_pressed() -> bool:
	AudioManager.play_sfx("click")
	var mgr: Node = manager if manager != null else get_node_or_null("/root/LevelManager")
	if mgr == null:
		return false
	if bool(mgr.call("load_next_level")):
		return true
	var real: Node = get_node_or_null("/root/LevelManager")
	if mgr == real and get_tree().current_scene != null:
		if mgr.has_method("exit_to_level_select"):
			mgr.call("exit_to_level_select")
		return get_tree().change_scene_to_file(SELECT_SCENE) == OK
	return false


func _on_retry_pressed() -> bool:
	AudioManager.play_sfx("click")
	var mgr: Node = manager if manager != null else get_node_or_null("/root/LevelManager")
	if mgr == null:
		return false
	return bool(mgr.call("reload_current_level"))


func _on_menu_pressed() -> bool:
	AudioManager.play_sfx("click")
	var mgr: Node = manager if manager != null else get_node_or_null("/root/LevelManager")
	if mgr != null and mgr.has_method("exit_to_level_select"):
		mgr.call("exit_to_level_select")
	return get_tree().change_scene_to_file(SELECT_SCENE) == OK


func _on_return_editor_pressed() -> void:
	AudioManager.play_sfx("click")
	var mgr: Node = manager if manager != null else get_node_or_null("/root/LevelManager")
	if mgr != null and mgr.has_method("return_to_editor"):
		mgr.call("return_to_editor")
