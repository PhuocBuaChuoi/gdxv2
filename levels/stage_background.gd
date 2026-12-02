extends Parallax2D

## Bonus asset — background Parallax2D thuần visual, độc lập gameplay logic.
## Hỗ trợ 5 theme nền màn: FOREST, BRIGHT, VOLCANO, GLACIER, NEON_CITY.

const Catalog = preload("res://resources/potential_assets.gd")
const BG_TEXTURES := {
	"FOREST": "res://assets/sprites/bg_cyber_forest.png",
	"BRIGHT": "res://assets/sprites/bg_cyber_sky.png",
	"VOLCANO": "res://assets/sprites/bg_cyber_volcano.png",
	"GLACIER": "res://assets/sprites/bg_cyber_glacier.png",
	"NEON_CITY": "res://assets/sprites/bg_cyber_city.png",
}

@export_enum("FOREST", "BRIGHT", "VOLCANO", "GLACIER", "NEON_CITY") var background: String = "FOREST":
	set(value):
		background = value
		if is_inside_tree() and _sprite != null:
			apply_background()
@export var custom_texture: Texture2D = null
## Độ sáng nền (1.0 chuẩn, <1.0 cho màn đêm/cave để neon gameplay nổi).
@export_range(0.4, 1.0) var dim: float = 1.0
## Tốc độ trôi ngang tự động (px/s, 0 = tắt).
@export_range(0.0, 40.0) var drift_speed: float = 6.0

var _drift: float = 0.0

static var _cached_tile_key: String = ""
static var _cached_tile_tex: Texture2D = null

@onready var _layer: ParallaxLayer = $FarLayer
@onready var _sprite: Sprite2D = $FarLayer/Sprite2D


func _ready() -> void:
	apply_background()


func _process(delta: float) -> void:
	if drift_speed <= 0.0 or _layer == null:
		return
	var span := maxf(1.0, repeat_size.x)
	_drift = fmod(_drift + drift_speed * delta, span)
	scroll_offset.x = _drift


func _load_bg_on_demand(path: String) -> Texture2D:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var vault := tree.root.get_node_or_null("AssetVault")
		if vault != null and vault.has_method("get_texture"):
			var vtex := vault.call("get_texture", path) as Texture2D
			if vtex != null:
				return vtex
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func apply_background() -> void:
	var tex: Texture2D = custom_texture
	var cache_key := ""
	if tex == null:
		var path: String = str(BG_TEXTURES.get(background, BG_TEXTURES["FOREST"]))
		tex = _load_bg_on_demand(path)
		cache_key = path
		if tex == null:
			var fallback: String = Catalog.BACKGROUND_FOREST if background != "BRIGHT" else Catalog.BACKGROUND_BRIGHT
			tex = load(fallback) as Texture2D
			cache_key = fallback
	if tex == null or tex.get_width() <= 0:
		return
	var tile_tex: Texture2D = null
	if cache_key != "" and _cached_tile_key == cache_key and _cached_tile_tex != null:
		tile_tex = _cached_tile_tex
	else:
		tile_tex = _tileable_texture(tex)
		if cache_key != "":
			_cached_tile_key = cache_key
			_cached_tile_tex = tile_tex
	_sprite.texture = tile_tex
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var vw: float = float(ProjectSettings.get_setting("display/window/size/viewport_width", 1920))
	var vh: float = float(ProjectSettings.get_setting("display/window/size/viewport_height", 1080))
	var in_ui_menu := get_parent() is Control
	var mult: float = 1.0 if in_ui_menu else 1.55
	var s: float = maxf(vw / tex.get_width(), vh / tex.get_height()) * mult
	_sprite.scale = Vector2(s, s)
	var center_y: float = vh * 0.5 if in_ui_menu else 340.0
	_sprite.modulate = Color(dim, dim, dim)
	var span: float = tile_tex.get_width() * s
	_sprite.position = Vector2(span * 0.5, center_y)
	scroll_scale = Vector2(0.12, 0.04)
	repeat_size = Vector2(span, 0.0)
	repeat_times = 16


func _tileable_texture(source: Texture2D) -> Texture2D:
	var src := source.get_image()
	if src == null or src.is_empty():
		return source
	var w := src.get_width()
	var h := src.get_height()
	var tile := Image.create(w * 2, h, false, src.get_format())
	tile.blit_rect(src, Rect2i(0, 0, w, h), Vector2i.ZERO)
	var flipped := src.duplicate()
	flipped.flip_x()
	tile.blit_rect(flipped, Rect2i(0, 0, w, h), Vector2i(w, 0))
	return ImageTexture.create_from_image(tile)
