extends Node2D
# Microbenchmark: what does it cost to (re)issue N draw commands of each kind every frame?
const N := 300
const FRAMES := 90
const WARMUP := 20
var cases := ["static_polyline", "polyline_aa", "polyline_noaa", "colored_polygon", "circle", "line_aa_x6", "line_noaa_x6", "multiline_x6", "primitive_x18", "mesh_cached", "rect"]
var case_index := -1
var frame := 0
var draw_us := 0
var wall_us := 0
var last := 0
var hexagon := PackedVector2Array()
var closed := PackedVector2Array()
var seg_pairs := PackedVector2Array()
var mesh: ArrayMesh
var canvas: Node2D
var positions := PackedVector2Array()
var drawn_static := false

func _ready() -> void:
	for i in 6:
		hexagon.append(Vector2.from_angle(TAU * i / 6.0) * 12.0)
	closed = hexagon.duplicate()
	closed.append(hexagon[0])
	for i in 6:
		seg_pairs.append(closed[i]); seg_pairs.append(closed[i + 1])
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in N:
		positions.append(Vector2(rng.randf_range(20, 1260), rng.randf_range(20, 700)))
	# A triangle-strip-like mesh standing in for a baked outline (6 quads).
	var verts := PackedVector2Array(); var colors := PackedColorArray(); var idx := PackedInt32Array()
	for i in 6:
		var a := closed[i]; var b := closed[i + 1]
		var n := (b - a).normalized().orthogonal()
		var base := verts.size()
		verts.append_array(PackedVector2Array([a + n, b + n, b - n, a - n]))
		for k in 4: colors.append(Color.WHITE)
		idx.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts; arrays[Mesh.ARRAY_COLOR] = colors; arrays[Mesh.ARRAY_INDEX] = idx
	mesh = ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	canvas = Node2D.new(); add_child(canvas); canvas.draw.connect(_on_draw)
	print("DRAWBENCH renderer=%s driver=%s adapter=%s N=%d" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_video_adapter_name(), N])
	_next()

func _next() -> void:
	case_index += 1
	frame = 0; draw_us = 0; wall_us = 0; drawn_static = false
	if case_index >= cases.size():
		print("DRAWBENCH DONE")
		if not OS.has_feature("web"): get_tree().quit()
		set_process(false)
		return
	canvas.queue_redraw()

func _process(_d: float) -> void:
	var now := Time.get_ticks_usec()
	frame += 1
	if frame > WARMUP: wall_us += now - last
	last = now
	if frame >= WARMUP + FRAMES:
		print("DRAWBENCH %-16s frame=%.2fms draw_calls_in_script=%.2fms per_item=%.1fus drawcalls=%d" % [cases[case_index], wall_us / 1000.0 / FRAMES, draw_us / 1000.0 / FRAMES, float(draw_us) / FRAMES / N, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])
		_next()
		return
	if cases[case_index] != "static_polyline" or not drawn_static:
		canvas.queue_redraw()

func _on_draw() -> void:
	var c: String = cases[case_index]
	var col := Color(0.3, 0.9, 1.0)
	var t := Time.get_ticks_usec()
	for i in N:
		var p := positions[i]
		canvas.draw_set_transform(p, 0.0, Vector2.ONE)
		match c:
			"static_polyline", "polyline_aa": canvas.draw_polyline(closed, col, 2.0, true)
			"polyline_noaa": canvas.draw_polyline(closed, col, 2.0, false)
			"colored_polygon": canvas.draw_colored_polygon(hexagon, col)
			"circle": canvas.draw_circle(Vector2.ZERO, 12.0, col)
			"line_aa_x6":
				for k in 6: canvas.draw_line(closed[k], closed[k + 1], col, 2.0, true)
			"line_noaa_x6":
				for k in 6: canvas.draw_line(closed[k], closed[k + 1], col, 2.0, false)
			"multiline_x6": canvas.draw_multiline(seg_pairs, col, 2.0, true)
			"primitive_x18":
				for k in 18:
					var a := closed[k % 6]; var b := closed[k % 6 + 1]
					canvas.draw_primitive(PackedVector2Array([a, b, b * 0.9, a * 0.9]), PackedColorArray([col, col, col, col]), PackedVector2Array())
			"mesh_cached": canvas.draw_mesh(mesh, null, Transform2D.IDENTITY, col)
			"rect": canvas.draw_rect(Rect2(-10, -10, 20, 20), col)
	if frame > WARMUP: draw_us += Time.get_ticks_usec() - t
	drawn_static = true
