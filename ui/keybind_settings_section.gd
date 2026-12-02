class_name KeybindSettingsSection
extends VBoxContainer

## Reusable interactive keybind rebinding UI section.
## Works in both MainMenu SettingsPanel and PauseMenu SettingsPanel.

const KeybindMgr = preload("res://resources/keybind_manager.gd")

var save_path: String = KeybindMgr.SAVE_PATH

var _listening_action: StringName = &""
var _title_label: Label = null
var _reset_btn: Button = null
var _status_label: Label = null
var _p1_header: Label = null
var _p2_header: Label = null
var _action_labels: Dictionary = {}
var _action_buttons: Dictionary = {}
var _status_timer: float = 0.0

var _locale_cb: Callable
var _theme_cb: Callable
var _keybind_cb: Callable


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_build_ui()
	_locale_cb = Callable(self, "_on_locale_changed")
	_theme_cb = Callable(self, "_on_theme_changed")
	_keybind_cb = Callable(self, "_on_keybinds_changed")
	LocalePack.subscribe(_locale_cb)
	UiThemeManager.subscribe(_theme_cb)
	KeybindMgr.subscribe(_keybind_cb)
	_refresh_locale()
	_refresh_theme()
	_refresh_buttons()


func _exit_tree() -> void:
	if _locale_cb.is_valid():
		LocalePack.unsubscribe(_locale_cb)
	if _theme_cb.is_valid():
		UiThemeManager.unsubscribe(_theme_cb)
	if _keybind_cb.is_valid():
		KeybindMgr.unsubscribe(_keybind_cb)


func _process(delta: float) -> void:
	if _status_timer > 0.0 and _listening_action == &"":
		_status_timer = maxf(0.0, _status_timer - delta)
		if _status_timer <= 0.0 and _status_label != null:
			_status_label.text = ""


func _build_ui() -> void:
	var sep := HSeparator.new()
	add_child(sep)

	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 12)
	add_child(header_row)

	_title_label = Label.new()
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.add_theme_font_size_override("font_size", 19)
	header_row.add_child(_title_label)

	_reset_btn = Button.new()
	_reset_btn.name = "ResetKeybindsBtn"
	_reset_btn.custom_minimum_size = Vector2(165, 34)
	_reset_btn.add_theme_font_size_override("font_size", 15)
	_reset_btn.pressed.connect(reset_defaults)
	header_row.add_child(_reset_btn)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 20)
	add_child(cols)

	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 6)
	cols.add_child(left_col)

	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 6)
	cols.add_child(right_col)

	_p1_header = Label.new()
	_p1_header.add_theme_font_size_override("font_size", 15)
	_p1_header.add_theme_color_override("font_color", Color(0.32, 0.95, 1.0, 1.0))
	left_col.add_child(_p1_header)

	_p2_header = Label.new()
	_p2_header.add_theme_font_size_override("font_size", 15)
	_p2_header.add_theme_color_override("font_color", Color(1.0, 0.68, 0.25, 1.0))
	right_col.add_child(_p2_header)

	var left_actions: Array[StringName] = [&"p1_left", &"p1_right", &"p1_jump", &"p1_action", &"game_restart_checkpoint"]
	var right_actions: Array[StringName] = [&"p2_left", &"p2_right", &"p2_jump", &"p2_action", &"game_pause"]

	for a in left_actions:
		left_col.add_child(_make_action_row(a))
	for a in right_actions:
		right_col.add_child(_make_action_row(a))

	_status_label = Label.new()
	_status_label.name = "KeybindStatusLabel"
	_status_label.custom_minimum_size = Vector2(0, 22)
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_status_label)


func _make_action_row(action: StringName) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Row_" + String(action)
	row.add_theme_constant_override("separation", 8)

	var lbl := Label.new()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", Color(0.86, 0.95, 1.0, 0.95))
	row.add_child(lbl)
	_action_labels[action] = lbl

	var btn := Button.new()
	btn.name = "BindBtn_" + String(action)
	btn.custom_minimum_size = Vector2(118, 34)
	btn.add_theme_font_size_override("font_size", 15)
	var act := action
	btn.pressed.connect(func() -> void: begin_capture(act))
	row.add_child(btn)
	_action_buttons[action] = btn

	return row


func is_capturing() -> bool:
	return _listening_action != &""


func begin_capture(action: StringName) -> void:
	if not KeybindMgr.ACTIONS.has(action):
		return
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_sfx", "click")
	_listening_action = action
	_refresh_buttons()
	if _status_label != null:
		_status_label.text = LocalePack.tr_key("keybind_press_any")
		_status_label.add_theme_color_override("font_color", UiThemeManager.accent_color())


func _release_bind_button_focus(action: StringName) -> void:
	var btn := _action_buttons.get(action, null) as Button
	if btn != null and btn.has_focus():
		btn.release_focus()


func cancel_capture() -> void:
	if _listening_action == &"":
		return
	var prev := _listening_action
	_listening_action = &""
	_release_bind_button_focus(prev)
	_refresh_buttons()
	_show_status(LocalePack.tr_key("keybind_cancelled"), Color(0.75, 0.85, 0.95, 0.9))


func apply_captured_key(keycode: int) -> Dictionary:
	if _listening_action == &"":
		return {"ok": false, "reason": "not_capturing"}
	var target := _listening_action
	var res := KeybindMgr.rebind_action(target, keycode, true, save_path)
	_listening_action = &""
	_release_bind_button_focus(target)
	_refresh_buttons()
	var audio := get_node_or_null("/root/AudioManager")
	if not bool(res.get("ok", false)):
		if audio != null:
			audio.call("play_sfx", "death")
		_show_status(LocalePack.tr_key("keybind_invalid"), Color(1.0, 0.45, 0.45))
		return res
	if audio != null:
		audio.call("play_sfx", "click")
	var swapped: StringName = res.get("swapped_with", &"") as StringName
	if swapped != &"":
		_show_status(
			LocalePack.tr_key("keybind_swapped_msg", [
				KeybindMgr.key_label(keycode),
				KeybindMgr.action_display_name(swapped),
			]),
			Color(1.0, 0.84, 0.32)
		)
	else:
		_show_status(
			LocalePack.tr_key("keybind_bound_msg", [
				KeybindMgr.action_display_name(target),
				KeybindMgr.key_label(keycode),
			]),
			Color(0.4, 1.0, 0.72)
		)
	return res


func reset_defaults() -> void:
	_listening_action = &""
	KeybindMgr.reset_to_defaults(true, save_path)
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_sfx", "click")
	_refresh_buttons()
	_show_status(LocalePack.tr_key("keybind_reset_done"), Color(0.4, 1.0, 0.72))


func _input(event: InputEvent) -> void:
	if _listening_action == &"" or not is_visible_in_tree():
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		var vp := get_viewport()
		if ke.echo:
			if vp != null:
				vp.set_input_as_handled()
			return
		if not ke.pressed:
			return
		if vp != null:
			vp.set_input_as_handled()
		var kc := KeybindMgr.extract_event_keycode(ke)
		if kc == KEY_ESCAPE:
			cancel_capture()
			return
		apply_captured_key(kc)


func _show_status(msg: String, col: Color) -> void:
	if _status_label != null:
		_status_label.text = msg
		_status_label.add_theme_color_override("font_color", col)
		_status_timer = 3.0


func _on_locale_changed(_loc: String) -> void:
	_refresh_locale()
	_refresh_buttons()


func _on_theme_changed(_tid: String) -> void:
	_refresh_theme()
	_refresh_buttons()


func _on_keybinds_changed() -> void:
	_refresh_buttons()


func _refresh_locale() -> void:
	if _title_label != null:
		_title_label.text = LocalePack.tr_key("settings_keybinds")
	if _reset_btn != null:
		_reset_btn.text = LocalePack.tr_key("keybind_reset")
	if _p1_header != null:
		_p1_header.text = LocalePack.tr_key("keybind_group_p1")
	if _p2_header != null:
		_p2_header.text = LocalePack.tr_key("keybind_group_p2")
	for action in _action_labels.keys():
		var lbl := _action_labels[action] as Label
		if lbl != null:
			lbl.text = KeybindMgr.action_display_name(action as StringName)


func _refresh_theme() -> void:
	if _title_label != null:
		_title_label.add_theme_color_override("font_color", UiThemeManager.accent_color())


func _refresh_buttons() -> void:
	var accent := UiThemeManager.accent_color()
	for action in _action_buttons.keys():
		var btn := _action_buttons[action] as Button
		if btn == null:
			continue
		var act := action as StringName
		if _listening_action == act:
			btn.text = LocalePack.tr_key("keybind_listening")
			btn.modulate = accent.lerp(Color.WHITE, 0.25)
		else:
			btn.text = KeybindMgr.action_keys_label(act)
			btn.modulate = Color.WHITE
