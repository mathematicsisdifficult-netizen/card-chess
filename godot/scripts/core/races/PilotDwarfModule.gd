class_name PilotDwarfModule
extends "res://scripts/core/races/RaceModule.gd"

## 조종사 드워프 전용 기믹 모듈
## - 액티브: 조종(control), 굴착(excavate), 회전 공격(spin), 재건설(reconstruct), 폭주 요새 융합(fortress_fuse)
## - 마법: 강제 철거(destroy_building), 퇴거명령(eviction_order)


func get_race_id() -> String:
	return "pilot_dwarf"


func collect_active_specs(
	engine: GameEngine,
	card: CardData,
	r: int,
	c: int,
	has_full_action: bool,
	specs: Array[Dictionary]
) -> void:
	# 탑승 기동요새 액티브 (조종 / 굴착 / 회전)
	var host_fort := engine.get_building_at(r, c)
	if engine.is_boarded_fortress(host_fort, r, c):
		var crew := engine.get_unit_at(r, c)
		if crew != null and crew.meta.has("control") and not crew.active_used_this_turn \
			and host_fort.move_chances >= 1 and host_fort.attack_chances >= 1:
			var ctl: Dictionary = crew.meta["control"]
			var ok_heal := str(ctl.get("id", "")) != "heal" or host_fort.hp < host_fort.max_hp
			if ok_heal:
				specs.append({"id": "control", "label": str(ctl.get("label", "조종")), "steps": 0})
		if card == host_fort and engine._has_boarding_effect(host_fort, r, c, "excavate") and not host_fort.active_used_this_turn \
			and not engine.get_active_targets(host_fort.id, "excavate", 1).is_empty():
			specs.append({"id": "excavate", "label": "굴착 (임시ATK)", "steps": 1})
		if card == host_fort and engine._has_boarding_effect(host_fort, r, c, "spin") and host_fort.move_chances >= 1:
			specs.append({"id": "spin", "label": "회전 공격", "steps": 0})

	# 수석 노동자: 재건설
	if card.meta.has("reconstruct") and has_full_action and engine.get_building_at(r, c) == null:
		var max_uses: int = int(card.meta["reconstruct"].get("uses", 1))
		if card.reconstruct_used < max_uses and engine._find_graveyard_building(card.owner) != null:
			specs.append({"id": "reconstruct", "label": "재건설", "steps": 0})

	# 폭주 전차: 폭주 요새 융합 (게임당 1회)
	if bool(card.meta.get("fortress_fuse", false)) and not card.fuse_used:
		if not engine.get_active_targets(card.id, "fortress_fuse", 1).is_empty():
			specs.append({"id": "fortress_fuse", "label": "폭주 요새 융합", "steps": 1})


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
		"excavate":
			for d in GameEngine.DIR_4:
				var nr: int = r + d.x
				var nc: int = c + d.y
				if engine.is_cell_empty(nr, nc):
					cells.append(Vector2i(nr, nc))
			return {"handled": true, "cells": cells}

		"fortress_fuse":
			for tr in GameEngine.ROWS:
				for tc in GameEngine.COLS:
					var b := engine.get_building_at(tr, tc)
					if b != null and b.owner == card.owner and b.building_type == "mobile_fortress" and engine.get_unit_at(tr, tc) == null:
						cells.append(Vector2i(tr, tc))
			return {"handled": true, "cells": cells}

	return {"handled": false}


func execute_active(
	engine: GameEngine,
	card: CardData,
	r: int,
	c: int,
	active_id: String,
	t1: Vector2i,
	_t2: Vector2i
) -> Dictionary:
	var events: Array[GameEvent] = []
	match active_id:
		"control":
			var host_f := engine.get_building_at(r, c)
			var crew := engine.get_unit_at(r, c)
			if host_f == null or crew == null or not crew.meta.has("control") or crew.active_used_this_turn \
				or host_f.move_chances < 1 or host_f.attack_chances < 1:
				return {"handled": true, "events": events}
			crew.active_used_this_turn = true
			var ctl: Dictionary = crew.meta["control"]
			var cid_type: String = str(ctl.get("id", ""))
			var cval: int = int(ctl.get("value", 1))
			if cid_type == "extra_action":
				host_f.move_chances += cval
				host_f.attack_chances += cval
				events.append(GameEvent.make(GameEvent.Type.BUFF, {"card": host_f, "stat": "action", "amount": cval, "r": r, "c": c}))
			elif cid_type == "heal" and host_f.hp < host_f.max_hp:
				var before_hp := host_f.hp
				host_f.hp = mini(host_f.max_hp, host_f.hp + cval)
				events.append(GameEvent.make(GameEvent.Type.HEAL, {"card": host_f, "amount": host_f.hp - before_hp, "r": r, "c": c, "hp_after": host_f.hp}))
			return {"handled": true, "events": events}

		"excavate":
			if card.active_used_this_turn or not engine.get_active_targets(card.id, "excavate", 1).has(t1):
				return {"handled": true, "events": events}
			card.active_used_this_turn = true
			var row_bonus: int = (GameEngine.ROWS - t1.x) if card.owner == 1 else (t1.x + 1)
			card.pending_attack_boost = row_bonus
			events.append(GameEvent.make(GameEvent.Type.BUFF, {"card": card, "stat": "atk", "amount": row_bonus, "r": r, "c": c}))
			return {"handled": true, "events": events}

		"spin":
			if card.move_chances < 1:
				return {"handled": true, "events": events}
			card.move_chances -= 1
			card.moved_this_turn = true
			var dmg: int = card.atk + card.pending_attack_boost
			card.pending_attack_boost = 0
			for d in GameEngine.DIR_4:
				var nr: int = r + d.x
				var nc: int = c + d.y
				var t := engine.get_card_at(nr, nc)
				if t != null:
					var final_dmg: int = dmg + (int(card.meta.get("demolition", 0)) if t.category == CardData.Category.BUILDING else 0)
					events.append_array(engine._apply_damage(t, final_dmg, nr, nc, false, card, false))
			return {"handled": true, "events": events}

		"reconstruct":
			var b_rec := engine._find_graveyard_building(card.owner)
			if b_rec == null or card.move_chances < 1 or card.attack_chances < 1 or engine.get_building_at(r, c) != null:
				return {"handled": true, "events": events}
			card.reconstruct_used += 1
			card.move_chances -= 1
			card.attack_chances -= 1
			engine.graveyard[card.owner].erase(b_rec)
			b_rec.atk = b_rec.innate_atk
			b_rec.hp = b_rec.innate_hp
			b_rec.max_hp = b_rec.innate_hp
			b_rec.defense = b_rec.innate_defense
			b_rec.max_defense = b_rec.innate_defense
			engine.set_card_at(r, c, b_rec)
			engine._grant_basic_actions(b_rec)
			if b_rec.building_type == "mobile_fortress":
				engine._on_unit_boarded_fortress(b_rec, card)
			events.append(GameEvent.make(GameEvent.Type.SUMMON, {"player": card.owner, "card": b_rec, "r": r, "c": c}))
			return {"handled": true, "events": events}

		"fortress_fuse":
			if card.fuse_used or not engine.get_active_targets(card.id, "fortress_fuse", 1).has(t1):
				return {"handled": true, "events": events}
			var fort := engine.get_building_at(t1.x, t1.y)
			if fort == null:
				return {"handled": true, "events": events}
			card.fuse_used = true
			var fused := CardData.create_rampage_fortress(engine._alloc_id(), card.owner, card, fort)
			engine.clear_slot(r, c, card)
			engine.clear_slot(t1.x, t1.y, fort)
			engine.graveyard[card.owner].append(card)
			engine.graveyard[card.owner].append(fort)
			events.append(GameEvent.make(GameEvent.Type.DESTROY, {"card": card, "r": r, "c": c}))
			events.append(GameEvent.make(GameEvent.Type.DESTROY, {"card": fort, "r": t1.x, "c": t1.y}))
			engine._grant_basic_actions(fused)
			engine.set_card_at(t1.x, t1.y, fused)
			events.append(GameEvent.make(GameEvent.Type.PROMOTE, {"player": card.owner, "card": fused, "r": t1.x, "c": t1.y}))
			return {"handled": true, "events": events}

	return {"handled": false}


func execute_spell(
	engine: GameEngine,
	player: int,
	card: CardData,
	kind: String,
	target_r: int,
	target_c: int,
	_second_r: int,
	_second_c: int
) -> Dictionary:
	var events: Array[GameEvent] = []
	match kind:
		"destroy_building":
			var b := engine.get_building_at(target_r, target_c)
			if b != null:
				var u := engine.get_unit_at(target_r, target_c)
				if u != null:
					events.append_array(engine._force_evict_unit(u, target_r, target_c))
				var b_dest := engine._destroy_card_directly(b, target_r, target_c, player, false)
				if not b_dest.is_empty():
					b_dest[0].payload["fx_tag"] = "dwarf_hammer_smash"
				events.append_array(b_dest)
			return {"handled": true, "events": events}

		"eviction_order":
			var enemy_p := 2 if player == 1 else 1
			engine.delayed_eviction_for[enemy_p] = true
			events.append(GameEvent.make(GameEvent.Type.BUFF, {
				"card": card, "stat": "eviction", "amount": 1, "r": target_r, "c": target_c,
			}))
			return {"handled": true, "events": events}

	return {"handled": false}
