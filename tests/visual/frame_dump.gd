extends SceneTree

# Saves the screen at fixed game times of a seeded run, to compare two versions of the drawing code pixel by
# pixel (the simulation is deterministic at --fixed-fps 60, so only drawing changes can move a pixel).
# Usage: godot --path <project> --fixed-fps 60 -s res://tests/visual/frame_dump.gd -- <mode> <seed> <out_dir> <t1,t2,...>
#   mode: smoke (every weapon and passive maxed) | late (starts at 2:20 with the starting weapon: a full crowd)

var game
var frame := 0
var mode := "smoke"
var out_dir := "user://frame_dump"
var times: Array[float] = []
var _next := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	mode = args[0]
	seed(int(args[1]))
	out_dir = args[2]
	for part in args[3].split(","):
		times.append(float(part))
	load("res://scripts/score_store.gd").persist = false
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	DirAccess.make_dir_recursive_absolute(out_dir)


func _process(_delta: float) -> bool:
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
		else:
			game.elapsed = 140.0
		return false
	if frame < 6:
		return false
	game.player.hp = game.player.max_hp
	game.pending_levels = 0
	if game.phase == game.Phase.PAUSED:
		game._resume()
	if game.phase == game.Phase.LEVEL_UP:
		game._on_choice_pressed(0)
	# A slow circle keeps the ship turning and the camera moving.
	var held := Vector2.from_angle(game.elapsed * 0.9)
	_press(KEY_D, held.x > 0.35)
	_press(KEY_A, held.x < -0.35)
	_press(KEY_S, held.y > 0.35)
	_press(KEY_W, held.y < -0.35)
	if _next < times.size() and game.elapsed >= times[_next]:
		var path := out_dir.path_join("%s_%05.1f.png" % [mode, times[_next]])
		root.get_viewport().get_texture().get_image().save_png(path)
		print("FRAME ", path, " enemies=", game._enemy_count())
		_next += 1
	return _next >= times.size()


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
