extends RefCounted
## Turns one finger on a touch screen into a movement direction: the ship heads for the finger,
## slowing down as it gets close and stopping under it. A finger anywhere on the screen works, so
## either hand can steer (owner's pick of three prototypes, T-20261209-003). No nodes here, so the
## rules can be tested headless. Positions are in viewport pixels (1280x720), as touch events arrive.

## No movement inside STOP pixels of the ship, full speed from FULL pixels.
const STOP := 18.0
const FULL := 120.0

var finger := -1
var point := Vector2.ZERO


func is_active() -> bool:
	return finger != -1


## Returns true when this finger now steers. A second finger is ignored until the first lifts.
func press(index: int, pos: Vector2) -> bool:
	if finger != -1:
		return false
	finger = index
	point = pos
	return true


func drag(index: int, pos: Vector2) -> void:
	if index == finger:
		point = pos


func release(index: int) -> void:
	if index == finger:
		release_all()


func release_all() -> void:
	finger = -1


## Direction with strength 0..1. `ship` is the ship's on-screen position.
func direction(ship: Vector2) -> Vector2:
	if finger == -1:
		return Vector2.ZERO
	var to_finger := point - ship
	var distance := to_finger.length()
	if distance <= STOP:
		return Vector2.ZERO
	return to_finger / distance * clampf((distance - STOP) / (FULL - STOP), 0.0, 1.0)
