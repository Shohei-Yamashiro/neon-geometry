extends CanvasLayer
## Screen transition: covers the view, swaps the screen underneath, then uncovers it. Keys and clicks are
## held off from start to end, so mashing a button never confirms something on the next screen.
## A swap that reloads the scene sets carry_over, and the rebuilt scene opens covered and uncovers itself.

const Palette := preload("res://scripts/palette.gd")

enum Look { FADE, SHAPE, LINE }

const COVER_TIME := 0.22
const REVEAL_TIME := 0.26
# A slow frame (a scene reload) must not eat the animation.
const MAX_STEP := 1.0 / 30.0
const FILL := Color(0.03, 0.035, 0.07)
const SIDES := 6
const HALO_WIDTH := 30.0
const HALO_STEPS := 12

static var look := Look.SHAPE
static var carry_over := false

var _canvas: Control
var _swap: Callable
var _covering := false
var _t := 1.0


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.draw.connect(_draw_cover)
	add_child(_canvas)
	visible = false
	if carry_over:
		carry_over = false
		_begin(false)


func is_running() -> bool:
	return visible


func run(swap: Callable) -> void:
	if is_running():
		return
	_swap = swap
	_begin(true)


func _begin(covering: bool) -> void:
	_covering = covering
	_t = 0.0
	visible = true
	_canvas.queue_redraw()


func _process(delta: float) -> void:
	if not visible:
		return
	_t += minf(delta, MAX_STEP) / (COVER_TIME if _covering else REVEAL_TIME)
	if _t >= 1.0:
		if _covering:
			_begin(false)
			_swap.call()
		else:
			visible = false
	_canvas.queue_redraw()


func _draw_cover() -> void:
	var size := _canvas.size
	var t := clampf(_t, 0.0, 1.0)
	match look:
		Look.FADE:
			_canvas.draw_rect(Rect2(Vector2.ZERO, size), Color(FILL, t if _covering else 1.0 - t))
		Look.SHAPE:
			# Wide enough for the flat sides to clear the corners.
			var full := size.length() * 0.5 / cos(PI / SIDES) + 30.0
			var radius := full * (t * t if _covering else 1.0 - (1.0 - t) * (1.0 - t))
			_draw_shape(size * 0.5, radius, full * 2.0)
		Look.LINE:
			var x := lerpf(-30.0, size.x + 30.0, smoothstep(0.0, 1.0, t))
			var dark := Rect2(0, 0, x, size.y) if _covering else Rect2(x, 0, size.x - x, size.y)
			if dark.size.x > 0.0:
				_canvas.draw_rect(dark, FILL)
			_glow_line(PackedVector2Array([Vector2(x, -30.0), Vector2(x, size.y + 30.0)]))


# Covering fills the shape; uncovering leaves it as a growing hole.
func _draw_shape(center: Vector2, radius: float, outer: float) -> void:
	if radius < 1.0:
		if not _covering:
			_canvas.draw_rect(Rect2(Vector2.ZERO, _canvas.size), FILL)
		return
	var inner := PackedVector2Array()
	var far := PackedVector2Array()
	for i in SIDES:
		var dir := Vector2.from_angle(TAU * float(i) / SIDES)
		inner.append(center + dir * radius)
		far.append(center + dir * outer)
	if _covering:
		_canvas.draw_colored_polygon(inner, FILL)
	else:
		for i in SIDES:
			var j := (i + 1) % SIDES
			_canvas.draw_colored_polygon(PackedVector2Array([inner[i], far[i], far[j], inner[j]]), FILL)
	inner.append(inner[0])
	inner.append(inner[1])
	_glow_line(inner)


# UI layers get no bloom, so the halo is drawn.
func _glow_line(points: PackedVector2Array) -> void:
	for i in HALO_STEPS:
		var fade := 1.0 - float(i) / HALO_STEPS
		_canvas.draw_polyline(points, Color(Palette.PLAYER, 0.08 * fade * fade), HALO_WIDTH * float(i + 1) / HALO_STEPS, true)
	_canvas.draw_polyline(points, Palette.hdr(Palette.PLAYER.lerp(Color.WHITE, 0.15), 1.1), 3.0, true)
