extends "res://scripts/weapons/weapon.gd"

# Prism: a crystal behind the ship focuses a thin beam on the enemy with the most HP. The longer the beam
# holds one target, the harder it burns. Lv3 adds a second crystal with its own beam on the next toughest;
# with the special, an enemy the beam finishes bursts into light that scatters onto those around it.

const KNOCK := 0.0
# Each crystal trails behind the ship at this distance and catches up at this rate (per second). With two
# crystals they sit this far to either side of the trail spot.
const CRYSTAL_TRAIL := 40.0
const CRYSTAL_FOLLOW := 3.5
const CRYSTAL_SIZE := 9.0
const CRYSTAL_APART := 20.0
const BURST_SHOW := 0.25
# A beam grows out of its crystal at this speed (px/s) and only burns once it touches the target.
const BEAM_EXTEND := 1800.0
# A beam whose target is finished (or lost) stays where it was and fades out over this long, while a new
# beam grows from the crystal to the next target (owner 2026-12-16: jumping straight across looked restless).
const FADE_TIME := 0.4
const BURST_RAYS := 8
const STRANDS := 4
const STRAND_STEPS := 14

var _time := 0.0
# One crystal per beam, in beam order.
var crystals: Array[Vector2] = []
# One per beam: {"target", "held": seconds the beam has touched this target, "tick", "end",
# "tip": drawn end, growing out to "end", "lit"}
var beams: Array[Dictionary] = []
# Beams left behind, fading: {"crystal": index, "to", "heat", "drift", "age"}
var fades: Array[Dictionary] = []
# {"pos", "age", "radius"}
var _bursts: Array[Dictionary] = []


func _ready() -> void:
	super._ready()
	add_to_group("afterimages")
	top_level = true
	global_position = Vector2.ZERO
	z_index = 3


func beam_count() -> int:
	return 2 if is_milestone() else 1


# 1.0 on a fresh target, rising to the level's "ramp" after PRISM_RAMP_TIME on the same one.
func ramp_of(held: float) -> float:
	return lerpf(1.0, float(stat("ramp")), clampf(held / Balance.PRISM_RAMP_TIME, 0.0, 1.0))


func _physics_process(delta: float) -> void:
	_time += delta
	while beams.size() < beam_count():
		beams.append({"target": null, "held": 0.0, "tick": 0.0, "end": Vector2.ZERO, "tip": Vector2.ZERO, "lit": false})
	_move_crystals(delta)
	var origin := player.global_position
	for i in beams.size():
		var held = beams[i]["target"]
		if held == null:
			# An enemy something else finished is freed by now and compares equal to null: a beam that is
			# still lit had a target, so it is let go like any other.
			if beams[i]["lit"]:
				_let_go(i)
			continue
		if not _alive(held):
			_let_go(i)
			continue
		var reach := origin.distance_to(held.global_position)
		# A far target is only a stand-in: it is let go once something comes within the near range.
		if reach > Balance.PRISM_RANGE * 1.1 or (reach > Balance.PRISM_NEAR_RANGE * 1.1 and _within(origin, Balance.PRISM_NEAR_RANGE) != null):
			_let_go(i)
	for i in beams.size():
		var beam := beams[i]
		# The burn keeps its own beat across targets, so weak enemies do not fall one per frame.
		beam["tick"] = maxf(0.0, float(beam["tick"]) - delta)
		if beam["target"] == null:
			beam["target"] = toughest_enemy()
			beam["held"] = 0.0
		var target = beam["target"]
		if target == null:
			continue
		# A new beam always starts at its crystal and grows out to the target.
		if not beam["lit"]:
			beam["tip"] = crystals[i]
			beam["lit"] = true
		beam["end"] = target.global_position
		beam["tip"] = (beam["tip"] as Vector2).move_toward(beam["end"], BEAM_EXTEND * delta)
		if not (beam["tip"] as Vector2).is_equal_approx(beam["end"]):
			continue
		beam["held"] = float(beam["held"]) + delta
		if float(beam["tick"]) <= 0.0:
			beam["tick"] = cooldown_of(Balance.PRISM_TICK)
			_burn(i)
	for i in range(fades.size() - 1, -1, -1):
		fades[i]["age"] = float(fades[i]["age"]) + delta
		if float(fades[i]["age"]) >= FADE_TIME:
			fades.remove_at(i)
	for i in range(_bursts.size() - 1, -1, -1):
		_bursts[i]["age"] = float(_bursts[i]["age"]) + delta
		if float(_bursts[i]["age"]) >= BURST_SHOW:
			_bursts.remove_at(i)
	queue_redraw()


func clear_afterimages() -> void:
	fades.clear()
	_bursts.clear()
	queue_redraw()


# Where crystal `index` of `count` wants to float: behind the ship, two of them side by side.
func crystal_rest(index: int, count: int) -> Vector2:
	var rest: Vector2 = player.global_position - player.facing * CRYSTAL_TRAIL
	if count < 2:
		return rest
	return rest + player.facing.orthogonal() * CRYSTAL_APART * (-1.0 if index == 0 else 1.0)


# The crystals float to their spots a little late, so they swing round as the ship turns. When the second
# one appears it splits off from the first.
func _move_crystals(delta: float) -> void:
	var count := beams.size()
	while crystals.size() < count:
		crystals.append(crystals[0] if not crystals.is_empty() else crystal_rest(0, count))
	for i in count:
		crystals[i] = crystals[i].lerp(crystal_rest(i, count), 1.0 - exp(-CRYSTAL_FOLLOW * delta))


# Drops the beam's target. What was drawn stays behind as a fading beam, and the beam goes dark so that
# its next target gets a new one from the crystal.
func _let_go(index: int) -> void:
	var beam := beams[index]
	if beam["lit"]:
		fades.append({
			"crystal": index,
			"to": beam["tip"],
			"heat": _heat(beam),
			"drift": _time * 0.7 + float(beam["held"]) * 0.25,
			"age": 0.0,
		})
	beam["target"] = null
	beam["lit"] = false


func _heat(beam: Dictionary) -> float:
	return clampf(float(beam["held"]) / Balance.PRISM_RAMP_TIME, 0.0, 1.0)


func _alive(target) -> bool:
	return target != null and is_instance_valid(target) and target.alive


# The enemy with the most HP that no other beam is on: within PRISM_NEAR_RANGE when anything is that close,
# otherwise out to PRISM_RANGE, so the beam guards the ship first and is never dark with enemies in view.
func toughest_enemy() -> Node2D:
	var origin := player.global_position
	var near := _within(origin, Balance.PRISM_NEAR_RANGE)
	return near if near != null else _within(origin, Balance.PRISM_RANGE)


func _within(origin: Vector2, reach: float) -> Node2D:
	var best: Node2D = null
	var best_hp := 0
	for node in get_tree().get_nodes_in_group("enemies"):
		if origin.distance_squared_to(node.global_position) > reach * reach:
			continue
		var taken := false
		for beam in beams:
			if beam["target"] == node:
				taken = true
		if not taken and int(node.hp) > best_hp:
			best_hp = int(node.hp)
			best = node
	return best


func _burn(index: int) -> void:
	var beam := beams[index]
	var target = beam["target"]
	var damage := maxi(1, int(round(float(damage_of(stat("damage"))) * ramp_of(float(beam["held"])))))
	var at: Vector2 = target.global_position
	target.take_damage(damage, Vector2.ZERO, KNOCK)
	if fx:
		fx.burst(at, Palette.hdr(Palette.spectrum(_time * 0.7 + float(beam["held"]) * 0.25), 1.6), 2, 140.0)
	if target.alive:
		return
	beam["tip"] = at
	_let_go(index)
	if is_special():
		scatter(at, damage)


# The special: light bursting out of a finished enemy onto everything near it.
func scatter(at: Vector2, tick_damage: int) -> void:
	var radius := area_of(Balance.PRISM_BURST_RADIUS)
	var damage := maxi(1, int(round(float(tick_damage) * Balance.PRISM_BURST_RATIO)))
	Audio.sfx("nova", 1.7)
	for enemy in enemies_in_circle(at, radius):
		enemy.take_damage(damage, (enemy.global_position - at).normalized(), KNOCK)
	_bursts.append({"pos": at, "age": 0.0, "radius": radius})
	if fx:
		for k in Palette.SPECTRUM.size():
			fx.ring(at, Palette.hdr(Palette.SPECTRUM[k], 1.6), radius * (0.6 + 0.2 * float(k)), 0.25 + 0.05 * float(k))


func crystal_pos(index: int) -> Vector2:
	return crystals[index] + Vector2(0, sin(_time * 2.4 + float(index) * 1.7) * 3.0)


func _draw() -> void:
	var firing: Array[bool] = []
	firing.resize(crystals.size())
	for fade in fades:
		var left := 1.0 - float(fade["age"]) / FADE_TIME
		_draw_beam(crystal_pos(int(fade["crystal"])), fade["to"], float(fade["heat"]), float(fade["drift"]), left)
	for i in beams.size():
		var beam := beams[i]
		if not beam["lit"] or not _alive(beam["target"]):
			continue
		firing[i] = true
		_draw_beam(crystal_pos(i), beam["tip"], _heat(beam), _time * 0.7 + float(beam["held"]) * 0.25, 1.0)
	# The crystals: tall hexagons, brighter while firing.
	for i in crystals.size():
		var at := crystal_pos(i)
		var shell := PackedVector2Array()
		for p: Vector2 in [Vector2(0, -1.5), Vector2(0.8, -0.6), Vector2(0.8, 0.6), Vector2(0, 1.5), Vector2(-0.8, 0.6), Vector2(-0.8, -0.6)]:
			shell.append(at + p * CRYSTAL_SIZE)
		draw_colored_polygon(shell, Color(Palette.PRISM.r * 0.15, Palette.PRISM.g * 0.2, Palette.PRISM.b * 0.3, 0.9))
		draw_polyline(Palette.closed(shell), Palette.hdr(Palette.PRISM, 2.0 if firing[i] else 1.1), 1.5, true)
		draw_line(shell[0], shell[3], Palette.hdr(Palette.spectrum(_time * 0.7 + float(i) * 0.5), 1.6 if firing[i] else 0.7), 1.0, true)
	for burst in _bursts:
		var t := float(burst["age"]) / BURST_SHOW
		var at: Vector2 = burst["pos"]
		var r := float(burst["radius"])
		for k in BURST_RAYS:
			var dir := Vector2.from_angle(TAU * float(k) / float(BURST_RAYS) + 0.3)
			var ray := Palette.hdr(Palette.SPECTRUM[k % Palette.SPECTRUM.size()], 2.0)
			ray.a = 1.0 - t
			SoftDraw.beam(self, at + dir * r * t * 0.6, at + dir * r * (0.3 + 0.7 * t), 3.5, ray, 0.3, 0.3)


# Light split by the crystal: a braid of thin coloured strands whose colours keep drifting along the spectrum.
# The braid opens wider and burns brighter the longer the beam has held its target (`heat`). `alpha` below 1
# is a beam fading out: it thins as it dims.
func _draw_beam(from: Vector2, to: Vector2, heat: float, drift: float, alpha: float) -> void:
	var glow := Palette.hdr(Palette.spectrum(drift), 1.0)
	glow.a = (0.22 + 0.25 * heat) * alpha
	SoftDraw.beam(self, from, to, (8.0 + 10.0 * heat) * alpha, glow, 0.05, 0.05)
	var along := to - from
	var side := along.normalized().orthogonal()
	var spread := (3.5 + 6.0 * heat) * (0.4 + 0.6 * alpha)
	for k in STRANDS:
		var points := PackedVector2Array()
		var colors := PackedColorArray()
		var phase := TAU * float(k) / float(STRANDS)
		for j in STRAND_STEPS + 1:
			var u := float(j) / float(STRAND_STEPS)
			var sway := sin(phase + u * PI * 5.0 - _time * 9.0) * sin(u * PI) * spread
			points.append(from + along * u + side * sway)
			var tint := Palette.hdr(Palette.spectrum(drift + float(k) / float(STRANDS) + u * 0.6), 1.1 + 0.3 * heat)
			tint.a = 0.95 * alpha
			colors.append(tint)
		draw_polyline_colors(points, colors, (1.8 + 1.0 * heat) * (0.4 + 0.6 * alpha), true)
	# The focus on the target grows as the beam heats up: a spinning square inside a tightening ring.
	var spot := 5.0 + 9.0 * heat
	SoftDraw.glow(self, to, spot * 2.2, Color(glow, (0.35 + 0.3 * heat) * alpha))
	var focus := Palette.hdr(Palette.spectrum(drift + 0.5).lerp(Color.WHITE, 0.25), 1.4 + 0.4 * heat)
	focus.a = alpha
	draw_colored_polygon(_square(to, spot * 0.6, _time * 5.0), focus)
	var ring := Palette.hdr(Palette.spectrum(drift + 0.25), 1.4 + heat)
	ring.a = (0.5 + 0.4 * heat) * alpha
	draw_polyline(Palette.closed(_square(to, spot * 1.5, -_time * 2.5)), ring, 1.3, true)


func _square(at: Vector2, size: float, turn: float) -> PackedVector2Array:
	var shape := PackedVector2Array()
	for k in 4:
		shape.append(at + Vector2.from_angle(turn + PI * 0.5 * float(k)) * size)
	return shape
