class_name ShipState
extends PlayerFormState


## T4.04 — Ship State (Dạng Tàu).
## Physics: Giữ W/Up để bay lên, S/Down để hạ độ cao (hoặc kéo Tether khi ở trên mục tiêu),
## thả phím sẽ hãm mượt về lơ lửng (hover, không tự động chìm xuống), đảo chiều nhạy.
## Co-op: Bệ đỡ lưng ngang ổn định cho đồng đội đứng + Tether beam kéo từ tính (T4.05).


const THRUST_ACCEL: float = 1850.0
const DESCEND_ACCEL: float = 1350.0
const TURN_BOOST: float = 2.0
const HOVER_DAMP: float = 1450.0
const MAX_RISE_SPEED: float = 365.0
const GRAVITY_FACTOR: float = 0.0
const MAX_FALL_SPEED: float = 340.0
const SHIP_SPEED: float = 420.0
const SHIP_ACCEL: float = 3800.0
const SHIP_DECEL: float = 4000.0
const TILT_MAX: float = PI / 6.0
const TILT_SENSITIVITY: float = 0.00095
## T4.05: tốc độ nâng mục tiêu của tether (px/s).
const TETHER_LIFT_SPEED: float = 260.0
const TETHER_PULL_RATE: float = 1200.0
const TETHER_RIGID_FORCE: float = 2400.0
const TETHER_HOLD_DISTANCE: float = 52.0
const TETHER_GRAB_MAX_VX: float = 240.0

var _tether_was_active: bool = false
var _tether_locked_rigid: RigidBody2D = null


func enter(player_ref: GdxPlayer, prev: PlayerFormState) -> void:
	super.enter(player_ref, prev)
	player.visual_root.rotation = 0.0


func exit() -> void:
	_tether_was_active = false
	_tether_locked_rigid = null
	var tether := player.get_node_or_null("TetherBeam") as Area2D
	if tether == null:
		return
	tether.monitoring = false
	var line := tether.get_node_or_null("TetherLine") as Line2D
	if line != null:
		line.visible = false


func physics_update(delta: float) -> void:
	var axis := player.get_move_axis()
	var target_vx := axis * SHIP_SPEED
	var h_rate := SHIP_ACCEL if absf(axis) > 0.05 else SHIP_DECEL
	player.velocity.x = move_toward(player.velocity.x, target_vx, h_rate * delta)

	var gd: float = float(player.gravity_direction)
	var along: float = player.velocity.y * gd

	if player.is_jump_pressed():
		var accel := THRUST_ACCEL * (TURN_BOOST if along > 10.0 else 1.0)
		player.velocity.y -= accel * gd * delta
	elif player.is_action_pressed() and not _tether_has_rigid_target():
		var accel := DESCEND_ACCEL * (TURN_BOOST if along < -10.0 else 1.0)
		player.velocity.y += accel * gd * delta
	else:
		# Hover mượt: phanh mạnh khi tốc độ cao và êm dần khi về 0, không khựng cục.
		var damp := HOVER_DAMP + absf(player.velocity.y) * 0.8
		player.velocity.y = move_toward(player.velocity.y, 0.0, damp * delta)

	var along_gravity: float = clampf(player.velocity.y * gd, -MAX_RISE_SPEED, MAX_FALL_SPEED)
	player.velocity.y = along_gravity * gd

	var facing: float = float(player.last_facing_dir if player.last_facing_dir != 0 else 1)
	var target_tilt: float = clampf(player.velocity.y * TILT_SENSITIVITY * facing, -TILT_MAX, TILT_MAX)
	player.visual_root.rotation = lerp_angle(player.visual_root.rotation, target_tilt, minf(12.0 * delta, 1.0))

	var platform := player.get_node_or_null("HeadPlatform") as AnimatableBody2D
	if platform != null:
		platform.global_rotation = 0.0
	_update_tether(delta)


func update_visuals(_delta: float) -> void:
	var glow_intensity: float = 0.6 + 0.4 * minf(absf(player.velocity.y) / MAX_RISE_SPEED, 1.0)
	var fill_poly: Polygon2D = player.visual_root.get_node_or_null("FillPolygon") as Polygon2D
	if fill_poly != null:
		fill_poly.color.a = 0.70 + 0.20 * glow_intensity


func can_break_dash_blocks() -> bool:
	return false


func is_floating() -> bool:
	return true


func get_tether_beam() -> Area2D:
	"""Trả về Tether Beam cho Ship co-op (T4.05)."""
	var tether_node: Node = player.get_node_or_null("TetherBeam")
	if tether_node == null:
		tether_node = _create_tether_beam()
	return tether_node as Area2D


func _create_tether_beam() -> Area2D:
	"""Tạo Tether Beam dưới bụng tàu cho phép kéo đồng đội/khối (T4.05)."""
	var tether := Area2D.new()
	tether.name = "TetherBeam"
	tether.collision_layer = 0
	tether.collision_mask = (1 << (2 if player.player_id == 1 else 1)) | (1 << 7)
	tether.monitoring = true

	# Giữ TetherShape 140x8 để tương thích test hợp đồng, thêm TetherReachShape quét toàn bộ chiều dài tia 140px.
	var shape := CollisionShape2D.new()
	shape.name = "TetherShape"
	var rect := RectangleShape2D.new()
	rect.size = Vector2(140, 8)
	shape.shape = rect
	tether.add_child(shape)

	var reach := CollisionShape2D.new()
	reach.name = "TetherReachShape"
	var reach_rect := RectangleShape2D.new()
	reach_rect.size = Vector2(88, 132)
	reach.shape = reach_rect
	reach.position = Vector2(0, 62)
	tether.add_child(reach)

	var line := Line2D.new()
	line.name = "TetherLine"
	line.width = 3.0
	line.default_color = Color(0.3, 0.85, 1.0, 0.72)
	line.visible = false
	line.points = PackedVector2Array([Vector2.ZERO, Vector2(0, 140)])
	tether.add_child(line)

	player.add_child(tether)
	tether.position = Vector2(0, 28)

	return tether


func _update_tether(delta: float) -> void:
	var tether := get_tether_beam()
	var active := player.is_action_pressed()
	if active and not _tether_was_active:
		AudioManager.play_sfx("tether")
	_tether_was_active = active
	var gd: float = float(player.gravity_direction)
	if not tether.monitoring:
		tether.monitoring = true
	tether.rotation = 0.0
	tether.position = Vector2(0.0, 28.0 * gd)
	var reach := tether.get_node_or_null("TetherReachShape") as CollisionShape2D
	if reach != null:
		reach.position = Vector2(0.0, 62.0 * gd)
	var line := tether.get_node_or_null("TetherLine") as Line2D
	if line != null:
		line.visible = active
		line.points = PackedVector2Array([Vector2.ZERO, Vector2(0.0, 140.0 * gd)])
	if not active:
		_tether_locked_rigid = null
		if line != null:
			line.width = 3.0
		return
	var bodies := tether.get_overlapping_bodies()
	if _tether_locked_rigid != null and (not is_instance_valid(_tether_locked_rigid) or not bodies.has(_tether_locked_rigid)):
		_tether_locked_rigid = null
	var pulling := false
	for body: Node2D in bodies:
		if body == player:
			continue
		if body is CharacterBody2D:
			pulling = true
			apply_tether_force(body, delta)
		elif body is RigidBody2D:
			var rb := body as RigidBody2D
			if _tether_locked_rigid == null and absf(player.velocity.x) <= TETHER_GRAB_MAX_VX:
				_tether_locked_rigid = rb
			if _tether_locked_rigid == rb:
				pulling = true
				apply_tether_force(rb, delta)
	if line != null:
		line.width = 4.5 if pulling else 2.5
		line.default_color = Color(0.45, 0.96, 1.0, 0.92) if pulling else Color(0.3, 0.78, 1.0, 0.55)


func _tether_has_rigid_target() -> bool:
	if _tether_locked_rigid != null and is_instance_valid(_tether_locked_rigid):
		return true
	if absf(player.velocity.x) > TETHER_GRAB_MAX_VX:
		return false
	var tether := player.get_node_or_null("TetherBeam") as Area2D
	if tether == null or not tether.monitoring:
		return false
	for body: Node2D in tether.get_overlapping_bodies():
		if body is RigidBody2D:
			return true
	return false


func apply_tether_force(body: Node2D, delta: float) -> void:
	if body == null or body == player:
		return
	var gd: float = float(player.gravity_direction)
	var target_vy: float = player.velocity.y - TETHER_LIFT_SPEED * gd
	if body is CharacterBody2D:
		var character := body as CharacterBody2D
		character.velocity.y = move_toward(character.velocity.y, target_vy, TETHER_PULL_RATE * delta)
	elif body is RigidBody2D:
		var rigid := body as RigidBody2D
		rigid.sleeping = false
		var dy_from_ship := (rigid.global_position.y - player.global_position.y) * gd
		var vy_along := rigid.linear_velocity.y * gd
		# Nếu khối nằm dưới điểm treo -> nâng lên mượt; nếu sát bụng tàu -> giữ ổn định theo tàu, không đập giật.
		var lift_force := -TETHER_RIGID_FORCE * gd * rigid.mass
		if dy_from_ship <= TETHER_HOLD_DISTANCE:
			var hold_accel := 1800.0 + (dy_from_ship - TETHER_HOLD_DISTANCE) * 28.0 + (vy_along - player.velocity.y * gd) * 12.0
			lift_force = -clampf(hold_accel, 200.0, 2600.0) * gd * rigid.mass
		var lift_blend := clampf(1.0 - maxf(0.0, dy_from_ship - TETHER_HOLD_DISTANCE) / 90.0, 0.2, 1.0)
		var follow_fx := clampf((player.global_position.x - rigid.global_position.x) * 18.0 + (player.velocity.x - rigid.linear_velocity.x) * 4.0, -1400.0, 1400.0) * lift_blend * rigid.mass
		rigid.apply_central_force(Vector2(follow_fx, lift_force))
