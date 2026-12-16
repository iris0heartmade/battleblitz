extends SceneTree
## 模型陈列室：把 detail_models 里的全部地形装饰与建筑变体摆出来，真实 GPU 渲染并保存 PNG。
## 用法：godot --path godot-client --rendering-method gl_compatibility --script res://tools/model_gallery_screenshot.gd
## 输出：res://screenshots/model_gallery/*.png（属生成产物，不入库）

const DetailModels = preload("res://scripts/board/height_map/detail_models.gd")
const OUT_DIR := "res://screenshots/model_gallery"
const TILE_COLORS := {"grass": "6f8a4a", "rock": "6d7674", "sand": "c9ad77", "water": "3f7a80"}

var stage: Node3D
var models: RefCounted
var camera: Camera3D
var items: Node3D

func _initialize() -> void:
	call_deferred("run")
	create_timer(180).timeout.connect(func(): push_error("[gallery] timeout"); quit(1))

func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	stage = Node3D.new()
	root.add_child(stage)
	_setup_world()
	models = DetailModels.new(stage)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(camera)
	camera.current = true
	for kind in ["grass", "rock", "sand", "water"]:
		var variants: Array = models.settings.terrains[kind].variants
		for i in variants.size():
			_stats("detail/%s" % String(variants[i]), models._detail_mesh(kind, i))
		# 装饰在格子里只有 0.3 左右大，陈列时放大 2.4 倍便于看清轮廓。
		var chunk := 0
		for start in range(0, variants.size(), 4):
			_begin()
			var count := mini(4, variants.size() - start)
			for i in count:
				_tile(_slot(i), kind)
				_model(_slot(i), models._detail_mesh(kind, start + i), 2.4)
			await _capture("detail_%s_%d" % [kind, chunk], count, 32.0, 0.0)
			chunk += 1
	for group in [["castle", 2], ["village", 3], ["barracks", 2], ["forest", 3], ["misc", 9]]:
		var kind := String(group[0])
		_begin()
		var names: Array = []
		if kind == "misc":
			names = ["wall", "wall", "gate", "bridge", "road", "road", "stairs", "vault"]
			for i in names.size():
				_place_feature(i, String(names[i]), i)
		else:
			for i in int(group[1]):
				names.append(kind)
				_place_feature(i, kind, i)
		await _capture("feature_" + kind, names.size(), 30.0, 0.0)
		await _capture("feature_" + kind + "_yaw45", names.size(), 30.0, 45.0)
	print("[gallery] cached_meshes=%d" % models.meshes.size())
	quit(0)

func _begin() -> void:
	if items != null:
		items.free()
	items = Node3D.new()
	stage.add_child(items)

func _slot(index: int) -> Vector3:
	return Vector3(float(index) * 1.2, 0, 0)

func _tile(at: Vector3, kind: String) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.0, 0.3, 1.0)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(String(TILE_COLORS.get(kind, "6f8a4a")))
	material.roughness = 0.95
	node.material_override = material
	node.position = at + Vector3(0, -0.15, 0)
	items.add_child(node)

func _model(at: Vector3, mesh: ArrayMesh, zoom: float = 1.0) -> void:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.scale = Vector3.ONE * zoom
	items.add_child(node)

func _place_feature(index: int, kind: String, variant: int) -> void:
	_tile(_slot(index), "grass")
	var anchor := Node3D.new()
	anchor.position = _slot(index)
	items.add_child(anchor)
	models.feature(anchor, kind, Color("d75b5a"), variant)

func _stats(label: String, mesh: ArrayMesh) -> void:
	var vertices := 0
	for s in mesh.get_surface_count():
		vertices += mesh.surface_get_array_len(s)
	print("[gallery] %s surfaces=%d triangles=%d" % [label, mesh.get_surface_count(), vertices / 3])

func _capture(shot: String, count: int, pitch: float, yaw: float) -> void:
	var center := Vector3(float(count - 1) * 0.6, 0.25, 0.0)
	camera.size = maxf(2.6, float(count) * 1.2 * 9.0 / 16.0 * 1.08)
	camera.rotation_degrees = Vector3(-pitch, yaw, 0)
	camera.position = center + camera.transform.basis.z * 30.0
	for i in 4:
		await process_frame
	RenderingServer.force_draw(true)
	await process_frame
	var image := root.get_texture().get_image()
	if image == null:
		push_error("[gallery] viewport image unavailable")
		quit(1)
		return
	var path := OUT_DIR + "/" + shot + ".png"
	if image.save_png(path) != OK:
		push_error("[gallery] save failed: " + path)
		quit(1)
		return
	print("[gallery] saved=%s size=%s" % [path, str(image.get_size())])

func _setup_world() -> void:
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
