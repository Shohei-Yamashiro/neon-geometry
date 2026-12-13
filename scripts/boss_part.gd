extends Node2D

# One target on the boss: an armour pod or the core. Weapons treat it like an enemy (same fields and calls),
# but it never moves on its own and shrugs off knockback, pulls, slows and stuns. Parts stay out of the crowd
# grid; the game adds every part to each grid query instead, since the core is wider than any enemy.
# A guarded part (the core while armoured) still blocks bullets and hurts on contact but takes no damage,
# and stays out of the "enemies" group so aimed weapons do not waste shots on it.

const Palette := preload("res://scripts/palette.gd")
const Balance := preload("res://scripts/balance.gd")
const Audio := preload("res://scripts/audio.gd")

signal broken(part: Node2D)

var kind := "boss_pod"
var radius := Balance.BOSS_POD_RADIUS
var hp := Balance.BOSS_POD_HP
var max_hp := Balance.BOSS_POD_HP
var speed := 0.0
var contact_damage := Balance.BOSS_POD_CONTACT_DAMAGE
var alive := true
var guarded := false
var color := Palette.ENEMIES[1]
var sides := 5
var spiky := false
# Outline other than a regular polygon: "plate" (an armour plate wrapping the core), "hull" (a stretched
# polygon), "dart" (a slim arrowhead pointing along +x), "wing" (swept wings pointing along +x). Look trials for the boss design (T-20261213-001).
var shape := ""
var plate_orbit := 0.0
var plate_inner := 0.0
var plate_outer := 0.0
var plate_span := 0.0
var behavior := ""
var _flash := 0.0
var _age := 0.0
var _shard_hit := false
var _burn_time := 0.0
var _burn_tick := 0.0
var _burn_damage := 0
# 0..1 while the part charges an attack: the body whitens, like a normal enemy winding up.
var charge := 0.0
# 0..1 while the swept wings open out of the broken shell (the change of form); 1 once open.
var unfold := 1.0
# 0..1 as a launch nears: the runway bars on a plate light up from the core outwards.
var launch_glow := 0.0


func setup(part_kind: String, part_hp: int, part_radius: float, part_sides: int, part_color: Color, contact: int) -> void:
	kind = part_kind
	hp = part_hp
	max_hp = part_hp
	radius = part_radius
	sides = part_sides
	color = part_color
	contact_damage = int(round(float(contact) * Balance.ENEMY_DAMAGE_MULT))


func _ready() -> void:
	add_to_group("boss_parts")
	if not guarded:
		add_to_group("enemies")
	z_index = 2


func set_guarded(on: bool) -> void:
	guarded = on
	if not alive:
		return
	if on:
		remove_from_group("enemies")
	elif is_inside_tree() and not is_in_group("enemies"):
		add_to_group("enemies")
	queue_redraw()


func take_damage(amount: int, _from_dir: Vector2 = Vector2.ZERO, _knockback: float = 0.0) -> void:
	if not alive:
		return
	if guarded:
		# The shield flickers so the player sees the hit land on armour.
		_flash = 0.05
		queue_redraw()
		return
	hp -= amount
	_flash = 0.08
	queue_redraw()
	Audio.sfx("hit")
	if hp <= 0:
		hp = 0
		alive = false
		remove_from_group("enemies")
		remove_from_group("boss_parts")
		broken.emit(self)


func apply_slow(_factor: float, _duration: float) -> void:
	pass


func apply_stun(_duration: float) -> void:
	pass


func is_stunned() -> bool:
	return false


func pull(_toward: Vector2, _distance: float) -> void:
	pass


func apply_burn(damage: int, duration: float, _spread := 0.0) -> void:
	if _burn_time <= 0.0:
		_burn_tick = Balance.MINE_BURN_TICK
	_burn_time = maxf(_burn_time, duration)
	_burn_damage = maxi(_burn_damage, damage)


func is_burning() -> bool:
	return _burn_time > 0.0


func _physics_process(delta: float) -> void:
	_age += delta
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		if _flash == 0.0:
			queue_redraw()
	if _burn_time > 0.0 and alive:
		_burn_time -= delta
		_burn_tick -= delta
		if _burn_tick <= 0.0:
			_burn_tick += Balance.MINE_BURN_TICK
			take_damage(_burn_damage)
	if charge > 0.0:
		queue_redraw()


func outline(r: float) -> PackedVector2Array:
	match shape:
		"plate":
			# Five corners in boss space, shifted into the part's own space (the part sits at plate_orbit on +x).
			var pts := PackedVector2Array()
			for corner in [[plate_inner, -plate_span], [plate_outer, -plate_span * 0.8], [plate_outer + 12.0, 0.0], [plate_outer, plate_span * 0.8], [plate_inner, plate_span]]:
				pts.append(Vector2.from_angle(corner[1]) * corner[0] - Vector2(plate_orbit, 0.0))
			return pts
		"hull":
			var hull := Palette.regular_polygon(sides, r, 0.0)
			for i in hull.size():
				hull[i] = Vector2(hull[i].x * 1.45, hull[i].y * 0.8)
			return hull
		"dart":
			return PackedVector2Array([Vector2(r * 1.25, 0.0), Vector2(-r * 0.8, r * 0.75), Vector2(-r * 0.8, -r * 0.75)])
		"wing":
			# Swept wings: five corners, the hangar booms folded back. While unfolding, the wings open sideways.
			var span := lerpf(0.5, 1.05, unfold)
			return PackedVector2Array([Vector2(r * lerpf(0.7, 1.2, unfold), 0.0), Vector2(-r * 0.9, r * span), Vector2(-r * 0.4, r * 0.28), Vector2(-r * 0.4, -r * 0.28), Vector2(-r * 0.9, -r * span)])
	if not spiky:
		return Palette.regular_polygon(sides, r, -PI / 2.0)
	var points := PackedVector2Array()
	for i in sides * 2:
		var reach := r if i % 2 == 0 else r * 0.62
		points.append(Vector2.from_angle(-PI / 2.0 + PI * float(i) / float(sides)) * reach)
	return points


func _draw() -> void:
	var tint := color.lerp(Color.WHITE, 0.5 * charge)
	var edge := Palette.hdr(tint, 1.6 + charge)
	var fill := Color(tint.r * 0.2, tint.g * 0.12, tint.b * 0.2, 0.92)
	if _flash > 0.0:
		edge = Palette.hdr(Color.WHITE, 2.0)
		fill = Color(1.0, 1.0, 1.0, 0.55 if not guarded else 0.25)
	var body := outline(radius)
	draw_colored_polygon(body, fill)
	draw_polyline(Palette.closed(body), edge, 3.5 if shape == "plate" else 2.5)
	if shape == "plate":
		_draw_plate_detail(body, tint)
	elif guarded and shape == "" and not spiky:
		_draw_core_detail(tint)
	if shape == "":
		var inner := Palette.regular_polygon(sides, radius * 0.45, PI / 2.0)
		draw_polyline(Palette.closed(inner), Palette.hdr(tint, 1.1), 1.5)
	elif shape == "dart" or shape == "wing":
		var core_line := PackedVector2Array([Vector2(radius * 0.55, 0.0), Vector2(-radius * 0.35, radius * 0.3), Vector2(-radius * 0.35, -radius * 0.3)])
		draw_polyline(Palette.closed(core_line), Palette.hdr(tint, 1.1), 1.5)
	elif shape == "hull":
		var inner_hull := Palette.regular_polygon(sides, radius * 0.45, 0.0)
		draw_polyline(Palette.closed(inner_hull), Palette.hdr(tint, 1.1), 1.5)
	if guarded:
		# A faint shell around the guarded core.
		var shell := Palette.hdr(color, 1.0)
		shell.a = 0.35 + 0.1 * sin(_age * 4.0)
		draw_arc(Vector2.ZERO, radius + 7.0, 0.0, TAU, 40, shell, 2.0)
	elif max_hp > 0:
		# A thin arc of remaining health hugging the part.
		var left := float(hp) / float(max_hp)
		var bar := Palette.hdr(tint, 1.3)
		bar.a = 0.8
		if shape == "plate":
			draw_arc(Vector2(-plate_orbit, 0.0), plate_outer + 20.0, -plate_span * 0.8, -plate_span * 0.8 + plate_span * 1.6 * left, 16, bar, 2.0)
		else:
			draw_arc(Vector2.ZERO, radius + 6.0, -PI / 2.0, -PI / 2.0 + TAU * left, 32, bar, 2.0)


# Heavy armour from lines and rectangles only: an inset seam, a row of vents and two bolts per plate.
func _draw_plate_detail(body: PackedVector2Array, tint: Color) -> void:
	var seam := Palette.hdr(tint, 0.9)
	seam.a = 0.7
	var middle := Vector2.ZERO
	for p in body:
		middle += p
	middle /= float(body.size())
	var inset := PackedVector2Array()
	for p in body:
		inset.append(middle + (p - middle) * 0.72)
	draw_polyline(Palette.closed(inset), seam, 1.5)
	var bright := Palette.hdr(tint, 1.4)
	for k in 3:
		# A runway: three bars along the plate's axis. Before a launch they light up one by one, outwards.
		var lit := clampf(launch_glow * 3.0 - float(k), 0.0, 1.0)
		var bar := bright.lerp(Palette.hdr(Color.WHITE, 2.4), lit)
		_draw_plate_rect(plate_inner + 9.0 + 6.0 * float(k), 0.0, 16.0 - 3.0 * float(k), 2.5 + 1.5 * lit, bar)
	for side in [-1.0, 1.0]:
		_draw_plate_rect(plate_outer - 7.0, side * plate_span * 0.62, 5.0, 5.0, bright)


# A small rectangle set on the plate in boss space: `reach` from the boss centre, `angle` off the plate's axis.
func _draw_plate_rect(reach: float, angle: float, wide: float, deep: float, col: Color) -> void:
	var centre := Vector2.from_angle(angle) * reach - Vector2(plate_orbit, 0.0)
	var out := Vector2.from_angle(angle) * deep * 0.5
	var along := Vector2.from_angle(angle).orthogonal() * wide * 0.5
	draw_colored_polygon(PackedVector2Array([centre - out - along, centre + out - along, centre + out + along, centre - out + along]), col)


# The shielded core: seven short spokes between the outer and inner outline, like heavy ribs.
func _draw_core_detail(tint: Color) -> void:
	var rib := Palette.hdr(tint, 1.0)
	rib.a = 0.8
	for i in sides:
		var dir := Vector2.from_angle(-PI / 2.0 + TAU * float(i) / float(sides))
		draw_line(dir * radius * 0.5, dir * radius * 0.85, rib, 3.0)
