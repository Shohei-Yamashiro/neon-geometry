extends "res://scripts/weapons/weapon.gd"

# Gravity well: opens where enemies crowd, drags them in and grinds them down. From Lv3 it collapses
# with a blast when it closes; the special is larger and swallows enemy shots.

const Shapes := preload("res://scripts/shapes.gd")
const KNOCK := 10.0
const RINGS := 4
const ARMS := 4

var _cd := 1.5
var _time := 0.0
# {"pos", "age", "tick", "radius"}
var wells: Array[Dictionary] = []


func _ready() -> void:
	super._ready()
	top_level = true
	global_position = Vector2.ZERO
	z_as_relative = false
	z_index = 0


func _physics_process(delta: float) -> void:
	_time += delta
	_cd -= delta
	if _cd <= 0.0:
		var radius := well_radius()
		var spot: Variant = densest_spot(Balance.GRAVITY_RANGE, radius, [], 0.0, Balance.GRAVITY_MIN_RANGE)
		if spot != null:
			_cd = cooldown_of(stat("interval"))
			open_well(spot)
	for i in range(wells.size() - 1, -1, -1):
		var well := wells[i]
		well["age"] = float(well["age"]) + delta
		_pull(well, delta)
		well["tick"] = float(well["tick"]) - delta
		if float(well["tick"]) <= 0.0:
			well["tick"] = Balance.GRAVITY_TICK
			_grind(well)
		if float(well["age"]) >= Balance.GRAVITY_LIFE:
			wells.remove_at(i)
			_close(well)
	if not wells.is_empty():
		queue_redraw()


func well_radius() -> float:
	if is_special():
		return area_of(Balance.GRAVITY_SPECIAL_RADIUS)
	return area_of(stat("radius"))


func open_well(at: Vector2) -> void:
	wells.append({"pos": at, "age": 0.0, "tick": Balance.GRAVITY_TICK, "radius": well_radius()})
	Audio.sfx("nova", 0.6)
	queue_redraw()


func _pull(well: Dictionary, delta: float) -> void:
	var center: Vector2 = well["pos"]
	var reach: float = float(well["radius"]) * Balance.GRAVITY_PULL_REACH
	for enemy in enemies_in_circle(center, reach):
		var offset: Vector2 = center - enemy.global_position
		var dist := offset.length()
		if dist < 4.0:
			continue
		var step: float = (Balance.GRAVITY_PULL + float(enemy.speed) * Balance.GRAVITY_PULL_SHARE) * delta
		enemy.pull(offset / dist, minf(step, dist))
	if is_special():
		var r := float(well["radius"])
		for shot in get_tree().get_nodes_in_group("enemy_shots"):
			if center.distance_squared_to(shot.global_position) <= r * r:
				shot.cancel()


func _grind(well: Dictionary) -> void:
	var damage := damage_of(stat("damage"))
	for enemy in enemies_in_circle(well["pos"], float(well["radius"])):
		enemy.take_damage(damage, Vector2.ZERO, 0.0)


func _close(well: Dictionary) -> void:
	var center: Vector2 = well["pos"]
	var r := float(well["radius"])
	if not is_milestone():
		if fx:
			fx.ring(center, Palette.hdr(Palette.GRAVITY, 1.2), r * 0.5, 0.25)
		return
	var damage := maxi(1, int(round(float(damage_of(stat("damage"))) * Balance.GRAVITY_COLLAPSE_RATIO)))
	Audio.sfx("explode", 1.3)
	for enemy in enemies_in_circle(center, r):
		var away: Vector2 = (enemy.global_position - center).normalized()
		enemy.take_damage(damage, away, KNOCK)
	if fx:
		fx.ring(center, Palette.hdr(Palette.GRAVITY, 1.8), r * 1.1, 0.35)
		fx.burst(center, Palette.hdr(Palette.GRAVITY.lerp(Color.WHITE, 0.3), 1.6), 16, 420.0)


func _draw() -> void:
	# Wells open anywhere in the arena while this node stays at its origin.
	Shapes.reach(self, Shapes.EVERYWHERE)
	for well in wells:
		var center: Vector2 = well["pos"]
		var r := float(well["radius"])
		var age := float(well["age"])
		var grow := 1.0 - pow(1.0 - clampf(age / 0.25, 0.0, 1.0), 2.0)
		var fade := clampf((Balance.GRAVITY_LIFE - age) / 0.3, 0.0, 1.0)
		# About to collapse: the well tightens and brightens.
		var tense := clampf((age - (Balance.GRAVITY_LIFE - 0.5)) / 0.5, 0.0, 1.0) if is_milestone() else 0.0
		r *= grow
		var pit := Color(Palette.GRAVITY.r * 0.08, Palette.GRAVITY.g * 0.08, Palette.GRAVITY.b * 0.2, 0.55 * fade)
		draw_circle(center, r, pit)
		var rim := Palette.hdr(Palette.GRAVITY, 1.4 + tense)
		rim.a = 0.8 * fade
		draw_arc(center, r, 0.0, TAU, 64, rim, 2.0, true)
		# Rings sliding toward the centre, brighter as they close in.
		for k in RINGS:
			var t := fposmod(_time * 0.9 + float(k) / float(RINGS), 1.0)
			var ring := Palette.hdr(Palette.GRAVITY, 1.0 + t)
			ring.a = (0.15 + 0.5 * t) * fade
			draw_arc(center, r * (1.0 - t * 0.9), 0.0, TAU, 48, ring, 1.2, true)
		# Spiral arms turning inward.
		for k in ARMS:
			var arm := PackedVector2Array()
			var base := _time * 2.2 + TAU * float(k) / float(ARMS)
			for j in 9:
				var u := float(j) / 8.0
				arm.append(center + Vector2.from_angle(base + u * 2.4) * r * (1.0 - u * 0.85))
			var line := Palette.hdr(Palette.GRAVITY.lerp(Color.WHITE, 0.25), 1.5)
			line.a = 0.55 * fade
			draw_polyline(arm, line, 1.2, true)
		var core := Palette.hdr(Palette.GRAVITY.lerp(Color.WHITE, 0.5), 2.0 + tense)
		core.a = fade
		draw_colored_polygon(_square(center, 5.0 + 3.0 * tense, _time * 3.0), core)
		# The pull reaches past the rim: a faint dashed ring marks how far.
		var reach := r * Balance.GRAVITY_PULL_REACH
		var far := Palette.hdr(Palette.GRAVITY, 1.0)
		far.a = 0.22 * fade
		# Once the well has opened the dashes keep their shape and only circle, so one is cut and placed 16 times.
		var dash: ArrayMesh = Shapes.arc(reach, 0.0, TAU / 40.0, 4, 1.0) if grow >= 1.0 else null
		for k in 16:
			var a := TAU * float(k) / 16.0 - _time * 0.5
			if dash != null:
				draw_mesh(dash, null, Transform2D(a, center), far)
			else:
				draw_arc(center, reach, a, a + TAU / 40.0, 4, far, 1.0, true)


func _square(at: Vector2, size: float, turn: float) -> PackedVector2Array:
	var shape := PackedVector2Array()
	for k in 4:
		shape.append(at + Vector2.from_angle(turn + PI * 0.5 * float(k)) * size)
	return shape
