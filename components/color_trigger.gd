class_name ColorTrigger
extends Area2D

## Bộ kích hoạt đổi màu kiểu Geometry Dash hỗ trợ nhiều điều kiện:
##   0 = ON_TOUCH      (Người chơi chạm vùng trigger)
##   1 = ON_BUTTON     (Nút áp lực nối dây được nhấn / nhả)
##   2 = ON_FORM       (Người chơi đổi sang dạng CUBE/SHIP/UFO/DASH)
##   3 = ON_CHECKPOINT (Kích hoạt điểm lưu checkpoint)
##   4 = ON_TIME       (Khi thời gian màn chơi đạt trigger_time giây)

enum ConditionType { ON_TOUCH = 0, ON_BUTTON = 1, ON_FORM = 2, ON_CHECKPOINT = 3, ON_TIME = 4 }
enum TargetChannel { TERRAIN = 0, DECO = 1, ALL = 2 }

signal color_triggered(target_channel: int, target_color: Color, duration: float)

@export_enum("ON_TOUCH", "ON_BUTTON", "ON_FORM", "ON_CHECKPOINT", "ON_TIME") var condition_type: int = 0
@export_enum("TERRAIN", "DECO", "ALL") var target_channel: int = 0
@export var target_color: Color = Color(1.0, 0.25, 0.45, 1.0)
@export var duration: float = 0.45
@export var one_shot: bool = true
@export var revert_on_release: bool = false
@export var required_player: StringName = &"BOTH" # BOTH | P1_ONLY | P2_ONLY
@export var required_form: StringName = &"SHIP"   # CUBE | SHIP | UFO | DASH
@export var trigger_time: float = 3.0
@export var linked_triggers: Array[NodePath] = []
@export var require_all: bool = false
@export var zone_height: float = 192.0:
	set(value):
		zone_height = clampf(value, 48.0, 960.0)
		_sync_collision_shape()

var _fired: bool = false
var _elapsed: float = 0.0
var _button_was_active: bool = false


func _ready() -> void:
	add_to_group("checkpoint_resettable")
	add_to_group("color_trigger")
	collision_layer = 0
	collision_mask = (1 << 1) | (1 << 2)
	monitoring = (condition_type == ConditionType.ON_TOUCH)
	monitorable = false
	_sync_collision_shape()

	# Ẩn biểu tượng trigger khi đang chơi thật (chỉ hiển thị trong Editor)
	var icon := get_node_or_null("EditorIcon") as CanvasItem
	if icon != null:
		icon.visible = Engine.is_editor_hint()

	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if condition_type == ConditionType.ON_FORM and not Events.player_form_changed.is_connected(_on_player_form_changed):
		Events.player_form_changed.connect(_on_player_form_changed)
	if condition_type == ConditionType.ON_CHECKPOINT and not Events.checkpoint_activated.is_connected(_on_checkpoint_activated):
		Events.checkpoint_activated.connect(_on_checkpoint_activated)


func _exit_tree() -> void:
	if Events.player_form_changed.is_connected(_on_player_form_changed):
		Events.player_form_changed.disconnect(_on_player_form_changed)
	if Events.checkpoint_activated.is_connected(_on_checkpoint_activated):
		Events.checkpoint_activated.disconnect(_on_checkpoint_activated)


func _sync_collision_shape() -> void:
	var cs := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs != null and cs.shape is RectangleShape2D:
		var rect := (cs.shape as RectangleShape2D).duplicate() as RectangleShape2D
		rect.size = Vector2(48.0, zone_height)
		cs.shape = rect


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if condition_type == ConditionType.ON_TIME:
		if _fired and one_shot:
			return
		_elapsed += delta
		if _elapsed >= maxf(0.0, trigger_time):
			activate_color_change()
	elif condition_type == ConditionType.ON_BUTTON and not linked_triggers.is_empty():
		var now_active := _linked_triggers_active()
		if now_active and not _button_was_active:
			on_trigger_activated()
		elif not now_active and _button_was_active:
			on_trigger_deactivated()
		_button_was_active = now_active


func _linked_triggers_active() -> bool:
	var valid := 0
	var active_cnt := 0
	for p in linked_triggers:
		var node := get_node_or_null(p)
		if node == null:
			continue
		valid += 1
		var is_on := bool(node.get("is_active")) if node.get("is_active") != null else false
		if is_on:
			active_cnt += 1
	if valid == 0:
		return false
	return active_cnt == valid if require_all else active_cnt > 0


func _matches_player_id(pid: int) -> bool:
	var rp := str(required_player).to_upper()
	if rp == "P1_ONLY":
		return pid == 1
	if rp == "P2_ONLY":
		return pid == 2
	return true


func _on_body_entered(body: Node2D) -> void:
	if condition_type != ConditionType.ON_TOUCH:
		return
	if not (body is GdxPlayer):
		return
	var p := body as GdxPlayer
	if not _matches_player_id(p.player_id):
		return
	activate_color_change()


func _on_player_form_changed(player_id: int, new_form: StringName) -> void:
	if condition_type != ConditionType.ON_FORM:
		return
	if not _matches_player_id(player_id):
		return
	if str(new_form).to_upper() == str(required_form).to_upper():
		activate_color_change()


func _on_checkpoint_activated(_checkpoint_id: StringName, _pos: Vector2) -> void:
	if condition_type != ConditionType.ON_CHECKPOINT:
		return
	activate_color_change()


## Nối trực tiếp với PressureButton (cùng giao diện trigger của EnergyGate / MechanizedPlatform).
func on_trigger_activated(_source: Node = null) -> void:
	if condition_type == ConditionType.ON_BUTTON:
		activate_color_change()


func on_trigger_deactivated(_source: Node = null) -> void:
	if condition_type == ConditionType.ON_BUTTON and revert_on_release:
		_revert_to_level_defaults()


func activate_color_change() -> void:
	if _fired and one_shot:
		return
	_fired = true
	var root := _find_level_root()
	if root != null and root.has_method("transition_channel_color"):
		var ch_name := _channel_name()
		root.call("transition_channel_color", ch_name, target_color, maxf(0.0, duration))
	color_triggered.emit(target_channel, target_color, duration)


func _revert_to_level_defaults() -> void:
	var root := _find_level_root()
	if root != null and root.has_method("restore_default_channel_color"):
		root.call("restore_default_channel_color", _channel_name(), maxf(0.0, duration))


func _channel_name() -> String:
	match target_channel:
		TargetChannel.TERRAIN:
			return "TERRAIN"
		TargetChannel.DECO:
			return "DECO"
		_:
			return "ALL"


func _find_level_root() -> Node:
	var cur: Node = get_parent()
	while cur != null:
		if cur.has_method("transition_channel_color"):
			return cur
		cur = cur.get_parent()
	return null


func reset_to_checkpoint(_snapshot: Variant = null) -> void:
	_fired = false
	_elapsed = 0.0
	var root := _find_level_root()
	if root != null and root.has_method("restore_default_channel_color"):
		root.call("restore_default_channel_color", _channel_name(), 0.15)
