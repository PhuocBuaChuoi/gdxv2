class_name GdxEditorInspector
extends VBoxContainer

## Dynamic property inspector for the currently selected spawn or placed object in EditorCanvas.

signal property_changed(push_history: bool)
signal request_link_wire(uid: String, mode_name: String)
signal request_rotate()
signal request_duplicate()
signal request_delete()

var _canvas: EditorCanvas = null
var _building: bool = false


func bind_canvas(canvas: EditorCanvas) -> void:
	_canvas = canvas
	rebuild()


func _vec2_from(raw: Variant, fallback: Vector2) -> Vector2:
	if raw is Array:
		var arr := raw as Array
		if arr.size() >= 2:
			return Vector2(float(arr[0]), float(arr[1]))
	return fallback


func _vec2i_from(raw: Variant, fallback: Vector2i) -> Vector2i:
	if raw is Array:
		var arr := raw as Array
		if arr.size() >= 2:
			return Vector2i(int(arr[0]), int(arr[1]))
	return fallback


func rebuild() -> void:
	_building = true
	for c in get_children():
		remove_child(c)
		c.queue_free()

	if _canvas == null or _canvas.selected_id == "":
		_show_empty_hint()
		_building = false
		return

	var sid := _canvas.selected_id
	if sid == "spawn_p1" or sid == "spawn_p2":
		_add_header("Spawn P1" if sid == "spawn_p1" else "Spawn P2")
		var sp := _vec2_from(_canvas.level_data.get(sid, [144.0, 384.0]), Vector2(144.0, 384.0))
		_add_vec2_row(LocalePack.tr_key("ed_insp_pos"), sp, func(v: Vector2) -> void:
			_canvas.level_data[sid] = [v.x, v.y]
			_canvas.rebuild_all()
			property_changed.emit(true)
		)
		_building = false
		return

	var obj := _canvas.find_object(sid)
	if obj.is_empty():
		_show_empty_hint()
		_building = false
		return

	var obj_type := str(obj.get("type", ""))
	if not (obj.get("props") is Dictionary):
		obj["props"] = {}
	var props := obj["props"] as Dictionary
	_add_header("%s" % obj_type)

	var p_vec := _vec2_from(obj.get("pos", [0.0, 0.0]), Vector2.ZERO)
	_add_vec2_row(LocalePack.tr_key("ed_insp_pos"), p_vec, func(v: Vector2) -> void:
		obj["pos"] = [v.x, v.y]
		_canvas.rebuild_all()
		property_changed.emit(true)
	)

	match obj_type:
		"SpikeHazard":
			_add_enum_row(LocalePack.tr_key("ed_prop_hazard_type"), ["NEUTRAL", "CYAN_SAFE_P1", "ORANGE_SAFE_P2"], int(props.get("hazard_type", 0)), func(v: int) -> void:
				props["hazard_type"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_spin_row(LocalePack.tr_key("ed_prop_tile_count"), 1.0, 16.0, 1.0, float(props.get("tile_count", 2)), func(v: float) -> void:
				props["tile_count"] = int(v)
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_enum_row(LocalePack.tr_key("ed_prop_orientation"), ["UP", "DOWN", "LEFT", "RIGHT"], int(props.get("orientation", 0)), func(v: int) -> void:
				props["orientation"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
		"LaserHazard":
			_add_enum_row(LocalePack.tr_key("ed_prop_hazard_type"), ["NEUTRAL", "CYAN_SAFE_P1", "ORANGE_SAFE_P2"], int(props.get("hazard_type", 0)), func(v: int) -> void:
				props["hazard_type"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_spin_row(LocalePack.tr_key("ed_prop_period"), 0.2, 10.0, 0.1, float(props.get("period", 2.0)), func(v: float) -> void:
				props["period"] = v
				property_changed.emit(true)
			)
			_add_spin_row(LocalePack.tr_key("ed_prop_duty"), 0.0, 1.0, 0.05, float(props.get("duty", 0.5)), func(v: float) -> void:
				props["duty"] = v
				property_changed.emit(true)
			)
			_add_check_row(LocalePack.tr_key("ed_prop_start_on"), bool(props.get("start_on", true)), func(v: bool) -> void:
				props["start_on"] = v
				property_changed.emit(true)
			)
		"FormPortal":
			var forms := ["CUBE", "SHIP", "UFO", "DASH"]
			var f_idx := maxi(0, forms.find(str(props.get("target_form", "CUBE"))))
			_add_enum_row(LocalePack.tr_key("ed_prop_target_form"), forms, f_idx, func(v: int) -> void:
				props["target_form"] = forms[v]
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			var players := ["BOTH", "P1_ONLY", "P2_ONLY"]
			var p_idx := maxi(0, players.find(str(props.get("allowed_player", "BOTH"))))
			_add_enum_row(LocalePack.tr_key("ed_prop_allowed_player"), players, p_idx, func(v: int) -> void:
				props["allowed_player"] = players[v]
				property_changed.emit(true)
			)
		"GravityPortal":
			_add_enum_row(LocalePack.tr_key("ed_prop_direction_mode"), ["FIXED", "TOGGLE"], int(props.get("direction_mode", 1)), func(v: int) -> void:
				props["direction_mode"] = v
				property_changed.emit(true)
			)
			var dir_idx := 1 if int(props.get("target_direction", -1)) >= 0 else 0
			_add_enum_row(LocalePack.tr_key("ed_prop_target_direction"), ["Inverted (-1)", "Normal (+1)"], dir_idx, func(v: int) -> void:
				props["target_direction"] = 1 if v == 1 else -1
				property_changed.emit(true)
			)
			var g_players := ["BOTH", "P1_ONLY", "P2_ONLY"]
			var gp_idx := maxi(0, g_players.find(str(props.get("allowed_player", "BOTH"))))
			_add_enum_row(LocalePack.tr_key("ed_prop_allowed_player"), g_players, gp_idx, func(v: int) -> void:
				props["allowed_player"] = g_players[v]
				property_changed.emit(true)
			)
			_add_check_row(LocalePack.tr_key("ed_prop_one_shot"), bool(props.get("one_shot", false)), func(v: bool) -> void:
				props["one_shot"] = v
				property_changed.emit(true)
			)
		"JumpPad":
			_add_enum_row(LocalePack.tr_key("ed_prop_pad_type"), ["YELLOW", "PINK", "RED"], int(props.get("pad_type", 0)), func(v: int) -> void:
				props["pad_type"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
		"JumpOrb":
			_add_enum_row(LocalePack.tr_key("ed_prop_orb_type"), ["YELLOW", "BLUE", "DASH"], int(props.get("orb_type", 0)), func(v: int) -> void:
				props["orb_type"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
		"PressureButton":
			_add_enum_row(LocalePack.tr_key("ed_prop_mode"), ["HOLD", "TOGGLE", "SIMULTANEOUS"], int(props.get("mode", 0)), func(v: int) -> void:
				props["mode"] = v
				property_changed.emit(true)
			)
			_add_enum_row(LocalePack.tr_key("ed_prop_activator"), ["ANY", "P1_ONLY", "P2_ONLY", "HEAVY_BLOCK"], int(props.get("activator", 0)), func(v: int) -> void:
				props["activator"] = v
				property_changed.emit(true)
			)
			_add_spin_row(LocalePack.tr_key("ed_prop_pair_window"), 0.1, 3.0, 0.05, float(props.get("pair_window", 0.5)), func(v: float) -> void:
				props["pair_window"] = v
				property_changed.emit(true)
			)
			var pair_btn := Button.new()
			pair_btn.text = LocalePack.tr_key("ed_insp_pair_btn")
			pair_btn.pressed.connect(func() -> void: request_link_wire.emit(sid, "pair"))
			add_child(pair_btn)
			var cur_pair := str(props.get("paired_uid", ""))
			if cur_pair != "":
				var unpair_btn := Button.new()
				unpair_btn.text = LocalePack.tr_key("ed_insp_unpair")
				unpair_btn.pressed.connect(func() -> void:
					var partner := _canvas.find_object(cur_pair)
					if not partner.is_empty() and partner.get("props") is Dictionary:
						(partner["props"] as Dictionary)["paired_uid"] = ""
					props["paired_uid"] = ""
					_canvas.rebuild_all()
					property_changed.emit(true)
					rebuild()
				)
				add_child(unpair_btn)
		"MechanizedPlatform":
			var off := _vec2_from(props.get("move_offset", [0.0, -96.0]), Vector2(0.0, -96.0))
			_add_vec2_row("Offset", off, func(v: Vector2) -> void:
				props["move_offset"] = [v.x, v.y]
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_spin_row(LocalePack.tr_key("ed_prop_speed"), 20.0, 500.0, 10.0, float(props.get("speed", 140.0)), func(v: float) -> void:
				props["speed"] = v
				property_changed.emit(true)
			)
			_add_check_row(LocalePack.tr_key("ed_prop_require_all"), bool(props.get("require_all", false)), func(v: bool) -> void:
				props["require_all"] = v
				property_changed.emit(true)
			)
			_add_wire_controls(sid, props)
		"EnergyGate":
			var gs := _vec2i_from(props.get("gate_size", [2, 3]), Vector2i(2, 3))
			_add_spin_row(LocalePack.tr_key("ed_prop_gate_w"), 1.0, 8.0, 1.0, float(gs.x), func(v: float) -> void:
				var cur := _vec2i_from(props.get("gate_size", [2, 3]), Vector2i(2, 3))
				props["gate_size"] = [int(v), cur.y]
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_spin_row(LocalePack.tr_key("ed_prop_gate_h"), 1.0, 8.0, 1.0, float(gs.y), func(v: float) -> void:
				var cur := _vec2i_from(props.get("gate_size", [2, 3]), Vector2i(2, 3))
				props["gate_size"] = [cur.x, int(v)]
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_spin_row(LocalePack.tr_key("ed_prop_open_time"), 0.05, 2.0, 0.05, float(props.get("open_time", 0.18)), func(v: float) -> void:
				props["open_time"] = v
				property_changed.emit(true)
			)
			_add_check_row(LocalePack.tr_key("ed_prop_require_all"), bool(props.get("require_all", true)), func(v: bool) -> void:
				props["require_all"] = v
				property_changed.emit(true)
			)
			_add_wire_controls(sid, props)
		"BreakableDashBlock":
			var bs := _vec2i_from(props.get("block_size", [1, 3]), Vector2i(1, 3))
			_add_spin_row(LocalePack.tr_key("ed_prop_block_w"), 1.0, 6.0, 1.0, float(bs.x), func(v: float) -> void:
				var cur := _vec2i_from(props.get("block_size", [1, 3]), Vector2i(1, 3))
				props["block_size"] = [int(v), cur.y]
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_spin_row(LocalePack.tr_key("ed_prop_block_h"), 1.0, 6.0, 1.0, float(bs.y), func(v: float) -> void:
				var cur := _vec2i_from(props.get("block_size", [1, 3]), Vector2i(1, 3))
				props["block_size"] = [cur.x, int(v)]
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
		"BalancedFloatPair":
			_add_spin_row(LocalePack.tr_key("ed_prop_float_sep"), 48.0, 320.0, 8.0, float(props.get("horizontal_separation", 96.0)), func(v: float) -> void:
				props["horizontal_separation"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_spin_row(LocalePack.tr_key("ed_prop_spring"), 2.0, 60.0, 1.0, float(props.get("spring_strength", 18.0)), func(v: float) -> void:
				props["spring_strength"] = v
				property_changed.emit(true)
			)
			_add_spin_row(LocalePack.tr_key("ed_prop_damping"), 0.5, 25.0, 0.5, float(props.get("damping", 7.0)), func(v: float) -> void:
				props["damping"] = v
				property_changed.emit(true)
			)
		"RestorePoint":
			_add_spin_row(LocalePack.tr_key("ed_prop_checkpoint_order"), 0.0, 20.0, 1.0, float(props.get("checkpoint_order", 1)), func(v: float) -> void:
				props["checkpoint_order"] = int(v)
				property_changed.emit(true)
			)
			_add_check_row(LocalePack.tr_key("ed_prop_require_both"), bool(props.get("require_both_players", false)), func(v: bool) -> void:
				props["require_both_players"] = v
				property_changed.emit(true)
			)
		"DualExitGate":
			_add_spin_row(LocalePack.tr_key("ed_prop_hold_time"), 0.1, 3.0, 0.1, float(props.get("hold_time", 0.5)), func(v: float) -> void:
				props["hold_time"] = v
				property_changed.emit(true)
			)
		"DecoProp":
			_add_enum_row("Asset", ["PYLON", "CRYSTALS", "FOLIAGE", "VINE", "TERMINAL", "ARROW"], int(props.get("prop_type", 0)), func(v: int) -> void:
				props["prop_type"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_check_row(LocalePack.tr_key("ed_prop_flip_h"), bool(props.get("flip_h", false)), func(v: bool) -> void:
				props["flip_h"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
		"GdDecoBlock":
			_add_enum_row("GD Block", ["NEON_GRID", "CHEVRON_CORE", "DIAMOND_REACTOR", "CYBER_PILLAR", "HOLO_FRAME", "CYBER_GEAR"], int(props.get("block_type", 0)), func(v: int) -> void:
				props["block_type"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_spin_row("Scale", 0.25, 4.0, 0.25, float(props.get("block_scale", 1.0)), func(v: float) -> void:
				props["block_scale"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_spin_row("Spin Speed", -12.0, 12.0, 0.2, float(props.get("spin_speed", 0.0)), func(v: float) -> void:
				props["spin_speed"] = v
				property_changed.emit(true)
			)
			_add_spin_row("Pulse", 0.0, 2.0, 0.1, float(props.get("pulse_amount", 0.0)), func(v: float) -> void:
				props["pulse_amount"] = v
				property_changed.emit(true)
			)
			_add_enum_row(LocalePack.tr_key("ed_prop_color_channel"), ["DECO_DEFAULT", "TERRAIN_DEFAULT", "CUSTOM_RGBA"], int(props.get("color_channel", 0)), func(v: int) -> void:
				props["color_channel"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			var gd_col := LevelColorStyle.color_from_variant(props.get("custom_color", null), LevelColorStyle.DEFAULT_DECO_COLOR)
			_add_color_row(LocalePack.tr_key("ed_prop_custom_rgba"), gd_col, func(c: Color) -> void:
				props["custom_color"] = LevelColorStyle.color_to_array(c)
				props["color_channel"] = 2
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
		"ColorTrigger":
			_add_enum_row(LocalePack.tr_key("ed_prop_trigger_cond"), ["ON_TOUCH", "ON_BUTTON", "ON_FORM", "ON_CHECKPOINT", "ON_TIME"], int(props.get("condition_type", 0)), func(v: int) -> void:
				props["condition_type"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_enum_row(LocalePack.tr_key("ed_prop_color_target"), ["TERRAIN", "DECO", "ALL"], int(props.get("target_channel", 2)), func(v: int) -> void:
				props["target_channel"] = v
				property_changed.emit(true)
			)
			var tc := LevelColorStyle.color_from_variant(props.get("target_color", null), Color(1.0, 0.25, 0.45, 1.0))
			_add_color_row(LocalePack.tr_key("ed_prop_target_rgba"), tc, func(c: Color) -> void:
				props["target_color"] = LevelColorStyle.color_to_array(c)
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_spin_row(LocalePack.tr_key("ed_prop_fade_time"), 0.0, 8.0, 0.05, float(props.get("duration", 0.45)), func(v: float) -> void:
				props["duration"] = v
				property_changed.emit(true)
			)
			_add_check_row(LocalePack.tr_key("ed_prop_one_shot"), bool(props.get("one_shot", true)), func(v: bool) -> void:
				props["one_shot"] = v
				property_changed.emit(true)
			)
			_add_check_row("Revert on Release", bool(props.get("revert_on_release", false)), func(v: bool) -> void:
				props["revert_on_release"] = v
				property_changed.emit(true)
			)
			var c_players := ["BOTH", "P1_ONLY", "P2_ONLY"]
			_add_enum_row(LocalePack.tr_key("ed_prop_allowed_player"), c_players, maxi(0, c_players.find(str(props.get("required_player", "BOTH")))), func(v: int) -> void:
				props["required_player"] = c_players[v]
				property_changed.emit(true)
			)
			var c_forms := ["CUBE", "SHIP", "UFO", "DASH"]
			_add_enum_row(LocalePack.tr_key("ed_prop_target_form"), c_forms, maxi(0, c_forms.find(str(props.get("required_form", "SHIP")))), func(v: int) -> void:
				props["required_form"] = c_forms[v]
				property_changed.emit(true)
			)
			_add_spin_row("Trigger Time (s)", 0.0, 120.0, 0.5, float(props.get("trigger_time", 3.0)), func(v: float) -> void:
				props["trigger_time"] = v
				property_changed.emit(true)
			)
			_add_spin_row("Zone Height (px)", 48.0, 960.0, 24.0, float(props.get("zone_height", 192.0)), func(v: float) -> void:
				props["zone_height"] = v
				_canvas.rebuild_all()
				property_changed.emit(true)
			)
			_add_wire_controls(sid, props)
		"ControlSign":
			var l := Label.new()
			l.text = LocalePack.tr_key("ed_prop_sign_text")
			add_child(l)
			var te := TextEdit.new()
			var initial_txt := str(props.get("text", "P1 & P2 CO-OP!"))
			te.text = initial_txt
			te.custom_minimum_size = Vector2(0, 84)
			te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			te.set_meta("committed_text", initial_txt)
			te.text_changed.connect(func() -> void:
				if _building: return
				props["text"] = te.text
				_canvas.rebuild_all()
				property_changed.emit(false)
			)
			var commit_fn := func() -> void:
				if _building: return
				var prev_txt := str(te.get_meta("committed_text", ""))
				if te.text != prev_txt:
					te.set_meta("committed_text", te.text)
					props["text"] = te.text
					property_changed.emit(true)
			te.focus_exited.connect(commit_fn)
			add_child(te)
			_add_spin_row(LocalePack.tr_key("ed_prop_font_size"), 10.0, 36.0, 1.0, float(props.get("font_size", 16)), func(v: float) -> void:
				props["font_size"] = int(v)
				_canvas.rebuild_all()
				property_changed.emit(true)
			)

	if obj_type in ["PressureButton", "JumpPad", "LaserHazard", "FormPortal", "GravityPortal", "DecoProp", "GdDecoBlock"]:
		var rot_vals := [0, 90, 180, 270]
		var cur_rot := posmod(int(roundf(float(props.get("rotation_deg", 0.0)))), 360)
		var r_idx := maxi(0, rot_vals.find(cur_rot))
		_add_enum_row(LocalePack.tr_key("ed_prop_rotation"), ["0°", "90°", "180°", "270°"], r_idx, func(v: int) -> void:
			props["rotation_deg"] = rot_vals[v]
			_canvas.rebuild_all()
			property_changed.emit(true)
		)

	var sep := HSeparator.new()
	add_child(sep)
	if obj_type in ["SpikeHazard", "DecoProp", "GdDecoBlock", "PressureButton", "JumpPad", "LaserHazard", "FormPortal", "GravityPortal"]:
		var rbtn := Button.new()
		rbtn.text = LocalePack.tr_key("ed_insp_rotate")
		rbtn.pressed.connect(func() -> void: request_rotate.emit())
		add_child(rbtn)
	var dbtn := Button.new()
	dbtn.text = LocalePack.tr_key("ed_insp_duplicate")
	dbtn.pressed.connect(func() -> void: request_duplicate.emit())
	add_child(dbtn)
	var del_btn := Button.new()
	del_btn.text = LocalePack.tr_key("ed_insp_delete")
	del_btn.pressed.connect(func() -> void: request_delete.emit())
	add_child(del_btn)

	_building = false


func _show_empty_hint() -> void:
	var empty_lbl := Label.new()
	empty_lbl.text = LocalePack.tr_key("ed_insp_none")
	empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	empty_lbl.add_theme_font_size_override("font_size", 15)
	empty_lbl.add_theme_color_override("font_color", Color(0.76, 0.88, 0.98, 0.9))
	add_child(empty_lbl)


func _add_wire_controls(sid: String, props: Dictionary) -> void:
	var links_raw: Variant = props.get("linked_uids", [])
	var links: Array = links_raw if links_raw is Array else []
	var lbl := Label.new()
	lbl.text = LocalePack.tr_key("ed_insp_links", [links.size()])
	lbl.add_theme_font_size_override("font_size", 15)
	add_child(lbl)
	var link_btn := Button.new()
	link_btn.text = LocalePack.tr_key("ed_insp_link_btn")
	link_btn.pressed.connect(func() -> void: request_link_wire.emit(sid, "trigger"))
	add_child(link_btn)
	if not links.is_empty():
		var clr := Button.new()
		clr.text = LocalePack.tr_key("ed_insp_clear_links")
		clr.pressed.connect(func() -> void:
			props["linked_uids"] = []
			_canvas.rebuild_all()
			property_changed.emit(true)
			rebuild()
		)
		add_child(clr)


func _add_header(title_text: String) -> void:
	var lbl := Label.new()
	lbl.text = title_text
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", Color(0.3, 0.95, 1.0))
	add_child(lbl)


func _add_vec2_row(label_text: String, val: Vector2, on_change: Callable) -> void:
	var l := Label.new()
	l.text = label_text
	l.add_theme_font_size_override("font_size", 14)
	add_child(l)
	var row := HBoxContainer.new()
	var sx := SpinBox.new()
	sx.min_value = -2000
	sx.max_value = 8000
	sx.step = 1.0
	sx.value = val.x
	sx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sy := SpinBox.new()
	sy.min_value = -2000
	sy.max_value = 3000
	sy.step = 1.0
	sy.value = val.y
	sy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sx.value_changed.connect(func(nx: float) -> void:
		if not _building: on_change.call(Vector2(nx, sy.value))
	)
	sy.value_changed.connect(func(ny: float) -> void:
		if not _building: on_change.call(Vector2(sx.value, ny))
	)
	row.add_child(sx)
	row.add_child(sy)
	add_child(row)


func _add_spin_row(label_text: String, min_v: float, max_v: float, step_v: float, val: float, on_change: Callable) -> void:
	var l := Label.new()
	l.text = label_text
	l.add_theme_font_size_override("font_size", 14)
	add_child(l)
	var sb := SpinBox.new()
	sb.min_value = min_v
	sb.max_value = max_v
	sb.step = step_v
	sb.value = val
	sb.value_changed.connect(func(nv: float) -> void:
		if not _building: on_change.call(nv)
	)
	add_child(sb)


func _add_enum_row(label_text: String, items: Array, selected: int, on_change: Callable) -> void:
	var l := Label.new()
	l.text = label_text
	l.add_theme_font_size_override("font_size", 14)
	add_child(l)
	var ob := OptionButton.new()
	for it in items:
		ob.add_item(str(it))
	ob.selected = clampi(selected, 0, maxi(items.size() - 1, 0))
	ob.item_selected.connect(func(idx: int) -> void:
		if not _building: on_change.call(idx)
	)
	add_child(ob)


func _add_check_row(label_text: String, checked: bool, on_change: Callable) -> void:
	var cb := CheckBox.new()
	cb.text = label_text
	cb.button_pressed = checked
	cb.toggled.connect(func(nv: bool) -> void:
		if not _building: on_change.call(nv)
	)
	add_child(cb)


func _add_color_row(label_text: String, val: Color, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var l := Label.new()
	l.text = label_text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", 14)
	row.add_child(l)
	var cpb := ColorPickerButton.new()
	cpb.edit_alpha = true
	cpb.color = val
	cpb.custom_minimum_size = Vector2(68, 28)
	cpb.color_changed.connect(func(nc: Color) -> void:
		if not _building: on_change.call(nc)
	)
	row.add_child(cpb)
	add_child(row)
