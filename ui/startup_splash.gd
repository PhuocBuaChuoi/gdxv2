class_name StartupSplashOverlay
extends CanvasLayer

## Màn hình khởi động Wandering Duo kèm logo Easy Anti-Cheat (chạy 1 lần duy nhất khi mở game).
## Tự động bỏ qua trong chế độ headless / test / CLI screenshot để không làm chậm kiểm thử.

const APP_ICON_PATH := "res://assets/sprites/app_icon.png"
const TITLE_LOGO_PATH := "res://assets/sprites/ui_logo_wandering_duo.png"
const EAC_LOGO_PATH := "res://assets/sprites/eac_logo.png"

static var _shown_once: bool = false

var _root: Control = null
var _bar: ProgressBar = null
var _status_lbl: Label = null
var _dismissed: bool = false


static func should_show() -> bool:
	if _shown_once:
		return false
	if DisplayServer.get_name() == "headless" or Engine.is_editor_hint():
		return false
	var uargs := OS.get_cmdline_user_args()
	if uargs.has("--self-check") or uargs.has("--screenshot") or uargs.has("--no-splash"):
		return false
	return true


static func attach_to(parent: Node) -> StartupSplashOverlay:
	if parent == null or not should_show():
		return null
	_shown_once = true
	var overlay := StartupSplashOverlay.new()
	overlay.name = "StartupSplashOverlay"
	parent.add_child(overlay)
	return overlay


func _ready() -> void:
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_run_intro_sequence()


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.03, 0.05, 0.10, 1.0)
	_root.add_child(bg)

	var center_box := VBoxContainer.new()
	center_box.set_anchors_preset(Control.PRESET_CENTER)
	center_box.offset_left = -310.0
	center_box.offset_right = 310.0
	center_box.offset_top = -220.0
	center_box.offset_bottom = 170.0
	center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center_box.add_theme_constant_override("separation", 18)
	_root.add_child(center_box)

	var emblem := TextureRect.new()
	emblem.custom_minimum_size = Vector2(156, 156)
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists(APP_ICON_PATH):
		emblem.texture = load(APP_ICON_PATH) as Texture2D
	center_box.add_child(emblem)

	var title_tr := TextureRect.new()
	title_tr.custom_minimum_size = Vector2(460, 128)
	title_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	title_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists(TITLE_LOGO_PATH):
		title_tr.texture = load(TITLE_LOGO_PATH) as Texture2D
	center_box.add_child(title_tr)

	_status_lbl = Label.new()
	_status_lbl.text = "Initializing Easy Anti-Cheat & Integrity Guard..."
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.add_theme_color_override("font_color", Color(0.58, 0.90, 1.0, 0.92))
	_status_lbl.add_theme_font_size_override("font_size", 16)
	center_box.add_child(_status_lbl)

	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(420, 10)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_bar.min_value = 0.0
	_bar.max_value = 100.0
	_bar.value = 10.0
	_bar.show_percentage = false
	center_box.add_child(_bar)

	# Easy Anti-Cheat Logo nổi bật ở góc dưới phải màn hình khởi động
	var eac_panel := PanelContainer.new()
	eac_panel.name = "StartupEacLogoPanel"
	eac_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	eac_panel.offset_left = -332.0
	eac_panel.offset_right = -24.0
	eac_panel.offset_top = -104.0
	eac_panel.offset_bottom = -22.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.10, 0.19, 0.92)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.24, 0.85, 1.0, 0.65)
	sb.corner_radius_top_left = 8
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_left = 8
	sb.corner_radius_bottom_right = 8
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	eac_panel.add_theme_stylebox_override("panel", sb)
	var eac_tex := TextureRect.new()
	eac_tex.custom_minimum_size = Vector2(284, 70)
	eac_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	eac_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists(EAC_LOGO_PATH):
		eac_tex.texture = load(EAC_LOGO_PATH) as Texture2D
	eac_panel.add_child(eac_tex)
	_root.add_child(eac_panel)


func _run_intro_sequence() -> void:
	_root.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(_bar, "value", 100.0, 1.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.25)
	tw.tween_property(_root, "modulate:a", 0.0, 0.35)
	tw.tween_callback(queue_free)


func _unhandled_input(event: InputEvent) -> void:
	if _dismissed:
		return
	if event is InputEventKey and event.pressed:
		_dismiss_now()
	elif event is InputEventMouseButton and event.pressed:
		_dismiss_now()


func _dismiss_now() -> void:
	_dismissed = true
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, 0.18)
	tw.tween_callback(queue_free)
