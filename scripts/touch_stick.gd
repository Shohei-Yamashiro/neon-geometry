extends RefCounted
## Turns one finger on a touch screen into a movement direction. No nodes here, so the rules can be
## tested headless. Three ways to steer are being tried on phones (prototype, T-20261209-003):
##   FLOATING – the stick appears where the finger lands on the left half and follows if dragged far.
##   FIXED    – the stick sits in the lower-left corner; the finger has to start on it.
##   FOLLOW   – no stick; the ship heads for the finger, slowing down as it gets close.
## Positions are in viewport pixels (1280x720), the same space the touch events arrive in.

enum Mode { FLOATING, FIXED, FOLLOW }

## How far the knob travels from the base before the direction is full strength.
const RADIUS := 84.0
## Knob offsets shorter than this fraction of RADIUS count as no input.
const DEAD_ZONE := 0.15
## FLOATING: the stick only starts on this part of the screen (x below this).
const FLOATING_AREA_RIGHT := 640.0
## FIXED: where the base sits and how far from it a finger may land to grab it.
const FIXED_CENTER := Vector2(176.0, 548.0)
const FIXED_GRAB := 150.0
## FOLLOW: no movement inside FOLLOW_STOP pixels of the ship, full speed from FOLLOW_FULL.
const FOLLOW_STOP := 18.0
const FOLLOW_FULL := 120.0

var mode: Mode = Mode.FLOATING
var finger := -1
var base := Vector2.ZERO
var point := Vector2.ZERO


func _init(start_mode: Mode = Mode.FLOATING) -> void:
	set_mode(start_mode)


func set_mode(new_mode: Mode) -> void:
	mode = new_mode
	release_all()


func is_active() -> bool:
	return finger != -1


## Where the base is drawn while nobody is touching (only FIXED shows an idle stick).
func rest_position() -> Vector2:
	return FIXED_CENTER


func can_grab(pos: Vector2) -> bool:
	match mode:
		Mode.FLOATING:
			return pos.x < FLOATING_AREA_RIGHT
		Mode.FIXED:
			return pos.distance_to(FIXED_CENTER) <= FIXED_GRAB
	return true


## Returns true when this finger now drives the stick.
func press(index: int, pos: Vector2) -> bool:
	if finger != -1 or not can_grab(pos):
		return false
	finger = index
	base = FIXED_CENTER if mode == Mode.FIXED else pos
	point = pos
	return true


func drag(index: int, pos: Vector2) -> void:
	if index != finger:
		return
	point = pos
	# A floating base is pulled along so turning back never needs a long trip past the old centre.
	if mode == Mode.FLOATING:
		var offset := point - base
		if offset.length() > RADIUS:
			base = point - offset.normalized() * RADIUS


func release(index: int) -> void:
	if index == finger:
		release_all()


func release_all() -> void:
	finger = -1
	base = FIXED_CENTER if mode == Mode.FIXED else Vector2.ZERO
	point = base


## Knob position for drawing, kept within RADIUS of the base.
func knob() -> Vector2:
	return base + (point - base).limit_length(RADIUS)


## Direction with strength 0..1. `ship` is the ship's on-screen position (used by FOLLOW only).
func direction(ship: Vector2) -> Vector2:
	if finger == -1:
		return Vector2.ZERO
	if mode == Mode.FOLLOW:
		var to_finger := point - ship
		var distance := to_finger.length()
		if distance <= FOLLOW_STOP:
			return Vector2.ZERO
		return to_finger / distance * clampf((distance - FOLLOW_STOP) / (FOLLOW_FULL - FOLLOW_STOP), 0.0, 1.0)
	var offset := (point - base).limit_length(RADIUS)
	var strength := offset.length() / RADIUS
	if strength <= DEAD_ZONE:
		return Vector2.ZERO
	return offset.normalized() * clampf((strength - DEAD_ZONE) / (1.0 - DEAD_ZONE), 0.0, 1.0)
