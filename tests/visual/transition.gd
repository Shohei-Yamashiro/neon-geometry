extends SceneTree

# Plays the same key presses through every screen change (title, start, defeat, result, retry), for looking
# at the transitions. Record it: --write-movie <dir>/f.png --fixed-fps 60 -s res://tests/visual/transition.gd
# -- <look 0..2>
const TransitionScript := preload("res://scripts/ui/transition.gd")

var _frame := 0


func _initialize() -> void:
	seed(3)
	load("res://scripts/score_store.gd").persist = false
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		TransitionScript.look = int(args[0]) as TransitionScript.Look
	change_scene_to_file("res://scenes/main.tscn")


func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)


func _process(_delta: float) -> bool:
	_frame += 1
	var game = current_scene
	if game == null:
		return false
	if game.phase == game.Phase.PAUSED and _frame < 420:
		game._resume()
	match _frame:
		80:
			_key(KEY_SPACE, true)
		84:
			_key(KEY_SPACE, false)
		100:
			game.elapsed = 100.0
			for id in ["homing", "wings"]:
				game._add_weapon(id)
			game.xp_to_next = 100000
			_key(KEY_D, true)
		330:
			_key(KEY_D, false)
			game._on_player_died()
		480:
			_key(KEY_SPACE, true)
		484:
			_key(KEY_SPACE, false)
		580:
			return true
	return false
