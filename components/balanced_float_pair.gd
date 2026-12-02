class_name BalancedFloatPair
extends Node2D

## Bonus - ban can: de len hop A thi A lun xuong va hop B dang len dung ngang ay
## (va nguoc lai). Hai hop luon duoc neo ngang quanh vi tri goc nen khong bi day
## ra xa nhau khi co nguoi dung len, nho vay van dung duoc lam bac nhay qua ham.
@export var target_height: float = 0.0
@export var horizontal_separation: float = 96.0
@export var spring_strength: float = 18.0
@export var damping: float = 7.0
## Do lun toi da cua mot hop khi co dung mot nguoi choi len tren no; hop kia dang
## len dung bang do (day chinh la "chuyen trong luong" cua co che).
@export var drop_amount: float = 28.0
## Vung do "co nguoi dang dung tren hop": rong bang mat hop, cao 14px ngay tren mat.
@export var stand_probe: Vector2 = Vector2(36.0, 14.0)
## Layer cua nguoi choi (P1 = 2, P2 = 4).
@export_flags_2d_physics var player_mask: int = 6

var box_a: RigidBody2D
var box_b: RigidBody2D
var _configured: bool = false
## Neo ngang: truoc day target x lay tu chinh trung diem HIEN TAI nen khong co luc
## keo ve khoang cach goc - nguoi choi dung len la hai hop bi day ra xa nhau
## (96 -> 147px), mat cho dung de nhay qua ham.
## Toa do neo, trong KHONG GIAN CUC BO cua node nay (BoxA/BoxB la con cua no nen
## box.position cung la toa do cuc bo; tron position cua pair voi position cua hop
## se keo hop di mot doan bang toa do cua pair trong man).
var _home: Vector2 = Vector2.ZERO
## Do lech doc hien tai: >0 la A lun / B dang, <0 la nguoc lai.
var _offset: float = 0.0

func _ready() -> void:
	var a := get_node_or_null("BoxA") as RigidBody2D
	var b := get_node_or_null("BoxB") as RigidBody2D
	if a != null and b != null:
		configure(a, b)

func configure(a: RigidBody2D, b: RigidBody2D) -> void:
	box_a = a
	box_b = b
	_home = to_local(global_position)
	if is_zero_approx(target_height):
		target_height = (a.position.y + b.position.y) * 0.5
	a.gravity_scale = 0.0
	b.gravity_scale = 0.0
	# Hop luon duoc lo xo dieu khien: mot RigidBody2D dang ngu se bo qua ca
	# apply_central_force lan constant_force, nen neu de no ngu thi ca co che can
	# bang lan luc day cua nguoi choi deu mat tac dung (hop dung im giua duong).
	a.can_sleep = false
	b.can_sleep = false
	a.sleeping = false
	b.sleeping = false
	_configured = true

func _physics_process(delta: float) -> void:
	if not _configured or not is_instance_valid(box_a) or not is_instance_valid(box_b):
		return
	var load_a := _has_stander(box_a)
	var load_b := _has_stander(box_b)
	var wanted := 0.0
	if load_a and not load_b:
		wanted = drop_amount
	elif load_b and not load_a:
		wanted = -drop_amount
	_offset = move_toward(_offset, wanted, 140.0 * delta)
	var target_a := Vector2(_home.x - horizontal_separation * 0.5, target_height + _offset)
	var target_b := Vector2(_home.x + horizontal_separation * 0.5, target_height - _offset)
	_apply_balance(box_a, target_a)
	_apply_balance(box_b, target_b)

func _apply_balance(box: RigidBody2D, target: Vector2) -> void:
	var error := target - box.position
	var force := error * spring_strength - box.linear_velocity * damping
	box.sleeping = false
	box.apply_central_force(force * box.mass)

func _has_stander(box: RigidBody2D) -> bool:
	var space := get_world_2d().direct_space_state
	if space == null:
		return false
	var shape := RectangleShape2D.new()
	shape.size = stand_probe
	var params := PhysicsShapeQueryParameters2D.new()
	params.shape = shape
	params.collision_mask = player_mask
	params.collide_with_areas = false
	params.collide_with_bodies = true
	params.transform = Transform2D(0.0, box.global_position + Vector2(0.0, -20.0 - stand_probe.y * 0.5))
	return not space.intersect_shape(params, 1).is_empty()
