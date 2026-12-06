class_name PlayerLevel
extends RefCounted
## Уровень игрока: опыт (XP) за события GameState.report_event, уровень считается из суммы опыта.
## Новый уровень — монеты (reward_for). Уровень виден в убежище (LevelBadge) и друзьям (profiles.level).

const MAX_LEVEL: int = 100
## Опыт до следующего уровня: BASE_XP + STEP_XP × (уровень − 1)
const BASE_XP: int = 300
const STEP_XP: int = 150
## Награда за новый уровень: REWARD_BASE + REWARD_STEP × уровень
const REWARD_BASE: int = 100
const REWARD_STEP: int = 50

## Опыт за одно событие (сумма с amount). События без записи опыта не дают
const XP_PER_EVENT: Dictionary = {
	&"kill": 10,
	&"headshot_kill": 5,
	&"melee_kill": 5,
	&"tank_kill": 30,
	&"brute_kill": 30,
	&"screamer_kill": 20,
	&"helmet_off": 5,
	&"boss_kill": 250,
	&"car_kill": 5,
	&"mission_win": 150,
	&"stars3": 100,
	&"raid_win": 300,
	&"chapter": 300,
	&"race_finish": 60,
	&"race_gold": 60,
	&"craft": 10,
	&"deploy": 5,
	&"camp_meal": 20,
	&"weekly_done": 200,
	&"kill_streak": 25,
}


static func xp_for_event(event: StringName, amount: int) -> int:
	if amount <= 0:
		return 0
	return int(XP_PER_EVENT.get(event, 0)) * amount


## Сколько опыта нужно, чтобы с уровня level перейти на следующий
static func xp_to_next(level: int) -> int:
	return BASE_XP + STEP_XP * maxi(level - 1, 0)


## Уровень по сумме опыта
static func level_for_xp(total_xp: int) -> int:
	var level: int = 1
	var left: int = maxi(total_xp, 0)
	while level < MAX_LEVEL and left >= xp_to_next(level):
		left -= xp_to_next(level)
		level += 1
	return level


## Опыт, набранный внутри текущего уровня (для полоски)
static func xp_into_level(total_xp: int) -> int:
	var level: int = 1
	var left: int = maxi(total_xp, 0)
	while level < MAX_LEVEL and left >= xp_to_next(level):
		left -= xp_to_next(level)
		level += 1
	return left


## Доля полоски до следующего уровня 0..1 (на максимуме — 1)
static func progress(total_xp: int) -> float:
	var level: int = level_for_xp(total_xp)
	if level >= MAX_LEVEL:
		return 1.0
	return clampf(float(xp_into_level(total_xp)) / float(xp_to_next(level)), 0.0, 1.0)


static func reward_for(level: int) -> int:
	return REWARD_BASE + REWARD_STEP * level


## Опыт для старых сохранений: по накопленной статистике
static func xp_from_stats(stats: Dictionary) -> int:
	var total: int = 0
	for event: Variant in stats.keys():
		total += xp_for_event(StringName(str(event)), int(stats[event]))
	return total
