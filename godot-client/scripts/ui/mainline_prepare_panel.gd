extends PanelContainer
## Responsive war-council desk for a loaded mainline chapter.
## Controllers feed mapped display strings into this component and react only
## to these explicit signals. Each tab owns its own content area.

signal tab_requested(tab: String)
signal hero_requested(hero_id: String)
signal action_requested(action: String)
signal choice_requested(kind: String, index: int)

const MainlineTheme = preload("res://scripts/ui/mainline_theme.gd")

@onready var _roster: VBoxContainer = %Roster
@onready var _content_title: Label = %ContentTitle
@onready var _content_body: Label = %ContentBody
@onready var _mission_title: Label = %MissionTitle
@onready var _mission_body: Label = %MissionBody
@onready var _tabs: HBoxContainer = %Tabs

var _active_tab := "heroes"
var _last_content_body := ""
var _hero_cards: Array[PanelContainer] = []
var _selected_hero_id := ""
# P0-6:整备确认状态。未确认时 StartAction 视觉降档(disabled 态),
# 让"完成整备 → 开始战斗"两步顺序在视觉上可读。
var _prepare_confirmed: bool = false
var _mission_expanded := true


func _ready() -> void:
	preload("res://scripts/ui/premium_ui.gd").decorate(self, "prepare")
	_apply_theme()
	get_viewport().size_changed.connect(_apply_responsive_layout)
	_apply_responsive_layout()
	for button in _tabs.get_children():
		if button is Button:
			(button as Button).pressed.connect(_on_tab_pressed.bind((button as Button).name.to_lower()))
	%BackAction.pressed.connect(_request_action.bind("back"))
	%RefreshAction.pressed.connect(_request_action.bind("refresh"))
	%StartAction.pressed.connect(_request_action.bind("start"))
	%CompleteAction.pressed.connect(_request_action.bind("complete"))
	%AbandonAction.pressed.connect(_request_action.bind("abandon"))
	%ChoiceSelect.item_selected.connect(func(index: int) -> void:
		if index < %ChoiceList.item_count:
			%ChoiceList.select(index)
		_refresh_content_insight(index)
		choice_requested.emit(str(%ChoiceSelect.get_meta("choice_kind", "")), index)
	)
	%MissionToggle.pressed.connect(func():
		_mission_expanded = not _mission_expanded
		_apply_responsive_layout()
	)
	%ChoiceList.item_selected.connect(func(index: int):
		%ChoiceSelect.select(index)
		%ChoiceSelect.item_selected.emit(index)
	)
	_on_tab_pressed("heroes")


func _request_action(action: String) -> void:
	match action:
		"start":
			set_action_status("正在创建战斗，请稍候...")
		"complete":
			set_action_status("正在保存整备配置...")
		"abandon":
			set_action_status("正在检查当前主线...")
		"refresh":
			set_action_status("正在刷新整备数据...")
		_:
			set_action_status("")
	action_requested.emit(action)


func set_action_status(message: String, is_error: bool = false) -> void:
	%ActionStatus.text = message
	%ActionStatus.visible = true
	%ActionStatus.add_theme_color_override(
		"font_color",
		Color("d76b68") if is_error else MainlineTheme.C_GOLD_BRIGHT
	)


func set_mission(title: String, body: String) -> void:
	# 标题条保持短标题，战役名下沉至正文，避免窄栏标题与装饰框互相覆盖。
	_mission_title.text = "任务摘要"
	_mission_body.text = "%s\n\n%s" % [title, body]
	%MissionChecklist.text = "出征核对\n◆ 胜利条件已读取\n◆ 英雄与部队可调整\n◆ 装备可在装备页确认\n\n下一步\n完成整备后选择「开始战斗」。"


func set_heroes(heroes: Array[Dictionary]) -> void:
	_hero_cards.clear()
	for child in _roster.get_children():
		child.queue_free()
	for hero in heroes:
		var hero_id := str(hero.get("hero_id", ""))
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(0, 96)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var margin := MarginContainer.new()
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_theme_constant_override("margin_left", 16)
		margin.add_theme_constant_override("margin_top", 10)
		margin.add_theme_constant_override("margin_right", 16)
		margin.add_theme_constant_override("margin_bottom", 10)
		card.add_child(margin)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_child(row)
		var face := TextureRect.new()
		face.custom_minimum_size = Vector2(48, 64)
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var path := "res://assets/heroes/portrait_%s.png" % hero_id
		if ResourceLoader.exists(path):
			face.texture = load(path)
		row.add_child(face)
		var layout := VBoxContainer.new()
		layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layout.add_theme_constant_override("separation", 4)
		row.add_child(layout)
		var name_label := Label.new()
		name_label.text = "%s  ·  Lv.%s" % [str(hero.get("name", "英雄")), str(hero.get("level", 1))]
		name_label.add_theme_font_size_override("font_size", 20)
		name_label.add_theme_color_override("font_color", MainlineTheme.C_GOLD_BRIGHT)
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layout.add_child(name_label)
		var hp_label := Label.new()
		hp_label.text = "HP  %s" % str(hero.get("hp", "-"))
		hp_label.add_theme_font_size_override("font_size", 16)
		hp_label.add_theme_color_override("font_color", MainlineTheme.C_TEXT)
		hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layout.add_child(hp_label)
		var equip_label := Label.new()
		equip_label.text = "✦  %s" % str(hero.get("equipment_summary", "未装备"))
		equip_label.add_theme_font_size_override("font_size", 14)
		equip_label.add_theme_color_override("font_color", MainlineTheme.C_TEXT_DIM)
		equip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layout.add_child(equip_label)
		var hit := Button.new()
		hit.flat = true
		hit.focus_mode = Control.FOCUS_ALL
		hit.anchor_right = 1.0
		hit.anchor_bottom = 1.0
		hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.add_child(hit)
		card.move_child(hit, card.get_child_count() - 1)
		hit.pressed.connect(_select_hero.bind(hero_id))
		# 先 set_meta 再 apply_slot_card_panel — theme 函数依赖 hit_button meta。
		card.set_meta("hit_button", hit)
		card.set_meta("record", {"hero_id": hero_id, "name": str(hero.get("name", "英雄"))})
		MainlineTheme.apply_slot_card_panel(card, true)
		_hero_cards.append(card)
		_roster.add_child(card)
	if _selected_hero_id == "" and not heroes.is_empty():
		_selected_hero_id = str(heroes[0].get("hero_id", ""))
	_refresh_hero_selection()
	_apply_responsive_layout()


func show_content(title: String, body: String) -> void:
	_content_title.text = title
	_content_body.text = body
	_last_content_body = body
	_refresh_content_insight(%ChoiceSelect.selected)


func set_active_tab(tab: String) -> void:
	_active_tab = tab
	for button in _tabs.get_children():
		if button is Button:
			(button as Button).disabled = button.name.to_lower() == tab
	_apply_responsive_layout()


func set_prepare_ready(ready: bool) -> void:
	_prepare_confirmed = ready
	# 仅 Refresh 在未就绪时禁用;Complete 和 Start 按"两步引导"处理。
	%RefreshAction.disabled = not ready
	%CompleteAction.disabled = false
	# 未确认整备:StartAction 视觉降档(disabled),文本加引导箭头。
	# 已确认整备:StartAction 升级为 enabled 可点,文本去掉箭头避免歧义。
	%StartAction.disabled = not ready
	if ready:
		%CompleteAction.text = "✓  整备完成"
		%StartAction.text = "开始战斗 →"
	else:
		%CompleteAction.text = "1  完成整备"
		%StartAction.text = "2  开始战斗 →"


func set_choices(kind: String, entries: Array, selected_index: int = 0, hint: String = "") -> void:
	%EquipmentIconRow.visible = kind == "equipment"
	%ChoiceSelect.clear()
	%ChoiceList.clear()
	for entry in entries:
		%ChoiceSelect.add_item(entry)
		%ChoiceList.add_item(str(entry))
	%ChoiceSelect.visible = false
	%ChoiceList.visible = not entries.is_empty()
	%ChoiceHint.visible = not hint.is_empty()
	%ChoiceHint.text = hint
	%ChoiceSelect.set_meta("choice_kind", kind)
	if not entries.is_empty():
		%ChoiceSelect.select(clampi(selected_index, 0, entries.size() - 1))
		%ChoiceList.select(%ChoiceSelect.selected)
	_refresh_content_insight(%ChoiceSelect.selected)


func _on_tab_pressed(tab: String) -> void:
	_active_tab = tab
	for button in _tabs.get_children():
		if button is Button:
			(button as Button).disabled = button.name.to_lower() == tab
	_apply_responsive_layout()
	tab_requested.emit(tab)


func _select_hero(hero_id: String) -> void:
	_selected_hero_id = hero_id
	_refresh_hero_selection()
	hero_requested.emit(hero_id)


func _refresh_hero_selection() -> void:
	for card in _hero_cards:
		if card == null or not is_instance_valid(card):
			continue
		var record: Dictionary = card.get_meta("record", {})
		MainlineTheme.apply_slot_card_panel(card, true, str(record.get("hero_id", "")) == _selected_hero_id)
	_refresh_hero_portrait()


func _refresh_hero_portrait() -> void:
	%HeroPortrait.texture = null
	if _selected_hero_id.is_empty():
		return
	var portrait_path := "res://assets/heroes/portrait_%s.png" % _selected_hero_id
	if ResourceLoader.exists(portrait_path):
		%HeroPortrait.texture = load(portrait_path) as Texture2D


func _refresh_content_insight(choice_index: int = -1) -> void:
	match _active_tab:
		"heroes":
			%ContentKicker.text = "英雄档案 · 当前配置"
			%InsightTitle.text = "整备备忘"
			%InsightBody.text = "选择上方装备页核对武器、防具与饰品。\n英雄及部队配置确认后，完成整备即可出征。"
		"equipment":
			%ContentKicker.text = "装备工房 · 变更预览"
			%InsightTitle.text = "装备前后对照"
			var current_block := _last_content_body.split("\n\n")[0] if not _last_content_body.is_empty() else "当前装备：未读取"
			current_block = current_block.replace("当前", "")
			var selected_item := "尚未选择候选物品"
			if choice_index >= 0 and choice_index < %ChoiceSelect.item_count:
				selected_item = %ChoiceSelect.get_item_text(choice_index)
			%InsightBody.text = "当前装备\n%s\n\n候选物品\n%s\n\n确认后替换对应槽位" % [current_block, selected_item]
		"roster":
			%ContentKicker.text = "部队名册 · 部署检查"
			%InsightTitle.text = "编成建议"
			%InsightBody.text = "核对可部署数量与兵种职责。\n主线英雄固定出战，佣兵可在对应页调整。"
		"mercenary":
			%ContentKicker.text = "佣兵配置 · 点数分配"
			%InsightTitle.text = "配置提示"
			%InsightBody.text = "先核对可用点数，再分配兵种与强化。\n变更后完成整备以保存本次配置。"
		"shop":
			%ContentKicker.text = "战前商店 · 物资采购"
			%InsightTitle.text = "采购核对"
			%InsightBody.text = "比较库存、价格与当前金币。\n购买完成后返回英雄或装备页复核配置。"
		_:
			%ContentKicker.text = "战前议事 · 当前页面"
			%InsightTitle.text = "操作提示"
			%InsightBody.text = "核对当前信息后，使用上方页签继续整备。"


# 各页面只定位原有信息节点，控制器继续提供真实字段与选择索引。
func _place(control: Control, left: float, top: float, right: float, bottom: float) -> void:
	control.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	control.anchor_left = left
	control.anchor_top = top
	control.anchor_right = right
	control.anchor_bottom = bottom
	control.offset_left = 0
	control.offset_top = 0
	control.offset_right = 0
	control.offset_bottom = 0

func _apply_responsive_layout() -> void:
	var compact := DisplayServer.window_get_size().x <= 1366
	_place(%CouncilTitle, 0.01, 0.01, 0.27, 0.09)
	_place(%Tabs, 0.40, 0.01, 0.98, 0.09)
	_place(%MissionToggle, 0.83, 0.10, 0.99, 0.16)
	_place($Layout/Columns, 0.01, 0.17, 0.99, 0.86)
	_place(%ActionStatus, 0.20, 0.87, 0.80, 0.91)
	_place($Layout/ActionSafe, 0, 0.91, 1, 1)
	var hero_page := _active_tab == "heroes"
	var equipment_page := _active_tab == "equipment"
	var choices_page := equipment_page or _active_tab == "shop"
	%RosterPanel.custom_minimum_size.x = 220 if compact else 250
	%MissionPanel.visible = _mission_expanded
	%MissionPanel.custom_minimum_size.x = 280
	%MissionToggle.text = "收起任务 −" if _mission_expanded else "任务摘要 ＋"
	%CouncilTitle.text = "英雄整备" if hero_page else ("装备工房" if equipment_page else "战前军议")
	%CouncilTitle.add_theme_font_size_override("font_size", 34)
	%CouncilTitle.custom_minimum_size.y = 48
	$Layout.add_theme_constant_override("separation", 8)
	$Layout/Columns.add_theme_constant_override("separation", 24)
	%ContentPanel.custom_minimum_size.x = 400
	%ContentBody.custom_minimum_size.y = 0
	%HeroHeaderRow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	%HeroPortraitFrame.visible = hero_page or equipment_page
	%HeroPortraitFrame.custom_minimum_size = Vector2(480 if compact else 600, 0) if hero_page else Vector2.ZERO
	%HeroPortraitFrame.size_flags_horizontal = Control.SIZE_EXPAND_FILL if equipment_page else Control.SIZE_FILL
	%HeroPortraitFrame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	%HeroPortrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	%HeroPortraitFrame.clip_contents = true
	%ContentBody.visible = not equipment_page
	_content_body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_content_body.add_theme_stylebox_override("normal", preload("res://scripts/ui/premium_ui.gd").glass(false, 0.72))
	_content_body.add_theme_font_size_override("font_size", 28 if hero_page else 22)
	_content_title.add_theme_font_size_override("font_size", 36)
	%ContentKicker.add_theme_font_size_override("font_size", 17)
	%ChoiceList.add_theme_font_size_override("font_size", 24)
	%ChoiceList.add_theme_constant_override("v_separation", 22)
	%ChoiceList.custom_minimum_size.y = 0
	%ContentInsightPanel.custom_minimum_size = Vector2.ZERO
	%ContentInsightPanel.visible = choices_page
	%InsightBody.add_theme_font_size_override("font_size", 23)
	%InsightTitle.add_theme_font_size_override("font_size", 27)
	%ChoiceHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	%MissionChecklist.visible = false
	%ChoiceHint.visible = choices_page and not %ChoiceHint.text.is_empty()
	%EquipmentIconRow.visible = equipment_page
	_place(_content_title, 0.02, 0.01, 0.98, 0.09)
	_place(%ContentKicker, 0.02, 0.10, 0.98, 0.16)
	_place(%HeroHeaderRow, 0, 0.18, 1, 0.98)
	if hero_page:
		_place(_content_title, 0.50, 0.03, 0.98, 0.14)
		_place(%ContentKicker, 0.50, 0.15, 0.98, 0.21)
		_place(%HeroHeaderRow, 0, 0.02, 1, 0.99)
	if equipment_page:
		_place(%HeroHeaderRow, 0, 0.18, 0.28, 0.80)
	_place(%ChoiceList, 0.30 if equipment_page else 0.02, 0.20, 0.62 if equipment_page else 0.48, 0.88)
	_place(%ContentInsightPanel, 0.65 if equipment_page else 0.52, 0.18, 0.99, 0.98)
	_place(%EquipmentIconRow, 0.01, 0.84, 0.28, 0.99)
	_place(%ChoiceHint, 0.30, 0.90, 0.62, 0.99)
	for icon in %EquipmentIconRow.get_children():
		icon.custom_minimum_size = Vector2(64, 82)
	for tab in _tabs.get_children():
		if tab is Button:
			tab.custom_minimum_size = Vector2(112, 48)
			tab.add_theme_font_size_override("font_size", 24)
	for card in _hero_cards:
		card.custom_minimum_size.y = 110
	for action_name in ["BackAction", "RefreshAction", "StartAction", "CompleteAction", "AbandonAction"]:
		var action := get_node("%" + action_name) as Button
		action.custom_minimum_size.y = 54
		action.add_theme_font_size_override("font_size", 22)



func _apply_theme() -> void:
	preload("res://scripts/ui/page_style.gd").apply(self)
	MainlineTheme.apply_page_frame(self)
	# 三栏:名册 / 内容 / 任务摘要;内容栏用档案纸底,任务栏用墨蓝织纹。
	MainlineTheme.apply_section_panel(%RosterPanel, "navy")
	MainlineTheme.apply_section_panel(%ContentPanel, "paper")
	MainlineTheme.apply_section_panel(%MissionPanel, "navy")
	MainlineTheme.apply_item_card(%ContentInsightPanel)
	MainlineTheme.apply_portrait_anchor(%HeroPortraitFrame)
	for button in _tabs.get_children():
		MainlineTheme.apply_tab(button)
	MainlineTheme.apply_page_heading(%CouncilTitle)
	MainlineTheme.apply_secondary(%BackAction)
	MainlineTheme.apply_secondary(%RefreshAction)
	MainlineTheme.apply_option(%ChoiceSelect)
	MainlineTheme.apply_secondary(%MissionToggle)
	%ChoiceList.add_theme_color_override("font_color", MainlineTheme.C_TEXT)
	%ChoiceList.add_theme_color_override("font_selected_color", MainlineTheme.C_TEXT)
	var selected_style := preload("res://scripts/ui/visual_tokens.gd").surface(Color("304358"), Color("b59b68"))
	selected_style.border_width_left = 4
	%ChoiceList.add_theme_stylebox_override("selected", selected_style)
	%ChoiceList.add_theme_stylebox_override("selected_focus", selected_style)
	%ChoiceList.add_theme_stylebox_override("hovered", preload("res://scripts/ui/visual_tokens.gd").surface(Color("30435888")))
	%ChoiceList.add_theme_stylebox_override("panel", preload("res://scripts/ui/visual_tokens.gd").surface(Color("172638b8")))
	# P0-6 修复:语义顺序是「先完成整备,再开始战斗」;视觉权重应该让
	# CompleteAction(确认)成为玩家视线第一焦点,StartAction 降为 secondary,
	# 直到整备确认后再"激活"。这样能避免玩家直接跳过整备点开始。
	MainlineTheme.apply_primary(%CompleteAction)
	# 「放弃主线」是破坏性操作(会清空进度):从主流程右侧挪到「返回章节」旁边并降为次要按钮,
	# 不与「完成整备 → 开始战斗」并排,降低误触;真正的防线是控制器里的确认弹窗。
	var action_bar := $Layout/ActionSafe/ActionBar as HBoxContainer
	if action_bar != null:
		action_bar.move_child(%AbandonAction, %BackAction.get_index() + 1)
	MainlineTheme.apply_secondary(%AbandonAction)
	MainlineTheme.apply_secondary(%StartAction)
	# 未确认整备前 StartAction 视觉降一档(disabled 态),让完成整备的引导语义生效。
	if not _prepare_confirmed:
		%StartAction.disabled = true
	MainlineTheme.apply_paper_text(_content_title, true)
	MainlineTheme.apply_paper_text(_content_body)
	MainlineTheme.apply_paper_text(%ContentKicker)
	MainlineTheme.apply_paper_text(%ChoiceHint)
	# P1-1 / P1-2:响应式字号补偿,在 _apply_theme 末尾批处理 mainline 区
	# 所有 Label / Button / RichTextLabel,小屏/宽屏各 +1。
	MainlineTheme.adjust_font_sizes_for_viewport(
		[%BackAction, %RefreshAction, %CompleteAction, %StartAction, %AbandonAction,
		 %CouncilTitle, _content_title, _content_body, %ContentKicker]
	)
	MainlineTheme.apply_paper_text(%InsightTitle, true)
	MainlineTheme.apply_paper_text(%InsightBody)
	%ContentKicker.add_theme_color_override("font_color", MainlineTheme.C_PARCHMENT_DIM)
	_mission_title.add_theme_color_override("font_color", MainlineTheme.C_GOLD_BRIGHT)
	%MissionChecklist.add_theme_color_override("font_color", MainlineTheme.C_GOLD_BRIGHT)
	MainlineTheme.apply_section_title(_mission_title)
	_apply_premium_surfaces()

func _apply_premium_surfaces() -> void:
	var visual = preload("res://scripts/ui/visual_tokens.gd")
	add_theme_stylebox_override("panel", visual.surface(Color("101b2b18"), Color.TRANSPARENT, 24))
	for panel in [%ContentPanel, %HeroPortraitFrame, %RosterPanel]:
		panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	%ContentInsightPanel.add_theme_stylebox_override("panel", visual.surface(Color("172638d9"), visual.GOLD, 24))
	for label in [_content_title, _content_body, %ContentKicker, %ChoiceHint, %InsightTitle, %InsightBody]:
		label.add_theme_color_override("font_color", visual.TEXT)
