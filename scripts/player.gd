extends Node2D

const Palette := preload("res://scripts/palette.gd")
const Balance := preload("res://scripts/balance.gd")
const Audio := preload("res://scripts/audio.gd")
const Shapes := preload("res://scripts/shapes.gd")

signal died
signal hurt(amount: int)
signal dodged

const RADIUS := 16.0
const TURN_RATE := 12.0

var world: Node2D
var max_hp := Balance.PLAYER_MAX_HP
var hp := Balance.PLAYER_MAX_HP
var move_speed: float = Balance.PASSIVES["move"]["speed"][0]
var damage_mult: float = Balance.PASSIVES["attack"]["damage"][0]
var cooldown_mult: float = Balance.PASSIVES["rate"]["cooldown"][0]
var area_mult: float = Balance.PASSIVES["area"]["area"][0]
var shard_ratio: float = Balance.PASSIVES["shard"]["ratio"][0]
var xp_mult: float = Balance.PASSIVES["growth"]["xp"][0]
var armor: float = Balance.PASSIVES["armor"]["armor"][0]
var regen: float = Balance.PASSIVES["regen"]["regen"][0]
var dodge: float = Balance.PASSIVES["move"]["dodge"][0]
var thorns: float = Balance.PASSIVES["max_hp"]["thorns"][0]
var score_mult: float = Balance.PASSIVES["growth"]["score"][0]
var hurt_interval := Balance.HURT_INTERVAL
var hurt_radius := 14.0
var magnet_radius := Balance.BASE_MAGNET

var alive := true
var facing := Vector2.RIGHT
var velocity := Vector2.ZERO
## Set every frame by the touch controls; strength 0..1. Keys win when both are used.
var touch_dir := Vector2.ZERO

var _hurt_cd := 0.0
var _regen_carry := 0.0
var _heal_carry := 0.0
var _flash := 0.0
var _time := 0.0


func _ready() -> void:
	add_to_group("player")
	z_index = 2


func _physics_process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		queue_redraw()
	if not alive:
		velocity = Vector2.ZERO
		return
	_move(delta)
	_regenerate(delta)
	_contact_damage(delta)


# hp is whole numbers, so fractional healing is banked until it adds up to a point.
func _regenerate(delta: float) -> void:
	if regen <= 0.0 or hp >= max_hp:
		_regen_carry = 0.0
		return
	var rate := regen * (Balance.REGEN_LOW_MULT if float(hp) <= float(max_hp) * Balance.REGEN_LOW_HP else 1.0)
	_regen_carry += rate * float(max_hp) * delta
	if _regen_carry >= 1.0:
		var amount := int(_regen_carry)
		_regen_carry -= float(amount)
		hp = mini(max_hp, hp + amount)


# Paying for an attack is not a hit: armor and invulnerability do not apply, and it never kills.
func spend_hp(amount: int) -> bool:
	if not alive or hp <= amount:
		return false
	hp -= amount
	return true


func heal(amount: float) -> void:
	if not alive or amount <= 0.0:
		return
	if hp >= max_hp:
		_heal_carry = 0.0
		return
	_heal_carry += amount
	if _heal_carry >= 1.0:
		var whole := int(_heal_carry)
		_heal_carry -= float(whole)
		hp = mini(max_hp, hp + whole)


func _move(delta: float) -> void:
	var dir := _input_dir()
	if dir != Vector2.ZERO:
		# Turns smoothly instead of snapping between the eight input directions.
		facing = Vector2.from_angle(lerp_angle(facing.angle(), dir.angle(), 1.0 - exp(-TURN_RATE * delta)))
		queue_redraw()
	velocity = dir * move_speed
	global_position += velocity * delta


func _input_dir() -> Vector2:
	var dir := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		dir.y += 1.0
	if dir == Vector2.ZERO:
		return touch_dir.limit_length(1.0)
	return dir.normalized()


func _contact_damage(delta: float) -> void:
	_hurt_cd = maxf(0.0, _hurt_cd - delta)
	if _hurt_cd > 0.0:
		return
	var touching: Array[int] = []
	var rammers: Array[Node2D] = []
	var game := get_tree().get_first_node_in_group("game")
	for node in game.query_enemies(global_position, hurt_radius + Balance.ENEMY_QUERY_MARGIN):
		if not is_instance_valid(node) or not node.alive:
			continue
		var enemy := node as Node2D
		var reach: float = hurt_radius + float(enemy.get("radius"))
		if global_position.distance_squared_to(enemy.global_position) <= reach * reach:
			touching.append(int(enemy.get("contact_damage")))
			rammers.append(enemy)
	if touching.is_empty():
		return
	# Being swarmed hurts more than one bump, but only the strongest few count.
	touching.sort()
	touching.reverse()
	var damage := 0
	for i in mini(Balance.CONTACT_STACK, touching.size()):
		damage += touching[i]
	var hp_before := hp
	if take_hit(damage) and hp < hp_before and thorns > 0.0:
		_strike_back(rammers)


# The max HP passive: every enemy whose ram landed takes a share of the ship's max HP.
func _strike_back(rammers: Array[Node2D]) -> void:
	var damage := maxi(1, int(round(float(max_hp) * thorns)))
	for enemy in rammers:
		if is_instance_valid(enemy) and enemy.alive:
			enemy.take_damage(damage, (enemy.global_position - global_position).normalized(), Balance.THORNS_KNOCK)


# Shared by contact and enemy shots; returns false while the post-hit invulnerability is running.
func take_hit(damage: int) -> bool:
	if not alive or _hurt_cd > 0.0:
		return false
	_hurt_cd = hurt_interval
	# The move passive: a hit taken on the move may miss. A miss still uses up the hit, so one touch rolls once.
	if dodge > 0.0 and velocity != Vector2.ZERO and randf() < dodge:
		dodged.emit()
		return true
	damage = maxi(1, int(round(float(damage) * (1.0 - armor))))
	hp = maxi(0, hp - damage)
	hurt.emit(damage)
	_flash = 0.12
	queue_redraw()
	var fx := get_tree().get_first_node_in_group("fx")
	if fx:
		fx.burst(global_position, Palette.hdr(Palette.HURT, 1.2), 10, 300.0)
		fx.ring(global_position, Palette.hdr(Palette.HURT, 1.1), 46.0, 0.3)
	if hp <= 0 and alive:
		alive = false
		if fx:
			fx.shatter(global_position, Palette.hdr(Palette.PLAYER, 1.3), 2.2)
		Audio.sfx("death")
		visible = false
		died.emit()
	else:
		Audio.sfx("hurt")
	return true


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var color := Palette.PLAYER
	if not alive:
		color = Color(0.45, 0.5, 0.58)
	elif _flash > 0.0:
		color = Color(1.0, 1.0, 1.0)
	var glow := Palette.hdr(color, 1.8 if alive else 1.0)
	Shapes.reach(self, RADIUS + 12.0)
	# Every part is a fixed shape that only turns, so each is cut once and placed with a rotation.
	var hex := Palette.regular_polygon(6, RADIUS, 0.0)
	var hull := Transform2D(_time * 0.6, Vector2.ZERO)
	draw_mesh(Shapes.fill(&"player_hull", hex), null, hull, Color(color.r * 0.12, color.g * 0.18, color.b * 0.25, 0.92))
	draw_mesh(Shapes.line(&"player_hull_edge", Palette.closed(hex), 2.0), null, hull, glow)
	var inner := Shapes.line(&"player_core", Palette.closed(Palette.regular_polygon(6, RADIUS * 0.55, 0.0)), 1.0)
	draw_mesh(inner, null, Transform2D(-_time * 1.1, Vector2.ZERO), Palette.hdr(color, 0.9))
	var sweep := Shapes.arc(RADIUS + 9.0, 0.0, 1.1, 12, 1.5)
	for i in 3:
		draw_mesh(sweep, null, Transform2D(_time * 1.6 + TAU * float(i) / 3.0, Vector2.ZERO), Palette.hdr(color, 1.2))
	var nose := Shapes.fill(&"player_nose", PackedVector2Array([
		Vector2(RADIUS + 10.0, 0.0), Vector2(RADIUS + 1.0, 6.0), Vector2(RADIUS + 1.0, -6.0),
	]))
	draw_mesh(nose, null, Transform2D(facing.angle(), Vector2.ZERO), glow)
