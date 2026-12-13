extends Node2D

# The boss that arrives when the clock runs out (placeholder look, to be designed with the owner).
# Stage 1 (armour): a guarded heptagon core with four pentagon pods turning around it. The pods take turns
#   firing a fan at the player; each one broken stops its attack.
# Stage 2 (core): with every pod gone the core transforms into a spiked star and fights alone: rings of shots
#   and a telegraphed charge. Breaking the core clears the run.
# Strength is fixed; a stronger build simply finishes it sooner (the clear has a time bonus).

const Palette := preload("res://scripts/palette.gd")
const Balance := preload("res://scripts/balance.gd")
const Audio := preload("res://scripts/audio.gd")
const PartScript := preload("res://scripts/boss_part.gd")
const EnemyShotScript := preload("res://scripts/enemy_shot.gd")
const EnemyScript := preload("res://scripts/enemy.gd")

# Look trial (T-20261213-001), shown to the owner side by side:
#   "A" fortress: four armour plates close round the core like a shell; bare, the core is a slim arrowhead.
#   "B" carrier: a wide hull with four hangar pods that launch the small enemies; bare, it folds into swept wings.
#   "AB" (the owner's pick, 2026-12-13): the fortress shell first, the swept wings once bare.
#   "C" rings: two counter-turning rings carry the pods; bare, the rings fold into a spinning five-point star.
# Every look is heavy and slow while armoured, launches enemies that swing round behind the player, and turns
# quick once bare (circles the player, charges more often, leaves afterimages).
static var look := "AB"
const TRAIL_POINTS := 7

signal pod_broken(at: Vector2)
signal defeated(at: Vector2)

enum Stage { ENTER, ARMOR, TRANSFORM, CORE, DEAD }

const ARMOR_COLOR := Color(1.0, 0.45, 0.15)
const CORE_COLOR := Color(1.0, 0.2, 0.35)
const RAGE_COLOR := Color(1.0, 0.15, 0.5)

var stage := Stage.ENTER
var core: Node2D
var pods: Array[Node2D] = []
var _player: Node2D
var _stage_time := 0.0
var _pod_angle := 0.0
var _pod_turn := 0
var _shot_cd := 1.5
var _ring_cd := 1.0
var _ring_offset := 0.0
var _dash_cd := 2.5
var _dash_state := 0
var _dash_time := 0.0
var _dash_dir := Vector2.ZERO
var _dash_start := Vector2.ZERO
var _dash_length := 0.0
var _drift_sign := 1.0
var _sortie_cd := 2.5
var _sortie_flip := 1.0
var _hull_angle := PI / 2.0
var _ring_angle := 0.0
var _orbit_sign := 1.0
var _orbit_cd := 2.0
var _heading := Vector2.DOWN
var _trail: Array[Vector2] = []
var _trail_angles: Array[float] = []
var _trail_cd := 0.0


func _ready() -> void:
	add_to_group("boss")
	z_index = 2
	_player = get_tree().get_first_node_in_group("player") as Node2D
	_drift_sign = 1.0 if randf() < 0.5 else -1.0
	core = PartScript.new()
	core.guarded = true
	core.setup("boss_core", Balance.BOSS_CORE_HP, Balance.BOSS_CORE_RADIUS, 7, ARMOR_COLOR, Balance.BOSS_CONTACT_DAMAGE)
	if look == "B":
		core.shape = "hull"
	elif look == "C":
		core.radius = Balance.BOSS_CORE_RADIUS * 0.8
	core.broken.connect(_on_core_broken)
	add_child(core)
	for i in Balance.BOSS_POD_COUNT:
		var pod: Node2D = PartScript.new()
		pod.guarded = true
		pod.setup("boss_pod", Balance.BOSS_POD_HP, Balance.BOSS_POD_RADIUS, 5, Palette.ENEMIES[0], Balance.BOSS_POD_CONTACT_DAMAGE)
		if look == "A" or look == "AB":
			pod.shape = "plate"
			pod.plate_orbit = 86.0
			pod.plate_inner = 64.0
			pod.plate_outer = 100.0
			pod.plate_span = 0.74
			pod.color = ARMOR_COLOR
		elif look == "B":
			pod.radius = Balance.BOSS_POD_RADIUS * 0.85
		pod.broken.connect(_on_pod_broken)
		add_child(pod)
		pods.append(pod)
	_place_pods(0.0)


func live_pods() -> Array[Node2D]:
	var result: Array[Node2D] = []
	for pod in pods:
		if is_instance_valid(pod) and pod.alive:
			result.append(pod)
	return result


# Health left across every part still standing, 0..1, for the HUD bar: pods fill the first share, the core the rest.
func health_ratio() -> float:
	var total := float(Balance.BOSS_POD_HP * Balance.BOSS_POD_COUNT + Balance.BOSS_CORE_HP)
	var left := 0.0
	for pod in live_pods():
		left += float(pod.hp)
	if is_instance_valid(core) and core.alive:
		left += float(core.hp)
	return clampf(left / total, 0.0, 1.0)


func _physics_process(delta: float) -> void:
	_stage_time += delta
	queue_redraw()
	if stage == Stage.DEAD or _player == null:
		return
	_pod_angle += Balance.BOSS_POD_SPIN * delta * (0.35 if look == "A" or look == "AB" else 1.0)
	_ring_angle += delta * 0.5
	_place_pods(delta)
	_update_trail(delta)
	match stage:
		Stage.ENTER:
			_move(delta, Balance.BOSS_SPEED * 2.5)
			if _stage_time >= Balance.BOSS_ENTER_TIME:
				_set_stage(Stage.ARMOR)
				for pod in pods:
					pod.set_guarded(false)
		Stage.ARMOR:
			_move(delta, Balance.BOSS_HEAVY_SPEED, Balance.BOSS_KEEP_DISTANCE, Balance.BOSS_HEAVY_DRIFT)
			_shot_cd -= delta
			if _shot_cd <= 0.0:
				_pod_fire()
			_sortie_cd -= delta
			if _sortie_cd <= 0.0:
				_sortie_cd = Balance.BOSS_SORTIE_INTERVAL
				_launch_sortie()
		Stage.TRANSFORM:
			core.rotation += delta * (8.0 if look == "C" else 0.0)
			if core.shape == "wing":
				# The wings open once the shell's shards have cleared the core.
				core.unfold = clampf((_stage_time / Balance.BOSS_TRANSFORM_TIME - 0.25) / 0.6, 0.0, 1.0)
				core.queue_redraw()
			if _stage_time >= Balance.BOSS_TRANSFORM_TIME:
				_set_stage(Stage.CORE)
				core.set_guarded(false)
		Stage.CORE:
			_update_core(delta)


func _set_stage(next: Stage) -> void:
	stage = next
	_stage_time = 0.0


func _place_pods(delta: float) -> void:
	if look == "B" and _player != null:
		# The hull turns slowly to face the player, like something heavy.
		var want := (_player.global_position - global_position).angle()
		_hull_angle = rotate_toward(_hull_angle, want, delta * 0.5)
		core.rotation = _hull_angle if stage == Stage.ENTER or stage == Stage.ARMOR else core.rotation
	var alive_pods := pods.size()
	for i in alive_pods:
		var pod := pods[i]
		if not is_instance_valid(pod):
			continue
		match look:
			"A", "AB":
				var angle_a := _pod_angle + TAU * float(i) / float(alive_pods)
				pod.position = Vector2.from_angle(angle_a) * pod.plate_orbit
				pod.rotation = angle_a
			"B":
				# Two hangars on each flank of the hull.
				var along := 38.0 if i < 2 else -38.0
				var flank := 70.0 if i % 2 == 0 else -70.0
				pod.position = Vector2(along, flank).rotated(_hull_angle)
				pod.rotation = _hull_angle
			_:
				var angle_c := -_ring_angle * 1.3 + TAU * float(i) / float(alive_pods)
				pod.position = Vector2.from_angle(angle_c) * 122.0
				pod.rotation = angle_c


# Hangs about BOSS_KEEP_DISTANCE from the player, sliding sideways so shots come from changing angles.
func _move(delta: float, pace: float, keep := Balance.BOSS_KEEP_DISTANCE, drift := Balance.BOSS_DRIFT) -> void:
	var to_player := _player.global_position - global_position
	var dist := to_player.length()
	if dist < 1.0:
		return
	var dir := to_player / dist
	var step := Vector2.ZERO
	if dist > Balance.BOSS_CATCH_UP:
		step = dir * pace * 3.0
	elif dist > keep:
		step = dir * pace
	elif dist < keep * 0.7:
		step = -dir * pace * 0.6
	step += dir.orthogonal() * drift * _drift_sign
	global_position += step * delta
	if randf() < delta * 0.15:
		_drift_sign = -_drift_sign


func _pod_fire() -> void:
	var alive_pods := live_pods()
	if alive_pods.is_empty():
		return
	# Fewer pods fire a little more often, so breaking armour shifts the danger instead of removing it.
	_shot_cd = Balance.BOSS_POD_SHOT_INTERVAL * (0.55 + 0.45 * float(alive_pods.size()) / float(Balance.BOSS_POD_COUNT))
	# Two pods fire at once (from opposite sides while they can), so the fans cross.
	for k in mini(2, alive_pods.size()):
		var pod := alive_pods[(_pod_turn + k * maxi(1, alive_pods.size() / 2)) % alive_pods.size()]
		var dir := (_player.global_position - pod.global_position).normalized()
		_fire_fan(pod.global_position + dir * pod.radius, dir, Balance.BOSS_POD_FAN, Balance.SHOT_FAN)
	_pod_turn = (_pod_turn + 1) % alive_pods.size()


func _update_core(delta: float) -> void:
	if look == "C":
		core.rotation += delta * (4.0 if _dash_state == 0 else 9.0)
	else:
		# The arrowhead and the dart point where they are heading (at the player while charging).
		var face := _dash_dir if _dash_state != 0 else _heading
		core.rotation = rotate_toward(core.rotation, face.angle(), delta * 10.0)
	if _dash_state == 0:
		# Bare and light, the core circles the player quickly and switches direction now and then.
		_swift_move(delta)
		_ring_cd -= delta
		if _ring_cd <= 0.0:
			_ring_cd = Balance.BOSS_RING_INTERVAL
			_fire_ring()
		_shot_cd -= delta
		if _shot_cd <= 0.0:
			_shot_cd = Balance.BOSS_CORE_FAN_INTERVAL
			var dir := (_player.global_position - global_position).normalized()
			_fire_fan(global_position + dir * Balance.BOSS_CORE_RADIUS, dir, 5, Balance.SHOT_FAN * 0.7)
		_dash_cd -= delta
		if _dash_cd <= 0.0:
			_dash_state = 1
			_dash_time = 0.0
			var aim := _player.global_position + Vector2(_player.get("velocity")) * Balance.DASH_LEAD - global_position
			_dash_dir = aim.normalized()
			_dash_length = aim.length() + Balance.BOSS_DASH_OVERSHOOT
			_dash_start = global_position
	elif _dash_state == 1:
		_dash_time += delta
		core.charge = clampf(_dash_time / Balance.BOSS_DASH_WINDUP, 0.0, 1.0)
		if _dash_time >= Balance.BOSS_DASH_WINDUP:
			_dash_state = 2
			Audio.sfx("swoosh")
	else:
		global_position += _dash_dir * Balance.BOSS_DASH_SPEED * delta
		if global_position.distance_to(_dash_start) >= _dash_length:
			_dash_state = 0
			core.charge = 0.0
			_dash_cd = Balance.BOSS_SWIFT_DASH_INTERVAL
			# The charge ends in a burst, so dodging it still leaves something to weave through.
			_fire_ring(10)


func _fire_ring(count := Balance.BOSS_RING_SHOTS) -> void:
	_ring_offset += 0.21
	Audio.sfx("enemy_shot")
	for i in count:
		var dir := Vector2.from_angle(_ring_offset + TAU * float(i) / float(count))
		_spawn_shot(global_position + dir * Balance.BOSS_CORE_RADIUS, dir)


func _fire_fan(at: Vector2, dir: Vector2, count: int, spread: float) -> void:
	Audio.sfx("enemy_shot")
	for i in count:
		_spawn_shot(at, dir.rotated((float(i) - float(count - 1) * 0.5) * spread))


func _spawn_shot(at: Vector2, dir: Vector2) -> void:
	var shot := EnemyShotScript.new()
	shot.direction = dir
	shot.damage = int(round(float(Balance.BOSS_SHOT_DAMAGE) * Balance.ENEMY_DAMAGE_MULT))
	shot._speed = Balance.BOSS_SHOT_SPEED
	get_parent().add_child(shot)
	shot.global_position = at


func _on_pod_broken(pod: Node2D) -> void:
	var fx := get_tree().get_first_node_in_group("fx")
	if fx:
		fx.shatter(pod.global_position, Palette.hdr(pod.color, 1.4), 2.0)
		fx.ring(pod.global_position, Palette.hdr(pod.color, 1.6), 90.0, 0.45)
	Audio.sfx("explode")
	pod_broken.emit(pod.global_position)
	pod.queue_free()
	if live_pods().is_empty() and stage == Stage.ARMOR:
		_transform()


# The armour is gone: the core flares, sheds its shell and becomes a spiked star.
func _transform() -> void:
	_set_stage(Stage.TRANSFORM)
	match look:
		"A":
			core.shape = "dart"
			core.radius = Balance.BOSS_CORE_RADIUS * 0.75
			core.sides = 3
		"B", "AB":
			core.shape = "wing"
			core.unfold = 0.0 if look == "AB" else 1.0
			core.radius = Balance.BOSS_CORE_RADIUS * 0.75
			core.sides = 5
		_:
			core.spiky = true
			core.sides = 5
			core.radius = Balance.BOSS_CORE_RADIUS * 0.85
	core.color = RAGE_COLOR
	core.queue_redraw()
	var fx := get_tree().get_first_node_in_group("fx")
	if fx:
		fx.ring(global_position, Palette.hdr(RAGE_COLOR, 1.8), 220.0, 0.6)
		fx.burst(global_position, Palette.hdr(RAGE_COLOR, 1.6), 40, 520.0)
	# Shots already in the air are cleared so the change of form reads cleanly.
	for shot in get_tree().get_nodes_in_group("enemy_shots"):
		shot.cancel()
	Audio.sfx("nova")
	var game := get_tree().get_first_node_in_group("game")
	if game and game.camera:
		game.camera.add_trauma(0.5)


func _on_core_broken(_part: Node2D) -> void:
	_set_stage(Stage.DEAD)
	var fx := get_tree().get_first_node_in_group("fx")
	if fx:
		fx.shatter(global_position, Palette.hdr(RAGE_COLOR, 1.5), 3.0)
		fx.ring(global_position, Palette.hdr(RAGE_COLOR, 1.8), 320.0, 0.8)
		fx.burst(global_position, Palette.hdr(Color.WHITE, 1.6), 60, 700.0)
	Audio.sfx("explode")
	defeated.emit(global_position)
	core.queue_free()


func _draw() -> void:
	if stage == Stage.DEAD:
		return
	var appear := clampf(_stage_time / Balance.BOSS_ENTER_TIME, 0.0, 1.0) if stage == Stage.ENTER else 1.0
	match look:
		"B":
			# Booms from the hull out to each hangar.
			var boom := Palette.hdr(ARMOR_COLOR, 0.9)
			boom.a = 0.6 * appear
			for pod in live_pods():
				var base := Vector2(pod.position.rotated(-_hull_angle).x, 0.0).rotated(_hull_angle)
				draw_line(base, pod.position, boom, 3.0)
		"C":
			_draw_rings(appear)
	if stage == Stage.CORE:
		_draw_trail()
	if stage == Stage.ARMOR and _shell_look() and _sortie_cd < Balance.BOSS_SORTIE_WARN:
		_draw_hatches(1.0 - _sortie_cd / Balance.BOSS_SORTIE_WARN)
	if stage == Stage.TRANSFORM and core.shape == "wing" and look == "AB":
		_draw_shell_shards(_stage_time / Balance.BOSS_TRANSFORM_TIME)
	if stage == Stage.ENTER:
		var ring := Palette.hdr(CORE_COLOR, 1.4)
		ring.a = 1.0 - appear
		draw_arc(Vector2.ZERO, Balance.BOSS_CORE_RADIUS * (1.0 + 3.0 * (1.0 - appear)), 0.0, TAU, 48, ring, 3.0)
	if stage == Stage.TRANSFORM:
		var flare := Palette.hdr(RAGE_COLOR, 1.6)
		var k := _stage_time / Balance.BOSS_TRANSFORM_TIME
		flare.a = 1.0 - k
		draw_arc(Vector2.ZERO, Balance.BOSS_CORE_RADIUS * (1.2 + 2.5 * k), 0.0, TAU, 48, flare, 3.0)
	if stage == Stage.CORE and _dash_state != 0:
		_draw_lane()


# The charge lane, like a lancer's: fills while the core winds up, fades as it runs. It is a warning,
# so its rectangle keeps hard edges (decisions 2026-12-06).
func _draw_lane() -> void:
	var width := Balance.BOSS_CORE_RADIUS * 2.0
	var start := _dash_start - global_position
	var fade := 1.0
	if _dash_state == 2:
		fade = 1.0 - clampf(global_position.distance_to(_dash_start) / maxf(1.0, _dash_length), 0.0, 1.0)
	var side := _dash_dir.orthogonal() * width * 0.5
	var end := start + _dash_dir * _dash_length
	var band := PackedVector2Array([start + side, end + side, end - side, start - side])
	var base := RAGE_COLOR
	base.a = 0.08 * fade
	draw_colored_polygon(band, base)
	var rim := Palette.hdr(RAGE_COLOR, 1.1)
	rim.a = 0.5 * fade
	draw_polyline(Palette.closed(band), rim, 1.5)
	var filled: float = 1.0 if _dash_state == 2 else float(core.charge)
	var mid := start + _dash_dir * _dash_length * filled
	var fill := Palette.hdr(RAGE_COLOR, 1.1)
	fill.a = 0.28 * fade
	if filled > 0.0:
		draw_colored_polygon(PackedVector2Array([start + side, mid + side, mid - side, start - side]), fill)


func _swift_move(delta: float) -> void:
	var from_player := global_position - _player.global_position
	var dist := from_player.length()
	if dist < 1.0:
		return
	_orbit_cd -= delta
	if _orbit_cd <= 0.0:
		_orbit_cd = randf_range(1.4, 2.6)
		_orbit_sign = -_orbit_sign
	var out := from_player / dist
	var want := out.orthogonal() * _orbit_sign * Balance.BOSS_SWIFT_SPEED
	if dist > Balance.BOSS_CATCH_UP:
		want = -out * Balance.BOSS_SWIFT_SPEED * 2.0
	else:
		want += -out * (dist - Balance.BOSS_SWIFT_ORBIT) * 1.5
	var velocity := want.limit_length(Balance.BOSS_SWIFT_SPEED * 1.6)
	if velocity.length() > 1.0:
		_heading = _heading.slerp(velocity.normalized(), clampf(delta * 8.0, 0.0, 1.0))
	global_position += velocity * delta


func _update_trail(delta: float) -> void:
	if stage != Stage.CORE:
		_trail.clear()
		_trail_angles.clear()
		return
	_trail_cd -= delta
	if _trail_cd > 0.0:
		return
	_trail_cd = 0.035
	_trail.push_front(global_position)
	_trail_angles.push_front(core.rotation)
	if _trail.size() > TRAIL_POINTS:
		_trail.pop_back()
		_trail_angles.pop_back()


# Small enemies leave from the boss in two halves that go round either side of the player and meet behind.
func _launch_sortie() -> void:
	var game := get_tree().get_first_node_in_group("game")
	if game == null:
		return
	var away := (_player.global_position - global_position).normalized()
	var origins: Array[Vector2] = []
	if _shell_look():
		# Out through the gaps between the plates (they glow just before, see _draw_hatches).
		for i in Balance.BOSS_POD_COUNT:
			origins.append(global_position + _hatch_dir(i) * Balance.BOSS_HATCH_REACH)
	else:
		for pod in live_pods():
			origins.append(pod.global_position + (pod.global_position - global_position).normalized() * pod.radius)
	if origins.is_empty():
		origins.append(global_position)
	var fx := get_tree().get_first_node_in_group("fx")
	for i in Balance.BOSS_SORTIE_COUNT:
		if game._enemy_count() >= Balance.BOSS_ENEMY_CAP:
			break
		var at: Vector2 = origins[i % origins.size()]
		var enemy := EnemyScript.new()
		enemy.setup("tri", Balance.spawn_pressure(game.elapsed, game.score))
		enemy.died.connect(game._on_enemy_died)
		game.world.add_child(enemy)
		enemy.global_position = at + Vector2(randf_range(-10, 10), randf_range(-10, 10))
		var side := 1.0 if i % 2 == 0 else -1.0
		enemy.sortie(away, side * _sortie_flip)
		if fx and i < origins.size():
			fx.ring(at, Palette.hdr(ARMOR_COLOR, 1.4), 40.0, 0.3)
	_sortie_flip = -_sortie_flip
	Audio.sfx("enemy_shot")


# Two counter-turning rings, a heptagon and a pentagon. Each broken pod takes a share of the rings away;
# during the change of form they shrink into the core.
func _draw_rings(appear: float) -> void:
	var share := float(live_pods().size()) / float(Balance.BOSS_POD_COUNT)
	var shrink := 1.0
	if stage == Stage.TRANSFORM:
		shrink = 1.0 - clampf(_stage_time / Balance.BOSS_TRANSFORM_TIME, 0.0, 1.0)
		share = 1.0
	elif stage == Stage.CORE:
		return
	for ring in [[7, 88.0, _ring_angle, 1.2], [5, 122.0, -_ring_angle * 1.3, 1.0]]:
		var pts := Palette.regular_polygon(ring[0], ring[1] * shrink, ring[2])
		var col := Palette.hdr(ARMOR_COLOR, ring[3])
		col.a = 0.75 * appear
		var edges := int(ceil(float(ring[0]) * share))
		for e in edges:
			draw_line(pts[e], pts[(e + 1) % pts.size()], col, 2.5)


# Afterimages of the bare core, fading behind it as it darts about.
func _draw_trail() -> void:
	if not is_instance_valid(core):
		return
	for i in range(_trail.size() - 1, 0, -1):
		var k := 1.0 - float(i) / float(TRAIL_POINTS)
		var col := Palette.hdr(RAGE_COLOR, 1.0)
		col.a = 0.35 * k
		var pts: PackedVector2Array = core.outline(core.radius * (0.7 + 0.3 * k))
		var at: Vector2 = _trail[i] - global_position
		var turned := PackedVector2Array()
		for p in pts:
			turned.append(at + p.rotated(_trail_angles[i]))
		draw_polyline(Palette.closed(turned), col, 2.0)


func _shell_look() -> bool:
	return look == "A" or look == "AB"


# The middle of the gap after plate i, as it turns with the plates.
func _hatch_dir(i: int) -> Vector2:
	return Vector2.from_angle(_pod_angle + TAU * (float(i) + 0.5) / float(Balance.BOSS_POD_COUNT))


# The gaps light up from the core outwards before the small enemies come out of them.
func _draw_hatches(k: float) -> void:
	var col := Palette.hdr(ARMOR_COLOR, 1.2 + 1.2 * k)
	col.a = 0.4 + 0.6 * k
	for i in Balance.BOSS_POD_COUNT:
		var dir := _hatch_dir(i)
		var side := dir.orthogonal() * 4.0
		var start := dir * 62.0
		var end := dir * lerpf(62.0, Balance.BOSS_HATCH_REACH, k)
		if start.distance_to(end) < 1.0:
			continue
		draw_colored_polygon(PackedVector2Array([start - side, end - side, end + side, start + side]), col)


# The bare core's heptagon shell breaks into its seven edges, which fly outwards and fade.
func _draw_shell_shards(k: float) -> void:
	var pts := Palette.regular_polygon(7, Balance.BOSS_CORE_RADIUS, -PI / 2.0)
	var col := Palette.hdr(ARMOR_COLOR, 1.6)
	col.a = clampf(1.0 - k * 1.2, 0.0, 1.0)
	var push := Balance.BOSS_CORE_RADIUS * 2.2 * (1.0 - pow(1.0 - clampf(k, 0.0, 1.0), 2.0))
	for i in 7:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % 7]
		var mid := (a + b) * 0.5
		var off := mid.normalized() * push
		var spin := k * 1.5 * (1.0 if i % 2 == 0 else -1.0)
		draw_line(off + mid + (a - mid).rotated(spin), off + mid + (b - mid).rotated(spin), col, 3.5)
