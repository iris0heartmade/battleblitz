extends Control
## 现代分离式底部战术 HUD(取代旧版全宽暗条 + 中间亮缝)。
##
## 设计参考《铃兰之剑》《火焰纹章 Engage》:
##   - 左右双悬浮战术卡,中间保留通透视口展示 3D 战场
##   - 左下「单位战术卡」:阵营色竖条、破框半身立绘、醒目血条紧贴 HP、紧凑属性速览
##   - 右下「地貌/预测卡」:局部裁切地貌插画 + 柔和暗角、去零小数地形徽章、顶部内嵌抽屉页签
##   - 攻击预测态:右卡平滑延展承载四行高差预测与攻击/取消按钮
##
## 兼容契约(landscape_hud_test.gd / landscape_hud_e2e.gd):
##   - 保持 HEIGHT、mouse_filter = STOP、抽屉按钮为直接子 Button
##   - 保持 art / portrait / identity / vitality / stats / ground / prediction / health 公开成员

const Visual = preload("res://scripts/ui/visual_tokens.gd")
const CnLabels = preload("res://scripts/ui/cn_labels.gd")
const HEIGHT := 224.0
const ART_PATHS := {
	"grassland": "res://assets/ui/terrain_hud/grassland-v1.png",
	"forest": "res://assets/ui/terrain_hud/forest-v1.png",
	"rocky": "res://assets/ui/terrain_hud/rocky-v1.png",
	"sand": "res://assets/ui/terrain_hud/sand-v1.png",
	"waterside": "res://assets/ui/terrain_hud/waterside-v1.png",
	"settlement": "res://assets/ui/terrain_hud/settlement-v1.png",
}

var host: Node
var art: TextureRect
var portrait: TextureRect
var identity: RichTextLabel
var vitality: RichTextLabel
var stats: RichTextLabel
var ground: RichTextLabel
var prediction: RichTextLabel
var health: ProgressBar
var drawer := false
var compact_forecast := ""
var textures: Dictionary = {}
var last_portrait := ""
var last_art := ""
var last_signature := ""

var _unit_card: Panel
var _faction_stripe: ColorRect
var _unit_divider: ColorRect
var _terrain_card: Panel
var _drawer_btn: Button
var _hp_fill: StyleBoxFlat


func setup(owner_host: Node) -> void:
	host = owner_host
	name = "LandscapeHUD"
	# 底栏信息区吞掉鼠标,避免文字下方棋盘收到移动落点。
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	offset_top = -HEIGHT

	# ── 1. 左下悬浮「单位战术卡」 ──
	_unit_card = Panel.new()
	_unit_card.name = "UnitCard"
	_unit_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_unit_card.anchor_left = 0.015
	_unit_card.anchor_right = 0.475
	_unit_card.anchor_top = 0.0
	_unit_card.anchor_bottom = 1.0
	_unit_card.offset_top = 34.0
	_unit_card.offset_bottom = -16.0
	_unit_card.add_theme_stylebox_override("panel", _card_box(Color(Visual.INK.darkened(0.20), 0.92), Color(Visual.GOLD, 0.58)))
	add_child(_unit_card)

	# 左侧阵营色竖条
	_faction_stripe = ColorRect.new()
	_faction_stripe.name = "FactionStripe"
	_faction_stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_faction_stripe.anchor_top = 0.0
	_faction_stripe.anchor_bottom = 1.0
	_faction_stripe.offset_left = 2.0
	_faction_stripe.offset_top = 10.0
	_faction_stripe.offset_right = 6.0
	_faction_stripe.offset_bottom = -10.0
	_faction_stripe.color = Visual.GOLD
	_unit_card.add_child(_faction_stripe)

	# 顶部细金线
	var unit_top_line := ColorRect.new()
	unit_top_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	unit_top_line.anchor_right = 1.0
	unit_top_line.offset_left = 10.0
	unit_top_line.offset_right = -10.0
	unit_top_line.offset_bottom = 2.0
	unit_top_line.color = Color(Visual.GOLD, 0.45)
	_unit_card.add_child(unit_top_line)

	# 破框半身立绘(探出卡片上沿 24px,增强层次感)
	portrait = TextureRect.new()
	portrait.name = "UnitPortrait"
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(portrait)
	portrait.anchor_left = 0.022
	portrait.anchor_right = 0.095
	portrait.anchor_top = 0.0
	portrait.anchor_bottom = 1.0
	portrait.offset_top = 8.0
	portrait.offset_bottom = -18.0

	# 单位标题行(名 / 兵种 / 阵营 / 行动状态)
	identity = _make_rich(22)
	identity.name = "Identity"
	add_child(identity)
	identity.anchor_left = 0.105
	identity.anchor_right = 0.465
	identity.anchor_top = 0.0
	identity.anchor_bottom = 0.0
	identity.offset_top = 46.0
	identity.offset_bottom = 82.0

	# 生命值 + 移动力 + 士气行
	vitality = _make_rich(18)
	vitality.name = "Vitality"
	add_child(vitality)
	vitality.anchor_left = 0.105
	vitality.anchor_right = 0.465
	vitality.anchor_top = 0.0
	vitality.anchor_bottom = 0.0
	vitality.offset_top = 84.0
	vitality.offset_bottom = 114.0

	# 醒目圆角血条(紧贴 HP 行下方)
	health = ProgressBar.new()
	health.name = "HealthBar"
	health.show_percentage = false
	health.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(health)
	health.anchor_left = 0.105
	health.anchor_right = 0.462
	health.anchor_top = 0.0
	health.anchor_bottom = 0.0
	health.offset_top = 118.0
	health.offset_bottom = 130.0
	var hp_bg := StyleBoxFlat.new()
	hp_bg.bg_color = Color(Visual.INK.darkened(0.45), 0.95)
	hp_bg.set_corner_radius_all(5)
	health.add_theme_stylebox_override("background", hp_bg)
	_hp_fill = StyleBoxFlat.new()
	_hp_fill.bg_color = Visual.SUCCESS
	_hp_fill.set_corner_radius_all(5)
	health.add_theme_stylebox_override("fill", _hp_fill)

	# 细分割线
	_unit_divider = ColorRect.new()
	_unit_divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_unit_divider.color = Color(Visual.GOLD, 0.22)
	add_child(_unit_divider)
	_unit_divider.anchor_left = 0.105
	_unit_divider.anchor_right = 0.462
	_unit_divider.anchor_top = 0.0
	_unit_divider.anchor_bottom = 0.0
	_unit_divider.offset_top = 142.0
	_unit_divider.offset_bottom = 143.0

	# 紧凑属性速览(物攻 / 物防 / 魔攻 / 魔防 / 射程)
	stats = _make_rich(18)
	stats.name = "Stats"
	add_child(stats)
	stats.anchor_left = 0.105
	stats.anchor_right = 0.465
	stats.anchor_top = 0.0
	stats.anchor_bottom = 1.0
	stats.offset_top = 152.0
	stats.offset_bottom = -22.0

	# ── 2. 右下悬浮「地貌 / 战斗预测卡」 ──
	_terrain_card = Panel.new()
	_terrain_card.name = "TerrainCard"
	_terrain_card.clip_contents = true
	_terrain_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_terrain_card.anchor_left = 0.675
	_terrain_card.anchor_right = 0.985
	_terrain_card.anchor_top = 0.0
	_terrain_card.anchor_bottom = 1.0
	_terrain_card.offset_top = 34.0
	_terrain_card.offset_bottom = -16.0
	_terrain_card.add_theme_stylebox_override("panel", _card_box(Color(Visual.INK.darkened(0.20), 0.92), Color(Visual.GOLD, 0.55)))
	add_child(_terrain_card)

	# 局部裁切的地貌插画背景(保留氛围,不再横穿整屏产生中缝)
	art = TextureRect.new()
	art.name = "TerrainArt"
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.modulate = Color(1, 1, 1, 0.52)
	_terrain_card.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 柔和暗角渐变,确保地貌文字高对比可读
	var scrim := TextureRect.new()
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	grad.colors = PackedColorArray([Color(Visual.INK.darkened(0.35), 0.88), Color(Visual.INK.darkened(0.28), 0.72), Color(Visual.INK.darkened(0.25), 0.42)])
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.fill_from = Vector2(0, 1)
	grad_tex.fill_to = Vector2(1, 0)
	scrim.texture = grad_tex
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_terrain_card.add_child(scrim)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var terrain_top_line := ColorRect.new()
	terrain_top_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	terrain_top_line.anchor_right = 1.0
	terrain_top_line.offset_left = 10.0
	terrain_top_line.offset_right = -10.0
	terrain_top_line.offset_bottom = 2.0
	terrain_top_line.color = Color(Visual.GOLD, 0.45)
	_terrain_card.add_child(terrain_top_line)

	# 地形信息
	ground = _make_rich(19)
	ground.name = "Ground"
	add_child(ground)
	ground.anchor_left = 0.690
	ground.anchor_right = 0.975
	ground.anchor_top = 0.0
	ground.anchor_bottom = 1.0
	ground.offset_top = 52.0
	ground.offset_bottom = -24.0

	# 攻击预测区(预测时替换 ground,并延展右卡宽度容纳四行预测 + 按钮)
	prediction = _make_rich(19)
	prediction.name = "Prediction"
	prediction.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(prediction)
	prediction.anchor_left = 0.540
	prediction.anchor_right = 0.975
	prediction.anchor_top = 0.0
	prediction.anchor_bottom = 1.0
	prediction.offset_top = 20.0
	prediction.offset_bottom = -82.0
	prediction.visible = false

	# 抽屉页签按钮(必须保持为 LandscapeHUD 直接子 Button,紧贴地貌卡右上沿)
	_drawer_btn = Button.new()
	_drawer_btn.name = "DrawerToggle"
	_drawer_btn.text = "指挥官 · 任务 · 详情"
	add_child(_drawer_btn)
	_drawer_btn.anchor_left = 0.985
	_drawer_btn.anchor_right = 0.985
	_drawer_btn.anchor_top = 0.0
	_drawer_btn.anchor_bottom = 0.0
	_drawer_btn.offset_left = -224.0
	_drawer_btn.offset_right = 0.0
	_drawer_btn.offset_top = 2.0
	_drawer_btn.offset_bottom = 34.0
	_style_drawer_tab(_drawer_btn)
	_drawer_btn.pressed.connect(func() -> void: drawer = not drawer)


func _make_rich(font_size: int) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.scroll_active = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("normal_font_size", font_size)
	label.add_theme_font_size_override("bold_font_size", font_size)
	label.add_theme_color_override("default_color", Visual.TEXT)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 2)
	return label


func _card_box(fill: Color, border: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(8)
	box.shadow_color = Color(0, 0, 0, 0.45)
	box.shadow_size = 8
	box.shadow_offset = Vector2(0, 4)
	return box


func _style_drawer_tab(btn: Button) -> void:
	btn.add_theme_font_size_override("font_size", 15)
	btn.add_theme_color_override("font_color", Visual.GOLD_LIGHT)
	btn.add_theme_color_override("font_hover_color", Visual.TEXT)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(Visual.INK.darkened(0.15), 0.94)
	normal.border_color = Color(Visual.GOLD, 0.55)
	normal.border_width_left = 1
	normal.border_width_top = 1
	normal.border_width_right = 1
	normal.border_width_bottom = 0
	normal.corner_radius_top_left = 8
	normal.corner_radius_top_right = 8
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(Visual.HOVER, 0.96)
	hover.border_color = Visual.GOLD_LIGHT
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", hover)


func _process(_delta: float) -> void:
	if host == null:
		return
	visible = host.game_view.visible
	if not visible:
		drawer = false
		last_signature = ""
		return
	# 旧详情保留为抽屉,左右常驻巨框退出地图。
	host.left_hud_wing.visible = false
	host.right_hud_wing.visible = drawer
	host.info_panel.visible = drawer
	var legacy_portrait := host.hud_layer.get_node_or_null("HeroPortraitPanel") as Control
	if legacy_portrait != null:
		legacy_portrait.visible = false
	if host.board != null and host.board.board_camera != null:
		var camera = host.board.board_camera
		camera.left_inset = 24.0
		camera.bottom_inset = HEIGHT
		var wanted := size.x * 0.27 if drawer else 24.0
		if camera.right_inset != wanted:
			camera.right_inset = wanted
			camera.update_view()
	_layout_attack_confirmation()
	var unit: Dictionary = GameState.get_unit(_active_unit_id())
	if not unit.is_empty() and int(unit.get("hp", 1)) <= 0:
		unit = {}
	var cell := Vector2i(int(unit.get("x", -1)), int(unit.get("y", -1)))
	var target := false
	if host._move_mode_unit_id > 0 and host._move_preview_target != Vector2i(-1, -1):
		cell = host._move_preview_target
		target = true
	elif unit.is_empty() and host.board != null:
		cell = host.board._last_cursor
	var tile: Dictionary = GameState.get_tile(cell.x, cell.y)
	var forecasting: bool = host.attack_confirm_panel.visible
	var forecast_text: String = (compact_forecast if compact_forecast != "" else host.unit_info.text) if forecasting else ""
	var signature := str([unit, tile, cell, target, forecast_text, forecasting])
	if signature == last_signature:
		return
	last_signature = signature
	show_state(unit, tile, cell, target, forecast_text, forecasting)


func show_state(unit: Dictionary, tile: Dictionary, cell: Vector2i, target: bool, forecast_text: String, forecasting: bool) -> void:
	var terrain := str(tile.get("terrain", ""))
	var kind := _art_kind(terrain)
	if kind != last_art:
		last_art = kind
		art.texture = _texture(ART_PATHS.get(kind, ""))
	var has_unit := not unit.is_empty()
	portrait.visible = has_unit
	health.visible = has_unit and unit.has("hp") and unit.has("max_hp")
	_unit_divider.visible = has_unit

	# 无单位时内容左移,不留空头像位
	var left_anchor := 0.105 if has_unit else 0.032
	identity.anchor_left = left_anchor
	vitality.anchor_left = left_anchor
	stats.anchor_left = left_anchor

	if not has_unit:
		_faction_stripe.color = Visual.GOLD
		identity.text = "[b]战场态势[/b]  [color=#afbdcb]· 待命观察[/color]"
		vitality.text = "[color=#afbdcb]点击友军下达行动  ·  左键拖动平移  ·  滚轮缩放[/color]"
		stats.text = "[color=#788593]未锁定单位 — 选择攻击目标后显示高差战斗预测[/color]"
		portrait.texture = null
	else:
		var path: String = host._unit_portrait_path_for(unit)
		if path != last_portrait or portrait.texture == null:
			last_portrait = path
			portrait.texture = _texture(path)
		var owner_id := int(unit.get("player_id", unit.get("owner_id", -1)))
		var is_mine: bool = owner_id == int(host._player_id)
		var owner_player: Dictionary = GameState.get_player(owner_id) if GameState != null else {}
		var color_name := str(owner_player.get("color", "red" if is_mine else "blue"))
		_faction_stripe.color = CnLabels.seat_display_color(color_name)

		var cn_name: String = host._unit_cn_name(unit)
		var type_cn: String = host._unit_type_cn(str(unit.get("unit_type", "")))
		var faction := "我方" if is_mine else "敌方"
		var acted := bool(unit.get("has_acted", false))
		var status_bb := "[color=#788593]● 已行动[/color]" if acted else "[color=#82bd99]● 可行动[/color]"
		var class_tag := "" if cn_name == type_cn else (" · " + type_cn)
		identity.text = "[b]%s[/b][color=#afbdcb]%s · %s[/color]    %s" % [cn_name, class_tag, faction, status_bb]

		var hp_val := float(unit.get("hp", 0))
		var max_hp := maxf(1.0, float(unit.get("max_hp", 1)))
		health.max_value = max_hp
		health.value = hp_val
		var ratio := hp_val / max_hp
		_hp_fill.bg_color = Visual.SUCCESS if ratio > 0.5 else (Visual.GOLD_LIGHT if ratio > 0.25 else Visual.DANGER)

		vitality.text = "[color=#d6c296][b]HP %s / %s[/b][/color]      [color=#afbdcb]移动力[/color] [b]%s[/b]/%s      [color=#afbdcb]士气[/color] [b]%s[/b]" % [
			_number(unit, "hp"), _number(unit, "max_hp"),
			_number(unit, "mp"), _number(unit, "mov"),
			_number(unit, "morale"),
		]
		var min_r := str(int(unit.min_attack_range) + 1) if unit.has("min_attack_range") else "—"
		var max_r := _number(unit, "attack_range")
		var rng_str := min_r if min_r == max_r else ("%s–%s" % [min_r, max_r])
		stats.text = "[color=#afbdcb]物攻[/color] [b]%s[/b]    [color=#afbdcb]物防[/color] [b]%s[/b]    [color=#afbdcb]魔攻[/color] [b]%s[/b]    [color=#afbdcb]魔防[/color] [b]%s[/b]    [color=#afbdcb]射程[/color] [b]%s[/b]" % [
			_number(unit, "atk"), _number(unit, "def_"),
			_number(unit, "matk"), _number(unit, "mdef"), rng_str,
		]

	# 地貌信息(整数去掉 .0,保持「地形防御 N」连续文本满足契约测试)
	var defense: Variant = tile.get("defense_bonus", null)
	var subtype := str(tile.get("subtype", ""))
	if defense == null:
		defense = Config.TERRAIN_DEF_BONUS.get(subtype, Config.TERRAIN_DEF_BONUS.get(terrain, null))
	var cost: Variant = tile.get("movement_cost_x2", Config.TERRAIN_MOVE_COST.get(terrain, null))
	var cost_text := "—" if cost == null else ("不可通行" if float(cost) >= 9999 else _fmt_float(float(cost) / 2.0))
	var elevation := "—"
	if not tile.is_empty() and host.board != null and host.board.model != null and host.board.model.contains(cell) and host.board.model.cells.size() == host.board.model.size().x * host.board.model.size().y:
		elevation = str(host.board.model.elevation(cell))
	var def_text := _fmt_float(defense) if defense != null else "—"
	var terrain_cn: String = host._terrain_cn(terrain, subtype) if terrain != "" else "—"
	var terrain_role := "目标地形" if target else "脚下地形"
	ground.text = "[b]%s[/b]  [color=#afbdcb]· %s[/color]\n[color=#d6c296]高度 %s[/color]    ·    [b]地形防御 %s[/b]\n[color=#afbdcb]进入消耗[/color] [b]%s[/b]" % [
		terrain_cn, terrain_role, elevation, def_text, cost_text,
	]

	# 攻击预测态:右卡向左延展以容纳四行预测 + 攻击/取消按钮;抽屉页签收起避免遮挡
	_terrain_card.anchor_left = 0.525 if forecasting else 0.675
	_terrain_card.offset_top = 10.0 if forecasting else 34.0
	_drawer_btn.visible = not forecasting
	stats.visible = not forecasting
	ground.visible = not forecasting
	prediction.visible = forecasting
	prediction.text = forecast_text


func _fmt_float(v: Variant) -> String:
	if v == null:
		return "—"
	if v is float or v is int:
		var f := float(v)
		return str(int(roundf(f))) if is_equal_approx(f, roundf(f)) else str(f)
	return str(v)


func _number(data: Dictionary, key: String) -> String:
	if not data.has(key) or data[key] == null:
		return "—"
	return _fmt_float(data[key])


func _texture(path: String) -> Texture2D:
	if path == "":
		return null
	if not textures.has(path):
		if ResourceLoader.exists(path):
			textures[path] = load(path)
		elif FileAccess.file_exists(path):
			var bitmap := Image.load_from_file(path)
			if bitmap != null:
				textures[path] = ImageTexture.create_from_image(bitmap)
	return textures.get(path, null)


func _art_kind(terrain: String) -> String:
	match terrain:
		"plain", "grass", "grassland", "road": return "grassland"
		"forest", "wood": return "forest"
		"mountain", "hill", "rock", "snow_peak": return "rocky"
		"desert", "sand": return "sand"
		"water", "river", "sea", "shoal", "bridge": return "waterside"
		"village", "barracks", "castle", "castle_vault", "gate": return "settlement"
	return "grassland"


# 行动气泡关闭会清除 selected;动作模式仍持有当前行动单位。
func _active_unit_id() -> int:
	if host.attack_confirm_panel.visible and host._pending_attack_attacker_id > 0:
		return host._pending_attack_attacker_id
	for active_id in [host._move_mode_unit_id, host._attack_mode_unit_id, host._skill_mode_unit_id, host._selected_unit_id]:
		if int(active_id) > 0:
			return int(active_id)
	return -1


func _layout_attack_confirmation() -> void:
	var panel: Panel = host.attack_confirm_panel
	# 主题或布局改变后才重排,避免每帧创建样式资源。
	if panel.get_theme_stylebox("panel") is StyleBoxEmpty and is_equal_approx(panel.anchor_left, 0.535):
		return
	panel.z_index = 5
	panel.anchor_left = 0.535
	panel.anchor_right = 0.975
	panel.anchor_top = 1
	panel.anchor_bottom = 1
	panel.offset_left = 0
	panel.offset_right = 0
	panel.offset_top = -74
	panel.offset_bottom = -22
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	for child_name in ["Title", "Body", "OrnateFrame"]:
		var child := panel.get_node_or_null(child_name) as CanvasItem
		if child != null:
			child.visible = false
	var row := panel.get_node("ButtonRow") as Control
	row.anchor_left = 0
	row.anchor_right = 1
	row.anchor_top = 0
	row.anchor_bottom = 1
	row.offset_left = 8
	row.offset_right = -8
	row.offset_top = 2
	row.offset_bottom = -2


func show_forecast(data: Dictionary, attacker: Dictionary, defender: Dictionary) -> void:
	compact_forecast = "[color=#d6c296][b]%s → %s · 战斗预测[/b][/color]\n预计伤害 [color=#e48586][b]%s[/b][/color]  ·  目标HP [b]%s[/b]  ·  反击 [b]%s[/b]\n我方HP [b]%s[/b]  ·  地形防御 [b]%s[/b]\n高差 [b]%s[/b]  ·  高地攻击 [b]%s[/b]  ·  射程加成 [b]%s[/b]" % [
		host._unit_cn_name(attacker), host._unit_cn_name(defender),
		_number(data, "damage"), _number(data, "target_hp_after"), _number(data, "counter_damage"),
		_number(data, "attacker_hp_after"), _number(data, "target_def_bonus"),
		_number(data, "height_delta"), _number(data, "height_attack_bonus"), _number(data, "range_bonus"),
	]
	last_signature = ""
