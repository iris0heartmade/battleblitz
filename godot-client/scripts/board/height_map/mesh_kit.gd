extends RefCounted
## 顶点色低面数建模工具：把许多小零件合并成一个 ArrayMesh。
##
## - 受光面：顶点色 + 每个三角面独立法线（平面着色），棱角分明，比平滑球体更接近手绘低模。
## - 发光面：单独一个表面，材质由调用方设为不受光，用于符文、水晶、火焰与窗光。
## - 绕序：Godot 的正面是顺时针。这里按“大致朝外的方向”自动纠正每个三角形的绕序，
##   调用方不必手算顶点顺序，只要别把面朝向写反即可。
## - 明暗：同一零件的不同面带一点随机明暗差，整体再按高度做一次下暗上亮，
##   相当于给低面数模型加了廉价的“接地阴影”。

var rng := RandomNumberGenerator.new()
var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _gv := PackedVector3Array()
var _gn := PackedVector3Array()
var _gc := PackedColorArray()

func _init(seed_value: int = 1) -> void:
	rng.seed = seed_value

## 同一零件的不同面给一点明暗差，避免整块“塑料纯色”。
func tone(color: Color, amount: float = 0.06) -> Color:
	var k := 1.0 + rng.randf_range(-amount, amount)
	return Color(clampf(color.r * k, 0.0, 1.0), clampf(color.g * k, 0.0, 1.0), clampf(color.b * k, 0.0, 1.0), color.a)

func scale_color(color: Color, k: float) -> Color:
	return Color(clampf(color.r * k, 0.0, 1.0), clampf(color.g * k, 0.0, 1.0), clampf(color.b * k, 0.0, 1.0), color.a)

func tri(a: Vector3, b: Vector3, c: Vector3, color: Color, out: Vector3, glow: bool = false) -> void:
	var f := (b - a).cross(c - a)
	if f.length_squared() < 0.0000000001:
		return
	if f.dot(out) > 0.0:
		var swap := b
		b = c
		c = swap
		f = -f
	var normal := -f.normalized()
	if glow:
		_gv.append(a)
		_gv.append(b)
		_gv.append(c)
		for i in 3:
			_gn.append(normal)
			_gc.append(color)
	else:
		_v.append(a)
		_v.append(b)
		_v.append(c)
		for i in 3:
			_n.append(normal)
			_c.append(color)

func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, out: Vector3, glow: bool = false) -> void:
	tri(a, b, c, color, out, glow)
	tri(a, c, d, color, out, glow)

## 方块。bottom=false 时不建底面（贴地零件看不见底）。
func box(center: Vector3, size: Vector3, color: Color, yaw: float = 0.0, jitter: float = 0.05, bottom: bool = false, glow: bool = false) -> void:
	var h := size * 0.5
	var basis := Basis(Vector3.UP, yaw)
	var corners: Array[Vector3] = []
	for sy in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for sx in [-1.0, 1.0]:
				corners.append(center + basis * Vector3(h.x * sx, h.y * sy, h.z * sz))
	var faces := [
		[0, 1, 3, 2, Vector3(0, -1, 0), 0.80],
		[4, 5, 7, 6, Vector3(0, 1, 0), 1.06],
		[0, 1, 5, 4, Vector3(0, 0, -1), 1.0],
		[2, 3, 7, 6, Vector3(0, 0, 1), 1.0],
		[0, 2, 6, 4, Vector3(-1, 0, 0), 0.97],
		[1, 3, 7, 5, Vector3(1, 0, 0), 1.0],
	]
	for index in faces.size():
		if not bottom and index == 0:
			continue
		var face: Array = faces[index]
		var shade: float = float(face[5])
		quad(corners[int(face[0])], corners[int(face[1])], corners[int(face[2])], corners[int(face[3])],
			scale_color(tone(color, jitter), shade), basis * (face[4] as Vector3), glow)

## 砖石墙：四个侧面按“错缝砖块”切分并逐块给明暗差，顶面单建。
func wall(center: Vector3, size: Vector3, color: Color, rows: int, cols: int, yaw: float = 0.0, jitter: float = 0.07, top: bool = true) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var h := size * 0.5
	var sides := [
		[Vector3(-h.x, 0, -h.z), Vector3(h.x, 0, -h.z), Vector3(0, 0, -1)],
		[Vector3(-h.x, 0, h.z), Vector3(h.x, 0, h.z), Vector3(0, 0, 1)],
		[Vector3(-h.x, 0, -h.z), Vector3(-h.x, 0, h.z), Vector3(-1, 0, 0)],
		[Vector3(h.x, 0, -h.z), Vector3(h.x, 0, h.z), Vector3(1, 0, 0)],
	]
	for side in sides:
		var a: Vector3 = side[0]
		var b: Vector3 = side[1]
		var out: Vector3 = basis * (side[2] as Vector3)
		var length := a.distance_to(b)
		var columns := maxi(1, int(round(float(cols) * length / maxf(size.x, size.z))))
		for r in rows:
			var y_a := -h.y + size.y * float(r) / float(rows)
			var y_b := -h.y + size.y * float(r + 1) / float(rows)
			var shift := 0.5 if r % 2 == 1 else 0.0
			for c in columns + 1:
				var t0 := clampf((float(c) - shift) / float(columns), 0.0, 1.0)
				var t1 := clampf((float(c + 1) - shift) / float(columns), 0.0, 1.0)
				if t1 - t0 < 0.001:
					continue
				var p0 := center + basis * a.lerp(b, t0)
				var p1 := center + basis * a.lerp(b, t1)
				quad(p0 + Vector3.UP * y_a, p1 + Vector3.UP * y_a, p1 + Vector3.UP * y_b, p0 + Vector3.UP * y_b,
					tone(color, jitter), out)
	if top:
		var t0 := center + basis * Vector3(-h.x, h.y, -h.z)
		var t1 := center + basis * Vector3(h.x, h.y, -h.z)
		var t2 := center + basis * Vector3(h.x, h.y, h.z)
		var t3 := center + basis * Vector3(-h.x, h.y, h.z)
		quad(t0, t1, t2, t3, scale_color(tone(color, jitter), 1.05), Vector3.UP)

## 圆台/圆柱。lean 让顶端偏移，用来做歪斜的树干、水晶和芦苇。
func cylinder(base: Vector3, bottom_radius: float, top_radius: float, height: float, segments: int, color: Color,
		cap_top: bool = true, cap_bottom: bool = false, jitter: float = 0.05, glow: bool = false, lean: Vector3 = Vector3.ZERO) -> void:
	var top := base + Vector3.UP * height + lean
	var slope := (bottom_radius - top_radius) / maxf(height, 0.001)
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var b0 := base + d0 * bottom_radius
		var b1 := base + d1 * bottom_radius
		var t0 := top + d0 * top_radius
		var t1 := top + d1 * top_radius
		var out := (d0 + d1) * 0.5 + Vector3.UP * slope
		var face := tone(color, jitter)
		quad(b0, b1, t1, t0, face, out, glow)
		if cap_top and top_radius > 0.0005:
			tri(top, t0, t1, scale_color(face, 1.06), Vector3.UP, glow)
		if cap_bottom and bottom_radius > 0.0005:
			tri(base, b0, b1, scale_color(face, 0.8), Vector3.DOWN, glow)

func cone(base: Vector3, radius: float, height: float, segments: int, color: Color, glow: bool = false,
		lean: Vector3 = Vector3.ZERO, jitter: float = 0.06) -> void:
	cylinder(base, radius, 0.0, height, segments, color, false, false, jitter, glow, lean)

## 四棱锥屋顶（塔楼方顶、帐篷尖顶）。
func pyramid(base: Vector3, width: float, depth: float, height: float, color: Color, yaw: float = 0.0, jitter: float = 0.05) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var hx := width * 0.5
	var hz := depth * 0.5
	var corners: Array[Vector3] = [
		base + basis * Vector3(-hx, 0, -hz),
		base + basis * Vector3(hx, 0, -hz),
		base + basis * Vector3(hx, 0, hz),
		base + basis * Vector3(-hx, 0, hz),
	]
	var apex := base + Vector3.UP * height
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		tri(a, b, apex, tone(color, jitter), ((a + b) * 0.5 - base) + Vector3.UP * height * 0.5)

## 人字屋顶：屋脊沿本地 Z 轴，end_color 是两端山墙的颜色。
func gable(base: Vector3, width: float, height: float, depth: float, color: Color, yaw: float = 0.0,
		jitter: float = 0.05, end_color: Color = Color(0, 0, 0, 0)) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var hx := width * 0.5
	var hz := depth * 0.5
	var a := base + basis * Vector3(-hx, 0, -hz)
	var b := base + basis * Vector3(hx, 0, -hz)
	var c := base + basis * Vector3(hx, 0, hz)
	var d := base + basis * Vector3(-hx, 0, hz)
	var r1 := base + basis * Vector3(0, height, -hz)
	var r2 := base + basis * Vector3(0, height, hz)
	var ends := end_color if end_color.a > 0.0 else color
	quad(a, d, r2, r1, tone(color, jitter), basis * Vector3(-1, 1, 0))
	quad(b, c, r2, r1, scale_color(tone(color, jitter), 0.92), basis * Vector3(1, 1, 0))
	tri(a, b, r1, tone(ends, jitter), basis * Vector3(0, 0, -1))
	tri(d, c, r2, tone(ends, jitter), basis * Vector3(0, 0, 1))

## 分层屋顶：把屋顶叠成几级收窄的人字顶，轮廓像茅草或瓦片的层次。
func roof_layers(base: Vector3, width: float, height: float, depth: float, color: Color, layers: int = 3,
		yaw: float = 0.0, end_color: Color = Color(0, 0, 0, 0), jitter: float = 0.06) -> void:
	var step := height / float(layers)
	for i in layers:
		var k := float(i) / float(layers)
		var layer_color := color if i % 2 == 0 else scale_color(color, 0.86)
		gable(base + Vector3.UP * step * float(i), width * (1.0 - k * 0.88), step * 1.04, depth * (1.0 - k * 0.07),
			layer_color, yaw, jitter, end_color)

## 多面体团块：树冠、岩石、沙堆都用它。top_color 让顶部更亮，noise 让轮廓不规则。
func blob(center: Vector3, radii: Vector3, color: Color, rings: int = 5, segments: int = 8, noise: float = 0.12,
		top_color: Color = Color(0, 0, 0, 0), glow: bool = false) -> void:
	var use_top := top_color.a > 0.0
	var rows: Array = []
	for j in rings + 1:
		var phi := PI * float(j) / float(rings)
		var row: Array[Vector3] = []
		for i in segments:
			var theta := TAU * float(i) / float(segments)
			var dir := Vector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
			var k := 1.0 + rng.randf_range(-noise, noise)
			row.append(center + Vector3(dir.x * radii.x, dir.y * radii.y, dir.z * radii.z) * k)
		rows.append(row)
	for j in rings:
		var t := 1.0 - float(j) / float(rings)
		var base_color := color
		if use_top:
			base_color = color.lerp(top_color, clampf(t * 1.3 - 0.3, 0.0, 1.0))
		var shade := 0.76 + 0.32 * t
		for i in segments:
			var a: Vector3 = rows[j][i]
			var b: Vector3 = rows[j][(i + 1) % segments]
			var c: Vector3 = rows[j + 1][(i + 1) % segments]
			var d: Vector3 = rows[j + 1][i]
			var face := scale_color(tone(base_color, 0.05), shade)
			quad(a, b, c, d, face, ((a + b + c + d) * 0.25) - center, glow)

## 两点之间的方棱柱：树枝、栏杆、绳索、芦苇、矛杆。
func beam(from: Vector3, to: Vector3, thickness: float, color: Color, jitter: float = 0.05, glow: bool = false, sides: int = 4) -> void:
	var axis := to - from
	var length := axis.length()
	if length < 0.0005:
		return
	var dir := axis / length
	var ref := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	var side := dir.cross(ref).normalized()
	var up := side.cross(dir).normalized()
	var r := thickness * 0.5
	var offsets: Array[Vector3] = []
	for i in sides:
		var angle := TAU * float(i) / float(sides) + PI * 0.25
		offsets.append((side * cos(angle) + up * sin(angle)) * r)
	for i in sides:
		var o0 := offsets[i]
		var o1 := offsets[(i + 1) % sides]
		quad(from + o0, from + o1, to + o1, to + o0, tone(color, jitter), (o0 + o1) * 0.5, glow)
		tri(to, to + o0, to + o1, scale_color(tone(color, jitter), 1.05), dir, glow)
		tri(from, from + o0, from + o1, scale_color(tone(color, jitter), 0.85), -dir, glow)

## 贴地圆环：涟漪、井沿、符文阵。
func ring(center: Vector3, inner: float, outer: float, color: Color, segments: int = 12, glow: bool = false, jitter: float = 0.04) -> void:
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		quad(center + d0 * inner, center + d1 * inner, center + d1 * outer, center + d0 * outer, tone(color, jitter), Vector3.UP, glow)

## 贴地圆盘：睡莲叶、水面、符文底盘。
func disc(center: Vector3, radius: float, color: Color, segments: int = 10, glow: bool = false, jitter: float = 0.04) -> void:
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		tri(center, center + Vector3(cos(a0), 0, sin(a0)) * radius, center + Vector3(cos(a1), 0, sin(a1)) * radius,
			tone(color, jitter), Vector3.UP, glow)

## 圆形塔顶的垛口：沿圆周摆一圈小方块。
func crown(center: Vector3, radius: float, count: int, color: Color, block: Vector3 = Vector3(0.05, 0.05, 0.035)) -> void:
	for i in count:
		var angle := TAU * float(i) / float(count)
		box(center + Vector3(cos(angle) * radius, block.y * 0.5, sin(angle) * radius), block, color, -(angle + PI * 0.5), 0.06)

## 方形墙顶的垛口：前后两排各 count 个，两侧补中间几个。
func crenellations(center: Vector3, width: float, depth: float, color: Color, count_x: int = 3, count_z: int = 3,
		block: Vector3 = Vector3(0.07, 0.07, 0.05)) -> void:
	for i in count_x:
		var t := float(i) / float(maxi(count_x - 1, 1))
		var x := lerpf(-width * 0.5 + block.x * 0.5, width * 0.5 - block.x * 0.5, t)
		for z in [-1.0, 1.0]:
			box(center + Vector3(x, block.y * 0.5, z * (depth * 0.5 - block.z * 0.5)), block, color, 0.0, 0.06)
	for i in range(1, maxi(count_z - 1, 1)):
		var t := float(i) / float(maxi(count_z - 1, 1))
		var z := lerpf(-depth * 0.5 + block.z * 0.5, depth * 0.5 - block.z * 0.5, t)
		for x in [-1.0, 1.0]:
			box(center + Vector3(x * (width * 0.5 - block.x * 0.5), block.y * 0.5, z), Vector3(block.z, block.y, block.x), color, 0.0, 0.06)

func is_empty() -> bool:
	return _v.is_empty() and _gv.is_empty()

## 收尾：按高度做一次下暗上亮，然后生成网格（表面 0 受光、表面 1 发光）。
func build(height_shade: float = 0.24) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if not _v.is_empty():
		_shade_by_height(_v, _c, height_shade)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _v
		arrays[Mesh.ARRAY_NORMAL] = _n
		arrays[Mesh.ARRAY_COLOR] = _c
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if not _gv.is_empty():
		var glow_arrays := []
		glow_arrays.resize(Mesh.ARRAY_MAX)
		glow_arrays[Mesh.ARRAY_VERTEX] = _gv
		glow_arrays[Mesh.ARRAY_NORMAL] = _gn
		glow_arrays[Mesh.ARRAY_COLOR] = _gc
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, glow_arrays)
	return mesh

func _shade_by_height(vertices: PackedVector3Array, colors: PackedColorArray, strength: float) -> void:
	var low := INF
	var high := -INF
	for v in vertices:
		low = minf(low, v.y)
		high = maxf(high, v.y)
	var span := high - low
	if span < 0.12:
		return
	var k := minf(1.0, span / 0.5) * strength
	for i in vertices.size():
		var t := (vertices[i].y - low) / span
		colors[i] = scale_color(colors[i], 1.0 - k + k * 1.25 * t)
