@tool
class_name GdDecoBlock
extends Node2D

## Khối trang trí kiểu Geometry Dash (không có va chạm), hỗ trợ xoay/nhịp đập
## và tự động ăn theo màu RGBA trang trí của màn hoặc màu RGBA tùy chỉnh riêng.

@export_enum("NEON_GRID", "CHEVRON_CORE", "DIAMOND_REACTOR", "CYBER_PILLAR", "HOLO_FRAME", "CYBER_GEAR") var block_type: int = 0:
	set(value):
		block_type = clampi(value, 0, 5)
		_apply_visual()

@export var block_scale: float = 1.0:
	set(value):
		block_scale = clampf(value, 0.25, 4.0)
		_apply_visual()

@export var spin_speed: float = 0.0
@export var pulse_amount: float = 0.0
@export var rotation_step_deg: float = 0.0:
	set(value):
		rotation_step_deg = value
		_apply_visual()

@export_enum("DECO_CHANNEL", "TERRAIN_CHANNEL", "CUSTOM_RGBA") var color_channel: int = 0:
	set(value):
		color_channel = clampi(value, 0, 2)
		_apply_custom_material()

@export var custom_color: Color = Color(0.0, 0.94, 1.0, 1.0):
	set(value):
		custom_color = value
		_apply_custom_material()

const BLOCK_TEXTURES := {
	0: preload("res://assets/sprites/gd_deco_grid.png"),
	1: preload("res://assets/sprites/gd_deco_chevron.png"),
	2: preload("res://assets/sprites/gd_deco_diamond.png"),
	3: preload("res://assets/sprites/gd_deco_pillar.png"),
	4: preload("res://assets/sprites/gd_deco_frame.png"),
	5: preload("res://assets/sprites/gd_deco_gear.png"),
}

var _pulse_time: float = 0.0
var _custom_mat: ShaderMaterial = null


func _ready() -> void:
	_pulse_time = fmod(absf(global_position.x) * 0.017, TAU)
	_apply_visual()
	_apply_custom_material()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var spr := get_node_or_null("Sprite2D") as Sprite2D
	if spr == null:
		return
	if absf(spin_speed) > 0.001:
		spr.rotation += spin_speed * delta
	if pulse_amount > 0.001:
		_pulse_time += delta * 4.5
		var p := 1.0 + sin(_pulse_time) * pulse_amount * 0.14
		spr.scale = Vector2(block_scale * p, block_scale * p)


func _apply_visual() -> void:
	var spr := get_node_or_null("Sprite2D") as Sprite2D
	if spr == null:
		return
	spr.texture = BLOCK_TEXTURES.get(block_type, BLOCK_TEXTURES[0])
	spr.scale = Vector2(block_scale, block_scale)
	spr.rotation_degrees = rotation_step_deg


func _apply_custom_material() -> void:
	var spr := get_node_or_null("Sprite2D") as Sprite2D
	if spr == null:
		return
	if color_channel == 2:
		if _custom_mat == null:
			_custom_mat = LevelColorStyle.make_recolor_material(custom_color)
		else:
			LevelColorStyle.update_material_color(_custom_mat, custom_color)
		spr.material = _custom_mat


func apply_shared_material(mat: ShaderMaterial) -> void:
	if color_channel == 2:
		return
	var spr := get_node_or_null("Sprite2D") as Sprite2D
	if spr != null:
		spr.material = mat
