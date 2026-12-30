extends RefCounted
## Which keys do what in the menus and for pausing. Change a list here to rebind an action
## (the on-screen hints name the keys too: grep "Shift" and "Space" in scenes/ and translations/en.po).
## Movement keys live in player.gd, which reads them as held keys.

const PAUSE: Array[Key] = [KEY_SHIFT, KEY_ESCAPE, KEY_P]
const CONFIRM: Array[Key] = [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]
# Leaves the ranking, library and licenses at once, whatever is selected. Where Back is the only button, CONFIRM presses it too.
const BACK: Array[Key] = [KEY_ESCAPE, KEY_BACKSPACE, KEY_SHIFT, KEY_P]
const UP: Array[Key] = [KEY_UP, KEY_W]
const DOWN: Array[Key] = [KEY_DOWN, KEY_S]
const LEFT: Array[Key] = [KEY_LEFT, KEY_A]
const RIGHT: Array[Key] = [KEY_RIGHT, KEY_D]


# Matches the key's position as well as its letter, so W and S stay where the movement keys are on any layout.
static func hit(event: InputEventKey, keys: Array[Key]) -> bool:
	return event.keycode in keys or event.physical_keycode in keys


static func held(keys: Array[Key]) -> bool:
	return keys.any(func(key: Key) -> bool: return Input.is_physical_key_pressed(key))
