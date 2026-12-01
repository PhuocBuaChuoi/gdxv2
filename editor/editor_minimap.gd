class_name EditorMinimap
extends Control

## Interactive overview minimap for EditorCanvas: renders tiles, objects, spawns,
## and live camera viewport rectangle; supports click & drag camera jumping.

var canvas: EditorCanvas = null:
	set(v):
		if canvas != v:
			_disconnect_canvas()
			canvas = v
			_connect_canvas()
			queue_redraw()

var _dragging_cam: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = true
	UiThemeManager.subscribe(_on_theme_changed)


func _exit_tree() -> void:
	UiThemeManager.unsubscribe(_on_theme_changed)
	_disconnect_canvas()


func _on_theme_changed(_theme_id: String) -> void:
	queue_redraw()


func _connect_canvas() -> void:
	if canvas == null:
		return
	if not canvas.data_mutated.is_connected(_on_canvas_mutated):
		canvas.data_mutated.connect(_on_canvas_mutated)
	if not canvas.selection_changed.is_connected(_on_canvas_sel):
		canvas.selection_changed.connect(_on_canvas_sel)
	if not canvas.camera_changed.is_connected(_on_canvas_cam):
		canvas.camera_changed.connect(_on_canvas_cam)


func _disconnect_canvas() -> void:
	if canvas == null or not is_instance_valid(canvas):
		return
	if canvas.data_mutated.is_connected(_on_canvas_mutated):
		canvas.data_mutated.disconnect(_on_canvas_mutated)
	if canvas.selection_changed.is_connected(_on_canvas_sel):
		canvas.selection_changed.disconnect(_on_canvas_sel)
	if canvas.camera_changed.is_connected(_on_canvas_cam):
		canvas.camera_changed.disconnect(_on_canvas_cam)


func _on_canvas_mutated(_push_history: bool, _reason: String) -> void:
	queue_redraw()


func _on_canvas_sel(_sel_id: String) -> void:
	queue_redraw()


func _on_canvas_cam(_zoom_val: float) -> void:
	queue_redraw()


func _map_transform() -> Dictionary:
	var cols := 48
	var rows := 12
	if canvas != null and not canvas.level_data.is_empty():
		cols = maxi(1, int(canvas.level_data.get("grid_cols", 48)))
		rows = maxi(1, int(canvas.level_data.get("grid_rows", 12)))
	var world_w := float(cols) * 48.0
	var world_h := float(rows) * 48.0
	var pad := 4.0
	var inner_w := maxf(8.0, size.x - pad * 2.0)
	var inner_h := maxf(8.0, size.y - pad * 2.0)
	var sc := minf(inner_w / world_w, inner_h / world_h)
	var ox := (size.x - world_w * sc) * 0.5
	var oy := (size.y - world_h * sc) * 0.5
	return {
		"cols": cols,
		"rows": rows,
		"world_w": world_w,
		"world_h": world_h,
		"scale": sc,
		"origin": Vector2(ox, oy),
	}


func _local_to_world(local_pos: Vector2) -> Vector2:
	var xf := _map_transform()
	var sc := maxf(0.0001, float(xf["scale"]))
	var org := xf["origin"] as Vector2
	return (local_pos - org) / sc


func _gui_input(event: InputEvent) -> void:
	if canvas == null or canvas.level_data.is_empty():
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging_cam = mb.pressed
			if mb.pressed:
				canvas.jump_camera_to(_local_to_world(mb.position))
			accept_event()
	elif event is InputEventMouseMotion and _dragging_cam:
		var mm := event as InputEventMouseMotion
		canvas.jump_camera_to(_local_to_world(mm.position))
		accept_event()


func _draw() -> void:
	var accent := UiThemeManager.accent_color()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.04, 0.09, 0.88), true)
	draw_rect(Rect2(Vector2.ZERO, size), Color(accent.r, accent.g, accent.b, 0.55), false, 1.5)
	if canvas == null or canvas.level_data.is_empty():
		return

	var xf := _map_transform()
	var sc := float(xf["scale"])
	var org := xf["origin"] as Vector2
	var world_w := float(xf["world_w"])
	var world_h := float(xf["world_h"])
	var cell_px := 48.0 * sc

	draw_rect(Rect2(org, Vector2(world_w * sc, world_h * sc)), Color(0.05, 0.1, 0.18, 0.9), true)
	draw_rect(Rect2(org, Vector2(world_w * sc, world_h * sc)), Color(accent.r, accent.g, accent.b, 0.35), false, 1.0)

	var map_rows := canvas.level_data.get("ascii_map", []) as Array
	for ry in range(map_rows.size()):
		var row_str := str(map_rows[ry])
		for rx in range(row_str.length()):
			var ch := row_str.substr(rx, 1)
			if ch == " " or ch == "":
				continue
			var tile_col := Color(accent.r, accent.g, accent.b, 0.72)
			if ch == "-":
				tile_col = Color(0.45, 0.85, 0.95, 0.45)
			elif ch == "B":
				tile_col = Color(0.32, 0.48, 0.65, 0.65)
			elif ch == ".":
				tile_col = Color(0.95, 0.72, 0.25, 0.75)
			draw_rect(Rect2(org + Vector2(float(rx) * cell_px, float(ry) * cell_px), Vector2(maxf(1.0, cell_px), maxf(1.0, cell_px))), tile_col, true)

	for item: Variant in (canvas.level_data.get("objects", []) as Array):
		if not (item is Dictionary):
			continue
		var obj := item as Dictionary
		var t := str(obj.get("type", ""))
		var pos_arr := obj.get("pos", [0.0, 0.0]) as Array
		if pos_arr.size() < 2:
			continue
		var mp := org + Vector2(float(pos_arr[0]), float(pos_arr[1])) * sc
		var ocol := Color(0.75, 0.85, 1.0, 0.9)
		var rad := 2.0
		if t == "DualExitGate":
			ocol = Color(1.0, 0.86, 0.25, 1.0)
			rad = 3.2
		elif t == "SpikeHazard" or t == "LaserHazard":
			ocol = Color(1.0, 0.28, 0.36, 0.9)
		elif t == "FormPortal" or t == "GravityPortal":
			ocol = Color(0.72, 0.4, 1.0, 0.95)
			rad = 2.6
		elif t == "PressureButton" or t == "EnergyGate" or t == "MechanizedPlatform":
			ocol = Color(0.28, 1.0, 0.58, 0.95)
		draw_circle(mp, rad, ocol)

	var p1_arr := canvas.level_data.get("spawn_p1", [144.0, 384.0]) as Array
	var p2_arr := canvas.level_data.get("spawn_p2", [216.0, 384.0]) as Array
	if p1_arr.size() >= 2:
		draw_circle(org + Vector2(float(p1_arr[0]), float(p1_arr[1])) * sc, 3.0, Color(0.2, 0.95, 1.0, 1.0))
	if p2_arr.size() >= 2:
		draw_circle(org + Vector2(float(p2_arr[0]), float(p2_arr[1])) * sc, 3.0, Color(1.0, 0.62, 0.2, 1.0))

	var cam_world := canvas.get_camera_world_rect()
	var cam_mini := Rect2(org + cam_world.position * sc, cam_world.size * sc)
	draw_rect(cam_mini, Color(1.0, 1.0, 1.0, 0.08), true)
	draw_rect(cam_mini, Color(1.0, 0.9, 0.3, 0.92), false, 1.5)
