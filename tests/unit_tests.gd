extends SceneTree

# Logic regression tests: data tables, art rules, ranking, camera, spawning and gem merging.
# Every method named test_* runs; a failed check is reported and the process exits non-zero.
# Usage: godot --headless --path <project> -s res://tests/unit_tests.gd
const Balance := preload("res://scripts/balance.gd")
const Library := preload("res://scripts/ui/library.gd")
const ButtonCursor := preload("res://scripts/ui/button_cursor.gd")
const Palette := preload("res://scripts/palette.gd")
const GameScript := preload("res://scripts/game.gd")
const GemScript := preload("res://scripts/gem.gd")
const ScoreStore := preload("res://scripts/score_store.gd")
const CameraRig := preload("res://scripts/camera_rig.gd")
const ItemIconScript := preload("res://scripts/item_icon.gd")
const AudioScript := preload("res://scripts/audio.gd")
const Synth := preload("res://tools/audio/synth.gd")
const FxScript := preload("res://scripts/fx.gd")
const Shapes := preload("res://scripts/shapes.gd")
const TouchSteer := preload("res://scripts/touch_steer.gd")
const PlayerScript := preload("res://scripts/player.gd")

var _current := ""
var _failures: Array[String] = []
var _checks := 0


# Runs on the first frame rather than in _initialize: only then is the tree live,
# so nodes added by the tests get their _ready.
func _process(_delta: float) -> bool:
	_run_all()
	return false


func _run_all() -> void:
	seed(1)
	# Japanese is the source text the checks below compare with; English is switched on where it is tested.
	TranslationServer.set_locale("ja")
	var tests := 0
	for method in get_method_list():
		var name: String = method["name"]
		if name.begins_with("test_"):
			_current = name
			tests += 1
			call(name)
	for failure in _failures:
		printerr("UNIT FAIL: " + failure)
	print("UNIT %s tests=%d checks=%d failed=%d" % [
		"OK" if _failures.is_empty() else "FAIL", tests, _checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append("%s: %s" % [_current, message])


# --- Data tables ---

func test_weapon_table() -> void:
	check(Balance.WEAPON_ORDER.has(Balance.STARTING_WEAPON), "starting weapon is not in WEAPON_ORDER")
	for id in Balance.WEAPON_ORDER:
		check(Balance.WEAPONS.has(id), "%s missing from WEAPONS" % id)
		check(GameScript.WEAPON_SCRIPTS.has(id), "%s missing from WEAPON_SCRIPTS" % id)
		if not Balance.WEAPONS.has(id):
			continue
		var entry: Dictionary = Balance.WEAPONS[id]
		for key in ["name", "desc", "milestone", "milestone_desc", "special", "special_desc"]:
			check(str(entry.get(key, "")) != "", "%s has no %s" % [id, key])
		for pair in entry["stats"]:
			var stat: String = pair[0]
			var values: Array = entry.get(stat, [])
			check(values.size() == Balance.MAX_STAGE, "%s.%s needs %d values" % [id, stat, Balance.MAX_STAGE])
			for i in range(1, values.size()):
				# Upgrades never make a weapon worse: intervals shrink, everything else grows.
				if stat == "interval":
					check(values[i] <= values[i - 1], "%s.interval rises at Lv%d" % [id, i + 1])
				else:
					check(values[i] >= values[i - 1], "%s.%s drops at Lv%d" % [id, stat, i + 1])


func test_passive_table() -> void:
	for id in Balance.PASSIVE_ORDER:
		check(Balance.PASSIVES.has(id), "%s missing from PASSIVES" % id)
		var entry: Dictionary = Balance.PASSIVES.get(id, {})
		for pair in entry.get("stats", []):
			var values: Array = entry.get(pair[0], [])
			check(values.size() == Balance.MAX_STAGE + 1, "%s.%s needs %d values" % [id, pair[0], Balance.MAX_STAGE + 1])
		check(str(entry.get("name", "")) != "", "%s has no name" % id)
		check(ItemIconScript.COLORS.has(id), "%s has no icon color" % id)


func test_stats_have_library_labels() -> void:
	var tables := []
	for id in Balance.WEAPON_ORDER:
		tables.append([id, Balance.WEAPONS[id]])
	for id in Balance.PASSIVE_ORDER:
		tables.append([id, Balance.PASSIVES[id]])
	for pair in tables:
		for entry in pair[1]["stats"]:
			check(entry.size() == 3 and str(entry[2]) != "", "%s.%s needs a short library label" % [pair[0], entry[0]])


# The library's passive rows must mirror what each weapon script actually scales.
func test_weapon_passive_rows_match_the_weapon_scripts() -> void:
	var consts := (load("res://scripts/balance.gd") as GDScript).get_script_constant_map()
	var call := RegEx.create_from_string("(area_of|cooldown_of)\\((.*)")
	var named := RegEx.create_from_string("Balance\\.([A-Z_]+)")
	var stat_key := RegEx.create_from_string("stat\\(\"([a-z_]+)\"\\)")
	for id: String in Balance.WEAPON_ORDER:
		check(Balance.WEAPON_EXTRAS.has(id), "%s needs its fixed passive rows listed" % id)
		var listed := {}
		for entry: Array in Balance.WEAPON_EXTRAS.get(id, []):
			check(entry.size() == 5, "%s row %s should have 5 fields" % [id, entry[1]])
			check(Balance.PASSIVES.has(entry[0]), "%s lists unknown passive %s" % [id, entry[0]])
			for source in [entry[2], entry[3]]:
				if source is String and source != "":
					check(consts.has(source), "%s names unknown constant %s" % [id, source])
					listed[source] = entry[0]
		for key: String in (Balance.WEAPON_LV6.get(id, {}) as Dictionary):
			var change: Variant = Balance.WEAPON_LV6[id][key]
			check(Balance.WEAPONS[id].has(key), "%s Lv6 override names unknown stat %s" % [id, key])
			if change is String and not (change as String).begins_with("+"):
				check(consts.has(change), "%s Lv6 override names unknown constant %s" % [id, change])
				listed[change] = Balance.STAT_PASSIVES.get(key, "")
		var script := load("res://scripts/weapons/%s.gd" % id) as GDScript
		var used := {}
		for line in script.source_code.split("\n"):
			if line.strip_edges().begins_with("func "):
				continue
			# Speeds divide by the rate multiplier directly rather than going through cooldown_of.
			var passive := ""
			var scaled := ""
			var m := call.search(line)
			if m != null:
				passive = "area" if m.get_string(1) == "area_of" else "rate"
				scaled = m.get_string(2)
			elif line.contains("cooldown_mult"):
				passive = "rate"
				scaled = line
			if passive == "":
				continue
			for c in named.search_all(scaled):
				var name := c.get_string(1)
				used[name] = true
				check(listed.get(name, "") == passive, "%s scales %s by %s but the library does not list it" % [id, name, passive])
			for k in stat_key.search_all(scaled):
				check(Balance.STAT_PASSIVES.get(k.get_string(1), "") == passive, "%s: stat %s should be marked as %s" % [id, k.get_string(1), passive])
		for name in listed:
			check(used.has(name), "%s lists %s but never scales it" % [id, name])
		# Knockback stays internal (each script's KNOCK): the library no longer lists it.
		for entry: Array in Balance.WEAPON_EXTRAS.get(id, []):
			check(entry[0] != "", "%s row %s has no passive behind it" % [id, entry[1]])
	var wings_script := load("res://scripts/weapons/wings.gd") as GDScript
	check(int(Balance.WEAPON_LV6["wings"]["feathers"]) == (wings_script.get_script_constant_map()["WING_ANGLES"] as Array).size(), "wings Lv6 feather count is stale")


func test_library_marks_rows_with_passives() -> void:
	var library = (load("res://scenes/ui/library.tscn") as PackedScene).instantiate()
	root.add_child(library)
	library.open()
	library.show_item("orbit", true)
	check(library._table.columns == Balance.SPECIAL_STAGE + 1, "weapon tables should run through the special stage")
	var damage_row: Control = library._table.get_child(library._table.columns)
	var badge: Button = damage_row.get_child(0)
	badge.pressed.emit()
	check(library.selected == "attack", "clicking the damage row's badge should open the attack passive")
	check(library._table.columns == Balance.MAX_STAGE + 1, "passive tables stop at their last level")
	check(Library.lv6_value("orbit", "count", 4.0) == 5.0, "the special's extra blade should show in Lv6")
	check(Library.lv6_value("wings", "reach", 190.0) == Balance.WINGS_SPECIAL_REACH, "deployed wings reach should show in Lv6")
	check(Library.lv6_value("blaster", "damage", 25.0) == 25.0, "unchanged stats carry Lv5 into Lv6")
	var radius := Library.extra_texts(["area", "", "ORBIT_RADIUS", "ORBIT_SPECIAL_RADIUS", ""])
	check(radius[0] == "78" and radius[Balance.MAX_STAGE] == "112", "fixed rows should switch to the special value in Lv6: %s" % [radius])
	var blast := Library.extra_texts(["area", "", "", "MISSILE_BLAST_RADIUS", ""])
	check(blast[0] == "—" and blast[Balance.MAX_STAGE] == "64", "special-only rows should be blank before Lv6: %s" % [blast])
	check(Library.extra_texts(["rate", "", "ORBIT_HIT_COOLDOWN", null, ""])[0] == "2.00", "rate rows should read as hits per second")
	check(Library.extra_texts(["rate", "", "ORBIT_SPEED", null, "turns"])[0] == "%.2f" % (Balance.ORBIT_SPEED / TAU), "spin rows should read as turns per second")
	library.free()


func test_library_lists_every_item() -> void:
	var library = (load("res://scenes/ui/library.tscn") as PackedScene).instantiate()
	root.add_child(library)
	library.open()
	check(library.visible, "library should open")
	check(library._tiles.size() == Balance.WEAPON_ORDER.size() + Balance.PASSIVE_ORDER.size(), "one tile per weapon and passive")
	for id in Balance.WEAPON_ORDER:
		library.show_item(id, true)
		var rows: int = 1 + Balance.WEAPONS[id]["stats"].size() + Balance.WEAPON_EXTRAS[id].size()
		check(library._table.get_child_count() == rows * (Balance.SPECIAL_STAGE + 1), "%s table has the wrong cell count" % id)
		check(library._special.is_visible_in_tree(), "%s should show its special" % id)
	for id in Balance.PASSIVE_ORDER:
		library.show_item(id, false)
		var rows: int = 1 + Balance.PASSIVES[id]["stats"].size()
		check(library._table.get_child_count() == rows * (Balance.MAX_STAGE + 1), "%s table has the wrong cell count" % id)
		check(not library._special.is_visible_in_tree(), "%s is a passive and has no special" % id)
		var pressed = library._group.get_pressed_button()
		check(pressed != null and pressed.get_meta("item") == id, "the %s tile should be highlighted" % id)
	library.close()
	check(not library.visible, "library should close")
	library.free()


func test_library_value_format() -> void:
	var Library := load("res://scripts/ui/library.gd")
	check(Library.format_value("interval", true, 0.25) == "4.00", "intervals should read as attacks per second")
	check(Library.format_value("damage", true, 25.0) == "25", "weapon damage format")
	check(Library.passive_text("damage", 1.2, 1.0) == "×1.20", "passive damage format")
	check(Library.passive_text("cooldown", 0.8, 1.0) == "×1.25", "the rate passive should read as a speed boost")
	check(Library.passive_text("armor", 0.1, 0.0) == "×0.90", "armor should read as the damage still taken")
	check(Library.passive_text("speed", 253.0, 230.0) == "×1.10", "real stats should read relative to the untaken value")
	check(Library.passive_text("regen", 0.004, 0.0) == "0.4%", "regen should read as a share of max hp")
	check(Library.format_value("radius", true, 110.0) == "110", "plain number format")


func test_enemy_table() -> void:
	for kind in Balance.ENEMY_KINDS:
		var entry: Dictionary = Balance.ENEMY_KINDS[kind]
		for key in ["sides", "radius", "hp", "speed", "damage", "xp", "score", "color"]:
			check(entry.has(key), "%s has no %s" % [kind, key])
		check(int(entry.get("color", -1)) >= 0 and int(entry.get("color", -1)) < Palette.ENEMIES.size(),
			"%s color index out of range" % kind)
		check(str(entry.get("behavior", "chase")) in ["chase", "dash", "shoot"], "%s has an unknown behavior" % kind)


func test_xp_curve_grows() -> void:
	for level in range(1, 80):
		check(Balance.xp_to_next(level + 1) > Balance.xp_to_next(level), "xp_to_next does not grow at Lv%d" % level)


# --- Art rules: hostile = warm and odd-sided, friendly = cool and even-sided ---

func test_art_rule_enemies() -> void:
	for kind in Balance.ENEMY_KINDS:
		check(int(Balance.ENEMY_KINDS[kind]["sides"]) % 2 == 1, "%s must have an odd number of sides" % kind)
	for color in Palette.ENEMIES:
		check(color.r > color.b, "enemy color %s is not warm" % color)
	check(Palette.ENEMY_SHOT.r > Palette.ENEMY_SHOT.b, "enemy shot color is not warm")


func test_art_rule_friendly() -> void:
	for look in GemScript.LOOKS:
		check(int(look["sides"]) % 2 == 0, "gem look with %d sides must be even" % look["sides"])
	var friendly := [Palette.PLAYER, Palette.BULLET, Palette.BULLET_PIERCE, Palette.GEM, Palette.HOMING,
		Palette.ORBIT, Palette.NOVA, Palette.LASER, Palette.WINGS, Palette.ELECTRIC, Palette.BURN,
		Palette.GRAVITY, Palette.PRISM, Palette.SHUTTLE, Palette.STRIKE, Palette.BURST, Palette.SHARD]
	friendly.append_array(Palette.SPECTRUM)
	friendly.append_array(Palette.GEM_TIERS)
	for color in friendly:
		check(color.b > color.r, "friendly color %s is not cool" % color)


# --- Spawning ---

func test_spawn_kinds() -> void:
	var seen := {}
	for i in 4000:
		var t := fmod(float(i) * 0.37, Balance.TIME_LIMIT)
		var kind := Balance.pick_enemy_kind(t)
		seen[kind] = true
		check(Balance.ENEMY_KINDS.has(kind), "unknown kind %s" % kind)
	for kind in Balance.ENEMY_KINDS:
		check(seen.has(kind), "%s never spawns within a round" % kind)


func test_spawn_opening_is_triangles() -> void:
	for i in 500:
		check(Balance.pick_enemy_kind(0.0) == "tri", "something other than tri spawns at t=0")


func test_rings_skip_special_behaviors() -> void:
	for i in 3000:
		var kind := Balance.pick_enemy_kind(fmod(float(i) * 0.37, Balance.TIME_LIMIT), false)
		check(not Balance.ENEMY_KINDS[kind].has("behavior"), "ring spawned %s" % kind)


# Kind weights are consumed in order, so once they pass 1.0 the later kinds silently lose share.
func test_spawn_weights_leave_room_for_triangles() -> void:
	var tri := 0
	for i in 4000:
		if Balance.pick_enemy_kind(Balance.TIME_LIMIT) == "tri":
			tri += 1
	check(tri > 0, "kind weights sum to 1 or more by the end of a round")


# --- Ranking ---

func test_ranking_order_and_cap() -> void:
	ScoreStore.persist = false
	var store := ScoreStore.new()
	for value in [300, 100, 200]:
		store.record(value, false, 60.0)
	check(_scores(store) == [300, 200, 100], "ranking is not sorted best first: %s" % [_scores(store)])
	check(store.best == 300, "best does not follow the top record")
	for i in ScoreStore.MAX_RECORDS:
		store.record(1000 + i, true, 180.0)
	check(store.records.size() == ScoreStore.MAX_RECORDS, "ranking is not capped at %d" % ScoreStore.MAX_RECORDS)
	check(store.record(1, false, 10.0) == -1, "a score below the list should not rank")
	check(store.record(2000, true, 180.0) == 0, "a new best should rank first")


func test_ranking_tie_keeps_older_first() -> void:
	ScoreStore.persist = false
	var store := ScoreStore.new()
	store.record(500, false, 60.0)
	check(store.record(500, true, 180.0) == 1, "an equal score should rank below the existing one")


func test_ranking_saves_and_loads() -> void:
	var path := "user://test_save.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	ScoreStore.persist = true
	var store := ScoreStore.new()
	store.path = path
	store.record(4200, true, 180.0)
	store.record(1300, false, 95.5)
	var loaded := ScoreStore.new()
	loaded.path = path
	loaded.load_saved()
	ScoreStore.persist = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(_scores(loaded) == [4200, 1300], "saved ranking did not load back: %s" % [_scores(loaded)])
	check(loaded.best == 4200, "loaded best is wrong")
	check(bool(loaded.records[0]["cleared"]) and is_equal_approx(float(loaded.records[1]["time"]), 95.5),
		"record fields did not survive the round trip")


func test_ranking_migrates_legacy_best() -> void:
	var path := "user://test_legacy.cfg"
	var cfg := ConfigFile.new()
	cfg.set_value("score", "best", 777)
	cfg.save(path)
	ScoreStore.persist = true
	var store := ScoreStore.new()
	store.path = path
	store.load_saved()
	ScoreStore.persist = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(_scores(store) == [777], "a save with only a best score should become a single record")


func test_ranking_carries_over_the_testgame_save_once() -> void:
	var path := "user://test_carry.cfg"
	var legacy := ProjectSettings.globalize_path("user://test_carry_legacy.cfg")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var cfg := ConfigFile.new()
	cfg.set_value("score", "records", [{"score": 900, "date": "", "cleared": true, "time": 180.0}])
	cfg.save(legacy)
	ScoreStore.persist = true
	var store := ScoreStore.new()
	store.path = path
	store.legacy_path = legacy
	store.load_saved()
	check(_scores(store) == [900], "the old save should carry over when there is no new one, got %s" % [_scores(store)])
	check(FileAccess.file_exists(legacy), "the old save should be kept as a backup")
	store.record(1500, false, 60.0)
	var again := ScoreStore.new()
	again.path = path
	again.legacy_path = legacy
	again.load_saved()
	ScoreStore.persist = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(legacy)
	check(_scores(again) == [1500, 900], "an existing new save must not be overwritten by the old one, got %s" % [_scores(again)])


func test_windows_export_preset_ships_what_it_should() -> void:
	var cfg := ConfigFile.new()
	check(cfg.load("res://export_presets.cfg") == OK, "export_presets.cfg should exist")
	check(cfg.get_value("preset.0", "platform", "") == "Windows Desktop", "preset 0 should be the Windows export")
	var exclude := str(cfg.get_value("preset.0", "exclude_filter", ""))
	check(exclude.contains("tests/*") and exclude.contains("tools/*") and exclude.contains("docs/*") and exclude.contains("build/*"),
		"tests, tools, docs and build must stay out of the pck: %s" % exclude)
	var include := str(cfg.get_value("preset.0", "include_filter", ""))
	for font in load("res://scripts/licenses.gd").FONTS:
		check(str(font[1]).get_file().matchn(include.trim_prefix("assets/fonts/")),
			"the licenses screen reads %s, so the export must include it" % font[1])
	check(cfg.get_value("preset.0.options", "binary_format/embed_pck", false), "the game should ship as a single exe")


# The cached meshes stand in for draw_polyline and draw_colored_polygon, so they must be cut the same way
# (tests/visual/shape_compare.gd compares the pixels; this guards the structure without a window).
func test_shapes_are_cut_like_the_engine_lines() -> void:
	var square := Palette.regular_polygon(4, 10.0, 0.0)
	var closed := Shapes.build_line(Palette.closed(square), 2.0)
	var closed_arrays := closed.surface_get_arrays(0)
	check((closed_arrays[Mesh.ARRAY_VERTEX] as PackedVector2Array).size() == 4 * 4,
		"a closed line has four vertices per corner and no caps")
	check((closed_arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() == 4 * 18, "a closed line joins its last corner to the first")
	var open := Shapes.build_line(PackedVector2Array([Vector2.ZERO, Vector2(10, 0), Vector2(10, 10)]), 2.0)
	var open_arrays := open.surface_get_arrays(0)
	check((open_arrays[Mesh.ARRAY_VERTEX] as PackedVector2Array).size() == (3 + 2) * 4, "an open line gets a feathered cap at each end")
	check((open_arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() == 4 * 18, "an open line stops at its last point")
	# Widths follow the engine: thin lines are narrowed so their feather keeps them the same visual weight.
	check(is_equal_approx(Shapes.body_width(2.0), 1.0), "a 2 px line has a 1 px solid body")
	check(is_equal_approx(Shapes.body_width(8.0), 8.0 - 0.625), "a wide line gives up half a feather")
	# The outermost vertices of a 2 px line around a square sit one feather outside the solid edge.
	var reach := 0.0
	for v in closed_arrays[Mesh.ARRAY_VERTEX]:
		reach = maxf(reach, absf(v.x))
	check(reach > 10.0 and reach < 10.0 + 3.0, "the feather sits just outside the outline: %s" % reach)


func test_shapes_are_built_once_and_shared() -> void:
	var points := Palette.regular_polygon(6, 12.0, 0.0)
	var first := Shapes.fill(&"test_shared", points)
	check(first == Shapes.fill(&"test_shared", points), "the same key gives the same mesh back")
	check(Shapes.cached(&"test_missing") == null, "an unknown key is a miss")
	check(Shapes.arc(20.0, 0.0, 1.0, 8, 1.5) == Shapes.arc(20.0, 0.0, 1.0, 8, 1.5), "arcs are shared by their numbers")
	check(Shapes.arc(20.0, 0.0, 1.0, 8, 1.5) != Shapes.arc(21.0, 0.0, 1.0, 8, 1.5), "a different radius is a different arc")


# In a browser, a bus added while the game runs is silent (the whole game was, in the first browser build).
func test_sound_buses_are_in_the_bus_layout() -> void:
	var layout := load("res://default_bus_layout.tres") as AudioBusLayout
	check(layout != null, "default_bus_layout.tres should exist")
	var SoundSettingsScript := load("res://scripts/sound_settings.gd")
	for bus: String in [SoundSettingsScript.BGM_BUS, SoundSettingsScript.SFX_BUS]:
		var index := AudioServer.get_bus_index(bus)
		check(index > 0, "the %s bus should be loaded from the layout" % bus)
		if index > 0:
			check(AudioServer.get_bus_send(index) == &"Master", "%s should feed Master" % bus)


func test_web_export_preset_runs_without_threads() -> void:
	var cfg := ConfigFile.new()
	check(cfg.load("res://export_presets.cfg") == OK, "export_presets.cfg should exist")
	check(cfg.get_value("preset.1", "platform", "") == "Web", "preset 1 should be the Web export")
	check(cfg.get_value("preset.1", "name", "") == "Web", "tools/export/export_web.ps1 exports the preset named Web")
	# Threads need cross-origin isolation headers, which itch.io pages do not send by default.
	check(cfg.get_value("preset.1.options", "variant/thread_support", true) == false, "the browser build must not need threads")
	var exclude := str(cfg.get_value("preset.1", "exclude_filter", ""))
	check(exclude.contains("tests/*") and exclude.contains("tools/*") and exclude.contains("docs/*") and exclude.contains("dist/*"),
		"tests, tools, docs and dist must stay out of the browser pck: %s" % exclude)
	check(str(cfg.get_value("preset.1", "include_filter", "")) == str(cfg.get_value("preset.0", "include_filter", "")),
		"the licenses screen reads the same font licence files in the browser")


func test_portfolio_distribution_docs_are_present() -> void:
	for path in [
		"res://LICENSE",
		"res://docs/portfolio/guide.html",
		"res://docs/portfolio/pdf-filename.txt",
		"res://docs/distribution/LICENSE.txt",
		"res://docs/distribution/README.txt",
	]:
		check(FileAccess.file_exists(path), "%s should exist for the portfolio zip" % path)
	var mit := FileAccess.get_file_as_string("res://LICENSE")
	check(mit.contains("MIT License") and mit.contains("Shohei Yamashiro"),
		"root LICENSE should be the MIT text with the author name")
	var license := FileAccess.get_file_as_string("res://docs/distribution/LICENSE.txt")
	for needle in ["NEON GEOMETRY", "%APPDATA%\\NEON GEOMETRY", "THIRD-PARTY-NOTICES.txt", "MIT License", "SIL Open Font License", "再配布"]:
		check(license.contains(needle), "LICENSE.txt should mention %s" % needle)
	check(license.contains("作者オリジナル"), "LICENSE.txt should limit MIT to the author's original code")
	check(not license.contains("作者の事前の許諾なく"), "Japanese licence notes must not ban redistribution under MIT")
	var readme := FileAccess.get_file_as_string("res://docs/distribution/README.txt")
	for needle in ["NEON GEOMETRY.exe", "すべて展開", "終了", "MIT License", "OFL"]:
		check(readme.contains(needle), "README.txt should mention %s" % needle)
	var guide := FileAccess.get_file_as_string("res://docs/portfolio/guide.html")
	check(guide.contains("NEON GEOMETRY.exe") and guide.contains("削除するとき"),
		"the minimal guide should cover launch and deletion")
	check(guide.contains("MIT License") and guide.contains("SIL OFL"),
		"the guide should distinguish MIT code from OFL fonts")
	check(not guide.contains("デモアプリ"), "games must not label themselves as a demo app")
	var export_script := FileAccess.get_file_as_string("res://tools/export/export_windows.ps1")
	for needle in ['"LICENSE"', "docs\\distribution\\LICENSE.txt", "docs\\distribution\\README.txt", "pdf-filename.txt", "build-docs.ps1"]:
		check(export_script.contains(needle), "export_windows.ps1 should pack %s" % needle)
	check(export_script.contains("pdfBesideZip") and export_script.contains('Write-Host "PDF'),
		"export_windows.ps1 should also write the guide PDF beside the zip")
	var pdf_name := FileAccess.get_file_as_string("res://docs/portfolio/pdf-filename.txt").strip_edges()
	check(pdf_name.contains("ご紹介.pdf") and pdf_name.contains("NEON GEOMETRY"),
		"guide PDF filename should be Japanese with the English name: %s" % pdf_name)
	check(not pdf_name.begins_with("NEON"), "guide PDF filename should lead with the Japanese title, got %s" % pdf_name)


func _scores(store) -> Array:
	var result := []
	for record in store.records:
		result.append(int(record["score"]))
	return result


# --- Camera ---

func test_camera_trauma_caps_and_decays() -> void:
	var camera := CameraRig.new()
	root.add_child(camera)
	camera.add_trauma(0.7)
	camera.add_trauma(0.7)
	check(is_equal_approx(camera.trauma, 1.0), "trauma should cap at 1.0")
	for i in 120:
		camera.update_shake(1.0 / 60.0)
	check(camera.trauma == 0.0 and camera.offset == Vector2.ZERO, "shake should settle to zero")
	camera.free()


func test_kills_do_not_shake_the_screen() -> void:
	var game = _new_game()
	game.camera.trauma = 0.0
	for i in 30:
		game._on_enemy_died(game.player.global_position + Vector2(100, 0), 1, 10)
	check(game.camera.trauma == 0.0, "kills should not shake the screen")
	game._on_player_hurt(10)
	check(game.camera.trauma > 0.3, "a hit still shakes it")
	game.free()


func test_camera_leads_and_holds_when_stopped() -> void:
	var camera := CameraRig.new()
	var target := Node2D.new()
	root.add_child(camera)
	root.add_child(target)
	for i in 120:
		camera.follow(target, Vector2(200, 0), 200.0, 1.0 / 60.0)
	check(camera.look_offset.x > CameraRig.LOOK_AHEAD.x * 0.9, "camera should lead toward the direction of travel")
	var lead := camera.look_offset
	for i in 120:
		camera.follow(target, Vector2.ZERO, 200.0, 1.0 / 60.0)
	# Drifting back to centre on its own reads as the ship backing up.
	check(camera.look_offset.distance_to(lead) < 2.0, "camera should hold its lead while the player stands still")
	camera.free()
	target.free()


# --- Spawning (with a live game) ---

func _new_game():
	var game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	game._start_game()
	game.elapsed = 120.0
	return game


func test_spawner_caps_shooters() -> void:
	var game = _new_game()
	for i in Balance.SHOOTER_MAX + 3:
		game.spawner.spawn_enemy("shooter", Vector2(500, float(i) * 30.0))
	var shooters: int = game.get_tree().get_nodes_in_group("shooters").size()
	var pentas := 0
	for enemy in game.get_tree().get_nodes_in_group("enemies"):
		if enemy.kind == "penta":
			pentas += 1
	check(shooters == Balance.SHOOTER_MAX, "shooters should stop at %d, got %d" % [Balance.SHOOTER_MAX, shooters])
	check(pentas == 3, "extra shooters should become pentas, got %d" % pentas)
	game.free()


func test_spawner_caps_every_shooting_kind() -> void:
	var game = _new_game()
	var kinds := ["turret", "shooter", "battery"]
	for i in Balance.SHOOTER_MAX + 3:
		game.spawner.spawn_enemy(kinds[i % kinds.size()], Vector2(500, float(i) * 30.0))
	var shooters: int = game.get_tree().get_nodes_in_group("shooters").size()
	check(shooters == Balance.SHOOTER_MAX, "turrets and batteries should share the shooter cap, got %d" % shooters)
	game.free()


func test_enemy_kinds_have_light_and_heavy_variants() -> void:
	for group in [["dart", "dasher", "lancer"], ["turret", "shooter", "battery"]]:
		for i in range(1, group.size()):
			var lighter: Dictionary = Balance.ENEMY_KINDS[group[i - 1]]
			var heavier: Dictionary = Balance.ENEMY_KINDS[group[i]]
			check(float(heavier.hp) > float(lighter.hp), "%s should be tougher than %s" % [group[i], group[i - 1]])
			check(int(heavier.xp) > int(lighter.xp), "%s should be worth more than %s" % [group[i], group[i - 1]])


func test_sparse_edge_fills_the_emptiest_sector() -> void:
	var game = _new_game()
	var center: Vector2 = game.player.global_position
	for i in 20:
		var counts: Array[int] = [5, 5, 5, 0, 5, 5, 5, 5]
		var at: Vector2 = game.spawner.sparse_edge_position(counts)
		check(game.spawner.sector_of(at - center) == 3, "arrival should land in the empty sector, got %d" % game.spawner.sector_of(at - center))
		check(counts[3] == 1, "the chosen sector should count the arrival")
	game.free()


func test_leashed_enemies_return_where_the_horde_is_thin() -> void:
	var game = _new_game()
	var center: Vector2 = game.player.global_position
	for s in 7:
		game.spawner.spawn_enemy("tri", center + Vector2.from_angle((float(s) + 0.5) * TAU / 8.0) * 200.0)
	game.spawner.spawn_enemy("tri", center + Vector2(game.spawner.LEASH + 300.0, 0))
	var enemies: Array = game.get_tree().get_nodes_in_group("enemies")
	var straggler = enemies[enemies.size() - 1]
	game.spawner.leash_enemies()
	var offset: Vector2 = straggler.global_position - center
	check(offset.length() < game.spawner.LEASH, "the straggler should be pulled back within the leash")
	check(game.spawner.sector_of(offset) == 7, "the straggler should reappear in the only empty sector, got %d" % game.spawner.sector_of(offset))
	game.free()


func test_flankers_swing_wide_only_from_afar() -> void:
	var game = _new_game()
	game.player.velocity = Vector2.ZERO
	game.spawner.spawn_enemy("tri", Vector2(900, 0))
	var enemy = game.get_tree().get_nodes_in_group("enemies")[0]
	enemy._flank = Balance.FLANK_ANGLE
	var near: Vector2 = enemy.chase_direction(Vector2(Balance.FLANK_NEAR * 0.5, 0))
	var far: Vector2 = enemy.chase_direction(Vector2(Balance.FLANK_FAR * 2.0, 0))
	check(absf(near.angle()) < 0.01, "close enemies should head straight in, got %.2f" % near.angle())
	check(is_equal_approx(far.angle(), Balance.FLANK_ANGLE), "distant flankers should swing wide, got %.2f" % far.angle())
	game.free()


func test_heal_drops_are_capped_and_heal_on_pickup() -> void:
	var game = _new_game()
	for i in Balance.HEAL_MAX_ON_FIELD + 2:
		game.drop_heal(Vector2(400, float(i) * 50.0))
	var kits: Array = game.get_tree().get_nodes_in_group("heals")
	check(kits.size() == Balance.HEAL_MAX_ON_FIELD, "heal kits on the field should stop at %d, got %d" % [Balance.HEAL_MAX_ON_FIELD, kits.size()])
	game.player.hp = 10
	kits[0].global_position = game.player.global_position
	kits[0]._physics_process(0.016)
	check(game.heals_picked == 1, "walking over a kit should count as a pickup")
	check(game.player.hp == 10 + Balance.HEAL_PICKUP, "a kit should restore %d HP, got %d" % [Balance.HEAL_PICKUP, game.player.hp])
	game.player.hp = game.player.max_hp
	var before: int = game.score
	kits[1].global_position = game.player.global_position
	kits[1]._physics_process(0.016)
	check(game.score == before + Balance.HEAL_SCORE, "a kit at full HP should turn into %d points" % Balance.HEAL_SCORE)
	game.free()


func test_magnet_pulls_heal_kits() -> void:
	var game = _new_game()
	var at: Vector2 = game.player.global_position + Vector2(game.player.magnet_radius * 0.8, 0)
	game.drop_heal(at)
	var kit = game.get_tree().get_nodes_in_group("heals")[0]
	kit._physics_process(0.1)
	check(kit.global_position.x < at.x, "a kit inside the magnet radius should drift toward the player")
	game.free()


func test_heal_kits_stay_until_taken() -> void:
	var game = _new_game()
	game.drop_heal(Vector2(2000, 2000))
	var kit = game.get_tree().get_nodes_in_group("heals")[0]
	kit._physics_process(600.0)
	check(not kit.is_queued_for_deletion(), "an untouched kit should stay like a gem")
	game.free()


func test_spawner_respects_enemy_cap() -> void:
	var game = _new_game()
	for i in Balance.ENEMY_CAP + 20:
		game.spawner.spawn_enemy("tri", Vector2(600, float(i)))
	check(game._enemy_count() == Balance.ENEMY_CAP, "enemy count should stop at the cap, got %d" % game._enemy_count())
	game.free()


# --- New weapons (with a live game) ---

func _sturdy_enemy(game, at: Vector2):
	game.spawner.spawn_enemy("tri", at)
	var enemies: Array = game.get_tree().get_nodes_in_group("enemies")
	var enemy = enemies[enemies.size() - 1]
	enemy.hp = 100000
	return enemy


func test_chain_hits_up_to_its_target_count() -> void:
	var game = _new_game()
	var first = null
	for i in 9:
		var enemy = _sturdy_enemy(game, Vector2(200 + i * 100, 0))
		if i == 0:
			first = enemy
	game._separate_enemies()
	game._add_weapon("chain")
	var chain = game.weapons["chain"]
	var lv1: int = Balance.WEAPONS["chain"]["jumps"][0]
	check(chain.strike(first) == lv1, "Lv1 chain should hit %d enemies" % lv1)
	chain.level = Balance.MILESTONE_STAGE
	check(chain.max_targets() == int(chain.stat("jumps")) + Balance.CHAIN_MILESTONE_JUMPS, "milestone adds jumps")
	check(chain.strike(first) == 9, "milestone chain should reach all 9 enemies in range")
	game.free()


func test_chain_forks_from_every_enemy_it_strikes() -> void:
	var game = _new_game()
	var first = _sturdy_enemy(game, Vector2(200, 0))
	var up = _sturdy_enemy(game, Vector2(260, -90))
	var down = _sturdy_enemy(game, Vector2(260, 90))
	# Only reachable from `up` and from `down`: a single line could take just one of them.
	var far_up = _sturdy_enemy(game, Vector2(300, -220))
	var far_down = _sturdy_enemy(game, Vector2(300, 220))
	game._separate_enemies()
	game._add_weapon("chain")
	var chain = game.weapons["chain"]
	check(chain.strike(first) == 5, "the bolt should fork to both sides and go on from each")
	var base := int(chain.stat("damage"))
	check(first.hp == 100000 - base, "the first enemy takes the full damage")
	check(up.hp == down.hp and up.hp == 100000 - int(round(float(base) * Balance.CHAIN_FALLOFF)), "both forks of one generation hit equally")
	check(far_up.hp == far_down.hp and far_up.hp < 100000, "each fork carries on to the enemy beyond it")
	game.free()


func test_chain_stops_at_jump_range() -> void:
	var game = _new_game()
	var first = _sturdy_enemy(game, Vector2(200, 0))
	_sturdy_enemy(game, Vector2(200 + Balance.CHAIN_JUMP * 2.0, 0))
	game._separate_enemies()
	game._add_weapon("chain")
	check(game.weapons["chain"].strike(first) == 1, "an enemy beyond the jump range must not be reached")
	game.free()


func test_tesseract_blocks_enemies_and_shots() -> void:
	var game = _new_game()
	game._add_weapon("tesseract")
	var tesseract = game.weapons["tesseract"]
	tesseract._cd = 999.0
	game.player.facing = Vector2.RIGHT
	var origin: Vector2 = game.player.global_position
	var enemy = _sturdy_enemy(game, origin + Vector2(Balance.TESSERACT_RANGE * 0.5, 0))
	var start_hp: int = enemy.hp
	tesseract.launch()
	for i in int(Balance.TESSERACT_SLIDE_TIME * 60.0) + 1:
		game._separate_enemies()
		tesseract._physics_process(1.0 / 60.0)
	var at: Vector2 = tesseract.cubes[0]["pos"]
	check(not tesseract.is_sliding(tesseract.cubes[0]), "the cube should be at rest after its slide")
	check(at.distance_to(origin + Vector2(Balance.TESSERACT_RANGE, 0)) < 1.0, "the cube should rest at its full range")
	check(enemy.hp < start_hp, "a sliding cube should hurt the enemy it pushes")
	check(enemy.global_position.x > origin.x + Balance.TESSERACT_RANGE * 0.5 + 20.0, "the enemy should be shoved forward")
	var resting = _sturdy_enemy(game, at + Vector2(0, 5))
	var shot = load("res://scripts/enemy_shot.gd").new()
	game.world.add_child(shot)
	shot.global_position = at + Vector2(4, 0)
	var resting_hp: int = resting.hp
	game._separate_enemies()
	tesseract._physics_process(1.0 / 60.0)
	var gap: float = resting.global_position.distance_to(at)
	check(gap >= tesseract.radius() + resting.radius - 0.01, "a resting cube should still push enemies out, gap %.1f" % gap)
	check(resting.hp == resting_hp, "a resting cube should not hurt without the special")
	check(shot.is_queued_for_deletion(), "an enemy shot inside the cube should be cancelled")
	tesseract.cubes[0]["age"] = 999.0
	tesseract._physics_process(1.0 / 60.0)
	check(tesseract.cubes.is_empty(), "the cube should vanish after its life")
	game.free()


func test_tesseract_special_hurts_at_rest() -> void:
	var game = _new_game()
	game._add_weapon("tesseract")
	var tesseract = game.weapons["tesseract"]
	tesseract._cd = 999.0
	tesseract.level = Balance.SPECIAL_STAGE
	game.player.facing = Vector2.RIGHT
	tesseract.launch()
	check(tesseract.cubes.size() == 2, "the milestone should launch two cubes")
	var dirs: Array = [tesseract.cubes[0]["dir"], tesseract.cubes[1]["dir"]]
	check(absf((dirs[0] as Vector2).angle_to(dirs[1])) < PI / 2.0, "the two cubes should fan out at an acute angle")
	for cube in tesseract.cubes:
		cube["age"] = Balance.TESSERACT_SLIDE_TIME + 0.1
	tesseract._physics_process(1.0 / 60.0)
	var at: Vector2 = tesseract.cubes[0]["pos"]
	var enemy = _sturdy_enemy(game, at + Vector2(0, -5).rotated((tesseract.cubes[0]["dir"] as Vector2).angle()))
	var start_hp: int = enemy.hp
	game._separate_enemies()
	tesseract._physics_process(1.0 / 60.0)
	check(enemy.hp < start_hp, "with the special a resting cube should hurt enemies it touches")
	game.free()


func test_mine_detonates_and_caps() -> void:
	var game = _new_game()
	game._add_weapon("mine")
	var mine = game.weapons["mine"]
	mine._cd = 999.0
	var caps: Array = Balance.WEAPONS["mine"]["max"]
	for level in [1, Balance.MAX_STAGE]:
		mine.level = level
		mine.mines.clear()
		for i in 15:
			mine.place(Vector2(400 + i * 50, 300))
		check(mine.mines.size() == int(caps[level - 1]), "at Lv%d mines should cap at %d" % [level, caps[level - 1]])
	check(int(caps[Balance.MAX_STAGE - 1]) > int(caps[0]), "the mine cap should grow with level")
	mine.level = 1
	mine.mines.clear()
	mine.place(Vector2(300, 0))
	var enemy = _sturdy_enemy(game, Vector2(300, 0))
	var start_hp: int = enemy.hp
	game._separate_enemies()
	mine._physics_process(Balance.MINE_ARM_TIME + 0.01)
	check(mine.mines.is_empty(), "an armed mine touched by an enemy should detonate")
	check(enemy.hp < start_hp, "the blast should damage the enemy")
	game.free()


func test_mine_trigger_grows_with_area() -> void:
	var game = _new_game()
	game._add_weapon("mine")
	var mine = game.weapons["mine"]
	mine._cd = 999.0
	# The search counts the enemy's own radius, so stand it clear of that too.
	var gap := Balance.MINE_TRIGGER + 20.0
	mine.place(Vector2(300, 0))
	_sturdy_enemy(game, Vector2(300 + gap, 0))
	game._separate_enemies()
	mine._physics_process(Balance.MINE_ARM_TIME + 0.01)
	check(mine.mines.size() == 1, "an enemy just outside the trigger range should not set the mine off")
	game.passives["area"] = Balance.MAX_STAGE
	game._apply_stats()
	check(mine.trigger_radius() > Balance.MINE_TRIGGER, "the area passive should widen the trigger range")
	mine._physics_process(1.0 / 60.0)
	check(mine.mines.is_empty(), "with a wider trigger the same enemy should set the mine off")
	game.free()


func test_mine_milestone_sets_enemies_burning() -> void:
	var game = _new_game()
	game._add_weapon("mine")
	var mine = game.weapons["mine"]
	mine.level = Balance.MILESTONE_STAGE - 1
	var cold = _sturdy_enemy(game, Vector2(300, 0))
	var enemy = _sturdy_enemy(game, Vector2(600, 0))
	game._separate_enemies()
	mine.detonate(Vector2(300, 0))
	check(not cold.is_burning(), "before the milestone the blast should not set enemies alight")
	mine.level = Balance.MILESTONE_STAGE
	mine.detonate(Vector2(600, 0))
	check(enemy.is_burning(), "after the milestone the blast should set enemies alight")
	var hp_after_blast: int = enemy.hp
	for i in int(Balance.MINE_BURN_TIME * 60.0) + 10:
		enemy._physics_process(1.0 / 60.0)
	check(enemy.hp < hp_after_blast, "a burning enemy should keep taking damage")
	check(not enemy.is_burning(), "the fire should go out after its duration")
	game.free()


func test_mine_special_spreads_fire_on_death() -> void:
	var game = _new_game()
	var first = _sturdy_enemy(game, Vector2(300, 0))
	var near = _sturdy_enemy(game, Vector2(340, 0))
	first.apply_burn(1, Balance.MINE_BURN_TIME)
	first.take_damage(first.hp, Vector2.ZERO, 0.0)
	check(not near.is_burning(), "without the special the fire should not spread")
	var second = _sturdy_enemy(game, Vector2(600, 0))
	var neighbour = _sturdy_enemy(game, Vector2(640, 0))
	var far = _sturdy_enemy(game, Vector2(600 + Balance.MINE_SPREAD_RADIUS * 3.0, 0))
	second.apply_burn(1, Balance.MINE_BURN_TIME, Balance.MINE_SPREAD_RADIUS)
	second.take_damage(second.hp, Vector2.ZERO, 0.0)
	check(neighbour.is_burning(), "with the special a burning enemy's death should set its neighbour alight")
	check(not far.is_burning(), "the fire should not jump beyond the spread radius")
	game.free()


# Lines a label needs for text, from its own font, size and width (wrapping can only add a little, hence the margin).
func _translate(text: String) -> String:
	return str(TranslationServer.translate(text))


func _lines_needed(label: Label, text: String) -> int:
	var font := label.get_theme_font("font")
	var size := label.get_theme_font_size("font_size")
	var inner := label.size.x - label.get_theme_stylebox("normal").get_minimum_size().x
	var lines := 0
	for part in text.split("\n"):
		var width := font.get_string_size(part, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		lines += 1 if width <= inner else ceili(width / (inner * 0.95))
	return lines


func test_license_notices_are_complete_and_current() -> void:
	var Licenses = load("res://scripts/licenses.gd")
	var text: String = Licenses.notice_text()
	for needle in ["Godot Engine contributors", "M+ FONTS Project Authors", "Noto Project Authors", "FreeType", "License: Expat"]:
		check(text.contains(needle), "license notices should mention %s" % needle)
	check(FileAccess.get_file_as_string(Licenses.NOTICE_PATH) == text,
		"THIRD-PARTY-NOTICES.txt is stale; rerun tools/licenses/generate_notices.gd")


func test_licenses_screen_opens_from_title_and_closes() -> void:
	var game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	game.title_layer.licenses_requested.emit()
	check(game.licenses_layer.visible, "the title button should open the licenses screen")
	check(not game.title_deco.visible, "the title logo should hide behind the licenses screen")
	var body: RichTextLabel = game.licenses_layer.get_node("Root/Body")
	check(body.get_parsed_text().contains("Godot Engine"), "the licenses screen should list Godot Engine")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	game._unhandled_input(esc)
	check(not game.licenses_layer.visible, "Esc should close the licenses screen")
	check(game.title_deco.visible and game.phase == game.Phase.TITLE, "closing should return to the title screen")
	game.free()


func _collect_text_files(dir: String, out: Array[String]) -> void:
	for sub in DirAccess.get_directories_at(dir):
		_collect_text_files(dir.path_join(sub), out)
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() in ["gd", "tscn", "tres", "po"]:
			out.append(dir.path_join(file))


func test_bundled_font_covers_every_ui_character() -> void:
	var theme_font: Font = (load("res://scenes/ui/ui_theme.tres") as Theme).default_font
	var fonts: Array[Font] = [theme_font]
	fonts.append_array(theme_font.fallbacks)
	var files: Array[String] = []
	for dir in ["res://scripts", "res://scenes", "res://translations"]:
		_collect_text_files(dir, files)
	var missing := {}
	for path in files:
		var text := FileAccess.get_file_as_string(path)
		for i in text.length():
			var code := text.unicode_at(i)
			if code > 0x7F and not fonts.any(func(font: Font) -> bool: return font.has_char(code)):
				missing[String.chr(code)] = path
	check(missing.is_empty(), "the bundled font lacks glyphs: %s" % str(missing))


func test_level_up_texts_fit_their_cards() -> void:
	var layer = (load("res://scenes/ui/level_up.tscn") as PackedScene).instantiate()
	root.add_child(layer)
	var heading: Label = layer.get_node("Root/Choice0/Heading")
	var detail: Label = layer.get_node("Root/Choice0/Detail")
	check(detail.autowrap_mode != TextServer.AUTOWRAP_OFF, "level-up detail should wrap onto a second line")
	var LevelUp = load("res://scripts/ui/level_up.gd")
	for language in ["ja", "en"]:
		TranslationServer.set_locale(language)
		var t := _translate
		var headings: Array[String] = []
		var details: Array[String] = []
		for id in Balance.WEAPON_ORDER:
			var d: Dictionary = Balance.WEAPONS[id]
			headings.append_array(["%s   NEW" % t.call(d["name"]), t.call("◆ %s  強化：%s") % [t.call(d["name"]), t.call(d["milestone"])],
				t.call("★ %s  スペシャル：%s") % [t.call(d["name"]), t.call(d["special"])]])
			details.append_array([t.call(d["desc"]), t.call(d["milestone_desc"]), t.call(d["special_desc"])])
			for i in Balance.MAX_STAGE - 1:
				details.append(LevelUp.stats_detail(d, i, i + 1))
		for id in Balance.PASSIVE_ORDER:
			headings.append("%s   NEW" % t.call(Balance.PASSIVES[id]["name"]))
			for i in Balance.MAX_STAGE:
				details.append(LevelUp.stats_detail(Balance.PASSIVES[id], i, i + 1))
		for text in headings:
			check(_lines_needed(heading, text) == 1, "[%s] level-up heading must fit on one line: %s" % [language, text])
		for text in details:
			check(_lines_needed(detail, text) <= 2, "[%s] level-up detail must fit in two lines: %s" % [language, text])
	TranslationServer.set_locale("ja")
	layer.free()


func test_library_texts_fit_their_boxes() -> void:
	var layer = (load("res://scenes/ui/library.tscn") as PackedScene).instantiate()
	root.add_child(layer)
	var desc: Label = layer.get_node("Root/Detail/Desc")
	var body: VBoxContainer = layer.get_node("Root/Detail/Body")
	var milestone: Label = body.get_node("Notes/Milestone")
	# The two boxes share the body width side by side; the container sets this at runtime.
	milestone.size = Vector2((body.size.x - 10.0) * 0.5, milestone.size.y)
	for language in ["ja", "en"]:
		TranslationServer.set_locale(language)
		var t := _translate
		for id in Balance.WEAPON_ORDER:
			var d: Dictionary = Balance.WEAPONS[id]
			check(_lines_needed(desc, t.call(d["desc"])) <= 2, "[%s] library description must fit in two lines: %s" % [language, t.call(d["desc"])])
			for pair in [["Lv%d 強化：%s\n%s", d["milestone"], d["milestone_desc"]], ["Lv%d スペシャル：%s\n%s", d["special"], d["special_desc"]]]:
				var text: String = t.call(pair[0]) % [6, t.call(pair[1]), t.call(pair[2])]
				check(_lines_needed(milestone, text) <= 4, "[%s] library note must fit in four lines: %s" % [language, text])
	TranslationServer.set_locale("ja")
	layer.free()


func test_hud_groups_status_left_and_score_right_of_timer() -> void:
	var hud = (load("res://scenes/ui/hud.tscn") as PackedScene).instantiate()
	root.add_child(hud)
	var time_label: Label = hud.get_node("Root/TimeLabel")
	var time_center := time_label.position.x + time_label.size.x * 0.5
	check(is_equal_approx(time_center, 640.0), "the timer should sit at the centre of the screen")
	var status: Control = hud.get_node("Root/Status")
	check(status.position.x + status.BAR_RIGHT + status.BAR_SKEW <= hud.get_node("Root/WeaponIcons").position.x,
		"the status bars must not run into the weapon icons")
	var last_passive: Control = hud.get_node("Root/PassiveIcons").get_children().back()
	var passives_right: float = hud.get_node("Root/PassiveIcons").position.x + last_passive.position.x + last_passive.icon_size
	check(passives_right < time_label.position.x, "the passive icons must stay left of the timer")
	# The digits need air above the rule under the strip (T-20261206-003).
	var font := time_label.get_theme_font("font")
	var font_size := time_label.get_theme_font_size("font_size")
	# Digits sit on the baseline; Label centres the font's full line height in its box.
	var digits_bottom := time_label.position.y + (time_label.size.y - font.get_height(font_size)) * 0.5 + font.get_ascent(font_size)
	var rule: Control = hud.get_node("Root/Rule")
	check(rule.position.y - digits_bottom >= 6.0, "the timer must leave room above the rule (%.1f px)" % (rule.position.y - digits_bottom))
	# Smoke patches darken only behind the text: blurred edges, no outline.
	var smokes := hud.get_node("Root").get_children().filter(func(n: Node) -> bool: return n.name.begins_with("Smoke"))
	check(smokes.size() == 4, "one smoke patch behind each group: status, timer, score, kills")
	for smoke: Panel in smokes:
		var style := smoke.get_theme_stylebox("panel") as StyleBoxFlat
		check(style != null and style.shadow_size > 0 and style.get_border_width_min() == 0, "%s should be soft-edged with no outline" % smoke.name)
	for name in ["ScoreLabel", "KillsLabel"]:
		check(hud.get_node("Root/" + name).position.x > time_label.position.x + time_label.size.x, "%s should sit right of the timer" % name)
	hud.free()


func test_choices_respect_slot_limits() -> void:
	var game = _new_game()
	# The run starts with the blaster, so one weapon slot is already taken.
	for id: String in Balance.WEAPON_ORDER.slice(1, Balance.MAX_WEAPONS - 1):
		game._add_weapon(id)
	for id: String in Balance.PASSIVE_ORDER.slice(0, Balance.MAX_PASSIVES - 1):
		game.passives[id] = 1
	var offered := {}
	for i in 200:
		for choice: String in game._roll_choices():
			offered[choice] = true
	check(offered.has("weapon:" + Balance.WEAPON_ORDER[Balance.MAX_WEAPONS - 1]), "a free weapon slot should offer new weapons")
	check(offered.has("passive:" + Balance.PASSIVE_ORDER[Balance.MAX_PASSIVES - 1]), "a free passive slot should offer new passives")
	game._add_weapon(Balance.WEAPON_ORDER[Balance.MAX_WEAPONS - 1])
	game.passives[Balance.PASSIVE_ORDER[Balance.MAX_PASSIVES - 1]] = 1
	check(game.weapons.size() == Balance.MAX_WEAPONS and game.passives.size() == Balance.MAX_PASSIVES, "slots should now be full")
	for i in 200:
		for choice: String in game._roll_choices():
			var parts := choice.split(":")
			var owned: bool = game.weapons.has(parts[1]) if parts[0] == "weapon" else game.passives.has(parts[1])
			check(owned, "full slots must only offer owned items, got %s" % choice)
	game.free()


func test_drain_costs_hp_and_heals() -> void:
	var game = _new_game()
	game._add_weapon("drain")
	var drain = game.weapons["drain"]
	var p = game.player
	p.hp = 60
	var enemy = _sturdy_enemy(game, p.global_position + Vector2(120, 0))
	var start_hp: int = enemy.hp
	game._separate_enemies()
	drain._cd = 0.0
	drain._physics_process(1.0 / 60.0)
	check(drain.links.size() == 1, "drain should link to the nearest enemy")
	check(p.hp == 60 - Balance.DRAIN_COST, "linking should cost %d hp, hp %d" % [Balance.DRAIN_COST, p.hp])
	check(enemy.hp < start_hp, "the link should hurt right away")
	for i in int(Balance.DRAIN_TIME * 60.0):
		game._separate_enemies()
		drain._physics_process(1.0 / 60.0)
	check(drain.links.is_empty(), "the link should end after its time")
	var dealt: int = start_hp - enemy.hp
	var expected := int(float(dealt) * float(drain.stat("drain")))
	check(absi(p.hp - (60 - Balance.DRAIN_COST + expected)) <= 1, "drain should heal about %d of %d dealt, hp %d" % [expected, dealt, p.hp])
	check(expected > 0, "the test should drain enough to heal")
	game.free()


func test_drain_holds_fire_at_low_hp() -> void:
	var game = _new_game()
	game._add_weapon("drain")
	var drain = game.weapons["drain"]
	game.player.hp = Balance.DRAIN_MIN_HP
	_sturdy_enemy(game, game.player.global_position + Vector2(100, 0))
	game._separate_enemies()
	drain._cd = 0.0
	drain._physics_process(1.0 / 60.0)
	check(drain.links.is_empty(), "drain must not fire at or below the hp floor")
	check(game.player.hp == Balance.DRAIN_MIN_HP, "no hp should be spent")
	game.free()


func test_drain_milestone_chains_on_from_the_linked_enemy() -> void:
	var game = _new_game()
	game._add_weapon("drain")
	var drain = game.weapons["drain"]
	drain.level = Balance.MILESTONE_STAGE
	var p = game.player
	p.hp = 60
	var origin: Vector2 = p.global_position
	var first = _sturdy_enemy(game, origin + Vector2(200, 0))
	# Nearer to the ship than `onward` is, but farther from the first linked enemy.
	var other = _sturdy_enemy(game, origin + Vector2(-240, 0))
	var onward = _sturdy_enemy(game, origin + Vector2(420, 0))
	game._separate_enemies()
	drain._cd = 0.0
	drain._physics_process(1.0 / 60.0)
	check(drain.links.size() == 2, "the milestone should make two links")
	check(drain.links[0]["target"] == first, "the first link goes to the enemy nearest the ship")
	check(drain.links[1]["target"] == onward, "the second link goes on from the linked enemy, not from the ship")
	check(drain.link_origin(drain.links[1]).is_equal_approx(first.global_position), "the second link starts at the first linked enemy")
	check(onward.hp < 100000 and other.hp == 100000, "the chained enemy is drained too")
	first.alive = false
	check(drain.link_origin(drain.links[1]).is_equal_approx(origin), "with the first enemy gone the link falls back to the ship")
	game.free()


func test_hud_flashes_green_on_a_heal() -> void:
	var game = _new_game()
	var hud = game.hud_layer
	check(hud.heal_strength() == 0.0, "no flash to begin with")
	game.player.hp = game.player.max_hp - 10
	game._on_heal_collected(5)
	check(hud.heal_strength() > 0.0, "picking up a kit while hurt flashes the heal colour")
	check(hud.HEAL_FLASH.g > hud.HEAL_FLASH.r and hud.HEAL_FLASH.g > hud.HEAL_FLASH.b, "the heal flash is green")
	hud._process(hud.FLASH_TIME + 0.1)
	check(hud.heal_strength() == 0.0, "the flash fades out")
	game.player.hp = game.player.max_hp
	game._on_heal_collected(5)
	check(hud.heal_strength() > 0.0, "a kit taken at full HP (banked as points) flashes the same")
	check(hud.hurt_strength() == 0.0, "a heal is not shown as a hit")
	game.free()


func test_dodge_leaves_a_blue_streak_at_the_ship_and_no_screen_tint() -> void:
	var game = _new_game()
	game.player.velocity = Vector2(0, -200)
	game._on_player_dodged()
	var flash = null
	for node in game.world.get_children():
		if node.get_script() == load("res://scripts/dodge_flash.gd"):
			flash = node
	check(flash != null, "a dodge should leave its effect in the world")
	check(flash.global_position.is_equal_approx(game.player.global_position), "the effect sits where the ship dodged")
	check(flash.dir.is_equal_approx(Vector2.UP), "the streaks follow the ship's movement")
	check(flash.COLOR.b > flash.COLOR.r and flash.COLOR.b > flash.COLOR.g, "the effect is blue")
	check(game.hud_layer.hurt_strength() == 0.0 and game.hud_layer.heal_strength() == 0.0, "a dodge does not tint the screen")
	flash._physics_process(flash.LIFE + 0.1)
	check(flash.is_queued_for_deletion(), "the effect removes itself")
	game.free()


func test_drain_special_jumps_on_kill() -> void:
	var game = _new_game()
	game._add_weapon("drain")
	var drain = game.weapons["drain"]
	drain.level = Balance.SPECIAL_STAGE
	var p = game.player
	p.hp = 60
	var origin: Vector2 = p.global_position
	# The second enemy is out of linking range from the player but within jump range of the first.
	game.spawner.spawn_enemy("tri", origin + Vector2(200, 0))
	var weak = game.get_tree().get_nodes_in_group("enemies")[0]
	weak.hp = 1
	var next = _sturdy_enemy(game, origin + Vector2(330, 0))
	game._separate_enemies()
	drain._cd = 0.0
	drain._physics_process(1.0 / 60.0)
	check(not weak.alive, "the weak enemy should die on the first tick")
	check(drain.links.size() == 1 and drain.links[0]["target"] == next, "the link should jump to the nearby enemy")
	check(p.hp > 60 - Balance.DRAIN_COST, "a kill should heal, hp %d" % p.hp)
	game.free()


# --- Passives (with a live game) ---

func test_passives_reach_the_player() -> void:
	var game = _new_game()
	for id in Balance.PASSIVE_ORDER:
		game.passives[id] = Balance.MAX_STAGE
	game._apply_stats()
	var p = game.player
	check(is_equal_approx(p.magnet_radius, Balance.PASSIVES["magnet"]["magnet"][Balance.MAX_STAGE]), "magnet not applied")
	check(is_equal_approx(p.move_speed, Balance.PASSIVES["move"]["speed"][Balance.MAX_STAGE]), "move speed not applied")
	check(is_equal_approx(p.area_mult, Balance.PASSIVES["area"]["area"][Balance.MAX_STAGE]), "area_mult not applied")
	check(is_equal_approx(p.shard_ratio, Balance.PASSIVES["shard"]["ratio"][Balance.MAX_STAGE]), "shard_ratio not applied")
	check(is_equal_approx(p.xp_mult, Balance.PASSIVES["growth"]["xp"][Balance.MAX_STAGE]), "xp_mult not applied")
	check(is_equal_approx(p.armor, Balance.PASSIVES["armor"]["armor"][Balance.MAX_STAGE]), "armor not applied")
	check(is_equal_approx(p.regen, Balance.PASSIVES["regen"]["regen"][Balance.MAX_STAGE]), "regen not applied")
	check(p.max_hp == Balance.PASSIVES["max_hp"]["max_hp"][Balance.MAX_STAGE], "max_hp not applied")
	game.free()


func test_move_and_magnet_are_separate() -> void:
	var game = _new_game()
	game.passives["move"] = Balance.MAX_STAGE
	game._apply_stats()
	check(is_equal_approx(game.player.magnet_radius, Balance.BASE_MAGNET), "move speed alone must not widen the magnet")
	game.passives.erase("move")
	game.passives["magnet"] = Balance.MAX_STAGE
	game._apply_stats()
	check(is_equal_approx(game.player.move_speed, Balance.PASSIVES["move"]["speed"][0]), "magnet alone must not speed the player up")
	game.free()


func test_max_hp_heals_by_the_increase() -> void:
	var game = _new_game()
	game.player.hp = 60
	game.passives["max_hp"] = 1
	game._apply_stats()
	var gain: int = Balance.PASSIVES["max_hp"]["max_hp"][1] - Balance.PLAYER_MAX_HP
	check(game.player.hp == 60 + gain, "hp should rise by the max_hp gain, got %d" % game.player.hp)
	game._apply_stats()
	check(game.player.hp == 60 + gain, "re-applying the same stage must not heal again")
	game.free()


func test_armor_reduces_damage_but_not_below_one() -> void:
	var game = _new_game()
	var p = game.player
	p.armor = 0.3
	p.hp = 100
	p.take_hit(10)
	check(p.hp == 93, "armor 0.3 should turn 10 damage into 7, hp=%d" % p.hp)
	p._hurt_cd = 0.0
	p.take_hit(1)
	check(p.hp == 92, "a hit always deals at least 1, hp=%d" % p.hp)
	game.free()


func test_regen_banks_fractions() -> void:
	var game = _new_game()
	var p = game.player
	p.regen = 0.5 / float(p.max_hp)
	p.hp = 50
	for i in 60:
		p._regenerate(1.0 / 60.0)
	check(p.hp == 50, "0.5 HP/s should not heal a whole point in 1 s, hp=%d" % p.hp)
	for i in 66:
		p._regenerate(1.0 / 60.0)
	check(p.hp == 51, "0.5 HP/s should heal 1 point in about 2 s, hp=%d" % p.hp)
	p.hp = p.max_hp
	p._regenerate(10.0)
	check(p.hp == p.max_hp, "regen must not exceed max hp")
	p.max_hp *= 2
	p.hp = 50
	p._regen_carry = 0.0
	for i in 60:
		p._regenerate(1.0 / 60.0)
	check(p.hp == 51, "regen is a share of max hp, so doubling max hp should double it, hp=%d" % p.hp)
	game.free()


func test_growth_banks_fractional_xp() -> void:
	var game = _new_game()
	game.xp_to_next = 1000
	game.player.xp_mult = 1.5
	game._on_gem_collected(1)
	check(game.xp == 1, "1 xp at x1.5 gives 1 now, got %d" % game.xp)
	game._on_gem_collected(1)
	check(game.xp == 3, "the banked half should pay out on the next gem, got %d" % game.xp)
	game.free()


func test_heavy_enemies_resist_knockback() -> void:
	var game = _new_game()
	game.spawner.spawn_enemy("tri", Vector2(300, 0))
	game.spawner.spawn_enemy("hepta", Vector2(300, 300))
	var enemies: Array = game.get_tree().get_nodes_in_group("enemies")
	for enemy in enemies:
		enemy.hp = 1000
		var before: Vector2 = enemy.global_position
		enemy.take_damage(1, Vector2.RIGHT, 10.0)
		var expected: float = 10.0 * float(Balance.ENEMY_KINDS[enemy.kind].get("knock", 1.0))
		check(is_equal_approx(enemy.global_position.x - before.x, expected), "%s should be pushed %.1f, got %.2f" % [enemy.kind, expected, enemy.global_position.x - before.x])
	game.free()


# --- Shard passive ---

func test_shards_hit_the_nearest_few_and_do_not_chain() -> void:
	var game = _new_game()
	game.player.shard_ratio = 0.5
	var victim = _sturdy_enemy(game, Vector2(400, 0))
	victim.max_hp = 40
	victim.hp = 1
	var near: Array = []
	for i in Balance.SHARD_COUNT + 1:
		near.append(_sturdy_enemy(game, Vector2(400 + 20 * (i + 1), 0)))
	var far = _sturdy_enemy(game, Vector2(400 + Balance.SHARD_RADIUS * 2.0, 0))
	game._separate_enemies()
	victim.take_damage(5, Vector2.RIGHT)
	for i in Balance.SHARD_COUNT:
		check(near[i].hp == 100000 - 20, "the %d nearest should take half the victim's max HP, took %d" % [Balance.SHARD_COUNT, 100000 - near[i].hp])
	check(near[Balance.SHARD_COUNT].hp == 100000, "shards reach only the nearest %d" % Balance.SHARD_COUNT)
	check(far.hp == 100000, "an enemy out of shard range is untouched")
	# A shard kill must not shatter in turn.
	var second = near[0]
	var third = near[1]
	second.max_hp = 1000
	second.hp = 1
	var before: int = third.hp
	second._shard_hit = true
	second.take_damage(5, Vector2.RIGHT)
	check(third.hp == before, "an enemy finished by a shard should not throw shards")
	game.free()


func test_no_shards_without_the_passive() -> void:
	var game = _new_game()
	var victim = _sturdy_enemy(game, Vector2(400, 0))
	var other = _sturdy_enemy(game, Vector2(430, 0))
	game._separate_enemies()
	victim.hp = 1
	victim.take_damage(5, Vector2.RIGHT)
	check(other.hp == 100000, "no shards before the passive is taken")
	game.free()


# --- Weapons added in v1.1.0 ---

func test_gravity_pulls_grinds_and_collapses() -> void:
	var game = _new_game()
	var enemy = _sturdy_enemy(game, Vector2(300, 0))
	var heavy = _sturdy_enemy(game, Vector2(300, 60))
	heavy.knock_scale = 0.3
	game._separate_enemies()
	game._add_weapon("gravity")
	var gravity = game.weapons["gravity"]
	gravity._cd = 100.0
	gravity.open_well(Vector2(380, 0))
	var before: float = enemy.global_position.distance_to(Vector2(380, 0))
	var heavy_before: float = heavy.global_position.distance_to(Vector2(380, 0))
	gravity._physics_process(0.1)
	var pulled: float = before - enemy.global_position.distance_to(Vector2(380, 0))
	var heavy_pulled: float = heavy_before - heavy.global_position.distance_to(Vector2(380, 0))
	check(pulled > 5.0, "an enemy near the well should be dragged toward it, moved %.2f" % pulled)
	check(heavy_pulled < pulled * 0.5, "a heavy enemy should resist the pull")
	game._separate_enemies()
	var hp: int = enemy.hp
	gravity._physics_process(Balance.GRAVITY_TICK)
	check(enemy.hp == hp - int(gravity.stat("damage")), "the well should grind on each tick")
	gravity.level = Balance.MILESTONE_STAGE
	hp = enemy.hp
	gravity.wells[0]["age"] = Balance.GRAVITY_LIFE
	gravity.wells[0]["tick"] = 100.0
	gravity._physics_process(0.01)
	check(gravity.wells.is_empty(), "the well should close at the end of its life")
	check(hp - enemy.hp == int(round(float(gravity.stat("damage")) * Balance.GRAVITY_COLLAPSE_RATIO)), "the milestone well should collapse with a blast")
	game.free()


func test_gravity_special_swallows_shots() -> void:
	var game = _new_game()
	_sturdy_enemy(game, Vector2(300, 0))
	game._separate_enemies()
	game._add_weapon("gravity")
	var gravity = game.weapons["gravity"]
	gravity.level = Balance.SPECIAL_STAGE
	gravity._cd = 100.0
	var shot = load("res://scripts/enemy_shot.gd").new()
	game.world.add_child(shot)
	shot.global_position = Vector2(310, 0)
	gravity.open_well(Vector2(300, 0))
	check(is_equal_approx(float(gravity.wells[0]["radius"]), Balance.GRAVITY_SPECIAL_RADIUS), "the special well uses its own radius")
	gravity._physics_process(0.016)
	check(shot.is_queued_for_deletion(), "the special well should swallow enemy shots")
	game.free()


func test_shuttle_hits_on_the_way_out_and_back() -> void:
	var game = _new_game()
	var enemy = _sturdy_enemy(game, Vector2(150, 0))
	game._separate_enemies()
	game._add_weapon("shuttle")
	var shuttle = game.weapons["shuttle"]
	shuttle._cd = 0.0
	var docked := false
	for i in 240:
		game._separate_enemies()
		shuttle._physics_process(1.0 / 60.0)
		if i > 5 and not shuttle.barrels[0]["flying"]:
			docked = true
			break
	check(docked, "the shuttle should come home")
	check(enemy.hp == 100000 - 2 * int(shuttle.stat("damage")), "an enemy on the line is hit once each way, lost %d" % (100000 - enemy.hp))
	shuttle.level = Balance.MILESTONE_STAGE
	shuttle._cd = 0.0
	shuttle._physics_process(1.0 / 60.0)
	check(shuttle.barrels.size() == 2 and shuttle.barrels[1]["flying"], "the milestone adds a second barrel")
	check((shuttle.barrels[0]["dir"] as Vector2).dot(shuttle.barrels[1]["dir"]) < -0.99, "the second shuttle flies the opposite way")
	game.free()


func test_shuttle_special_fires_again_on_docking() -> void:
	var game = _new_game()
	_sturdy_enemy(game, Vector2(150, 0))
	game._separate_enemies()
	game._add_weapon("shuttle")
	var shuttle = game.weapons["shuttle"]
	shuttle.level = Balance.SPECIAL_STAGE
	shuttle._cd = 0.0
	shuttle._physics_process(1.0 / 60.0)
	shuttle._cd = 100.0
	shuttle._dock(0, shuttle.barrels[0])
	check(shuttle.barrels[0]["flying"], "the special should launch again the moment it docks")
	check(is_equal_approx(shuttle.shot_size(), Balance.SHUTTLE_SPECIAL_SIZE), "the special shuttle is larger")
	# A barrel left at home while the other is out must not stay there (it used to wait for a volley that never came).
	shuttle.barrels[1]["flying"] = false
	shuttle._physics_process(1.0 / 60.0)
	check(shuttle.barrels[0]["flying"] and shuttle.barrels[1]["flying"], "with the special an idle barrel fires by itself")
	game.free()


func test_strike_marks_the_densest_group_then_lands() -> void:
	var game = _new_game()
	var lone = _sturdy_enemy(game, Vector2(-300, 0))
	var group: Array = []
	for i in 4:
		group.append(_sturdy_enemy(game, Vector2(300 + 15 * i, 0)))
	game._separate_enemies()
	game._add_weapon("strike")
	var strike = game.weapons["strike"]
	var spots: Array = strike.pick_spots()
	check(spots.size() == 1 and (spots[0] as Vector2).x > 0.0, "Lv1 should mark only the densest group")
	strike._cd = 0.0
	strike._physics_process(0.01)
	check(strike.marks.size() == 1 and group[0].hp == 100000, "the mark should not hurt before it lands")
	strike._physics_process(Balance.STRIKE_DELAY)
	check(group[0].hp == 100000 - int(strike.stat("damage")), "the strike should land after the delay")
	check(lone.hp == 100000, "an enemy outside the circle is untouched")
	strike.level = Balance.MILESTONE_STAGE
	game._separate_enemies()
	check(strike.pick_spots().size() == 2, "the milestone should also mark the second group")
	game.free()


func test_prism_burns_the_toughest_and_ramps_up() -> void:
	var game = _new_game()
	var weak = _sturdy_enemy(game, Vector2(100, 0))
	var tough = _sturdy_enemy(game, Vector2(300, 0))
	weak.hp = 500
	game._separate_enemies()
	game._add_weapon("prism")
	var prism = game.weapons["prism"]
	prism._physics_process(0.01)
	check(prism.beams[0]["target"] == tough, "the beam should pick the enemy with the most HP, not the nearest")
	check(tough.hp == 100000, "the beam does not burn before it has reached the target")
	_prism_reach(prism)
	check(tough.hp == 100000 - int(prism.stat("damage")), "the first tick does base damage")
	check(is_equal_approx(prism.ramp_of(Balance.PRISM_RAMP_TIME), float(prism.stat("ramp"))), "a held beam reaches the level's ramp")
	prism.beams[0]["held"] = Balance.PRISM_RAMP_TIME
	prism.beams[0]["tick"] = 0.0
	var hp: int = tough.hp
	prism._physics_process(0.01)
	check(hp - tough.hp == int(round(float(prism.stat("damage")) * float(prism.stat("ramp")))), "a held beam burns harder")
	prism.level = Balance.MILESTONE_STAGE
	prism._physics_process(0.01)
	check(prism.beams.size() == 2 and prism.beams[1]["target"] == weak, "the milestone's second beam takes the next toughest")
	game.free()


# Steps the prism until every beam with a target touches it.
func _prism_reach(prism) -> void:
	for step in 200:
		var all_there := true
		for beam in prism.beams:
			if beam["target"] != null and not (beam["tip"] as Vector2).is_equal_approx(beam["end"]):
				all_there = false
		if all_there and prism.beams.size() == prism.beam_count():
			return
		prism._physics_process(0.01)


func test_prism_special_scatters_on_a_kill() -> void:
	var game = _new_game()
	var target = _sturdy_enemy(game, Vector2(300, 0))
	var near = _sturdy_enemy(game, Vector2(330, 0))
	near.hp = 5000
	game._separate_enemies()
	game._add_weapon("prism")
	var prism = game.weapons["prism"]
	prism.level = Balance.SPECIAL_STAGE
	_prism_reach(prism)
	check(prism.beams[0]["target"] == target, "the first beam is on the toughest")
	target.hp = 1
	prism.beams[0]["tick"] = 0.0
	prism.beams[1]["tick"] = 100.0
	var hp: int = near.hp
	prism._physics_process(0.01)
	check(not is_instance_valid(target) or not target.alive, "the beam should finish its target")
	check(near.hp < hp, "the special should scatter light onto enemies nearby")
	game.free()


func test_burst_charges_on_the_move_and_fires_on_a_stop() -> void:
	var game = _new_game()
	var ahead = _sturdy_enemy(game, Vector2(200, 0))
	var behind = _sturdy_enemy(game, Vector2(-200, 0))
	_sturdy_enemy(game, Vector2(220, 20))
	game._separate_enemies()
	game._add_weapon("burst")
	var burst = game.weapons["burst"]
	burst._physics_process(0.5)
	check(burst.charge == 0.0, "standing still should not charge")
	game.player.velocity = Vector2(100, 0)
	burst._physics_process(float(burst.stat("interval")) * 0.5)
	check(is_equal_approx(burst.charge, 0.5), "half the charge time on the move should give half a charge, got %.2f" % burst.charge)
	check(ahead.hp == 100000, "it must not fire while the ship keeps moving below a full charge")
	game.player.velocity = Vector2.ZERO
	burst._physics_process(Balance.BURST_STOP_TIME * 0.5)
	check(ahead.hp == 100000, "a brief gap between key presses must not release the charge")
	burst._physics_process(Balance.BURST_STOP_TIME)
	check(ahead.hp == 100000, "the spray needs a moment to reach an enemy this far out")
	burst._physics_process(Balance.BURST_TRAVEL)
	check(ahead.hp == 100000 - int(round(float(burst.stat("damage")) * 0.5)), "stopping should release the charge at its current power, lost %d" % (100000 - ahead.hp))
	check(behind.hp == 100000, "the fan points at the thicker crowd, not at the lone enemy behind")
	check(burst.charge == 0.0, "firing spends the charge")
	game.free()


func test_burst_fires_by_itself_when_held_full() -> void:
	var game = _new_game()
	var enemy = _sturdy_enemy(game, Vector2(200, 0))
	game._separate_enemies()
	game._add_weapon("burst")
	var burst = game.weapons["burst"]
	game.player.velocity = Vector2(0, 100)
	burst._physics_process(float(burst.stat("interval")))
	check(is_equal_approx(burst.charge, 1.0) and enemy.hp == 100000, "a full charge is held at first")
	burst._physics_process(Balance.BURST_AUTO)
	check(enemy.hp == 100000 - int(burst.stat("damage")), "a full charge held too long should fire by itself")
	burst.level = Balance.SPECIAL_STAGE
	check(is_equal_approx(burst.max_charge(), Balance.BURST_OVERCHARGE), "the special charges past full")
	game.free()


func test_area_scales_weapon_reach() -> void:
	var game = _new_game()
	game._add_weapon("nova")
	game._add_weapon("laser")
	game.player.area_mult = 1.5
	var nova = game.weapons["nova"]
	nova._emit_wave()
	var wave: Dictionary = nova._waves[nova._waves.size() - 1]
	check(is_equal_approx(float(wave["radius"]), float(nova.stat("radius")) * 1.5), "nova radius should scale with area")
	var laser = game.weapons["laser"]
	check(is_equal_approx(laser.area_of(laser.stat("width")), float(laser.stat("width")) * 1.5), "laser width should scale with area")
	game.free()


func test_spawner_edges_are_off_screen() -> void:
	var game = _new_game()
	var view: Rect2 = game.camera.view_rect()
	for i in 200:
		var at: Vector2 = game.spawner.edge_spawn_position()
		check(not view.has_point(at), "edge spawn %s landed on screen" % at)
		var ahead: Vector2 = game.spawner.edge_position_toward(Vector2.from_angle(float(i)) * 100.0)
		check(not view.grow(-1.0).has_point(ahead), "leash position %s landed on screen" % ahead)
	game.free()


# --- Gems ---

func test_gem_merge_sums_value_and_tier() -> void:
	var a = GemScript.new()
	var b = GemScript.new()
	a.value = 1
	b.value = 2
	root.add_child(a)
	root.add_child(b)
	a.global_position = Vector2.ZERO
	b.global_position = Vector2(30, 0)
	a.absorb(b)
	check(a.value == 3, "merged value should be 3, got %d" % a.value)
	check(a.tier == 1, "value 3 should be tier 1, got %d" % a.tier)
	check(a.global_position.is_equal_approx(Vector2(20, 0)), "merged position should be value-weighted, got %s" % a.global_position)
	check(b.is_queued_for_deletion(), "absorbed gem should be freed")
	a.free()


func test_gem_tiers_are_ascending() -> void:
	check(Balance.GEM_TIERS.size() == GemScript.LOOKS.size(), "GEM_TIERS and LOOKS sizes differ")
	check(Balance.GEM_TIERS.size() == Palette.GEM_TIERS.size(), "GEM_TIERS and palette sizes differ")
	for i in range(1, Balance.GEM_TIERS.size()):
		check(Balance.GEM_TIERS[i] > Balance.GEM_TIERS[i - 1], "GEM_TIERS not ascending at %d" % i)


# --- Audio ---

# noise() runs at the sample rate, where the phase lands on the same spot every time; it once held a
# single value and so was silent after any filter.
func test_synth_noise_changes_every_sample() -> void:
	var buf: PackedFloat32Array = Synth.new(44100, 1).noise(0.1, {"attack": 0.0, "release": 0.0})
	var held := 0
	for i in range(1, buf.size()):
		if buf[i] == buf[i - 1]:
			held += 1
	check(held < 5, "noise() should draw a new value every sample (%d of %d repeated)" % [held, buf.size()])


func test_audio_files_are_imported() -> void:
	for sound: String in AudioScript.SOUNDS:
		var stream := load(AudioScript.SFX_DIR + sound + ".wav") as AudioStreamWAV
		check(stream != null, "sfx %s is missing (run tools/audio/generate_audio.gd)" % sound)
		if stream != null:
			check(stream.loop_mode == AudioStreamWAV.LOOP_DISABLED, "sfx %s should not loop" % sound)
		check(AudioScript.SOUNDS[sound].size() == 4, "SOUNDS.%s needs [db, gap, voices, jitter]" % sound)
	for sound: String in AudioScript.LOOPS:
		var stream := load(AudioScript.SFX_DIR + sound + ".wav") as AudioStreamWAV
		check(stream != null, "loop %s is missing" % sound)
		if stream != null:
			check(stream.loop_mode != AudioStreamWAV.LOOP_DISABLED, "loop %s should loop" % sound)
	for track: String in AudioScript.MUSIC:
		var stream := load(AudioScript.BGM_DIR + track + ".wav") as AudioStreamWAV
		check(stream != null, "bgm %s is missing" % track)
		if stream != null:
			check(stream.loop_mode != AudioStreamWAV.LOOP_DISABLED, "bgm %s should loop" % track)


func test_audio_throttles_repeats() -> void:
	var audio = AudioScript.new()
	root.add_child(audio)
	audio.play("kill")
	audio.play("kill")
	check(audio._last.has("kill"), "kill should have played")
	check(audio._voices.get("kill", []).size() <= 1, "a repeat inside min_gap should be dropped")
	audio._gem_last = audio._now()
	audio._gem_combo = AudioScript.GEM_COMBO_STEPS
	audio.gem()
	check(audio._gem_combo == AudioScript.GEM_COMBO_STEPS, "gem combo should cap at %d" % AudioScript.GEM_COMBO_STEPS)
	audio._gem_last -= AudioScript.GEM_COMBO_GAP + 0.1
	audio.gem()
	check(audio._gem_combo == 0, "gem combo should reset after a gap")
	audio.free()
	AudioScript.sfx("kill")
	check(AudioScript._current == null, "sfx should be a no-op once the Audio node is gone")


func test_audio_loop_fades_when_released() -> void:
	var audio = AudioScript.new()
	root.add_child(audio)
	audio.hold_loop("wings_hum", 0.6)
	audio._process(1.0)
	check(is_equal_approx(audio.loop_level("wings_hum"), 0.6), "held loop should reach its level, got %.2f" % audio.loop_level("wings_hum"))
	audio._loops["wings_hum"]["seen"] -= AudioScript.LOOP_HOLD + 0.1
	audio._process(1.0)
	check(audio.loop_level("wings_hum") == 0.0, "a loop nobody holds should fade out")
	audio.hold_loop("nope", 1.0)
	check(not audio._loops.has("nope"), "unknown loops are ignored")
	audio.free()


func test_audio_music_switching() -> void:
	var audio = AudioScript.new()
	root.add_child(audio)
	audio.play_music("title")
	check(audio.music_track() == "title", "title music should be playing")
	audio.play_music("nope")
	check(audio.music_track() == "title", "unknown tracks are ignored")
	audio.stop_music()
	check(audio.music_track() == "", "stop_music should clear the track")
	audio.free()


func test_audio_releases_players_on_exit() -> void:
	var audio = AudioScript.new()
	root.add_child(audio)
	audio.hold_loop("wings_hum", 1.0)
	audio.play_music("game")
	root.remove_child(audio)
	check(AudioScript._current == null, "the static hook should let go once the node leaves the tree")
	for player in audio.find_children("*", "AudioStreamPlayer", false, false):
		check(not player.playing, "%s should be stopped on exit" % player.name)
	audio.free()


func test_synth_writes_looping_wav() -> void:
	var a := Synth.new(8000, 3)
	var b := Synth.new(8000, 3)
	var buf := a.tone(Synth.Wave.NOISE, 0.05, 2000.0)
	check(buf == b.tone(Synth.Wave.NOISE, 0.05, 2000.0), "same seed should synthesize the same samples")
	check(buf.size() == 400, "0.05s at 8kHz should be 400 samples, got %d" % buf.size())
	var path := OS.get_user_data_dir().path_join("synth_test.wav")
	check(Synth.save_wav(path, buf, 8000, true) == OK, "save_wav failed")
	var stream := AudioStreamWAV.load_from_file(path)
	check(stream != null, "written wav should load")
	if stream != null:
		check(stream.mix_rate == 8000, "mix rate should be 8000, got %d" % stream.mix_rate)
		check(stream.loop_mode != AudioStreamWAV.LOOP_DISABLED, "smpl chunk should mark the wav as looping")
		check(stream.loop_end == buf.size() - 1 or stream.loop_end == buf.size(), "loop should span the buffer, got end %d" % stream.loop_end)
	DirAccess.remove_absolute(path)


func test_fx_particles_expire_and_recycle() -> void:
	var fx = FxScript.new()
	root.add_child(fx)
	fx.shatter(Vector2.ZERO, Color.RED)
	var spawned: int = fx.live_count()
	check(spawned == 31, "a strength-1 shatter should emit 31 particles, got %d" % spawned)
	fx._physics_process(0.5)
	check(fx.live_count() > 0 and fx.live_count() < spawned, "short-lived sparks should be gone after 0.5s")
	fx._physics_process(1.0)
	check(fx.live_count() == 0, "every particle should expire within 1.5s, %d left" % fx.live_count())
	for i in FxScript.MAX_PARTICLES + 10:
		fx.burst(Vector2.ZERO, Color.WHITE, 1, 10.0)
	check(fx.live_count() == FxScript.MAX_PARTICLES, "overflow should recycle the oldest slots, got %d live" % fx.live_count())
	fx.free()


func test_enemy_body_redraws_only_when_its_look_changes() -> void:
	var game = _new_game()
	game.spawner.spawn_enemy("tri", Vector2(300, 0))
	var enemy = game.get_tree().get_nodes_in_group("enemies")[0]
	enemy._age = 1.0
	check(not enemy.needs_redraw(), "a settled chasing enemy keeps its cached drawing")
	enemy.apply_slow(0.5, 1.0)
	enemy.apply_burn(0, 1.0)
	check(not enemy.needs_redraw(), "slow and burn shouldn't force a body redraw every frame")
	check(enemy._look() != enemy._drawn_look, "starting a slow should change the look")
	enemy._physics_process(0.016)
	check(enemy._flames != null and enemy._flames.visible, "burning should show the flames child")
	enemy._burn_time = 0.0
	enemy._physics_process(0.016)
	check(not enemy._flames.visible, "flames should hide once the burn ends")
	game.free()


# --- Touch controls (T-20261209-003: slide a finger from wherever it lands) ---
func test_touch_steer() -> void:
	var steer := TouchSteer.new()
	check(steer.direction() == Vector2.ZERO, "no finger, no movement")
	check(steer.press(0, Vector2(20, 700)), "a finger anywhere steers (left hand)")
	steer.release(0)
	check(steer.press(1, Vector2(1200, 600)), "a finger anywhere steers (right hand)")
	check(steer.direction() == Vector2.ZERO, "landing alone does not move the ship")
	check(not steer.press(2, Vector2(100, 100)), "a second finger does not take over")
	steer.drag(1, Vector2(1200 - TouchSteer.RADIUS, 600))
	check(steer.direction().is_equal_approx(Vector2.LEFT), "sliding left moves left, wherever the finger is")
	steer.drag(2, Vector2(100, 100))
	check(steer.direction().is_equal_approx(Vector2.LEFT), "the second finger's drag is ignored")
	steer.drag(1, Vector2(1200 - TouchSteer.RADIUS * 4.0, 600))
	check(steer.base.is_equal_approx(Vector2(1200 - TouchSteer.RADIUS * 3.0, 600)), "the centre follows a long slide")
	steer.drag(1, steer.base + Vector2(0, -TouchSteer.RADIUS * 0.5))
	var half := steer.direction()
	check(half.y < 0.0 and half.length() > 0.3 and half.length() < 0.7, "a short slide moves slowly")
	steer.release(1)
	check(not steer.is_active() and steer.direction() == Vector2.ZERO, "lifting the finger stops")


func test_player_keys_win_over_touch() -> void:
	var player: Node2D = PlayerScript.new()
	player.touch_dir = Vector2(3, 0)
	check(player._input_dir().is_equal_approx(Vector2.RIGHT), "touch strength is capped at 1")
	player.touch_dir = Vector2(0.4, 0)
	check(player._input_dir().is_equal_approx(Vector2(0.4, 0)), "a light touch moves slowly")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_UP
	key.pressed = true
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	check(player._input_dir().is_equal_approx(Vector2.UP), "a held key wins over touch")
	key.pressed = false
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	check(player._input_dir().is_equal_approx(Vector2(0.4, 0)), "touch steers again once the key is up")
	player.free()


# --- Enemy status effects and lookups (review fixes, T-20261210-004) ---

const DT := 1.0 / 60.0


func _spawn(game, kind: String, at: Vector2):
	game.spawner.spawn_enemy(kind, at)
	var enemies: Array = game.get_tree().get_nodes_in_group("enemies")
	var enemy = enemies[enemies.size() - 1]
	enemy.hp = 100000
	enemy._flank = 0.0
	return enemy


# Steps a node for `seconds` of game time, rebuilding the enemy grid before each tick as the game does.
func _run(game, node, seconds: float) -> void:
	for i in int(round(seconds / DT)):
		game._separate_enemies()
		node._physics_process(DT)


# How long the enemy stood still over `seconds`.
func _frozen_time(enemy, seconds: float) -> float:
	var frozen := 0.0
	for i in int(round(seconds / DT)):
		var before: Vector2 = enemy.global_position
		enemy._physics_process(DT)
		if before.is_equal_approx(enemy.global_position):
			frozen += DT
	return frozen


func _children_with(game, script_path: String) -> Array:
	var script := load(script_path)
	var found: Array = []
	for child in game.world.get_children():
		if child.get_script() == script and not child.is_queued_for_deletion():
			found.append(child)
	return found


func test_stun_and_slow_run_on_separate_clocks() -> void:
	var game = _new_game()
	var enemy = _spawn(game, "tri", Vector2(600, 0))
	enemy.apply_slow(Balance.NOVA_SLOW_FACTOR, Balance.NOVA_SLOW_TIME)
	enemy.apply_stun(Balance.STRIKE_STUN)
	var frozen := _frozen_time(enemy, 3.0)
	check(absf(frozen - Balance.STRIKE_STUN) < 0.05, "a stun on a slowed enemy should last the stun time, got %.2fs" % frozen)
	enemy.global_position = Vector2(600, 0)
	enemy._slow_time = 0.0
	enemy.apply_stun(Balance.STRIKE_STUN)
	enemy.apply_slow(Balance.NOVA_SLOW_FACTOR, Balance.NOVA_SLOW_TIME)
	frozen = _frozen_time(enemy, 3.0)
	check(absf(frozen - Balance.STRIKE_STUN) < 0.05, "a slow must not cut a stun short, got %.2fs" % frozen)
	enemy._slow_time = 0.0
	enemy.apply_slow(0.5, 1.0)
	enemy.apply_slow(0.8, 1.0)
	check(is_equal_approx(enemy._slow_factor, 0.5), "the stronger of two running slows should win")
	enemy._slow_time = 0.0
	enemy.apply_slow(0.8, 1.0)
	check(is_equal_approx(enemy._slow_factor, 0.8), "a fresh slow starts from its own factor")
	game.free()


func test_slowed_enemy_moves_at_the_slow_pace() -> void:
	var game = _new_game()
	var plain = _spawn(game, "tri", Vector2(600, 0))
	var slowed = _spawn(game, "tri", Vector2(600, 0))
	slowed.apply_slow(0.5, 10.0)
	for i in 30:
		plain._physics_process(DT)
		slowed._physics_process(DT)
	var ratio: float = (600.0 - slowed.global_position.x) / (600.0 - plain.global_position.x)
	check(absf(ratio - 0.5) < 0.01, "a half slow should halve the distance covered, got %.2f" % ratio)
	game.free()


func test_strike_special_stuns_without_touching_the_slow() -> void:
	var game = _new_game()
	var enemy = _spawn(game, "tri", Vector2(300, 0))
	game._separate_enemies()
	game._add_weapon("strike")
	var strike = game.weapons["strike"]
	strike.land(Vector2(300, 0), 80.0)
	check(not enemy.is_stunned(), "only the special stuns")
	strike.level = Balance.SPECIAL_STAGE
	strike.land(Vector2(300, 0), 80.0)
	check(enemy.is_stunned() and enemy._slow_time <= 0.0, "the special should stun and leave the slow clock alone")
	game.free()


func test_enemy_query_margin_covers_the_enemy_table() -> void:
	var largest := 0.0
	var fastest := Balance.ENEMY_MAX_SPEED
	for kind: String in Balance.ENEMY_KINDS:
		var data: Dictionary = Balance.ENEMY_KINDS[kind]
		largest = maxf(largest, float(data["radius"]))
		fastest = maxf(fastest, float(data["speed"]) * Balance.ENEMY_MAX_SPEED)
		if data.get("behavior", "") == "dash":
			fastest = maxf(fastest, float(data.get("dash_speed", Balance.DASH_SPEED)))
	check(is_equal_approx(Balance.ENEMY_MAX_RADIUS, largest),
		"ENEMY_MAX_RADIUS should be the largest radius in ENEMY_KINDS (%.1f), got %.1f" % [largest, Balance.ENEMY_MAX_RADIUS])
	check(Balance.ENEMY_GRID_SLACK >= fastest * DT,
		"ENEMY_GRID_SLACK should cover the fastest enemy's travel in one tick (%.1f)" % (fastest * DT))


func test_big_enemies_are_found_at_their_edge() -> void:
	var game = _new_game()
	var weapon = game.weapons["blaster"]
	var enemy = _spawn(game, "lancer", Vector2.ZERO)
	var radius := 30.0
	var missed := 0
	# Whatever the enemy's place within its grid cell, a circle that just overlaps its rim must find it.
	for step in 80:
		enemy.global_position = Vector2(1000.0 + float(step), 500.0 + float(step) * 0.5)
		game._separate_enemies()
		for dir: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			var at: Vector2 = enemy.global_position + dir * (radius + float(enemy.radius) - 0.5)
			if not weapon.enemies_in_circle(at, radius).has(enemy):
				missed += 1
	check(missed == 0, "a circle touching a large enemy's rim missed it %d times" % missed)
	game.free()


func test_densest_spot_stays_on_the_crowd_in_a_large_horde() -> void:
	var game = _new_game()
	var crowd := Vector2(220, 0)
	# A thin ring of loners all round, and one tight crowd: far more candidates than are sampled.
	for i in 60:
		_spawn(game, "tri", Vector2.from_angle(TAU * float(i) / 60.0) * 390.0)
	for i in 40:
		_spawn(game, "tri", crowd + Vector2.from_angle(float(i) * 2.4) * (4.0 + float(i) * 0.8))
	game._separate_enemies()
	var weapon = game.weapons["blaster"]
	check(60 + 40 > weapon.DENSEST_SAMPLES * 2, "the horde should be large enough to be sampled")
	var spot: Variant = weapon.densest_spot(420.0, 60.0)
	check(spot != null and (spot as Vector2).distance_to(crowd) < 60.0, "the densest spot should be in the crowd, got %s" % [spot])
	var second: Variant = weapon.densest_spot(420.0, 60.0, [spot], 150.0)
	check(second != null and (second as Vector2).distance_to(spot) >= 150.0, "an avoided spot should not be picked again")
	check(weapon.densest_spot(50.0, 60.0) == null, "nothing in reach gives no spot")
	var far: Variant = weapon.densest_spot(420.0, 60.0, [], 0.0, 2000.0)
	check(far == null, "a safety zone wider than the reach leaves no spot")
	var outside: Variant = weapon.densest_spot(420.0, 60.0, [], 0.0, 300.0)
	check(outside != null and (outside as Vector2).distance_to(game.player.global_position) >= 300.0, "a crowd inside the safety zone is passed over for one outside it")
	game.free()


func test_damaged_save_records_are_dropped() -> void:
	check(ScoreStore.clean_records([1, 2]).is_empty(), "entries that are not dictionaries should be dropped")
	check(ScoreStore.clean_records("oops").is_empty(), "a save whose records are not a list should give no records")
	check(ScoreStore.clean_records([{"date": "x"}, {"score": "many"}]).is_empty(), "entries without a numeric score should be dropped")
	var clean := ScoreStore.clean_records([{"score": 50.0, "cleared": "yes", "time": "long"}, 3, {"score": 20, "date": "d", "cleared": true, "time": 12}])
	check(clean.size() == 2 and clean[0]["score"] == 50 and clean[0]["cleared"] == false and clean[0]["time"] == 0.0 and clean[0]["date"] == "",
		"a half-valid entry should be kept with safe defaults, got %s" % [clean])
	check(clean[1] == {"score": 20, "date": "d", "cleared": true, "time": 12.0}, "a valid entry should survive unchanged, got %s" % [clean[1]])
	var many: Array = []
	for i in ScoreStore.MAX_RECORDS + 5:
		many.append({"score": 100 - i})
	check(ScoreStore.clean_records(many).size() == ScoreStore.MAX_RECORDS, "the list should be cut to the ranking size")
	var path := "user://test_damaged_save.cfg"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("[score]\nbest=10\nrecords=[1, {\"score\": 77}, \"x\"]\n")
	file.close()
	ScoreStore.persist = true
	var store := ScoreStore.new()
	store.path = path
	store.legacy_path = ""
	store.load_saved()
	var rank := store.record(500, false, 10.0)
	ScoreStore.persist = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(rank == 0 and _scores(store) == [500, 77], "a damaged save should load its good entries and keep ranking, got %s" % [_scores(store)])


# --- The first six weapons ---

func test_blaster_locks_more_targets_as_it_grows() -> void:
	var game = _new_game()
	var blaster = game.weapons["blaster"]
	var near = _spawn(game, "tri", Vector2(100, 0))
	_spawn(game, "tri", Vector2(0, 300))
	_spawn(game, "tri", Vector2(-400, 0))
	var bullet_path := "res://scripts/bullet.gd"
	blaster._cd = 0.0
	blaster._physics_process(DT)
	var bullets := _children_with(game, bullet_path)
	check(bullets.size() == 1 and (bullets[0].direction as Vector2).is_equal_approx(Vector2.RIGHT), "Lv1 fires one bullet at the nearest enemy")
	check(blaster._cd > 0.0, "firing should start the cooldown")
	var bullet = bullets[0]
	var hp: int = near.hp
	for i in 30:
		if bullet.is_queued_for_deletion():
			break
		game._separate_enemies()
		bullet._physics_process(DT)
	check(near.hp == hp - bullet.damage and bullet.is_queued_for_deletion(), "a plain bullet hits once and is spent")
	for old in _children_with(game, bullet_path):
		old.free()
	blaster.level = Balance.MILESTONE_STAGE
	blaster._cd = 0.0
	blaster._physics_process(DT)
	bullets = _children_with(game, bullet_path)
	check(bullets.size() == 2, "the milestone fires at two targets, got %d" % bullets.size())
	check((bullets[1].direction as Vector2).is_equal_approx(Vector2.DOWN), "the second lock is the second nearest enemy")
	for old in bullets:
		old.free()
	blaster.level = Balance.SPECIAL_STAGE
	blaster._cd = 0.0
	blaster._physics_process(DT)
	bullets = _children_with(game, bullet_path)
	check(bullets.size() == 3 and bullets[0].pierce == Balance.BLASTER_SPECIAL_PIERCE, "the special fires three piercing bullets")
	game.free()


func test_blaster_holds_fire_with_no_enemy() -> void:
	var game = _new_game()
	var blaster = game.weapons["blaster"]
	blaster._cd = 0.0
	blaster._physics_process(DT)
	check(_children_with(game, "res://scripts/bullet.gd").is_empty() and blaster._cd <= 0.0, "with no target the blaster waits, ready")
	game.free()


func test_homing_launches_its_volley_and_missiles_hit() -> void:
	var game = _new_game()
	var enemy = _spawn(game, "tri", Vector2(200, 0))
	game._add_weapon("homing")
	var homing = game.weapons["homing"]
	homing._cd = 0.0
	_run(game, homing, 0.5)
	var missiles := _children_with(game, "res://scripts/weapons/missile.gd")
	check(missiles.size() == int(homing.stat("count")), "a volley launches the level's count, got %d" % missiles.size())
	var hp: int = enemy.hp
	for i in 180:
		game._separate_enemies()
		for missile in _children_with(game, "res://scripts/weapons/missile.gd"):
			missile._physics_process(DT)
	check(hp - enemy.hp == missiles.size() * int(missiles[0].damage), "every missile should home in and hit once, dealt %d" % (hp - enemy.hp))
	check(_children_with(game, "res://scripts/weapons/missile.gd").is_empty(), "spent missiles are removed")
	game.free()


func test_explosive_missile_hits_the_neighbours() -> void:
	var game = _new_game()
	var target = _spawn(game, "tri", Vector2(200, 0))
	var neighbour = _spawn(game, "tri", Vector2(200, 50))
	var distant = _spawn(game, "tri", Vector2(200, 400))
	var missile = load("res://scripts/weapons/missile.gd").new()
	missile.direction = Vector2.RIGHT
	missile.target = target
	missile.damage = 10
	missile.explosive = true
	game.world.add_child(missile)
	missile.global_position = Vector2(150, 0)
	for i in 60:
		if missile.is_queued_for_deletion():
			break
		game._separate_enemies()
		missile._physics_process(DT)
	check(target.hp == 100000 - 10, "the missile hits its target")
	check(neighbour.hp == 100000 - int(round(10.0 * Balance.MISSILE_BLAST_RATIO)), "the blast hits an enemy beside it")
	check(distant.hp == 100000, "an enemy outside the blast is untouched")
	game.free()


func test_orbit_blades_cut_and_guard() -> void:
	var game = _new_game()
	game._add_weapon("orbit")
	var orbit = game.weapons["orbit"]
	var blade: Vector2 = orbit._blade_offsets()[0]
	var enemy = _spawn(game, "hepta", blade)
	var hp: int = enemy.hp
	game._separate_enemies()
	orbit._physics_process(0.001)
	check(enemy.hp == hp - orbit.damage_of(orbit.stat("damage")), "a blade cuts the enemy it touches")
	game._separate_enemies()
	orbit._physics_process(0.001)
	check(enemy.hp == hp - orbit.damage_of(orbit.stat("damage")), "the same enemy is not cut again within the hit cooldown")
	orbit._time += Balance.ORBIT_HIT_COOLDOWN
	enemy.global_position = orbit._blade_offsets()[0]
	game._separate_enemies()
	orbit._physics_process(0.001)
	check(enemy.hp == hp - 2 * orbit.damage_of(orbit.stat("damage")), "after the cooldown it is cut again")
	var shot = load("res://scripts/enemy_shot.gd").new()
	game.world.add_child(shot)
	shot.global_position = orbit._blade_offsets()[1]
	orbit._physics_process(0.001)
	check(shot.is_queued_for_deletion(), "a blade erases an enemy shot")
	orbit.level = Balance.SPECIAL_STAGE
	check(orbit._blade_offsets().size() == int(orbit.stat("count")) + 1, "the special adds a blade")
	var bounced = load("res://scripts/enemy_shot.gd").new()
	bounced.direction = Vector2.LEFT
	game.world.add_child(bounced)
	bounced.global_position = orbit._blade_offsets()[0]
	orbit._physics_process(0.001)
	check(bounced.reflected and not bounced.is_in_group("enemy_shots") and not bounced.is_queued_for_deletion(),
		"the special bounces a shot back instead of erasing it")
	game.free()


func test_reflected_shot_hurts_enemies_not_the_player() -> void:
	var game = _new_game()
	var enemy = _spawn(game, "tri", Vector2(100, 0))
	var shot = load("res://scripts/enemy_shot.gd").new()
	shot.direction = Vector2.LEFT
	game.world.add_child(shot)
	shot.global_position = Vector2(60, 0)
	shot.reflect(Vector2.RIGHT, 9)
	check((shot.direction as Vector2).is_equal_approx(Vector2.RIGHT), "the shot should bounce off the blade's face")
	for i in 30:
		if shot.is_queued_for_deletion():
			break
		game._separate_enemies()
		shot._physics_process(DT)
	check(enemy.hp == 100000 - 9 and shot.is_queued_for_deletion(), "a reflected shot hits the enemy in its way")
	check(game.player.hp == game.player.max_hp, "and never the player")
	game.free()


func test_nova_wave_hits_once_and_slows_from_the_milestone() -> void:
	var game = _new_game()
	var inside = _spawn(game, "hepta", Vector2(70, 0))
	var outside = _spawn(game, "hepta", Vector2(400, 0))
	game._add_weapon("nova")
	var nova = game.weapons["nova"]
	nova._cd = 0.0
	_run(game, nova, Balance.NOVA_EXPAND + 0.3)
	check(inside.hp == 100000 - nova.damage_of(nova.stat("damage")), "the wave hits an enemy inside it exactly once")
	check(outside.hp == 100000, "an enemy beyond the wave is untouched")
	check(inside._slow_time <= 0.0, "below the milestone the wave does not slow")
	check(nova._waves.is_empty(), "a finished wave is removed")
	nova.level = Balance.MILESTONE_STAGE
	nova._cd = 0.0
	inside.global_position = Vector2(70, 0)
	_run(game, nova, Balance.NOVA_EXPAND + 0.3)
	check(inside._slow_time > 0.0 and is_equal_approx(inside._slow_factor, Balance.NOVA_SLOW_FACTOR), "the milestone wave slows what it hits")
	game.free()


func test_nova_special_shield_ticks_inside_its_ring() -> void:
	var game = _new_game()
	var inside = _spawn(game, "hepta", Vector2(Balance.RING_RADIUS - 30.0, 0))
	var outside = _spawn(game, "hepta", Vector2(Balance.RING_RADIUS + 80.0, 0))
	game._add_weapon("nova")
	var nova = game.weapons["nova"]
	nova.level = Balance.SPECIAL_STAGE
	game._separate_enemies()
	nova._physics_process(DT)
	var tick: int = maxi(1, int(round(float(nova.damage_of(nova.stat("damage"))) * Balance.AURA_DAMAGE_RATIO)))
	check(inside.hp == 100000 - tick and inside._slow_time > 0.0, "the shield hurts and slows what is inside it")
	check(outside.hp == 100000, "the shield leaves what is outside alone")
	check(nova._waves.is_empty(), "the special keeps a shield up instead of sending waves")
	nova._physics_process(DT)
	check(inside.hp == 100000 - tick, "the shield waits for its next tick")
	game.free()


func test_laser_pierces_a_line_and_adds_beams() -> void:
	var game = _new_game()
	var ahead = _spawn(game, "tri", Vector2(300, 0))
	var further = _spawn(game, "tri", Vector2(600, 4))
	var behind = _spawn(game, "tri", Vector2(-350, 0))
	var aside = _spawn(game, "tri", Vector2(0, 380))
	var beyond = _spawn(game, "tri", Vector2(Balance.LASER_LENGTH + 100.0, 0))
	game._add_weapon("laser")
	var laser = game.weapons["laser"]
	var damage: int = laser.damage_of(laser.stat("damage"))
	laser._cd = 0.0
	laser._physics_process(DT)
	check(ahead.hp == 100000 - damage and further.hp == 100000 - damage, "the beam pierces every enemy on its line")
	check(behind.hp == 100000 and aside.hp == 100000, "Lv1 fires one beam, toward the nearest enemy")
	check(beyond.hp == 100000, "the beam ends at its length")
	laser.level = Balance.MILESTONE_STAGE
	damage = laser.damage_of(laser.stat("damage"))
	laser._cd = 0.0
	ahead.global_position = Vector2(300, 0)
	laser._physics_process(DT)
	check(behind.hp == 100000 - damage and aside.hp == 100000, "the milestone adds a beam straight behind")
	laser.level = Balance.SPECIAL_STAGE
	laser._cd = 0.0
	ahead.global_position = Vector2(300, 0)
	laser._physics_process(DT)
	check(aside.hp < 100000, "the special fires a cross of four beams")
	game.free()


func test_wings_strike_behind_and_sweep_forward_from_the_milestone() -> void:
	var game = _new_game()
	game.player.facing = Vector2.RIGHT
	var behind = _spawn(game, "hepta", Vector2(-70, 0))
	var ahead = _spawn(game, "hepta", Vector2(70, 0))
	game._add_weapon("wings")
	var wings = game.weapons["wings"]
	var damage: int = wings.damage_of(wings.stat("damage"))
	wings._cd = 0.0
	game._separate_enemies()
	wings._physics_process(DT)
	check(behind.hp == 100000 - damage, "the wings cut what is behind the ship")
	check(ahead.hp == 100000, "and leave what is ahead alone")
	_run(game, wings, 1.0)
	check(ahead.hp == 100000 and wings._sweep_t < 0.0, "below the milestone there is no forward sweep")
	wings.level = Balance.MILESTONE_STAGE
	damage = wings.damage_of(wings.stat("damage"))
	behind.global_position = Vector2(-70, 0)
	ahead.global_position = Vector2(70, 0)
	wings._cd = 0.0
	_run(game, wings, Balance.ECHO_DELAY + 0.3)
	var sweep := int(round(float(damage) * Balance.WINGS_SWEEP_RATIO))
	var cross: int = maxi(1, int(round(float(sweep) * Balance.WINGS_CROSS_RATIO)))
	check(ahead.hp == 100000 - sweep - cross, "the milestone sweeps forward and the crossing wings strike dead ahead again, dealt %d" % (100000 - ahead.hp))
	game.free()


func test_turning_mid_sweep_keeps_the_closed_wings_where_they_swept() -> void:
	var game = _new_game()
	game.player.facing = Vector2.RIGHT
	game._add_weapon("wings")
	var wings = game.weapons["wings"]
	wings.level = Balance.MILESTONE_STAGE
	wings._deploy = 1.0
	wings._wing_dir = -game.player.facing
	wings._start_sweep()
	wings._sweep_t = wings.SWEEP_HOLD - 0.01
	game.player.facing = Vector2.LEFT
	wings._wing_dir = -game.player.facing
	# Closed in front, the inner feather tips still point the way the sweep went (right), not the new nose.
	var tips_x := 0.0
	for feather in wings._feathers():
		tips_x += (feather[2] - game.player.global_position).x
	check(tips_x > 0.0, "turning mid-sweep should not drag the closed wings round, tip sum %.1f" % tips_x)
	wings._sweep_t = -1.0
	for feather in wings._feathers():
		check((feather[2] - game.player.global_position).x > 0.0, "after the sweep the wings sit behind the new nose")
	game.free()


func test_turning_hard_after_the_sweep_never_splits_the_wings() -> void:
	# Swinging the closed wings back split them apart on a hard turn (owner, 2026-12-13): now the front pair
	# fades where it closed and a new pair grows behind the nose, so no tip ever crosses to the new front.
	var game = _new_game()
	game.player.facing = Vector2.RIGHT
	game._add_weapon("wings")
	var wings = game.weapons["wings"]
	wings.level = Balance.SPECIAL_STAGE
	wings._deploy = 1.0
	wings._wing_dir = -game.player.facing
	wings._start_sweep()
	game.player.facing = Vector2.LEFT
	wings._wing_dir = -game.player.facing
	var t: float = wings.SWEEP_HOLD
	var worst := INF
	while t < wings.SWEEP_TIME + 0.05:
		wings._sweep_t = t if t < wings.SWEEP_TIME else -1.0
		for feather in wings._feathers():
			worst = minf(worst, (feather[2] - game.player.global_position).x)
		t += 1.0 / 60.0
	check(worst > 0.0, "every wing tip stays on the old front / new back side, worst x %.1f" % worst)
	game.free()


func test_sweep_crescent_lights_from_the_ends_in_and_fades_the_same_way() -> void:
	var game = _new_game()
	game._add_weapon("wings")
	var wings = game.weapons["wings"]
	wings._start_sweep()
	wings._sweep_t = wings.SWEEP_OUT * 0.3
	check(wings.arc_light(1.0) > 0.5 and wings.arc_light(0.0) == 0.0, "the ends light first, the centre is still dark")
	wings._sweep_t = wings.SWEEP_OUT + wings.ARC_RISE
	check(wings.arc_light(0.0) > 0.9 and wings.arc_light(1.0) < wings.arc_light(0.0), "the centre lights last and the ends are already fading")
	wings._sweep_t = wings.SWEEP_OUT + wings.ARC_RISE + wings.ARC_FADE
	check(wings.arc_light(0.0) == 0.0 and wings.arc_light(1.0) == 0.0, "the crescent is gone before the sweep ends")
	check(wings.SWEEP_OUT + wings.ARC_RISE + wings.ARC_FADE <= wings.SWEEP_TIME, "the crescent fits in the sweep")
	game.free()


func test_low_hp_keeps_the_band_red_and_pulses_the_haze() -> void:
	var game = _new_game()
	var hud = game.hud_layer
	game.player.hp = game.player.max_hp * 0.25
	hud.refresh(game)
	var levels: Array[float] = []
	for i in 100:
		hud._process(DT)
		levels.append(hud._haze_level)
	check(hud._hurt_tint.visible and is_equal_approx(hud._band_level, hud.LOW_BAND), "low HP keeps the band red")
	check(levels.min() >= hud.LOW_HAZE_MIN - 0.01 and levels.max() > hud.LOW_HAZE_MAX - 0.05, "the haze pulses between its bounds, %.2f..%.2f" % [levels.min(), levels.max()])
	game.player.hp = game.player.max_hp
	hud.refresh(game)
	hud._process(DT)
	check(not hud._hurt_tint.visible and not hud._hurt_haze.visible, "healing clears the band and haze")
	game.free()


func test_a_hit_tints_and_shakes_the_top_band() -> void:
	var game = _new_game()
	var hud = game.hud_layer
	check(hud.hurt_strength() == 0.0, "no tint before a hit")
	game._on_player_hurt(10)
	check(hud.hurt_strength() > 0.9, "a hit lights the band at once")
	hud._process(DT)
	check(hud._hurt_haze.visible and hud._haze_level > 0.8, "a hit hazes the screen edges red")
	for i in 40:
		hud._process(DT)
	check(hud.hurt_strength() == 0.0 and not hud._hurt_haze.visible, "the tint and haze fade within HURT_TIME")
	game.free()


# --- The run: pause, level-up, finish ---

func test_pause_freezes_the_world_and_resume_restores_it() -> void:
	var game = _new_game()
	game._pause()
	check(game.phase == game.Phase.PAUSED and game.world.process_mode == Node.PROCESS_MODE_DISABLED and game.pause_layer.visible,
		"pausing freezes the world and shows the menu")
	var elapsed: float = game.elapsed
	game._physics_process(1.0)
	game._process(1.0)
	check(game.elapsed == elapsed, "the clock stops while paused")
	game._pause()
	game._start_game()
	check(game.phase == game.Phase.PAUSED, "pause and start do nothing while already paused")
	game._resume()
	check(game.phase == game.Phase.PLAYING and game.world.process_mode == Node.PROCESS_MODE_INHERIT and not game.pause_layer.visible,
		"resuming restores the world")
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(game.phase == game.Phase.PAUSED, "losing focus mid-run pauses")
	game.free()


func _tap(game, code: Key, echo := false) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.pressed = true
	key.echo = echo
	game._unhandled_input(key)


func test_level_up_is_picked_with_the_keyboard() -> void:
	var game = _new_game()
	game.pending_levels = 1
	game._process(0.0)
	var cursor = game.upgrade_layer.cursor
	check(cursor.selected == game.upgrade_layer._buttons[0], "the first card starts selected")
	for i in 5:
		_tap(game, KEY_S, true)
	check(cursor.selected == game.upgrade_layer._buttons[0], "a movement key held since before the menu does not move the selection")
	_tap(game, KEY_SPACE, true)
	check(game.phase == game.Phase.LEVEL_UP, "a held Space does not confirm")
	_tap(game, KEY_DOWN)
	_tap(game, KEY_S)
	check(cursor.selected == game.upgrade_layer._buttons[2], "Down and S move down")
	_tap(game, KEY_DOWN)
	check(cursor.selected == game.upgrade_layer._buttons[2], "the selection stops at the last card")
	_tap(game, KEY_W)
	_tap(game, KEY_UP)
	_tap(game, KEY_UP)
	check(cursor.selected == game.upgrade_layer._buttons[0], "W and Up move up and stop at the first card")
	_tap(game, KEY_DOWN)
	_tap(game, KEY_RIGHT)
	_tap(game, KEY_SHIFT)
	check(cursor.selected == game.upgrade_layer._buttons[1] and game.phase == game.Phase.LEVEL_UP, "the other keys do nothing here")
	var pick: String = game.level_choices[1]
	var before: int = game.item_level(pick)
	_tap(game, KEY_SPACE)
	check(game.item_level(pick) == before + 1 and game.phase == game.Phase.PLAYING, "Space takes the selected card")
	game.pending_levels = 1
	game._process(0.0)
	check(cursor.selected == game.upgrade_layer._buttons[0], "the next menu starts on the first card again")
	game.free()


func test_only_the_selected_card_is_lit_and_a_resting_mouse_does_not_select() -> void:
	var game = _new_game()
	for round_index in 3:
		game.pending_levels = 1
		game._process(0.0)
		_tap(game, KEY_DOWN)
		var lit := 0
		for button: Button in game.upgrade_layer._buttons:
			lit += 1 if (button.get_theme_stylebox("normal") as StyleBoxFlat).shadow_size > 0 else 0
		check(lit == 1, "one card is lit after reopening %d times, got %d" % [round_index, lit])
		_tap(game, KEY_SPACE)
	game.pending_levels = 1
	game._process(0.0)
	var motion := InputEventMouseMotion.new()
	game.upgrade_layer._buttons[2].gui_input.emit(motion)
	check(game.upgrade_layer.cursor.selected == game.upgrade_layer._buttons[0], "a mouse resting on a card does not select it")
	motion.relative = Vector2(3, 0)
	game.upgrade_layer._buttons[2].gui_input.emit(motion)
	check(game.upgrade_layer.cursor.selected == game.upgrade_layer._buttons[2], "a moving mouse does")
	game.free()


func test_title_works_with_the_keyboard() -> void:
	ButtonCursor.forget()
	var game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	var title: Node = game.title_layer.get_node("Root")
	var switches = title.get_node("Settings")
	var cursor = game.title_layer.cursor
	check(cursor.selected == title.get_node("Start"), "the title opens on Start")
	_tap(game, KEY_UP)
	check(cursor.selected == title.get_node("Start"), "up from Start stays")
	for button_name in ["RankingButton", "LibraryButton", "Quit", "Quit"]:
		_tap(game, KEY_DOWN)
		check(cursor.selected == title.get_node(button_name), "down goes to %s, and stops at the last" % button_name)
	_tap(game, KEY_LEFT)
	_tap(game, KEY_LEFT)
	_tap(game, KEY_DOWN)
	check(cursor.selected == title.get_node("LicensesButton"), "left goes to the licenses, which have nothing around them")
	_tap(game, KEY_ENTER)
	check(game.licenses_layer.visible and game.phase == game.Phase.TITLE, "Enter opens the selected button instead of starting")
	_tap(game, KEY_ESCAPE)
	_tap(game, KEY_RIGHT)
	check(cursor.selected == title.get_node("Quit"), "right comes back to the button it left")
	_tap(game, KEY_W)
	_tap(game, KEY_W)
	_tap(game, KEY_D)
	check(cursor.selected == switches.language_button, "right goes to the switches")
	_tap(game, KEY_UP)
	_tap(game, KEY_DOWN)
	_tap(game, KEY_D)
	check(cursor.selected == switches.bgm_button, "the switches stop at their edges too")
	_tap(game, KEY_A)
	check(cursor.selected == title.get_node("RankingButton"), "left comes back to the button it left")
	_tap(game, KEY_D)
	check(cursor.selected == switches.bgm_button, "right goes back to the switch it left")
	_tap(game, KEY_A)
	_tap(game, KEY_SPACE)
	check(game.title_layer.is_ranking_open(), "Space opens the ranking")
	_tap(game, KEY_SPACE)
	check(not game.title_layer.is_ranking_open(), "Space closes it again")
	title.get_node("Quit").visible = false
	_tap(game, KEY_S)
	_tap(game, KEY_S)
	check(cursor.selected == title.get_node("LibraryButton"), "a hidden Quit (browser) is never reached")
	_tap(game, KEY_UP)
	_tap(game, KEY_UP)
	_tap(game, KEY_ENTER)
	_advance(game.transition)
	_advance(game.transition)
	check(game.phase == game.Phase.PLAYING, "Enter on Start starts the run")
	game.free()
	# Going back to the title rebuilds the scene.
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	cursor = game.title_layer.cursor
	check(cursor.selected == game.title_layer.get_node("Root/Start"), "a rebuilt title opens on Start")
	_tap(game, KEY_D)
	check(cursor.selected == game.title_layer.get_node("Root/Settings").bgm_button, "and still remembers the switch")
	game.free()


func test_library_works_with_the_keyboard() -> void:
	Library.forget()
	var game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	var library = game.library_layer
	game._open_library()
	check(library.selected == Balance.WEAPON_ORDER[0], "the library first opens on the first weapon")
	_tap(game, KEY_LEFT)
	_tap(game, KEY_UP)
	check(library.selected == Balance.WEAPON_ORDER[0], "the first item is the edge")
	for i in 3:
		_tap(game, KEY_S)
	check(library.selected == Balance.PASSIVE_ORDER[0], "down goes from the weapons into the passives")
	for i in 6:
		_tap(game, KEY_RIGHT)
	check(library.selected == Balance.PASSIVE_ORDER[4], "right stops at the end of the row")
	for i in 4:
		_tap(game, KEY_A)
	_tap(game, KEY_S)
	check(library.selected == Balance.PASSIVE_ORDER[5], "left and down reach the last row")
	_tap(game, KEY_SPACE)
	_tap(game, KEY_ENTER)
	check(library.visible, "the confirm keys do not leave from an item")
	for code: Key in [KEY_SPACE, KEY_ENTER]:
		_tap(game, KEY_DOWN)
		_tap(game, KEY_DOWN)
		check(library._on_back and library.selected == Balance.PASSIVE_ORDER[5], "down from the last row reaches Back and keeps the item on show")
		_tap(game, KEY_UP)
		check(not library._on_back and library.selected == Balance.PASSIVE_ORDER[5], "up returns to the item")
		_tap(game, KEY_DOWN)
		_tap(game, code)
		check(not library.visible, "key %d on Back leaves the library" % code)
		game._open_library()
		check(not library._on_back and library.selected == Balance.PASSIVE_ORDER[5], "the library reopens on the item last viewed, not on Back")
	for code: Key in [KEY_ESCAPE, KEY_BACKSPACE, KEY_SHIFT, KEY_P]:
		_tap(game, code)
		check(not library.visible, "key %d leaves the library" % code)
		game._open_library()
		check(library.selected == Balance.PASSIVE_ORDER[5], "the library reopens on the item last viewed")
	_tap(game, KEY_UP)
	_tap(game, KEY_UP)
	check(library.selected == Balance.WEAPON_ORDER[10], "up goes back into the weapons")
	Library.forget()
	game.free()


func test_result_screen_works_with_the_keyboard() -> void:
	var layer = (load("res://scenes/ui/game_over.tscn") as PackedScene).instantiate()
	root.add_child(layer)
	var asked: Array[String] = []
	layer.restart_requested.connect(func() -> void: asked.append("restart"))
	layer.title_requested.connect(func() -> void: asked.append("title"))
	var press := func(code: Key) -> void:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = true
		layer.cursor.handle_key(key)
	press.call(KEY_SPACE)
	press.call(KEY_DOWN)
	press.call(KEY_ENTER)
	check(asked == ["restart", "title"], "the result opens on Retry, and down reaches To Title, got %s" % [asked])
	layer.free()


func test_licenses_scroll_with_a_held_key() -> void:
	var layer = (load("res://scenes/ui/licenses.tscn") as PackedScene).instantiate()
	root.add_child(layer)
	layer.open()
	var bar: VScrollBar = layer.get_node("Root/Body").get_v_scroll_bar()
	bar.max_value = 5000.0
	bar.page = 480.0
	var key := InputEventKey.new()
	key.physical_keycode = KEY_DOWN
	key.pressed = true
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	layer._process(0.5)
	check(bar.value > 300.0, "holding Down scrolls the text, got %f" % bar.value)
	key.pressed = false
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	var at := bar.value
	layer._process(0.5)
	check(bar.value == at, "it stops when the key is up")
	layer.free()


func test_pause_menu_works_with_the_keyboard() -> void:
	ButtonCursor.forget()
	var game = _new_game()
	for code: Key in [KEY_SHIFT, KEY_ESCAPE, KEY_P]:
		_tap(game, code)
		check(game.phase == game.Phase.PAUSED, "key %d pauses" % code)
		_tap(game, code)
		check(game.phase == game.Phase.PLAYING, "key %d resumes" % code)
	_tap(game, KEY_SHIFT)
	var cursor = game.pause_layer.cursor
	_tap(game, KEY_S)
	_tap(game, KEY_SPACE)
	check(game.library_layer.visible, "the library opens from the second button")
	_tap(game, KEY_SHIFT)
	check(not game.library_layer.visible and game.phase == game.Phase.PAUSED, "the pause key closes the library, not the pause")
	_tap(game, KEY_DOWN)
	check(cursor.selected == game.pause_layer.get_node("Root/ToTitle"), "down reaches To Title")
	var switches = game.pause_layer.get_node("Root/Settings")
	var row := [switches.language_button, switches.bgm_button, switches.sfx_button]
	for steps in 3:
		_tap(game, KEY_DOWN)
		check(cursor.selected == row[maxi(steps - 1, 0)], "down from To Title lands on the switch last left")
		if steps > 0:
			_tap(game, KEY_RIGHT)
		_tap(game, KEY_UP)
		check(cursor.selected == game.pause_layer.get_node("Root/ToTitle"), "up from switch %d lands on To Title" % steps)
	_tap(game, KEY_SHIFT)
	_tap(game, KEY_SHIFT)
	_tap(game, KEY_UP)
	check(cursor.selected == game.pause_layer.get_node("Root/Resume"), "up from Resume stays")
	for i in 4:
		_tap(game, KEY_DOWN)
	_tap(game, KEY_RIGHT)
	check(cursor.selected == switches.sfx_button, "the switch is remembered when the pause menu reopens")
	_tap(game, KEY_A)
	check(cursor.selected == switches.bgm_button, "left moves along the switches")
	var sound = load("res://scripts/sound_settings.gd")
	var was_on: bool = sound.is_on(sound.BGM_BUS)
	_tap(game, KEY_SPACE)
	check(sound.is_on(sound.BGM_BUS) != was_on, "Space flips the BGM switch")
	_tap(game, KEY_SPACE)
	_tap(game, KEY_SHIFT)
	_tap(game, KEY_SHIFT)
	check(cursor.selected == game.pause_layer.get_node("Root/Resume"), "the menu opens on Resume again")
	_tap(game, KEY_SPACE)
	check(game.phase == game.Phase.PLAYING, "Space on Resume resumes")
	game.free()


func test_level_up_opens_choices_and_applies_the_pick() -> void:
	var game = _new_game()
	game._on_gem_collected(game.xp_to_next)
	check(game.level == 2 and game.pending_levels == 1 and game.xp == 0, "enough XP levels up and queues a choice")
	game._process(0.0)
	check(game.phase == game.Phase.LEVEL_UP and game.world.process_mode == Node.PROCESS_MODE_DISABLED, "a queued level opens the choices and freezes the world")
	check(game.level_choices.size() == 3 and game.upgrade_layer.visible, "three choices are offered")
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(game.phase == game.Phase.LEVEL_UP, "losing focus on the choices keeps them open")
	var pick: String = game.level_choices[0]
	var before: int = game.item_level(pick)
	game._on_choice_pressed(5)
	check(game.phase == game.Phase.LEVEL_UP, "a press outside the offered choices is ignored")
	game._on_choice_pressed(0)
	check(game.item_level(pick) == before + 1, "the pick goes up one stage")
	check(game.phase == game.Phase.PLAYING and game.world.process_mode == Node.PROCESS_MODE_INHERIT and not game.upgrade_layer.visible,
		"picking resumes the run")
	game._on_choice_pressed(0)
	check(game.item_level(pick) == before + 1, "a second press after the pick does nothing")
	game.free()


func _pick_first_upgrade(game) -> void:
	game.pending_levels = 1
	game._process(0.0)
	game._physics_process(DT)
	check(Engine.time_scale == 1.0, "the choices themselves run at normal speed")
	game._on_choice_pressed(0)


func test_a_level_up_pick_eases_back_to_full_speed() -> void:
	var game = _new_game()
	var ease_ticks := roundi(Balance.LEVEL_UP_EASE_TIME * Engine.physics_ticks_per_second)
	_pick_first_upgrade(game)
	check(is_equal_approx(Engine.time_scale, Balance.LEVEL_UP_EASE_FROM), "the fight restarts slow, got %.2f" % Engine.time_scale)
	check(game.phase == game.Phase.PLAYING and game.world.process_mode == Node.PROCESS_MODE_INHERIT, "but it restarts at once")
	var last := Engine.time_scale
	for i in ease_ticks:
		game._physics_process(DT * Engine.time_scale)
		check(Engine.time_scale >= last, "the speed only climbs")
		last = Engine.time_scale
	game._physics_process(DT)
	check(Engine.time_scale == 1.0, "full speed is back after LEVEL_UP_EASE_TIME, got %.3f" % Engine.time_scale)

	_pick_first_upgrade(game)
	for i in 5:
		game._physics_process(DT)
	var before := Engine.time_scale
	game._pause()
	for i in ease_ticks * 2:
		game._physics_process(DT)
	check(Engine.time_scale == 1.0, "the pause menu runs at normal speed")
	game._resume()
	game._physics_process(DT)
	check(Engine.time_scale > before and Engine.time_scale < before + 0.1, "resuming carries on from where the ease stopped, got %.2f" % Engine.time_scale)

	_pick_first_upgrade(game)
	check(is_equal_approx(Engine.time_scale, Balance.LEVEL_UP_EASE_FROM), "a new pick starts the ease over")
	ScoreStore.persist = false
	game._finish(false)
	game._physics_process(DT)
	check(Engine.time_scale == 1.0, "the result screen runs at normal speed")
	game.free()

	game = _new_game()
	_pick_first_upgrade(game)
	game.free()
	check(Engine.time_scale == 1.0, "leaving the scene mid-ease leaves no slowdown behind")


func test_particles_wait_while_the_choices_are_open() -> void:
	var game = _new_game()
	game.fx.shatter(Vector2.ZERO, Color.WHITE)
	game.pending_levels = 1
	game._process(0.0)
	check(not game.fx.can_process(), "particles stand still behind the choices")
	game._on_choice_pressed(0)
	check(game.fx.can_process() and game.fx.live_count() > 0, "they play on after the pick")
	game._pause()
	check(game.fx.can_process(), "a pause still lets them finish")
	game.free()


func test_a_pick_leaves_no_stale_flash_and_lifts_the_curtain() -> void:
	var game = _new_game()
	for id in ["chain", "laser", "prism", "strike"]:
		game._add_weapon(id)
	game.weapons["chain"]._strikes.append({"age": 0.0, "bolts": []})
	game.weapons["laser"]._beams.append({"from": Vector2.ZERO, "to": Vector2.RIGHT, "width": 1.0, "age": 0.0})
	game.weapons["prism"]._bursts.append({"pos": Vector2.ZERO, "age": 0.0, "radius": 10.0})
	game.weapons["prism"].fades.append({"crystal": 0, "to": Vector2.ZERO, "heat": 0.0, "drift": 0.0, "age": 0.0})
	for landed in [true, false]:
		game.weapons["strike"].marks.append({"pos": Vector2.ZERO, "age": 0.0, "radius": 10.0, "landed": landed})
	game._on_player_dodged()
	_pick_first_upgrade(game)
	check(game.weapons["chain"]._strikes.is_empty() and game.weapons["laser"]._beams.is_empty(), "bolts and beams from before the menu are gone")
	check(game.weapons["prism"]._bursts.is_empty() and game.weapons["prism"].fades.is_empty(), "so are the prism's")
	check(game.weapons["strike"].marks.size() == 1 and not game.weapons["strike"].marks[0]["landed"], "a strike yet to land still lands")
	for flash in game.get_tree().get_nodes_in_group("afterimages"):
		check(flash.get_script() != game.DodgeFlashScript or flash.is_queued_for_deletion(), "the dodge flash is gone too")
	var layer = game.upgrade_layer
	check(not layer.visible and layer._curtain.visible and layer._curtain_rect.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"the menu goes at once, the dark cover stays behind and takes no input")
	layer._curtain_tween.custom_step(layer.CURTAIN_TIME + 0.01)
	check(not layer._curtain.visible, "the cover is gone after CURTAIN_TIME")
	game.pending_levels = 1
	game._process(0.0)
	game._on_choice_pressed(0)
	game.pending_levels = 1
	game._process(0.0)
	check(layer.visible and not layer._curtain.visible, "a menu that opens mid-fade is not covered twice")
	game.free()


func test_several_levels_from_one_gem_are_offered_one_by_one() -> void:
	var game = _new_game()
	game._on_gem_collected(game.xp_to_next + Balance.xp_to_next(2) + 1)
	check(game.level == 3 and game.pending_levels == 2 and game.xp == 1, "a big gem can give two levels and keeps the remainder")
	game._process(0.0)
	game._on_choice_pressed(0)
	check(game.pending_levels == 1 and game.phase == game.Phase.PLAYING, "one choice is taken at a time")
	game._process(0.0)
	check(game.phase == game.Phase.LEVEL_UP and game.pending_levels == 0, "the next frame offers the second")
	game.free()


func test_maxed_build_turns_levels_into_healing_or_points() -> void:
	var game = _new_game()
	for id: String in Balance.WEAPON_ORDER.slice(1, Balance.MAX_WEAPONS):
		game._add_weapon(id)
	for id in game.weapons:
		game.weapons[id].level = Balance.SPECIAL_STAGE
	for id: String in Balance.PASSIVE_ORDER.slice(0, Balance.MAX_PASSIVES):
		game.passives[id] = Balance.MAX_STAGE
	check(game._roll_choices().is_empty(), "a maxed build has nothing left to offer")
	game.pending_levels = 2
	game.player.hp = game.player.max_hp - 10
	game._open_level_up()
	check(game.phase == game.Phase.PLAYING and game.player.hp == game.player.max_hp and game.score == 0, "a hurt player is healed, up to max HP")
	game._open_level_up()
	check(game.score == Balance.OVERFLOW_SCORE and game.overflow_score == Balance.OVERFLOW_SCORE and game.pending_levels == 0,
		"at full HP the level is banked as points")
	game.free()


func test_time_up_brings_the_boss_instead_of_clearing() -> void:
	var game = _new_game()
	game.elapsed = Balance.TIME_LIMIT - 0.001
	game._physics_process(DT)
	check(game.phase == game.Phase.PLAYING and not game.cleared, "reaching the time limit no longer ends the run")
	check(game.boss_active() and game.get_tree().get_nodes_in_group("boss").size() == 1, "the boss arrives at the time limit")
	game._physics_process(DT)
	game._physics_process(DT)
	check(game.get_tree().get_nodes_in_group("boss").size() == 1, "only one boss ever arrives")
	check(game.elapsed == Balance.TIME_LIMIT and is_equal_approx(game.boss_time, DT * 2.0),
		"the round clock holds at the limit while the fight time counts on, got %.3f" % game.boss_time)
	check(is_equal_approx(game.run_time(), Balance.TIME_LIMIT + DT * 2.0), "run time adds the fight to the round")
	game.free()


func test_beating_the_boss_clears_the_field_and_scores_the_bonuses() -> void:
	ScoreStore.persist = false
	var game = _new_game()
	game.elapsed = Balance.TIME_LIMIT
	game._spawn_boss()
	var enemy = _spawn(game, "tri", Vector2(300, 0))
	var shot = load("res://scripts/enemy_shot.gd").new()
	game.world.add_child(shot)
	game.score = 1000
	game.pending_levels = 1
	game.player.hp = 60
	game.boss_time = 30.0
	game._on_boss_defeated(Vector2.ZERO)
	var time_bonus := int(Balance.BOSS_PAR_TIME - 30.0) * Balance.BOSS_TIME_BONUS_PER_SEC
	check(game.phase == game.Phase.GAME_OVER and game.cleared, "beating the boss clears the run")
	check(game.score == 1000 + Balance.CLEAR_BONUS + 60 * Balance.HP_BONUS_PER_POINT + Balance.BOSS_BONUS + time_bonus,
		"the clear, remaining-HP, boss and time bonuses are added, got %d" % game.score)
	check(enemy.is_queued_for_deletion() and shot.is_queued_for_deletion(), "the field is wiped on a clear")
	check(game.pending_levels == 0 and game.world.process_mode == Node.PROCESS_MODE_DISABLED, "nothing more happens after the end")
	check(game.scores.records.size() == 1 and game.scores.records[0]["cleared"] == true
		and is_equal_approx(float(game.scores.records[0]["time"]), Balance.TIME_LIMIT + 30.0), "the run is recorded as cleared with its full time")
	var score: int = game.score
	game._finish(false)
	game._on_gem_collected(999)
	check(game.score == score and game.cleared and game.level == 1, "a finished run cannot finish or level again")
	game.free()


func test_slow_boss_fight_gets_no_time_bonus() -> void:
	ScoreStore.persist = false
	var game = _new_game()
	game.elapsed = Balance.TIME_LIMIT
	game._spawn_boss()
	game.boss_time = Balance.BOSS_PAR_TIME + 40.0
	game._on_boss_defeated(Vector2.ZERO)
	check(game.boss_time_bonus == 0 and game.boss_bonus == Balance.BOSS_BONUS, "past the par time only the flat boss bonus is paid")
	game.free()


# The result panel holds four lines of stats; every outcome must fit.
func test_result_lines_fit_the_panel() -> void:
	ScoreStore.persist = false
	for outcome in ["clear", "boss_death", "early_death"]:
		var game = _new_game()
		game.overflow_score = 500
		game.heal_score = 50
		if outcome != "early_death":
			game.elapsed = Balance.TIME_LIMIT
			game._spawn_boss()
			game.boss_part_score = Balance.BOSS_PART_SCORE * 2
		if outcome == "clear":
			game._on_boss_defeated(Vector2.ZERO)
		else:
			game.player.take_hit(9999)
		var lines: int = game.game_over_layer.get_node("Root/Stats").text.split("\n").size()
		check(lines <= 4, "%s shows %d result lines, more than the panel holds" % [outcome, lines])
		game.free()


func test_death_ends_the_run_without_bonuses() -> void:
	ScoreStore.persist = false
	var game = _new_game()
	game.score = 700
	game.elapsed = 42.0
	game.player.take_hit(9999)
	check(game.phase == game.Phase.GAME_OVER and not game.cleared and not game.player.alive, "dying ends the run")
	check(game.score == 700, "no bonus is added on a death")
	check(game.scores.records.size() == 1 and game.scores.records[0]["cleared"] == false and is_equal_approx(game.scores.records[0]["time"], 42.0),
		"the run is recorded with its survival time")
	game.free()


# --- Enemy behaviours ---

func test_dasher_winds_up_then_charges_past_the_player() -> void:
	var game = _new_game()
	var dasher = _spawn(game, "dasher", Vector2(200, 0))
	dasher._action_cd = 0.0
	dasher._physics_process(DT)
	check(dasher._state == dasher.State.WINDUP, "in range and off cooldown, a dasher starts its wind-up")
	var held: Vector2 = dasher.global_position
	for i in int(Balance.DASH_WINDUP / DT) - 2:
		dasher._physics_process(DT)
	check(dasher._state == dasher.State.WINDUP and dasher.global_position.is_equal_approx(held), "it stands still for the whole wind-up")
	for i in 4:
		dasher._physics_process(DT)
	check(dasher._state == dasher.State.DASH, "then it charges")
	for i in 120:
		if dasher._state == dasher.State.CHASE:
			break
		dasher._physics_process(DT)
	check(dasher._state == dasher.State.CHASE and dasher._action_cd > 0.0, "the charge ends and goes on cooldown")
	check(dasher.global_position.x < -Balance.DASH_OVERSHOOT * 0.8 and absf(dasher.global_position.y) < 1.0,
		"the charge runs straight past where the player stood, ended at %s" % [dasher.global_position])
	game.free()


func test_knockback_and_pull_do_not_bend_a_charge() -> void:
	var game = _new_game()
	var dasher = _spawn(game, "dasher", Vector2(200, 0))
	dasher._action_cd = 0.0
	dasher._physics_process(DT)
	var at: Vector2 = dasher.global_position
	dasher.take_damage(1, Vector2.UP, 50.0)
	dasher.pull(Vector2.DOWN, 30.0)
	check(dasher.global_position.is_equal_approx(at), "an enemy winding up is not pushed or pulled")
	var chaser = _spawn(game, "tri", Vector2(300, 100))
	at = chaser.global_position
	chaser.take_damage(1, Vector2.UP, 50.0)
	check(chaser.global_position.is_equal_approx(at + Vector2.UP * 50.0), "a chasing enemy is knocked back")
	game.free()


func test_battery_fires_a_fan_centred_on_the_player() -> void:
	var game = _new_game()
	var battery = _spawn(game, "battery", Vector2(300, 0))
	battery._action_cd = 0.0
	battery._physics_process(DT)
	check(battery._state == battery.State.WINDUP, "in range and off cooldown, a shooter starts its wind-up")
	for i in int(Balance.SHOT_WINDUP / DT) + 2:
		battery._physics_process(DT)
	var shots: Array = game.get_tree().get_nodes_in_group("enemy_shots")
	check(shots.size() == 3, "a battery fires three shots, got %d" % shots.size())
	if shots.size() == 3:
		check((shots[1].direction as Vector2).is_equal_approx(Vector2.LEFT), "the middle shot aims at the player")
		check(is_equal_approx((shots[0].direction as Vector2).angle_to(shots[2].direction), 2.0 * Balance.SHOT_FAN), "the outer shots spread by the fan angle")
	check(battery._state == battery.State.CHASE and battery._action_cd > 0.0, "after firing it goes back to chasing, on cooldown")
	game.free()


func test_enemy_shot_hurts_the_player_once_and_is_spent() -> void:
	var game = _new_game()
	var shot = load("res://scripts/enemy_shot.gd").new()
	shot.direction = Vector2.LEFT
	shot.damage = 7
	game.world.add_child(shot)
	shot.global_position = Vector2(40, 0)
	for i in 30:
		if shot.is_queued_for_deletion():
			break
		shot._physics_process(DT)
	check(game.player.hp == game.player.max_hp - 7 and shot.is_queued_for_deletion(), "a shot that reaches the player hurts and disappears")
	var late = load("res://scripts/enemy_shot.gd").new()
	game.world.add_child(late)
	late._age = Balance.SHOT_LIFETIME
	late._physics_process(DT)
	check(late.is_queued_for_deletion(), "a shot that never lands expires")
	game.free()


func test_round_clock_and_spawns_tick_with_the_simulation() -> void:
	var game = _new_game()
	game.elapsed = 10.0
	game.spawner.trickle_cd = 0.05
	game.spawner.ring_cd = 100.0
	game._process(5.0)
	check(game.elapsed == 10.0 and game._enemy_count() == 0, "a rendered frame, however long, does not move the clock or spawn")
	game._physics_process(DT)
	check(is_equal_approx(game.elapsed, 10.0 + DT), "each simulation tick moves the clock by its own step")
	for i in 5:
		game._physics_process(DT)
	check(game._enemy_count() > 0 and game.spawner.trickle_cd > 0.0, "spawns come due on simulation ticks")
	game.free()


func test_stun_holds_a_wind_up_until_it_ends() -> void:
	var game = _new_game()
	var battery = _spawn(game, "battery", Vector2(300, 0))
	battery._action_cd = 0.0
	battery._physics_process(DT)
	battery.apply_stun(Balance.STRIKE_STUN)
	for i in int(Balance.STRIKE_STUN / DT) - 1:
		battery._physics_process(DT)
	check(battery._state == battery.State.WINDUP and game.get_tree().get_nodes_in_group("enemy_shots").is_empty(),
		"a stunned shooter does not finish its wind-up")
	for i in int(Balance.SHOT_WINDUP / DT) + 4:
		battery._physics_process(DT)
	check(game.get_tree().get_nodes_in_group("enemy_shots").size() == 3, "once the stun ends the wind-up picks up and the shots go out")
	var dasher = _spawn(game, "dasher", Vector2(0, 200))
	dasher._action_cd = 0.0
	dasher._physics_process(DT)
	dasher.apply_stun(2.0)
	for i in 60:
		dasher._physics_process(DT)
	check(dasher._state == dasher.State.WINDUP, "a stunned dasher stays in its wind-up")
	for i in int(1.0 / DT) + int(Balance.DASH_WINDUP / DT) + 4:
		dasher._physics_process(DT)
	check(dasher._state != dasher.State.WINDUP, "and charges once the stun and the rest of the wind-up have passed")
	game.free()


# --- Spawn pressure and low-HP kits (T-20261212-003) ---

func test_spawn_pressure_has_a_clock_floor_and_a_capped_score_share() -> void:
	check(is_equal_approx(Balance.spawn_pressure(100.0, 0), 100.0 * Balance.TOUGH_TIME_SHARE), "with no score, pressure is the clock's share")
	check(Balance.spawn_pressure(100.0, 30000) > Balance.spawn_pressure(100.0, 0), "score raises the pressure")
	check(Balance.spawn_pressure(60.0, 0) > Balance.spawn_pressure(30.0, 0), "the floor rises with the clock")
	var top := Balance.spawn_pressure(Balance.TIME_LIMIT, 100000000)
	check(is_equal_approx(top, Balance.TIME_LIMIT * Balance.TOUGH_TIME_SHARE + Balance.SCORE_TOUGH_MAX), "the toughness score share is capped, got %.1f" % top)
	var crowd := Balance.spawn_density(Balance.TIME_LIMIT, 100000000)
	check(is_equal_approx(crowd, Balance.TIME_LIMIT * Balance.DENSITY_TIME_SHARE + Balance.SCORE_SPAWN_MAX), "the numbers score share is capped, got %.1f" % crowd)
	# Kind weights must still leave triangles at the highest pressure a run can reach.
	var tri := 0
	for i in 4000:
		if Balance.pick_enemy_kind(top) == "tri":
			tri += 1
	check(tri > 0, "kind weights sum to 1 or more at the top pressure")
	check(Balance.trickle_interval(crowd) < Balance.trickle_interval(Balance.TIME_LIMIT * Balance.DENSITY_TIME_SHARE),
		"a high score brings packs faster than the floor alone")


func test_weak_runs_meet_milder_enemies() -> void:
	var game = _new_game()
	game.elapsed = 150.0
	game.score = 0
	var mild = _spawn_plain(game, "penta")
	game.score = 200000
	var fierce = _spawn_plain(game, "penta")
	check(mild.max_hp < fierce.max_hp and mild.speed < fierce.speed, "a low score spawns softer, slower enemies (hp %d vs %d)" % [mild.max_hp, fierce.max_hp])
	game.free()


func _spawn_plain(game, kind: String):
	game.spawner.spawn_enemy(kind, Vector2(400, 0))
	var enemies: Array = game.get_tree().get_nodes_in_group("enemies")
	return enemies[enemies.size() - 1]


func test_low_hp_makes_kits_more_likely_up_to_a_cap() -> void:
	check(Balance.heal_drop_mult(100, 100) == 1.0, "full HP drops kits at the base rate")
	check(Balance.heal_drop_mult(int(100 * Balance.HEAL_LOW_HP_START), 100) == 1.0, "the boost starts below HEAL_LOW_HP_START")
	check(is_equal_approx(Balance.heal_drop_mult(0, 100), Balance.HEAL_LOW_HP_MULT), "at 0 HP the boost is HEAL_LOW_HP_MULT")
	check(Balance.heal_drop_mult(20, 100) > Balance.heal_drop_mult(40, 100), "lower HP means a higher chance")
	# With the field already holding HEAL_LOW_HP_FIELD kits, a low-HP kill rolls at the base rate.
	var game = _new_game()
	game.player.hp = 1
	seed(7)
	var drops := 0
	for i in 400:
		var before: int = game.get_tree().get_nodes_in_group("heals").size()
		game._on_enemy_died(Vector2(2000, float(i) * 50.0), 1, 0)
		if game.get_tree().get_nodes_in_group("heals").size() > before:
			drops += 1
		if game.get_tree().get_nodes_in_group("heals").size() >= Balance.HEAL_LOW_HP_FIELD:
			break
	check(drops == Balance.HEAL_LOW_HP_FIELD, "low HP fills the field up to the cap, got %d" % drops)
	var capped := 0
	for i in 2000:
		var before: int = game.get_tree().get_nodes_in_group("heals").size()
		game._on_enemy_died(Vector2(3000, float(i) * 50.0), 1, 0)
		if game.get_tree().get_nodes_in_group("heals").size() > before:
			capped += 1
	var base := 2000.0 * Balance.HEAL_DROP_PER_XP
	check(float(capped) < base * 2.0, "past the cap kits drop near the base rate (%d drops, base ~%d)" % [capped, int(base)])
	game.free()


# --- Boss (T-20261212-003) ---

func _boss_game():
	var game = _new_game()
	game.elapsed = Balance.TIME_LIMIT
	game._spawn_boss()
	var boss = game.boss
	boss.global_position = game.player.global_position + Vector2(0, -Balance.BOSS_KEEP_DISTANCE)
	return game


func _finish_entry(game) -> void:
	game.boss._stage_time = Balance.BOSS_ENTER_TIME
	game.boss._physics_process(DT)


func test_boss_enters_guarded_then_opens_its_pods() -> void:
	var game = _boss_game()
	var boss = game.boss
	check(boss.pods.size() == Balance.BOSS_POD_COUNT, "the boss has %d pods" % Balance.BOSS_POD_COUNT)
	for pod in boss.pods:
		check(not pod.is_in_group("enemies"), "pods cannot be targeted while the boss enters")
	_finish_entry(game)
	check(boss.stage == boss.Stage.ARMOR, "after its entry the boss fights in armour")
	for pod in boss.pods:
		check(pod.is_in_group("enemies"), "pods are targets once the fight starts")
	check(not boss.core.is_in_group("enemies") and boss.core.is_in_group("boss_parts"), "the armoured core is a body, not a target")
	var hp: int = boss.core.hp
	boss.core.take_damage(500, Vector2.ZERO)
	check(boss.core.hp == hp and boss.core.alive, "the armoured core takes no damage")
	game.free()


func test_breaking_every_pod_transforms_the_core() -> void:
	var game = _boss_game()
	var boss = game.boss
	_finish_entry(game)
	var score: int = game.score
	for i in boss.pods.size():
		check(boss.stage == boss.Stage.ARMOR, "the boss stays armoured while a pod remains")
		boss.pods[i].take_damage(Balance.BOSS_POD_HP, Vector2.ZERO)
	check(game.score == score + Balance.BOSS_POD_COUNT * Balance.BOSS_PART_SCORE, "each broken pod scores BOSS_PART_SCORE")
	check(boss.live_pods().is_empty() and boss.stage == boss.Stage.TRANSFORM, "with no pods left the core transforms")
	check(boss.core.shape == "wing" and boss.core.guarded, "the core changes form and stays shielded while it transforms")
	check(boss.core.sides % 2 == 1, "the bare core keeps an odd number of corners")
	boss._stage_time = Balance.BOSS_TRANSFORM_TIME
	boss._physics_process(DT)
	check(boss.stage == boss.Stage.CORE and not boss.core.guarded and boss.core.is_in_group("enemies"), "after transforming the core is open to attack")
	boss.core.take_damage(Balance.BOSS_CORE_HP, Vector2.ZERO)
	check(game.phase == game.Phase.GAME_OVER and game.cleared, "breaking the core clears the run")
	game.free()


# Left behind, the armoured boss closes in faster than the fastest player, and only turns heavy again once near (T-20261228-006).
func test_armoured_boss_catches_up_when_left_behind() -> void:
	var game = _boss_game()
	var boss = game.boss
	_finish_entry(game)
	var top_speed: float = (Balance.PASSIVES["move"]["speed"] as Array).max()
	check(Balance.BOSS_HURRY_SPEED > top_speed, "the hurry beats the fastest player")
	var at: Vector2 = game.player.global_position
	boss.global_position = at + Vector2(Balance.BOSS_CATCH_UP - 10.0, 0.0)
	boss._physics_process(DT)
	check(not boss._hurrying, "inside BOSS_CATCH_UP the boss stays heavy")
	boss.global_position = at + Vector2(Balance.BOSS_CATCH_UP + 10.0, 0.0)
	var before: float = boss.global_position.distance_to(at)
	boss._physics_process(DT)
	check(before - boss.global_position.distance_to(at) > top_speed * DT, "past BOSS_CATCH_UP it closes in faster than the player can run")
	boss.global_position = at + Vector2(Balance.BOSS_HURRY_UNTIL + 50.0, 0.0)
	boss._physics_process(DT)
	check(boss._hurrying, "it keeps hurrying well inside BOSS_CATCH_UP")
	boss.global_position = at + Vector2(Balance.BOSS_HURRY_UNTIL - 5.0, 0.0)
	before = boss.global_position.distance_to(at)
	boss._physics_process(DT)
	check(not boss._hurrying and before - boss.global_position.distance_to(at) < Balance.BOSS_HEAVY_SPEED * DT * 1.5, "once near it is heavy again")
	game.free()


# Every boss outline must fill (a polygon that fails to triangulate logs an error each frame and fails the bots).
func test_boss_outlines_triangulate() -> void:
	var part = load("res://scripts/boss_part.gd").new()
	part.plate_orbit = 86.0
	part.plate_inner = 64.0
	part.plate_outer = 100.0
	part.plate_span = 0.74
	for shape in ["plate", "wing"]:
		part.shape = shape
		part.sides = 7
		for unfold in [0.0, 0.25, 0.5, 1.0]:
			part.unfold = unfold
			check(Geometry2D.triangulate_polygon(part.outline(45.0)).size() > 0, "boss outline %s fills at unfold %.2f" % [shape, unfold])
	part.free()


# The edge mark for a boss off screen: none while it is well inside, on the inner edge pointing at it otherwise.
func test_boss_mark_points_at_an_offscreen_boss() -> void:
	var Hud = load("res://scripts/ui/hud.gd")
	var centre := Vector2(640.0, 404.0)
	check(Hud.boss_mark_place(Vector2(800.0, 400.0), centre) == null, "no mark while the boss is on screen")
	var right: Array = Hud.boss_mark_place(Vector2(2000.0, 404.0), centre)
	check(is_equal_approx(right[0].x, 1280.0 - Hud.BOSS_MARK_MARGIN) and is_equal_approx(right[0].y, 404.0), "a boss far right puts the mark on the right edge, level with it")
	check(right[1].dot(Vector2.RIGHT) > 0.99, "the mark points at the boss")
	var up: Array = Hud.boss_mark_place(Vector2(640.0, -500.0), centre)
	check(up[0].y >= Hud.BOSS_MARK_FIELD.position.y, "a boss above stays under the top band")
	check(Hud.boss_mark_place(Vector2(1270.0, 404.0), centre) != null, "a boss right at the edge already gets a mark")


# Enemies launched by the armoured boss swing round to the far side of the player instead of coming straight in.
func test_boss_sortie_flanks_the_player() -> void:
	var game = _boss_game()
	var boss = game.boss
	_finish_entry(game)
	boss._launch_sortie()
	var launched: Array = []
	for enemy in game.get_tree().get_nodes_in_group("enemies"):
		if enemy.get("_sortie_time") != null and enemy._sortie_time > 0.0:
			launched.append(enemy)
	check(launched.size() > 0, "the boss launches enemies")
	var away: Vector2 = (game.player.global_position - boss.global_position).normalized()
	# Step each one only while it is still swinging round; afterwards it would simply chase.
	for i in int(Balance.BOSS_SORTIE_TIME / DT) + 2:
		for enemy in launched:
			if is_instance_valid(enemy) and enemy._sortie_time > 0.0:
				enemy._physics_process(DT)
	var behind := 0
	for enemy in launched:
		if is_instance_valid(enemy) and (enemy.global_position - game.player.global_position).normalized().dot(away) > 0.5:
			behind += 1
	check(behind * 2 >= launched.size(), "most launched enemies end up on the player's far side from the boss")
	game.free()


func test_boss_health_bar_tracks_every_part() -> void:
	var game = _boss_game()
	var boss = game.boss
	_finish_entry(game)
	check(is_equal_approx(boss.health_ratio(), 1.0), "a fresh boss is at full health")
	boss.pods[0].take_damage(Balance.BOSS_POD_HP, Vector2.ZERO)
	var total := float(Balance.BOSS_POD_HP * Balance.BOSS_POD_COUNT + Balance.BOSS_CORE_HP)
	check(is_equal_approx(boss.health_ratio(), 1.0 - float(Balance.BOSS_POD_HP) / total), "a broken pod takes its share off the bar")
	game.free()


func test_boss_parts_are_found_by_queries_but_never_pushed_or_leashed() -> void:
	var game = _boss_game()
	var boss = game.boss
	_finish_entry(game)
	var core = boss.core
	# The core is wider than ENEMY_MAX_RADIUS, so the grid alone could miss it at its edge.
	var edge: Vector2 = core.global_position + Vector2(Balance.BOSS_CORE_RADIUS + 2.0, 0.0)
	check(game.query_enemies(edge, 4.0).has(core), "a query at the core's edge finds it")
	var tri = _spawn(game, "tri", core.global_position)
	var before: Vector2 = core.global_position
	game._separate_enemies()
	check(core.global_position == before, "crowd separation never shoves the boss")
	boss.global_position = game.player.global_position + Vector2(2000, 0)
	var far: Vector2 = boss.pods[0].global_position
	game.spawner.leash_enemies()
	check(boss.pods[0].global_position == far, "the leash never teleports a boss part")
	tri.queue_free()
	game.free()


func test_boss_parts_shrug_off_crowd_control() -> void:
	var game = _boss_game()
	var boss = game.boss
	_finish_entry(game)
	var pod = boss.pods[0]
	var at: Vector2 = pod.position
	pod.pull(Vector2.RIGHT, 50.0)
	pod.apply_stun(2.0)
	pod.apply_slow(0.1, 2.0)
	check(pod.position == at and not pod.is_stunned(), "pulls, stuns and slows do not move or hold a pod")
	pod.apply_burn(10, 1.0)
	var hp: int = pod.hp
	for i in 40:
		pod._physics_process(DT)
	check(pod.hp < hp, "a burn still hurts a pod")
	game.free()


func test_drain_skips_guarded_boss_parts() -> void:
	var game = _boss_game()
	var boss = game.boss
	var p = game.player
	game._add_weapon("drain")
	var drain = game.weapons["drain"]
	drain.level = Balance.MAX_STAGE
	boss.global_position = p.global_position + Vector2(0, -200)
	p.hp = 60
	drain._cd = 0.0
	_run(game, drain, 0.5)
	check(drain.links.is_empty() and p.hp == 60, "while every part is guarded the drain neither links nor heals, hp %d" % p.hp)
	_finish_entry(game)
	boss.global_position = p.global_position + Vector2(0, -200)
	drain._cd = 0.0
	drain._physics_process(DT)
	check(drain.links.size() == 2, "in the armour stage the milestone still makes two links, got %d" % drain.links.size())
	for link in drain.links:
		check(link["target"] != boss.core, "no link goes to the guarded core")
	# Once open the core is a target like any other.
	boss.core.set_guarded(false)
	check(drain._nearest_enemies(boss.global_position, 10.0, 1, {}) == [boss.core], "an open core can be linked")
	game.free()


func test_boss_fight_keeps_a_thin_stream_of_enemies() -> void:
	var game = _boss_game()
	game.spawner.trickle_cd = 0.0
	game.spawner.ring_cd = 0.0
	for i in 600:
		game.spawner.update(DT)
	var count: int = game._enemy_count() - game.get_tree().get_nodes_in_group("boss_parts").filter(func(n): return n.is_in_group("enemies")).size()
	check(count > 0, "small packs keep coming during the boss fight")
	check(game._enemy_count() <= Balance.BOSS_ENEMY_CAP, "the boss fight caps the horde at BOSS_ENEMY_CAP, got %d" % game._enemy_count())
	game.free()


func test_spawn_density_floor_sits_above_toughness_floor() -> void:
	check(Balance.spawn_density(120.0, 0) > Balance.spawn_pressure(120.0, 0), "numbers keep a higher clock floor than kinds and toughness")
	check(Balance.spawn_density(0.0, 30000) > 0.0 and Balance.spawn_pressure(0.0, 30000) > 0.0, "score raises both")


func test_falling_to_the_boss_still_reads_as_reaching_it() -> void:
	ScoreStore.persist = false
	var game = _new_game()
	game.elapsed = Balance.TIME_LIMIT
	game._spawn_boss()
	game.boss_time = 20.0
	game.player.take_hit(9999)
	var title: String = game.game_over_layer.get_node("Root/Title").text
	check(title == game.tr("ボス到達"), "a death in the boss fight is titled as reaching the boss, got %s" % title)
	check(not game.cleared and float(game.scores.records[0]["time"]) >= Balance.TIME_LIMIT, "the record keeps a time past the round clock")
	game.free()
	var early = _new_game()
	early.elapsed = 50.0
	early.player.take_hit(9999)
	check(early.game_over_layer.get_node("Root/Title").text == early.tr("ゲームオーバー"), "an early death is a plain game over")
	early.free()


func test_waves_come_and_go() -> void:
	check(not Balance.in_wave(Balance.WAVES[0] - 1.0) and Balance.in_wave(Balance.WAVES[0] + 1.0), "a wave starts at its time")
	check(not Balance.in_wave(Balance.WAVES[0] + Balance.WAVE_TIME + 0.1), "a wave ends after WAVE_TIME")
	check(Balance.WAVES.back() + Balance.WAVE_TIME <= Balance.TIME_LIMIT, "every wave ends before the boss")
	var game = _new_game()
	game.elapsed = Balance.WAVES[0] + 0.5
	game.spawner.ring_cd = 100.0
	game.spawner.update(DT)
	check(game.spawner.ring_cd <= Balance.ring_interval(Balance.spawn_density(game.elapsed, game.score)), "a wave opens with a ring at once")
	game.free()


# --- Passive side effects (T-20261213-002): every passive needs a reason to be taken ---

func test_move_passive_dodges_only_on_the_move() -> void:
	var game = _new_game()
	var player = game.player
	player.dodge = 1.0
	player.velocity = Vector2(100, 0)
	var hp: int = player.hp
	check(player.take_hit(20) and player.hp == hp, "a certain dodge on the move should cost no HP")
	check(not player.take_hit(20), "a dodged hit still starts the invulnerability window")
	player._hurt_cd = 0.0
	player.velocity = Vector2.ZERO
	player.take_hit(20)
	check(player.hp < hp, "standing still never dodges")
	check(float(Balance.PASSIVES["move"]["dodge"][0]) == 0.0, "no dodge without the passive")
	game.free()


func test_regen_passive_speeds_up_at_low_hp() -> void:
	var game = _new_game()
	var player = game.player
	player.regen = 0.01
	player.hp = 90
	player._regenerate(10.0)
	check(player.hp == 100, "regen restores 1% of max HP per second above the low-HP line")
	player.hp = 20
	player._regen_carry = 0.0
	player._regenerate(1.0)
	check(player.hp == 20 + int(Balance.REGEN_LOW_MULT), "regen works faster at low HP, got %d" % player.hp)
	game.free()


func test_max_hp_passive_strikes_back_at_rammers() -> void:
	var game = _new_game()
	var player = game.player
	var enemy = _spawn(game, "tri", player.global_position + Vector2(10, 0))
	enemy.set_physics_process(false)
	game._separate_enemies()
	enemy.global_position = player.global_position + Vector2(10, 0)
	var before: int = enemy.hp
	player._hurt_cd = 0.0
	player._contact_damage(0.0)
	check(enemy.hp == before, "without the passive a ram costs the enemy nothing")
	game.passives["max_hp"] = Balance.MAX_STAGE
	game._apply_stats()
	player._hurt_cd = 0.0
	enemy.global_position = player.global_position + Vector2(10, 0)
	player._contact_damage(0.0)
	var expected := int(round(float(player.max_hp) * float(Balance.PASSIVES["max_hp"]["thorns"][Balance.MAX_STAGE])))
	check(before - enemy.hp == expected, "the rammer should take %d, took %d" % [expected, before - enemy.hp])
	game.free()


func test_growth_passive_adds_score_without_thickening_the_horde() -> void:
	var game = _new_game()
	game.passives["growth"] = Balance.MAX_STAGE
	game._apply_stats()
	game._on_enemy_died(Vector2.ZERO, 1, 100)
	var mult := float(Balance.PASSIVES["growth"]["score"][Balance.MAX_STAGE])
	check(game.score == int(round(100.0 * mult)), "growth should multiply kill points, got %d" % game.score)
	check(game.pressure_score() == 100, "the spawn pressure reads the score without the growth bonus")
	game.free()


func test_kills_during_the_boss_fight_score_nothing() -> void:
	var game = _new_game()
	game.passives["growth"] = Balance.MAX_STAGE
	game._apply_stats()
	game.elapsed = Balance.TIME_LIMIT
	game._spawn_boss()
	_finish_entry(game)
	game._on_enemy_died(Vector2.ZERO, 1, 100)
	check(game.score == 0 and game.kill_score == 0, "a small enemy scores nothing during the boss fight, got %d" % game.score)
	check(game.kills == 1, "the kill itself is still counted")
	check(game.pressure_score() == 100, "the spawn pressure still counts the kill, so the fight is as hard as before")
	game.boss.pods[0].take_damage(Balance.BOSS_POD_HP, Vector2.ZERO)
	check(game.score == Balance.BOSS_PART_SCORE, "a broken plate still scores")
	game.free()


func test_nothing_scores_after_the_run_is_decided() -> void:
	var game = _boss_game()
	_finish_entry(game)
	game._finish(false)
	var score: int = game.score
	var kills: int = game.kills
	game._on_enemy_died(Vector2.ZERO, 1, 100)
	game.boss.pods[0].take_damage(Balance.BOSS_POD_HP, Vector2.ZERO)
	check(game.score == score and game.kills == kills, "kills landing after the result leave the score on screen as recorded")
	game.free()


func test_low_hp_bar_keeps_pulsing_during_the_boss_fight() -> void:
	var game = _boss_game()
	game.player.hp = 10
	game.boss_time = 1.0
	game.hud_layer.refresh(game)
	var before: float = game.hud_layer._status._time
	game.boss_time = 1.5
	game.hud_layer.refresh(game)
	check(is_equal_approx(game.hud_layer._status._time - before, 0.5), "the HP bar's pulse runs on the boss clock too")
	game.free()


func test_prism_fades_on_a_kill_and_grows_a_new_beam_from_the_crystal() -> void:
	var game = _new_game()
	game._add_weapon("prism")
	var prism = game.weapons["prism"]
	var me: Vector2 = game.player.global_position
	var first = _spawn(game, "tri", me + Vector2(120, 0))
	first.hp = 2
	var second = _spawn(game, "tri", me + Vector2(0, 120))
	second.hp = 1
	prism._physics_process(DT)
	check(first.alive and second.alive, "nothing is burnt before the beam has reached it")
	_prism_reach(prism)
	check(not first.alive and second.alive, "the beam burns the tougher one when it gets there")
	check(prism.fades.size() == 1 and (prism.fades[0]["to"] as Vector2).is_equal_approx(me + Vector2(120, 0)),
		"the beam is left fading on the spot of its kill")
	prism._physics_process(DT)
	check(prism.beams[0]["target"] == second, "the beam picks the next target")
	check((prism.beams[0]["tip"] as Vector2).distance_to(prism.crystals[0]) < prism.BEAM_EXTEND * DT + 1.0,
		"the new beam starts again from the crystal instead of jumping across from the last target")
	check(second.alive, "the next target is not burnt before the new beam arrives")
	for step in int(prism.FADE_TIME / DT) + 2:
		prism._physics_process(DT)
	check(not second.alive, "the new beam finishes the next target once it arrives")
	for step in int(prism.FADE_TIME / DT) + 2:
		prism._physics_process(DT)
	check(prism.fades.is_empty(), "the left-behind beams fade out")
	game.free()


func test_prism_lets_go_of_a_target_something_else_finished() -> void:
	var game = _new_game()
	game._add_weapon("prism")
	var prism = game.weapons["prism"]
	var me: Vector2 = game.player.global_position
	var first = _spawn(game, "tri", me + Vector2(200, 0))
	var second = _spawn(game, "tri", me + Vector2(0, 200))
	second.hp = 500
	_prism_reach(prism)
	check(prism.beams[0]["target"] == first, "the beam is on the tougher one")
	# Another weapon kills it, and the engine frees it before the prism's next step.
	first.take_damage(first.hp, Vector2.ZERO, 0.0)
	first.free()
	prism._physics_process(DT)
	check(prism.fades.size() == 1, "the beam is left fading, as after the prism's own kill")
	if prism.fades.size() == 1:
		check((prism.fades[0]["to"] as Vector2).is_equal_approx(me + Vector2(200, 0)), "it fades on the spot where the target fell")
	check(prism.beams[0]["target"] == second, "the beam picks the next target")
	check((prism.beams[0]["tip"] as Vector2).distance_to(prism.crystals[0]) < prism.BEAM_EXTEND * DT + 1.0,
		"the new beam grows from the crystal instead of sliding across from the fallen target")
	game.free()


func test_prism_range_and_out_of_range_targets() -> void:
	var game = _new_game()
	game._add_weapon("prism")
	var prism = game.weapons["prism"]
	var me: Vector2 = game.player.global_position
	var far = _spawn(game, "tri", me + Vector2(Balance.PRISM_RANGE + 80.0, 0))
	check(prism.toughest_enemy() == null, "an enemy past PRISM_RANGE is not a target")
	far.global_position = me + Vector2(Balance.PRISM_RANGE - 20.0, 0)
	far.hp = 100000
	_prism_reach(prism)
	check(prism.beams[0]["target"] == far, "an enemy inside PRISM_RANGE is")
	far.global_position = me + Vector2(Balance.PRISM_RANGE * 1.2, 0)
	prism._physics_process(DT)
	check(prism.beams[0]["target"] == null and prism.fades.size() == 1, "a target that gets away is let go and its beam fades")
	game.free()


func test_prism_prefers_near_enemies_and_lets_go_of_far_ones() -> void:
	var game = _new_game()
	game._add_weapon("prism")
	var prism = game.weapons["prism"]
	var me: Vector2 = game.player.global_position
	var far = _spawn(game, "hepta", me + Vector2(Balance.PRISM_NEAR_RANGE + 80.0, 0))
	far.hp = 100000
	_prism_reach(prism)
	check(prism.beams[0]["target"] == far, "with nothing near, the beam reaches out to the far range")
	var near = _spawn(game, "tri", me + Vector2(Balance.PRISM_NEAR_RANGE - 60.0, 0))
	near.hp = 500
	check(prism.toughest_enemy() == near, "an enemy within the near range wins over a tougher far one")
	prism._physics_process(DT)
	check(prism.beams[0]["target"] == near, "a far target is let go once something comes near")
	check(prism.fades.size() == 1, "the beam on the far target is left fading")
	game.free()


func test_prism_milestone_adds_a_second_crystal_with_its_own_beam() -> void:
	var game = _new_game()
	game._add_weapon("prism")
	var prism = game.weapons["prism"]
	prism._physics_process(DT)
	check(prism.crystals.size() == 1, "one crystal below the milestone")
	prism.level = Balance.MILESTONE_STAGE
	for step in 120:
		prism._physics_process(DT)
	check(prism.crystals.size() == 2, "the milestone adds a second crystal")
	check(prism.crystals[0].distance_to(prism.crystals[1]) > prism.CRYSTAL_APART, "the two crystals float apart")
	var me: Vector2 = game.player.global_position
	var a = _spawn(game, "tri", me + Vector2(200, 0))
	var b = _spawn(game, "tri", me + Vector2(-200, 0))
	a.hp = 100000
	b.hp = 90000
	prism._physics_process(DT)
	for i in 2:
		check((prism.beams[i]["tip"] as Vector2).distance_to(prism.crystals[i]) < prism.BEAM_EXTEND * DT + 1.0,
			"beam %d should grow out of its own crystal" % i)
	game.free()


func test_tesseract_does_not_shove_boss_parts_off_the_boss() -> void:
	var game = _new_game()
	game.elapsed = Balance.TIME_LIMIT
	game._spawn_boss()
	game._add_weapon("tesseract")
	var cubes = game.weapons["tesseract"]
	cubes._cd = 999.0
	var core = game.boss.core
	var before: Vector2 = core.global_position
	cubes.cubes.append({"pos": before + Vector2(4, 0), "start": before, "dir": Vector2.RIGHT,
		"age": Balance.TESSERACT_SLIDE_TIME + 0.1, "life": 99.0, "phase": 0.0, "touched": {}})
	cubes._hold(cubes.cubes[0])
	check(core.global_position == before, "a cube resting on the boss must not move its core")
	var enemy = _spawn(game, "tri", before + Vector2(300, 0))
	game._separate_enemies()
	cubes.cubes[0]["pos"] = enemy.global_position + Vector2(4, 0)
	cubes._hold(cubes.cubes[0])
	check(enemy.global_position.distance_to(cubes.cubes[0]["pos"]) >= cubes.radius(), "ordinary enemies are still pushed out")
	game.free()


# --- Screen transition ---

# Runs the transition to its next step: the swap, or the end.
func _advance(transition) -> void:
	for i in 30:
		var was: bool = transition._covering
		transition._process(DT)
		if transition._covering != was or not transition.is_running():
			return


func test_transition_swaps_once_and_blocks_keys() -> void:
	ScoreStore.persist = false
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	var transition = game.transition
	check(not transition.is_running(), "a plain launch opens without a transition")
	_tap(game, KEY_SPACE)
	_tap(game, KEY_SPACE)
	_tap(game, KEY_DOWN)
	game.title_layer.start_requested.emit()
	check(transition.is_running() and game.phase == game.Phase.TITLE, "the title stays until the screen is covered")
	check(game.title_layer.cursor.selected == game.title_layer.get_node("Root/Start"), "keys do not move the selection behind the cover")
	check(transition._canvas.mouse_filter == Control.MOUSE_FILTER_STOP, "the cover also stops clicks and taps")
	_advance(transition)
	check(game.phase == game.Phase.TITLE and game.hud_layer.visible and not game.title_layer.visible, "the field is shown under the cover, not yet running")
	_tap(game, KEY_ESCAPE)
	_tap(game, KEY_SPACE)
	_advance(transition)
	check(not transition.is_running() and game.phase == game.Phase.PLAYING, "the run starts when the transition ends")
	_tap(game, KEY_ESCAPE)
	check(game.phase == game.Phase.PAUSED, "keys work again afterwards")
	game.free()


func test_switching_away_during_the_transition_pauses_the_new_run() -> void:
	ScoreStore.persist = false
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game._request_start()
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_advance(game.transition)
	_advance(game.transition)
	check(game.phase == game.Phase.PAUSED, "the run waits for the player to come back")
	game.free()


func test_transition_carries_over_a_reload() -> void:
	var script = load("res://scripts/ui/transition.gd")
	script.carry_over = true
	var layer = script.new()
	root.add_child(layer)
	check(layer.is_running() and not layer._covering and not script.carry_over, "a rebuilt scene opens covered, once")
	layer._process(10.0)
	check(layer.is_running(), "a slow frame does not skip the reveal")
	layer.free()
