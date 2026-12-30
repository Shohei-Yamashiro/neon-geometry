extends "res://scripts/weapons/weapon.gd"

# Orbital strike: marks the densest group of enemies, then a pillar of light lands there after a short delay.
# Lv3 marks a second group, the special marks three and stuns what it hits.

const KNOCK := 12.0
const PILLAR_SHOW := 0.38
const PILLAR_HEIGHT := 900.0

var _cd := 1.2
var _time := 0.0
# {"pos", "age", "radius", "landed"}
var marks: Array[Dictionary] = []


func _ready() -> void:
	super._ready()
	add_to_group("afterimages")
	top_level = true
	global_position = Vector2.ZERO
	z_index = 4


func strike_count() -> int:
	return 3 if is_special() else (2 if is_milestone() else 1)


func _physics_process(delta: float) -> void:
	_time += delta
	_cd -= delta
	if _cd <= 0.0:
		var spots := pick_spots()
		if not spots.is_empty():
			_cd = cooldown_of(stat("interval"))
			Audio.sfx("place", 1.5)
			for spot: Vector2 in spots:
				marks.append({"pos": spot, "age": 0.0, "radius": _radius(), "landed": false})
	for i in range(marks.size() - 1, -1, -1):
		var mark := marks[i]
		mark["age"] = float(mark["age"]) + delta
		if not mark["landed"] and float(mark["age"]) >= Balance.STRIKE_DELAY:
			mark["landed"] = true
			land(mark["pos"], float(mark["radius"]))
		if float(mark["age"]) >= Balance.STRIKE_DELAY + PILLAR_SHOW:
			marks.remove_at(i)
	if not marks.is_empty():
		queue_redraw()


# Marks still counting down stay: they have yet to hit.
func clear_afterimages() -> void:
	marks = marks.filter(func(mark: Dictionary) -> bool: return not mark["landed"])
	queue_redraw()


func _radius() -> float:
	return area_of(stat("radius"))


# The densest group first, then the next densest ones that do not overlap it.
func pick_spots() -> Array:
	var spots: Array = []
	var r := _radius()
	for i in strike_count():
		var spot: Variant = densest_spot(Balance.STRIKE_RANGE, r, spots, r * Balance.STRIKE_SPACING)
		if spot == null:
			break
		spots.append(spot)
	return spots


func land(at: Vector2, radius: float) -> void:
	var damage := damage_of(stat("damage"))
	Audio.sfx("beam")
	for enemy in enemies_in_circle(at, radius):
		if is_special():
			enemy.apply_stun(Balance.STRIKE_STUN)
		enemy.take_damage(damage, (enemy.global_position - at).normalized(), KNOCK)
	if fx:
		fx.ring(at, Palette.hdr(Palette.STRIKE, 1.8), radius, 0.3)
		fx.burst(at, Palette.hdr(Palette.STRIKE.lerp(Color.WHITE, 0.4), 1.6), 14, 380.0)


func _draw() -> void:
	for mark in marks:
		var at: Vector2 = mark["pos"]
		var r := float(mark["radius"])
		var age := float(mark["age"])
		if not mark["landed"]:
			# The marker: a hexagon closing in on the blast circle, with a steady rim showing where it will land.
			var t := clampf(age / Balance.STRIKE_DELAY, 0.0, 1.0)
			var rim := Palette.hdr(Palette.STRIKE, 1.0)
			rim.a = 0.25 + 0.3 * t
			draw_arc(at, r, 0.0, TAU, 48, rim, 1.0, true)
			var hex := Palette.regular_polygon(6, r * (1.6 - 0.6 * t), _time * 1.5)
			for i in hex.size():
				hex[i] += at
			var edge := Palette.hdr(Palette.STRIKE, 1.2 + t)
			edge.a = 0.4 + 0.6 * t
			draw_polyline(Palette.closed(hex), edge, 1.5, true)
			for k in 4:
				var d := Vector2.from_angle(PI * 0.5 * float(k))
				draw_line(at + d * r * 0.15, at + d * r * (0.45 - 0.2 * t), edge, 1.2, true)
			# A thin guide line from above, thickening as the strike nears.
			var guide := Palette.hdr(Palette.STRIKE, 1.0)
			guide.a = 0.15 + 0.25 * t
			SoftDraw.beam(self, at, at + Vector2(0, -PILLAR_HEIGHT), 2.0 + 5.0 * t, guide, 0.0, 0.5)
			continue
		# Landed: brightest on the frame of impact, then the pillar thins and fades out upward. The glow strength
		# fades with the alpha: HDR colours above the glow threshold keep blooming at low alpha, so fading the
		# alpha alone left a bright pillar that vanished all at once (owner, 2026-12-13).
		var s := clampf((age - Balance.STRIKE_DELAY) / PILLAR_SHOW, 0.0, 1.0)
		var fade := pow(1.0 - s, 2.0)
		var thin := 1.0 - 0.85 * s
		var top := at + Vector2(0, -PILLAR_HEIGHT)
		var glow := Palette.hdr(Palette.STRIKE, 0.6 + 0.6 * fade)
		glow.a = 0.5 * fade
		SoftDraw.beam(self, at, top, r * 0.9 * thin, glow, 0.0, 0.3 + 0.6 * s)
		var body := Palette.hdr(Palette.STRIKE, 0.7 + 1.3 * fade)
		body.a = 0.9 * fade
		SoftDraw.beam(self, at, top, r * 0.4 * thin, body, 0.0, 0.3 + 0.6 * s)
		var core := Palette.hdr(Palette.STRIKE.lerp(Color.WHITE, 0.6), 0.8 + 1.8 * fade)
		core.a = fade
		SoftDraw.beam(self, at, top, r * 0.14 * thin, core, 0.0, 0.3 + 0.6 * s)
		# A pool of light hides where the pillar meets the ground.
		var pool := Palette.hdr(Palette.STRIKE.lerp(Color.WHITE, 0.3), 0.7 + 1.3 * fade)
		pool.a = 0.8 * fade
		SoftDraw.glow(self, at, r * (0.7 + 0.5 * s), pool)
