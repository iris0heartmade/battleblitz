extends Node3D
## 正式地图与试验场共用地貌、单位呈现；所有根节点锚定逻辑格顶面。
const TextureHelper = preload("res://scripts/core/texture_loader.gd")
const UnitAnchor = preload("res://scripts/board/height_map/unit_anchor.gd")
const DetailModels = preload("res://scripts/board/height_map/detail_models.gd")
var details := Node3D.new()
var detail_models: RefCounted

var model: RefCounted
var features := Node3D.new()
var units := Node3D.new()
var unit_nodes: Dictionary = {}
var texture_cache: Dictionary = {}
var material_cache: Dictionary = {}
var feature_counts: Dictionary = {}
var shadow_material: StandardMaterial3D = null

func setup(map_model: RefCounted) -> void:
	model = map_model
	detail_models = DetailModels.new(self)
	details.name = "TerrainDetails"
	add_child(details)
	features.name = "Features"
	units.name = "PresetUnits"
	add_child(features)
	add_child(units)
	units.visibility_changed.connect(_sync_unit_collisions)

func rebuild() -> void:
	rebuild_features()
	rebuild_units()

func rebuild_features() -> void:
	detail_models.rebuild(details, model)
	for child in features.get_children():
		child.free()
	feature_counts.clear()
	for y in model.size().y:
		for x in model.size().x:
			var p := Vector2i(x,y)
			var feature: String = model.cell(p).get("feature", "")
			if not feature.is_empty():
				_build_feature(p, feature)

func rebuild_units() -> void:
	var previous: Dictionary = {}
	for child in units.get_children():
		var uid := int(child.get_meta("unit",{}).get("id",-1))
		if uid>=0:
			previous[uid] = child
			units.remove_child(child)
		else:
			child.free()
	unit_nodes.clear()
	for entry in model.units:
		_build_unit(entry)
		var uid := int(entry.get("id",-1))
		if previous.has(uid):
			var p := Vector2i(int(entry.x),int(entry.y))
			var fresh: Node3D = unit_nodes[p].anchor
			var retained: Node3D = previous[uid]
			previous.erase(uid)
			for child in retained.get_children():
				child.free()
			for child in fresh.get_children():
				fresh.remove_child(child)
				retained.add_child(child)
			retained.position = fresh.position
			retained.unit_data = entry.duplicate(true)
			retained.set_meta("unit",entry.duplicate(true))
			fresh.free()
			units.add_child(retained)
			unit_nodes[p].anchor = retained
	for removed in previous.values():
		removed.free()
	_sync_unit_collisions()

func _sync_unit_collisions() -> void:
	# 显隐与拾取一致：隐藏的单位不能变成挡住建筑的“空气墙”。
	for anchor in units.get_children():
		for child in anchor.get_children():
			if child is CollisionObject3D:
				child.collision_layer = 1 if units.visible else 0

func _material(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not material_cache.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.9
		material_cache[key] = material
	return material_cache[key]


# 单位脚下的柔和暗盘：立绘是朝向镜头的贴纸，没有投影会显得浮在舞台上。
# 贴图与材质只建一次，所有单位共用。
func _ground_shadow() -> StandardMaterial3D:
	if shadow_material == null:
		var gradient := Gradient.new()
		gradient.set_color(0, Color(1, 1, 1, 1))
		gradient.set_color(1, Color(1, 1, 1, 0))
		# 阵营圆盘会盖住中心，所以外圈必须留足浓度，否则整块阴影看不见。
		gradient.add_point(0.6, Color(1, 1, 1, 0.95))
		gradient.add_point(0.9, Color(1, 1, 1, 0.55))
		var texture := GradientTexture2D.new()
		texture.gradient = gradient
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5, 0.5)
		texture.fill_to = Vector2(1.0, 0.5)
		texture.width = 128
		texture.height = 128
		shadow_material = StandardMaterial3D.new()
		shadow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		shadow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		shadow_material.albedo_color = Color(0.05, 0.07, 0.06, 0.6)
		shadow_material.albedo_texture = texture
	return shadow_material


func _add_ground_shadow(anchor: Node3D, at: Vector3) -> void:
	var disc := MeshInstance3D.new()
	disc.name = "GroundShadow"
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(0.96, 0.96)
	disc.mesh = mesh
	disc.material_override = _ground_shadow()
	# 阴影不能越出所在格子：驻军前移时圆盘会伸到邻格，邻格更低时就会悬空。
	disc.position = Vector3(clampf(at.x, -0.02, 0.02), 0.012, clampf(at.z, -0.02, 0.02))
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	anchor.add_child(disc)

func _mesh(parent: Node3D, mesh: Mesh, position: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = position
	instance.material_override = _material(color)
	parent.add_child(instance)
	return instance

func _cylinder(parent: Node3D, radius: float, height: float, position: Vector3, color: Color, top_radius: float = -1) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top_radius < 0 else top_radius
	mesh.height = height
	mesh.radial_segments = 8
	return _mesh(parent,mesh,position,color)

func _build_feature(p: Vector2i, kind: String) -> void:
	var anchor := Node3D.new()
	anchor.name = "%s_%d_%d" % [kind,p.x,p.y]
	anchor.position = model.surface(p)
	anchor.set_meta("cell", p)
	anchor.set_meta("feature", kind)
	features.add_child(anchor)
	feature_counts[kind] = int(feature_counts.get(kind,0)) + 1
	var faction: String = model.cell(p).get("faction", "neutral")
	var color := Color(String(model.rules.factions[faction].color))
	# 建筑、树木、道路的具体造型统一由模型库生成（含占领旗帜）。
	detail_models.feature(anchor, kind, color, posmod((p.x * 73856093) ^ (p.y * 19349663), 2147483647))
	# 建筑/树木作为格子点击目标；碰撞不参与正式战斗。
	var height: float = float(model.rules.get("feature_heights",{}).get(kind,1.1 if kind=="castle" else 0.8))
	var body := StaticBody3D.new()
	body.set_meta("cell",p)
	body.set_meta("content",true)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.8,height,0.8)
	shape.shape = box
	shape.position.y = height*0.5
	body.add_child(shape)
	anchor.add_child(body)

func _build_unit(entry: Dictionary) -> void:
	var p := Vector2i(int(entry.x),int(entry.y))
	var anchor := UnitAnchor.new()
	anchor.unit_data = entry.duplicate(true)
	anchor.name = "%s_%s_%d_%d" % [entry.color,entry.type,p.x,p.y]
	anchor.position = model.surface(p)
	anchor.set_meta("unit",entry.duplicate(true))
	units.add_child(anchor)
	var color := Color(String(model.rules.factions[entry.color].color))
	var asset_path: String = model.rules.unit_textures.get(entry.type,"res://assets/unit_portraits/portrait_%s.png" % entry.type)
	var hero: String = str(entry.get("hero_id","")) if entry.get("hero_id") != null else ""
	if not hero.is_empty() and ResourceLoader.exists("res://assets/heroes/%s.png" % hero):
		asset_path = "res://assets/heroes/%s.png" % hero
	if not ResourceLoader.exists(asset_path):
		asset_path = "res://assets/classic/%s.png" % entry.type
	if not ResourceLoader.exists(asset_path):
		asset_path = String(model.rules.unit_textures.swordsman)
	if not texture_cache.has(asset_path):
		texture_cache[asset_path] = TextureHelper.load_resized(asset_path,int(model.rules.unit_texture_limit))
	var texture: Texture2D = texture_cache[asset_path]
	var sprite := Sprite3D.new()
	sprite.texture = texture
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.shaded = false
	if entry.get("has_acted",false):
		sprite.modulate = Color(0.56, 0.56, 0.60)
	else:
		# 轻微阵营色调区分敌我(保留原立绘质感,但红蓝双方一眼可辨)
		sprite.modulate = Color.WHITE.lerp(color, 0.16)
	if texture:
		sprite.pixel_size = float(model.rules.unit_height) / float(texture.get_height())
	sprite.position.y = float(model.rules.unit_height)*0.5 + 0.035
	# 佣兵站有驻军时,角色移到同一格的前沿,避免帐篷吞掉下半身。
	if not String(model.cell(p).get("feature", "")).is_empty():
		sprite.position += Vector3(0.22,0,0.22)
	anchor.add_child(sprite)
	# 双层阵营底座(外环亮阵营色 + 内盘深色),驻军前移时底座跟着角色走
	var foot_pos := Vector3(clampf(sprite.position.x, -0.08, 0.08), 0.020, clampf(sprite.position.z, -0.08, 0.08))
	_cylinder(anchor, 0.39, 0.022, foot_pos, color.lightened(0.08))
	_cylinder(anchor, 0.30, 0.026, foot_pos + Vector3(0, 0.004, 0), color.darkened(0.45))
	# 暗盘跟着角色走,驻军前移时阴影不会留在格子正中。
	_add_ground_shadow(anchor, Vector3(sprite.position.x, 0.0, sprite.position.z))
	if int(entry.get("hp",-1))>=0 and int(entry.get("max_hp",-1))>0:
		var hp_val := int(entry.hp)
		var max_hp := maxi(1, int(entry.max_hp))
		var ratio := clampf(float(hp_val) / float(max_hp), 0.0, 1.0)
		var bar := Sprite3D.new()
		bar.name = "HealthBar"
		bar.texture = _hp_bar_texture(color, ratio)
		bar.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		bar.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		bar.shaded = false
		bar.pixel_size = 0.0082
		bar.position = Vector3(sprite.position.x, float(model.rules.unit_height) + 0.12, sprite.position.z)
		anchor.add_child(bar)

		var label := Label3D.new()
		label.name = "HealthLabel"
		label.text = "%d/%d" % [hp_val, max_hp]
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 24
		label.outline_size = 6
		label.pixel_size = 0.0042
		label.position = Vector3(sprite.position.x, float(model.rules.unit_height) + 0.25, sprite.position.z)
		anchor.add_child(label)
	_add_unit_badges(anchor,entry)
	var body := StaticBody3D.new()
	body.set_meta("cell",p)
	body.set_meta("content",true)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.42,float(model.rules.unit_height),0.42)
	shape.position = sprite.position
	shape.shape = box
	body.add_child(shape)
	anchor.add_child(body)
	unit_nodes[p] = {"anchor":anchor,"sprite":sprite}

func _add_unit_badges(anchor: Node3D, entry: Dictionary) -> void:
	var pieces: Array[String] = ["Lv%d" % int(entry.get("level",1))]
	if entry.has("mp"):
		pieces.append("MP%.1f" % float(entry.mp))
	if int(entry.get("morale",0))>0:
		pieces.append("★%d" % int(entry.morale))
	var status: Array[String] = []
	for effect in entry.get("status_effects",[]):
		if effect is Dictionary:
			status.append(str(model.rules.get("status_labels",{}).get(effect.get("type",""),effect.get("type",""))))
	if int(entry.get("silence_until_turn",0))>0 and status.is_empty():
		status.append("沉默")
	if not status.is_empty():
		pieces.append("/".join(status))
	var label := Label3D.new()
	label.name = "UnitBadge"
	label.text = " · ".join(pieces)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 0.12
	label.pixel_size = 0.003
	label.font_size = 28
	label.outline_size = 8
	anchor.add_child(label)
	var team: String = str(entry.get("team","")) if entry.get("team") != null else ""
	if model.rules.get("team_colors",{}).has(team):
		var badge := Label3D.new()
		badge.name = "TeamBadge"
		badge.text = team.trim_prefix("team_").to_upper()
		badge.modulate = Color(str(model.rules.team_colors[team]))
		badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		badge.position = Vector3(0.3,float(model.rules.unit_height)+0.03,0)
		badge.pixel_size = 0.006
		badge.font_size = 32
		badge.outline_size = 8
		anchor.add_child(badge)

func select(p: Vector2i, xray: bool) -> void:
	for coordinate in unit_nodes:
		unit_nodes[coordinate].sprite.no_depth_test = xray and coordinate == p


## 程序化生成头顶阵营色血条贴图(按 5% 步进缓存,避免每单位重复建图)。
func _hp_bar_texture(faction_color: Color, ratio: float) -> Texture2D:
	var step := clampi(int(roundf(ratio * 20.0)), 0, 20)
	var key := "hpbar_%s_%d" % [faction_color.to_html(false), step]
	if texture_cache.has(key):
		return texture_cache[key]
	var w := 64
	var h := 10
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var border := Color(0.06, 0.08, 0.11, 0.94)
	var track := Color(0.11, 0.14, 0.18, 0.90)
	var fill := faction_color.lightened(0.12)
	var shine := faction_color.lightened(0.38)
	img.fill(border)
	img.fill_rect(Rect2i(2, 2, w - 4, h - 4), track)
	var fill_w := int(roundf(float(w - 4) * float(step) / 20.0))
	if fill_w > 0:
		img.fill_rect(Rect2i(2, 2, fill_w, h - 4), fill)
		img.fill_rect(Rect2i(2, 2, fill_w, 2), shine)
	var tex := ImageTexture.create_from_image(img)
	texture_cache[key] = tex
	return tex
