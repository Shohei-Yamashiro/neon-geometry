extends SceneTree

# Measures one weapon's raw output, with survival taken out of the picture. Not run by CI.
# Usage: godot --headless --fixed-fps 60 --path <project> -s res://tests/weapon_power.gd -- <weapon> <seed> [passive]
#   The ship carries only that weapon, cannot die, and gains a weapon level every STEP seconds (special at 150s).
#   Spawns follow the clock alone (the score's share is switched off), so every weapon meets the same horde.
#   With a passive named, it is raised alongside the weapon. Prints kills per minute of the round and the boss fight.

const STEP := 30.0
const MAX_SECONDS := 540.0

var weapon_id := "blaster"
var passive_id := ""
var game
var frame := 0
var held := {}
var kills_at := {}
var damage_seen := 0
var _dir := Vector2.ZERO
var _cd := 0.0
var _next_mark := 60.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	weapon_id = args[0]
	seed(int(args[1]))
	if args.size() > 2:
		passive_id = args[2]
	load("res://scripts/score_store.gd").persist = false
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 2:
		game._start_game()
		for id: String in game.weapons.keys():
			if id != weapon_id:
				game.weapons[id].queue_free()
				game.weapons.erase(id)
		if not game.weapons.has(weapon_id):
			game._add_weapon(weapon_id)
		game.player.hurt.connect(func(amount: int) -> void: damage_seen += amount)
		return false
	if frame < 3:
		return false
	# Cannot die; the horde follows the clock only.
	game.player.hp = game.player.max_hp
	game.growth_score = game.score
	var stage := mini(load("res://scripts/balance.gd").SPECIAL_STAGE, 1 + int(game.run_time() / STEP))
	game.weapons[weapon_id].level = stage
	if passive_id != "":
		var rank := mini(load("res://scripts/balance.gd").MAX_STAGE, stage - 1)
		if int(game.passives.get(passive_id, 0)) != rank and rank > 0:
			game.passives[passive_id] = rank
			game._apply_stats()
	if game.phase == game.Phase.LEVEL_UP:
		game.upgrade_layer.visible = false
		game.phase = game.Phase.PLAYING
		game.world.process_mode = Node.PROCESS_MODE_INHERIT
	elif game.phase == game.Phase.PLAYING:
		_steer()
	if game.run_time() >= _next_mark:
		kills_at[int(_next_mark)] = game.kills
		_next_mark += 60.0
	if game.phase == game.Phase.GAME_OVER or game.run_time() >= MAX_SECONDS:
		var pods := 0
		if game.boss != null and is_instance_valid(game.boss):
			pods = load("res://scripts/balance.gd").BOSS_POD_COUNT - game.boss.live_pods().size()
		print("POWER weapon=%s passive=%s cleared=%s kills60=%d kills120=%d kills180=%d kills240=%d fight=%.1f pods=%d hits_taken=%d" % [
			weapon_id, passive_id if passive_id != "" else "-", "yes" if game.cleared else "no",
			int(kills_at.get(60, 0)), int(kills_at.get(120, 0)), int(kills_at.get(180, 0)), int(kills_at.get(240, 0)),
			game.boss_time, pods if not game.cleared else load("res://scripts/balance.gd").BOSS_POD_COUNT, damage_seen])
		return true
	return false


# Same short-sighted steering as the casual bot.
func _steer() -> void:
	_cd -= 1.0 / 60.0
	if _cd <= 0.0:
		_cd = 0.25
		var me: Vector2 = game.player.global_position
		var flee := Vector2.ZERO
		for node in game.get_tree().get_nodes_in_group("enemies"):
			var d: Vector2 = me - node.global_position
			var dist := d.length()
			if dist < 170.0 and dist > 0.1:
				flee += d / dist * (170.0 - dist) / 170.0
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
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.keycode = key
	ev.pressed = down
	Input.parse_input_event(ev)
