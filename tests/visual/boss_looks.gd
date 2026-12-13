extends SceneTree

# Look trials of the boss side by side (T-20261213-001): the armoured boss launching enemies, one pod broken,
# the change of form, and the bare core darting about. Only the boss and the enemies it launches are kept on
# screen so the shapes read; the player has no weapon, cannot die and stands still, and the pods are broken by script.
# Usage: godot --path <project> --fixed-fps 60 -s res://tests/visual/boss_looks.gd -- <AB|A|B|C> <out_dir> [mark]
# With `mark` the boss starts off screen and one full-screen shot shows the edge mark pointing at it.

var game
var frame := 0
var out_dir := "user://boss_looks"
var _shots := {}
var _placed := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	seed(3)
	load("res://scripts/boss.gd").look = args[0] if args.size() > 0 else "AB"
	if args.size() > 1:
		out_dir = args[1]
	load("res://scripts/score_store.gd").persist = false
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	DirAccess.make_dir_recursive_absolute(out_dir)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 5:
		game._start_game()
		load("res://scripts/language.gd").apply("ja")
		game.elapsed = game.Balance.TIME_LIMIT - 1.0
		return false
	if frame < 6:
		return false
	game.pending_levels = 0
	if game.phase == game.Phase.LEVEL_UP:
		game._on_choice_pressed(0)
	if game.phase == game.Phase.PLAYING:
		game.player.hp = game.player.max_hp
	for enemy in root.get_tree().get_nodes_in_group("enemies"):
		if enemy.get("_sortie_away") == Vector2.ZERO:
			enemy.queue_free()
	var boss = game.boss
	var t: float = game.boss_time
	if boss != null and is_instance_valid(boss):
		if not _placed:
			boss.global_position = game.player.global_position + Vector2(290, 30)
			if OS.get_cmdline_user_args().size() > 2 and OS.get_cmdline_user_args()[2] == "mark":
				# Off screen to the lower right, to see the edge mark.
				boss.global_position = game.player.global_position + Vector2(1300, 500)
			_placed = true
		if OS.get_cmdline_user_args().size() > 2 and OS.get_cmdline_user_args()[2] == "mark":
			if t >= 0.5:
				var image: Image = root.get_viewport().get_texture().get_image()
				image.save_png(out_dir.path_join("5_mark.png"))
				print("SHOT mark")
				return true
			return false
		if boss.stage == boss.Stage.ARMOR and boss._sortie_cd < 0.12 and t > 3.0:
			_shot("0_hatch")
		if t >= 6.3:
			_shot("1_armor")
		if t >= 7.0 and boss.live_pods().size() == boss.pods.size():
			boss.live_pods()[0].take_damage(999999)
		if t >= 7.6:
			_shot("2_pod_broken")
		if t >= 9.5 and boss.stage == boss.Stage.ARMOR:
			for pod in boss.live_pods():
				pod.take_damage(999999)
		if boss.stage == boss.Stage.TRANSFORM and boss._stage_time >= 0.35:
			_shot("3a_shards")
		if boss.stage == boss.Stage.TRANSFORM and boss._stage_time >= 0.8:
			_shot("3_transform")
		if boss.stage == boss.Stage.CORE and boss._stage_time >= 1.2 and boss._dash_state == 0:
			_shot("4_core")
		if boss.stage == boss.Stage.CORE and boss._stage_time >= 6.0:
			return true
	return frame > 60 * 60


func _shot(name: String) -> void:
	if _shots.has(name):
		return
	_shots[name] = true
	var path := out_dir.path_join(name + ".png")
	var image: Image = root.get_viewport().get_texture().get_image()
	# Framed on the midpoint of the boss and the player, so both are in the picture.
	var size := Vector2i(800, 600)
	var mid: Vector2 = (game.boss.get_global_transform_with_canvas().origin + game.player.get_global_transform_with_canvas().origin) * 0.5
	var corner := Vector2i(clampi(int(mid.x) - size.x / 2, 0, image.get_width() - size.x), clampi(int(mid.y) - size.y / 2, 0, image.get_height() - size.y))
	image.get_region(Rect2i(corner, size)).save_png(path)
	print("SHOT ", path, " boss_time=%.1f" % game.boss_time)
