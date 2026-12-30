extends RefCounted

# --- Player ---
const PLAYER_MAX_HP := 100
const HURT_INTERVAL := 0.4
const CONTACT_STACK := 3
const BULLET_SPEED := 560.0
const BASE_MAGNET := 140.0

# --- Round: survive TIME_LIMIT, then the boss arrives; beating it clears the run ---
const TIME_LIMIT := 240.0
const LAST_SPURT := 30.0
const LAST_SPURT_SPAWN := 1.0
const CLEAR_BONUS := 3000
const HP_BONUS_PER_POINT := 20
# Beating the boss: a flat bonus, plus points for every second under BOSS_PAR_TIME.
const BOSS_BONUS := 5000
const BOSS_PAR_TIME := 120.0
const BOSS_TIME_BONUS_PER_SEC := 50
# Each armour pod broken off the boss.
const BOSS_PART_SCORE := 500

# --- Boss: fixed strength. Five armour plates guard the core; once they are gone the core transforms and fights alone ---
# Five plates (odd, like every enemy shape; owner 2026-12-13). Their total health is the same as the four had.
const BOSS_POD_COUNT := 5
const BOSS_POD_HP := 1760
const BOSS_CORE_HP := 5500
const BOSS_POD_RADIUS := 32.0
const BOSS_CORE_RADIUS := 60.0
# Distance from the core's centre to each pod's, and how fast the ring of pods turns (rad/s).
const BOSS_POD_ORBIT := 104.0
const BOSS_POD_SPIN := 0.1575
const BOSS_ENTER_TIME := 2.0
const BOSS_TRANSFORM_TIME := 1.4
const BOSS_SPEED := 60.0
# The boss hangs about this far from the player, drifting sideways; past BOSS_CATCH_UP it hurries back.
const BOSS_KEEP_DISTANCE := 250.0
const BOSS_DRIFT := 35.0
const BOSS_CATCH_UP := 750.0
const BOSS_CONTACT_DAMAGE := 30
const BOSS_POD_CONTACT_DAMAGE := 14
const BOSS_SHOT_DAMAGE := 20
# Armour stage: the pods take turns firing a fan of three at the player.
const BOSS_POD_SHOT_INTERVAL := 1.8
const BOSS_POD_FAN := 5
# Boss shots fly faster than the horde's (SHOT_SPEED), so its attacks have to be dodged, not just walked away from.
const BOSS_SHOT_SPEED := 270.0
# Kits drop at this share of their usual rate during the fight, so it is won on the build, not on repairs.
const BOSS_HEAL_SHARE := 0.3
# Core stage: a ring of shots, and a telegraphed charge.
const BOSS_RING_INTERVAL := 2.6
const BOSS_RING_SHOTS := 22
# Between rings the core also fires an aimed fan of five.
const BOSS_CORE_FAN_INTERVAL := 1.6
const BOSS_DASH_WINDUP := 0.9
const BOSS_DASH_SPEED := 760.0
const BOSS_DASH_OVERSHOOT := 220.0
# The armoured boss launches small enemies that swing round to the player's far side.
const BOSS_SORTIE_INTERVAL := 6.0
const BOSS_SORTIE_COUNT := 5
const BOSS_SORTIE_TIME := 3.5
const BOSS_SORTIE_REACH := 210.0
const BOSS_SORTIE_SPEED := 300.0
# The runway lights on the plates (the three bars) run outwards this long before a launch; enemies leave
# from the outer end of a runway.
const BOSS_SORTIE_WARN := 0.7
# Armour is heavy and slow; the bare core is quick and circles the player.
const BOSS_HEAVY_SPEED := 36.0
const BOSS_HEAVY_DRIFT := 16.0
# Left behind (past BOSS_CATCH_UP), the armoured boss hurries at this speed, above the player's top speed, until it
# is within BOSS_HURRY_UNTIL, then turns heavy again. Stopping any sooner would park it just off screen.
const BOSS_HURRY_SPEED := 350.0
const BOSS_HURRY_UNTIL := 300.0
const BOSS_SWIFT_SPEED := 190.0
const BOSS_SWIFT_ORBIT := 210.0
const BOSS_SWIFT_DASH_INTERVAL := 3.2
# XP dropped by each pod and by the core.
const BOSS_POD_XP := 20
const BOSS_CORE_XP := 60
# Level-ups after everything is maxed: heal if hurt, otherwise this many points.
const OVERFLOW_SCORE := 500

# --- Slots and stages: owning an item starts it at Lv1; weapons go to Lv5 then a Lv6 special, passives stop at Lv5 ---
const MAX_WEAPONS := 4
const MAX_PASSIVES := 4
const MAX_STAGE := 5
const SPECIAL_STAGE := 6
const HEAL_AMOUNT := 35
# After a level-up pick the fight restarts at this speed and reaches full speed over this many real seconds.
const LEVEL_UP_EASE_FROM := 0.1
const LEVEL_UP_EASE_TIME := 0.4
# Small repair kits dropped by enemies: the chance per kill grows with the enemy's XP. Like gems they stay until taken,
# with a cap so they never litter the arena.
const HEAL_DROP_PER_XP := 0.01
const HEAL_MAX_ON_FIELD := 30
const HEAL_PICKUP := 8
# Points for a kit picked up at full HP.
const HEAL_SCORE := 50
# Below this share of max HP kits drop more often, up to HEAL_LOW_HP_MULT times at 0 HP. The extra chance stops
# while HEAL_LOW_HP_FIELD kits already lie around, so a struggling run is helped without being flooded.
const HEAL_LOW_HP_START := 0.6
const HEAL_LOW_HP_MULT := 6.0
const HEAL_LOW_HP_FIELD := 4

# "stats" entries are [key, level-up text, short label for the library table].

# --- Passives: arrays are indexed by stage, so index 0 is the value before the passive is taken ---
const PASSIVE_ORDER := ["attack", "rate", "move", "magnet", "max_hp", "regen", "area", "armor", "growth", "shard"]
const PASSIVES := {
	"attack": {
		"name": "攻撃力",
		"damage": [1.0, 1.18, 1.36, 1.55, 1.75, 2.0],
		"stats": [["damage", "全武器のダメージが増加", "ダメージ倍率"]],
	},
	"rate": {
		"name": "攻撃速度",
		"cooldown": [1.0, 0.9, 0.82, 0.75, 0.68, 0.62],
		"stats": [["cooldown", "全武器の攻撃速度が上昇", "攻撃速度倍率"]],
	},
	"move": {
		"name": "移動速度",
		"speed": [230.0, 245.0, 260.0, 275.0, 290.0, 310.0],
		# Chance that a hit taken while moving misses.
		"dodge": [0.0, 0.05, 0.1, 0.15, 0.2, 0.25],
		"stats": [["speed", "移動速度が増加", "移動速度倍率"], ["dodge", "移動中、攻撃をかわす確率が上昇", "回避率（移動中）"]],
	},
	"magnet": {
		"name": "回収範囲",
		"magnet": [BASE_MAGNET, 185.0, 230.0, 280.0, 340.0, 420.0],
		"stats": [["magnet", "経験値と回復アイテムを引き寄せる範囲が拡大", "回収範囲倍率"]],
	},
	"max_hp": {
		"name": "最大HP",
		"max_hp": [PLAYER_MAX_HP, 115, 130, 150, 170, 200],
		# Share of max HP dealt back to every enemy whose ram lands.
		"thorns": [0.0, 0.1, 0.15, 0.2, 0.25, 0.3],
		"stats": [["max_hp", "最大HPが増加（増えた分だけ回復）", "最大HP倍率"], ["thorns", "体当たりしてきた敵に反撃", "反撃（最大HP比）"]],
	},
	"regen": {
		"name": "再生",
		# Fraction of max HP restored per second, so it grows with the max HP passive.
		"regen": [0.0, 0.004, 0.007, 0.01, 0.014, 0.018],
		"stats": [["regen", "毎秒、最大HPの一定割合を回復（HP30%以下で2倍）", "毎秒の回復割合"]],
	},
	"area": {
		"name": "効果範囲",
		"area": [1.0, 1.2, 1.4, 1.6, 1.8, 2.0],
		"stats": [["area", "爆発・波・刃などの範囲とレーザーの太さが拡大", "範囲倍率"]],
	},
	"armor": {
		"name": "装甲",
		# Fraction of incoming damage removed.
		"armor": [0.0, 0.1, 0.18, 0.26, 0.33, 0.4],
		"stats": [["armor", "受けるダメージを軽減", "被ダメージ倍率"]],
	},
	"growth": {
		"name": "成長",
		"xp": [1.0, 1.12, 1.25, 1.4, 1.55, 1.7],
		# Multiplier on kill points. The extra is kept out of the spawn pressure (game.pressure_score).
		"score": [1.0, 1.05, 1.1, 1.15, 1.2, 1.25],
		"stats": [["xp", "獲得経験値が増加", "経験値倍率"], ["score", "撃破スコアが増加", "撃破スコア倍率"]],
	},
	"shard": {
		"name": "破片",
		# Share of a defeated enemy's max HP dealt to each enemy a shard reaches.
		"ratio": [0.0, 0.12, 0.18, 0.24, 0.3, 0.38],
		"stats": [["ratio", "倒した敵が割れ、破片が近くの敵に当たる", "破片の威力（最大HP比）"]],
	},
}
# The regen passive works this much faster while HP is at or under this share of the maximum.
const REGEN_LOW_HP := 0.3
const REGEN_LOW_MULT := 2.0
const THORNS_KNOCK := 6.0
const BLASTER_SPECIAL_PIERCE := 3
# Weapons get a noticeable boost here, a step on the way to the special.
const MILESTONE_STAGE := 3

# --- Weapons: each stat array is indexed by level - 1 (Lv1..Lv5); the special keeps Lv5 stats ---
const STARTING_WEAPON := "blaster"
const WEAPON_ORDER := ["blaster", "homing", "orbit", "nova", "laser", "wings", "chain", "tesseract", "mine", "drain",
	"gravity", "prism", "shuttle", "strike", "burst"]
const WEAPONS := {
	"blaster": {
		"name": "ブラスター",
		"desc": "一番近い敵へ弾を連射する",
		"damage": [10, 13, 16, 20, 25],
		"interval": [0.30, 0.27, 0.24, 0.21, 0.18],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["interval", "攻撃速度が上昇", "攻撃速度（/秒）"]],
		"milestone": "マルチロック",
		"milestone_desc": "近い敵を2体まで同時に狙って撃つ",
		"special": "3連ロック・貫通弾",
		"special_desc": "近い敵を3体まで同時に狙い、弾が敵を3体まで貫通する",
	},
	"homing": {
		"name": "誘導弾",
		"desc": "近くの敵へ曲がりながら飛ぶミサイルを撃つ",
		"damage": [7, 10, 11, 13, 16],
		"count": [3, 4, 4, 5, 5],
		"interval": [1.2, 1.1, 1.0, 0.95, 0.85],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["count", "発射数が増加", "発射数"], ["interval", "攻撃速度が上昇", "攻撃速度（/秒）"]],
		"milestone": "貫通ミサイル",
		"milestone_desc": "ミサイルが敵を2体まで貫通する",
		"special": "爆裂弾",
		"special_desc": "発射数+1。命中時に爆発し、周囲の敵も巻き込む",
	},
	"orbit": {
		"name": "周回シールド",
		"desc": "自機の周りを回る刃が触れた敵を切り、敵の弾を消す",
		"damage": [7, 9, 11, 13, 16],
		"count": [2, 2, 3, 3, 4],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["count", "刃の数が増加", "刃の数"]],
		"milestone": "大型ブレード",
		"milestone_desc": "刃が大きくなり、当たる範囲が広がる",
		"special": "拡大リング",
		"special_desc": "刃+1。回転半径と速度が上がり、敵の弾を跳ね返して攻撃に変える",
	},
	"nova": {
		"name": "衝撃波",
		"desc": "定期的に自機から広がる波で周囲を攻撃する",
		"damage": [8, 10, 13, 16, 20],
		"radius": [110.0, 120.0, 135.0, 150.0, 165.0],
		"interval": [3.2, 3.0, 2.8, 2.6, 2.4],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["radius", "範囲が拡大", "半径"], ["interval", "攻撃速度が上昇", "攻撃速度（/秒）"]],
		"milestone": "減速波",
		"milestone_desc": "波に当たった敵の移動速度を一定時間下げる",
		"special": "電磁シールド",
		"special_desc": "電気が走るシールドを常に展開し、内側の敵を削りながら減速させ続ける",
	},
	"wings": {
		"name": "光の翼",
		"desc": "背後へ光の翼を広げ、後ろの敵を切り払う",
		"damage": [16, 21, 27, 34, 42],
		"reach": [130.0, 145.0, 160.0, 175.0, 190.0],
		"interval": [2.0, 1.85, 1.7, 1.55, 1.4],
		"feathers": [2, 2, 3, 3, 4],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["reach", "範囲が拡大", "射程"], ["interval", "攻撃速度が上昇", "攻撃速度（/秒）"], ["feathers", "羽根が増える", "羽根の数"]],
		"milestone": "前方なぎ払い",
		"milestone_desc": "羽ばたきの後、翼を振り抜いて前方もなぎ払う",
		"special": "常時展開",
		"special_desc": "光の翼を広げ続けて背後を削り、一定間隔で前方もなぎ払う",
	},
	"laser": {
		"name": "レーザー",
		"desc": "近い敵の方向へ、一直線に貫くビームを放つ",
		"damage": [24, 31, 40, 49, 60],
		"width": [16.0, 17.0, 19.0, 21.0, 23.0],
		"interval": [1.5, 1.35, 1.2, 1.1, 1.0],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["width", "ビームが太くなる", "太さ"], ["interval", "攻撃速度が上昇", "攻撃速度（/秒）"]],
		"milestone": "前後レーザー",
		"milestone_desc": "前と後ろの2方向に同時に照射する",
		"special": "十字レーザー",
		"special_desc": "4方向に同時に照射する",
	},
	"chain": {
		"name": "連鎖電撃",
		"desc": "近くの敵に雷を落とし、そこから近い敵へ枝分かれしながら連鎖させる",
		"damage": [10, 13, 16, 20, 25],
		"jumps": [8, 9, 10, 12, 14],
		"interval": [1.3, 1.2, 1.1, 1.05, 0.95],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["jumps", "連鎖する数が増加", "連鎖数"], ["interval", "攻撃速度が上昇", "攻撃速度（/秒）"]],
		"milestone": "連鎖強化",
		"milestone_desc": "連鎖する数が2増える",
		"special": "放電",
		"special_desc": "連鎖した敵の周りにも放電し、近くの敵を巻き込む",
	},
	"tesseract": {
		"name": "テセラクト",
		"desc": "進行方向へ4次元立方体を放つ。止まるまでは敵を押し出して削り、止まった後は敵と敵弾を通さない壁になる",
		"damage": [16, 21, 26, 32, 40],
		"life": [3.0, 3.5, 4.0, 4.5, 5.0],
		"interval": [2.4, 2.2, 2.0, 1.8, 1.6],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["life", "持続時間が伸びる", "持続時間"], ["interval", "発射速度が上昇", "発射速度（/秒）"]],
		"milestone": "二重展開",
		"milestone_desc": "鋭角のV字状に2個同時に放つ",
		"special": "共鳴",
		"special_desc": "止まった後も、触れた敵にダメージを与え続ける",
	},
	"mine": {
		"name": "設置機雷",
		"desc": "移動した跡に機雷を置く。敵が触れると爆発し、周囲を巻き込む",
		"damage": [18, 23, 29, 36, 44],
		"radius": [70.0, 75.0, 80.0, 88.0, 96.0],
		"interval": [1.2, 1.1, 1.0, 0.9, 0.8],
		"max": [5, 6, 7, 8, 10],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["radius", "爆発範囲が拡大", "爆発半径"], ["interval", "設置速度が上昇", "設置速度（/秒）"],
			["max", "設置上限が増加", "設置上限"]],
		"milestone": "炎上",
		"milestone_desc": "爆発に巻き込んだ敵が数秒間燃え、継続ダメージを受ける",
		"special": "延焼",
		"special_desc": "燃えている敵が倒れると、周りの敵に火が燃え移る",
	},
	"drain": {
		"name": "ドレインリンク",
		"desc": "HPを消費して最寄りの敵と光の線でつなぎ、削り続ける。与えたダメージの一部と撃破でHPを回復する",
		"damage": [4, 5, 7, 9, 12],
		"drain": [0.2, 0.25, 0.3, 0.35, 0.4],
		"interval": [1.8, 1.7, 1.6, 1.5, 1.4],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["drain", "吸収率が上昇", "吸収率"], ["interval", "攻撃速度が上昇", "攻撃速度（/秒）"]],
		"milestone": "二重リンク",
		"milestone_desc": "つないだ敵から、その近くの敵へもう1本つなぐ",
		"special": "連鎖吸収",
		"special_desc": "つないだ敵を倒すと、近くの敵へ線が自動で移る",
	},
	"gravity": {
		"name": "重力井戸",
		"desc": "敵が集まっている所に井戸を開き、周りの敵を引き寄せて削り続ける",
		"damage": [3, 4, 5, 6, 8],
		"radius": [90.0, 100.0, 110.0, 120.0, 130.0],
		"interval": [5.0, 4.7, 4.4, 4.1, 3.8],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["radius", "範囲が拡大", "半径"], ["interval", "攻撃速度が上昇", "攻撃速度（/秒）"]],
		"milestone": "崩壊",
		"milestone_desc": "消えるときに爆発し、集めた敵をまとめて攻撃する",
		"special": "特異点",
		"special_desc": "井戸が大きくなり、敵の弾も吸い込んで消す",
	},
	"prism": {
		"name": "プリズム",
		"desc": "一番HPの多い敵に光を集めて焼く。当て続けるほど威力が上がる",
		"damage": [6, 8, 9, 12, 15],
		# Damage multiplier reached after holding one target for PRISM_RAMP_TIME.
		"ramp": [2.0, 2.2, 2.5, 2.7, 3.0],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["ramp", "威力の上がり幅が増加", "最大倍率"]],
		"milestone": "分光",
		"milestone_desc": "HPの多い2体を同時に焼く",
		"special": "スペクトル",
		"special_desc": "焼き切った敵から光が弾け、周りの敵に飛び散る",
	},
	"shuttle": {
		"name": "シャトルキャノン",
		"desc": "近い敵へ光弾を撃ち出す。弾は敵を貫き、折り返して自機へ戻ってくる",
		"damage": [13, 17, 21, 26, 34],
		"range": [260.0, 280.0, 300.0, 320.0, 340.0],
		"interval": [1.35, 1.25, 1.15, 1.05, 1.0],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["range", "飛距離が伸びる", "飛距離"], ["interval", "攻撃速度が上昇", "攻撃速度（/秒）"]],
		"milestone": "二連装",
		"milestone_desc": "反対側にも同時にもう1発撃つ",
		"special": "即時再装填",
		"special_desc": "戻った弾を受け取った瞬間に撃ち返す。弾も大きくなる",
	},
	"strike": {
		"name": "サテライトレイ",
		"desc": "敵が一番集まっている所に印を付け、少し遅れて空から光を落とす",
		"damage": [30, 38, 48, 60, 75],
		"radius": [80.0, 86.0, 94.0, 102.0, 110.0],
		"interval": [4.0, 3.75, 3.5, 3.25, 3.0],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["radius", "範囲が拡大", "半径"], ["interval", "攻撃速度が上昇", "攻撃速度（/秒）"]],
		"milestone": "二点照射",
		"milestone_desc": "2番目に集まっている所にも同時に落とす",
		"special": "制圧射撃",
		"special_desc": "3か所に落とし、当たった敵を短時間しびれさせる",
	},
	"burst": {
		"name": "チャージバースト",
		"desc": "動いている間にエネルギーを溜め、立ち止まった瞬間に敵の多い方向へ一気に放つ",
		"damage": [45, 58, 72, 90, 110],
		# Seconds of movement for a full charge.
		"interval": [2.8, 2.6, 2.4, 2.2, 2.0],
		"stats": [["damage", "ダメージが増加", "ダメージ"], ["interval", "チャージが速くなる", "チャージ速度（/秒）"]],
		"milestone": "拡散",
		"milestone_desc": "放つ光の扇が広がる",
		"special": "二段チャージ",
		"special_desc": "満タンを超えてもう1段溜められ、放つと自機の周りの敵も弾き飛ばす",
	},
}
# Shards from the "shard" passive: how many enemies one defeat reaches, and how far.
const SHARD_COUNT := 3
const SHARD_RADIUS := 90.0
const SHARD_KNOCK := 4.0
# The well picks the densest group within this distance of the player.
const GRAVITY_RANGE := 420.0
# Wells never open this close to the player, so they do not drag a crowd onto the ship (owner 2026-12-13).
const GRAVITY_MIN_RANGE := 180.0
const GRAVITY_LIFE := 2.5
const GRAVITY_TICK := 0.25
# Pull reaches past the damage circle by this factor.
const GRAVITY_PULL_REACH := 1.6
# Pull speed: a flat part plus a share of the enemy's own speed, so fast enemies are still held.
const GRAVITY_PULL := 80.0
const GRAVITY_PULL_SHARE := 0.5
const GRAVITY_COLLAPSE_RATIO := 4.0
const GRAVITY_SPECIAL_RADIUS := 175.0
# The beam burns the toughest enemy within PRISM_NEAR_RANGE, the ones bearing down on the ship. Only when
# nothing is that close does it reach out to PRISM_RANGE (680 bot runs: clear rate of prism holders 43% -> 52%,
# owner 2026-12-18).
const PRISM_RANGE := 560.0
const PRISM_NEAR_RANGE := 340.0
const PRISM_TICK := 0.2
const PRISM_RAMP_TIME := 2.0
const PRISM_BURST_RADIUS := 80.0
const PRISM_BURST_RATIO := 5.0
const SHUTTLE_AIM_RANGE := 420.0
const SHUTTLE_SPEED := 720.0
const SHUTTLE_RETURN_SPEED := 900.0
const SHUTTLE_RETURN_ACCEL := 2600.0
const SHUTTLE_TURN_PAUSE := 0.08
const SHUTTLE_SIZE := 18.0
const SHUTTLE_SPECIAL_SIZE := 26.0
# Narrowed from 520 so strikes land on the crowds closing in, not past the screen edge (owner 2026-12-13).
const STRIKE_RANGE := 380.0
const STRIKE_DELAY := 0.7
const STRIKE_STUN := 0.6
# Extra strikes keep this many radii away from the ones already marked.
const STRIKE_SPACING := 2.0
const BURST_REACH := 320.0
const BURST_CONE := 0.35
const BURST_WIDE_CONE := 0.56
# A stop this long releases the charge; shorter gaps are just a change of direction.
const BURST_STOP_TIME := 0.08
# Seconds the spray takes to reach the end of the fan; enemies are hit as it gets to them.
const BURST_TRAVEL := 0.26
const BURST_MIN_CHARGE := 0.25
# A full charge held this long goes off by itself, so the weapon still works for a player who never stops.
const BURST_AUTO := 2.0
const BURST_OVERCHARGE := 2.0
const BURST_RING := 110.0
const BURST_RING_RATIO := 0.5
const CHAIN_RANGE := 380.0
const CHAIN_JUMP := 200.0
# Every enemy struck passes the bolt on to this many others; the damage falls off once per generation.
const CHAIN_FORK := 2
const CHAIN_FALLOFF := 0.95
const CHAIN_MILESTONE_JUMPS := 2
const CHAIN_DISCHARGE_RADIUS := 60.0
const CHAIN_DISCHARGE_RATIO := 0.5
const CHAIN_SHOW := 0.25
const TESSERACT_MAX := 6
const TESSERACT_RADIUS := 26.0
const TESSERACT_RANGE := 200.0
const TESSERACT_SLIDE_TIME := 0.6
const TESSERACT_TRIGGER := 320.0
const TESSERACT_SPREAD := 0.25
const TESSERACT_HIT_TICK := 0.25
const TESSERACT_REST_TICK := 0.4
const TESSERACT_REST_RATIO := 0.8
const MINE_LIFETIME := 8.0
const MINE_ARM_TIME := 0.3
const MINE_TRIGGER := 24.0
const MINE_SPACING := 36.0
const MINE_BURN_TIME := 3.0
const MINE_BURN_TICK := 0.5
const MINE_BURN_RATIO := 0.12
const MINE_SPREAD_RADIUS := 90.0
const MINE_SPREAD_COUNT := 3
const DRAIN_COST := 3
const DRAIN_MIN_HP := 20
const DRAIN_RANGE := 260.0
const DRAIN_BREAK := 340.0
const DRAIN_TIME := 1.5
const DRAIN_TICK := 0.2
const DRAIN_KILL_HEAL := 3.0
const DRAIN_JUMP := 180.0
const MISSILE_SPEED := 380.0
const MISSILE_TURN := 7.5
const MISSILE_TURN_START := 1.6
const HOMING_RANGE := 460.0
const HOMING_BURST_GAP := 0.06
const MISSILE_BLAST_RADIUS := 64.0
const MISSILE_BLAST_RATIO := 0.6
const ORBIT_RADIUS := 78.0
const ORBIT_SPEED := 3.2
const ORBIT_SPECIAL_RADIUS := 112.0
const ORBIT_SPECIAL_SPEED := 4.2
const ORBIT_HIT_COOLDOWN := 0.5
const NOVA_EXPAND := 0.35
# Shared by the always-on specials (ring of light, deployed wings).
const AURA_TICK := 0.25
const AURA_DAMAGE_RATIO := 0.35
const AURA_KNOCKBACK := 3.0
const RING_RADIUS := 165.0
const WINGS_SPECIAL_REACH := 215.0
const WINGS_SPECIAL_TICK := 0.2
const WINGS_SPECIAL_RATIO := 0.5
const WINGS_CONE := 1.25
const WINGS_SWEEP_RATIO := 1.2
const WINGS_SWEEP_REACH := 1.1
const WINGS_CROSS_RATIO := 0.6
const ORBIT_MILESTONE_SCALE := 1.3
const ECHO_DELAY := 0.25
const NOVA_SLOW_FACTOR := 0.5
const NOVA_SLOW_TIME := 2.0
const BLASTER_MULTI_RATIO := 0.75
const REFLECT_SPEED := 1.8
const REFLECT_DAMAGE_RATIO := 2.0
# --- Library: which passive scales each weapon number ---
# Per-level stats boosted by a passive (the rest, like counts, are untouched by passives).
const STAT_PASSIVES := {"damage": "attack", "interval": "rate", "radius": "area", "reach": "area", "width": "area"}
# Level stats that change on reaching the special (Lv6): "+N" adds to the Lv5 value, a name reads a constant here.
const WEAPON_LV6 := {
	"gravity": {"radius": "GRAVITY_SPECIAL_RADIUS"},
	"homing": {"count": "+1"},
	"orbit": {"count": "+1"},
	"wings": {"reach": "WINGS_SPECIAL_REACH", "feathers": 4},
}
# Fixed numbers outside the level arrays that a passive still scales, shown as extra table rows:
# [passive, label, Lv1-5 value, Lv6 value, format]. Strings name a constant in this file, "" means "not used
# at that stage" and null on Lv6 means "same as before". Knockback is not listed: no passive scales it any more,
# and each weapon's push lives in its own script (KNOCK).
# Keep in step with each weapon's area_of / cooldown_of / cooldown_mult / take_damage calls.
const WEAPON_EXTRAS := {
	"blaster": [],
	"homing": [["area", "爆発半径", "", "MISSILE_BLAST_RADIUS", ""]],
	"orbit": [["rate", "ヒット頻度（/秒）", "ORBIT_HIT_COOLDOWN", null, ""], ["rate", "回転数（周/秒）", "ORBIT_SPEED", "ORBIT_SPECIAL_SPEED", "turns"],
		["area", "回転半径", "ORBIT_RADIUS", "ORBIT_SPECIAL_RADIUS", ""]],
	"nova": [["area", "シールド半径", "", "RING_RADIUS", ""], ["rate", "シールド（/秒）", "", "AURA_TICK", ""]],
	"laser": [],
	"wings": [["rate", "常時展開（/秒）", "", "WINGS_SPECIAL_TICK", ""]],
	"chain": [["area", "連鎖距離", "CHAIN_JUMP", null, ""], ["area", "放電半径", "", "CHAIN_DISCHARGE_RADIUS", ""]],
	"tesseract": [["area", "大きさ", "TESSERACT_RADIUS", null, ""], ["area", "飛距離", "TESSERACT_RANGE", null, ""]],
	"mine": [["area", "感知半径", "MINE_TRIGGER", null, ""], ["area", "延焼半径", "", "MINE_SPREAD_RADIUS", ""]],
	"drain": [["area", "つなぐ距離", "DRAIN_RANGE", null, ""], ["area", "切れる距離", "DRAIN_BREAK", null, ""], ["area", "線が移る距離", "", "DRAIN_JUMP", ""]],
	"gravity": [],
	"prism": [["rate", "照射（/秒）", "PRISM_TICK", null, ""], ["area", "拡散半径", "", "PRISM_BURST_RADIUS", ""]],
	"shuttle": [["area", "弾の大きさ", "SHUTTLE_SIZE", "SHUTTLE_SPECIAL_SIZE", ""]],
	"strike": [],
	"burst": [["area", "射程", "BURST_REACH", null, ""], ["area", "周囲の衝撃", "", "BURST_RING", ""]],
}


# Gems: value thresholds for each look, and how close idle gems must be to fuse.
const GEM_TIERS := [1, 3, 8, 20]
const GEM_MERGE_CELL := 40.0
const GEM_MERGE_CELL_CROWDED := 80.0
const GEM_CROWDED := 120
const GEM_MERGE_INTERVAL := 0.4
const LASER_LENGTH := 720.0
const LASER_SHOW := 0.32

# --- Experience ---
const XP_FIRST := 5
const XP_STEP := 3
# A little steeper than the first release (0.12): it offsets the stronger weapons and passives of T-20261213-002,
# keeping the bot clear rate where the owner tuned it (680 runs each at 0.16, 0.19 and 0.22).
const XP_CURVE := 0.19

# --- Enemies: kind -> stats. Weak triangles dominate early, tougher shapes join later ---
const ENEMY_KINDS := {
	# Fast, fragile swarm.
	"tri": {"sides": 3, "radius": 10.0, "hp": 0.6, "speed": 1.1, "damage": 2, "xp": 1, "score": 10, "color": 0},
	# The all-rounder.
	"penta": {"sides": 5, "radius": 14.0, "hp": 2.6, "speed": 0.82, "damage": 8, "xp": 3, "score": 40, "color": 1},
	# Tough and slow; barely flinches.
	"hepta": {"sides": 7, "radius": 19.0, "hp": 9.0, "speed": 0.55, "damage": 14, "xp": 7, "score": 120, "color": 2,
		"knock": 0.35},
	# Three-spiked stars: stop, telegraph, then charge in a straight line. Small and twitchy, standard, and a heavy lancer.
	"dart": {"sides": 3, "spiky": true, "radius": 11.0, "hp": 1.0, "speed": 0.95, "damage": 6, "xp": 2, "score": 35,
		"color": 3, "behavior": "dash", "dash_trigger": 220.0, "dash_windup": 0.4, "dash_speed": 720.0, "dash_overshoot": 140.0,
		"dash_cooldown": 1.6, "dash_lane": 1.4},
	"dasher": {"sides": 3, "spiky": true, "radius": 16.0, "hp": 2.0, "speed": 0.75, "damage": 10, "xp": 3, "score": 60,
		"color": 3, "behavior": "dash"},
	"lancer": {"sides": 3, "spiky": true, "radius": 23.0, "hp": 7.0, "speed": 0.6, "damage": 18, "xp": 8, "score": 150,
		"color": 5, "behavior": "dash", "knock": 0.4, "dash_trigger": 380.0, "dash_windup": 0.85, "dash_speed": 980.0,
		"dash_overshoot": 340.0, "dash_cooldown": 3.0, "dash_lane": 2.0},
	# Five- and seven-spiked stars: crawl and fire slow shots. A light turret, the standard one, and a battery firing a fan of three.
	"turret": {"sides": 5, "spiky": true, "radius": 12.0, "hp": 2.0, "speed": 0.5, "damage": 4, "xp": 3, "score": 45,
		"color": 4, "behavior": "shoot", "knock": 0.8, "shot_interval": 3.6, "shot_damage": 5},
	"shooter": {"sides": 5, "spiky": true, "radius": 16.0, "hp": 4.0, "speed": 0.4, "damage": 6, "xp": 5, "score": 80,
		"color": 4, "behavior": "shoot", "knock": 0.6},
	"battery": {"sides": 7, "spiky": true, "radius": 22.0, "hp": 10.0, "speed": 0.32, "damage": 10, "xp": 9, "score": 170,
		"color": 6, "behavior": "shoot", "knock": 0.3, "shot_interval": 3.4, "shot_damage": 8, "shot_count": 3},
}
const DASH_TRIGGER := 280.0
const DASH_WINDUP := 0.55
# The charge runs past the player's (slightly led) position, so backing off is not enough.
const DASH_SPEED := 820.0
const DASH_OVERSHOOT := 220.0
const DASH_LEAD := 0.35
const DASH_LANE_WIDTH := 1.6
const DASH_COOLDOWN := 2.2
const SHOT_RANGE := 520.0
const SHOT_INTERVAL := 3.0
const SHOT_WINDUP := 0.45
const SHOT_SPEED := 190.0
const SHOT_DAMAGE := 7
const SHOT_LIFETIME := 4.0
const SHOT_FAN := 0.32
const SHOOTER_MAX := 14
# Some chasers swing wide while still far off, so the horde fans out instead of trailing behind as one blob.
const FLANK_CHANCE := 0.6
const FLANK_ANGLE := 0.75
const FLANK_NEAR := 140.0
const FLANK_FAR := 360.0
const ENEMY_BASE_HP := 10.0
const ENEMY_HP_GRACE := 30.0
const ENEMY_HP_RAMP := 70.0
const ENEMY_HP_LATE := 240.0
const ENEMY_BASE_SPEED := 90.0
const ENEMY_SPEED_RAMP := 0.3
const ENEMY_MAX_SPEED := 250.0
const ENEMY_CAP := 220
# The largest "radius" in ENEMY_KINDS. Anything that looks enemies up in the grid searches this much wider
# than its own reach, so a big enemy whose centre is further out is still found (a test keeps it in step).
const ENEMY_MAX_RADIUS := 23.0
# The grid is built once per tick, after everything has moved: positions in it are up to one tick old.
# This covers the furthest any enemy travels in a tick (the fastest charge).
const ENEMY_GRID_SLACK := 17.0
const ENEMY_QUERY_MARGIN := ENEMY_MAX_RADIUS + ENEMY_GRID_SLACK
# Scales every contact and shot hit; tuned together with heal drops so HP swings rather than drains.
const ENEMY_DAMAGE_MULT := 0.75
const KNOCKBACK := 14.0


static func enemy_hp_scale(t: float) -> float:
	var x := maxf(0.0, t - ENEMY_HP_GRACE)
	return 1.0 + x / ENEMY_HP_RAMP + pow(x / ENEMY_HP_LATE, 2.0)


static func enemy_speed(t: float) -> float:
	return minf(ENEMY_MAX_SPEED, ENEMY_BASE_SPEED + t * ENEMY_SPEED_RAMP)


# Rings skip the special behaviours so a full circle of shooters never appears at once.
# `t` is the spawn pressure (spawn_pressure), which equals the clock for a typical run.
static func pick_enemy_kind(t: float, allow_special := true) -> String:
	var weights := {
		"penta": clampf((t - 35.0) / 70.0, 0.0, 0.3),
		"hepta": clampf((t - 80.0) / 90.0, 0.0, 0.2),
	}
	if allow_special:
		# Light variants arrive first, the standard ones mid-run, the heavy ones late.
		weights["dart"] = clampf((t - 25.0) / 50.0, 0.0, 0.1)
		weights["turret"] = clampf((t - 40.0) / 50.0, 0.0, 0.08)
		weights["dasher"] = clampf((t - 55.0) / 60.0, 0.0, 0.1)
		weights["shooter"] = clampf((t - 75.0) / 60.0, 0.0, 0.07)
		weights["lancer"] = clampf((t - 110.0) / 60.0, 0.0, 0.06)
		weights["battery"] = clampf((t - 120.0) / 60.0, 0.0, 0.04)
	var roll := randf()
	for kind in weights:
		roll -= float(weights[kind])
		if roll < 0.0:
			return kind
	return "tri"


static func heal_drop_mult(hp: int, max_hp: int) -> float:
	var ratio := float(hp) / float(maxi(1, max_hp))
	if ratio >= HEAL_LOW_HP_START:
		return 1.0
	return lerpf(HEAL_LOW_HP_MULT, 1.0, ratio / HEAL_LOW_HP_START)


# --- Spawning ---
# How many enemies come is set by "pressure", in seconds: a floor from the clock plus a share earned by score.
# A weak build kills slowly, scores little and so meets a thinner horde; a strong one draws a thicker crowd.
# Pressure also decides which kinds join and how tough each one is (HP, speed, contact damage), so a weak build
# meets a milder horde and a strong one a fiercer crowd. For a typical run pressure tracks the clock.
# The clock's share and the cap on the score's share for toughness. Picked by the owner from three play-test
# presets as "between the harder two, nearer the harder" (2026-12-13).
const TOUGH_TIME_SHARE := 0.43
const SCORE_TOUGH_MAX := 120.0
# How many come (packs and rings) uses a higher clock floor than which kinds and how tough: a weak build was
# undone by chargers, shooters and tougher bodies, not by numbers, and a thin early horde had the player
# hunting for enemies (owner, 2026-12-12).
const DENSITY_TIME_SHARE := 0.6
const SCORE_PER_SPAWN_SECOND := 750.0
const SCORE_SPAWN_MAX := 130.0
# Surges: at these times (s) enemies pour in for WAVE_TIME seconds, then the field calms down again,
# so the run alternates between a squeeze and a rampage instead of one flat climb.
const WAVES := [90.0, 180.0]
const WAVE_TIME := 30.0
const WAVE_TRICKLE := 0.55
const WAVE_RING := 0.45
# While the boss is out the edge packs keep coming at this share of their rate, and rings stop.
const BOSS_TRICKLE_SHARE := 0.3
const BOSS_ENEMY_CAP := 90


static func spawn_pressure(t: float, score: int) -> float:
	return t * TOUGH_TIME_SHARE + minf(SCORE_TOUGH_MAX, float(score) / SCORE_PER_SPAWN_SECOND)


static func in_wave(t: float) -> bool:
	for start: float in WAVES:
		if t >= start and t < start + WAVE_TIME:
			return true
	return false


# The pressure that sets how many enemies come: the same score share on a higher clock floor.
static func spawn_density(t: float, score: int) -> float:
	return t * DENSITY_TIME_SHARE + minf(SCORE_SPAWN_MAX, float(score) / SCORE_PER_SPAWN_SECOND)


static func trickle_interval(p: float) -> float:
	return maxf(0.16, 0.6 - p * 0.0025)


static func trickle_pack(p: float) -> int:
	return 1 + randi() % (3 + mini(4, int(p / 45.0)))


static func ring_interval(p: float) -> float:
	return maxf(4.0, 8.0 - p * 0.02)


static func ring_count(p: float) -> int:
	return mini(56, 14 + int(p * 0.15))


static func xp_to_next(level: int) -> int:
	var n := level - 1
	return XP_FIRST + n * XP_STEP + int(n * n * XP_CURVE)
