extends SceneTree

# Screens of the boss fight for review: arrival (WARNING), the armour stage, the change of form, a charge
# about to launch, and the result panel. The player cannot die, and the pods are broken by script so every
# stage shows up whatever the build.
# Usage: godot --path <project> --fixed-fps 60 -s res://tests/visual/boss.gd -- <seed> <out_dir> [en]

var game
var frame := 0
var out_dir := "user://boss_shots"
var _shots := {}
var _broke_at := -1.0
var _killed_at := -1.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	seed(int(args[0]) if args.size() > 0 else 1)
	if args.size() > 1:
		out_dir = args[1]
	load("res://scripts/score_store.gd").persist = false
	if args.size() > 2:
		load("res://scripts/language.gd").apply(args[2])
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	DirAccess.make_dir_recursive_absolute(out_dir)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 5:
		if OS.get_cmdline_user_args().size() > 2:
			load("res://scripts/language.gd").apply(OS.get_cmdline_user_args()[2])
		game._start_game()
		# A mid-strength build: enough to look busy, not enough to melt the boss before it is seen.
		for id in ["homing", "laser", "orbit"]:
			game._add_weapon(id)
		for id in game.weapons:
			game.weapons[id].level = 4
		game.passives["area"] = 2
		game.passives["attack"] = 2
		game._apply_stats()
		game.elapsed = game.Balance.TIME_LIMIT - 4.0
		return false
	if frame < 6:
		return false
	game.pending_levels = 0
	if game.phase == game.Phase.LEVEL_UP:
		game._on_choice_pressed(0)
	if game.phase == game.Phase.PLAYING:
		game.player.hp = game.player.max_hp
		var held := Vector2.from_angle(game.run_time() * 0.7)
		_press(KEY_D, held.x > 0.35)
		_press(KEY_A, held.x < -0.35)
		_press(KEY_S, held.y > 0.35)
		_press(KEY_W, held.y < -0.35)
	var boss = game.boss
	var t: float = game.boss_time
	if boss != null and is_instance_valid(boss):
		if t >= 0.8:
			_shot("01_warning")
		if t >= 7.0:
			_shot("02_armor")
		if t >= 9.0 and _broke_at < 0.0:
			for pod in boss.live_pods():
				pod.take_damage(pod.hp)
			_broke_at = t
		if _broke_at >= 0.0 and t >= _broke_at + 0.45:
			_shot("03_transform")
		if boss.stage == boss.Stage.CORE and t >= _broke_at + 4.0:
			_shot("04_core")
		if boss.stage == boss.Stage.CORE and boss._dash_state == 1 and boss.core.charge > 0.7:
			_shot("05_charge")
		if _shots.has("05_charge") and _killed_at < 0.0 and is_instance_valid(boss.core) and boss.core.alive:
			boss.core.take_damage(boss.core.hp)
			_killed_at = t
	if game.phase == game.Phase.GAME_OVER and game.game_over_layer.visible:
		_shot("06_result")
		return true
	return frame > 60 * 120


func _shot(name: String) -> void:
	if _shots.has(name):
		return
	_shots[name] = true
	var path := out_dir.path_join(name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	print("SHOT ", path, " boss_time=%.1f enemies=%d" % [game.boss_time, game._enemy_count()])


var _held := {}


func _press(key: Key, down: bool) -> void:
	if bool(_held.get(key, false)) == down:
		return
	_held[key] = down
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = down
	Input.parse_input_event(event)
