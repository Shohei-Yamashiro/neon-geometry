extends CanvasLayer
## Screen transition: a hexagon grows over the view, the screen is swapped underneath, then the cover opens
## as a growing hexagonal hole. Keys and clicks are held off from start to end, so mashing a button never
## confirms something on the next screen.
## A swap that reloads the scene sets carry_over, and the rebuilt scene opens covered and uncovers itself.

signal finished

const Palette := preload("res://scripts/palette.gd")

const COVER_TIME := 0.22
const REVEAL_TIME := 0.26
# A slow frame (a scene reload) must not eat the animation.
const MAX_STEP := 1.0 / 30.0
const FILL := Color(0.03, 0.035, 0.07)
const SIDES := 6
const HALO_WIDTH := 30.0
const HALO_STEPS := 12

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
			finished.emit()
	_canvas.queue_redraw()


# Covering fills the shape; uncovering leaves it as a growing hole.
func _draw_cover() -> void:
	var size := _canvas.size
	var center := size * 0.5
	var t := clampf(_t, 0.0, 1.0)
	# Wide enough for the flat sides to clear the corners.
	var full := size.length() * 0.5 / cos(PI / SIDES) + HALO_WIDTH
	var radius := maxf(1.0, full * (t * t if _covering else 1.0 - (1.0 - t) * (1.0 - t)))
	var shape := PackedVector2Array()
	for i in SIDES:
		shape.append(center + Vector2.from_angle(TAU * float(i) / SIDES) * radius)
	if _covering:
		_canvas.draw_colored_polygon(shape, FILL)
	else:
		var out := full * 2.0 / radius
		for i in SIDES:
			var a := shape[i]
			var b := shape[(i + 1) % SIDES]
			_canvas.draw_colored_polygon(PackedVector2Array([a, center + (a - center) * out, center + (b - center) * out, b]), FILL)
	# Two points past the start, so the last corner joins cleanly.
	shape.append(shape[0])
	shape.append(shape[1])
	# UI layers get no bloom, so the halo is drawn.
	for i in HALO_STEPS:
		var fade := 1.0 - float(i) / HALO_STEPS
		_canvas.draw_polyline(shape, Color(Palette.PLAYER, 0.08 * fade * fade), HALO_WIDTH * float(i + 1) / HALO_STEPS, true)
	_canvas.draw_polyline(shape, Palette.hdr(Palette.PLAYER.lerp(Color.WHITE, 0.15), 1.1), 3.0, true)
