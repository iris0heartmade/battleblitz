extends Node
## 标题页使用真实入口的代理按钮；原节点与信号保持兼容，运行状态同步。
const ART := "res://assets/ui/title_cover_v6_bard_market.png"
const Visual = preload("res://scripts/ui/visual_tokens.gd")
const INK := Visual.TITLE_INK
const GOLD := Visual.TITLE_GOLD
var page: Control
var navigation: VBoxContainer
var sources: Array[Button] = []
var proxies: Array[Button] = []
var _art_loaded := false

func setup(menu: Control) -> void:
	page = menu
	for path in ["CenterContainer", "TopBarLabel", "Footer", "TitleCoverScrim", "FrameOuter"]:
		(page.get_node(path) as CanvasItem).hide()
	var shade := TextureRect.new()
	shade.name = "NavigationScrim"
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color(1,1,1,0), Color(1,1,1,0.34), Color(1,1,1,0.76)])
	gradient.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_to = Vector2.RIGHT
	shade.texture = texture
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(shade)
	page.move_child(shade, 2)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.anchor_top = 0.43
	shade.anchor_left = 0.6
	navigation = VBoxContainer.new()
	navigation.name = "TitleNavigation"
	navigation.add_theme_constant_override("separation", 8)
	page.add_child(navigation)
	_entry("CenterContainer/FooterRow/ResumeButton", "◇  继续旅程", navigation, true)
	_entry("CenterContainer/GroupRow/SoloCard/MainlineButton", "◇  主线战役", navigation)
	_entry("CenterContainer/GroupRow/MultiCard/LobbyButton", "◇  自由对战", navigation)
	_entry("CenterContainer/FooterRow/SavesButton", "◇  旅程档案", navigation)
	_entry("CenterContainer/FooterRow/SettingsButton", "◇  设置", navigation)
	# 右下角辅助按钮直接压在插画上，明暗交界处（人群、深色头发）文字会糊掉；
	# 加一块半透明纸色底衬把按钮和插画隔开，文字始终可读。
	var plate := Panel.new()
	plate.name = "TitleToolsPlate"
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate_box := Visual.surface(Color(1, 0.99, 0.94, 0.66), Color(GOLD, 0.55), 10)
	plate_box.set_corner_radius_all(10)
	plate.add_theme_stylebox_override("panel", plate_box)
	page.add_child(plate)
	var tools := HBoxContainer.new()
	tools.name = "TitleTools"
	tools.add_theme_constant_override("separation", 16)
	page.add_child(tools)
	for item in [["InProgressButton", "进行中"], ["EditorButton", "编辑器"], ["HelpButton", "帮助"], ["ExitButton", "退出"]]:
		_entry("CenterContainer/FooterRow/" + item[0], item[1], tools, false, true)
	var join := Button.new()
	join.text = "房间号"
	join.custom_minimum_size = Vector2(90, 40)
	join.add_theme_font_size_override("font_size", 22)
	join.add_theme_color_override("font_color", INK)
	join.add_theme_color_override("font_focus_color", INK)
	for state in ["normal", "hover", "pressed", "focus"]:
		join.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	join.pressed.connect(_quick_join)
	tools.add_child(join)
	page.get_viewport().size_changed.connect(layout)
	page.visibility_changed.connect(layout)
	page.visibility_changed.connect(_focus_menu)
	call_deferred("layout")
	call_deferred("_focus_menu")

func _entry(path: String, text: String, parent: Control, primary: bool = false, compact: bool = false) -> void:
	var source := page.get_node(path) as Button
	var button := Button.new()
	button.name = source.name + "Entry"
	button.text = text
	button.add_theme_font_override("font", preload("res://scripts/ui/premium_ui.gd").heading_font())
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.custom_minimum_size = Vector2(90 if compact else 470, 40 if compact else 68)
	button.add_theme_font_size_override("font_size", 22 if compact else (38 if primary else 32))
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_focus_color", INK)
	button.add_theme_color_override("font_hover_color", Visual.TITLE_HOVER)
	button.add_theme_color_override("font_pressed_color", INK)
	button.add_theme_color_override("font_disabled_color", Visual.TITLE_DISABLED)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(1, 0.99, 0.94, 0.66 if primary or state in ["hover", "pressed"] else 0.12)
		style.border_color = Color(GOLD, 0.6 if primary or state in ["hover", "focus"] else 0.0)
		style.border_width_top = 1
		style.border_width_bottom = 1
		style.content_margin_left = 12
		style.content_margin_right = 12
		if state == "focus":
			style.bg_color = Color.TRANSPARENT
			style.set_border_width_all(1)
		button.add_theme_stylebox_override(state, style)
	button.pressed.connect(func(): source.pressed.emit())
	parent.add_child(button)
	sources.append(source)
	proxies.append(button)

func layout() -> void:
	if page == null:
		return
	if not _art_loaded:
		var bitmap := Image.load_from_file(ProjectSettings.globalize_path(ART))
		if bitmap != null:
			page.get_node("TitleCover").texture = ImageTexture.create_from_image(bitmap)
		_art_loaded = true
	# 标题画面固定设计视口；窗口缩放由现有canvas_items统一处理。
	var extent := page.get_viewport_rect().size
	navigation.position = Vector2(extent.x * 0.68, extent.y * 0.46)
	navigation.size = Vector2(extent.x * 0.27, 400)
	var tools := page.get_node("TitleTools") as HBoxContainer
	tools.position = Vector2(extent.x * 0.68, extent.y * 0.91)
	tools.size = Vector2(extent.x * 0.27, 44)
	var plate := page.get_node_or_null("TitleToolsPlate") as Control
	if plate != null:
		plate.position = tools.position - Vector2(18, 9)
		plate.size = tools.size + Vector2(36, 18)

func _process(_delta: float) -> void:
	if page == null or not page.visible:
		return
	for i in sources.size():
		proxies[i].disabled = sources[i].disabled
		proxies[i].tooltip_text = sources[i].tooltip_text
		if sources[i].name == "ResumeButton" and not sources[i].visible:
			proxies[i].disabled = true
			proxies[i].tooltip_text = "尚无可继续的对局，请从主线战役开始"


func _quick_join() -> void:
	var popup := PopupPanel.new()
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	popup.add_child(column)
	var heading := Label.new()
	heading.text = "输入房间号"
	column.add_child(heading)
	var input := LineEdit.new()
	input.max_length = 6
	input.custom_minimum_size = Vector2(360, 48)
	input.placeholder_text = "6位房间号"
	column.add_child(input)
	var confirm := Button.new()
	confirm.text = "加入房间"
	column.add_child(confirm)
	confirm.pressed.connect(func():
		page.get_node("CenterContainer/GroupRow/MultiCard/JoinByCodeRow/JoinByCodeInput").text = input.text
		page.get_node("CenterContainer/GroupRow/MultiCard/JoinByCodeRow/JoinByCodeButton").pressed.emit()
		popup.hide())
	popup.popup_hide.connect(popup.queue_free)
	page.add_child(popup)
	popup.popup_centered(Vector2i(400, 200))
	input.grab_focus()


func _focus_menu() -> void:
	if page.visible and proxies.size() > 1:
		proxies[1].grab_focus()
