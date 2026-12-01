class_name FloatingBox
extends RigidBody2D

## Bonus — khối năng lượng có thể được giữ lơ lửng bởi BalancedFloatPair.
@export var pairable: bool = true

## Vị trí lúc bắt đầu màn: hộp phải quay lại đây khi hồi sinh ở checkpoint.
## Trước đây hộp không nằm trong nhóm `checkpoint_resettable`, nên bị đẩy xuống
## hố gai là mất vĩnh viễn: nút HOLD chỉ còn mở khi có player đứng đè, mà cổng
## đích đòi cả 2 player -> màn không thể thắng dù bấm R.
var _home: Vector2 = Vector2.ZERO


func _ready() -> void:
	_home = global_position
	add_to_group("checkpoint_resettable")


func set_floating(enabled: bool) -> void:
	gravity_scale = 0.0 if enabled else 1.0


func reset_to_checkpoint(_snapshot: CheckpointSnapshot = null) -> void:
	global_position = _home
	rotation = 0.0
	linear_velocity = Vector2.ZERO
	angular_velocity = 0.0
	sleeping = false


func home_position() -> Vector2:
	return _home
