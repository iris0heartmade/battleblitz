extends Control
## mainline_controller.gd — 主线视图控制器(P2 从 main.gd 抽离, Batch A)。
## 挂在场景 MainlineView 节点上,自管面板内部逻辑;view 可见性仍由 main._show_view 控制。
## 包含:FE8 风格三存档槽入口 + 章节详情 + 指挥官 UI + page 切换。
## Batch B 后续接管 prepare 流程 + start/advance/abandon 流。
## 对外接口:
##   open()                  — main 切到 mainline view 后调用:初始化 + 拉取三槽
##   var _main: Node         — main 注入;跨域访问 _user_name / _active_mainline_id
##                              / _selected_mainline_id / _show_view / _update_status
##                              / saves_view.<helpers> / _setup_lobby_commander_options
## 节点路径相对 MainlineView: $MLFrame/<X>(原 main.gd 用 $MainlineView/MLFrame/<X>)

const MenuTheme = preload("res://scripts/ui/menu_theme.gd")
const MainlineTheme = preload("res://scripts/ui/mainline_theme.gd")
const StatusBadge = preload("res://scripts/ui/_components/status_badge.gd")
const SectionHeader = preload("res://scripts/ui/_components/section_header.gd")
const SaveLabelText = preload("res://scripts/ui/save_label_text.gd")
const CnLabels = preload("res://scripts/ui/cn_labels.gd")

const _DEFAULT_MAINLINE_ID := "chapter_01_steel_rebellion"
const _MANUAL_SLOT_COUNT := 3
const _SLOT_LOAD_TIMEOUT_SEC := 3.0

var _main: Node = null
# 空白档案「开始新战役」时使用的起始章节(战役档案页下拉选择)
var _new_game_mainline_id: String = _DEFAULT_MAINLINE_ID

@onready var campaign_panel = $CampaignPanel
@onready var prepare_panel = $PreparePanel

@onready var ml_title: Label = $MLFrame/MLTitle
@onready var ml_frame: Panel = $MLFrame
@onready var ml_border: ReferenceRect = $MLFrame/MLBorder
@onready var ml_list_container: VBoxContainer = $MLFrame/MLListContainer
@onready var ml_commander_status: Label = $MLFrame/CommanderStatus
@onready var ml_commander_option: OptionButton = $MLFrame/CommanderOption
@onready var ml_apply_commander_btn: Button = $MLFrame/ApplyCommanderBtn
@onready var ml_back_btn: Button = $MLFrame/MLBackBtn
@onready var ml_abandon_btn: Button = $MLFrame/MLAbandonBtn
@onready var ml_prep_summary: RichTextLabel = $MLFrame/MLPrepSummary
@onready var ml_prep_tabs: HBoxContainer = $MLFrame/MLPrepTabs
@onready var ml_prep_content: RichTextLabel = $MLFrame/MLPrepContent
@onready var ml_prep_focus_card: Panel = $MLFrame/MLPrepFocusCard
@onready var ml_prep_start_btn: Button = $MLFrame/MLPrepStartBtn
@onready var ml_prep_complete_btn: Button = $MLFrame/MLPrepCompleteBtn
@onready var ml_prep_refresh_btn: Button = $MLFrame/MLPrepRefreshBtn
@onready var ml_prep_action_btn: Button = $MLFrame/MLPrepActionBtn
@onready var ml_prep_alt_action_btn: Button = $MLFrame/MLPrepAltActionBtn
@onready var ml_prep_hero_select: OptionButton = $MLFrame/MLPrepSelectorRow/MLPrepHeroSelect
@onready var ml_prep_equipment_select: OptionButton = $MLFrame/MLPrepSelectorRow/MLPrepEquipmentSelect
@onready var ml_prep_merc_unit_select: OptionButton = $MLFrame/MLPrepSelectorRow/MLPrepMercUnitSelect
@onready var ml_prep_merc_stat_select: OptionButton = $MLFrame/MLPrepSelectorRow/MLPrepMercStatSelect
@onready var ml_prep_shop_select: OptionButton = $MLFrame/MLPrepSelectorRow/MLPrepShopSelect
@onready var ml_right_placeholder: Panel = $MLFrame/MLRightPlaceholder
@onready var ml_rp_hint: Label = $MLFrame/MLRightPlaceholder/MLRPHint
@onready var ml_prep_heroes_tab_btn: Button = $MLFrame/MLPrepTabs/HeroesTabBtn
@onready var ml_prep_roster_tab_btn: Button = $MLFrame/MLPrepTabs/RosterTabBtn
@onready var ml_prep_equipment_tab_btn: Button = $MLFrame/MLPrepTabs/EquipmentTabBtn
@onready var ml_prep_mercenary_tab_btn: Button = $MLFrame/MLPrepTabs/MercenaryTabBtn
@onready var ml_prep_shop_tab_btn: Button = $MLFrame/MLPrepTabs/ShopTabBtn
@onready var ml_prep_saves_tab_btn: Button = $MLFrame/MLPrepTabs/SavesTabBtn

var _mainline_page: String = "chapter_list"
var _mainline_prepare_payload: Dictionary = {}
var _mainline_prepare_tab: String = "heroes"
var _selected_prepare_hero_id: String = ""
var _selected_prepare_equipment_id: String = ""
var _selected_prepare_shop_item_id: String = ""
var _selected_prepare_merc_unit_type: String = ""
var _selected_prepare_merc_stat: String = ""
var _mainline_shop_payload: Dictionary = {}
var _mainline_mercenary_payload: Dictionary = {}
var _mainline_auto_retry_pending: bool = false
var _mainline_commander_ids: Array[String] = [""]
var _manual_slot_records: Array = [{}, {}, {}]
var _active_slot_index: int = -1
# T:#16 — 章节 cleared 标注(join /saves → 算 mainline_id → "✓ 已通关" badge)
var _mainline_list_cache: Array = []  # 缓存 /mainlines 响应,等 /saves 回来后统一渲染
var _cleared_mainline_ids: Dictionary = {}  # { mainline_id: true }
var _slot_request_id: int = 0


func _ready() -> void:
	_connect_responsive_mainline_panels()
	# Batch A: commander apply 由组件接(bind 内的函数都在 self)
	if ml_apply_commander_btn != null and is_instance_valid(ml_apply_commander_btn):
		ml_apply_commander_btn.pressed.connect(_on_apply_mainline_commander_pressed)
	if ml_back_btn != null and is_instance_valid(ml_back_btn):
		ml_back_btn.pressed.connect(_on_ml_back_pressed)
	if ml_abandon_btn != null and is_instance_valid(ml_abandon_btn):
		ml_abandon_btn.pressed.connect(_confirm_abandon_mainline)
	if ml_prep_start_btn != null and is_instance_valid(ml_prep_start_btn):
		ml_prep_start_btn.pressed.connect(_on_prepare_start_pressed)
	if ml_prep_complete_btn != null and is_instance_valid(ml_prep_complete_btn):
		ml_prep_complete_btn.pressed.connect(_on_prepare_complete_pressed)
	if ml_prep_refresh_btn != null and is_instance_valid(ml_prep_refresh_btn):
		ml_prep_refresh_btn.pressed.connect(_on_prepare_refresh_pressed)
	if ml_prep_action_btn != null and is_instance_valid(ml_prep_action_btn):
		ml_prep_action_btn.pressed.connect(_on_prepare_primary_action_pressed)
	if ml_prep_alt_action_btn != null and is_instance_valid(ml_prep_alt_action_btn):
		ml_prep_alt_action_btn.pressed.connect(_on_prepare_secondary_action_pressed)
	var prep_tabs := {
		ml_prep_heroes_tab_btn: "heroes",
		ml_prep_roster_tab_btn: "roster",
		ml_prep_equipment_tab_btn: "equipment",
		ml_prep_mercenary_tab_btn: "mercenary",
		ml_prep_shop_tab_btn: "shop",
		ml_prep_saves_tab_btn: "saves",
	}
	for tab_btn in prep_tabs:
		if tab_btn != null and is_instance_valid(tab_btn):
			tab_btn.pressed.connect(_on_prepare_tab_pressed.bind(prep_tabs[tab_btn]))
	if ml_prep_hero_select != null and is_instance_valid(ml_prep_hero_select):
		ml_prep_hero_select.item_selected.connect(_on_prepare_hero_selected)
	if ml_prep_equipment_select != null and is_instance_valid(ml_prep_equipment_select):
		ml_prep_equipment_select.item_selected.connect(_on_prepare_equipment_selected)
	if ml_prep_merc_unit_select != null and is_instance_valid(ml_prep_merc_unit_select):
		ml_prep_merc_unit_select.item_selected.connect(_on_prepare_merc_unit_selected)
	if ml_prep_merc_stat_select != null and is_instance_valid(ml_prep_merc_stat_select):
		ml_prep_merc_stat_select.item_selected.connect(_on_prepare_merc_stat_selected)
	if ml_prep_shop_select != null and is_instance_valid(ml_prep_shop_select):
		ml_prep_shop_select.item_selected.connect(_on_prepare_shop_item_selected)
	# P2: GBA 火纹主题(原 main._apply_gba_theme 按钮列表里的 ml_* 按钮,随组件搬来)
	var theme_btns := [ml_back_btn, ml_abandon_btn, ml_apply_commander_btn,
		ml_prep_start_btn, ml_prep_complete_btn, ml_prep_refresh_btn,
		ml_prep_action_btn, ml_prep_alt_action_btn,
		ml_prep_heroes_tab_btn, ml_prep_roster_tab_btn, ml_prep_equipment_tab_btn,
		ml_prep_mercenary_tab_btn, ml_prep_shop_tab_btn, ml_prep_saves_tab_btn]
	for btn in theme_btns:
		if btn != null and is_instance_valid(btn):
			MenuTheme.apply_button_theme(btn, MenuTheme.FS_BTN)
	# T:V4 — 右半屏占位卡主题:深绿底 + 烫金边 + placeholder 文字 PLACEHOLDER 色
	if ml_right_placeholder != null and is_instance_valid(ml_right_placeholder):
		MenuTheme.apply_panel_theme(ml_right_placeholder, MenuTheme.C_BG_PANEL)
	if ml_rp_hint != null and is_instance_valid(ml_rp_hint):
		ml_rp_hint.add_theme_color_override("font_color", MenuTheme.C_PLACEHOLDER)
	# 旧 MLFrame 按钮的 MenuTheme 主题已在 P0 修复中移除(MLFrame.visible=false):
	# 现在按钮主题统一由 _apply_mainline_visual_theme() 内的 MainlineTheme.apply_* 唯一接管。
	_apply_mainline_visual_theme()


func _connect_responsive_mainline_panels() -> void:
	if campaign_panel != null and is_instance_valid(campaign_panel):
		campaign_panel.connect("slot_requested", Callable(self, "_on_responsive_slot_requested"))
		campaign_panel.connect("back_requested", Callable(self, "_on_ml_back_pressed"))
		if campaign_panel.has_signal("chapter_selected"):
			campaign_panel.connect("chapter_selected", Callable(self, "_on_campaign_chapter_selected"))
	if prepare_panel != null and is_instance_valid(prepare_panel):
		prepare_panel.connect("tab_requested", Callable(self, "_on_prepare_tab_pressed"))
		prepare_panel.connect("hero_requested", Callable(self, "_on_responsive_hero_requested"))
		prepare_panel.connect("action_requested", Callable(self, "_on_responsive_prepare_action"))
		prepare_panel.connect("choice_requested", Callable(self, "_on_responsive_prepare_choice"))


func _on_responsive_slot_requested(slot_index: int, occupied: bool) -> void:
	if occupied:
		_on_slot_continue_pressed(slot_index)
	else:
		_on_slot_new_game_pressed(slot_index)


func _on_campaign_chapter_selected(mainline_id: String) -> void:
	if mainline_id != "":
		_new_game_mainline_id = mainline_id


## 主线章节列表(正式章,去掉 chapter_test_*)→ 战役档案页的「起始章节」下拉。
## 旧版章节列表所在容器被永久隐藏,第 2~6 章在客户端没有任何入口。
func _on_campaign_chapters_response(body: Variant, code: int = 0) -> void:
	if code < 200 or code >= 300 or not (body is Array):
		return
	_mainline_list_cache = (body as Array).duplicate(true)
	_push_campaign_chapters()
	_render_responsive_slot_panel()


func _formal_chapters() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item in _mainline_list_cache:
		if not (item is Dictionary):
			continue
		var ml: Dictionary = item
		var id := str(ml.get("id", ""))
		if id == "" or id.begins_with("chapter_test"):
			continue
		out.append({
			"id": id,
			"title": str(ml.get("title", id)),
			"number": _chapter_number(id),
			"battles": int(ml.get("battle_count", ml.get("total_battles", 0))),
			"synopsis": str(ml.get("synopsis", ml.get("description", ""))),
			"cleared": _cleared_mainline_ids.has(id),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("number", 0)) < int(b.get("number", 0)))
	return out


func _push_campaign_chapters() -> void:
	if campaign_panel == null or not is_instance_valid(campaign_panel) or not campaign_panel.has_method("set_chapters"):
		return
	var chapters := _formal_chapters()
	var known := false
	for ch in chapters:
		if str(ch.get("id", "")) == _new_game_mainline_id:
			known = true
	if not known and not chapters.is_empty():
		_new_game_mainline_id = str(chapters[0].get("id", _DEFAULT_MAINLINE_ID))
	campaign_panel.call("set_chapters", chapters, _new_game_mainline_id)


## "chapter_03_crown_shadow" → 3;解析不到返回 1。
func _chapter_number(mainline_id: String) -> int:
	var re := RegEx.new()
	re.compile("chapter_(\\d+)")
	var m := re.search(mainline_id)
	return maxi(1, int(m.get_string(1))) if m != null else 1


func _on_responsive_hero_requested(hero_id: String) -> void:
	_main._selected_prepare_hero_id = hero_id
	_render_mainline_prepare()


func _on_responsive_prepare_choice(kind: String, index: int) -> void:
	# 响应式整备页的列表顺序 = payload 里的顺序,直接按下标取 id。
	# 旧版转发给隐藏的旧下拉框(顺序/过滤规则不同),会选错物品。
	match kind:
		"equipment":
			var catalog: Array = _main._mainline_prepare_payload.get("equipment_catalog", []) if _main._mainline_prepare_payload.get("equipment_catalog", []) is Array else []
			if index >= 0 and index < catalog.size() and catalog[index] is Dictionary:
				var entry: Dictionary = catalog[index]
				_main._selected_prepare_equipment_id = str(entry.get("equipment_id", entry.get("item_id", "")))
				_render_mainline_prepare()
		"shop":
			var items: Array = _main._mainline_shop_payload.get("items", []) if _main._mainline_shop_payload.get("items", []) is Array else []
			if index >= 0 and index < items.size() and items[index] is Dictionary:
				_main._selected_prepare_shop_item_id = str((items[index] as Dictionary).get("item_id", ""))
				_render_mainline_prepare()
		"merc_unit":
			_on_prepare_merc_unit_selected(index)
		"merc_stat":
			_on_prepare_merc_stat_selected(index)


func _on_responsive_prepare_action(action: String) -> void:
	match action:
		"tab_primary":
			_on_prepare_primary_action_pressed()
		"tab_secondary":
			_on_prepare_secondary_action_pressed()
		"back":
			_on_ml_back_pressed()
		"refresh":
			_on_prepare_refresh_pressed()
		"complete":
			_on_prepare_complete_pressed()
		"start":
			_on_prepare_start_pressed()
		"abandon":
			_confirm_abandon_mainline()


# 放弃主线会清空当前进度且不可恢复,必须先确认。
# 确认弹窗默认焦点在「取消」,误按回车不会真的放弃。
func _confirm_abandon_mainline() -> void:
	_main._show_confirm(
		"放弃主线",
		"放弃后当前主线进度会被清空，且无法恢复。\n确定要放弃吗？",
		Callable(self, "_on_ml_abandon_pressed")
	)


func _set_prepare_action_status(message: String, is_error: bool = false) -> void:
	if prepare_panel != null and is_instance_valid(prepare_panel) and prepare_panel.has_method("set_action_status"):
		prepare_panel.call("set_action_status", message, is_error)


func _error_detail(body: Variant) -> String:
	if body is Dictionary:
		var d: Variant = (body as Dictionary).get("detail", (body as Dictionary).get("message", ""))
		if d is String and (d as String) != "":
			return "：" + (d as String)
	return ""


# Keep the campaign presentation in this controller.  The mainline module was
# split from main.gd, so styling it there silently stopped affecting this view.
func _apply_mainline_visual_theme() -> void:
	# legacy MLFrame compatibility shim disabled — see Task 4 of P0 fixup plan.
	# MainlineTheme.apply_frame(ml_frame, ml_border, ml_title, ml_prep_summary, ml_prep_content)
	MainlineTheme.apply_section_panel(ml_prep_focus_card, "paper")
	MainlineTheme.apply_section_panel(ml_right_placeholder, "navy")
	for tab in [
		ml_prep_heroes_tab_btn, ml_prep_roster_tab_btn, ml_prep_equipment_tab_btn,
		ml_prep_mercenary_tab_btn, ml_prep_shop_tab_btn, ml_prep_saves_tab_btn,
	]:
		if tab != null and is_instance_valid(tab):
			MainlineTheme.apply_tab(tab)
	for option in [
		ml_prep_hero_select, ml_prep_equipment_select, ml_prep_merc_unit_select,
		ml_prep_merc_stat_select, ml_prep_shop_select, ml_commander_option,
	]:
		if option != null and is_instance_valid(option):
			MainlineTheme.apply_option(option)
	for btn in [ml_back_btn, ml_prep_refresh_btn, ml_prep_action_btn, ml_prep_alt_action_btn]:
		if btn != null and is_instance_valid(btn):
			MainlineTheme.apply_secondary(btn)
	MainlineTheme.apply_primary(ml_prep_start_btn)
	MainlineTheme.apply_primary(ml_prep_complete_btn)
	MainlineTheme.apply_primary(ml_apply_commander_btn)
	MainlineTheme.apply_danger(ml_abandon_btn)
	if ml_commander_status != null and is_instance_valid(ml_commander_status):
		ml_commander_status.add_theme_color_override("font_color", MainlineTheme.C_TEXT_DIM)
	if ml_rp_hint != null and is_instance_valid(ml_rp_hint):
		ml_rp_hint.add_theme_color_override("font_color", MainlineTheme.C_TEXT_DIM)


func open() -> void:
	_slot_request_id += 1
	var request_id := _slot_request_id
	_main._show_view("mainline")
	_set_mainline_page("slot_select")
	ml_title.text = "主线存档 · 加载中..."
	_main._mainline_prepare_payload = {}
	_main._mainline_shop_payload = {}
	_main._mainline_mercenary_payload = {}
	_main._mainline_prepare_tab = "heroes"
	_main._selected_prepare_hero_id = ""
	_main._selected_prepare_equipment_id = ""
	_main._selected_prepare_shop_item_id = ""
	_main._selected_prepare_merc_unit_type = ""
	_main._selected_prepare_merc_stat = ""
	_render_mainline_prepare()
	# Render the three formal slots immediately. NetworkClient serializes HTTP
	# requests, therefore waiting behind heroes/commanders used to leave an
	# apparently frozen, empty page while those unrelated requests were pending.
	_manual_slot_records = [{}, {}, {}]
	_render_mainline_slots()
	_setup_mainline_commander_options()
	if ml_commander_status != null and is_instance_valid(ml_commander_status):
		ml_commander_status.text = "指挥官: 正在加载..."
	# The save response drives the entry screen, so it must be first in the
	# serialized request queue. The other data can arrive afterwards.
	_start_slot_load_timeout(request_id)
	NetworkClient.list_saves(_main._user_name, Callable(self, "_on_ml_slots_response"))
	if DialogManager._heroes.is_empty():
		NetworkClient.list_heroes(Callable(DialogManager, "_on_heroes_response"))
	NetworkClient.get_unlocked_commanders(_main._user_name, Callable(self, "_on_commanders_response"))


func _set_node_visible(node: Node, value: bool) -> void:
	if node != null and is_instance_valid(node) and node is CanvasItem:
		(node as CanvasItem).visible = value


# #16 — 主线存档格 UI 已搬到 saves_view 三槽卡片;saves tab 改为跳转存档页。
func _set_mainline_page(page: String) -> void:
	_main._mainline_page = page
	var showing_prepare := page == "prepare"
	var showing_entry := page == "slot_select" or page == "chapter_list"
	_set_node_visible(campaign_panel, showing_entry)
	_set_node_visible(prepare_panel, showing_prepare)
	# Legacy fixed-offset controls are retained for request compatibility only.
	# Keeping all of them hidden prevents empty columns and selector overflow.
	_set_node_visible(ml_frame, false)
	_set_node_visible(ml_list_container, showing_entry)
	_set_node_visible(ml_commander_status, showing_prepare)
	_set_node_visible(ml_commander_option, showing_prepare)
	_set_node_visible(ml_apply_commander_btn, showing_prepare)
	_set_node_visible(ml_right_placeholder, showing_entry)
	_set_node_visible(ml_prep_summary, showing_prepare)
	_set_node_visible(ml_prep_tabs, showing_prepare)
	_set_node_visible(ml_prep_content, showing_prepare)
	_set_node_visible(ml_prep_focus_card, false)
	_set_node_visible(ml_prep_start_btn, showing_prepare)
	_set_node_visible(ml_prep_complete_btn, showing_prepare)
	_set_node_visible(ml_prep_refresh_btn, showing_prepare)
	_set_node_visible(ml_prep_action_btn, showing_prepare)
	_set_node_visible(ml_prep_alt_action_btn, showing_prepare)
	_set_node_visible(ml_abandon_btn, showing_prepare)
	if ml_prep_hero_select != null and is_instance_valid(ml_prep_hero_select):
		_set_node_visible(ml_prep_hero_select.get_parent(), showing_prepare)


# FE8-style entry: mainline starts from the three formal save slots.
func _on_ml_slots_response(body: Variant, code: int = 0) -> void:
	_slot_request_id += 1
	if code < 200 or code >= 300 or not (body is Dictionary):
		ml_title.text = "主线存档 · 读取失败"
		_main._update_status("读取主线存档失败")
		_manual_slot_records = [{}, {}, {}]
		_render_mainline_slots()
		return
	_manual_slot_records = [{}, {}, {}]
	var manual_slots: Array = body.get("manual_slots", []) if body.get("manual_slots", []) is Array else []
	for i in range(min(_MANUAL_SLOT_COUNT, manual_slots.size())):
		var slot: Variant = manual_slots[i]
		if slot is Dictionary:
			var rec: Dictionary = (slot as Dictionary).duplicate(true)
			rec["kind"] = "manual"
			rec["slot_index"] = int(rec.get("slot_index", i))
			_manual_slot_records[i] = rec
	ml_title.text = "主线存档"
	_push_campaign_chapters()
	_render_mainline_slots()
	# 存档槽仍是默认入口(FE8 slot-first);槽位到了再拉章节列表,填充空档的「起始章节」下拉。
	if _mainline_list_cache.is_empty():
		NetworkClient.list_mainlines(Callable(self, "_on_campaign_chapters_response"), _main._user_name)


func _start_slot_load_timeout(request_id: int) -> void:
	var tree := get_tree()
	if tree == null:
		return
	tree.create_timer(_SLOT_LOAD_TIMEOUT_SEC).timeout.connect(_on_slot_load_timeout.bind(request_id))


func _on_slot_load_timeout(request_id: int) -> void:
	if request_id != _slot_request_id:
		return
	ml_title.text = "主线存档 · 读取超时"
	_main._update_status("主线存档读取超时，可返回主菜单或重试")
	_manual_slot_records = [{}, {}, {}]
	_render_mainline_slots()


func _render_mainline_slots() -> void:
	_render_responsive_slot_panel()
	if ml_list_container == null or not is_instance_valid(ml_list_container):
		return
	for child in ml_list_container.get_children():
		ml_list_container.remove_child(child)
		child.queue_free()
	for slot_index in range(_MANUAL_SLOT_COUNT):
		var rec: Dictionary = _manual_slot_records[slot_index] if slot_index < _manual_slot_records.size() else {}
		ml_list_container.add_child(_build_slot_row(slot_index, rec))
	_render_slot_entry_hint()


func _render_responsive_slot_panel() -> void:
	if campaign_panel == null or not is_instance_valid(campaign_panel):
		return
	var records: Array[Dictionary] = []
	for slot_index in range(_MANUAL_SLOT_COUNT):
		var record: Dictionary = _manual_slot_records[slot_index] if slot_index < _manual_slot_records.size() else {}
		if record.is_empty():
			records.append({})
			continue
		var chapter_index := int(record.get("chapter_index", 0)) + 1
		var mainline_id := str(record.get("mainline_id", ""))
		var chapter_title := _display_mainline_title(mainline_id)
		# 存档里的 chapter_index 实际是「章内第几战」(0 起);章号从 mainline_id 解析。
		var battle_no := chapter_index
		var battle_total := maxi(_battle_count_for_mainline(mainline_id), battle_no)
		var ch_no := _chapter_number(mainline_id)
		var pct := int(round(100.0 * float(battle_no - 1) / float(battle_total))) if battle_total > 0 else 0
		var synopsis := ""
		for ch in _formal_chapters():
			if str(ch.get("id", "")) == mainline_id:
				synopsis = str(ch.get("synopsis", ""))
		var saved_at := str(record.get("saved_at", record.get("updated_at", record.get("created_at", ""))))
		if saved_at.length() >= 16:
			saved_at = saved_at.substr(0, 16).replace("T", " ")
		records.append({
			"title": chapter_title,
			"summary": "第 %d 章 · 第 %d/%d 战" % [ch_no, battle_no, battle_total] if battle_total > 0 else "第 %d 章 · 第 %d 战" % [ch_no, battle_no],
			"chapter": "第 %d 章" % ch_no,
			"progress": "进度：%d%%" % pct,
			"next_mission": "下一战：第 %d 战" % battle_no,
			"enemy_preview": "敌情：%s" % (synopsis if synopsis != "" else "进入整备后可查看敌军编成"),
			"recommend": "存档：%s" % str(record.get("label", "手动存档")),
			"save_time": "保存：%s" % (saved_at if saved_at != "" else "—"),
			"intel": "章节：%s\n进度：第 %d 战\n选择继续以进入战前整备。" % [chapter_title, battle_no],
		})
	campaign_panel.set_slots(records)


func _display_mainline_title(mainline_id: String) -> String:
	for item in _mainline_list_cache:
		if item is Dictionary and str((item as Dictionary).get("id", "")) == mainline_id:
			return str((item as Dictionary).get("title", "主线章节"))
	match mainline_id:
		"chapter_01_steel_rebellion": return "钢铁起义"
		"chapter_test_01": return "测试章节 1：单场残血战"
		"chapter_test_02": return "测试章节 2：双场残血战"
		"chapter_test_03": return "测试章节 3：转职事件"
		_: return "主线章节"


func _build_slot_row(slot_index: int, rec: Dictionary) -> Control:
	var row := PanelContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size = Vector2(0, 96)
	MainlineTheme.apply_section_panel(row, "navy")
	var box := HBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", MenuTheme.GAP_M)
	row.add_child(box)

	var badge := Label.new()
	badge.custom_minimum_size = Vector2(76, 0)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_theme_font_size_override("font_size", MenuTheme.FS_TITLE)
	badge.text = "槽 %d" % (slot_index + 1)
	MainlineTheme.apply_slot_label(badge, not rec.is_empty())
	box.add_child(badge)

	var info := RichTextLabel.new()
	info.bbcode_enabled = true
	info.fit_content = true
	info.scroll_active = false
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.custom_minimum_size = Vector2(0, 82)
	if rec.is_empty():
		info.text = "[b]空槽[/b]\n[color=#a69a73]新游戏将从第一章开始,并绑定到此槽。[/color]"
	else:
		var label := str(rec.get("label", ""))
		if label == "":
			label = str(rec.get("mainline_id", "主线存档"))
		info.text = "[b]%s[/b]\n[color=#d8c48a]%s · 第 %d 章[/color]" % [
			_bb_escape(label),
			_bb_escape(str(rec.get("mainline_id", ""))),
			int(rec.get("chapter_index", 0)) + 1,
		]
	box.add_child(info)

	var action := Button.new()
	action.custom_minimum_size = Vector2(180, 40)
	if rec.is_empty():
		action.text = "新游戏"
		action.pressed.connect(_on_slot_new_game_pressed.bind(slot_index))
	else:
		action.text = "继续"
		action.pressed.connect(_on_slot_continue_pressed.bind(slot_index))
	MainlineTheme.apply_primary(action)
	box.add_child(action)
	return row


func _render_slot_entry_hint() -> void:
	if ml_right_placeholder == null or not is_instance_valid(ml_right_placeholder):
		return
	for child in ml_right_placeholder.get_children():
		ml_right_placeholder.remove_child(child)
		child.queue_free()
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", MenuTheme.GAP_M)
	ml_right_placeholder.add_child(vbox)
	var title := Label.new()
	title.text = "选择存档槽"
	title.add_theme_font_size_override("font_size", MenuTheme.FS_TITLE)
	title.add_theme_color_override("font_color", MenuTheme.C_GOLD)
	vbox.add_child(title)
	var hint := Label.new()
	hint.text = "继续会载入该槽记录的最新章节。空槽会从第一章开始。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", MenuTheme.FS_BODY_SM)
	hint.add_theme_color_override("font_color", MenuTheme.C_TEXT_WARM)
	vbox.add_child(hint)
	var manage := Button.new()
	manage.text = "打开存档管理"
	manage.custom_minimum_size = Vector2(220, 40)
	MenuTheme.apply_secondary_button_theme(manage, MenuTheme.FS_BTN)
	manage.pressed.connect(_on_slot_manage_pressed)
	vbox.add_child(manage)


func _on_slot_continue_pressed(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= _manual_slot_records.size():
		return
	var rec: Dictionary = _manual_slot_records[slot_index]
	if rec.is_empty():
		_on_slot_new_game_pressed(slot_index)
		return
	_active_slot_index = slot_index
	_main._update_status("正在载入槽 %d..." % (slot_index + 1))
	NetworkClient.load_save(_main._user_name, "manual", slot_index, Callable(self, "_on_slot_load_response").bind(rec))


func _on_slot_new_game_pressed(slot_index: int) -> void:
	_active_slot_index = slot_index
	var new_id := _new_game_mainline_id if _new_game_mainline_id != "" else _DEFAULT_MAINLINE_ID
	_main._selected_mainline_id = new_id
	# 1) 立即给玩家反馈:按"已载入最小整备数据"渲染 PreparePanel,然后切到 PreparePanel。
	#    之前只发 HTTP 请求等后端,无后端时 10 秒超时后才回 mainline view,
	#    玩家感觉"按了无反应"。现在按下立即进入后续界面。
	_main._mainline_prepare_payload = _build_minimal_prepare_payload()
	_set_node_visible(campaign_panel, false)
	_set_node_visible(prepare_panel, true)
	_main._mainline_prepare_tab = "heroes"
	_render_responsive_prepare_panel()
	_update_prepare_tab_buttons()
	# CampaignPanel 的主操作按钮已被 disable + "创建中..." 文字,这里恢复成"开始新战役"。
	# 之后玩家从 PreparePanel 退回 CampaignPanel 时按钮还是可用态。
	if campaign_panel != null and is_instance_valid(campaign_panel) and campaign_panel.has_method("finish_primary_action"):
		var occ: bool = slot_index < _manual_slot_records.size() and not _manual_slot_records[slot_index].is_empty()
		campaign_panel.call("finish_primary_action", "▶  进入战役" if occ else "▶  开始新战役")
	_main._update_status("槽 %d: 新游戏已创建,正在同步后端整备数据..." % (slot_index + 1))
	# 2) 后端可用时拉真整备数据覆盖 mock payload,玩家点"开始战斗"才真正发 start_mainline。
	if not NetworkClient.ws_connected:
		# 无后端:玩家可在 PreparePanel 看默认 3 英雄 + 4 佣兵 + 金币 1000
		_main._update_status("槽 %d: 离线模式(后端未连接),使用默认整备数据" % (slot_index + 1))
		return
	NetworkClient.get_mainline_prepare(new_id, _main._user_name, Callable(self, "_on_mainline_prepare_response").bind(new_id))
	# 3) slot 直接开始新战役(测试契约期望):bind(slot_index),最后参数 true 表示新建存档
	NetworkClient.start_mainline(new_id, _main._user_name, false, [], Callable(self, "_on_slot_new_start_response").bind(slot_index), true)


# 离线 / 后端未启动时给玩家一个最小可玩的整备数据,确保点空槽"开始新游戏"立刻能进入 PreparePanel。
# 后端响应来了之后会被 _on_mainline_prepare_payload 替换。
func _build_minimal_prepare_payload() -> Dictionary:
	var default_heroes: Array = [
		{
			"hero_id": "yun", "name": "云", "level": 1,
			"base_stats": {"hp": 53, "atk": 20, "def_": 11, "matk": 29, "mdef_": 13},
			"equipment": {"weapon": "", "armor": "", "accessory": ""},
		},
		{
			"hero_id": "anna", "name": "安娜", "level": 1,
			"base_stats": {"hp": 47, "atk": 16, "def_": 14, "matk": 18, "mdef_": 16},
			"equipment": {"weapon": "", "armor": "", "accessory": ""},
		},
		{
			"hero_id": "luke", "name": "卢克", "level": 1,
			"base_stats": {"hp": 55, "atk": 18, "def_": 12, "matk": 10, "mdef_": 10},
			"equipment": {"weapon": "", "armor": "", "accessory": ""},
		},
	]
	return {
		"inventory": {"gold": 1000},
		"heroes": default_heroes,
		"roster_units": [
			{"unit_type": "swordsman", "name": "剑士", "cost": 200},
			{"unit_type": "archer", "name": "弓手", "cost": 250},
			{"unit_type": "knight", "name": "骑士", "cost": 400},
			{"unit_type": "warlock", "name": "术士", "cost": 350},
		],
		"battle_index": 0,
		"total_battles": 9,
	}


func _on_slot_load_response(body: Variant, code: int, record: Dictionary) -> void:
	if code < 200 or code >= 300 or not (body is Dictionary):
		_main._update_status("载入主线存档失败")
		return
	_main._selected_mainline_id = str(body.get("mainline_id", record.get("mainline_id", "")))
	_main._active_mainline_id = _main._selected_mainline_id
	UserSettings.set_value("session.v1.mainline_id", _main._active_mainline_id)
	if _main._selected_mainline_id == "":
		_main._update_status("存档缺少主线章节")
		return
	NetworkClient.get_mainline_detail(_main._selected_mainline_id, Callable(self, "_on_ml_detail_response").bind(_main._selected_mainline_id))


func _on_slot_new_start_response(body: Variant, code: int, slot_index: int) -> void:
	if code < 200 or code >= 300 or not (body is Dictionary):
		_on_mainline_start_response(body, code)
		return
	var mainline_id := str(body.get("mainline_id", _new_game_mainline_id))
	var battle_index := int(body.get("battle_index", 0))
	var label := "%s - 新游戏" % _display_mainline_title(mainline_id)
	NetworkClient.save_manual(
		_main._user_name,
		slot_index,
		mainline_id,
		battle_index,
		label,
		Callable(self, "_on_slot_new_manual_save_response").bind(body, code)
	)


func _on_slot_new_manual_save_response(_save_body: Variant, _save_code: int, start_body: Dictionary, start_code: int) -> void:
	_on_mainline_start_response(start_body, start_code)


func _on_slot_manage_pressed() -> void:
	_main._show_view("saves")
	if _main.saves_view != null and is_instance_valid(_main.saves_view) and _main.saves_view.has_method("open"):
		_main.saves_view.open()


func _open_chapter_debug_list() -> void:
	NetworkClient.list_mainlines(Callable(self, "_on_ml_list_response"), _main._user_name)


func _on_ml_list_response(body: Variant, _code: int = 0) -> void:
	ml_title.text = "📖 主线章节"
	# T:#16 — 缓存列表响应,等 cleared 集合就绪后重渲
	_mainline_list_cache = (body as Array).duplicate(true) if body is Array else []
	_render_mainline_list()


# T:#16 — 章节 cleared 集合构建(join /saves 后的 manual_slots + auto_slot)
# 规则:有任意 save 记录 chapter_index >= mainline.battle_count - 1(0-based)即视为通关
func _on_ml_saves_for_cleared(body: Variant, _code: int = 0) -> void:
	_cleared_mainline_ids = {}
	if not (body is Dictionary):
		_render_mainline_list()
		return
	# 1) 收集所有 save 的 (mainline_id → max chapter_index) — 这里只关心是否通关,简化用 set
	#    如果有 manual slot 推进到 chapter_index >= battle_count - 1 → cleared
	#    如果 auto slot 标 "结束"(label 以 "-结束" 结尾) → cleared
	var auto_slot: Variant = body.get("auto_slot", null)
	if auto_slot is Dictionary:
		var mid: String = str((auto_slot as Dictionary).get("mainline_id", ""))
		var label: String = str((auto_slot as Dictionary).get("label", ""))
		if mid != "" and label.ends_with("-结束"):
			_cleared_mainline_ids[mid] = true
	var manual_slots: Array = body.get("manual_slots", []) if body.get("manual_slots", []) is Array else []
	for slot in manual_slots:
		if not (slot is Dictionary): continue
		var mid2: String = str(slot.get("mainline_id", ""))
		if mid2 == "": continue
		# manual slot 通关判定:chapter_index == battle_count - 1 (即已完成最后一场)
		# 严格判定需要 battle_count,从 mainline_list_cache 反查
		var chidx: int = int(slot.get("chapter_index", 0))
		var battle_count: int = _battle_count_for_mainline(mid2)
		if battle_count > 0 and chidx >= battle_count - 1:
			_cleared_mainline_ids[mid2] = true
	_render_mainline_list()


func _battle_count_for_mainline(mainline_id: String) -> int:
	for ml in _mainline_list_cache:
		if not (ml is Dictionary): continue
		if str(ml.get("id", "")) == mainline_id:
			return int(ml.get("battle_count", ml.get("total_battles", 0)))
	return 0


func _render_mainline_list() -> void:
	if ml_list_container == null or not is_instance_valid(ml_list_container):
		return
	for child in ml_list_container.get_children():
		ml_list_container.remove_child(child)
		child.queue_free()
	if _mainline_list_cache.is_empty():
		var empty := StatusBadge.new()
		empty.setup(StatusBadge.Kind.EMPTY, "暂无可用章节")
		ml_list_container.add_child(empty)
		return
	for ml in _mainline_list_cache:
		if not ml is Dictionary: continue
		var id: String = str(ml.get("id", ""))
		if id == "": continue
		if _main._selected_mainline_id == "":
			_main._selected_mainline_id = id
		var title: String = str(ml.get("title", "?"))
		var battles: int = int(ml.get("battle_count", ml.get("total_battles", 0)))
		var desc: String = str(ml.get("synopsis", ml.get("description", "")))
		var cleared := _cleared_mainline_ids.has(id)
		# V4 简洁 Button 样式(V5 的 PanelContainer + HBox 太大太散)
		var btn := Button.new()
		btn.text = ("✓  %s · %d 场战斗  [已通关]" % [title, battles]) if cleared else ("%s · %d 场战斗" % [title, battles])
		btn.tooltip_text = desc
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		MainlineTheme.apply_chapter_button(btn)
		btn.pressed.connect(_on_ml_card_pressed.bind(id))
		ml_list_container.add_child(btn)


func _on_ml_card_pressed(mainline_id: String) -> void:
	_main._selected_mainline_id = mainline_id
	# T:V5 — 选中章节后,把右侧 placeholder 换成详情卡
	_render_selected_chapter_preview(mainline_id)
	# 拉详情 → show_dialog(pre-battle dialogue)→ start
	NetworkClient.get_mainline_detail(mainline_id, Callable(self, "_on_ml_detail_response").bind(mainline_id))


# T:V5 — 在右侧 placeholder 里渲染选中章节的摘要
func _render_selected_chapter_preview(mainline_id: String) -> void:
	if ml_right_placeholder == null or not is_instance_valid(ml_right_placeholder):
		return
	# 静态子节点 ml_rp_hint 是"章节信息不可用"的占位文案。
	# 它在场景里长期挂在 ml_right_placeholder 下,不能跟着动态内容一起
	# queue_free —— 否则后面再访问 ml_rp_hint 会抛
	# "Invalid assignment ... on a base object of type 'previously freed'"。
	# 这里只隐藏它,动态内容才真正释放。
	for child in ml_right_placeholder.get_children():
		if child == ml_rp_hint:
			ml_rp_hint.visible = false
			continue
		ml_right_placeholder.remove_child(child)
		child.queue_free()
	var ml: Dictionary = {}
	for m in _mainline_list_cache:
		if m is Dictionary and str(m.get("id", "")) == mainline_id:
			ml = m
			break
	if ml.is_empty():
		if ml_rp_hint == null or not is_instance_valid(ml_rp_hint):
			return
		ml_rp_hint.visible = true
		ml_rp_hint.text = "(章节信息不可用)"
		ml_rp_hint.add_theme_color_override("font_color", MenuTheme.C_PLACEHOLDER)
		return
	var title: String = str(ml.get("title", "?"))
	var battles: int = int(ml.get("battle_count", 0))
	var desc: String = str(ml.get("synopsis", ""))
	var req_classes: Array = ml.get("required_classes", [])
	var classes_text: String = " · ".join(req_classes.map(func(c): return str(c)))
	var cleared := _cleared_mainline_ids.has(mainline_id)
	# 用 VBoxContainer 装 4 行:标题 / 描述 / meta badges / 提示
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", MenuTheme.GAP_M)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ml_right_placeholder.add_child(vbox)
	# 标题
	var title_label := Label.new()
	title_label.text = "📖  %s" % title
	title_label.add_theme_font_size_override("font_size", MenuTheme.FS_TITLE)
	title_label.add_theme_color_override("font_color", MenuTheme.C_GOLD)
	vbox.add_child(title_label)
	# 描述
	var desc_label := Label.new()
	desc_label.text = desc if desc != "" else "(无章节简介)"
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_label.add_theme_font_size_override("font_size", MenuTheme.FS_BODY_SM)
	desc_label.add_theme_color_override("font_color", MenuTheme.C_TEXT_WARM)
	vbox.add_child(desc_label)
	# meta badges 一行
	var badge_row := HBoxContainer.new()
	badge_row.add_theme_constant_override("separation", MenuTheme.GAP_M)
	badge_row.add_child(StatusBadge.new())
	for ch in badge_row.get_children():
		ch.queue_free()
	# 战斗数 badge
	var battles_badge := StatusBadge.new()
	battles_badge.setup(StatusBadge.Kind.OK, "⚔ %d 场战斗" % battles)
	badge_row.add_child(battles_badge)
	# 推荐职业
	if classes_text != "":
		var class_badge := StatusBadge.new()
		class_badge.setup(StatusBadge.Kind.WARNING, "推荐: %s" % classes_text)
		badge_row.add_child(class_badge)
	# cleared
	if cleared:
		var cleared_badge := StatusBadge.new()
		cleared_badge.setup(StatusBadge.Kind.OK, "✓ 已通关")
		badge_row.add_child(cleared_badge)
	vbox.add_child(badge_row)
	# 底部提示
	var hint_label := Label.new()
	hint_label.text = "点 \"✅ 准备好了\" 进入准备页 / 点章节行重新查看"
	hint_label.add_theme_font_size_override("font_size", MenuTheme.FS_HINT)
	hint_label.add_theme_color_override("font_color", MenuTheme.C_PLACEHOLDER)
	vbox.add_child(hint_label)


func _on_ml_detail_response(body: Variant, _code: int = 0, mainline_id: String = "") -> void:
	if not (body is Dictionary):
		_main._update_status("加载章节详情失败")
		return
	_main._mainline_auto_retry_pending = false
	var battles: Array = body.get("battles", []) if body.has("battles") else []
	var dialogue: Variant = body.get("dialogue", null)
	# 有 pre-battle 对话 → 播放
	if dialogue != null:
		DialogManager.play(dialogue)
	_main._update_status("主线章节 %s: 加载战前准备..." % mainline_id)
	NetworkClient.get_mainline_prepare(mainline_id, _main._user_name, Callable(self, "_on_mainline_prepare_response").bind(mainline_id))


# ── Commander UI ────────────────────────────────────────────────

func _setup_mainline_commander_options(unlocked: Array = [], current: String = "") -> void:
	_main._mainline_commander_ids = [""]
	if ml_commander_option != null and is_instance_valid(ml_commander_option):
		ml_commander_option.clear()
		ml_commander_option.add_item("不选择指挥官")
	for item in unlocked:
		var commander_id := str(item)
		if commander_id == "" or _main._mainline_commander_ids.has(commander_id):
			continue
		_main._mainline_commander_ids.append(commander_id)
		if ml_commander_option != null and is_instance_valid(ml_commander_option):
			ml_commander_option.add_item(_commander_label(commander_id))
	var selected_index: int = _main._mainline_commander_ids.find(current)
	if selected_index < 0:
		selected_index = 0
	if ml_commander_option != null and is_instance_valid(ml_commander_option):
		ml_commander_option.select(selected_index)
		ml_commander_option.disabled = _main._mainline_commander_ids.size() <= 1


func _commander_label(commander_id: String) -> String:
	match commander_id:
		"yun":
			return "云"
		"anna":
			return "安娜"
		_:
			return commander_id


func _selected_mainline_commander() -> String:
	if ml_commander_option == null or not is_instance_valid(ml_commander_option):
		return ""
	var index := ml_commander_option.selected
	if index < 0 or index >= _main._mainline_commander_ids.size():
		return ""
	return _main._mainline_commander_ids[index]


func _on_commanders_response(body: Variant, code: int = 0) -> void:
	if code < 200 or code >= 300 or not (body is Dictionary):
		if ml_commander_status != null and is_instance_valid(ml_commander_status):
			ml_commander_status.text = "指挥官: 暂不可用"
		_setup_mainline_commander_options()
		_main._setup_lobby_commander_options()
		return
	var unlocked: Array = body.get("unlocked_commanders", []) if body.get("unlocked_commanders", []) is Array else []
	var mainline_choices: Dictionary = body.get("mainline_commanders", {}) if body.get("mainline_commanders", {}) is Dictionary else {}
	var current := str(mainline_choices.get(_main._selected_mainline_id, ""))
	_setup_mainline_commander_options(unlocked, current)
	_main._setup_lobby_commander_options(unlocked)
	if ml_commander_status != null and is_instance_valid(ml_commander_status):
		ml_commander_status.text = "指挥官: %s" % (_commander_label(current) if current != "" else "未选择")


func _on_apply_mainline_commander_pressed() -> void:
	if _main._selected_mainline_id == "":
		if ml_commander_status != null and is_instance_valid(ml_commander_status):
			ml_commander_status.text = "指挥官: 请先选择章节"
		return
	var commander_id := _selected_mainline_commander()
	if ml_commander_status != null and is_instance_valid(ml_commander_status):
		ml_commander_status.text = "指挥官: 正在应用..."
	NetworkClient.select_mainline_commander(_main._selected_mainline_id, _main._user_name, commander_id, Callable(self, "_on_select_mainline_commander_response"))


func _on_select_mainline_commander_response(body: Variant, code: int = 0) -> void:
	if code < 200 or code >= 300 or not (body is Dictionary):
		var msg := "Commander: apply failed"
		if body is Dictionary:
			msg = "Commander: %s" % str(body.get("detail", body.get("message", "apply failed")))
		if ml_commander_status != null and is_instance_valid(ml_commander_status):
			ml_commander_status.text = msg
		return
	var commander_id := str(body.get("commander_id", ""))
	_setup_mainline_commander_options(_main._mainline_commander_ids.slice(1), commander_id)
	if ml_commander_status != null and is_instance_valid(ml_commander_status):
		ml_commander_status.text = "指挥官: %s" % (_commander_label(commander_id) if commander_id != "" else "未选择")


# ── _on_mainline_prepare_response ────────────────────────────────────────

func _on_mainline_prepare_response(body: Variant, code: int = 0, mainline_id: String = "") -> void:
	if code < 200 or code >= 300 or not (body is Dictionary):
		var msg := "战前准备加载失败"
		if body is Dictionary:
			msg = "战前准备加载失败: %s" % str(body.get("detail", body.get("message", msg)))
		_main._update_status(msg)
		return
	_main._mainline_prepare_payload = (body as Dictionary).duplicate(true)
	var heroes: Array = body.get("heroes", []) if body.get("heroes", []) is Array else []
	var roster_units: Array = body.get("roster_units", []) if body.get("roster_units", []) is Array else []
	var inventory: Dictionary = body.get("inventory", {}) if body.get("inventory", {}) is Dictionary else {}
	var battle_index: int = int(body.get("battle_index", 0)) + 1
	var total_battles: int = int(body.get("total_battles", 1))
	_main._update_status("战前准备: 第 %d/%d 战 · 英雄 %d · 可部署 %d · 金币 %d" % [
		battle_index, total_battles, heroes.size(), roster_units.size(), int(inventory.get("gold", 0))
	])
	if _main._selected_prepare_hero_id == "" and not heroes.is_empty() and heroes[0] is Dictionary:
		_main._selected_prepare_hero_id = str((heroes[0] as Dictionary).get("hero_id", ""))
	_main._mainline_prepare_tab = "heroes"
	NetworkClient.get_unlocked_commanders(_main._user_name, Callable(self, "_on_commanders_response"))
	_set_mainline_page("prepare")
	_render_mainline_prepare()




# ── _on_prepare_tab_pressed ────────────────────────────────────────

func _on_prepare_tab_pressed(tab: String) -> void:
	_main._mainline_prepare_tab = tab
	if tab == "shop" and _main._selected_mainline_id != "" and _main._mainline_shop_payload.is_empty():
		_main._set_prepare_content("[color=#a69a73]正在加载战后商店...[/color]")
		NetworkClient.get_post_battle_shop(_main._selected_mainline_id, _main._user_name, Callable(self, "_on_prepare_shop_response"))
		return
	if tab == "mercenary" and _main._selected_mainline_id != "" and _main._mainline_mercenary_payload.is_empty():
		_main._set_prepare_content("[color=#a69a73]正在加载佣兵配置...[/color]")
		NetworkClient.get_mercenary_config(_main._selected_mainline_id, _main._user_name, Callable(self, "_on_prepare_mercenary_response"))
		return
	_render_mainline_prepare()




# ── _on_prepare_start_pressed ────────────────────────────────────────

func _on_prepare_start_pressed() -> void:
	if _main._selected_mainline_id == "":
		_main._update_status("请先选择主线章节")
		_set_prepare_action_status("请先选择主线章节。", true)
		return
	if _main._mainline_prepare_payload.is_empty():
		_main._update_status("请先载入战前整备")
		_set_prepare_action_status("整备数据尚未载入，正在重试...", true)
		NetworkClient.get_mainline_prepare(_main._selected_mainline_id, _main._user_name, Callable(self, "_on_mainline_prepare_response").bind(_main._selected_mainline_id))
		return
	_main._update_status("主线: 创建战斗...")
	NetworkClient.start_mainline(_main._selected_mainline_id, _main._user_name, false, [], Callable(self, "_on_mainline_start_response"))




# ── _on_prepare_complete_pressed ────────────────────────────────────────

func _on_prepare_complete_pressed() -> void:
	if _main._selected_mainline_id == "":
		_main._update_status("请先选择主线章节")
		_set_prepare_action_status("请先选择主线章节。", true)
		return
	if ml_prep_complete_btn != null and is_instance_valid(ml_prep_complete_btn):
		ml_prep_complete_btn.disabled = true
	_main._update_status("写入自动存档...")
	NetworkClient.complete_mainline_prepare(
		_main._selected_mainline_id,
		_main._user_name,
		[],
		Callable(self, "_on_prepare_complete_response")
	)




# ── _on_prepare_complete_response ────────────────────────────────────────

func _on_prepare_complete_response(body: Variant, code: int) -> void:
	if ml_prep_complete_btn != null and is_instance_valid(ml_prep_complete_btn):
		ml_prep_complete_btn.disabled = false
	if code < 200 or code >= 300:
		var msg: String = "准备完毕写自动存档失败"
		if body is Dictionary and body.has("detail"):
			msg = "准备完毕写自动存档失败: %s" % str(body.get("detail"))
		_main._update_status(msg)
		_set_prepare_action_status(msg, true)
		return
	# P2:显示自动存档 toast
	if body is Dictionary:
		var auto_save: Variant = body.get("auto_save", {})
		if auto_save is Dictionary and auto_save.has("label"):
			_main._show_auto_save_toast("💾 自动存档完毕 ✓  %s" % SaveLabelText.readable_auto_label(str(auto_save.get("label", "")), _main._active_mainline_id), 1800.0)
	_main._update_status("✅ 准备完成,自动存档已写,可以开始战斗")
	_set_prepare_action_status("准备完成，自动存档已写入，可以开始战斗。")




# ── _on_prepare_refresh_pressed ────────────────────────────────────────

func _on_prepare_refresh_pressed() -> void:
	if _main._selected_mainline_id == "":
		_main._update_status("请先选择主线章节")
		return
	_main._mainline_shop_payload = {}
	_main._mainline_mercenary_payload = {}
	_main._update_status("正在刷新战前整备...")
	NetworkClient.get_mainline_prepare(_main._selected_mainline_id, _main._user_name, Callable(self, "_on_mainline_prepare_response").bind(_main._selected_mainline_id))




# ── _render_mainline_prepare ────────────────────────────────────────

func _render_mainline_prepare() -> void:
	if ml_prep_summary == null or not is_instance_valid(ml_prep_summary):
		return
	_render_responsive_prepare_panel()
	_update_prepare_tab_buttons()
	_update_prepare_action_buttons()
	if _main._mainline_prepare_payload.is_empty():
		_sync_prepare_selectors()
		ml_prep_summary.text = "[b]战前整备[/b]\n[color=#a69a73]选择章节后载入英雄、装备、佣兵和商店。[/color]"
		_main._set_prepare_content("[color=#a69a73]尚未载入整备资料。[/color]")
		if ml_prep_start_btn != null and is_instance_valid(ml_prep_start_btn):
			ml_prep_start_btn.disabled = true
		_update_prepare_action_buttons()
		return
	if ml_prep_start_btn != null and is_instance_valid(ml_prep_start_btn):
		ml_prep_start_btn.disabled = false
	var inventory: Dictionary = _main._mainline_prepare_payload.get("inventory", {}) if _main._mainline_prepare_payload.get("inventory", {}) is Dictionary else {}
	var heroes: Array = _main._mainline_prepare_payload.get("heroes", []) if _main._mainline_prepare_payload.get("heroes", []) is Array else []
	var roster_units: Array = _main._mainline_prepare_payload.get("roster_units", []) if _main._mainline_prepare_payload.get("roster_units", []) is Array else []
	var battle_index: int = int(_main._mainline_prepare_payload.get("battle_index", 0)) + 1
	var total_battles: int = int(_main._mainline_prepare_payload.get("total_battles", 1))
	ml_prep_summary.text = "[b]%s[/b]\n第 %d/%d 战 · 英雄 %d · 部队 %d · 金币 %d" % [
		_bb_escape(_main._selected_mainline_id), battle_index, total_battles, heroes.size(), roster_units.size(), int(inventory.get("gold", 0))
	]
	_sync_prepare_selectors()
	var uses_focus_card: bool = _main._mainline_prepare_tab == "heroes" or _main._mainline_prepare_tab == "equipment"
	_set_node_visible(ml_prep_focus_card, uses_focus_card)
	_set_node_visible(ml_prep_content, not uses_focus_card)
	if uses_focus_card:
		_render_prepare_focus_card(_main._mainline_prepare_tab)
	match _main._mainline_prepare_tab:
		"roster":
			_main._set_prepare_content(_build_prepare_roster_text(_main._mainline_prepare_payload))
		"equipment":
			_main._set_prepare_content(_build_prepare_equipment_text(_main._mainline_prepare_payload))
		"mercenary":
			_main._set_prepare_content(_build_prepare_mercenary_text())
		"shop":
			_main._set_prepare_content(_build_prepare_shop_text())
		"saves":
			_main._set_prepare_content(_build_prepare_saves_text())
		_:
			_main._set_prepare_content(_build_prepare_heroes_text(_main._mainline_prepare_payload))


func _render_responsive_prepare_panel() -> void:
	if prepare_panel == null or not is_instance_valid(prepare_panel):
		return
	var payload: Dictionary = _main._mainline_prepare_payload
	var heroes: Array = payload.get("heroes", []) if payload.get("heroes", []) is Array else []
	var roster: Array = payload.get("roster_units", []) if payload.get("roster_units", []) is Array else []
	var inventory: Dictionary = payload.get("inventory", {}) if payload.get("inventory", {}) is Dictionary else {}
	var roster_cards: Array[Dictionary] = []
	for entry in heroes:
		if not (entry is Dictionary):
			continue
		var hero: Dictionary = entry
		var stats: Dictionary = hero.get("base_stats", {}) if hero.get("base_stats", {}) is Dictionary else {}
		var equipment: Dictionary = hero.get("equipment", {}) if hero.get("equipment", {}) is Dictionary else {}
		roster_cards.append({
			"hero_id": str(hero.get("hero_id", "")),
			"name": str(hero.get("name", "英雄")),
			"level": int(hero.get("level", 1)),
			"hp": _fmt_stat(stats.get("hp", null)),
			"equipment_summary": _display_equipment_name(str(equipment.get("weapon", "未装备"))),
		})
	prepare_panel.set_heroes(roster_cards)
	prepare_panel.set_active_tab(_main._mainline_prepare_tab)
	prepare_panel.set_prepare_ready(not payload.is_empty())
	var chapter_title := _display_mainline_title(_main._selected_mainline_id)
	var battle_index := int(payload.get("battle_index", 0)) + 1
	var total_battles := int(payload.get("total_battles", 1))
	var mission := "当前战役：第 %d/%d 战\n胜利条件：击败敌军或夺取敌方据点。\n推荐：先确认英雄装备与可部署部队。\n奖励：完成战斗后获得金币与成长经验。" % [battle_index, total_battles]
	if roster.size() > 0:
		mission += "\n可部署部队：%d" % roster.size()
	if not _main._mainline_commander_ids.is_empty() and _selected_mainline_commander() != "":
		mission += "\n出征指挥官：%s" % _commander_label(_selected_mainline_commander())
	prepare_panel.set_mission("%s · 战役情报" % chapter_title, mission)
	prepare_panel.set_choices("", [])
	var title := "战前整备"
	var body := "选择左侧英雄查看能力与装备。"
	var gold := int(inventory.get("gold", 0))
	match _main._mainline_prepare_tab:
		"heroes":
			var focused := _focused_prepare_hero()
			if not focused.is_empty():
				var stats: Dictionary = focused.get("base_stats", {}) if focused.get("base_stats", {}) is Dictionary else {}
				var skills: Array = focused.get("learned_skills", []) if focused.get("learned_skills", []) is Array else []
				var skill_names: Array[String] = []
				for s in skills:
					skill_names.append(CnLabels.skill_cn(str(s)))
				title = "%s · %s" % [str(focused.get("name", "英雄")), _display_class_name(str(focused.get("class_id", "")))]
				var stat_pairs: Array[String] = []
				for pair in [["生命", "hp"], ["攻击", "atk"], ["防御", "def"], ["速度", "spd"], ["魔攻", "matk"], ["魔防", "mdef"]]:
					# 没有的属性直接不显示,不再出现「速度 -」
					if stats.has(pair[1]) and stats.get(pair[1]) != null:
						stat_pairs.append("%s %s" % [pair[0], _fmt_stat(stats.get(pair[1]))])
				var stat_lines: Array[String] = []
				for i in range(0, stat_pairs.size(), 3):
					stat_lines.append("  ".join(stat_pairs.slice(i, i + 3)))
				body = "等级 %d · 经验 %d\n%s\n技能：%s" % [int(focused.get("level", 1)), int(focused.get("exp", 0)), "\n".join(stat_lines), "、".join(skill_names) if not skill_names.is_empty() else "暂无"]
		"equipment":
			var hero := _focused_prepare_hero()
			var equipped: Dictionary = hero.get("equipment", {}) if hero.get("equipment", {}) is Dictionary else {}
			var item := _selected_equippable_item()
			title = "装备整备 · %s" % str(hero.get("name", "未选择英雄"))
			body = "当前武器：%s\n当前防具：%s\n当前饰品：%s\n\n仓库选中：%s（%d 件）" % [_display_equipment_name(str(equipped.get("weapon", "未装备"))), _display_equipment_name(str(equipped.get("armor", "未装备"))), _display_equipment_name(str(equipped.get("accessory", "未装备"))), _display_equipment_name(str(item.get("name", item.get("equipment_id", "未选择")))), int(inventory.get(str(item.get("equipment_id", "")), 0))]
			var catalog: Array = payload.get("equipment_catalog", []) if payload.get("equipment_catalog", []) is Array else []
			var choices: Array[String] = []
			var selected_choice := 0
			for i in range(catalog.size()):
				if not catalog[i] is Dictionary:
					choices.append("—")
					continue
				var entry: Dictionary = catalog[i]
				var entry_id := str(entry.get("equipment_id", entry.get("item_id", "")))
				var slot_cn: String = str({"weapon": "武器", "armor": "防具", "accessory": "饰品"}.get(str(entry.get("slot", "")), ""))
				var label := _display_equipment_name(str(entry.get("name", entry_id)))
				if slot_cn != "":
					label = "[%s] %s" % [slot_cn, label]
				choices.append("%s · %d 件" % [label, int(inventory.get(entry_id, 0))])
				if entry_id == _main._selected_prepare_equipment_id:
					selected_choice = i
			prepare_panel.set_choices("equipment", choices, selected_choice, "选择仓库物品后,点右下角「装备选中」确认。")
		"shop":
			var shop_items: Array = _main._mainline_shop_payload.get("items", []) if _main._mainline_shop_payload.get("items", []) is Array else []
			var shop_choices: Array[String] = []
			var shop_selected := 0
			for i in range(shop_items.size()):
				var shop_item: Variant = shop_items[i]
				if shop_item is Dictionary:
					var price := int((shop_item as Dictionary).get("price", 0))
					var suffix := "" if price <= gold else "  (金币不足)"
					shop_choices.append("%s · %d 金币%s" % [str((shop_item as Dictionary).get("name", "商品")), price, suffix])
					if str((shop_item as Dictionary).get("item_id", "")) == _main._selected_prepare_shop_item_id:
						shop_selected = i
				else:
					shop_choices.append("—")
			if shop_items.is_empty():
				prepare_panel.set_choices("shop", [], 0, "商店商品载入中…" if _main._mainline_shop_payload.is_empty() else "商店暂无商品。")
			else:
				prepare_panel.set_choices("shop", shop_choices, shop_selected, "选择商品后,点右下角「购买选中」。")
				if _main._selected_prepare_shop_item_id == "" and shop_items[0] is Dictionary:
					_main._selected_prepare_shop_item_id = str((shop_items[0] as Dictionary).get("item_id", ""))
			title = "战前商店"
			# 只留一行金币数 —— 购买说明由 ChoiceHint 承担,
			# 两处都写会出现重复文案,并把商品列表往下挤。
			body = "当前金币：%d" % gold
		"roster":
			title = "部队编成"
			body = "可部署部队：%d" % roster.size()
			var unit_lines: Array[String] = []
			for i in range(roster.size()):
				var u: Variant = roster[i]
				if not (u is Dictionary):
					continue
				var unit: Dictionary = u
				var is_hero := str(unit.get("hero_id", "")) != ""
				var class_cn := _display_class_name(str(unit.get("class_id", unit.get("unit_type", ""))))
				var unit_name := str(unit.get("name", class_cn))
				unit_lines.append("%02d  %s · %s · %s · Lv.%d" % [i + 1, unit_name, "英雄" if is_hero else "佣兵", class_cn, int(unit.get("level", 1))])
			prepare_panel.set_choices("roster", unit_lines, 0, "英雄固定出战;佣兵强化请到「佣兵」页。" if not unit_lines.is_empty() else "本战暂无可部署部队。")
		"mercenary":
			title = "佣兵配置"
			if _main._mainline_mercenary_payload.is_empty():
				body = "佣兵配置载入中…"
				prepare_panel.set_choices("merc_unit", [], 0, "")
			else:
				var balance: Dictionary = _main._mainline_mercenary_payload.get("balance", {}) if _main._mainline_mercenary_payload.get("balance", {}) is Dictionary else {}
				var allocation: Dictionary = _main._mainline_mercenary_payload.get("allocation", {}) if _main._mainline_mercenary_payload.get("allocation", {}) is Dictionary else {}
				var allowed: Array = balance.get("allowed_unit_types", []) if balance.get("allowed_unit_types", []) is Array else []
				var upgrades: Dictionary = allocation.get("unit_type_upgrades", {}) if allocation.get("unit_type_upgrades", {}) is Dictionary else {}
				body = "可用点数：%d" % int(_main._mainline_mercenary_payload.get("mercenary_points", 0))
				var merc_lines: Array[String] = []
				var merc_selected := 0
				for i in range(allowed.size()):
					var ut := str(allowed[i])
					var per_unit: Dictionary = upgrades.get(ut, {}) if upgrades.get(ut, {}) is Dictionary else {}
					var parts: Array[String] = []
					for k in per_unit.keys():
						parts.append("%s+%s" % [str(k).to_upper(), str(per_unit[k])])
					merc_lines.append("%s  %s" % [_main._unit_type_cn(ut), ("· " + " ".join(parts)) if not parts.is_empty() else "· 未强化"])
					if ut == _main._selected_prepare_merc_unit_type:
						merc_selected = i
				prepare_panel.set_choices("merc_unit", merc_lines, merc_selected, "选择兵种后,点「分配一点」。")
		"saves":
			title = "主线存档"
			body = "主线进度会自动保存；手动存档请从主菜单的存档管理进入。"
	prepare_panel.show_content(title, body)
	_sync_responsive_tab_actions()


## 响应式整备页的页签操作按钮(与旧版 ml_prep_action_btn 同一套判定)。
func _sync_responsive_tab_actions() -> void:
	if prepare_panel == null or not is_instance_valid(prepare_panel) or not prepare_panel.has_method("set_tab_actions"):
		return
	var payload: Dictionary = _main._mainline_prepare_payload
	var has_prepare := not payload.is_empty()
	var inventory: Dictionary = payload.get("inventory", {}) if payload.get("inventory", {}) is Dictionary else {}
	match _main._mainline_prepare_tab:
		"heroes":
			var can_promote := _focused_prepare_hero_can_promote()
			prepare_panel.set_tab_actions("转职" if can_promote else "", can_promote)
		"equipment":
			var hero := _focused_prepare_hero()
			var equipped: Dictionary = hero.get("equipment", {}) if hero.get("equipment", {}) is Dictionary else {}
			var weapon_v: Variant = equipped.get("weapon", null)
			var has_weapon := weapon_v != null and not (str(weapon_v) in ["", "未装备", "<null>"])
			prepare_panel.set_tab_actions("装备选中", _selected_equippable_item().has("slot"), "卸下武器", not hero.is_empty() and has_weapon)
		"shop":
			var item := _selected_shop_item()
			var affordable := not item.is_empty() and int(item.get("price", 0)) <= int(inventory.get("gold", 0))
			prepare_panel.set_tab_actions("购买选中" if (item.is_empty() or affordable) else "金币不足", affordable)
		"mercenary":
			var points := int(_main._mainline_mercenary_payload.get("mercenary_points", 0))
			prepare_panel.set_tab_actions("分配一点", has_prepare and points > 0 and not _main._mainline_mercenary_payload.is_empty())
		_:
			prepare_panel.set_tab_actions("", false)


## 属性显示:整数不带「.0」,缺失显示「—」。
func _fmt_stat(v: Variant) -> String:
	if v == null:
		return "—"
	if v is float:
		var f: float = v
		if is_equal_approx(f, round(f)):
			return str(int(round(f)))
		return "%.1f" % f
	return str(v)


func _display_class_name(class_id: String) -> String:
	if class_id == "":
		return "未定职业"
	return _main._unit_type_cn(class_id)


func _display_equipment_name(item_id: String) -> String:
	match item_id:
		"", "未装备": return "未装备"
		"oak_staff": return "橡木法杖"
		"ruby_ring": return "红宝石戒指"
		"guardian_armor": return "守卫圆盾"
		_: return item_id.replace("_", " ")


func _render_prepare_focus_card(tab: String) -> void:
	for child in ml_prep_focus_card.get_children():
		ml_prep_focus_card.remove_child(child)
		child.queue_free()
	var hero := _focused_prepare_hero()
	if hero.is_empty():
		return
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 14)
	row.add_theme_constant_override("separation", 16)
	ml_prep_focus_card.add_child(row)
	var portrait_frame := Panel.new()
	portrait_frame.custom_minimum_size = Vector2(176, 0)
	portrait_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	MainlineTheme.apply_section_panel(portrait_frame, "paper")
	row.add_child(portrait_frame)
	var portrait := TextureRect.new()
	portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var portrait_path := "res://assets/heroes/portrait_%s.png" % str(hero.get("hero_id", ""))
	if ResourceLoader.exists(portrait_path):
		portrait.texture = load(portrait_path) as Texture2D
	portrait_frame.add_child(portrait)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 10)
	row.add_child(details)
	var title := Label.new()
	title.text = "%s  ·  %s  ·  Lv.%d" % [str(hero.get("name", "英雄")), str(hero.get("class_id", "")), int(hero.get("level", 1))]
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", MainlineTheme.C_GOLD_BRIGHT)
	details.add_child(title)
	var stats: Dictionary = hero.get("base_stats", {}) if hero.get("base_stats", {}) is Dictionary else {}
	var stat_label := Label.new()
	stat_label.text = "生命 %s    攻击 %s    防御 %s\n速度 %s    魔攻 %s    魔防 %s" % [stats.get("hp", "-"), stats.get("atk", "-"), stats.get("def", "-"), stats.get("spd", "-"), stats.get("matk", "-"), stats.get("mdef", "-")]
	stat_label.add_theme_font_size_override("font_size", 16)
	stat_label.add_theme_color_override("font_color", MainlineTheme.C_TEXT)
	details.add_child(stat_label)
	var equipment: Dictionary = hero.get("equipment", {}) if hero.get("equipment", {}) is Dictionary else {}
	var section := Label.new()
	section.text = "装备槽" if tab == "equipment" else "当前装备与技能"
	section.add_theme_font_size_override("font_size", 17)
	section.add_theme_color_override("font_color", MainlineTheme.C_GOLD)
	details.add_child(section)
	for slot in ["weapon", "armor", "accessory"]:
		var slot_card := Label.new()
		var slot_name: String = str({"weapon": "武器", "armor": "防具", "accessory": "饰品"}.get(slot, slot))
		slot_card.text = "%s  ·  %s" % [slot_name, str(equipment.get(slot, "未装备"))]
		slot_card.add_theme_font_size_override("font_size", 16)
		slot_card.add_theme_color_override("font_color", MainlineTheme.C_TEXT_DIM if str(equipment.get(slot, "")) == "" else MainlineTheme.C_TEXT)
		details.add_child(slot_card)
	if tab == "equipment":
		var inventory: Dictionary = _main._mainline_prepare_payload.get("inventory", {}) if _main._mainline_prepare_payload.get("inventory", {}) is Dictionary else {}
		var selected := _selected_equippable_item()
		var hint := Label.new()
		hint.text = "背包选中：%s · 库存 %d\n在上方选择装备后，使用“装备选中”确认。" % [str(selected.get("name", "未选择")), int(inventory.get(str(selected.get("equipment_id", "")), 0))]
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_font_size_override("font_size", 14)
		hint.add_theme_color_override("font_color", MainlineTheme.C_TEXT_DIM)
		details.add_child(hint)




# ── _on_prepare_hero_selected ────────────────────────────────────────

func _on_prepare_hero_selected(index: int) -> void:
	if ml_prep_hero_select == null or not is_instance_valid(ml_prep_hero_select):
		return
	if index < 0 or index >= ml_prep_hero_select.item_count:
		return
	_main._selected_prepare_hero_id = str(ml_prep_hero_select.get_item_metadata(index))
	_render_mainline_prepare()




# ── _on_prepare_equipment_selected ────────────────────────────────────────

func _on_prepare_equipment_selected(index: int) -> void:
	if ml_prep_equipment_select == null or not is_instance_valid(ml_prep_equipment_select):
		return
	if index < 0 or index >= ml_prep_equipment_select.item_count:
		return
	_main._selected_prepare_equipment_id = str(ml_prep_equipment_select.get_item_metadata(index))
	_render_mainline_prepare()




# ── _on_prepare_shop_item_selected ────────────────────────────────────────

func _on_prepare_shop_item_selected(index: int) -> void:
	if ml_prep_shop_select == null or not is_instance_valid(ml_prep_shop_select):
		return
	if index < 0 or index >= ml_prep_shop_select.item_count:
		return
	_main._selected_prepare_shop_item_id = str(ml_prep_shop_select.get_item_metadata(index))
	_render_mainline_prepare()




# ── _on_prepare_merc_unit_selected ────────────────────────────────────────

func _on_prepare_merc_unit_selected(index: int) -> void:
	if ml_prep_merc_unit_select == null or not is_instance_valid(ml_prep_merc_unit_select):
		return
	if index < 0 or index >= ml_prep_merc_unit_select.item_count:
		return
	_main._selected_prepare_merc_unit_type = str(ml_prep_merc_unit_select.get_item_metadata(index))
	_render_mainline_prepare()




# ── _on_prepare_merc_stat_selected ────────────────────────────────────────

func _on_prepare_merc_stat_selected(index: int) -> void:
	if ml_prep_merc_stat_select == null or not is_instance_valid(ml_prep_merc_stat_select):
		return
	if index < 0 or index >= ml_prep_merc_stat_select.item_count:
		return
	_main._selected_prepare_merc_stat = str(ml_prep_merc_stat_select.get_item_metadata(index))
	_render_mainline_prepare()




# ── _update_prepare_action_buttons ────────────────────────────────────────

func _update_prepare_action_buttons() -> void:
	if ml_prep_action_btn == null or not is_instance_valid(ml_prep_action_btn):
		return
	if _main._mainline_page != "prepare":
		ml_prep_action_btn.visible = false
		if ml_prep_alt_action_btn != null and is_instance_valid(ml_prep_alt_action_btn):
			ml_prep_alt_action_btn.visible = false
		return
	var has_prepare: bool = not _main._mainline_prepare_payload.is_empty()
	ml_prep_action_btn.visible = true
	if ml_prep_alt_action_btn != null and is_instance_valid(ml_prep_alt_action_btn):
		ml_prep_alt_action_btn.visible = true
	ml_prep_action_btn.disabled = not has_prepare
	if ml_prep_alt_action_btn != null and is_instance_valid(ml_prep_alt_action_btn):
		ml_prep_alt_action_btn.disabled = not has_prepare
	match _main._mainline_prepare_tab:
		"heroes":
			ml_prep_action_btn.text = "转职"
			ml_prep_action_btn.disabled = not _focused_prepare_hero_can_promote()
			if ml_prep_alt_action_btn != null and is_instance_valid(ml_prep_alt_action_btn):
				ml_prep_alt_action_btn.text = "刷新英雄"
				ml_prep_alt_action_btn.disabled = not has_prepare
		"equipment":
			ml_prep_action_btn.text = "装备首件"
			ml_prep_action_btn.text = "装备选中"
			ml_prep_action_btn.disabled = not _selected_equippable_item().has("slot")
			if ml_prep_alt_action_btn != null and is_instance_valid(ml_prep_alt_action_btn):
				ml_prep_alt_action_btn.text = "卸下武器"
				ml_prep_alt_action_btn.disabled = _focused_prepare_hero().is_empty()
		"mercenary":
			ml_prep_action_btn.text = "分配一点"
			ml_prep_action_btn.disabled = not has_prepare
			if ml_prep_alt_action_btn != null and is_instance_valid(ml_prep_alt_action_btn):
				ml_prep_alt_action_btn.text = "刷新佣兵"
				ml_prep_alt_action_btn.disabled = not has_prepare
		"shop":
			ml_prep_action_btn.text = "购买选中"
			ml_prep_action_btn.disabled = _main._mainline_shop_payload.is_empty()
			if ml_prep_alt_action_btn != null and is_instance_valid(ml_prep_alt_action_btn):
				ml_prep_alt_action_btn.text = "刷新商店"
				ml_prep_alt_action_btn.disabled = not has_prepare
		"saves":
			ml_prep_action_btn.text = "刷新存档"
			ml_prep_action_btn.disabled = false
			if ml_prep_alt_action_btn != null and is_instance_valid(ml_prep_alt_action_btn):
				ml_prep_alt_action_btn.text = "返回列表"
				ml_prep_alt_action_btn.disabled = false
		_:
			ml_prep_action_btn.text = "查看部队"
			ml_prep_action_btn.disabled = not has_prepare
			if ml_prep_alt_action_btn != null and is_instance_valid(ml_prep_alt_action_btn):
				ml_prep_alt_action_btn.text = "刷新整备"
				ml_prep_alt_action_btn.disabled = not has_prepare




# ── _on_prepare_primary_action_pressed ────────────────────────────────────────

func _on_prepare_primary_action_pressed() -> void:
	match _main._mainline_prepare_tab:
		"heroes":
			_promote_focused_prepare_hero()
		"equipment":
			var item := _selected_equippable_item()
			if item.has("slot"):
				_equip_focused_prepare_hero(str(item.get("slot", "")), item.get("equipment_id", item.get("item_id", "")))
		"mercenary":
			_allocate_first_mercenary_point()
		"shop":
			_purchase_first_shop_item()
		"saves":
			# #16 — 主线存档已搬到 saves_view 三槽卡片。这里提示玩家切到存档页管理。
			_main._update_status("请到「存档管理」页查看三存档槽")
			_render_mainline_prepare()
		_:
			_main._mainline_prepare_tab = "roster"
			_render_mainline_prepare()




# ── _on_prepare_secondary_action_pressed ────────────────────────────────────────

func _on_prepare_secondary_action_pressed() -> void:
	match _main._mainline_prepare_tab:
		"equipment":
			_equip_focused_prepare_hero("weapon", null)
		"mercenary":
			_main._mainline_mercenary_payload = {}
			_on_prepare_tab_pressed("mercenary")
		"shop":
			_main._mainline_shop_payload = {}
			_on_prepare_tab_pressed("shop")
		"saves":
			# #16 — 切回 heroes tab;saves 管理已搬到 saves_view
			_main._mainline_prepare_tab = "heroes"
			_render_mainline_prepare()
		_:
			_on_prepare_refresh_pressed()




# ── _build_prepare_heroes_text ────────────────────────────────────────

func _build_prepare_heroes_text(payload: Dictionary) -> String:
	var heroes: Array = payload.get("heroes", []) if payload.get("heroes", []) is Array else []
	if heroes.is_empty():
		return "[b]英雄[/b]\n[color=#a69a73]本章暂无英雄资料。[/color]"
	var focused := _focused_prepare_hero()
	var lines: Array[String] = ["[b]英雄详情纸页[/b]  选择英雄后可转职或切到装备页整理仓库。"]
	if not focused.is_empty():
		var equipment: Dictionary = focused.get("equipment", {}) if focused.get("equipment", {}) is Dictionary else {}
		var stats: Dictionary = focused.get("base_stats", {}) if focused.get("base_stats", {}) is Dictionary else {}
		var skills: Array = focused.get("learned_skills", []) if focused.get("learned_skills", []) is Array else []
		var options: Array = focused.get("promotion_options", []) if focused.get("promotion_options", []) is Array else []
		lines.append("\n[color=#f0c75e][b]%s[/b][/color] · %s · Lv.%d · EXP %d" % [
			_bb_escape(str(focused.get("name", focused.get("hero_id", "?")))),
			_bb_escape(str(focused.get("class_id", "?"))),
			int(focused.get("level", 1)),
			int(focused.get("exp", 0)),
		])
		lines.append("HP %s / ATK %s / DEF %s / SPD %s / MATK %s / MDEF %s" % [
			str(stats.get("hp", "-")), str(stats.get("atk", "-")), str(stats.get("def", "-")),
			str(stats.get("spd", "-")), str(stats.get("matk", "-")), str(stats.get("mdef", "-"))
		])
		lines.append("技能: %s" % (_bb_escape(", ".join(skills)) if not skills.is_empty() else "—"))
		lines.append("装备: 武器 %s / 防具 %s / 饰品 %s" % [
			_bb_escape(str(equipment.get("weapon", "未装备"))),
			_bb_escape(str(equipment.get("armor", "未装备"))),
			_bb_escape(str(equipment.get("accessory", "未装备"))),
		])
		lines.append("转职: %s" % (_bb_escape(", ".join(options)) if bool(focused.get("can_promote", false)) and not options.is_empty() else ("已完成" if bool(focused.get("promoted", false)) else "暂不可用")))
	lines.append("\n[b]队伍英雄[/b]")
	for h in heroes:
		if not (h is Dictionary): continue
		var hero: Dictionary = h
		var hero_id := str(hero.get("hero_id", ""))
		var selected := "▶ " if hero_id == _main._selected_prepare_hero_id else "  "
		var promo := "可转职" if bool(hero.get("can_promote", false)) else ("已转职" if bool(hero.get("promoted", false)) else "未满足转职")
		lines.append("%s[b]%s[/b] · %s · Lv.%d · EXP %d · %s" % [
			selected,
			_bb_escape(str(hero.get("name", hero_id))),
			_bb_escape(str(hero.get("class_id", "?"))),
			int(hero.get("level", 1)),
			int(hero.get("exp", 0)),
			_bb_escape(promo),
		])
		var stats: Dictionary = hero.get("base_stats", {}) if hero.get("base_stats", {}) is Dictionary else {}
		if not stats.is_empty():
			lines.append("    HP %s / ATK %s / DEF %s / SPD %s" % [
				str(stats.get("hp", "-")), str(stats.get("atk", "-")), str(stats.get("def", "-")), str(stats.get("spd", "-"))
			])
		var skills: Array = hero.get("learned_skills", []) if hero.get("learned_skills", []) is Array else []
		if not skills.is_empty():
			lines.append("    技能: %s" % _bb_escape(", ".join(skills)))
	return "\n".join(lines)




# ── _build_prepare_roster_text ────────────────────────────────────────

func _build_prepare_roster_text(payload: Dictionary) -> String:
	var roster_units: Array = payload.get("roster_units", []) if payload.get("roster_units", []) is Array else []
	if roster_units.is_empty():
		return "[b]部队[/b]\n[color=#a69a73]暂无可部署单位。[/color]"
	var lines: Array[String] = ["[b]部队[/b]  英雄固定出战，佣兵将在后续支持待命切换。"]
	for i in range(roster_units.size()):
		var u: Variant = roster_units[i]
		if not (u is Dictionary): continue
		var unit: Dictionary = u
		var role := "英雄" if str(unit.get("hero_id", "")) != "" else "佣兵"
		lines.append("%02d. [b]%s[/b] · %s · %s · Lv.%d" % [
			i + 1,
			_bb_escape(str(unit.get("name", unit.get("hero_id", unit.get("class_id", "?"))))),
			_bb_escape(role),
			_bb_escape(str(unit.get("class_id", "?"))),
			int(unit.get("level", 1)),
		])
	return "\n".join(lines)




# ── _build_prepare_equipment_text ────────────────────────────────────────

func _build_prepare_equipment_text(payload: Dictionary) -> String:
	var heroes: Array = payload.get("heroes", []) if payload.get("heroes", []) is Array else []
	var catalog: Array = payload.get("equipment_catalog", []) if payload.get("equipment_catalog", []) is Array else []
	var inventory: Dictionary = payload.get("inventory", {}) if payload.get("inventory", {}) is Dictionary else {}
	var focused: Dictionary = _focused_prepare_hero()
	var lines: Array[String] = ["[b]装备[/b]  当前英雄: %s" % _bb_escape(str(focused.get("name", focused.get("hero_id", "未选择"))))]
	if focused.is_empty():
		lines.append("[color=#a69a73]没有可配置装备的英雄。[/color]")
		return "\n".join(lines)
	var equipment: Dictionary = focused.get("equipment", {}) if focused.get("equipment", {}) is Dictionary else {}
	for slot in ["weapon", "armor", "accessory"]:
		lines.append("%s: %s" % [slot, _bb_escape(str(equipment.get(slot, "未装备")))])
	if catalog.is_empty():
		lines.append("\n[color=#a69a73]暂无装备目录。[/color]")
		return "\n".join(lines)
	lines.append("\n[b]库存[/b]")
	for item in catalog:
		if not (item is Dictionary): continue
		var it: Dictionary = item
		var item_id := str(it.get("equipment_id", it.get("item_id", "")))
		var count := int(inventory.get(item_id, 0))
		var bonuses: Dictionary = it.get("stat_bonuses", {}) if it.get("stat_bonuses", {}) is Dictionary else {}
		var marker := "▶ " if item_id == _main._selected_prepare_equipment_id else "  "
		lines.append("%s%s · %s · x%d · %s" % [
			marker,
			_bb_escape(str(it.get("name", item_id))),
			_bb_escape(str(it.get("slot", "item"))),
			count,
			_bb_escape(str(bonuses)),
		])
	return "\n".join(lines)




# ── _build_prepare_saves_text ────────────────────────────────────────

func _build_prepare_saves_text() -> String:
	# #16 — 主线存档管理已搬到 saves_view 三槽卡片。这里只给提示。
	return "[b]存档[/b]  请到主菜单的「存档管理」页查看三存档槽(各槽独立、可重玩)。"




# ── _build_prepare_shop_text ────────────────────────────────────────

func _build_prepare_shop_text() -> String:
	if _main._mainline_shop_payload.is_empty():
		return "[b]商店[/b]\n[color=#a69a73]切换到商店时会加载商品。[/color]"
	var items: Array = _main._mainline_shop_payload.get("items", []) if _main._mainline_shop_payload.get("items", []) is Array else []
	var lines: Array[String] = ["[b]商店[/b]  金币 %d" % int(_main._mainline_shop_payload.get("gold", 0))]
	if items.is_empty():
		lines.append("[color=#a69a73]本次商店暂无商品。[/color]")
		return "\n".join(lines)
	for item in items:
		if not (item is Dictionary): continue
		var it: Dictionary = item
		var item_id := str(it.get("item_id", ""))
		var marker := "▶ " if item_id == _main._selected_prepare_shop_item_id else "  "
		lines.append("%s%s · %dG · %s" % [
			marker,
			_bb_escape(str(it.get("name", it.get("item_id", "?")))),
			int(it.get("price", 0)),
			_bb_escape(str(it.get("description", ""))),
		])
	return "\n".join(lines)




# ── _build_prepare_mercenary_text ────────────────────────────────────────

func _build_prepare_mercenary_text() -> String:
	if _main._mainline_mercenary_payload.is_empty():
		return "[b]佣兵[/b]\n[color=#a69a73]切换到佣兵时会加载配置。[/color]"
	var balance: Dictionary = _main._mainline_mercenary_payload.get("balance", {}) if _main._mainline_mercenary_payload.get("balance", {}) is Dictionary else {}
	var allocation: Dictionary = _main._mainline_mercenary_payload.get("allocation", {}) if _main._mainline_mercenary_payload.get("allocation", {}) is Dictionary else {}
	var lines: Array[String] = ["[b]佣兵[/b]  可用点数 %d" % int(_main._mainline_mercenary_payload.get("mercenary_points", 0))]
	var allowed: Array = balance.get("allowed_unit_types", []) if balance.get("allowed_unit_types", []) is Array else []
	var upgrades: Dictionary = allocation.get("unit_type_upgrades", {}) if allocation.get("unit_type_upgrades", {}) is Dictionary else {}
	var stat_rules: Dictionary = balance.get("stat_rules", {}) if balance.get("stat_rules", {}) is Dictionary else {}
	lines.append("可用兵种: %s" % _bb_escape(", ".join(allowed)))
	for unit_type in allowed:
		var per_unit: Dictionary = upgrades.get(str(unit_type), {}) if upgrades.get(str(unit_type), {}) is Dictionary else {}
		var marker := "▶ " if str(unit_type) == _main._selected_prepare_merc_unit_type else "  "
		lines.append("%s%s · %s" % [marker, _bb_escape(str(unit_type)), _bb_escape(str(per_unit))])
	if not stat_rules.is_empty():
		lines.append("选中属性: %s" % (_bb_escape(_main._selected_prepare_merc_stat.to_upper()) if _main._selected_prepare_merc_stat != "" else "—"))
		lines.append("规则: %s" % _bb_escape(str(stat_rules)))
	return "\n".join(lines)




# ── _on_prepare_shop_response ────────────────────────────────────────

func _on_prepare_shop_response(body: Variant, code: int = 0) -> void:
	if code < 200 or code >= 300 or not (body is Dictionary):
		_main._mainline_shop_payload = {}
		_main._set_prepare_content("[b]商店[/b]\n[color=#d36b5f]商店加载失败。[/color]")
		_update_prepare_action_buttons()
		return
	_main._mainline_shop_payload = (body as Dictionary).duplicate(true)
	_render_mainline_prepare()




# ── _on_prepare_mercenary_response ────────────────────────────────────────

func _on_prepare_mercenary_response(body: Variant, code: int = 0) -> void:
	if code < 200 or code >= 300 or not (body is Dictionary):
		_main._mainline_mercenary_payload = {}
		_main._set_prepare_content("[b]佣兵[/b]\n[color=#d36b5f]佣兵配置加载失败。[/color]")
		_update_prepare_action_buttons()
		return
	_main._mainline_mercenary_payload = (body as Dictionary).duplicate(true)
	_render_mainline_prepare()




# ── _promote_focused_prepare_hero ────────────────────────────────────────

func _promote_focused_prepare_hero() -> void:
	var hero := _focused_prepare_hero()
	if hero.is_empty() or not _focused_prepare_hero_can_promote():
		_main._update_status("当前英雄不可转职")
		return
	var options: Array = hero.get("promotion_options", []) if hero.get("promotion_options", []) is Array else []
	if options.is_empty():
		_main._update_status("当前英雄没有可用转职")
		return
	var hero_id := str(hero.get("hero_id", ""))
	var target_class_id := str(options[0])
	_main._update_status("正在将 %s 转职为 %s..." % [str(hero.get("name", hero_id)), target_class_id])
	NetworkClient.promote_mainline_hero(_main._selected_mainline_id, _main._user_name, hero_id, target_class_id, Callable(self, "_on_prepare_mutation_response").bind("转职"))




# ── _equip_focused_prepare_hero ────────────────────────────────────────

func _equip_focused_prepare_hero(slot: String, equipment_id: Variant) -> void:
	var hero := _focused_prepare_hero()
	if hero.is_empty():
		_main._update_status("请先选择英雄")
		return
	var hero_id := str(hero.get("hero_id", ""))
	_main._update_status("正在配置装备...")
	NetworkClient.equip_mainline_hero(_main._selected_mainline_id, _main._user_name, hero_id, slot, equipment_id, Callable(self, "_on_prepare_mutation_response").bind("装备"))




# ── _purchase_first_shop_item ────────────────────────────────────────

func _purchase_first_shop_item() -> void:
	var items: Array = _main._mainline_shop_payload.get("items", []) if _main._mainline_shop_payload.get("items", []) is Array else []
	var item := _selected_shop_item()
	if item.is_empty() and not items.is_empty() and items[0] is Dictionary:
		item = items[0]
	if item.is_empty():
		_main._update_status("商店暂无可购买商品")
		return
	var item_id := str(item.get("item_id", ""))
	if item_id == "":
		_main._update_status("商品缺少编号")
		return
	_main._update_status("购买 %s..." % str(item.get("name", item_id)))
	NetworkClient.purchase_post_battle_shop_item(_main._selected_mainline_id, _main._user_name, item_id, 1, Callable(self, "_on_prepare_shop_purchase_response"))




# ── _allocate_first_mercenary_point ────────────────────────────────────────

func _allocate_first_mercenary_point() -> void:
	if _main._mainline_mercenary_payload.is_empty():
		_on_prepare_tab_pressed("mercenary")
		return
	var choice := _first_mercenary_allocation_choice()
	if choice.is_empty():
		_main._update_status("没有可分配的佣兵点")
		return
	_main._update_status("分配佣兵点: %s %s" % [choice.get("unit_type", ""), choice.get("stat", "")])
	NetworkClient.allocate_mercenary_points(
		_main._selected_mainline_id,
		_main._user_name,
		str(choice.get("unit_type", "")),
		str(choice.get("stat", "")),
		int(choice.get("value", 1)),
		Callable(self, "_on_prepare_mercenary_allocate_response")
	)




# ── _on_prepare_mutation_response ────────────────────────────────────────

func _on_prepare_mutation_response(body: Variant, code: int, label: String) -> void:
	if code < 200 or code >= 300:
		_main._update_status("%s失败" % label)
		_set_prepare_action_status("%s失败%s" % [label, _error_detail(body)], true)
		return
	_main._update_status("%s完成，正在刷新整备..." % label)
	_set_prepare_action_status("%s完成" % label)
	NetworkClient.get_mainline_prepare(_main._selected_mainline_id, _main._user_name, Callable(self, "_on_mainline_prepare_response").bind(_main._selected_mainline_id))




# ── _on_prepare_shop_purchase_response ────────────────────────────────────────

func _on_prepare_shop_purchase_response(body: Variant, code: int = 0) -> void:
	if code < 200 or code >= 300:
		_main._update_status("购买失败")
		_set_prepare_action_status("购买失败%s" % _error_detail(body), true)
		return
	if body is Dictionary:
		_main._update_status("购买完成，剩余金币 %d" % int((body as Dictionary).get("gold_remaining", 0)))
		_set_prepare_action_status("购买完成，剩余金币 %d" % int((body as Dictionary).get("gold_remaining", 0)))
	_main._mainline_shop_payload = {}
	NetworkClient.get_mainline_prepare(_main._selected_mainline_id, _main._user_name, Callable(self, "_on_mainline_prepare_response").bind(_main._selected_mainline_id))
	NetworkClient.get_post_battle_shop(_main._selected_mainline_id, _main._user_name, Callable(self, "_on_prepare_shop_response"))




# ── _on_prepare_mercenary_allocate_response ────────────────────────────────────────

func _on_prepare_mercenary_allocate_response(body: Variant, code: int = 0) -> void:
	if code < 200 or code >= 300:
		_main._update_status("佣兵点分配失败")
		_set_prepare_action_status("佣兵点分配失败%s" % _error_detail(body), true)
		return
	_main._update_status("佣兵点已分配")
	_set_prepare_action_status("佣兵点已分配")
	_main._mainline_mercenary_payload = {}
	NetworkClient.get_mercenary_config(_main._selected_mainline_id, _main._user_name, Callable(self, "_on_prepare_mercenary_response"))




# ── _focused_prepare_hero_can_promote ────────────────────────────────────────

func _focused_prepare_hero_can_promote() -> bool:
	var hero := _focused_prepare_hero()
	if hero.is_empty():
		return false
	var options: Array = hero.get("promotion_options", []) if hero.get("promotion_options", []) is Array else []
	return bool(hero.get("can_promote", false)) and not options.is_empty()




# ── _find_first_equippable_item ────────────────────────────────────────

func _find_first_equippable_item() -> Dictionary:
	var focused := _focused_prepare_hero()
	if focused.is_empty():
		return {}
	var catalog: Array = _main._mainline_prepare_payload.get("equipment_catalog", []) if _main._mainline_prepare_payload.get("equipment_catalog", []) is Array else []
	var inventory: Dictionary = _main._mainline_prepare_payload.get("inventory", {}) if _main._mainline_prepare_payload.get("inventory", {}) is Dictionary else {}
	for item in catalog:
		if not (item is Dictionary): continue
		var it: Dictionary = item
		var item_id := str(it.get("equipment_id", it.get("item_id", "")))
		if item_id == "" or int(inventory.get(item_id, 0)) <= 0:
			continue
		var out := it.duplicate(true)
		out["equipment_id"] = item_id
		return out
	return {}




# ── _first_mercenary_allocation_choice ────────────────────────────────────────

func _first_mercenary_allocation_choice() -> Dictionary:
	var points := int(_main._mainline_mercenary_payload.get("mercenary_points", 0))
	if points <= 0:
		return {}
	var balance: Dictionary = _main._mainline_mercenary_payload.get("balance", {}) if _main._mainline_mercenary_payload.get("balance", {}) is Dictionary else {}
	var allowed: Array = balance.get("allowed_unit_types", []) if balance.get("allowed_unit_types", []) is Array else []
	var stat_rules: Dictionary = balance.get("stat_rules", {}) if balance.get("stat_rules", {}) is Dictionary else {}
	if allowed.is_empty() or stat_rules.is_empty():
		return {}
	var unit_type: String = _main._selected_prepare_merc_unit_type if _main._selected_prepare_merc_unit_type != "" else str(allowed[0])
	var stat: String = _main._selected_prepare_merc_stat if _main._selected_prepare_merc_stat != "" else str(stat_rules.keys()[0])
	return {"unit_type": unit_type, "stat": stat, "value": 1}




# ── _focused_prepare_hero ────────────────────────────────────────

func _focused_prepare_hero() -> Dictionary:
	var heroes: Array = _main._mainline_prepare_payload.get("heroes", []) if _main._mainline_prepare_payload.get("heroes", []) is Array else []
	for h in heroes:
		if h is Dictionary and str((h as Dictionary).get("hero_id", "")) == _main._selected_prepare_hero_id:
			return h
	if not heroes.is_empty() and heroes[0] is Dictionary:
		return heroes[0]
	return {}




# ── _selected_equippable_item ────────────────────────────────────────

func _selected_equippable_item() -> Dictionary:
	var catalog: Array = _main._mainline_prepare_payload.get("equipment_catalog", []) if _main._mainline_prepare_payload.get("equipment_catalog", []) is Array else []
	var inventory: Dictionary = _main._mainline_prepare_payload.get("inventory", {}) if _main._mainline_prepare_payload.get("inventory", {}) is Dictionary else {}
	for item in catalog:
		if not (item is Dictionary): continue
		var it: Dictionary = item
		var item_id := str(it.get("equipment_id", it.get("item_id", "")))
		if item_id == "" or item_id != _main._selected_prepare_equipment_id:
			continue
		if int(inventory.get(item_id, 0)) <= 0:
			return {}
		var out := it.duplicate(true)
		out["equipment_id"] = item_id
		return out
	return _find_first_equippable_item()




# ── _selected_shop_item ────────────────────────────────────────

func _selected_shop_item() -> Dictionary:
	var items: Array = _main._mainline_shop_payload.get("items", []) if _main._mainline_shop_payload.get("items", []) is Array else []
	for item in items:
		if not (item is Dictionary): continue
		var it: Dictionary = item
		if str(it.get("item_id", "")) == _main._selected_prepare_shop_item_id:
			return it
	return {}




# ── _bb_escape ────────────────────────────────────────

func _bb_escape(value: String) -> String:
	return value.replace("[", "\\[").replace("]", "\\]")




# ── _on_mainline_start_response ────────────────────────────────────────

func _on_mainline_start_response(body: Variant, code: int = 0) -> void:
	if code < 200 or code >= 300 or not (body is Dictionary):
		if code == 409 and _main._is_mainline_already_active_response(body) and not _main._mainline_auto_retry_pending:
			_main._mainline_auto_retry_pending = true
			var retry_id: String = _main._selected_mainline_id
			if retry_id == "":
				retry_id = "chapter_01_steel_rebellion"
			_main._update_status("已有主线进度,正在放弃旧进度并重试...")
			NetworkClient.abandon_mainline(retry_id, _main._user_name, Callable(self, "_on_mainline_auto_abandon_response").bind(retry_id))
			return
		_main._mainline_auto_retry_pending = false
		var msg := "主线启动失败"
		if body is Dictionary:
			msg = "主线启动失败: %s" % str(body.get("detail", body.get("message", msg)))
		_main._update_status(msg)
		_main._show_view("mainline")
		return
	_main._mainline_auto_retry_pending = false
	_main._game_id = int(body.get("game_id", 0))
	_main._player_id = int(body.get("player_id", 0))
	if _main._game_id <= 0 or _main._player_id <= 0:
		_main._update_status("主线启动失败: 响应缺少对局或玩家编号")
		_main._show_view("mainline")
		return
	GameState.local_player_id = _main._player_id
	UserSettings.set_value("session.v1.last_game_id", _main._game_id)
	UserSettings.set_value("session.v1.last_player_id", _main._player_id)
	_main._active_mainline_id = str(body.get("mainline_id", ""))
	_main._mainline_battle_game_id = _main._game_id
	UserSettings.set_value("session.v1.mainline_id", _main._active_mainline_id)
	UserSettings.set_value("session.v1.mainline_game_id", _main._game_id)
	UserSettings.set_value("session.v1.mainline_player_id", _main._player_id)
	var battle_index: int = int(body.get("battle_index", 0)) + 1
	var total_battles: int = int(body.get("total_battles", 1))
	_main._update_status("主线战斗 %d/%d 已创建,准备播放开场对白..." % [battle_index, total_battles])
	var dialogue_path := str(body.get("pre_battle_dialogue_url", ""))
	if dialogue_path != "":
		NetworkClient.fetch_mainline_dialogue(dialogue_path, Callable(self, "_on_mainline_prebattle_dialogue_response"))
		return
	_enter_started_mainline_game()


func _enter_started_mainline_game() -> void:
	if _main._game_id <= 0 or _main._player_id <= 0:
		_main._update_status("主线战斗启动失败：缺少对局或玩家编号。")
		_main._show_view("mainline")
		return
	_main._show_view("game")
	if _main.battle_mainline_next_btn != null and is_instance_valid(_main.battle_mainline_next_btn):
		_main.battle_mainline_next_btn.visible = false
	NetworkClient.connect_to_game(_main._game_id, _main._player_id)
	NetworkClient.get_game_state(_main._game_id, Callable(self, "_on_state_poll_response"))




# ── _on_mainline_auto_abandon_response ────────────────────────────────────────

func _on_mainline_auto_abandon_response(body: Variant, code: int, mainline_id: String) -> void:
	if code < 200 or code >= 300:
		_main._mainline_auto_retry_pending = false
		var msg := "放弃旧主线失败"
		if body is Dictionary:
			msg = "放弃旧主线失败: %s" % str(body.get("detail", body.get("message", msg)))
		_main._update_status(msg)
		_main._show_view("mainline")
		return
	_main._update_status("旧主线已放弃,重新创建战斗...")
	NetworkClient.start_mainline(mainline_id, _main._user_name, false, [], Callable(self, "_on_mainline_start_response"), true)




# ── _on_mainline_dialogue_response ────────────────────────────────────────

func _on_mainline_prebattle_dialogue_response(body: Variant, code: int = 0) -> void:
	if code >= 200 and code < 300:
		await DialogManager.play(body)
	else:
		_main._update_status("战前对白加载失败，直接进入战斗。")
	_enter_started_mainline_game()


func _on_mainline_dialogue_response(body: Variant, _code: int = 0) -> void:
	DialogManager.play(body)




# ── _on_mainline_advance_response ────────────────────────────────────────

func _on_mainline_advance_response(body: Variant, code: int = 0) -> void:
	if code < 200 or code >= 300 or not (body is Dictionary):
		var msg := "主线推进失败"
		if body is Dictionary:
			msg = "主线推进失败: %s" % str(body.get("detail", body.get("message", msg)))
		_main._update_status(msg)
		return
	var state := str(body.get("state", "battle"))
	var battle_index: int = int(body.get("battle_index", 0)) + 1
	var total_battles: int = int(body.get("total_battles", 1))
	var dialogue_path := str(body.get("post_battle_dialogue_url", ""))
	if dialogue_path != "":
		NetworkClient.fetch_mainline_dialogue(dialogue_path, Callable(self, "_on_mainline_dialogue_response"))
	if state == "victory":
		var rewards: Dictionary = body.get("rewards", {}) if body.get("rewards", {}) is Dictionary else {}
		var reward_bits: Array[String] = []
		if int(rewards.get("gold", 0)) > 0:
			reward_bits.append("+%d 金币" % int(rewards.get("gold", 0)))
		if str(rewards.get("unlock_class", "")) != "":
			reward_bits.append("解锁 %s" % str(rewards.get("unlock_class", "")))
		_main._active_mainline_id = ""
		_main._mainline_battle_game_id = 0
		UserSettings.set_value("session.v1.mainline_id", "")
		if _main.battle_mainline_next_btn != null and is_instance_valid(_main.battle_mainline_next_btn):
			_main.battle_mainline_next_btn.visible = false
		_main._update_status("主线通关%s" % (": " + ", ".join(reward_bits) if reward_bits.size() > 0 else ""))
	else:
		_main._update_status("主线推进到战斗 %d/%d" % [battle_index, total_battles])
		# Phase 3 (FE8-style): bypass the MainlineNextBtn click and
		# immediately auto-spawn the next battle.  Dialogue fetch above
		# plays in parallel; the response handler is the same one the
		# button would have invoked, so behaviour is identical to the
		# old flow minus the click.  See docs/路线/FE8-vs-BattleBlitz-
		# 对照改进建议.md §FE8 风格改造.
		if _main.battle_mainline_next_btn != null and is_instance_valid(_main.battle_mainline_next_btn):
			_main.battle_mainline_next_btn.visible = false
		if _main._active_mainline_id != "":
			NetworkClient.next_battle_mainline(
				_main._active_mainline_id, _main._user_name, [],
				Callable(self, "_on_mainline_next_battle_response")
			)
	# P0:服务端 /advance 写自动存档 → toast 提示(对齐 WebUI autoSaveToast)
	var auto_save: Variant = body.get("auto_save", {})
	if auto_save is Dictionary and auto_save.has("label"):
		_main._show_auto_save_toast("💾 自动存档完毕 ✓  %s" % SaveLabelText.readable_auto_label(str(auto_save.get("label", "")), _main._active_mainline_id), 1800.0)




# ── _on_mainline_next_battle_pressed ────────────────────────────────────────

func _on_mainline_next_battle_pressed() -> void:
	if _main._active_mainline_id == "":
		_main._update_status("没有可继续的主线")
		return
	_main._update_status("主线: 创建下一战...")
	NetworkClient.next_battle_mainline(_main._active_mainline_id, _main._user_name, [], Callable(self, "_on_mainline_next_battle_response"))




# ── _on_mainline_next_battle_response ────────────────────────────────────────

func _on_mainline_next_battle_response(body: Variant, code: int = 0) -> void:
	_on_mainline_start_response(body, code)




# ── _on_ml_back_pressed ────────────────────────────────────────

func _on_ml_back_pressed() -> void:
	if _main._mainline_page == "prepare":
		_main._mainline_prepare_payload = {}
		_main._mainline_shop_payload = {}
		_main._mainline_mercenary_payload = {}
		_set_mainline_page("chapter_list")
		return
	_main._show_view("menu")




# ── _on_ml_abandon_pressed ────────────────────────────────────────

func _on_ml_abandon_pressed() -> void:
	var mainline_id: String = _main._active_mainline_id
	if mainline_id == "":
		mainline_id = str(UserSettings.get_value("session.v1.mainline_id", ""))
	if mainline_id == "":
		_main._update_status("没有活跃主线可放弃")
		_set_prepare_action_status("当前没有可放弃的活跃主线。", true)
		return
	_main._update_status("正在放弃主线 %s..." % mainline_id)
	NetworkClient.abandon_mainline(mainline_id, _main._user_name, Callable(self, "_on_mainline_abandon_response"))




# ── _on_mainline_abandon_response ────────────────────────────────────────

func _on_mainline_abandon_response(body: Variant, code: int = 0) -> void:
	if code < 200 or code >= 300 or not (body is Dictionary):
		var msg := "放弃主线失败"
		if body is Dictionary:
			msg = "放弃主线失败: %s" % str(body.get("detail", body.get("message", msg)))
		_main._update_status(msg)
		return
	_main._active_mainline_id = ""
	_main._mainline_battle_game_id = 0
	UserSettings.set_value("session.v1.mainline_id", "")
	UserSettings.set_value("session.v1.mainline_game_id", 0)
	UserSettings.set_value("session.v1.mainline_player_id", 0)
	if _main.battle_mainline_next_btn != null and is_instance_valid(_main.battle_mainline_next_btn):
		_main.battle_mainline_next_btn.visible = false
	_main._update_status("已放弃主线")
	_main._show_view("mainline")




# ── Round 2 helpers(prepare UI 同步)— Batch B 补 ──────

# ── _update_prepare_tab_buttons ──
func _update_prepare_tab_buttons() -> void:
	var map := {
		"heroes": ml_prep_heroes_tab_btn,
		"roster": ml_prep_roster_tab_btn,
		"equipment": ml_prep_equipment_tab_btn,
		"mercenary": ml_prep_mercenary_tab_btn,
		"shop": ml_prep_shop_tab_btn,
		"saves": ml_prep_saves_tab_btn,
	}
	for key in map.keys():
		var btn: Button = map[key]
		if btn == null or not is_instance_valid(btn):
			continue
		btn.disabled = key == _main._mainline_prepare_tab



# ── _sync_prepare_selectors ──
func _sync_prepare_selectors() -> void:
	_sync_prepare_hero_select()
	_sync_prepare_equipment_select()
	_sync_prepare_shop_select()
	_sync_prepare_mercenary_selects()



# ── _sync_prepare_hero_select ──
func _sync_prepare_hero_select() -> void:
	if ml_prep_hero_select == null or not is_instance_valid(ml_prep_hero_select):
		return
	var heroes: Array = _main._mainline_prepare_payload.get("heroes", []) if _main._mainline_prepare_payload.get("heroes", []) is Array else []
	ml_prep_hero_select.clear()
	var selected_index := 0
	for i in range(heroes.size()):
		if not (heroes[i] is Dictionary): continue
		var hero: Dictionary = heroes[i]
		var hero_id := str(hero.get("hero_id", ""))
		if hero_id == "":
			continue
		ml_prep_hero_select.add_item("%s · %s" % [str(hero.get("name", hero_id)), str(hero.get("class_id", "?"))])
		var idx := ml_prep_hero_select.item_count - 1
		ml_prep_hero_select.set_item_metadata(idx, hero_id)
		if hero_id == _main._selected_prepare_hero_id:
			selected_index = idx
	if ml_prep_hero_select.item_count > 0:
		ml_prep_hero_select.select(selected_index)
		_main._selected_prepare_hero_id = str(ml_prep_hero_select.get_item_metadata(selected_index))
	ml_prep_hero_select.disabled = ml_prep_hero_select.item_count <= 0



# ── _sync_prepare_equipment_select ──
func _sync_prepare_equipment_select() -> void:
	if ml_prep_equipment_select == null or not is_instance_valid(ml_prep_equipment_select):
		return
	var catalog: Array = _main._mainline_prepare_payload.get("equipment_catalog", []) if _main._mainline_prepare_payload.get("equipment_catalog", []) is Array else []
	var inventory: Dictionary = _main._mainline_prepare_payload.get("inventory", {}) if _main._mainline_prepare_payload.get("inventory", {}) is Dictionary else {}
	ml_prep_equipment_select.clear()
	var selected_index := 0
	for item in catalog:
		if not (item is Dictionary): continue
		var it: Dictionary = item
		var item_id := str(it.get("equipment_id", it.get("item_id", "")))
		if item_id == "":
			continue
		var count := int(inventory.get(item_id, 0))
		ml_prep_equipment_select.add_item("%s · %s · ×%d" % [str(it.get("name", item_id)), str(it.get("slot", "道具")), count])
		var idx := ml_prep_equipment_select.item_count - 1
		ml_prep_equipment_select.set_item_metadata(idx, item_id)
		if item_id == _main._selected_prepare_equipment_id:
			selected_index = idx
	if ml_prep_equipment_select.item_count > 0:
		ml_prep_equipment_select.select(selected_index)
		_main._selected_prepare_equipment_id = str(ml_prep_equipment_select.get_item_metadata(selected_index))
	ml_prep_equipment_select.disabled = ml_prep_equipment_select.item_count <= 0



# ── _sync_prepare_shop_select ──
func _sync_prepare_shop_select() -> void:
	if ml_prep_shop_select == null or not is_instance_valid(ml_prep_shop_select):
		return
	var items: Array = _main._mainline_shop_payload.get("items", []) if _main._mainline_shop_payload.get("items", []) is Array else []
	ml_prep_shop_select.clear()
	var selected_index := 0
	for item in items:
		if not (item is Dictionary): continue
		var it: Dictionary = item
		var item_id := str(it.get("item_id", ""))
		if item_id == "":
			continue
		ml_prep_shop_select.add_item("%s · %d 金" % [str(it.get("name", item_id)), int(it.get("price", 0))])
		var idx := ml_prep_shop_select.item_count - 1
		ml_prep_shop_select.set_item_metadata(idx, item_id)
		if item_id == _main._selected_prepare_shop_item_id:
			selected_index = idx
	if ml_prep_shop_select.item_count > 0:
		ml_prep_shop_select.select(selected_index)
		_main._selected_prepare_shop_item_id = str(ml_prep_shop_select.get_item_metadata(selected_index))
	ml_prep_shop_select.disabled = ml_prep_shop_select.item_count <= 0



# ── _sync_prepare_mercenary_selects ──
func _sync_prepare_mercenary_selects() -> void:
	var balance: Dictionary = _main._mainline_mercenary_payload.get("balance", {}) if _main._mainline_mercenary_payload.get("balance", {}) is Dictionary else {}
	var allowed: Array = balance.get("allowed_unit_types", []) if balance.get("allowed_unit_types", []) is Array else []
	var stat_rules: Dictionary = balance.get("stat_rules", {}) if balance.get("stat_rules", {}) is Dictionary else {}
	if ml_prep_merc_unit_select != null and is_instance_valid(ml_prep_merc_unit_select):
		ml_prep_merc_unit_select.clear()
		var selected_unit_index := 0
		for unit_type in allowed:
			ml_prep_merc_unit_select.add_item(_main._unit_type_cn(str(unit_type)))
			var idx := ml_prep_merc_unit_select.item_count - 1
			ml_prep_merc_unit_select.set_item_metadata(idx, str(unit_type))
			if str(unit_type) == _main._selected_prepare_merc_unit_type:
				selected_unit_index = idx
		if ml_prep_merc_unit_select.item_count > 0:
			ml_prep_merc_unit_select.select(selected_unit_index)
			_main._selected_prepare_merc_unit_type = str(ml_prep_merc_unit_select.get_item_metadata(selected_unit_index))
		ml_prep_merc_unit_select.disabled = ml_prep_merc_unit_select.item_count <= 0
	if ml_prep_merc_stat_select != null and is_instance_valid(ml_prep_merc_stat_select):
		ml_prep_merc_stat_select.clear()
		var selected_stat_index := 0
		for stat in stat_rules.keys():
			ml_prep_merc_stat_select.add_item(str(stat).to_upper())
			var idx := ml_prep_merc_stat_select.item_count - 1
			ml_prep_merc_stat_select.set_item_metadata(idx, str(stat))
			if str(stat) == _main._selected_prepare_merc_stat:
				selected_stat_index = idx
		if ml_prep_merc_stat_select.item_count > 0:
			ml_prep_merc_stat_select.select(selected_stat_index)
			_main._selected_prepare_merc_stat = str(ml_prep_merc_stat_select.get_item_metadata(selected_stat_index))
		ml_prep_merc_stat_select.disabled = ml_prep_merc_stat_select.item_count <= 0
