extends CanvasLayer
## On-screen controls for touch screens: steering by sliding a finger and a pause button. Only built
## on devices that report a touch screen, so keyboard play is unchanged elsewhere. The hints switch to
## touch wording on the first touch, so a touch laptop played with keys keeps the keyboard hints.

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
var _was_playing := false
var _touch_hints := false
var _drawn_state := []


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


func _show_touch_hints() -> void:
	if _touch_hints or _game == null:
		return
	_touch_hints = true
	_game.title_layer.get_node("Root/Controls").text = TITLE_HINT
	_game.hud_layer.get_node("Root/Hint").text = PLAY_HINT
	# The key lines on the pause and level-up screens have no touch counterpart: the buttons say it.
	_game.pause_layer.get_node("Root/Hint").visible = false
	_game.pause_layer.get_node("Root/KeyHint").visible = false
	_game.upgrade_layer.get_node("Root/KeyHint").visible = false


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
	# Redraw only when something on the layer changed.
	var state := [playing, _pause_finger != -1, steer.is_active(), steer.base, steer.point]
	if state != _drawn_state:
		_drawn_state = state
		_canvas.queue_redraw()
	_was_playing = playing


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_show_touch_hints()
	# A tap that closes the level-up or pause screen switches to PLAYING before its touch event arrives
	# here; waiting one frame keeps that tap from also starting to steer.
	if not _playing() or not _was_playing:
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
				if not touch.canceled and touch.position.distance_to(PAUSE_CENTER) <= PAUSE_GRAB * 1.5:
					_game._pause()
			steer.release(touch.index)
		get_viewport().set_input_as_handled()
		return
	var drag := event as InputEventScreenDrag
	if drag != null:
		# A finger kept down through a pause or level-up starts steering from where it is now.
		if not steer.is_active() and drag.index != _pause_finger:
			steer.press(drag.index, drag.position)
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
