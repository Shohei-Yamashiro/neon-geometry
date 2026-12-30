extends Node2D

# The move passive's dodge, shown where it happened: afterimages of the ship left behind along its path and a
# few speed lines streaking back past it. Sharp and quick, with no screen tint, so it reads as a miss and not
# as a hit (owner 2026-12-19).

const Palette := preload("res://scripts/palette.gd")

const COLOR := Color(0.3, 0.6, 1.0)
const LIFE := 0.32
const GHOSTS := 3
const GHOST_GAP := 20.0
const GHOST_RADIUS := 14.0
const LINES := 6
const LINE_LENGTH := 90.0
const LINE_SPREAD := 34.0
const LINE_SPEED := 520.0

var dir := Vector2.RIGHT
var age := 0.0
# Where each speed line sits across the path and how far along it starts: [side offset, lead].
var _lines: Array = []


func _ready() -> void:
	z_index = 2
	add_to_group("afterimages")
	for k in LINES:
		var side := lerpf(-LINE_SPREAD, LINE_SPREAD, float(k) / float(LINES - 1))
		_lines.append([side, 30.0 - absf(side) * 0.9])


func _physics_process(delta: float) -> void:
	age += delta
	if age >= LIFE:
		queue_free()
		return
	queue_redraw()


func clear_afterimages() -> void:
	queue_free()


func strength() -> float:
	return clampf(1.0 - age / LIFE, 0.0, 1.0)


func _draw() -> void:
	var left := strength()
	var across := dir.orthogonal()
	# Afterimages: the ship's hexagon, left behind along the path, the farthest one the faintest.
	for k in GHOSTS:
		var back := float(k + 1) * GHOST_GAP * (1.0 + (1.0 - left) * 0.6)
		var ghost := Palette.hdr(COLOR, 1.8)
		ghost.a = left * (1.0 - float(k) / float(GHOSTS)) * 0.8
		var shape := PackedVector2Array()
		for p in Palette.regular_polygon(6, GHOST_RADIUS, 0.0):
			shape.append(p - dir * back)
		draw_polyline(Palette.closed(shape), ghost, 1.6, true)
	# Speed lines: thin streaks beside the ship that shoot backwards, bright at the head.
	for line in _lines:
		var head: Vector2 = across * float(line[0]) + dir * (float(line[1]) - LINE_SPEED * age)
		var tail := head - dir * LINE_LENGTH * (0.5 + 0.5 * left)
		var bright := Palette.hdr(COLOR.lerp(Color.WHITE, 0.5), 2.2)
		bright.a = left
		var dim := Color(COLOR, 0.0)
		draw_polyline_colors(PackedVector2Array([tail, head]), PackedColorArray([dim, bright]), 1.6, true)
