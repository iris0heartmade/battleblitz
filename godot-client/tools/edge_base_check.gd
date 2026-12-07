extends SceneTree
## edge_base_check.gd — 临时核查：边界边缘格是否都生成了侧面（避免低洼边缘格悬空）。
## 判据来自真实网格：每个格子一个 MeshInstance3D，只有顶面时表面数为 1，有侧面时大于 1。
## 用法：godot --path godot-client --rendering-method gl_compatibility --script res://tools/edge_base_check.gd

const Model = preload("res://demos/height_map/map_model.gd")
const View = preload("res://scripts/board/height_map/terrain_view.gd")
const Camera = preload("res://scripts/board/height_map/orbit_camera.gd")


func _initialize() -> void:
	call_deferred("run")
	create_timer(180).timeout.connect(func(): push_error("[edge] timeout"); quit(1))


func run() -> void:
	var out_dir := OS.get_environment("BB_EDGE_DIR")
	if out_dir.is_empty():
		out_dir = ProjectSettings.globalize_path("res://screenshots/edge_check")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://scripts/board/height_map/geometry.json"))
	var report: Dictionary = {
		"min_height": config.min_height,
		"max_height": config.max_height,
		"height_step": config.height_step,
		"base_height": config.base_height,
		"edge_min_side": config.get("edge_min_side", 0.4),
		"lowest_world_height": float(config.min_height) * float(config.height_step),
	}
	# 1) 高度试验场（默认示例，含 -5 与 -4 的低洼区）
	var sandbox: RefCounted = Model.new(config.duplicate(true))
	report["sandbox"] = await _inspect(sandbox, out_dir.path_join("edge_sandbox.png"))
	# 2) 正式内置地图（标准 15×15）
	var formal: RefCounted = Model.new(config.duplicate(true))
	var import_error: String = formal.import_standard()
	report["formal_import_error"] = import_error
	if import_error.is_empty():
		report["formal"] = await _inspect(formal, out_dir.path_join("edge_formal.png"))
	print("EDGE_CHECK_RESULT=" + JSON.stringify(report))
	quit(0)


func _inspect(model: RefCounted, shot_path: String) -> Dictionary:
	var stage := Node3D.new()
	root.add_child(stage)
	_setup_world(stage)
	var terrain: Node3D = View.new()
	stage.add_child(terrain)
	terrain.setup(model)
	var analysis: Dictionary = _analyze(model, terrain)
	await _capture(stage, model, shot_path)
	stage.queue_free()
	await process_frame
	await process_frame
	return analysis


func _analyze(model: RefCounted, terrain: Node3D) -> Dictionary:
	var step: float = float(model.settings.height_step)
	var size: Vector2i = model.size()
	var min_world := INF
	var max_world := -INF
	var missing: Array = []
	var edge_count := 0
	var surfaces_by_cell: Dictionary = {}
	for instance in terrain.terrain_root.get_children():
		var body := instance.get_node_or_null("StaticBody3D") as Node
		if body == null and instance.get_child_count() > 0:
			body = instance.get_child(0)
		if body == null or not body.has_meta("cell"):
			continue
		var cell: Vector2i = body.get_meta("cell")
		var mesh := (instance as MeshInstance3D).mesh
		surfaces_by_cell[cell] = mesh.get_surface_count()
	for y in size.y:
		for x in size.x:
			var p := Vector2i(x, y)
			var world_y: float = float(model.elevation(p)) * step
			min_world = minf(min_world, world_y)
			max_world = maxf(max_world, world_y)
			var is_edge := x == 0 or y == 0 or x == size.x - 1 or y == size.y - 1
			if is_edge:
				edge_count += 1
				if int(surfaces_by_cell.get(p, 0)) <= 1:
					missing.append([x, y, world_y])
	return {
		"size": [size.x, size.y],
		"min_world_height": min_world,
		"max_world_height": max_world,
		"edge_cells": edge_count,
		"edge_cells_without_side": missing.size(),
		"missing_samples": missing.slice(0, 6),
	}


func _setup_world(stage: Node3D) -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("172633")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c6d9e7")
	environment.ambient_light_energy = 0.45
	world.environment = environment
	stage.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	stage.add_child(sun)


func _capture(stage: Node3D, model: RefCounted, path: String) -> void:
	var camera: Camera3D = Camera.new()
	stage.add_child(camera)
	camera.setup(model.settings)
	camera.size = 16.0
	camera.focus_on(Vector3(float(model.size().x - 1) * 0.5, -0.6, float(model.size().y - 1) * 0.5))
	camera.pitch = 32.0
	camera.update_view()
	for i in 10:
		await process_frame
	RenderingServer.force_draw(true)
	await process_frame
	var image := root.get_texture().get_image()
	if image != null:
		image.save_png(path)
		print("[edge] saved=%s" % path)
