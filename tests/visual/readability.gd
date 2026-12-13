extends SceneTree

# Frames for checking the readability fixes of 2026-12-13: the red flash on the top band when hit, the
# satellite strike's pillar fading out, and the wings' sweep crescent (with a sharp turn mid-sweep).
# Usage: godot --path <project> --fixed-fps 60 --rendering-driver opengl3 -s res://tests/visual/readability.gd -- <out_dir>

var game
var frame := 0
var out_dir := "user://readability_shots"
var _strike_at := -1
var _sweep_at := -1


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	seed(3)
	if args.size() > 0:
		out_dir = args[0]
	load("res://scripts/score_store.gd").persist = false
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	DirAccess.make_dir_recursive_absolute(out_dir)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 5:
		game._start_game()
		game._add_weapon("strike")
		game._add_weapon("wings")
		game.weapons["strike"].level = 3
		game.weapons["wings"].level = game.Balance.MILESTONE_STAGE
		game.weapons["strike"]._cd = 100.0
		game.weapons["wings"]._cd = 100.0
		game.elapsed = 60.0
		return false
	if frame < 6:
		return false
	game.pending_levels = 0
	if game.phase == game.Phase.LEVEL_UP:
		game._on_choice_pressed(0)
	# Frames 70-118 hold HP low to show the steady red band and the pulsing haze.
	game.player.hp = game.player.max_hp * (0.2 if frame >= 70 and frame <= 118 else 1.0)
	game.player.facing = Vector2.RIGHT if _sweep_at < 0 or frame < _sweep_at + 12 else Vector2.LEFT
	if frame == 60:
		game._on_player_hurt(10)
	if frame == 61:
		_shot("01_hurt_flash_start")
	if frame == 67:
		_shot("02_hurt_flash_mid")
	if frame == 118:
		_shot("05_low_hp_pulse_peak")
	if frame == 120:
		var strike = game.weapons["strike"]
		strike.marks.append({"pos": game.player.global_position + Vector2(220, 40), "age": 0.0, "radius": strike._radius(), "landed": false})
		_strike_at = frame
	if _strike_at > 0:
		var after := frame - _strike_at - int(game.Balance.STRIKE_DELAY * 60.0)
		for n in [1, 8, 15, 21]:
			if after == n:
				_shot("03_strike_+%02df" % n)
	if frame == 220:
		var wings = game.weapons["wings"]
		wings._start_sweep()
		_sweep_at = frame
	if _sweep_at > 0:
		for n in [3, 7, 11, 15, 19, 23]:
			if frame == _sweep_at + n:
				_shot("04_wings_sweep_+%02df" % n)
	if frame > 260:
		quit()
	return false


func _shot(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])
