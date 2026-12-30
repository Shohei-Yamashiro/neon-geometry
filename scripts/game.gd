extends Node2D

const Language := preload("res://scripts/language.gd")
const Keys := preload("res://scripts/keys.gd")
const PlayerScript := preload("res://scripts/player.gd")
const GemScript := preload("res://scripts/gem.gd")
const HealScript := preload("res://scripts/heal_pickup.gd")
const BackgroundScript := preload("res://scripts/background.gd")
const FxScript := preload("res://scripts/fx.gd")
const DodgeFlashScript := preload("res://scripts/dodge_flash.gd")
const AudioScript := preload("res://scripts/audio.gd")
const TitleDecoScript := preload("res://scripts/title_deco.gd")
const Palette := preload("res://scripts/palette.gd")
const Balance := preload("res://scripts/balance.gd")
const ScoreStore := preload("res://scripts/score_store.gd")
const Spawner := preload("res://scripts/spawner.gd")
const CameraRig := preload("res://scripts/camera_rig.gd")
const BossScript := preload("res://scripts/boss.gd")
const UiText := preload("res://scripts/ui/ui_text.gd")
const UI_THEME := preload("res://scenes/ui/ui_theme.tres")
const Hud := preload("res://scripts/ui/hud.gd")
const LevelUp := preload("res://scripts/ui/level_up.gd")
const GameOver := preload("res://scripts/ui/game_over.gd")
const PauseMenu := preload("res://scripts/ui/pause_menu.gd")
const TitleMenu := preload("res://scripts/ui/title_menu.gd")
const HudScene := preload("res://scenes/ui/hud.tscn")
const LevelUpScene := preload("res://scenes/ui/level_up.tscn")
const GameOverScene := preload("res://scenes/ui/game_over.tscn")
const PauseScene := preload("res://scenes/ui/pause_menu.tscn")
const TouchControls := preload("res://scripts/ui/touch_controls.gd")
const Transition := preload("res://scripts/ui/transition.gd")
const TitleScene := preload("res://scenes/ui/title_menu.tscn")
const LibraryScene := preload("res://scenes/ui/library.tscn")
const Library := preload("res://scripts/ui/library.gd")
const LicensesScene := preload("res://scenes/ui/licenses.tscn")
const LicensesScreen := preload("res://scripts/ui/licenses_screen.gd")
const WEAPON_SCRIPTS := {
	"blaster": preload("res://scripts/weapons/blaster.gd"),
	"homing": preload("res://scripts/weapons/homing.gd"),
	"orbit": preload("res://scripts/weapons/orbit.gd"),
	"nova": preload("res://scripts/weapons/nova.gd"),
	"laser": preload("res://scripts/weapons/laser.gd"),
	"wings": preload("res://scripts/weapons/wings.gd"),
	"chain": preload("res://scripts/weapons/chain.gd"),
	"tesseract": preload("res://scripts/weapons/tesseract.gd"),
	"drain": preload("res://scripts/weapons/drain.gd"),
	"mine": preload("res://scripts/weapons/mine.gd"),
	"gravity": preload("res://scripts/weapons/gravity.gd"),
	"prism": preload("res://scripts/weapons/prism.gd"),
	"shuttle": preload("res://scripts/weapons/shuttle.gd"),
	"strike": preload("res://scripts/weapons/strike.gd"),
	"burst": preload("res://scripts/weapons/burst.gd"),
}

const UI_ACCENT := Color(0.35, 0.95, 1.0)
const GAME_OVER_DELAY := 0.7
const SEPARATION_CELL := 40.0
const SEPARATION_SPACING := 0.95
const SEPARATION_STRENGTH := 0.5

enum Phase { TITLE, PLAYING, PAUSED, LEVEL_UP, GAME_OVER }

# Survives reload_current_scene so "retry" can skip the title screen.
static var skip_title := false

var phase := Phase.TITLE
var world: Node2D
var player
var camera: CameraRig
var fx: Node2D
var audio: AudioScript
var scores := ScoreStore.new()
var spawner := Spawner.new(self)
var elapsed := 0.0
var kills := 0
var heals_picked := 0
var heal_score := 0
var level := 1
var xp := 0
var xp_to_next := Balance.xp_to_next(1)
var _merge_cd := 0.0
var _xp_carry := 0.0
var pending_levels := 0
# Real seconds left of the slow start after a level-up pick; it waits while the run is paused.
var _ease_left := 0.0
# Owned items in pick order: weapon id -> weapon node, passive id -> stage (1..6).
var weapons := {}
var passives := {}
# Entries are "weapon:<id>" or "passive:<id>".
var level_choices: Array[String] = []
var enemy_grid := {}
var score := 0
var kill_score := 0
# Points the growth passive added on top of kills; left out of the spawn pressure so the passive does not thicken the horde.
var growth_score := 0
# Kill points withheld during the boss fight; only the spawn pressure counts them.
var unscored_points := 0
var overflow_score := 0
var cleared := false
# The boss arrives when the clock reaches TIME_LIMIT; boss_time counts the fight from its arrival.
var boss: Node2D
var boss_time := 0.0
var boss_part_score := 0
var boss_bonus := 0
var boss_time_bonus := 0

var hud_layer: Hud
var upgrade_layer: LevelUp
var game_over_layer: GameOver
var pause_layer: PauseMenu
var title_layer: TitleMenu
var library_layer: Library
var licenses_layer: LicensesScreen
var touch_layer: CanvasLayer
var title_deco: Node2D
var transition: Transition
# The field is on show and the run starts once the transition has opened.
var _start_waiting := false
var _focused := true


func _ready() -> void:
	# Runs after the player's physics step so the camera never lags a tick behind.
	process_physics_priority = 10
	add_to_group("game")
	scores.load_saved()
	Language.apply(Language.load_saved())
	audio = AudioScript.new()
	audio.name = "Audio"
	add_child(audio)
	_build_environment()
	_build_world()
	_build_ui()
	world.process_mode = Node.PROCESS_MODE_DISABLED
	player.visible = false
	if skip_title:
		skip_title = false
		_show_field()
	else:
		audio.play_music("title")


# Engine.time_scale outlives the scene, so a run left mid-ease must not slow the next one.
func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _physics_process(delta: float) -> void:
	_ease_back()
	camera.update_shake(delta)
	if phase != Phase.PLAYING:
		return
	# The round clock and the spawns tick with the enemies and weapons, so a long frame can never run the
	# time down (or pile up spawns) while the fight itself stands still.
	# The clock stops at TIME_LIMIT, which also freezes how tough new enemies are during the boss fight.
	elapsed = minf(elapsed + delta, Balance.TIME_LIMIT)
	if elapsed >= Balance.TIME_LIMIT:
		if boss == null:
			_spawn_boss()
		else:
			boss_time += delta
	spawner.update(delta)
	camera.follow(player, player.velocity, float(player.move_speed), delta)
	_separate_enemies()
	spawner.leash_enemies()
	_merge_cd -= delta
	if _merge_cd <= 0.0:
		_merge_cd = Balance.GEM_MERGE_INTERVAL
		_merge_gems()


# After a level-up pick the whole fight picks up speed again instead of jumping back to full.
# Counts physics ticks, not delta: delta itself shrinks with the time scale.
func _ease_back() -> void:
	if phase != Phase.PLAYING or _ease_left <= 0.0:
		Engine.time_scale = 1.0
		return
	Engine.time_scale = lerpf(1.0, Balance.LEVEL_UP_EASE_FROM, _ease_left / Balance.LEVEL_UP_EASE_TIME)
	_ease_left = maxf(0.0, _ease_left - 1.0 / Engine.physics_ticks_per_second)


# Resting gems that share a grid cell fuse into one, keeping the gem count (and draw cost) down.
func _merge_gems() -> void:
	var gems := get_tree().get_nodes_in_group("gems")
	if gems.size() < 2:
		return
	var cell := Balance.GEM_MERGE_CELL_CROWDED if gems.size() > Balance.GEM_CROWDED else Balance.GEM_MERGE_CELL
	var keepers := {}
	for gem in gems:
		if gem.is_queued_for_deletion() or not gem.can_merge():
			continue
		var key := Vector2i((gem.global_position / cell).floor())
		var keeper = keepers.get(key)
		if keeper == null:
			keepers[key] = gem
		else:
			gem.remove_from_group("gems")
			keeper.absorb(gem)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or transition.is_running():
		return
	if library_layer.visible:
		if Keys.hit(key, Keys.BACK):
			library_layer.close()
		else:
			library_layer.handle_key(key)
		return
	if licenses_layer.visible:
		if Keys.hit(key, Keys.BACK) or Keys.hit(key, Keys.CONFIRM):
			licenses_layer.close()
		return
	match phase:
		Phase.TITLE:
			if title_layer.is_ranking_open():
				if Keys.hit(key, Keys.BACK) or Keys.hit(key, Keys.CONFIRM):
					_show_ranking(false)
			elif Keys.hit(key, Keys.CONFIRM) and not title_layer.cursor.is_shown():
				# With no selection on show (touch screens before any other key) this starts the run at once.
				_request_start()
			else:
				title_layer.cursor.handle_key(key)
		Phase.PLAYING:
			if Keys.hit(key, Keys.PAUSE):
				_pause()
		Phase.LEVEL_UP:
			upgrade_layer.cursor.handle_key(key)
		Phase.PAUSED:
			if Keys.hit(key, Keys.PAUSE):
				_resume()
			else:
				pause_layer.cursor.handle_key(key)
		Phase.GAME_OVER:
			if not game_over_layer.visible:
				return
			if key.keycode == KEY_R or (Keys.hit(key, Keys.CONFIRM) and not game_over_layer.cursor.is_shown()):
				_restart()
			else:
				game_over_layer.cursor.handle_key(key)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = true
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focused = false
		if phase == Phase.PLAYING:
			_pause()


func _change_screen(swap: Callable) -> void:
	if transition.is_running():
		return
	audio.play_across_reload("transition")
	transition.run(swap)


func _request_start() -> void:
	_change_screen(_show_field)


func _show_field() -> void:
	_start_waiting = true
	player.visible = true
	hud_layer.visible = true
	title_deco.visible = false
	title_layer.visible = false


func _on_transition_finished() -> void:
	if not _start_waiting:
		return
	_start_game()
	# The player may have switched away before there was a run to pause.
	if not _focused:
		_pause()


func _start_game() -> void:
	if phase != Phase.TITLE:
		return
	_show_field()
	_start_waiting = false
	phase = Phase.PLAYING
	world.process_mode = Node.PROCESS_MODE_INHERIT
	fx.ring(player.global_position, Palette.hdr(Palette.PLAYER, 1.6), 160.0, 0.6)
	fx.burst(player.global_position, Palette.hdr(Palette.PLAYER, 1.4), 24, 520.0)
	audio.play("start")
	audio.play_music("game")


func _pause() -> void:
	if phase != Phase.PLAYING:
		return
	phase = Phase.PAUSED
	world.process_mode = Node.PROCESS_MODE_DISABLED
	pause_layer.open()
	audio.play("ui")
	audio.dim_music(true)


func _resume() -> void:
	if phase != Phase.PAUSED:
		return
	pause_layer.visible = false
	phase = Phase.PLAYING
	world.process_mode = Node.PROCESS_MODE_INHERIT
	audio.play("ui")
	audio.dim_music(false)


func _back_to_title() -> void:
	if phase != Phase.PAUSED and phase != Phase.GAME_OVER:
		return
	_reload(false)


func _quit() -> void:
	get_tree().quit()


func _process(_delta: float) -> void:
	if phase == Phase.PLAYING and pending_levels > 0:
		_open_level_up()
	_update_hud()


# Enemies whose grid cell overlaps the circle; built once per physics tick by _separate_enemies.
# Boss parts are not in the grid (the core is wider than its cells allow for), so every one is always added.
func query_enemies(at: Vector2, radius: float) -> Array:
	var result: Array = get_tree().get_nodes_in_group("boss_parts") if boss != null else []
	var x0 := floori((at.x - radius) / SEPARATION_CELL)
	var x1 := floori((at.x + radius) / SEPARATION_CELL)
	var y0 := floori((at.y - radius) / SEPARATION_CELL)
	var y1 := floori((at.y + radius) / SEPARATION_CELL)
	for cx in range(x0, x1 + 1):
		for cy in range(y0, y1 + 1):
			var bucket = enemy_grid.get(Vector2i(cx, cy))
			if bucket != null:
				result.append_array(bucket)
	return result


# Soft pairwise push using a uniform grid, so only nearby enemies are compared.
func _separate_enemies() -> void:
	var enemies := get_tree().get_nodes_in_group("enemies")
	if boss != null:
		# The boss keeps its own shape: its parts are neither pushed nor put in the grid.
		enemies = enemies.filter(func(node): return not node.is_in_group("boss_parts"))
	var count := enemies.size()
	if count == 0:
		enemy_grid = {}
		return
	var positions := PackedVector2Array()
	positions.resize(count)
	var radii := PackedFloat32Array()
	radii.resize(count)
	var grid := {}
	for i in count:
		var enemy := enemies[i] as Node2D
		var p: Vector2 = enemy.global_position
		positions[i] = p
		radii[i] = float(enemy.get("radius"))
		var cell := Vector2i(floori(p.x / SEPARATION_CELL), floori(p.y / SEPARATION_CELL))
		if grid.has(cell):
			grid[cell].append(i)
		else:
			grid[cell] = [i]
	enemy_grid = {}
	for cell in grid:
		var nodes: Array = []
		for idx: int in grid[cell]:
			nodes.append(enemies[idx])
		enemy_grid[cell] = nodes
	var pushes := PackedVector2Array()
	pushes.resize(count)
	for i in count:
		var p := positions[i]
		var cx := floori(p.x / SEPARATION_CELL)
		var cy := floori(p.y / SEPARATION_CELL)
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var bucket = grid.get(Vector2i(cx + dx, cy + dy))
				if bucket == null:
					continue
				for j: int in bucket:
					if j <= i:
						continue
					var min_dist := (radii[i] + radii[j]) * SEPARATION_SPACING
					var d := positions[j] - p
					var dist_sq := d.length_squared()
					if dist_sq >= min_dist * min_dist:
						continue
					var dist := sqrt(dist_sq)
					var normal := d / dist if dist > 0.01 else Vector2.from_angle(float(i * 7 + j) * 1.3)
					var push := normal * (min_dist - dist) * 0.5 * SEPARATION_STRENGTH
					pushes[i] -= push
					pushes[j] += push
	for i in count:
		if pushes[i] != Vector2.ZERO:
			(enemies[i] as Node2D).global_position += pushes[i]


func _enemy_count() -> int:
	return get_tree().get_nodes_in_group("enemies").size()


func _remaining() -> float:
	return maxf(0.0, Balance.TIME_LIMIT - elapsed)


func _on_enemy_died(at: Vector2, value: int, points: int) -> void:
	# The result is already recorded: a hit still landing on the deciding frame scores nothing more.
	if phase == Phase.GAME_OVER:
		return
	kills += 1
	if boss != null:
		# Small enemies are worth nothing during the boss fight, so stalling never beats finishing it
		# (owner 2026-12-28). The spawns still count them, which keeps the fight as hard as before.
		unscored_points += points
	else:
		var bonus := int(round(float(points) * (player.score_mult - 1.0)))
		growth_score += bonus
		kill_score += points + bonus
		score += points + bonus
	var gem := GemScript.new()
	gem.value = value
	gem.collected.connect(_on_gem_collected)
	world.add_child(gem)
	gem.global_position = at
	var chance := float(value) * Balance.HEAL_DROP_PER_XP
	# Low HP raises the chance, but only while few kits lie around, so help comes without a flood.
	if get_tree().get_nodes_in_group("heals").size() < Balance.HEAL_LOW_HP_FIELD:
		chance *= Balance.heal_drop_mult(int(player.hp), int(player.max_hp))
	if boss != null:
		chance *= Balance.BOSS_HEAL_SHARE
	if randf() < chance:
		drop_heal(at)


func drop_heal(at: Vector2) -> void:
	if get_tree().get_nodes_in_group("heals").size() >= Balance.HEAL_MAX_ON_FIELD:
		return
	var kit := HealScript.new()
	kit.collected.connect(_on_heal_collected)
	world.add_child(kit)
	kit.global_position = at


# At full HP a kit is banked as points instead, so picking one up is never wasted. Either way the pickup
# shows the heal colour, so taking a kit always looks the same.
func _on_heal_collected(amount: int) -> void:
	heals_picked += 1
	audio.play("heal")
	show_heal()
	if player.hp >= player.max_hp:
		score += Balance.HEAL_SCORE
		heal_score += Balance.HEAL_SCORE
		return
	player.heal(amount)


# Time since the start, counting on through the boss fight (the round clock itself stops at TIME_LIMIT).
func run_time() -> float:
	return elapsed + boss_time


func boss_active() -> bool:
	return boss != null


func _spawn_boss() -> void:
	boss = BossScript.new()
	boss.pod_broken.connect(_on_boss_pod_broken)
	boss.defeated.connect(_on_boss_defeated)
	world.add_child(boss)
	# Enters from just past the top edge of the view, above the player.
	var view: Rect2 = camera.view_rect()
	boss.global_position = Vector2(player.global_position.x, view.position.y - Balance.BOSS_CORE_RADIUS - Balance.BOSS_POD_ORBIT)
	camera.add_trauma(0.4)
	fx.ring(player.global_position, Palette.hdr(BossScript.CORE_COLOR, 1.4), 420.0, 0.8)
	audio.play("start")


func _on_boss_pod_broken(at: Vector2) -> void:
	if phase == Phase.GAME_OVER:
		return
	score += Balance.BOSS_PART_SCORE
	boss_part_score += Balance.BOSS_PART_SCORE
	camera.add_trauma(0.35)
	_drop_gem(at, Balance.BOSS_POD_XP)


func _on_boss_defeated(at: Vector2) -> void:
	_drop_gem(at, Balance.BOSS_CORE_XP)
	_finish(true)


func _drop_gem(at: Vector2, value: int) -> void:
	var gem := GemScript.new()
	gem.value = value
	gem.collected.connect(_on_gem_collected)
	world.add_child(gem)
	gem.global_position = at


# The score that drives the spawns: what the run earned without the growth passive's bonus, plus the kills
# the boss fight leaves unscored.
func pressure_score() -> int:
	return score - growth_score + unscored_points


func _on_player_dodged() -> void:
	var flash := DodgeFlashScript.new()
	flash.dir = player.velocity.normalized() if player.velocity != Vector2.ZERO else player.facing
	world.add_child(flash)
	flash.global_position = player.global_position


# A lump of healing (a kit, the level-up heal, a drain kill): the regen passive's trickle does not call this.
func show_heal() -> void:
	hud_layer.flash_heal()


func _on_player_hurt(_amount: int) -> void:
	camera.add_trauma(0.45)
	hud_layer.flash_hurt()


func _on_gem_collected(value: int) -> void:
	if phase == Phase.GAME_OVER:
		return
	# Fractions from the growth passive are banked so small gems still add up.
	audio.gem()
	_xp_carry += float(value) * player.xp_mult
	var gained := int(_xp_carry)
	_xp_carry -= float(gained)
	xp += gained
	while xp >= xp_to_next:
		xp -= xp_to_next
		level += 1
		xp_to_next = Balance.xp_to_next(level)
		pending_levels += 1
		fx.ring(player.global_position, Palette.hdr(Palette.GEM, 1.8), 120.0, 0.5)
		fx.burst(player.global_position, Palette.hdr(Palette.GEM, 1.6), 18, 420.0)


func _on_player_died() -> void:
	_finish(false)


func _finish(survived: bool) -> void:
	if phase == Phase.GAME_OVER:
		return
	phase = Phase.GAME_OVER
	cleared = survived
	pending_levels = 0
	world.process_mode = Node.PROCESS_MODE_DISABLED
	upgrade_layer.visible = false
	pause_layer.visible = false
	audio.stop_music(0.4)
	audio.play("clear" if survived else "gameover")
	var hp_bonus := 0
	var clear_bonus := 0
	if survived:
		clear_bonus = Balance.CLEAR_BONUS
		hp_bonus = int(player.hp) * Balance.HP_BONUS_PER_POINT
		boss_bonus = Balance.BOSS_BONUS
		boss_time_bonus = int(maxf(0.0, Balance.BOSS_PAR_TIME - boss_time)) * Balance.BOSS_TIME_BONUS_PER_SEC
		score += clear_bonus + hp_bonus + boss_bonus + boss_time_bonus
		# Time-up wipes the field for a clean finish.
		for node in get_tree().get_nodes_in_group("enemies"):
			fx.shatter(node.global_position, Palette.hdr(node.color, 1.2), 1.0)
			node.queue_free()
		for shot in get_tree().get_nodes_in_group("enemy_shots"):
			shot.queue_free()
		fx.ring(player.global_position, Palette.hdr(Palette.PLAYER, 1.8), 600.0, 0.8)
		camera.add_trauma(0.5)
	var rank := scores.record(score, cleared, run_time())
	# At most four lines fit the result panel, so the bonuses share lines.
	var lines: Array[String] = [tr("撃破 %d体  %d") % [kills, kill_score]]
	var extras: Array[String] = []
	if overflow_score > 0:
		extras.append(tr("強化ボーナス  %d") % overflow_score)
	if heal_score > 0:
		extras.append(tr("回復ボーナス  %d") % heal_score)
	if not extras.is_empty():
		lines.append("    ".join(extras))
	if survived:
		lines.append(tr("ボス撃破  %d    タイム %s  %d") % [boss_bonus, UiText.format_time(boss_time), boss_time_bonus])
		lines.append(tr("クリア  %d    残りHP  %d    部位破壊  %d") % [clear_bonus, hp_bonus, boss_part_score])
	elif boss != null:
		lines.append(tr("ボス戦 %s    部位破壊  %d") % [UiText.format_time(boss_time), boss_part_score])
	else:
		lines.append(tr("生存 %s / %s") % [UiText.format_time(elapsed), UiText.format_time(Balance.TIME_LIMIT)])
	game_over_layer.show_result(survived, score, rank, scores.best, lines, boss != null)
	await get_tree().create_timer(GAME_OVER_DELAY).timeout
	game_over_layer.visible = true


func _open_level_up() -> void:
	if phase != Phase.PLAYING:
		return
	pending_levels -= 1
	level_choices = _roll_choices()
	if level_choices.is_empty():
		_overflow_level()
		return
	phase = Phase.LEVEL_UP
	world.process_mode = Node.PROCESS_MODE_DISABLED
	# The particles wait too: a shatter played out behind the menu would leave its enemies simply missing afterwards.
	fx.process_mode = Node.PROCESS_MODE_INHERIT
	upgrade_layer.show_choices(level_choices, item_level)
	audio.play("levelup")


# Everything is maxed: no menu, just heal when hurt or bank points.
func _overflow_level() -> void:
	audio.play("levelup")
	if player.hp < player.max_hp:
		player.hp = mini(player.max_hp, player.hp + Balance.HEAL_AMOUNT)
		show_heal()
		fx.ring(player.global_position, Palette.hdr(Palette.HURT, 1.4), 90.0, 0.4)
		fx.burst(player.global_position, Palette.hdr(Palette.GEM, 1.4), 14, 300.0)
	else:
		score += Balance.OVERFLOW_SCORE
		overflow_score += Balance.OVERFLOW_SCORE
		fx.ring(player.global_position, Palette.hdr(Color(1.0, 0.85, 0.35), 1.6), 110.0, 0.45)
		fx.burst(player.global_position, Palette.hdr(Color(1.0, 0.85, 0.35), 1.4), 18, 380.0)


func _roll_choices() -> Array[String]:
	var available: Array[String] = []
	for id: String in Balance.WEAPON_ORDER:
		if weapons.has(id):
			if weapons[id].level < Balance.SPECIAL_STAGE:
				available.append("weapon:" + id)
		elif weapons.size() < Balance.MAX_WEAPONS:
			available.append("weapon:" + id)
	for id: String in Balance.PASSIVE_ORDER:
		if passives.has(id):
			if int(passives[id]) < Balance.MAX_STAGE:
				available.append("passive:" + id)
		elif passives.size() < Balance.MAX_PASSIVES:
			available.append("passive:" + id)
	available.shuffle()
	return available.slice(0, 3)


func _add_weapon(id: String) -> void:
	var weapon: Node2D = WEAPON_SCRIPTS[id].new()
	weapon.name = "Weapon_" + id
	weapon.setup(id, player)
	player.add_child(weapon)
	weapons[id] = weapon


func item_level(choice: String) -> int:
	var parts := choice.split(":")
	if parts[0] == "weapon":
		return weapons[parts[1]].level if weapons.has(parts[1]) else 0
	if parts[0] == "passive":
		return int(passives.get(parts[1], 0))
	return 0


func _on_choice_pressed(index: int) -> void:
	if phase != Phase.LEVEL_UP or index >= level_choices.size():
		return
	_apply_upgrade(level_choices[index])


func _apply_upgrade(id: String) -> void:
	if phase != Phase.LEVEL_UP:
		return
	var parts := id.split(":")
	if parts[0] == "weapon":
		if weapons.has(parts[1]):
			weapons[parts[1]].level += 1
		else:
			_add_weapon(parts[1])
	else:
		passives[parts[1]] = int(passives.get(parts[1], 0)) + 1
		_apply_stats()
	upgrade_layer.close()
	fx.process_mode = Node.PROCESS_MODE_ALWAYS
	# A strike's flash from before the menu would hang on through the slow start, so it does not come back.
	get_tree().call_group("afterimages", "clear_afterimages")
	phase = Phase.PLAYING
	world.process_mode = Node.PROCESS_MODE_INHERIT
	_ease_left = Balance.LEVEL_UP_EASE_TIME
	_ease_back()
	fx.ring(player.global_position, Palette.hdr(UI_ACCENT, 1.6), 70.0, 0.35)
	audio.play("select")


func _passive_value(id: String, key: String) -> Variant:
	var values: Array = Balance.PASSIVES[id][key]
	return values[mini(int(passives.get(id, 0)), Balance.MAX_STAGE)]


func _apply_stats() -> void:
	player.damage_mult = float(_passive_value("attack", "damage"))
	player.cooldown_mult = float(_passive_value("rate", "cooldown"))
	player.move_speed = float(_passive_value("move", "speed"))
	player.magnet_radius = float(_passive_value("magnet", "magnet"))
	player.area_mult = float(_passive_value("area", "area"))
	player.shard_ratio = float(_passive_value("shard", "ratio"))
	player.xp_mult = float(_passive_value("growth", "xp"))
	player.score_mult = float(_passive_value("growth", "score"))
	player.dodge = float(_passive_value("move", "dodge"))
	player.thorns = float(_passive_value("max_hp", "thorns"))
	player.armor = float(_passive_value("armor", "armor"))
	player.regen = float(_passive_value("regen", "regen"))
	var new_max := int(_passive_value("max_hp", "max_hp"))
	if new_max > player.max_hp:
		player.hp += new_max - player.max_hp
	player.max_hp = new_max


func _restart() -> void:
	if phase != Phase.GAME_OVER:
		return
	_reload(true)


func _reload(into_game: bool) -> void:
	_change_screen(func() -> void:
		skip_title = into_game
		Transition.carry_over = true
		get_tree().reload_current_scene())


func _build_world() -> void:
	var background := BackgroundScript.new()
	background.name = "Background"
	add_child(background)
	world = Node2D.new()
	world.name = "World"
	add_child(world)
	player = PlayerScript.new()
	player.world = world
	player.died.connect(_on_player_died)
	player.hurt.connect(_on_player_hurt)
	player.dodged.connect(_on_player_dodged)
	world.add_child(player)
	player.global_position = Vector2.ZERO
	fx = FxScript.new()
	fx.name = "Fx"
	# Keeps bursts animating while the world is frozen for a pause and game over (not for level-up: see _open_level_up).
	fx.process_mode = Node.PROCESS_MODE_ALWAYS
	world.add_child(fx)
	_add_weapon(Balance.STARTING_WEAPON)
	camera = CameraRig.new()
	add_child(camera)
	camera.global_position = player.global_position + CameraRig.HUD_SHIFT
	camera.make_current()
	background.camera = camera
	title_deco = TitleDecoScript.new()
	title_deco.camera = camera
	title_deco.sub_font = UI_THEME.default_font
	add_child(title_deco)


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CANVAS
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.set_glow_level(0, 0.0)
	env.set_glow_level(1, 1.0)
	env.set_glow_level(2, 1.0)
	env.set_glow_level(3, 0.4)
	env.set_glow_level(4, 0.0)
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var vignette_layer := CanvasLayer.new()
	vignette_layer.name = "Vignette"
	vignette_layer.layer = 5
	add_child(vignette_layer)
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0, 0, 0, 0))
	gradient.set_color(1, Color(0.0, 0.0, 0.02, 0.85))
	gradient.add_point(0.55, Color(0, 0, 0, 0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 256
	texture.height = 256
	var vignette := TextureRect.new()
	vignette.texture = texture
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.position = Vector2(-0.1, -0.1) * get_viewport_rect().size
	vignette.size = get_viewport_rect().size * 1.2
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette_layer.add_child(vignette)


func _build_ui() -> void:
	hud_layer = HudScene.instantiate()
	add_child(hud_layer)
	upgrade_layer = LevelUpScene.instantiate()
	upgrade_layer.chosen.connect(_on_choice_pressed)
	add_child(upgrade_layer)
	game_over_layer = GameOverScene.instantiate()
	game_over_layer.restart_requested.connect(_restart)
	game_over_layer.title_requested.connect(_back_to_title)
	add_child(game_over_layer)
	pause_layer = PauseScene.instantiate()
	pause_layer.resume_requested.connect(_resume)
	pause_layer.library_requested.connect(_open_library)
	pause_layer.title_requested.connect(_back_to_title)
	add_child(pause_layer)
	title_layer = TitleScene.instantiate()
	title_layer.start_requested.connect(_request_start)
	title_layer.quit_requested.connect(_quit)
	title_layer.ranking_requested.connect(_show_ranking)
	title_layer.library_requested.connect(_open_library)
	title_layer.licenses_requested.connect(_open_licenses)
	add_child(title_layer)
	title_layer.set_best(scores.best)
	library_layer = LibraryScene.instantiate()
	library_layer.closed.connect(_on_overlay_closed)
	add_child(library_layer)
	licenses_layer = LicensesScene.instantiate()
	licenses_layer.closed.connect(_on_overlay_closed)
	add_child(licenses_layer)
	if TouchControls.wanted():
		touch_layer = TouchControls.new()
		add_child(touch_layer)
	transition = Transition.new()
	transition.finished.connect(_on_transition_finished)
	add_child(transition)


func _open_licenses() -> void:
	if phase != Phase.TITLE:
		return
	title_deco.visible = false
	licenses_layer.open()
	audio.play("ui")


func _open_library() -> void:
	if phase != Phase.TITLE and phase != Phase.PAUSED:
		return
	title_deco.visible = false
	library_layer.open()
	audio.play("ui")


func _on_overlay_closed() -> void:
	title_deco.visible = phase == Phase.TITLE
	audio.play("ui")


func _show_ranking(open: bool) -> void:
	title_layer.show_ranking(open, scores.records)
	audio.play("ui")
	title_deco.visible = not open


func _update_hud() -> void:
	hud_layer.refresh(self)

