extends SceneTree
# Renders shapes with the engine's draw calls and with the cached meshes, and reports the pixel difference.
const Shapes := preload("res://scripts/shapes.gd")
const Palette := preload("res://scripts/palette.gd")
var canvas: Node2D
var mode := 0
var frame := 0
var images := []

func _initialize() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CANVAS
	var we := WorldEnvironment.new(); we.environment = env; root.add_child(we)
	canvas = Node2D.new(); root.add_child(canvas); canvas.draw.connect(_draw)

func _shapes() -> Array:
	var star := PackedVector2Array()
	for i in 6:
		star.append(Vector2.from_angle(0.3 + PI * i / 3.0) * (40.0 if i % 2 == 0 else 12.0))
	return [Palette.regular_polygon(3, 30, 0.2), Palette.regular_polygon(5, 30, 0.1), Palette.regular_polygon(6, 16, 0.7), star, Palette.regular_polygon(7, 36, 0.0), Palette.regular_polygon(4, 7, 0.4)]

func _open_line() -> PackedVector2Array:
	return PackedVector2Array([Vector2(-20, 46), Vector2(-4, 40), Vector2(8, 48), Vector2(22, 42)])


func _draw() -> void:
	var shapes := _shapes()
	var widths := [2.0, 1.0, 1.5, 2.0, 2.5, 1.5]
	for i in shapes.size():
		var at := Vector2(60 + i * 100, 60)
		var col := Palette.hdr(Palette.ENEMIES[i % 5], 1.6)
		var fill := Color(0.18, 0.12, 0.2, 0.9)
		var pts: PackedVector2Array = shapes[i]
		for row in 2:
			var rot := 0.0 if row == 0 else 0.37
			var pos := at + Vector2(0, row * 110)
			if mode == 0:
				canvas.draw_set_transform(pos, rot, Vector2.ONE)
				canvas.draw_colored_polygon(pts, fill)
				canvas.draw_polyline(Palette.closed(pts), col, widths[i], true)
				canvas.draw_circle(Vector2(0, 0), 4.0, Color(col, 0.5))
				canvas.draw_polyline(_open_line(), col, widths[i], true)
				canvas.draw_arc(Vector2.ZERO, 44.0, 0.0, 1.1 + i, 12 + i * 2, col, widths[i], true)
			else:
				var xf := Transform2D(rot, pos)
				canvas.draw_mesh(Shapes.fill(["cmp_fill", i], pts), null, xf, fill)
				canvas.draw_mesh(Shapes.line(["cmp_line", i], Palette.closed(pts), widths[i]), null, xf, col)
				canvas.draw_mesh(Shapes.disc(), null, Transform2D(0.0, Vector2(4, 4), 0.0, pos), Color(col, 0.5))
				canvas.draw_mesh(Shapes.line(["cmp_open", i], _open_line(), widths[i]), null, xf, col)
				canvas.draw_mesh(Shapes.arc(44.0, 0.0, 1.1 + i, 12 + i * 2, widths[i]), null, xf, col)

func _process(_d: float) -> bool:
	frame += 1
	if frame == 10 or frame == 20:
		images.append(root.get_viewport().get_texture().get_image())
		if OS.has_environment("SHAPE_DUMP"):
			images[-1].save_png("%s/cmp%d.png" % [OS.get_environment("SHAPE_DUMP"), mode])
		mode = 1
		canvas.queue_redraw()
	if frame == 21:
		var a: Image = images[0]; var b: Image = images[1]
		var maxd := 0.0; var sumd := 0.0; var n := 0; var lit := 0
		for y in a.get_height():
			for x in a.get_width():
				var ca := a.get_pixel(x, y); var cb := b.get_pixel(x, y)
				var d := maxf(absf(ca.r - cb.r), maxf(absf(ca.g - cb.g), absf(ca.b - cb.b)))
				maxd = maxf(maxd, d); sumd += d
				if d > 0.02: n += 1
				if ca.r + ca.g + ca.b > 0.05: lit += 1
		print("COMPARE max_diff=%.4f mean_diff=%.6f pixels_over_0.02=%d of %d lit" % [maxd, sumd / (a.get_width() * a.get_height()), n, lit])
		return true
	return false
