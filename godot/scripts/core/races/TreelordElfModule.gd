class_name TreelordElfModule
extends "res://scripts/core/races/RaceModule.gd"

## 트리로드 엘프 전용 기믹 모듈
## - 액티브: 사제 3종, 사원 3종, 엔트 소환(ent_summon)
## - 마법: 과속성장(rapid_growth), 나무의 희생(tree_sacrifice)


func get_race_id() -> String:
	return "treelord_elf"


func collect_active_specs(
	engine: GameEngine,
	card: CardData,
	_r: int,
	_c: int,
	has_full_action: bool,
	specs: Array[Dictionary]
) -> void:
	# 사제 3종 (행동력 1 소모)
	if card.meta.has("priest_return_grant") and not card.active_used_this_turn and has_full_action:
		if not engine.get_active_targets(card.id, "priest_return_grant", 1).is_empty():
			specs.append({"id": "priest_return_grant", "label": "귀환 부여", "steps": 1})

	if card.meta.has("priest_heal") and not card.active_used_this_turn and has_full_action:
		if not engine.get_active_targets(card.id, "priest_heal", 1).is_empty():
			specs.append({"id": "priest_heal", "label": "회복 +1", "steps": 1})

	if card.meta.has("priest_spirit_summon") and not card.active_used_this_turn and has_full_action:
		if not engine.get_active_targets(card.id, "priest_spirit_summon", 1).is_empty():
			specs.append({"id": "priest_spirit_summon", "label": "바람 정령 소환", "steps": 1})

	# 사원 3종 (비용 없음)
	if card.meta.has("temple_growth") and not card.active_used_this_turn:
		if not engine.get_active_targets(card.id, "temple_growth", 1).is_empty():
			specs.append({"id": "temple_growth", "label": "고목 성장", "steps": 1})

	if card.meta.has("temple_summon") and not card.active_used_this_turn:
		if not engine.get_active_targets(card.id, "temple_summon", 1).is_empty():
			specs.append({"id": "temple_summon", "label": "나무 소환", "steps": 1})

	if card.meta.has("temple_extra_action") and not card.active_used_this_turn:
		if not engine.get_active_targets(card.id, "temple_extra_action", 1).is_empty():
			specs.append({"id": "temple_extra_action", "label": "추가행동력 +1", "steps": 1})

	# 엔트로드: 엔트 소환 (행동력 1 소모)
	if bool(card.meta.get("ent_summon", false)) and not card.active_used_this_turn and has_full_action:
		var has_mature_tree := false
		for tr in GameEngine.ROWS:
			for tc in GameEngine.COLS:
				var b := engine.get_building_at(tr, tc)
				if b != null and b.owner == card.owner and b.is_tree() and int(b.meta.get("tree_stage", 1)) >= 3 and engine.get_unit_at(tr, tc) == null:
					has_mature_tree = true
		if has_mature_tree:
			specs.append({"id": "ent_summon", "label": "엔트 소환", "steps": 0})


func get_active_targets(
	engine: GameEngine,
	card: CardData,
	r: int,
	c: int,
	active_id: String,
	_step: int
) -> Dictionary:
	var cells: Array[Vector2i] = []
	match active_id:
		"priest_return_grant":
			for d in GameEngine.DIR_4:
				var nr: int = r + d.x
				var nc: int = c + d.y
				if not engine.in_bounds(nr, nc):
					continue
				var t := engine.get_card_at(nr, nc)
				if t != null and t.owner == card.owner and not bool(t.meta.get("return", false)):
					cells.append(Vector2i(nr, nc))
			return {"handled": true, "cells": cells}

		"priest_heal":
			for tr in GameEngine.ROWS:
				for tc in GameEngine.COLS:
					var t := engine.get_card_at(tr, tc)
					if t != null and t.owner == card.owner and t.hp < t.max_hp:
						cells.append(Vector2i(tr, tc))
			return {"handled": true, "cells": cells}

		"priest_spirit_summon":
			var temples := engine._count_ally_cards_by_name(card.owner, "바람 사원")
			var spirits := engine._count_ally_cards_by_name(card.owner, "바람 정령")
			if spirits >= temples:
				return {"handled": true, "cells": cells}
			for tr in GameEngine.ROWS:
				for tc in GameEngine.COLS:
					var b := engine.get_building_at(tr, tc)
					if b != null and b.owner == card.owner and b.name == "바람 사원" and engine.get_unit_at(tr, tc) == null:
						cells.append(Vector2i(tr, tc))
			return {"handled": true, "cells": cells}

		"temple_growth":
			for tr in GameEngine.ROWS:
				for tc in GameEngine.COLS:
					var b := engine.get_building_at(tr, tc)
					if b != null and b.owner == card.owner and b.is_tree() and int(b.meta.get("tree_stage", 1)) < 3:
						cells.append(Vector2i(tr, tc))
			return {"handled": true, "cells": cells}

		"temple_summon":
			for tr in GameEngine.ROWS:
				for tc in GameEngine.COLS:
					if engine.is_cell_empty(tr, tc):
						cells.append(Vector2i(tr, tc))
			return {"handled": true, "cells": cells}

		"temple_extra_action":
			for tr in GameEngine.ROWS:
				for tc in GameEngine.COLS:
					var u := engine.get_unit_at(tr, tc)
					if u != null and u.owner == card.owner:
						cells.append(Vector2i(tr, tc))
			return {"handled": true, "cells": cells}

	return {"handled": false}


func execute_active(
	engine: GameEngine,
	card: CardData,
	_r: int,
	_c: int,
	active_id: String,
	t1: Vector2i,
	_t2: Vector2i
) -> Dictionary:
	var events: Array[GameEvent] = []
	match active_id:
		"priest_return_grant":
			if card.active_used_this_turn or card.move_chances < 1 or card.attack_chances < 1 or not engine.get_active_targets(card.id, active_id, 1).has(t1):
				return {"handled": true, "events": events}
			var target := engine.get_card_at(t1.x, t1.y)
			if target == null:
				return {"handled": true, "events": events}
			card.active_used_this_turn = true
			card.move_chances -= 1
			card.attack_chances -= 1
			target.meta["return"] = true
			events.append(GameEvent.make(GameEvent.Type.BUFF, {"card": target, "stat": "return", "amount": 1, "r": t1.x, "c": t1.y, "emerald_wave": true}))
			return {"handled": true, "events": events}

		"priest_heal":
			if card.active_used_this_turn or card.move_chances < 1 or card.attack_chances < 1 or not engine.get_active_targets(card.id, active_id, 1).has(t1):
				return {"handled": true, "events": events}
			var target := engine.get_card_at(t1.x, t1.y)
			if target == null or target.hp >= target.max_hp:
				return {"handled": true, "events": events}
			card.active_used_this_turn = true
			card.move_chances -= 1
			card.attack_chances -= 1
			var val: int = int(card.meta["priest_heal"].get("value", 1))
			var before_hp := target.hp
			target.hp = mini(target.max_hp, target.hp + val)
			events.append(GameEvent.make(GameEvent.Type.HEAL, {"card": target, "amount": target.hp - before_hp, "r": t1.x, "c": t1.y, "hp_after": target.hp, "emerald_wave": true}))
			return {"handled": true, "events": events}

		"priest_spirit_summon":
			if card.active_used_this_turn or card.move_chances < 1 or card.attack_chances < 1 or not engine.get_active_targets(card.id, active_id, 1).has(t1):
				return {"handled": true, "events": events}
			card.active_used_this_turn = true
			card.move_chances -= 1
			card.attack_chances -= 1
			var spirit := CardData.create_wind_spirit(engine._alloc_id(), card.owner)
			engine._grant_basic_actions(spirit)
			engine.set_card_at(t1.x, t1.y, spirit)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": card.owner, "card": spirit, "r": t1.x, "c": t1.y, "emerald_wave": true}))
			return {"handled": true, "events": events}

		"temple_growth":
			if card.active_used_this_turn or not engine.get_active_targets(card.id, active_id, 1).has(t1):
				return {"handled": true, "events": events}
			var tree := engine.get_building_at(t1.x, t1.y)
			if tree == null or not tree.is_tree():
				return {"handled": true, "events": events}
			card.active_used_this_turn = true
			tree.set_tree_stage(3)
			events.append(GameEvent.make(GameEvent.Type.GROW, {"card": tree, "stage": 3, "r": t1.x, "c": t1.y, "emerald_wave": true}))
			return {"handled": true, "events": events}

		"temple_summon":
			if card.active_used_this_turn or not engine.get_active_targets(card.id, active_id, 1).has(t1):
				return {"handled": true, "events": events}
			card.active_used_this_turn = true
			var tree := CardData.create_plain_tree(engine._alloc_id(), card.owner, 1)
			engine.set_card_at(t1.x, t1.y, tree)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": card.owner, "card": tree, "r": t1.x, "c": t1.y, "emerald_wave": true}))
			return {"handled": true, "events": events}

		"temple_extra_action":
			if card.active_used_this_turn or not engine.get_active_targets(card.id, active_id, 1).has(t1):
				return {"handled": true, "events": events}
			var u := engine.get_unit_at(t1.x, t1.y)
			if u == null:
				return {"handled": true, "events": events}
			card.active_used_this_turn = true
			var val: int = int(card.meta["temple_extra_action"].get("value", 1))
			u.move_chances += val
			if u.behavior != "spirit":
				u.attack_chances += val
			events.append(GameEvent.make(GameEvent.Type.BUFF, {"card": u, "stat": "action", "amount": val, "r": t1.x, "c": t1.y, "emerald_wave": true}))
			return {"handled": true, "events": events}

		"ent_summon":
			if card.active_used_this_turn or card.move_chances < 1 or card.attack_chances < 1:
				return {"handled": true, "events": events}
			card.active_used_this_turn = true
			card.move_chances -= 1
			card.attack_chances -= 1
			for tr in GameEngine.ROWS:
				for tc in GameEngine.COLS:
					var b := engine.get_building_at(tr, tc)
					if b != null and b.owner == card.owner and b.is_tree() and int(b.meta.get("tree_stage", 1)) >= 3 and engine.get_unit_at(tr, tc) == null:
						var ent := CardData.create_ent(engine._alloc_id(), card.owner, b)
						engine._grant_basic_actions(ent)
						engine.clear_slot(tr, tc, b)
						engine.graveyard[card.owner].append(b)
						events.append(GameEvent.make(GameEvent.Type.DESTROY, {"card": b, "r": tr, "c": tc}))
						engine.set_card_at(tr, tc, ent)
						events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": card.owner, "card": ent, "r": tr, "c": tc, "emerald_wave": true}))
			return {"handled": true, "events": events}

	return {"handled": false}


func execute_spell(
	engine: GameEngine,
	player: int,
	_card: CardData,
	kind: String,
	target_r: int,
	target_c: int,
	second_r: int,
	second_c: int
) -> Dictionary:
	var events: Array[GameEvent] = []
	match kind:
		"rapid_growth":
			var tree := engine.get_building_at(target_r, target_c)
			if tree != null and tree.is_tree():
				tree.set_tree_stage(3)
				events.append(GameEvent.make(GameEvent.Type.GROW, {
					"card": tree, "stage": 3, "r": target_r, "c": target_c,
				}))
			return {"handled": true, "events": events}

		"tree_sacrifice":
			var tree := engine.get_building_at(target_r, target_c)
			var ally := engine.get_unit_at(second_r, second_c)
			if tree != null and ally != null:
				var g_atk := tree.innate_atk
				var g_hp := tree.innate_hp
				var g_def := tree.innate_defense
				events.append_array(engine._destroy_card_directly(tree, target_r, target_c, player, false))
				ally.atk += g_atk
				ally.max_hp += g_hp
				ally.hp += g_hp
				ally.defense += g_def
				ally.max_defense += g_def
				if g_hp > 0:
					events.append(GameEvent.make(GameEvent.Type.BUFF, {
						"card": ally, "stat": "max_hp", "amount": g_hp, "r": second_r, "c": second_c,
					}))
				if g_def > 0:
					events.append(GameEvent.make(GameEvent.Type.BUFF, {
						"card": ally, "stat": "def", "amount": g_def, "r": second_r, "c": second_c,
					}))
			return {"handled": true, "events": events}

	return {"handled": false}
