extends SceneTree

# Dumps every frame of the wings' sweep followed by a sharp turn, for watching in slow motion
# (owner, 2026-12-13: the wings sit wrongly when turning hard right after a sweep).
# Drives the ship through touch_dir, so the nose turns at the real TURN_RATE.
# Usage: godot --path <project> --fixed-fps 60 --rendering-driver opengl3 -s res://tests/visual/wings_turn.gd -- <out_dir> [level]

const LEAD_IN := 40
const GAP := 70

# [label, frames after the sweep sets off to start turning, new direction]
# The sweep runs 30 frames: swing out 0-10, hold 10-14, fold back 14-30.
const EPISODES := [
	["180_during_swing", 4, Vector2.LEFT],
	["180_during_hold", 11, Vector2.LEFT],
	["180_while_folding", 18, Vector2.LEFT],
	["180_after_sweep", 32, Vector2.LEFT],
	["90_during_hold", 11, Vector2.UP],
	["90_while_folding", 18, Vector2.UP],
]

var game
var wings
var frame := 0
var out_dir := "user://wings_turn"
var level := 3
var _episode := 0
var _ep_start := 0
var _trigger_at := 0
var _sweep_at := 0
var _log: Array[String] = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	seed(3)
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		level = int(args[1])
	load("res://scripts/score_store.gd").persist = false
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	DirAccess.make_dir_recursive_absolute(out_dir)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 5:
		game._start_game()
		game._add_weapon("wings")
		wings = game.weapons["wings"]
		wings.level = level
		wings._cd = 1000.0
		game.elapsed = 10.0
		_begin_episode()
		return false
	if frame < 6:
		return false
	game.pending_levels = 0
	if game.phase == game.Phase.LEVEL_UP:
		game._on_choice_pressed(0)
	game.player.hp = game.player.max_hp
	for enemy in game.get_tree().get_nodes_in_group("enemies"):
		enemy.queue_free()
	wings._cd = 1000.0
	var ep: Array = EPISODES[_episode]
	if frame == _trigger_at:
		# Special wings sweep the moment the cooldown ends; below that, the milestone sweep follows the flare.
		wings._cd = 0.0
	if _sweep_at == 0 and wings._sweep_t >= 0.0:
		_sweep_at = frame
	var turned: bool = _sweep_at > 0 and frame >= _sweep_at + int(ep[1])
	game.player.touch_dir = ep[2] if turned else Vector2.RIGHT
	_shot()
	_log.append("%05d ep=%s sweep_frame=%+d facing=%.1fdeg sweep_t=%.3f sweep_dir=%.1fdeg deploy=%.2f screen=%.1f,%.1f" % [
		frame, ep[0], frame - _sweep_at if _sweep_at > 0 else -99, rad_to_deg(game.player.facing.angle()), wings._sweep_t,
		rad_to_deg(wings._sweep_dir.angle()), wings._deploy,
		game.player.get_global_transform_with_canvas().origin.x, game.player.get_global_transform_with_canvas().origin.y])
	if frame >= _ep_start + LEAD_IN + GAP:
		_episode += 1
		if _episode >= EPISODES.size():
			var f := FileAccess.open("%s/log.txt" % out_dir, FileAccess.WRITE)
			f.store_string("\n".join(_log))
			quit()
			return false
		_begin_episode()
	return false


func _begin_episode() -> void:
	_ep_start = frame
	_trigger_at = frame + LEAD_IN
	_sweep_at = 0
	# Start every episode facing right so the turns compare like for like.
	game.player.facing = Vector2.RIGHT
	var f := FileAccess.open("%s/episodes.txt" % out_dir, FileAccess.READ_WRITE if FileAccess.file_exists("%s/episodes.txt" % out_dir) else FileAccess.WRITE)
	f.seek_end()
	f.store_line("%d %d %s" % [frame, _trigger_at, EPISODES[_episode][0]])


func _shot() -> void:
	root.get_viewport().get_texture().get_image().save_png("%s/f%05d.png" % [out_dir, frame])
