extends RefCounted

# Shapes that never change are built once as meshes and shared by everything that draws them.
#
# Why: draw_polyline, draw_colored_polygon, draw_circle and draw_arc each upload their own vertex buffers to
# the GPU every time the item is drawn again (an antialiased polyline uploads three), and each is a draw call
# of its own. With the HUD icons, the ship, the backdrop and hundreds of enemies drawing themselves again and
# again, those uploads were most of a frame. A cached mesh is uploaded once; drawing it again costs almost
# nothing, and it can be moved, turned and recoloured freely.
#
# The meshes are white, so the colour (including HDR values above 1.0) is the `modulate` of draw_mesh.
# Lines are cut into the very same triangles the engine makes (RendererCanvasCull::canvas_item_add_polyline in
# Godot 4.7), so a shape drawn from here matches draw_polyline pixel for pixel. Note that draw_mesh ignores
# draw_set_transform: pass the whole transform to draw_mesh, and call reach() so the item is not culled early.
#
# Only rigid shapes belong here. A line whose length or radius changes every frame while its width stays the
# same has to be cut again each time, which is what the engine's own calls already do.

# The engine's feather for antialiased lines (FEATHER_SIZE in renderer_canvas_cull.cpp).
const FEATHER := 1.25
# draw_circle's outline: a 64-sided fan.
const DISC_POINTS := 64
# Shapes keyed by a value that drifts (a size that eases in, a random radius) could pile up without end.
const CACHE_LIMIT := 4096
# A reach() for nodes that stay at the origin and draw wherever things happen in the arena.
const EVERYWHERE := 1.0e6

static var _cache := {}


# Tells the renderer how far around its origin `item` draws. The renderer works out what is on screen from
# each mesh as it was cut, without the transform it is drawn with, so an item that draws meshes moved, turned
# or stretched would vanish near the edge of the screen (or, like a charge lane, whenever its owner is off it).
static func reach(item: CanvasItem, radius: float) -> void:
	RenderingServer.canvas_item_set_custom_rect(item.get_canvas_item(), true, Rect2(-radius, -radius, radius * 2.0, radius * 2.0))


# The mesh stored under `key`, or null. Keys are anything hashable; callers build the mesh on a miss.
static func cached(key: Variant) -> ArrayMesh:
	return _cache.get(key)


static func store(key: Variant, mesh: ArrayMesh) -> ArrayMesh:
	if _cache.size() >= CACHE_LIMIT:
		_cache.clear()
	_cache[key] = mesh
	return mesh


# Same picture as draw_polyline(points, Color.WHITE, width, true): closed when the last point repeats the first.
static func line(key: Variant, points: PackedVector2Array, width: float) -> ArrayMesh:
	var mesh: ArrayMesh = _cache.get(key)
	return mesh if mesh != null else store(key, build_line(points, width))


# Same picture as draw_colored_polygon(points, Color.WHITE).
static func fill(key: Variant, points: PackedVector2Array) -> ArrayMesh:
	var mesh: ArrayMesh = _cache.get(key)
	return mesh if mesh != null else store(key, build_fill(points))


# Same picture as draw_arc(Vector2.ZERO, radius, start, end, point_count, Color.WHITE, width, true).
static func arc(radius: float, start: float, end: float, point_count: int, width: float) -> ArrayMesh:
	var key := [&"arc", radius, start, end, point_count, width]
	var mesh: ArrayMesh = _cache.get(key)
	return mesh if mesh != null else store(key, build_line(arc_points(radius, start, end, point_count), width))


# Same picture as draw_circle(Vector2.ZERO, 1.0, Color.WHITE); scale it to the radius with the draw transform.
static func disc() -> ArrayMesh:
	var mesh: ArrayMesh = _cache.get(&"disc")
	if mesh == null:
		mesh = store(&"disc", build_fill(arc_points(1.0, 0.0, TAU, DISC_POINTS + 1).slice(0, DISC_POINTS)))
	return mesh


# A transform that only places and scales, for draw_mesh.
static func at(position: Vector2, scale := Vector2.ONE, rotation := 0.0) -> Transform2D:
	return Transform2D(rotation, scale, 0.0, position)


# The points draw_arc hands to draw_polyline.
static func arc_points(radius: float, start: float, end: float, point_count: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	var delta := clampf(end - start, -TAU, TAU)
	for i in point_count:
		var theta := float(i) / (float(point_count) - 1.0) * delta + start
		points.append(Vector2(radius * cos(theta), radius * sin(theta)))
	return points


static func build_fill(points: PackedVector2Array) -> ArrayMesh:
	var colors := PackedColorArray()
	colors.resize(points.size())
	colors.fill(Color.WHITE)
	return _mesh(points, colors, Geometry2D.triangulate_polygon(points))


# The width the engine really gives the body of an antialiased line: it narrows the body to make up for the
# feather (canvas_item_get_compensated_antialiasing_width).
static func body_width(width: float) -> float:
	if width <= FEATHER * 2.0:
		return width * 0.5
	if width <= FEATHER * 4.0:
		return remap(width, FEATHER * 2.0, FEATHER * 4.0, width * 0.5, width - FEATHER * 0.5)
	return width - FEATHER * 0.5


# An antialiased line through `points`: a solid body with a feather fading to clear on both sides and, on an
# open line, past both ends. Closed when the last point repeats the first, like draw_polyline.
static func build_line(points: PackedVector2Array, width: float) -> ArrayMesh:
	var loop := points.size() > 2 and points[0].is_equal_approx(points[points.size() - 1])
	var count := points.size() - 1 if loop else points.size()
	var body := body_width(width)
	var half := body * 0.5
	var feather := FEATHER * minf(1.0, body)
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var clear := Color(1, 1, 1, 0)
	var edge_colors := PackedColorArray([clear, Color.WHITE, Color.WHITE, clear])
	var cap_colors := PackedColorArray([clear, clear, clear, clear])
	# Each cross-section is four vertices: clear, solid, solid, clear.
	var sections := 0
	for i in count:
		var pos := points[i]
		var dir_in := (pos - points[(i + count - 1) % count]).normalized() if loop or i > 0 else Vector2.ZERO
		var dir_out := (points[(i + 1) % count] - pos).normalized() if loop or i < count - 1 else dir_in
		if not loop and i == 0:
			dir_in = dir_out
		var offset := dir_out.orthogonal() if not loop and (i == 0 or i == count - 1) else _corner(dir_in, dir_out)
		var edge := offset * half
		var border := offset * feather
		if not loop and i == 0:
			var cap := -dir_out * feather
			verts.append_array(PackedVector2Array([
				pos + edge + cap + border, pos + edge + cap, pos - edge + cap, pos - edge + cap - border]))
			colors.append_array(cap_colors)
			sections += 1
		verts.append_array(PackedVector2Array([pos + edge + border, pos + edge, pos - edge, pos - edge - border]))
		colors.append_array(edge_colors)
		sections += 1
		if not loop and i == count - 1:
			var cap := dir_in * feather
			verts.append_array(PackedVector2Array([
				pos + edge + cap + border, pos + edge + cap, pos - edge + cap, pos - edge + cap - border]))
			colors.append_array(cap_colors)
			sections += 1
	for i in (sections if loop else sections - 1):
		var a := i * 4
		var b := ((i + 1) % sections) * 4
		# Each quad is split along the same diagonal as the engine's triangle strips, so the feather blends alike.
		indices.append_array(PackedInt32Array([a + 1, a + 2, b + 1, a + 2, b + 1, b + 2]))
		if not loop and i == sections - 2:
			# The engine turns the diagonal around in the two corner quads of the end cap.
			indices.append_array(PackedInt32Array([a + 1, a, b, a + 1, b, b + 1, a + 2, a + 3, b + 3, a + 2, b + 3, b + 2]))
		else:
			indices.append_array(PackedInt32Array([a + 1, a, b + 1, a, b + 1, b, a + 2, a + 3, b + 2, a + 3, b + 2, b + 3]))
	return _mesh(verts, colors, indices)


# Where the line's edge sits at a corner, as a multiple of half the width: along the bisector, stretched so
# both sides keep their width, up to three times (compute_polyline_edge_offset_clamped).
static func _corner(dir_in: Vector2, dir_out: Vector2) -> Vector2:
	var bisector := (dir_in - dir_out).normalized()
	var sine := sin(atan2(bisector.cross(dir_in), bisector.dot(dir_in)))
	if is_zero_approx(sine) or dir_out.is_equal_approx(dir_in) or bisector.is_zero_approx():
		return dir_out.orthogonal()
	return bisector * clampf(1.0 / sine, -3.0, 3.0)


static func _mesh(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
