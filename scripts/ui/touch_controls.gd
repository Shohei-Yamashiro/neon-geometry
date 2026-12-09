extends CanvasLayer
## On-screen controls for touch screens: steering by sliding a finger and a pause button. Only built
## on devices that report a touch screen, so keyboard play and its hints are unchanged elsewhere.

const TouchSteer := preload("res://scripts/touch_steer.gd")
const Palette := preload("res://scripts/palette.gd")

const PAUSE_CENTER := Vector2(1075.0, 44.0)
const PAUSE_RADIUS := 30.0
const PAUSE_GRAB := 44.0
const TITLE_HINT := "移動  指を滑らせた方へ（画面のどこでも）      攻撃  自動      ポーズ  右上の ‖"
const PLAY_HINT := "指を滑らせた方へ移動    武器は自動で攻撃    右上の ‖ でポーズ"

var steer := TouchSteer.new()
var _game: Node
var _canvas: Control
var _pause_finger := -1


## Touch screens only (phones, tablets, touch laptops).
static func wanted() -> bool:
	return DisplayServer.is_touchscreen_available()


func _ready() -> void:
	layer = 42
	process_mode = Node.PROCESS_MODE_ALWAYS
	_game = get_tree().get_first_node_in_group("game")
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_controls)
	add_child(_canvas)
	if _game != null:
		_game.title_layer.get_node("Root/Controls").text = TITLE_HINT
		_game.hud_layer.get_node("Root/Hint").text = PLAY_HINT


func _playing() -> bool:
	return _game != null and _game.phase == _game.Phase.PLAYING


func _process(_delta: float) -> void:
	var playing := _playing()
	if not playing and (steer.is_active() or _pause_finger != -1):
		steer.release_all()
		_pause_finger = -1
	var player: Node2D = _game.player if _game != null else null
	if player != null:
		player.touch_dir = steer.direction() if playing else Vector2.ZERO
	_canvas.visible = playing
	_canvas.queue_redraw()


func _input(event: InputEvent) -> void:
	if not _playing():
		return
	var touch := event as InputEventScreenTouch
	if touch != null:
		if touch.pressed:
			if touch.position.distance_to(PAUSE_CENTER) <= PAUSE_GRAB:
				_pause_finger = touch.index
			else:
				steer.press(touch.index, touch.position)
		else:
			if touch.index == _pause_finger:
				_pause_finger = -1
				if touch.position.distance_to(PAUSE_CENTER) <= PAUSE_GRAB * 1.5:
					_game._pause()
			steer.release(touch.index)
		get_viewport().set_input_as_handled()
		return
	var drag := event as InputEventScreenDrag
	if drag != null:
		steer.drag(drag.index, drag.position)
		get_viewport().set_input_as_handled()


func _draw_controls() -> void:
	# Pause button: two bars in a ring.
	var pause_color := Color(1, 1, 1, 0.95 if _pause_finger != -1 else 0.7)
	_canvas.draw_circle(PAUSE_CENTER, PAUSE_RADIUS, Color(0.02, 0.03, 0.06, 0.6))
	_canvas.draw_arc(PAUSE_CENTER, PAUSE_RADIUS, 0.0, TAU, 40, pause_color, 2.0, true)
	for side in [-1.0, 1.0]:
		_canvas.draw_rect(Rect2(PAUSE_CENTER + Vector2(side * 7.0 - 3.5, -11.0), Vector2(7.0, 22.0)), pause_color)
	# While a finger is down, a faint ring marks the centre and a small knob follows the slide.
	if steer.is_active():
		var radius := TouchSteer.RADIUS
		_canvas.draw_circle(steer.base, radius, Color(Palette.PLAYER, 0.08))
		_canvas.draw_arc(steer.base, radius, 0.0, TAU, 48, Color(Palette.PLAYER, 0.4), 2.0, true)
		_canvas.draw_circle(steer.knob(), 26.0, Color(Palette.PLAYER, 0.3))
		_canvas.draw_arc(steer.knob(), 26.0, 0.0, TAU, 32, Color(1, 1, 1, 0.7), 2.0, true)
