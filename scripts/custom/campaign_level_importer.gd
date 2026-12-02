class_name CampaignLevelImporter
extends RefCounted

## Imports any campaign scene (res://levels/level_01.tscn..level_06.tscn) into portable `.gdx.json`
## dictionary format so every mechanic, wire, rotation, and tile can be edited & recreated in LevelEditor.


static func import_scene(scene_path: String, display_name: String = "") -> Dictionary:
	if not ResourceLoader.exists(scene_path):
		return {}
	var ps := load(scene_path) as PackedScene
	if ps == null:
		return {}
	var root := ps.instantiate() as Node2D
	if root == null:
		return {}

	var raw_rows: Array = []
	var amap_v: Variant = root.get("ascii_map")
	if amap_v is PackedStringArray or amap_v is Array:
		for r in amap_v:
			raw_rows.append(str(r))
	var rows_count := maxi(10, raw_rows.size())
	var cols_count := 48
	for r in raw_rows:
		cols_count = maxi(cols_count, str(r).length())
	var ascii_rows := CustomLevelCatalog.resize_ascii_map(raw_rows, cols_count, rows_count)

	var bg_node := root.get_node_or_null("StageBackground")
	var bg_dim := float(bg_node.get("dim")) if bg_node != null and bg_node.get("dim") != null else 0.55

	var sp1 := root.get_node_or_null("SpawnP1") as Marker2D
	var sp2 := root.get_node_or_null("SpawnP2") as Marker2D
	var p1_pos := sp1.position if sp1 != null else Vector2(144.0, 384.0)
	var p2_pos := sp2.position if sp2 != null else Vector2(216.0, 384.0)

	var fname := scene_path.get_file().get_basename()
	var lvl_name := display_name if display_name != "" else fname.capitalize()

	var node_to_uid: Dictionary = {}
	var entries: Array[Dictionary] = []

	var sign_node := root.get_node_or_null("ControlSign") as Label
	if sign_node != null:
		var sign_fsize := sign_node.get_theme_font_size("font_size") if sign_node.has_theme_font_size_override("font_size") else 15
		entries.append({
			"uid": "control_sign",
			"type": "ControlSign",
			"container": "Root",
			"pos": [sign_node.position.x, sign_node.position.y],
			"props": {
				"text": sign_node.text,
				"font_size": sign_fsize,
			},
		})

	var containers := ["Decorations", "Hazards", "Portals", "Mechanisms", "Checkpoints"]
	var collected: Array[Dictionary] = []
	var used_uids: Dictionary = {"control_sign": true}

	for cname in containers:
		var cont := root.get_node_or_null(cname)
		if cont == null:
			continue
		for child in cont.get_children():
			if not (child is Node2D):
				continue
			var n2d := child as Node2D
			# Skip hidden offscreen test-compatibility placeholders
			if n2d.position.x < -500.0 or n2d.position.y < -500.0:
				continue
			var obj_type := _detect_type(n2d)
			if obj_type == "":
				continue
			var base_uid := str(n2d.name).to_lower().replace(" ", "_")
			var uid := base_uid
			var suffix := 2
			while used_uids.has(uid) or uid == "":
				uid = "%s_%d" % [base_uid, suffix]
				suffix += 1
			used_uids[uid] = true
			node_to_uid[n2d] = uid
			collected.append({"node": n2d, "uid": uid, "type": obj_type, "container": cname})

	for rec in collected:
		var n2d := rec["node"] as Node2D
		var uid := str(rec["uid"])
		var obj_type := str(rec["type"])
		var cname := str(rec["container"])
		var props := _extract_props(n2d, obj_type, node_to_uid)
		entries.append({
			"uid": uid,
			"type": obj_type,
			"container": cname,
			"pos": [n2d.position.x, n2d.position.y],
			"props": props,
		})

	var data := {
		"format": "gdxv2-level",
		"version": 1,
		"id": "tpl_%s_%d" % [fname, Time.get_unix_time_from_system()],
		"name": lvl_name,
		"author": "Campaign Template",
		"background": str(root.get("background")),
		"dim": bg_dim,
		"start_form_p1": str(root.get("start_form_p1")),
		"start_form_p2": str(root.get("start_form_p2")),
		"grid_cols": cols_count,
		"grid_rows": rows_count,
		"ascii_map": ascii_rows,
		"spawn_p1": [p1_pos.x, p1_pos.y],
		"spawn_p2": [p2_pos.x, p2_pos.y],
		"objects": entries,
	}

	root.free()
	return data


static func _detect_type(node: Node2D) -> String:
	var scr: Script = node.get_script() as Script
	if scr != null:
		var gname := str(scr.get_global_name())
		if gname != "" and CustomLevelCatalog.TYPE_TO_SCENE.has(gname):
			return gname
	var sfile := str(node.scene_file_path)
	for type_name in CustomLevelCatalog.TYPE_TO_SCENE:
		if str(CustomLevelCatalog.TYPE_TO_SCENE[type_name]) == sfile:
			return type_name
	return ""


static func _norm_rot_deg(deg: float) -> float:
	var r := fmod(deg, 360.0)
	if r < 0.0:
		r += 360.0
	if absf(r - 360.0) < 0.5 or absf(r) < 0.5:
		return 0.0
	if absf(r - 90.0) < 1.0:
		return 90.0
	if absf(r - 180.0) < 1.0:
		return 180.0
	if absf(r - 270.0) < 1.0:
		return 270.0
	return roundf(r)


static func _extract_props(n2d: Node2D, obj_type: String, node_to_uid: Dictionary) -> Dictionary:
	var rot := _norm_rot_deg(n2d.rotation_degrees)
	match obj_type:
		"SpikeHazard":
			return {
				"hazard_type": int(n2d.get("hazard_type")),
				"tile_count": int(n2d.get("tile_count")),
				"orientation": int(n2d.get("orientation")),
			}
		"LaserHazard":
			return {
				"hazard_type": int(n2d.get("hazard_type")),
				"period": float(n2d.get("period")),
				"duty": float(n2d.get("duty")),
				"start_on": bool(n2d.get("start_on")),
				"rotation_deg": rot,
			}
		"FormPortal":
			return {
				"target_form": str(n2d.get("target_form")),
				"allowed_player": str(n2d.get("allowed_player")),
				"rotation_deg": rot,
			}
		"GravityPortal":
			return {
				"direction_mode": int(n2d.get("direction_mode")),
				"target_direction": int(n2d.get("target_direction")),
				"one_shot": bool(n2d.get("one_shot")),
				"allowed_player": str(n2d.get("allowed_player")),
				"rotation_deg": rot,
			}
		"JumpPad":
			return {
				"pad_type": int(n2d.get("pad_type")),
				"rotation_deg": rot,
			}
		"JumpOrb":
			return {"orb_type": int(n2d.get("orb_type"))}
		"DashOrb":
			return {}
		"PressureButton":
			var paired_uid := ""
			var p_path: Variant = n2d.get("paired_button")
			if p_path is NodePath and not (p_path as NodePath).is_empty():
				var pnode := n2d.get_node_or_null(p_path as NodePath)
				if pnode != null and node_to_uid.has(pnode):
					paired_uid = str(node_to_uid[pnode])
			return {
				"mode": int(n2d.get("mode")),
				"activator": int(n2d.get("activator")),
				"pair_window": float(n2d.get("pair_window")),
				"paired_uid": paired_uid,
				"rotation_deg": rot,
			}
		"MechanizedPlatform":
			var mo := n2d.get("move_offset") as Vector2
			var links: Array = []
			var raw_lt: Variant = n2d.get("linked_triggers")
			if raw_lt is Array:
				for np in (raw_lt as Array):
					if np is NodePath:
						var tn := n2d.get_node_or_null(np as NodePath)
						if tn != null and node_to_uid.has(tn):
							links.append(str(node_to_uid[tn]))
			return {
				"move_offset": [mo.x, mo.y],
				"speed": float(n2d.get("speed")),
				"require_all": bool(n2d.get("require_all")),
				"linked_uids": links,
			}
		"EnergyGate":
			var gs := n2d.get("gate_size") as Vector2i
			var glinks: Array = []
			var raw_glt: Variant = n2d.get("linked_triggers")
			if raw_glt is Array:
				for np in (raw_glt as Array):
					if np is NodePath:
						var tn := n2d.get_node_or_null(np as NodePath)
						if tn != null and node_to_uid.has(tn):
							glinks.append(str(node_to_uid[tn]))
			return {
				"gate_size": [gs.x, gs.y],
				"require_all": bool(n2d.get("require_all")),
				"open_time": float(n2d.get("open_time")),
				"linked_uids": glinks,
			}
		"BreakableDashBlock":
			var bs := n2d.get("block_size") as Vector2i
			return {"block_size": [bs.x, bs.y]}
		"CoopBox":
			return {}
		"BalancedFloatPair":
			return {
				"horizontal_separation": float(n2d.get("horizontal_separation")),
				"spring_strength": float(n2d.get("spring_strength")),
				"damping": float(n2d.get("damping")),
			}
		"RestorePoint":
			return {
				"checkpoint_order": int(n2d.get("checkpoint_order")),
				"require_both_players": bool(n2d.get("require_both_players")),
			}
		"DualExitGate":
			return {"hold_time": float(n2d.get("hold_time"))}
		"DecoProp":
			return {
				"prop_type": int(n2d.get("prop_type")),
				"flip_h": bool(n2d.get("flip_h")),
				"rotation_deg": rot,
			}
	return {}
