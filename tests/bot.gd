extends SceneTree

# Usage: godot --headless --fixed-fps 60 --path <project> -s res://tests/bot.gd -- <policy> <seed> <max_seconds> nosave
#   policy: casual (short-sighted human-ish) | kite (flee enemies, chase gems) | idle (never move)

var game
var frame := 0
var policy := "kite"
var max_seconds := 300.0
var next_report := 10.0
var held := {}
var level_log: Array[String] = []
var peak_physics_ms := 0.0
var peak_process_ms := 0.0
var peak_enemies := 0
var first_hurt := -1.0
var last_hp := 100
var hits := 0
var damage_taken := 0
# How surrounded the player is: of 8 directions, how many hold an enemy within COVER_RANGE, averaged over time.
const COVER_RANGE := 260.0
var cover_sum := 0.0
var cover_samples := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		policy = args[0]
	if args.size() > 1:
		seed(int(args[1]))
	if args.size() > 2:
		max_seconds = float(args[2])
	load("res://scripts/score_store.gd").persist = false
	# Toughness preset for play-test comparisons (Balance.TOUGH_PRESETS); unset keeps the default.
	if OS.get_environment("NEON_PRESET") != "":
		load("res://scripts/balance.gd").tough_preset = int(OS.get_environment("NEON_PRESET"))
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 2:
		game._start_game()
		game.player.hurt.connect(func(amount: int):
			hits += 1
			damage_taken += amount
			if game.boss != null:
				boss_damage += amount)
		return false
	if frame < 3:
		return false
	_track()
	if game.phase == game.Phase.LEVEL_UP:
		_choose()
	elif game.phase == game.Phase.PLAYING:
		_steer()
	if game.run_time() >= next_report:
		_report()
		next_report += 10.0
	if game.phase == game.Phase.GAME_OVER or game.run_time() >= max_seconds:
		_final()
		return true
	return false


var sum_frame_ms := 0.0
var frames_tracked := 0
var heavy_frame_ms := 0.0
var heavy_frames := 0


var boss_log: Array[String] = []
var boss_damage := 0
var boss_pods_seen := -1
var boss_arrival_level := 0
var boss_arrival_hp := 0
var core_exposed_at := -1.0


# Times (into the fight) when each pod broke and the core opened up.
func _track_boss() -> void:
	if game.boss == null or not is_instance_valid(game.boss):
		return
	var pods: int = game.boss.live_pods().size()
	if boss_pods_seen < 0:
		boss_arrival_level = game.level
		boss_arrival_hp = game.player.hp
	elif pods < boss_pods_seen:
		boss_log.append("%.1f" % game.boss_time)
	boss_pods_seen = pods
	if core_exposed_at < 0.0 and game.boss.stage == game.boss.Stage.CORE:
		core_exposed_at = game.boss_time


func _track() -> void:
	_track_boss()
	var phys := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var proc := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	peak_physics_ms = maxf(peak_physics_ms, phys)
	peak_process_ms = maxf(peak_process_ms, proc)
	sum_frame_ms += phys + proc
	frames_tracked += 1
	if game._enemy_count() >= 100:
		heavy_frame_ms += phys + proc
		heavy_frames += 1
	peak_enemies = maxi(peak_enemies, game._enemy_count())
	var hp: int = game.player.hp
	if hp < last_hp and first_hurt < 0.0:
		first_hurt = game.run_time()
	last_hp = hp
	if frame % 30 == 0 and game.phase == game.Phase.PLAYING:
		var me: Vector2 = game.player.global_position
		var sectors := {}
		for node in game.get_tree().get_nodes_in_group("enemies"):
			var d: Vector2 = node.global_position - me
			if d.length_squared() < COVER_RANGE * COVER_RANGE:
				sectors[int(floor(fposmod(d.angle(), TAU) / (TAU / 8.0)))] = true
		cover_sum += sectors.size()
		cover_samples += 1


func _choose() -> void:
	var picks: Array = game.level_choices
	# Fill weapon slots first, then raise whichever offered item is lowest; heal when low.
	var best := 0
	var best_score := -1
	for i in picks.size():
		var id: String = picks[i]
		var score: int = 10 - game.item_level(id) + (3 if id.begins_with("weapon:") else 0)
		if score > best_score:
			best_score = score
			best = i
	var chosen: String = picks[best]
	var label := "%s%d" % [chosen.get_slice(":", 1), game.item_level(chosen) + 1]
	level_log.append("%5.1fs L%d:%s" % [game.run_time(), game.level, label])
	game._on_choice_pressed(best)


var _casual_dir := Vector2.ZERO
var _casual_cd := 0.0


func _steer() -> void:
	var dir := Vector2.ZERO
	if policy == "casual":
		# Human-ish: short awareness, decisions every 0.25s, and keeps drifting when nothing is close.
		_casual_cd -= 1.0 / 60.0
		if _casual_cd <= 0.0:
			_casual_cd = 0.25
			var me: Vector2 = game.player.global_position
			var flee := Vector2.ZERO
			for node in game.get_tree().get_nodes_in_group("enemies"):
				var d: Vector2 = me - node.global_position
				var dist := d.length()
				if dist < 170.0 and dist > 0.1:
					flee += d / dist * (170.0 - dist) / 170.0
			var kit := _wanted_heal(me, 260.0)
			if flee.length() > 0.3:
				_casual_dir = flee.normalized()
			elif kit != null:
				_casual_dir = (kit.global_position - me).normalized()
			elif _casual_dir == Vector2.ZERO or randf() < 0.1:
				_casual_dir = Vector2.from_angle(randf() * TAU)
		dir = _casual_dir
	elif policy == "kite":
		var me: Vector2 = game.player.global_position
		for node in game.get_tree().get_nodes_in_group("enemies"):
			var d: Vector2 = me - node.global_position
			var dist := d.length()
			if dist < 300.0 and dist > 0.1:
				dir += d / dist * pow((300.0 - dist) / 300.0, 2.0) * 3.0
		var best_gem: Node2D = null
		var best_dist := 450.0
		for node in game.world.get_children():
			if node.get_script() == game.GemScript:
				var gd: float = me.distance_to(node.global_position)
				if gd < best_dist:
					best_dist = gd
					best_gem = node
		var kit := _wanted_heal(me, 450.0)
		if kit != null:
			dir += (kit.global_position - me).normalized() * 2.0
		elif best_gem != null:
			dir += (best_gem.global_position - me).normalized() * 1.2
		# Gentle orbit so the bot doesn't sit still in a calm moment.
		dir += Vector2.from_angle(game.run_time() * 0.4) * 0.3
	_press(KEY_D, dir.x > 0.35)
	_press(KEY_A, dir.x < -0.35)
	_press(KEY_S, dir.y > 0.35)
	_press(KEY_W, dir.y < -0.35)


# Once hurt, a player goes out of their way for a nearby heal kit.
func _wanted_heal(me: Vector2, reach: float) -> Node2D:
	if game.player.hp > game.player.max_hp * 0.7:
		return null
	var best: Node2D = null
	var best_dist := reach
	for node in game.get_tree().get_nodes_in_group("heals"):
		var d: float = me.distance_to(node.global_position)
		if d < best_dist:
			best_dist = d
			best = node
	return best


func _press(key: Key, down: bool) -> void:
	if bool(held.get(key, false)) == down:
		return
	held[key] = down
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.keycode = key
	ev.pressed = down
	Input.parse_input_event(ev)


func _stages() -> String:
	var items: Array[String] = []
	for id in game.weapons:
		items.append("%s%d" % [id, game.weapons[id].level])
	for id in game.passives:
		items.append("%s%d" % [id, game.passives[id]])
	return " ".join(items)


func _report() -> void:
	print("t=%3ds hp=%3d lv=%2d kills=%4d enemies=%3d %s  kills/s=%.1f" % [
		int(game.run_time()), game.player.hp, game.level, game.kills, game._enemy_count(), _stages(),
		float(game.kills) / maxf(1.0, game.run_time())])


func _final() -> void:
	var outcome := "CLEARED" if game.cleared else ("DIED" if game.phase == game.Phase.GAME_OVER else "RUNNING")
	print("RESULT policy=%s %s at t=%.1fs score=%d (kill %d overflow %d) hp=%d level=%d kills=%d %s first_hurt=%.1fs hits=%d damage=%d heals=%d cover=%.2f" % [
		policy, outcome, game.run_time(), game.score, game.kill_score, game.overflow_score, game.player.hp, game.level, game.kills, _stages(), first_hurt,
		hits, damage_taken, int(game.get("heals_picked") if game.get("heals_picked") != null else 0), cover_sum / maxf(1.0, cover_samples)])
	print("PERF peak_enemies=%d avg_frame=%.2fms avg_frame_100plus=%.2fms peak_physics=%.2fms peak_process=%.2fms (scripts only, headless)" % [
		peak_enemies, sum_frame_ms / maxf(1.0, frames_tracked), heavy_frame_ms / maxf(1.0, heavy_frames), peak_physics_ms, peak_process_ms])
	print("LEVELS " + ", ".join(level_log))
	if game.boss != null:
		print("BOSS level_at_arrival=%d pods_broken_at=%s core_exposed_at=%s fight=%.1fs hp_at_arrival=%d damage_in_fight=%d" % [
			boss_arrival_level, boss_log, "%.1f" % core_exposed_at if core_exposed_at >= 0.0 else "-", game.boss_time, boss_arrival_hp, boss_damage])
