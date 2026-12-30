extends RefCounted
## Keyboard selection over the buttons of a menu. The selected button wears its hover style; the mouse
## moves the same selection, so only one button is ever lit. The engine's own focus is not used because it
## also moves on key repeat: a movement key still held when a menu opens would run the selection away.
##
## The buttons are laid out as columns (left to right) of rows (top to bottom) of side-by-side buttons.
## Up and down go from row to row, always entering a row at its first button, and past the end of a column
## into the next one. Left and right move along a row, and at its end to the neighbouring column: the
## opening column is entered where it was left, the others at their top.

const Keys := preload("res://scripts/keys.gd")
const TouchControls := preload("res://scripts/ui/touch_controls.gd")

var selected: Button
var _columns: Array
var _first: Button
var _buttons: Array[Button] = []
# Button -> [resting style, lit style].
var _styles := {}
# The opening column and the row last selected in it.
var _home := 0
var _home_row := 0
# Touch screens show no selection until a key is pressed.
var _shown := false


func _init(columns: Array, first: Button) -> void:
	_columns = columns
	_first = first
	for column: Array in columns:
		for row: Array in column:
			for button: Button in row:
				_buttons.append(button)
				button.gui_input.connect(_on_gui_input.bind(button))


# Call each time the menu opens, after its buttons have their normal and hover styles.
func open() -> void:
	close()
	for button in _buttons:
		_styles[button] = [button.get_theme_stylebox("normal"), button.get_theme_stylebox("hover")]
	selected = _first
	var at := _position()
	_home = at[0]
	_home_row = at[1]
	_shown = not TouchControls.wanted()
	_restyle()


# Undoes the selection's styling so the buttons can be restyled or reopened.
func close() -> void:
	for button: Button in _styles:
		button.add_theme_stylebox_override("normal", _styles[button][0])
		button.add_theme_stylebox_override("hover", _styles[button][1])
	_styles.clear()


func is_shown() -> bool:
	return _shown


# Expects a fresh press (no key repeat).
func handle_key(key: InputEventKey) -> void:
	if Keys.hit(key, Keys.CONFIRM):
		confirm()
	elif Keys.hit(key, Keys.UP):
		_step_row(-1)
	elif Keys.hit(key, Keys.DOWN):
		_step_row(1)
	elif Keys.hit(key, Keys.LEFT):
		_step_side(-1)
	elif Keys.hit(key, Keys.RIGHT):
		_step_side(1)


# A press that only reveals the selection must not also confirm it unseen.
func confirm() -> void:
	if _shown:
		selected.pressed.emit()
	else:
		_select(selected)


# [column, row, place in the row] of the selected button.
func _position() -> Array[int]:
	for c in _columns.size():
		for r in _columns[c].size():
			var at: int = _columns[c][r].find(selected)
			if at != -1:
				return [c, r, at]
	return [0, 0, 0]


# Wraps around, and skips rows whose first button is not offered.
func _step_row(direction: int) -> void:
	var at := _position()
	var c := at[0]
	var r := at[1]
	for i in _buttons.size():
		r += direction
		if r < 0 or r >= _columns[c].size():
			c = posmod(c + direction, _columns.size())
			r = 0 if direction > 0 else _columns[c].size() - 1
		if _columns[c][r][0].visible:
			_select(_columns[c][r][0])
			return


func _step_side(direction: int) -> void:
	var at := _position()
	var row: Array = _columns[at[0]][at[1]]
	var place := at[2] + direction
	var column := at[0] + direction
	if place >= 0 and place < row.size():
		_select(row[place])
	elif column >= 0 and column < _columns.size():
		_select(_columns[column][_home_row if column == _home else 0][0])


func _select(button: Button) -> void:
	selected = button
	var at := _position()
	if at[0] == _home:
		_home_row = at[1]
	_shown = true
	_restyle()


func _restyle() -> void:
	for button: Button in _styles:
		var lit: bool = _shown and button == selected
		button.add_theme_stylebox_override("normal", _styles[button][1 if lit else 0])
		# With no selection on show, hovering lights a button as usual.
		button.add_theme_stylebox_override("hover", _styles[button][1 if lit or not _shown else 0])


# Only a mouse that really moves selects: one resting where a menu opens must not steal the first choice.
func _on_gui_input(event: InputEvent, button: Button) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null and motion.relative != Vector2.ZERO and _shown and button != selected and _styles.has(button):
		_select(button)
