extends SceneTree

## Phase 3 자동 검증 테스트
## - GameSession 모드 분기 (AI / Local 2P / Tutorial)
## - ProfileStore 튜토리얼 클리어 저장/로드/초기화
## - TutorialStages 4스테이지 전원 실제 GameEngine 클리어 검증
## - 신규 UI 스크립트(StatsModal, TutorialSelectModal, BattleOverlayController, MainMenu, BattleScene) 컴파일/로드 검증

var passed := 0
var failed := 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		printerr("[FAIL] ", msg)


func _initialize() -> void:
	_test_game_session_modes()
	_test_profile_store_tutorials()
	_test_tutorial_stage_1_capture()
	_test_tutorial_stage_2_slaughter()
	_test_tutorial_stage_3_boarding()
	_test_tutorial_stage_4_tree_growth()
	_test_ui_scripts_load()

	print("Phase 3 UX/Modes/Tutorial Test Summary: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_game_session_modes() -> void:
	var sess := load("res://scripts/core/GameSession.gd") as GDScript
	sess.match_mode = "ai"
	_assert(not sess.is_local_2p() and not sess.is_tutorial(), "Default mode is AI")
	sess.match_mode = "local_2p"
	_assert(sess.is_local_2p() and not sess.is_tutorial(), "Local 2P mode helper works")
	sess.match_mode = "tutorial"
	_assert(sess.is_tutorial() and not sess.is_local_2p(), "Tutorial mode helper works")
	sess.match_mode = "ai"


func _test_profile_store_tutorials() -> void:
	var ps := load("res://scripts/core/ProfileStore.gd") as GDScript
	var tmp_cfg := "user://test_p3_settings.cfg"
	var tmp_prof := "user://test_p3_profile.json"
	ps.load_all(tmp_cfg, tmp_prof)
	ps.reset_profile(tmp_prof)

	_assert(ps.get_completed_tutorial_count() == 0, "Tutorial count starts at 0 after reset")
	_assert(not ps.is_tutorial_completed("tut_1_capture"), "Stage 1 not yet completed")

	ps.mark_tutorial_completed("tut_1_capture", tmp_prof)
	ps.mark_tutorial_completed("tut_1_capture", tmp_prof) # 중복 방지 확인
	ps.mark_tutorial_completed("tut_3_boarding", tmp_prof)
	_assert(ps.get_completed_tutorial_count() == 2, "Tutorial count deduplicates and saves 2 entries")

	# 로컬 2P 전적 기록 확인
	ps.record_match("slaughter_orc", "pilot_dwarf", 2, "local_2p", 11, tmp_prof)
	_assert(ps.recent_matches.size() == 1 and str(ps.recent_matches[0]["difficulty"]) == "local_2p", "Local 2P match recorded in recent_matches")

	# 파일에서 다시 로드해 영속성 검증
	ps.load_all(tmp_cfg, tmp_prof)
	_assert(ps.is_tutorial_completed("tut_1_capture"), "Stage 1 persisted across reload")
	_assert(ps.is_tutorial_completed("tut_3_boarding"), "Stage 3 persisted across reload")
	_assert(ps.get_completed_tutorial_count() == 2, "Reloaded tutorial count == 2")

	ps.reset_profile(tmp_prof)
	_assert(ps.get_completed_tutorial_count() == 0, "reset_profile clears completed_tutorials")


func _test_tutorial_stage_1_capture() -> void:
	var ts := load("res://scripts/core/TutorialStages.gd") as GDScript
	var eng := GameEngine.new()
	var evs: Array = ts.setup_stage(eng, 0)
	_assert(not evs.is_empty(), "Stage 1 emits setup events")
	_assert(not ts.check_objective(eng, 0), "Stage 1 not cleared initially")
	_assert(eng.hands[1].size() == 1, "Stage 1 gives P1 1 hand card")

	var hand_card: CardData = eng.hands[1][0]
	eng.play_card(1, hand_card.id, 3, 0)
	_assert(ts.check_objective(eng, 0), "Stage 1 cleared by placing unit on home row for 9-tile victory")


func _test_tutorial_stage_2_slaughter() -> void:
	var ts := load("res://scripts/core/TutorialStages.gd") as GDScript
	var eng := GameEngine.new()
	ts.setup_stage(eng, 1)
	_assert(not ts.check_objective(eng, 1), "Stage 2 not cleared initially")

	var attacker: CardData = eng.get_unit_at(2, 1)
	_assert(attacker != null, "Stage 2 attacker exists at (2,1)")
	eng.attack_piece(attacker.id, 1, 1)
	_assert(ts.check_objective(eng, 1), "Stage 2 cleared by killing enemy priest and triggering slaughter meat")


func _test_tutorial_stage_3_boarding() -> void:
	var ts := load("res://scripts/core/TutorialStages.gd") as GDScript
	var eng := GameEngine.new()
	ts.setup_stage(eng, 2)
	_assert(not ts.check_objective(eng, 2), "Stage 3 not cleared initially")

	var pilot: CardData = eng.get_unit_at(3, 2)
	var tank: CardData = eng.get_building_at(3, 1)
	_assert(pilot != null and tank != null, "Stage 3 pilot (3,2) and tank (3,1) exist")

	# 1) 탑승
	eng.move_piece(pilot.id, 3, 1)
	_assert(eng.is_cell_coexisting(3, 1), "Stage 3 pilot boarded tank at (3,1)")
	# 2) 기병 규칙: 전진 이동
	eng.move_piece(tank.id, 2, 1)
	_assert(eng.is_cell_coexisting(2, 1), "Stage 3 boarded tank advanced to (2,1)")
	# 3) 탑승한 기동요새로 적 건물 공성 파괴
	eng.attack_piece(tank.id, 1, 1)
	_assert(ts.check_objective(eng, 2), "Stage 3 cleared after boarding, advancing, and destroying enemy building")


func _test_tutorial_stage_4_tree_growth() -> void:
	var ts := load("res://scripts/core/TutorialStages.gd") as GDScript
	var eng := GameEngine.new()
	ts.setup_stage(eng, 3)
	_assert(not ts.check_objective(eng, 3), "Stage 4 not cleared initially")

	var spell: CardData = eng.hands[1][0]
	eng.play_card(1, spell.id, 2, 1)
	_assert(ts.check_objective(eng, 3), "Stage 4 cleared by casting rapid_growth on seed tree")


func _test_ui_scripts_load() -> void:
	var paths := [
		"res://scripts/ui/StatsModal.gd",
		"res://scripts/ui/TutorialSelectModal.gd",
		"res://scripts/ui/BattleOverlayController.gd",
		"res://scripts/ui/MainMenu.gd",
		"res://scripts/ui/BattleScene.gd",
	]
	for p in paths:
		var scr := load(p) as GDScript
		_assert(scr != null and scr.can_instantiate(), "Script loads cleanly: %s" % p)

	# MainMenu 최소 높이가 720p 뷰포트 내에 여유 있게 들어가는지 검증
	var mm_scene := load("res://scenes/MainMenu.tscn") as PackedScene
	var mm := mm_scene.instantiate() as Control
	root.add_child(mm)
	if mm.get_child_count() == 0:
		mm.call("_build_ui")
		mm.call("_refresh_selection_ui")
	var max_child_min_y := 0.0
	for ch in mm.get_children():
		if ch is MarginContainer:
			max_child_min_y = maxf(max_child_min_y, (ch as Control).get_combined_minimum_size().y)
	_assert(max_child_min_y > 100.0 and max_child_min_y <= 720.0, "MainMenu layout fits within 720p viewport height (min_y=%.1f)" % max_child_min_y)
	mm.queue_free()
