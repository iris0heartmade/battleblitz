extends SceneTree
## design_sample_2026_12_07.gd — 美术方案验证样板（临时工具，不修改任何项目资源）。
## 同一张 10×10 样板地图渲染两次：
##   current  = geometry.json 当前配置（anime 顶面 + 手绘侧面 + base_height -3.25）
##   proposed = 手绘顶面 + 降饱和 tint + 侧面统一压暗 + 加厚顶沿 + 浅底座 + 单位接地阴影 + 柔和背景
## 用法：godot --path godot-client --rendering-method gl_compatibility --script res://tools/design_sample_2026_12_07.gd
## 输出目录由 BB_SAMPLE_DIR 指定，默认 res://screenshots/design_sample

const Model = preload("res://demos/height_map/map_model.gd")
const View = preload("res://scripts/board/height_map/terrain_view.gd")
const Camera = preload("res://scripts/board/height_map/orbit_camera.gd")
const OUT_DIR := "res://screenshots/design_sample"

var _out_dir := ""


func _initialize() -> void:
	call_deferred("run")
	create_timer(180).timeout.connect(func(): push_error("[sample] timeout"); quit(1))


func run() -> void:
	_out_dir = OS.get_environment("BB_SAMPLE_DIR")
	if _out_dir.is_empty():
		_out_dir = ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var base: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://scripts/board/height_map/geometry.json"))
	var results: Dictionary = {}
	for variant in ["current", "proposed"]:
		results[variant] = await _capture(base, variant)
	print("DESIGN_SAMPLE_RESULT=" + JSON.stringify(results))
	quit(0)


func _capture(base: Dictionary, variant: String) -> Dictionary:
	var config: Dictionary = base.duplicate(true)
	config["width"] = 10
	config["depth"] = 10
	config["camera_size"] = 11.5
	var model: RefCounted = Model.new(config)
	_paint_board(model)
	if variant == "proposed":
		_apply_proposed(model)
	var stage := Node3D.new()
	root.add_child(stage)
	_setup_world(stage, variant)
	var terrain: Node3D = View.new()
	stage.add_child(terrain)
	terrain.setup(model)
	if variant == "proposed":
		_retint_materials(terrain)
		_add_ground_shadows(terrain)
	var camera: Camera3D = Camera.new()
	stage.add_child(camera)
	camera.setup(model.settings)
	camera.focus_on(Vector3(4.5, 0.4, 4.5))
	camera.pitch = 34.0
	camera.update_view()
	for i in 10:
		await process_frame
	RenderingServer.force_draw(true)
	await process_frame
	var image := root.get_texture().get_image()
	var saved := false
	if image != null:
		var path := _out_dir.path_join("sample_%s.png" % variant)
		saved = image.save_png(path) == OK
		print("[sample] %s saved=%s size=%s" % [variant, str(saved), str(image.get_size())])
	stage.queue_free()
	await process_frame
	await process_frame
	return {
		"saved": saved,
		"top_textures": model.settings.textures,
		"top_tints": model.settings.top_tints,
		"base_height": model.settings.base_height,
		"rim_depth": model.settings.rim_depth,
	}


func _paint_board(model: RefCounted) -> void:
	# 四象限地形 + 中部高差，模拟真实战场：草地 / 岩石高地 / 沙地 / 水面。
	for y in 10:
		for x in 10:
			var p := Vector2i(x, y)
			var terrain := "grass"
			var height := 0
			if x >= 5 and y < 5:
				terrain = "rock"
				height = 2 + (1 if (x + y) % 3 == 0 else 0)
			elif x < 5 and y >= 5:
				terrain = "sand"
				height = 0
			elif x >= 5 and y >= 5:
				terrain = "water"
				height = -1
			else:
				height = 1 if (x == 2 and y == 2) else 0
			model.cells[model.index(p)] = {"height": height, "terrain": terrain, "feature": "", "faction": "neutral"}
	model.cells[model.index(Vector2i(1, 1))]["feature"] = "forest"
	model.cells[model.index(Vector2i(2, 1))]["feature"] = "forest"
	model.cells[model.index(Vector2i(3, 3))]["feature"] = "village"
	model.cells[model.index(Vector2i(6, 6))]["feature"] = "castle"
	model.cells[model.index(Vector2i(6, 6))]["faction"] = "blue"
	model.cells[model.index(Vector2i(3, 7))]["feature"] = "barracks"
	model.cells[model.index(Vector2i(3, 7))]["faction"] = "red"
	model.units = [
		{"id": 1, "x": 2, "y": 3, "type": "swordsman", "color": "red", "level": 3, "hp": 45, "max_hp": 45, "mp": 5.0},
		{"id": 2, "x": 4, "y": 2, "type": "archer", "color": "red", "level": 2, "hp": 38, "max_hp": 38},
		{"id": 3, "x": 7, "y": 4, "type": "knight", "color": "blue", "level": 4, "hp": 52, "max_hp": 52},
		{"id": 4, "x": 8, "y": 3, "type": "warlock", "color": "blue", "level": 3, "hp": 40, "max_hp": 40},
	]


func _apply_proposed(model: RefCounted) -> void:
	var s: Dictionary = model.settings
	s["textures"] = {
		"grass": "res://assets/terrain/handpainted/grass_top.png",
		"rock": "res://assets/terrain/handpainted/rock_top.png",
		"sand": "res://assets/terrain/handpainted/sand_top.png",
		"water": "res://assets/terrain/handpainted/water_top.png",
	}
	# 顶面压到与装饰物调色板同一档：不再抢角色和高亮。
	s["top_tints"] = {"grass": "b9c4a4", "rock": "b4b9b6", "sand": "d8c9a6", "water": "9fc3c9"}
	s["rim_depth"] = 0.13
	s["rim_colors"] = {"grass": "3f5230", "rock": "4d5753", "sand": "8a7148", "water": "2c5559"}
	s["base_height"] = -1.5


func _retint_materials(terrain: Node3D) -> void:
	# 侧面与顶面同源后，只做明度统一：侧面压暗一档，避免顶亮侧暗的断层。
	for key in terrain.side_materials:
		var side: StandardMaterial3D = terrain.side_materials[key]
		side.albedo_color = Color(0.82, 0.84, 0.86)


func _add_ground_shadows(terrain: Node3D) -> void:
	# 单位脚下加一块柔和暗盘，解决“贴纸浮在舞台上”的观感。
	var shadow_material := StandardMaterial3D.new()
	shadow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_material.albedo_color = Color(0.05, 0.07, 0.06, 0.42)
	shadow_material.albedo_texture = _radial_alpha()
	for anchor in terrain.contents.units.get_children():
		var disc := MeshInstance3D.new()
		var mesh := PlaneMesh.new()
		mesh.size = Vector2(0.78, 0.78)
		disc.mesh = mesh
		disc.material_override = shadow_material
		disc.position = Vector3(0, 0.012, 0)
		anchor.add_child(disc)


func _radial_alpha() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))
	gradient.add_point(0.55, Color(1, 1, 1, 0.75))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 128
	texture.height = 128
	return texture


func _setup_world(stage: Node3D, variant: String) -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("172633") if variant == "current" else Color("1b2a33")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c6d9e7")
	environment.ambient_light_energy = 0.45 if variant == "current" else 0.52
	if variant == "proposed":
		environment.fog_enabled = true
		environment.fog_light_color = Color("27404d")
		environment.fog_density = 0.006
	world.environment = environment
	stage.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 0.85 if variant == "current" else 0.95
	sun.shadow_enabled = true
	stage.add_child(sun)
