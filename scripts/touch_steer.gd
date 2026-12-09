extends RefCounted
## Turns one finger on a touch screen into a movement direction. Where the finger lands becomes the
## centre, and the ship moves the way the finger slides from there (an invisible stick that can start
## anywhere, so either hand can steer; T-20261209-003). If the finger slides far, the centre is pulled
## along, so turning back never needs a long trip. No nodes here, so the rules can be tested headless.
## Positions are in viewport pixels (1280x720), as touch events arrive.

## How far the finger slides from the centre for full speed.
const RADIUS := 70.0
## Slides shorter than this fraction of RADIUS count as no input.
const DEAD_ZONE := 0.12

var finger := -1
var base := Vector2.ZERO
var point := Vector2.ZERO


func is_active() -> bool:
	return finger != -1


## Returns true when this finger now steers. A second finger is ignored until the first lifts.
func press(index: int, pos: Vector2) -> bool:
	if finger != -1:
		return false
	finger = index
	base = pos
	point = pos
	return true


func drag(index: int, pos: Vector2) -> void:
	if index != finger:
		return
	point = pos
	var offset := point - base
	if offset.length() > RADIUS:
		base = point - offset.normalized() * RADIUS


func release(index: int) -> void:
	if index == finger:
		release_all()


func release_all() -> void:
	finger = -1


## Where the knob is drawn, within RADIUS of the centre.
func knob() -> Vector2:
	return base + (point - base).limit_length(RADIUS)


## Direction with strength 0..1.
func direction() -> Vector2:
	if finger == -1:
		return Vector2.ZERO
	var offset := (point - base).limit_length(RADIUS)
	var strength := offset.length() / RADIUS
	if strength <= DEAD_ZONE:
		return Vector2.ZERO
	return offset.normalized() * clampf((strength - DEAD_ZONE) / (1.0 - DEAD_ZONE), 0.0, 1.0)
