extends SceneTree

## Phase 1 아키텍처 검증 테스트
## - JSON 카드/종족 DB 로드 무결성
## - 덱 검증(validate_deck)
## - 커스텀 덱 대전 시작(start_new_game_with_decks)
## - RaceRegistry 모듈 등록 검증

var passed := 0
var failed := 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		printerr("[FAIL] ", msg)


func _initialize() -> void:
	_test_card_database_json_integrity()
	_test_deck_validation()
	_test_custom_deck_game_start()
	_test_race_registry()
	_test_ui_scenes_load_cleanly()
	_test_profile_store_and_settings_modal()

	print("Phase 1 Architecture Test Summary: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_card_database_json_integrity() -> void:
	var db := load("res://scripts/core/CardDatabase.gd") as GDScript
	db.reload()

	var races: Array = db.get_race_ids()
	_assert(races.size() == 3, "3 races loaded from races.json")
	_assert(races.has("slaughter_orc") and races.has("treelord_elf") and races.has("pilot_dwarf"), "All 3 official race IDs exist")

	for rid in races:
		var collectible: Array = db.get_cards_by_race(rid, true)
		var all_cards: Array = db.get_cards_by_race(rid, false)
		_assert(collectible.size() == 9, "Race %s has 9 collectible cards" % rid)
		_assert(all_cards.size() == 10, "Race %s has 10 total cards (9 + 1 hero)" % rid)

		var hero: CardData = db.create_hero_for_race(rid, 999, 1)
		_assert(hero != null and hero.is_hero(), "Race %s hero created from JSON" % rid)
		_assert(not hero.collectible, "Race %s hero is marked non-collectible" % rid)

		var default_ids: Array = db.get_default_deck_ids(rid)
		_assert(default_ids.size() == 18, "Race %s default deck has 18 cards" % rid)
		var check: Dictionary = db.validate_deck(default_ids, rid)
		_assert(bool(check["ok"]), "Race %s default deck passes validation" % rid)

	var all_collectible: Array = db.get_all_collectible_cards()
	_assert(all_collectible.size() == 27, "Total collectible cards across 3 races is 27")


func _test_deck_validation() -> void:
	var db := load("res://scripts/core/CardDatabase.gd") as GDScript

	# 1) 너무 적은 덱
	var r_small: Dictionary = db.validate_deck(["orc_double_blade", "orc_wolf_hunter"], "slaughter_orc")
	_assert(not bool(r_small["ok"]), "Deck below MIN_DECK_SIZE is rejected")

	# 2) 동일 카드 3장 초과
	var r_dup: Dictionary = db.validate_deck([
		"orc_double_blade", "orc_double_blade", "orc_double_blade",
		"orc_wolf_butcher", "orc_pig_butcher", "orc_gutting",
	], "slaughter_orc")
	_assert(not bool(r_dup["ok"]), "Deck with >2 copies of same card is rejected")

	# 3) 영웅(비수집) 카드 포함
	var r_hero: Dictionary = db.validate_deck([
		"orc_hook_butcher", "orc_double_blade", "orc_wolf_hunter",
		"orc_wolf_butcher", "orc_pig_butcher", "orc_gutting",
	], "slaughter_orc")
	_assert(not bool(r_hero["ok"]), "Deck containing non-collectible hero card is rejected")

	# 4) 타 종족 카드 혼입
	var r_cross: Dictionary = db.validate_deck([
		"orc_double_blade", "orc_wolf_hunter", "elf_forest_priest",
		"orc_wolf_butcher", "orc_pig_butcher", "orc_gutting",
	], "slaughter_orc")
	_assert(not bool(r_cross["ok"]), "Cross-race card rejected when race_id is specified")

	# 5) 유효한 커스텀 6장 덱
	var r_ok: Dictionary = db.validate_deck([
		"orc_double_blade", "orc_double_blade",
		"orc_wolf_butcher", "orc_wolf_butcher",
		"orc_gutting", "orc_gutting",
	], "slaughter_orc")
	_assert(bool(r_ok["ok"]), "Valid 6-card custom deck passes validation")


func _test_custom_deck_game_start() -> void:
	var eng := GameEngine.new()
	var custom_p1 := [
		"orc_double_blade", "orc_double_blade",
		"orc_wolf_butcher", "orc_wolf_butcher",
		"orc_gutting", "orc_gutting",
	]
	var custom_p2 := [
		"dwarf_chief_pilot", "dwarf_chief_pilot",
		"dwarf_charge_tank", "dwarf_charge_tank",
		"dwarf_just_sit", "dwarf_just_sit",
	]
	var events := eng.start_new_game_with_decks(custom_p1, custom_p2, "slaughter_orc", "pilot_dwarf")
	_assert(not events.is_empty(), "start_new_game_with_decks emits events")
	_assert(eng.hands[1].size() == 3 and eng.hands[2].size() == 3, "Both players start with 3 cards in hand")
	_assert(eng.get_player_total_deck_count(1) == 3, "P1 has 3 remaining cards in custom 6-card deck")
	_assert(eng.get_player_total_deck_count(2) == 3, "P2 has 3 remaining cards in custom 6-card deck")
	_assert(eng.hands[1][0].card_id == "orc_double_blade", "P1 initial unit matches custom deck card_id")
	_assert(eng.hands[2][0].card_id == "dwarf_chief_pilot", "P2 initial unit matches custom deck card_id")


func _test_race_registry() -> void:
	var reg := load("res://scripts/core/races/RaceRegistry.gd") as GDScript
	var mods: Array = reg.get_modules()
	_assert(mods.size() == 3, "RaceRegistry has 3 registered modules")
	_assert(reg.get_module("slaughter_orc") != null, "SlaughterOrcModule registered")
	_assert(reg.get_module("treelord_elf") != null, "TreelordElfModule registered")
	_assert(reg.get_module("pilot_dwarf") != null, "PilotDwarfModule registered")
	_assert(reg.get_module("unknown_race") == null, "Unknown race returns null")


func _test_ui_scenes_load_cleanly() -> void:
	var sess := load("res://scripts/core/GameSession.gd") as GDScript
	for path in [sess.SCENE_MAIN_MENU, sess.SCENE_CODEX, sess.SCENE_BATTLE]:
		var packed: PackedScene = load(path)
		_assert(packed != null, "Scene loads cleanly: %s" % path)
		if packed != null:
			var inst := packed.instantiate()
			_assert(inst != null, "Scene instantiates cleanly: %s" % path)
			if inst != null:
				inst.free()


func _test_profile_store_and_settings_modal() -> void:
	var ps := load("res://scripts/core/ProfileStore.gd") as GDScript
	var tmp_cfg := "user://_test_settings.cfg"
	var tmp_prof := "user://_test_profile.json"

	ps.bgm_volume = 0.45
	ps.sfx_volume = 0.90
	ps.muted = true
	ps.fullscreen = false
	ps.anim_speed = 1.5
	ps.save_settings(tmp_cfg)

	ps.bgm_volume = 1.0
	ps.sfx_volume = 0.0
	ps.muted = false
	ps.anim_speed = 1.0
	ps.load_all(tmp_cfg, tmp_prof)
	_assert(is_equal_approx(ps.bgm_volume, 0.45), "ProfileStore reloads bgm_volume")
	_assert(is_equal_approx(ps.sfx_volume, 0.90), "ProfileStore reloads sfx_volume")
	_assert(ps.muted == true, "ProfileStore reloads muted flag")
	_assert(is_equal_approx(ps.anim_speed, 1.5), "ProfileStore reloads anim_speed")

	ps.reset_profile(tmp_prof)
	ps.record_match("slaughter_orc", "treelord_elf", 1, "normal", 18, tmp_prof)
	ps.record_match("slaughter_orc", "pilot_dwarf", 2, "hard", 22, tmp_prof)
	ps.record_match("pilot_dwarf", "treelord_elf", 1, "normal", 16, tmp_prof)
	ps.load_all(tmp_cfg, tmp_prof)

	var orc_s: Dictionary = ps.get_race_stats("slaughter_orc")
	var tot_s: Dictionary = ps.get_total_stats()
	_assert(int(orc_s["wins"]) == 1 and int(orc_s["losses"]) == 1, "ProfileStore tracks per-race wins/losses")
	_assert(int(tot_s["games"]) == 3 and int(tot_s["wins"]) == 2, "ProfileStore aggregates total stats")

	var sm_script := load("res://scripts/ui/SettingsModal.gd") as GDScript
	var sm: Control = sm_script.new()
	_assert(sm != null, "SettingsModal instantiates cleanly")
	sm.free()

	# 테스트 임시 파일 정리 및 실제 설정 복구
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_cfg))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_prof))
	ps.load_all()
