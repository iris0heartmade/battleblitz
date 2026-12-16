extends Node3D
## 所有高亮贴合实际格顶；共享原Highlights模式编号，业务层无需知道3D坐标。
var model: RefCounted
var _mode_nodes: Dictionary = {}
var _signatures: Dictionary = {}

func setup(map_model: RefCounted) -> void:
	model = map_model

func reset(_metrics = null) -> void:
	clear()

func clear() -> void:
	for mode in _mode_nodes.keys():
		clear_mode(mode)

func clear_mode(mode: int) -> void:
	if _mode_nodes.has(mode):
		_mode_nodes[mode].free()
		_mode_nodes.erase(mode)
	_signatures.erase(mode)

func show_outline(mode: int, tiles: Array) -> void:
	_draw(mode,tiles,Highlights._COLORS.get(mode,Color.WHITE))

func show_path(tiles: Array) -> void:
	_draw(Highlights.Mode.PATH,tiles,Highlights._COLORS[Highlights.Mode.PATH])

func show_hover(tile: Vector2i) -> void:
	show_outline(Highlights.Mode.HOVER,[tile])

func show_selected(tile: Vector2i) -> void:
	show_outline(Highlights.Mode.SELECTED,[tile])

func show_cursor_at(tile: Vector2i, _color: Color) -> void:
	show_outline(Highlights.Mode.CURSOR,[tile])

func _draw(mode: int, tiles: Array, color: Color) -> void:
	if _signatures.get(mode,[]) == tiles:
		return
	clear_mode(mode)
	_signatures[mode] = tiles.duplicate()
	var layer := Node3D.new()
	add_child(layer)
	_mode_nodes[mode] = layer
	var is_cursor := mode == Highlights.Mode.CURSOR
	var is_attack := mode == Highlights.Mode.ATTACK
	var is_move := mode == Highlights.Mode.MOVE
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# 光标只保留很淡的底色;攻击范围用高饱和猩红避免在草地上发褐;移动范围用通透青蓝。
	if is_cursor:
		material.albedo_color = Color(color.r, color.g, color.b, 0.16)
	elif is_attack:
		material.albedo_color = Color(0.98, 0.20, 0.26, 0.36)
	elif is_move:
		material.albedo_color = Color(0.26, 0.76, 1.0, 0.24)
	else:
		material.albedo_color = color
	var edge_material: StandardMaterial3D = null
	if is_cursor or is_attack or is_move:
		edge_material = StandardMaterial3D.new()
		edge_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		edge_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if is_cursor:
			edge_material.albedo_color = Color(color.r, color.g, color.b, 0.95)
		elif is_attack:
			edge_material.albedo_color = Color(1.0, 0.34, 0.38, 0.92)
		else:
			edge_material.albedo_color = Color(0.48, 0.88, 1.0, 0.68)
	for p in tiles:
		if not p is Vector2i or not model.contains(p):
			continue
		var mesh := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		var width := 0.18 if mode == Highlights.Mode.PATH else 0.94
		plane.size = Vector2.ONE*width*float(model.settings.cell_size)
		mesh.mesh = plane
		mesh.material_override = material
		mesh.position = model.surface(p)+Vector3.UP*(0.04+mode*0.002)
		layer.add_child(mesh)
		if edge_material != null:
			_add_cursor_frame(layer, p, edge_material, mode, 0.07 if is_cursor else 0.045)

func _add_cursor_frame(layer: Node3D, p: Vector2i, material: StandardMaterial3D, mode: int = Highlights.Mode.CURSOR, width_ratio: float = 0.07) -> void:
	# 四条细边组成空心框,与二维棋盘光标(粗边加角标)的视觉约定保持一致。
	var cell: float = float(model.settings.cell_size)
	var half: float = 0.47 * cell
	var thickness: float = width_ratio * cell
	var base: Vector3 = model.surface(p) + Vector3.UP * (0.045 + mode * 0.002)
	for offset in [Vector3(0, 0, -half + thickness * 0.5), Vector3(0, 0, half - thickness * 0.5)]:
		var bar := MeshInstance3D.new()
		var bar_mesh := PlaneMesh.new()
		bar_mesh.size = Vector2(half * 2.0, thickness)
		bar.mesh = bar_mesh
		bar.material_override = material
		bar.position = base + offset
		layer.add_child(bar)
	for offset in [Vector3(-half + thickness * 0.5, 0, 0), Vector3(half - thickness * 0.5, 0, 0)]:
		var bar := MeshInstance3D.new()
		var bar_mesh := PlaneMesh.new()
		bar_mesh.size = Vector2(thickness, half * 2.0)
		bar.mesh = bar_mesh
		bar.material_override = material
		bar.position = base + offset
		layer.add_child(bar)
