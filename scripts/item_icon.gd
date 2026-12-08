extends Control

# Badge for a weapon or passive, drawn like the shapes in play: a dark plate framed and marked by lines glowing
# in the item's own colour, with level pips underneath. Weapons sit in squares with cut corners, passives in
# circles, and a weapon at its special gets a gold frame. Icons are exempt from the warm/cool art rule,
# so every item can have a hue of its own.

const Palette := preload("res://scripts/palette.gd")
const Balance := preload("res://scripts/balance.gd")

const COLORS := {
	"blaster": Color(0.2, 0.55, 1.0),
	"homing": Color(0.2, 0.78, 0.4),
	"orbit": Color(0.55, 0.38, 1.0),
	"nova": Color(1.0, 0.55, 0.15),
	"laser": Color(1.0, 0.25, 0.45),
	"wings": Color(0.15, 0.8, 0.9),
	"chain": Color(0.95, 0.8, 0.15),
	"tesseract": Color(0.1, 0.65, 0.6),
	"mine": Color(0.9, 0.3, 0.15),
	"drain": Color(0.8, 0.25, 0.85),
	"attack": Color(1.0, 0.3, 0.25),
	"rate": Color(1.0, 0.75, 0.15),
	"move": Color(0.35, 0.85, 0.3),
	"magnet": Color(0.95, 0.4, 0.75),
	"max_hp": Color(0.95, 0.35, 0.5),
	"regen": Color(0.2, 0.8, 0.6),
	"area": Color(1.0, 0.5, 0.2),
	"armor": Color(0.75, 0.85, 1.0),
	"growth": Color(0.3, 0.65, 1.0),
	"shard": Color(0.6, 0.45, 1.0),
	"gravity": Color(0.38, 0.42, 1.0),
	"prism": Color(0.85, 0.97, 1.0),
	"shuttle": Color(0.6, 0.95, 0.3),
	"strike": Color(1.0, 0.5, 0.72),
	"burst": Color(0.5, 0.78, 1.0),
}
const PLATE := Color(0.03, 0.05, 0.09)
const GEM_COLOR := Color(0.45, 1.0, 0.8)
const GOLD := Color(1.0, 0.85, 0.35)
var item_id := ""
var is_weapon := true
var level := 0
# Highlights the pip that the next pick would fill.
var preview := false
@export var icon_size := 44.0
@export var show_pips := true


func configure(id: String, weapon: bool, lv: int, show_preview: bool = false) -> void:
	# The HUD calls this every frame; the badge is only drawn again when something on it changed.
	if id == item_id and weapon == is_weapon and lv == level and show_preview == preview:
		return
	item_id = id
	is_weapon = weapon
	level = lv
	preview = show_preview
	queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(icon_size, icon_size + (14.0 if show_pips else 0.0))
	size = custom_minimum_size


func _draw() -> void:
	var s := icon_size
	var c := Vector2(s, s) * 0.5
	var color: Color = COLORS.get(item_id, Color(0.5, 0.6, 0.7))
	var special := is_weapon and level >= Balance.SPECIAL_STAGE
	var frame := _frame(c, s * 0.5 - 1.5)
	draw_colored_polygon(frame, PLATE)
	if item_id == "":
		draw_polyline(Palette.closed(frame), Color(0.5, 0.6, 0.7, 0.3), 1.0, true)
		return
	# A faint wash of the item's colour, brightest behind the symbol.
	draw_circle(c, s * 0.38, Color(color.r, color.g, color.b, 0.1))
	_glow_line(Palette.closed(frame), GOLD if special else color, 1.6 if special else 1.2, 0.8 if special else 0.55)
	_draw_symbol(c, s * 0.36, color, 1.5 * s / 44.0)
	if show_pips:
		_draw_pips(Vector2(s * 0.5, s + 7.0 * _pip_scale()), color.lightened(0.2))


# Weapons: a square with cut corners (eight sides). Passives: a circle.
func _frame(c: Vector2, r: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	if not is_weapon:
		for k in 40:
			points.append(c + Vector2.from_angle(TAU * float(k) / 40.0) * r)
		return points
	var cut := r * 0.34
	for p: Vector2 in [Vector2(-r + cut, -r), Vector2(r - cut, -r), Vector2(r, -r + cut), Vector2(r, r - cut),
			Vector2(r - cut, r), Vector2(-r + cut, r), Vector2(-r, r - cut), Vector2(-r, -r + cut)]:
		points.append(c + p)
	return points


# A stroke drawn like the shapes in play: two faint halos, a coloured body and a near-white core.
func _glow_line(points: PackedVector2Array, color: Color, width: float, strength := 1.0) -> void:
	draw_polyline(points, Color(color.r, color.g, color.b, 0.12 * strength), width * 5.0, true)
	draw_polyline(points, Color(color.r, color.g, color.b, 0.25 * strength), width * 2.8, true)
	draw_polyline(points, Palette.hdr(Color(color.r, color.g, color.b, strength), 1.3), width * 1.5, true)
	draw_polyline(points, Palette.hdr(Color(color.lerp(Color.WHITE, 0.7), strength), 1.6), width * 0.6, true)


func _glow_seg(a: Vector2, b: Vector2, color: Color, width: float, strength := 1.0) -> void:
	_glow_line(PackedVector2Array([a, b]), color, width, strength)


# A closed outline over a faint fill of the same colour.
func _glow_shape(points: PackedVector2Array, color: Color, width: float) -> void:
	draw_colored_polygon(points, Color(color.r, color.g, color.b, 0.28))
	_glow_line(Palette.closed(points), color, width)


func _arc_points(c: Vector2, r: float, from: float, to: float, steps := 16) -> PackedVector2Array:
	var points := PackedVector2Array()
	for k in steps + 1:
		points.append(c + Vector2.from_angle(lerpf(from, to, float(k) / float(steps))) * r)
	return points


func _poly(c: Vector2, sides: int, r: float, rotation: float) -> PackedVector2Array:
	var points := Palette.regular_polygon(sides, r, rotation)
	for i in points.size():
		points[i] += c
	return points


func _diamond(c: Vector2, along: float, across: float, angle: float) -> PackedVector2Array:
	var d := Vector2.from_angle(angle)
	var n := d.orthogonal()
	return PackedVector2Array([c + d * along, c + n * across, c - d * along, c - n * across])


func _arrow_head(tip: Vector2, dir: Vector2, length: float, width: float) -> PackedVector2Array:
	var n := dir.orthogonal()
	return PackedVector2Array([tip, tip - dir * length + n * width, tip - dir * length * 0.6, tip - dir * length - n * width])


# Each symbol is taken from how the item looks in play, so the icon and the effect read as one thing.
func _draw_symbol(c: Vector2, r: float, color: Color, w: float) -> void:
	var faint := Color(color.r, color.g, color.b, 0.4)
	match item_id:
		"blaster":
			# The bolt as it flies: a pointed dart with speed lines behind it.
			_glow_shape(_along(c, r, -PI * 0.25, [
				Vector2(1.05, 0), Vector2(0.45, 0.26), Vector2(-0.35, 0.12), Vector2(-0.35, -0.12), Vector2(0.45, -0.26),
			]), color, w)
			for lane: Array in [[0.0, -0.55, -1.05], [0.3, -0.5, -0.8], [-0.3, -0.5, -0.8]]:
				var a := _along(c, r, -PI * 0.25, [Vector2(lane[1], lane[0]), Vector2(lane[2], lane[0])])
				_glow_line(a, color, w * 0.8, 0.8)
		"homing":
			# A missile curving up onto a target reticle, its trail fading behind it.
			var arc := _arc_points(c + Vector2(-r * 0.1, r * 0.25), r * 0.6, PI * 0.8, PI * 1.6, 12)
			_glow_line(arc, color, w * 0.8, 0.6)
			var head := arc[arc.size() - 1]
			var dir := (head - arc[arc.size() - 2]).normalized()
			_glow_shape(_arrow_head(head + dir * r * 0.32, dir, r * 0.5, r * 0.24), color, w)
			var target := c + Vector2(r * 0.62, -r * 0.62)
			_glow_line(_arc_points(target, r * 0.26, 0.0, TAU, 20), color, w * 0.8)
			for k in 4:
				var d := Vector2.from_angle(PI * 0.5 * float(k))
				_glow_seg(target + d * r * 0.26, target + d * r * 0.42, color, w * 0.7)
		"orbit":
			# The blades as they spin in play: three diamonds on a faint ring round the ship.
			draw_arc(c, r * 0.78, 0.0, TAU, 40, faint, w * 0.7, true)
			_glow_shape(_diamond(c, r * 0.2, r * 0.2, 0.0), color, w * 0.8)
			for i in 3:
				var a := -PI * 0.5 + TAU * float(i) / 3.0
				var at := c + Vector2.from_angle(a) * r * 0.78
				var tangent := Vector2.from_angle(a + PI * 0.5)
				var radial := Vector2.from_angle(a)
				_glow_shape(PackedVector2Array([at + tangent * r * 0.48, at + radial * r * 0.19,
					at - tangent * r * 0.33, at - radial * r * 0.19]), color, w)
		"nova":
			# A wave rolling out from the ship: a lit core, a bright ring and a fainter one beyond it.
			_glow_shape(_poly(c, 8, r * 0.22, PI / 8.0), color, w)
			_glow_line(_arc_points(c, r * 0.6, 0.0, TAU, 32), color, w)
			_glow_line(_arc_points(c, r * 0.98, 0.0, TAU, 40), color, w * 0.8, 0.5)
		"laser":
			# A straight beam from its emitter, with a wide soft halo.
			var a := c + Vector2(-r * 0.8, r * 0.8)
			var b := c + Vector2(r * 1.05, -r * 1.05)
			draw_line(a, b, Color(color.r, color.g, color.b, 0.2), w * 6.0, true)
			_glow_seg(a, b, color, w * 1.2)
			_glow_shape(_diamond(a, r * 0.3, r * 0.3, PI * 0.25), color, w)
		"wings":
			# Three feathers fanning out on each side behind the ship.
			var base := c + Vector2(0, r * 0.75)
			for side in [-1.0, 1.0]:
				for i in 3:
					var dir := Vector2.from_angle(-PI * 0.5 + side * (0.3 + 0.42 * float(i)))
					var tip := base + dir * r * (1.6 - 0.22 * float(i))
					var n := dir.orthogonal() * r * 0.15
					_glow_shape(PackedVector2Array([base + n * 0.3, base.lerp(tip, 0.55) + n, tip, base - n * 0.3]),
						color, w * (1.0 - 0.15 * float(i)))
		"chain":
			# A bolt jumping between two marked enemies.
			var bolt := PackedVector2Array()
			for p: Vector2 in [Vector2(0.3, -1.0), Vector2(-0.45, 0.08), Vector2(-0.02, 0.08), Vector2(-0.3, 0.95),
					Vector2(0.5, -0.2), Vector2(0.08, -0.2)]:
				bolt.append(c + p * r * 0.9)
			_glow_shape(bolt, color, w)
			for p in [c + Vector2(-r * 0.85, -r * 0.6), c + Vector2(r * 0.85, r * 0.55)]:
				_glow_line(Palette.closed(_diamond(p, r * 0.16, r * 0.16, 0.0)), color, w * 0.7, 0.8)
		"tesseract":
			# The hypercube as drawn in play: a cube nested in a cube, corners joined, inside its faint field.
			draw_circle(c, r * 1.0, Color(color.r, color.g, color.b, 0.12))
			var outer := _poly(c, 4, r * 0.95, PI * 0.25)
			var inner := _poly(c, 4, r * 0.42, PI * 0.25)
			for i in 4:
				_glow_seg(outer[i], inner[i], color, w * 0.8, 0.7)
			_glow_line(Palette.closed(outer), color, w)
			_glow_shape(inner, color, w)
		"mine":
			# The mine as laid in play: a hexagonal casing with a lit core, inside its dashed trigger ring.
			for k in 10:
				var a := TAU * float(k) / 10.0
				draw_arc(c, r * 1.0, a, a + TAU / 20.0, 4, faint, w * 0.8, true)
			_glow_line(Palette.closed(_poly(c, 6, r * 0.6, PI / 6.0)), color, w)
			_glow_shape(_poly(c, 6, r * 0.26, PI / 6.0), color, w)
		"drain":
			# The ship tied to an enemy by a wavering beam, with health flowing back to the ship.
			var a := c + Vector2(-r * 0.62, r * 0.5)
			var b := c + Vector2(r * 0.62, -r * 0.5)
			var wave := PackedVector2Array()
			var side := (b - a).orthogonal().normalized()
			for k in 13:
				var t := float(k) / 12.0
				wave.append(a.lerp(b, t) + side * sin(t * TAU * 1.5) * r * 0.2)
			_glow_line(wave, color, w * 0.8)
			_glow_shape(_diamond(a, r * 0.3, r * 0.3, 0.0), color, w)
			_glow_shape(_poly(b, 3, r * 0.34, -PI * 0.5), color, w)
			_glow_shape(_cross(c + Vector2(-r * 0.62, -r * 0.45), r * 0.3, r * 0.1), GEM_COLOR, w * 0.8)
		"attack":
			# A blade of light with a short guard.
			_glow_shape(_along(c, r, -PI * 0.25, [
				Vector2(1.1, 0), Vector2(0.8, 0.16), Vector2(-0.35, 0.16), Vector2(-0.35, -0.16), Vector2(0.8, -0.16),
			]), color, w)
			var guard := _along(c, r, -PI * 0.25, [Vector2(-0.4, 0.45), Vector2(-0.4, -0.45), Vector2(-0.45, 0), Vector2(-0.95, 0)])
			_glow_seg(guard[0], guard[1], color, w)
			_glow_seg(guard[2], guard[3], color, w)
		"rate":
			# A clock whose hand sweeps so fast it leaves fading afterimages behind it.
			_glow_line(_arc_points(c, r * 0.95, 0.0, TAU, 36), color, w)
			for k in 4:
				var d := Vector2.from_angle(PI * 0.5 * float(k))
				_glow_seg(c + d * r * 0.7, c + d * r * 0.95, color, w * 0.7)
			var hand_angle := -PI * 0.5 + PI * 0.55
			for k in 4:
				var a := hand_angle - 0.32 * float(4 - k)
				draw_line(c, c + Vector2.from_angle(a) * r * 0.7, Color(color.r, color.g, color.b, 0.2 + 0.16 * float(k)), w * 1.5, true)
			draw_colored_polygon(_sector(c, r * 0.7, hand_angle - 1.3, hand_angle), Color(color.r, color.g, color.b, 0.28))
			_glow_seg(c, c + Vector2.from_angle(hand_angle) * r * 0.72, color, w * 1.1)
			_glow_shape(_poly(c, 8, r * 0.12, 0.0), color, w * 0.8)
		"move":
			# Three chevrons racing forward, the lead one brightest.
			for i in 3:
				var x := r * (-0.75 + 0.55 * float(i))
				var chevron := PackedVector2Array([c + Vector2(x, -r * 0.6), c + Vector2(x + r * 0.45, 0), c + Vector2(x, r * 0.6)])
				_glow_line(chevron, color, w * 1.1, 0.45 + 0.275 * float(i))
		"magnet":
			# A horseshoe pulling in an XP gem shaped like the ones in play.
			var u := PackedVector2Array()
			var m := c + Vector2(0, r * 0.15)
			u.append_array(_arc_points(m, r * 0.85, 0.0, PI, 12))
			u.append(m + Vector2(-r * 0.85, -r * 0.7))
			u.append(m + Vector2(-r * 0.42, -r * 0.7))
			u.append_array(_arc_points(m, r * 0.42, PI, 0.0, 12))
			u.append(m + Vector2(r * 0.42, -r * 0.7))
			u.append(m + Vector2(r * 0.85, -r * 0.7))
			_glow_shape(u, color, w)
			_glow_shape(_diamond(c + Vector2(0, -r * 0.75), r * 0.24, r * 0.24, PI * 0.5), GEM_COLOR, w)
		"max_hp":
			# A heart with a small plus beside it.
			var heart := PackedVector2Array()
			for k in 40:
				var t := TAU * float(k) / 40.0
				var x := 16.0 * pow(sin(t), 3)
				var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
				heart.append(c + Vector2(x - 2.0, -y + 1.0) * r * 0.85 / 16.0)
			_glow_shape(heart, color, w)
			_glow_shape(_cross(c + Vector2(r * 0.72, -r * 0.62), r * 0.3, r * 0.1), color, w * 0.8)
		"regen":
			# A cross inside two arrows chasing each other round.
			_glow_shape(_cross(c, r * 0.45, r * 0.15), color, w)
			for side in [0.0, PI]:
				var end: float = side + PI - 0.55
				_glow_line(_arc_points(c, r * 0.88, side + 0.25, end, 12), color, w * 0.9)
				var tip := c + Vector2.from_angle(end) * r * 0.88
				_glow_shape(_arrow_head(tip + Vector2.from_angle(end + PI * 0.5) * r * 0.2, Vector2.from_angle(end + PI * 0.5),
					r * 0.38, r * 0.22), color, w * 0.8)
		"area":
			# A blast ring pushed outward: a lit centre, the old reach dashed, the new reach glowing with arrows.
			_glow_shape(_poly(c, 8, r * 0.16, 0.0), color, w)
			for k in 8:
				var a0 := TAU * float(k) / 8.0
				draw_arc(c, r * 0.4, a0, a0 + TAU / 16.0, 4, faint, w * 0.8, true)
			_glow_line(_arc_points(c, r * 0.62, 0.0, TAU, 32), color, w)
			for k in 4:
				var d := Vector2.from_angle(PI * 0.25 + PI * 0.5 * float(k))
				_glow_seg(c + d * r * 0.62, c + d * r * 0.85, color, w * 0.9)
				_glow_shape(_arrow_head(c + d * r * 1.15, d, r * 0.36, r * 0.24), color, w * 0.8)
		"armor":
			# A broad, angular shield: straight sides and a blunt, cut bottom rather than a point.
			var shield := PackedVector2Array()
			for p: Vector2 in [Vector2(-0.85, -0.78), Vector2(0.85, -0.78), Vector2(0.85, 0.28), Vector2(0.38, 0.85), Vector2(-0.38, 0.85), Vector2(-0.85, 0.28)]:
				shield.append(c + p * r)
			_glow_shape(shield, color, w)
			_glow_line(PackedVector2Array([c + Vector2(-r * 0.5, -r * 0.25), c + Vector2(0, r * 0.15), c + Vector2(r * 0.5, -r * 0.25)]), color, w)
		"growth":
			# The XP gem tiers stacked as they grow: a diamond, then a hexagon, then a larger octagon rising behind.
			var tiers := [[Vector2(0.42, -0.4), 8, 0.52, PI / 8.0, 0.55], [Vector2(0.0, 0.08), 6, 0.42, 0.0, 0.8], [Vector2(-0.4, 0.5), 4, 0.32, PI * 0.5, 1.0]]
			for tier: Array in tiers:
				var shape := _poly(c + (tier[0] as Vector2) * r, tier[1], tier[2] * r, tier[3])
				draw_colored_polygon(shape, PLATE)
				draw_colored_polygon(shape, Color(GEM_COLOR, 0.18 * tier[4]))
				_glow_line(Palette.closed(shape), GEM_COLOR, w, tier[4])
		"gravity":
			# The well as drawn in play: rings closing on a bright core, with spiral arms turning inward.
			_glow_line(_arc_points(c, r * 1.0, 0.0, TAU, 40), color, w * 0.8, 0.5)
			_glow_line(_arc_points(c, r * 0.6, 0.0, TAU, 32), color, w)
			for k in 4:
				var arm := PackedVector2Array()
				for j in 7:
					var u := float(j) / 6.0
					arm.append(c + Vector2.from_angle(PI * 0.5 * float(k) + u * 1.5) * r * (1.25 - u * 0.95))
				_glow_line(arm, color, w * 0.7, 0.8)
			_glow_shape(_diamond(c, r * 0.2, r * 0.2, 0.0), color, w)
		"prism":
			# The crystal, and its beam narrowing onto a focus point.
			var crystal := c + Vector2(-r * 0.55, r * 0.35)
			var shell := PackedVector2Array()
			for p: Vector2 in [Vector2(0, -1.5), Vector2(0.8, -0.6), Vector2(0.8, 0.6), Vector2(0, 1.5), Vector2(-0.8, 0.6), Vector2(-0.8, -0.6)]:
				shell.append(crystal + p * r * 0.38)
			_glow_shape(shell, color, w)
			var focus := c + Vector2(r * 0.75, -r * 0.7)
			for off in [-0.2, 0.2]:
				draw_line(crystal + Vector2(0, off * r), focus, faint, w * 0.8, true)
			_glow_seg(crystal, focus, color, w * 0.9)
			_glow_shape(_diamond(focus, r * 0.22, r * 0.22, 0.0), color, w * 0.8)
			_glow_line(Palette.closed(_diamond(focus, r * 0.42, r * 0.42, PI * 0.25)), color, w * 0.6, 0.7)
		"shuttle":
			# The square muzzle, the bolt flying out of it, and the narrow U of its way out and back.
			var muzzle := c + Vector2(-r * 0.7, r * 0.55)
			_glow_line(Palette.closed(_poly(muzzle, 4, r * 0.34, PI * 0.25)), color, w)
			var dir := Vector2(1, -1).normalized()
			var n := dir.orthogonal()
			var far := muzzle + dir * r * 1.85
			var path := PackedVector2Array([muzzle + n * r * 0.16, far + n * r * 0.16])
			path.append_array(_arc_points(far, r * 0.16, dir.angle() + PI * 0.5, dir.angle() - PI * 0.5, 6))
			path.append(muzzle - n * r * 0.16)
			_glow_line(path, color, w * 0.6, 0.6)
			_glow_shape(_diamond(muzzle + dir * r * 1.1 + n * r * 0.16, r * 0.42, r * 0.16, dir.angle()), color, w)
		"strike":
			# The hexagonal marker on the ground and the pillar of light coming down onto it.
			var ground := c + Vector2(0, r * 0.45)
			_glow_line(Palette.closed(_poly(ground, 6, r * 0.62, 0.0)), color, w)
			for k in 4:
				var d := Vector2.from_angle(PI * 0.5 * float(k))
				_glow_seg(ground + d * r * 0.2, ground + d * r * 0.4, color, w * 0.6, 0.8)
			draw_line(c + Vector2(0, -r * 1.15), ground, Color(color.r, color.g, color.b, 0.22), w * 5.0, true)
			_glow_seg(c + Vector2(0, -r * 1.15), ground, color, w * 1.2)
		"burst":
			# The charge gauge three quarters round the ship, and the fan it lets go.
			var ship := c + Vector2(-r * 0.45, r * 0.4)
			_glow_line(_arc_points(ship, r * 0.48, PI * 0.25, PI * 1.75, 16), color, w)
			_glow_shape(_diamond(ship, r * 0.16, r * 0.16, 0.0), color, w * 0.7)
			var aim := -PI * 0.25
			var fan := PackedVector2Array([ship + Vector2.from_angle(aim) * r * 0.62])
			fan.append_array(_arc_points(ship, r * 1.75, aim - 0.42, aim + 0.42, 8))
			_glow_shape(fan, color, w)
		"shard":
			# A broken enemy on the left; its pieces fly off to the right as the player's own diamonds.
			var body := c + Vector2(-r * 0.5, r * 0.2)
			var tri := _poly(body, 3, r * 0.55, -PI * 0.5)
			_glow_seg(tri[0], tri[1].lerp(tri[0], 0.45), color, w * 0.8, 0.7)
			_glow_seg(tri[1], tri[2], color, w * 0.8, 0.7)
			_glow_seg(tri[2], tri[0].lerp(tri[2], 0.55), color, w * 0.8, 0.7)
			for shard: Array in [[Vector2(0.55, -0.7), -0.9], [Vector2(0.8, 0.05), -0.1], [Vector2(0.5, 0.75), 0.7]]:
				var at: Vector2 = c + (shard[0] as Vector2) * r
				var angle: float = shard[1]
				draw_line(body.lerp(at, 0.35), at.lerp(body, 0.25), faint, w * 0.8, true)
				_glow_shape(_diamond(at, r * 0.34, r * 0.15, angle), color, w * 0.9)


const SEG_WIDTH := 5.0
const SEG_SPECIAL_WIDTH := 8.0
const SEG_POINT := 3.0
const SEG_HEIGHT := 8.0
const SEG_GAP := 1.0


# Pips are sized for a 44px icon and shrink with smaller ones so the row never overruns its tile.
func _pip_scale() -> float:
	return minf(1.0, icon_size / 44.0)


# A row of interlocking right-pointing hexagons, one per stage, reading like a single arrow gauge.
func _draw_pips(center: Vector2, color: Color) -> void:
	var k := _pip_scale()
	var count := Balance.MAX_STAGE + (1 if is_weapon else 0)
	var total := (SEG_POINT - SEG_GAP) * k
	for i in count:
		total += ((SEG_SPECIAL_WIDTH if i + 1 == Balance.SPECIAL_STAGE else SEG_WIDTH) + SEG_GAP) * k
	var x := center.x - total * 0.5
	for i in count:
		var stage := i + 1
		var width := (SEG_SPECIAL_WIDTH if stage == Balance.SPECIAL_STAGE else SEG_WIDTH) * k
		var owned := stage <= level and not (preview and stage == level)
		var next := preview and stage == level
		var tint := GOLD if stage == Balance.SPECIAL_STAGE else color
		var seg := _arrow_hexagon(x, center.y, width, k)
		if owned:
			draw_colored_polygon(seg, tint)
		elif next:
			draw_colored_polygon(seg, Color.WHITE)
		else:
			draw_polyline(Palette.closed(seg), Color(tint.r, tint.g, tint.b, 0.4), 1.0, true)
		x += width + SEG_GAP * k


# Notched on the left and pointed on the right, so each segment nests into the previous one.
func _arrow_hexagon(left: float, mid_y: float, width: float, k: float) -> PackedVector2Array:
	var top := mid_y - SEG_HEIGHT * k * 0.5
	var bottom := mid_y + SEG_HEIGHT * k * 0.5
	var point := SEG_POINT * k
	return PackedVector2Array([
		Vector2(left, top), Vector2(left + width, top), Vector2(left + width + point, mid_y),
		Vector2(left + width, bottom), Vector2(left, bottom), Vector2(left + point, mid_y),
	])


# Points given as (along, across) in units of r, laid along the direction `angle` from c.
func _along(c: Vector2, r: float, angle: float, points: Array) -> PackedVector2Array:
	var dir := Vector2.from_angle(angle)
	var out := PackedVector2Array()
	for p: Vector2 in points:
		out.append(c + dir * p.x * r + dir.orthogonal() * p.y * r)
	return out


func _sector(c: Vector2, r: float, from: float, to: float) -> PackedVector2Array:
	var points := PackedVector2Array([c])
	for k in 9:
		points.append(c + Vector2.from_angle(lerpf(from, to, float(k) / 8.0)) * r)
	return points


# A plus sign as a single 12-point outline.
func _cross(c: Vector2, arm: float, half: float) -> PackedVector2Array:
	return PackedVector2Array([
		c + Vector2(-half, -arm), c + Vector2(half, -arm), c + Vector2(half, -half), c + Vector2(arm, -half),
		c + Vector2(arm, half), c + Vector2(half, half), c + Vector2(half, arm), c + Vector2(-half, arm),
		c + Vector2(-half, half), c + Vector2(-arm, half), c + Vector2(-arm, -half), c + Vector2(-half, -half),
	])
