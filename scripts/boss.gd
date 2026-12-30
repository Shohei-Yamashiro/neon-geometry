extends Node2D

# The boss that arrives when the clock runs out (look picked by the owner, 2026-12-13).
# Stage 1 (armour): five armour plates close round a guarded heptagon core like a shell. Heavy and slow. The
#   plates take turns firing a fan at the player and launch small enemies that swing round behind the player.
# Stage 2 (core): with every plate gone the shell shatters and the core opens into swept wings. Quick: it
#   circles the player with afterimages, fires rings of shots and makes telegraphed charges. Breaking it clears the run.
# Strength is fixed; a stronger build simply finishes it sooner (the clear has a time bonus).

const Palette := preload("res://scripts/palette.gd")
const Balance := preload("res://scripts/balance.gd")
const Audio := preload("res://scripts/audio.gd")
const PartScript := preload("res://scripts/boss_part.gd")
const EnemyShotScript := preload("res://scripts/enemy_shot.gd")
const EnemyScript := preload("res://scripts/enemy.gd")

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
var _hurrying := false
var _sortie_cd := 2.5
var _sortie_flip := 1.0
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
	core.broken.connect(_on_core_broken)
	add_child(core)
	for i in Balance.BOSS_POD_COUNT:
		var pod: Node2D = PartScript.new()
		pod.guarded = true
		pod.setup("boss_pod", Balance.BOSS_POD_HP, Balance.BOSS_POD_RADIUS, 5, ARMOR_COLOR, Balance.BOSS_POD_CONTACT_DAMAGE)
		pod.shape = "plate"
		pod.plate_orbit = 86.0
		pod.plate_inner = 64.0
		pod.plate_outer = 100.0
		pod.plate_span = 0.6
		pod.broken.connect(_on_pod_broken)
		add_child(pod)
		pods.append(pod)
	_place_pods()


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
	_pod_angle += Balance.BOSS_POD_SPIN * delta
	_place_pods()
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
			var lights := clampf(1.0 - _sortie_cd / Balance.BOSS_SORTIE_WARN, 0.0, 1.0)
			for pod in live_pods():
				if pod.launch_glow != lights:
					pod.launch_glow = lights
					pod.queue_redraw()
			if _sortie_cd <= 0.0:
				_sortie_cd = Balance.BOSS_SORTIE_INTERVAL
				_launch_sortie()
		Stage.TRANSFORM:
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


func _place_pods() -> void:
	for i in pods.size():
		var pod := pods[i]
		if not is_instance_valid(pod):
			continue
		var angle := _pod_angle + TAU * float(i) / float(pods.size())
		pod.position = Vector2.from_angle(angle) * pod.plate_orbit
		pod.rotation = angle


# Hangs about BOSS_KEEP_DISTANCE from the player, sliding sideways so shots come from changing angles.
func _move(delta: float, pace: float, keep := Balance.BOSS_KEEP_DISTANCE, drift := Balance.BOSS_DRIFT) -> void:
	var to_player := _player.global_position - global_position
	var dist := to_player.length()
	if dist < 1.0:
		return
	var dir := to_player / dist
	var step := Vector2.ZERO
	if dist > Balance.BOSS_CATCH_UP:
		_hurrying = true
	elif dist <= Balance.BOSS_HURRY_UNTIL:
		_hurrying = false
	if stage == Stage.ARMOR and _hurrying:
		step = dir * Balance.BOSS_HURRY_SPEED
	elif dist > Balance.BOSS_CATCH_UP:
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
	# The wings point where they are heading (at the player while charging).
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


# The armour is gone: the core flares, sheds its shell and folds out into swept wings.
func _transform() -> void:
	_set_stage(Stage.TRANSFORM)
	core.shape = "wing"
	core.unfold = 0.0
	core.radius = Balance.BOSS_CORE_RADIUS * 0.75
	core.sides = 5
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
	if stage == Stage.CORE:
		_draw_trail()
	if stage == Stage.TRANSFORM:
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
	# Off the outer end of each plate's runway (its lights ran outwards just before, see boss_part.gd).
	for pod in live_pods():
		origins.append(global_position + (pod.global_position - global_position).normalized() * (pod.plate_outer + 14.0))
	if origins.is_empty():
		origins.append(global_position)
	var fx := get_tree().get_first_node_in_group("fx")
	for i in Balance.BOSS_SORTIE_COUNT:
		if game._enemy_count() >= Balance.BOSS_ENEMY_CAP:
			break
		var at: Vector2 = origins[i % origins.size()]
		var enemy := EnemyScript.new()
		enemy.setup("tri", Balance.spawn_pressure(game.elapsed, game.pressure_score()))
		enemy.died.connect(game._on_enemy_died)
		game.world.add_child(enemy)
		enemy.global_position = at + Vector2(randf_range(-10, 10), randf_range(-10, 10))
		var side := 1.0 if i % 2 == 0 else -1.0
		enemy.sortie(away, side * _sortie_flip)
		if fx and i < origins.size():
			fx.ring(at, Palette.hdr(ARMOR_COLOR, 1.4), 40.0, 0.3)
	_sortie_flip = -_sortie_flip
	Audio.sfx("enemy_shot")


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
