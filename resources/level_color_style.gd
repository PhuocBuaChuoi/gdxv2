class_name LevelColorStyle
extends RefCounted

## Tiện ích quản lý ShaderMaterial đổi màu RGBA bảo toàn độ sáng & tương phản
## cho TerrainLayer, DecoProp và GdDecoBlock.

const RECOLOR_SHADER := preload("res://shaders/recolor_preserve_luma.gdshader")
const DEFAULT_TERRAIN_COLOR := Color(0.0, 0.94, 1.0, 1.0)
const DEFAULT_DECO_COLOR := Color(0.0, 0.94, 1.0, 1.0)


static func is_default_rgba(c: Color) -> bool:
	return (
		absf(c.r - DEFAULT_TERRAIN_COLOR.r) < 0.02
		and absf(c.g - DEFAULT_TERRAIN_COLOR.g) < 0.02
		and absf(c.b - DEFAULT_TERRAIN_COLOR.b) < 0.02
		and absf(c.a - DEFAULT_TERRAIN_COLOR.a) < 0.02
	)


static func make_recolor_material(rgba: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = RECOLOR_SHADER
	update_material_color(mat, rgba)
	return mat


static func update_material_color(mat: ShaderMaterial, rgba: Color) -> void:
	if mat == null:
		return
	mat.set_shader_parameter("target_color", rgba)
	mat.set_shader_parameter("recolor_strength", 0.0 if is_default_rgba(rgba) else 1.0)


static func color_from_variant(raw: Variant, fallback: Color = DEFAULT_TERRAIN_COLOR) -> Color:
	if raw is Color:
		return raw as Color
	if raw is Array:
		var arr := raw as Array
		if arr.size() >= 3:
			var r := clampf(float(arr[0]), 0.0, 1.0)
			var g := clampf(float(arr[1]), 0.0, 1.0)
			var b := clampf(float(arr[2]), 0.0, 1.0)
			var a := clampf(float(arr[3]), 0.0, 1.0) if arr.size() >= 4 else 1.0
			return Color(r, g, b, a)
	if raw is String:
		var s := (raw as String).strip_edges()
		if s != "" and Color.html_is_valid(s):
			return Color.html(s)
	return fallback


static func color_to_array(c: Color) -> Array[float]:
	return [
		snappedf(clampf(c.r, 0.0, 1.0), 0.001),
		snappedf(clampf(c.g, 0.0, 1.0), 0.001),
		snappedf(clampf(c.b, 0.0, 1.0), 0.001),
		snappedf(clampf(c.a, 0.0, 1.0), 0.001),
	]
