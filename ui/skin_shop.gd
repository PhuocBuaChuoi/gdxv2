extends Control

## Cửa hàng Skin: dùng xu qua màn để mua & trang bị skin riêng cho P1 và P2.

const MENU_SCENE := "res://ui/main_menu.tscn"
const Skins = preload("res://resources/character_skins.gd")
const PanelDecor = preload("res://ui/themed_panel_decor.gd")
const COIN_TEX := preload("res://assets/sprites/ui/coin_icon.png")

var manager: Node = null
var active_player: int = 1
var _status_timer: float = 0.0

@onready var _title_lbl: Label = $SafeMargin/MainVBox/HeaderPanel/HeaderHBox/TitleVBox/TitleLabel
@onready var _sub_lbl: Label = $SafeMargin/MainVBox/HeaderPanel/HeaderHBox/TitleVBox/SubtitleLabel
@onready var _coins_lbl: Label = $SafeMargin/MainVBox/HeaderPanel/HeaderHBox/CoinsPill/CoinsHBox/CoinsLabel
@onready var _back_btn: Button = $SafeMargin/MainVBox/HeaderPanel/HeaderHBox/BackBtn
@onready var _p1_btn: Button = $SafeMargin/MainVBox/TargetBar/TargetHBox/P1SelectBtn
@onready var _p2_btn: Button = $SafeMargin/MainVBox/TargetBar/TargetHBox/P2SelectBtn
@onready var _p1_anchor: Control = $SafeMargin/MainVBox/TargetBar/TargetHBox/P1PreviewBox/P1PreviewAnchor
@onready var _p2_anchor: Control = $SafeMargin/MainVBox/TargetBar/TargetHBox/P2PreviewBox/P2PreviewAnchor
@onready var _status_lbl: Label = $SafeMargin/MainVBox/TargetBar/TargetHBox/StatusLabel
@onready var _grid: GridContainer = $SafeMargin/MainVBox/CatalogPanel/CatalogScroll/SkinGrid


func _ready() -> void:
	if manager == null:
		manager = get_node_or_null("/root/LevelManager")
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_music", "menu")
	var header_panel := get_node_or_null("SafeMargin/MainVBox/HeaderPanel") as Control
	if header_panel != null:
		PanelDecor.attach(header_panel, false, 22.0, false)
	var catalog_panel := get_node_or_null("SafeMargin/MainVBox/CatalogPanel") as Control
	if catalog_panel != null:
		PanelDecor.attach(catalog_panel, true, 26.0, false)
	LocalePack.subscribe(Callable(self, "_on_locale_changed"))
	UiThemeManager.subscribe(Callable(self, "_on_theme_changed"))
	_apply_theme_visuals()
	rebuild()


func _exit_tree() -> void:
	LocalePack.unsubscribe(Callable(self, "_on_locale_changed"))
	UiThemeManager.unsubscribe(Callable(self, "_on_theme_changed"))


func _on_theme_changed(_theme_id: String) -> void:
	_apply_theme_visuals()


func _apply_theme_visuals() -> void:
	var bg := get_node_or_null("StageBackground")
	if bg != null:
		bg.set("background", UiThemeManager.stage_backdrop())
	if _title_lbl != null:
		_title_lbl.add_theme_color_override("font_color", UiThemeManager.accent_color())


func _process(delta: float) -> void:
	if _status_timer > 0.0:
		_status_timer = maxf(0.0, _status_timer - delta)
		if _status_timer <= 0.0 and _status_lbl != null:
			_status_lbl.text = ""


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back_pressed()


func _on_locale_changed(_loc: String) -> void:
	rebuild()


func _on_select_p1() -> void:
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_sfx", "click")
	active_player = 1
	rebuild()


func _on_select_p2() -> void:
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_sfx", "click")
	active_player = 2
	rebuild()


func _on_back_pressed() -> bool:
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_sfx", "click")
	if get_tree() != null:
		return get_tree().change_scene_to_file(MENU_SCENE) == OK
	return false


func select_player(pid: int) -> void:
	active_player = 2 if pid == 2 else 1
	rebuild()


func activate_skin(skin_id: String) -> String:
	var mgr := manager if manager != null else get_node_or_null("/root/LevelManager")
	if mgr == null:
		return "no_manager"
	var owned := bool(mgr.call("is_skin_owned", skin_id))
	var info := Skins.skin_info(skin_id)
	var disp_name := LocalePack.tr_key(str(info.get("name_key", skin_id)))
	var audio := get_node_or_null("/root/AudioManager")
	if not owned:
		if bool(mgr.call("buy_skin", skin_id)):
			mgr.call("equip_skin", active_player, skin_id)
			if audio != null:
				audio.call("play_sfx", "buy")
			_show_status(LocalePack.tr_key("shop_bought_msg", [disp_name]), Color(0.4, 1.0, 0.72))
			rebuild()
			return "bought"
		if audio != null:
			audio.call("play_sfx", "death")
		_show_status(LocalePack.tr_key("shop_not_enough"), Color(1.0, 0.45, 0.45))
		return "insufficient"
	mgr.call("equip_skin", active_player, skin_id)
	if audio != null:
		audio.call("play_sfx", "click")
	var player_tag := "P1" if active_player == 1 else "P2"
	_show_status(LocalePack.tr_key("shop_equipped_msg", [disp_name, player_tag]), Color(0.32, 0.94, 1.0))
	rebuild()
	return "equipped"


func _show_status(msg: String, col: Color) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg
		_status_lbl.add_theme_color_override("font_color", col)
		_status_timer = 3.0


func rebuild() -> void:
	var mgr := manager if manager != null else get_node_or_null("/root/LevelManager")
	if _title_lbl != null:
		_title_lbl.text = LocalePack.tr_key("shop_title")
	if _sub_lbl != null:
		_sub_lbl.text = LocalePack.tr_key("shop_subtitle")
	if _back_btn != null:
		_back_btn.text = LocalePack.tr_key("shop_back")
	if _p1_btn != null:
		_p1_btn.text = LocalePack.tr_key("shop_player_p1")
		_p1_btn.modulate = Color(0.4, 1.0, 1.0) if active_player == 1 else Color(0.75, 0.85, 0.95, 0.78)
	if _p2_btn != null:
		_p2_btn.text = LocalePack.tr_key("shop_player_p2")
		_p2_btn.modulate = Color(1.0, 0.72, 0.28) if active_player == 2 else Color(0.75, 0.85, 0.95, 0.78)

	var current_coins := int(mgr.get("coins")) if mgr != null else 0
	if _coins_lbl != null:
		_coins_lbl.text = LocalePack.tr_key("shop_coins", [current_coins])

	var eq_p1 := str(mgr.call("get_equipped_skin", 1)) if mgr != null and mgr.has_method("get_equipped_skin") else "bird"
	var eq_p2 := str(mgr.call("get_equipped_skin", 2)) if mgr != null and mgr.has_method("get_equipped_skin") else "frog"
	_populate_preview_anchor(_p1_anchor, eq_p1, false)
	_populate_preview_anchor(_p2_anchor, eq_p2, true)

	if _grid == null:
		return
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.free()

	var equipped_for_active := eq_p2 if active_player == 2 else eq_p1
	for item in Skins.shop_catalog():
		var sid := str(item["id"])
		var owned := bool(mgr.call("is_skin_owned", sid)) if mgr != null else (sid == "bird" or sid == "frog")
		var is_equipped := (sid == equipped_for_active)
		_grid.add_child(_build_skin_card(item, owned, is_equipped, current_coins))


func _populate_preview_anchor(anchor: Control, skin_id: String, flip_h: bool) -> void:
	if anchor == null:
		return
	for c in anchor.get_children():
		anchor.remove_child(c)
		c.free()
	var vis := Skins.make_skin_visual(skin_id, "idle", 7.0, 40.0, Color.WHITE)
	var box_sz := anchor.custom_minimum_size
	if box_sz.x <= 0.0 or box_sz.y <= 0.0:
		box_sz = Vector2(52.0, 52.0)
	vis.position = box_sz * 0.5
	var sx := -1.0 if (flip_h and skin_id.to_lower() != Skins.BIRD) else 1.0
	vis.scale = Vector2(sx, 1.0)
	var spr := vis.get_node_or_null("Body") as AnimatedSprite2D
	if spr != null:
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.flip_h = false
	anchor.add_child(vis)


func _build_skin_card(item: Dictionary, owned: bool, is_equipped: bool, current_coins: int) -> PanelContainer:
	var sid := str(item["id"])
	var price := int(item.get("price", 0))
	var accent: Color = item.get("accent", Color(0.28, 0.92, 1.0))

	var card := PanelContainer.new()
	card.name = "Card_" + sid
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 276)

	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.06, 0.12, 0.22, 0.96) if is_equipped else Color(0.045, 0.085, 0.165, 0.92)
	st.border_width_left = 2
	st.border_width_top = 3
	st.border_width_right = 2
	st.border_width_bottom = 3
	st.border_color = Color(0.32, 1.0, 0.65, 0.98) if is_equipped else Color(accent.r, accent.g, accent.b, 0.72)
	st.corner_radius_top_left = 8
	st.corner_radius_top_right = 8
	st.corner_radius_bottom_right = 8
	st.corner_radius_bottom_left = 8
	st.content_margin_left = 14.0
	st.content_margin_top = 12.0
	st.content_margin_right = 14.0
	st.content_margin_bottom = 12.0
	card.add_theme_stylebox_override("panel", st)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	card.add_child(vbox)

	# Sprite showcase box
	var stage := ColorRect.new()
	stage.custom_minimum_size = Vector2(0, 108)
	stage.color = Color(0.02, 0.04, 0.09, 0.85)
	vbox.add_child(stage)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(center)

	var tex_rect := TextureRect.new()
	tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tex_rect.custom_minimum_size = Vector2(88, 88)
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.texture = Skins.preview_texture(sid)
	center.add_child(tex_rect)

	var name_lbl := Label.new()
	name_lbl.text = LocalePack.tr_key(str(item.get("name_key", sid)))
	name_lbl.add_theme_font_size_override("font_size", 21)
	name_lbl.add_theme_color_override("font_color", accent.lerp(Color.WHITE, 0.35))
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(name_lbl)

	var desc_lbl := Label.new()
	desc_lbl.text = LocalePack.tr_key(str(item.get("desc_key", "")))
	desc_lbl.add_theme_font_size_override("font_size", 14)
	desc_lbl.add_theme_color_override("font_color", Color(0.76, 0.88, 0.96, 0.88))
	desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.custom_minimum_size = Vector2(0, 38)
	desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(desc_lbl)

	var btn := Button.new()
	btn.name = "ActionBtn"
	btn.custom_minimum_size = Vector2(0, 44)
	btn.add_theme_font_size_override("font_size", 18)
	if is_equipped:
		btn.text = LocalePack.tr_key("shop_equipped")
		btn.disabled = true
		btn.modulate = Color(0.45, 1.0, 0.72)
	elif owned:
		btn.text = LocalePack.tr_key("shop_equip")
		btn.pressed.connect(func() -> void: activate_skin(sid))
	else:
		btn.text = LocalePack.tr_key("shop_buy", [price])
		btn.icon = COIN_TEX
		btn.expand_icon = true
		btn.modulate = Color(1.0, 0.88, 0.38) if current_coins >= price else Color(0.85, 0.55, 0.55)
		btn.pressed.connect(func() -> void: activate_skin(sid))
	vbox.add_child(btn)

	return card
