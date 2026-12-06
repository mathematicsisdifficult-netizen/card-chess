class_name TutorialStages
extends RefCounted

## 온보딩 튜토리얼 & 전술 퍼즐 4스테이지 정의
## - 각 스테이지는 실제 GameEngine 규칙을 그대로 사용하며, 드로우 RNG 없이 즉시 PLAY 페이즈로 시작한다.
## - BattleScene에서 매 액션 완료 시 check_objective(engine, stage_idx)를 호출해 클리어 여부를 판정한다.

const STAGES: Array[Dictionary] = [
	{
		"id": "tut_1_capture",
		"title": "1. 9칸 점령의 기초",
		"subtitle": "배치와 승리 조건",
		"p1_race": "slaughter_orc",
		"p2_race": "treelord_elf",
		"goal": "손패의 카드를 자기 1행(맨 아래 줄) 빈 칸에 배치하여 아군 점령 9칸 승리를 달성하세요.",
		"hint": "하단 손패의 '쌍날 전사'를 맨 아래 줄의 초록색 빈 칸으로 드래그하세요!",
	},
	{
		"id": "tut_2_slaughter",
		"title": "2. 전투와 도살",
		"subtitle": "도살자 오크 핵심 기믹",
		"p1_race": "slaughter_orc",
		"p2_race": "treelord_elf",
		"goal": "쌍날 전사로 적 숲의 사제를 전투 처치하여 '도살(고기 소환)'을 발동하세요.",
		"hint": "필드의 '쌍날 전사(3/3)'를 바로 앞칸의 적 '숲의 사제(0/3)'에게 드래그해 공격하세요.",
	},
	{
		"id": "tut_3_boarding",
		"title": "3. 기동요새 탑승과 공존",
		"subtitle": "조종사 드워프 핵심 기믹",
		"p1_race": "pilot_dwarf",
		"p2_race": "slaughter_orc",
		"goal": "수석 조종사를 돌진 전차에 탑승시킨 뒤, 전진(기병 규칙)하여 앞칸의 적 건물(늑대 푸줏간)을 파괴하세요.",
		"hint": "1) '수석 조종사'를 왼쪽 '돌진 전차' 위로 드래그해 탑승하세요.\n2) 탑승한 기동요새는 기병 규칙(이동 후 공격)을 따릅니다. 앞으로 1칸 전진하세요!\n3) 전진 후 앞칸의 적 건물로 드래그해 공성 공격으로 파괴하세요!",
	},
	{
		"id": "tut_4_tree_growth",
		"title": "4. 숲의 성장과 마법",
		"subtitle": "트리로드 엘프 핵심 기믹",
		"p1_race": "treelord_elf",
		"p2_race": "slaughter_orc",
		"goal": "과속성장 마법을 아군 '나무(씨앗)'에 시전하여 즉시 고목(3/3)으로 성장시키세요.",
		"hint": "하단 손패의 '과속성장' 마법을 필드 위 '나무(씨앗)' 칸으로 드래그해 시전하세요.",
	},
]


static func get_stage_count() -> int:
	return STAGES.size()


static func get_stage(idx: int) -> Dictionary:
	if idx < 0 or idx >= STAGES.size():
		return STAGES[0]
	return STAGES[idx]


static func setup_stage(engine: GameEngine, stage_idx: int) -> Array[GameEvent]:
	var st := get_stage(stage_idx)
	var p1_race: String = str(st["p1_race"])
	var p2_race: String = str(st["p2_race"])
	var db := load("res://scripts/core/CardDatabase.gd") as GDScript

	# 빈 엔진 상태로 초기화 (덱/손패/보드 리셋)
	engine.start_new_game(p1_race, p2_race)
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			engine.grid[r][c]["unit"] = null
			engine.grid[r][c]["building"] = null
	engine.hands[1].clear()
	engine.hands[2].clear()
	engine.graveyard[1].clear()
	engine.graveyard[2].clear()
	engine.phase = GameEngine.Phase.PLAY
	engine.current_player = 1
	engine.turn_number = 1
	engine.winner = 0
	engine.is_game_over = false
	engine.slaughter_used_this_turn = {1: false, 2: false}

	var events: Array[GameEvent] = []
	events.append(GameEvent.make(GameEvent.Type.GAME_START, {"p1_race": p1_race, "p2_race": p2_race}))

	match stage_idx:
		0:
			# Stage 1: 8칸 이미 점령 + 손패에 쌍날 전사 1장 → 1행 배치로 9칸 승리
			for r in [1, 2]:
				for c in range(4):
					var u: CardData = _alloc_card(engine, db, "orc_wolf_hunter", 1)
					_place_direct(engine, u, r, c)
					events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": 1, "card": u, "r": r, "c": c}))
			var e1: CardData = _alloc_card(engine, db, "elf_forest_priest", 2)
			_place_direct(engine, e1, 0, 1)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": 2, "card": e1, "r": 0, "c": 1}))

			var hand_c: CardData = _alloc_card(engine, db, "orc_double_blade", 1)
			engine.hands[1].append(hand_c)
			events.append(GameEvent.make(GameEvent.Type.DRAW_CARD, {"player": 1, "card": hand_c, "initial": true}))

		1:
			# Stage 2: 쌍날 전사(2,1) vs 숲의 사제(1,1) → 전투 처치로 도살 발동
			var attacker: CardData = _alloc_card(engine, db, "orc_double_blade", 1)
			_place_direct(engine, attacker, 2, 1)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": 1, "card": attacker, "r": 2, "c": 1}))

			var target: CardData = _alloc_card(engine, db, "elf_forest_priest", 2)
			_place_direct(engine, target, 1, 1)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": 2, "card": target, "r": 1, "c": 1}))

		2:
			# Stage 3: 수석 조종사(3,2) + 돌진 전차(3,1) → 탑승 후 (2,1) 전진 → 적 늑대 푸줏간(1,1) 공성 파괴
			var tank: CardData = _alloc_card(engine, db, "dwarf_charge_tank", 1)
			_place_direct(engine, tank, 3, 1)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": 1, "card": tank, "r": 3, "c": 1}))

			var pilot: CardData = _alloc_card(engine, db, "dwarf_chief_pilot", 1)
			_place_direct(engine, pilot, 3, 2)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": 1, "card": pilot, "r": 3, "c": 2}))

			var enemy: CardData = _alloc_card(engine, db, "orc_wolf_butcher", 2)
			_place_direct(engine, enemy, 1, 1)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": 2, "card": enemy, "r": 1, "c": 1}))

		3:
			# Stage 4: 씨앗 나무(2,1) + 손패 과속성장 → 고목(3/3) 성장
			var seed_id: int = engine._next_id_ref[0]
			engine._next_id_ref[0] += 1
			var tree: CardData = CardData.create_plain_tree(seed_id, 1, 1)
			_place_direct(engine, tree, 2, 1)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": 1, "card": tree, "r": 2, "c": 1}))

			var enemy2: CardData = _alloc_card(engine, db, "orc_double_blade", 2)
			_place_direct(engine, enemy2, 0, 1)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": 2, "card": enemy2, "r": 0, "c": 1}))

			var spell: CardData = _alloc_card(engine, db, "elf_overgrowth", 1)
			engine.hands[1].append(spell)
			events.append(GameEvent.make(GameEvent.Type.DRAW_CARD, {"player": 1, "card": spell, "initial": true}))

	events.append(GameEvent.make(GameEvent.Type.TURN_START, {"player": 1, "turn": 1}))
	events.append(GameEvent.make(GameEvent.Type.PHASE_CHANGE, {"player": 1, "phase": GameEngine.Phase.PLAY}))
	events.append(engine._make_capture_event())
	return events


static func check_objective(engine: GameEngine, stage_idx: int) -> bool:
	match stage_idx:
		0:
			var scores: Dictionary = engine.get_capture_scores()
			return (engine.is_game_over and engine.winner == 1) or int(scores.get(1, 0)) >= GameEngine.WIN_CAPTURE_COUNT
		1:
			# 도살 발동 및 (1,1)에 고기 건물 소환
			var b: CardData = engine.get_building_at(1, 1)
			return bool(engine.slaughter_used_this_turn.get(1, false)) and b != null and b.is_meat()
		2:
			# 기동요새에 탑승(공존) 상태이고 적 건물이 모두 파괴됨
			var has_boarded := false
			var enemy_cards := 0
			for r in GameEngine.ROWS:
				for c in GameEngine.COLS:
					var u: CardData = engine.get_unit_at(r, c)
					var b: CardData = engine.get_building_at(r, c)
					if u != null and u.owner == 2:
						enemy_cards += 1
					if b != null and b.owner == 2:
						enemy_cards += 1
					if u != null and b != null and u.owner == 1 and b.owner == 1 and b.building_type == "mobile_fortress":
						has_boarded = true
			return has_boarded and enemy_cards == 0
		3:
			# (2,1) 나무가 고목(3단계)으로 성장
			var b3: CardData = engine.get_building_at(2, 1)
			return b3 != null and b3.owner == 1 and b3.is_tree() and int(b3.meta.get("tree_stage", 1)) >= 3
		_:
			return false


static func _alloc_card(engine: GameEngine, db: GDScript, card_id: String, owner_id: int) -> CardData:
	var nid: int = engine._next_id_ref[0]
	engine._next_id_ref[0] += 1
	return db.create_card_instance(card_id, nid, owner_id)


static func _place_direct(engine: GameEngine, card: CardData, r: int, c: int) -> void:
	if card.category == CardData.Category.BUILDING:
		engine.grid[r][c]["building"] = card
	else:
		engine.grid[r][c]["unit"] = card
	if card.owner == engine.current_player:
		engine._grant_basic_actions(card)
