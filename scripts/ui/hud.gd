extends CanvasLayer

const Balance := preload("res://scripts/balance.gd")
const UiText := preload("res://scripts/ui/ui_text.gd")
const StatusPanel := preload("res://scripts/ui/status_panel.gd")

const TEXT_COLOR := Color(0.96, 0.97, 0.98)

# Boss bar: just under the top band, centred. Built in code, shown only while the boss is out.
const BOSS_BAR_RECT := Rect2(390.0, 98.0, 500.0, 8.0)
const BOSS_COLOR := Color(1.0, 0.2, 0.35)
const WARNING_TIME := 2.5
# A warm triangle on the screen edge pointing at the boss while it is near or past the edge (owner 2026-12-13,
# T-20261213-001). The edge counts from the field under the top band.
const BOSS_MARK_FIELD := Rect2(0.0, 88.0, 1280.0, 632.0)
const BOSS_MARK_MARGIN := 34.0
const BOSS_MARK_SIZE := 22.0
# Taking a hit tints the top band red and shakes it, so a hit is noticed even mid-swarm (owner, 2026-12-13).
const HURT_TIME := 0.5
const HURT_TINT := Color(1.0, 0.12, 0.18, 0.38)
const HURT_SHAKE := Vector2(7.0, 4.0)
# A faint red haze along the screen edges on the same beat, fading inward (owner, 2026-12-13).
const HURT_HAZE := Color(1.0, 0.1, 0.15, 0.3)
const HURT_HAZE_DEPTH := 36.0
# The same band and haze in other colours, without the shake: a lump of healing and a dodged hit.
const HEAL_FLASH := Color(0.2, 1.0, 0.45)
const DODGE_FLASH := Color(0.25, 0.55, 1.0)
const FLASH_TIME := 0.5
# At low HP the band stays red and the edge haze pulses slowly until the player heals (owner, 2026-12-13).
const LOW_HP_RATIO := 0.3
const LOW_PULSE_PERIOD := 1.6
const LOW_BAND := 0.5
# Off to well past a hit's haze, so the pulse reads clearly; the period stays slow (owner, 2026-12-13).
const LOW_HAZE_MIN := 0.0
const LOW_HAZE_MAX := 1.8

var _time_color := Color(0, 0, 0, 0)
var _boss_bar: Control
var _boss_ratio := 1.0
var _warning: Label
var _boss_mark: Control
var _boss_mark_at := Vector2.ZERO
var _boss_mark_dir := Vector2.RIGHT
var _boss_mark_color := BOSS_COLOR
var _boss_mark_time := 0.0
var _hurt := 0.0
var _heal := 0.0
var _dodge := 0.0
var _hurt_tint: Control
var _hurt_haze: Control
var _low_hp := false
var _pulse_time := 0.0
var _band_level := 0.0
var _haze_level := 0.0
# Its own generator: the global one drives spawns, and the band's shake must not change the run.
var _shake_rng := RandomNumberGenerator.new()

@onready var _status: StatusPanel = $Root/Status
@onready var _time_label: Label = $Root/TimeLabel
@onready var _time_caption: Label = $Root/TimeCaption
@onready var _score_label: Label = $Root/ScoreLabel
@onready var _kills_label: Label = $Root/KillsLabel
@onready var _weapon_icons: Array[Node] = $Root/WeaponIcons.get_children()
@onready var _passive_icons: Array[Node] = $Root/PassiveIcons.get_children()


func _ready() -> void:
	_boss_bar = Control.new()
	_boss_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_bar.position = BOSS_BAR_RECT.position
	_boss_bar.size = BOSS_BAR_RECT.size
	_boss_bar.visible = false
	_boss_bar.draw.connect(_draw_boss_bar)
	$Root.add_child(_boss_bar)
	_warning = Label.new()
	_warning.text = "WARNING"
	_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warning.position = Vector2(340.0, 250.0)
	_warning.size = Vector2(600.0, 80.0)
	_warning.add_theme_font_size_override("font_size", 64)
	_warning.add_theme_color_override("font_color", Color(1.6, 0.35, 0.45))
	_warning.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_warning.visible = false
	$Root.add_child(_warning)
	_boss_mark = Control.new()
	_boss_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_mark.size = Vector2(1280.0, 720.0)
	_boss_mark.visible = false
	_boss_mark.draw.connect(_draw_boss_mark)
	$Root.add_child(_boss_mark)
	_hurt_haze = Control.new()
	_hurt_haze.size = Vector2(1280.0, 720.0)
	_hurt_haze.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt_haze.visible = false
	_hurt_haze.draw.connect(_draw_hurt_haze)
	$Root.add_child(_hurt_haze)
	$Root.move_child(_hurt_haze, 0)
	_hurt_tint = Control.new()
	_hurt_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt_tint.size = Vector2(1280.0, 120.0)
	_hurt_tint.visible = false
	_hurt_tint.draw.connect(_draw_hurt_tint)
	$Root.add_child(_hurt_tint)


func flash_hurt() -> void:
	_hurt = HURT_TIME


func flash_heal() -> void:
	_heal = FLASH_TIME


func flash_dodge() -> void:
	_dodge = FLASH_TIME


func heal_strength() -> float:
	var k := clampf(_heal / FLASH_TIME, 0.0, 1.0)
	return k * k


func dodge_strength() -> float:
	var k := clampf(_dodge / FLASH_TIME, 0.0, 1.0)
	return k * k


func hurt_strength() -> float:
	var k := clampf(_hurt / HURT_TIME, 0.0, 1.0)
	return k * k


func set_low_hp(low: bool) -> void:
	if low and not _low_hp:
		_pulse_time = 0.0
	_low_hp = low


func low_haze_level() -> float:
	if not _low_hp:
		return 0.0
	var wave := 0.5 - 0.5 * cos(TAU * _pulse_time / LOW_PULSE_PERIOD)
	return lerpf(LOW_HAZE_MIN, LOW_HAZE_MAX, wave)


func _process(delta: float) -> void:
	if _hurt <= 0.0 and _heal <= 0.0 and _dodge <= 0.0 and not _low_hp and not _hurt_haze.visible:
		return
	_hurt = maxf(0.0, _hurt - delta)
	_heal = maxf(0.0, _heal - delta)
	_dodge = maxf(0.0, _dodge - delta)
	if _low_hp:
		_pulse_time += delta
	var k := hurt_strength()
	offset = Vector2(_shake_rng.randf_range(-1.0, 1.0) * HURT_SHAKE.x, _shake_rng.randf_range(-1.0, 1.0) * HURT_SHAKE.y) * k
	_band_level = maxf(k, LOW_BAND if _low_hp else 0.0)
	var haze := maxf(k, low_haze_level())
	var other := maxf(heal_strength(), dodge_strength())
	_hurt_tint.visible = _band_level > 0.0 or other > 0.0
	_hurt_haze.visible = haze > 0.0 or other > 0.0
	# The haze holds still: only the band shakes.
	_hurt_haze.position = -offset
	_haze_level = haze
	_hurt_haze.queue_redraw()
	_hurt_tint.queue_redraw()


# Four mitred strips, so the corners join without doubling up.
func _draw_hurt_haze() -> void:
	_draw_haze(HURT_HAZE, _haze_level)
	_draw_haze(Color(HEAL_FLASH, HURT_HAZE.a), heal_strength())
	_draw_haze(Color(DODGE_FLASH, HURT_HAZE.a), dodge_strength())


func _draw_haze(color: Color, level: float) -> void:
	if level <= 0.0:
		return
	var outer := Rect2(Vector2.ZERO, _hurt_haze.size)
	var inner := outer.grow(-HURT_HAZE_DEPTH)
	var o := [outer.position, Vector2(outer.end.x, outer.position.y), outer.end, Vector2(outer.position.x, outer.end.y)]
	var n := [inner.position, Vector2(inner.end.x, inner.position.y), inner.end, Vector2(inner.position.x, inner.end.y)]
	var edge := color
	edge.a = minf(1.0, color.a * level)
	var clear := Color(color, 0.0)
	for i in 4:
		var j := (i + 1) % 4
		_hurt_haze.draw_polygon(PackedVector2Array([o[i], o[j], n[j], n[i]]), PackedColorArray([edge, edge, clear, clear]))


# Over the band, then fading out just below it like the band's own shadow.
func _draw_hurt_tint() -> void:
	_draw_tint(HURT_TINT, _band_level)
	_draw_tint(Color(HEAL_FLASH, HURT_TINT.a), heal_strength())
	_draw_tint(Color(DODGE_FLASH, HURT_TINT.a), dodge_strength())


func _draw_tint(color: Color, level: float) -> void:
	if level <= 0.0:
		return
	var tint := color
	tint.a *= level
	_hurt_tint.draw_rect(Rect2(0.0, 0.0, 1280.0, 88.0), tint)
	var clear := tint
	clear.a = 0.0
	_hurt_tint.draw_polygon(PackedVector2Array([Vector2(0, 88), Vector2(1280, 88), Vector2(1280, 120), Vector2(0, 120)]),
		PackedColorArray([tint, tint, clear, clear]))


func refresh(game) -> void:
	var xp_ratio := float(game.xp) / float(maxi(1, game.xp_to_next))
	_status.set_values(game.level, xp_ratio, int(game.player.hp), int(game.player.max_hp), game.elapsed)
	set_low_hp(game.player.hp > 0 and game.player.hp <= game.player.max_hp * LOW_HP_RATIO)
	_refresh_boss(game)
	if not game.boss_active():
		_refresh_clock(game)
	_score_label.text = "%d" % game.score
	_kills_label.text = "%d" % game.kills
	_refresh_icons(game)


func _refresh_clock(game) -> void:
	var remaining: float = game._remaining()
	_time_label.text = UiText.format_time(ceilf(remaining))
	if Balance.in_wave(game.elapsed) and game.phase != game.Phase.GAME_OVER:
		# During a surge the clock pulses orange, so the squeeze reads as an event that will pass.
		var beat := 0.75 + 0.25 * sin(game.elapsed * 6.0)
		_set_time_color(Color(1.0, 0.6 * beat + 0.15, 0.2))
	elif remaining <= Balance.LAST_SPURT and game.phase != game.Phase.GAME_OVER:
		var pulse := 0.75 + 0.25 * sin(game.elapsed * 8.0)
		_set_time_color(Color(1.0, 0.35 * pulse + 0.1, 0.35 * pulse + 0.1))
	else:
		_set_time_color(TEXT_COLOR)


# While the boss is out the clock counts the fight up from its arrival, and the bar shows its health.
func _refresh_boss(game) -> void:
	var active: bool = game.boss_active()
	_boss_bar.visible = active and game.phase != game.Phase.GAME_OVER
	_warning.visible = active and game.boss_time < WARNING_TIME and game.phase != game.Phase.GAME_OVER
	if not active:
		return
	_time_caption.text = tr("ボス戦")
	_time_label.text = UiText.format_time(floorf(game.boss_time))
	_set_time_color(Color(1.0, 0.55, 0.6))
	if _warning.visible:
		_warning.modulate.a = 0.55 + 0.45 * absf(sin(game.boss_time * 6.0))
	_refresh_boss_mark(game, active)
	var ratio: float = game.boss.health_ratio() if is_instance_valid(game.boss) else 0.0
	if ratio != _boss_ratio:
		_boss_ratio = ratio
		_boss_bar.queue_redraw()


func _draw_boss_bar() -> void:
	var size := _boss_bar.size
	_boss_bar.draw_rect(Rect2(Vector2.ZERO, size), Color(0.1, 0.02, 0.05, 0.8))
	_boss_bar.draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * _boss_ratio, size.y)), Color(BOSS_COLOR.r * 1.6, BOSS_COLOR.g * 1.6, BOSS_COLOR.b * 1.6))
	# Notches where each pod's share ends, so breaking armour reads on the bar.
	var total := float(Balance.BOSS_POD_HP * Balance.BOSS_POD_COUNT + Balance.BOSS_CORE_HP)
	for i in Balance.BOSS_POD_COUNT:
		var x := size.x * float(Balance.BOSS_CORE_HP + Balance.BOSS_POD_HP * i) / total
		_boss_bar.draw_line(Vector2(x, 0.0), Vector2(x, size.y), Color(0.0, 0.0, 0.0, 0.8), 2.0)


func _refresh_icons(game) -> void:
	var weapon_ids: Array = game.weapons.keys()
	for i in _weapon_icons.size():
		if i < weapon_ids.size():
			_weapon_icons[i].configure(weapon_ids[i], true, game.weapons[weapon_ids[i]].level)
		else:
			_weapon_icons[i].configure("", true, 0)
	var passive_ids: Array = game.passives.keys()
	for i in _passive_icons.size():
		if i < passive_ids.size():
			_passive_icons[i].configure(passive_ids[i], false, int(game.passives[passive_ids[i]]))
		else:
			_passive_icons[i].configure("", false, 0)


# A theme override notifies the whole label even when the colour is the same, so only real changes go through.
func _set_time_color(color: Color) -> void:
	if color == _time_color:
		return
	_time_color = color
	_time_label.add_theme_color_override("font_color", color)


func _refresh_boss_mark(game, active: bool) -> void:
	var show := false
	if active and game.phase == game.Phase.PLAYING and is_instance_valid(game.boss) and is_instance_valid(game.player):
		var mark: Variant = boss_mark_place(game.boss.get_global_transform_with_canvas().origin, game.player.get_global_transform_with_canvas().origin)
		if mark != null:
			show = true
			_boss_mark_at = mark[0]
			_boss_mark_dir = mark[1]
			if is_instance_valid(game.boss.core):
				_boss_mark_color = game.boss.core.color
			_boss_mark_time = game.boss_time
			_boss_mark.queue_redraw()
	_boss_mark.visible = show


# Where the mark goes for a boss at `boss_at` on screen, seen from the player at `from`: null while the boss is
# well inside the field, else [position on the inner edge, direction to the boss].
static func boss_mark_place(boss_at: Vector2, from: Vector2) -> Variant:
	var inner := BOSS_MARK_FIELD.grow(-BOSS_MARK_MARGIN)
	if inner.has_point(boss_at):
		return null
	var dir := boss_at - from
	if dir.length() < 1.0:
		return null
	dir = dir.normalized()
	# Walk from the player towards the boss until the inner edge.
	var reach := INF
	if dir.x > 0.0:
		reach = minf(reach, (inner.end.x - from.x) / dir.x)
	elif dir.x < 0.0:
		reach = minf(reach, (inner.position.x - from.x) / dir.x)
	if dir.y > 0.0:
		reach = minf(reach, (inner.end.y - from.y) / dir.y)
	elif dir.y < 0.0:
		reach = minf(reach, (inner.position.y - from.y) / dir.y)
	var at := from + dir * maxf(0.0, reach)
	at = Vector2(clampf(at.x, inner.position.x, inner.end.x), clampf(at.y, inner.position.y, inner.end.y))
	return [at, dir]


func _draw_boss_mark() -> void:
	var dir := _boss_mark_dir
	var side := dir.orthogonal()
	var tip := _boss_mark_at + dir * BOSS_MARK_SIZE * 0.9
	var back := _boss_mark_at - dir * BOSS_MARK_SIZE * 0.6
	var points := PackedVector2Array([tip, back + side * BOSS_MARK_SIZE * 0.75, back - side * BOSS_MARK_SIZE * 0.75])
	var pulse := 0.75 + 0.25 * sin(_boss_mark_time * 5.0)
	var c := _boss_mark_color
	var fill := Color(c.r * 0.35, c.g * 0.2, c.b * 0.3, 0.75)
	_boss_mark.draw_colored_polygon(points, fill)
	_boss_mark.draw_polyline(PackedVector2Array([points[0], points[1], points[2], points[0]]), Color(c.r * 1.8 * pulse, c.g * 1.8 * pulse, c.b * 1.8 * pulse), 2.5)
