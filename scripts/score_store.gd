extends RefCounted

# Top runs, best first, kept in user://save.cfg.
const SAVE_PATH := "user://save.cfg"
const MAX_RECORDS := 10
# Where saves lived while the project was called "TestGame" (relative to OS.get_data_dir()).
const LEGACY_PATH := "Godot/app_userdata/TestGame/save.cfg"

# Automated runs turn this off (or pass "nosave") so they never touch the player's record.
static var persist := true

# Each entry is {score, date, cleared, time}.
var records: Array = []
var best := 0
var path := SAVE_PATH
var legacy_path := OS.get_data_dir().path_join(LEGACY_PATH)


func load_saved() -> void:
	if OS.get_cmdline_user_args().has("nosave"):
		persist = false
	if not persist:
		return
	# Copied rather than moved, so the old file stays as a backup.
	if not FileAccess.file_exists(path) and FileAccess.file_exists(legacy_path):
		DirAccess.copy_absolute(legacy_path, ProjectSettings.globalize_path(path))
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	records = clean_records(cfg.get_value("score", "records", []))
	var legacy := int(cfg.get_value("score", "best", 0))
	if records.is_empty() and legacy > 0:
		records = [{"score": legacy, "date": "", "cleared": false, "time": 0.0}]
	if not records.is_empty():
		best = int(records[0]["score"])


# Keeps only well-formed entries, so a damaged or hand-edited save can never break the ranking or the result screen.
static func clean_records(saved: Variant) -> Array:
	var clean: Array = []
	if not (saved is Array):
		return clean
	for entry: Variant in saved:
		if not (entry is Dictionary) or not (typeof(entry.get("score")) in [TYPE_INT, TYPE_FLOAT]):
			continue
		clean.append({
			"score": int(entry["score"]),
			"date": str(entry.get("date", "")),
			"cleared": bool(entry.get("cleared", false)) if typeof(entry.get("cleared", false)) == TYPE_BOOL else false,
			"time": float(entry.get("time", 0.0)) if typeof(entry.get("time", 0.0)) in [TYPE_INT, TYPE_FLOAT] else 0.0,
		})
	return clean.slice(0, MAX_RECORDS)


func save() -> void:
	if not persist:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("score", "best", best)
	cfg.set_value("score", "records", records)
	cfg.save(path)


# Inserts a run into the ranking and returns its 0-based rank, or -1 if it missed the list.
func record(score: int, cleared: bool, time: float) -> int:
	var rank := records.size()
	for i in records.size():
		if score > int(records[i]["score"]):
			rank = i
			break
	if rank >= MAX_RECORDS:
		return -1
	var date := Time.get_datetime_string_from_system(false, true).substr(0, 16)
	records.insert(rank, {"score": score, "date": date, "cleared": cleared, "time": time})
	records.resize(mini(records.size(), MAX_RECORDS))
	best = int(records[0]["score"])
	save()
	return rank
