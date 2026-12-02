class_name MenuDancer
extends Node2D

## T8.01 — Nhân vật chạy/nhảy tương tác trên Menu chính.
## Hỗ trợ: tự động bật nhảy theo nhịp + điều khiển nhảy bằng phím (P1: W/Space, P2: Up) hoặc Click!
## Tự động đồng bộ skin đã trang bị từ Shop.

const Skins = preload("res://resources/character_skins.gd")
const GRAVITY := 1650.0
const JUMP_VELOCITY := -560.0

@export var player_id: int = 1
@export var dancer_color: Color = Color(0, 0.9, 1.0)
@export var phase: float = 0.0
@export var speed: float = 3.2
@export var hop_height: float = 28.0
@export var skin_name: String = "NONE"
@export var flip_facing: bool = false

var _base_y: float = 0.0
var _t: float = 0.0
var _jump_offset: float = 0.0
var _jump_vy: float = 0.0
var _airborne: bool = false
var _auto_jump_cooldown: float = 2.4
var _body: Polygon2D = null
var _outline: Line2D = null
var _skin_node: Node2D = null
var _active_skin_key: String = ""
var _current_anim_state: String = ""


func _ready() -> void:
	_base_y = position.y
	_auto_jump_cooldown = 1.4 + fmod(absf(phase) * 0.7, 1.8)
	var square := PackedVector2Array([
		Vector2(-18, -26), Vector2(18, -26), Vector2(26, -18), Vector2(26, 18),
		Vector2(18, 26), Vector2(-18, 26), Vector2(-26, 18), Vector2(-26, -18)
	])
	_body = Polygon2D.new()
	_body.name = "Body"
	_body.polygon = square
	_body.color = Color(dancer_color, 0.55)
	add_child(_body)

	_outline = Line2D.new()
	_outline.name = "Outline"
	_outline.points = PackedVector2Array(square)
	_outline.points.append(square[0])
	_outline.width = 3.0
	_outline.default_color = dancer_color
	add_child(_outline)

	refresh_skin()


func refresh_skin() -> void:
	var resolved := skin_name.to_lower()
	var mgr := get_node_or_null("/root/LevelManager")
	if mgr != null and mgr.has_method("get_equipped_skin"):
		resolved = str(mgr.call("get_equipped_skin", player_id)).to_lower()
	_active_skin_key = resolved
	if _skin_node != null and is_instance_valid(_skin_node):
		_skin_node.queue_free()
		_skin_node = null
	_current_anim_state = ""

	if resolved != "none" and Skins.has_skin(resolved):
		var initial_state := _desired_ground_anim()
		_skin_node = Skins.make_skin_visual(resolved, initial_state, 8.0, 86.0, Color.WHITE)
		if _skin_node != null:
			_apply_sprite_facing()
			add_child(_skin_node)
			_current_anim_state = initial_state
			if _body != null:
				_body.visible = false
			if _outline != null:
				_outline.visible = false
	else:
		if _body != null:
			_body.visible = true
		if _outline != null:
			_outline.visible = true


func _desired_ground_anim() -> String:
	if _active_skin_key == Skins.BIRD:
		return "run_left" if flip_facing else "run_right"
	if Skins.has_state(_active_skin_key, "run"):
		return "run"
	return "idle"


func _apply_sprite_facing() -> void:
	if _skin_node == null:
		return
	var spr := _skin_node.get_node_or_null("Body") as AnimatedSprite2D
	if spr == null:
		return
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.flip_h = false
	var sx := -1.0 if (flip_facing and _active_skin_key != Skins.BIRD) else 1.0
	_skin_node.scale = Vector2(sx, 1.0)


func _set_skin_anim(state: String) -> void:
	if _skin_node == null or _active_skin_key == "" or state == _current_anim_state:
		return
	var spr := _skin_node.get_node_or_null("Body") as AnimatedSprite2D
	if spr == null:
		return
	var use_state := state if Skins.has_state(_active_skin_key, state) else _desired_ground_anim()
	var frames_list: Array = Skins.state_frames(_active_skin_key, use_state)
	var frames := SpriteFrames.new()
	frames.set_animation_speed("default", 8.0)
	for tex in frames_list:
		frames.add_frame("default", tex, 1.0)
	spr.sprite_frames = frames
	_current_anim_state = state
	_apply_sprite_facing()
	if frames.get_frame_count("default") > 0:
		spr.play("default")


func trigger_jump(strength: float = 1.0) -> bool:
	_jump_vy = JUMP_VELOCITY * clampf(strength, 0.5, 1.35)
	_airborne = true
	if _jump_offset > -1.0:
		_jump_offset = -2.0
	_auto_jump_cooldown = 2.6
	scale = Vector2(0.84, 1.22)
	_set_skin_anim("jump")
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_sfx", "jump")
	return true


func is_jumping() -> bool:
	return _airborne or _jump_offset < -2.0


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var action := "p2_jump" if player_id == 2 else "p1_jump"
	if event.is_action_pressed(action):
		trigger_jump(1.0)
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var local_d := to_local(mb.position)
			if local_d.length() <= 72.0:
				trigger_jump(1.05)


func _process(delta: float) -> void:
	_t += delta
	if _airborne:
		_jump_vy += GRAVITY * delta
		_jump_offset += _jump_vy * delta
		if _jump_offset >= 0.0:
			_jump_offset = 0.0
			_jump_vy = 0.0
			_airborne = false
			scale = Vector2(1.18, 0.84)
			_set_skin_anim(_desired_ground_anim())
	else:
		_auto_jump_cooldown -= delta
		if _auto_jump_cooldown <= 0.0 and _t > 1.0:
			_auto_jump_cooldown = 3.0 + phase * 0.4
			_jump_vy = JUMP_VELOCITY * 0.78
			_airborne = true
			_jump_offset = -2.0
			_set_skin_anim("jump")

	scale = scale.lerp(Vector2.ONE, minf(1.0, delta * 12.0))
	var cycle := _t * speed + phase
	var idle_hop := absf(sin(cycle)) * (hop_height * 0.45 if not _airborne else 0.0)
	position.y = _base_y + _jump_offset - idle_hop
	if _airborne:
		rotation = clampf(_jump_vy * 0.00028, -0.18, 0.18) * (-1.0 if flip_facing else 1.0)
	else:
		rotation = sin(cycle) * 0.07 if _skin_node != null else sin(cycle) * 0.16
