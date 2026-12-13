extends "res://scripts/weapons/weapon.gd"

# Charge burst: charges while the ship moves and goes off the moment it stops, as a spray of pellets fanning
# out toward the thickest crowd in reach. The pellets are the picture only: what is hit is decided by the fan,
# each enemy once, as the front of the spray reaches it. A full charge held too long fires by itself. Lv3 widens the fan; the special
# charges one stage past full and also blasts everything around the ship.

const KNOCK := 18.0
const SHOT_FADE := 0.16
const PELLETS := 5
const PELLETS_PER_POWER := 5
const TAIL := 90.0
const MUZZLE_SHOW := 0.12
const GAUGE_RADIUS := 30.0
const AIM_SAMPLES := 24

var charge := 0.0
var _still := 0.0
var _full_time := 0.0
var _time := 0.0
# {"from", "dir", "reach", "cone", "age", "power", "damage", "hit", "pellets"}
var shots: Array[Dictionary] = []


func _ready() -> void:
	super._ready()
	top_level = true
	global_position = Vector2.ZERO
	z_index = 3


func max_charge() -> float:
	return Balance.BURST_OVERCHARGE if is_special() else 1.0


func cone() -> float:
	return Balance.BURST_WIDE_CONE if is_milestone() else Balance.BURST_CONE


func reach() -> float:
	return area_of(Balance.BURST_REACH)


func _physics_process(delta: float) -> void:
	_time += delta
	var moving: bool = player.velocity != Vector2.ZERO
	# Counted before charging, so the hold starts on the frame after the gauge fills.
	if charge >= max_charge():
		_full_time += delta
	else:
		_full_time = 0.0
	if moving:
		_still = 0.0
		var was_full := charge >= 1.0
		charge = minf(max_charge(), charge + delta / cooldown_of(stat("interval")))
		if charge >= 1.0 and not was_full:
			Audio.sfx("select", 1.6)
	else:
		_still += delta
	var released := not moving and _still >= Balance.BURST_STOP_TIME and charge >= Balance.BURST_MIN_CHARGE
	if released or _full_time >= Balance.BURST_AUTO:
		var aim: Variant = best_aim()
		if aim != null:
			fire(aim, charge)
			charge = 0.0
			_full_time = 0.0
	for i in range(shots.size() - 1, -1, -1):
		var shot := shots[i]
		shot["age"] = float(shot["age"]) + delta
		_sweep(shot)
		if float(shot["age"]) >= Balance.BURST_TRAVEL + SHOT_FADE:  # the fade starts a little before the end of the fan
			shots.remove_at(i)
	queue_redraw()


# How far out the front of a shot's spray has got.
func _front(shot: Dictionary) -> float:
	return float(shot["reach"]) * clampf(float(shot["age"]) / Balance.BURST_TRAVEL, 0.0, 1.0)


# Damages every enemy in the shot's fan that the front has reached and that this shot has not hit yet.
func _sweep(shot: Dictionary) -> void:
	var origin: Vector2 = shot["from"]
	var dir: Vector2 = shot["dir"]
	var front := _front(shot)
	var hit: Dictionary = shot["hit"]
	for enemy in enemies_in_circle(origin, front):
		var id: int = enemy.get_instance_id()
		if hit.has(id) or not _in_fan(origin, dir, enemy, front, float(shot["cone"])):
			continue
		hit[id] = true
		var push: Vector2 = (enemy.global_position - origin).normalized()
		enemy.take_damage(int(shot["damage"]), push, KNOCK)
		if fx:
			fx.hit_sparks(enemy.global_position, push, Palette.hdr(Palette.BURST, 1.5))


func _in_fan(origin: Vector2, dir: Vector2, enemy: Node2D, far: float, half_angle: float) -> bool:
	var offset: Vector2 = enemy.global_position - origin
	var dist := offset.length()
	if dist > far + float(enemy.radius):
		return false
	# Up close the body's width counts, so an enemy touching the ship is never missed.
	var slack := atan2(float(enemy.radius), maxf(dist, 1.0))
	return absf(dir.angle_to(offset)) <= half_angle + slack


# The direction whose fan catches the most enemies, tried toward each of the nearest few; null with nothing in reach.
func best_aim() -> Variant:
	var origin := player.global_position
	var far := reach()
	var near: Array = []
	for node in game.query_enemies(origin, far):
		if is_instance_valid(node) and node.alive and origin.distance_squared_to(node.global_position) <= far * far:
			near.append(node)
	if near.is_empty():
		return null
	near.sort_custom(func(a, b): return origin.distance_squared_to(a.global_position) < origin.distance_squared_to(b.global_position))
	var half := cone()
	var best: Variant = null
	var best_count := 0
	for i in mini(AIM_SAMPLES, near.size()):
		var dir: Vector2 = (near[i].global_position - origin).normalized()
		if dir == Vector2.ZERO:
			continue
		var count := 0
		for enemy in near:
			if _in_fan(origin, dir, enemy, far, half):
				count += 1
		if count > best_count:
			best_count = count
			best = dir
	return best


func fire(dir: Vector2, power: float) -> void:
	var origin := player.global_position
	var far := reach()
	var half := cone()
	var damage := maxi(1, int(round(float(damage_of(stat("damage"))) * power)))
	Audio.sfx("laser", 0.7)
	Audio.sfx("explode", 1.1)
	if is_special():
		var ring := area_of(Balance.BURST_RING)
		var ring_damage := maxi(1, int(round(float(damage) * Balance.BURST_RING_RATIO)))
		for enemy in enemies_in_circle(origin, ring):
			if not _in_fan(origin, dir, enemy, far, half):
				enemy.take_damage(ring_damage, (enemy.global_position - origin).normalized(), KNOCK)
		if fx:
			fx.ring(origin, Palette.hdr(Palette.BURST, 1.8), ring, 0.3)
	# Where each pellet flies is fixed by its number, so the same shot always looks the same.
	var pellets: Array[Dictionary] = []
	var count := PELLETS + int(round(float(PELLETS_PER_POWER) * power * half / Balance.BURST_CONE))
	for k in count:
		pellets.append({
			"turn": lerpf(-half, half, fposmod(float(k) * 0.618034 + 0.31, 1.0)),
			"far": 0.8 + 0.2 * fposmod(float(k) * 0.754878 + 0.17, 1.0),
			"size": 4.0 + 2.5 * fposmod(float(k) * 0.569840, 1.0),
		})
	shots.append({"from": origin, "dir": dir, "reach": far, "cone": half, "age": 0.0, "power": power,
		"damage": damage, "hit": {}, "pellets": pellets})
	if game != null and game.camera != null:
		game.camera.add_minor_trauma(0.15 * minf(power, 2.0))


func _draw() -> void:
	for shot in shots:
		var age := float(shot["age"])
		var from: Vector2 = shot["from"]
		var dir: Vector2 = shot["dir"]
		var far := float(shot["reach"])
		# Pellets never slow down: they keep their speed past the end of the fan and thin out as they go.
		var flown := age / Balance.BURST_TRAVEL
		var fade := 1.0 - clampf((age - Balance.BURST_TRAVEL * 0.8) / SHOT_FADE, 0.0, 1.0)
		if age < MUZZLE_SHOW:
			var muzzle := Palette.hdr(Palette.BURST.lerp(Color.WHITE, 0.5), 2.4)
			muzzle.a = 1.0 - age / MUZZLE_SHOW
			SoftDraw.glow(self, from, 26.0 + 20.0 * minf(float(shot["power"]), 2.0), muzzle)
		for pellet: Dictionary in shot["pellets"]:
			var way := dir.rotated(float(pellet["turn"]))
			var at := from + way * far * float(pellet["far"]) * flown
			var size := float(pellet["size"]) * (0.6 + 0.4 * fade)
			var tail := Palette.hdr(Palette.BURST, 1.4)
			tail.a = 0.75 * fade
			# The tail never reaches back past the muzzle, and shortens as the pellet slows.
			var length := minf(TAIL, from.distance_to(at))
			SoftDraw.beam(self, at - way * length, at, size * 0.8, tail, 0.9, 0.0, 0.2)
			var body := Palette.hdr(Palette.BURST.lerp(Color.WHITE, 0.45), 2.2)
			body.a = fade
			var side := way.orthogonal()
			draw_colored_polygon(PackedVector2Array([at + way * size * 1.7, at + side * size * 0.7,
				at - way * size * 1.7, at - side * size * 0.7]), body)
	# The gauge: an arc round the ship that fills as it charges, and a second one beyond it when overcharging.
	if charge <= 0.0:
		return
	var at := player.global_position
	var first := minf(charge, 1.0)
	var full := charge >= 1.0
	var pulse := 0.75 + 0.25 * sin(_time * 14.0) if full else 1.0
	var arc := Palette.hdr(Palette.BURST.lerp(Color.WHITE, 0.4 if full else 0.0), (2.0 if full else 1.2) * pulse)
	arc.a = 0.9
	var track := Palette.hdr(Palette.BURST, 0.8)
	track.a = 0.18
	draw_arc(at, GAUGE_RADIUS, 0.0, TAU, 40, track, 1.0, true)
	draw_arc(at, GAUGE_RADIUS, -PI * 0.5, -PI * 0.5 + TAU * first, 40, arc, 2.5, true)
	if charge > 1.0:
		var over := Palette.hdr(Palette.BURST.lerp(Color.WHITE, 0.6), 2.2 * pulse)
		draw_arc(at, GAUGE_RADIUS + 6.0, -PI * 0.5, -PI * 0.5 + TAU * (charge - 1.0), 40, over, 2.5, true)
