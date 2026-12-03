class_name LevelEditor
extends Control

## Dedicated Custom Level Editor: drag-and-drop Palette, live auto-tiled Canvas,
## camera pan/zoom & minimap navigation, flexible grid & snap controls, wire linking,
## dynamic Inspector, Undo/Redo, .gdx.json save/export & F5 Playtest.

const HUB_SCENE := "res://ui/custom_levels_hub.tscn"
const GRID_PRESETS: Array[Vector2i] = [Vector2i(48, 12), Vector2i(64, 12), Vector2i(80, 14), Vector2i(96, 16), Vector2i(128, 20)]
const SNAP_STEPS: Array[float] = [48.0, 24.0, 12.0, 1.0]
const FORMS: Array[String] = ["CUBE", "SHIP", "UFO", "DASH"]
const MAX_HISTORY := 50

var level_data: Dictionary = {}
var source_path: String = ""
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
var _name_committed: String = ""
var _dim_committed: float = 0.55
var _syncing_ui: bool = false

@onready var _name_edit: LineEdit = $RootVBox/TopBar/TopVBox/TopRow/NameEdit
@onready var _cols_spin: SpinBox = $RootVBox/TopBar/TopVBox/TopRow/ColsSpin
@onready var _rows_spin: SpinBox = $RootVBox/TopBar/TopVBox/TopRow/RowsSpin
@onready var _size_opt: OptionButton = $RootVBox/TopBar/TopVBox/TopRow/SizeOpt
@onready var _template_opt: OptionButton = $RootVBox/TopBar/TopVBox/TopRow/TemplateOpt
@onready var _bg_opt: OptionButton = $RootVBox/TopBar/TopVBox/TopRow/BgOpt
@onready var _dim_slider: HSlider = $RootVBox/TopBar/TopVBox/TopRow/DimSlider
@onready var _snap_opt: OptionButton = $RootVBox/TopBar/TopVBox/TopRow/SnapOpt
@onready var _p1_opt: OptionButton = $RootVBox/TopBar/TopVBox/TopRow/P1Opt
@onready var _p2_opt: OptionButton = $RootVBox/TopBar/TopVBox/TopRow/P2Opt

@onready var _undo_btn: Button = $RootVBox/TopBar/TopVBox/ActionRow/UndoBtn
@onready var _redo_btn: Button = $RootVBox/TopBar/TopVBox/ActionRow/RedoBtn
@onready var _grid_btn: Button = $RootVBox/TopBar/TopVBox/ActionRow/GridBtn
@onready var _wires_btn: Button = $RootVBox/TopBar/TopVBox/ActionRow/WiresBtn
@onready var _clear_btn: Button = $RootVBox/TopBar/TopVBox/ActionRow/ClearBtn
@onready var _validate_btn: Button = $RootVBox/TopBar/TopVBox/ActionRow/ValidateBtn
@onready var _playtest_btn: Button = $RootVBox/TopBar/TopVBox/ActionRow/PlaytestBtn
@onready var _save_btn: Button = $RootVBox/TopBar/TopVBox/ActionRow/SaveBtn
@onready var _export_btn: Button = $RootVBox/TopBar/TopVBox/ActionRow/ExportBtn
@onready var _exit_btn: Button = $RootVBox/TopBar/TopVBox/ActionRow/ExitBtn

@onready var _select_btn: Button = $RootVBox/MainHSplit/LeftPanel/LeftVBox/QuickTools/SelectBtn
@onready var _pan_btn: Button = $RootVBox/MainHSplit/LeftPanel/LeftVBox/QuickTools/PanBtn
@onready var _erase_btn: Button = $RootVBox/MainHSplit/LeftPanel/LeftVBox/QuickTools/EraseBtn
@onready var _tabs: TabContainer = $RootVBox/MainHSplit/LeftPanel/LeftVBox/PaletteTabs
@onready var _canvas: EditorCanvas = $RootVBox/MainHSplit/CanvasFrame/EditorCanvas
@onready var _minimap: EditorMinimap = $RootVBox/MainHSplit/CanvasFrame/OverlayHud/MinimapFrame/EditorMinimap
@onready var _inspector: VBoxContainer = $RootVBox/MainHSplit/RightPanel/InspectorScroll/EditorInspector

@onready var _pan_left_btn: Button = $RootVBox/MainHSplit/CanvasFrame/OverlayHud/NavPad/NavRow/PanLeftBtn
@onready var _pan_up_btn: Button = $RootVBox/MainHSplit/CanvasFrame/OverlayHud/NavPad/NavRow/PanUpBtn
@onready var _pan_down_btn: Button = $RootVBox/MainHSplit/CanvasFrame/OverlayHud/NavPad/NavRow/PanDownBtn
@onready var _pan_right_btn: Button = $RootVBox/MainHSplit/CanvasFrame/OverlayHud/NavPad/NavRow/PanRightBtn
@onready var _zoom_out_btn: Button = $RootVBox/MainHSplit/CanvasFrame/OverlayHud/NavPad/NavRow/ZoomOutBtn
@onready var _zoom_reset_btn: Button = $RootVBox/MainHSplit/CanvasFrame/OverlayHud/NavPad/NavRow/ZoomResetBtn
@onready var _zoom_in_btn: Button = $RootVBox/MainHSplit/CanvasFrame/OverlayHud/NavPad/NavRow/ZoomInBtn
@onready var _fit_btn: Button = $RootVBox/MainHSplit/CanvasFrame/OverlayHud/NavPad/NavRow/FitBtn

@onready var _status_lbl: Label = $RootVBox/StatusBar/StatusLabel
@onready var _objects_lbl: Label = $RootVBox/StatusBar/ObjectsLabel
@onready var _grid_info_lbl: Label = $RootVBox/StatusBar/GridInfoLabel
@onready var _zoom_lbl: Label = $RootVBox/StatusBar/ZoomLabel
@onready var _coords_lbl: Label = $RootVBox/StatusBar/CoordsLabel

var _terrain_color_btn: ColorPickerButton = null
var _deco_color_btn: ColorPickerButton = null
var _terrain_color_lbl: Label = null
var _deco_color_lbl: Label = null


func _ready() -> void:
	var mgr := get_node_or_null("/root/LevelManager")
	var pending := mgr.call("consume_pending_editor_state") as Dictionary if mgr != null and mgr.has_method("consume_pending_editor_state") else {}
	var pdata := pending.get("data", {}) as Dictionary
	if not pdata.is_empty():
		level_data = pdata.duplicate(true)
		source_path = str(pending.get("path", ""))
	else:
		level_data = CustomLevelCatalog.default_level_data("Custom Stage 1")
		source_path = ""

	_setup_toolbar_options()
	_setup_color_toolbar()
	_populate_palette()
	_bind_signals()

	_canvas.load_data(level_data, true)
	if _minimap != null:
		_minimap.canvas = _canvas
	_inspector.bind_canvas(_canvas)
	_push_snapshot(level_data)
	_sync_toolbar_from_data()
	_update_telemetry()
	LocalePack.subscribe(Callable(self, "_on_locale_changed"))
	_apply_locale()
	_set_status(LocalePack.tr_key("ed_status_ready"))
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_music")


func _exit_tree() -> void:
	LocalePack.unsubscribe(Callable(self, "_on_locale_changed"))


func _on_locale_changed(_loc: String) -> void:
	_apply_locale()
	_populate_palette()
	_inspector.rebuild()


func _setup_toolbar_options() -> void:
	_size_opt.clear()
	for gp: Vector2i in GRID_PRESETS:
		_size_opt.add_item("%dx%d" % [gp.x, gp.y])
	_refresh_template_options()
	_refresh_bg_options()
	_refresh_snap_options()
	_p1_opt.clear()
	_p2_opt.clear()
	for f: String in FORMS:
		_p1_opt.add_item("P1: " + f)
		_p2_opt.add_item("P2: " + f)


func _setup_color_toolbar() -> void:
	var action_row := get_node_or_null("RootVBox/TopBar/TopVBox/ActionRow") as HBoxContainer
	if action_row == null or _terrain_color_btn != null:
		return
	var sep := VSeparator.new()
	action_row.add_child(sep)
	_terrain_color_lbl = Label.new()
	_terrain_color_lbl.text = "Block:"
	_terrain_color_lbl.add_theme_font_size_override("font_size", 13)
	action_row.add_child(_terrain_color_lbl)
	_terrain_color_btn = ColorPickerButton.new()
	_terrain_color_btn.name = "TerrainColorBtn"
	_terrain_color_btn.edit_alpha = true
	_terrain_color_btn.custom_minimum_size = Vector2(36, 28)
	_terrain_color_btn.color = LevelColorStyle.DEFAULT_TERRAIN_COLOR
	_terrain_color_btn.color_changed.connect(func(c: Color) -> void:
		if _syncing_ui:
			return
		level_data["terrain_color"] = LevelColorStyle.color_to_array(c)
		_canvas.rebuild_all()
	)
	_terrain_color_btn.popup_closed.connect(func() -> void:
		if not _syncing_ui:
			_push_snapshot(level_data)
	)
	action_row.add_child(_terrain_color_btn)

	_deco_color_lbl = Label.new()
	_deco_color_lbl.text = "Deco:"
	_deco_color_lbl.add_theme_font_size_override("font_size", 13)
	action_row.add_child(_deco_color_lbl)
	_deco_color_btn = ColorPickerButton.new()
	_deco_color_btn.name = "DecoColorBtn"
	_deco_color_btn.edit_alpha = true
	_deco_color_btn.custom_minimum_size = Vector2(36, 28)
	_deco_color_btn.color = LevelColorStyle.DEFAULT_DECO_COLOR
	_deco_color_btn.color_changed.connect(func(c: Color) -> void:
		if _syncing_ui:
			return
		level_data["deco_color"] = LevelColorStyle.color_to_array(c)
		_canvas.rebuild_all()
	)
	_deco_color_btn.popup_closed.connect(func() -> void:
		if not _syncing_ui:
			_push_snapshot(level_data)
	)
	action_row.add_child(_deco_color_btn)


func _refresh_template_options() -> void:
	if _template_opt == null:
		return
	_template_opt.clear()
	_template_opt.add_item(LocalePack.tr_key("ed_template"))
	_template_opt.add_item(LocalePack.tr_key("ed_template_blank"))
	for i in range(1, 7):
		_template_opt.add_item(LocalePack.tr_key("ed_template_stage", [i]))
	_template_opt.selected = 0


func _refresh_bg_options() -> void:
	if _bg_opt == null:
		return
	var cur := str(level_data.get("background", "FOREST"))
	_bg_opt.clear()
	var theme_keys := {
		"FOREST": "ed_bg_forest",
		"BRIGHT": "ed_bg_bright",
		"VOLCANO": "ed_bg_volcano",
		"GLACIER": "ed_bg_glacier",
		"NEON_CITY": "ed_bg_city",
	}
	for t: String in CustomLevelCatalog.STAGE_THEMES:
		var k := str(theme_keys.get(t, ""))
		var label := LocalePack.tr_key(k) if k != "" else t
		if label == k:
			label = t
		_bg_opt.add_item(label)
	var idx := CustomLevelCatalog.STAGE_THEMES.find(cur)
	_bg_opt.selected = maxi(0, idx)


func _refresh_snap_options() -> void:
	if _snap_opt == null:
		return
	var prev := _canvas.snap_step if _canvas != null else 24.0
	_snap_opt.clear()
	var prefix := LocalePack.tr_key("ed_snap")
	if prefix == "ed_snap":
		prefix = "Snap"
	var sel_idx := 1
	for i in range(SNAP_STEPS.size()):
		var step: float = float(SNAP_STEPS[i])
		_snap_opt.add_item("%s: %dpx" % [prefix, int(step)])
		if is_equal_approx(prev, step):
			sel_idx = i
	_snap_opt.selected = sel_idx


func _sync_toolbar_from_data() -> void:
	_syncing_ui = true
	var n := str(level_data.get("name", "Custom Stage"))
	_name_edit.text = n
	_name_committed = n
	var cols := clampi(int(level_data.get("grid_cols", 48)), 24, 160)
	var rows := clampi(int(level_data.get("grid_rows", 12)), 10, 32)
	if _cols_spin != null:
		_cols_spin.set_value_no_signal(cols)
	if _rows_spin != null:
		_rows_spin.set_value_no_signal(rows)
	var matched_idx := -1
	for i in range(GRID_PRESETS.size()):
		if GRID_PRESETS[i] == Vector2i(cols, rows):
			matched_idx = i
			break
	_size_opt.selected = matched_idx
	if _bg_opt != null:
		var bg_name := str(level_data.get("background", "FOREST"))
		var bg_idx := CustomLevelCatalog.STAGE_THEMES.find(bg_name)
		_bg_opt.selected = maxi(0, bg_idx)
	var dv := float(level_data.get("dim", 0.55))
	_dim_slider.set_value_no_signal(dv)
	_dim_committed = dv
	_p1_opt.selected = maxi(0, FORMS.find(str(level_data.get("start_form_p1", "CUBE"))))
	_p2_opt.selected = maxi(0, FORMS.find(str(level_data.get("start_form_p2", "CUBE"))))
	if _terrain_color_btn != null:
		_terrain_color_btn.color = LevelColorStyle.color_from_variant(level_data.get("terrain_color", null), LevelColorStyle.DEFAULT_TERRAIN_COLOR)
	if _deco_color_btn != null:
		_deco_color_btn.color = LevelColorStyle.color_from_variant(level_data.get("deco_color", null), LevelColorStyle.DEFAULT_DECO_COLOR)
	_update_toggle_buttons()
	_update_telemetry()
	_syncing_ui = false


func _update_toggle_buttons() -> void:
	if _grid_btn != null and _canvas != null:
		_grid_btn.set_pressed_no_signal(_canvas.show_grid)
	if _wires_btn != null and _canvas != null:
		_wires_btn.set_pressed_no_signal(_canvas.show_wires)
	_update_quick_tool_visuals()


func _update_quick_tool_visuals() -> void:
	if _canvas == null:
		return
	var kind := str(_canvas.active_tool.get("kind", "select"))
	var btns := {"select": _select_btn, "pan": _pan_btn, "erase": _erase_btn}
	for k: String in btns.keys():
		var b := btns[k] as Button
		if b != null:
			b.modulate = Color(0.55, 1.0, 1.0, 1.0) if kind == k else Color(0.88, 0.92, 0.98, 0.9)


func _update_telemetry() -> void:
	if _canvas == null:
		return
	var objs := level_data.get("objects", []) as Array
	var cols := int(level_data.get("grid_cols", 48))
	var rows := int(level_data.get("grid_rows", 12))
	var pct := "%d%%" % int(roundf(_canvas.get_camera_zoom() * 100.0))
	if _objects_lbl != null:
		var obj_txt := LocalePack.tr_key("ed_obj_count", [objs.size()])
		_objects_lbl.text = obj_txt if obj_txt != "ed_obj_count" else ("Obj: %d" % objs.size())
	if _grid_info_lbl != null:
		_grid_info_lbl.text = "%d×%d" % [cols, rows]
	if _zoom_lbl != null:
		_zoom_lbl.text = pct
	if _zoom_reset_btn != null:
		_zoom_reset_btn.text = pct


func _apply_locale() -> void:
	_name_edit.placeholder_text = LocalePack.tr_key("ed_name_placeholder")
	_refresh_template_options()
	_refresh_bg_options()
	_refresh_snap_options()
	_undo_btn.text = LocalePack.tr_key("ed_undo")
	_redo_btn.text = LocalePack.tr_key("ed_redo")
	_grid_btn.text = LocalePack.tr_key("ed_grid")
	if _wires_btn != null:
		_wires_btn.text = LocalePack.tr_key("ed_wires")
	if _clear_btn != null:
		_clear_btn.text = LocalePack.tr_key("ed_clear")
	if _fit_btn != null:
		_fit_btn.text = LocalePack.tr_key("ed_fit")
	_validate_btn.text = LocalePack.tr_key("ed_validate")
	_playtest_btn.text = LocalePack.tr_key("ed_playtest")
	_save_btn.text = LocalePack.tr_key("ed_save")
	_export_btn.text = LocalePack.tr_key("ed_export")
	_exit_btn.text = LocalePack.tr_key("ed_exit")
	_select_btn.text = LocalePack.tr_key("ed_tool_select")
	if _pan_btn != null:
		_pan_btn.text = LocalePack.tr_key("ed_tool_pan")
	_erase_btn.text = LocalePack.tr_key("ed_tool_erase")
	var tab_keys := ["ed_tab_terrain", "ed_tab_hazards", "ed_tab_portals", "ed_tab_mech", "ed_tab_deco"]
	for i in range(mini(_tabs.get_tab_count(), tab_keys.size())):
		_tabs.set_tab_title(i, LocalePack.tr_key(tab_keys[i]))
	_update_telemetry()


func _populate_palette() -> void:
	for tab_idx in range(_tabs.get_tab_count()):
		var scroll := _tabs.get_child(tab_idx) as ScrollContainer
		if scroll == null or scroll.get_child_count() == 0:
			continue
		var vbox := scroll.get_child(0) as VBoxContainer
		for c in vbox.get_children():
			vbox.remove_child(c)
			c.queue_free()
		for item in CustomLevelCatalog.items_for_tab(tab_idx):
			var btn := PaletteItemButton.new()
			btn.setup(item, LocalePack.tr_key(str(item.get("label_key", ""))), str(item.get("icon", "")))
			btn.item_activated.connect(func(d: Dictionary) -> void:
				_canvas.set_tool(d)
				_update_quick_tool_visuals()
				_set_status(LocalePack.tr_key(str(d.get("label_key", ""))))
			)
			vbox.add_child(btn)


func _bind_signals() -> void:
	_name_edit.text_changed.connect(func(nt: String) -> void: level_data["name"] = nt)
	var commit_name := func() -> void:
		if _name_edit.text != _name_committed:
			_name_committed = _name_edit.text
			level_data["name"] = _name_committed
			_push_snapshot(level_data)
	_name_edit.text_submitted.connect(func(_nt: String) -> void:
		commit_name.call()
		_name_edit.release_focus()
	)
	_name_edit.focus_exited.connect(commit_name)
	_cols_spin.value_changed.connect(func(v: float) -> void:
		if not _syncing_ui:
			_apply_grid_dimensions(int(v), int(_rows_spin.value))
	)
	_rows_spin.value_changed.connect(func(v: float) -> void:
		if not _syncing_ui:
			_apply_grid_dimensions(int(_cols_spin.value), int(v))
	)
	_size_opt.item_selected.connect(_on_size_selected)
	_template_opt.item_selected.connect(_on_template_selected)
	_bg_opt.item_selected.connect(_on_bg_selected)
	_snap_opt.item_selected.connect(_on_snap_selected)
	_dim_slider.value_changed.connect(func(v: float) -> void:
		level_data["dim"] = v
		_canvas.update_background_dim(v)
	)
	_dim_slider.drag_ended.connect(func(changed: bool) -> void:
		if changed or not is_equal_approx(float(level_data.get("dim", 0.55)), _dim_committed):
			_dim_committed = float(level_data.get("dim", 0.55))
			_push_snapshot(level_data)
	)
	_p1_opt.item_selected.connect(func(idx: int) -> void:
		level_data["start_form_p1"] = FORMS[idx]
		_push_snapshot(level_data)
	)
	_p2_opt.item_selected.connect(func(idx: int) -> void:
		level_data["start_form_p2"] = FORMS[idx]
		_push_snapshot(level_data)
	)

	_undo_btn.pressed.connect(undo)
	_redo_btn.pressed.connect(redo)
	_grid_btn.pressed.connect(func() -> void:
		_canvas.show_grid = not _canvas.show_grid
		_canvas.rebuild_all()
		_update_toggle_buttons()
	)
	_wires_btn.pressed.connect(func() -> void:
		_canvas.show_wires = not _canvas.show_wires
		_canvas.rebuild_all()
		_update_toggle_buttons()
	)
	_clear_btn.pressed.connect(_on_clear_pressed)
	_validate_btn.pressed.connect(_on_validate_pressed)
	_playtest_btn.pressed.connect(_on_playtest_pressed)
	_save_btn.pressed.connect(_on_save_pressed)
	_export_btn.pressed.connect(_on_export_pressed)
	_exit_btn.pressed.connect(_on_exit_pressed)

	_select_btn.pressed.connect(_activate_select_tool)
	_pan_btn.pressed.connect(_activate_pan_tool)
	_erase_btn.pressed.connect(_activate_erase_tool)

	_pan_left_btn.pressed.connect(func() -> void: _canvas.pan_by(Vector2(-240.0, 0.0)))
	_pan_right_btn.pressed.connect(func() -> void: _canvas.pan_by(Vector2(240.0, 0.0)))
	_pan_up_btn.pressed.connect(func() -> void: _canvas.pan_by(Vector2(0.0, -180.0)))
	_pan_down_btn.pressed.connect(func() -> void: _canvas.pan_by(Vector2(0.0, 180.0)))
	_zoom_out_btn.pressed.connect(func() -> void: _canvas.zoom_step(1.0 / 1.18))
	_zoom_in_btn.pressed.connect(func() -> void: _canvas.zoom_step(1.18))
	_zoom_reset_btn.pressed.connect(func() -> void: _canvas.reset_camera())
	_fit_btn.pressed.connect(func() -> void: _canvas.fit_map_to_view())

	_canvas.data_mutated.connect(func(push_hist: bool, _reason: String) -> void:
		_update_telemetry()
		if push_hist:
			_push_snapshot(level_data)
	)
	_canvas.selection_changed.connect(func(_id: String) -> void: _inspector.rebuild())
	_canvas.hover_cell_changed.connect(func(c: Vector2i) -> void: _coords_lbl.text = "(%d, %d)" % [c.x, c.y])
	_canvas.link_completed.connect(func(msg: String) -> void: _set_status(msg))
	_canvas.camera_changed.connect(func(_z: float) -> void: _update_telemetry())

	_inspector.property_changed.connect(func(push_hist: bool) -> void:
		if push_hist:
			_push_snapshot(level_data)
	)
	_inspector.request_link_wire.connect(func(uid: String, mode_name: String) -> void:
		_canvas.start_wire_link(uid, mode_name)
		_update_quick_tool_visuals()
		_set_status(LocalePack.tr_key("ed_insp_link_start"))
	)
	_inspector.request_rotate.connect(func() -> void: _canvas.rotate_selected())
	_inspector.request_duplicate.connect(func() -> void: _canvas.duplicate_selected())
	_inspector.request_delete.connect(func() -> void: _canvas.delete_object(_canvas.selected_id))


func _activate_select_tool() -> void:
	_canvas.set_tool({"kind": "select"})
	_update_quick_tool_visuals()
	_set_status(LocalePack.tr_key("ed_tool_select"))


func _activate_pan_tool() -> void:
	_canvas.set_tool({"kind": "pan"})
	_update_quick_tool_visuals()
	_set_status(LocalePack.tr_key("ed_tool_pan"))


func _activate_erase_tool() -> void:
	_canvas.set_tool({"kind": "erase"})
	_update_quick_tool_visuals()
	_set_status(LocalePack.tr_key("ed_tool_erase"))


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	var typing := _is_typing_text()
	if k.keycode == KEY_SPACE and not typing and _canvas != null and _canvas._hover_inside:
		var fo := get_viewport().gui_get_focus_owner()
		if fo != null and fo != _canvas:
			_canvas.grab_focus()
			get_viewport().set_input_as_handled()
		return
	if k.pressed and not typing and _canvas != null and k.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		var fo := get_viewport().gui_get_focus_owner()
		if _canvas.selected_id != "" and not (fo is OptionButton or fo is Slider):
			var step := 4.0 if k.shift_pressed else _canvas.snap_step
			var dv := Vector2.ZERO
			if k.keycode == KEY_LEFT:
				dv.x = -step
			elif k.keycode == KEY_RIGHT:
				dv.x = step
			elif k.keycode == KEY_UP:
				dv.y = -step
			elif k.keycode == KEY_DOWN:
				dv.y = step
			if dv != Vector2.ZERO and _canvas.nudge_selected(dv):
				get_viewport().set_input_as_handled()
		elif fo == _canvas:
			get_viewport().set_input_as_handled()


func _is_typing_text() -> bool:
	var fo := get_viewport().gui_get_focus_owner()
	return fo is LineEdit or fo is TextEdit


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var typing := _is_typing_text()
	if k.ctrl_pressed and k.keycode == KEY_Z and not typing:
		undo()
	elif k.ctrl_pressed and k.keycode == KEY_Y and not typing:
		redo()
	elif k.ctrl_pressed and k.keycode == KEY_S:
		_on_save_pressed()
	elif k.ctrl_pressed and k.keycode == KEY_C and not typing:
		if _canvas.copy_selected():
			_set_status(LocalePack.tr_key("ed_copied_obj", [str(_canvas.find_object(_canvas.selected_id).get("type", "Object"))]))
	elif k.ctrl_pressed and k.keycode == KEY_V and not typing:
		if _canvas.paste_clipboard(k.shift_pressed):
			_set_status(LocalePack.tr_key("ed_pasted_obj"))
	elif k.ctrl_pressed and k.keycode == KEY_D and not typing:
		_canvas.duplicate_selected()
	elif k.keycode == KEY_F5:
		_on_playtest_pressed()
	elif k.keycode == KEY_DELETE and not typing:
		_canvas.delete_object(_canvas.selected_id)
	elif k.keycode == KEY_R and not typing:
		_canvas.rotate_selected()
	elif k.keycode == KEY_V and not k.ctrl_pressed and not typing:
		_activate_select_tool()
	elif k.keycode == KEY_H and not k.ctrl_pressed and not typing:
		_activate_pan_tool()
	elif k.keycode == KEY_E and not k.ctrl_pressed and not typing:
		_activate_erase_tool()
	elif k.keycode == KEY_F and not k.ctrl_pressed and not typing:
		_canvas.fit_map_to_view()
	elif (k.keycode == KEY_EQUAL or k.keycode == KEY_KP_ADD) and not typing:
		_canvas.zoom_step(1.15)
	elif (k.keycode == KEY_MINUS or k.keycode == KEY_KP_SUBTRACT) and not typing:
		_canvas.zoom_step(1.0 / 1.15)
	elif k.keycode == KEY_ESCAPE and str(_canvas.active_tool.get("kind", "")) == "link":
		_activate_select_tool()
		_set_status(LocalePack.tr_key("ed_status_ready"))


func _apply_grid_dimensions(cols: int, rows: int) -> void:
	var c := clampi(cols, 24, 160)
	var r := clampi(rows, 10, 32)
	level_data["grid_cols"] = c
	level_data["grid_rows"] = r
	level_data["ascii_map"] = CustomLevelCatalog.resize_ascii_map(level_data.get("ascii_map", []), c, r)
	_canvas.load_data(level_data, false)
	_sync_toolbar_from_data()
	_push_snapshot(level_data)


func _on_size_selected(idx: int) -> void:
	var preset: Vector2i = GRID_PRESETS[clampi(idx, 0, GRID_PRESETS.size() - 1)]
	_apply_grid_dimensions(preset.x, preset.y)


func _on_template_selected(idx: int) -> void:
	if _template_opt == null or idx <= 0:
		return
	var loaded: Dictionary = {}
	if idx == 1:
		loaded = CustomLevelCatalog.default_level_data(LocalePack.tr_key("ed_template_blank"))
	else:
		var stage_num := idx - 1
		var scene_path := "res://levels/level_%02d.tscn" % stage_num
		var stage_label := LocalePack.tr_key("ed_template_stage", [stage_num])
		loaded = CampaignLevelImporter.import_scene(scene_path, stage_label)
	if not loaded.is_empty():
		level_data = loaded
		source_path = ""
		_canvas.load_data(level_data, true)
		_sync_toolbar_from_data()
		_inspector.rebuild()
		_push_snapshot(level_data)
		_set_status(LocalePack.tr_key("ed_loaded_template", [str(level_data.get("name", ""))]), Color(0.35, 1.0, 0.65))
	_template_opt.selected = 0


func _on_bg_selected(idx: int) -> void:
	var themes := CustomLevelCatalog.STAGE_THEMES
	var chosen := themes[clampi(idx, 0, themes.size() - 1)]
	level_data["background"] = chosen
	_canvas.rebuild_all()
	_push_snapshot(level_data)


func _on_bg_toggled() -> void:
	var themes := CustomLevelCatalog.STAGE_THEMES
	var cur := str(level_data.get("background", "FOREST"))
	var idx := themes.find(cur)
	var next_idx := (idx + 1) % themes.size() if idx >= 0 else 0
	_on_bg_selected(next_idx)
	_sync_toolbar_from_data()


func _on_snap_selected(idx: int) -> void:
	var step: float = float(SNAP_STEPS[clampi(idx, 0, SNAP_STEPS.size() - 1)])
	if _canvas != null:
		_canvas.snap_step = step
	_set_status("Snap: %dpx" % int(step))


func _on_clear_pressed() -> void:
	if _canvas != null:
		_canvas.clear_canvas()
		_inspector.rebuild()
		_update_telemetry()
		var msg := LocalePack.tr_key("ed_cleared_ok")
		_set_status(msg if msg != "ed_cleared_ok" else "Canvas cleared (Ctrl+Z to undo).", Color(1.0, 0.85, 0.35))


func _push_snapshot(snap: Dictionary) -> void:
	_undo_stack.append(snap.duplicate(true))
	if _undo_stack.size() > MAX_HISTORY:
		_undo_stack.pop_front()
	_redo_stack.clear()
	_refresh_history_buttons()


func undo() -> bool:
	if _undo_stack.size() <= 1:
		return false
	var current := _undo_stack.pop_back() as Dictionary
	_redo_stack.append(current)
	level_data = (_undo_stack.back() as Dictionary).duplicate(true)
	_canvas.load_data(level_data, false)
	_sync_toolbar_from_data()
	_inspector.rebuild()
	_refresh_history_buttons()
	return true


func redo() -> bool:
	if _redo_stack.is_empty():
		return false
	var nxt := _redo_stack.pop_back() as Dictionary
	_undo_stack.append(nxt.duplicate(true))
	level_data = nxt.duplicate(true)
	_canvas.load_data(level_data, false)
	_sync_toolbar_from_data()
	_inspector.rebuild()
	_refresh_history_buttons()
	return true


func _refresh_history_buttons() -> void:
	if _undo_btn != null:
		_undo_btn.disabled = _undo_stack.size() <= 1
	if _redo_btn != null:
		_redo_btn.disabled = _redo_stack.is_empty()


func _on_validate_pressed() -> Dictionary:
	var res := CustomLevelCatalog.validate_level_data(level_data)
	var errs := res.get("errors", []) as Array
	var warns := res.get("warnings", []) as Array
	if not errs.is_empty():
		_set_status("ERROR: " + " | ".join(errs), Color(1.0, 0.4, 0.4))
	elif not warns.is_empty():
		_set_status("WARN: " + " | ".join(warns), Color(1.0, 0.82, 0.3))
	else:
		_set_status(LocalePack.tr_key("ed_valid_ok", [(level_data.get("objects", []) as Array).size()]), Color(0.35, 1.0, 0.65))
	return res


func _on_save_pressed() -> String:
	AudioManager.play_sfx("click")
	var saved := CustomLevelStore.save_level(level_data, source_path)
	if saved != "":
		source_path = saved
		var mgr := get_node_or_null("/root/LevelManager")
		if mgr != null:
			mgr.call("rescan")
		_set_status(LocalePack.tr_key("ed_saved_ok", [saved]), Color(0.35, 1.0, 0.65))
	else:
		_set_status(LocalePack.tr_key("ed_saved_err"), Color(1.0, 0.4, 0.4))
	return saved


func _on_export_pressed() -> void:
	AudioManager.play_sfx("click")
	DisplayServer.clipboard_set(CustomLevelStore.export_json_string(level_data))
	_set_status(LocalePack.tr_key("hub_copied"), Color(0.35, 1.0, 0.65))


func _on_playtest_pressed() -> void:
	AudioManager.play_sfx("click")
	var res := _on_validate_pressed()
	if not bool(res.get("ok", false)):
		return
	var mgr := get_node_or_null("/root/LevelManager")
	if mgr != null and mgr.has_method("start_playtest"):
		mgr.call("start_playtest", level_data, source_path)


func _on_exit_pressed() -> void:
	AudioManager.play_sfx("click")
	get_tree().change_scene_to_file(HUB_SCENE)


func _set_status(msg: String, col: Color = Color(0.84, 0.95, 1.0)) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg
		_status_lbl.add_theme_color_override("font_color", col)
