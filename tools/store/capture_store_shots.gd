extends SceneTree

# Store screenshots for the current build. Needs a visible window (not --headless):
#   godot --path . --fixed-fps 60 -s res://tools/store/capture_store_shots.gd
#   godot --path . --fixed-fps 60 -s res://tools/store/capture_store_shots.gd -- --lang=en --force
# Add --rendering-method gl_compatibility: under Forward+ the HDR 2D viewport image comes back linear, so the
# files would be saved too dark.
# --lang=ja (default) or --lang=en picks the UI language for the run; nothing is saved to settings.
# Output: dist/store-images/<version>/, the version being application/config/version in project.godot.
#   <lang>/             the shots to put on the store pages, numbered in page order (1280x720)
#   square/<lang>/      the same shots cropped to 720x720
#   cover/<lang>/       itch.io cover image candidates (630x500, cropped from the battle shots)
#   candidates/<lang>/  extra screens that are not on the pages by default (library)
# Stops with an error when the language folder already exists; --force writes over it.
# The run is deterministic: fixed seed, --fixed-fps 60, scores are not saved.

const MAIN_SCENE := "res://scenes/main.tscn"
const OUT_ROOT := "res://dist/store-images"
const SEED := 7
const SETTLE_FRAMES := 20
const COVER_SIZE := Vector2i(630, 500)
const SQUARE_SIZE := 720
const LOADOUT := {
	"blaster": 4,
	"orbit": 3,
	"laser": 3,
	"chain": 2,
}
const SPECIAL_LOADOUT := ["blaster", "orbit", "laser", "chain"]
const PASSIVES := {"attack": 2, "move": 3, "area": 2, "regen": 1}
# The weapons added in v1.1.0, shown on a second run for shot 06.
const NEW_LOADOUT := {
	"gravity": 3,
	"prism": 3,
	"shuttle": 3,
	"strike": 3,
}
const NEW_PASSIVES := {"shard": 3, "area": 2, "move": 3}
# The boss is shot this long after it arrives (seconds), then this many frames after its armour is broken,
# at the first frame that has it this close to the player (the player circles meanwhile).
const BOSS_FRAME := Vector2(330.0, 190.0)
const BOSS_ARMOR_AT := 7.0
# Where the staged runs start: a typical bot run at this time (T-20261213-002). The score matters to the
# picture, as it drives how many enemies come (Balance.spawn_density).
const RUN_AT := 185.0
const RUN_SCORE := 40000
const RUN_KILLS := 1500
const RUN_LEVEL := 27
const BOSS_CORE_FRAMES := 240
const Language := preload("res://scripts/language.gd")

enum Step { TITLE, LIBRARY, START, BATTLE, SPECIAL, LEVEL_UP, NEW_WEAPONS, BOSS_ARMOR, BOSS_CORE, RESULT, DONE }

var _game
var _out := ""
var _lang := Language.JAPANESE
var _step := Step.TITLE
var _wait := 0
var _held := {}


func _initialize() -> void:
	seed(SEED)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--lang="):
			_lang = arg.trim_prefix("--lang=")
	if not _lang in [Language.JAPANESE, Language.ENGLISH]:
		push_error("Unknown language %s. Use --lang=ja or --lang=en." % _lang)
		quit(1)
		return
	var version := str(ProjectSettings.get_setting("application/config/version", "0.0.0"))
	_out = ProjectSettings.globalize_path("%s/%s" % [OUT_ROOT, version])
	if DirAccess.dir_exists_absolute(_out.path_join(_lang)) and not "--force" in OS.get_cmdline_user_args():
		push_error("%s already exists. Pass -- --force to write over it." % _out.path_join(_lang))
		quit(1)
		return
	for sub in [_lang, "square/" + _lang, "cover/" + _lang, "candidates/" + _lang]:
		DirAccess.make_dir_recursive_absolute(_out.path_join(sub))
	load("res://scripts/score_store.gd").persist = false
	_game = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(_game)


func _process(_delta: float) -> bool:
	if _game == null:
		return true
	_wait += 1
	# The game applies the saved language in _ready, which runs after _initialize; set ours over it.
	if _step == Step.TITLE and _wait == 1:
		Language.apply(_lang)
	match _step:
		Step.TITLE:
			if _wait == 100:
				_shot("%s/01-title.png" % _lang)
				_crop_square("01-title")
				_game._open_library()
				_game.library_layer.show_item("laser", true)
				_next(Step.LIBRARY)
		Step.LIBRARY:
			if _wait == SETTLE_FRAMES:
				_shot("candidates/%s/library.png" % _lang)
				_game.library_layer.close()
				_next(Step.START)
		Step.START:
			if _wait == SETTLE_FRAMES:
				_start_run(LOADOUT, PASSIVES)
				_next(Step.BATTLE)
		Step.BATTLE:
			_keep_alive()
			if _wait == 600:
				_shot("%s/02-battle.png" % _lang)
				_crop_square("02-battle")
				_crop_cover("02-battle", "cover-battle")
				for id in SPECIAL_LOADOUT:
					_game.weapons[id].level = 6
				_next(Step.SPECIAL)
		Step.SPECIAL:
			_keep_alive()
			if _wait == 300:
				_shot("%s/03-special.png" % _lang)
				_crop_square("03-special")
				_crop_cover("03-special", "cover-special")
				_game.pending_levels = 1
				_next(Step.LEVEL_UP)
		Step.LEVEL_UP:
			_game.player.hp = _game.player.max_hp
			if _game.phase == _game.Phase.LEVEL_UP:
				if _wait > 60:
					_shot("%s/04-level-up.png" % _lang)
					_crop_square("04-level-up")
					_game._on_choice_pressed(0)
					_start_run(NEW_LOADOUT, NEW_PASSIVES)
					_next(Step.NEW_WEAPONS)
			else:
				_wait = 0
		Step.NEW_WEAPONS:
			_keep_alive()
			if _wait == 600:
				_shot("%s/06-new-weapons.png" % _lang)
				_crop_square("06-new-weapons")
				_crop_cover("06-new-weapons", "cover-new-weapons")
				_game.elapsed = _game.Balance.TIME_LIMIT - 1.0
				_next(Step.BOSS_ARMOR)
		Step.BOSS_ARMOR:
			_keep_alive()
			_circle()
			if _game.boss != null and _game.boss_time >= BOSS_ARMOR_AT and _boss_in_frame():
				_shot("%s/07-boss.png" % _lang)
				_crop_square("07-boss")
				_crop_cover("07-boss", "cover-boss")
				for pod in _game.boss.live_pods():
					pod.take_damage(pod.hp)
				_next(Step.BOSS_CORE)
		Step.BOSS_CORE:
			_keep_alive()
			_circle()
			if _game.boss.stage == _game.boss.Stage.CORE and _wait >= BOSS_CORE_FRAMES and _boss_in_frame():
				_shot("%s/08-boss-core.png" % _lang)
				_crop_square("08-boss-core")
				_crop_cover("08-boss-core", "cover-boss-core")
				_game.boss.core.take_damage(_game.boss.core.hp)
				_next(Step.RESULT)
		Step.RESULT:
			if _game.phase == _game.Phase.LEVEL_UP:
				_game._on_choice_pressed(0)
			if _game.phase == _game.Phase.GAME_OVER and _game.game_over_layer.visible:
				if _wait > 60:
					_shot("%s/05-result.png" % _lang)
					_crop_square("05-result")
					_next(Step.DONE)
			else:
				_wait = 0
		Step.DONE:
			print("STORE SHOTS ", _out)
			return true
	return false


func _next(step: Step) -> void:
	_step = step
	_wait = 0


# Starts the run on the first call; later calls swap the whole loadout in place (the HUD follows).
func _start_run(loadout: Dictionary, passives: Dictionary) -> void:
	_game._start_game()
	for id in _game.weapons.keys():
		if not loadout.has(id):
			_game.weapons[id].queue_free()
			_game.weapons.erase(id)
	_game.passives.clear()
	for id in loadout:
		if not _game.weapons.has(id):
			_game._add_weapon(id)
		_game.weapons[id].level = loadout[id]
	for id in passives:
		_game.passives[id] = passives[id]
	_game._apply_stats()
	_game.elapsed = RUN_AT
	_game.score = RUN_SCORE
	_game.kill_score = RUN_SCORE
	_game.kills = RUN_KILLS
	_game.level = RUN_LEVEL
	_press(KEY_D, true)


# The player is kept alive and level-up picks are skipped so the run reaches each scene.
func _keep_alive() -> void:
	_game.player.hp = _game.player.max_hp
	_game.pending_levels = 0
	if _game.phase == _game.Phase.LEVEL_UP:
		_game._on_choice_pressed(0)
	if _game.phase == _game.Phase.PAUSED:
		_game._resume()


func _boss_in_frame() -> bool:
	var offset: Vector2 = (_game.boss.global_position - _game.player.global_position).abs()
	return offset.x <= BOSS_FRAME.x and offset.y <= BOSS_FRAME.y


# Steers in a slow circle, so the boss stays around the player.
func _circle() -> void:
	var held := Vector2.from_angle(_game.run_time() * 0.7)
	_press(KEY_D, held.x > 0.35)
	_press(KEY_A, held.x < -0.35)
	_press(KEY_S, held.y > 0.35)
	_press(KEY_W, held.y < -0.35)


func _press(keycode: Key, down: bool) -> void:
	if bool(_held.get(keycode, false)) == down:
		return
	_held[keycode] = down
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = down
	Input.parse_input_event(event)


func _image() -> Image:
	return root.get_viewport().get_texture().get_image()


func _shot(rel: String) -> void:
	var path := _out.path_join(rel)
	_image().save_png(path)
	print("SHOT ", path)


func _crop_square(name: String) -> void:
	var image := Image.load_from_file(_out.path_join("%s/%s.png" % [_lang, name]))
	var x := (image.get_width() - SQUARE_SIZE) / 2
	var y := (image.get_height() - SQUARE_SIZE) / 2
	var square := image.get_region(Rect2i(x, y, SQUARE_SIZE, SQUARE_SIZE))
	square.save_png(_out.path_join("square/%s/%s-square.png" % [_lang, name]))


# Crops the widest centred area with the cover's aspect ratio, then scales it down.
func _crop_cover(name: String, out_name: String) -> void:
	var image := Image.load_from_file(_out.path_join("%s/%s.png" % [_lang, name]))
	var h := image.get_height()
	var w := int(round(h * float(COVER_SIZE.x) / COVER_SIZE.y))
	var cover := image.get_region(Rect2i((image.get_width() - w) / 2, 0, w, h))
	cover.resize(COVER_SIZE.x, COVER_SIZE.y, Image.INTERPOLATE_LANCZOS)
	cover.save_png(_out.path_join("cover/%s/%s.png" % [_lang, out_name]))
