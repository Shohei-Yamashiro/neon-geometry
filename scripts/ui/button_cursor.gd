extends RefCounted
## Keyboard selection over a list of buttons. The selected button wears its hover style; the mouse moves
## the same selection, so only one button is ever lit. The engine's own focus is not used because it also
## moves on key repeat: a movement key still held when a menu opens would run the selection away.

const Keys := preload("res://scripts/keys.gd")
const TouchControls := preload("res://scripts/ui/touch_controls.gd")

var index := 0
var _buttons: Array[Button] = []
# Per button: [resting style, lit style].
var _styles: Array = []
# Touch screens show no selection until a key is pressed.
var _shown := false


func _init(buttons: Array[Button]) -> void:
	_buttons = buttons
	for i in buttons.size():
		buttons[i].gui_input.connect(_on_gui_input.bind(i))


# Call each time the menu opens, after its buttons have their normal and hover styles.
func open() -> void:
	_styles.clear()
	for button in _buttons:
		_styles.append([button.get_theme_stylebox("normal"), button.get_theme_stylebox("hover")])
	index = 0
	_shown = not TouchControls.wanted()
	_restyle()


# Undoes the selection's styling so the buttons can be restyled or reopened.
func close() -> void:
	for i in _styles.size():
		_buttons[i].add_theme_stylebox_override("normal", _styles[i][0])
		_buttons[i].add_theme_stylebox_override("hover", _styles[i][1])
	_styles.clear()


# Expects a fresh press (no key repeat).
func handle_key(key: InputEventKey) -> void:
	if Keys.hit(key, Keys.CONFIRM):
		# A press that only reveals the selection must not also confirm it unseen.
		if _shown:
			_buttons[index].pressed.emit()
		else:
			_select(index)
	elif Keys.hit(key, Keys.UP):
		_step(-1)
	elif Keys.hit(key, Keys.DOWN):
		_step(1)
	elif Keys.hit(key, Keys.LEFT):
		_step_in_row(-1)
	elif Keys.hit(key, Keys.RIGHT):
		_step_in_row(1)


# Wraps around and skips buttons that are not offered.
func _step(direction: int) -> void:
	var next := index
	for i in _buttons.size():
		next = posmod(next + direction, _buttons.size())
		if _buttons[next].visible:
			break
	_select(next)


# Left and right only move between buttons that sit side by side.
func _step_in_row(direction: int) -> void:
	var next := index + direction
	if next >= 0 and next < _buttons.size() and _buttons[next].visible \
			and is_equal_approx(_buttons[next].global_position.y, _buttons[index].global_position.y):
		_select(next)


func _select(at: int) -> void:
	index = at
	_shown = true
	_restyle()


func _restyle() -> void:
	for i in _styles.size():
		var lit: bool = _shown and i == index
		_buttons[i].add_theme_stylebox_override("normal", _styles[i][1 if lit else 0])
		# With no selection on show, hovering lights a button as usual.
		_buttons[i].add_theme_stylebox_override("hover", _styles[i][1 if lit or not _shown else 0])


# Only a mouse that really moves selects: one resting where a menu opens must not steal the first choice.
func _on_gui_input(event: InputEvent, at: int) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null and motion.relative != Vector2.ZERO and _shown and at != index and not _styles.is_empty():
		_select(at)
