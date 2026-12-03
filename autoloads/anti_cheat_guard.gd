extends Node

## AntiCheatGuard — Lớp bảo vệ Anti-Cheat chủ động tại runtime cho Wandering Duo
## Chạy song song cùng EOS Easy Anti-Cheat (EosEacManager):
##   1. Memory Shadow-XOR Guard: phát hiện & hoàn tác sửa RAM trực tiếp (Cheat Engine) lên coins / unlocked.
##   2. Dual-Clock Speedhack & Slow-Mo Detector: đối chiếu đồng hồ hệ thống (Unix wall-clock) vs physics delta.
##   3. Live Gameplay Integrity Monitor: phát hiện & chặn God-Mode (tắt HazardDetector), Noclip (tắt Terrain mask),
##      Teleport hack (dịch chuyển bất hợp lệ ngoài respawn) và Speed-cap hack.
##   4. Phản ứng tức thì: hoàn tác giá trị gian lận, ghi nhật ký vi phạm, cảnh báo UI và fail-hard trên bản Shipping
##      khi phát hiện vi phạm nghiêm trọng hoặc lặp lại nhiều lần.

signal violation_detected(code: int, category: String, message: String)

const VIOLATION_TELEPORT_HACK := 9004
const VIOLATION_MEMORY_TAMPER := 9005
const VIOLATION_GODMODE_TAMPER := 9006
const VIOLATION_NOCLIP_TAMPER := 9007
const VIOLATION_SPEED_CAP := 9008
const VIOLATION_CLOCK_HACK := 9009

const MAX_SINGLE_TICK_TELEPORT_PX := 460.0
const MAX_LEGIT_SPEED_PX := 2800.0
const SHIPPING_FAIL_HARD_THRESHOLD := 3

var active: bool = true
var total_violations: int = 0
var violation_history: Array[Dictionary] = []

var _mem_check_accum: float = 0.0
var _wall_prev_unix: float = 0.0
var _phys_accum: float = 0.0
var _clock_strikes: int = 0
var _teleport_grace_until_ms: int = 0
var _last_player_pos: Dictionary = {} # instance_id -> Vector2
var _last_level_id: int = 0
var _speed_strikes: Dictionary = {} # instance_id -> int
var _banner_layer: CanvasLayer = null
var _banner_label: Label = null
var _banner_timer: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall_prev_unix = Time.get_unix_time_from_system()
	grant_teleport_grace(1.0)


func grant_teleport_grace(seconds: float = 0.45) -> void:
	var target_ms := Time.get_ticks_msec() + int(roundf(maxf(0.05, seconds) * 1000.0))
	_teleport_grace_until_ms = maxi(_teleport_grace_until_ms, target_ms)


func reset_tracking() -> void:
	_last_player_pos.clear()
	_speed_strikes.clear()
	grant_teleport_grace(0.6)


func _process(delta: float) -> void:
	if not active:
		return
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0 and _banner_layer != null:
			_banner_layer.visible = false
	if DisplayServer.get_name() == "headless" or Engine.is_editor_hint():
		return
	_mem_check_accum += delta
	if _mem_check_accum >= 0.5:
		_mem_check_accum = 0.0
		audit_economy_memory()
	_audit_dual_clock(delta)


func _physics_process(_delta: float) -> void:
	if not active or DisplayServer.get_name() == "headless" or Engine.is_editor_hint():
		return
	audit_active_level()


## 1. Kiểm tra Shadow-XOR chống sửa RAM trực tiếp (Cheat Engine) lên LevelManager.coins / unlocked.
func audit_economy_memory(mgr_override: Node = null) -> Dictionary:
	var mgr: Node = mgr_override if mgr_override != null else get_node_or_null("/root/LevelManager")
	if mgr == null or not mgr.has_method("check_memory_integrity"):
		return {"ok": true, "checked": false}
	var res: Dictionary = mgr.call("check_memory_integrity")
	if not bool(res.get("ok", true)):
		var detail := str(res.get("reason", "economy_ram_tamper"))
		_record_violation(VIOLATION_MEMORY_TAMPER, "MEMORY_TAMPER", "Phát hiện can thiệp bộ nhớ (RAM): " + detail)
	return res


## 2. Kiểm tra đồng hồ kép (System Unix Clock vs Engine Delta) chống Speedhack / Slow-Mo hack.
func _audit_dual_clock(delta: float) -> void:
	# Bỏ qua frame bị giật lag / alt-tab (delta > 0.25s) để tránh báo nhầm
	if delta > 0.25:
		_wall_prev_unix = Time.get_unix_time_from_system()
		_phys_accum = 0.0
		return
	_phys_accum += delta
	var now_unix := Time.get_unix_time_from_system()
	var wall_dt := now_unix - _wall_prev_unix
	if wall_dt >= 4.0:
		var ratio := _phys_accum / maxf(0.5, wall_dt)
		if ratio > 1.95 or ratio < 0.30:
			_clock_strikes += 1
			if _clock_strikes >= 2:
				_record_violation(VIOLATION_CLOCK_HACK, "CLOCK_HACK", "Phát hiện can thiệp tốc độ đồng hồ (%.2fx)" % ratio)
		else:
			_clock_strikes = maxi(0, _clock_strikes - 1)
		_wall_prev_unix = now_unix
		_phys_accum = 0.0


## 3. Giám sát vật lý & collision của người chơi trong màn chơi thực tế.
func audit_active_level(level_override: Node = null) -> Dictionary:
	var scene: Node = level_override
	if scene == null:
		var tree := get_tree()
		if tree == null:
			return {"ok": true, "checked": false}
		scene = tree.current_scene
	if scene == null or not scene.has_node("Players"):
		_last_level_id = 0
		_last_player_pos.clear()
		return {"ok": true, "checked": false}

	var sid := scene.get_instance_id()
	if sid != _last_level_id:
		_last_level_id = sid
		_last_player_pos.clear()
		_speed_strikes.clear()
		grant_teleport_grace(0.75)

	var issues: Array[String] = []
	var in_grace := Time.get_ticks_msec() < _teleport_grace_until_ms
	var players_node := scene.get_node("Players")
	for child in players_node.get_children():
		if not (child is CharacterBody2D):
			continue
		var p := child as CharacterBody2D
		var pid_key := p.get_instance_id()

		# 3a. God-mode check: HazardDetector phải luôn bật monitoring và có mask Layer 4 (Neutral)
		var hd := p.get_node_or_null("HazardDetector") as Area2D
		if hd != null:
			if not hd.monitoring or (hd.collision_mask & (1 << 3)) == 0:
				hd.monitoring = true
				hd.collision_mask = hd.collision_mask | (1 << 3)
				issues.append("godmode_hazard_bypass")
				_record_violation(VIOLATION_GODMODE_TAMPER, "GODMODE", "Phát hiện vô hiệu hóa vùng sát thương (God-Mode)")

		# 3b. Noclip check: Layer 1 (World_Terrain) phải luôn bật trên collision_mask
		if (p.collision_mask & 1) == 0:
			p.collision_mask = p.collision_mask | 1
			issues.append("noclip_terrain_bypass")
			_record_violation(VIOLATION_NOCLIP_TAMPER, "NOCLIP", "Phát hiện tắt va chạm địa hình (Noclip)")

		# 3c. Teleport check: khoảng cách dịch chuyển 1 frame vượt ngưỡng vật lý ngoài respawn grace
		if _last_player_pos.has(pid_key) and not in_grace:
			var prev_pos: Vector2 = _last_player_pos[pid_key] as Vector2
			var step_dist := p.global_position.distance_to(prev_pos)
			if step_dist > MAX_SINGLE_TICK_TELEPORT_PX:
				p.global_position = prev_pos
				p.velocity = Vector2.ZERO
				issues.append("teleport_hack")
				_record_violation(VIOLATION_TELEPORT_HACK, "TELEPORT", "Phát hiện dịch chuyển bất thường (%.0fpx/tick)" % step_dist)
		_last_player_pos[pid_key] = p.global_position

		# 3d. Velocity cap check: vận tốc vượt quá giới hạn vật lý liên tục
		var spd := p.velocity.length()
		if spd > MAX_LEGIT_SPEED_PX:
			var cur_s := int(_speed_strikes.get(pid_key, 0)) + 1
			_speed_strikes[pid_key] = cur_s
			if cur_s >= 3:
				p.velocity = p.velocity.normalized() * 1200.0
				issues.append("speed_cap_hack")
				_record_violation(VIOLATION_SPEED_CAP, "SPEED_CAP", "Phát hiện vượt vận tốc vật lý (%.0f px/s)" % spd)
				_speed_strikes[pid_key] = 0
		else:
			_speed_strikes[pid_key] = 0

	return {"ok": issues.is_empty(), "checked": true, "issues": issues}


func _record_violation(code: int, category: String, message: String) -> void:
	total_violations += 1
	var entry := {
		"code": code,
		"category": category,
		"message": message,
		"ticks_ms": Time.get_ticks_msec(),
	}
	violation_history.append(entry)
	if violation_history.size() > 32:
		violation_history.pop_front()
	violation_detected.emit(code, category, message)

	var eac := get_node_or_null("/root/EosEacManager")
	if eac != null and eac.has_method("report_local_tamper"):
		var escalate := (not OS.is_debug_build()) and total_violations >= SHIPPING_FAIL_HARD_THRESHOLD
		eac.call("report_local_tamper", code, message, escalate)
		if escalate and eac.has_method("enforce_fail_hard"):
			eac.call_deferred("enforce_fail_hard", true)

	if DisplayServer.get_name() != "headless":
		_show_warning_banner("ANTI-CHEAT: " + message)


func _show_warning_banner(text: String) -> void:
	if _banner_layer == null:
		_banner_layer = CanvasLayer.new()
		_banner_layer.name = "AntiCheatBannerLayer"
		_banner_layer.layer = 120
		var panel := PanelContainer.new()
		panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
		panel.offset_left = 360.0
		panel.offset_right = -360.0
		panel.offset_top = 18.0
		panel.offset_bottom = 58.0
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.28, 0.04, 0.08, 0.94)
		sb.border_width_left = 2
		sb.border_width_top = 2
		sb.border_width_right = 2
		sb.border_width_bottom = 2
		sb.border_color = Color(1.0, 0.28, 0.35, 1.0)
		sb.corner_radius_top_left = 6
		sb.corner_radius_top_right = 6
		sb.corner_radius_bottom_left = 6
		sb.corner_radius_bottom_right = 6
		panel.add_theme_stylebox_override("panel", sb)
		_banner_label = Label.new()
		_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_banner_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.92, 1.0))
		_banner_label.add_theme_font_size_override("font_size", 15)
		panel.add_child(_banner_label)
		_banner_layer.add_child(panel)
		add_child(_banner_layer)
	_banner_label.text = text
	_banner_layer.visible = true
	_banner_timer = 4.0


func status_summary() -> Dictionary:
	return {
		"active": active,
		"total_violations": total_violations,
		"recent_violations": violation_history.slice(maxi(0, violation_history.size() - 5)),
	}
