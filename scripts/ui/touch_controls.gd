extends CanvasLayer
## On-screen controls for touch screens: the movement stick (or follow-the-finger steering) and a
## pause button. Only built on devices that report a touch screen, so keyboard play is unchanged.
## While the three ways to steer are being compared (prototype, T-20261209-003), a row of buttons
## on the title and pause screens switches between them; the choice is kept in user://settings.cfg.

const TouchStick := preload("res://scripts/touch_stick.gd")
const Palette := preload("res://scripts/palette.gd")

const CONFIG_PATH := "user://settings.cfg"
const SECTION := "touch"
const PAUSE_CENTER := Vector2(1075.0, 44.0)
const PAUSE_RADIUS := 30.0
const PAUSE_GRAB := 44.0
const MODE_NAMES := ["A：指を置いた所に出る", "B：左下に固定", "C：指の方へ進む"]

var stick := TouchStick.new()
var _game: Node
var _canvas: Control
var _picker: Control
var _picker_buttons: Array[Button] = []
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
	_build_picker()
	stick.set_mode(load_mode())
	_refresh_picker()


static func load_mode(path := CONFIG_PATH) -> int:
	var config := ConfigFile.new()
	config.load(path)
	return clampi(int(config.get_value(SECTION, "mode", TouchStick.Mode.FLOATING)), 0, TouchStick.Mode.size() - 1)


static func save_mode(mode: int, path := CONFIG_PATH) -> void:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(SECTION, "mode", mode)
	config.save(path)


func set_mode(mode: int) -> void:
	stick.set_mode(mode as TouchStick.Mode)
	save_mode(mode)
	_refresh_picker()


func _build_picker() -> void:
	_picker = VBoxContainer.new()
	_picker.theme = preload("res://scenes/ui/ui_theme.tres")
	_picker.position = Vector2(24.0, 372.0)
	_picker.add_theme_constant_override("separation", 6)
	var caption := Label.new()
	caption.text = "スマホ操作の試作（選んでください）"
	caption.add_theme_font_size_override("font_size", 18)
	_picker.add_child(caption)
	for i in MODE_NAMES.size():
		var button := Button.new()
		button.text = MODE_NAMES[i]
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(300.0, 52.0)
		button.add_theme_font_size_override("font_size", 20)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(set_mode.bind(i))
		_picker.add_child(button)
		_picker_buttons.append(button)
	add_child(_picker)


func _refresh_picker() -> void:
	for i in _picker_buttons.size():
		_picker_buttons[i].set_pressed_no_signal(i == int(stick.mode))


func _playing() -> bool:
	return _game != null and _game.phase == _game.Phase.PLAYING


func _process(_delta: float) -> void:
	var playing := _playing()
	if not playing and (stick.is_active() or _pause_finger != -1):
		stick.release_all()
		_pause_finger = -1
	_picker.visible = _game != null and (_game.phase == _game.Phase.TITLE or _game.phase == _game.Phase.PAUSED) \
		and not _game.library_layer.visible and not _game.licenses_layer.visible \
		and not _game.title_layer.is_ranking_open()
	var player: Node2D = _game.player if _game != null else null
	if player != null:
		var ship := player.get_global_transform_with_canvas().origin
		player.touch_dir = stick.direction(ship) if playing else Vector2.ZERO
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
				stick.press(touch.index, touch.position)
		else:
			if touch.index == _pause_finger:
				_pause_finger = -1
				if touch.position.distance_to(PAUSE_CENTER) <= PAUSE_GRAB * 1.5:
					_game._pause()
			stick.release(touch.index)
		get_viewport().set_input_as_handled()
		return
	var drag := event as InputEventScreenDrag
	if drag != null:
		stick.drag(drag.index, drag.position)
		get_viewport().set_input_as_handled()


func _draw_controls() -> void:
	var ring := Color(Palette.PLAYER, 0.55)
	var fill := Color(Palette.PLAYER, 0.12)
	# Pause button: two bars in a ring.
	var pause_color := Color(1, 1, 1, 0.95 if _pause_finger != -1 else 0.7)
	_canvas.draw_circle(PAUSE_CENTER, PAUSE_RADIUS, Color(0.02, 0.03, 0.06, 0.6))
	_canvas.draw_arc(PAUSE_CENTER, PAUSE_RADIUS, 0.0, TAU, 40, pause_color, 2.0, true)
	for side in [-1.0, 1.0]:
		_canvas.draw_rect(Rect2(PAUSE_CENTER + Vector2(side * 7.0 - 3.5, -11.0), Vector2(7.0, 22.0)), pause_color)
	match stick.mode:
		TouchStick.Mode.FOLLOW:
			if stick.is_active():
				_canvas.draw_circle(stick.point, 26.0, fill)
				_canvas.draw_arc(stick.point, 26.0, 0.0, TAU, 32, ring, 2.0, true)
		_:
			if stick.is_active() or stick.mode == TouchStick.Mode.FIXED:
				var base := stick.base if stick.is_active() else stick.rest_position()
				var alpha := 1.0 if stick.is_active() else 0.6
				_canvas.draw_circle(base, TouchStick.RADIUS, Color(fill, fill.a * alpha))
				_canvas.draw_arc(base, TouchStick.RADIUS, 0.0, TAU, 48, Color(ring, ring.a * alpha), 2.0, true)
				var knob := stick.knob() if stick.is_active() else base
				_canvas.draw_circle(knob, 34.0, Color(Palette.PLAYER, 0.35 * alpha))
				_canvas.draw_arc(knob, 34.0, 0.0, TAU, 32, Color(1, 1, 1, 0.8 * alpha), 2.0, true)
