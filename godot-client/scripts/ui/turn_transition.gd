extends Control
## 回合交替过场动画(替代原先「第 N 回合,你的部队开始行动」旁白对话框)。
##
## 表现:屏幕中线处一条全宽色带从中心线展开 → 主标题从右侧滑入定格 →
## 停留片刻 → 标题向左滑出、色带收拢。全程不拦截鼠标,不打断操作。
##   - 我方回合:金色主标题「我方回合」,色带两端用己方阵营色
##   - 敌方回合:红色主标题「敌方回合」
##   - 友军回合(同队其他玩家):「友军回合」
## 副标题:「第 N 回合 · 玩家名」。
##
## 注意:不写 class_name(headless 跑测试时跨文件 class_name 会撞 Parse Error)。

const BattleTheme = preload("res://scripts/ui/battle_theme.gd")

const BAND_HEIGHT := 156.0
const IN_TIME := 0.28
const HOLD_TIME := 1.15
const OUT_TIME := 0.32

var _band: Control
var _band_fill: ColorRect
var _edge_top: ColorRect
var _edge_bottom: ColorRect
var _glow_left: ColorRect
var _glow_right: ColorRect
var _text_box: Control
var _title: Label
var _subtitle: Label
var _flash: ColorRect
var _tween: Tween = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build()


func _build() -> void:
	# 全屏淡淡一闪,提醒「局面换手了」
	_flash = ColorRect.new()
	_flash.name = "Flash"
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(0, 0, 0, 0)
	add_child(_flash)

	_band = Control.new()
	_band.name = "Band"
	_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_band.anchor_left = 0.0
	_band.anchor_right = 1.0
	_band.anchor_top = 0.4
	_band.anchor_bottom = 0.4
	_band.offset_top = -BAND_HEIGHT * 0.5
	_band.offset_bottom = BAND_HEIGHT * 0.5
	add_child(_band)

	_band_fill = ColorRect.new()
	_band_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_band_fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	_band_fill.color = Color(BattleTheme.C_INK, 0.86)
	_band.add_child(_band_fill)

	# 两端阵营色辉光(渐隐由 modulate 控制,简单两块半透明色条)
	_glow_left = _make_glow(true)
	_glow_right = _make_glow(false)

	_edge_top = _make_edge(true)
	_edge_bottom = _make_edge(false)

	_text_box = Control.new()
	_text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_band.add_child(_text_box)

	_title = Label.new()
	_title.name = "Title"
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.anchor_right = 1.0
	_title.anchor_bottom = 0.68
	_title.add_theme_font_size_override("font_size", 64)
	_title.add_theme_constant_override("outline_size", 10)
	_title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_text_box.add_child(_title)

	_subtitle = Label.new()
	_subtitle.name = "Subtitle"
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_subtitle.anchor_top = 0.64
	_subtitle.anchor_right = 1.0
	_subtitle.anchor_bottom = 0.92
	_subtitle.add_theme_font_size_override("font_size", 22)
	_subtitle.add_theme_color_override("font_color", BattleTheme.C_TEXT)
	_subtitle.add_theme_constant_override("outline_size", 6)
	_subtitle.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_text_box.add_child(_subtitle)


func _make_glow(left: bool) -> ColorRect:
	var g := ColorRect.new()
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.anchor_top = 0.0
	g.anchor_bottom = 1.0
	if left:
		g.anchor_left = 0.0
		g.anchor_right = 0.18
	else:
		g.anchor_left = 0.82
		g.anchor_right = 1.0
	_band.add_child(g)
	return g


func _make_edge(top: bool) -> ColorRect:
	var e := ColorRect.new()
	e.mouse_filter = Control.MOUSE_FILTER_IGNORE
	e.anchor_left = 0.0
	e.anchor_right = 1.0
	if top:
		e.anchor_top = 0.0
		e.anchor_bottom = 0.0
		e.offset_bottom = 3.0
	else:
		e.anchor_top = 1.0
		e.anchor_bottom = 1.0
		e.offset_top = -3.0
	e.color = BattleTheme.C_GOLD
	_band.add_child(e)
	return e


## kind: "self" / "ally" / "enemy"
func play(kind: String, turn_number: int, player_name: String, team_color: Color) -> void:
	stop()
	var title_text := "我方回合"
	var title_color: Color = BattleTheme.C_GOLD_BRIGHT
	match kind:
		"enemy":
			title_text = "敌方回合"
			title_color = BattleTheme.C_RUBY.lightened(0.25)
		"ally":
			title_text = "友军回合"
			title_color = BattleTheme.C_TEXT
	_title.text = title_text
	_title.add_theme_color_override("font_color", title_color)
	var who := player_name.strip_edges()
	_subtitle.text = ("第 %d 回合" % turn_number) if who == "" else ("第 %d 回合  ·  %s" % [turn_number, who])
	_glow_left.color = Color(team_color, 0.55)
	_glow_right.color = Color(team_color, 0.55)
	_edge_top.color = title_color if kind == "self" else Color(team_color, 0.95)
	_edge_bottom.color = _edge_top.color

	visible = true
	modulate.a = 1.0
	# 色带从中线展开:用 scale.y,pivot 放在色带中心
	_band.pivot_offset = Vector2(0, BAND_HEIGHT * 0.5)
	_band.scale = Vector2(1, 0.02)
	var w: float = max(get_viewport_rect().size.x, 1.0)
	_text_box.position = Vector2(w * 0.35, 0)
	_text_box.modulate.a = 0.0
	_flash.color = Color(team_color, 0.0) if kind != "self" else Color(BattleTheme.C_GOLD, 0.0)

	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(_band, "scale:y", 1.0, IN_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_flash, "color:a", 0.16, IN_TIME * 0.6)
	_tween.tween_property(_text_box, "position:x", 0.0, IN_TIME + 0.12).set_delay(0.06).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_text_box, "modulate:a", 1.0, IN_TIME).set_delay(0.06)
	_tween.chain().tween_property(_flash, "color:a", 0.0, 0.35)
	_tween.chain().tween_interval(max(HOLD_TIME - 0.35, 0.1))
	_tween.chain().tween_property(_text_box, "position:x", -w * 0.35, OUT_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.tween_property(_text_box, "modulate:a", 0.0, OUT_TIME)
	_tween.tween_property(_band, "scale:y", 0.02, OUT_TIME).set_delay(0.08).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.chain().tween_callback(func() -> void: visible = false)


func is_playing() -> bool:
	return visible and _tween != null and _tween.is_running()


func stop() -> void:
	if _tween != null and _tween.is_running():
		_tween.kill()
	_tween = null
	visible = false
