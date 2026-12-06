class_name GameEngine
extends RefCounted

## 순수 게임 로직 엔진 (UI / Node 의존성 0%)
## A~D 정식 규칙 + 6-1 도살자 오크 + 6-2 트리로드 엘프(수용 공존, 나무 3단계 성장, 사원/사제/엔트로드) 구현.

const ROWS := 4
const COLS := 4
const WIN_CAPTURE_COUNT := 9

const DIR_ORTHO: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const DIR_4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const DIR_8: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]

enum Phase { DRAW, PLAY }

var turn_number: int = 1
var current_player: int = 1
var phase: Phase = Phase.DRAW

# winner: 0 = 진행 중, 1 = P1 승, 2 = P2 승, -1 = 무승부
var winner: int = 0
var is_game_over: bool = false
var exhaustion_final_turn: bool = false
var slaughter_used_this_turn := {1: false, 2: false}
var hero_promoted := {1: false, 2: false}
var board_switch_this_turn := {1: "", 2: ""} # "boarded" | "unboarded" | ""
var delayed_eviction_for := {1: false, 2: false}

var races := {1: "slaughter_orc", 2: "treelord_elf"}
var decks := {}
var hands := {1: [], 2: []}
var graveyard := {1: [], 2: []}

# 공존 칸 지원: grid[r][c] = { "unit": CardData|null, "building": CardData|null }
var grid: Array = []
var _next_id_ref: Array = [1]


func _race_modules() -> Array:
	var reg := load("res://scripts/core/races/RaceRegistry.gd") as GDScript
	return reg.get_modules()


## 현재 엔진 전체 상태의 깊은 복제 (AI 수읽기·응수 평가용)
func clone_state() -> GameEngine:
	var copy := GameEngine.new()
	copy.turn_number = turn_number
	copy.current_player = current_player
	copy.phase = phase
	copy.winner = winner
	copy.is_game_over = is_game_over
	copy.exhaustion_final_turn = exhaustion_final_turn
	copy.slaughter_used_this_turn = slaughter_used_this_turn.duplicate()
	copy.hero_promoted = hero_promoted.duplicate()
	copy.board_switch_this_turn = board_switch_this_turn.duplicate()
	copy.delayed_eviction_for = delayed_eviction_for.duplicate()
	copy.races = races.duplicate()
	copy._next_id_ref = [_next_id_ref[0]]

	copy.grid.clear()
	for r in ROWS:
		var row_arr: Array = []
		for c in COLS:
			var u: CardData = grid[r][c]["unit"]
			var b: CardData = grid[r][c]["building"]
			row_arr.append({
				"unit": u.clone_runtime() if u != null else null,
				"building": b.clone_runtime() if b != null else null,
			})
		copy.grid.append(row_arr)

	copy.decks = {1: {}, 2: {}}
	copy.hands = {1: [], 2: []}
	copy.graveyard = {1: [], 2: []}
	for p in [1, 2]:
		for cat in [CardData.Category.UNIT, CardData.Category.BUILDING, CardData.Category.MAGIC]:
			var pile_copy: Array = []
			for cd in decks[p][cat]:
				pile_copy.append((cd as CardData).clone_runtime())
			copy.decks[p][cat] = pile_copy
		for cd in hands[p]:
			copy.hands[p].append((cd as CardData).clone_runtime())
		for cd in graveyard[p]:
			copy.graveyard[p].append((cd as CardData).clone_runtime())

	return copy


func start_new_game(p1_race: String = "slaughter_orc", p2_race: String = "treelord_elf") -> Array[GameEvent]:
	var db := load("res://scripts/core/CardDatabase.gd") as GDScript
	var p1_ids: Array = db.get_default_deck_ids(p1_race)
	var p2_ids: Array = db.get_default_deck_ids(p2_race)
	return start_new_game_with_decks(p1_ids, p2_ids, p1_race, p2_race)


## 커스텀 덱(카드 ID 리스트)으로 대전 시작 — Phase 4 덱 빌더 연동용
func start_new_game_with_decks(
	p1_deck_ids: Array,
	p2_deck_ids: Array,
	p1_race: String = "slaughter_orc",
	p2_race: String = "treelord_elf"
) -> Array[GameEvent]:
	var db := load("res://scripts/core/CardDatabase.gd") as GDScript
	var events: Array[GameEvent] = []
	_next_id_ref = [1]
	turn_number = 1
	current_player = 1
	phase = Phase.DRAW
	winner = 0
	is_game_over = false
	exhaustion_final_turn = false
	slaughter_used_this_turn = {1: false, 2: false}
	hero_promoted = {1: false, 2: false}
	board_switch_this_turn = {1: "", 2: ""}
	delayed_eviction_for = {1: false, 2: false}
	races = {1: p1_race, 2: p2_race}

	grid.clear()
	for r in ROWS:
		var row_arr: Array = []
		for c in COLS:
			row_arr.append({"unit": null, "building": null})
		grid.append(row_arr)

	decks = {
		1: db.build_decks_from_card_ids(p1_deck_ids, 1, _next_id_ref),
		2: db.build_decks_from_card_ids(p2_deck_ids, 2, _next_id_ref),
	}
	hands = {1: [], 2: []}
	graveyard = {1: [], 2: []}

	events.append(GameEvent.make(GameEvent.Type.GAME_START, {"p1_race": p1_race, "p2_race": p2_race}))

	for p in [1, 2]:
		for cat in [CardData.Category.UNIT, CardData.Category.BUILDING, CardData.Category.MAGIC]:
			var drawn := _pop_deck(p, cat)
			if drawn != null:
				hands[p].append(drawn)
				events.append(GameEvent.make(GameEvent.Type.DRAW_CARD, {
					"player": p, "card": drawn, "initial": true,
				}))

	events.append(GameEvent.make(GameEvent.Type.TURN_START, {"player": current_player, "turn": turn_number}))
	events.append(GameEvent.make(GameEvent.Type.PHASE_CHANGE, {"player": current_player, "phase": phase}))
	events.append(_make_capture_event())
	return events


func _pop_deck(player: int, category: CardData.Category) -> CardData:
	var pile: Array = decks[player][category]
	return null if pile.is_empty() else pile.pop_back()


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


func get_unit_at(r: int, c: int) -> CardData:
	return grid[r][c]["unit"] if in_bounds(r, c) else null


func get_building_at(r: int, c: int) -> CardData:
	return grid[r][c]["building"] if in_bounds(r, c) else null


func is_cell_empty(r: int, c: int) -> bool:
	return in_bounds(r, c) and grid[r][c]["unit"] == null and grid[r][c]["building"] == null


func is_cell_coexisting(r: int, c: int) -> bool:
	return in_bounds(r, c) and grid[r][c]["unit"] != null and grid[r][c]["building"] != null


func get_coexist_mode(r: int, c: int) -> String:
	if not is_cell_coexisting(r, c):
		return ""
	var b := get_building_at(r, c)
	if b != null and b.building_type == "mobile_fortress":
		return "boarding"
	return "housing"


## 전투 공격 우선 대상: 탑승(boarding)은 탑승자(유닛) 우선, 수용(housing)은 건물 우선!
func get_card_at(r: int, c: int) -> CardData:
	if not in_bounds(r, c):
		return null
	var b: CardData = grid[r][c]["building"]
	var u: CardData = grid[r][c]["unit"]
	if b != null and u != null:
		return u if b.building_type == "mobile_fortress" else b
	return b if b != null else u


func get_cards_at(r: int, c: int) -> Array[CardData]:
	var res: Array[CardData] = []
	if not in_bounds(r, c):
		return res
	if grid[r][c]["building"] != null:
		res.append(grid[r][c]["building"])
	if grid[r][c]["unit"] != null:
		res.append(grid[r][c]["unit"])
	return res


func set_card_at(r: int, c: int, card: CardData) -> void:
	if not in_bounds(r, c):
		return
	if card == null:
		grid[r][c]["unit"] = null
		grid[r][c]["building"] = null
		return
	var slot := "unit" if card.category == CardData.Category.UNIT else "building"
	grid[r][c][slot] = card


func clear_slot(r: int, c: int, card: CardData) -> void:
	if not in_bounds(r, c) or card == null:
		return
	if grid[r][c]["unit"] == card:
		grid[r][c]["unit"] = null
	if grid[r][c]["building"] == card:
		grid[r][c]["building"] = null


func can_coexist(building: CardData, unit: CardData) -> bool:
	if building == null or unit == null:
		return false
	if bool(building.meta.get("eviction_mark", false)):
		return false
	if building.building_type == "mobile_fortress" and str(board_switch_this_turn.get(unit.owner, "")) == "unboarded":
		return false
	return building.owner == unit.owner and building.allows_unit_coexist()


func is_boarded_fortress(card: CardData, r: int, c: int) -> bool:
	return card != null and card.category == CardData.Category.BUILDING \
		and card.building_type == "mobile_fortress" and get_unit_at(r, c) != null


func _has_boarding_effect(card: CardData, r: int, c: int, eff: String) -> bool:
	if not is_boarded_fortress(card, r, c):
		return false
	var list: Array = card.meta.get("boarding_effects", [])
	return list.has(eff)


func _on_unit_boarded_fortress(building: CardData, unit: CardData) -> void:
	if building == null or unit == null or building.building_type != "mobile_fortress":
		return
	board_switch_this_turn[unit.owner] = "boarded"
	if building.owner == current_player:
		building.move_chances = maxi(building.move_chances, 1)
		building.attack_chances = maxi(building.attack_chances, 1)
		building.moved_this_turn = false


func get_cell_owner(r: int, c: int) -> int:
	var b := get_building_at(r, c)
	if b != null:
		return b.owner
	var u := get_unit_at(r, c)
	return u.owner if u != null else 0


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
			var u: CardData = grid[r][c]["unit"]
			if u != null and u.id == card_id:
				return {"r": r, "c": c, "slot": "unit", "card": u}
			var b: CardData = grid[r][c]["building"]
			if b != null and b.id == card_id:
				return {"r": r, "c": c, "slot": "building", "card": b}
	return {}


func find_card_in_hand(player: int, card_id: int) -> CardData:
	for c in hands[player]:
		if c.id == card_id:
			return c
	return null


func _grant_basic_actions(card: CardData) -> void:
	card.moved_this_turn = false
	card.active_used_this_turn = false
	if card.hero_summon_lock_turn == turn_number:
		card.move_chances = 0
		card.attack_chances = 0
		return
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
			"mobile_fortress":
				var found := find_card_on_board(card.id)
				var boarded := (not found.is_empty()) and get_unit_at(int(found["r"]), int(found["c"])) != null
				card.move_chances = 1 if boarded else 0
				card.attack_chances = 1
			_:
				card.move_chances = 0
				card.attack_chances = 0
	else:
		card.move_chances = 0
		card.attack_chances = 0


func _clear_all_action_chances() -> void:
	for r in ROWS:
		for c in COLS:
			for card in get_cards_at(r, c):
				card.move_chances = 0
				card.attack_chances = 0
				card.moved_this_turn = false


func _alloc_id() -> int:
	var val: int = _next_id_ref[0]
	_next_id_ref[0] = val + 1
	return val


func _has_ally_card_with_meta(player: int, meta_key: String) -> bool:
	for r in ROWS:
		for c in COLS:
			for card in get_cards_at(r, c):
				if card.owner == player and bool(card.meta.get(meta_key, false)):
					return true
	return false


func _sync_hero_auras() -> void:
	for p in [1, 2]:
		var aura_bonus: int = 0
		for r in ROWS:
			for c in COLS:
				for h in get_cards_at(r, c):
					if h.owner == p and int(h.meta.get("hero_maxhp_aura", 0)) > 0:
						aura_bonus += int(h.meta["hero_maxhp_aura"])
		for r in ROWS:
			for c in COLS:
				for card in get_cards_at(r, c):
					if card.owner != p:
						continue
					var target_bonus: int = 0 if int(card.meta.get("hero_maxhp_aura", 0)) > 0 else aura_bonus
					var diff: int = target_bonus - card.hero_aura_hp_bonus
					if diff != 0:
						card.max_hp = maxi(1, card.max_hp + diff)
						card.hp = mini(card.hp, card.max_hp)
						card.hero_aura_hp_bonus = target_bonus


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
		"player": player, "card": card, "initial": false,
	}))

	if are_all_decks_empty():
		exhaustion_final_turn = true

	phase = Phase.PLAY
	events.append(GameEvent.make(GameEvent.Type.PHASE_CHANGE, {"player": player, "phase": phase}))
	return events


## 핸드 카드의 배치 / 마법 / 소환 가능 칸 조회
func get_valid_play_cells(player: int, card: CardData) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if is_game_over or player != current_player or phase != Phase.PLAY or card == null:
		return cells

	if card.category == CardData.Category.MAGIC:
		if card.meta.get("magic_type", "") == "summon":
			# just sit: 미탑승 아군 기동요새 1장 지정
			if str(card.meta.get("summon_on", "")) == "unboarded_mobile_fortress":
				if str(board_switch_this_turn.get(player, "")) == "unboarded":
					return cells
				for r in ROWS:
					for c in COLS:
						var b := get_building_at(r, c)
						if b != null and b.owner == player and b.building_type == "mobile_fortress" \
							and get_unit_at(r, c) == null and not bool(b.meta.get("eviction_mark", false)):
							cells.append(Vector2i(r, c))
				return cells
			# 녹지화: 적 카드가 없는 행의 빈 칸만 지정 가능
			if str(card.meta.get("space_effect", "")) == "tree_row":
				for r in ROWS:
					var has_enemy := false
					for c in COLS:
						var o := get_cell_owner(r, c)
						if o != 0 and o != player:
							has_enemy = true
							break
					if has_enemy:
						continue
					for c in COLS:
						if is_cell_empty(r, c):
							cells.append(Vector2i(r, c))
				return cells
			# 일반 소환 마법: 보드의 아무 빈 칸
			for r in ROWS:
				for c in COLS:
					if is_cell_empty(r, c):
						cells.append(Vector2i(r, c))
			return cells

		var kind: String = str(card.meta.get("spell_kind", "damage"))
		if kind in ["slaughter_grant", "tree_sacrifice"] and get_valid_second_targets(player, card).is_empty():
			return cells
		for r in ROWS:
			for c in COLS:
				if kind == "damage":
					var t := get_card_at(r, c)
					if t != null and t.owner != player:
						cells.append(Vector2i(r, c))
				elif kind == "heal":
					var t := get_card_at(r, c)
					if t != null and t.owner == player and t.hp < t.max_hp:
						cells.append(Vector2i(r, c))
				elif kind in ["destroy_damaged_unit", "slaughter_grant"]:
					var u := get_unit_at(r, c)
					if u != null and u.owner != player and u.hp < u.max_hp:
						cells.append(Vector2i(r, c))
				elif kind == "rapid_growth":
					var b := get_building_at(r, c)
					if b != null and b.owner == player and b.is_tree() and int(b.meta.get("tree_stage", 1)) < 3:
						cells.append(Vector2i(r, c))
				elif kind == "tree_sacrifice":
					var b := get_building_at(r, c)
					if b != null and b.owner == player and b.is_tree() and get_unit_at(r, c) == null:
						cells.append(Vector2i(r, c))
				elif kind == "destroy_building":
					var b := get_building_at(r, c)
					if b != null and b.owner != player:
						cells.append(Vector2i(r, c))
				elif kind == "eviction_order":
					# 대상 지정 없이 보드 아무 칸에 드롭하여 발동
					cells.append(Vector2i(r, c))
		return cells

	# 일반 배치 (유닛 / 건물): 자기 1행(P1 = 3행, P2 = 0행) 빈 칸 또는 아군 수용 가능 건물 칸
	var home_row := ROWS - 1 if player == 1 else 0
	for c in COLS:
		if card.category == CardData.Category.UNIT:
			if get_unit_at(home_row, c) != null:
				continue
			var b := get_building_at(home_row, c)
			if b == null or can_coexist(b, card):
				cells.append(Vector2i(home_row, c))
		else:
			if get_building_at(home_row, c) != null:
				continue
			var u := get_unit_at(home_row, c)
			if u == null or can_coexist(card, u):
				cells.append(Vector2i(home_row, c))
	return cells


func get_valid_second_targets(player: int, card: CardData) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if card == null:
		return cells
	var kind: String = str(card.meta.get("spell_kind", ""))
	if kind in ["slaughter_grant", "tree_sacrifice"]:
		for r in ROWS:
			for c in COLS:
				var u := get_unit_at(r, c)
				if u != null and u.owner == player:
					cells.append(Vector2i(r, c))
	return cells


## 핸드에서 카드 사용
func play_card(player: int, card_id: int, target_r: int, target_c: int, second_r: int = -1, second_c: int = -1) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	if is_game_over or player != current_player or phase != Phase.PLAY:
		return events

	var card := find_card_in_hand(player, card_id)
	if card == null:
		return events

	var valid := get_valid_play_cells(player, card)
	if not valid.has(Vector2i(target_r, target_c)):
		return events

	var kind: String = str(card.meta.get("spell_kind", "damage"))
	if card.category == CardData.Category.MAGIC and kind in ["slaughter_grant", "tree_sacrifice"]:
		var valid2 := get_valid_second_targets(player, card)
		if not valid2.has(Vector2i(second_r, second_c)):
			return events

	hands[player].erase(card)

	if card.category == CardData.Category.MAGIC:
		if card.meta.get("magic_type", "") == "summon":
			# 녹지화: 선택한 행의 모든 빈 칸에 씨앗 나무 소환 (마법 카드는 묘지 이동)
			if str(card.meta.get("space_effect", "")) == "tree_row":
				graveyard[player].append(card)
				events.append(GameEvent.make(GameEvent.Type.SPELL_CAST, {
					"player": player, "card": card, "target_r": target_r, "target_c": target_c, "spell_kind": "heal",
				}))
				for c in COLS:
					if is_cell_empty(target_r, c):
						var tree := CardData.create_plain_tree(_alloc_id(), player, 1)
						set_card_at(target_r, c, tree)
						events.append(GameEvent.make(GameEvent.Type.SUMMON, {
							"player": player, "card": tree, "r": target_r, "c": c,
						}))
				_sync_hero_auras()
				events.append_array(_check_capture_victory())
				return events

			# 일반 소환 마법 (just sit 포함)
			var spec: Dictionary = card.meta.get("summon_as", {})
			card.transform_from_summon_spec(spec)
			card.summoned_turn = turn_number
			_grant_basic_actions(card)
			set_card_at(target_r, target_c, card)
			var host_b := get_building_at(target_r, target_c)
			if host_b != null and card.category == CardData.Category.UNIT:
				_on_unit_boarded_fortress(host_b, card)
			_sync_hero_auras()

			events.append(GameEvent.make(GameEvent.Type.SUMMON, {
				"player": player, "card": card, "r": target_r, "c": target_c, "from_summon_magic": true,
			}))
			events.append_array(_check_capture_victory())
			return events

		# 일반 마법
		graveyard[player].append(card)
		var val: int = int(card.meta.get("value", 2))
		events.append(GameEvent.make(GameEvent.Type.SPELL_CAST, {
			"player": player, "card": card, "target_r": target_r, "target_c": target_c, "spell_kind": kind,
		}))

		if kind == "damage":
			var target := get_card_at(target_r, target_c)
			if target != null:
				events.append_array(_apply_damage(target, val, target_r, target_c, true, null, false))
		elif kind == "heal":
			var target := get_card_at(target_r, target_c)
			if target != null and target.hp < target.max_hp:
				var before_hp: int = target.hp
				target.hp = mini(target.max_hp, target.hp + val)
				events.append(GameEvent.make(GameEvent.Type.HEAL, {
					"card": target, "amount": target.hp - before_hp, "r": target_r, "c": target_c, "hp_after": target.hp,
				}))
		else:
			for mod in _race_modules():
				var res: Dictionary = mod.execute_spell(self, player, card, kind, target_r, target_c, second_r, second_c)
				if bool(res.get("handled", false)):
					events.append_array(res.get("events", []))
					break

		_sync_hero_auras()
		events.append_array(_check_capture_victory())
		return events

	# 일반 배치
	card.summoned_turn = turn_number
	set_card_at(target_r, target_c, card)
	_grant_basic_actions(card)
	var b_at := get_building_at(target_r, target_c)
	var u_at := get_unit_at(target_r, target_c)
	if b_at != null and u_at != null and b_at.building_type == "mobile_fortress":
		_on_unit_boarded_fortress(b_at, u_at)
	_sync_hero_auras()

	events.append(GameEvent.make(GameEvent.Type.SUMMON, {
		"player": player, "card": card, "r": target_r, "c": target_c, "from_summon_magic": false,
	}))
	events.append_array(_check_capture_victory())
	return events


## 보드 위 기물의 이동 가능 칸 조회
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

	var r: int = found["r"]
	var c: int = found["c"]
	# 수용(공존) 중인 유닛은 개별 이동 불가
	if card.category == CardData.Category.UNIT and get_building_at(r, c) != null:
		return moves

	var dirs: Array[Vector2i] = []
	if card.category == CardData.Category.UNIT:
		dirs = DIR_8 if card.behavior == "spirit" else DIR_4
	elif card.category == CardData.Category.BUILDING and card.building_type == "tent":
		dirs = DIR_8
	elif is_boarded_fortress(card, r, c):
		# 돌진 전차(advance_only): 앞 방향 1칸만 이동
		if _has_boarding_effect(card, r, c, "advance_only"):
			dirs.append(Vector2i(-1, 0) if card.owner == 1 else Vector2i(1, 0))
		else:
			dirs = DIR_4
	else:
		return moves

	for d in dirs:
		var nr: int = r + d.x
		var nc: int = c + d.y
		if not in_bounds(nr, nc):
			continue
		if card.category == CardData.Category.UNIT:
			if get_unit_at(nr, nc) != null:
				continue
			var b := get_building_at(nr, nc)
			if b == null or can_coexist(b, card):
				moves.append(Vector2i(nr, nc))
		else:
			if is_cell_empty(nr, nc):
				moves.append(Vector2i(nr, nc))
	return moves


## 보드 위 기물의 실제 공격 가능한 사거리 칸 조회
## (아군 칸 제외, 공성 시 적 유닛 제외, 공격 불가 상태/기병 선이동 미완료 시 빈 배열)
func get_attack_range_cells(card_id: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if is_game_over or phase != Phase.PLAY:
		return cells
	var found := find_card_on_board(card_id)
	if found.is_empty():
		return cells
	var card: CardData = found["card"]
	if card.owner != current_player or card.attack_chances <= 0 or card.atk <= 0:
		return cells

	var r: int = found["r"]
	var c: int = found["c"]
	var dirs: Array[Vector2i] = []
	var siege_only := false

	if card.category == CardData.Category.UNIT:
		if bool(card.meta.get("no_attack", false)):
			return cells
		match card.behavior:
			"warrior":
				dirs = DIR_4
			"rider":
				if not card.moved_this_turn:
					return cells
				dirs = DIR_4
			"archer", "mage":
				dirs = DIR_8
			_:
				return cells
	elif card.category == CardData.Category.BUILDING and card.building_type == "fortress":
		dirs = DIR_8
	elif card.category == CardData.Category.BUILDING and card.building_type == "mobile_fortress":
		if is_boarded_fortress(card, r, c):
			if not card.moved_this_turn:
				return cells
			dirs = DIR_4
			siege_only = _has_boarding_effect(card, r, c, "siege")
		else:
			dirs = DIR_8
	else:
		return cells

	for d in dirs:
		var nr: int = r + d.x
		var nc: int = c + d.y
		if not in_bounds(nr, nc):
			continue
		var occ := get_card_at(nr, nc)
		# 아군이 있는 칸은 공격 가능 칸으로 표시하지 않음
		if occ != null and occ.owner == card.owner:
			continue
		# 상대방을 공격할 수 없는 경우(공성인데 적 유닛)도 표시하지 않음
		if occ != null and occ.owner != card.owner and siege_only and occ.category != CardData.Category.BUILDING:
			continue
		cells.append(Vector2i(nr, nc))
	return cells


## 규칙 위반 / 행동 불가 사유 설명 (UI '주의!:' 팝업용)
func explain_cannot_play_card(player: int, card: CardData, target_r: int, target_c: int) -> String:
	if is_game_over:
		return "주의!: 이미 종료된 게임입니다."
	if player != current_player:
		return "주의!: 상대 턴에는 카드를 사용할 수 없습니다."
	if phase == Phase.DRAW:
		return "주의!: 드로우 단계입니다. 먼저 우측 더미에서 카드를 1장 뽑으세요."
	if card == null:
		return "주의!: 선택된 카드가 없습니다."

	if card.category == CardData.Category.MAGIC:
		if card.meta.get("magic_type", "") == "summon":
			if str(card.meta.get("summon_on", "")) == "unboarded_mobile_fortress":
				if str(board_switch_this_turn.get(player, "")) == "unboarded":
					return "주의!: 같은 턴에 하차와 탑승을 동시에 할 수 없습니다."
				return "주의!: 미탑승 상태인 아군 기동요새 칸에만 사용할 수 있습니다."
			if str(card.meta.get("space_effect", "")) == "tree_row":
				return "주의!: 적 카드가 없는 행의 빈 칸에만 녹지화를 사용할 수 있습니다."
			return "주의!: 빈 칸에만 소환 마법을 사용할 수 있습니다."

		var kind: String = str(card.meta.get("spell_kind", "damage"))
		match kind:
			"heal":
				var t := get_card_at(target_r, target_c)
				if t != null and t.owner == player and t.hp >= t.max_hp:
					return "주의!: 이미 최대 체력인 아군은 회복할 수 없습니다. (초과 회복 금지)"
				return "주의!: 체력이 깎인 아군 카드만 회복 대상으로 지정할 수 있습니다."
			"damage":
				return "주의!: 적 카드가 있는 칸만 대상으로 지정할 수 있습니다."
			"destroy_damaged_unit":
				return "주의!: 체력이 깎인(부상 상태) 적 유닛만 파괴할 수 있습니다."
			"slaughter_grant":
				if get_valid_second_targets(player, card).is_empty():
					return "주의!: 공격력을 부여받을 아군 유닛이 필드에 없어 발동할 수 없습니다."
				return "주의!: 체력이 깎인(부상 상태) 적 유닛만 대상으로 지정할 수 있습니다."
			"rapid_growth":
				return "주의!: 아직 성장 중인 아군 나무(씨앗·묘목)만 지정할 수 있습니다."
			"tree_sacrifice":
				if get_valid_second_targets(player, card).is_empty():
					return "주의!: 스탯을 부여받을 아군 유닛이 필드에 없어 발동할 수 없습니다."
				return "주의!: 유닛을 수용 중이지 않은 아군 나무만 희생할 수 있습니다."
			"destroy_building":
				return "주의!: 적 건물만 강제 철거 대상으로 지정할 수 있습니다."
		return "주의!: 해당 칸에는 이 마법을 사용할 수 없습니다."

	var home_row := ROWS - 1 if player == 1 else 0
	if target_r != home_row:
		return "주의!: 유닛과 건물은 자기 1행(맨 아래 줄)에만 배치할 수 있습니다."
	if get_cell_owner(target_r, target_c) != 0 and get_cell_owner(target_r, target_c) != player:
		return "주의!: 적 카드가 있는 칸에는 배치할 수 없습니다."
	return "주의!: 이미 카드가 있어 배치(또는 공존)할 수 없는 칸입니다."


func explain_cannot_board_action(card_id: int, target_r: int, target_c: int) -> String:
	if is_game_over:
		return "주의!: 이미 종료된 게임입니다."
	if phase == Phase.DRAW:
		return "주의!: 드로우 단계입니다. 먼저 우측 더미에서 카드를 1장 뽑으세요."
	var found := find_card_on_board(card_id)
	if found.is_empty():
		return "주의!: 보드에 없는 카드입니다."
	var card: CardData = found["card"]
	var r: int = found["r"]
	var c: int = found["c"]

	if card.owner != current_player:
		return "주의!: 상대 카드는 조종할 수 없습니다."
	if card.hero_summon_lock_turn == turn_number:
		return "주의!: 프로모션으로 특수 소환된 영웅은 소환된 턴에 행동할 수 없습니다."

	var target := get_card_at(target_r, target_c)
	# 적 칸에 드롭(공격 시도)한 경우
	if target != null and target.owner != card.owner:
		if bool(card.meta.get("no_attack", false)):
			return "주의!: %s은(는) 일반 공격을 할 수 없습니다." % card.name
		if card.atk <= 0 or card.behavior == "spirit" or (card.category == CardData.Category.BUILDING and card.building_type in ["statue", "tent"]):
			return "주의!: %s은(는) 공격할 수 없는 카드입니다." % card.name
		if card.attack_chances <= 0:
			if card.behavior == "archer":
				return "주의!: 궁수는 한 턴에 이동과 공격 중 하나만 사용할 수 있습니다."
			return "주의!: 이번 턴 공격 기회를 이미 모두 사용했습니다."
		if (card.behavior == "rider" or is_boarded_fortress(card, r, c)) and not card.moved_this_turn:
			return "주의!: 기병 규칙 카드는 이번 턴에 먼저 1칸 이동해야 공격할 수 있습니다."
		if _has_boarding_effect(card, r, c, "siege") and target.category != CardData.Category.BUILDING:
			return "주의!: 공성 효과로 인해 건물만 공격 대상으로 지정할 수 있습니다."
		return "주의!: 공격 사거리 밖의 대상입니다."

	# 아군 칸에 드롭한 경우
	if target != null and target.owner == card.owner:
		if target_r == r and target_c == c:
			return ""
		return "주의!: 아군이 있는 칸은 공격하거나 겹쳐 이동할 수 없습니다."

	# 빈 칸에 드롭(이동 시도)한 경우
	if card.category == CardData.Category.UNIT and get_building_at(r, c) != null:
		return "주의!: 건물에 수용/탑승 중인 유닛은 개별 이동할 수 없습니다. 먼저 '하차/수용 해제'를 사용하세요."
	if card.category == CardData.Category.BUILDING and card.building_type in ["statue", "fortress"]:
		return "주의!: 석상과 요새 건물은 이동할 수 없습니다."
	if card.category == CardData.Category.BUILDING and card.building_type == "mobile_fortress" and not is_boarded_fortress(card, r, c):
		return "주의!: 미탑승 기동요새는 이동할 수 없습니다. 유닛이 탑승해야 이동합니다."
	if card.move_chances <= 0:
		if card.behavior == "archer":
			return "주의!: 궁수는 한 턴에 이동과 공격 중 하나만 사용할 수 있습니다."
		return "주의!: 이번 턴 이동 기회를 이미 모두 사용했습니다."
	if _has_boarding_effect(card, r, c, "advance_only"):
		return "주의!: 돌진 전차는 탑승 시 앞 방향 1칸으로만 전진할 수 있습니다."
	return "주의!: 이동 가능 사거리 밖의 칸입니다."


## 보드 위 기물의 공격 가능 칸 조회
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
	var siege_only := false
	if card.category == CardData.Category.UNIT:
		if bool(card.meta.get("no_attack", false)):
			return targets
		match card.behavior:
			"warrior":
				dirs = DIR_4
			"rider":
				if not card.moved_this_turn:
					return targets
				dirs = DIR_4
			"archer", "mage":
				dirs = DIR_8
			_:
				return targets
	elif card.category == CardData.Category.BUILDING and card.building_type == "fortress":
		dirs = DIR_8
	elif card.category == CardData.Category.BUILDING and card.building_type == "mobile_fortress":
		var r0: int = found["r"]
		var c0: int = found["c"]
		if is_boarded_fortress(card, r0, c0):
			if not card.moved_this_turn:
				return targets
			dirs = DIR_4
			siege_only = _has_boarding_effect(card, r0, c0, "siege")
		else:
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
			if siege_only and enemy.category != CardData.Category.BUILDING:
				continue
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

	var carried_unit: CardData = null
	if card.category == CardData.Category.BUILDING:
		carried_unit = get_unit_at(from_r, from_c)

	clear_slot(from_r, from_c, card)
	set_card_at(to_r, to_c, card)
	if carried_unit != null:
		clear_slot(from_r, from_c, carried_unit)
		set_card_at(to_r, to_c, carried_unit)

	card.move_chances -= 1
	card.moved_this_turn = true

	# 유닛이 기동요새로 이동해 탑승한 경우
	if card.category == CardData.Category.UNIT:
		var host := get_building_at(to_r, to_c)
		if host != null and host.building_type == "mobile_fortress":
			_on_unit_boarded_fortress(host, card)

	if card.category == CardData.Category.UNIT and card.behavior == "archer":
		card.attack_chances = maxi(0, card.attack_chances - 1)
	elif card.category == CardData.Category.UNIT and card.behavior == "spirit":
		card.attack_chances = 0

	var move_payload := {
		"card": card, "from_r": from_r, "from_c": from_c, "to_r": to_r, "to_c": to_c,
	}
	if card.category == CardData.Category.UNIT:
		var host_at := get_building_at(to_r, to_c)
		if host_at != null and host_at.is_tree():
			move_payload["fx_tag"] = "housing_enter"
			move_payload["host_tree_id"] = host_at.id
	events.append(GameEvent.make(GameEvent.Type.MOVE, move_payload))
	if carried_unit != null:
		events.append(GameEvent.make(GameEvent.Type.MOVE, {
			"card": carried_unit, "from_r": from_r, "from_c": from_c, "to_r": to_r, "to_c": to_c,
		}))
	events.append_array(_check_capture_victory())
	return events


## 공격 실행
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
	if attacker.category == CardData.Category.UNIT and attacker.behavior == "archer":
		attacker.move_chances = maxi(0, attacker.move_chances - 1)
	elif (attacker.category == CardData.Category.UNIT and attacker.behavior == "rider") \
		or is_boarded_fortress(attacker, from_r, from_c):
		attacker.moved_this_turn = false

	var is_effect_dmg := attacker.category == CardData.Category.UNIT and attacker.behavior == "mage"
	var total_dmg: int = attacker.atk + attacker.pending_attack_boost
	attacker.pending_attack_boost = 0
	if defender.category == CardData.Category.BUILDING:
		total_dmg += int(attacker.meta.get("demolition", 0))

	var has_overkill := _has_boarding_effect(attacker, from_r, from_c, "overkill")

	events.append(GameEvent.make(GameEvent.Type.ATTACK, {
		"attacker": attacker, "defender": defender,
		"from_r": from_r, "from_c": from_c, "to_r": target_r, "to_c": target_c,
		"is_effect_damage": is_effect_dmg,
	}))

	events.append_array(_apply_damage(defender, total_dmg, target_r, target_c, is_effect_dmg, attacker, not is_effect_dmg))

	# 폭주 전차 오라: 아군 건물이 적 처치 시 추가행동력 +1
	if defender.hp <= 0 and attacker.category == CardData.Category.BUILDING and not find_card_on_board(attacker.id).is_empty():
		if _has_ally_card_with_meta(attacker.owner, "building_kill_action_aura"):
			attacker.move_chances += 1
			attacker.attack_chances += 1
			events.append(GameEvent.make(GameEvent.Type.BUFF, {"card": attacker, "stat": "action", "amount": 1, "r": from_r, "c": from_c}))

	# 압살(overkill): 적 처치 후 그 칸이 비어 있으면 공격자(공존체 포함) 자동 전진
	if has_overkill and defender.hp <= 0 and is_cell_empty(target_r, target_c) and not find_card_on_board(attacker.id).is_empty():
		var carried := get_unit_at(from_r, from_c)
		clear_slot(from_r, from_c, attacker)
		set_card_at(target_r, target_c, attacker)
		events.append(GameEvent.make(GameEvent.Type.MOVE, {"card": attacker, "from_r": from_r, "from_c": from_c, "to_r": target_r, "to_c": target_c}))
		if carried != null:
			clear_slot(from_r, from_c, carried)
			set_card_at(target_r, target_c, carried)
			events.append(GameEvent.make(GameEvent.Type.MOVE, {"card": carried, "from_r": from_r, "from_c": from_c, "to_r": target_r, "to_c": target_c}))

	_sync_hero_auras()
	events.append_array(_check_capture_victory())
	return events


func _force_evict_unit(unit: CardData, from_r: int, from_c: int) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	clear_slot(from_r, from_c, unit)
	for d in DIR_4:
		var nr: int = from_r + d.x
		var nc: int = from_c + d.y
		if is_cell_empty(nr, nc):
			set_card_at(nr, nc, unit)
			events.append(GameEvent.make(GameEvent.Type.MOVE, {"card": unit, "from_r": from_r, "from_c": from_c, "to_r": nr, "to_c": nc}))
			return events
	# 인접 빈 칸이 없으면 묘지 이동
	graveyard[unit.owner].append(unit)
	events.append(GameEvent.make(GameEvent.Type.DESTROY, {"card": unit, "r": from_r, "c": from_c}))
	return events


## 피해 계산 (전투/효과 피해 + 전투 흡혈 + 사망 트리거)
func _apply_damage(target: CardData, raw_amount: int, r: int, c: int, is_effect_damage: bool, attacker: CardData = null, allow_slaughter: bool = true) -> Array[GameEvent]:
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
		"card": target, "amount": dmg, "def_absorbed": def_absorbed, "hp_lost": hp_lost,
		"is_effect_damage": is_effect_damage, "r": r, "c": c,
		"hp_after": target.hp, "def_after": target.defense,
	}))

	# 갈고리 도살자 패시브: 아군 유닛 전투 흡혈
	if not is_effect_damage and hp_lost > 0 and attacker != null and attacker.category == CardData.Category.UNIT:
		if _has_ally_card_with_meta(attacker.owner, "hero_lifesteal") and attacker.hp < attacker.max_hp:
			var a_pos := find_card_on_board(attacker.id)
			if not a_pos.is_empty():
				var before_hp := attacker.hp
				attacker.hp = mini(attacker.max_hp, attacker.hp + hp_lost)
				var healed := attacker.hp - before_hp
				if healed > 0:
					events.append(GameEvent.make(GameEvent.Type.HEAL, {
						"card": attacker, "amount": healed, "r": a_pos["r"], "c": a_pos["c"], "hp_after": attacker.hp,
						"fx_tag": "lifesteal_bite",
					}))

	if target.hp <= 0:
		var killer_owner: int = attacker.owner if attacker != null else (2 if target.owner == 1 else 1)
		events.append_array(_destroy_card_directly(target, r, c, killer_owner, allow_slaughter and not is_effect_damage, attacker))
	return events


func _destroy_card_directly(target: CardData, r: int, c: int, killer_owner: int, is_combat_kill: bool, attacker: CardData = null) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	clear_slot(r, c, target)
	graveyard[target.owner].append(target)

	var will_slaughter: bool = is_combat_kill and target.category == CardData.Category.UNIT \
		and attacker != null and bool(attacker.meta.get("slaughter", false)) \
		and not bool(slaughter_used_this_turn.get(attacker.owner, false))
	var is_dwarf_bldg_smash: bool = target.category == CardData.Category.BUILDING \
		and (str(races.get(killer_owner, "")) == "pilot_dwarf" or (attacker != null and attacker.race == "pilot_dwarf"))
	var destroy_fx := ""
	if will_slaughter:
		destroy_fx = "slaughter_cleaver"
	elif is_dwarf_bldg_smash:
		destroy_fx = "dwarf_hammer_smash"
	events.append(GameEvent.make(GameEvent.Type.DESTROY, {"card": target, "r": r, "c": c, "fx_tag": destroy_fx}))

	# 공존 붕괴: 건물이 파괴되면 수용되어 있던 내부 유닛도 함께 파괴
	if target.category == CardData.Category.BUILDING:
		var housed_unit := get_unit_at(r, c)
		if housed_unit != null:
			events.append_array(_destroy_card_directly(housed_unit, r, c, killer_owner, false, null))
	elif target.category == CardData.Category.UNIT:
		# 탑승자 사망 시 기동요새는 생존하고 미탑승 상태로 복귀
		var host_b := get_building_at(r, c)
		if host_b != null and host_b.building_type == "mobile_fortress":
			host_b.move_chances = 0
			host_b.moved_this_turn = false

	# 1) 덫 반격: 전투 처치 시 공격자 동반 처치 (도살 미발동)
	if is_combat_kill and bool(target.meta.get("trap_retaliation_kill", false)) and attacker != null:
		var a_pos := find_card_on_board(attacker.id)
		if not a_pos.is_empty():
			events.append_array(_destroy_card_directly(attacker, a_pos["r"], a_pos["c"], target.owner, false, null))

	# 2) 사망 소환 경합 (도살 vs 귀환): 턴 소유자 패시브 우선!
	if is_cell_empty(r, c):
		var can_slaughter: bool = is_combat_kill and target.category == CardData.Category.UNIT \
			and attacker != null and bool(attacker.meta.get("slaughter", false)) \
			and not bool(slaughter_used_this_turn.get(attacker.owner, false))
		var can_return_killer: bool = attacker != null and bool(attacker.meta.get("return_on_kill", false))
		var can_return_target: bool = bool(target.meta.get("return", false))

		# 턴 소유자 기준 후보 우선 처리
		var spawned := false
		if can_slaughter and attacker.owner == current_player:
			slaughter_used_this_turn[attacker.owner] = true
			var meat := CardData.create_meat(_alloc_id(), attacker.owner, target)
			set_card_at(r, c, meat)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": attacker.owner, "card": meat, "r": r, "c": c, "is_meat": true}))
			spawned = true
		elif can_return_killer and attacker.owner == current_player:
			var tree := CardData.create_plain_tree(_alloc_id(), attacker.owner, 1)
			set_card_at(r, c, tree)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": attacker.owner, "card": tree, "r": r, "c": c}))
			spawned = true
		elif can_return_target and target.owner == current_player:
			var tree := CardData.create_plain_tree(_alloc_id(), target.owner, 1)
			set_card_at(r, c, tree)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": target.owner, "card": tree, "r": r, "c": c}))
			spawned = true

		# 턴 소유자가 소환하지 않았으면 상대측 후보 처리
		if not spawned and is_cell_empty(r, c):
			if can_return_target:
				var tree := CardData.create_plain_tree(_alloc_id(), target.owner, 1)
				set_card_at(r, c, tree)
				events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": target.owner, "card": tree, "r": r, "c": c}))
				spawned = true
			elif can_slaughter:
				slaughter_used_this_turn[attacker.owner] = true
				var meat := CardData.create_meat(_alloc_id(), attacker.owner, target)
				set_card_at(r, c, meat)
				events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": attacker.owner, "card": meat, "r": r, "c": c, "is_meat": true}))
				spawned = true

	# 3) 오크 푸줏간 패시브: 적에게 죽은 아군 유닛 자리에 아군 고기 소환
	if target.category == CardData.Category.UNIT and is_cell_empty(r, c) \
		and killer_owner != target.owner and _has_ally_card_with_meta(target.owner, "slaughter_on_ally_death"):
		var ally_meat := CardData.create_meat(_alloc_id(), target.owner, target)
		set_card_at(r, c, ally_meat)
		events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": target.owner, "card": ally_meat, "r": r, "c": c, "is_meat": true}))

	_sync_hero_auras()
	return events


## ---------------- 액티브 효과 & 영웅 프로모션 ----------------

func _count_ally_cards_by_name(player: int, card_name: String) -> int:
	var cnt := 0
	for r in ROWS:
		for c in COLS:
			for card in get_cards_at(r, c):
				if card.owner == player and card.name == card_name:
					cnt += 1
	return cnt


func get_active_specs(card_id: int) -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	if is_game_over or phase != Phase.PLAY:
		return specs
	var found := find_card_on_board(card_id)
	if found.is_empty():
		return specs
	var card: CardData = found["card"]
	if card.owner != current_player or card.hero_summon_lock_turn == turn_number:
		return specs

	var has_full_action := card.move_chances >= 1 and card.attack_chances >= 1
	var r0: int = int(found["r"])
	var c0: int = int(found["c"])

	# 종족별 전용 액티브 수집 (RaceRegistry 모듈 위임)
	for mod in _race_modules():
		mod.collect_active_specs(self, card, r0, c0, has_full_action, specs)

	# 공통 액티브 1: 공존 해제 / 하차 (건물·유닛 어느 쪽을 선택해도 공존 중이면 표시)
	var co_mode := get_coexist_mode(r0, c0)
	if co_mode != "":
		var can_release := (co_mode == "housing") or (str(board_switch_this_turn.get(card.owner, "")) != "boarded")
		if can_release and not get_active_targets(card_id, "unboard", 1).is_empty():
			specs.append({"id": "unboard", "label": "하차" if co_mode == "boarding" else "수용 해제", "steps": 1})

	# 공통 액티브 2: 영웅 프로모션 (상대 1행의 비공존 비영웅 아군 유닛)
	var promo_row := 0 if card.owner == 1 else (ROWS - 1)
	if card.category == CardData.Category.UNIT and not card.is_hero() \
		and not bool(hero_promoted.get(card.owner, false)) and r0 == promo_row \
		and get_building_at(r0, c0) == null:
		if CardData.create_hero(card.race, 0, card.owner) != null:
			specs.append({"id": "promote", "label": "영웅 프로모션", "steps": 0})

	return specs


func get_active_targets(card_id: int, active_id: String, step: int = 1) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var found := find_card_on_board(card_id)
	if found.is_empty():
		return cells
	var card: CardData = found["card"]
	var r: int = found["r"]
	var c: int = found["c"]

	if active_id == "unboard":
		var crew := get_unit_at(r, c)
		if crew != null:
			for d in DIR_4:
				var nr: int = r + d.x
				var nc: int = c + d.y
				if not in_bounds(nr, nc) or get_unit_at(nr, nc) != null:
					continue
				var nb := get_building_at(nr, nc)
				if nb == null or can_coexist(nb, crew):
					cells.append(Vector2i(nr, nc))
		return cells

	for mod in _race_modules():
		var res: Dictionary = mod.get_active_targets(self, card, r, c, active_id, step)
		if bool(res.get("handled", false)):
			var raw_cells: Array = res.get("cells", [])
			for pt in raw_cells:
				cells.append(pt)
			return cells

	return cells


func _find_graveyard_building(player: int) -> CardData:
	var gy: Array = graveyard[player]
	for i in range(gy.size() - 1, -1, -1):
		var c: CardData = gy[i]
		if c.category == CardData.Category.BUILDING and not c.is_meat():
			return c
	return null


func execute_active(card_id: int, active_id: String, t1: Vector2i = Vector2i(-1, -1), t2: Vector2i = Vector2i(-1, -1)) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	var found := find_card_on_board(card_id)
	if found.is_empty():
		return events
	var card: CardData = found["card"]
	var r: int = found["r"]
	var c: int = found["c"]

	match active_id:
		"unboard":
			var co_mode := get_coexist_mode(r, c)
			if co_mode == "" or not get_active_targets(card_id, "unboard", 1).has(t1):
				return events
			if co_mode == "boarding" and str(board_switch_this_turn.get(card.owner, "")) == "boarded":
				return events
			var crew := get_unit_at(r, c)
			var host_b := get_building_at(r, c)
			if crew == null:
				return events
			if co_mode == "boarding":
				board_switch_this_turn[card.owner] = "unboarded"
				if host_b != null:
					host_b.move_chances = 0
					host_b.moved_this_turn = false
			clear_slot(r, c, crew)
			set_card_at(t1.x, t1.y, crew)
			var dest_b := get_building_at(t1.x, t1.y)
			if dest_b != null and dest_b.building_type == "mobile_fortress":
				_on_unit_boarded_fortress(dest_b, crew)
			events.append(GameEvent.make(GameEvent.Type.MOVE, {"card": crew, "from_r": r, "from_c": c, "to_r": t1.x, "to_c": t1.y}))

		"promote":
			var hero := CardData.create_hero(card.race, _alloc_id(), card.owner)
			if hero == null or bool(hero_promoted.get(card.owner, false)):
				return events
			hero_promoted[card.owner] = true
			clear_slot(r, c, card)
			graveyard[card.owner].append(card)
			events.append(GameEvent.make(GameEvent.Type.DESTROY, {"card": card, "r": r, "c": c}))
			hero.summoned_turn = turn_number
			hero.hero_summon_lock_turn = turn_number
			_grant_basic_actions(hero)
			set_card_at(r, c, hero)
			events.append(GameEvent.make(GameEvent.Type.PROMOTE, {"player": card.owner, "card": hero, "r": r, "c": c}))

		_:
			for mod in _race_modules():
				var res: Dictionary = mod.execute_active(self, card, r, c, active_id, t1, t2)
				if bool(res.get("handled", false)):
					events.append_array(res.get("events", []))
					break

	_sync_hero_auras()
	events.append_array(_check_capture_victory())
	return events


func _make_capture_event() -> GameEvent:
	var scores := get_capture_scores()
	return GameEvent.make(GameEvent.Type.CAPTURE_UPDATE, {"p1": scores[1], "p2": scores[2], "goal": WIN_CAPTURE_COUNT})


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


## 항복: 상대 항복 시 승리
func surrender(player: int) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	if is_game_over or (player != 1 and player != 2):
		return events
	var opponent := 2 if player == 1 else 1
	winner = opponent
	is_game_over = true
	_clear_all_action_chances()
	events.append(GameEvent.make(GameEvent.Type.GAME_OVER, {
		"winner": opponent, "reason": "surrender", "surrendered_player": player,
	}))
	return events


## 턴 종료
func end_turn() -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	if is_game_over:
		return events

	# 엔트로드 패시브: 턴 종료 시 아군 고목 나무 전체 ATK+1 / 최대HP+1
	if _has_ally_card_with_meta(current_player, "forest_lord"):
		for r in ROWS:
			for c in COLS:
				var b := get_building_at(r, c)
				if b != null and b.owner == current_player and b.is_tree() and int(b.meta.get("tree_stage", 1)) >= 3:
					b.atk += 1
					b.max_hp += 1
					b.hp += 1
					events.append(GameEvent.make(GameEvent.Type.BUFF, {"card": b, "stat": "max_hp", "amount": 1, "r": r, "c": c}))

	_clear_all_action_chances()

	if exhaustion_final_turn:
		var scores := get_capture_scores()
		is_game_over = true
		winner = 1 if scores[1] > scores[2] else (2 if scores[2] > scores[1] else -1)
		events.append(GameEvent.make(GameEvent.Type.GAME_OVER, {
			"winner": winner, "reason": "deck_exhausted", "p1": scores[1], "p2": scores[2],
		}))
		return events

	turn_number += 1
	current_player = 1 if (turn_number % 2 == 1) else 2
	slaughter_used_this_turn[current_player] = false
	board_switch_this_turn[current_player] = ""

	# 퇴거명령 지연 발동: 현재 플레이어의 모든 공존 가능 건물에 퇴거 표식 & 강제 분리
	if bool(delayed_eviction_for.get(current_player, false)):
		delayed_eviction_for[current_player] = false
		for r in ROWS:
			for c in COLS:
				var b := get_building_at(r, c)
				if b != null and b.owner == current_player and b.allows_unit_coexist():
					b.meta["eviction_mark"] = true
					var u := get_unit_at(r, c)
					if u != null:
						events.append_array(_force_evict_unit(u, r, c))

	# 소유자 턴 시작마다 미완성 나무 1단계 성장 (씨앗 -> 묘목 -> 고목)
	for r in ROWS:
		for c in COLS:
			var b := get_building_at(r, c)
			if b != null and b.owner == current_player and b.is_tree() and int(b.meta.get("tree_stage", 1)) < 3:
				var next_stage := int(b.meta.get("tree_stage", 1)) + 1
				b.set_tree_stage(next_stage)
				events.append(GameEvent.make(GameEvent.Type.GROW, {"card": b, "stage": next_stage, "r": r, "c": c}))

	# 새 턴 소유자 기물 기본행동력 지급
	for r in ROWS:
		for c in COLS:
			for card in get_cards_at(r, c):
				if card.owner == current_player:
					_grant_basic_actions(card)

	phase = Phase.PLAY if get_player_total_deck_count(current_player) == 0 else Phase.DRAW
	events.append(GameEvent.make(GameEvent.Type.TURN_START, {"player": current_player, "turn": turn_number}))
	events.append(GameEvent.make(GameEvent.Type.PHASE_CHANGE, {"player": current_player, "phase": phase}))
	return events


## 범용 평가 AI 턴 실행 (AIPlayer.gd 위임 — P1/P2 및 하/중/상 난이도 지원)
func run_ai_turn(player: int = 2, difficulty: String = "normal") -> Array[GameEvent]:
	var ai := load("res://scripts/core/AIPlayer.gd") as GDScript
	return ai.run_turn(self, player, difficulty)
