extends SceneTree
## menu_audit_2026_12_07.gd — 临时工具：一次性截取全部菜单页面，用于视觉审查。
## 页面覆盖：标题首页、设置三分类、大厅四子页、存档、进行中、主线档案、整备五个页签、地图编辑器。
## 无后端时注入样例数据，截图只支持视觉与布局评审，不代表真实数据链路通过。
## 用法：godot --path godot-client --rendering-method gl_compatibility --resolution 1280x720 --script res://tools/menu_audit_2026_12_07.gd

var _dir := ""
var _shot_count := 0
var _failures: Array = []


func _initialize() -> void:
	call_deferred("run")
	create_timer(300).timeout.connect(func(): push_error("[menu-audit] timeout"); quit(1))


func run() -> void:
	_dir = OS.get_environment("BB_MENU_AUDIT_DIR")
	if _dir.is_empty():
		_dir = ProjectSettings.globalize_path("res://screenshots/menu_audit")
	DirAccess.make_dir_recursive_absolute(_dir)
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(10)

	await _audit_menu(main)
	await _audit_settings(main)
	await _audit_lobby(main)
	await _audit_saves(main)
	await _audit_in_progress(main)
	await _audit_mainline(main)
	await _audit_prepare(main)
	await _audit_editor(main)
	await _audit_hud_restore(main)

	print("MENU_AUDIT_RESULT=" + JSON.stringify({"shots": _shot_count, "failures": _failures}))
	quit(0 if _failures.is_empty() else 1)


func _audit_menu(main: Node) -> void:
	main._show_view("menu")
	await _frames(8)
	await _shot("01_menu_title")
	# 真验证:右下角辅助按钮必须有底衬,且底衬完整盖住整行按钮。
	var menu := main.get_node("Menu") as Control
	var plate := menu.get_node_or_null("TitleToolsPlate") as Control
	var tools := menu.get_node_or_null("TitleTools") as Control
	if plate == null or tools == null:
		_failures.append("title: TitleToolsPlate / TitleTools 缺失")
		return
	if not plate.is_visible_in_tree():
		_failures.append("title: 辅助按钮底衬不可见")
	elif not plate.get_rect().encloses(tools.get_rect()):
		_failures.append("title: 底衬 %s 没有完整盖住按钮行 %s" % [str(plate.get_rect()), str(tools.get_rect())])


func _audit_settings(main: Node) -> void:
	if not main.has_method("_show_settings_panel"):
		_failures.append("settings: _show_settings_panel 缺失")
		return
	main._show_settings_panel()
	await _frames(5)
	var panel: Control = main.settings_panel
	if panel == null or not is_instance_valid(panel):
		_failures.append("settings: settings_panel 为空")
		return
	# 真验证:面板必须真的显示出来,且战斗专用 HUD 元素必须已收起。
	if not panel.visible:
		_failures.append("settings: 打开后 settings_panel.visible=false(主菜单点设置会没反应)")
	if not panel.is_visible_in_tree():
		_failures.append("settings: 打开后 settings_panel 不在可见树内(被父层隐藏)")
	var hud: Node = main.hud_layer
	if hud == null or not is_instance_valid(hud):
		_failures.append("settings: hud_layer 为空")
	else:
		for node_name in ["TopLeft", "TopRight", "BottomLeft", "BottomRight", "InfoPanel", "WarReportPanel", "ActionBubble"]:
			var node := hud.get_node_or_null(node_name) as CanvasItem
			if node != null and node.visible:
				_failures.append("settings: 战斗元素 %s 仍然可见" % node_name)
	var nav := panel.get_node_or_null("CategoryNav")
	# 真验证:面板按内容收紧(高度明显小于旧固定值 630)且仍然居中。
	var panel_rect := panel.get_global_rect()
	var viewport_center := main.get_viewport().get_visible_rect().size * 0.5
	if panel_rect.size.y > 560.0:
		_failures.append("settings: 面板高度 %.1f 没有按内容收紧(旧固定值 630)" % panel_rect.size.y)
	if absf(panel_rect.get_center().y - viewport_center.y) > 2.0:
		_failures.append("settings: 面板没有垂直居中 center=%.1f 视口中心=%.1f" % [panel_rect.get_center().y, viewport_center.y])
	if absf(panel_rect.get_center().x - viewport_center.x) > 2.0:
		_failures.append("settings: 面板没有水平居中 center=%.1f 视口中心=%.1f" % [panel_rect.get_center().x, viewport_center.x])
	for index in [0, 1, 2]:
		if nav != null and nav.get_child_count() > index:
			nav.get_child(index).pressed.emit()
			await _frames(4)
		await _shot("02_settings_cat%d" % index)
	var cancel := panel.get_node_or_null("SettingsList/ButtonRow/CancelBtn")
	if cancel != null:
		cancel.pressed.emit()
	await _frames(3)


# 真验证:菜单打开设置会收起战斗 HUD 元素;回到战斗视图后必须与进入前的基线完全一致。
func _audit_hud_restore(main: Node) -> void:
	var names: Array[String] = ["TopLeft", "TopRight", "BottomLeft", "BottomRight", "InfoPanel", "WarReportPanel", "ActionBubble", "AttackConfirmPanel", "LeftHudWing", "RightHudWing", "TopStatusArt", "HeroPortraitPanel", "CORoster"]
	var hud: Node = main.hud_layer
	if hud == null or not is_instance_valid(hud):
		_failures.append("hud_restore: hud_layer 为空")
		return
	# 1) 战斗视图基线
	main._show_view("game")
	await _frames(6)
	var baseline: Dictionary = {}
	for node_name in names:
		var node := hud.get_node_or_null(node_name) as CanvasItem
		if node != null:
			baseline[node_name] = node.visible
	print("[menu-audit] hud baseline=" + JSON.stringify(baseline))
	# 2) 回菜单并打开设置:基线里可见的战斗元素必须被收起
	main._show_view("menu")
	await _frames(4)
	main._show_settings_panel()
	await _frames(4)
	if not (main.settings_panel as Control).visible:
		_failures.append("hud_restore: 菜单打开设置后 settings_panel 不可见")
	for node_name in baseline.keys():
		var node := hud.get_node_or_null(node_name) as CanvasItem
		if node != null and bool(baseline[node_name]) and node.visible:
			_failures.append("hud_restore: 菜单开设置时战斗元素 %s 仍可见" % node_name)
	# 3) 再回战斗:逐项与基线比对
	main._show_view("game")
	await _frames(6)
	if not hud.visible:
		_failures.append("hud_restore: 战斗视图下 hud_layer.visible=false")
	for node_name in baseline.keys():
		var node := hud.get_node_or_null(node_name) as CanvasItem
		if node != null and node.visible != bool(baseline[node_name]):
			_failures.append("hud_restore: %s 还原后=%s 基线=%s" % [node_name, str(node.visible), str(baseline[node_name])])
	print("[menu-audit] hud after=" + JSON.stringify(_hud_state(hud, names)))
	await _shot("09_hud_restored_in_game")
	main._show_view("menu")
	await _frames(4)


func _hud_state(hud: Node, names: Array[String]) -> Dictionary:
	var state: Dictionary = {}
	for node_name in names:
		var node := hud.get_node_or_null(node_name) as CanvasItem
		if node != null:
			state[node_name] = node.visible
	return state


func _audit_lobby(main: Node) -> void:
	main._show_view("lobby")
	await _frames(6)
	var lobby: Node = main.find_child("Lobby", true, false)
	if lobby == null:
		_failures.append("lobby: 节点缺失")
		return
	await _shot("03_lobby_choose")
	if lobby.has_method("_on_create_card_pressed"):
		lobby.call("_on_create_card_pressed")
		await _frames(6)
		await _shot("03_lobby_create")
	if lobby.has_method("_on_join_card_pressed"):
		lobby.call("_on_join_card_pressed")
		await _frames(6)
		await _shot("03_lobby_join")
	# 房间内视图依赖后端建房；无后端时可能停在原界面，如实截图。
	if lobby.has_method("_show_lobby_choose"):
		lobby.call("_show_lobby_choose")
		await _frames(4)
	if lobby.has_method("_on_create_card_pressed"):
		lobby.call("_on_create_card_pressed")
		await _frames(4)
	var create_btn := lobby.find_child("CreateRoomBtn", true, false)
	if create_btn != null:
		create_btn.pressed.emit()
		await _frames(10)
	await _shot("03_lobby_in_room")


func _audit_saves(main: Node) -> void:
	main.call("_on_saves_pressed")
	await _frames(8)
	var saves: Node = main.find_child("SavesView", true, false)
	if saves == null:
		_failures.append("saves: SavesView 缺失")
		return
	saves.call("_on_saves_response", {
		"manual_slots": [
			{"id": 1, "kind": "manual", "slot_index": 0, "label": "第 3 章 - 手动", "mainline_id": "chapter_01_steel_rebellion", "chapter_index": 2},
			{"id": 2, "kind": "manual", "slot_index": 2, "label": "自由战 #42 - 手动", "mainline_id": "", "chapter_index": 0},
		],
		"auto_slot": {"id": 50, "kind": "auto", "slot_index": 0, "label": "chapter_01_steel_rebellion-结束", "mainline_id": "chapter_01_steel_rebellion", "chapter_index": 3},
		"suspend": {"user_name": "Player", "game_id": 77, "mainline_id": "chapter_01_steel_rebellion", "battle_id": "battle_02", "suspend_point": "manual"},
	}, 200)
	await _frames(6)
	await _shot("04_saves_loaded")
	# 真验证:界面文字不得暴露内部标识符(后端自动存档 label 会带 chapter_xx)。
	var leaks := _collect_texts(saves)
	for token in ["chapter_", "mainline_id", "suspend_point"]:
		var hit := _find_text_with(leaks, token)
		if hit != "":
			_failures.append("saves: 界面文字仍出现内部标识符 %s(原文:%s)" % [token, hit])


func _audit_in_progress(main: Node) -> void:
	main._show_view("in_progress")
	await _frames(6)
	var view: Node = main.find_child("InProgressView", true, false)
	if view == null:
		view = main.get("in_progress_view")
	if view == null:
		_failures.append("in_progress: 视图缺失")
		return
	view.call("_on_saves_response", {
		"manual_slots": [
			{"id": 1, "kind": "manual", "slot_index": 0, "label": "第 3 章 - 手动", "mainline_id": "chapter_01_steel_rebellion", "chapter_index": 2},
		],
		"auto_slot": {},
		"suspend": {"user_name": "Player", "game_id": 77, "mainline_id": "chapter_01_steel_rebellion", "battle_id": "battle_02", "suspend_point": "manual"},
	}, 200)
	await _frames(6)
	await _shot("05_in_progress")
	var ip_leaks := _collect_texts(view)
	for token in ["chapter_", "mainline_id", "suspend_point"]:
		var ip_hit := _find_text_with(ip_leaks, token)
		if ip_hit != "":
			_failures.append("in_progress: 界面文字仍出现内部标识符 %s(原文:%s)" % [token, ip_hit])


# 返回第一条包含 token 的文字(没有则返回空串)。
func _find_text_with(texts: Array[String], token: String) -> String:
	for text in texts:
		if text.contains(token):
			return text
	return ""


# 收集子树内所有「可见」Label / RichTextLabel / Button 的文字,供内部标识符泄漏检查。
# 隐藏的遗留节点(SaveSelectOption 等)不算,它们玩家看不到。
func _collect_texts(root_node: Node) -> Array[String]:
	var out: Array[String] = []
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is CanvasItem and not (node as CanvasItem).is_visible_in_tree():
			continue
		if node is RichTextLabel:
			out.append(str((node as RichTextLabel).text))
		elif node is Label:
			out.append(str((node as Label).text))
		elif node is Button:
			out.append(str((node as Button).text))
		for child in node.get_children():
			stack.append(child)
	return out


func _audit_mainline(main: Node) -> void:
	main._show_view("mainline")
	await _frames(6)
	var view: Node = main.get_node_or_null("MainlineView")
	if view == null:
		_failures.append("mainline: MainlineView 缺失")
		return
	var campaign: Node = view.get_node_or_null("CampaignPanel")
	var prepare: Node = view.get_node_or_null("PreparePanel")
	if campaign == null or prepare == null:
		_failures.append("mainline: 面板缺失")
		return
	campaign.visible = true
	prepare.visible = false
	var slots: Array[Dictionary] = [
		{
			"title": "钢铁起义", "summary": "第 1 章 · 继续当前主线进度",
			"chapter": "第 1 章 · 边境风云",
			"progress": "进度: 32% (3/9 战)",
			"heroes_line": "队伍英雄: 云 / 安娜 / 卢克",
			"enemy_preview": "敌人预览: 边境守军 ×4 + 骑士 ×2",
			"next_mission": "下一战: 攻占北隘口",
			"recommend": "推荐等级: Lv.3~5",
			"save_time": "保存: 2026-07-31 22:14",
			"intel": "章节：钢铁起义\n进度：第 1 章\n选择继续以进入战前整备。",
		},
		{},
		{
			"title": "测试章节 2：双场残血战", "summary": "第 2 章 · 继续当前主线进度",
			"chapter": "第 2 章 · 双场残血",
			"progress": "进度: 78% (7/9 战)",
			"heroes_line": "队伍英雄: 云 / 安娜 / 卢克 + 雇佣 2",
			"enemy_preview": "敌人预览: 暗影骑士团 ×6 + 弓手 ×3",
			"next_mission": "下一战: 决战堡垒",
			"recommend": "推荐等级: Lv.7~9",
			"save_time": "保存: 2026-07-31 23:02",
			"intel": "章节：测试章节 2\n进度：第 2 章\n选择继续以进入战前整备。",
		},
	]
	campaign.set_slots(slots)
	campaign.select_slot(0)
	await _frames(6)
	await _shot("06_mainline_slots")
	campaign.select_slot(2)
	await _frames(6)
	await _shot("06_mainline_chapter_detail")


func _audit_prepare(main: Node) -> void:
	var view: Node = main.get_node_or_null("MainlineView")
	var campaign: Node = view.get_node_or_null("CampaignPanel")
	var prepare: Node = view.get_node_or_null("PreparePanel")
	campaign.visible = false
	prepare.visible = true
	for name in ["BackAction", "RefreshAction", "StartAction", "CompleteAction", "AbandonAction"]:
		var btn := prepare.find_child(name, true, false)
		if btn != null:
			btn.visible = name != "RefreshAction"
	var heroes: Array[Dictionary] = [
		{"hero_id": "yun", "name": "云", "level": 3, "hp": "53", "equipment_summary": "橡木法杖"},
		{"hero_id": "anna", "name": "安娜", "level": 2, "hp": "47", "equipment_summary": "守卫圆盾"},
		{"hero_id": "luke", "name": "卢克", "level": 1, "hp": "55", "equipment_summary": "未装备"},
	]
	prepare.set_heroes(heroes)
	prepare.set_mission("钢铁起义 · 战役情报", "当前战役：第 1/9 战\n胜利条件：击败敌军或夺取敌方据点。\n推荐：先确认英雄装备与可部署部队。\n奖励：完成战斗后获得金币与成长经验。\n可部署部队：4")
	var pages := [
		{"tab": "heroes", "title": "云 · 术士", "body": "等级 3 · 经验 45\n生命 53  攻击 20  防御 11\n速度 14  魔攻 29  魔防 13\n技能：奥术爆裂", "kind": "", "entries": []},
		{"tab": "equipment", "title": "装备整备 · 云", "body": "当前武器：橡木法杖\n当前防具：守卫圆盾\n当前饰品：红宝石戒指", "kind": "equipment", "entries": ["橡木法杖 · 2 件", "守卫圆盾 · 1 件", "红宝石戒指 · 1 件"]},
		{"tab": "troops", "title": "部队编成", "body": "可部署部队：4\n已编成：剑士 ×2、弓箭手 ×1、治疗师 ×1", "kind": "troops", "entries": ["剑士 · 2", "弓箭手 · 1", "治疗师 · 1"]},
		{"tab": "mercenary", "title": "佣兵配置", "body": "可用点数：6\n已分配：剑士强化 ×2", "kind": "mercenary", "entries": ["剑士 · 3 点", "弓箭手 · 3 点"]},
		{"tab": "shop", "title": "战前商店", "body": "持有金币：1200\n选中：橡木法杖 · 180 金", "kind": "shop", "entries": ["橡木法杖 · 180 金", "守卫圆盾 · 220 金", "红宝石戒指 · 300 金"]},
	]
	for page in pages:
		prepare.set_active_tab(page.tab)
		prepare.set_choices(page.kind, page.entries, 0, "选择仓库物品，再使用「整备操作」确认装备。" if page.kind != "" else "")
		prepare.show_content(page.title, page.body)
		await _frames(6)
		await _shot("07_prepare_%s" % page.tab)
	await _audit_abandon_confirm(main, prepare)


# 真验证:点「放弃主线」必须先弹确认框(默认焦点在「取消」),点取消后不得真的放弃。
func _audit_abandon_confirm(main: Node, prepare: Node) -> void:
	var abandon := prepare.find_child("AbandonAction", true, false) as Button
	var confirm_dialog: Control = main.get("confirm_dialog")
	if abandon == null or confirm_dialog == null:
		_failures.append("prepare: AbandonAction / confirm_dialog 缺失")
		return
	abandon.pressed.emit()
	await _frames(4)
	if not confirm_dialog.visible:
		_failures.append("prepare: 点「放弃主线」没有弹确认框(会直接清空进度)")
		return
	var title_label: Label = main.get("confirm_title_label")
	var body_label: Label = main.get("confirm_body_label")
	if title_label == null or title_label.text != "放弃主线":
		_failures.append("prepare: 确认框标题不是「放弃主线」")
	if body_label == null or not body_label.text.contains("无法恢复"):
		_failures.append("prepare: 确认框正文没有说明进度无法恢复")
	var no_btn: Button = main.get("confirm_no_btn")
	if no_btn == null or not no_btn.has_focus():
		_failures.append("prepare: 确认框默认焦点不在「取消」")
	var overlay := main.get_node_or_null("ConfirmOverlay") as CanvasItem
	if overlay == null or not overlay.visible:
		_failures.append("prepare: 确认框没有模态压暗层(下层页面仍可点、仍会透字)")
	await _shot("07_prepare_abandon_confirm")
	if no_btn != null:
		no_btn.pressed.emit()
		await _frames(4)
	if confirm_dialog.visible:
		_failures.append("prepare: 点「取消」后确认框没有关闭")
	if overlay != null and overlay.visible:
		_failures.append("prepare: 点「取消」后压暗层没有收起")
	var yes_callback: Callable = main.get("_confirm_yes_callback")
	if yes_callback.is_valid():
		_failures.append("prepare: 取消后确认回调没有清空(存在重复触发风险)")


func _audit_editor(main: Node) -> void:
	# 走真实入口(主菜单「编辑器」按钮 = _show_view + editor_view.open()),
	# 否则下拉框不会被填充,截到的是未初始化状态,不能代表玩家看到的画面。
	main._show_view("editor")
	var editor: Node = main.get("editor_view")
	if editor != null and editor.has_method("open"):
		editor.call("open")
	else:
		_failures.append("editor: editor_view.open 缺失")
		return
	await _frames(10)
	var panel := editor.get_node_or_null("EditorHud/EditorPanel") as Control
	if panel == null:
		_failures.append("editor: EditorPanel 缺失")
		return
	# 真验证:无后端/未返回时,已保存地图下拉必须有占位项,加载与删除必须禁用。
	var map_select := panel.get_node_or_null("EditorMapSelectOption") as OptionButton
	if map_select == null or map_select.item_count < 1:
		_failures.append("editor: 已保存地图下拉没有占位项(玩家会看到空下拉框)")
	var load_btn := panel.get_node_or_null("EditorLoadBtn") as Button
	var delete_btn := panel.get_node_or_null("EditorDeleteBtn") as Button
	if load_btn != null and not load_btn.disabled:
		_failures.append("editor: 没有选中地图时「加载地图」应禁用")
	if delete_btn != null and not delete_btn.disabled:
		_failures.append("editor: 没有选中地图时「删除地图」应禁用")
	for caption in ["CapMap", "CapSaved", "CapMode", "CapSize", "CapFile"]:
		if panel.get_node_or_null(caption) == null:
			_failures.append("editor: 缺少分组标题 %s" % caption)
	await _shot("08_editor")
	_assert_no_overlap(panel, "editor(地形部署)")
	# 逐个模式走真实 item_selected 信号,确认切换后控件仍不重叠、不越出面板。
	var mode_option := panel.get_node_or_null("EditorModeOption") as OptionButton
	if mode_option == null:
		_failures.append("editor: EditorModeOption 缺失")
		return
	for index in [1, 2, 3]:
		mode_option.select(index)
		mode_option.item_selected.emit(index)
		await _frames(4)
		_assert_no_overlap(panel, "editor(模式%d)" % index)
		await _shot("08_editor_mode%d" % index)
	mode_option.select(0)
	mode_option.item_selected.emit(0)
	await _frames(4)


# 真验证:面板内所有可见控件两两不重叠,且不越出面板边界(允许 4px 容差)。
func _assert_no_overlap(panel: Control, tag: String) -> void:
	var nodes: Array[Control] = []
	for child in panel.get_children():
		if child is Control and (child as Control).is_visible_in_tree():
			nodes.append(child)
	var bounds := Rect2(Vector2.ZERO, panel.size).grow(4.0)
	for i in nodes.size():
		var rect_a := nodes[i].get_rect()
		if not bounds.encloses(rect_a):
			_failures.append("%s: %s 越出面板 %s" % [tag, nodes[i].name, str(rect_a)])
		for j in range(i + 1, nodes.size()):
			var rect_b := nodes[j].get_rect()
			var hit := rect_a.intersection(rect_b)
			if hit.size.x > 1.0 and hit.size.y > 1.0:
				_failures.append("%s: %s 与 %s 重叠 %s" % [tag, nodes[i].name, nodes[j].name, str(hit.size)])


func _frames(count: int) -> void:
	for _i in count:
		await process_frame


func _shot(shot_name: String) -> void:
	RenderingServer.force_draw(true)
	await process_frame
	var image := root.get_texture().get_image()
	if image == null:
		_failures.append("%s: 截图为空" % shot_name)
		return
	var path := _dir.path_join(shot_name + ".png")
	if image.save_png(path) == OK:
		_shot_count += 1
		print("[menu-audit] saved %s (%dx%d)" % [shot_name, image.get_width(), image.get_height()])
	else:
		_failures.append("%s: 保存失败" % shot_name)
