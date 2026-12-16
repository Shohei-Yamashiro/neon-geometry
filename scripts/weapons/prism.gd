extends "res://scripts/weapons/weapon.gd"

# Prism: a crystal beside the ship focuses a thin beam on the enemy with the most HP. The longer the beam
# holds one target, the harder it burns. Lv3 splits a second beam onto the next toughest; with the special,
# an enemy the beam finishes bursts into light that scatters onto those around it.

const KNOCK := 0.0
# The crystal trails behind the ship at this distance and catches up at this rate (per second).
const CRYSTAL_TRAIL := 40.0
const CRYSTAL_FOLLOW := 3.5
const CRYSTAL_SIZE := 9.0
const BURST_SHOW := 0.25
# A beam stays drawn on a finished enemy this long, so a one-tick kill still shows what did it.
const KILL_GLOW := 0.14
const BURST_RAYS := 8
const STRANDS := 4
const STRAND_STEPS := 14

var _time := 0.0
var _crystal := Vector2.ZERO
var _crystal_set := false
# One per beam: {"target", "held", "tick", "end", "tip": drawn end, sweeping after "end", "lit",
# "glow": seconds the beam stays drawn on the spot of its last kill}
var beams: Array[Dictionary] = []
# {"pos", "age", "radius"}
var _bursts: Array[Dictionary] = []


func _ready() -> void:
	super._ready()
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
	# The crystal floats to a spot behind the ship, a little late, so it swings round as the ship turns.
	var rest: Vector2 = player.global_position - player.facing * CRYSTAL_TRAIL
	if not _crystal_set:
		_crystal = rest
		_crystal_set = true
	_crystal = _crystal.lerp(rest, 1.0 - exp(-CRYSTAL_FOLLOW * delta))
	while beams.size() < beam_count():
		beams.append({"target": null, "held": 0.0, "tick": 0.0, "end": Vector2.ZERO, "tip": Vector2.ZERO, "lit": false, "glow": 0.0})
	var origin := player.global_position
	for beam in beams:
		if not _alive(beam["target"]):
			beam["target"] = null
			continue
		var reach := origin.distance_to(beam["target"].global_position)
		# A far target is only a stand-in: it is dropped once something comes within the near range.
		if reach > Balance.PRISM_FAR_RANGE * 1.1 or (reach > Balance.PRISM_RANGE * 1.1 and _any_near(origin)):
			beam["target"] = null
	for beam in beams:
		beam["glow"] = maxf(0.0, float(beam["glow"]) - delta)
		# The burn keeps its own beat across targets: a fresh target is not burnt the instant it is picked,
		# so the beam is seen to arrive first and weak enemies do not fall one per frame.
		beam["tick"] = maxf(0.0, float(beam["tick"]) - delta)
		if beam["target"] == null:
			beam["target"] = toughest_enemy()
			beam["held"] = 0.0
		var target = beam["target"]
		if target == null:
			if float(beam["glow"]) <= 0.0:
				beam["lit"] = false
			continue
		# A beam that was dark starts from the crystal; one that changes target sweeps across from the old one.
		if not beam["lit"]:
			beam["tip"] = _crystal
			beam["lit"] = true
		beam["tip"] = (beam["tip"] as Vector2).move_toward(target.global_position, BEAM_SWEEP * delta)
		beam["held"] = float(beam["held"]) + delta
		beam["end"] = target.global_position
		if float(beam["tick"]) <= 0.0:
			beam["tick"] = cooldown_of(Balance.PRISM_TICK)
			_burn(beam)
	for i in range(_bursts.size() - 1, -1, -1):
		_bursts[i]["age"] = float(_bursts[i]["age"]) + delta
		if float(_bursts[i]["age"]) >= BURST_SHOW:
			_bursts.remove_at(i)
	queue_redraw()


func _alive(target) -> bool:
	return target != null and is_instance_valid(target) and target.alive


# The enemy with the most HP that no other beam is already on: within PRISM_RANGE when anything is that close,
# otherwise out to PRISM_FAR_RANGE, so the beam is never dark while enemies are in view.
func toughest_enemy() -> Node2D:
	var origin := player.global_position
	var near := _toughest_within(origin, Balance.PRISM_RANGE)
	return near if near != null else _toughest_within(origin, Balance.PRISM_FAR_RANGE)


func _toughest_within(origin: Vector2, reach: float) -> Node2D:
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


func _any_near(origin: Vector2) -> bool:
	return _toughest_within(origin, Balance.PRISM_RANGE) != null


func _burn(beam: Dictionary) -> void:
	var target = beam["target"]
	var damage := maxi(1, int(round(float(damage_of(stat("damage"))) * ramp_of(float(beam["held"])))))
	var at: Vector2 = target.global_position
	target.take_damage(damage, Vector2.ZERO, KNOCK)
	if fx:
		fx.burst(at, Palette.hdr(Palette.spectrum(_time * 0.7 + float(beam["held"]) * 0.25), 1.6), 2, 140.0)
	if target.alive:
		return
	beam["target"] = null
	beam["tip"] = at
	beam["glow"] = KILL_GLOW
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


func _crystal_pos() -> Vector2:
	return _crystal + Vector2(0, sin(_time * 2.4) * 3.0)


func _draw() -> void:
	var from := _crystal_pos()
	var lit := false
	for beam in beams:
		if not _alive(beam["target"]) and float(beam["glow"]) <= 0.0:
			continue
		lit = true
		var to: Vector2 = beam["tip"]
		var heat := clampf(float(beam["held"]) / Balance.PRISM_RAMP_TIME, 0.0, 1.0)
		# Light split by the crystal: a braid of thin coloured strands whose colours keep drifting along the
		# spectrum. The braid opens wider and burns brighter the longer the beam holds its target.
		var drift := _time * 0.7 + float(beam["held"]) * 0.25
		var glow := Palette.hdr(Palette.spectrum(drift), 1.0)
		glow.a = 0.22 + 0.25 * heat
		SoftDraw.beam(self, from, to, 8.0 + 10.0 * heat, glow, 0.05, 0.05)
		var along := to - from
		var side := along.normalized().orthogonal()
		var spread := 3.5 + 6.0 * heat
		for k in STRANDS:
			var points := PackedVector2Array()
			var colors := PackedColorArray()
			var phase := TAU * float(k) / float(STRANDS)
			for j in STRAND_STEPS + 1:
				var u := float(j) / float(STRAND_STEPS)
				var sway := sin(phase + u * PI * 5.0 - _time * 9.0) * sin(u * PI) * spread
				points.append(from + along * u + side * sway)
				var tint := Palette.hdr(Palette.spectrum(drift + float(k) / float(STRANDS) + u * 0.6), 1.1 + 0.3 * heat)
				tint.a = 0.95
				colors.append(tint)
			draw_polyline_colors(points, colors, 1.8 + 1.0 * heat, true)
		# The focus on the target grows as the beam heats up: a spinning square inside a tightening ring.
		var spot := 5.0 + 9.0 * heat
		SoftDraw.glow(self, to, spot * 2.2, Color(glow, 0.35 + 0.3 * heat))
		var focus := Palette.hdr(Palette.spectrum(drift + 0.5).lerp(Color.WHITE, 0.25), 1.4 + 0.4 * heat)
		draw_colored_polygon(_square(to, spot * 0.6, _time * 5.0), focus)
		var ring := Palette.hdr(Palette.spectrum(drift + 0.25), 1.4 + heat)
		ring.a = 0.5 + 0.4 * heat
		draw_polyline(Palette.closed(_square(to, spot * 1.5, -_time * 2.5)), ring, 1.3, true)
	# The crystal: a tall hexagon, brighter while it is firing.
	var shell := PackedVector2Array()
	for p: Vector2 in [Vector2(0, -1.5), Vector2(0.8, -0.6), Vector2(0.8, 0.6), Vector2(0, 1.5), Vector2(-0.8, 0.6), Vector2(-0.8, -0.6)]:
		shell.append(from + p * CRYSTAL_SIZE)
	draw_colored_polygon(shell, Color(Palette.PRISM.r * 0.15, Palette.PRISM.g * 0.2, Palette.PRISM.b * 0.3, 0.9))
	draw_polyline(Palette.closed(shell), Palette.hdr(Palette.PRISM, 2.0 if lit else 1.1), 1.5, true)
	draw_line(shell[0], shell[3], Palette.hdr(Palette.spectrum(_time * 0.7), 1.6 if lit else 0.7), 1.0, true)
	for burst in _bursts:
		var t := float(burst["age"]) / BURST_SHOW
		var at: Vector2 = burst["pos"]
		var r := float(burst["radius"])
		for k in BURST_RAYS:
			var dir := Vector2.from_angle(TAU * float(k) / float(BURST_RAYS) + 0.3)
			var ray := Palette.hdr(Palette.SPECTRUM[k % Palette.SPECTRUM.size()], 2.0)
			ray.a = 1.0 - t
			SoftDraw.beam(self, at + dir * r * t * 0.6, at + dir * r * (0.3 + 0.7 * t), 3.5, ray, 0.3, 0.3)


func _square(at: Vector2, size: float, turn: float) -> PackedVector2Array:
	var shape := PackedVector2Array()
	for k in 4:
		shape.append(at + Vector2.from_angle(turn + PI * 0.5 * float(k)) * size)
	return shape
