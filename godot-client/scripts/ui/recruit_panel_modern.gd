extends Control
## 现代双栏「佣兵征召」界面(取代旧版纯文字单列招募弹窗)。
##
## 设计参考《铃兰之剑》《圣兽之王》《火焰纹章 Engage》:
##   - 全屏柔和压暗 + 居中宽幅双栏玻璃质感面板(1160×680)
##   - 左栏:兵种分类筛选 + 2 列头像卡片网格(展示立绘、定位角标、关键数值、价格胶囊)
##   - 右栏:实时选中兵种检视台(大立绘、可视化属性条、技能与克制、战术说明、主征召按钮)
##   - 金币不足时卡片仍可点选查看详情,仅价格标红与右栏主按钮提示差额,告别满屏「金币不足」
##
## 兼容契约:
##   - host.recruit_list 指向卡片网格,get_child(0) 为首个兵种 Button;
##     点击可负担卡片直接招募(满足 height_map_integration_test.gd)。
##   - 不写 class_name(headless 兼容);不写 Color("#...") 字面量(遵循 VisualTokens 规范)。

const Visual = preload("res://scripts/ui/visual_tokens.gd")
const CnLabels = preload("res://scripts/ui/cn_labels.gd")

const CATEGORIES := [
	{"id": "all", "label": "全部"},
	{"id": "melee", "label": "近战"},
	{"id": "ranged", "label": "远程"},
	{"id": "mounted", "label": "骑兵·飞行"},
	{"id": "magic", "label": "法术·支援"},
]

## 后端 app/classes/units/*.py 真实基础数值与定位速查
const UNIT_CATALOG := {
	"swordsman": {"cat": "melee", "tier": "基础", "role": "均衡近战", "hp": 45, "atk": 18, "def": 12, "matk": 4, "mdef": 4, "mov": 5, "min_r": 1, "max_r": 1, "kind": "physical", "skills": [], "strong": ["knight"], "tip": "攻防均衡的步战核心，正面压制骑兵冲锋。"},
	"archer": {"cat": "ranged", "tier": "基础", "role": "远程狙击", "hp": 35, "atk": 18, "def": 6, "matk": 4, "mdef": 4, "mov": 3, "min_r": 3, "max_r": 4, "kind": "physical", "skills": ["snipe"], "strong": [], "tip": "超远射程压制高地与脆皮，注意防备近身突袭。"},
	"warrior": {"cat": "melee", "tier": "基础", "role": "轻装斧战", "hp": 28, "atk": 10, "def": 3, "matk": 4, "mdef": 4, "mov": 4, "min_r": 1, "max_r": 1, "kind": "physical", "skills": [], "strong": [], "tip": "廉价步兵单位，适合占领村庄与填补阵线。"},
	"lancer": {"cat": "melee", "tier": "基础", "role": "反骑枪兵", "hp": 27, "atk": 8, "def": 7, "matk": 4, "mdef": 5, "mov": 6, "min_r": 1, "max_r": 1, "kind": "physical", "skills": [], "strong": ["knight"], "tip": "高机动长枪步兵，专克敌方重装骑兵。"},
	"warlock": {"cat": "magic", "tier": "基础", "role": "元素法术", "hp": 45, "atk": 8, "def": 10, "matk": 22, "mdef": 12, "mov": 5, "min_r": 1, "max_r": 2, "kind": "magic", "skills": ["poison_burst"], "strong": [], "tip": "高魔攻穿透重甲防御，附带剧毒持续伤害。"},
	"healer": {"cat": "magic", "tier": "基础", "role": "战地治疗", "hp": 40, "atk": 5, "def": 9, "matk": 12, "mdef": 12, "mov": 5, "min_r": 1, "max_r": 2, "kind": "magic", "skills": ["heal"], "strong": [], "tip": "为前排恢复生命，维持持久战线推进。"},
	"knight": {"cat": "mounted", "tier": "基础", "role": "突击骑兵", "hp": 55, "atk": 20, "def": 8, "matk": 4, "mdef": 4, "mov": 6, "min_r": 1, "max_r": 1, "kind": "physical", "skills": ["double_strike"], "strong": ["archer"], "tip": "高血量与 6 格机动力，连击撕裂敌方远程后排。"},
	"falcon_knight": {"cat": "mounted", "tier": "基础", "role": "天马侦察", "hp": 25, "atk": 9, "def": 6, "matk": 4, "mdef": 8, "mov": 6, "min_r": 1, "max_r": 1, "kind": "physical", "skills": [], "strong": [], "tip": "空中单位无视地形阻碍，适合快速抢点与绕后。"},
	"dragon_rider": {"cat": "mounted", "tier": "精锐", "role": "飞龙突袭", "hp": 42, "atk": 15, "def": 7, "matk": 3, "mdef": 6, "mov": 5, "min_r": 1, "max_r": 1, "kind": "physical", "skills": ["double_strike"], "strong": ["archer"], "tip": "空军强攻手，飞跃悬崖高地直切远程单位。"},
	"berserker": {"cat": "melee", "tier": "精锐", "role": "狂暴破阵", "hp": 48, "atk": 28, "def": 8, "matk": 4, "mdef": 5, "mov": 5, "min_r": 1, "max_r": 1, "kind": "physical", "skills": [], "strong": [], "tip": "极致物理爆发输出，一击瓦解敌方核心目标。"},
	"blade_master": {"cat": "melee", "tier": "精锐", "role": "宗师剑圣", "hp": 54, "atk": 25, "def": 15, "matk": 6, "mdef": 8, "mov": 6, "min_r": 1, "max_r": 1, "kind": "physical", "skills": ["double_strike"], "strong": ["knight"], "tip": "高防高攻兼备连击，全能型前线王牌。"},
	"sniper": {"cat": "ranged", "tier": "精锐", "role": "远程王牌", "hp": 44, "atk": 26, "def": 10, "matk": 5, "mdef": 7, "mov": 4, "min_r": 3, "max_r": 5, "kind": "physical", "skills": ["snipe"], "strong": ["warlock"], "tip": "最远 5 格狙杀火力，精准点杀敌方法师。"},
	"saint": {"cat": "magic", "tier": "精锐", "role": "大祭司", "hp": 48, "atk": 7, "def": 12, "matk": 16, "mdef": 18, "mov": 6, "min_r": 1, "max_r": 3, "kind": "magic", "skills": ["heal"], "strong": [], "tip": "高魔防远程治疗核心，3 格施法安全支援全队。"},
	"paladin": {"cat": "mounted", "tier": "精锐", "role": "重装圣骑", "hp": 64, "atk": 28, "def": 12, "matk": 5, "mdef": 7, "mov": 6, "min_r": 1, "max_r": 1, "kind": "physical", "skills": ["double_strike"], "strong": ["archer"], "tip": "顶级血量与冲锋爆发，正面凿穿一切防线。"},
	"sage": {"cat": "magic", "tier": "精锐", "role": "大贤者", "hp": 54, "atk": 11, "def": 13, "matk": 30, "mdef": 18, "mov": 6, "min_r": 1, "max_r": 3, "kind": "magic", "skills": ["arcane_strike"], "strong": [], "tip": "最高法术火力与 3 格射程，奥术冲击毁灭重甲。"},
}

var _host: Node = null
var _options: Array = []
var _gold: int = 0
var _tile: Vector2i = Vector2i(-1, -1)
var _active_cat: String = "all"
var _selected_type: String = ""
var _textures: Dictionary = {}

var _scrim: ColorRect
var _modal: Panel
var _title_sub: Label
var _gold_value: Label
var _cat_buttons: Dictionary = {}
var _grid: GridContainer
var _cards: Dictionary = {}

# 右栏检视控件
var _inspect_portrait: TextureRect
var _inspect_name: Label
var _inspect_role: Label
var _inspect_tier: Label
var _stat_bars: Dictionary = {}
var _stat_vals: Dictionary = {}
var _inspect_extra: Label
var _inspect_tip: Label
var _confirm_btn: Button


func attach_to(host: Node, panel: Panel) -> void:
	_host = host
	name = "ModernRecruitRoot"
	# 将原 RecruitPanel 转为全屏透明宿主,由本节点承载压暗层与居中现代双栏卡
	panel.anchor_left = 0.0
	panel.anchor_top = 0.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 0.0
	panel.offset_top = 0.0
	panel.offset_right = 0.0
	panel.offset_bottom = 0.0
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	# 隐藏旧版简单子控件(保留节点不删除,确保场景路径兼容)
	for child in panel.get_children():
		if child is CanvasItem:
			(child as CanvasItem).visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(self)
	_build_ui()
	# 让 host.recruit_list 指向卡片网格,保持自动化测试 click_button(main.recruit_list.get_child(0)) 兼容
	host.recruit_list = _grid


func _build_ui() -> void:
	# 1) 全屏柔和暗幕,点击空白处关闭
	_scrim = ColorRect.new()
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.color = Color(Visual.INK.darkened(0.55), 0.72)
	_scrim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_host._on_recruit_close_pressed()
	)
	add_child(_scrim)

	# 2) 居中宽幅双栏主面板(1180×680)
	_modal = Panel.new()
	_modal.anchor_left = 0.5
	_modal.anchor_top = 0.5
	_modal.anchor_right = 0.5
	_modal.anchor_bottom = 0.5
	_modal.offset_left = -590.0
	_modal.offset_top = -345.0
	_modal.offset_right = 590.0
	_modal.offset_bottom = 345.0
	_modal.add_theme_stylebox_override("panel", _rounded_box(Color(Visual.INK.darkened(0.18), 0.96), Color(Visual.GOLD, 0.72), 1, 10, 0))
	add_child(_modal)

	# 顶部细金饰线
	var top_bar := ColorRect.new()
	top_bar.anchor_right = 1.0
	top_bar.offset_left = 10.0
	top_bar.offset_right = -10.0
	top_bar.offset_bottom = 3.0
	top_bar.color = Visual.GOLD
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal.add_child(top_bar)

	var root_box := VBoxContainer.new()
	root_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_box.offset_left = 28.0
	root_box.offset_top = 20.0
	root_box.offset_right = -28.0
	root_box.offset_bottom = -22.0
	root_box.add_theme_constant_override("separation", 14)
	_modal.add_child(root_box)

	# ── Header ──
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	root_box.add_child(header)

	var accent := ColorRect.new()
	accent.custom_minimum_size = Vector2(4, 38)
	accent.color = Visual.GOLD_LIGHT
	header.add_child(accent)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 2)
	header.add_child(title_col)

	var title_lbl := Label.new()
	title_lbl.text = "佣兵征召"
	title_lbl.add_theme_font_size_override("font_size", 26)
	title_lbl.add_theme_color_override("font_color", Visual.TEXT)
	title_col.add_child(title_lbl)

	_title_sub = Label.new()
	_title_sub.text = "佣兵站 (0, 0) · 选择兵种即刻整备出击"
	_title_sub.add_theme_font_size_override("font_size", 14)
	_title_sub.add_theme_color_override("font_color", Visual.DIM)
	title_col.add_child(_title_sub)

	# 金币胶囊
	var gold_pill := PanelContainer.new()
	gold_pill.add_theme_stylebox_override("panel", _rounded_box(Color(Visual.RAISED, 0.92), Visual.GOLD, 1, 18, 12))
	gold_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(gold_pill)
	var gold_row := HBoxContainer.new()
	gold_row.add_theme_constant_override("separation", 8)
	gold_pill.add_child(gold_row)
	var gold_tag := Label.new()
	gold_tag.text = "军费"
	gold_tag.add_theme_font_size_override("font_size", 14)
	gold_tag.add_theme_color_override("font_color", Visual.DIM)
	gold_row.add_child(gold_tag)
	_gold_value = Label.new()
	_gold_value.text = "0 金币"
	_gold_value.add_theme_font_size_override("font_size", 20)
	_gold_value.add_theme_color_override("font_color", Visual.GOLD_LIGHT)
	gold_row.add_child(_gold_value)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.custom_minimum_size = Vector2(42, 42)
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Visual.button(close_btn, false, 18)
	close_btn.pressed.connect(func() -> void: _host._on_recruit_close_pressed())
	header.add_child(close_btn)

	# 分割线
	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 1)
	sep.color = Color(Visual.GOLD, 0.28)
	root_box.add_child(sep)

	# ── 双栏主体 ──
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	root_box.add_child(body)

	# 左栏(62%): 分类条 + 2 列卡片网格
	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_stretch_ratio = 1.62
	left_col.add_theme_constant_override("separation", 12)
	body.add_child(left_col)

	var filter_row := HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 8)
	left_col.add_child(filter_row)
	for cat in CATEGORIES:
		var cid: String = str(cat["id"])
		var btn := Button.new()
		btn.text = str(cat["label"])
		btn.custom_minimum_size = Vector2(88, 34)
		btn.pressed.connect(_select_category.bind(cid))
		filter_row.add_child(btn)
		_cat_buttons[cid] = btn

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_col.add_child(scroll)

	_grid = GridContainer.new()
	_grid.name = "RecruitCardGrid"
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_grid)

	# 右栏(38%): 兵种检视与征召卡
	var right_card := PanelContainer.new()
	right_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_card.size_flags_stretch_ratio = 1.0
	right_card.add_theme_stylebox_override("panel", _rounded_box(Color(Visual.RAISED.darkened(0.22), 0.92), Color(Visual.LINE, 0.7), 1, 8, 18))
	body.add_child(right_card)

	var inspect := VBoxContainer.new()
	inspect.add_theme_constant_override("separation", 12)
	right_card.add_child(inspect)

	# 立绘展示台
	var stage := PanelContainer.new()
	stage.custom_minimum_size = Vector2(0, 178)
	stage.add_theme_stylebox_override("panel", _rounded_box(Color(Visual.INK.darkened(0.25), 0.9), Color(Visual.GOLD, 0.3), 1, 8, 10))
	inspect.add_child(stage)

	var stage_row := HBoxContainer.new()
	stage_row.add_theme_constant_override("separation", 14)
	stage.add_child(stage_row)

	_inspect_portrait = TextureRect.new()
	_inspect_portrait.custom_minimum_size = Vector2(132, 152)
	_inspect_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_inspect_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	stage_row.add_child(_inspect_portrait)

	var meta_col := VBoxContainer.new()
	meta_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta_col.alignment = BoxContainer.ALIGNMENT_CENTER
	meta_col.add_theme_constant_override("separation", 6)
	stage_row.add_child(meta_col)

	_inspect_tier = Label.new()
	_inspect_tier.add_theme_font_size_override("font_size", 13)
	_inspect_tier.add_theme_color_override("font_color", Visual.GOLD_LIGHT)
	meta_col.add_child(_inspect_tier)

	_inspect_name = Label.new()
	_inspect_name.add_theme_font_size_override("font_size", 26)
	_inspect_name.add_theme_color_override("font_color", Visual.TEXT)
	meta_col.add_child(_inspect_name)

	_inspect_role = Label.new()
	_inspect_role.add_theme_font_size_override("font_size", 15)
	_inspect_role.add_theme_color_override("font_color", Visual.DIM)
	meta_col.add_child(_inspect_role)

	# 数值条区
	var stats_box := VBoxContainer.new()
	stats_box.add_theme_constant_override("separation", 7)
	inspect.add_child(stats_box)
	for spec in [
		{"k": "hp", "label": "生命", "max": 70.0, "color": Visual.SUCCESS},
		{"k": "atk", "label": "物攻", "max": 32.0, "color": Visual.GOLD_LIGHT},
		{"k": "matk", "label": "魔攻", "max": 32.0, "color": Color(0.55, 0.72, 0.96)},
		{"k": "def", "label": "物防", "max": 20.0, "color": Visual.DIM},
		{"k": "mdef", "label": "魔防", "max": 20.0, "color": Color(0.62, 0.78, 0.90)},
	]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		stats_box.add_child(row)
		var lbl := Label.new()
		lbl.text = str(spec["label"])
		lbl.custom_minimum_size = Vector2(44, 0)
		lbl.add_theme_font_size_override("font_size", 14)
		lbl.add_theme_color_override("font_color", Visual.DIM)
		row.add_child(lbl)

		var bar := ProgressBar.new()
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.custom_minimum_size = Vector2(0, 10)
		bar.max_value = float(spec["max"])
		bar.show_percentage = false
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(Visual.INK, 0.85)
		bg.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("background", bg)
		var fl := StyleBoxFlat.new()
		fl.bg_color = spec["color"]
		fl.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("fill", fl)
		row.add_child(bar)
		_stat_bars[spec["k"]] = bar

		var val := Label.new()
		val.custom_minimum_size = Vector2(32, 0)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.add_theme_font_size_override("font_size", 15)
		val.add_theme_color_override("font_color", Visual.TEXT)
		row.add_child(val)
		_stat_vals[spec["k"]] = val

	# 机动/射程/技能/克制摘要
	_inspect_extra = Label.new()
	_inspect_extra.add_theme_font_size_override("font_size", 14)
	_inspect_extra.add_theme_color_override("font_color", Visual.GOLD_LIGHT)
	_inspect_extra.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inspect.add_child(_inspect_extra)

	_inspect_tip = Label.new()
	_inspect_tip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inspect_tip.add_theme_font_size_override("font_size", 14)
	_inspect_tip.add_theme_color_override("font_color", Visual.DIM)
	_inspect_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inspect.add_child(_inspect_tip)

	# 底部主征召按钮
	_confirm_btn = Button.new()
	_confirm_btn.custom_minimum_size = Vector2(0, 50)
	_confirm_btn.pressed.connect(func() -> void:
		if _selected_type != "" and _cost_of(_selected_type) <= _gold:
			_host._on_recruit_button_pressed(_selected_type)
	)
	inspect.add_child(_confirm_btn)


func open(tile: Vector2i, gold: int, options: Array) -> void:
	_tile = tile
	_gold = gold
	_options = options
	_active_cat = "all"
	_title_sub.text = "佣兵站 (%d, %d)  ·  点击兵种卡征召，悬停查看战力详情" % [tile.x, tile.y]
	_gold_value.text = "%d 金币" % gold
	_selected_type = str(options[0].get("type", "")) if not options.is_empty() else ""
	_refresh_category_tabs()
	_rebuild_cards()
	_refresh_inspector()


func _select_category(cat_id: String) -> void:
	_active_cat = cat_id
	_refresh_category_tabs()
	_rebuild_cards()
	_refresh_inspector()


func _refresh_category_tabs() -> void:
	for cid in _cat_buttons.keys():
		var btn: Button = _cat_buttons[cid]
		var active: bool = cid == _active_cat
		btn.add_theme_font_size_override("font_size", 15)
		btn.add_theme_color_override("font_color", Visual.GOLD_LIGHT if active else Visual.DIM)
		btn.add_theme_color_override("font_hover_color", Visual.TEXT)
		var st := _rounded_box(
			Color(Visual.HOVER, 0.9) if active else Color(Visual.INK, 0.55),
			Visual.GOLD if active else Color(Visual.LINE, 0.45),
			1, 16, 10
		)
		st.content_margin_top = 4
		st.content_margin_bottom = 4
		btn.add_theme_stylebox_override("normal", st)
		btn.add_theme_stylebox_override("hover", _rounded_box(Color(Visual.HOVER, 0.95), Visual.GOLD_LIGHT, 1, 16, 10))
		btn.add_theme_stylebox_override("pressed", st)


func _rebuild_cards() -> void:
	_cards.clear()
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	var first_visible := ""
	for opt in _options:
		var utype: String = str(opt.get("type", ""))
		var meta: Dictionary = UNIT_CATALOG.get(utype, {})
		if _active_cat != "all" and str(meta.get("cat", "melee")) != _active_cat:
			continue
		if first_visible == "":
			first_visible = utype
		var cost: int = int(opt.get("cost", 0))
		var card := _build_unit_card(utype, cost, meta)
		_grid.add_child(card)
		_cards[utype] = card
	if not _cards.has(_selected_type) and first_visible != "":
		_selected_type = first_visible
	_highlight_selected_card()


func _build_unit_card(utype: String, cost: int, meta: Dictionary) -> Button:
	var affordable: bool = _gold >= cost
	var card := Button.new()
	card.name = "Card_" + utype
	card.custom_minimum_size = Vector2(0, 92)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.text = ""
	# 卡片内部布局(全部 mouse_filter = IGNORE,让 Button 统一接收悬停/点击)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10.0
	row.offset_top = 8.0
	row.offset_right = -12.0
	row.offset_bottom = -8.0
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)

	var pic_frame := PanelContainer.new()
	pic_frame.custom_minimum_size = Vector2(64, 74)
	pic_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic_frame.add_theme_stylebox_override("panel", _rounded_box(Color(Visual.INK.darkened(0.28), 0.9), Color(Visual.GOLD, 0.35 if affordable else 0.16), 1, 6, 4))
	row.add_child(pic_frame)

	var pic := TextureRect.new()
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.texture = _unit_texture(utype)
	pic.modulate = Color(1, 1, 1, 1.0 if affordable else 0.72)
	pic_frame.add_child(pic)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_theme_constant_override("separation", 4)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(top)

	var name_lbl := Label.new()
	name_lbl.text = _host._unit_type_cn(utype)
	name_lbl.add_theme_font_size_override("font_size", 18)
	name_lbl.add_theme_color_override("font_color", Visual.TEXT if affordable else Color(Visual.TEXT, 0.78))
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(name_lbl)

	var role_lbl := Label.new()
	role_lbl.text = str(meta.get("role", ""))
	role_lbl.add_theme_font_size_override("font_size", 12)
	role_lbl.add_theme_color_override("font_color", Visual.DIM)
	role_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	role_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(role_lbl)

	var atk_str := ("魔%d" % int(meta.get("matk", 0))) if str(meta.get("kind", "")) == "magic" else ("攻%d" % int(meta.get("atk", 0)))
	var rng_min := int(meta.get("min_r", 1))
	var rng_max := int(meta.get("max_r", 1))
	var rng_str := ("%d" % rng_max) if rng_min == rng_max else ("%d-%d" % [rng_min, rng_max])
	var stat_lbl := Label.new()
	stat_lbl.text = "HP %d · %s · 移%d · 射%s" % [int(meta.get("hp", 0)), atk_str, int(meta.get("mov", 0)), rng_str]
	stat_lbl.add_theme_font_size_override("font_size", 13)
	stat_lbl.add_theme_color_override("font_color", Visual.DIM)
	stat_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(stat_lbl)

	var price := Label.new()
	price.text = "%d G" % cost
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	price.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	price.custom_minimum_size = Vector2(58, 0)
	price.add_theme_font_size_override("font_size", 17)
	price.add_theme_color_override("font_color", Visual.GOLD_LIGHT if affordable else Visual.DANGER)
	price.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(price)

	card.mouse_entered.connect(func() -> void:
		_selected_type = utype
		_highlight_selected_card()
		_refresh_inspector()
	)
	card.focus_entered.connect(func() -> void:
		_selected_type = utype
		_highlight_selected_card()
		_refresh_inspector()
	)
	card.pressed.connect(func() -> void:
		_selected_type = utype
		_highlight_selected_card()
		_refresh_inspector()
		if _gold >= cost:
			_host._on_recruit_button_pressed(utype)
	)
	return card


func _highlight_selected_card() -> void:
	for utype in _cards.keys():
		var card: Button = _cards[utype]
		if not is_instance_valid(card):
			continue
		var selected: bool = utype == _selected_type
		var affordable: bool = _gold >= _cost_of(utype)
		var normal := _rounded_box(
			Color(Visual.HOVER, 0.85) if selected else Color(Visual.RAISED, 0.65 if affordable else 0.42),
			Visual.GOLD if selected else Color(Visual.LINE, 0.55 if affordable else 0.28),
			2 if selected else 1, 6, 0
		)
		var hover := _rounded_box(Color(Visual.HOVER, 0.92), Visual.GOLD_LIGHT, 2, 6, 0)
		var pressed := _rounded_box(Color(Visual.INK, 0.95), Visual.GOLD, 2, 6, 0)
		card.add_theme_stylebox_override("normal", normal)
		card.add_theme_stylebox_override("hover", hover)
		card.add_theme_stylebox_override("pressed", pressed)
		card.add_theme_stylebox_override("focus", hover)


func _refresh_inspector() -> void:
	if _selected_type == "":
		return
	var meta: Dictionary = UNIT_CATALOG.get(_selected_type, {})
	var cost: int = _cost_of(_selected_type)
	var affordable: bool = _gold >= cost
	_inspect_portrait.texture = _unit_texture(_selected_type)
	_inspect_tier.text = "%s兵种  ·  %s" % [str(meta.get("tier", "基础")), "魔法系" if str(meta.get("kind", "")) == "magic" else "物理系"]
	_inspect_name.text = _host._unit_type_cn(_selected_type)
	_inspect_role.text = str(meta.get("role", ""))
	for k in _stat_bars.keys():
		var v: int = int(meta.get(k, 0))
		(_stat_bars[k] as ProgressBar).value = v
		(_stat_vals[k] as Label).text = str(v)

	var rng_min := int(meta.get("min_r", 1))
	var rng_max := int(meta.get("max_r", 1))
	var rng_str := ("%d 格" % rng_max) if rng_min == rng_max else ("%d–%d 格" % [rng_min, rng_max])
	var parts: Array[String] = ["移动 %d" % int(meta.get("mov", 0)), "射程 %s" % rng_str]
	var skills: Array = meta.get("skills", [])
	if not skills.is_empty():
		var sk_cn: Array[String] = []
		for s in skills:
			sk_cn.append(CnLabels.skill_cn(str(s)))
		parts.append("技能：" + " / ".join(sk_cn))
	var strong: Array = meta.get("strong", [])
	if not strong.is_empty():
		var st_cn: Array[String] = []
		for t in strong:
			st_cn.append(_host._unit_type_cn(str(t)))
		parts.append("克制：" + " / ".join(st_cn))
	_inspect_extra.text = "   ·   ".join(parts)
	_inspect_tip.text = str(meta.get("tip", ""))

	_confirm_btn.disabled = not affordable
	if affordable:
		_confirm_btn.text = "征召 %s  ·  %d 金币" % [_host._unit_type_cn(_selected_type), cost]
		Visual.button(_confirm_btn, true, 19, false)
	else:
		_confirm_btn.text = "军费不足（还差 %d 金币）" % (cost - _gold)
		Visual.button(_confirm_btn, false, 17, true)


func _cost_of(utype: String) -> int:
	for opt in _options:
		if str(opt.get("type", "")) == utype:
			return int(opt.get("cost", 0))
	return 0


func _unit_texture(utype: String) -> Texture2D:
	var path := "res://assets/classic/%s.png" % utype
	if not _textures.has(path):
		if ResourceLoader.exists(path):
			_textures[path] = load(path)
	return _textures.get(path, null)


func _rounded_box(fill: Color, border: Color, border_w: int, radius: int, pad: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(border_w)
	box.set_corner_radius_all(radius)
	box.content_margin_left = pad
	box.content_margin_right = pad
	box.content_margin_top = pad
	box.content_margin_bottom = pad
	return box
