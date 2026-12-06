extends SceneTree

## A~D 정식 규칙 + 확정된 3가지 사양 자동 검증 스크립트

var passed := 0
var failed := 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		printerr("[FAIL] ", msg)


func _initialize() -> void:
	_test_placement_and_global_turns()
	_test_combat_and_effect_damage_and_no_counter()
	_test_overheal_forbidden()
	_test_unit_and_building_behaviors()
	_test_summon_magic_immediate_action_and_graveyard()
	_test_deck_exhaustion_rule()

	print("A-D Rules Test Summary: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_placement_and_global_turns() -> void:
	var eng := GameEngine.new()
	eng.start_new_game()
	_assert(eng.turn_number == 1 and eng.current_player == 1, "Turn 1 is P1")
	eng.draw_card(1, CardData.Category.UNIT)

	var unit_card: CardData = eng.hands[1][0]
	var cells := eng.get_valid_play_cells(1, unit_card)
	_assert(cells.size() == 4, "P1 can place on 4 home-row cells")
	for p in cells:
		_assert(p.x == 3, "P1 home row is row index 3")

	eng.end_turn()
	_assert(eng.turn_number == 2 and eng.current_player == 2, "Turn 2 is P2")
	eng.draw_card(2, CardData.Category.UNIT)
	var p2_unit: CardData = eng.hands[2][0]
	var p2_cells := eng.get_valid_play_cells(2, p2_unit)
	for p in p2_cells:
		_assert(p.x == 0, "P2 home row is row index 0")


func _test_combat_and_effect_damage_and_no_counter() -> void:
	var eng := GameEngine.new()
	eng.start_new_game()
	eng.phase = GameEngine.Phase.PLAY

	var atk_card := CardData._make_template("전사A", CardData.Category.UNIT, "slaughter_orc", 3, 4, 1, "warrior", "", "")
	atk_card.id = 101
	atk_card.owner = 1
	eng._grant_basic_actions(atk_card)
	eng.grid[2][1] = atk_card

	var def_card := CardData._make_template("적전사", CardData.Category.UNIT, "treelord_elf", 5, 4, 2, "warrior", "", "")
	def_card.id = 102
	def_card.owner = 2
	eng.grid[1][1] = def_card

	# 전투 피해 3 vs DEF 2 / HP 4 -> DEF 0, HP 3, 공격자 반격 피해 없음(HP 4, DEF 1 유지)
	eng.attack_piece(101, 1, 1)
	_assert(def_card.defense == 0 and def_card.hp == 3, "Combat damage consumes DEF permanently first, then HP")
	_assert(atk_card.hp == 4 and atk_card.defense == 1, "No counterattack on normal combat")

	# 마법사 일반 공격: DEF 무시
	var mage := CardData._make_template("마법사", CardData.Category.UNIT, "slaughter_orc", 2, 3, 0, "mage", "", "")
	mage.id = 103
	mage.owner = 1
	eng._grant_basic_actions(mage)
	eng.grid[2][2] = mage

	var tank := CardData._make_template("석상", CardData.Category.BUILDING, "treelord_elf", 0, 5, 3, "", "statue", "")
	tank.id = 104
	tank.owner = 2
	eng.grid[1][3] = tank

	eng.attack_piece(103, 1, 3) # 대각선 1칸
	_assert(tank.defense == 3 and tank.hp == 3, "Mage attack ignores DEF (effect damage)")


func _test_overheal_forbidden() -> void:
	var eng := GameEngine.new()
	eng.start_new_game()
	eng.phase = GameEngine.Phase.PLAY

	var full_hp := CardData._make_template("풀피", CardData.Category.UNIT, "slaughter_orc", 2, 4, 0, "warrior", "", "")
	full_hp.id = 201
	full_hp.owner = 1
	eng.grid[3][0] = full_hp

	var hurt := CardData._make_template("부상", CardData.Category.UNIT, "slaughter_orc", 2, 4, 0, "warrior", "", "")
	hurt.id = 202
	hurt.owner = 1
	hurt.hp = 2
	eng.grid[3][1] = hurt

	var heal_spell := CardData._make_template("회복", CardData.Category.MAGIC, "slaughter_orc", 0, 0, 0, "", "", "", {"magic_type": "normal", "spell_kind": "heal", "value": 5})
	heal_spell.id = 203
	heal_spell.owner = 1
	eng.hands[1].append(heal_spell)

	var valid := eng.get_valid_play_cells(1, heal_spell)
	_assert(valid.size() == 1 and valid[0] == Vector2i(3, 1), "Heal excludes max-HP allies")
	eng.play_card(1, 203, 3, 1)
	_assert(hurt.hp == 4, "Heal caps at max_hp (no over-heal)")


func _test_unit_and_building_behaviors() -> void:
	var eng := GameEngine.new()
	eng.start_new_game()
	eng.phase = GameEngine.Phase.PLAY

	# 궁수: 이동하면 공격기회 0
	var archer := CardData._make_template("궁수", CardData.Category.UNIT, "slaughter_orc", 2, 2, 0, "archer", "", "")
	archer.id = 301
	archer.owner = 1
	eng._grant_basic_actions(archer)
	eng.grid[3][0] = archer
	eng.move_piece(301, 2, 0)
	_assert(archer.attack_chances == 0, "Archer loses attack chance after moving")

	# 기병: 이동 전에는 공격 불가, 이동 후 공격 가능
	var rider := CardData._make_template("기병", CardData.Category.UNIT, "slaughter_orc", 3, 3, 0, "rider", "", "")
	rider.id = 302
	rider.owner = 1
	eng._grant_basic_actions(rider)
	eng.grid[2][2] = rider
	var dummy := CardData._make_template("적", CardData.Category.UNIT, "treelord_elf", 1, 5, 0, "warrior", "", "")
	dummy.id = 303
	dummy.owner = 2
	eng.grid[1][2] = dummy
	_assert(eng.get_valid_attacks(302).is_empty(), "Rider cannot attack before moving")
	eng.move_piece(302, 2, 1)
	eng.grid[1][1] = dummy
	eng.grid[1][2] = null
	_assert(eng.get_valid_attacks(302).has(Vector2i(1, 1)), "Rider can attack after moving")

	# 정령: 8방향 이동 가능, 공격 불가
	var spirit := CardData._make_template("정령", CardData.Category.UNIT, "slaughter_orc", 0, 3, 0, "spirit", "", "")
	spirit.id = 304
	spirit.owner = 1
	eng._grant_basic_actions(spirit)
	eng.grid[3][3] = spirit
	_assert(eng.get_valid_moves(304).has(Vector2i(2, 2)), "Spirit can move diagonally")
	_assert(eng.get_valid_attacks(304).is_empty(), "Spirit cannot attack")

	# 건물: 천막(8방향 이동, 공격불가), 요새(이동불가, 8방향 공격), 석상(둘 다 불가)
	var tent := CardData._make_template("천막", CardData.Category.BUILDING, "slaughter_orc", 0, 3, 1, "", "tent", "")
	tent.id = 305
	tent.owner = 1
	eng._grant_basic_actions(tent)
	eng.grid[3][2] = tent
	_assert(eng.get_valid_moves(305).has(Vector2i(2, 3)), "Tent can move diagonally")
	_assert(eng.get_valid_attacks(305).is_empty(), "Tent cannot attack")

	var statue := CardData._make_template("석상", CardData.Category.BUILDING, "slaughter_orc", 0, 5, 3, "", "statue", "")
	statue.id = 306
	statue.owner = 1
	eng._grant_basic_actions(statue)
	eng.grid[0][3] = statue
	_assert(eng.get_valid_moves(306).is_empty() and eng.get_valid_attacks(306).is_empty(), "Statue cannot move or attack")


func _test_summon_magic_immediate_action_and_graveyard() -> void:
	var eng := GameEngine.new()
	eng.start_new_game()
	eng.phase = GameEngine.Phase.PLAY

	var summon_spell := CardData._make_template("골렘 소환", CardData.Category.MAGIC, "slaughter_orc", 0, 0, 0, "", "", "", {
		"magic_type": "summon",
		"summon_as": {"name": "강철 골렘", "category": CardData.Category.UNIT, "atk": 4, "hp": 2, "defense": 0, "behavior": "warrior", "effect_text": ""}
	})
	summon_spell.id = 401
	summon_spell.owner = 1
	eng.hands[1].append(summon_spell)

	# 아무 빈 칸(1,1)에 소환 -> 묘지로 가지 않고 변환되어 즉시 이동/공격 가능
	eng.play_card(1, 401, 1, 1)
	_assert(eng.graveyard[1].is_empty(), "Summon magic does not go to graveyard on cast")
	var golem := eng.get_card_at(1, 1)
	_assert(golem != null and golem.id == 401 and golem.category == CardData.Category.UNIT, "Summon magic transforms into UNIT")
	_assert(golem.move_chances == 1 and golem.attack_chances == 1, "Transformed summon can move and attack immediately")

	# 파괴 시 변환된 유닛 상태 그대로 묘지 이동
	eng._apply_damage(golem, 5, 1, 1, true)
	_assert(eng.graveyard[1].size() == 1 and eng.graveyard[1][0].category == CardData.Category.UNIT and eng.graveyard[1][0].name == "강철 골렘", "Destroyed summon goes to graveyard as transformed unit")


func _test_deck_exhaustion_rule() -> void:
	var eng := GameEngine.new()
	eng.start_new_game()

	# A(P1) 더미 1장, B(P2) 더미 1장만 남긴 상태 구성
	for cat in [CardData.Category.UNIT, CardData.Category.BUILDING, CardData.Category.MAGIC]:
		eng.decks[1][cat].clear()
		eng.decks[2][cat].clear()
	var c1 := CardData._make_template("P1마지막", CardData.Category.UNIT, "slaughter_orc", 2, 2, 0, "warrior", "", "")
	c1.id = 501
	c1.owner = 1
	var c2 := CardData._make_template("P2마지막", CardData.Category.UNIT, "treelord_elf", 2, 2, 0, "warrior", "", "")
	c2.id = 502
	c2.owner = 2
	eng.decks[1][CardData.Category.UNIT].append(c1)
	eng.decks[2][CardData.Category.UNIT].append(c2)

	# 1) P1 드로우 -> P1만 소진 (P2는 1장 남음) -> 아직 마지막 턴 아님
	eng.draw_card(1, CardData.Category.UNIT)
	_assert(not eng.exhaustion_final_turn and not eng.is_game_over, "Only P1 exhausted does NOT trigger final turn")

	# P1이 1칸 점령 후 턴 종료 -> 게임 계속, P2 턴
	eng.play_card(1, 501, 3, 0)
	eng.end_turn()
	_assert(not eng.is_game_over and eng.current_player == 2, "Game continues to P2 turn")

	# 2) P2가 마지막 카드 드로우 -> 양쪽 모두 소진! 아직 게임 안 끝남(플레이 가능)
	eng.draw_card(2, CardData.Category.UNIT)
	_assert(eng.exhaustion_final_turn and not eng.is_game_over, "Both exhausted flags final turn, allows playing this turn")

	# P2가 턴 종료 누르면 게임 종료 (P1 1칸 vs P2 0칸 -> P1 승)
	eng.end_turn()
	_assert(eng.is_game_over and eng.winner == 1, "Ending final turn triggers game over by capture count")
