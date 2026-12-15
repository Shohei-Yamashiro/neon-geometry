extends SceneTree

# Weighs weapons (or passives) against each other with a fixed build, for balance work. Not run by CI.
# Usage: godot --headless --fixed-fps 60 --path <project> -s res://tests/balance_study.gd -- <weapons> <passives> <policy> <seed> [max_seconds]
#   weapons / passives: comma-separated ids, taken in that order and then raised evenly ("-" for none).
#   policy: casual | kite (same steering as tests/bot.gd). Offers are ignored: the build is the same in every run.
# Prints one STUDY line with the outcome, the boss fight and when each weapon reached its special.

var weapon_plan: Array = []
var passive_plan: Array = []
var policy := "kite"
var max_seconds := 480.0

var game
var frame := 0
var held := {}
var damage_taken := 0
var boss_damage := 0
var arrival_level := 0
var arrival_hp := 0
var pods_seen := -1
var pods_broken: Array[String] = []
var core_exposed_at := -1.0
var special_at := {}
var _casual_dir := Vector2.ZERO
var _casual_cd := 0.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	weapon_plan = [] if args[0] == "-" else Array(args[0].split(","))
	passive_plan = [] if args[1] == "-" else Array(args[1].split(","))
	policy = args[2]
	seed(int(args[3]))
	if args.size() > 4:
		max_seconds = float(args[4])
	load("res://scripts/score_store.gd").persist = false
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 2:
		game._start_game()
		game.player.hurt.connect(func(amount: int) -> void:
			damage_taken += amount
			if game.boss != null:
				boss_damage += amount)
		return false
	if frame < 3:
		return false
	_track_boss()
	if game.phase == game.Phase.LEVEL_UP:
		_level_up()
	elif game.phase == game.Phase.PLAYING:
		_steer()
	if game.phase == game.Phase.GAME_OVER or game.run_time() >= max_seconds:
		_final()
		return true
	return false


func _track_boss() -> void:
	if game.boss == null or not is_instance_valid(game.boss):
		return
	var pods: int = game.boss.live_pods().size()
	if pods_seen < 0:
		arrival_level = game.level
		arrival_hp = game.player.hp
	elif pods < pods_seen:
		pods_broken.append("%.1f" % game.boss_time)
	pods_seen = pods
	if core_exposed_at < 0.0 and game.boss.stage == game.boss.Stage.CORE:
		core_exposed_at = game.boss_time


func _level_up() -> void:
	var best := ""
	var best_level := 99
	for id: String in weapon_plan:
		if not game.weapons.has(id):
			best = "weapon:" + id
			break
	if best == "":
		for id: String in passive_plan:
			if not game.passives.has(id):
				best = "passive:" + id
				break
	if best == "":
		# Raise the lowest item; weapons win ties.
		for id: String in weapon_plan:
			var lv: int = game.weapons[id].level
			if lv < Balance().SPECIAL_STAGE and lv < best_level:
				best_level = lv
				best = "weapon:" + id
		for id: String in passive_plan:
			var lv: int = int(game.passives[id])
			if lv < Balance().MAX_STAGE and lv < best_level:
				best_level = lv
				best = "passive:" + id
	if best == "":
		game.upgrade_layer.visible = false
		game.phase = game.Phase.PLAYING
		game.world.process_mode = Node.PROCESS_MODE_INHERIT
		return
	game._apply_upgrade(best)
	if best.begins_with("weapon:"):
		var id := best.get_slice(":", 1)
		if game.weapons[id].level >= Balance().SPECIAL_STAGE:
			special_at[id] = game.run_time()


func Balance():
	return load("res://scripts/balance.gd")


func _final() -> void:
	var outcome := "CLEARED" if game.cleared else ("DIED" if game.phase == game.Phase.GAME_OVER else "RUNNING")
	var specials: Array[String] = []
	for id in special_at:
		specials.append("%s@%.0f" % [id, special_at[id]])
	var reached: bool = game.boss != null
	print("STUDY weapons=%s passives=%s policy=%s outcome=%s t=%.1f score=%d kills=%d level=%d taken=%d hp=%d boss=%s fight=%.1f arrival_level=%d arrival_hp=%d pods=%d core_at=%.1f boss_taken=%d specials=%s" % [
		",".join(weapon_plan) if weapon_plan.size() > 0 else "-", ",".join(passive_plan) if passive_plan.size() > 0 else "-",
		policy, outcome, game.run_time(), game.score, game.kills, game.level, damage_taken, game.player.hp,
		"yes" if reached else "no", game.boss_time if reached else 0.0, arrival_level, arrival_hp, pods_broken.size(),
		core_exposed_at, boss_damage, ",".join(specials) if specials.size() > 0 else "-"])


func _steer() -> void:
	var dir := Vector2.ZERO
	var me: Vector2 = game.player.global_position
	if policy == "casual":
		_casual_cd -= 1.0 / 60.0
		if _casual_cd <= 0.0:
			_casual_cd = 0.25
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
		dir += Vector2.from_angle(game.run_time() * 0.4) * 0.3
	_press(KEY_D, dir.x > 0.35)
	_press(KEY_A, dir.x < -0.35)
	_press(KEY_S, dir.y > 0.35)
	_press(KEY_W, dir.y < -0.35)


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
