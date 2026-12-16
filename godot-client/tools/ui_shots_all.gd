extends Node
## ui_shots_all.gd — 全界面实机截图工具(真实后端 + 真实对局)。
##
## 与既有 mock 版截图工具(menu_audit / ui_review)的区别:
##   1. 不注入假数据 — 列表、房间、主线、整备内容全部来自真实 HTTP/WS 后端。
##   2. 战斗画面来自真实对局(create → join → add-ai → start → WS snapshot)。
##   3. 逐屏断言 + 逐屏诊断 — 每张截图前打印当前视图状态,失败即记入 failures,
##      最终以 SHOTS_RESULT= 输出汇总,退出码非 0 表示有屏没截到。
##
## 用法(需后端在 127.0.0.1:8000):
##   "<godot_console>" --rendering-method gl_compatibility --resolution 1920x1080 \
##       --path godot-client res://tools/ui_shots_all.tscn
##
## 输出:res://.refactor_shots/ui_all/<分辨率>/

const MAIN_SCENE := preload("res://scenes/main.tscn")
const OUT_ROOT := "res://.refactor_shots/ui_all/"
const API_BASE := "http://127.0.0.1:8000"

var _out_dir := ""
var _shot_count := 0
var _failures: Array = []
var _notes: Array = []
var _main: Node = null
var _http_waiting := false
var _http_body: Variant = null
var _http_code := 0
var _game_id := 0
var _player_id := 0
var _shot_user := "截图玩家"
# 座位用户名每次运行必须唯一 — 同一对局内重名会被后端 409 拒绝。
var _seat_user := ""
# 本次运行创建的对局 id,结束时清理,避免污染用户数据库
var _created_games: Array = []
# 本次运行创建的临时地图 id,结束时清理
var _created_maps: Array = []
# 本次运行是否写入了演示存档(结束时需要删掉,否则占用用户的手动槽)
var _demo_slot_written := false


# 近距离测试图:敌我各一个单位贴脸,让真实 forecast 接口能算出战斗预测
func _close_range_map(map_id: String) -> Dictionary:
	var layout: Array = []
	for _y in 15:
		var row := ""
		for _x in 15:
			row += "P"
		layout.append(row)
	return {
		"id": map_id,
		"name": "实机截图近距离测试图",
		"description": "自动化截图使用的近距离测试图",
		"biome": "grass",
		"size": {"width": 15, "height": 15},
		"recommended_players": 2,
		"layout": layout,
		"initial_units": [
			{"x": 6, "y": 7, "type": "swordsman", "color": "red", "level": 1},
			{"x": 7, "y": 7, "type": "swordsman", "color": "blue", "level": 1},
		],
	}


## 建一个真实的"等待中"房间(不加入任何玩家)。
## 用途:让大厅房间列表有确定的多行内容,
## 这样才能截到"选中第 2 行"和"选中第 1 行"两种不同的高亮状态。
## 返回新建房间 id(失败返回 0)。
func _create_waiting_room(room_name: String) -> int:
	var created: Dictionary = await _http("POST", "/games", {
		"name": room_name,
		"map_preset": "balanced_2p_15",
		"map_biome": "grass",
		"win_condition": "rout",
	})
	var raw_body: Variant = created.get("body", {})
	var body: Dictionary = raw_body if raw_body is Dictionary else {}
	var raw_id: Variant = body.get("id", body.get("game_id", 0))
	var gid := 0
	if raw_id != null:
		gid = int(raw_id)
	if gid > 0:
		_created_games.append(gid)
	else:
		_failures.append("lobby: 创建候场房「%s」失败 code=%s body=%s" % [
			room_name, str(created.get("code", 0)), str(body)])
	return gid


# 抓取整棵界面树里每个 Control 的"生效字号",
# 用来客观判断字号设置到底有没有真的作用到界面上(不靠肉眼比对截图)。
func _font_size_snapshot() -> Dictionary:
	var snap: Dictionary = {}
	for node in _main.find_children("*", "Control", true, false):
		var ctrl := node as Control
		if ctrl == null:
			continue
		snap[ctrl.get_instance_id()] = [
			ctrl.get_theme_font_size("font_size"),
			ctrl.get_theme_font_size("normal_font_size"),
		]
	return snap


func _ready() -> void:
	# 走真实后端,不要用户自己的存档配置
	UserSettings.set_value("server.api_base", API_BASE)
	UserSettings.set_value("server.ws_base", "ws://127.0.0.1:8000")
	# 存档域用的固定用户名 —— 后端 /saves 走"严格 profile 查找",
	# profile 不存在就返回 404,所以必须先用同一个名字把 profile 建出来。
	UserSettings.set_value("settings.v1.player_name", _shot_user)
	# 座位用户名每次运行必须唯一 — 同一对局内重名会被后端 409 拒绝。
	_seat_user = "%s%02d%02d" % [_shot_user, Time.get_datetime_dict_from_system().hour, Time.get_datetime_dict_from_system().minute]
	var res := _resolve_resolution()
	_out_dir = OUT_ROOT + "%dx%d/" % [res.x, res.y]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))
	root_window().size = res
	DisplayServer.window_set_size(res)
	print("[ui-shots] output dir = %s" % _out_dir)

	_main = MAIN_SCENE.instantiate()
	add_child(_main)
	# 客户端自身的 main._user_name 必须等于存档域用的固定用户名:
	# 后端 /saves 走严格 profile 查找(profile 不存在就 404),
	# 客户端用另一个名字查就会拿到 "存档读取失败 (HTTP-404)"。
	#
	# 注意:对局座位用另一个名字(_seat_user)。这是必要的 ——
	# 同一局内重名会被后端 409 拒绝;而每局都新建,带时间戳的名字天然唯一。
	# 脚本加入对局走自己的 HTTP 请求,不经客户端,所以两者可以不同。
	_main.set("_user_name", _shot_user)
	# 把 main.gd 的"legacy 自动链"彻底关掉:
	# 该链在 _entry_flow == "free" 时会自动 建房 → 加入 → 加AI → 开局。
	# 脚本自己发的 POST /games 也会被它当成"客户端建房成功"从而抢走对局。
	# 改 _entry_flow 比断开信号更可靠 —— 断连要求 Callable.get_object() 命中,
	# 而 main.gd 那里连的是 lambda,匹配很容易失效。
	_main.set("_entry_flow", "ui_shots")
	await _frames(10)
	_notes.append("客户端玩家名=%s _entry_flow=%s" % [
		str(_main.get("_user_name")), str(_main.get("_entry_flow"))])

	# 真实建 profile(后端在 prepare 类接口里用 _ensure_profile_or_create 自动建),
	# 不先建的话 /saves 会 404,存档页只能截到错误态。
	var seed: Dictionary = await _http("GET", "/mainlines/chapter_01_steel_rebellion/prepare?user_name=%s" % _shot_user.uri_encode(), {})
	_notes.append("profile seed: prepare http=%s" % str(seed.get("code", 0)))

	await _shot_menu()
	await _shot_settings()
	await _shot_help()
	await _shot_connecting()
	await _shot_lobby()
	await _shot_in_progress()
	await _shot_mainline()
	# 存档页放在主线段之后 —— 主线段会先写一条真实存档,
	# 这样存档页截到的是"已用 1/3"的真实状态,而不是三个空槽。
	await _shot_saves()
	await _shot_editor()
	await _shot_battle()

	# 清理本次运行创建的对局与临时地图,避免把测试数据留在用户数据库里
	for gid in _created_games:
		await _http("DELETE", "/games/%d" % int(gid), {})
	for mid in _created_maps:
		await _http("DELETE", "/editor/maps/%s" % str(mid).uri_encode(), {})
	# 演示存档也要删掉,否则会占用用户的 1 号手动槽
	if _demo_slot_written:
		var erased: Dictionary = await _http("POST", "/saves/erase", {
			"user_name": _shot_user, "kind": "manual", "slot_index": 0})
		_notes.append("cleanup: 已删除演示存档 http=%s" % str(erased.get("code", 0)))
	_notes.append("cleanup: 已删除本次创建的对局 %s 与临时地图 %s" % [str(_created_games), str(_created_maps)])

	print("[ui-shots] shots=%d failures=%d" % [_shot_count, _failures.size()])
	for f in _failures:
		print("[ui-shots] FAIL %s" % f)
	for n in _notes:
		print("[ui-shots] NOTE %s" % n)
	print("SHOTS_RESULT=" + JSON.stringify({
		"shots": _shot_count,
		"failures": _failures,
		"notes": _notes,
		"dir": ProjectSettings.globalize_path(_out_dir),
	}))
	get_tree().quit(0 if _failures.is_empty() else 1)


# ============================================================
# 1. 主菜单
# ============================================================
func _shot_menu() -> void:
	_main.call("_show_view", "menu")
	await _frames(8)
	var menu := _main.get_node_or_null("Menu") as Control
	if menu == null or not menu.is_visible_in_tree():
		_failures.append("menu: 主菜单不可见")
		return
	await _shot("01_menu_title")
	# 焦点态样式:把焦点移到「主线战役」按钮。
	# 注意:标题页右侧的菜单项是 MenuComposition 生成的代理按钮
	# (Menu/TitleNavigation/<源按钮名>Entry),旧的 CenterContainer 下的
	# 原按钮已被隐藏,焦点落在它们上没有可见效果。
	var btn := _main.get_node_or_null("Menu/TitleNavigation/MainlineButtonEntry") as Button
	if btn == null:
		btn = _main.get_node_or_null("Menu/CenterContainer/GroupRow/SoloCard/MainlineButton") as Button
	if btn != null:
		btn.grab_focus()
		await _frames(4)
		await _shot("02_menu_mainline_focus")
		btn.release_focus()
	else:
		_failures.append("menu: 找不到「主线战役」按钮,焦点态未截到")
	await _frames(2)


# ============================================================
# 2. 设置面板
# ============================================================
func _shot_settings() -> void:
	_main.call("_show_view", "menu")
	await _frames(4)
	_main.call("_show_settings_panel")
	await _frames(6)
	var panel := _main.get("settings_panel") as Control
	if panel == null or not panel.is_visible_in_tree():
		_failures.append("settings: 设置面板未显示")
		return
	await _shot("03_settings")
	# 设置面板三个分类页(个人资料 / 显示与阅读 / 声音)逐个截
	var nav := panel.get_node_or_null("CategoryNav")
	if nav != null:
		for index in range(nav.get_child_count()):
			var cat_btn := nav.get_child(index) as Button
			if cat_btn == null:
				continue
			cat_btn.pressed.emit()
			await _frames(6)
			await _shot("03_settings_cat%d" % index)
		# 字号与主题控件在「显示与阅读」分类下。
		# 分类切换会把其它分类的行设成 visible=false,
		# 对隐藏控件 emit pressed 不会生效 —— 必须先切回该分类。
		if nav.get_child_count() >= 2:
			(nav.get_child(1) as Button).pressed.emit()
			await _frames(4)
	else:
		_notes.append("settings: 未找到 CategoryNav,分类页未单独截图")
	# 字号开关的真实效果探针。
	# 背景:_apply_font_size() 只改 ThemeDB 全局 default_font_size 并重刷 HUD 主题,
	# 但界面上的 Label/Button/RichTextLabel 几乎都带"显式 font_size 覆盖值",
	# 所以「大/中/小」很可能点不出任何视觉变化。
	# 这里不靠肉眼判断 —— 直接抓整棵界面树每个控件的"生效字号",
	# 对比点击前后到底有几个真的变了,把结论写进 notes。
	var big := _main.get_node_or_null("GameView/HUD/SettingsPanel/SettingsList/FontRow/FontBigBtn") as Button
	if big != null and is_instance_valid(big):
		var before_sizes := _font_size_snapshot()
		big.pressed.emit()
		await _frames(8)
		var stored_fs := int(UserSettings.get_value("settings.v1.font_size", 0))
		var after_sizes := _font_size_snapshot()
		var changed := 0
		for key in after_sizes.keys():
			if before_sizes.has(key) and before_sizes[key] != after_sizes[key]:
				changed += 1
		_notes.append("settings: 点「大字」后持久化字号=%d(16=点击确实生效),全树 %d 个控件里生效字号真正变化的只有 %d 个" % [
			stored_fs, after_sizes.size(), changed])
		# 恢复默认中字号(14),免得后面的截图都带着偏大/偏小字号
		var med := _main.get_node_or_null("GameView/HUD/SettingsPanel/SettingsList/FontRow/FontMedBtn") as Button
		if med != null and is_instance_valid(med):
			med.pressed.emit()
			await _frames(4)
	else:
		_failures.append("settings: 找不到字号「大」按钮")
	# 主题切换后的真实配色(同样必须在「显示与阅读」分类下)。
	# 注意:切主题会重建设置面板控件,必须每次重新取节点,
	# 否则操作的是已被释放的旧引用 —— 画面变了但下拉框文字不跟着变。
	for theme_index in [1, 2]:
		var theme := _main.get_node_or_null("GameView/HUD/SettingsPanel/SettingsList/ThemeRow/ThemeDropdown") as OptionButton
		if theme == null or not is_instance_valid(theme):
			_failures.append("settings: 找不到主题下拉框(第 %d 次切换)" % theme_index)
			continue
		theme.select(theme_index)
		theme.item_selected.emit(theme_index)
		await _frames(10)
		var theme_now := _main.get_node_or_null("GameView/HUD/SettingsPanel/SettingsList/ThemeRow/ThemeDropdown") as OptionButton
		var shown := "-"
		if theme_now != null and is_instance_valid(theme_now):
			shown = theme_now.get_item_text(theme_now.selected)
		_notes.append("settings: 切到第 %d 套主题后下拉框显示=%s" % [theme_index, shown])
		await _shot("05_settings_theme_%s" % ("silver" if theme_index == 1 else "minimal"))
	# 恢复默认主题
	var theme_reset := _main.get_node_or_null("GameView/HUD/SettingsPanel/SettingsList/ThemeRow/ThemeDropdown") as OptionButton
	if theme_reset != null and is_instance_valid(theme_reset):
		theme_reset.select(0)
		theme_reset.item_selected.emit(0)
		await _frames(4)
	var close_btn := _main.get_node_or_null("GameView/HUD/SettingsPanel/CloseBtn") as Button
	if close_btn != null:
		close_btn.pressed.emit()
	await _frames(4)


# ============================================================
# 3. 帮助浮层
# ============================================================
func _shot_help() -> void:
	_main.call("_show_view", "menu")
	await _frames(4)
	_main.call("show_help")
	await _frames(6)
	var help := _main.get("_help_panel") as Control
	if help == null or not help.is_visible_in_tree():
		_failures.append("help: 帮助浮层未显示")
		return
	await _shot("06_help_overlay")
	_main.call("hide_help")
	await _frames(3)


# ============================================================
# 4. 连接中界面
# ============================================================
func _shot_connecting() -> void:
	_main.call("_show_view", "connecting")
	await _frames(6)
	var connecting := _main.get_node_or_null("Connecting") as Control
	if connecting == null or not connecting.is_visible_in_tree():
		_failures.append("connecting: 连接界面不可见")
		return
	await _shot("07_connecting")
	_main.call("_show_view", "menu")
	await _frames(4)


# ============================================================
# 5. 大厅(真实房间列表 / 建房表单 / 加入表单 / 房内)
# ============================================================
func _shot_lobby() -> void:
	_main.call("_on_lobby_pressed")
	await _frames(8)
	var lobby := _main.get_node_or_null("Lobby") as Control
	if lobby == null or not lobby.is_visible_in_tree():
		_failures.append("lobby: 大厅视图不可见")
		return
	await _shot("08_lobby_choose")

	# 加入房间页:左侧是真实房间列表(GET /games 回来的等待中房间),
	# 右侧是加入表单(队伍/角色/加入按钮)。
	#
	# 关键:列表默认就选中了第一行(_on_room_list_response 里 i==0 时赋值),
	# 所以如果只截"选中第一行",会和列表初始态像素完全一样。
	# 这里先建两个真实的等待房(不加入玩家),再选中第二行 ——
	# 高亮标记 ">" 会真的移动,两张图才有差异。
	var filler_a := await _create_waiting_room("实机截图候场房A")
	var filler_b := await _create_waiting_room("实机截图候场房B")
	_notes.append("lobby: 候场房 id=%s / %s" % [str(filler_a), str(filler_b)])

	lobby.call("_on_join_card_pressed")
	await _frames(12)
	await _shot("09_lobby_room_list")

	# 选中房间后的状态(列表行高亮 + 状态栏显示「已选择房间 #N」)
	var rooms: Array = lobby.get("_lobby_rooms") if lobby.get("_lobby_rooms") is Array else []
	if rooms.size() > 1:
		lobby.call("_on_room_selected", 1)
		await _frames(6)
		await _shot("10_lobby_room_selected")
	elif rooms.size() == 1:
		lobby.call("_on_room_selected", 0)
		await _frames(6)
		await _shot("10_lobby_room_selected")
		_notes.append("lobby: 只有一个等待中的房间,「已选房间」与列表初始态相同")
	else:
		_notes.append("lobby: 当前没有等待中的房间,跳过「已选房间」状态截图")

	# 建房表单(真实 presets + 地图预览)
	lobby.call("_show_lobby_choose")
	await _frames(4)
	lobby.call("_on_create_card_pressed")
	await _frames(10)
	await _shot("11_lobby_create_form")

	# 房内视图:走大厅真实的建房路径(_on_create_room_pressed)。
	# 该流程会 join → 加 AI → 开局,所以必须在开局之前抢拍房内视图。
	lobby.call("_show_lobby_choose")
	await _frames(4)
	lobby.call("_on_create_card_pressed")
	await _frames(8)
	var name_input := _main.get_node_or_null("Lobby/LobbyFrame/LobbyDualCol/RightCol/CreateNameInput") as LineEdit
	if name_input != null:
		name_input.text = "实机截图房间"
	# 2 人地图需要补齐 2 个席位:房主占 1 席,另一席必须放 AI,否则
	# 「开启游戏」按钮被门槛拦住,建房流程不会发起。
	if lobby.has_method("_on_lobby_seat_ai_toggled"):
		lobby.call("_on_lobby_seat_ai_toggled", true, 1)
		await _frames(4)
	lobby.call("_on_create_room_pressed")
	# 等房内视图出现(房主已入座、席位卡已渲染)
	var in_room_deadline := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < in_room_deadline:
		if int(_main.get("_player_id")) > 0 and int(_main.get("_game_id")) > 0:
			break
		await get_tree().create_timer(0.15).timeout
	if int(_main.get("_game_id")) <= 0:
		_failures.append("lobby: 真实建房失败")
		return
	_created_games.append(int(_main.get("_game_id")))
	# 立刻抓房内视图,不等自动开局。
	# 注意:不能调 main._show_view("lobby") —— 它会顺带执行
	# lobby_view.show_choose(),把界面重置回"自由对战"二层选择页,
	# 拍到的就不是房内视图了。这里只让大厅自己切到房内。
	await _frames(3)
	if lobby.has_method("_show_lobby_in_room"):
		lobby.call("_show_lobby_in_room")
	await _frames(4)
	await _shot("12_lobby_in_room")

	# 大厅的真实建房流程会在 join → 加 AI → 开局后把视图切到 game。
	# 这个 start 回调是异步的,如果不等它落地就继续截后面的页面,
	# 它会晚到把视图切回 game,导致"进行中页不可见"这类假失败。
	# 这里等它完成(视图变成 game),后面的页面就不会被它覆盖。
	var start_deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < start_deadline:
		if str(_main.get("_current_view")) == "game":
			break
		await get_tree().create_timer(0.2).timeout
	_notes.append("lobby: 房内视图已截,自动开局回调已落地 view=%s" % str(_main.get("_current_view")))

# ============================================================
# 6. 存档页(真实 /saves)
# ============================================================
func _shot_saves() -> void:
	_main.call("_on_saves_pressed")
	await _frames(12)
	var saves := _main.get_node_or_null("SavesView") as Control
	if saves == null or not saves.is_visible_in_tree():
		_failures.append("saves: 存档页不可见")
		return
	await _shot("13_saves")


# ============================================================
# 7. 进行中页(真实 /games)
# ============================================================
func _shot_in_progress() -> void:
	_main.call("_on_in_progress_pressed")
	await _frames(12)
	var view := _main.get_node_or_null("InProgressView") as Control
	# 兜底:如果此刻视图被别的异步回调抢走(例如大厅开局回调),
	# 重新切一次进行中页再判断 —— 避免把"时序竞争"误报成"页面坏了"。
	if view != null and not view.is_visible_in_tree():
		_main.call("_show_view", "in_progress")
		await _frames(8)
	if view == null or not view.is_visible_in_tree():
		_failures.append("in_progress: 进行中页不可见")
		return
	await _shot("14_in_progress")


# ============================================================
# 8. 主线(真实 /mainlines + 真实 /mainlines/{id}/prepare)
# ============================================================
func _shot_mainline() -> void:
	_main.call("_on_mainline_pressed")
	await _frames(12)
	var view := _main.get_node_or_null("MainlineView") as Control
	if view == null or not view.is_visible_in_tree():
		_failures.append("mainline: 主线视图不可见")
		return
	await _shot("15_mainline_entry")

	# 战役档案页的三个存档槽在"没有存档"时显示空槽。
	# 先用真实接口写一条手动存档,让档案页显示真实内容
	# (章节名 / 第几章 / 继续进度),这样截到的是有信息量的真实状态,
	# 存档页的"已用 1/3"计数也会随之变化。
	var slot_saved: Dictionary = await _http("POST", "/saves/save", {
		"user_name": _shot_user,
		"slot_index": 0,
		"mainline_id": "chapter_01_steel_rebellion",
		"chapter_index": 0,
		"label": "实机截图演示存档",
	})
	_notes.append("mainline: 写入演示存档 http=%s" % str(slot_saved.get("code", 0)))
	if int(slot_saved.get("code", 0)) in [200, 201]:
		_demo_slot_written = true
		# 重新打开主线页 —— 槽位数据是 open() 里异步拉的,
		# 直接调 _render_responsive_slot_panel 只会重画旧缓存,仍然是空槽。
		_main.call("_on_mainline_pressed")
		await _frames(20)
		await _shot("16_mainline_campaign_slot")

	# 战前整备:真实 /mainlines/{id}/prepare 响应喂进控制器
	var controller2 := view
	var prep: Dictionary = await _http("GET", "/mainlines/chapter_01_steel_rebellion/prepare?user_name=%s" % _shot_user.uri_encode(), {})
	if int(prep.get("code", 0)) == 200:
		controller2.call("_on_mainline_prepare_response", prep.get("body", {}), 200, "chapter_01_steel_rebellion")
		await _frames(10)
	else:
		_failures.append("mainline: 真实整备接口失败 code=%s" % str(prep.get("code", 0)))
	# 整备页六个页签逐个截
	for tab in ["heroes", "roster", "equipment", "mercenary", "shop", "saves"]:
		if not controller2.has_method("_on_prepare_tab_pressed"):
			_failures.append("mainline: 缺 _on_prepare_tab_pressed")
			break
		controller2.call("_on_prepare_tab_pressed", tab)
		await _frames(8)
		await _shot("17_prepare_%s" % tab)

	# 章节 2~6 的整备界面各截一张(真实 /mainlines/{id}/prepare 响应)。
	# 截「部队」页签:不同章节的可部署部队数量与战数是真实不同的
	# (第 1 章 3 个 / 第 3 章 4 个 / 第 6 章 7 个),
	# 英雄页签各章相同(都是同一批可用英雄),截出来会重复。
	# 第 1 章的整备界面已由 17_prepare_* 覆盖,这里不重复截。
	#
	# 注意:当前 UI 里玩家从战役档案只能进入第 1 章
	# (章节列表 ml_frame 被 _set_mainline_page 永远隐藏,属死代码),
	# 所以这几张是通过直接喂真实 prepare 响应渲染出来的,不是玩家可点的路径。
	var prev_mainline_id := str(_main.get("_selected_mainline_id"))
	for chapter_id in ["chapter_02_border_flame",
			"chapter_03_crown_shadow", "chapter_04_frost_invasion",
			"chapter_05_crown_united", "chapter_06_iron_reckoning"]:
		var cprep: Dictionary = await _http("GET", "/mainlines/%s/prepare?user_name=%s" % [
			chapter_id, _shot_user.uri_encode()], {})
		if int(cprep.get("code", 0)) != 200:
			_failures.append("mainline: 章节 %s 整备接口失败 code=%s" % [
				chapter_id, str(cprep.get("code", 0))])
			continue
		_main.set("_selected_mainline_id", chapter_id)
		controller2.call("_on_mainline_prepare_response", cprep.get("body", {}), 200, chapter_id)
		await _frames(8)
		controller2.call("_on_prepare_tab_pressed", "roster")
		await _frames(8)
		await _shot("30_mainline_chapter_%s_roster" % chapter_id.substr(8, 2))
	_main.set("_selected_mainline_id", prev_mainline_id)


# ============================================================
# 9. 地图编辑器(真实 /editor/maps)
# ============================================================
func _shot_editor() -> void:
	_main.call("_on_editor_pressed")
	await _frames(10)
	var editor := _main.get("editor_view") as Node
	if editor == null:
		_failures.append("editor: editor_view 缺失")
		return
	if editor.has_method("open"):
		editor.call("open")
	await _frames(12)
	var panel := editor.get_node_or_null("EditorHud/EditorPanel") as Control
	if panel == null or not panel.is_visible_in_tree():
		_failures.append("editor: 编辑器面板不可见")
		return
	await _shot("18_editor")
	# 逐个编辑模式(真实控件切换)
	var mode := panel.get_node_or_null("EditorModeOption") as OptionButton
	if mode == null:
		_failures.append("editor: EditorModeOption 缺失")
		return
	for index in [1, 2, 3]:
		mode.select(index)
		mode.item_selected.emit(index)
		await _frames(6)
		await _shot("19_editor_mode%d" % index)
	mode.select(0)
	mode.item_selected.emit(0)
	await _frames(4)


# ============================================================
# 10. 战斗界面(真实对局:create → join → add-ai → start → WS)
# ============================================================
func _shot_battle() -> void:
	# 用真实自定义地图开局:敌我贴脸,这样真实 forecast 接口能给出战斗预测。
	# 地图是真实保存到后端的 custom map,用完即删。
	var map_id := "shot_close_%d" % int(Time.get_unix_time_from_system())
	var map_body := _close_range_map(map_id)
	var map_saved: Dictionary = await _http("POST", "/editor/maps", map_body)
	if int(map_saved.get("code", 0)) < 200 or int(map_saved.get("code", 0)) >= 300:
		_failures.append("battle: 保存近距离测试图失败 code=%s body=%s" % [
			str(map_saved.get("code", 0)), str(map_saved.get("body", {}))])
		return
	_created_maps.append(map_id)
	# 屏蔽大厅对 POST /games 的监听:否则它会把这个对局当成自己建的,
	# 自动 join → 加 AI → 开局,把脚本的对局抢走(实测加入返回 400)。
	var lobby := _main.get_node_or_null("Lobby") as Control
	var created: Dictionary = await _http("POST", "/games", {
		"name": "实机截图对局",
		"map_preset": "custom:%s" % map_id,
		"map_biome": "grass",
		"win_condition": "rout",
	})
	var body: Dictionary = created.get("body", {}) if created.get("body", {}) is Dictionary else {}
	var gid := int(body.get("id", body.get("game_id", 0)))
	if gid <= 0:
		_failures.append("battle: 创建对局失败 code=%s body=%s" % [str(created.get("code", 0)), str(body)])
		return
	_game_id = gid
	_created_games.append(gid)
	var joined: Dictionary = await _http("POST", "/games/%d/join" % gid, {"user_name": _seat_user, "color": "red"})
	var jbody: Dictionary = joined.get("body", {}) if joined.get("body", {}) is Dictionary else {}
	var pid := int(jbody.get("id", jbody.get("player_id", 0)))
	if pid <= 0:
		var p: Variant = jbody.get("player", {})
		if p is Dictionary:
			pid = int(p.get("id", 0))
	if pid <= 0:
		_failures.append("battle: 加入对局失败 body=%s" % str(jbody))
		return
	_player_id = pid
	await _http("POST", "/games/%d/add-ai" % gid, {
		"difficulty": "normal", "agent_kind": "rules", "personality": "balanced",
	})
	await _http("POST", "/games/%d/start" % gid, {})

	_main.set("_game_id", gid)
	_main.set("_player_id", pid)
	GameState.local_player_id = pid
	_main.call("_show_view", "game")
	NetworkClient.connect_to_game(gid, pid)
	NetworkClient.get_game_state(gid, Callable(_main, "_on_state_poll_response"))

	# 等真实 WS snapshot 落地
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline:
		if GameState.tiles.size() > 0 and GameState.players.size() >= 2:
			break
		await get_tree().create_timer(0.25).timeout
	if GameState.tiles.size() == 0:
		_failures.append("battle: 真实 WS 未收到 snapshot")
		return
	_notes.append("battle: 真实对局 #%d,玩家 #%d,单位 %d,瓦片 %d" % [
		gid, pid, _count_units(), GameState.tiles.size()])
	await _frames(12)
	_main.call("_refresh_hud_from_state")
	await _frames(8)
	# 回合旁白会盖住底部信息栏,截图前收起(只影响视觉,不改业务状态)
	DialogManager.hide_dialog()
	await _frames(4)

	# 战斗默认态
	await _shot("20_battle_default")

	# 选中自己的单位 → 单位详情(行动菜单先收起)
	var my_unit := _find_my_unit()
	if my_unit <= 0:
		_failures.append("battle: 找不到己方单位,无法截取选中/行动菜单")
		return
	var board: Node = _main.get("board")
	if board != null and board.has_method("emit_unit_clicked"):
		board.emit_unit_clicked(my_unit)
		await _frames(8)
	DialogManager.hide_dialog()
	await _frames(4)
	_main.call("_hide_action_bubble")
	await _frames(4)
	await _shot("21_battle_unit_selected")

	# 行动菜单(真实单位能力:能不能攻击/技能会真实禁用)
	if board != null and board.has_method("emit_unit_clicked"):
		board.emit_unit_clicked(my_unit)
		await _frames(8)
	DialogManager.hide_dialog()
	await _frames(4)
	var bubble := _main.get_node_or_null("GameView/HUD/ActionBubble") as Control
	if bubble != null and bubble.is_visible_in_tree():
		await _shot("22_battle_action_menu")
	else:
		_failures.append("battle: 行动菜单未出现")

	# 战报浮层
	var war := _main.get_node_or_null("GameView/HUD/WarReportPanel") as Control
	if war != null:
		war.visible = true
		await _frames(6)
		await _shot("23_battle_war_report")
		war.visible = false
		await _frames(2)

	# 开局双方隔得远,直接用真实 move 指令把己方单位推进敌方射程内,
	# 再走真实 attack-confirm + forecast 链路。
	# 注意:后端在 phase != "player"(敌方 AI 回合)时会 403,所以先等自己回合。
	var pair := _find_attack_pair()
	if pair.is_empty():
		await _wait_own_turn()
		pair = await _prepare_attack_pair()
	if pair.is_empty():
		_failures.append("battle: 找不到射程内的敌我单位对,攻击预测未能截图")
	else:
		var attacker: int = int(pair.get("attacker", 0))
		var target: int = int(pair.get("target", 0))
		# forecast 需要"轮到自己"(后端 phase=="player" 才放行,否则 403)
		await _wait_own_turn()
		_main.call("_handle_unit_click", attacker, Vector2.ZERO)
		await _frames(6)
		_main.call("_on_attack_pressed")
		await _frames(6)
		_main.call("_show_attack_confirm", attacker, target)
		var info := _main.get_node_or_null("GameView/HUD/InfoPanel/UnitInfo") as RichTextLabel
		var fdeadline := Time.get_ticks_msec() + 15000
		# 等真实 forecast 结果落地(出现"预计伤害"),而不是停在"正在计算战斗预测…"
		while Time.get_ticks_msec() < fdeadline:
			if info != null and info.text.contains("预计伤害"):
				break
			await get_tree().create_timer(0.2).timeout
		if info == null or not info.text.contains("预计伤害"):
			_notes.append("battle: 战斗预测未在时限内返回,当前文本=%s" % (
				info.text.substr(0, 60) if info != null else "<null>"))
		DialogManager.hide_dialog()
		await _frames(6)
		var confirm := _main.get_node_or_null("GameView/HUD/AttackConfirmPanel") as Control
		if confirm != null and confirm.is_visible_in_tree():
			await _shot("24_battle_attack_forecast")
		else:
			_failures.append("battle: 攻击确认面板未显示")
		_main.call("_hide_attack_confirm")
		await _frames(3)

	# 招募面板(真实金币 + 真实招募项)
	await _shot_recruit()

	# 回合交替过场动画(取代旧横幅/旁白对话框):截动画定格帧
	_main.call("_play_turn_transition", "self", 3, _shot_user, Color(0.75, 0.22, 0.17))
	await get_tree().create_timer(0.55).timeout
	var tt := _main.get_node_or_null("GameView/TurnTransition") as CanvasItem
	if tt == null or not tt.visible:
		_failures.append("battle: 回合过场动画未显示")
	if DialogManager.is_playing():
		_failures.append("battle: 回合切换仍弹出了对话框")
	await _shot("26_battle_turn_banner")
	_main.call("_play_turn_transition", "enemy", 3, "电脑-2", Color(0.25, 0.45, 0.85))
	await get_tree().create_timer(0.55).timeout
	await _shot("26_battle_turn_banner_enemy")
	_main.call("_stop_turn_transition")
	await _frames(2)

	# 暂停菜单
	_main.call("_toggle_pause")
	await _frames(6)
	var pause := _main.get_node_or_null("GameView/HUD/PausePanel") as Control
	if pause != null and pause.is_visible_in_tree():
		await _shot("27_battle_pause")
		_main.call("_hide_pause_panel")
	else:
		_failures.append("battle: 暂停菜单未显示")
	await _frames(3)

	# 教程气泡
	_main.call("show_tutorial")
	await _frames(6)
	var tut := _main.get_node_or_null("GameView/HUD/TutorialBubble") as Control
	if tut != null and tut.is_visible_in_tree():
		await _shot("28_battle_tutorial")
		_main.call("hide_tutorial")
	else:
		_failures.append("battle: 教程气泡未显示")
	await _frames(3)

	# 战斗结算面板
	# 先把上一条回合横幅收掉 —— 它有 3 秒淡出期,会压在结算面板标题后面,
	# 画面上出现两层文字重叠。
	_main.call("_stop_turn_transition")
	# 用真实对局数据,不用硬编码数字 —— 结算页是给用户看战绩的,
	# 写死 kills/deaths 会让截图与实际战局对不上。
	await _wait_own_turn()
	var st_final: Dictionary = await _http("GET", "/games/%d/state" % _game_id, {})
	var real_stats := _real_battle_stats(st_final)
	_main.call("show_battle_result", real_stats.get("winner_name", "截图玩家"),
		real_stats.get("winner_color", "red"), real_stats)
	await _frames(8)
	var result := _main.get_node_or_null("GameView/HUD/BattleResultPanel") as Control
	if result != null and result.is_visible_in_tree():
		await _shot("29_battle_result")
		_main.call("hide_battle_result")
	else:
		_failures.append("battle: 结算面板未显示")


# 从真实对局状态 + 真实战报日志里取结算面板要用的真实统计。
# 拿不到就退回最小集合,但不编造数值 —— 未知项留 0。
func _real_battle_stats(state: Dictionary) -> Dictionary:
	var body: Dictionary = state.get("body", {}) if state.get("body", {}) is Dictionary else {}
	var players: Array = body.get("players", []) if body.get("players", []) is Array else []
	var winner_name := "截图玩家"
	var winner_color := "red"
	var gold := 0
	for p in players:
		if not (p is Dictionary):
			continue
		var p_dict: Dictionary = p
		var p_id: Variant = p_dict.get("id", null)
		if p_id == null or int(p_id) != _player_id:
			continue
		winner_name = str(p_dict.get("user_name", winner_name))
		winner_color = str(p_dict.get("color", winner_color))
		var p_gold: Variant = p_dict.get("gold", null)
		gold = 0 if p_gold == null else int(p_gold)
		break
	# 战绩来自真实战报日志(action_type: kill / attack / death),
	# 不写死数字 —— 写死的数字会让截图与实际战局对不上。
	var kills := 0
	var deaths := 0
	var detail_lines: Array = []
	for entry in GameState.logs:
		if not (entry is Dictionary):
			continue
		var row: Dictionary = entry
		var atype := str(row.get("action_type", ""))
		var desc := str(row.get("description", ""))
		if desc == "":
			continue
		# 注意:player_id 可能是 null(system 日志),直接 int(null) 会报
		# "Nonexistent 'int' constructor",必须先判空。
		var row_pid: Variant = row.get("player_id", null)
		var row_pid_int := -1
		if row_pid != null:
			row_pid_int = int(row_pid)
		if row_pid_int == _player_id:
			if atype == "kill":
				kills += 1
			elif atype == "death":
				deaths += 1
		if detail_lines.size() < 8:
			detail_lines.append(desc)
	var summary: Dictionary = body.get("game", {}) if body.get("game", {}) is Dictionary else {}
	var reason := str(summary.get("win_reason", ""))
	if reason == "" or reason == "null":
		reason = "对局结束"
	return {
		"kills": kills,
		"deaths": deaths,
		"captures": 0,
		"co_peak": 0,
		"turns": int(summary.get("turn_number", 0)),
		"skills": 0,
		"reason": reason,
		"detail_lines": detail_lines,
	}


# 招募面板:用真实玩家的金币与真实招募选项
func _shot_recruit() -> void:
	var gold := 0
	for p in GameState.players:
		if p is Dictionary and int(p.get("id", -1)) == GameState.local_player_id:
			gold = int(p.get("gold", 0))
			break
	_main.call("_show_recruit_at", {"x": 3, "y": 3, "gold": gold})
	await _frames(6)
	var recruit := _main.get_node_or_null("GameView/HUD/RecruitPanel") as Control
	if recruit != null and recruit.is_visible_in_tree():
		await _shot("25_battle_recruit")
		_main.call("_on_recruit_close_pressed")
	else:
		_failures.append("battle: 招募面板未显示")
	await _frames(3)


func _on_lobby_join_response(body: Variant, code: int = 0, slot: Dictionary = {}) -> void:
	if slot.is_empty():
		return
	slot["body"] = body
	slot["code"] = code
	slot["done"] = true


# ============================================================
# 工具
# ============================================================
func _count_units() -> int:
	var n := 0
	for p in GameState.players:
		if p is Dictionary:
			var u: Variant = p.get("units", [])
			if u is Array:
				n += u.size()
	return n


func _find_my_unit() -> int:
	for p in GameState.players:
		if not (p is Dictionary):
			continue
		if int(p.get("id", -1)) != GameState.local_player_id:
			continue
		for raw in p.get("units", []):
			if raw is Dictionary:
				return int(raw.get("id", 0))
	return 0


func _all_units() -> Array:
	var out: Array = []
	for p in GameState.players:
		if not (p is Dictionary):
			continue
		var mine := int(p.get("id", -1)) == GameState.local_player_id
		for raw in p.get("units", []):
			if raw is Dictionary:
				out.append({
					"id": int(raw.get("id", 0)),
					"mine": mine,
					"x": int(raw.get("x", 0)),
					"y": int(raw.get("y", 0)),
					"range": int(raw.get("attack_range", 1)),
				})
	return out


# 找一对"敌方在自己射程内"的真实单位,让攻击预测能走通真实接口
func _find_attack_pair() -> Dictionary:
	var units := _all_units()
	var best := {}
	var best_dist := 999
	for a in units:
		if not bool(a.get("mine", false)):
			continue
		var arange: int = int(a.get("range", 1))
		if arange < 1:
			arange = 1
		for b in units:
			if bool(b.get("mine", false)):
				continue
			var d: int = absi(int(a.get("x", 0)) - int(b.get("x", 0))) + absi(int(a.get("y", 0)) - int(b.get("y", 0)))
			if d <= arange and d < best_dist:
				best_dist = d
				best = {"attacker": int(a.get("id", 0)), "target": int(b.get("id", 0)), "dist": d}
	if best.is_empty():
		return {}
	_notes.append("battle: 攻击对 attacker=%d target=%d 距离=%d" % [
		int(best.get("attacker", 0)), int(best.get("target", 0)), int(best.get("dist", 0))])
	return best


# 等待轮到自己(后端 phase=="player" 才允许操作)
func _wait_own_turn() -> void:
	var turn_deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < turn_deadline:
		var st: Dictionary = await _http("GET", "/games/%d/state" % _game_id, {})
		if int(st.get("code", 0)) == 200:
			var snap: Variant = st.get("body", {})
			if snap is Dictionary:
				var cur: Variant = (snap as Dictionary).get("current_player_id", null)
				if cur != null and int(cur) == _player_id:
					GameState.ingest_snapshot(snap)
					return
		await get_tree().create_timer(1.0).timeout


# 开局双方隔得远,直接用真实 move 指令把己方单位推进敌方射程内,
# 再走真实 attack-confirm + forecast 链路。
func _prepare_attack_pair() -> Dictionary:
	var pair := _find_attack_pair()
	if not pair.is_empty():
		return pair
	# 找距离最近的一对
	var units := _all_units()
	var nearest := {}
	var nearest_dist := 9999
	for a in units:
		if not bool(a.get("mine", false)):
			continue
		for b in units:
			if bool(b.get("mine", false)):
				continue
			var d: int = absi(int(a.get("x", 0)) - int(b.get("x", 0))) + absi(int(a.get("y", 0)) - int(b.get("y", 0)))
			if d < nearest_dist:
				nearest_dist = d
				nearest = {"attacker": int(a.get("id", 0)), "target": int(b.get("id", 0)), "dist": d}
	if nearest.is_empty():
		return {}
	_notes.append("battle: 初始敌我最近距离 %d,通过真实 move 推进" % int(nearest.get("dist", 0)))
	# 让己方攻击者向敌方方向走一步(真实 move 接口,后端会校验可走性)
	var atk := _unit_by_id(int(nearest.get("attacker", 0)))
	var tgt := _unit_by_id(int(nearest.get("target", 0)))
	if atk.is_empty() or tgt.is_empty():
		return {}
	var step_x := int(atk.get("x", 0)) + signi(int(tgt.get("x", 0)) - int(atk.get("x", 0)))
	var step_y := int(atk.get("y", 0)) + signi(int(tgt.get("y", 0)) - int(atk.get("y", 0)))
	var mv: Dictionary = await _http("POST", "/games/%d/move" % _game_id, {
		"player_id": _player_id,
		"unit_id": int(atk.get("id", 0)),
		"to_x": step_x,
		"to_y": step_y,
	})
	_notes.append("battle: 真实 move → (%d,%d) http=%s" % [step_x, step_y, str(mv.get("code", 0))])
	# 拉一次最新状态再找射程对
	var st: Dictionary = await _http("GET", "/games/%d/state" % _game_id, {})
	if int(st.get("code", 0)) == 200:
		GameState.ingest_snapshot(st.get("body", {}))
		await _frames(6)
	return _find_attack_pair()


func _unit_by_id(uid: int) -> Dictionary:
	for u in _all_units():
		if int(u.get("id", 0)) == uid:
			return u
	return {}


func _resolve_resolution() -> Vector2i:
	var res := Vector2i(1920, 1080)
	var args: PackedStringArray = OS.get_cmdline_args()
	for arg in args:
		if arg.begins_with("--resolution"):
			var value := arg.substr("--resolution".length()).lstrip("=")
			if value.contains("x"):
				var parts := value.split("x")
				if parts.size() == 2:
					res = Vector2i(int(parts[0]), int(parts[1]))
	return res


func root_window() -> Window:
	return get_tree().root


# HTTP 辅助:每个请求用独立 slot 收集响应。
# 不能用共享的 _http_waiting/_http_body — NetworkClient 会把请求串行排队,
# 客户端自己的请求(大厅轮询、存档刷新)会先返回,共享状态会让本脚本拿到
# 别的请求的响应(实测会导致建房号与加入号错位)。
#
# 注意:这里必须走 NetworkClient.request —— 后端要求统一鉴权与序列号。
# 但 NetworkClient.request 会广播 api_response 信号,大厅控制器监听到
# "POST /games" 会当成自己建房成功,继而自动 join → 加 AI → 开局,
# 把脚本刚建的等待房抢走(实测表现为加入返回 400 "游戏已开始")。
# 因此脚本自己建/加的对局,必须在广播到达大厅之前就屏蔽掉。
func _http(method: String, path: String, body: Dictionary) -> Dictionary:
	var slot := {"done": false, "body": null, "code": 0}
	NetworkClient.request(method, path, body, Callable(self, "_on_http_response").bind(slot))
	var deadline := Time.get_ticks_msec() + 15000
	while not bool(slot["done"]) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not bool(slot["done"]):
		_failures.append("http timeout: %s %s" % [method, path])
	return {"body": slot["body"], "code": int(slot["code"])}


func _on_http_response(body: Variant, code: int = 0, slot: Dictionary = {}) -> void:
	if slot.is_empty():
		return
	slot["body"] = body
	slot["code"] = code
	slot["done"] = true


func _shot(shot_name: String) -> void:
	# 非战斗界面先清场(收起战斗 HUD 与回合旁白),避免遮挡页面主体
	if str(_main.get("_current_view")) != "game":
		await _clean_non_battle_overlays()
	RenderingServer.force_draw(true)
	await get_tree().process_frame
	await get_tree().process_frame
	var vp := root_window().get_texture()
	if vp == null:
		_failures.append("%s: viewport 纹理为空" % shot_name)
		return
	var img := vp.get_image()
	if img == null:
		_failures.append("%s: 截图为空" % shot_name)
		return
	var path := _out_dir + shot_name + ".png"
	if img.save_png(path) != OK:
		_failures.append("%s: 保存失败" % shot_name)
		return
	_shot_count += 1
	# 诊断:把当前视图/HUD 状态一起打出来,便于核对截图是否串了场景
	var hud := _main.get("hud_layer") as CanvasLayer
	print("[ui-shots] saved %s (%dx%d) view=%s hud=%s" % [
		shot_name, img.get_width(), img.get_height(),
		str(_main.get("_current_view")),
		("visible" if (hud != null and hud.visible) else "hidden"),
	])


func _frames(count: int) -> void:
	for _i in count:
		await get_tree().process_frame


# 非战斗界面清场:收起回合旁白与战斗 HUD 元素。
# 实测缺陷:非战斗视图(mainline / saves / lobby)上仍会显示
# 「回合 1 / 你的阶段 / 战报 / 战术地形」等战斗 HUD,以及回合旁白对话框,
# 会盖住页面主体。截图前统一收起,只影响视觉,不改业务状态。
func _clean_non_battle_overlays() -> void:
	if DialogManager != null:
		DialogManager.hide_dialog()
	var hud := _main.get("hud_layer") as CanvasLayer
	if hud != null and is_instance_valid(hud):
		for node_name in ["LeftHudWing", "RightHudWing", "TopStatusArt", "TopLeft", "TopRight",
				"BottomLeft", "BottomRight", "InfoPanel", "ActionBubble", "AttackConfirmPanel",
				"WarReportPanel", "HeroPortraitPanel", "CORoster"]:
			var node := hud.get_node_or_null(node_name) as CanvasItem
			if node != null:
				node.visible = false
		var landscape := hud.get_node_or_null("LandscapeHUD") as CanvasItem
		if landscape != null:
			landscape.visible = false
	await _frames(2)
