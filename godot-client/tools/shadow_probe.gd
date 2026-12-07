extends SceneTree
## shadow_probe.gd — 临时工具：检查单位接地阴影节点是否真的建出来、材质是否真的可见。
## 用法：godot --path godot-client --rendering-method gl_compatibility --script res://tools/shadow_probe.gd
## 环境变量：BB_PROBE_SHOT=输出 PNG；BB_PROBE_MODE=red|notex|gradtex（调试材质）

const Model = preload("res://demos/height_map/map_model.gd")
const View = preload("res://scripts/board/height_map/terrain_view.gd")
const OrbitCamera = preload("res://scripts/board/height_map/orbit_camera.gd")


func _initialize() -> void:
	call_deferred("run")
	create_timer(60).timeout.connect(func(): push_error("[shadow-probe] timeout"); quit(1))


func run() -> void:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://scripts/board/height_map/geometry.json"))
	var model: RefCounted = Model.new(config)
	var err: String = model.import_standard()
	if not err.is_empty():
		push_error("[shadow-probe] import failed: " + err)
		quit(1)
		return
	var stage := Node3D.new()
	root.add_child(stage)
	_setup_world(stage)
	var terrain: Node3D = View.new()
	stage.add_child(terrain)
	terrain.setup(model)
	await process_frame
	var units_node: Node3D = terrain.contents.units
	var total := 0
	var with_shadow := 0
	var visible_shadow := 0
	var sample := {}
	var gradient_info := {}
	for anchor in units_node.get_children():
		total += 1
		var shadow := anchor.get_node_or_null("GroundShadow") as MeshInstance3D
		if shadow != null:
			with_shadow += 1
			if shadow.is_visible_in_tree():
				visible_shadow += 1
			if sample.is_empty():
				var mat := shadow.material_override as StandardMaterial3D
				sample = {
					"pos": str(shadow.position),
					"mesh_size": str((shadow.mesh as PlaneMesh).size),
					"transparency": str(mat.transparency),
					"shading": str(mat.shading_mode),
					"albedo": str(mat.albedo_color),
				}
				var tex := mat.albedo_texture as GradientTexture2D
				if tex != null:
					var gradient := tex.gradient
					var offsets := []
					var colors := []
					for i in gradient.get_point_count():
						offsets.append(gradient.get_offset(i))
						colors.append(str(gradient.get_color(i)))
					gradient_info = {
						"fill": str(tex.fill),
						"from": str(tex.fill_from),
						"to": str(tex.fill_to),
						"size": "%dx%d" % [tex.width, tex.height],
						"offsets": offsets,
						"colors": colors,
					}
	print("SHADOW_PROBE=" + JSON.stringify({
		"units": total,
		"with_shadow": with_shadow,
		"visible_shadow": visible_shadow,
		"sample": sample,
		"gradient": gradient_info,
	}))
	var shot := OS.get_environment("BB_PROBE_SHOT")
	if not shot.is_empty():
		var mode := OS.get_environment("BB_PROBE_MODE")
		if mode == "hide":
			for anchor in units_node.get_children():
				var hidden := anchor.get_node_or_null("GroundShadow") as MeshInstance3D
				if hidden != null:
					hidden.visible = false
		elif mode != "":
			var debug_material := StandardMaterial3D.new()
			debug_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			if mode == "red":
				debug_material.albedo_color = Color(1, 0, 0, 1)
			elif mode == "notex":
				debug_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				debug_material.albedo_color = Color(0, 0, 0, 0.45)
			elif mode == "gradtex":
				var gradient := Gradient.new()
				gradient.set_color(0, Color(1, 0, 0, 1))
				gradient.set_color(1, Color(1, 0, 0, 0))
				var texture := GradientTexture2D.new()
				texture.gradient = gradient
				texture.fill = GradientTexture2D.FILL_RADIAL
				texture.fill_from = Vector2(0.5, 0.5)
				texture.fill_to = Vector2(1.0, 0.5)
				texture.width = 128
				texture.height = 128
				debug_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				debug_material.albedo_color = Color(1, 1, 1, 1)
				debug_material.albedo_texture = texture
			for anchor in units_node.get_children():
				var shadow := anchor.get_node_or_null("GroundShadow") as MeshInstance3D
				if shadow != null:
					shadow.material_override = debug_material
		var camera: Camera3D = OrbitCamera.new()
		stage.add_child(camera)
		camera.setup(model.settings)
		camera.focus_on(model.surface(Vector2i(7, 7)))
		camera.pitch = 42.0
		camera.update_view()
		for i in 8:
			await process_frame
		RenderingServer.force_draw(true)
		await process_frame
		var image := root.get_texture().get_image()
		if image != null:
			image.save_png(shot)
			print("[shadow-probe] saved=" + shot + " mode=" + mode)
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
