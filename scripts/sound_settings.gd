extends RefCounted
## BGM and sound effects on / off. Each plays through its own audio bus, so muting a bus silences
## everything routed to it at once. Kept in user://settings.cfg next to the language.

const CONFIG_PATH := "user://settings.cfg"
const BGM_BUS := "BGM"
const SFX_BUS := "SFX"
const SECTION := "audio"


## The two buses come from default_bus_layout.tres. They have to exist before the game starts: a browser
## mixes the sounds itself and only learns of the buses that are in the layout at start-up, so sounds sent
## to a bus added later are never heard there. Adding them here is only a fallback for a missing layout.
static func setup(path := CONFIG_PATH) -> void:
	for bus in [BGM_BUS, SFX_BUS]:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	var config := ConfigFile.new()
	config.load(path)
	_set_on(BGM_BUS, bool(config.get_value(SECTION, "bgm_on", true)))
	_set_on(SFX_BUS, bool(config.get_value(SECTION, "sfx_on", true)))


static func is_on(bus: String) -> bool:
	var index := AudioServer.get_bus_index(bus)
	return index == -1 or not AudioServer.is_bus_mute(index)


## Flips one bus and saves it; an empty `path` saves nothing (automated runs).
static func toggle(bus: String, path := CONFIG_PATH) -> void:
	var on := not is_on(bus)
	_set_on(bus, on)
	if path.is_empty():
		return
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(SECTION, "bgm_on" if bus == BGM_BUS else "sfx_on", on)
	config.save(path)


static func _set_on(bus: String, on: bool) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index != -1:
		AudioServer.set_bus_mute(index, not on)
