extends SceneTree

# Windowed performance run: a bot plays a whole game while frame time and render load are logged.
# Usage (real GPU, real time):
#   godot --path <project> --disable-vsync -s res://tests/visual/perf_render.gd -- <mode> <seed> <seconds> <out.csv>
# Add --fixed-fps 60 for a deterministic run (frame times then show cost, not what a player would see).
#   mode: kite (flees, picks builds like a player) | smoke (every weapon and passive maxed from the start)
# The player is kept alive so every run reaches the crowded last minute. One CSV row per second.

var game
var frame := 0
var mode := "kite"
var seconds := 180.0
var out_path := "user://perf_render.csv"
var held := {}
var _last_us := 0
var _bucket := -1
var _frame_us: Array[int] = []
var _draw_calls := 0
var _primitives := 0
var _cpu_ms := 0.0
var _gpu_ms := 0.0
var _all_us: Array[int] = []
var _lines: Array[String] = []
var _steer_cd := 0.0
var _dir := Vector2.ZERO


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		mode = args[0]
	if args.size() > 1:
		seed(int(args[1]))
	if args.size() > 2:
		seconds = float(args[2])
	if args.size() > 3:
		out_path = args[3]
	load("res://scripts/score_store.gd").persist = false
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	_lines.append("t,frames,avg_ms,p99_ms,max_ms,over_16ms,draw_calls,primitives,render_cpu_ms,render_gpu_ms,enemies,gems,world_nodes,nodes")


func _process(delta: float) -> bool:
	frame += 1
	if frame == 5:
		game._start_game()
		if mode == "smoke":
			for id in game.Balance.WEAPON_ORDER:
				if not game.weapons.has(id):
					game._add_weapon(id)
			for id in game.weapons:
				game.weapons[id].level = 6
			for id in game.Balance.PASSIVE_ORDER:
				game.passives[id] = 5
			game._apply_stats()
		_last_us = Time.get_ticks_usec()
		return false
	if frame < 6:
		return false
	game.player.hp = game.player.max_hp
	if game.phase == game.Phase.PAUSED:
		game._resume()
	if mode == "smoke":
		game.pending_levels = 0
	if game.phase == game.Phase.LEVEL_UP:
		_choose()
	elif game.phase == game.Phase.PLAYING and mode != "smoke":
		_steer(delta)
	var now := Time.get_ticks_usec()
	_frame_us.append(now - _last_us)
	_last_us = now
	_draw_calls += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_primitives += int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var viewport := root.get_viewport_rid()
	_cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(viewport) + RenderingServer.get_frame_setup_time_cpu()
	_gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(viewport)
	var done: bool = game.phase == game.Phase.GAME_OVER or game.run_time() >= seconds
	if int(game.run_time()) != _bucket or done:
		_flush(int(game.run_time()) if not done else _bucket + 1)
	if done:
		_finish()
		return true
	return false


func _flush(next_bucket: int) -> void:
	var count := _frame_us.size()
	if _bucket >= 0 and count > 0:
		var sorted := _frame_us.duplicate()
		sorted.sort()
		var total := 0
		var over := 0
		for us in sorted:
			total += us
			if us > 16667:
				over += 1
		_lines.append("%d,%d,%.2f,%.2f,%.2f,%d,%d,%d,%.2f,%.2f,%d,%d,%d,%d" % [
			_bucket, count, float(total) / count / 1000.0, sorted[mini(count - 1, int(count * 0.99))] / 1000.0,
			sorted[count - 1] / 1000.0, over, _draw_calls / count, _primitives / count, _cpu_ms / count, _gpu_ms / count,
			game._enemy_count(), game.get_tree().get_nodes_in_group("gems").size(), game.world.get_child_count(),
			int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
		_all_us.append_array(_frame_us)
	_bucket = next_bucket
	_frame_us.clear()
	_draw_calls = 0
	_primitives = 0
	_cpu_ms = 0.0
	_gpu_ms = 0.0


func _finish() -> void:
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	for line in _lines:
		file.store_line(line)
	file.close()
	_all_us.sort()
	var count := maxi(1, _all_us.size())
	var total := 0
	var over := 0
	for us in _all_us:
		total += us
		if us > 16667:
			over += 1
	var items: Array[String] = []
	for id in game.weapons:
		items.append("%s%d" % [id, game.weapons[id].level])
	for id in game.passives:
		items.append("%s%d" % [id, game.passives[id]])
	print("PERF_RENDER mode=%s t=%.1fs kills=%d frames=%d avg=%.2fms p99=%.2fms max=%.2fms over16ms=%d build=%s" % [
		mode, game.run_time(), game.kills, count, float(total) / count / 1000.0, _all_us[mini(count - 1, int(count * 0.99))] / 1000.0,
		_all_us[count - 1] / 1000.0, over, " ".join(items)])
	print("PERF_RENDER csv=", ProjectSettings.globalize_path(out_path))


func _choose() -> void:
	var picks: Array = game.level_choices
	var best := 0
	var best_score := -1
	for i in picks.size():
		var id: String = picks[i]
		var score: int = 10 - game.item_level(id) + (3 if id.begins_with("weapon:") else 0)
		if score > best_score:
			best_score = score
			best = i
	game._on_choice_pressed(best)


func _steer(delta: float) -> void:
	_steer_cd -= delta
	if _steer_cd <= 0.0:
		_steer_cd = 0.25
		var me: Vector2 = game.player.global_position
		var flee := Vector2.ZERO
		for node in game.query_enemies(me, 300.0):
			if not is_instance_valid(node):
				continue
			var away: Vector2 = me - node.global_position
			var dist := away.length()
			if dist < 300.0 and dist > 0.1:
				flee += away / dist * (300.0 - dist) / 300.0
		if flee.length() > 0.3:
			_dir = flee.normalized()
		elif _dir == Vector2.ZERO or randf() < 0.1:
			_dir = Vector2.from_angle(randf() * TAU)
	_press(KEY_D, _dir.x > 0.35)
	_press(KEY_A, _dir.x < -0.35)
	_press(KEY_S, _dir.y > 0.35)
	_press(KEY_W, _dir.y < -0.35)


func _press(key: Key, down: bool) -> void:
	if bool(held.get(key, false)) == down:
		return
	held[key] = down
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = down
	Input.parse_input_event(event)
