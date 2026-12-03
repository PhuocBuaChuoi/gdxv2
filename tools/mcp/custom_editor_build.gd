extends RefCounted

## Builds the custom gauntlet inside the live Level Editor, section by section,
## so a real-time recording shows the level being made rather than just loaded.
## Runs through MCP run_script; only touches the editor's own data/API.

const LEVEL_PATH := "res://levels/custom/gdxv2_gauntlet.gdx.json"


func _pan_to(canvas: Control, world_x: float) -> void:
	var rect: Rect2 = canvas.get_camera_world_rect()
	canvas.pan_by(Vector2(world_x - rect.get_center().x, 0.0))


func execute(tree: SceneTree) -> Variant:
	var ed = tree.root.get_node_or_null("LevelEditor")
	if ed == null:
		return {"ok": false, "why": "LevelEditor not found"}
	var full: Dictionary = CustomLevelStore.load_file(LEVEL_PATH)
	if full.is_empty():
		return {"ok": false, "why": "level json not readable"}
	var cols := int(full.get("grid_cols", 72))
	var row_count := int(full.get("grid_rows", 14))
	var final_rows: Array = full.get("ascii_map", [])
	if final_rows.size() != row_count:
		return {"ok": false, "why": "ascii_map rows mismatch"}

	# Start from the same meta but an empty canvas: the recording sees the map
	# get painted and the objects appear.
	var blank: Dictionary = full.duplicate(true)
	blank["objects"] = []
	var rows: Array = []
	for y in range(row_count):
		rows.append(" ".repeat(cols))
	blank["ascii_map"] = rows.duplicate()
	ed.level_data = blank
	ed.source_path = ""
	ed._canvas.load_data(blank, true)
	ed._sync_toolbar_from_data()
	ed._inspector.rebuild()
	# Readable zoom for the recording: a 15-column window instead of the whole map.
	if ed._canvas._camera != null:
		ed._canvas._camera.zoom = Vector2(0.9, 0.9)
	_pan_to(ed._canvas, 288.0)
	await tree.create_timer(1.0).timeout

	# Terrain: paint 12-column sweeps left to right, covering every column.
	var stages := int(ceil(float(cols) / 12.0))
	for stage in range(stages):
		var x0 := stage * 12
		var span := mini(12, cols - x0)
		for y in range(row_count):
			var cur := str(rows[y])
			var src := str(final_rows[y])
			var seg := src.substr(x0, span)
			rows[y] = cur.substr(0, x0) + seg + cur.substr(x0 + span)
		blank["ascii_map"] = rows.duplicate()
		ed._canvas.load_data(blank, false)
		_pan_to(ed._canvas, float(x0) * 48.0 + 288.0)
		await tree.create_timer(0.34).timeout

	# Objects: place three at a time, camera following the build front.
	var objs: Array = full.get("objects", [])
	var placed := 0
	for o in objs:
		(blank["objects"] as Array).append((o as Dictionary).duplicate(true))
		placed += 1
		if placed % 3 == 0 or placed == objs.size():
			ed._canvas.load_data(blank, false)
			var p: Array = (o as Dictionary).get("pos", [0.0, 0.0])
			_pan_to(ed._canvas, float(p[0]) + 320.0)
			await tree.create_timer(0.16).timeout

	ed.level_data = blank
	ed._canvas.load_data(blank, false)
	ed._sync_toolbar_from_data()
	ed._inspector.rebuild()
	ed._canvas.fit_map_to_view()
	await tree.create_timer(0.9).timeout

	var validation: Dictionary = ed._on_validate_pressed()
	await tree.create_timer(0.75).timeout
	# Save over the file this harness wrote, not a new slug-named copy.
	ed.source_path = LEVEL_PATH
	var saved: String = ed._on_save_pressed()
	await tree.create_timer(0.75).timeout

	return {
		"ok": bool(validation.get("ok", false)),
		"objects": placed,
		"errors": validation.get("errors", []),
		"warnings": validation.get("warnings", []),
		"saved": saved,
	}
