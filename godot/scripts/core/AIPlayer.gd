class_name AIPlayer
extends RefCounted

## 범용 보드 평가 AI (하/중/상 난이도, P1/P2 모두 지원)
## - 종족·카드 하드코딩 없이 GameEngine.clone_state()로 모든 합법 수를 시뮬레이션 평가
## - 신규 종족 6종+ 추가 시 별도 AI 수정 없이 즉시 플레이 및 밸런스 시뮬레이션 가능

const DIFFICULTY_LABEL := {
	"easy": "하",
	"normal": "중",
	"hard": "상",
}


static func run_turn(engine: GameEngine, player: int, difficulty: String = "normal") -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	if engine.is_game_over or engine.current_player != player:
		return events

	# 1. 드로우 페이즈
	if engine.phase == GameEngine.Phase.DRAW:
		var draw_cat := choose_draw_category(engine, player, difficulty)
		if draw_cat >= 0:
			events.append_array(engine.draw_card(player, draw_cat as CardData.Category))

	# 2. 플레이 페이즈 — 반복 행동 선택
	var max_actions := 14 if difficulty == "hard" else (10 if difficulty == "normal" else 5)
	var tried_keys := {}
	var actions_taken := 0

	while actions_taken < max_actions and not engine.is_game_over and engine.current_player == player:
		if difficulty == "easy" and actions_taken >= 2 and randf() < 0.32:
			break

		var chosen := choose_best_action(engine, player, difficulty, tried_keys)
		if chosen.is_empty():
			break

		var key: String = str(chosen["key"])
		tried_keys[key] = true

		var step_events := _execute_candidate(engine, player, chosen)
		if step_events.is_empty():
			continue
		events.append_array(step_events)
		actions_taken += 1

	# 3. 턴 종료
	if not engine.is_game_over and engine.current_player == player:
		events.append_array(engine.end_turn())

	return events


static func choose_draw_category(engine: GameEngine, player: int, difficulty: String) -> int:
	var available: Array[int] = []
	for cat in [CardData.Category.UNIT, CardData.Category.BUILDING, CardData.Category.MAGIC]:
		if engine.get_deck_count(player, cat) > 0:
			available.append(cat)
	if available.is_empty():
		return -1
	if difficulty == "easy":
		return available[randi() % available.size()]

	var units_on_board := 0
	var buildings_on_board := 0
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			var u := engine.get_unit_at(r, c)
			var b := engine.get_building_at(r, c)
			if u != null and u.owner == player:
				units_on_board += 1
			if b != null and b.owner == player and not b.is_meat():
				buildings_on_board += 1

	var spells_in_hand := 0
	for card in engine.hands[player]:
		if (card as CardData).category == CardData.Category.MAGIC:
			spells_in_hand += 1

	var home_row := (GameEngine.ROWS - 1) if player == 1 else 0
	var empty_home := 0
	for c in GameEngine.COLS:
		if engine.is_cell_empty(home_row, c):
			empty_home += 1

	var order: Array[int] = []
	if units_on_board == 0 or (empty_home >= 2 and units_on_board < 2):
		order = [CardData.Category.UNIT, CardData.Category.BUILDING, CardData.Category.MAGIC]
	elif buildings_on_board == 0:
		order = [CardData.Category.BUILDING, CardData.Category.UNIT, CardData.Category.MAGIC]
	elif spells_in_hand == 0:
		order = [CardData.Category.MAGIC, CardData.Category.UNIT, CardData.Category.BUILDING]
	elif difficulty == "hard" and units_on_board >= 2 and buildings_on_board >= 1:
		order = [CardData.Category.MAGIC, CardData.Category.UNIT, CardData.Category.BUILDING]
	else:
		order = [CardData.Category.UNIT, CardData.Category.MAGIC, CardData.Category.BUILDING]

	for cat in order:
		if available.has(cat):
			return cat
	return available[0]


static func choose_best_action(
	engine: GameEngine,
	player: int,
	difficulty: String,
	tried_keys: Dictionary
) -> Dictionary:
	var candidates := collect_candidates(engine, player, tried_keys)
	if candidates.is_empty():
		return {}

	if difficulty == "easy":
		return candidates[randi() % candidates.size()]

	var base_score := evaluate_board(engine, player)
	var scored: Array[Dictionary] = []

	for cand in candidates:
		var score := _evaluate_candidate(engine, player, cand, difficulty, base_score)
		if score <= -90000.0:
			continue
		# 자해/무의미한 행동(예: 이득 없는 하차, 아군 피해 회전 등) 방지
		if score < -0.25:
			continue
		cand["score"] = score
		scored.append(cand)

	if scored.is_empty():
		return {}

	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["score"]) > float(b["score"])
	)

	# 상 난이도에서도 동점권(0.35점 이내) 상위 2수 중 소폭 랜덤으로 패턴 단조로움 방지
	if scored.size() >= 2 and absf(float(scored[0]["score"]) - float(scored[1]["score"])) <= 0.35:
		return scored[randi() % 2]
	return scored[0]


static func collect_candidates(engine: GameEngine, player: int, tried_keys: Dictionary) -> Array[Dictionary]:
	var list: Array[Dictionary] = []

	# 1) 핸드 카드 사용 (배치 / 마법 / 소환)
	for raw_card in engine.hands[player]:
		var card: CardData = raw_card
		var valid := engine.get_valid_play_cells(player, card)
		if valid.is_empty():
			continue
		var kind: String = str(card.meta.get("spell_kind", ""))
		if card.category == CardData.Category.MAGIC and kind in ["slaughter_grant", "tree_sacrifice"]:
			var valid2 := engine.get_valid_second_targets(player, card)
			if valid2.is_empty():
				continue
			for p1 in valid:
				for p2 in valid2:
					var key := "play|%d|%d,%d|%d,%d" % [card.id, p1.x, p1.y, p2.x, p2.y]
					if tried_keys.has(key):
						continue
					list.append({
						"kind": "play", "card_id": card.id,
						"t1": p1, "t2": p2, "key": key,
					})
		else:
			for p1 in valid:
				var key := "play|%d|%d,%d" % [card.id, p1.x, p1.y]
				if tried_keys.has(key):
					continue
				list.append({
					"kind": "play", "card_id": card.id,
					"t1": p1, "t2": Vector2i(-1, -1), "key": key,
				})

	# 2) 보드 기물 행동 (공격 / 이동 / 액티브)
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			for card in engine.get_cards_at(r, c):
				if card.owner != player:
					continue

				# 공격
				for pt in engine.get_valid_attacks(card.id):
					var key := "attack|%d|%d,%d" % [card.id, pt.x, pt.y]
					if tried_keys.has(key):
						continue
					list.append({
						"kind": "attack", "card_id": card.id,
						"t1": pt, "key": key,
					})

				# 이동
				for pt in engine.get_valid_moves(card.id):
					var key := "move|%d|%d,%d" % [card.id, pt.x, pt.y]
					if tried_keys.has(key):
						continue
					list.append({
						"kind": "move", "card_id": card.id,
						"t1": pt, "key": key,
					})

				# 액티브 (종족 모듈 포함 100% 범용 수집)
				for spec in engine.get_active_specs(card.id):
					var aid: String = str(spec["id"])
					var steps: int = int(spec.get("steps", 0))
					if steps == 0:
						var key := "active|%d|%s" % [card.id, aid]
						if tried_keys.has(key):
							continue
						list.append({
							"kind": "active", "card_id": card.id, "active_id": aid,
							"t1": Vector2i(-1, -1), "t2": Vector2i(-1, -1), "key": key,
						})
					elif steps == 1:
						for p1 in engine.get_active_targets(card.id, aid, 1):
							var key := "active|%d|%s|%d,%d" % [card.id, aid, p1.x, p1.y]
							if tried_keys.has(key):
								continue
							list.append({
								"kind": "active", "card_id": card.id, "active_id": aid,
								"t1": p1, "t2": Vector2i(-1, -1), "key": key,
							})
					elif steps == 2:
						var t1s := engine.get_active_targets(card.id, aid, 1)
						var t2s := engine.get_active_targets(card.id, aid, 2)
						for p1 in t1s:
							for p2 in t2s:
								var key := "active|%d|%s|%d,%d|%d,%d" % [card.id, aid, p1.x, p1.y, p2.x, p2.y]
								if tried_keys.has(key):
									continue
								list.append({
									"kind": "active", "card_id": card.id, "active_id": aid,
									"t1": p1, "t2": p2, "key": key,
								})

	return list


static func _execute_candidate(engine: GameEngine, player: int, cand: Dictionary) -> Array[GameEvent]:
	match str(cand["kind"]):
		"play":
			var p1: Vector2i = cand["t1"]
			var p2: Vector2i = cand["t2"]
			return engine.play_card(player, int(cand["card_id"]), p1.x, p1.y, p2.x, p2.y)
		"attack":
			var p1: Vector2i = cand["t1"]
			return engine.attack_piece(int(cand["card_id"]), p1.x, p1.y)
		"move":
			var p1: Vector2i = cand["t1"]
			return engine.move_piece(int(cand["card_id"]), p1.x, p1.y)
		"active":
			var p1: Vector2i = cand["t1"]
			var p2: Vector2i = cand["t2"]
			return engine.execute_active(int(cand["card_id"]), str(cand["active_id"]), p1, p2)
	return []


static func _evaluate_candidate(
	engine: GameEngine,
	player: int,
	cand: Dictionary,
	difficulty: String,
	base_score: float
) -> float:
	var sim := engine.clone_state()
	var evs := _execute_candidate(sim, player, cand)
	if evs.is_empty():
		return -99999.0

	if sim.is_game_over:
		if sim.winner == player:
			return 100000.0
		if sim.winner == -1:
			return 0.0
		return -100000.0

	var after_score := evaluate_board(sim, player)
	var delta := after_score - base_score

	# 기병/탑승요새의 "이동 후 즉시 공격 가능" 연계 보너스
	var kind_str: String = str(cand["kind"])
	if kind_str == "move":
		var cid: int = int(cand["card_id"])
		var post_attacks := sim.get_valid_attacks(cid)
		if not post_attacks.is_empty():
			delta += 3.2
	elif kind_str == "active":
		var aid: String = str(cand.get("active_id", ""))
		if aid == "promote":
			delta += 6.0
		elif aid == "excavate":
			var cid: int = int(cand["card_id"])
			if not sim.get_valid_attacks(cid).is_empty():
				delta += 2.5
			else:
				# 굴착 직후 공격할 대상이 없으면 가치 낮춤
				delta -= 4.0

	# 상 난이도: 행동 후 상대의 즉시 최고 응수 피해 페널티 반영
	if difficulty == "hard":
		var reply_penalty := _estimate_enemy_best_reply(sim, player)
		delta -= reply_penalty * 0.45

	return delta


static func evaluate_board(engine: GameEngine, viewer: int) -> float:
	var foe := 2 if viewer == 1 else 1
	if engine.is_game_over:
		if engine.winner == viewer:
			return 10000.0
		if engine.winner == foe:
			return -10000.0
		return 0.0

	var score := 0.0
	var scores := engine.get_capture_scores()
	var own_cap: int = int(scores[viewer])
	var foe_cap: int = int(scores[foe])
	score += float(own_cap - foe_cap) * 6.5
	if own_cap >= 7:
		score += float(own_cap - 6) * 4.0
	if foe_cap >= 7:
		score -= float(foe_cap - 6) * 4.5

	var foe_home_row := 0 if viewer == 1 else (GameEngine.ROWS - 1)
	var own_home_row := (GameEngine.ROWS - 1) if viewer == 1 else 0

	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			for card in engine.get_cards_at(r, c):
				var sign := 1.0 if card.owner == viewer else -1.0
				var target_row := foe_home_row if card.owner == viewer else own_home_row
				var progress := 3.0 - float(abs(r - target_row))
				var val := _card_value(engine, card, r, c)
				var center_bonus := (1.5 - absf(float(c) - 1.5)) * 0.35
				var pos_bonus := progress * (0.95 if card.category == CardData.Category.UNIT or card.building_type == "mobile_fortress" else 0.25)
				var ready_bonus := float(mini(3, card.move_chances + card.attack_chances)) * 0.45
				score += sign * (val * 2.2 + pos_bonus + center_bonus + ready_bonus)

	# 핸드 자원 우위 (무의미한 마법/카드 낭비 방지)
	score += float(engine.hands[viewer].size() - engine.hands[foe].size()) * 1.4

	# 지연 퇴거명령 예약 가치
	if bool(engine.delayed_eviction_for.get(foe, false)):
		score += 3.5
	if bool(engine.delayed_eviction_for.get(viewer, false)):
		score -= 3.5

	return score


static func _card_value(engine: GameEngine, card: CardData, r: int, c: int) -> float:
	if card == null:
		return 0.0
	if card.is_meat():
		return 1.2 + float(card.innate_atk + card.innate_hp) * 0.35

	var val := float(card.atk) * 1.45 + float(card.hp) * 1.05 + float(card.defense) * 0.85
	val += float(maxi(0, card.pending_attack_boost)) * 1.2
	val += float(card.keywords.size()) * 0.4

	if card.is_hero():
		val += 6.0
	if card.category == CardData.Category.BUILDING:
		val += 0.8
	if card.is_tree():
		val += float(int(card.meta.get("tree_stage", 1))) * 0.8
	if bool(card.meta.get("return", false)):
		val += 1.4
	if bool(card.meta.get("slaughter", false)):
		val += 0.8

	# 탑승 기동요새 위협도
	if engine.is_boarded_fortress(card, r, c):
		val += 3.5 + float(card.atk) * 0.5

	return val


static func _estimate_enemy_best_reply(sim: GameEngine, viewer: int) -> float:
	var foe := 2 if viewer == 1 else 1
	var best_reply := 0.0

	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			for enemy in sim.get_cards_at(r, c):
				if enemy.owner != foe or enemy.atk <= 0:
					continue
				if enemy.category == CardData.Category.BUILDING and enemy.building_type in ["statue", "tent"]:
					continue
				if enemy.category == CardData.Category.UNIT and (enemy.behavior == "spirit" or bool(enemy.meta.get("no_attack", false))):
					continue

				# 다음 턴 적이 즉시 닿을 수 있는 공격 범위 평가
				var range_cells := sim.get_attack_range_cells(enemy.id)
				for pt in range_cells:
					var victim := sim.get_card_at(pt.x, pt.y)
					if victim == null or victim.owner != viewer:
						continue
					var eff_dmg := enemy.atk
					if enemy.category == CardData.Category.UNIT and enemy.behavior == "mage":
						var dealt := mini(eff_dmg, victim.hp)
						var kill := eff_dmg >= victim.hp
						var threat := float(dealt) * 1.4 + (_card_value(sim, victim, pt.x, pt.y) * 2.2 if kill else 0.0)
						best_reply = maxf(best_reply, threat)
					else:
						var total_eff := eff_dmg + (int(enemy.meta.get("demolition", 0)) if victim.category == CardData.Category.BUILDING else 0)
						var dealt := mini(total_eff, victim.defense + victim.hp)
						var kill := total_eff >= (victim.defense + victim.hp)
						var threat := float(dealt) * 1.2 + (_card_value(sim, victim, pt.x, pt.y) * 2.2 if kill else 0.0)
						best_reply = maxf(best_reply, threat)

	return best_reply
