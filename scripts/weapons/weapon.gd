extends Node2D

const Palette := preload("res://scripts/palette.gd")
const Balance := preload("res://scripts/balance.gd")
const PlayerScript := preload("res://scripts/player.gd")
const Audio := preload("res://scripts/audio.gd")
const SoftDraw := preload("res://scripts/soft_draw.gd")
# How fast the drawn end of a held beam sweeps across to a new target (pixels per second). Picture only:
# the hits follow the target at once.
const BEAM_SWEEP := 2400.0
# How many candidate spots densest_spot() weighs at most.
const DENSEST_SAMPLES := 32

var id := ""
var level := 1
var player: PlayerScript
var game: Node
var fx: Node


func setup(weapon_id: String, owner_player: PlayerScript) -> void:
	id = weapon_id
	player = owner_player


func _ready() -> void:
	game = get_tree().get_first_node_in_group("game")
	fx = get_tree().get_first_node_in_group("fx")


func is_special() -> bool:
	return level >= Balance.SPECIAL_STAGE


func is_milestone() -> bool:
	return level >= Balance.MILESTONE_STAGE


func stat(key: String) -> Variant:
	var values: Array = Balance.WEAPONS[id][key]
	return values[clampi(level, 1, Balance.MAX_STAGE) - 1]


func damage_of(base: Variant) -> int:
	return maxi(1, int(round(float(base) * float(player.damage_mult))))


func cooldown_of(base: Variant) -> float:
	return float(base) * float(player.cooldown_mult)


func area_of(base: Variant) -> float:
	return float(base) * float(player.area_mult)


func world() -> Node2D:
	return player.world


func nearest_enemy(max_dist: float = INF) -> Node2D:
	var best: Node2D = null
	var best_dist := max_dist * max_dist
	var origin := player.global_position
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node2D
		var dist := origin.distance_squared_to(enemy.global_position)
		if dist < best_dist:
			best_dist = dist
			best = enemy
	return best


# Grid queries also return the boss's guarded parts, which take no damage. Those stay out of the "enemies"
# group (see boss_part.gd), so weapons that pick single targets from a query skip them with this.
func is_target(node: Node) -> bool:
	return node.is_in_group("enemies")


func enemies_in_circle(at: Vector2, radius: float) -> Array:
	var result: Array = []
	for node in game.query_enemies(at, radius + Balance.ENEMY_QUERY_MARGIN):
		if not is_instance_valid(node) or not node.alive:
			continue
		var reach: float = radius + float(node.radius)
		if at.distance_squared_to(node.global_position) <= reach * reach:
			result.append(node)
	return result


# Where enemies crowd the most: the enemy within `reach` of the player that has the most others within
# `radius` of it. Spots closer than `spacing` to one in `avoid` are skipped. Returns null when nothing fits.
# Counting the crowd around every enemy grows with the square of the horde, so past DENSEST_SAMPLES
# candidates only an even spread of them is tried: in a crowd that size some sample always sits in the thick of it.
# `min_reach` keeps spots at least that far from the player (a safety zone round the ship).
func densest_spot(reach: float, radius: float, avoid: Array = [], spacing := 0.0, min_reach := 0.0) -> Variant:
	var origin := player.global_position
	var candidates := PackedVector2Array()
	for node in get_tree().get_nodes_in_group("enemies"):
		var at: Vector2 = node.global_position
		var dist_sq := origin.distance_squared_to(at)
		if dist_sq > reach * reach or dist_sq < min_reach * min_reach:
			continue
		var taken := false
		for other: Vector2 in avoid:
			if other.distance_squared_to(at) < spacing * spacing:
				taken = true
				break
		if not taken:
			candidates.append(at)
	var best: Variant = null
	var best_count := 0
	var step := maxf(1.0, float(candidates.size()) / float(DENSEST_SAMPLES))
	var pick := 0.0
	while int(pick) < candidates.size():
		var at := candidates[int(pick)]
		pick += step
		var count := 0
		for near in game.query_enemies(at, radius):
			if is_instance_valid(near) and near.alive and at.distance_squared_to(near.global_position) <= radius * radius:
				count += 1
		if count > best_count:
			best_count = count
			best = at
	return best
