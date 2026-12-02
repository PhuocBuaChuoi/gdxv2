class_name CharacterSkins
extends RefCounted

## Quản lý 3 skin cơ bản (bird, bunny, frog) + 5 skin pixel-art mở rộng trong Shop.
## Lưu ý: all_skins() giữ nguyên 3 skin cơ bản để bảo toàn tương thích unit test tài nguyên gốc;
## all_playable_skins() và shop_catalog() trả về đầy đủ 8 skin cho gameplay, Menu & Shop.

const Frames = preload("res://resources/asset_frames.gd")
const Catalog = preload("res://resources/potential_assets.gd")

const BIRD := "bird"
const BUNNY := "bunny"
const FROG := "frog"
const CYBER_CAT := "cyber_cat"
const ASTRO_BOT := "astro_bot"
const PLASMA_FOX := "plasma_fox"
const SHADOW_NINJA := "shadow_ninja"
const SOLAR_DRAGON := "solar_dragon"

const SKIN_SHEET := {
	BIRD: "res://potential_Assets/414106291_1106212887401608_3683585317607262297_n.png",
	BUNNY: "res://potential_Assets/843571651_1597512422056563_8475109056225243844_n.png",
	FROG: "res://potential_Assets/849134050_4846796575550706_3729985077334381458_n.png",
}

const STRIP_SKINS := {
	CYBER_CAT: "res://assets/sprites/skins/skin_cyber_cat.png",
	ASTRO_BOT: "res://assets/sprites/skins/skin_astro_bot.png",
	PLASMA_FOX: "res://assets/sprites/skins/skin_plasma_fox.png",
	SHADOW_NINJA: "res://assets/sprites/skins/skin_shadow_ninja.png",
	SOLAR_DRAGON: "res://assets/sprites/skins/skin_solar_dragon.png",
}

## Frame index tính theo hàng trên-xuống, trái-sang-phải của sheet.
const SKIN_STATES := {
	BIRD: {
		"idle": [0, 1, 2],
		"run_left": [3, 4, 5],
		"run_right": [6, 7, 8],
		"jump": [7],
		"flip": [9, 10, 11],
	},
	BUNNY: {
		"idle": [0, 1, 2, 3],
		"run": [20, 21, 22, 23],
		"jump": [4, 5, 6, 7],
		"crouch": [24, 25, 26, 27],
	},
	FROG: {
		"idle": [0, 1, 2, 3, 4, 5, 6, 7],
		"run": [16, 17, 18, 19, 20, 21, 22, 23],
		"jump": [8, 9, 10, 11, 12, 13, 14, 15],
		"flip": [24, 25, 26, 27, 28, 29, 30, 31],
	},
}

const STRIP_STATES := {
	"idle": [0],
	"run": [1, 2],
	"jump": [3],
}

## Đo từ bounding box pixel thực tế (opaque bounds) của từng skin để chuẩn hóa tỉ lệ & căn tâm
## đồng nhất giữa Gameplay (48px), MainMenu Dancer (86px) và SkinShop Preview (40px / 88px).
const SKIN_METRICS := {
	BIRD: {
		"content_height": 80.0,
		"content_width": 74.0,
		"center_offset": Vector2(-0.2, 5.7),
		"scale_bias": 1.0,
	},
	BUNNY: {
		"content_height": 29.0,
		"content_width": 27.0,
		"center_offset": Vector2(0.0, 2.5),
		"scale_bias": 0.96,
	},
	FROG: {
		"content_height": 65.0,
		"content_width": 62.0,
		"center_offset": Vector2(0.0, 1.4),
		"scale_bias": 1.0,
	},
	CYBER_CAT: {
		"content_height": 48.0,
		"content_width": 48.0,
		"center_offset": Vector2(-4.0, 0.0),
		"scale_bias": 1.0,
	},
	ASTRO_BOT: {
		"content_height": 55.5,
		"content_width": 46.0,
		"center_offset": Vector2(-2.8, -3.8),
		"scale_bias": 1.0,
	},
	PLASMA_FOX: {
		"content_height": 50.0,
		"content_width": 50.0,
		"center_offset": Vector2(-5.0, -1.0),
		"scale_bias": 1.0,
	},
	SHADOW_NINJA: {
		"content_height": 52.0,
		"content_width": 50.0,
		"center_offset": Vector2(-5.0, -2.0),
		"scale_bias": 1.0,
	},
	SOLAR_DRAGON: {
		"content_height": 56.0,
		"content_width": 58.0,
		"center_offset": Vector2(1.0, -3.0),
		"scale_bias": 0.98,
	},
}

static var _preview_cache: Dictionary = {}

const SHOP_ITEMS := [
	{"id": BIRD, "name_key": "skin_name_bird", "desc_key": "skin_desc_bird", "price": 0, "accent": Color(0.24, 0.94, 1.0)},
	{"id": FROG, "name_key": "skin_name_frog", "desc_key": "skin_desc_frog", "price": 0, "accent": Color(0.32, 0.96, 0.54)},
	{"id": BUNNY, "name_key": "skin_name_bunny", "desc_key": "skin_desc_bunny", "price": 40, "accent": Color(0.92, 0.96, 1.0)},
	{"id": CYBER_CAT, "name_key": "skin_name_cyber_cat", "desc_key": "skin_desc_cyber_cat", "price": 60, "accent": Color(0.32, 0.92, 1.0)},
	{"id": ASTRO_BOT, "name_key": "skin_name_astro_bot", "desc_key": "skin_desc_astro_bot", "price": 100, "accent": Color(0.46, 0.78, 1.0)},
	{"id": PLASMA_FOX, "name_key": "skin_name_plasma_fox", "desc_key": "skin_desc_plasma_fox", "price": 140, "accent": Color(1.0, 0.56, 0.22)},
	{"id": SHADOW_NINJA, "name_key": "skin_name_shadow_ninja", "desc_key": "skin_desc_shadow_ninja", "price": 180, "accent": Color(0.96, 0.34, 0.52)},
	{"id": SOLAR_DRAGON, "name_key": "skin_name_solar_dragon", "desc_key": "skin_desc_solar_dragon", "price": 250, "accent": Color(1.0, 0.78, 0.24)},
]


static func all_skins() -> Array:
	return [BIRD, BUNNY, FROG]


static func all_playable_skins() -> Array:
	return [BIRD, FROG, BUNNY, CYBER_CAT, ASTRO_BOT, PLASMA_FOX, SHADOW_NINJA, SOLAR_DRAGON]


static func has_skin(skin_id: String) -> bool:
	return all_playable_skins().has(skin_id.to_lower())


static func shop_catalog() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item in SHOP_ITEMS:
		out.append((item as Dictionary).duplicate())
	return out


static func skin_info(skin_id: String) -> Dictionary:
	var key := skin_id.to_lower()
	for item in SHOP_ITEMS:
		if str(item["id"]) == key:
			return (item as Dictionary).duplicate()
	return {}


static func is_strip_skin(skin_id: String) -> bool:
	return STRIP_SKINS.has(skin_id.to_lower())


static func sheet_of(skin: String) -> String:
	var key := skin.to_lower()
	if SKIN_SHEET.has(key):
		return str(SKIN_SHEET[key])
	if STRIP_SKINS.has(key):
		return str(STRIP_SKINS[key])
	return ""


static func states(skin: String) -> Dictionary:
	var key := skin.to_lower()
	if is_strip_skin(key):
		return STRIP_STATES.duplicate()
	return (SKIN_STATES.get(key, {}) as Dictionary).duplicate()


static func has_state(skin: String, state: String) -> bool:
	var key := skin.to_lower()
	if is_strip_skin(key):
		return STRIP_STATES.has(state)
	return (SKIN_STATES.get(key, {}) as Dictionary).has(state)


static func _strip_frame_texture(path: String, idx: int) -> Texture2D:
	var tex := load(path) as Texture2D
	if tex == null:
		return null
	var fw := mini(64, maxi(1, int(tex.get_width() / 4)))
	var fh := maxi(1, int(tex.get_height()))
	var atlas := AtlasTexture.new()
	atlas.atlas = tex
	atlas.region = Rect2(float(clampi(idx, 0, 3) * fw), 0.0, float(fw), float(fh))
	return atlas


## Texture từng frame của state (Atlas trực tiếp hoặc đã tách nền).
static func state_frames(skin: String, state: String) -> Array:
	var key := skin.to_lower()
	var out: Array = []
	var sheet := sheet_of(key)
	if sheet == "":
		return out
	if is_strip_skin(key):
		var indices := STRIP_STATES.get(state, [0]) as Array
		for i in indices:
			var at := _strip_frame_texture(sheet, int(i))
			if at != null:
				out.append(at)
		return out
	var use_alpha: bool = bool(Frames.grid(sheet).get("has_alpha", true))
	for i in ((SKIN_STATES.get(key, {}) as Dictionary).get(state, []) as Array):
		var idx: int = clampi(int(i), 0, maxi(Frames.frame_count(sheet) - 1, 0))
		if use_alpha:
			out.append(Frames.frame_texture(sheet, idx))
		else:
			out.append(Frames.keyed_frame(sheet, idx))
	return out


static func skin_metrics(skin_id: String) -> Dictionary:
	var key := skin_id.to_lower()
	if SKIN_METRICS.has(key):
		return (SKIN_METRICS[key] as Dictionary).duplicate()
	return {
		"content_height": 48.0,
		"content_width": 48.0,
		"center_offset": Vector2.ZERO,
		"scale_bias": 1.0,
	}


static func visual_scale(skin_id: String, target_height: float = 48.0) -> Vector2:
	var key := skin_id.to_lower()
	if target_height <= 0.0:
		return Vector2.ONE
	if SKIN_METRICS.has(key):
		var m := SKIN_METRICS[key] as Dictionary
		var ch := maxf(float(m.get("content_height", 48.0)), 1.0)
		var bias := float(m.get("scale_bias", 1.0))
		var s := (target_height * bias) / ch
		return Vector2(s, s)
	if is_strip_skin(key):
		var s := target_height / 52.0
		return Vector2(s, s)
	var fs: Vector2i = Frames.grid(sheet_of(key)).get("frame_size", Vector2i(1, 1))
	return Frames.fit_scale(fs, target_height)


static func visual_offset(skin_id: String) -> Vector2:
	var key := skin_id.to_lower()
	if SKIN_METRICS.has(key):
		var m := SKIN_METRICS[key] as Dictionary
		var co: Vector2 = m.get("center_offset", Vector2.ZERO) as Vector2
		return -co
	return Vector2.ZERO


static func _crop_preview_image(src_tex: Texture2D) -> Texture2D:
	if src_tex == null:
		return null
	var img := src_tex.get_image()
	if img == null or img.is_empty():
		return src_tex
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var min_x := w
	var min_y := h
	var max_x := -1
	var max_y := -1
	for y in range(h):
		for x in range(w):
			if img.get_pixel(x, y).a > 0.15:
				if x < min_x:
					min_x = x
				if y < min_y:
					min_y = y
				if x > max_x:
					max_x = x
				if y > max_y:
					max_y = y
	if max_x < min_x or max_y < min_y:
		return src_tex
	var bw := max_x - min_x + 1
	var bh := max_y - min_y + 1
	var side := maxi(bw, bh)
	var pad := maxi(2, int(ceil(float(side) * 0.12)))
	var canvas_size := side + pad * 2
	var out := Image.create(canvas_size, canvas_size, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	var dst_x := (canvas_size - bw) / 2
	var dst_y := (canvas_size - bh) / 2
	out.blit_rect(img, Rect2i(min_x, min_y, bw, bh), Vector2i(dst_x, dst_y))
	return ImageTexture.create_from_image(out)


static func preview_texture(skin_id: String) -> Texture2D:
	var key := skin_id.to_lower()
	if _preview_cache.has(key):
		return _preview_cache[key] as Texture2D
	var frames := state_frames(key, "idle")
	if frames.is_empty():
		return null
	var cropped := _crop_preview_image(frames[0] as Texture2D)
	if cropped != null:
		_preview_cache[key] = cropped
	return cropped


## VisualRoot chạy animation state, gắn vào player/enemy được ngay.
static func make_skin_visual(skin: String, state: String, fps: float = 8.0, target_height: float = 48.0, modulate: Color = Color.WHITE) -> Node2D:
	var key := skin.to_lower()
	var root := Node2D.new()
	root.name = "VisualRoot"
	var frames_list: Array = state_frames(key, state)
	var anim := AnimatedSprite2D.new()
	anim.name = "Body"
	anim.centered = true
	anim.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var frames := SpriteFrames.new()
	frames.set_animation_speed("default", maxf(fps, 0.01))
	for t in frames_list:
		frames.add_frame("default", t, 1.0 / maxf(fps, 0.01))
	anim.frames = frames
	anim.scale = visual_scale(key, target_height)
	anim.offset = visual_offset(key)
	anim.modulate = modulate
	if frames.get_frame_count("default") > 0:
		anim.play("default")
	root.add_child(anim)
	return root
