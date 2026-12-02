class_name KeybindManager
extends RefCounted

## Manages interactive keybind rebinding for P1, P2, and System controls.
## Persists custom bindings in user://save_data.cfg ([keybinds] section),
## updates InputMap live (preserving deadzone = 0.5 and physical_keycode),
## handles duplicate-key conflicts via smart swap, and notifies UI subscribers.

const SAVE_PATH := "user://save_data.cfg"
const SECTION := "keybinds"
const DEFAULT_DEADZONE := 0.5

const ACTIONS: Array[StringName] = [
	&"p1_left",
	&"p1_right",
	&"p1_jump",
	&"p1_action",
	&"p2_left",
	&"p2_right",
	&"p2_jump",
	&"p2_action",
	&"game_restart_checkpoint",
	&"game_pause",
]

const ACTION_LABEL_KEYS := {
	&"p1_left": "keybind_p1_left",
	&"p1_right": "keybind_p1_right",
	&"p1_jump": "keybind_p1_jump",
	&"p1_action": "keybind_p1_action",
	&"p2_left": "keybind_p2_left",
	&"p2_right": "keybind_p2_right",
	&"p2_jump": "keybind_p2_jump",
	&"p2_action": "keybind_p2_action",
	&"game_restart_checkpoint": "keybind_restart",
	&"game_pause": "keybind_pause",
}

const DEFAULTS := {
	&"p1_left": [KEY_A],
	&"p1_right": [KEY_D],
	&"p1_jump": [KEY_W, KEY_SPACE],
	&"p1_action": [KEY_S],
	&"p2_left": [KEY_LEFT],
	&"p2_right": [KEY_RIGHT],
	&"p2_jump": [KEY_UP],
	&"p2_action": [KEY_DOWN],
	&"game_restart_checkpoint": [KEY_R],
	&"game_pause": [KEY_ESCAPE],
}

const FORBIDDEN_KEYS: Array[int] = [
	KEY_NONE,
	KEY_UNKNOWN,
	KEY_META,
	KEY_CAPSLOCK,
	KEY_NUMLOCK,
	KEY_SCROLLLOCK,
	KEY_PRINT,
	KEY_PAUSE,
	KEY_SYSREQ,
	KEY_MENU,
]

static var _loaded_from_disk: bool = false
static var _listeners: Array[Callable] = []


static func subscribe(cb: Callable) -> void:
	if not _listeners.has(cb):
		_listeners.append(cb)


static func unsubscribe(cb: Callable) -> void:
	_listeners.erase(cb)


static func _notify_listeners() -> void:
	var alive: Array[Callable] = []
	for cb in _listeners:
		if cb.is_valid():
			alive.append(cb)
			cb.call()
	_listeners = alive


static func is_valid_bind_key(keycode: int) -> bool:
	if keycode <= 0:
		return false
	return not FORBIDDEN_KEYS.has(keycode)


static func extract_event_keycode(event: InputEventKey) -> int:
	if event == null:
		return KEY_NONE
	if event.physical_keycode != KEY_NONE:
		return int(event.physical_keycode)
	return int(event.keycode)


static func default_keys(action: StringName) -> Array[int]:
	var raw: Array = DEFAULTS.get(action, []) as Array
	var out: Array[int] = []
	for k in raw:
		out.append(int(k))
	return out


static func get_action_keys(action: StringName) -> Array[int]:
	var out: Array[int] = []
	if not InputMap.has_action(action):
		return default_keys(action)
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var k := extract_event_keycode(ev as InputEventKey)
			if k != KEY_NONE and not out.has(k):
				out.append(k)
	if out.is_empty():
		return default_keys(action)
	return out


static func _apply_action_keys(action: StringName, keys: Array[int]) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, DEFAULT_DEADZONE)
	else:
		InputMap.action_set_deadzone(action, DEFAULT_DEADZONE)
	InputMap.action_erase_events(action)
	for k in keys:
		if is_valid_bind_key(k):
			var ev := InputEventKey.new()
			ev.physical_keycode = k as Key
			InputMap.action_add_event(action, ev)


static func apply_saved_bindings(path: String = SAVE_PATH, force: bool = false) -> void:
	if _loaded_from_disk and not force and path == SAVE_PATH:
		return
	if path == SAVE_PATH:
		_loaded_from_disk = true
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK or not cfg.has_section(SECTION):
		return
	var loaded_map: Dictionary = {}
	var seen_keys: Dictionary = {}
	for action in ACTIONS:
		var raw_val: Variant = cfg.get_value(SECTION, String(action), null)
		var keys: Array[int] = []
		if raw_val is Array:
			for v in (raw_val as Array):
				var kv := int(v)
				if is_valid_bind_key(kv) and not keys.has(kv) and not seen_keys.has(kv):
					keys.append(kv)
					seen_keys[kv] = action
		elif raw_val is int or raw_val is float:
			var kv := int(raw_val)
			if is_valid_bind_key(kv) and not seen_keys.has(kv):
				keys.append(kv)
				seen_keys[kv] = action
		if not keys.is_empty():
			loaded_map[action] = keys
	if loaded_map.is_empty():
		return
	for action in ACTIONS:
		if loaded_map.has(action):
			_apply_action_keys(action, loaded_map[action] as Array[int])
	_notify_listeners()


static func save_bindings(path: String = SAVE_PATH) -> int:
	var cfg := ConfigFile.new()
	cfg.load(path)
	if cfg.has_section(SECTION):
		cfg.erase_section(SECTION)
	for action in ACTIONS:
		cfg.set_value(SECTION, String(action), get_action_keys(action))
	return cfg.save(path)


static func rebind_action(action: StringName, new_keycode: int, persist: bool = true, path: String = SAVE_PATH) -> Dictionary:
	if not ACTIONS.has(action):
		return {"ok": false, "reason": "unknown_action", "swapped_with": &"", "keycode": new_keycode}
	if not is_valid_bind_key(new_keycode):
		return {"ok": false, "reason": "invalid_key", "swapped_with": &"", "keycode": new_keycode}

	var cur_keys := get_action_keys(action)
	var old_primary := cur_keys[0] if not cur_keys.is_empty() else default_keys(action)[0]

	# Already primary key -> no-op
	if not cur_keys.is_empty() and cur_keys[0] == new_keycode:
		return {"ok": true, "unchanged": true, "swapped_with": &"", "keycode": new_keycode}

	var swapped_with: StringName = &""

	# If new_keycode is already bound to another action, smart-swap with old_primary
	for other in ACTIONS:
		if other == action:
			continue
		var other_keys := get_action_keys(other)
		var hit_idx := other_keys.find(new_keycode)
		if hit_idx != -1:
			swapped_with = other
			if is_valid_bind_key(old_primary) and not other_keys.has(old_primary):
				other_keys[hit_idx] = old_primary
			else:
				other_keys.remove_at(hit_idx)
			if other_keys.is_empty():
				other_keys.append(old_primary)
			_apply_action_keys(other, other_keys)
			break

	# Build updated key list for target action
	var next_keys: Array[int] = [new_keycode]
	if cur_keys.size() > 1:
		var secondary := cur_keys[1]
		if secondary == new_keycode:
			# Swap primary and secondary within same action (e.g., W and Space)
			if is_valid_bind_key(old_primary) and old_primary != new_keycode:
				next_keys.append(old_primary)
		else:
			next_keys.append(secondary)

	_apply_action_keys(action, next_keys)
	if persist:
		save_bindings(path)
	_notify_listeners()
	return {"ok": true, "unchanged": false, "swapped_with": swapped_with, "keycode": new_keycode}


static func reset_to_defaults(persist: bool = true, path: String = SAVE_PATH) -> void:
	for action in ACTIONS:
		_apply_action_keys(action, default_keys(action))
	if persist:
		var cfg := ConfigFile.new()
		if cfg.load(path) == OK and cfg.has_section(SECTION):
			cfg.erase_section(SECTION)
			cfg.save(path)
	_notify_listeners()


static func key_label(keycode: int) -> String:
	match keycode:
		KEY_LEFT:
			return "Left"
		KEY_RIGHT:
			return "Right"
		KEY_UP:
			return "Up"
		KEY_DOWN:
			return "Down"
		KEY_SPACE:
			return "Space"
		KEY_ESCAPE:
			return "Esc"
		KEY_ENTER, KEY_KP_ENTER:
			return "Enter"
		KEY_SHIFT:
			return "Shift"
		KEY_CTRL:
			return "Ctrl"
		KEY_ALT:
			return "Alt"
		KEY_TAB:
			return "Tab"
		KEY_BACKSPACE:
			return "Bksp"
		_:
			var s := OS.get_keycode_string(keycode as Key)
			return s if s != "" else "?"


static func action_keys_label(action: StringName) -> String:
	var keys := get_action_keys(action)
	var parts: PackedStringArray = []
	for k in keys:
		parts.append(key_label(k))
	return " / ".join(parts)


static func action_display_name(action: StringName) -> String:
	var k := str(ACTION_LABEL_KEYS.get(action, String(action)))
	return LocalePack.tr_key(k)


static func build_controls_hint() -> String:
	return LocalePack.tr_key("controls_hint_fmt", [
		"%s/%s" % [action_keys_label(&"p1_left"), action_keys_label(&"p1_right")],
		action_keys_label(&"p1_jump"),
		action_keys_label(&"p1_action"),
		"%s/%s" % [action_keys_label(&"p2_left"), action_keys_label(&"p2_right")],
		action_keys_label(&"p2_jump"),
		action_keys_label(&"p2_action"),
		action_keys_label(&"game_restart_checkpoint"),
	])


static func build_dance_hint() -> String:
	return LocalePack.tr_key("menu_dance_hint_fmt", [
		action_keys_label(&"p1_jump"),
		action_keys_label(&"p2_jump"),
	])
