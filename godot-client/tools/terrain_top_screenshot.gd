extends SceneTree
## 地形顶面贴图实机截图：加载高差地图Demo，渲染真实3D舞台并保存PNG。
## 用于验收二次元卡通风顶面材质（侧面沿用原手绘材质，不在本次改动范围）。
## 用法：godot --path godot-client --rendering-method gl_compatibility --script res://tools/terrain_top_screenshot.gd

const Model = preload("res://demos/height_map/map_model.gd")
const View = preload("res://scripts/board/height_map/terrain_view.gd")
const Camera = preload("res://scripts/board/height_map/orbit_camera.gd")
const OUT_DIR := "res://screenshots/terrain_top"


func _initialize() -> void:
	call_deferred("run")
	create_timer(90).timeout.connect(func(): push_error("[terrain-shot] timeout"); quit(1))


func run() -> void:
	var output := OS.get_environment("BB_TERRAIN_SHOT")
	if output.is_empty():
		output = "terrain_top.png"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://scripts/board/height_map/geometry.json"))
	var model: RefCounted = Model.new(config)
	var import_error: String = model.import_standard()
	if not import_error.is_empty():
		push_error("[terrain-shot] map import failed: " + import_error)
		quit(1)
		return

	var stage := Node3D.new()
	root.add_child(stage)
	_setup_world(stage)
	var terrain: Node3D = View.new()
	stage.add_child(terrain)
	terrain.setup(model)
	var camera: Camera3D = Camera.new()
	stage.add_child(camera)
	camera.setup(config)
	camera.focus_on(model.surface(Vector2i(7, 7)))
	# 顶面贴图验收需要看清格子与侧面交界，俯角压低一点更接近实际战场视角。
	camera.pitch = 42.0
	camera.update_view()

	for i in 8:
		await process_frame
	await process_frame
	RenderingServer.force_draw(true)
	await process_frame
	var image := root.get_texture().get_image()
	if image == null:
		push_error("[terrain-shot] viewport image unavailable")
		quit(1)
		return
	var path := OUT_DIR + "/" + output
	if image.save_png(path) != OK:
		push_error("[terrain-shot] save failed: " + path)
		quit(1)
		return
	# 报告实际使用的贴图路径，确认运行时确实加载了二次元顶面而不是旧手绘。
	var top_paths: Array[String] = []
	for key in model.settings.textures:
		top_paths.append("%s=%s" % [key, String(model.settings.textures[key])])
	print("[terrain-shot] saved=%s size=%s" % [path, str(image.get_size())])
	print("[terrain-shot] top_textures=" + ", ".join(top_paths))
	print("[terrain-shot] side_textures=" + str(model.settings.side_textures))
	quit(0)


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
