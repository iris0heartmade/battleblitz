extends RefCounted
## 剑与魔法风格的程序化模型库：地形小装饰、树木、岩石、建筑与魔法物件。
##
## 每个模型都合并成一个顶点色网格（见 mesh_kit.gd），并按“种类 + 变体”缓存，
## 所以整张地图成百上千个装饰只占用几十个网格资源，重建也很快。
## 配色、密度、变体与权重都在 detail_models.json 里，改美术不需要动代码。

const MeshKit = preload("res://scripts/board/height_map/mesh_kit.gd")

var host: Node
var settings: Dictionary
var meshes: Dictionary = {}
var lit_material: StandardMaterial3D
var glow_material: StandardMaterial3D

func _init(owner_node: Node) -> void:
	host = owner_node
	settings = JSON.parse_string(FileAccess.get_file_as_string("res://scripts/board/height_map/detail_models.json"))
	lit_material = StandardMaterial3D.new()
	lit_material.vertex_color_use_as_albedo = true
	lit_material.vertex_color_is_srgb = true
	lit_material.roughness = 0.95
	glow_material = StandardMaterial3D.new()
	glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_material.vertex_color_use_as_albedo = true
	glow_material.vertex_color_is_srgb = true

func color(key: String) -> Color:
	return Color(String(settings.palette.get(key, "ff00ff")))

## 装饰只铺在没有建筑的格子上，位置固定在格子边缘一圈，不遮挡站在格心的单位。
func rebuild(root: Node3D, model: RefCounted) -> void:
	for child in root.get_children():
		child.free()
	var cell_size := float(model.settings.cell_size)
	var radius := float(settings.edge_radius)
	for y in model.size().y:
		for x in model.size().x:
			var p := Vector2i(x, y)
			var cell: Dictionary = model.cell(p)
			if not String(cell.get("feature", "")).is_empty():
				continue
			var kind := String(cell.terrain)
			if not settings.terrains.has(kind):
				continue
			var profile: Dictionary = settings.terrains[kind]
			var seed_value := posmod((x * 73856093) ^ (y * 19349663), 2147483647)
			if seed_value % 100 >= int(profile.density):
				continue
			var anchor := Node3D.new()
			anchor.name = "Detail_%d_%d" % [x, y]
			anchor.set_meta("cell", p)
			var turn := float(seed_value % 360) * PI / 180.0
			anchor.position = model.surface(p) + Vector3(cos(turn) * radius, 0, sin(turn) * radius) * cell_size
			anchor.scale = Vector3.ONE * cell_size
			root.add_child(anchor)
			var node := MeshInstance3D.new()
			node.name = "Model"
			node.mesh = _detail_mesh(kind, _pick(profile.get("weights", []), seed_value >> 7))
			node.rotation.y = float((seed_value >> 3) % 360) * PI / 180.0
			node.scale = Vector3.ONE * (0.85 + float(seed_value % 31) / 100.0)
			anchor.add_child(node)

## 建筑、森林、道路等格子内容；banner 是占领方的旗帜颜色。
func feature(parent: Node3D, kind: String, banner: Color, seed_value: int) -> void:
	if not settings.features.has(kind):
		return
	var profile: Dictionary = settings.features[kind]
	var variant := posmod(seed_value, int(profile.get("variants", 1)))
	var key := "feature:%s:%d:%s" % [kind, variant, banner.to_html(false)]
	if not meshes.has(key):
		var kit := MeshKit.new(_seed(key))
		_build_feature(kit, kind, variant)
		meshes[key] = _finish(kit)
	var node := MeshInstance3D.new()
	node.name = "Model"
	node.mesh = meshes[key]
	parent.add_child(node)
	if bool(profile.get("banner", false)):
		_banner(parent, kind, banner)

func _banner(parent: Node3D, kind: String, cloth: Color) -> void:
	var key := "banner:%s:%s" % [kind, cloth.to_html(false)]
	if not meshes.has(key):
		var kit := MeshKit.new(_seed(key))
		var at := Vector3(0, 0, 0)
		match kind:
			"castle": at = Vector3(0, 0.86, -0.06)
			"village": at = Vector3(-0.19, 0.61, -0.17)
			"barracks": at = Vector3(0.36, 0.04, -0.1)
		_flag(kit, at, cloth)
		meshes[key] = _finish(kit)
	var holder := Node3D.new()
	holder.name = "OwnerFlag"
	holder.set_meta("color", cloth)
	var node := MeshInstance3D.new()
	node.name = "Model"
	node.mesh = meshes[key]
	holder.add_child(node)
	parent.add_child(holder)

func _flag(kit: MeshKit, at: Vector3, cloth: Color) -> void:
	kit.cylinder(at, 0.014, 0.011, 0.6, 6, color("timber_dark"), false, false, 0.05)
	kit.blob(at + Vector3.UP * 0.62, Vector3(0.022, 0.022, 0.022), color("gold"), 3, 6, 0.0)
	kit.box(at + Vector3(0.1, 0.575, 0), Vector3(0.2, 0.016, 0.016), color("timber_dark"), 0.0, 0.04)
	kit.box(at + Vector3(0.1, 0.5, 0), Vector3(0.18, 0.13, 0.012), cloth, 0.0, 0.04)
	kit.box(at + Vector3(0.2, 0.47, 0.004), Vector3(0.06, 0.09, 0.012), kit.scale_color(cloth, 0.82), 0.0, 0.04)

func _seed(key: String) -> int:
	return absi(key.hash()) % 2147483646 + 1

func _pick(weights: Array, roll: int) -> int:
	var total := 0
	for w in weights:
		total += int(w)
	if total <= 0:
		return 0
	var value := posmod(roll, total)
	var acc := 0
	for i in weights.size():
		acc += int(weights[i])
		if value < acc:
			return i
	return weights.size() - 1

func _detail_mesh(kind: String, variant: int) -> ArrayMesh:
	var key := "detail:%s:%d" % [kind, variant]
	if not meshes.has(key):
		var kit := MeshKit.new(_seed(key))
		_build_detail(kit, String(settings.terrains[kind].variants[variant]))
		meshes[key] = _finish(kit)
	return meshes[key]

func _finish(kit: MeshKit) -> ArrayMesh:
	var mesh := kit.build()
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, lit_material)
	if mesh.get_surface_count() > 1:
		mesh.surface_set_material(1, glow_material)
	return mesh

func _build_detail(kit: MeshKit, model: String) -> void:
	match model:
		"grass_tuft": _grass_tuft(kit)
		"grass_bush": _grass_bush(kit)
		"grass_flowers": _grass_flowers(kit)
		"grass_pebbles": _grass_pebbles(kit)
		"grass_mushrooms": _grass_mushrooms(kit, false)
		"grass_glowshrooms": _grass_mushrooms(kit, true)
		"grass_sapling": _grass_sapling(kit)
		"rock_boulders": _rock_boulders(kit)
		"rock_pile": _rock_pile(kit)
		"rock_slab": _rock_slab(kit)
		"rock_rubble": _rock_rubble(kit)
		"rock_crystal": _rock_crystal(kit)
		"rock_rune": _rock_rune(kit)
		"sand_dune": _sand_dune(kit)
		"sand_drygrass": _sand_drygrass(kit)
		"sand_pebbles": _sand_pebbles(kit)
		"sand_stump": _sand_stump(kit)
		"sand_buried": _sand_buried(kit)
		"water_reeds": _water_reeds(kit, false)
		"water_lily": _water_lily(kit, false)
		"water_stone": _water_stone(kit)
		"water_reeds_stone": _water_reeds(kit, true)
		"water_glowlily": _water_lily(kit, true)

# ── 通用零件 ────────────────────────────────────────────────────────────────

func _tuft(kit: MeshKit, at: Vector3, blades: int, spread: float, height: float, shade: Color) -> void:
	for i in blades:
		var angle := TAU * float(i) / float(blades) + kit.rng.randf_range(-0.4, 0.4)
		var dist := kit.rng.randf_range(0.0, spread)
		var base := at + Vector3(cos(angle) * dist, 0, sin(angle) * dist)
		var lean := Vector3(cos(angle), 0, sin(angle)) * height * 0.35
		kit.beam(base, base + Vector3.UP * height * kit.rng.randf_range(0.7, 1.15) + lean, 0.016, shade, 0.09)

func _pebble(kit: MeshKit, at: Vector3, radii: Vector3, shade: Color) -> void:
	kit.blob(at + Vector3(0, radii.y * 0.55, 0), radii, shade, 3, 6, 0.18, kit.scale_color(shade, 1.15))

func _mushroom(kit: MeshKit, at: Vector3, size: float, glow: bool) -> void:
	kit.cylinder(at, 0.014 * size, 0.011 * size, 0.055 * size, 6, color("mushroom_stem"), false, false, 0.04)
	var cap := color("glowshroom") if glow else color("mushroom_cap")
	kit.blob(at + Vector3(0, 0.06 * size, 0), Vector3(0.04, 0.022, 0.04) * size, cap, 3, 7, 0.1, kit.scale_color(cap, 1.2), glow)

func _crystal(kit: MeshKit, at: Vector3, radius: float, height: float, lean: Vector3) -> void:
	kit.cylinder(at, radius, radius * 0.82, height * 0.5, 6, color("crystal_dark"), false, false, 0.06, false, lean * 0.5)
	kit.cone(at + Vector3.UP * height * 0.5 + lean * 0.5, radius * 0.82, height * 0.5, 6, color("crystal"), true, lean * 0.5, 0.05)

func _rune_stone(kit: MeshKit, at: Vector3, height: float) -> void:
	var lean := Vector3(0.01, 0, 0.005)
	kit.cylinder(at, 0.075, 0.058, height, 6, color("stone"), true, false, 0.07, false, lean)
	kit.blob(at + Vector3.UP * height * 0.97 + lean * 0.97, Vector3(0.052, 0.026, 0.05), color("stone_light"), 3, 6, 0.12)
	# 符文刻在朝 +Z 的那个侧面上：六棱柱侧面中心距轴心是半径的 0.866 倍，
	# 石柱顶端有轻微倾斜，所以每一道刻痕都要按高度跟着偏移。
	var widths := [0.045, 0.028, 0.045]
	for i in 3:
		var t := 0.3 + 0.2 * float(i)
		var radius := lerpf(0.075, 0.058, t)
		var center := at + Vector3.UP * height * t + lean * t + Vector3((float(i) - 1.0) * 0.006, 0, radius * 0.866 + 0.003)
		kit.box(center, Vector3(widths[i], 0.014, 0.006), color("rune"), 0.0, 0.0, false, true)
	_pebble(kit, at + Vector3(0.09, 0, 0.03), Vector3(0.045, 0.03, 0.04), color("stone_dark"))
	_pebble(kit, at + Vector3(-0.08, 0, -0.04), Vector3(0.04, 0.026, 0.045), color("stone"))

func _bush(kit: MeshKit, at: Vector3, size: float) -> void:
	kit.blob(at + Vector3(0, 0.07, 0) * size, Vector3(0.12, 0.09, 0.11) * size, color("leaf"), 4, 8, 0.18, color("leaf_light"))
	kit.blob(at + Vector3(0.09, 0.05, 0.04) * size, Vector3(0.08, 0.06, 0.07) * size, color("leaf_dark"), 4, 7, 0.18, color("leaf"))
	kit.blob(at + Vector3(-0.07, 0.045, -0.05) * size, Vector3(0.07, 0.055, 0.07) * size, color("leaf"), 4, 7, 0.18, color("leaf_light"))

## 阔叶树：根盘 + 主干 + 三根分枝 + 多团树冠。
func _oak(kit: MeshKit, at: Vector3, height: float) -> void:
	var s := height / 0.85
	kit.cylinder(at, 0.07 * s, 0.045 * s, height * 0.1, 7, color("bark_dark"), false, false, 0.06)
	kit.cylinder(at + Vector3.UP * height * 0.08, 0.046 * s, 0.03 * s, height * 0.36, 7, color("bark"), false, false, 0.07)
	for i in 3:
		var angle := TAU * float(i) / 3.0 + kit.rng.randf_range(-0.5, 0.5)
		var from := at + Vector3.UP * height * 0.36
		kit.beam(from, from + Vector3(cos(angle) * 0.12, height * 0.16, sin(angle) * 0.12) * s, 0.03 * s, color("bark_dark"), 0.06)
	var crown := at + Vector3.UP * height * 0.72
	kit.blob(crown, Vector3(0.19, 0.15, 0.19) * s, color("leaf"), 5, 9, 0.18, color("leaf_light"))
	for i in 4:
		var angle := TAU * float(i) / 4.0 + kit.rng.randf_range(-0.5, 0.5)
		var offset := Vector3(cos(angle) * 0.15, kit.rng.randf_range(-0.06, 0.04), sin(angle) * 0.15) * s
		var shade := color("leaf_dark") if i % 2 == 0 else color("leaf")
		kit.blob(crown + offset, Vector3(0.12, 0.1, 0.12) * s, shade, 4, 8, 0.2, color("leaf_light"))
	kit.blob(crown + Vector3(0, 0.1, 0) * s, Vector3(0.12, 0.09, 0.12) * s, color("leaf_light"), 4, 8, 0.16, color("leaf_light"))

## 针叶树：四层收窄的锥形树冠，层层错开一点。
func _pine(kit: MeshKit, at: Vector3, height: float) -> void:
	var s := height / 0.85
	kit.cylinder(at, 0.04 * s, 0.026 * s, height * 0.28, 6, color("bark_dark"), false, false, 0.06)
	var tiers := 4
	for i in tiers:
		var t := float(i) / float(tiers)
		var lean := Vector3(kit.rng.randf_range(-0.012, 0.012), 0, kit.rng.randf_range(-0.012, 0.012))
		var shade := color("pine") if i % 2 == 0 else color("pine_dark")
		kit.cone(at + Vector3.UP * height * (0.16 + t * 0.6), (0.21 - t * 0.12) * s, height * 0.3, 7, shade, false, lean, 0.08)
	kit.cone(at + Vector3.UP * height * 0.86, 0.05 * s, height * 0.16, 6, color("pine_light"), false, Vector3.ZERO, 0.06)

func _brazier(kit: MeshKit, at: Vector3) -> void:
	for i in 3:
		var angle := TAU * float(i) / 3.0
		kit.beam(at + Vector3(cos(angle) * 0.03, 0, sin(angle) * 0.03), at + Vector3(cos(angle) * 0.015, 0.08, sin(angle) * 0.015), 0.01, color("iron"), 0.05)
	kit.cylinder(at + Vector3(0, 0.08, 0), 0.028, 0.045, 0.03, 7, color("iron_light"), false, true, 0.05)
	kit.cone(at + Vector3(0, 0.1, 0), 0.03, 0.07, 6, color("flame"), true, Vector3(0.005, 0, 0.0), 0.08)
	kit.cone(at + Vector3(0, 0.1, 0), 0.016, 0.045, 5, color("flame_core"), true, Vector3.ZERO, 0.05)

# ── 草地装饰 ────────────────────────────────────────────────────────────────

func _grass_tuft(kit: MeshKit) -> void:
	kit.blob(Vector3.ZERO, Vector3(0.11, 0.03, 0.09), color("turf"), 3, 7, 0.1)
	_tuft(kit, Vector3.ZERO, 7, 0.08, 0.14, color("grass"))
	_tuft(kit, Vector3(0.05, 0, -0.04), 3, 0.03, 0.1, color("grass_dark"))

func _grass_bush(kit: MeshKit) -> void:
	_bush(kit, Vector3.ZERO, 1.0)
	_tuft(kit, Vector3(0.1, 0, 0.08), 4, 0.04, 0.1, color("grass"))

func _grass_flowers(kit: MeshKit) -> void:
	var shades := ["flower_white", "flower_yellow", "flower_blue", "flower_red"]
	_tuft(kit, Vector3.ZERO, 5, 0.08, 0.11, color("grass"))
	for i in 5:
		var angle := TAU * float(i) / 5.0 + kit.rng.randf_range(-0.3, 0.3)
		var base := Vector3(cos(angle) * 0.07, 0, sin(angle) * 0.07)
		var height := kit.rng.randf_range(0.08, 0.13)
		kit.beam(base, base + Vector3.UP * height, 0.009, color("grass_dark"), 0.06)
		kit.blob(base + Vector3.UP * height, Vector3(0.024, 0.016, 0.024), color(shades[i % 4]), 3, 6, 0.1)
		kit.blob(base + Vector3.UP * (height + 0.008), Vector3(0.01, 0.008, 0.01), color("flower_yellow"), 2, 5, 0.0)

func _grass_pebbles(kit: MeshKit) -> void:
	_pebble(kit, Vector3.ZERO, Vector3(0.07, 0.045, 0.06), color("stone"))
	_pebble(kit, Vector3(0.09, 0, 0.04), Vector3(0.045, 0.03, 0.04), color("stone_light"))
	_pebble(kit, Vector3(-0.07, 0, 0.05), Vector3(0.035, 0.022, 0.03), color("stone_dark"))
	_tuft(kit, Vector3(-0.05, 0, -0.06), 4, 0.04, 0.1, color("grass"))

func _grass_mushrooms(kit: MeshKit, glow: bool) -> void:
	_mushroom(kit, Vector3.ZERO, 1.3, glow)
	_mushroom(kit, Vector3(0.07, 0, 0.03), 0.9, glow)
	_mushroom(kit, Vector3(-0.05, 0, 0.06), 0.7, glow)
	_tuft(kit, Vector3(0.02, 0, -0.07), 4, 0.04, 0.09, color("grass"))
	if glow:
		kit.ring(Vector3(0, 0.004, 0), 0.1, 0.125, color("rune"), 14, true)

func _grass_sapling(kit: MeshKit) -> void:
	kit.cylinder(Vector3.ZERO, 0.016, 0.01, 0.2, 6, color("bark"), false, false, 0.06, false, Vector3(0.02, 0, 0.01))
	kit.blob(Vector3(0.02, 0.22, 0.01), Vector3(0.08, 0.07, 0.08), color("leaf"), 4, 8, 0.2, color("leaf_light"))
	kit.blob(Vector3(-0.03, 0.16, -0.02), Vector3(0.055, 0.045, 0.055), color("leaf_dark"), 4, 7, 0.2, color("leaf"))
	_tuft(kit, Vector3(0.04, 0, 0.05), 3, 0.03, 0.08, color("grass"))

# ── 岩石装饰 ────────────────────────────────────────────────────────────────

func _rock_boulders(kit: MeshKit) -> void:
	kit.blob(Vector3(0, 0.06, 0), Vector3(0.12, 0.1, 0.1), color("stone"), 4, 7, 0.2, color("stone_light"))
	kit.blob(Vector3(0.11, 0.03, 0.05), Vector3(0.06, 0.045, 0.055), color("stone_dark"), 3, 6, 0.2, color("stone"))
	kit.blob(Vector3(-0.09, 0.025, -0.06), Vector3(0.05, 0.035, 0.045), color("stone_light"), 3, 6, 0.2, color("stone_light"))
	kit.blob(Vector3(0.02, 0.005, 0.11), Vector3(0.07, 0.015, 0.04), color("moss"), 2, 7, 0.15)

func _rock_pile(kit: MeshKit) -> void:
	kit.blob(Vector3(-0.04, 0.04, 0), Vector3(0.09, 0.06, 0.08), color("stone_dark"), 3, 7, 0.2, color("stone"))
	kit.blob(Vector3(0.07, 0.035, 0.04), Vector3(0.07, 0.05, 0.065), color("stone"), 3, 6, 0.2, color("stone_light"))
	kit.blob(Vector3(0.02, 0.1, 0.01), Vector3(0.055, 0.04, 0.05), color("stone_light"), 3, 6, 0.2, color("stone_light"))
	kit.blob(Vector3(-0.1, 0.02, 0.08), Vector3(0.04, 0.028, 0.035), color("stone"), 3, 6, 0.2, color("stone_light"))
	kit.blob(Vector3(0.1, 0.012, -0.07), Vector3(0.035, 0.02, 0.03), color("stone_dark"), 3, 6, 0.2, color("stone"))

func _rock_slab(kit: MeshKit) -> void:
	kit.box(Vector3(0, 0.02, 0), Vector3(0.24, 0.04, 0.17), color("stone_light"), 0.4, 0.08)
	kit.box(Vector3(0.03, 0.045, -0.02), Vector3(0.15, 0.03, 0.1), color("stone"), 0.9, 0.08)
	_pebble(kit, Vector3(-0.12, 0, 0.08), Vector3(0.04, 0.025, 0.035), color("stone_dark"))
	kit.blob(Vector3(0.1, 0.006, 0.1), Vector3(0.06, 0.012, 0.035), color("moss"), 2, 7, 0.15)

func _rock_rubble(kit: MeshKit) -> void:
	for i in 6:
		var angle := TAU * float(i) / 6.0 + kit.rng.randf_range(-0.4, 0.4)
		var dist := kit.rng.randf_range(0.03, 0.11)
		var size := kit.rng.randf_range(0.022, 0.042)
		var shade := color("stone") if i % 2 == 0 else color("stone_light")
		_pebble(kit, Vector3(cos(angle) * dist, 0, sin(angle) * dist), Vector3(size, size * 0.7, size * 0.9), shade)
	kit.beam(Vector3(-0.1, 0.012, -0.05), Vector3(0.08, 0.03, 0.06), 0.014, color("bark_dark"), 0.06)

func _rock_crystal(kit: MeshKit) -> void:
	kit.blob(Vector3(0, 0.02, 0), Vector3(0.1, 0.04, 0.09), color("stone_dark"), 3, 7, 0.2, color("stone"))
	_crystal(kit, Vector3(0, 0.02, 0), 0.034, 0.2, Vector3(0.01, 0, 0.0))
	_crystal(kit, Vector3(0.06, 0.02, 0.02), 0.026, 0.14, Vector3(0.04, 0, 0.01))
	_crystal(kit, Vector3(-0.055, 0.02, 0.03), 0.024, 0.12, Vector3(-0.04, 0, 0.02))
	_crystal(kit, Vector3(0.01, 0.02, -0.06), 0.02, 0.09, Vector3(0.0, 0, -0.03))

func _rock_rune(kit: MeshKit) -> void:
	_rune_stone(kit, Vector3.ZERO, 0.24)

# ── 沙地装饰 ────────────────────────────────────────────────────────────────

func _sand_dune(kit: MeshKit) -> void:
	kit.blob(Vector3.ZERO, Vector3(0.15, 0.04, 0.1), color("sand"), 3, 8, 0.1, color("sand"))
	kit.blob(Vector3(0.05, 0.0, 0.08), Vector3(0.09, 0.022, 0.05), color("sand_dark"), 2, 7, 0.12, color("sand"))
	_pebble(kit, Vector3(-0.09, 0, 0.07), Vector3(0.03, 0.018, 0.026), color("sandstone"))

func _sand_drygrass(kit: MeshKit) -> void:
	_tuft(kit, Vector3.ZERO, 7, 0.07, 0.15, color("dry_grass"))
	_tuft(kit, Vector3(0.08, 0, -0.05), 4, 0.04, 0.1, color("straw"))
	_pebble(kit, Vector3(-0.08, 0, 0.05), Vector3(0.03, 0.018, 0.028), color("sandstone"))

func _sand_pebbles(kit: MeshKit) -> void:
	for i in 5:
		var angle := TAU * float(i) / 5.0 + kit.rng.randf_range(-0.3, 0.3)
		var dist := kit.rng.randf_range(0.03, 0.1)
		var size := kit.rng.randf_range(0.02, 0.04)
		var shade := color("sandstone") if i % 2 == 0 else color("stone_light")
		_pebble(kit, Vector3(cos(angle) * dist, 0, sin(angle) * dist), Vector3(size, size * 0.65, size * 0.85), shade)
	kit.blob(Vector3(0.02, 0.01, 0.01), Vector3(0.03, 0.012, 0.025), color("shell"), 2, 6, 0.1)

func _sand_stump(kit: MeshKit) -> void:
	kit.cylinder(Vector3.ZERO, 0.06, 0.045, 0.09, 7, color("bark_dark"), true, false, 0.07)
	kit.cylinder(Vector3(0, 0.09, 0), 0.045, 0.045, 0.004, 7, color("bark_light"), true, false, 0.05)
	kit.beam(Vector3(0.03, 0.06, 0), Vector3(0.11, 0.13, 0.03), 0.016, color("bark_dark"), 0.06)
	kit.beam(Vector3(-0.02, 0.05, 0.02), Vector3(-0.09, 0.1, 0.06), 0.014, color("bark"), 0.06)
	_tuft(kit, Vector3(-0.07, 0, -0.06), 4, 0.04, 0.1, color("dry_grass"))

func _sand_buried(kit: MeshKit) -> void:
	kit.blob(Vector3.ZERO, Vector3(0.13, 0.035, 0.1), color("sand"), 3, 8, 0.1, color("sand"))
	kit.blob(Vector3(0.02, 0.03, 0), Vector3(0.08, 0.06, 0.07), color("stone"), 4, 7, 0.2, color("stone_light"))
	_pebble(kit, Vector3(-0.09, 0, 0.06), Vector3(0.03, 0.02, 0.03), color("sandstone"))

# ── 水面装饰 ────────────────────────────────────────────────────────────────

func _water_reeds(kit: MeshKit, with_stone: bool) -> void:
	for i in 6:
		var angle := TAU * float(i) / 6.0 + kit.rng.randf_range(-0.3, 0.3)
		var dist := kit.rng.randf_range(0.02, 0.09)
		var base := Vector3(cos(angle) * dist, -0.01, sin(angle) * dist)
		var height := kit.rng.randf_range(0.14, 0.24)
		var lean := Vector3(cos(angle), 0, sin(angle)) * 0.03
		kit.beam(base, base + Vector3.UP * height + lean, 0.011, color("reed"), 0.08)
		if i % 2 == 0:
			kit.blob(base + Vector3.UP * height + lean, Vector3(0.014, 0.035, 0.014), color("reed_head"), 3, 6, 0.1)
	if with_stone:
		kit.blob(Vector3(0.1, 0.01, -0.05), Vector3(0.07, 0.05, 0.06), color("stone"), 3, 7, 0.2, color("stone_light"))
		kit.ring(Vector3(0.1, 0.006, -0.05), 0.075, 0.09, color("ripple"), 12)

func _water_lily(kit: MeshKit, glow: bool) -> void:
	for i in 3:
		var angle := TAU * float(i) / 3.0 + kit.rng.randf_range(-0.4, 0.4)
		var at := Vector3(cos(angle) * 0.07, 0.006, sin(angle) * 0.07)
		kit.disc(at, kit.rng.randf_range(0.045, 0.065), color("lily") if i % 2 == 0 else color("lily_dark"), 9)
	var bloom := color("glowlily") if glow else color("lily_flower")
	kit.blob(Vector3(0, 0.03, 0), Vector3(0.03, 0.02, 0.03), bloom, 3, 7, 0.15, kit.scale_color(bloom, 1.15), glow)
	kit.blob(Vector3(0, 0.045, 0), Vector3(0.012, 0.012, 0.012), color("flower_yellow"), 2, 5, 0.0, Color(0, 0, 0, 0), glow)
	if glow:
		kit.ring(Vector3(0, 0.008, 0), 0.09, 0.105, color("glowlily"), 14, true)

func _water_stone(kit: MeshKit) -> void:
	kit.blob(Vector3(0, 0.02, 0), Vector3(0.09, 0.07, 0.08), color("stone"), 4, 7, 0.2, color("stone_light"))
	kit.blob(Vector3(0.1, 0.005, 0.05), Vector3(0.04, 0.03, 0.04), color("stone_dark"), 3, 6, 0.2, color("stone"))
	kit.ring(Vector3(0, 0.005, 0), 0.11, 0.125, color("ripple"), 14)
	kit.ring(Vector3(0, 0.005, 0), 0.15, 0.16, color("ripple"), 16)

# ── 建筑与地貌 ──────────────────────────────────────────────────────────────

func _build_feature(kit: MeshKit, kind: String, variant: int) -> void:
	match kind:
		"castle": _castle(kit, variant)
		"village": _village(kit, variant)
		"barracks": _barracks(kit, variant)
		"forest": _forest(kit, variant)
		"wall": _wall(kit, variant)
		"gate": _gate(kit)
		"bridge": _bridge(kit)
		"road": _road(kit, variant)
		"stairs": _stairs(kit)
		"vault": _vault(kit)

## 城堡：石台、幕墙、四角塔楼、砖砌主楼与瓦顶、城门与火盆。
func _castle(kit: MeshKit, variant: int) -> void:
	var stone := color("stone")
	var wall_color := color("wall")
	var tile := color("tile") if variant == 0 else color("tile_dark")
	kit.box(Vector3(0, 0.03, 0), Vector3(0.92, 0.06, 0.92), stone, 0.0, 0.06)
	kit.box(Vector3(0, 0.045, 0.42), Vector3(0.3, 0.09, 0.1), color("stone_light"), 0.0, 0.06)
	for z in [-0.35, 0.35]:
		kit.wall(Vector3(0, 0.17, z), Vector3(0.5, 0.22, 0.07), wall_color, 4, 6, 0.0, 0.08)
		kit.crenellations(Vector3(0, 0.28, z), 0.5, 0.07, color("stone_light"), 5, 2, Vector3(0.06, 0.05, 0.07))
	for x in [-0.35, 0.35]:
		kit.wall(Vector3(x, 0.17, 0), Vector3(0.07, 0.22, 0.5), wall_color, 4, 6, 0.0, 0.08)
	var keep := Vector3(0, 0.06, -0.06)
	kit.wall(keep + Vector3(0, 0.26, 0), Vector3(0.44, 0.52, 0.4), wall_color, 7, 6, 0.0, 0.08)
	kit.box(keep + Vector3(0, 0.54, 0), Vector3(0.48, 0.04, 0.44), color("stone_light"), 0.0, 0.05)
	kit.roof_layers(keep + Vector3(0, 0.56, 0), 0.42, 0.24, 0.38, tile, 3, 0.0, color("timber_dark"))
	for x in [-0.12, 0.12]:
		kit.box(keep + Vector3(x, 0.34, 0.202), Vector3(0.05, 0.09, 0.012), color("window_glow"), 0.0, 0.0, false, true)
	for side in [-1.0, 1.0]:
		kit.box(keep + Vector3(side * 0.222, 0.34, 0.0), Vector3(0.012, 0.09, 0.06), color("window_glow"), 0.0, 0.0, false, true)
	kit.box(Vector3(0, 0.17, 0.39), Vector3(0.16, 0.22, 0.03), color("door"), 0.0, 0.05)
	kit.box(Vector3(0, 0.3, 0.4), Vector3(0.24, 0.05, 0.05), color("stone_light"), 0.0, 0.05)
	for y in [0.12, 0.22]:
		kit.box(Vector3(0, y, 0.408), Vector3(0.17, 0.014, 0.012), color("iron"), 0.0, 0.04)
	for x in [-0.34, 0.34]:
		for z in [-0.34, 0.34]:
			kit.cylinder(Vector3(x, 0.06, z), 0.115, 0.105, 0.5, 8, stone, true, false, 0.07)
			kit.cylinder(Vector3(x, 0.56, z), 0.13, 0.13, 0.05, 8, color("stone_light"), true, false, 0.05)
			kit.crown(Vector3(x, 0.61, z), 0.115, 6, color("stone_light"))
			kit.cone(Vector3(x, 0.64, z), 0.125, 0.2, 8, tile, false, Vector3.ZERO, 0.07)
			kit.box(Vector3(x, 0.36, z + 0.108), Vector3(0.03, 0.06, 0.012), color("window_glow"), 0.0, 0.0, false, true)
			kit.box(Vector3(x + 0.108, 0.36, z), Vector3(0.012, 0.06, 0.03), color("window_glow"), 0.0, 0.0, false, true)
	_brazier(kit, Vector3(-0.2, 0.06, 0.4))
	_brazier(kit, Vector3(0.2, 0.06, 0.4))

## 民居：石基、灰泥墙、木框架、分层屋顶、烟囱、门窗。
func _house(kit: MeshKit, at: Vector3, s: float, thatch: bool, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	kit.box(at + Vector3(0, 0.03, 0) * s, Vector3(0.44, 0.06, 0.4) * s, color("stone"), yaw, 0.06)
	kit.box(at + Vector3(0, 0.19, 0) * s, Vector3(0.4, 0.26, 0.36) * s, color("plaster"), yaw, 0.04)
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			kit.box(at + basis * (Vector3(x * 0.2, 0.19, z * 0.18) * s), Vector3(0.03, 0.26, 0.03) * s, color("timber"), yaw, 0.05)
	for z in [-1.0, 1.0]:
		kit.box(at + basis * (Vector3(0, 0.31, z * 0.18) * s), Vector3(0.42, 0.025, 0.02) * s, color("timber"), yaw, 0.05)
	var roof := color("thatch") if thatch else color("tile")
	kit.roof_layers(at + Vector3(0, 0.32, 0) * s, 0.5 * s, 0.26 * s, 0.46 * s, roof, 3, yaw, color("timber"))
	kit.box(at + Vector3(0, 0.585, 0) * s, Vector3(0.035, 0.03, 0.5) * s, color("roof_trim"), yaw, 0.05)
	kit.box(at + basis * (Vector3(-0.13, 0.5, -0.08) * s), Vector3(0.07, 0.2, 0.07) * s, color("stone"), yaw, 0.06)
	kit.box(at + basis * (Vector3(-0.13, 0.61, -0.08) * s), Vector3(0.09, 0.025, 0.09) * s, color("stone_dark"), yaw, 0.05)
	kit.box(at + basis * (Vector3(0.02, 0.15, 0.185) * s), Vector3(0.09, 0.17, 0.02) * s, color("door"), yaw, 0.04)
	kit.box(at + basis * (Vector3(0.02, 0.06, 0.215) * s), Vector3(0.14, 0.03, 0.07) * s, color("stone_light"), yaw, 0.05)
	kit.box(at + basis * (Vector3(-0.12, 0.2, 0.185) * s), Vector3(0.07, 0.07, 0.02) * s, color("window_glow"), yaw, 0.0, false, true)
	kit.box(at + basis * (Vector3(-0.12, 0.2, 0.182) * s), Vector3(0.09, 0.015, 0.015) * s, color("timber"), yaw, 0.04)
	kit.box(at + basis * (Vector3(0.2, 0.2, 0.0) * s), Vector3(0.02, 0.07, 0.08) * s, color("window_glow"), yaw, 0.0, false, true)

func _well(kit: MeshKit, at: Vector3) -> void:
	kit.cylinder(at, 0.09, 0.09, 0.07, 10, color("stone"), false, false, 0.06)
	kit.ring(at + Vector3(0, 0.07, 0), 0.06, 0.095, color("stone_light"), 10)
	kit.disc(at + Vector3(0, 0.05, 0), 0.062, color("water_dark"), 10)
	for x in [-1.0, 1.0]:
		kit.box(at + Vector3(x * 0.08, 0.13, 0), Vector3(0.02, 0.26, 0.02), color("timber"), 0.0, 0.05)
	kit.box(at + Vector3(0, 0.25, 0), Vector3(0.2, 0.02, 0.02), color("timber_dark"), 0.0, 0.05)
	kit.gable(at + Vector3(0, 0.26, 0), 0.24, 0.08, 0.16, color("tile"), 0.0, 0.06, color("timber"))
	kit.cylinder(at + Vector3(0, 0.12, 0), 0.022, 0.026, 0.04, 6, color("plank"), true, false, 0.05)

func _fence(kit: MeshKit, from: Vector3, to: Vector3, posts: int) -> void:
	for i in posts + 1:
		var at := from.lerp(to, float(i) / float(posts))
		kit.box(at + Vector3(0, 0.05, 0), Vector3(0.022, 0.1, 0.022), color("timber"), 0.0, 0.06)
	kit.beam(from + Vector3(0, 0.075, 0), to + Vector3(0, 0.075, 0), 0.014, color("plank"), 0.06)
	kit.beam(from + Vector3(0, 0.035, 0), to + Vector3(0, 0.035, 0), 0.014, color("plank"), 0.06)

func _haystack(kit: MeshKit, at: Vector3) -> void:
	kit.blob(at + Vector3(0, 0.05, 0), Vector3(0.08, 0.07, 0.08), color("hay"), 4, 8, 0.14, color("straw"))
	kit.cone(at + Vector3(0, 0.1, 0), 0.05, 0.06, 7, color("straw"), false, Vector3.ZERO, 0.08)

func _barrel(kit: MeshKit, at: Vector3) -> void:
	kit.cylinder(at, 0.032, 0.036, 0.045, 8, color("plank"), false, false, 0.06)
	kit.cylinder(at + Vector3(0, 0.045, 0), 0.036, 0.03, 0.04, 8, color("plank"), true, false, 0.06)
	kit.cylinder(at + Vector3(0, 0.02, 0), 0.037, 0.037, 0.01, 8, color("iron"), false, false, 0.04)
	kit.cylinder(at + Vector3(0, 0.06, 0), 0.037, 0.037, 0.01, 8, color("iron"), false, false, 0.04)

## 村庄：两三间民居加水井、栅栏、草垛、木桶和火盆。
func _village(kit: MeshKit, variant: int) -> void:
	kit.box(Vector3(0, 0.015, 0), Vector3(0.9, 0.03, 0.9), color("dirt"), 0.0, 0.06)
	_house(kit, Vector3(-0.19, 0.03, -0.17), 0.95, variant != 1, 0.0)
	_house(kit, Vector3(0.22, 0.03, -0.2), 0.72, variant == 1, PI * 0.5)
	if variant == 2:
		_house(kit, Vector3(-0.2, 0.03, 0.2), 0.66, true, 0.0)
	else:
		_well(kit, Vector3(-0.22, 0.03, 0.22))
	_fence(kit, Vector3(-0.42, 0.03, 0.02), Vector3(-0.42, 0.03, 0.42), 4)
	_haystack(kit, Vector3(0.32, 0.03, 0.34))
	_barrel(kit, Vector3(0.08, 0.03, 0.33))
	_brazier(kit, Vector3(0.36, 0.03, 0.05))

func _training_dummy(kit: MeshKit, at: Vector3) -> void:
	kit.beam(at, at + Vector3.UP * 0.26, 0.02, color("timber"), 0.05)
	kit.beam(at + Vector3(-0.09, 0.18, 0), at + Vector3(0.09, 0.18, 0), 0.016, color("timber"), 0.05)
	kit.blob(at + Vector3(0, 0.16, 0), Vector3(0.05, 0.07, 0.045), color("straw"), 4, 7, 0.14, color("hay"))
	kit.blob(at + Vector3(0, 0.27, 0), Vector3(0.035, 0.035, 0.035), color("canvas"), 3, 6, 0.1)
	kit.box(at + Vector3(0, 0.17, 0.05), Vector3(0.07, 0.09, 0.012), color("tile"), 0.0, 0.05)

func _weapon_rack(kit: MeshKit, at: Vector3) -> void:
	for x in [-0.07, 0.07]:
		kit.box(at + Vector3(x, 0.09, 0), Vector3(0.018, 0.18, 0.018), color("timber"), 0.0, 0.05)
	kit.box(at + Vector3(0, 0.15, 0), Vector3(0.18, 0.016, 0.016), color("timber_dark"), 0.0, 0.05)
	kit.box(at + Vector3(0, 0.06, 0), Vector3(0.18, 0.016, 0.016), color("timber_dark"), 0.0, 0.05)
	for i in 3:
		var x := -0.045 + float(i) * 0.045
		kit.beam(at + Vector3(x, 0.0, 0.02), at + Vector3(x, 0.3, -0.01), 0.01, color("plank"), 0.05)
		kit.cone(at + Vector3(x, 0.3, -0.01), 0.012, 0.05, 5, color("iron_light"), false, Vector3.ZERO, 0.05)

## 佣兵站：军帐、训练靶或武器架、木箱、火盆与木栅。
func _barracks(kit: MeshKit, variant: int) -> void:
	kit.box(Vector3(0, 0.02, 0), Vector3(0.9, 0.04, 0.9), color("dirt"), 0.0, 0.06)
	var tent := Vector3(-0.12, 0.04, -0.14)
	kit.box(tent + Vector3(0, 0.04, 0), Vector3(0.5, 0.08, 0.54), color("canvas_dark"), 0.0, 0.05)
	kit.gable(tent + Vector3(0, 0.08, 0), 0.5, 0.3, 0.54, color("canvas"), 0.0, 0.05, color("canvas_dark"))
	kit.box(tent + Vector3(0, 0.385, 0), Vector3(0.03, 0.03, 0.6), color("timber_dark"), 0.0, 0.05)
	kit.box(tent + Vector3(0, 0.13, 0.272), Vector3(0.15, 0.2, 0.02), color("door"), 0.0, 0.04)
	kit.box(tent + Vector3(-0.1, 0.13, 0.28), Vector3(0.05, 0.2, 0.02), color("canvas_dark"), 0.35, 0.04)
	kit.box(tent + Vector3(0.1, 0.13, 0.28), Vector3(0.05, 0.2, 0.02), color("canvas_dark"), -0.35, 0.04)
	for side in [-1.0, 1.0]:
		var pole := tent + Vector3(0, 0, side * 0.3)
		kit.beam(pole, pole + Vector3.UP * 0.4, 0.022, color("timber"), 0.05)
		for x in [-1.0, 1.0]:
			kit.beam(pole + Vector3(0, 0.38, 0), pole + Vector3(x * 0.16, 0.0, side * 0.08), 0.008, color("rope"), 0.05)
	if variant == 0:
		_training_dummy(kit, Vector3(0.28, 0.04, 0.18))
	else:
		_weapon_rack(kit, Vector3(0.3, 0.04, 0.16))
	kit.box(Vector3(0.3, 0.09, -0.28), Vector3(0.14, 0.1, 0.14), color("plank"), 0.3, 0.06)
	kit.box(Vector3(0.3, 0.09, -0.28), Vector3(0.15, 0.02, 0.15), color("iron"), 0.3, 0.04)
	_brazier(kit, Vector3(0.02, 0.04, 0.3))
	for i in 5:
		var at := Vector3(-0.4 + float(i) * 0.13, 0.04, -0.42)
		kit.cylinder(at, 0.022, 0.018, 0.16, 6, color("timber"), false, false, 0.07)
		kit.cone(at + Vector3(0, 0.16, 0), 0.02, 0.05, 6, color("plank"), false, Vector3.ZERO, 0.06)

## 森林：三棵树混搭阔叶与针叶，树下有灌木、蘑菇和倒木。
func _forest(kit: MeshKit, variant: int) -> void:
	match variant:
		0:
			_oak(kit, Vector3(-0.2, 0, -0.2), 0.95)
			_pine(kit, Vector3(0.2, 0, -0.16), 0.9)
			_oak(kit, Vector3(-0.18, 0, 0.18), 0.62)
		1:
			_pine(kit, Vector3(-0.2, 0, -0.2), 1.0)
			_pine(kit, Vector3(0.2, 0, -0.18), 0.8)
			_pine(kit, Vector3(-0.16, 0, 0.2), 0.62)
		_:
			_oak(kit, Vector3(-0.18, 0, -0.18), 1.0)
			_oak(kit, Vector3(0.2, 0, -0.2), 0.75)
			_pine(kit, Vector3(-0.2, 0, 0.18), 0.7)
	_bush(kit, Vector3(0.32, 0, 0.02), 0.75)
	_mushroom(kit, Vector3(0.02, 0, 0.1), 1.1, false)
	kit.beam(Vector3(-0.08, 0.03, 0.34), Vector3(0.12, 0.03, 0.3), 0.05, color("bark"), 0.07)
	_tuft(kit, Vector3(0.1, 0, 0.24), 4, 0.05, 0.1, color("grass"))

## 城墙：基座、砖砌墙身、走道、垛口和火把。
func _wall(kit: MeshKit, variant: int) -> void:
	var wall_color := color("wall") if variant == 0 else color("stone_light")
	kit.box(Vector3(0, 0.04, 0), Vector3(0.96, 0.08, 0.4), color("stone_dark"), 0.0, 0.06)
	kit.wall(Vector3(0, 0.41, 0), Vector3(0.94, 0.66, 0.3), wall_color, 8, 10, 0.0, 0.08)
	kit.box(Vector3(0, 0.76, 0), Vector3(0.96, 0.04, 0.36), color("stone_light"), 0.0, 0.05)
	for i in 5:
		var x := -0.38 + float(i) * 0.19
		for z in [-0.14, 0.14]:
			kit.box(Vector3(x, 0.83, z), Vector3(0.11, 0.1, 0.07), color("stone_light"), 0.0, 0.06)
	kit.beam(Vector3(0.2, 0.5, 0.16), Vector3(0.2, 0.56, 0.2), 0.014, color("timber_dark"), 0.05)
	kit.cone(Vector3(0.2, 0.56, 0.2), 0.022, 0.05, 5, color("flame"), true, Vector3.ZERO, 0.08)

## 城门：两座塔墩、门楣、包铁门扇和门楣火盆。
func _gate(kit: MeshKit) -> void:
	var wall_color := color("wall")
	for x in [-0.33, 0.33]:
		kit.wall(Vector3(x, 0.42, 0), Vector3(0.26, 0.84, 0.42), wall_color, 10, 4, 0.0, 0.08)
		kit.box(Vector3(x, 0.86, 0), Vector3(0.3, 0.04, 0.46), color("stone_light"), 0.0, 0.05)
		kit.crenellations(Vector3(x, 0.88, 0), 0.3, 0.46, color("stone_light"), 3, 4, Vector3(0.07, 0.06, 0.06))
		kit.box(Vector3(x, 0.5, 0.212), Vector3(0.04, 0.09, 0.012), color("window_glow"), 0.0, 0.0, false, true)
	kit.wall(Vector3(0, 0.72, 0), Vector3(0.42, 0.24, 0.38), wall_color, 3, 5, 0.0, 0.08)
	kit.box(Vector3(0, 0.86, 0), Vector3(0.44, 0.04, 0.42), color("stone_light"), 0.0, 0.05)
	kit.crenellations(Vector3(0, 0.88, 0), 0.44, 0.42, color("stone_light"), 3, 4, Vector3(0.07, 0.06, 0.06))
	kit.box(Vector3(0, 0.3, 0), Vector3(0.4, 0.6, 0.3), color("door"), 0.0, 0.05)
	for x in [-0.1, 0.1]:
		kit.box(Vector3(x, 0.3, 0.152), Vector3(0.012, 0.6, 0.012), color("timber_dark"), 0.0, 0.04)
	for y in [0.14, 0.3, 0.46]:
		kit.box(Vector3(0, y, 0.156), Vector3(0.4, 0.02, 0.012), color("iron"), 0.0, 0.04)
	kit.box(Vector3(0, 0.62, 0.19), Vector3(0.1, 0.08, 0.06), color("stone_light"), 0.0, 0.05)
	_brazier(kit, Vector3(-0.2, 0.9, 0.1))
	_brazier(kit, Vector3(0.2, 0.9, 0.1))

## 木桥：桥板、纵梁、栏杆与石桥墩。
func _bridge(kit: MeshKit) -> void:
	for i in 7:
		kit.box(Vector3(0, 0.085, -0.42 + float(i) * 0.14), Vector3(0.78, 0.05, 0.125), color("plank"), 0.0, 0.09)
	for x in [-0.36, 0.36]:
		kit.box(Vector3(x, 0.06, 0), Vector3(0.07, 0.12, 1.0), color("timber_dark"), 0.0, 0.06)
		for i in 4:
			kit.box(Vector3(x, 0.19, -0.42 + float(i) * 0.28), Vector3(0.04, 0.2, 0.04), color("timber"), 0.0, 0.06)
		kit.beam(Vector3(x, 0.26, -0.42), Vector3(x, 0.26, 0.42), 0.022, color("timber"), 0.06)
		kit.beam(Vector3(x, 0.17, -0.42), Vector3(x, 0.17, 0.42), 0.016, color("plank"), 0.06)
	for z in [-0.3, 0.3]:
		kit.box(Vector3(0, -0.02, z), Vector3(0.7, 0.16, 0.12), color("stone"), 0.0, 0.06)

## 石板路：三排错缝石板加路缘碎石。
func _road(kit: MeshKit, variant: int) -> void:
	for row in 3:
		var z := -0.28 + float(row) * 0.28
		var columns := 3 if (row + variant) % 2 == 0 else 2
		for i in columns:
			var width := 0.62 / float(columns)
			var x := -0.31 + width * (float(i) + 0.5)
			var shade := color("stone_light") if (i + row) % 2 == 0 else color("stone")
			kit.box(Vector3(x, 0.016, z), Vector3(width * 0.94, 0.032, 0.25), shade, 0.0, 0.08)
	for i in 6:
		var angle := TAU * float(i) / 6.0
		_pebble(kit, Vector3(cos(angle) * 0.36, 0, sin(angle) * 0.4), Vector3(0.03, 0.018, 0.028), color("stone_dark"))

func _stairs(kit: MeshKit) -> void:
	for i in 4:
		var height := 0.08 * float(i + 1)
		var shade := color("stone_light") if i % 2 == 0 else color("stone")
		kit.box(Vector3(0, height * 0.5, -0.3 + float(i) * 0.2), Vector3(0.8, height, 0.2), shade, 0.0, 0.07)
	for x in [-0.43, 0.43]:
		kit.wall(Vector3(x, 0.19, 0), Vector3(0.07, 0.38, 0.84), color("stone"), 5, 8, 0.0, 0.08)

## 金库：石台、铁箍宝箱与金币堆。
func _vault(kit: MeshKit) -> void:
	kit.box(Vector3(0, 0.03, 0), Vector3(0.62, 0.06, 0.5), color("stone"), 0.0, 0.06)
	kit.box(Vector3(0, 0.15, 0), Vector3(0.42, 0.18, 0.28), color("plank"), 0.0, 0.07)
	kit.gable(Vector3(0, 0.24, 0), 0.42, 0.1, 0.28, color("timber"), 0.0, 0.06, color("timber_dark"))
	for x in [-0.15, 0.0, 0.15]:
		kit.box(Vector3(x, 0.16, 0), Vector3(0.03, 0.2, 0.3), color("iron"), 0.0, 0.04)
	kit.box(Vector3(0, 0.22, 0.146), Vector3(0.06, 0.07, 0.02), color("gold"), 0.0, 0.04)
	for i in 5:
		var angle := TAU * float(i) / 5.0
		kit.blob(Vector3(cos(angle) * 0.07 + 0.2, 0.07, sin(angle) * 0.05 + 0.24), Vector3(0.03, 0.012, 0.03), color("gold"), 2, 6, 0.1)
	kit.blob(Vector3(0.2, 0.08, 0.24), Vector3(0.05, 0.035, 0.05), color("gold_glow"), 3, 7, 0.15, color("gold_glow"), true)
