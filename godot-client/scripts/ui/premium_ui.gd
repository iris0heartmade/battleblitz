extends Control
## 背景与纹章独立于真实数据控件；所有装饰不接收鼠标事件。
const GOLD := Color(0.86, 0.76, 0.53, 0.65)

static func decorate(page: Control, kind: String) -> void:
	if page.has_node("PremiumBackdrop"):
		return
	var layer := Control.new()
	layer.name = "PremiumBackdrop"
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(layer)
	page.move_child(layer, 0)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var art := TextureRect.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var path := "res://assets/ui/premium/campaign-landscape.png" if kind == "campaign" else "res://assets/ui/premium/council-court.png"
	# 导入前截图工具亦可载入原始文件。
	if ResourceLoader.exists(path):
		art.texture = load(path)
	else:
		var bitmap := Image.load_from_file(ProjectSettings.globalize_path(path))
		art.texture = ImageTexture.create_from_image(bitmap)
	layer.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var veil := ColorRect.new()
	veil.color = Color(0.07, 0.12, 0.20, 0.14)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var ornament := Control.new()
	ornament.set_script(load("res://scripts/ui/premium_ui.gd"))
	ornament.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ornament)
	ornament.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ornament.resized.connect(ornament.queue_redraw)

static func glass(light: bool = false, opacity: float = 0.72) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.94, 0.92, 0.86, opacity) if light else Color(0.10, 0.16, 0.25, opacity)
	style.border_color = Color(0.86, 0.76, 0.53, 0.45)
	style.border_width_top = 1
	style.border_width_bottom = 1
	style.set_corner_radius_all(2)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	return style

func _draw() -> void:
	var r := minf(size.x, size.y) * 0.15
	var center := Vector2(size.x * 0.91, size.y * 0.15)
	draw_arc(center, r, 0, TAU, 100, Color(GOLD, 0.20), 1, true)
	draw_arc(center, r * 0.82, 0, TAU, 100, Color(GOLD, 0.15), 1, true)
	for i in 12:
		var axis := Vector2.from_angle(float(i) * TAU / 12.0)
		draw_line(center + axis * r * 0.72, center + axis * r * 1.08, Color(GOLD, 0.20), 1, true)
	# 低对比度绢纱曲线只作纹理，不进入文字交互层。
	for band in 4:
		var points := PackedVector2Array()
		for i in 70:
			var t := float(i) / 69.0
			var x := size.x * (0.43 + 0.57 * t)
			var y := size.y * (0.90 - 0.75 * t + sin(t * PI * 1.5 + band * 0.32) * 0.08 + band * 0.024)
			points.append(Vector2(x, y))
		draw_polyline(points, Color(0.94,0.91,0.83,0.035), 12 + band * 4, true)
		draw_polyline(points, Color(GOLD,0.13), 1, true)
	for y in [24.0, size.y-24.0]:
		draw_line(Vector2(30,y), Vector2(size.x-30,y), Color(GOLD,0.28), 1, true)


static func heading_font() -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Noto Serif CJK SC", "Source Han Serif SC", "SimSun", "serif"])
	return font
