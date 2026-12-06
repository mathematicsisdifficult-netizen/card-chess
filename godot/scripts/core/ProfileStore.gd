class_name ProfileStore
extends RefCounted

## 로컬 설정(user://settings.cfg) 및 종족별 전적/통계(user://profile.json) 영속 저장소.
## 추후 신규 6종족+가 추가되어도 race_id 키로 자동 기록된다.

const DEFAULT_SETTINGS_PATH := "user://settings.cfg"
const DEFAULT_PROFILE_PATH := "user://profile.json"
const MAX_RECENT_MATCHES := 20

static var _loaded: bool = false

# 설정 값
static var bgm_volume: float = 0.70
static var sfx_volume: float = 0.85
static var muted: bool = false
static var fullscreen: bool = false
static var anim_speed: float = 1.0 # 1.0 | 1.5 | 2.0

# 전적 데이터
static var race_stats: Dictionary = {} # { race_id: { "wins": int, "losses": int, "draws": int } }
static var recent_matches: Array = []  # Array[Dictionary]
static var completed_tutorials: Array = [] # Array[String] stage_id 목록


static func ensure_loaded() -> void:
	if _loaded:
		return
	load_all()


static func load_all(settings_path: String = DEFAULT_SETTINGS_PATH, profile_path: String = DEFAULT_PROFILE_PATH) -> void:
	_loaded = true
	_load_settings(settings_path)
	_load_profile(profile_path)


static func save_settings(settings_path: String = DEFAULT_SETTINGS_PATH) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "bgm_volume", clampf(bgm_volume, 0.0, 1.0))
	cfg.set_value("audio", "sfx_volume", clampf(sfx_volume, 0.0, 1.0))
	cfg.set_value("audio", "muted", muted)
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("gameplay", "anim_speed", anim_speed)
	cfg.save(settings_path)


static func _load_settings(settings_path: String) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) != OK:
		return
	bgm_volume = clampf(float(cfg.get_value("audio", "bgm_volume", 0.70)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", 0.85)), 0.0, 1.0)
	muted = bool(cfg.get_value("audio", "muted", false))
	fullscreen = bool(cfg.get_value("display", "fullscreen", false))
	anim_speed = float(cfg.get_value("gameplay", "anim_speed", 1.0))
	if not (anim_speed in [1.0, 1.5, 2.0]):
		anim_speed = 1.0


static func save_profile(profile_path: String = DEFAULT_PROFILE_PATH) -> void:
	var payload := {
		"race_stats": race_stats,
		"recent_matches": recent_matches,
		"completed_tutorials": completed_tutorials,
	}
	var f := FileAccess.open(profile_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()


static func _load_profile(profile_path: String) -> void:
	race_stats.clear()
	recent_matches.clear()
	completed_tutorials.clear()
	if not FileAccess.file_exists(profile_path):
		return
	var f := FileAccess.open(profile_path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var raw_stats: Variant = parsed.get("race_stats", {})
	if typeof(raw_stats) == TYPE_DICTIONARY:
		race_stats = raw_stats.duplicate(true)
	var raw_recent: Variant = parsed.get("recent_matches", [])
	if typeof(raw_recent) == TYPE_ARRAY:
		recent_matches = raw_recent.duplicate(true)
	var raw_tut: Variant = parsed.get("completed_tutorials", [])
	if typeof(raw_tut) == TYPE_ARRAY:
		completed_tutorials = raw_tut.duplicate(true)


static func record_match(
	p1_race: String,
	p2_race: String,
	winner: int,
	difficulty: String,
	turns: int,
	profile_path: String = DEFAULT_PROFILE_PATH
) -> void:
	ensure_loaded()
	if not race_stats.has(p1_race):
		race_stats[p1_race] = {"wins": 0, "losses": 0, "draws": 0}
	var entry: Dictionary = race_stats[p1_race]
	if winner == 1:
		entry["wins"] = int(entry.get("wins", 0)) + 1
	elif winner == 2:
		entry["losses"] = int(entry.get("losses", 0)) + 1
	else:
		entry["draws"] = int(entry.get("draws", 0)) + 1
	race_stats[p1_race] = entry

	recent_matches.push_front({
		"p1_race": p1_race,
		"p2_race": p2_race,
		"winner": winner,
		"difficulty": difficulty,
		"turns": turns,
	})
	if recent_matches.size() > MAX_RECENT_MATCHES:
		recent_matches.resize(MAX_RECENT_MATCHES)

	save_profile(profile_path)


static func get_race_stats(race_id: String) -> Dictionary:
	ensure_loaded()
	var s: Dictionary = race_stats.get(race_id, {})
	var w: int = int(s.get("wins", 0))
	var l: int = int(s.get("losses", 0))
	var d: int = int(s.get("draws", 0))
	var total := w + l + d
	var wr := (100.0 * float(w) / float(total)) if total > 0 else 0.0
	return {"wins": w, "losses": l, "draws": d, "games": total, "win_rate": wr}


static func get_total_stats() -> Dictionary:
	ensure_loaded()
	var w := 0
	var l := 0
	var d := 0
	for rid in race_stats.keys():
		var s: Dictionary = race_stats[rid]
		w += int(s.get("wins", 0))
		l += int(s.get("losses", 0))
		d += int(s.get("draws", 0))
	var total := w + l + d
	var wr := (100.0 * float(w) / float(total)) if total > 0 else 0.0
	return {"wins": w, "losses": l, "draws": d, "games": total, "win_rate": wr}


static func format_stats_short(s: Dictionary) -> String:
	var g: int = int(s.get("games", 0))
	if g <= 0:
		return "전적 없음"
	var w: int = int(s.get("wins", 0))
	var l: int = int(s.get("losses", 0))
	var d: int = int(s.get("draws", 0))
	var wr: float = float(s.get("win_rate", 0.0))
	if d > 0:
		return "%d승 %d패 %d무 (%.0f%%)" % [w, l, d, wr]
	return "%d승 %d패 (%.0f%%)" % [w, l, wr]


static func mark_tutorial_completed(stage_id: String, profile_path: String = DEFAULT_PROFILE_PATH) -> void:
	ensure_loaded()
	if not completed_tutorials.has(stage_id):
		completed_tutorials.append(stage_id)
		save_profile(profile_path)


static func is_tutorial_completed(stage_id: String) -> bool:
	ensure_loaded()
	return completed_tutorials.has(stage_id)


static func get_completed_tutorial_count() -> int:
	ensure_loaded()
	return completed_tutorials.size()


static func reset_profile(profile_path: String = DEFAULT_PROFILE_PATH) -> void:
	race_stats.clear()
	recent_matches.clear()
	completed_tutorials.clear()
	save_profile(profile_path)


static func apply_display_settings() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var target_mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != target_mode:
		DisplayServer.window_set_mode(target_mode)
