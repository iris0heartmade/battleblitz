extends SceneTree
## measure_saves.gd — 临时工具：测量存档页各节点的真实矩形，用于定位文字重叠原因。
## 用法：godot --path godot-client --rendering-method gl_compatibility --resolution 1280x720 --script res://tools/measure_saves.gd

func _initialize() -> void:
	call_deferred("run")
	create_timer(120).timeout.connect(func(): push_error("[measure] timeout"); quit(1))


func run() -> void:
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for _i in 8:
		await process_frame
	main.call("_on_saves_pressed")
	for _i in 8:
		await process_frame
	var saves: Node = main.find_child("SavesView", true, false)
	if saves == null:
		printerr("[measure] SavesView missing")
		quit(1)
		return
	saves.call("_on_saves_response", {
		"manual_slots": [
			{"id": 1, "kind": "manual", "slot_index": 0, "label": "第 3 章 - 手动", "mainline_id": "chapter_01_steel_rebellion", "chapter_index": 2},
			{"id": 2, "kind": "manual", "slot_index": 2, "label": "自由战 #42 - 手动", "mainline_id": "", "chapter_index": 0},
		],
		"auto_slot": {"id": 50, "kind": "auto", "slot_index": 0, "label": "chapter_01_steel_rebellion-结束", "mainline_id": "chapter_01_steel_rebellion", "chapter_index": 3},
		"suspend": {"user_name": "Player", "game_id": 77, "mainline_id": "chapter_01_steel_rebellion", "battle_id": "battle_02", "suspend_point": "manual"},
	}, 200)
	for _i in 8:
		await process_frame
	var report: Dictionary = {}
	var frame: Control = saves.get_node("SaveFrame")
	report["SaveFrame"] = _rect(frame)
	for node_name in ["SaveTitle", "SaveStatus", "StatusBadgeRow", "SaveSlotsTitle", "SaveSlotsContainer", "SaveAutoTitle", "SaveAutoRow", "SaveSuspendTitle", "SaveSuspendRow", "SaveRefreshBtn", "SaveBackBtn"]:
		var node := frame.find_child(node_name, true, false) as Control
		if node != null:
			report[node_name] = _rect(node)
		else:
			report[node_name] = "missing"
	var slots: Control = frame.get_node_or_null("SaveSlotsContainer")
	if slots != null:
		var rows: Array = []
		for child in slots.get_children():
			if child is Control:
				rows.append(_rect(child))
		report["slot_rows"] = rows
		if slots.get_child_count() > 0:
			var first := slots.get_child(0) as Control
			var inner: Array = []
			for child in first.get_children():
				if child is Control:
					inner.append({"name": child.name, "rect": _rect(child), "children": child.get_child_count()})
					for grand in child.get_children():
						if grand is Control:
							inner.append({"name": str(child.name) + "/" + grand.name, "rect": _rect(grand)})
			report["slot_row_inner"] = inner
	print("MEASURE_RESULT=" + JSON.stringify(report))
	quit(0)


func _rect(node: Control) -> Dictionary:
	var global := node.get_global_rect()
	var local_pos := node.position
	return {
		"local_pos": [snappedf(local_pos.x, 0.1), snappedf(local_pos.y, 0.1)],
		"size": [snappedf(node.size.x, 0.1), snappedf(node.size.y, 0.1)],
		"min": [snappedf(node.get_combined_minimum_size().x, 0.1), snappedf(node.get_combined_minimum_size().y, 0.1)],
		"global": [snappedf(global.position.x, 0.1), snappedf(global.position.y, 0.1), snappedf(global.size.x, 0.1), snappedf(global.size.y, 0.1)],
		"scale": [snappedf(node.get_global_transform().get_scale().x, 0.001), snappedf(node.get_global_transform().get_scale().y, 0.001)],
	}
