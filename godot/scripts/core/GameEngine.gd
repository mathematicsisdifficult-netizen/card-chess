class_name GameEngine
extends RefCounted

## 순수 게임 로직 엔진 (UI / Node 의존성 0%)
## RULES.md A~D 정식 규칙 + 확정된 3가지 사양(양쪽 더미 소진 후 턴 종료 시 게임 종료,
## 소환 마법 즉시 행동 가능, 변환 상태 그대로 묘지 이동)을 구현한다.

const ROWS := 4
const COLS := 4
const WIN_CAPTURE_COUNT := 9

const DIR_ORTHO: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const DIR_8: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]

enum Phase { DRAW, PLAY }

# 전역 턴 번호 (홀수 = P1, 짝수 = P2)
var turn_number: int = 1
var current_player: int = 1
var phase: Phase = Phase.DRAW

# winner: 0 = 진행 중, 1 = P1 승, 2 = P2 승, -1 = 무승부
var winner: int = 0
var is_game_over: bool = false
var exhaustion_final_turn: bool = false

var races := {1: "slaughter_orc", 2: "treelord_elf"}
var decks := {} # { player_id: { Category: Array[CardData] } }
var hands := {1: [], 2: []}
var graveyard := {1: [], 2: []}

# A~D 기본 규칙: 1칸 1장 (CardData 또는 null)
var grid: Array = []
var _next_id_ref: Array = [1]


func start_new_game(p1_race: String = "slaughter_orc", p2_race: String = "treelord_elf") -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	_next_id_ref = [1]
	turn_number = 1
	current_player = 1
	phase = Phase.DRAW
	winner = 0
	is_game_over = false
	exhaustion_final_turn = false
	races = {1: p1_race, 2: p2_race}

	grid.clear()
	for r in ROWS:
		var row_arr: Array = []
		for c in COLS:
			row_arr.append(null)
		grid.append(row_arr)

	decks = {
		1: CardData.build_sample_decks(p1_race, 1, _next_id_ref),
		2: CardData.build_sample_decks(p2_race, 2, _next_id_ref),
	}
	hands = {1: [], 2: []}
	graveyard = {1: [], 2: []}

	events.append(GameEvent.make(GameEvent.Type.GAME_START, {
		"p1_race": p1_race,
		"p2_race": p2_race,
	}))

	# 시작 손패: 유닛 1 + 건물 1 + 마법 1 = 3장
	for p in [1, 2]:
		for cat in [CardData.Category.UNIT, CardData.Category.BUILDING, CardData.Category.MAGIC]:
			var drawn := _pop_deck(p, cat)
			if drawn != null:
				hands[p].append(drawn)
				events.append(GameEvent.make(GameEvent.Type.DRAW_CARD, {
					"player": p,
					"card": drawn,
					"initial": true,
				}))

	events.append(GameEvent.make(GameEvent.Type.TURN_START, {
		"player": current_player,
		"turn": turn_number,
	}))
	events.append(GameEvent.make(GameEvent.Type.PHASE_CHANGE, {
		"player": current_player,
		"phase": phase,
	}))
	events.append(_make_capture_event())
	return events


func _pop_deck(player: int, category: CardData.Category) -> CardData:
	var pile: Array = decks[player][category]
	if pile.is_empty():
		return null
	return pile.pop_back()


func get_deck_count(player: int, category: CardData.Category) -> int:
	return decks[player][category].size()


func get_player_total_deck_count(player: int) -> int:
	return get_deck_count(player, CardData.Category.UNIT) \
		+ get_deck_count(player, CardData.Category.BUILDING) \
		+ get_deck_count(player, CardData.Category.MAGIC)


func are_all_decks_empty() -> bool:
	return get_player_total_deck_count(1) == 0 and get_player_total_deck_count(2) == 0


func in_bounds(r: int, c: int) -> bool:
	return r >= 0 and r < ROWS and c >= 0 and c < COLS


func get_card_at(r: int, c: int) -> CardData:
	if not in_bounds(r, c):
		return null
	return grid[r][c]


func get_cell_owner(r: int, c: int) -> int:
	var card := get_card_at(r, c)
	return card.owner if card != null else 0


func get_capture_scores() -> Dictionary:
	var p1 := 0
	var p2 := 0
	for r in ROWS:
		for c in COLS:
			var o := get_cell_owner(r, c)
			if o == 1:
				p1 += 1
			elif o == 2:
				p2 += 1
	return {1: p1, 2: p2}


func find_card_on_board(card_id: int) -> Dictionary:
	for r in ROWS:
		for c in COLS:
			var card: CardData = grid[r][c]
			if card != null and card.id == card_id:
				return {"r": r, "c": c, "card": card}
	return {}


func find_card_in_hand(player: int, card_id: int) -> CardData:
	for c in hands[player]:
		if c.id == card_id:
			return c
	return null


func _grant_basic_actions(card: CardData) -> void:
	card.moved_this_turn = false
	if card.category == CardData.Category.UNIT:
		card.move_chances = 1
		card.attack_chances = 0 if card.behavior == "spirit" else 1
	elif card.category == CardData.Category.BUILDING:
		match card.building_type:
			"fortress":
				card.move_chances = 0
				card.attack_chances = 1
			"tent":
				card.move_chances = 1
				card.attack_chances = 0
			_:
				# statue 등
				card.move_chances = 0
				card.attack_chances = 0
	else:
		card.move_chances = 0
		card.attack_chances = 0


func _clear_all_action_chances() -> void:
	for r in ROWS:
		for c in COLS:
			var card: CardData = grid[r][c]
			if card != null:
				card.move_chances = 0
				card.attack_chances = 0
				card.moved_this_turn = false


## 드로우 단계
func draw_card(player: int, category: CardData.Category) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	if is_game_over or player != current_player or phase != Phase.DRAW:
		return events

	var card := _pop_deck(player, category)
	if card == null:
		return events

	hands[player].append(card)
	events.append(GameEvent.make(GameEvent.Type.DRAW_CARD, {
		"player": player,
		"card": card,
		"initial": false,
	}))

	# A 소진 -> B가 마지막 남은 카드를 드로우해 양쪽 모두 소진되면, 이번 턴 종료 시 게임 종료
	if are_all_decks_empty():
		exhaustion_final_turn = true

	phase = Phase.PLAY
	events.append(GameEvent.make(GameEvent.Type.PHASE_CHANGE, {
		"player": player,
		"phase": phase,
	}))
	return events


## 핸드 카드의 배치 / 마법 / 소환 가능 칸 조회
func get_valid_play_cells(player: int, card: CardData) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if is_game_over or player != current_player or phase != Phase.PLAY or card == null:
		return cells

	if card.category == CardData.Category.MAGIC:
		# 소환 마법: 보드의 아무 빈 칸
		if card.meta.get("magic_type", "") == "summon":
			for r in ROWS:
				for c in COLS:
					if grid[r][c] == null:
						cells.append(Vector2i(r, c))
			return cells

		# 일반 마법 (효과 피해 / 지정 치유)
		var kind: String = str(card.meta.get("spell_kind", "damage"))
		for r in ROWS:
			for c in COLS:
				var target := get_card_at(r, c)
				if target == null:
					continue
				if kind == "damage" and target.owner != player:
					cells.append(Vector2i(r, c))
				elif kind == "heal" and target.owner == player and target.hp < target.max_hp:
					# Over-heal 금지: 이미 최대 HP인 카드는 지정 불가
					cells.append(Vector2i(r, c))
		return cells

	# 일반 배치 (유닛 / 건물): 자기 1행(P1 = 3행, P2 = 0행)의 빈 칸만 허용
	var home_row := ROWS - 1 if player == 1 else 0
	for c in COLS:
		if grid[home_row][c] == null:
			cells.append(Vector2i(home_row, c))
	return cells


## 핸드에서 카드 사용 (일반 배치 / 일반 마법 / 소환 마법)
func play_card(player: int, card_id: int, target_r: int, target_c: int) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	if is_game_over or player != current_player or phase != Phase.PLAY:
		return events

	var card := find_card_in_hand(player, card_id)
	if card == null:
		return events

	var valid := get_valid_play_cells(player, card)
	if not valid.has(Vector2i(target_r, target_c)):
		return events

	hands[player].erase(card)

	if card.category == CardData.Category.MAGIC:
		# 소환 마법: 자기 자신을 유닛/건물로 변환하여 보드에 배치 (묘지 미이동, 즉시 행동 가능)
		if card.meta.get("magic_type", "") == "summon":
			var spec: Dictionary = card.meta.get("summon_as", {})
			card.transform_from_summon_spec(spec)
			card.summoned_turn = turn_number
			_grant_basic_actions(card)
			grid[target_r][target_c] = card

			events.append(GameEvent.make(GameEvent.Type.SUMMON, {
				"player": player,
				"card": card,
				"r": target_r,
				"c": target_c,
				"from_summon_magic": true,
			}))
			events.append_array(_check_capture_victory())
			return events

		# 일반 마법: 사용 후 묘지 이동
		graveyard[player].append(card)
		var target := get_card_at(target_r, target_c)
		var kind: String = str(card.meta.get("spell_kind", "damage"))
		var val: int = int(card.meta.get("value", 2))

		events.append(GameEvent.make(GameEvent.Type.SPELL_CAST, {
			"player": player,
			"card": card,
			"target_r": target_r,
			"target_c": target_c,
			"spell_kind": kind,
		}))

		if target != null:
			if kind == "damage":
				# 마법 효과 피해: DEF 무시
				events.append_array(_apply_damage(target, val, target_r, target_c, true))
			elif kind == "heal" and target.hp < target.max_hp:
				var before_hp: int = target.hp
				target.hp = mini(target.max_hp, target.hp + val)
				var healed: int = target.hp - before_hp
				events.append(GameEvent.make(GameEvent.Type.HEAL, {
					"card": target,
					"amount": healed,
					"r": target_r,
					"c": target_c,
					"hp_after": target.hp,
				}))
		events.append_array(_check_capture_victory())
		return events

	# 일반 배치 (유닛 / 건물): 배치한 턴 즉시 기본행동력 지급
	card.summoned_turn = turn_number
	_grant_basic_actions(card)
	grid[target_r][target_c] = card

	events.append(GameEvent.make(GameEvent.Type.SUMMON, {
		"player": player,
		"card": card,
		"r": target_r,
		"c": target_c,
		"from_summon_magic": false,
	}))
	events.append_array(_check_capture_victory())
	return events


## 보드 위 기물의 이동 가능 칸 조회 (D 규칙)
func get_valid_moves(card_id: int) -> Array[Vector2i]:
	var moves: Array[Vector2i] = []
	if is_game_over or phase != Phase.PLAY:
		return moves

	var found := find_card_on_board(card_id)
	if found.is_empty():
		return moves
	var card: CardData = found["card"]
	if card.owner != current_player or card.move_chances <= 0:
		return moves

	var dirs: Array[Vector2i] = []
	if card.category == CardData.Category.UNIT:
		dirs = DIR_8 if card.behavior == "spirit" else DIR_ORTHO
	elif card.category == CardData.Category.BUILDING and card.building_type == "tent":
		dirs = DIR_8
	else:
		return moves

	var r: int = found["r"]
	var c: int = found["c"]
	for d in dirs:
		var nr: int = r + d.x
		var nc: int = c + d.y
		if in_bounds(nr, nc) and grid[nr][nc] == null:
			moves.append(Vector2i(nr, nc))
	return moves


## 보드 위 기물의 공격 가능 칸 조회 (D 규칙)
func get_valid_attacks(card_id: int) -> Array[Vector2i]:
	var targets: Array[Vector2i] = []
	if is_game_over or phase != Phase.PLAY:
		return targets

	var found := find_card_on_board(card_id)
	if found.is_empty():
		return targets
	var card: CardData = found["card"]
	if card.owner != current_player or card.attack_chances <= 0 or card.atk <= 0:
		return targets

	var dirs: Array[Vector2i] = []
	if card.category == CardData.Category.UNIT:
		match card.behavior:
			"warrior":
				dirs = DIR_ORTHO
			"rider":
				# 기병: 이번 턴 먼저 이동해야 공격 가능
				if not card.moved_this_turn:
					return targets
				dirs = DIR_ORTHO
			"archer", "mage":
				dirs = DIR_8
			_:
				# spirit 등 공격 불가
				return targets
	elif card.category == CardData.Category.BUILDING and card.building_type == "fortress":
		dirs = DIR_8
	else:
		return targets

	var r: int = found["r"]
	var c: int = found["c"]
	for d in dirs:
		var nr: int = r + d.x
		var nc: int = c + d.y
		if not in_bounds(nr, nc):
			continue
		var enemy := get_card_at(nr, nc)
		if enemy != null and enemy.owner != card.owner:
			targets.append(Vector2i(nr, nc))
	return targets


## 이동 실행
func move_piece(card_id: int, to_r: int, to_c: int) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	var valid := get_valid_moves(card_id)
	if not valid.has(Vector2i(to_r, to_c)):
		return events

	var found := find_card_on_board(card_id)
	var card: CardData = found["card"]
	var from_r: int = found["r"]
	var from_c: int = found["c"]

	grid[from_r][from_c] = null
	grid[to_r][to_c] = card
	card.move_chances -= 1
	card.moved_this_turn = true

	# 궁수(이동/공격 택1) 및 정령(이동 시 행동력 전체 소모)
	if card.category == CardData.Category.UNIT and card.behavior in ["archer", "spirit"]:
		card.attack_chances = 0

	events.append(GameEvent.make(GameEvent.Type.MOVE, {
		"card": card,
		"from_r": from_r,
		"from_c": from_c,
		"to_r": to_r,
		"to_c": to_c,
	}))
	events.append_array(_check_capture_victory())
	return events


## 공격 실행 (C 규칙: 일반 공격 반격 없음, 마법사는 효과 피해로 DEF 무시)
func attack_piece(attacker_id: int, target_r: int, target_c: int) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	var valid := get_valid_attacks(attacker_id)
	if not valid.has(Vector2i(target_r, target_c)):
		return events

	var found := find_card_on_board(attacker_id)
	var attacker: CardData = found["card"]
	var from_r: int = found["r"]
	var from_c: int = found["c"]
	var defender := get_card_at(target_r, target_c)
	if defender == null:
		return events

	attacker.attack_chances -= 1
	# 궁수: 이동/공격 택 1
	if attacker.category == CardData.Category.UNIT and attacker.behavior == "archer":
		attacker.move_chances = 0

	var is_effect_dmg := attacker.category == CardData.Category.UNIT and attacker.behavior == "mage"

	events.append(GameEvent.make(GameEvent.Type.ATTACK, {
		"attacker": attacker,
		"defender": defender,
		"from_r": from_r,
		"from_c": from_c,
		"to_r": target_r,
		"to_c": target_c,
		"is_effect_damage": is_effect_dmg,
	}))

	events.append_array(_apply_damage(defender, attacker.atk, target_r, target_c, is_effect_dmg))
	events.append_array(_check_capture_victory())
	return events


## 피해 계산 (C 규칙: 전투 피해 = DEF 영구 차감 후 남은 만큼 HP 감소 / 효과 피해 = DEF 무시)
func _apply_damage(target: CardData, raw_amount: int, r: int, c: int, is_effect_damage: bool) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	var dmg: int = maxi(0, raw_amount)
	var def_absorbed: int = 0
	var hp_lost: int = 0

	if is_effect_damage:
		hp_lost = dmg
		target.hp -= hp_lost
	else:
		def_absorbed = mini(target.defense, dmg)
		target.defense -= def_absorbed
		hp_lost = dmg - def_absorbed
		target.hp -= hp_lost

	events.append(GameEvent.make(GameEvent.Type.DAMAGE, {
		"card": target,
		"amount": dmg,
		"def_absorbed": def_absorbed,
		"hp_lost": hp_lost,
		"is_effect_damage": is_effect_damage,
		"r": r,
		"c": c,
		"hp_after": target.hp,
		"def_after": target.defense,
	}))

	if target.hp <= 0:
		if grid[r][c] == target:
			grid[r][c] = null
		# 소환 마법에서 변환된 카드도 변환된 유닛/건물 상태 그대로 묘지 이동
		graveyard[target.owner].append(target)
		events.append(GameEvent.make(GameEvent.Type.DESTROY, {
			"card": target,
			"r": r,
			"c": c,
		}))
	return events


func _make_capture_event() -> GameEvent:
	var scores := get_capture_scores()
	return GameEvent.make(GameEvent.Type.CAPTURE_UPDATE, {
		"p1": scores[1],
		"p2": scores[2],
		"goal": WIN_CAPTURE_COUNT,
	})


func _check_capture_victory() -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	var scores := get_capture_scores()
	events.append(_make_capture_event())

	if scores[1] >= WIN_CAPTURE_COUNT:
		winner = 1
		is_game_over = true
		events.append(GameEvent.make(GameEvent.Type.GAME_OVER, {"winner": 1, "reason": "capture"}))
	elif scores[2] >= WIN_CAPTURE_COUNT:
		winner = 2
		is_game_over = true
		events.append(GameEvent.make(GameEvent.Type.GAME_OVER, {"winner": 2, "reason": "capture"}))
	return events


## 턴 종료
func end_turn() -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	if is_game_over:
		return events

	# 남은 이동/공격 기회는 이월되지 않고 소멸
	_clear_all_action_chances()

	# 양쪽 모든 더미 소진 턴이었다면 턴 종료 시 점령 칸 비교로 게임 종료
	if exhaustion_final_turn:
		var scores := get_capture_scores()
		is_game_over = true
		if scores[1] > scores[2]:
			winner = 1
		elif scores[2] > scores[1]:
			winner = 2
		else:
			winner = -1 # 무승부
		events.append(GameEvent.make(GameEvent.Type.GAME_OVER, {
			"winner": winner,
			"reason": "deck_exhausted",
			"p1": scores[1],
			"p2": scores[2],
		}))
		return events

	# 전역 턴 번호 증가 (홀수 = P1, 짝수 = P2)
	turn_number += 1
	current_player = 1 if (turn_number % 2 == 1) else 2

	# 새 턴 소유자 기물 기본행동력 지급
	for r in ROWS:
		for c in COLS:
			var card: CardData = grid[r][c]
			if card != null and card.owner == current_player:
				_grant_basic_actions(card)

	# 현재 플레이어의 3개 더미가 모두 비었으면 드로우 생략 -> 즉시 PLAY
	phase = Phase.PLAY if get_player_total_deck_count(current_player) == 0 else Phase.DRAW

	events.append(GameEvent.make(GameEvent.Type.TURN_START, {
		"player": current_player,
		"turn": turn_number,
	}))
	events.append(GameEvent.make(GameEvent.Type.PHASE_CHANGE, {
		"player": current_player,
		"phase": phase,
	}))
	return events


## 간단한 AI 턴 (A~D 정식 규칙 준수)
func run_ai_turn() -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	if is_game_over or current_player != 2:
		return events

	# 1) 드로우 단계 (더미가 남아 있으면 1장 드로우)
	if phase == Phase.DRAW:
		for cat in [CardData.Category.UNIT, CardData.Category.BUILDING, CardData.Category.MAGIC]:
			if get_deck_count(2, cat) > 0:
				events.append_array(draw_card(2, cat))
				break

	# 2) 핸드에서 카드 최대 2장 사용 (배치 / 소환 마법 / 일반 마법)
	var played_count := 0
	var hand_snapshot: Array = hands[2].duplicate()
	for card in hand_snapshot:
		if is_game_over or played_count >= 2:
			break
		var valid := get_valid_play_cells(2, card)
		if valid.is_empty():
			continue
		valid.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x > b.x)
		var chosen: Vector2i = valid[0]
		events.append_array(play_card(2, card.id, chosen.x, chosen.y))
		played_count += 1

	# 3) 보드 위 기물 행동 (이동 -> 공격, 또는 공격 -> 이동)
	var board_ids: Array[int] = []
	for r in ROWS:
		for c in COLS:
			var card: CardData = grid[r][c]
			if card != null and card.owner == 2:
				board_ids.append(card.id)

	for cid in board_ids:
		if is_game_over:
			break
		var found := find_card_on_board(cid)
		if found.is_empty():
			continue
		var card: CardData = found["card"]

		# 기병은 이동 후 공격, 그 외는 공격 가능하면 공격 후 이동
		if card.category == CardData.Category.UNIT and card.behavior == "rider":
			var moves := get_valid_moves(cid)
			if not moves.is_empty():
				moves.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x > b.x)
				events.append_array(move_piece(cid, moves[0].x, moves[0].y))
			var attacks := get_valid_attacks(cid)
			if not attacks.is_empty():
				events.append_array(attack_piece(cid, attacks[0].x, attacks[0].y))
		else:
			var attacks := get_valid_attacks(cid)
			if not attacks.is_empty():
				events.append_array(attack_piece(cid, attacks[0].x, attacks[0].y))
			var moves := get_valid_moves(cid)
			if not moves.is_empty():
				moves.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x > b.x)
				events.append_array(move_piece(cid, moves[0].x, moves[0].y))

	# 4) 턴 종료
	if not is_game_over:
		events.append_array(end_turn())
	return events
