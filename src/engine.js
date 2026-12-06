/* Card Chess ? ???????????? ?? */

"use strict";

// Node ??? ???? ?? ?? (??????? ?? ????? ????).
if (typeof module !== "undefined" && module.exports) module.exports = {};

// ????/Node ???? ??? ?? ??? ????.
if (typeof module !== "undefined" && module.exports) module.exports = {};
// ---------- Board ----------
class Board {
  constructor() {
    this.grid = Array.from({ length: ROWS }, () =>
      Array.from({ length: COLS }, () => ({
        unit: null,
        building: null,
        coexist_mode: null,
        locked: false,
        ash: false,
      }))
    );
    this.pendingUsed = [];
  }
  takeUsed() { const used = [...this.pendingUsed]; this.pendingUsed = []; return used; }
  inBounds(r, c) { return r >= 0 && r < ROWS && c >= 0 && c < COLS; }
  cell(r, c) { return this.grid[r][c]; }
  find(cardId) {
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = this.grid[r][c];
        if (cell.unit && cell.unit.id === cardId) return { r, c, slot: "unit", card: cell.unit };
        if (cell.building && cell.building.id === cardId) return { r, c, slot: "building", card: cell.building };
      }
    }
    return null;
  }
  remove(cardId) {
    const found = this.find(cardId);
    if (!found) return null;
    const cell = this.grid[found.r][found.c];
    cell[found.slot] = null;
    if (!cell.unit && !cell.building) {
      cell.coexist_mode = null;
      cell.locked = false;
    }
    return found.card;
  }
  canCoexist(building, unit) { return canCoexist(building, unit); }
  applyBoarding(building, unit) {
    if (!building || !unit) return;
    if (building.boarded_unit_id === unit.id) return;
    if (ENGINE_PATCH.firstTurnBoardingLock && building.building_type === BuildingType.MOBILE_FORTRESS &&
        building.owner === game.turnNumber) {
      building.meta.pending_board_unit_id = unit.id;
      unit.meta.pending_boarded_in = building.id;
      unit.meta.pending_board_turn = game.turnNumber;
      return;
    }
    delete building.meta.pending_board_unit_id;
    delete unit.meta.pending_boarded_in;
    delete unit.meta.pending_board_turn;
    building.boarded_unit_id = unit.id;
    building.meta.boarding_turn = game.turnNumber;
    unit.boarding_origin = { boarded_in: building.id };
    Effects.applyBoardingEffects(game, building);
    Effects.applyBoardingBehaviorOverride(game, building, unit);
    // 탑승한 턴에도 기병 규칙의 이동/공격 기회 1회를 즉시 받는다.
    Effects.grantBoardedFortressTurnExtraAction(game, building);
    unit.meta.boarded = true;
    unit.meta.boarded_in = building.id;
  }
  tryMergeOrReject(cell, slot, incoming) {
    const existing = cell[slot];
    if (!existing) return [false, "빈 슬롯"];
    if (incoming.meta?.merge && existing.meta?.merge && incoming.name === existing.name && incoming.category === existing.category) {
      ensureBaseStats(existing);
      ensureBaseStats(incoming);
      const baseAtk = Number(incoming.base_atk ?? incoming.atk);
      const baseHp = Number(incoming.base_hp ?? (incoming.max_hp || incoming.hp));
      const baseDef = Number(incoming.base_defense ?? (incoming.max_defense || incoming.defense));
      existing.atk += baseAtk;
      existing.hp += baseHp;
      existing.max_hp += baseHp;
      existing.defense += baseDef;
      existing.max_defense = Math.max(Number(existing.max_defense), Number(existing.defense));
      existing.merged_parts.push({ id: incoming.id, name: incoming.name });
      this.pendingUsed.push(incoming); // used -> graveyard
      return [true, "merged"];
    }
    const syn = incoming.meta?.synthesis_with;
    if (syn && existing.name === syn && incoming.meta?.synthesis_result) {
      const resSpec = incoming.meta.synthesis_result;
      const newCard = makeInstance(tmpl(resSpec.name, resSpec.category, resSpec.race, resSpec), incoming.owner || existing.owner || 1);
      newCard.summoned = true;
      cell[slot] = newCard;
      newCard.merged_parts = [{ id: existing.id, name: existing.name }, { id: incoming.id, name: incoming.name }];
      this.pendingUsed.push(existing, incoming); // used -> graveyard
      return [true, "synthesized"];
    }
    return [false, "해당 칸에 이미 카드가 있습니다."];
  }
  place(card, r, c) {
    const cell = this.grid[r][c];
    if (card.category === Category.UNIT) {
      if (cell.unit) return this.tryMergeOrReject(cell, "unit", card);
      if (cell.building && !this.canCoexist(cell.building, card)) return [false, "건물과 공존할 수 없습니다."];
      if (cell.building && (cell.building.meta?.coexist_mode === "boarding" || card.meta?.coexist_mode === "boarding")) {
        if (!game.canBoardSwitch("boarded", card.owner)) return [false, "같은 턴에 탑승과 하차를 동시에 할 수 없습니다."];
        cell.unit = card;
        cell.coexist_mode = "boarding";
        this.applyBoarding(cell.building, card);
        game.markBoardSwitch("boarded", card.owner);
        Effects.maybeEnforceEviction(game, cell.building);
        return [true, "boarded"];
      }
      cell.unit = card;
      if (cell.building) cell.coexist_mode = cell.coexist_mode || cell.building.meta?.coexist_mode || "housing";
      Effects.maybeEnforceEviction(game, cell.building);
      return [true, "ok"];
    }
    if (card.category === Category.BUILDING) {
      if (cell.building) return this.tryMergeOrReject(cell, "building", card);
      if (cell.unit && !this.canCoexist(card, cell.unit)) return [false, "건물과 공존할 수 없습니다."];
      cell.building = card;
      if (cell.unit) {
        if (card.meta?.coexist_mode === "boarding" || cell.unit.meta?.coexist_mode === "boarding") {
          if (!game.canBoardSwitch("boarded", card.owner || cell.unit.owner)) return [false, "같은 턴에 탑승과 하차를 동시에 할 수 없습니다."];
          cell.coexist_mode = "boarding";
          this.applyBoarding(card, cell.unit);
          game.markBoardSwitch("boarded", card.owner || cell.unit.owner);
        } else {
          cell.coexist_mode = cell.coexist_mode || card.meta?.coexist_mode || "housing";
        }
      }
      Effects.maybeEnforceEviction(game, cell.building);
      return [true, "ok"];
    }
    return [false, "마법 카드는 필드에 배치할 수 없습니다."];
  }
  unboard(r, c, toR, toC) {
    const cell = this.cell(r, c);
    const building = cell.building;
    const unit = cell.unit;
    if (!building || !unit) return [false, "공존 유닛이 없습니다.", null];
    const dst = this.cell(toR, toC);
    if (dst.unit !== null) return [false, "하차 대상 칸에 유닛이 있습니다.", null];
    if (dst.building !== null && !this.canCoexist(dst.building, unit)) return [false, "하차 대상 칸에 공존 불가 건물이 있습니다.", null];
    if (building.boarded_unit_id === unit.id) Effects.revertBoarding(building, unit);
    Effects.restoreBoardingBehavior(building, unit);
    delete unit.meta.boarded;
    delete unit.meta.boarded_in;
    unit.boarding_origin = null;
    cell.unit = null;
    cell.coexist_mode = cell.building ? (cell.building.meta?.coexist_mode || null) : null;
    dst.unit = unit;
    if (dst.building) {
      if (dst.building.meta?.coexist_mode === "boarding" || unit.meta?.coexist_mode === "boarding") {
        dst.coexist_mode = "boarding";
        this.applyBoarding(dst.building, unit);
      } else {
        dst.coexist_mode = dst.coexist_mode || dst.building.meta?.coexist_mode || "housing";
      }
    }
    return [true, "ok", unit];
  }
  countOwned(playerNum) {
    let n = 0;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = this.grid[r][c];
        if (cell.ash) continue; // 잿더미 칸은 점령해도 승점에 반영되지 않는다.
        if ((cell.unit && cell.unit.owner === playerNum) || (cell.building && cell.building.owner === playerNum)) n++;
      }
    }
    return n;
  }
  countPlayable() {
    let n = 0;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        if (!this.grid[r][c].ash) n++;
      }
    }
    return n;
  }
  winThreshold() {
    return Math.floor(this.countPlayable() / 2) + 1;
  }
}

// ---------- Rules ----------
const Rules = {
  frontRow(playerNum) { return playerNum === 1 ? 3 : 0; },
  canPlace(board, card, r, c, playerNum, summon = false) {
    if (!board.inBounds(r, c)) return [false, "범위 밖"];
    if (card.category === Category.MAGIC) return [false, "마법 카드는 배치할 수 없습니다."];
    if (!summon && isTreeCard(card)) return [false, "나무는 배치할 수 없습니다. 소환만 가능합니다."];
    if (!summon && r !== Rules.frontRow(playerNum)) return [false, "자신의 1행에만 배치할 수 있습니다."];
    if (RULE_PATCH.treeSummon && summon && isTreeCard(card)) {
      const cell = board.cell(r, c);
      if (cell.unit || cell.building) return [false, "나무는 빈 칸에만 소환할 수 있습니다."];
      const enemyFront = Rules.frontRow(playerNum === 1 ? 2 : 1);
      if (r === enemyFront) return [false, "상대 1행에는 나무를 소환할 수 없습니다."];
      if (r !== Rules.frontRow(playerNum)) {
        const nearAlly = DIR_ORTHO.some(([dr, dc]) => {
          const nr = r + dr, nc = c + dc;
          if (!board.inBounds(nr, nc)) return false;
          const near = board.cell(nr, nc);
          return [near.unit, near.building].some((x) =>
            x && x.owner === playerNum && (x.category === Category.UNIT || isTreeCard(x)));
        });
        if (!nearAlly) return [false, "자기 1행 또는 아군 유닛·나무에 인접한 빈 칸에만 소환할 수 있습니다."];
      }
    }
    const cell = board.cell(r, c);
    if (card.category === Category.UNIT) {
      if (cell.unit) {
        if (card.meta?.merge || card.meta?.synthesis_with) return [true, "ok"];
        return [false, "유닛이 이미 있습니다."];
      }
      if (cell.building && !board.canCoexist(cell.building, card)) return [false, "건물과 공존할 수 없습니다."];
      return [true, "ok"];
    }
    if (card.category === Category.BUILDING) {
      if (cell.building) {
        if (card.meta?.merge || card.meta?.synthesis_with) return [true, "ok"];
        return [false, "건물이 이미 있습니다."];
      }
      if (cell.unit && !board.canCoexist(card, cell.unit)) return [false, "유닛과 공존할 수 없습니다."];
      return [true, "ok"];
    }
    return [false, "배치 불가"];
  },
  moveTargets(board, r, c, playerNum, slot = null) {
    const cell = board.cell(r, c);
    let card = null;
    if (slot === "unit") card = cell.unit && cell.unit.owner === playerNum ? cell.unit : null;
    else if (slot === "building") card = cell.building && cell.building.owner === playerNum ? cell.building : null;
    else {
      card = cell.unit && cell.unit.owner === playerNum ? cell.unit : null;
      if (!card && cell.building && cell.building.owner === playerNum) card = cell.building;
    }
    if (!card) return [];
    if (card.category === Category.UNIT) {
      if (card.move_chances <= 0) return [];
      if (card.behavior === BehaviorType.ARCHER && card.acted) return [];
    } else if (card.category === Category.BUILDING) {
      if (card.building_type === BuildingType.STATUE) return [];
      // 미 탑승 기동요새는 요새 규칙을 따르므로 추가 행동력을 받아도 이동하지 못한다.
      if (card.building_type === BuildingType.MOBILE_FORTRESS && !isBoardedFortress(card)) return [];
      if (card.building_type !== BuildingType.TENT && card.building_type !== BuildingType.MOBILE_FORTRESS) return [];
      if (card.move_chances <= 0) return [];
    } else {
      return [];
    }
    const res = [];
    const dirs = (card.category === Category.BUILDING &&
      card.building_type === BuildingType.TENT) ||
      (card.category === Category.UNIT && card.behavior === BehaviorType.SPIRIT)
      ? DIR_8 : DIR_ORTHO;
    const moveDirs = hasAdvance(card) ? [[advanceDirection(playerNum), 0]] : dirs;
    for (const [dr, dc] of moveDirs) {
      const nr = r + dr, nc = c + dc;
      if (!board.inBounds(nr, nc)) continue;
      const dst = board.cell(nr, nc);
      if (card.category === Category.UNIT) {
        if (dst.unit === null && (dst.building === null || board.canCoexist(dst.building, card))) res.push([nr, nc]);
      } else {
        // Coexist body moves as one: only a completely empty cell is legal.
        if (isCoexistPair(cell)) {
          if (dst.unit === null && dst.building === null) res.push([nr, nc]);
        } else if (dst.building === null && (dst.unit === null || canCoexist(card, dst.unit))) {
          res.push([nr, nc]);
        }
      }
    }
    return res;
  },
  isAttackTargetable(attacker, target) {
    if (!target || !attacker || target.owner === attacker.owner) return false;
    if (hasSiege(attacker) && target.category !== Category.BUILDING) return false;
    if (target.category === Category.UNIT && hasEffectiveSafetyFirst(target)) return false;
    if (hasKeyword(target, "untargetable_by_attack")) return false;
    if (immuneCombatDamage(target) && !hasKeyword(attacker, "ignore_combat_immunity")) return false;
    if (isStealthed(target) && !hasKeyword(attacker, "detector")) return false;
    return canMageAffect(attacker, target);
  },
  canSnipeTarget(attacker, target) {
    if (!target || !attacker || target.owner === attacker.owner) return false;
    if (hasSiege(attacker) && target.category !== Category.BUILDING) return false;
    if (target.category === Category.UNIT && hasEffectiveSafetyFirst(target)) return false;
    if (isStealthed(target)) return false;
    if (hasKeyword(target, "untargetable_by_attack")) return false;
    if (immuneCombatDamage(target) && !hasKeyword(attacker, "ignore_combat_immunity")) return false;
    return canMageAffect(attacker, target);
  },
  pierceStopsOn(card) {
    if (!card) return false;
    if (hasKeyword(card, "barrier") || hasKeyword(card, "fortress_wall")) return true;
    return card.building_type === BuildingType.FORTRESS || card.building_type === BuildingType.MOBILE_FORTRESS;
  },
  attackProfile(board, r, c, playerNum) {
    const cell = board.cell(r, c);
    let attacker = null;
    if (cell.building && isBoardedFortress(cell.building) && cell.building.owner === playerNum) attacker = cell.building;
    else if (cell.unit && cell.unit.owner === playerNum) attacker = cell.unit;
    else if (cell.building && cell.building.owner === playerNum) attacker = cell.building;
    if (!attacker) return null;
    if (isPowerless(attacker)) return null;
    if (attacker.category === Category.UNIT &&
        (attacker.behavior === BehaviorType.HEALER || attacker.behavior === BehaviorType.SPIRIT)) return null;
    if (attacker.meta?.no_attack) return null;
    let dirs = DIR_ORTHO;
    let rng = Math.max(1, Number(attacker.meta?.range || 1));
    if (attacker.category === Category.UNIT) {
      if (attacker.attack_chances <= 0) return null;
      const b = attacker.behavior;
      if (b === BehaviorType.ARCHER && attacker.acted) return null;
      if (b === BehaviorType.RIDER && !attacker.moved_this_turn) return null;
      if (b === BehaviorType.ARCHER || b === BehaviorType.ARCHER_CAVALRY) dirs = DIR_8;
      if (b === BehaviorType.MAGE) { dirs = DIR_8; rng = 1; }
    } else if (attacker.category === Category.BUILDING) {
      if (attacker.building_type === BuildingType.STATUE) return null;
      const attackableByType = attacker.building_type === BuildingType.FORTRESS ||
        attacker.building_type === BuildingType.MOBILE_FORTRESS ||
        attacker.building_type === BuildingType.TOWER;
      // 나무는 세부 건물 종류가 아니라 패시브 효과로 공격 가능 여부를 판정한다.
      if (!attackableByType && !hasPassiveEffect(attacker, PassiveEffect.FOREST)) return null;
      if (attacker.attack_chances <= 0) return null;
      const fortressLike = attacker.building_type === BuildingType.FORTRESS ||
        attacker.building_type === BuildingType.TOWER ||
        (attacker.building_type === BuildingType.MOBILE_FORTRESS && !isBoardedFortress(attacker)) ||
        hasPassiveEffect(attacker, PassiveEffect.FOREST);
      if (fortressLike) { dirs = DIR_8; rng = 1; }
      const b = boardingBehavior(attacker);
      if (b === BehaviorType.RIDER && !attacker.moved_this_turn) return null;
      if (b === BehaviorType.ARCHER || b === BehaviorType.ARCHER_CAVALRY) dirs = DIR_8;
    } else {
      return null;
    }
    return {
      attacker,
      dirs,
      range: rng,
      pierce: Boolean(attacker.meta?.pierce),
      snipe: Boolean(attacker.meta?.snipe),
    };
  },
  attackTargets(board, r, c, playerNum) {
    const prof = Rules.attackProfile(board, r, c, playerNum);
    if (!prof) return [];
    const { attacker, dirs, range, pierce, snipe } = prof;
    const seen = new Set();
    const res = [];
    for (const [dr, dc] of dirs) {
      for (let dist = 1; dist <= range; dist++) {
        const nr = r + dr * dist, nc = c + dc * dist;
        if (!board.inBounds(nr, nc)) break;
        const dst = board.cell(nr, nc);
        const occupants = [dst.unit, dst.building].filter(Boolean);
        const enemyOccupants = occupants.filter((x) => x.owner !== playerNum);
        const key = `${nr},${nc}`;
        if (snipe) {
          for (const t of enemyOccupants) {
            if (Rules.canSnipeTarget(attacker, t) && !seen.has(key)) {
              seen.add(key);
              res.push([nr, nc]);
              break;
            }
          }
          continue;
        }
        if (pierce) {
          let stop = false;
          for (const occ of occupants) {
            if (occ.owner !== playerNum && occ.category === Category.UNIT && Rules.isAttackTargetable(attacker, occ)) {
              if (!(dst.building && dst.unit && occ === dst.unit)) {
                if (!seen.has(key)) { seen.add(key); res.push([nr, nc]); }
              }
            }
            if (Rules.pierceStopsOn(occ)) stop = true;
          }
          if (stop) break;
          continue;
        }
        if (enemyOccupants.length > 0) {
          for (const t of enemyOccupants) {
            if (t.category === Category.UNIT && dst.building && dst.unit && t === dst.unit && ["housing", "boarding", "special"].includes(dst.coexist_mode)) continue;
            if (Rules.isAttackTargetable(attacker, t)) {
              if (!seen.has(key)) { seen.add(key); res.push([nr, nc]); }
              break;
            }
          }
          break;
        }
        if (occupants.length > 0) break;
      }
    }
    return res;
  },
  activeSupportTargets(board, r, c, playerNum, kind) {
    const cell = board.cell(r, c);
    let actor = null;
    if (cell.building && cell.unit && cell.building.boarded_unit_id === cell.unit.id &&
        cell.building.owner === playerNum) actor = cell.building;
    else if (cell.unit && cell.unit.owner === playerNum) actor = cell.unit;
    else if (cell.building && cell.building.owner === playerNum) actor = cell.building;
    if (!actor) return [];
    const healSpec = actor.meta?.heal_on_attack;
    const repairSpec = actor.meta?.repair_on_attack;
    const isSupportProfile = actor.category === Category.UNIT &&
      (actor.behavior === BehaviorType.HEALER || isMage(actor)) && Boolean(healSpec);
    if (!canUseActiveEffect(actor)) return [];
    if (kind === "repair" && !repairSpec) return [];
    if (kind === "heal" && !healSpec) return [];
    const cost = kind === "repair"
      ? effectiveActiveCost(actor, "repair", repairSpec)
      : effectiveActiveCost(actor, "heal", healSpec);
    if (!canPayActiveCost(actor, cost)) return [];

    const dirs = DIR_ORTHO;
    const range = isSupportProfile ? 1 : Math.max(1, Number(actor.meta?.range || 1));
    const allowedKinds = isSupportProfile ? (healSpec.target_kinds || ["unit", "building"]) : ["unit"];
    const seen = new Set();
    const res = [];
    for (const [dr, dc] of dirs) {
      for (let dist = 1; dist <= range; dist++) {
        const nr = r + dr * dist, nc = c + dc * dist;
        if (!board.inBounds(nr, nc)) break;
        const dst = board.cell(nr, nc);
        const occupants = [dst.unit, dst.building].filter(Boolean);
        if (kind === "repair") {
          if (dst.building && dst.building.owner === playerNum && canMageAffect(actor, dst.building)) {
            const key = `${nr},${nc}`;
            if (!seen.has(key)) { seen.add(key); res.push([nr, nc]); }
          }
        } else {
          for (const target of occupants) {
            if (target.owner !== playerNum || target.id === actor.id) continue;
            if (!canMageAffect(actor, target)) continue;
            if (!allowedKinds.includes(target.category)) continue;
            if (kind === "heal" && !isHealable(target)) continue;
            const key = `${nr},${nc}`;
            if (!seen.has(key)) { seen.add(key); res.push([nr, nc]); }
          }
        }
        if (occupants.length > 0) break;
      }
    }
    return res;
  },
  activeSnipeTargets(board, r, c, playerNum) {
    const actor = board.cell(r, c).unit;
    if (!actor || actor.owner !== playerNum || !actor.meta?.active_snipe) return [];
    if (!canUseActiveEffect(actor)) return [];
    const cost = effectiveActiveCost(actor, "active_snipe", actor.meta.active_snipe);
    if (!canPayActiveCost(actor, cost)) return [];
    const range = Math.max(1, Number(actor.meta.active_snipe.range || 3));
    const seen = new Set();
    const res = [];
    for (const [dr, dc] of DIR_8) {
      for (let dist = 1; dist <= range; dist++) {
        const nr = r + dr * dist, nc = c + dc * dist;
        if (!board.inBounds(nr, nc)) break;
        const dst = board.cell(nr, nc);
        for (const target of [dst.unit, dst.building]) {
          if (!target || target.owner === playerNum) continue;
          if (!canActiveSnipeTarget(actor, target)) continue;
          const key = `${nr},${nc}`;
          if (!seen.has(key)) { seen.add(key); res.push([nr, nc]); }
        }
      }
    }
    return res;
  },
  collectPierceTargets(board, r, c, playerNum) {
    const prof = Rules.attackProfile(board, r, c, playerNum);
    if (!prof || !prof.pierce) return [];
    const { attacker, dirs, range } = prof;
    const hits = [];
    const seen = new Set();
    for (const [dr, dc] of dirs) {
      for (let dist = 1; dist <= range; dist++) {
        const nr = r + dr * dist, nc = c + dc * dist;
        if (!board.inBounds(nr, nc)) break;
        const dst = board.cell(nr, nc);
        const occupants = [dst.unit, dst.building].filter(Boolean);
        let stop = false;
        for (const occ of occupants) {
          if (occ.owner !== playerNum && occ.category === Category.UNIT && Rules.isAttackTargetable(attacker, occ)) {
            if (!(dst.building && dst.unit && occ === dst.unit && ["housing", "boarding", "special"].includes(dst.coexist_mode))) {
              if (!seen.has(occ.id)) { seen.add(occ.id); hits.push(occ); }
            }
          }
          if (Rules.pierceStopsOn(occ)) stop = true;
        }
        if (stop) break;
      }
    }
    return hits;
  },
  canMagicTarget(spellCard, target, casterPlayerNum, casterRace = null) {
    const spell = spellCard.meta?.spell;
    if (!target) return false;
    const kinds = normalizeEffectKinds(spellCard.meta?.target_kinds);
    if (kinds && !kinds.includes(target.category)) return false;
    if (hasKeyword(target, "untargetable_by_magic")) return false;
    if (isInvincible(target) && ["damage_hp", "destroy_unit", "destroy_building", "slaughter_grant"].includes(spell)) return false;
    if (hasMagicResist(target) && ["damage_hp", "debuff", "control", "destroy_unit", "destroy_building", "slaughter_grant"].includes(spell)) return false;
    if (SINGLE_HEAL_SPELLS.includes(spell) && !isHealable(target)) return false;
    if (["destroy_unit", "slaughter_grant"].includes(spell) && !isHealable(target)) return false;
    if (spell === "extra_action" && !canBeExtraActionTarget(target)) return false;

    const allySpells = ["heal_hp", "heal_area", "heal_field", "heal_race", "buff_atk", "extra_action", "buff_def", "grant_keyword", "race_buff", "grant_permanent", "protect", "limited_stealth", "lubricate"];
    if (spell === "ai_unlock") {
      return isAlly(target, casterPlayerNum, casterRace, ["building"]) &&
             target.building_type === BuildingType.MOBILE_FORTRESS &&
             !isBoardedFortress(target) && Boolean(target.meta?.boarding_effects);
    }
    if (["rapid_growth", "tree_sacrifice"].includes(spell)) {
      return isTreeCard(target) && isAlly(target, casterPlayerNum, casterRace);
    }
    if (spell === "seal") {
      if (!isAlly(target, casterPlayerNum, null, ["unit"])) return false;
      if (target.category !== Category.UNIT) return false;
      const pos = game?.board?.find(target.id);
      if (!pos || pos.r > 2) return false;
      return Number(target.meta?.active_used_turn || 0) !== Number(game?.turnNumber || 0);
    }
    if (allySpells.includes(spell)) {
      const race = spellCard.meta?.target_race || casterRace;
      const kinds = spellCard.meta?.target_kinds || (spell === "grant_permanent" ? ["unit", "building"] : null);
      return isAlly(target, casterPlayerNum, race, kinds);
    }
    if (spell === "nullify_effect") {
      const side = spellCard.meta?.target_side || "any";
      if (side === "ally") return isAlly(target, casterPlayerNum, casterRace);
      if (side === "enemy") return target.owner !== casterPlayerNum;
      return true;
    }
    if (["damage_hp", "debuff", "control", "destroy_unit", "destroy_building", "slaughter_grant"].includes(spell)) return target.owner !== casterPlayerNum;
    return false;
  },
  magicTargets(game, spellCard, playerNum) {
    const targets = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = game.board.cell(r, c);
        if (AREA_HEAL_SPELLS.includes(spellCard.meta?.spell) && !areaHasHealableAlly(game.board, healAreaCoords(game.board, r, c), playerNum)) continue;
        for (const t of [cell.unit, cell.building]) {
          if (!t) continue;
          if (Rules.canMagicTarget(spellCard, t, playerNum, game.players[playerNum - 1]?.race || null)) targets.push({ r, c, id: t.id });
        }
      }
    }
    return targets;
  },
  // 공간 지정: 카드가 아니라 '빈 칸'을 지정하는 마법 전용 대상 목록.
  // 소환 마법은 공간 지정의 한 종류이며, 공존 허용 옵션이 있으면 그 칸도 허용한다.
  spaceTargets(game, spellCard, playerNum) {
    if (!spellCard || spellCard.category !== Category.MAGIC || !game) return [];
    if (spellCard.meta?.magic_type === "summon") return game.summonTargets(spellCard);
    if (spellCard.meta?.space_target !== true) return [];
    // 녹지화: 행 전체가 대상이다. 적군 카드가 한 장이라도 있으면 그 행은 지정할 수 없다.
    if (spellCard.meta?.space_effect?.kind === "tree_row") {
      const out = [];
      for (let r = 0; r < ROWS; r++) {
        let hasEnemy = false;
        const empties = [];
        for (let c = 0; c < COLS; c++) {
          const cell = game.board.cell(r, c);
          if ([cell.unit, cell.building].some((x) => x && x.owner !== playerNum)) hasEnemy = true;
          if (!cell.unit && !cell.building && !cell.ash) empties.push([r, c]);
        }
        if (!hasEnemy) out.push(...empties);
      }
      return out;
    }
    const out = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = game.board.cell(r, c);
        if (!cell.unit && !cell.building) out.push([r, c]);
      }
    }
    return out;
  },
  canSpaceTarget(game, spellCard, r, c, playerNum) {
    return Rules.spaceTargets(game, spellCard, playerNum).some(([rr, cc]) => rr === r && cc === c);
  },
};

// 도살: 전투로 적 유닛을 처치하면 그 자리에 고기를 소환한다. (아군 턴당 1회) 트리거는 처치된 적 유닛.
function applySlaughter(game, removed, killer, pos = null) {
  if (!killer || !game.board.find(killer.id)) return;
  if (!canUsePassiveEffects(killer)) return;
  if (!hasKeyword(killer, "slaughter")) return;
  if (!removed || removed.category !== Category.UNIT) return;
  // 도살 발동 횟수 제한(RULE_PATCH.slaughter): 각 플레이어의 턴마다 도살은 1회까지만 발동한다.
  if (RULE_PATCH.slaughter) {
    if (!game.slaughterCounter || game.slaughterCounter.turn !== game.turnNumber) {
      game.slaughterCounter = { turn: game.turnNumber, counts: { 1: 0, 2: 0 } };
    }
    const count = Number(game.slaughterCounter.counts[killer.owner] || 0);
    if (count >= 1) {
      game.log(`도살 발동 제한: 이번 턴의 도살은 이미 발동했다.`);
      return;
    }
    game.slaughterCounter.counts[killer.owner] = count + 1;
  }

  const [ok, meat] = game.spawnMeat(removed, killer, pos);
  game.emitEvent("SLAUGHTER_TRIGGERED", {
    source: removed, target: killer, player: killer.owner,
    data: {
      cause: "combat",
      meat_id: ok ? meat.id : null,
      innate_atk: innateStat(removed, "atk"),
      innate_hp: innateStat(removed, "hp"),
    },
  });
  if (ok) game.log(`도살: ${removed.name}의 고유 ATK ${meat.atk} / HP ${meat.hp} 고기가 처치된 자리에 소환되었다.`);
  else game.log(`도살: 처치된 자리에 고기를 소환할 수 없습니다.`);
}

// 도살은 전투 처치에서만 발동한다. 마법·덫 같은 비전투 파괴는 트리거하지 않는다.
function resolveSlaughterTriggers() {
  return [];
}

// 압살: 적 건물/유닛을 처치한 뒤 그 자리가 비어 있으면 공존체 전체를 그 칸으로 이동한다.
// 도살·귀환 등이 같은 칸을 채웠거나 방화로 잿더미가 되면 발동하지 않는다.
function applyOverkill(gameRef, removed, killer, pos, cause = "") {
  if (!pos || !killer || !gameRef?.board) return false;
  if (!gameRef.board.find(killer.id)) return false;
  if (removed && removed.owner === killer.owner) return false;
  if (!hasOverkill(killer, gameRef)) return false;
  if (!gameRef.board.inBounds(pos.r, pos.c)) return false;
  const dst = gameRef.board.cell(pos.r, pos.c);
  if (dst.unit || dst.building || dst.ash) return false;
  const src = gameRef.board.find(killer.id);
  const srcCell = gameRef.board.cell(src.r, src.c);
  if (src.r === pos.r && src.c === pos.c) return false;
  const moved = [];
  for (const slot of ["unit", "building"]) {
    const card = srcCell[slot];
    if (!card) continue;
    dst[slot] = card;
    srcCell[slot] = null;
    moved.push(card);
  }
  if (moved.length === 0) return false;
  dst.coexist_mode = srcCell.coexist_mode;
  srcCell.coexist_mode = null;
  srcCell.locked = false;
  gameRef.emitEvent("OVERKILL", {
    source: killer, target: removed, player: killer.owner,
    data: { from: [src.r, src.c], to: [pos.r, pos.c], cause, moved_ids: moved.map((c) => c.id) },
  });
  gameRef.log(`압살: ${killer.name}이(가) 처치한 칸 (${pos.r + 1},${pos.c + 1})으로 이동했다.`);
  Effects.syncFieldBuffs(gameRef);
  Effects.syncTreeGuardians(gameRef);
  Effects.applyMutationAuras(gameRef);
  Effects.applyHeroBuildingExtraActionBonuses(gameRef);
  return true;
}


// 귀환: 파괴/처치된 카드가 있던 자리에 고유효과 없는 나무(씨앗)를 소환한다.
function applyReturn(game, removed, pos = null, opts = {}) {
  if (!removed || !pos) return;
  if (!opts.force && !hasReturn(removed)) return;
  const owner = opts.owner ?? removed.owner;
  const [ok, tree] = game.spawnEffectTree(pos.r, pos.c, null, {
    tree: "return_tree", owner,
  });
  game.emitEvent("RETURN_TRIGGERED", {
    source: removed, target: ok ? tree : null, player: owner,
    data: {
      cause: "death", r: pos.r, c: pos.c, tree_id: ok ? tree.id : null,
      forced: Boolean(opts.force), source_id: opts.sourceId ?? null,
    },
  });
  if (ok) game.log(`귀환: ${removed.name}이(가) 있던 자리에 나무(씨앗)가 소환되었다.`);
  else game.log(`귀환: ${removed.name}이(가) 있던 자리에 나무를 소환할 수 없습니다.`);
}

// 숲의 사제 패시브: 파괴한 적에게 귀환을 강제 발동시킨다. 나무는 사제 소유.
function applyPriestReturn(game, removed, killer, pos = null) {
  if (!killer?.meta?.return_on_kill || !removed || !pos) return;
  if (!game.board.find(killer.id) || !canUsePassiveEffects(killer)) return;
  if (removed.owner === killer.owner) return;
  applyReturn(game, removed, pos, {
    force: true, owner: killer.owner, sourceId: killer.id,
  });
}

// ─────────── 영웅 재설계 패시브 헬퍼 ───────────
// 필드 위 특정 메타 키를 가진 아군 영웅 찾기
function heroFieldMeta(gameRef, owner, key) {
  if (!gameRef?.board || owner === null || owner === undefined) return null;
  for (let r = 0; r < ROWS; r++) {
    for (let c = 0; c < COLS; c++) {
      const cell = gameRef.board.cell(r, c);
      for (const card of [cell.unit, cell.building]) {
        if (card && card.owner === owner && card.meta?.hero && card.meta[key] &&
            !card.meta.effect_disabled && canUsePassiveEffects(card) && !boardingBuildingForUnit(card)) return card;
      }
    }
  }
  return null;
}

// 갈고리 도살자 패시브: 자신을 제외한 아군 전체 최대 HP+2 오라 (치유 없음)
function syncHeroAuras(gameRef) {
  if (!gameRef?.board) return;
  for (const p of [1, 2]) {
    const auraHero = heroFieldMeta(gameRef, p, "hero_maxhp_aura");
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = gameRef.board.cell(r, c);
        for (const card of [cell.unit, cell.building]) {
          if (!card || card.owner !== p) continue;
          if (card.meta?.hero) continue; // 영웅 자신은 오라 대상에서 제외
          if (auraHero && !card.meta?.hero_max_aura_applied) {
            card.meta.hero_max_aura_applied = true;
            card.max_hp = (Number(card.max_hp) || Number(card.hp) || 0) + 2;
          } else if (!auraHero && card.meta?.hero_max_aura_applied) {
            delete card.meta.hero_max_aura_applied;
            card.max_hp = Math.max(1, (Number(card.max_hp) || 0) - 2);
            card.hp = Math.min(Number(card.hp) || 0, card.max_hp);
          }
        }
      }
    }
  }
}

// 엔트로드 패시브(숲의 지배): 아군 카드 1장을 현재 능력치의 고목 나무로 변환
function convertCardToForestTree(gameRef, card) {
  const pos = gameRef.board.find(card.id);
  if (!pos) return false;
  const stats = {
    atk: Number(card.atk) || 0,
    hp: Number(card.hp) || 0,
    def: Number(card.defense) || 0,
    maxHp: Math.max(Number(card.max_hp) || 0, Number(card.hp) || 0),
  };
  const owner = card.owner;
  const removed = gameRef.board.remove(card.id);
  if (!removed) return false;
  if (owner) gameRef.players[owner - 1].graveyard.push(removed);
  const target = gameRef.board.cell(pos.r, pos.c);
  if (target.building && isTreeCard(target.building)) {
    const tree = target.building;
    tree.atk = (Number(tree.atk) || 0) + stats.atk;
    tree.hp = (Number(tree.hp) || 0) + stats.hp;
    tree.max_hp = (Number(tree.max_hp) || 0) + stats.maxHp;
    tree.defense = (Number(tree.defense) || 0) + stats.def;
    tree.max_defense = Math.max(Number(tree.max_defense) || 0, Number(tree.defense) || 0);
    gameRef.log(`숲의 지배: ${removed.name}이(가) 나무와 하나가 되었다 (능력치 합산)`);
    return true;
  }
  const tree = makeInstance(PLAIN_TREE_TEMPLATE, owner);
  tree.name = "나무";
  tree.atk = stats.atk; tree.hp = stats.hp; tree.max_hp = stats.maxHp;
  tree.defense = stats.def; tree.max_defense = stats.def;
  tree.building_type = BuildingType.NORMAL;
  tree.meta.tree_stage = 3;
  tree.meta.tree_summon_turn = gameRef.turnNumber;
  tree.meta.ignore_growth = true;
  tree.meta.forest_lord_tree = true;
  tree.meta.coexist_mode = "housing";
  tree.meta.allows_unit_coexist = true;
  if (!Array.isArray(tree.passive_effects)) tree.passive_effects = [];
  if (!tree.passive_effects.includes(PassiveEffect.FOREST)) tree.passive_effects.push(PassiveEffect.FOREST);
  const [ok] = gameRef.board.place(tree, pos.r, pos.c);
  if (ok) gameRef.log(`숲의 지배: ${removed.name} -> 고목 나무 (ATK ${stats.atk}/HP ${stats.hp}/DEF ${stats.def})`);
  return Boolean(ok);
}

// 엔트로드가 필드에 있는 동안 아군 전체를 나무로 변환한다.
function applyForestLordConversion(gameRef) {
  for (const p of [1, 2]) {
    const hero = heroFieldMeta(gameRef, p, "forest_lord");
    if (!hero) continue;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const b = gameRef.board.cell(r, c).building;
        if (b && b.owner === p && !isTreeCard(b) && b.id !== hero.id &&
            b.building_type !== BuildingType.MOBILE_FORTRESS && !isBoardedFortress(b)) {
          convertCardToForestTree(gameRef, b);
        }
      }
    }
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const u = gameRef.board.cell(r, c).unit;
        if (u && u.owner === p && !isTreeCard(u) && !u.meta?.forest_lord_ent && u.id !== hero.id && !boardingBuildingForUnit(u)) {
          convertCardToForestTree(gameRef, u);
        }
      }
    }
  }
}

// 오크 푸줏간: 적에게 죽은 아군 유닛을 아군 소유 고기로 도살한다.
function hasOrcButcher(gameRef, owner) {
  if (!gameRef?.board) return false;
  for (let r = 0; r < ROWS; r++) {
    for (let c = 0; c < COLS; c++) {
      const b = gameRef.board.cell(r, c).building;
      if (b && b.owner === owner && b.meta?.slaughter_on_ally_death) return true;
    }
  }
  return false;
}
function applyOrcButcher(gameRef, removed, pos = null) {
  if (!removed || removed.category !== Category.UNIT || !pos) return;
  let butcher = null;
  for (let r = 0; r < ROWS && !butcher; r++) {
    for (let c = 0; c < COLS; c++) {
      const b = gameRef.board.cell(r, c).building;
      if (b && b.owner === removed.owner && b.meta?.slaughter_on_ally_death) {
        butcher = b;
        break;
      }
    }
  }
  if (!butcher) return;
  const [ok, meat] = gameRef.spawnMeat(removed, butcher, pos);
  gameRef.emitEvent("SLAUGHTER_TRIGGERED", {
    source: removed, target: butcher, player: removed.owner,
    data: {
      cause: "orc_butcher", meat_id: ok ? meat.id : null,
      innate_atk: innateStat(removed, "atk"), innate_hp: innateStat(removed, "hp"),
    },
  });
  if (ok) gameRef.log(`오크 푸줏간: ${removed.name}이(가) 아군 소유 고기로 도살되었다.`);
}

// 같은 자리에 소환을 시도하는 효과가 여러 개일 때만 우선순위를 적용한다.
// 대상 제한(은신·마법저항 등)으로 발동 자체가 막히는 경우는 충돌이 아니다.
function resolveDeathPassives(game, removed, killer, pos, opts = {}) {
  const active = game.currentPlayer()?.number ?? null;
  const entries = [];
  if (opts.slaughter) {
    entries.push({ kind: "passive", type: "slaughter", owner: killer?.owner ?? null, seq: 0 });
  }
  if (opts.returnEffect) {
    entries.push({ kind: "passive", type: "return", owner: removed?.owner ?? null, seq: 1 });
  }
  if (opts.priestReturn) {
    entries.push({ kind: "passive", type: "priest_return", owner: killer?.owner ?? null, seq: 2 });
  }
  if (opts.orcButcher) {
    entries.push({ kind: "passive", type: "orc_butcher", owner: removed?.owner ?? null, seq: 3 });
  }
  entries.sort((a, b) => compareEffectPriority(a, b, active));
  for (const entry of entries) {
    if (entry.type === "slaughter") applySlaughter(game, removed, killer, pos);
    else if (entry.type === "return") applyReturn(game, removed, pos);
    else if (entry.type === "priest_return") applyPriestReturn(game, removed, killer, pos);
    else if (entry.type === "orc_butcher") applyOrcButcher(game, removed, pos);
  }
}

// space 효과: 빈 칸에 적용되는 효과. 처치로 생긴 빈 칸에 발동하는 방화도 여기에 포함된다.
function killSpaceEffectSpecs(card) {
  if (!card?.meta) return [];
  const specs = [];
  const add = (raw) => {
    if (!raw) return;
    for (const item of (Array.isArray(raw) ? raw : [raw])) {
      const spec = typeof item === "string" ? { kind: item } : item;
      if (!spec || typeof spec !== "object") continue;
      specs.push({
        ...spec,
        kind: spec.kind || spec.effect || spec.type,
        trigger: spec.trigger || spec.on || "enemy_killed",
      });
    }
  };
  add(card.meta.kill_space_effect);
  add(card.meta.space_effects);
  add(card.meta.space_effect);
  return specs.filter((s) => s.kind === "arson" && s.trigger === "enemy_killed");
}

function applySpaceEffectsOnKill(game, removed, r, c, killer, cause) {
  if (!game || !removed || !game.board.inBounds(r, c)) return;
  if (!killer || killer.owner === null || removed.owner === killer.owner) return;
  const cell = game.board.cell(r, c);
  if (cell.unit || cell.building) return; // 방화는 빈 칸에만 적용된다.
  const owner = killer.owner;
  const sources = [];
  const seen = new Set();
  const push = (card) => {
    if (!card || card.owner !== owner || seen.has(card.id)) return;
    seen.add(card.id);
    sources.push(card);
  };
  push(killer);
  for (let rr = 0; rr < ROWS; rr++) {
    for (let cc = 0; cc < COLS; cc++) {
      const c2 = game.board.cell(rr, cc);
      push(c2.unit);
      push(c2.building);
    }
  }
  for (const source of sources) {
    for (const spec of killSpaceEffectSpecs(source)) {
      if (cell.ash) break;
      cell.ash = true;
      game.emitEvent("SPACE_EFFECT", {
        source, target: null, player: owner,
        data: { kind: "arson", cause, r, c },
      });
      game.log(`방화: (${r + 1},${c + 1})이 잿더미가 됨 (승점 제외)`);
    }
  }
}

// ---------- Effects & Combat ----------
const Effects = {
  damageHp(target, amount) {
    if (amount <= 0 || !target || isInvincible(target)) return 0;
    const before = target.hp;
    target.hp -= amount;
    return before - target.hp;
  },
  damageCombat(target, amount) {
    const result = { defense_damage: 0, hp_damage: 0, absorbed_by_defense: 0, stance_damage: 0 };
    if (amount <= 0 || !target || isInvincible(target) || immuneCombatDamage(target)) return result;
    let rem = amount;

    // 방어태세의 임시 방어력을 먼저 소모한다. (완전 소모 시 턴 종료 차감 없음)
    const stances = target.meta?.defensive_stances || [];
    let stanceAbsorbed = 0;
    for (const s of stances) {
      if (rem <= 0) break;
      const left = Number(s.remaining || 0);
      if (left <= 0) continue;
      const abs = Math.min(left, rem);
      s.remaining = left - abs;
      stanceAbsorbed += abs;
      rem -= abs;
    }
    if (stanceAbsorbed > 0) {
      const abs = Math.min(Number(target.defense || 0), stanceAbsorbed);
      target.defense -= abs;
      result.defense_damage += abs;
      result.absorbed_by_defense += abs;
      result.stance_damage = abs;
    }

    if (rem > 0 && target.defense > 0) {
      const abs = Math.min(target.defense, rem);
      target.defense -= abs;
      rem -= abs;
      result.defense_damage += abs;
      result.absorbed_by_defense += abs;
    }
    if (rem > 0) {
      const before = target.hp;
      target.hp -= rem;
      result.hp_damage = before - target.hp;
    }
    return result;
  },
  healHp(target, amount) {
    if (amount <= 0 || !target) return 0;
    const before = target.hp;
    target.hp = Math.min(target.max_hp, target.hp + amount);
    return target.hp - before;
  },
  isDead(card) {
    return card !== null && card.hp <= 0 && !isInvincible(card);
  },
  revertBoarding(building, unit) {
    if (building.meta) {
      delete building.meta.boarding_origin;
      delete building.meta.boarding_origin;
      for (const effect of building.meta.boarding_applied_effects || []) {
        if (effect === "pierce") delete building.meta.pierce;
        if (effect === "spin") delete building.meta.spin;
        if (effect === "extra_action") {
          building.extra_actions = Math.max(0, Number(building.extra_actions || 0) - 1);
          syncActionChances(building);
        }
      }
      delete building.meta.boarding_applied_effects;
      delete building.meta.boarding_extra_action_turn;
    }
    if (building.meta?.boarding_base_extra_action_applied) {
      building.basic_actions = Math.max(0, Number(building.basic_actions || 0) - 1);
      syncActionChances(building);
      delete building.meta.boarding_base_extra_action_applied;
      delete building.meta.boarding_base_extra_action_turn;
    }
    Effects.restoreBoardingBehavior(building, unit);
    building.boarded_unit_id = null;
    if (unit) {
      if (unit.meta) {
        delete unit.meta.boarded;
        delete unit.meta.boarded_in;
        delete unit.meta.control_used_turn;
      }
      unit.boarding_origin = null;
    }
  },
  cleanupBoardingOnUnitDeath(game, unit) {
    const pos = game.board.find(unit.id);
    if (!pos) {
      for (let r = 0; r < ROWS; r++) {
        for (let c = 0; c < COLS; c++) {
          const b = game.board.cell(r, c).building;
          if (b && b.boarded_unit_id === unit.id) Effects.revertBoarding(b, unit);
        }
      }
      return;
    }
    const b = game.board.cell(pos.r, pos.c).building;
    if (b && b.boarded_unit_id === unit.id) Effects.revertBoarding(b, unit);
  },
  forceEvictCoexist(game, building, sourceName = "퇴거 표식", force = false) {
    if (!game || !building || (!force && !hasEvictionMark(building))) return false;
    const pos = game.board.find(building.id);
    if (!pos || pos.slot !== "building") return false;
    const cell = game.board.cell(pos.r, pos.c);
    const unit = cell.unit;
    if (!unit) return false;
    if (building.boarded_unit_id === unit.id) Effects.revertBoarding(building, unit);
    if (unit.meta) {
      delete unit.meta.boarded;
      delete unit.meta.boarded_in;
    }
    unit.boarding_origin = null;
    cell.unit = null;
    let dest = null, destRC = null;
    for (const [dr, dc] of [...DIR_ORTHO, ...DIR_DIAG]) {
      const nr = pos.r + dr, nc = pos.c + dc;
      if (!game.board.inBounds(nr, nc)) continue;
      const d = game.board.cell(nr, nc);
      if (!d.unit && !d.building && !d.ash) { dest = d; destRC = [nr, nc]; break; }
    }
    if (!dest) {
      for (let r = 0; r < ROWS && !dest; r++) {
        for (let c = 0; c < COLS && !dest; c++) {
          const d = game.board.cell(r, c);
          if (!d.unit && !d.building && !d.ash && !(r === pos.r && c === pos.c)) {
            dest = d; destRC = [r, c];
          }
        }
      }
    }
    if (dest) {
      dest.unit = unit;
      dest.coexist_mode = dest.building ? (dest.building.meta?.coexist_mode || "housing") : null;
    } else {
      game.players[unit.owner - 1]?.graveyard.push(unit);
      game.emitEvent("CARD_USED", { source: unit, target: unit, player: unit.owner, data: { cause: "eviction" } });
    }
    cell.coexist_mode = cell.building ? (cell.building.meta?.coexist_mode || null) : null;
    game.emitEvent("FORCED_SEPARATION", {
      source: building, target: unit, player: building.owner,
      data: { from: [pos.r, pos.c], to: destRC, sourceName },
    });
    game.log(`강제 분리: ${building.name}에서 ${unit.name}이(가) 분리되었다.`);
    return true;
  },
  maybeEnforceEviction(game, building) {
    if (!game || !building) return false;
    return Effects.forceEvictCoexist(game, building, "퇴거 표식");
  },
  processPendingMagicEffects(game) {
    const pending = game.pendingMagicEffects || [];
    if (pending.length === 0) return [];
    const remain = [];
    const applied = [];
    for (const fx of pending) {
      if (Number(fx.execute_turn || 0) > game.turnNumber) { remain.push(fx); continue; }
      if (fx.spell !== "eviction_order") continue;
      const marked = [];
      for (let r = 0; r < ROWS; r++) {
        for (let c = 0; c < COLS; c++) {
          const building = game.board.cell(r, c).building;
          if (!building || building.owner === fx.caster_owner) continue;
          if (!isEvictionCapableBuilding(building)) continue;
          building.meta.eviction_marked = {
            source: fx.source_name, caster_owner: fx.caster_owner, turn: game.turnNumber,
          };
          marked.push(building);
        }
      }
      for (const building of marked) Effects.forceEvictCoexist(game, building, fx.source_name);
      game.emitEvent("EVICTION_ORDER_APPLIED", {
        source: null, target: null, player: fx.caster_owner,
        data: { marked: marked.length, source_name: fx.source_name },
      });
      game.log(`퇴거명령 발동: 적 공존 가능 건물 ${marked.length}장에 퇴거 표식을 남겼다.`);
      applied.push(fx);
    }
    game.pendingMagicEffects = remain;
    return applied;
  },
  clearLimitedStealth(game, card) {
    if (!game || !card?.meta?.limited_stealth) return false;
    delete card.meta.limited_stealth;
    game.emitEvent("LIMITED_STEALTH_ENDED", { source: card, target: card, player: card.owner, data: {} });
    game.log(`제한 은신 해제: ${card.name}이(가) 공격을 시작했다.`);
    return true;
  },
  grantBasicAction(card, n = 1) {
    grantBasicAction(card, n);
  },
  grantExtraAction(card, n = 1, opts = {}) {
    if (!card || (card.category !== Category.UNIT && card.category !== Category.BUILDING)) return false;
    if (opts.targeted && !canBeExtraActionTarget(card)) return false;
    const value = Math.max(0, Number(n) || 0);
    if (!value) return false;
    card.extra_actions = Number(card.extra_actions || 0) + value;
    syncActionChances(card);
    return true;
  },
  applyBoardingEffects(game, building, opts = {}) {
    if (!game || !building?.meta?.boarding_effects) return [];
    const specs = Array.isArray(building.meta.boarding_effects)
      ? building.meta.boarding_effects
      : [building.meta.boarding_effects];
    const applied = Array.isArray(building.meta.boarding_applied_effects)
      ? building.meta.boarding_applied_effects
      : [];
    const newly = [];
    for (const effect of specs) {
      if (applied.includes(effect)) continue;
      if (effect === "pierce") building.meta.pierce = true;
      else if (effect === "spin") building.meta.spin = true;
      else if (effect === "extra_action") {
        const deferred = ENGINE_PATCH.boardingGraceTurn &&
          building.meta?.boarding_turn === game.turnNumber;
        if (!deferred) Effects.grantExtraAction(building, 1);
        building.meta.boarding_extra_action_turn = deferred ? null : game.turnNumber;
      }
      else continue;
      applied.push(effect);
      newly.push(effect);
    }
    building.meta.boarding_applied_effects = applied;
    if (!opts.silent && newly.length > 0) {
      game.log(`탑승 효과 활성화: ${building.name} (${newly.join(", ")})`);
    }
    return newly;
  },
  // 탑승 기동요새는 아군의 턴마다 기본 추가 행동력 1(이동기회 1·공격기회 1)을 받는다.
  // 미 탑승 기동요새는 요새이므로 자동 지급 없이 추가 행동력을 받아야 공격한다.
  grantBoardedFortressTurnExtraAction(game, building, opts = {}) {
    if (!game || !building || building.category !== Category.BUILDING ||
        !isBoardedFortress(building)) return false;
    const active = game.currentPlayer()?.number ?? null;
    if (building.owner !== active) return false;
    if (!opts.force && building.meta?.boarding_base_extra_action_turn === game.turnNumber) return false;
    if (!opts.force && ENGINE_PATCH.boardingGraceTurn &&
        building.meta?.boarding_turn === game.turnNumber) return false;
    if (!("building_behavior_origin" in building.meta)) {
      building.meta.building_behavior_origin = building.behavior ?? null;
    }
    building.behavior = BehaviorType.RIDER;
    Effects.grantBasicAction(building, 1);
    if (opts.resetTurnState) {
      building.moved_this_turn = false;
      building.attacked_this_turn = false;
      building.acted = false;
    }
    building.meta.boarding_base_extra_action_applied = true;
    building.meta.boarding_base_extra_action_turn = game.turnNumber;
    return true;
  },
  // 첫 자기 턴에 유예된 탑승을 다음 자기 턴 시작에 완료한다.
  applyPendingBoardingForTurn(game) {
    if (!game || !ENGINE_PATCH.firstTurnBoardingLock) return;
    const active = game.currentPlayer()?.number ?? null;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const building = game.board.cell(r, c).building;
        if (!building || building.owner !== active ||
            building.building_type !== BuildingType.MOBILE_FORTRESS) continue;
        if (building.meta?.pending_ai_rider) {
          delete building.meta.pending_ai_rider;
          building.meta.ai_rider = true;
          Effects.applyBoardingBehaviorOverride(game, building, null);
          building.behavior = building.meta?.boarding_behavior_override?.to || BehaviorType.RIDER;
          continue;
        }
        const unitId = building.meta?.pending_board_unit_id;
        if (!unitId) continue;
        const found = game.board.find(unitId);
        if (!found || found.r !== r || found.c !== c || found.slot !== 'unit') {
          delete building.meta.pending_board_unit_id;
          continue;
        }
        game.board.applyBoarding(building, found.card);
      }
    }
  },
  applyBoardedFortressExtraActionsForTurn(game) {
    if (!game) return;
    const active = game.currentPlayer()?.number ?? null;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = game.board.cell(r, c);
        const building = cell.building;
        if (!building || building.owner !== active) continue;
        if (building.building_type !== BuildingType.MOBILE_FORTRESS) continue;
        if (!isBoardedFortress(building)) continue;
        Effects.grantBoardedFortressTurnExtraAction(game, building, { force: true, resetTurnState: true });
      }
    }
  },
  // 탑승 효과/인공지능으로 부여된 '행동기회 +1'은 매 턴 재적용된다.
  // (pierce/spin 같은 상시 키워드는 그대로 유지되므로 여기서는 extra_action만 재부여한다.)
  reapplyBoardingExtraActionsForTurn(game) {
    if (!game) return;
    const active = game.currentPlayer()?.number ?? null;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = game.board.cell(r, c);
        const building = cell.building;
        if (!building || building.owner !== active) continue;
        const applied = building.meta?.boarding_applied_effects || [];
        if (!applied.includes("extra_action")) continue;
        if (building.meta.boarding_extra_action_turn === game.turnNumber) continue;
        building.meta.boarding_extra_action_turn = game.turnNumber;
        Effects.grantExtraAction(building, 1);
      }
    }
  },
  resetRuntimeForTurn(card) {
    card.basic_actions = 0;
    card.extra_actions = 0;
    card.used_move_actions = 0;
    card.used_attack_actions = 0;
    card.acted = false;
    card.moved_this_turn = false;
    card.attacked_this_turn = false;
    delete card.meta.active_used_turn;
    if (card.category === Category.UNIT) grantBasicAction(card, 1); // 전사·정령 등 모든 유닛은 아군 턴마다 기본행동력 1
    else if (card.category === Category.BUILDING) {
      // 탑승 기동요새는 별도 경로(grantBoardedFortressTurnExtraAction)에서 지급한다.
      const rule = buildingActionRule(card);
      if (rule && (rule.move > 0 || rule.attack > 0)) grantBasicAction(card, 1);
    }
    syncActionChances(card);
    const treeActions = Number(card.meta?.tree_extra_actions || 0);
    if (treeActions > 0) Effects.grantExtraAction(card, treeActions);
    // Timed buffs expire exactly once in processTurnEnd() at play end.
  },
  grantTimedBuff(target, stat, value, duration, currentTurn) {
    if (!target || typeof target[stat] !== "number") return;
    target[stat] += Number(value);
    const buff = { stat, value: Number(value) };
    if (duration === "this_turn") buff.expires_turn = currentTurn;
    else {
      const n = Number(duration);
      if (Number.isFinite(n) && n > 0) { buff.start_turn = currentTurn; buff.duration_turns = n; }
    }
    target.meta.temp_buffs = target.meta.temp_buffs || [];
    target.meta.temp_buffs.push(buff);
  },
  // 방어태세: 상대 턴에만 발동하는 임시 방어력. 임시분을 먼저 소모한다.
  activateDefensiveStance(game, card, amount, opts = {}) {
    if (!game || !isFieldCard(card) || !game.board.find(card.id)) return null;
    const value = Number(amount);
    if (!(value > 0)) return null;
    const activePlayer = game.players[game.currentIdx]?.number ?? activePlayerNumber(game.turnNumber);
    if (!opts.allowOwnTurn && card.owner === activePlayer) return null;
    card.meta.defensive_stances = card.meta.defensive_stances || [];
    if (!opts.allowStack && card.meta.defensive_stances.some((s) => s.activated_turn === game.turnNumber)) return null;
    const stance = {
      id: eid(), amount: value, remaining: value, activated_turn: game.turnNumber,
    };
    card.defense = Number(card.defense || 0) + value;
    card.max_defense = Math.max(Number(card.max_defense || 0), Number(card.defense));
    card.meta.defensive_stances.push(stance);
    game.emitEvent("DEFENSIVE_STANCE", {
      source: card, target: card, player: card.owner, data: { ...stance },
    });
    game.log(`방어태세: ${card.name} 임시 DEF+${value} (상대 턴 종료까지)`);
    return stance;
  },
  expireDefensiveStances(game, currentTurn) {
    if (!game) return;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        for (const card of [game.board.cell(r, c).unit, game.board.cell(r, c).building]) {
          if (!card || !card.meta) continue;
          const list = card.meta.defensive_stances || [];
          if (list.length === 0) continue;
          const keep = [];
          for (const s of list) {
            if (s.activated_turn !== currentTurn) { keep.push(s); continue; }
            const remaining = Number(s.remaining || 0);
            if (remaining > 0) {
              const abs = Math.min(Number(card.defense || 0), remaining);
              card.defense -= abs;
              game.log(`방어태세 종료: ${card.name} 임시 DEF -${abs}`);
            } else {
              game.log(`방어태세 완전 소모: ${card.name} 현재 DEF ${card.defense} 유지`);
            }
            game.emitEvent("DEFENSIVE_STANCE_ENDED", {
              source: card, target: card, player: card.owner,
              data: { ...s, removed: remaining > 0 ? remaining : 0 },
            });
          }
          card.meta.defensive_stances = keep;
        }
      }
    }
  },
  initializeTree(game, card, turnNumber) {
    const cfg = getTreeConfig(card);
    if (!cfg) return false;
    card.meta.tree_summon_turn = turnNumber;
    card.meta.tree_stage = 0;
    const stage = cfg.ignore_growth ? 3 : 1;
    return Effects.applyTreeStage(game, card, stage, { silent: true });
  },
  applyTreeStage(game, card, stageIndex, opts = {}) {
    const cfg = getTreeConfig(card);
    const stage = treeStageSpec(cfg, stageIndex);
    if (!cfg || !stage) return false;
    const summonTurn = card.meta.tree_summon_turn ?? game.turnNumber;
    const previous = Number(card.meta.tree_stage || 0);

    if (!card.meta.tree_base_name) card.meta.tree_base_name = treeBaseName(card);
    if (!card.meta.tree_base_effect) card.meta.tree_base_effect = card.effect || stage.effect || cfg.effect || "";

    // 씨앗/묘목은 별개의 유닛: 이전 단계의 피해·버프·부여 효과를 모두 제거한다.
    // 이름과 고유 효과는 유지하고, 성장 상태는 이름 뒤 괄호로만 표현한다.
    card.temp_buffs = [];
    card.meta.granted_effects = [];
    card.meta.field_effects = [];
    card.meta.defensive_stances = [];
    card.meta.protection_effects = [];
    card.meta.effect_disabled = false;
    card.meta.rejects_field_buffs = false;
    card.meta._permanent_grants_applied = false;
    for (const key of ["field_buff", "permanent_grants", "summon_effects",
                       "space_effect", "space_effects", "kill_space_effect",
                       "defensive_stance", "trigger_slaughter"]) {
      delete card.meta[key];
    }

    card.meta.tree_summon_turn = summonTurn;
    card.meta.tree_stage = stageIndex;
    card.meta.tree_stage_turn = game.turnNumber;
    card.name = treeDisplayName(card.meta.tree_base_name, stageIndex, cfg);
    const atk = Number(stage.atk ?? 1);
    const hp = Number(stage.hp ?? 1);
    const def = Number(stage.defense ?? 0);
    card.atk = atk;
    card.max_hp = hp;
    card.hp = hp;
    card.defense = def;
    card.max_defense = def;
    card.behavior = stage.behavior !== undefined
      ? stage.behavior
      : (stageIndex === 3 ? (cfg.behavior ?? null) : null);
    card.building_type = stage.building_type ||
      (stageIndex < 3 ? BuildingType.STATUE : BuildingType.NORMAL);
    card.effect = card.meta.tree_base_effect || stage.effect || cfg.effect || "";
    card.keywords = Array.isArray(stage.keywords)
      ? [...stage.keywords]
      : (stageIndex === 3 ? [...(cfg.keywords || [])] : []);

    const stageMeta = stage.meta || (stageIndex === 3 ? (cfg.mature_meta || {}) : {});
    if (stageMeta && typeof stageMeta === "object") Object.assign(card.meta, deepClone(stageMeta));
    if (stage.host || stageIndex >= 2) {
      card.meta.coexist_mode = "housing";
      card.meta.allows_unit_coexist = true;
    } else {
      delete card.meta.coexist_mode;
      delete card.meta.allows_unit_coexist;
    }

    card.base_atk = card.atk;
    card.base_hp = card.hp;
    card.base_defense = card.defense;
    card.turn_entered = game.turnNumber; // 고목의 필드 등장 판정은 3턴 기준
    card.basic_actions = 0;
    card.extra_actions = 0;
    card.used_move_actions = 0;
    card.used_attack_actions = 0;
    card.move_chances = 0;
    card.attack_chances = 0;
    const bonusActions = Number(stage.extra_actions ?? cfg.extra_actions ?? 0);
    card.meta.tree_extra_actions = bonusActions;
    if (bonusActions > 0) Effects.grantExtraAction(card, bonusActions);

    if (!opts.silent && previous !== stageIndex) {
      game.log(`나무 성장: ${card.name} (ATK ${card.atk}/HP ${card.hp})`);
      game.emitEvent("TREE_GROWN", {
        source: card, target: card, player: card.owner,
        data: { stage: stageIndex, previous },
      });
    }
    return true;
  },
  // 보호: 보호자가 전투 피해를 대신 받는다. 보호자가 파괴되어도 피해가 되돌아오지 않는다.
  addProtection(game, protectedUnit, protector, sourceCard = null) {
    if (!game || !isFieldCard(protectedUnit) || !isFieldCard(protector)) return null;
    if (!canMageAffect(sourceCard || protector, protectedUnit)) return null;
    if (protector.category !== Category.UNIT) return null;
    if (protectedUnit.owner !== protector.owner) return null;
    if (!game.board.find(protectedUnit.id) || !game.board.find(protector.id)) return null;
    protectedUnit.meta.protection_effects = protectedUnit.meta.protection_effects || [];
    if (protectedUnit.meta.protection_effects.some((e) => e.source_id === protector.id)) return null;
    const effect = {
      id: eid(), source_id: protector.id, source_name: protector.name,
      source_owner: protector.owner, spell_id: sourceCard?.id ?? null,
    };
    protectedUnit.meta.protection_effects.push(effect);
    game.emitEvent("PROTECTION_GRANTED", {
      source: protector, target: protectedUnit, player: protector.owner, data: { ...effect },
    });
    game.log(`보호: ${protector.name} -> ${protectedUnit.name} (전투 피해 대신 수신)`);
    return effect;
  },
  getActiveProtector(game, target) {
    if (!game || !target?.meta) return null;
    for (const e of target.meta.protection_effects || []) {
      const found = game.board.find(e.source_id);
      if (!found || found.card.category !== Category.UNIT || found.card.owner !== target.owner) continue;
      return found.card;
    }
    return null;
  },
  clearProtectionFromSource(game, source) {
    if (!game || !source) return [];
    const removed = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = game.board.cell(r, c);
        for (const card of [cell.unit, cell.building]) {
          if (!card?.meta) continue;
          const list = card.meta.protection_effects || [];
          if (list.length === 0) continue;
          const keep = list.filter((e) => e.source_id !== source.id);
          const lost = list.filter((e) => e.source_id === source.id);
          if (lost.length === 0) continue;
          card.meta.protection_effects = keep;
          for (const e of lost) {
            game.emitEvent("PROTECTION_REMOVED", {
              source, target: card, player: card.owner, data: { ...e },
            });
            game.log(`보호 해제: ${source.name} 파괴로 ${card.name}의 보호 효과 제거`);
            removed.push(e);
          }
        }
      }
    }
    return removed;
  },
  applyTurnDecay(game) {
    if (!game) return;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        for (const card of [game.board.cell(r, c).unit, game.board.cell(r, c).building]) {
          if (!card || !card.meta?.decay) continue; // 소유자 무관, 전역 턴마다 적용
          if ((card.meta.granted_effects || []).length > 0 ||
              (card.meta.field_effects || []).length > 0 ||
              (card.meta.defensive_stances || []).length > 0) continue;
          const spec = card.meta.decay;
          const atkStep = Number(spec.atk || 0);
          const hpStep = Number(spec.hp || 0);
          const minAtk = Number(spec.min_atk ?? 1);
          const minHp = Number(spec.min_hp ?? 1);
          const atk = Number(card.atk);
          const maxHp = Number(card.max_hp);
          if (atk <= minAtk || maxHp <= minHp) {
            card.meta.decay_stopped = true;
            game.log(`지속 감소 중지: ${card.name} (ATK 또는 HP가 ${minAtk}/${minHp} 이하)`);
            continue;
          }
          let changed = false;
          if (atkStep > 0 && atk > minAtk) {
            card.atk = Math.max(minAtk, atk - atkStep);
            card.base_atk = card.atk;
            changed = true;
          }
          if (hpStep > 0 && maxHp > minHp) {
            card.max_hp = Math.max(minHp, maxHp - hpStep);
            card.hp = Math.min(Number(card.hp), Number(card.max_hp));
            card.base_hp = card.max_hp;
            changed = true;
          }
          if (changed) {
            const stopped = card.atk <= minAtk || card.max_hp <= minHp;
            if (stopped) card.meta.decay_stopped = true;
            game.log(`지속 감소: ${card.name} ATK ${card.atk}/HP ${card.hp}${stopped ? ` (중지: 최소 ${minAtk}/${minHp})` : ""}`);
            game.emitEvent("TURN_DECAY", { source: card, target: card, player: card.owner, data: { ...spec, stopped } });
          }
        }
      }
    }
  },
  applyHousedPassives(game) {
    if (!game) return;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        for (const card of [game.board.cell(r, c).unit, game.board.cell(r, c).building]) {
          if (!card || !isHousedUnit(card) || !canUsePassiveEffects(card)) continue;
          if (!canMageAffect(card, card)) continue;
          const value = Math.max(0, Number(card.meta?.housed_regen || 0));
          if (!value) continue;
          const healed = Effects.healHp(card, value);
          if (healed > 0) {
            game.log(`자연의 친구: ${card.name} HP+${healed} (수용 중, 턴마다)`);
            game.emitEvent("HOUSED_REGEN", {
              source: card, target: card, player: card.owner, data: { amount: healed },
            });
          }
        }
      }
    }
  },
  applyTurnAuras(game) {
    if (!game) return;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const source = game.board.cell(r, c).building || game.board.cell(r, c).unit;
        if (!source || !source.meta?.aura_powerless || !canUsePassiveEffects(source)) continue; // 소유자 무관, 전역 턴마다 적용
        const spec = source.meta.aura_powerless;
        const range = Math.max(1, Number(spec.range || 1));
        const until = game.turnNumber + 1;
        for (const [dr, dc] of DIR_ORTHO) {
          for (let d = 1; d <= range; d++) {
            const nr = r + dr * d, nc = c + dc * d;
            if (!game.board.inBounds(nr, nc)) break;
            const cell = game.board.cell(nr, nc);
            for (const target of [cell.unit, cell.building]) {
              if (!target || !game.board.find(target.id) || target.owner === source.owner) continue;
              if (!canMageAffect(source, target)) continue;
              target.meta.powerless_until_turn = Math.max(
                Number(target.meta.powerless_until_turn || 0), until);
              game.emitEvent("POWERLESS_APPLIED", {
                source, target, player: source.owner, data: { until_turn: until },
              });
              game.log(`무기력: ${target.name} (${until}턴 종료까지 공격 불가)`);
            }
          }
        }
      }
    }
  },
  applyMutationAuras(game) {
    if (!game) return;
    for (let hr = 0; hr < ROWS; hr++) {
      for (let hc = 0; hc < COLS; hc++) {
        const hero = game.board.cell(hr, hc).unit;
        if (!hero?.meta?.mutation_aura || hero.meta?.hero !== true || !canUsePassiveEffects(hero)) continue;
        const spec = hero.meta.mutation_aura;
        if (spec.target !== PassiveEffect.FOREST) continue;
        const template = MUTATED_BY_RACE[hero.race];
        if (!template || (spec.result && template.name !== spec.result)) continue;
        for (let r = 0; r < ROWS; r++) {
          for (let c = 0; c < COLS; c++) {
            const cell = game.board.cell(r, c);
            if (cell.unit || !isTreeCard(cell.building)) continue;
            if (!canMageAffect(hero, cell.building)) continue;
            game.mutateUnit(cell.building, template, { cause: "mutation_aura", by: hero.id });
          }
        }
      }
    }
    for (let hr = 0; hr < ROWS; hr++) {
      for (let hc = 0; hc < COLS; hc++) {
        const hero = game.board.cell(hr, hc).unit;
        const keys = hero?.meta?.hero_aura?.keywords;
        if (!hero?.meta?.hero || !Array.isArray(keys) || !canUsePassiveEffects(hero)) continue;
        const granted = [];
        for (let r = 0; r < ROWS; r++) {
          for (let c = 0; c < COLS; c++) {
            const cell = game.board.cell(r, c);
            for (const ally of [cell.unit, cell.building]) {
              if (!ally || ally.owner !== hero.owner || !game.board.find(ally.id)) continue;
              if (!canMageAffect(hero, ally)) continue;
              for (const key of keys) if (grantKeywordToCard(ally, key)) granted.push(`${ally.name}:${key}`);
            }
          }
        }
        if (granted.length) {
          game.emitEvent("HERO_AURA_GRANTED", {
            source: hero, target: null, player: hero.owner, data: { keywords: keys, granted },
          });
          game.log(`영웅 패시브: ${hero.name}이(가) 아군에게 ${keys.join(", ")} 부여`);
        }
      }
    }
  },
  applyPacifistRewards(game, playerNum) {
    if (!game) return;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const card = game.board.cell(r, c).unit;
        if (!card || card.owner !== playerNum || !card.meta?.pacifist || !canUsePassiveEffects(card)) continue;
        if (card.attacked_this_turn) continue;
        Effects.grantPermanentEffect(game, card, { stat: "atk", value: 1 }, card);
        Effects.grantPermanentEffect(game, card, { stat: "defense", value: 1 }, card);
        game.emitEvent("PACIFIST_REWARD", { source: card, target: card, player: playerNum, data: {} });
        game.log(`평화주의자: ${card.name} ATK+1, DEF+1 (전투 안 함)`);
      }
    }
  },
  expirePowerless(game, currentTurn) {
    if (!game) return;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        for (const card of [game.board.cell(r, c).unit, game.board.cell(r, c).building]) {
          if (!card?.meta?.powerless_until_turn) continue;
          if (Number(card.meta.powerless_until_turn) <= currentTurn) {
            delete card.meta.powerless_until_turn;
            game.emitEvent("POWERLESS_ENDED", { source: card, target: card, player: card.owner, data: {} });
            game.log(`무기력 해제: ${card.name}`);
          }
        }
      }
    }
  },
  expireSeals(game, currentTurn) {
    if (!game) return;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        for (const card of [game.board.cell(r, c).unit, game.board.cell(r, c).building]) {
          if (!card?.meta?.sealed_until_phase_end) continue;
          delete card.meta.sealed_until_phase_end;
          game.emitEvent("SEALED_ENDED", { source: card, target: card, player: card.owner, data: { turn: currentTurn } });
          game.log(`봉인 해제: ${card.name}`);
        }
      }
    }
  },
  expireTemporaryInvincible(game) {
    if (!game) return;
    const active = game.currentPlayer()?.number;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        for (const card of [game.board.cell(r, c).unit, game.board.cell(r, c).building]) {
          const spec = card?.meta?.temporary_invincible;
          if (!spec) continue;
          const expiredByTime = game.turnNumber >= Number(spec.expires_turn || 0);
          const expiredByOwner = expiredByTime && Number(spec.owner || 0) === Number(active || 0);
          if (!expiredByOwner && game.turnNumber <= Number(spec.expires_turn || 0)) continue;
          delete card.meta.temporary_invincible;
          game.emitEvent("TEMPORARY_INVINCIBLE_ENDED", { source: card, target: card, player: card.owner, data: {} });
          game.log(`임시 무적 해제: ${card.name}`);
        }
      }
    }
  },
  syncTreeGuardians(game) {
    if (!game) return;
    const guardians = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const unit = game.board.cell(r, c).unit;
        if (unit?.meta?.guard_trees && canUsePassiveEffects(unit)) guardians.push(unit);
      }
    }
    for (const guardian of guardians) {
      const spec = guardian.meta.guard_trees;
      const pos = game.board.find(guardian.id);
      if (!pos) continue;
      const targets = [];
      for (let r = 0; r < ROWS; r++) {
        const cell = game.board.cell(r, pos.c);
        for (const card of [cell.unit, cell.building]) {
          if (!card || card.id === guardian.id) continue;
          if (!isAlly(card, guardian.owner, guardian.race)) continue;
          if (!canMageAffect(guardian, card)) continue;
          if (spec.tree_only !== false && !isTreeCard(card)) continue;
          targets.push(card);
        }
      }
      const validIds = new Set(targets.map((card) => card.id));
      for (let r = 0; r < ROWS; r++) {
        for (let c = 0; c < COLS; c++) {
          const card = game.board.cell(r, c).unit || game.board.cell(r, c).building;
          const list = card?.meta?.protection_effects || [];
          if (list.length === 0) continue;
          const keep = list.filter((e) => !(e.source_id === guardian.id && !validIds.has(card.id)));
          if (keep.length !== list.length) card.meta.protection_effects = keep;
        }
      }
      for (const target of targets) Effects.addProtection(game, target, guardian, guardian);
    }
  },
  growTrees(game) {
    const grown = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const card = game.board.cell(r, c).building;
        if (!card) continue;
        const cfg = getTreeConfig(card);
        if (!cfg || cfg.ignore_growth) continue;
        const summonTurn = card.meta.tree_summon_turn ?? game.turnNumber;
        const elapsed = game.turnNumber - summonTurn + 1;
        const target = Math.max(1, Math.min(3, elapsed));
        const current = Number(card.meta.tree_stage || 1);
        if (target > current && Effects.applyTreeStage(game, card, target, {})) grown.push(card);
      }
    }
    return grown;
  },
  spendMove(card) {
    if (!card) return;
    // 정령은 이동기회가 아니라 행동력 1(이동기회+공격기회)을 이동마다 소모한다.
    if (isSpirit(card)) {
      card.moved_this_turn = true;
      Effects.spendExtraAction(card, 1);
      return;
    }
    const total = actionCapacity(card).total;
    if (Number(card.move_chances || 0) > 0) {
      card.used_move_actions = Math.min(total, Number(card.used_move_actions || 0) + 1);
    }
    card.moved_this_turn = true;
    if (card.behavior === BehaviorType.ARCHER) {
      card.acted = true;
      card.used_attack_actions = total;
    }
    syncActionChances(card);
  },
  spendAttack(card) {
    if (!card) return;
    const total = actionCapacity(card).total;
    if (Number(card.attack_chances || 0) > 0) {
      card.used_attack_actions = Math.min(total, Number(card.used_attack_actions || 0) + 1);
    }
    card.attacked_this_turn = true;
    if (card.behavior === BehaviorType.ARCHER) {
      card.acted = true;
      card.used_move_actions = total;
    }
    syncActionChances(card);
  },
  spendExtraAction(card, n = 1) {
    const count = Math.max(0, Number(n) || 0);
    if (!card || count <= 0) return;
    const total = actionCapacity(card).total;
    card.used_move_actions = Math.min(total, Number(card.used_move_actions || 0) + count);
    card.used_attack_actions = Math.min(total, Number(card.used_attack_actions || 0) + count);
    syncActionChances(card);
  },
  spendActiveCost(card, cost) {
    if (!card) return false;
    const total = actionCapacity(card).total;
    const canMove = Number(card.move_chances || 0) > 0;
    const canAttack = Number(card.attack_chances || 0) > 0;
    if (cost === "move") {
      if (!canMove) return false;
      card.used_move_actions = Math.min(total, Number(card.used_move_actions || 0) + 1);
      syncActionChances(card);
      return true;
    }
    if (cost === "attack") {
      if (!canAttack) return false;
      card.used_attack_actions = Math.min(total, Number(card.used_attack_actions || 0) + 1);
      syncActionChances(card);
      return true;
    }
    // 추가 행동력 1을 쓰면 이동기회와 공격기회를 각각 1씩 소모한다.
    if (cost === "extra_action") {
      if (!canMove || !canAttack) return false;
      card.used_move_actions = Math.min(total, Number(card.used_move_actions || 0) + 1);
      card.used_attack_actions = Math.min(total, Number(card.used_attack_actions || 0) + 1);
      syncActionChances(card);
      return true;
    }
    return false;
  },
  applyBoardingBehaviorOverride(game, building, unit) {
    if (!game || !building) return null;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const hero = game.board.cell(r, c).unit;
        const spec = hero?.meta?.boarding_behavior_override;
        if (!hero || hero.owner !== building.owner || !spec) continue;
        if (spec.building_type && building.building_type !== spec.building_type) continue;
        if (!ENGINE_PATCH.anyCrewBoardingRule && (!unit || !spec.from || unit.behavior !== spec.from)) continue;
        if (!("building_behavior_origin" in building.meta)) {
          building.meta.building_behavior_origin = building.behavior ?? null;
        }
        const origin = unit ? unit.behavior : building.meta.building_behavior_origin;
        if (unit && !unit.meta.boarding_behavior_origin) unit.meta.boarding_behavior_origin = unit.behavior;
        if (unit) unit.behavior = spec.to;
        building.behavior = spec.to;
        const killBonus = Math.max(0, Number(spec.kill_extra_action || 0));
        if (killBonus) building.meta.boarding_kill_extra_action = killBonus;
        building.meta.boarding_behavior_override = {
          from: origin, to: spec.to, kill_extra_action: killBonus,
          unit_id: unit ? unit.id : null,
        };
        return spec;
      }
    }
    return null;
  },
  restoreBoardingBehavior(building, unit) {
    if (!unit) return;
    if (unit.meta?.boarding_behavior_origin) {
      unit.behavior = unit.meta.boarding_behavior_origin;
      delete unit.meta.boarding_behavior_origin;
    }
    if ("building_behavior_origin" in building.meta) {
      building.behavior = building.meta.building_behavior_origin;
      delete building.meta.building_behavior_origin;
    }
    if (building?.meta?.boarding_behavior_override) delete building.meta.boarding_behavior_override;
    if (building?.meta) delete building.meta.boarding_kill_extra_action;
  },
  applyHeroBuildingExtraActionBonuses(game) {
    if (!game) return;
    const active = game.currentPlayer()?.number ?? null;
    for (let hr = 0; hr < ROWS; hr++) {
      for (let hc = 0; hc < COLS; hc++) {
        const hero = game.board.cell(hr, hc).unit;
        const value = Number((ENGINE_PATCH.mobileFortressOnlyBonus
          ? hero?.meta?.mobile_fortress_extra_action_bonus
          : hero?.meta?.building_extra_action_bonus) || 0);
        if (!hero || !value || !canUsePassiveEffects(hero)) continue;
        if (ENGINE_PATCH.heroOwnerTurnOnly && hero.owner !== active) continue;
        for (let r = 0; r < ROWS; r++) {
          for (let c = 0; c < COLS; c++) {
            const building = game.board.cell(r, c).building;
            if (!building || building.owner !== hero.owner) continue;
            if (ENGINE_PATCH.mobileFortressOnlyBonus &&
                building.building_type !== BuildingType.MOBILE_FORTRESS) continue;
            if (building.meta?.hero_extra_action_bonus_turn === game.turnNumber) continue;
            building.meta.hero_extra_action_bonus_turn = game.turnNumber;
            Effects.grantExtraAction(building, value);
            game.emitEvent("HERO_MOBILE_FORTRESS_EXTRA_ACTION_BONUS", {
              source: hero, target: building, player: hero.owner, data: { value },
            });
          }
        }
      }
    }
  },
  // 영구 부여: 부여 카드가 무력화/파괴/처치되도 대상에게 남는 버프/너프.
  applyEffectDelta(target, effect, sign) {
    const stat = effect.stat;
    const delta = Number(effect.value || 0) * sign;
    if (!stat || !isFieldCard(target) || delta === 0) return;
    if (stat === "atk") {
      target.atk = Number(target.atk || 0) + delta;
    } else if (stat === "defense") {
      target.defense = Number(target.defense || 0) + delta;
      target.max_defense = Math.max(Number(target.defense), Number(innateStat(target, "defense") || 0));
    } else if (stat === "max_hp") {
      target.max_hp = Math.max(1, Number(target.max_hp || 0) + delta);
      target.hp = Math.min(Number(target.hp || 0), Number(target.max_hp));
    } else if (stat === "hp") {
      target.hp = Number(target.hp || 0) + delta;
      target.max_hp = Math.max(Number(target.max_hp || 0), Number(target.hp));
    } else if (typeof target[stat] === "number") {
      target[stat] += delta;
    }
  },
  grantPermanentEffect(game, target, spec, source, opts = {}) {
    if (!game || !isFieldCard(target) || !game.board.find(target.id)) return null;
    if (!canMageAffect(source, target)) return null;
    const stat = spec.stat || opts.stat;
    const value = Number(spec.value ?? opts.value ?? 0);
    if (!stat || value === 0 || typeof target[stat] !== "number") return null;
    const tag = spec.effect_tag || spec.tag || opts.tag || null;
    if (tag && (target.meta?.granted_effects || []).some((e) => e.tag === tag && e.source_id === (source?.id ?? null))) return null;
    const effect = {
      id: eid(), type: "granted", stat, value, tag,
      source_id: source?.id ?? null,
      source_name: source?.name ?? null,
      source_owner: source?.owner ?? null,
    };
    Effects.applyEffectDelta(target, effect, 1);
    target.meta.granted_effects = target.meta.granted_effects || [];
    target.meta.granted_effects.push(effect);
    game.emitEvent("EFFECT_GRANTED", {
      source, target, player: source?.owner ?? target.owner,
      data: { ...effect },
    });
    game.log(`영구 부여: ${target.name} <- ${effectLabel(effect)} (출처: ${source?.name || "카드"})`);
    return effect;
  },
  removeGrantedEffects(game, target, filter = null, cause = "effect_nullify", killer = null) {
    if (!game || !target || !target.meta) return [];
    const all = target.meta.granted_effects || [];
    const hits = all.filter((e) => effectFilterMatches(e, filter));
    if (hits.length === 0) return [];
    const ids = new Set(hits.map((e) => e.id));
    target.meta.granted_effects = all.filter((e) => !ids.has(e.id));
    for (const e of hits) {
      Effects.applyEffectDelta(target, e, -1);
      game.emitEvent("GRANTED_EFFECT_NULLIFIED", {
        source: killer, target, player: target.owner,
        data: { ...e, cause },
      });
      game.log(`부여 효과 무력화: ${target.name} ${effectLabel(e)} 제거 (원인: ${cause})`);
    }
    // 영구 부여가 제거되어 HP가 0이 되면, 제거 원인을 그대로 승계한다.
    if (Effects.isDead(target) && game.board.find(target.id)) {
      Effects.moveCardToGrave(game, target, cause, killer);
    }
    return hits;
  },
  // 카드가 필드에 놓일 때 한 번 적용하는 영구 부여 (건물이 유닛에게 주는 예시).
  // 출처 카드가 이후 파괴·무력화되어도 대상에게 남는다.
  applyPermanentGrants(game, source) {
    if (!game || !isFieldCard(source) || !game.board.find(source.id)) return [];
    const specs = source.meta?.permanent_grants;
    if (!specs || source.meta._permanent_grants_applied) return [];
    source.meta._permanent_grants_applied = true;
    const list = Array.isArray(specs) ? specs : [specs];
    const pos = game.board.find(source.id);
    const granted = [];
    for (const spec of list) {
      const scope = spec.target_scope || "field";
      const coords = [];
      if (scope === "adjacent" || scope === "adjacent_8") {
        for (const [dr, dc] of DIR_8) {
          const r = pos.r + dr, c = pos.c + dc;
          if (game.board.inBounds(r, c)) coords.push([r, c]);
        }
      } else if (scope === "adjacent_ortho") {
        for (const [dr, dc] of DIR_ORTHO) {
          const r = pos.r + dr, c = pos.c + dc;
          if (game.board.inBounds(r, c)) coords.push([r, c]);
        }
      } else {
        for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) coords.push([r, c]);
      }
      for (const [r, c] of coords) {
        const cell = game.board.cell(r, c);
        for (const card of [cell.unit, cell.building]) {
          if (!card || card.id === source.id) continue;
          if (!isAlly(card, source.owner, source.race, spec.target_kinds || ["unit"])) continue;
          if (spec.target_race && card.race !== spec.target_race) continue;
          const effect = Effects.grantPermanentEffect(game, card, spec, source);
          if (effect) granted.push(effect);
        }
      }
    }
    return granted;
  },
  // 필드 버프: 출처 카드가 필드에 있고 효과가 무력화되지 않은 동안만 유지.
  addFieldBuff(game, source, target, spec) {
    if (!game || !isFieldCard(source) || !isFieldCard(target)) return null;
    if (!canMageAffect(source, target)) return null;
    if (!game.board.find(source.id) || !game.board.find(target.id)) return null;
    if (!spec || source.meta?.effect_disabled || target.meta?.rejects_field_buffs) return null;
    const stat = spec.stat;
    const value = Number(spec.value ?? 0);
    if (!stat || value === 0 || typeof target[stat] !== "number") return null;
    if (!isAlly(target, source.owner, source.race, spec.target_kinds || spec.ally_kinds)) return null;
    if (spec.target_behavior && target.behavior !== spec.target_behavior) return null;
    if (spec.target_race && target.race !== spec.target_race) return null;
    const tag = spec.effect_tag || spec.tag || null;
    target.meta.field_effects = target.meta.field_effects || [];
    const existing = target.meta.field_effects.find((e) =>
      e.source_id === source.id && e.stat === stat && e.tag === tag);
    if (existing && Number(existing.value) === value) return null;
    if (existing) Effects.removeFieldBuffs(game, target, { id: existing.id }, "field_effect_updated", null);
    const effect = {
      id: eid(), type: "field", stat, value, tag,
      source_id: source.id, source_name: source.name, source_owner: source.owner,
    };
    Effects.applyEffectDelta(target, effect, 1);
    target.meta.field_effects.push(effect);
    game.emitEvent("FIELD_BUFF_APPLIED", {
      source, target, player: source.owner, data: { ...effect },
    });
    game.log(`필드 버프: ${source.name} -> ${target.name} ${effectLabel(effect)}`);
    return effect;
  },
  removeFieldBuffs(game, target, filter = null, cause = "field_effect_removed", killer = null) {
    if (!game || !target || !target.meta) return [];
    const all = target.meta.field_effects || [];
    const hits = all.filter((e) => effectFilterMatches(e, filter));
    if (hits.length === 0) return [];
    const ids = new Set(hits.map((e) => e.id));
    target.meta.field_effects = all.filter((e) => !ids.has(e.id));
    for (const e of hits) {
      Effects.applyEffectDelta(target, e, -1);
      game.emitEvent("FIELD_BUFF_REMOVED", {
        source: { id: e.source_id, name: e.source_name }, target, player: target.owner,
        data: { ...e, cause },
      });
      game.log(`필드 버프 제거: ${target.name} ${effectLabel(e)} (원인: ${cause})`);
    }
    // 필드 버프 제거로 HP가 0이 되면 사망 원인은 출처 카드의 제거 원인을 따른다.
    if (Effects.isDead(target) && game.board.find(target.id)) {
      Effects.moveCardToGrave(game, target, cause, killer);
    }
    return hits;
  },
  clearFieldBuffsFromSource(game, source, cause, killer = null) {
    if (!game || !source) return [];
    source.meta.effect_disabled = true;
    const seen = new Set();
    const removed = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = game.board.cell(r, c);
        for (const card of [cell.unit, cell.building]) {
          if (!card || seen.has(card.id)) continue;
          seen.add(card.id);
          removed.push(...Effects.removeFieldBuffs(game, card, { source_id: source.id }, cause, killer));
        }
      }
    }
    return removed;
  },
  syncFieldBuffs(game) {
    if (!game || game._syncingFieldBuffs) return;
    game._syncingFieldBuffs = true;
    try {
      const cards = [];
      for (let r = 0; r < ROWS; r++) {
        for (let c = 0; c < COLS; c++) {
          const cell = game.board.cell(r, c);
          if (cell.unit) cards.push(cell.unit);
          if (cell.building) cards.push(cell.building);
        }
      }
      const sources = cards.filter((card) =>
        card.meta?.field_buff &&
        canUsePassiveEffects(card) &&
        !card.meta.effect_disabled && game.board.find(card.id));
      const sourceIds = new Set(sources.map((card) => card.id));
      for (const target of cards) {
        if (!game.board.find(target.id)) continue;
        let stale = (target.meta?.field_effects || []).filter((e) => !sourceIds.has(e.source_id));
        while (stale.length > 0 && game.board.find(target.id)) {
          Effects.removeFieldBuffs(game, target, { id: stale[0].id }, "field_effect_source_left", null);
          stale = (target.meta?.field_effects || []).filter((e) => !sourceIds.has(e.source_id));
        }
      }
      for (const source of sources) {
        const spec = source.meta.field_buff;
        for (const target of cards) {
          if (!game.board.find(target.id) || target.meta?.rejects_field_buffs) continue;
          if (!isAlly(target, source.owner, source.race, spec.target_kinds || spec.ally_kinds)) continue;
          if (spec.target_behavior && target.behavior !== spec.target_behavior) continue;
          if (spec.target_race && target.race !== spec.target_race) continue;
          Effects.addFieldBuff(game, source, target, spec);
        }
      }
    } finally {
      game._syncingFieldBuffs = false;
    }
  },
  nullifyCardEffects(game, target, cause = "effect_nullify", killer = null, opts = {}) {
    if (!game || !target || !isFieldCard(target)) return [];
    target.meta.rejects_field_buffs = true;
    const removed = [];
    removed.push(...Effects.removeFieldBuffs(game, target, opts.filter || null, cause, killer));
    removed.push(...Effects.removeGrantedEffects(game, target, opts.granted_filter || opts.filter || null, cause, killer));
    if (target.meta?.field_buff) {
      target.meta.effect_disabled = true;
      removed.push(...Effects.clearFieldBuffsFromSource(game, target, cause, killer));
    }
    game.emitEvent("EFFECT_NULLIFIED", {
      source: killer, target, player: target.owner,
      data: { cause, removed: removed.length },
    });
    game.log(`효과 무력화: ${target.name} (원인: ${cause})`);
    return removed;
  },
  moveCardToGrave(game, card, cause, killer = null) {
    if (!game || !card) return null;
    game._removing = game._removing || new Set();
    if (game._removing.has(card.id)) return null;
    game._removing.add(card.id);
    try {
      return Effects.moveCardToGraveInternal(game, card, cause, killer);
    } finally {
      game._removing.delete(card.id);
      Effects.syncFieldBuffs(game);
    }
  },
  moveCardToGraveInternal(game, card, cause, killer = null) {
    if (!card || !game.board.find(card.id)) return null;
    if (isInvincible(card)) {
      if (card.hp <= 0) card.hp = 1;
      return null;
    }
    if (cause !== "combat" && card.meta?.immune_magic) {
      game.log(`마법 면역: ${card.name}은 마법으로 파괴되지 않습니다.`);
      if (card.hp <= 0) card.hp = 1;
      return null;
    }
    const pos = game.board.find(card.id);
    const cell = pos ? game.board.cell(pos.r, pos.c) : null;
    const returnAllowed = hasReturn(card) && canUsePassiveEffects(card) &&
      !["used", "coexist_collapse", "promotion", "mutation"].includes(cause);
    const slaughterAllowed = cause === "combat" && killer && game.board.find(killer.id) &&
      canUsePassiveEffects(killer) && hasKeyword(killer, "slaughter");
    const priestReturnAllowed = killer?.meta?.return_on_kill &&
      game.board.find(killer.id) && canUsePassiveEffects(killer) &&
      card.owner !== killer.owner &&
      !["used", "coexist_collapse", "promotion", "mutation"].includes(cause);

    const orcButcherAllowed = card.category === Category.UNIT && killer &&
      card.owner !== killer.owner && !["used", "coexist_collapse", "promotion", "mutation"].includes(cause) &&
      hasOrcButcher(game, card.owner);

    // 필드 버프는 출처 카드가 필드에서 사라지는 순간 제거된다.
    // 제거로 인해 다른 카드가 HP 0이 되면 이 카드의 제거 원인(cause/killer)을 승계한다.
    Effects.clearFieldBuffsFromSource(game, card, cause, killer);

    if (card.category === Category.BUILDING && cell && cell.unit) {
      const unit = cell.unit;
      const removed = game.board.remove(card.id);
      if (removed) {
        if (removed.owner) game.players[removed.owner - 1].graveyard.push(removed);
        Effects.clearProtectionFromSource(game, removed);
        game.emitEvent(cause === "combat" ? "KILLED" : "DESTROYED", { source: killer, target: removed, player: killer?.owner ?? null, data: { cause, coexist_collapse: true } });
        if (cause === "combat" && killer?.category === Category.BUILDING &&
            killer.owner !== removed.owner && game.board.find(killer.id) &&
            heroFieldMeta(game, killer.owner, "building_kill_action_aura")) {
          Effects.grantExtraAction(killer, 1);
          game.log(`처치 보상: ${killer.name} 추가 행동력+1`);
        }
        if (game.board.find(unit.id)) {
          unit.hp = 0;
          Effects.moveCardToGrave(game, unit, "coexist_collapse", killer);
        }
        resolveDeathPassives(game, removed, killer, pos, {
          slaughter: slaughterAllowed,
          returnEffect: returnAllowed,
          priestReturn: priestReturnAllowed,
          orcButcher: orcButcherAllowed,
        });
      }
      if (cell && !cell.unit && !cell.building) cell.coexist_mode = null;
      if (pos && removed) applySpaceEffectsOnKill(game, removed, pos.r, pos.c, killer, cause);
      applyOverkill(game, removed, killer, pos, cause);
      return removed;
    }

    if (card.category === Category.UNIT && cell && cell.building && cell.building.boarded_unit_id === card.id) {
      Effects.cleanupBoardingOnUnitDeath(game, card);
      game.emitEvent("BOARDING_NULLIFIED", { source: card, target: cell.building, player: card.owner, data: { cause } });
    }

    const removed = game.board.remove(card.id);
    if (!removed) return null;
    if (removed.owner) game.players[removed.owner - 1].graveyard.push(removed);
    Effects.clearProtectionFromSource(game, removed);
    game.emitEvent(cause === "combat" ? "KILLED" : "DESTROYED", { source: killer, target: removed, player: killer?.owner ?? null, data: { cause } });

    if (cause === "combat" && killer && killer.owner !== null) {
      // 폭주 전차 패시브: 영웅이 살아있으면 아군 건물의 처치에도 추가 행동력을 준다.
      const heroKillBonus = (killer.category === Category.BUILDING && killer.owner !== removed.owner &&
        heroFieldMeta(game, killer.owner, "building_kill_action_aura")) ? 1 : 0;
      const bonus = killExtraActionValue(killer) + heroKillBonus;
      if (bonus > 0 && game.board.find(killer.id)) {
        Effects.grantExtraAction(killer, bonus);
        game.log(`처치 보상: ${killer.name} 추가 행동력+${bonus}`);
      }
    }

    // 덫 보복: 카드 텍스트("처치한 유닛/건물을 처치한다")대로 건물 공격자(탑승 기동요새 등)에게도 발동한다.
    if (cause === "combat" && removed.meta?.trap_retaliation && killer &&
        (killer.category === Category.UNIT || killer.category === Category.BUILDING)) {
      if (game.board.find(killer.id)) {
        const victim = killer;
        if (removed.meta?.trap_retaliation_kill) {
          game.log(`덫 발동: ${victim.name}은 전투 처치로 처리`);
          victim.hp = 0;
          Effects.moveCardToGrave(game, victim, "combat", removed);
        } else {
          game.log(`덫 발동: ${victim.name}은 마법 카드 파괴로 처리`);
          victim.hp = 0;
          Effects.moveCardToGrave(game, victim, "magic_trap", removed);
        }
      }
    }

    resolveDeathPassives(game, removed, killer, pos, {
      slaughter: slaughterAllowed,
      returnEffect: returnAllowed,
      priestReturn: priestReturnAllowed,
      orcButcher: orcButcherAllowed,
    });

    if (cell && !cell.unit && !cell.building) {
      cell.coexist_mode = null;
      cell.locked = false;
    }
    if (pos && removed) applySpaceEffectsOnKill(game, removed, pos.r, pos.c, killer, cause);
    applyOverkill(game, removed, killer, pos, cause);
    return removed;
  },
};

// ---------- Game State & Engine ----------
class CardChessGame {
  constructor() {
    this.board = new Board();
    this.players = [];
    this.currentIdx = 0;
    this.turnNumber = 1;
    this.phase = Phase.DRAW;
    this.drawDoneThisTurn = false;
    this.winner = null;
    this.handlers = {};
    this.eventQueue = [];
    this.processingEvents = false;
    this._removing = new Set();
    this.pendingMagicEffects = [];
    this._syncingFieldBuffs = false;
    this.view = {
      selectedHandIndex: null,
      selectedPos: null,
      selectedSlot: null,
      actionMode: null,
      greenCells: new Set(),
      redCells: new Set(),
      targetMap: new Map(),
      grabEnemyId: null,
    };
    this.registerTriggers();
  }

  clearView() {
    this.view.selectedHandIndex = null;
    this.view.selectedPos = null;
    this.view.selectedSlot = null;
    this.view.actionMode = null;
    this.view.greenCells.clear();
    this.view.redCells.clear();
    this.view.targetMap.clear();
    this.view.grabEnemyId = null;
  }

  on(type, fn) {
    if (!this.handlers[type]) this.handlers[type] = [];
    this.handlers[type].push(fn);
  }

  emitEvent(type, payload = {}) {
    this.eventQueue.push({ type, ...payload });
    if (this.processingEvents) return;
    this.processingEvents = true;
    try {
      while (this.eventQueue.length > 0) {
        const ev = this.eventQueue.shift();
        for (const h of this.handlers[ev.type] || []) h(ev, this);
        for (const h of this.handlers["*"] || []) h(ev, this);
      }
    } finally {
      this.processingEvents = false;
    }
  }

  registerTriggers() {
    this.on("CARD_PLACED", (ev, game) => {
      const card = ev.source;
      if (!card) return;
      if (card.name === "오크 전사") {
        const pos = game.board.find(card.id);
        if (!pos) return;
        for (const [dr, dc] of DIR_ORTHO) {
          const nr = pos.r + dr, nc = pos.c + dc;
          if (!game.board.inBounds(nr, nc)) continue;
          const ally = game.board.cell(nr, nc).unit;
          if (ally && ally.owner === card.owner && ally.behavior === BehaviorType.WARRIOR) {
            Effects.grantTimedBuff(ally, "atk", 1, "this_turn", game.turnNumber);
            game.log(`트리거(배치시): ${card.name} -> ${ally.name} ATK+1`);
          }
        }
      }
    });
    this.on("CARD_SUMMONED", (ev, game) => { if (ev.source) game.log(`트리거(소환시): ${ev.source.name}`); });
    this.on("SPECIAL_SUMMONED", (ev, game) => {
      if (!ev.target) return;
      game.log(`트리거(특수 소환시): ${ev.target.name}`);
      game.applySpecialSummonEffects(ev.target);
    });
    this.on("KILLED", (ev, game) => { if (ev.target) game.log(`트리거(처치시): ${ev.target.name}`); });
    this.on("DESTROYED", (ev, game) => { if (ev.target) game.log(`트리거(파괴시): ${ev.target.name}`); });
    this.on("SLAUGHTER_TRIGGERED", (ev, game) => { if (ev.source) game.log(`트리거(도살): ${ev.source.name}`); });
    this.on("SPELL_USED", (ev, game) => { if (ev.source) game.log(`트리거(효과시/마법사용): ${ev.source.name}`); });
    // 영웅 재설계: 오라 동기화와 숲의 지배 변환 트리거
    this.on("CARD_PLACED", (ev, game) => { syncHeroAuras(game); applyForestLordConversion(game); });
    this.on("CARD_SUMMONED", (ev, game) => { syncHeroAuras(game); applyForestLordConversion(game); });
    this.on("SPECIAL_SUMMONED", (ev, game) => {
      syncHeroAuras(game);
      applyForestLordConversion(game);
    });
    this.on("KILLED", (ev, game) => { syncHeroAuras(game); });
    this.on("DESTROYED", (ev, game) => { syncHeroAuras(game); });
  }

  log(msg) {
    for (const line of String(msg).split("\n")) {
      const div = document.createElement("div");
      div.className = "log-line";
      div.textContent = line;
      dom.logBox.appendChild(div);
    }
    dom.logBox.scrollTop = dom.logBox.scrollHeight;
  }

  currentPlayer() {
    return this.players[this.currentIdx];
  }

  startNew(p1Race, p2Race) {
    _nextId = 1;
    _nextEffectId = 1;
    this.board = new Board();
    this._removing = new Set();
    this.pendingMagicEffects = [];
    this._syncingFieldBuffs = false;
    this.players = [
      { number: 1, race: p1Race, decks: buildDecks(p1Race, 1), hand: [], graveyard: [], bonus_draws: [], bonus_draws_remaining: 0 },
      { number: 2, race: p2Race, decks: buildDecks(p2Race, 2), hand: [], graveyard: [], bonus_draws: [], bonus_draws_remaining: 0 },
    ];
    this.boardSwitch = { player: null, boarded: false, unboarded: false };
    this.currentIdx = 0;
    this.turnNumber = 1;
    this.winner = null;
    dom.logBox.innerHTML = "";
    this.log(`게임 시작: P1 ${RACES[p1Race]} vs P2 ${RACES[p2Race]}`);
    for (const p of this.players) {
      for (const cat of ["unit", "building", "magic"]) {
        if (p.decks[cat].length > 0) p.hand.push(p.decks[cat].pop());
      }
      this.log(`P${p.number} 시작 핸드 3장 지급`);
    }
    this.startTurn();
  }

  startTurn() {
    if (this.winner !== null) return;
    const p = this.currentPlayer();
    Effects.processPendingMagicEffects(this);
    Effects.expireTemporaryInvincible(this);
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = this.board.cell(r, c);
        if (cell.unit && cell.unit.owner === p.number) Effects.resetRuntimeForTurn(cell.unit);
        if (cell.building && cell.building.owner === p.number) Effects.resetRuntimeForTurn(cell.building);
        const hero = cell.unit;
        if (hero?.meta?.hero && hero.meta.hero_action_locked &&
            game.turnNumber >= Number(hero.meta.hero_action_unlock_turn || 0)) {
          delete hero.meta.hero_action_locked;
          delete hero.meta.hero_action_unlock_turn;
        }
        for (const card of [cell.unit, cell.building]) {
          if (!card || card.owner === p.number) continue; // 상대 카드만 이 턴에 발동
          const spec = defensiveStanceSpec(card);
          if (!spec || spec.trigger !== "opponent_turn") continue;
          Effects.activateDefensiveStance(this, card, spec.value, { allowStack: Boolean(spec.stack) });
        }
      }
    }
    Effects.growTrees(this); // 소환 턴 기준 2/3턴에 묘목/고목으로 성장
    Effects.syncFieldBuffs(this);
    Effects.syncTreeGuardians(this);
    Effects.applyHousedPassives(this);
    Effects.applyTurnAuras(this);
    Effects.applyMutationAuras(this);
    Effects.applyPendingBoardingForTurn(this);
    Effects.applyBoardedFortressExtraActionsForTurn(this);
    Effects.reapplyBoardingExtraActionsForTurn(this);
    Effects.applyHeroBuildingExtraActionBonuses(this);
    syncHeroAuras(this);
    applyForestLordConversion(this);
    this.emitEvent("TURN_START", { player: p.number, data: { turn: this.turnNumber } });
    this.phase = Phase.DRAW;
    this.drawDoneThisTurn = false;
    this.clearView();
    const hasAnyDeck = ["unit", "building", "magic"].some((c) => p.decks[c].length > 0);
    p.bonus_draws = (p.bonus_draws || []).filter((entry) => Number(entry.remaining_turns) > 0);
    p.bonus_draws_remaining = 0;
    if (hasAnyDeck) {
      for (const entry of p.bonus_draws) {
        if (Number(entry.start_turn) < this.turnNumber) {
          p.bonus_draws_remaining += Math.max(1, Number(entry.per_turn || 1));
          entry.remaining_turns = Number(entry.remaining_turns) - 1;
        }
      }
      p.bonus_draws = p.bonus_draws.filter((entry) => Number(entry.remaining_turns) > 0);
    }
    if (!hasAnyDeck) {
      this.drawDoneThisTurn = true;
      this.phase = Phase.PLAY;
      this.log(`P${p.number}: 드로우 가능한 더미 없음`);
      this.checkDrawExhaustion();
    }
    renderAll();
  }

  chooseDraw(cat) {
    const p = this.currentPlayer();
    const bonusLeft = Math.max(0, Number(p.bonus_draws_remaining || 0));
    if (this.phase !== Phase.DRAW || (this.drawDoneThisTurn && bonusLeft <= 0)) {
      this.log("드로우 페이즈가 아닙니다.");
      return;
    }
    if (!p.decks[cat] || p.decks[cat].length === 0) {
      this.log("더미가 비어 있습니다.");
      return;
    }
    const card = p.decks[cat].pop();
    p.hand.push(card);
    const isBonusDraw = this.drawDoneThisTurn;
    this.drawDoneThisTurn = true;
    if (isBonusDraw) {
      p.bonus_draws_remaining = Math.max(0, bonusLeft - 1);
      if (p.bonus_draws_remaining <= 0) {
        this.phase = Phase.PLAY;
      } else {
        this.log(`보너스 드로우 기회 ${p.bonus_draws_remaining}회 남음`);
      }
    } else if (bonusLeft <= 0) {
      this.phase = Phase.PLAY;
    }
    this.emitEvent("DRAW", { source: card, player: p.number, data: { category: cat } });
    this.log(`P${p.number} 드로우: ${card.name} [${cat}]`);
    renderAll();
  }

  flushUsed(source) {
    const used = this.board.takeUsed();
    for (const card of used) {
      if (card.owner) this.players[card.owner - 1].graveyard.push(card);
      this.emitEvent("CARD_USED", { source, target: card, player: card.owner, data: { cause: "used", name: card.name } });
      this.log(`???: ${card.name} -> ?? (??)`);
    }
  }

  canBoardSwitch(kind, playerNum) {
    const s = this.boardSwitch;
    if (!s || s.player !== playerNum) return true;
    if (kind === "boarded") return !s.unboarded;
    if (kind === "unboarded") return !s.boarded;
    return true;
  }
  markBoardSwitch(kind, playerNum) {
    const s = this.boardSwitch;
    if (s.player !== playerNum) {
      s.player = playerNum; s.boarded = false; s.unboarded = false;
    }
    s[kind] = true;
  }
  place(handIndex, r, c) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const card = p.hand[handIndex];
    if (!card) return [false, "핸드 카드가 없습니다."];
    if (card.category === Category.MAGIC) return [false, "마법 카드는 마법 사용으로 처리하세요."];
    const [ok, msg] = Rules.canPlace(this.board, card, r, c, p.number, false);
    if (!ok) return [false, msg];
    p.hand.splice(handIndex, 1);
    card.owner = p.number;
    Effects.resetRuntimeForTurn(card);
    const [ok2, msg2] = this.board.place(card, r, c);
    if (!ok2) {
      p.hand.splice(handIndex, 0, card);
      return [false, msg2];
    }
    card.turn_entered = this.turnNumber;
    this.flushUsed(card);
    Effects.syncFieldBuffs(this);
    const resultCell = this.board.cell(r, c);
    const placedCard = msg2 === "synthesized"
      ? (resultCell.unit || resultCell.building || card)
      : card;
    Effects.applyPermanentGrants(this, placedCard);
    Effects.syncTreeGuardians(this);
    if (msg2 === "merged") {
      this.emitEvent("MERGED", { source: card, player: p.number, data: { r, c } });
      this.emitEvent("CARD_SUMMONED", { source: card, player: p.number, data: { r, c, merged: true } });
      return [true, `합체: ${card.name} -> (${r + 1},${c + 1})`];
    }
    if (msg2 === "synthesized") {
      const cell = this.board.cell(r, c);
      const result = card.category === Category.UNIT ? cell.unit : cell.building;
      this.emitEvent("SYNTHESIZED", { source: card, target: result, player: p.number, data: { r, c } });
      if (result) this.emitEvent("CARD_SUMMONED", { source: result, player: p.number, data: { r, c, by_synthesis: true } });
      return [true, `합성: ${result ? result.name : card.name} -> (${r + 1},${c + 1})`];
    }
    if (msg2 === "boarded") {
      const b = this.board.cell(r, c).building;
      this.emitEvent("BOARDED", { source: card, target: b, player: p.number, data: { r, c } });
      this.emitEvent("CARD_SUMMONED", { source: card, player: p.number, data: { r, c, boarded: true } });
      return [true, `탑승: ${card.name} -> (${r + 1},${c + 1})`];
    }
    card.summoned = false;
    this.emitEvent("CARD_PLACED", { source: card, player: p.number, data: { r, c } });
    return [true, `배치: ${card.name} -> (${r + 1},${c + 1})`];
  }

  summonTargets(spellCard) {
    const spec = spellCard.meta?.summon_as;
    if (!spec || !spec.name) return [];
    if (spellCard.meta?.summon_on === "unboarded_mobile_fortress") {
      const out = [];
      const owner = this.currentPlayer()?.number;
      for (let r = 0; r < ROWS; r++) {
        for (let c = 0; c < COLS; c++) {
          const cell = this.board.cell(r, c);
          const b = cell.building;
          if (!b || b.owner !== owner || b.building_type !== BuildingType.MOBILE_FORTRESS) continue;
          if (cell.unit || cell.ash || isBoardedFortress(b)) continue;
          out.push([r, c]);
        }
      }
      return out;
    }
    const temp = createSummonPreview(spellCard, spec);
    temp.owner = this.currentPlayer().number;
    const allowCoexist = Boolean(spec.allow_coexist || spellCard.meta?.allow_coexist_summon);
    const out = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = this.board.cell(r, c);
        // 공간 지정의 기본 대상은 빈 칸. 공존 허용 옵션이 있는 카드만 예외.
        if (!allowCoexist && (cell.unit || cell.building)) continue;
        const [ok] = Rules.canPlace(this.board, temp, r, c, temp.owner, true);
        if (ok) out.push([r, c]);
      }
    }
    return out;
  }

  canPlaceEffectTree(r, c) {
    if (!this.board.inBounds(r, c)) return false;
    const cell = this.board.cell(r, c);
    return !cell.unit && !cell.building && !cell.ash;
  }
  // 마법/건물 액티브로 필드 카드가 되는 나무는 덱을 거치지 않고 즉시 인스턴스화한다.
  spawnEffectTree(r, c, sourceCard = null, opts = {}) {
    const p = this.currentPlayer();
    if (!p || this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    if (!this.canPlaceEffectTree(r, c)) return [false, "나무를 소환할 수 없는 칸입니다."];
    const kind = opts.tree || "plain_tree";
    const template = (kind === "plain_tree" || kind === "return_tree")
      ? PLAIN_TREE_TEMPLATE : null;
    if (!template) return [false, "소환할 나무 정의가 없습니다."];

    const tree = makeInstance(template, opts.owner ?? p.number);
    tree.summoned = true;
    tree.turn_entered = this.turnNumber;
    tree.meta.summoned_by = sourceCard?.name || null;
    Effects.initializeTree(this, tree, this.turnNumber);
    Effects.resetRuntimeForTurn(tree);
    const [ok, msg] = this.board.place(tree, r, c);
    if (!ok) return [false, msg];

    Effects.syncFieldBuffs(this);
    Effects.applyPermanentGrants(this, tree);
    Effects.syncTreeGuardians(this);
    this.applySummonEffects(tree);
    this.emitEvent("CARD_SUMMONED", {
      source: tree, player: p.number,
      data: { r, c, by: sourceCard?.id ?? null, from_effect: true },
    });
    this.emitEvent("TREE_GROWN", {
      source: tree, target: tree, player: p.number, data: { stage: 1, previous: 0 },
    });
    Effects.applyMutationAuras(this);
    Effects.applyHeroBuildingExtraActionBonuses(this);
    return [true, tree];
  }
  treeSummonTargets(card) {
    if (!card || card.category !== Category.BUILDING || !isTreeCard(card)) return [];
    const cfg = getTreeConfig(card);
    const allowCoexist = Boolean(card.meta?.allow_coexist_summon || cfg?.allow_coexist);
    const out = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = this.board.cell(r, c);
        if (!allowCoexist && (cell.unit || cell.building)) continue;
        const [ok] = Rules.canPlace(this.board, card, r, c, this.currentPlayer().number, true);
        if (ok) out.push([r, c]);
      }
    }
    return out;
  }

  summonFromHand(handIndex, r, c) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const card = p.hand[handIndex];
    if (!card || card.category !== Category.BUILDING || !isTreeCard(card)) {
      return [false, "손패의 나무 카드만 소환할 수 있습니다."];
    }
    const valid = this.treeSummonTargets(card).some(([rr, cc]) => rr === r && cc === c);
    if (!valid) return [false, "소환할 수 없는 칸입니다. 빈 칸을 지정하세요."];

    const before = deepClone(card);
    const originalName = card.name;
    card.owner = p.number;
    Effects.initializeTree(this, card, this.turnNumber);
    card.summoned = true;
    card.turn_entered = this.turnNumber;
    card.meta.summoned_from_hand = true;
    Effects.resetRuntimeForTurn(card);
    const [ok, msg] = this.board.place(card, r, c);
    if (!ok) {
      for (const key of Object.keys(card)) delete card[key];
      Object.assign(card, before);
      return [false, msg];
    }

    p.hand.splice(handIndex, 1);
    this.flushUsed(card);
    Effects.syncFieldBuffs(this);
    Effects.applyPermanentGrants(this, card);
    Effects.syncTreeGuardians(this);
    this.applySummonEffects(card);
    this.emitEvent("CARD_SUMMONED", {
      source: card, player: p.number,
      data: { r, c, by: card.id, from_hand: true, magic_name: originalName },
    });
    const stage = Number(card.meta.tree_stage || 1);
    this.log(`나무 소환: ${card.name} (ATK ${card.atk}/HP ${card.hp})`);
    this.emitEvent("TREE_GROWN", {
      source: card, target: card, player: p.number, data: { stage, previous: 0 },
    });
    Effects.applyMutationAuras(this);
    Effects.applyHeroBuildingExtraActionBonuses(this);
    return [true, `소환: ${originalName} -> (${r + 1},${c + 1})`];
  }
  corpseFeastTargets(actorId) {
    const p = this.currentPlayer();
    const actor = this.board.find(actorId)?.card;
    if (!actor || actor.owner !== p.number || !hasCorpseFeast(actor) || !canUseActiveEffect(actor)) return [];
    const out = [];
    for (const pl of this.players) {
      for (const card of (pl?.graveyard || [])) {
        if (isMeat(card) && !out.some((x) => x.id === card.id)) out.push(card);
      }
    }
    return out;
  }
  activeCorpseFeast(actorId, meatId) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const actor = this.board.find(actorId)?.card;
    if (!actor || actor.owner !== p.number || !hasCorpseFeast(actor)) {
      return [false, "시체 포식 효과가 없는 아군 카드입니다."];
    }
    if (!canUseActiveEffect(actor)) return [false, "이 카드는 이번 턴에 이미 액티브 효과를 사용했습니다."];
    const meat = this.corpseFeastTargets(actorId).find((card) => card.id === meatId);
    if (!meat) return [false, "지정할 수 있는 고기가 묘지에 없습니다."];
    const atkGain = Math.max(0, innateStat(meat, "atk"));
    const hpGain = Math.max(0, innateStat(meat, "hp"));
    markActiveUsed(actor);
    if (atkGain > 0) {
      Effects.grantTimedBuff(actor, "atk", atkGain, "this_turn", this.turnNumber);
    }
    const healed = hpGain > 0 ? Effects.healHp(actor, hpGain) : 0;
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source: actor, target: meat, player: p.number,
      data: { id: "corpse_feast", atk_gain: atkGain, hp_healed: healed },
    });
    this.emitEvent("CORPSE_FEAST", {
      source: actor, target: meat, player: p.number,
      data: { atk_gain: atkGain, hp_healed: healed },
    });
    return [true, `시체 포식: ${meat.name}의 고유 ATK+${atkGain} 임시 획득(턴 종료까지), HP+${healed} 회복`];
  }
  reconstructableCards(workerId) {
    const p = this.currentPlayer();
    const worker = this.board.find(workerId)?.card;
    if (!worker || worker.owner !== p.number || worker.category !== Category.UNIT ||
        !canUseReconstruct(worker)) return [];
    return (p.graveyard || []).filter((card) =>
      card.category === Category.BUILDING && card.owner === p.number);
  }

  reconstructTargets(workerId, blueprintId) {
    const worker = this.board.find(workerId)?.card;
    if (!worker || !canUseReconstruct(worker)) return [];
    const blueprint = this.reconstructableCards(workerId).find((card) => card.id === blueprintId);
    if (!blueprint) return [];
    const spec = worker.meta.reconstruct || {};
    if ((spec.location || "self") !== "self") return [];
    const pos = this.board.find(workerId);
    if (!pos) return [];
    const cell = this.board.cell(pos.r, pos.c);
    if (cell.building || cell.unit?.id !== worker.id) return [];
    if (hasNoCoexist(worker) || cellForbidsBuilding(cell)) return [];
    if (!canCoexist(blueprint, worker)) return [];
    return [[pos.r, pos.c]];
  }

  reconstructFromGraveyard(workerId, blueprintId) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const worker = this.board.find(workerId)?.card;
    if (!worker || worker.owner !== p.number || worker.category !== Category.UNIT ||
        !worker.meta?.reconstruct) {
      return [false, "재건설 효과가 없는 아군 유닛입니다."];
    }
    if (!canUseReconstruct(worker)) {
      const limit = reconstructLimit(worker);
      return [false, `이 카드의 재건설 사용 횟수(${limit})를 모두 사용했습니다.`];
    }
    const blueprint = this.reconstructableCards(workerId).find((card) => card.id === blueprintId);
    if (!blueprint) return [false, "묘지에 재건설 가능한 아군 건물이 없습니다."];
    const pos = this.board.find(workerId);
    if (!pos || !this.reconstructTargets(workerId, blueprintId).some(([rr, cc]) => rr === pos.r && cc === pos.c)) {
      return [false, "이 카드가 지정한 위치에 재건설할 수 없습니다."];
    }
    const cost = "extra_action";
    if (!canPayActiveCost(worker, cost)) {
      return [false, `${worker.name}: 추가 행동력(이동기회+공격기회)이 없습니다.`];
    }

    const gy = p.graveyard || [];
    const idx = gy.findIndex((card) => card.id === blueprint.id);
    if (idx < 0) return [false, "묘지에서 카드를 찾을 수 없습니다."];
    gy.splice(idx, 1);
    blueprint.owner = worker.owner;
    blueprint.atk = innateStat(blueprint, "atk");
    blueprint.defense = innateStat(blueprint, "defense");
    blueprint.max_hp = innateStat(blueprint, "hp");
    blueprint.hp = blueprint.max_hp;
    blueprint.max_defense = blueprint.defense;
    blueprint.meta.special_summon = true;
    blueprint.meta.reconstructed = true;
    blueprint.meta.reconstructed_by = worker.id;
    blueprint.basic_actions = 0;
    blueprint.extra_actions = 0;
    blueprint.used_move_actions = 0;
    blueprint.used_attack_actions = 0;
    blueprint.move_chances = 0;
    blueprint.attack_chances = 0;
    Effects.clearFieldBuffsFromSource(this, blueprint, "reconstruct", null);
    blueprint.meta.granted_effects = [];
    blueprint.meta.field_effects = [];
    blueprint.meta.defensive_stances = [];
    blueprint.meta.effect_disabled = false;
    blueprint.meta.rejects_field_buffs = false;

    const [ok, msg] = this.board.place(blueprint, pos.r, pos.c);
    if (!ok) { gy.push(blueprint); return [false, msg]; }
    worker.meta.reconstruct_uses = reconstructUsedCount(worker) + 1;
    Effects.resetRuntimeForTurn(blueprint);
    Effects.spendActiveCost(worker, cost);
    markActiveUsed(worker);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source: worker, target: blueprint, player: p.number,
      data: { id: "reconstruct", cost },
    });
    this.emitEvent("SPECIAL_SUMMONED", {
      source: worker, target: blueprint, player: p.number,
      data: { r: pos.r, c: pos.c, reconstruct: true },
    });
    Effects.syncFieldBuffs(this);
    this.checkWin();
    return [true, `재건설: ${blueprint.name} -> (${pos.r + 1},${pos.c + 1})`];
  }

  applySummonEffects(card) {
    const specs = card.meta?.summon_effects;
    if (!specs) return;
    const list = Array.isArray(specs) ? specs : [specs];
    for (const spec of list) {
      if (!spec || !canMageAffect(card, card)) continue;
      if ((spec.kind === "keyword" || spec.effect === "grant_keyword") && spec.keyword) {
        if (!card.keywords.includes(spec.keyword)) card.keywords.push(spec.keyword);
        card.meta[spec.keyword] = true;
        this.log(`소환시 효과: ${card.name} <- ${spec.keyword}`);
      } else if (spec.kind === "stat" || spec.kind === "stat_self") {
        const effect = { stat: spec.stat, value: Number(spec.value || 0) };
        Effects.applyEffectDelta(card, effect, 1);
        this.log(`소환시 효과: ${card.name} ${effectLabel(effect)}`);
      }
    }
  }

  applySpecialSummonEffects(card) {
    const specs = card?.meta?.special_summon_effects;
    if (!specs) return;
    const list = Array.isArray(specs) ? specs : [specs];
    for (const spec of list) {
      if (!spec || !canMageAffect(card, card)) continue;
      if ((spec.kind === "keyword" || spec.effect === "grant_keyword") && spec.keyword) {
        if (!card.keywords.includes(spec.keyword)) card.keywords.push(spec.keyword);
        card.meta[spec.keyword] = true;
        this.log(`특수 소환시 효과: ${card.name} <- ${spec.keyword}`);
      } else if (spec.kind === "stat" || spec.kind === "stat_self") {
        const effect = { stat: spec.stat, value: Number(spec.value || 0) };
        Effects.applyEffectDelta(card, effect, 1);
        this.log(`특수 소환시 효과: ${card.name} ${effectLabel(effect)}`);
      }
    }
  }

  summon(handIndex, r, c) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const spellCard = p.hand[handIndex];
    if (!spellCard || spellCard.category !== Category.MAGIC || spellCard.meta?.magic_type !== "summon") {
      return [false, "소환 마법 카드가 아닙니다."];
    }
    const spec = spellCard.meta.summon_as;
    if (!spec || !spec.name) return [false, "소환시 변환 정보가 없는 마법입니다."];
    const valid = this.summonTargets(spellCard).some(([rr, cc]) => rr === r && cc === c);
    if (!valid) return [false, "소환할 수 없는 칸입니다. 빈 칸을 지정하세요."];

    const before = deepClone(spellCard);
    const originalName = spellCard.name;
    applySummonForm(spellCard, spec, p.number);
    const summoned = spellCard;
    if (isTreeCard(summoned)) Effects.initializeTree(this, summoned, this.turnNumber);
    summoned.summoned = true;
    summoned.turn_entered = this.turnNumber;
    Effects.resetRuntimeForTurn(summoned);
    const [ok, msg] = this.board.place(summoned, r, c);
    if (!ok) {
      for (const key of Object.keys(summoned)) delete summoned[key];
      Object.assign(summoned, before);
      return [false, msg];
    }

    p.hand.splice(handIndex, 1);
    // 소환 마법은 묘지로 가지 않는다. 카드 자신이 필드 카드가 된다.
    this.flushUsed(summoned);
    Effects.syncFieldBuffs(this);
    Effects.applyPermanentGrants(this, summoned);
    Effects.syncTreeGuardians(this);
    this.applySummonEffects(summoned);
    this.emitEvent("SPELL_USED", {
      source: summoned, target: summoned, player: p.number,
      data: { spell: "summon", magic_name: originalName, effect_kind: "active" },
    });
    this.emitEvent("CARD_SUMMONED", {
      source: summoned, player: p.number,
      data: { r, c, by: summoned.id, transformed: true, magic_name: originalName },
    });
    if (isTreeCard(summoned)) {
      this.log(`나무 소환: ${summoned.name} (ATK ${summoned.atk}/HP ${summoned.hp})`);
      this.emitEvent("TREE_GROWN", {
        source: summoned, target: summoned, player: p.number,
        data: { stage: 1, previous: 0 },
      });
    }
    Effects.applyMutationAuras(this);
    Effects.applyHeroBuildingExtraActionBonuses(this);
    return [true, `소환: ${originalName} -> ${summoned.name} (${r + 1},${c + 1})`];
  }

  useSpaceMagic(handIndex, r, c) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const spellCard = p.hand[handIndex];
    if (!spellCard || spellCard.category !== Category.MAGIC) return [false, "마법 카드가 아닙니다."];
    if (spellCard.meta?.space_target !== true) return [false, "공간 지정 효과가 없는 카드입니다."];
    if (!Rules.canSpaceTarget(this, spellCard, r, c, p.number)) {
      return [false, "유효한 공간 지정 대상(빈 칸)이 아닙니다."];
    }
    const effect = spellCard.meta?.space_effect;
    if (!effect || !effect.kind) return [false, "공간 지정 효과가 정의되지 않았습니다."];

    const logs = [`공간 지정 마법 사용: ${spellCard.name} -> (${r + 1},${c + 1})`];
    if (effect.kind === "heal_area") {
      const coords = healAreaCoords(this.board, r, c);
      if (!areaHasHealableAlly(this.board, coords, p.number)) {
        return [false, "지정한 공간 주변에 회복 가능한 아군이 없습니다."];
      }
      const value = Number(effect.value ?? spellCard.meta?.spell_value ?? 0);
      const healed = [], skipped = [];
      for (const cand of healCandidates(this, "heal_area", { r, c }, p.number)) {
        if (cand.hp >= cand.max_hp) { skipped.push(cand.name); continue; }
        const amount = Effects.healHp(cand, value);
        if (amount > 0) healed.push(`${cand.name}+${amount}`);
      }
      logs.push(`공간 치유: ${healed.join(", ") || "회복 없음"}`);
      if (skipped.length) logs.push(`최대 HP로 회복 불가(over heal 없음): ${skipped.join(", ")}`);
    } else if (effect.kind === "damage_area") {
      const value = Number(effect.value ?? spellCard.meta?.spell_value ?? 0);
      const side = effect.target_side || "enemy";
      const hits = [];
      for (const [rr, cc] of healAreaCoords(this.board, r, c)) {
        const cell = this.board.cell(rr, cc);
        for (const cand of [cell.unit, cell.building]) {
          if (!cand || !this.board.find(cand.id)) continue;
          if (side === "enemy" ? cand.owner === p.number : cand.owner !== p.number) continue;
          if (isInvincible(cand) || cand.meta?.immune_magic) continue;
          const dealt = Effects.damageHp(cand, value);
          if (dealt > 0) hits.push(`${cand.name}-${dealt}`);
          if (Effects.isDead(cand)) {
            Effects.moveCardToGrave(this, cand, "effect", spellCard);
            hits.push(`파괴:${cand.name}`);
          }
        }
      }
      logs.push(`공간 효과 피해: ${hits.join(", ") || "대상 없음"}`);
    } else if (effect.kind === "tree_row") {
      const rowTargets = Rules.spaceTargets(this, spellCard, p.number)
        .filter(([rr]) => rr === r);
      if (!rowTargets.length) return [false, "선택한 행에 사용할 수 없습니다. (적군 카드가 있거나 빈 칸이 없습니다.)"];
      const summoned = [];
      for (const [rr, cc] of rowTargets) {
        const [ok, msg] = this.spawnEffectTree(rr, cc, spellCard, { tree: effect.tree });
        if (!ok) return [false, msg];
        summoned.push(`${rr + 1},${cc + 1}`);
      }
      logs.push(`녹지화: ${r + 1}행 빈칸 ${summoned.length}곳에 나무(씨앗) 소환`);
    } else {
      return [false, `미구현 공간 지정 효과: ${effect.kind}`];
    }

    p.hand.splice(handIndex, 1);
    p.graveyard.push(spellCard);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source: spellCard, target: null, player: p.number,
      data: { id: "magic_space", effect_kind: "active" },
    });
    this.emitEvent("SPELL_USED", {
      source: spellCard, target: null, player: p.number,
      data: { space: [r, c], space_effect: effect.kind, effect_kind: "active" },
    });
    logs.push(`마법 카드 사용됨: ${spellCard.name} -> 묘지`);
    return [true, logs.join("\n")];
  }

  move(sr, sc, slot, r, c) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const src = this.board.cell(sr, sc);
    const card = src[slot];
    if (!card || card.owner !== p.number) return [false, "아군 카드가 아닙니다."];
    if (isSealed(card)) return [false, "봉인되어 이동할 수 없습니다."];
    if (isHeroSummonLocked(card)) return [false, "소환된 턴의 영웅은 이동할 수 없습니다."];
    if (card.category === Category.BUILDING && !hasBuildingAct(card)) return [false, "? ??? ???? ?? ??? ? ????."];
    if (slot === "unit" && isCoexistPair(src)) {
      if (src.coexist_mode === "boarding" || src.building.boarded_unit_id === src.unit.id) {
        return [false, "탑승 유닛은 개별 이동할 수 없습니다. 하차를 사용하세요."];
      }
      return [false, "공존 중 유닛은 개별 이동할 수 없습니다."];
    }
    const valid = Rules.moveTargets(this.board, sr, sc, p.number, slot).some(([rr, cc]) => rr === r && cc === c);
    if (!valid) return [false, "이동할 수 없는 칸입니다."];
    const dst = this.board.cell(r, c);
    const boardByMove = Boolean(dst.building &&
      (dst.building.meta?.coexist_mode === "boarding" || card.meta?.coexist_mode === "boarding"));
    if (boardByMove && !this.canBoardSwitch("boarded", p.number)) {
      return [false, "같은 턴에 탑승과 하차를 동시에 할 수 없습니다."];
    }
    if (slot === "building" && isCoexistPair(src)) {
      if (dst.unit || dst.building) return [false, "공존체는 빈 칸으로만 이동할 수 있습니다."];
      dst.building = src.building;
      dst.unit = src.unit;
      dst.coexist_mode = src.coexist_mode;
      src.building = null;
      src.unit = null;
      src.coexist_mode = null;
      Effects.spendMove(card);
      this.emitEvent("MOVED", { source: card, player: p.number, data: { from: [sr, sc], to: [r, c], coexist: true } });
      Effects.syncFieldBuffs(this);
      Effects.syncTreeGuardians(this);
      Effects.applyMutationAuras(this);
      Effects.applyHeroBuildingExtraActionBonuses(this);
      return [true, `이동: ${card.name} 공존체 (${sr + 1},${sc + 1})->(${r + 1},${c + 1})`];
    }
    src[slot] = null;
    dst[slot] = card;
    if (!src.unit && !src.building) src.coexist_mode = null;
    if (dst.unit && dst.building) {
      if (boardByMove) {
        dst.coexist_mode = "boarding";
        this.board.applyBoarding(dst.building, dst.unit);
        this.markBoardSwitch("boarded", p.number);
        this.emitEvent("BOARDED", { source: dst.unit, target: dst.building, player: p.number, data: { r, c, by_move: true } });
      } else {
        dst.coexist_mode = dst.coexist_mode || dst.building.meta?.coexist_mode || "housing";
      }
    }
    if (!boardByMove || isSpirit(card)) Effects.spendMove(card);
    this.emitEvent("MOVED", { source: card, player: p.number, data: { from: [sr, sc], to: [r, c] } });
    Effects.syncFieldBuffs(this);
    Effects.syncTreeGuardians(this);
    Effects.applyMutationAuras(this);
    Effects.applyHeroBuildingExtraActionBonuses(this);
    let msg = `이동: ${card.name} (${sr + 1},${sc + 1})->(${r + 1},${c + 1})`;
    if (card.category === Category.UNIT && canPromote(card)) {
      const [promoted, promMsg] = this.promoteUnit(card);
      if (promoted) msg += `\n${promMsg}`;
    }
    return [true, msg];
  }

  grabUnitTargets(grabberId) {
    const grabber = this.board.find(grabberId)?.card;
    if (!grabber || !hasGrab(grabber) || grabber.owner !== this.currentPlayer().number) return [];
    const pos = this.board.find(grabberId);
    const range = Math.max(1, Number(grabber.meta?.range || 1)) + 1;
    const out = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const unit = this.board.cell(r, c).unit;
        if (!unit || unit.owner === grabber.owner) continue;
        if (!canMageAffect(grabber, unit)) continue;
        const sameLine = (r === pos.r || c === pos.c);
        const dist = Math.abs(r - pos.r) + Math.abs(c - pos.c);
        if (sameLine && dist > 0 && dist <= range) out.push({ r, c, id: unit.id });
      }
    }
    return out;
  }

  grabTargets(grabberId, enemyId) {
    const grabber = this.board.find(grabberId)?.card;
    if (!grabber || !hasGrab(grabber) || Number(grabber.move_chances || 0) <= 0) return [];
    if (!this.grabUnitTargets(grabberId).some((t) => t.id === enemyId)) return [];
    const pos = this.board.find(grabberId);
    const range = Math.max(1, Number(grabber.meta?.range || 1)) + 1;
    const out = [];
    for (const [dr, dc] of DIR_ORTHO) {
      for (let d = 1; d <= range; d++) {
        const r = pos.r + dr * d, c = pos.c + dc * d;
        if (!this.board.inBounds(r, c)) break;
        const cell = this.board.cell(r, c);
        if (!cell.unit && !cell.building) out.push([r, c]); // 잿더미 칸도 가능
      }
    }
    return out;
  }

  grab(grabberId, enemyId, r, c) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const grabber = this.board.find(grabberId)?.card;
    const enemy = this.board.find(enemyId)?.card;
    if (!grabber || grabber.owner !== p.number || !hasGrab(grabber)) {
      return [false, "그랩할 수 있는 아군 유닛이 아닙니다."];
    }
    if (!enemy || enemy.category !== Category.UNIT || enemy.owner === p.number) {
      return [false, "적 유닛만 그랩할 수 있습니다."];
    }
    if (Number(grabber.move_chances || 0) <= 0) return [false, "이동기회가 없습니다."];
    if (!this.grabTargets(grabberId, enemyId).some(([rr, cc]) => rr === r && cc === c)) {
      return [false, "그랩할 수 없는 빈 칸입니다."];
    }
    const from = this.board.find(enemyId);
    this.board.remove(enemyId);
    const dst = this.board.cell(r, c);
    if (dst.building) {
      if (!canCoexist(dst.building, enemy)) {
        dst.building = null;
      }
    }
    dst.unit = enemy;
    if (dst.building) dst.coexist_mode = dst.coexist_mode || dst.building.meta?.coexist_mode || "housing";
    Effects.spendActiveCost(grabber, "move");
    markActiveUsed(grabber);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source: grabber, target: enemy, player: p.number, data: { id: "grab" },
    });
    this.emitEvent("GRAB", {
      source: grabber, target: enemy, player: p.number,
      data: { from: [from.r, from.c], to: [r, c] },
    });
    this.checkWin();
    return [true, `그랩: ${enemy.name} -> (${r + 1},${c + 1})`];
  }

  promoteUnit(unit) {
    if (!unit || unit.category !== Category.UNIT || unit.meta?.hero || unit.owner === null) {
      return [false, "프로모션할 수 없는 유닛입니다."];
    }
    const owner = unit.owner;
    if (hasFieldHero(owner)) {
      return [false, "이미 필드에 영웅이 있어 프로모션할 수 없습니다."];
    }
    const template = HERO_BY_RACE[unit.race];
    if (!template) return [false, "해당 종족의 영웅이 없습니다."];
    const pos = this.board.find(unit.id);
    if (!pos) return [false, "유닛을 찾을 수 없습니다."];

    markActiveUsed(unit);
    Effects.clearFieldBuffsFromSource(this, unit, "used", null);
    Effects.clearProtectionFromSource(this, unit);
    this.board.remove(unit.id);
    this.players[owner - 1].graveyard.push(unit);
    this.emitEvent("CARD_USED", {
      source: unit, target: unit, player: owner,
      data: { cause: "promotion" },
    });

    const hero = makeInstance(template, owner);
    hero.meta.special_summon = true;
    hero.meta.promoted_from = unit.name;
    hero.meta.hero_action_locked = true;
    hero.meta.hero_action_unlock_turn = game.turnNumber + 2;
    const ok = this.board.place(hero, pos.r, pos.c);
    if (!ok) return [false, "영웅을 소환할 수 없습니다."];
    Effects.resetRuntimeForTurn(hero);
    this.emitEvent("SPECIAL_SUMMONED", {
      source: unit, target: hero, player: owner,
      data: { r: pos.r, c: pos.c, promotion: true },
    });
    this.log(`프로모션: ${unit.name} 사용됨 -> ${hero.name} 특수 소환 (소환시 효과 없음)`);
    Effects.applyMutationAuras(this);
    Effects.applyHeroBuildingExtraActionBonuses(this);
    return [true, `프로모션: ${hero.name}`];
  }

  mutateUnit(unit, resultTemplate, options = {}) {
    if (!unit || !resultTemplate || unit.owner === null) return [false, "변이할 수 없는 카드입니다."];
    const pos = this.board.find(unit.id);
    if (!pos) return [false, "변이할 카드를 찾을 수 없습니다."];
    if (this.board.cell(pos.r, pos.c).unit) return [false, "다른 유닛이 있는 칸은 변이할 수 없습니다."];

    const owner = unit.owner;
    const sourceName = unit.name;
    Effects.clearFieldBuffsFromSource(this, unit, "used", null);
    Effects.clearProtectionFromSource(this, unit);
    this.board.remove(unit.id);
    this.players[owner - 1].graveyard.push(unit);
    this.emitEvent("CARD_USED", {
      source: unit, target: unit, player: owner,
      data: { cause: "mutation", name: sourceName },
    });

    const mutated = makeInstance(resultTemplate, owner);
    mutated.meta.special_summon = true;
    mutated.meta.mutated = true;
    mutated.meta.mutated_from = sourceName;
    const ok = this.board.place(mutated, pos.r, pos.c);
    if (!ok) return [false, "변이된 유닛을 소환할 수 없습니다."];
    Effects.resetRuntimeForTurn(mutated);
    this.emitEvent("MUTATED", {
      source: unit, target: mutated, player: owner,
      data: { r: pos.r, c: pos.c, from: sourceName, to: mutated.name },
    });
    this.emitEvent("SPECIAL_SUMMONED", {
      source: unit, target: mutated, player: owner,
      data: { r: pos.r, c: pos.c, mutation: true, from: sourceName },
    });
    this.log(`변이: ${sourceName} 사용됨 -> ${mutated.name} 특수 소환`);
    return [true, `변이: ${mutated.name}`, mutated];
  }

  unboard(r, c, toR, toC) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const src = this.board.cell(r, c);
    if (!src.unit || !src.building) return [false, "공존 중인 유닛이 없습니다."];
    if (src.unit.owner !== p.number && src.building.owner !== p.number) return [false, "아군 공존체가 아닙니다."];
    if (!this.canBoardSwitch("unboarded", p.number)) return [false, "같은 턴에 탑승과 하차를 동시에 할 수 없습니다."];
    const building = src.building;
    const [ok, msg, unit] = this.board.unboard(r, c, toR, toC);
    if (!ok) return [false, msg];
    this.markBoardSwitch("unboarded", p.number);
    this.emitEvent("UNBOARDED", { source: unit, target: building, player: p.number, data: { from: [r, c], to: [toR, toC] } });
    Effects.syncFieldBuffs(this);
    Effects.syncTreeGuardians(this);
    Effects.applyMutationAuras(this);
    Effects.applyHeroBuildingExtraActionBonuses(this);
    return [true, `하차: ${unit.name} (${r + 1},${c + 1})->(${toR + 1},${toC + 1})`];
  }

  applyDamageToTarget(attacker, target, spend = true) {
    const logs = [];
    const mageAttack = isMage(attacker);
    let protector = Effects.getActiveProtector(this, target);
    if (mageAttack && protector && hasMagicResist(protector)) protector = null;
    const damaged = protector || target;
    if (protector) logs.push(`보호 발동: ${target.name} 대신 ${protector.name}가 피해를 받는다.`);
    const beforeHp = damaged.hp;
    const beforeDef = damaged.defense;
    const demo = demolitionValue(attacker);
    const demolitionApplies = demo > 0 &&
      (damaged.category === Category.BUILDING || hasActiveRampage(this));
    const attackBoost = Math.max(0, Number(attacker?.meta?.pending_attack_boost || 0));
    const amount = Math.max(0, Number(attacker.atk) || 0) +
      (demolitionApplies ? demo : 0) + attackBoost;
    const res = mageAttack
      ? { defense_damage: 0, hp_damage: Effects.damageHp(damaged, amount), absorbed_by_defense: 0, stance_damage: 0 }
      : Effects.damageCombat(damaged, amount);
    if (demolitionApplies) logs.push(`철거 +${demo}: ${damaged.name}에게 추가 피해`);
    if (attackBoost > 0) logs.push(`굴착 임시 공격력 +${attackBoost}: ${attacker.name}의 다음 공격 강화`);
    if (amount <= 0) {
      logs.push(`${mageAttack ? "마법 효과" : "전투"} 피해 없음: ${attacker.name} ATK 0`);
    } else if (mageAttack) {
      logs.push(`마법 효과 피해: ${damaged.name} HP ${beforeHp}->${Math.max(0, damaged.hp)} (DEF 무시)`);
    } else if (immuneCombatDamage(damaged)) {
      logs.push(`전투 피해 무효: ${damaged.name}은 전투 피해를 받지 않음`);
    } else {
      const parts = [];
      if (res.defense_damage > 0) parts.push(`DEF ${beforeDef}->${damaged.defense}`);
      if (res.hp_damage > 0 || res.defense_damage === 0) parts.push(`HP ${beforeHp}->${Math.max(0, damaged.hp)}`);
      logs.push(`전투 피해: ${damaged.name} ${parts.join(" , ")} (DEF -${res.defense_damage}, HP -${res.hp_damage})`);
    }
    // 갈고리 도살자 패시브(흡혈): 아군 유닛이 적에게 준 피해만큼 회복한다.
    if (!mageAttack && attacker && attacker.category === Category.UNIT && attacker.owner !== null &&
        damaged.owner !== attacker.owner && this.board.find(attacker.id) &&
        !this.hook_damage_active &&
        heroFieldMeta(this, attacker.owner, "hero_lifesteal")) {
      const dealt = Number(res.defense_damage || 0) + Number(res.hp_damage || 0);
      if (dealt > 0) {
        const before = Number(attacker.hp) || 0;
        attacker.hp = Math.min(Number(attacker.max_hp) || before + dealt, before + dealt);
        logs.push(`흡혈: ${attacker.name} HP ${before}->${attacker.hp}`);
      }
    }
    if (spend) {
      Effects.spendAttack(attacker);
      if (attackBoost > 0) delete attacker.meta.pending_attack_boost;
    }
    this.emitEvent("ATTACK_DECLARED", { source: attacker, target, player: attacker.owner });
    this.emitEvent("DAMAGE_DEALT", {
      source: attacker, target: damaged, player: attacker.owner,
      data: { ...res, kind: mageAttack ? "mage_magic" : "combat", redirected_from: protector ? target.id : null },
    });
    const deathCause = mageAttack ? "effect" : "combat";
    if (Effects.isDead(damaged) && this.board.find(damaged.id)) {
      Effects.moveCardToGrave(this, damaged, deathCause, attacker);
      logs.push(mageAttack ? `마법효과로 파괴: ${damaged.name}` : `처치: ${damaged.name}`);
      if (protector) logs.push(`보호 대상 ${target.name}는 피해를 받지 않았다.`);
    }
    if (Effects.isDead(attacker) && this.board.find(attacker.id)) {
      Effects.moveCardToGrave(this, attacker, "effect", damaged);
      logs.push(`파괴: ${attacker.name}`);
    }
    return logs;
  }

  activeHeal(sr, sc, slot, r, c, targetId = null) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const srcCell = this.board.cell(sr, sc);
    let actor = srcCell[slot];
    if (actor?.category === Category.UNIT && srcCell.building && srcCell.building.boarded_unit_id === actor.id) actor = srcCell.building;
    if (!actor || actor.owner !== p.number || !actor.meta?.heal_on_attack) return [false, "치유 효과가 없는 아군 카드입니다."];
    if (!canUseActiveEffect(actor)) return [false, "이 카드는 이번 턴에 이미 액티브 효과를 사용했습니다."];
    const activeSpec = activeEffectSpecs(actor).find((s) => s.id === "heal");
    if (!activeSpec) return [false, "사용할 수 있는 치유 효과가 없습니다."];
    if (!canPayActiveCost(actor, activeSpec.cost)) return [false, "액티브 효과 소모값을 지불할 수 없습니다."];
    if (!Rules.activeSupportTargets(this.board, sr, sc, p.number, "heal").some(([rr, cc]) => rr === r && cc === c)) {
      return [false, "치유할 수 없는 칸입니다."];
    }
    const dstCell = this.board.cell(r, c);
    const spec = actor.meta.heal_on_attack || {};
    const allowedKinds = (actor.behavior === BehaviorType.HEALER || isMage(actor))
      ? (spec.target_kinds || ["unit", "building"])
      : ["unit"];
    const candidates = [dstCell.unit, dstCell.building].filter((t) =>
      t && t.owner === p.number && t.id !== actor.id && allowedKinds.includes(t.category) &&
      canMageAffect(actor, t) && isHealable(t));
    const target = (targetId !== null ? candidates.find((t) => t.id === targetId) : null) || candidates[0];
    if (!target) return [false, "이미 최대 HP인 카드는 치유할 수 없습니다."];
    const amount = Number(actor.meta.heal_on_attack.value ?? actor.meta.heal_on_attack.amount ?? 2);
    if (activeSpec.cost !== "none") Effects.spendActiveCost(actor, activeSpec.cost);
    markActiveUsed(actor);
    const healed = Effects.healHp(target, amount);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source: actor, target, player: p.number, data: { id: "heal", amount: healed },
    });
    this.emitEvent("HEAL_FROM_ATTACK", {
      source: actor, target, player: p.number, data: { amount: healed },
    });
    return [true, `치유: ${target.name} HP+${healed} (현재 ${target.hp}/${target.max_hp})`];
  }

  activeRepair(sr, sc, slot, r, c) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const srcCell = this.board.cell(sr, sc);
    let actor = srcCell[slot];
    if (actor?.category === Category.UNIT && srcCell.building && srcCell.building.boarded_unit_id === actor.id) actor = srcCell.building;
    if (!actor || actor.owner !== p.number || !actor.meta?.repair_on_attack) return [false, "정비 효과가 없는 아군 카드입니다."];
    if (!canUseActiveEffect(actor)) return [false, "이 카드는 이번 턴에 이미 액티브 효과를 사용했습니다."];
    const activeSpec = activeEffectSpecs(actor).find((s) => s.id === "repair");
    if (!activeSpec) return [false, "사용할 수 있는 정비 효과가 없습니다."];
    if (!canPayActiveCost(actor, activeSpec.cost)) return [false, "액티브 효과 소모값을 지불할 수 없습니다."];
    if (!Rules.activeSupportTargets(this.board, sr, sc, p.number, "repair").some(([rr, cc]) => rr === r && cc === c)) {
      return [false, "정비할 수 없는 칸입니다."];
    }
    const building = this.board.cell(r, c).building;
    if (!building || building.owner !== p.number || !canMageAffect(actor, building)) {
      return [false, "아군 건물만 정비할 수 있습니다."];
    }
    const amount = Number(actor.meta.repair_on_attack.value ?? actor.meta.repair_on_attack.amount ?? 3);
    if (activeSpec.cost !== "none") Effects.spendActiveCost(actor, activeSpec.cost);
    markActiveUsed(actor);
    const healed = Effects.healHp(building, amount);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source: actor, target: building, player: p.number, data: { id: "repair", amount: healed },
    });
    this.emitEvent("HEAL_FROM_ATTACK", {
      source: actor, target: building, player: p.number, data: { amount: healed },
    });
    return [true, `정비: ${building.name} HP+${healed} (현재 ${building.hp}/${building.max_hp})`];
  }

  activeSnipe(sr, sc, r, c, targetId = null) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const srcCell = this.board.cell(sr, sc);
    const actor = srcCell.unit;
    if (!actor || actor.owner !== p.number || !actor.meta?.active_snipe) {
      return [false, "액티브 저격 효과가 없는 아군 카드입니다."];
    }
    if (!canUseActiveEffect(actor)) return [false, "이 카드는 이번 턴에 이미 액티브 효과를 사용했습니다."];
    const activeSpec = activeEffectSpecs(actor).find((s) => s.id === "active_snipe");
    if (!activeSpec) return [false, "사용할 수 있는 저격 효과가 없습니다."];
    if (!canPayActiveCost(actor, activeSpec.cost)) return [false, "공격기회가 없습니다."];
    const pos = this.board.find(actor.id);
    if (!pos) return [false, "카드를 찾을 수 없습니다."];
    const dr = Math.abs(r - pos.r), dc = Math.abs(c - pos.c);
    const range = Math.max(1, Number(actor.meta.active_snipe.range || 3));
    if ((dr === 0 && dc === 0) || Math.max(dr, dc) > range || !(dr === 0 || dc === 0 || dr === dc)) {
      return [false, "저격 사거리 밖입니다."];
    }
    if (!Rules.activeSnipeTargets(this.board, sr, sc, p.number).some(([rr, cc]) => rr === r && cc === c)) {
      return [false, "저격할 수 없는 칸입니다."];
    }
    const dst = this.board.cell(r, c);
    let candidates = [dst.unit, dst.building].filter((t) =>
      t && t.owner !== p.number && canActiveSnipeTarget(actor, t));
    if (candidates.length === 0) return [false, "저격 대상이 없습니다."];
    let target = null;
    if (targetId !== null) target = candidates.find((t) => t.id === targetId) || null;
    if (!target) {
      if (candidates.length > 1) return [false, "저격 대상 선택 필요"];
      target = candidates[0];
    }
    if (activeSpec.cost !== "none") Effects.spendActiveCost(actor, activeSpec.cost);
    markActiveUsed(actor);
    Effects.clearLimitedStealth(this, actor);
    const value = Number(actor.meta.active_snipe.value ?? actor.meta.active_snipe.amount ?? actor.atk);
    const dealt = Effects.damageHp(target, value);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source: actor, target, player: p.number,
      data: { id: "active_snipe", amount: dealt },
    });
    this.emitEvent("DAMAGE_DEALT", {
      source: actor, target, player: p.number,
      data: { amount: dealt, kind: "active_snipe" },
    });
    const logs = [`액티브 저격: ${actor.name} -> ${target.name} 효과 피해 ${dealt} (DEF 무시)`];
    if (Effects.isDead(target) && this.board.find(target.id)) {
      Effects.moveCardToGrave(this, target, "effect", actor);
      logs.push(`처치: ${target.name}`);
    }
    return [true, logs.join("\n")];
  }

  useControl(sr, sc) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const cell = this.board.cell(sr, sc);
    const unit = cell.unit;
    const building = cell.building;
    if (!unit || unit.category !== Category.UNIT || unit.owner !== p.number) {
      return [false, "아군 탑승자를 선택하세요."];
    }
    if (!building || building.building_type !== BuildingType.MOBILE_FORTRESS ||
        building.boarded_unit_id !== unit.id) {
      return [false, "탑승 중인 아군 기동요새가 없습니다."];
    }
    const control = unit.meta?.control;
    if (!control || !["extra_action", "heal"].includes(control.id)) {
      return [false, "조종 효과가 없습니다."];
    }
    if (unit.meta.control_used_turn === this.turnNumber) {
      return [false, "조종은 아군 턴당 한 번만 발동할 수 있습니다."];
    }
    if (Number(building.move_chances || 0) <= 0 || Number(building.attack_chances || 0) <= 0) {
      return [false, "기동요새가 이동기회와 공격기회를 모두 가져야 조종할 수 있습니다."];
    }
    unit.meta.control_used_turn = this.turnNumber;
    markActiveUsed(unit);
    const value = Math.max(0, Number(control.value) || 0);
    let msg = "";
    if (control.id === "extra_action") {
      if (!Effects.grantExtraAction(building, value, { targeted: true })) return [false, "발동 할 수 없음."];
      msg = `조종: ${unit.name} -> ${building.name} 추가 행동력(이동기회+공격기회)+${value}`;
    } else {
      const healed = Effects.healHp(building, value);
      msg = `조종: ${unit.name} -> ${building.name} HP+${healed} (현재 ${building.hp}/${building.max_hp})`;
      this.emitEvent("HEAL_FROM_ATTACK", {
        source: unit, target: building, player: p.number, data: { amount: healed },
      });
    }
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source: unit, target: building, player: p.number, data: { id: "control", control: control.id },
    });
    return [true, msg];
  }
  templeSource(sr, sc, specId) {
    const source = this.board.cell(sr, sc)?.building;
    const p = this.currentPlayer();
    if (!source || !p || source.owner !== p.number) return null;
    if (!source.meta?.[specId] || !canUseActiveEffect(source)) return null;
    if (!canPayActiveCost(source, activeCostOf(source.meta[specId]))) return null;
    return source;
  }
  activeTempleGrowTree(sr, sc, targetId) {
    const p = this.currentPlayer();
    if (!p || this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const source = this.templeSource(sr, sc, "temple_growth");
    if (!source) return [false, "태양 사원의 액티브 효과를 사용할 수 없습니다."];
    const target = this.board.find(targetId)?.card;
    if (!target || !isTreeCard(target) || !isAlly(target, p.number, p.race)) {
      return [false, "아군 나무를 지정하세요."];
    }
    if (Number(target.meta?.tree_stage || 0) >= 3) return [false, "이미 고목 상태인 나무입니다."];
    if (!Effects.applyTreeStage(this, target, 3, {})) return [false, "나무를 성장시킬 수 없습니다."];
    Effects.spendActiveCost(source, "none");
    markActiveUsed(source);
    Effects.syncFieldBuffs(this);
    Effects.syncTreeGuardians(this);
    Effects.applyMutationAuras(this);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source, target, player: p.number, data: { id: "temple_growth", stage: 3 },
    });
    return [true, `태양 사원: ${target.name}을(를) 고목 상태로 성장시켰다.`];
  }
  activeTempleSummonTree(sr, sc, r, c) {
    const p = this.currentPlayer();
    if (!p || this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const source = this.templeSource(sr, sc, "temple_summon");
    if (!source) return [false, "숲의 사원의 액티브 효과를 사용할 수 없습니다."];
    const [ok, spawned] = this.spawnEffectTree(r, c, source, { tree: source.meta.temple_summon.tree });
    if (!ok) return [false, spawned];
    Effects.spendActiveCost(source, "none");
    markActiveUsed(source);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source, target: spawned, player: p.number, data: { id: "temple_summon", r, c },
    });
    return [true, `숲의 사원: (${r + 1},${c + 1})에 나무(씨앗)를 소환했다.`];
  }
  activeTempleGrantExtraAction(sr, sc, targetId) {
    const p = this.currentPlayer();
    if (!p || this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const source = this.templeSource(sr, sc, "temple_extra_action");
    if (!source) return [false, "바람 사원의 액티브 효과를 사용할 수 없습니다."];
    const target = this.board.find(targetId)?.card;
    if (!target || target.category !== Category.UNIT || !isAlly(target, p.number, p.race, ["unit"])) {
      return [false, "아군 유닛을 지정하세요."];
    }
    const value = Math.max(0, Number(source.meta.temple_extra_action.value) || 0);
    if (!Effects.grantExtraAction(target, value, { targeted: true })) return [false, "발동 할 수 없음."];
    Effects.spendActiveCost(source, "none");
    markActiveUsed(source);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source, target, player: p.number, data: { id: "temple_extra_action", value },
    });
    return [true, `바람 사원: ${target.name}에게 추가 행동력(이동기회+공격기회)+${value}을 부여했다.`];
  }
  // ─────────── 영웅 재설계 액티브 ───────────
  // 갈고리 처형 대상: 같은 행/열 + 사이 장애물 없음 + 공격력으로 처치 가능
  hookExecuteTargets(sr, sc) {
    const actor = this.board.cell(sr, sc).unit;
    const out = [];
    if (!actor || !actor.meta?.hook_execute) return out;
    const atk = Number(actor.atk) || 0;
    for (const [dr, dc] of DIR_ORTHO) {
      for (let dist = 1; dist < Math.max(ROWS, COLS); dist++) {
        const r = sr + dr * dist, c = sc + dc * dist;
        if (!this.board.inBounds(r, c)) break;
        const cell = this.board.cell(r, c);
        if (!cell.unit && !cell.building) continue;
        // 첫 번째 카드가 대상(뒤는 장애물에 가려짐)
        const enemy = [cell.unit, cell.building].find((x) => x && x.owner !== actor.owner);
        if (enemy) {
          const hp = Number(enemy.hp) || 0;
          const def = Number(enemy.defense) || 0;
          if (atk >= hp + def) out.push({ id: enemy.id, r, c, card: enemy });
        }
        break;
      }
    }
    return out;
  }

  activeHookExecute(sr, sc, targetId = null) {
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const actor = this.board.cell(sr, sc).unit;
    if (!actor || !actor.meta?.hook_execute) return [false, "갈고리 처형을 사용할 수 없습니다."];
    if (actor.owner !== this.currentPlayer()?.number || boardingBuildingForUnit(actor)) return [false, "행동 가능한 아군 영웅이 아닙니다."];
    if (isSealed(actor)) return [false, "봉인되어 사용할 수 없습니다."];
    if (!canUseActiveEffect(actor)) return [false, "갈고리 처형은 아군의 턴당 1회만 발동할 수 있습니다."];
    const targets = this.hookExecuteTargets(sr, sc);
    const target = targets.find((t) => !targetId || t.id === targetId);
    if (!target) return [false, "갈고리 처형 조건(같은 행/열, 장애물 없음, 처치 가능)을 만족하지 않습니다."];
    markActiveUsed(actor);
    const logs = [`갈고리 처형: ${actor.name} -> ${target.card.name}`];
    this.hook_damage_active = true; // 처형 피해로는 흡혈이 발동하지 않는다.
    try {
      logs.push(...this.applyDamageToTarget(actor, target.card, false));
    } finally {
      this.hook_damage_active = false;
    }
    this.emitEvent("ACTIVE_EFFECT_USED", { source: actor, target: target.card, player: actor.owner, data: { id: "hook_execute" } });
    return [true, logs.join("\n")];
  }

  // 폭주 요새 융합 대상: 미탑승 아군 기동요새
  fortressFuseTargets(heroId) {
    const heroPos = this.board.find(heroId);
    if (!heroPos || !heroPos.card.meta?.fortress_fuse) return [];
    const out = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const b = this.board.cell(r, c).building;
        if (b && b.owner === heroPos.card.owner &&
            b.building_type === BuildingType.MOBILE_FORTRESS && !isBoardedFortress(b)) {
          out.push({ id: b.id, r, c, card: b });
        }
      }
    }
    return out;
  }

  activeFortressFuse(heroId, fortressId = null) {
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const heroPos = this.board.find(heroId);
    if (!heroPos) return [false, "폭주 전차를 찾을 수 없습니다."];
    const hero = heroPos.card;
    if (!hero.meta?.fortress_fuse || hero.owner !== this.currentPlayer()?.number ||
        !canUseActiveEffect(hero) || boardingBuildingForUnit(hero)) return [false, "폭주 요새 융합을 사용할 수 없습니다."];
    const p = this.players[hero.owner - 1];
    if (p.fortress_fuse_used) return [false, "폭주 요새 융합은 게임당 1회입니다."];
    const candidates = this.fortressFuseTargets(heroId);
    const fPos = candidates.find((t) => !fortressId || t.id === fortressId);
    if (!fPos) return [false, "미탑승 아군 기동요새가 없습니다."];
    const fortress = fPos.card;
    const sums = {
      atk: (Number(hero.atk) || 0) + (Number(fortress.atk) || 0),
      hp: (Number(hero.hp) || 0) + (Number(fortress.hp) || 0),
      def: (Number(hero.defense) || 0) + (Number(fortress.defense) || 0),
    };
    const owner = hero.owner;
    const pos = fPos;
    Effects.moveCardToGrave(this, hero, "effect", fortress);
    Effects.moveCardToGrave(this, fortress, "effect", hero);
    p.fortress_fuse_used = true;
    const fused = makeInstance(FORTRESS_FUSE_TEMPLATE, owner);
    fused.atk = sums.atk;
    fused.hp = sums.hp; fused.max_hp = sums.hp;
    fused.defense = sums.def; fused.max_defense = sums.def;
    const [ok] = this.board.place(fused, pos.r, pos.c);
    if (!ok) return [false, "폭주 요새 소환에 실패했습니다."];
    Effects.resetRuntimeForTurn(fused);
    this.emitEvent("SPECIAL_SUMMONED", {
      source: hero, target: fused, player: owner,
      data: { r: pos.r, c: pos.c, fusion: true },
    });
    this.emitEvent("ACTIVE_EFFECT_USED", { source: hero, target: fused, player: owner, data: { id: "fortress_fuse" } });
    return [true, `폭주 요새 융합: 탑승자와 기동요새가 합쳐져 ATK ${sums.atk}/HP ${sums.hp}/DEF ${sums.def} 폭주 요새 소환`];
  }

  // 엔트 소환 대상: 아군 고목 나무 전부
  entSwarmTargets(sr, sc) {
    const actor = this.board.cell(sr, sc).unit;
    const out = [];
    if (!actor || !actor.meta?.forest_lord) return out;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const b = this.board.cell(r, c).building;
        if (b && b.owner === actor.owner && isTreeCard(b) && Number(b.meta?.tree_stage || 0) >= 3) {
          out.push({ id: b.id, r, c, card: b });
        }
      }
    }
    return out;
  }

  activeEntSwarm(sr, sc) {
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const actor = this.board.cell(sr, sc).unit;
    if (!actor || !actor.meta?.forest_lord) return [false, "엔트로드가 아닙니다."];
    if (isSealed(actor)) return [false, "봉인되어 사용할 수 없습니다."];
    if (actor.owner !== this.currentPlayer()?.number || !canUseActiveEffect(actor) ||
        boardingBuildingForUnit(actor) || !canPayActiveCost(actor, "extra_action")) {
      return [false, "엔트 소환을 사용할 수 없거나 행동력이 부족합니다."];
    }
    const targets = this.entSwarmTargets(sr, sc);
    if (!targets.length) return [false, "고목 나무가 없습니다."];
    Effects.spendActiveCost(actor, "extra_action");
    markActiveUsed(actor);
    const logs = [];
    for (const t of targets) {
      const stats = {
        atk: Number(t.card.atk) || 0,
        hp: Number(t.card.hp) || 0,
        def: Number(t.card.defense) || 0,
      };
      Effects.moveCardToGrave(this, t.card, "effect", actor);
      const ent = makeInstance(MUTATED_BY_RACE.treelord_elf, actor.owner);
      ent.meta.forest_lord_ent = true; // 숲의 지배가 소환 결과를 즉시 다시 나무화하지 않는다.
      ent.atk = stats.atk;
      ent.hp = stats.hp; ent.max_hp = stats.hp;
      ent.defense = stats.def; ent.max_defense = stats.def;
      const [ok] = this.board.place(ent, t.r, t.c);
      if (ok) {
        Effects.resetRuntimeForTurn(ent);
        logs.push(`엔트 소환: (${t.r + 1},${t.c + 1}) ATK ${stats.atk}/HP ${stats.hp}/DEF ${stats.def}`);
        this.emitEvent("SPECIAL_SUMMONED", {
          source: actor, target: ent, player: actor.owner,
          data: { r: t.r, c: t.c, ent: true },
        });
      }
    }
    this.emitEvent("ACTIVE_EFFECT_USED", { source: actor, player: actor.owner, data: { id: "ent_swarm" } });
    return [true, logs.join("\n") || "엔트 소환"];
  }

  countOwnFieldCards(playerNum, predicate) {
    let count = 0;
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = this.board.cell(r, c);
        for (const card of [cell.unit, cell.building]) {
          if (card && card.owner === playerNum && predicate(card)) count++;
        }
      }
    }
    return count;
  }
  priestSummonContext(sr, sc) {
    const p = this.currentPlayer();
    if (!p || this.phase !== Phase.PLAY) return null;
    const source = this.board.cell(sr, sc)?.unit;
    if (!source || source.owner !== p.number || !source.meta?.priest_spirit_summon) return null;
    const activeSpec = activeEffectSpecs(source).find((s) => s.id === "priest_spirit_summon");
    if (!activeSpec || !canPayActiveCost(source, activeSpec.cost)) return null;
    return { source, activeSpec, cfg: source.meta.priest_spirit_summon };
  }
  priestSummonTargets(sr, sc) {
    const ctx = this.priestSummonContext(sr, sc);
    if (!ctx) return [];
    const p = this.currentPlayer();
    const { source, cfg } = ctx;
    const template = PRIEST_SPIRIT_TEMPLATES[cfg.spirit];
    if (!template) return [];
    const templeCount = this.countOwnFieldCards(p.number, (card) =>
      card.category === Category.BUILDING && card.name === cfg.building);
    const spiritCount = this.countOwnFieldCards(p.number, (card) =>
      card.category === Category.UNIT && card.name === template.name);
    if (templeCount <= 0 || spiritCount >= templeCount) return [];

    const out = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = this.board.cell(r, c);
        const building = cell.building;
        if (!building || building.owner !== p.number || building.name !== cfg.building) continue;
        if (cell.unit) continue;
        if (!this.board.canCoexist(building, template)) continue;
        if (!canMageAffect(source, building)) continue;
        out.push({ r, c, id: building.id });
      }
    }
    return out;
  }
  activePriestSummonSpirit(sr, sc, targetId) {
    const p = this.currentPlayer();
    if (!p || this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const ctx = this.priestSummonContext(sr, sc);
    if (!ctx) return [false, "사제의 액티브 효과를 사용할 수 없습니다."];
    const { source, activeSpec, cfg } = ctx;
    const template = PRIEST_SPIRIT_TEMPLATES[cfg.spirit];
    if (!template) return [false, "소환할 정령 정의가 없습니다."];
    const target = this.priestSummonTargets(sr, sc).find((t) => t.id === targetId);
    if (!target) return [false, "소환할 수 있는 사원이 없습니다."];
    const building = this.board.cell(target.r, target.c).building;

    const spirit = makeInstance(template, p.number);
    spirit.summoned = true;
    spirit.turn_entered = this.turnNumber;
    spirit.meta.summoned_by = source.name;
    Effects.resetRuntimeForTurn(spirit);
    const [ok, msg] = this.board.place(spirit, target.r, target.c);
    if (!ok) return [false, msg];

    Effects.spendActiveCost(source, activeSpec.cost);
    markActiveUsed(source);
    Effects.syncFieldBuffs(this);
    Effects.syncTreeGuardians(this);
    this.applySummonEffects(spirit);
    Effects.applyMutationAuras(this);
    Effects.applyHeroBuildingExtraActionBonuses(this);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source, target: spirit, player: p.number, data: { id: "priest_spirit_summon", building: building.name },
    });
    this.emitEvent("CARD_SUMMONED", {
      source: spirit, player: p.number,
      data: { r: target.r, c: target.c, by: source.id, from_effect: true, spirit: cfg.spirit },
    });
    return [true, `${source.name}: ${building.name}에 ${spirit.name}(0/3)을 소환했다.`];
  }

  spawnMeat(trigger, killer, pos = null) {
    if (!trigger || !killer || !killer.owner) return [false, "고기 소환 정보가 없습니다."];
    const at = pos || this.board.find(trigger.id);
    if (!at) return [false, "트리거 유닛의 위치를 찾을 수 없습니다."];
    const cell = this.board.cell(at.r, at.c);
    if (cell.unit || cell.building || cell.ash) return [false, "처치된 자리에 고기를 소환할 수 없습니다."];

    const meat = makeInstance(MEAT_TEMPLATE, killer.owner);
    const innateAtk = innateStat(trigger, "atk");
    const innateHp = innateStat(trigger, "hp");
    meat.atk = innateAtk;
    meat.hp = innateHp;
    meat.max_hp = innateHp;
    meat.defense = 0;
    meat.max_defense = 0;
    meat.base_atk = innateAtk;
    meat.base_hp = innateHp;
    meat.base_defense = 0;
    meat.meta.meat_trigger_id = trigger.id;
    meat.meta.meat_trigger_name = trigger.name;
    meat.summoned = true;
    meat.turn_entered = this.turnNumber;
    Effects.resetRuntimeForTurn(meat);
    const [ok, msg] = this.board.place(meat, at.r, at.c);
    if (!ok) return [false, msg];

    Effects.syncFieldBuffs(this);
    this.applySummonEffects(meat);
    this.emitEvent("MEAT_SUMMONED", {
      source: trigger, target: meat, player: killer.owner,
      data: { r: at.r, c: at.c, innate_atk: innateAtk, innate_hp: innateHp },
    });
    return [true, meat];
  }
  dismantleTargets(sr, sc) {
    const p = this.currentPlayer();
    const source = this.board.cell(sr, sc)?.unit;
    if (!p || !source || source.owner !== p.number || !hasDismantleEffect(source)) return [];
    if (!canUseActiveEffect(source)) return [];
    const out = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const building = this.board.cell(r, c).building;
        if (building && isMeat(building) && building.owner === p.number) {
          out.push({ r, c, id: building.id });
        }
      }
    }
    return out;
  }
  activeDismantle(sr, sc, targetId) {
    const p = this.currentPlayer();
    if (!p || this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const source = this.board.cell(sr, sc)?.unit;
    if (!source || source.owner !== p.number || !hasDismantleEffect(source)) {
      return [false, "해체 효과가 없는 아군 유닛입니다."];
    }
    if (!canUseActiveEffect(source)) return [false, "이 카드는 이번 턴에 이미 액티브 효과를 사용했습니다."];
    const target = this.dismantleTargets(sr, sc).find((t) => t.id === targetId);
    if (!target) return [false, "파괴할 아군 고기가 없습니다."];
    const meat = this.board.cell(target.r, target.c).building;
    const removed = Effects.moveCardToGrave(this, meat, "effect", source);
    if (!removed) return [false, "고기를 파괴할 수 없습니다."];
    markActiveUsed(source);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source, target: removed, player: p.number, data: { id: "dismantle" },
    });
    return [true, `해체: ${source.name}이(가) 아군 고기를 파괴했다.`];
  }

  priestReturnTargets(sr, sc) {
    const p = this.currentPlayer();
    const source = this.board.cell(sr, sc)?.unit;
    if (!p || !source || source.owner !== p.number || !source.meta?.priest_return_grant) return [];
    if (!canUseActiveEffect(source)) return [];
    const spec = source.meta.priest_return_grant;
    const activeSpec = activeEffectSpecs(source).find((s) => s.id === "priest_return_grant");
    if (!activeSpec || !canPayActiveCost(source, activeSpec.cost)) return [];
    const range = Math.max(1, Number(spec.range || 1));
    const out = [];
    for (const [dr, dc] of DIR_ORTHO) {
      for (let d = 1; d <= range; d++) {
        const r = sr + dr * d, c = sc + dc * d;
        if (!this.board.inBounds(r, c)) break;
        const cell = this.board.cell(r, c);
        for (const target of [cell.unit, cell.building]) {
          if (!target || target.owner !== p.number || hasReturn(target)) continue;
          if (!out.some((t) => t.id === target.id)) out.push({ r, c, id: target.id });
        }
        if (cell.unit || cell.building) break;
      }
    }
    return out;
  }
  activePriestReturn(sr, sc, targetId) {
    const p = this.currentPlayer();
    if (!p || this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const source = this.board.cell(sr, sc)?.unit;
    if (!source || source.owner !== p.number || !source.meta?.priest_return_grant) {
      return [false, "귀환 부여 효과가 없는 아군 유닛입니다."];
    }
    if (!canUseActiveEffect(source)) return [false, "이 카드는 이번 턴에 이미 액티브 효과를 사용했습니다."];
    const activeSpec = activeEffectSpecs(source).find((s) => s.id === "priest_return_grant");
    if (!activeSpec || !canPayActiveCost(source, activeSpec.cost)) {
      return [false, "액티브 효과 소모값을 지불할 수 없습니다."];
    }
    const targetRef = this.priestReturnTargets(sr, sc).find((t) => t.id === targetId);
    if (!targetRef) return [false, "귀환을 부여할 수 없는 대상입니다."];
    const target = this.board.cell(targetRef.r, targetRef.c)[targetId === this.board.cell(targetRef.r, targetRef.c).unit?.id ? "unit" : "building"];
    if (!grantReturnKeyword(target)) return [false, "이미 귀환 효과를 가진 대상입니다."];
    Effects.spendActiveCost(source, activeSpec.cost);
    markActiveUsed(source);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source, target, player: p.number, data: { id: "priest_return_grant" },
    });
    return [true, `귀환 부여: ${target.name}에게 귀환을 부여했다.`];
  }
  priestHealTargets(sr, sc) {
    const p = this.currentPlayer();
    const source = this.board.cell(sr, sc)?.unit;
    if (!p || !source || source.owner !== p.number || !source.meta?.priest_heal) return [];
    if (!canUseActiveEffect(source)) return [];
    const activeSpec = activeEffectSpecs(source).find((s) => s.id === "priest_heal");
    if (!activeSpec || !canPayActiveCost(source, activeSpec.cost)) return [];
    const out = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = this.board.cell(r, c);
        for (const target of [cell.unit, cell.building]) {
          if (target && target.owner === p.number && isHealable(target) && canMageAffect(source, target)) {
            out.push({ r, c, id: target.id });
          }
        }
      }
    }
    return out;
  }
  activePriestHeal(sr, sc, targetId) {
    const p = this.currentPlayer();
    if (!p || this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const source = this.board.cell(sr, sc)?.unit;
    if (!source || source.owner !== p.number || !source.meta?.priest_heal) {
      return [false, "치유 효과가 없는 아군 유닛입니다."];
    }
    if (!canUseActiveEffect(source)) return [false, "이 카드는 이번 턴에 이미 액티브 효과를 사용했습니다."];
    const activeSpec = activeEffectSpecs(source).find((s) => s.id === "priest_heal");
    if (!activeSpec || !canPayActiveCost(source, activeSpec.cost)) {
      return [false, "액티브 효과 소모값을 지불할 수 없습니다."];
    }
    const targetRef = this.priestHealTargets(sr, sc).find((t) => t.id === targetId);
    if (!targetRef) return [false, "치유할 수 없는 대상입니다."];
    const cell = this.board.cell(targetRef.r, targetRef.c);
    const target = cell.unit?.id === targetId ? cell.unit : cell.building;
    if (!target || !isHealable(target) || !canMageAffect(source, target)) {
      return [false, "치유할 수 없는 대상입니다."];
    }
    const amount = Math.max(0, Number(source.meta.priest_heal.value) || 0);
    const healed = Effects.healHp(target, amount);
    Effects.spendActiveCost(source, activeSpec.cost);
    markActiveUsed(source);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source, target, player: p.number, data: { id: "priest_heal", amount: healed },
    });
    return [true, `치유: ${target.name} HP+${healed} (현재 ${target.hp}/${target.max_hp})`];
  }

  butcherDismantleTargets(sr, sc) {
    const p = this.currentPlayer();
    const source = this.board.cell(sr, sc)?.building;
    if (!p || !source || source.owner !== p.number || !source.meta?.butcher_dismantle) return [];
    if (!canUseActiveEffect(source)) return [];
    const activeSpec = activeEffectSpecs(source).find((s) => s.id === "butcher_dismantle");
    if (!activeSpec || !canPayActiveCost(source, activeSpec.cost)) return [];
    const out = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const meat = this.board.cell(r, c).building;
        if (meat && isMeat(meat) && meat.owner === p.number) out.push({ r, c, id: meat.id });
      }
    }
    return out;
  }
  activeButcherDismantle(sr, sc, targetId) {
    const p = this.currentPlayer();
    if (!p || this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const source = this.board.cell(sr, sc)?.building;
    if (!source || source.owner !== p.number || !source.meta?.butcher_dismantle) {
      return [false, "해체 효과가 없는 아군 건물입니다."];
    }
    if (!canUseActiveEffect(source)) return [false, "이 카드는 이번 턴에 이미 액티브 효과를 사용했습니다."];
    const activeSpec = activeEffectSpecs(source).find((s) => s.id === "butcher_dismantle");
    if (!activeSpec || !canPayActiveCost(source, activeSpec.cost)) {
      return [false, "액티브 효과 소모값을 지불할 수 없습니다."];
    }
    const ref = this.butcherDismantleTargets(sr, sc).find((t) => t.id === targetId);
    if (!ref) return [false, "해체할 아군 고기가 없습니다."];
    const meat = this.board.cell(ref.r, ref.c).building;
    const spec = source.meta.butcher_dismantle;
    const stat = spec.stat === "max_hp" ? "max_hp" : "atk";
    const value = stat === "max_hp" ? innateStat(meat, "hp") : innateStat(meat, "atk");
    const removed = Effects.moveCardToGrave(this, meat, "effect", source);
    if (!removed) return [false, "고기를 해체할 수 없습니다."];
    const buffed = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const unit = this.board.cell(r, c).unit;
        if (!unit || unit.owner !== p.number) continue;
        const effect = Effects.grantPermanentEffect(
          this, unit, { stat, value, effect_tag: "butcher_dismantle" }, source);
        if (effect) buffed.push(unit.name);
      }
    }
    Effects.spendActiveCost(source, activeSpec.cost);
    markActiveUsed(source);
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source, target: removed, player: p.number,
      data: { id: "butcher_dismantle", stat, value, buffed },
    });
    return [true, `${source.name}: 고기를 해체하고 아군 유닛에게 ${stat === "max_hp" ? "HP" : "ATK"}+${value}을 부여했다.`];
  }

  attack(sr, sc, slot, r, c, targetId = null) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const srcCell = this.board.cell(sr, sc);
    let attacker = srcCell[slot];
    const unitActor = srcCell[slot];
    if (isSealed(unitActor) || isSealed(attacker)) return [false, "봉인되어 공격할 수 없습니다."];
    if (isHeroSummonLocked(unitActor)) return [false, "소환된 턴의 영웅은 공격할 수 없습니다."];
    if (attacker?.category === Category.UNIT && srcCell.building &&
        srcCell.building.boarded_unit_id === attacker.id) attacker = srcCell.building;
    if (!attacker || attacker.owner !== p.number) return [false, "아군 카드가 아닙니다."];
    if (attacker.category === Category.UNIT && attacker.behavior === BehaviorType.SPIRIT) {
      return [false, "정령은 공격할 수 없습니다."];
    }
    if (attacker.category === Category.UNIT && attacker.behavior === BehaviorType.HEALER) {
      return [false, "치유사는 공격할 수 없습니다."];
    }
    if (attacker.category === Category.BUILDING && !hasBuildingAct(attacker)) return [false, "? ??? ???? ?? ??? ? ????."];
    Effects.clearLimitedStealth(this, attacker);
    const valid = Rules.attackTargets(this.board, sr, sc, p.number).some(([rr, cc]) => rr === r && cc === c);
    if (!valid) return [false, "공격할 수 없는 칸입니다."];
    const targetCell = this.board.cell(r, c);
    const isSnipe = Boolean(attacker.meta?.snipe);
    const isPierce = Boolean(attacker.meta?.pierce);

    if (isPierce) {
      const victims = Rules.collectPierceTargets(this.board, sr, sc, p.number);
      if (victims.length === 0) return [false, "관통 대상이 없습니다."];
      Effects.spendAttack(attacker);
      const logs = [`관통 공격: ${attacker.name}`];
      for (const t of victims) {
        if (!this.board.find(t.id)) continue;
        logs.push(...this.applyDamageToTarget(attacker, t, false));
      }
      return [true, logs.join("\n")];
    }

    let candidates = [targetCell.unit, targetCell.building].filter((t) => t && t.owner !== p.number);
    if (candidates.length === 0) return [false, "적 대상이 없습니다."];
    let protectedUnit = null;
    if (!isSnipe && targetCell.unit && targetCell.building && ["housing", "boarding", "special"].includes(targetCell.coexist_mode)) {
      protectedUnit = targetCell.unit;
      candidates = candidates.filter((t) => t !== protectedUnit);
    }
    let target = null;
    if (targetId !== null) {
      if (protectedUnit && targetId === protectedUnit.id) return [false, "공존 유닛은 저격/특수효과로만 지정할 수 있습니다."];
      target = candidates.find((cand) => cand.id === targetId) || null;
    }
    if (!target) {
      if (isSnipe) {
        const snipeables = candidates.filter((t) => Rules.canSnipeTarget(attacker, t));
        if (snipeables.length === 1) target = snipeables[0];
        else if (snipeables.length > 1) return [false, "저격 대상 선택 필요"];
      }
      if (!target) {
        target = candidates.find((cand) => Rules.isAttackTargetable(attacker, cand)) || null;
      }
    }
    if (!target) return [false, "대상을 지정할 수 없습니다."];
    if (isSnipe && !Rules.canSnipeTarget(attacker, target)) return [false, "저격 불가 대상입니다."];
    if (!isSnipe && !Rules.isAttackTargetable(attacker, target)) return [false, "공격 대상이 아닙니다."];

    const logs = this.applyDamageToTarget(attacker, target, true);
    return [true, [`공격: ${attacker.name} -> ${target.name}`, ...logs].join("\n")];
  }

  spin(sr, sc, slot) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const srcCell = this.board.cell(sr, sc);
    let attacker = srcCell[slot];
    if (attacker?.category === Category.UNIT && srcCell.building &&
        srcCell.building.boarded_unit_id === attacker.id) attacker = srcCell.building;
    if (!attacker || attacker.owner !== p.number) return [false, "아군 카드가 아닙니다."];
    if (!attacker.meta?.spin) return [false, "회전 효과가 없는 카드입니다."];
    if (!canUseActiveEffect(attacker)) return [false, "이 카드는 이번 턴에 이미 액티브 효과를 사용했습니다."];
    const cost = effectiveActiveCost(attacker, "spin", { cost: spinCost(attacker) });
    if (!canPayActiveCost(attacker, cost)) {
      return [false, cost === "move" ? "이동기회가 없습니다." : `추가 행동력(이동기회+공격기회)이 없습니다.`];
    }
    const pos = this.board.find(attacker.id);
    if (!pos) return [false, "카드를 찾을 수 없습니다."];

    if (cost === "move") Effects.spendMove(attacker);
    else Effects.spendActiveCost(attacker, cost);
    markActiveUsed(attacker);
    const logs = [`회전: ${attacker.name} (ATK ${attacker.atk})`];
    let hits = 0;
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source: attacker, target: null, player: p.number, data: { id: "spin" },
    });
    this.emitEvent("SPIN", { source: attacker, target: null, player: p.number, data: { r: pos.r, c: pos.c } });
    for (const [dr, dc] of DIR_ORTHO) {
      const r = pos.r + dr, c = pos.c + dc;
      if (!this.board.inBounds(r, c)) continue;
      const cell = this.board.cell(r, c);
      for (const target of [cell.unit, cell.building]) {
        if (!target || target.id === attacker.id || !this.board.find(target.id)) continue;
        if (!canMageAffect(attacker, target)) continue;
        const res = isMage(attacker)
          ? { defense_damage: 0, hp_damage: Effects.damageHp(target, attacker.atk), absorbed_by_defense: 0, stance_damage: 0 }
          : Effects.damageCombat(target, attacker.atk);
        hits++;
        logs.push(isMage(attacker)
          ? `회전 마법 피해: ${target.name} HP -${res.hp_damage} (DEF 무시)`
          : `회전 피해: ${target.name} DEF -${res.defense_damage}, HP -${res.hp_damage}`);
        this.emitEvent("DAMAGE_DEALT", {
          source: attacker, target, player: p.number,
          data: { ...res, kind: isMage(attacker) ? "mage_magic" : "spin" },
        });
        if (Effects.isDead(target) && this.board.find(target.id)) {
          Effects.moveCardToGrave(this, target, isMage(attacker) ? "effect" : "combat", attacker);
          logs.push(isMage(attacker) ? `마법효과로 파괴: ${target.name}` : `처치: ${target.name}`);
        }
      }
    }
    logs.push(`회전 대상: ${hits}장 (아군 포함, 은신 무시)`);
    return [true, logs.join("\n")];
  }

  activeExcavate(sr, sc, r, c) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    if (!this.board.inBounds(r, c)) return [false, "범위 밖입니다."];
    const srcCell = this.board.cell(sr, sc);
    const building = srcCell.building;
    if (!building || building.owner !== p.number) return [false, "아군 굴착 전차가 아닙니다."];
    if (!isBoardedFortress(building)) return [false, "탑승한 굴착 전차만 굴착할 수 있습니다."];
    if (!building.meta?.excavate) return [false, "굴착 효과가 없는 카드입니다."];
    if (!canUseActiveEffect(building)) return [false, "이 카드는 이번 턴에 이미 액티브 효과를 사용했습니다."];
    if (!(Number(building.attack_chances) > 0)) {
      return [false, "공격기회가 없으면 굴착할 수 없습니다."];
    }
    const dst = this.board.cell(r, c);
    if (dst.unit || dst.building || dst.ash) return [false, "빈칸이 아닙니다."];
    const valid = excavateTargetCells(this.board, sr, sc, p.number, "building")
      .some(([rr, cc]) => rr === r && cc === c);
    if (!valid) return [false, "굴착 가능한 빈칸이 아닙니다."];

    const row = excavateRowForOwner(building.owner, r);
    const bonus = excavateRowBonus(building, r);
    markActiveUsed(building);
    // 굴착 임시 공격력은 중첩되지 않고 최신 값으로 덮어쓴다.
    building.meta.pending_attack_boost = bonus;
    this.emitEvent("ACTIVE_EFFECT_USED", {
      source: building, target: null, player: p.number,
      data: { id: "excavate", row, bonus },
    });
    this.emitEvent("EXCAVATE", {
      source: building, target: null, player: p.number,
      data: { r, c, row, bonus },
    });
    return [true, `굴착: ${building.name} (${r + 1},${c + 1}) ${row}행의 임시 ATK+${bonus} 획득 (다음 공격 1회 강화)`];
  }


  magicNeedsSecondary(handIndex) {
    const p = this.currentPlayer();
    return Boolean(p.hand[handIndex]?.meta?.secondary_target);
  }
  secondaryMagicTargets(handIndex) {
    const p = this.currentPlayer();
    const spellCard = p.hand[handIndex];
    const spec = spellCard?.meta?.secondary_target;
    if (!spec) return [];
    const out = [];
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = this.board.cell(r, c);
        for (const t of [cell.unit, cell.building]) {
          if (!t) continue;
          if (!isAlly(t, p.number, p.race, spec.kinds || ["unit"])) continue;
          out.push({ r, c, id: t.id });
        }
      }
    }
    return out;
  }
  useMagic(handIndex, targetCardId, secondaryTargetCardId = null) {
    const p = this.currentPlayer();
    if (this.phase !== Phase.PLAY) return [false, "플레이 페이즈가 아닙니다."];
    const spellCard = p.hand[handIndex];
    if (!spellCard || spellCard.category !== Category.MAGIC) return [false, "마법 카드가 아닙니다."];
    if (spellCard.meta?.magic_type === "delayed_global") {
      const delay = Math.max(1, Number(spellCard.meta.trigger_delay || 1));
      p.hand.splice(handIndex, 1);
      p.graveyard.push(spellCard);
      this.pendingMagicEffects = this.pendingMagicEffects || [];
      this.pendingMagicEffects.push({
        spell: spellCard.meta?.spell,
        source_name: spellCard.name,
        caster_owner: p.number,
        execute_turn: this.turnNumber + delay,
      });
      this.emitEvent("SPELL_USED", {
        source: spellCard, target: null, player: p.number,
        data: { magic_type: "delayed_global", delay },
      });
      return [true, `${spellCard.name}: 다음 턴(적 턴) 시작에 발동하도록 예약했다.`];
    }
    if (spellCard.meta?.magic_type === "summon" || spellCard.meta?.space_target === true) {
      return [false, "이 마법은 빈 칸을 대상으로 사용하세요."];
    }
    if (spellCard.meta?.magic_type === "bonus_draw") {
      const spec = spellCard.meta.bonus_draw || {};
      const turns = Math.max(1, Number(spec.turns ?? spellCard.meta.draw_turns ?? 1));
      const count = Math.max(1, Number(spec.count ?? spellCard.meta.draw_count ?? 1));
      p.hand.splice(handIndex, 1);
      p.graveyard.push(spellCard);
      p.bonus_draws = p.bonus_draws || [];
      p.bonus_draws.push({ start_turn: this.turnNumber, remaining_turns: turns, per_turn: count });
      this.emitEvent("SPELL_USED", {
        source: spellCard, target: null, player: p.number,
        data: { magic_type: "bonus_draw", turns, count },
      });
      return [true, `보너스 드로우: 다음 ${turns}번의 자신의 드로우 페이즈에 카드 ${count}장씩 추가 드로우`];
    }
    const foundTarget = this.board.find(targetCardId);
    if (spellCard.meta?.spell === "extra_action" && foundTarget?.card &&
        !canBeExtraActionTarget(foundTarget.card)) {
      return [false, "발동 할 수 없음."];
    }
    const allowed = new Set(Rules.magicTargets(this, spellCard, p.number).map((x) => x.id));
    if (!allowed.has(targetCardId)) return [false, "유효한 대상이 아닙니다."];
    const found = this.board.find(targetCardId);
    if (!found) return [false, "대상을 찾을 수 없습니다."];
    const target = found.card;
    const spell = spellCard.meta?.spell;
    const val = Number(spellCard.meta?.spell_value || 0);
    const logs = [`마법 사용: ${spellCard.name} -> ${target.name}`];
    let secondary = null;
    if (spellCard.meta?.secondary_target) {
      if (secondaryTargetCardId === null || secondaryTargetCardId === undefined) {
        return [false, "보조 대상(아군 유닛)을 지정해야 합니다."];
      }
      const allowedSecondary = new Set(this.secondaryMagicTargets(handIndex).map((x) => x.id));
      if (!allowedSecondary.has(secondaryTargetCardId)) return [false, "유효한 아군 유닛이 아닙니다."];
      secondary = this.board.find(secondaryTargetCardId)?.card || null;
      if (!secondary) return [false, "보조 대상을 찾을 수 없습니다."];
      logs.push(`보조 대상: ${secondary.name}`);
    }

    if (spell === "heal_hp") {
      if (!isHealable(target)) return [false, "이미 최대 HP인 카드는 지정 치유 대상이 아닙니다."];
      const healed = Effects.healHp(target, val);
      logs.push(`HP 회복: ${target.name} +${healed} (현재 ${target.hp}/${target.max_hp}, DEF ${target.defense} 영향 없음)`);
    } else if (spell === "heal_area" || spell === "heal_field" || spell === "heal_race") {
      const healed = [], skipped = [];
      for (const cand of healCandidates(this, spell, target, p.number)) {
        if (cand.hp >= cand.max_hp) { skipped.push(cand.name); continue; }
        const amount = Effects.healHp(cand, val);
        if (amount > 0) healed.push(`${cand.name}+${amount}`);
      }
      const label = { heal_area: "광역 치유", heal_field: "필드 치유", heal_race: "종족 치유" }[spell];
      logs.push(`${label}: ${healed.join(", ") || "회복 없음"}`);
      if (skipped.length) logs.push(`최대 HP로 회복 불가(over heal 없음): ${skipped.join(", ")}`);
    } else if (spell === "damage_hp") {
      if (target.meta?.immune_magic || isInvincible(target)) {
        logs.push(`무효: ${target.name}은 마법 피해/파괴에 면역`);
      } else {
        const dealt = Effects.damageHp(target, val);
        logs.push(`효과 피해(DEF 무시): ${target.name} -${dealt} (현재 HP ${Math.max(0, target.hp)})`);
        if (Effects.isDead(target) && this.board.find(target.id)) {
          Effects.moveCardToGrave(this, target, "effect", spellCard);
          logs.push(`파괴: ${target.name} (효과로 HP 0)`);
        }
      }
    } else if (spell === "destroy_unit") {
      if (target.category !== Category.UNIT) return [false, "적 유닛만 지정할 수 있습니다."];
      if (!isHealable(target)) return [false, "최대 HP인 적 유닛은 지정할 수 없습니다."];
      if (target.meta?.immune_magic || isInvincible(target)) {
        logs.push(`무효: ${target.name}은 마법 파괴에 면역`);
      } else {
        const removed = Effects.moveCardToGrave(this, target, "effect", spellCard);
        if (!removed) return [false, "대상을 파괴할 수 없습니다."];
        logs.push(`파괴: ${target.name} (지정 공격 마법)`);
      }
    } else if (spell === "destroy_building") {
      if (target.category !== Category.BUILDING) return [false, "적 건물만 지정할 수 있습니다."];
      if (target.meta?.immune_magic || isInvincible(target)) {
        logs.push(`무효: ${target.name}은 마법 파괴에 면역`);
      } else {
        Effects.forceEvictCoexist(this, target, spellCard.name, true);
        const removed = Effects.moveCardToGrave(this, target, "effect", spellCard);
        if (!removed) return [false, "대상을 파괴할 수 없습니다."];
        logs.push(`강제 철거: ${target.name} 파괴 (공존 유닛은 강제 분리)`);
      }
    } else if (spell === "slaughter_grant") {
      if (target.category !== Category.UNIT || !isHealable(target)) {
        return [false, "피해를 입은 적 유닛만 지정할 수 있습니다."];
      }
      if (!secondary || secondary.category !== Category.UNIT) {
        return [false, "아군 유닛을 보조 대상으로 지정해야 합니다."];
      }
      if (target.meta?.immune_magic || isInvincible(target)) {
        logs.push(`무효: ${target.name}은 마법 파괴에 면역`);
      } else {
        const amount = innateStat(target, "hp");
        const removed = Effects.moveCardToGrave(this, target, "effect", spellCard);
        if (!removed) return [false, "대상을 파괴할 수 없습니다."];
        logs.push(`파괴: ${target.name} (너프 마법)`);
        const stat = spellCard.meta?.stat || "atk";
        const effect = Effects.grantPermanentEffect(
          this, secondary, { stat, value: amount, effect_tag: "bone_and_flesh" }, spellCard);
        if (effect) logs.push(`영구 부여: ${secondary.name} ${effectLabel(effect)} (고유 HP ${amount})`);
      }
    } else if (spell === "protect") {
      if (target.category !== Category.UNIT || !secondary || secondary.category !== Category.UNIT) {
        return [false, "보호 대상과 보호자 모두 아군 유닛이어야 합니다."];
      }
      if (secondary.id === target.id) return [false, "자기 자신을 보호자로 지정할 수 없습니다."];
      const effect = Effects.addProtection(this, target, secondary, spellCard);
      if (!effect) return [false, "보호 효과를 부여할 수 없습니다."];
      logs.push(`보호: ${secondary.name}가 ${target.name}의 전투 피해를 대신 받는다.`);
    } else if (spell === "limited_stealth") {
      if (target.category !== Category.UNIT) return [false, "아군 유닛만 지정할 수 있습니다."];
      target.meta.limited_stealth = true;
      this.emitEvent("LIMITED_STEALTH_APPLIED", {
        source: spellCard, target, player: p.number, data: {},
      });
      logs.push(`제한 은신: ${target.name} (공격 시 해제)`);
    } else if (spell === "seal") {
      if (target.category !== Category.UNIT || !isAlly(target, p.number, null, ["unit"])) {
        return [false, "아군 유닛만 지정할 수 있습니다."];
      }
      const pos = this.board.find(target.id);
      if (!pos || pos.r > 2) return [false, "3행 이하의 유닛만 지정할 수 있습니다."];
      if (Number(target.meta?.active_used_turn || 0) === this.turnNumber) {
        return [false, "이번 턴에 액티브 효과를 발동한 유닛은 지정할 수 없습니다."];
      }
      target.meta.sealed_until_phase_end = true;
      target.meta.temporary_invincible = {
        start_turn: this.turnNumber + 1,
        expires_turn: this.turnNumber + 2,
        owner: p.number,
        source: spellCard.name,
      };
      this.emitEvent("SEALED", {
        source: spellCard, target, player: p.number,
        data: { duration: "main_phase_end" },
      });
      this.emitEvent("TEMPORARY_INVINCIBLE_APPLIED", {
        source: spellCard, target, player: p.number, data: {},
      });
      logs.push(`봉인: ${target.name} (이번 메인페이지 종료까지 이동·공격·액티브 효과 사용 불가)`);
      logs.push(`임시 무적 예약: ${target.name} (상대 턴부터, 다음 자신의 플레이턴 시작에 해제)`);
    } else if (spell === "rapid_growth") {
      if (!isTreeCard(target)) return [false, "나무만 지정할 수 있습니다."];
      const grew = Effects.applyTreeStage(this, target, 3, {});
      if (!grew) return [false, "나무를 성장시킬 수 없습니다."];
      logs.push(`과속성장: ${target.name} (ATK ${target.atk}/HP ${target.hp})`);
    } else if (spell === "tree_sacrifice") {
      if (!isTreeCard(target)) return [false, "나무만 지정할 수 있습니다."];
      if (!secondary || secondary.category !== Category.UNIT ||
          !isAlly(secondary, p.number, p.race, ["unit"])) {
        return [false, "아군 유닛을 보조 대상으로 지정해야 합니다."];
      }
      const pos = this.board.find(target.id);
      const cell = pos ? this.board.cell(pos.r, pos.c) : null;
      if (cell && cell.unit && cell.building === target &&
          ["housing", "boarding", "special"].includes(cell.coexist_mode)) {
        return [false, "유닛을 수용하고 있는 나무는 지정할 수 없습니다."];
      }
      const innate = {
        atk: innateStat(target, "atk"),
        hp: innateStat(target, "hp"),
        defense: innateStat(target, "defense"),
      };
      const removed = Effects.moveCardToGrave(this, target, "effect", spellCard);
      if (!removed) return [false, "나무를 희생시킬 수 없습니다."];
      logs.push(`나무 희생: ${target.name} 파괴`);
      for (const [stat, value] of [["atk", innate.atk], ["max_hp", innate.hp], ["defense", innate.defense]]) {
        const effect = Effects.grantPermanentEffect(
          this, secondary,
          { stat, value, effect_tag: `tree_sacrifice_${stat}` },
          spellCard,
        );
        if (effect && stat === "max_hp") {
          secondary.hp = Math.min(secondary.max_hp, secondary.hp + value);
        }
        if (effect) logs.push(`영구 부여: ${secondary.name} ${effectLabel(effect)}`);
      }
      logs.push("나무의 고유 능력치만 이전되었으며 나무 효과는 이전되지 않았다.");
    } else if (spell === "lubricate") {
      if (target.category !== Category.BUILDING) return [false, "아군 건물만 지정할 수 있습니다."];
      Effects.grantExtraAction(target, 1);
      logs.push(`기름칠: ${target.name} 추가 행동력(이동기회+공격기회)+1`);
    } else if (spell === "ai_unlock") {
      if (target.category !== Category.BUILDING ||
          target.building_type !== BuildingType.MOBILE_FORTRESS ||
          isBoardedFortress(target) || !target.meta?.boarding_effects) {
        return [false, "미 탑승 상태이며 탑승 효과가 있는 아군 기동요새만 지정할 수 있습니다."];
      }
      const applied = Effects.applyBoardingEffects(this, target, { source: spellCard });
      if (applied.length === 0) return [false, "이미 활성화된 탑승 효과가 없습니다."];
      const deferred = ENGINE_PATCH.firstTurnBoardingLock && target.owner === game.turnNumber;
      if (deferred) {
        target.meta.pending_ai_rider = true;
        logs.push(`인공지능: ${target.name} 첫 자기 턴 완료 유예 (다음 아군 턴에 기병 규칙 적용)`);
      } else {
        target.meta.ai_rider = true;
        Effects.applyBoardingBehaviorOverride(this, target, null);
        target.behavior = target.meta?.boarding_behavior_override?.to || BehaviorType.RIDER;
        Effects.grantBoardedFortressTurnExtraAction(this, target);
        logs.push(`인공지능: ${target.name} 기병 유닛으로 간주 (탑승 효과 선적용: ${applied.join(", ")})`);
      }
    } else if (spell === "buff_atk") {
      const duration = spellCard.meta?.duration || "this_turn";
      Effects.grantTimedBuff(target, "atk", val, duration, this.turnNumber);
      logs.push(`ATK ??: ${target.name} +${val} (?? ATK ${target.atk})`);
    } else if (spell === "buff_def") {
      const duration = spellCard.meta?.duration || "this_turn";
      Effects.grantTimedBuff(target, "defense", val, duration, this.turnNumber);
      target.max_defense = Math.max(target.max_defense, target.defense);
      logs.push(`DEF ??: ${target.name} +${val} (?? DEF ${target.defense})`);
    } else if (spell === "grant_permanent") {
      const stat = spellCard.meta?.stat || "atk";
      const spec = {
        stat,
        value: val,
        effect_tag: spellCard.meta?.effect_tag || null,
      };
      const effect = Effects.grantPermanentEffect(this, target, spec, spellCard);
      if (!effect) return [false, `영구 부여를 적용할 수 없습니다: ${target.name}`];
      logs.push(`영구 부여: ${target.name} ${effectLabel(effect)} (부여 카드가 묘지로 가도 유지)`);
    } else if (spell === "nullify_effect" || spell === "disable_effect") {
      const filter = spellCard.meta?.effect_tag || spellCard.meta?.effect_stat || spellCard.meta?.source_id
        ? {
            tag: spellCard.meta?.effect_tag || null,
            stat: spellCard.meta?.effect_stat || null,
            source_id: spellCard.meta?.source_id || null,
          }
        : null;
      const removed = Effects.nullifyCardEffects(this, target, "effect_nullify", null, { filter });
      if (removed.length === 0) {
        logs.push(`무력화할 부여/필드 효과가 없음: ${target.name}`);
      } else {
        logs.push(`효과 무력화: ${target.name}에서 ${removed.length}개 제거`);
      }
    } else if (spell === "race_buff") {
      const race = spellCard.meta?.target_race || spellCard.meta?.race || p.race;
      const stat = spellCard.meta?.stat || "defense";
      const duration = spellCard.meta?.duration || "this_turn";
      const affected = [];
      for (let r = 0; r < ROWS; r++) for (let cc = 0; cc < COLS; cc++) {
        const cell = this.board.cell(r, cc);
        for (const cand of [cell.unit, cell.building]) {
          if (factionMatches(cand, race, p.number)) {
            Effects.grantTimedBuff(cand, stat, val, duration, this.turnNumber);
            affected.push(cand.name);
          }
        }
      }
      logs.push(`?? ??(${race}): ${affected.join(", ") || "?? ??"} ${stat}+${val}`);
    } else if (spell === "extra_action") {
      if (!Effects.grantExtraAction(target, val, { targeted: true })) return [false, "발동 할 수 없음."];
      logs.push(`추가 행동력(이동기회+공격기회): ${target.name} +${val}`);
    } else if (spell === "grant_keyword") {
      const kw = spellCard.meta?.keyword;
      if (kw) {
        if (!target.keywords.includes(kw)) target.keywords.push(kw);
        target.meta[kw] = true;
        logs.push(`키워드 부여: ${target.name} <- ${kw}`);
      }
    } else {
      return [false, `미구현 마법 효과: ${spell}`];
    }

    const effectKind = magicEffectKind(spellCard);
    if (effectKind === "active") {
      this.emitEvent("ACTIVE_EFFECT_USED", {
        source: spellCard, target, player: p.number,
        data: { id: "magic", spell, effect_kind: "active" },
      });
    }
    this.emitEvent("SPELL_USED", {
      source: spellCard, target, player: p.number, data: { spell, effect_kind: effectKind },
    });
    p.hand.splice(handIndex, 1);
    p.graveyard.push(spellCard);
    logs.push(`마법 카드 사용됨: ${spellCard.name} -> 묘지`);
    return [true, logs.join("\n")];
  }

  processTurnEnd() {
    const p = this.currentPlayer();
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = this.board.cell(r, c);
        for (const card of [cell.unit, cell.building]) {
          if (!card || card.owner !== p.number) continue;
          card.basic_actions = 0;
          card.extra_actions = 0;
          card.used_move_actions = 0;
          card.used_attack_actions = 0;
          card.move_chances = 0;
          card.attack_chances = 0;
          if (card.category === Category.BUILDING && card.building_type === BuildingType.MOBILE_FORTRESS) {
            if (card.meta) {
              delete card.meta.boarding_base_extra_action_applied;
              delete card.meta.boarding_base_extra_action_turn;
            }
          }
          const rem = [];
          for (const b of card.meta?.temp_buffs || []) {
            const exp = b.expires_turn, start = b.start_turn, n = b.duration_turns;
            let expired = false;
            if (exp !== null && exp !== undefined) expired = this.turnNumber >= Number(exp);
            else if (start !== null && start !== undefined && n !== null && n !== undefined) expired = !withinNTurns(this.turnNumber + 1, Number(start), Number(n));
            if (expired) {
              if (b.stat && typeof card[b.stat] === "number") card[b.stat] -= Number(b.value || 0);
              continue;
            }
            rem.push(b);
          }
          if (card.meta) card.meta.temp_buffs = rem;
        }
      }
    }
    // 상대 턴 종료 시 발동된 방어태세 여기서 정리 (임시분 완전 소모 시 유지)
    Effects.expireDefensiveStances(this, this.turnNumber);
    Effects.expirePowerless(this, this.turnNumber);
    Effects.expireSeals(this, this.turnNumber);
    // 엔트로드 패시브: 영웅이 살아있는 동안 모든 아군 고목 나무가 매 턴 종료 시 성장한다.
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const b = this.board.cell(r, c).building;
        if (!b || !isTreeCard(b) || Number(b.meta?.tree_stage || 0) < 3) continue;
        if (!heroFieldMeta(this, b.owner, "forest_lord")) continue;
        b.atk = (Number(b.atk) || 0) + 1;
        b.max_hp = (Number(b.max_hp) || 0) + 1;
        b.hp = (Number(b.hp) || 0) + 1;
      }
    }
    Effects.applyPacifistRewards(this, p.number);
    this.emitEvent("PHASE_END", { player: p.number, data: { phase: "play" } });
    this.log(`P${p.number} ??? ??: ??? ??/?? ?? ??/?? ?? ??`);
    const nextTurn = this.turnNumber + 1;
    this.currentIdx = activePlayerNumber(nextTurn) - 1;
    this.turnNumber = nextTurn;
    if (!isPlayerTurn(this.turnNumber, this.currentPlayer().number)) throw new Error("turn/player out of sync");
    this.phase = Phase.DRAW;
    return p.number;
  }

  endTurn() {
    if (this.winner !== null) return;
    const p = this.currentPlayer();
    if (this.phase === Phase.DRAW) {
      const hasDeck = ["unit", "building", "magic"].some((c) => p.decks[c].length > 0);
      if (!this.drawDoneThisTurn && hasDeck) {
        this.log("??? ???: ??? ??? ??????.");
        return;
      }
      this.checkDrawExhaustion();
      if (this.winner !== null) return;
      this.phase = Phase.PLAY;
    }
    this.processTurnEnd();
    this.startTurn();
  }

  checkWin() {
    const c1 = this.board.countOwned(1);
    const c2 = this.board.countOwned(2);
    const need = this.board.winThreshold();
    let w = null;
    if (c1 >= need && c2 >= need) w = 0;
    else if (c1 >= need) w = 1;
    else if (c2 >= need) w = 2;
    if (w === null) return;
    this.winner = w;
    showWinModal(w === 0
      ? `무승부 (${c1}:${c2})`
      : `P${w} (${RACES[this.players[w - 1].race]}) 승리! (점령 ${c1}:${c2} / 점령가능 ${this.board.countPlayable()})`);
  }

  checkDrawExhaustion() {
    const anyDeck = this.players.some((p) => ["unit", "building", "magic"].some((c) => p.decks[c].length > 0));
    if (anyDeck) return;
    const c1 = this.board.countOwned(1);
    const c2 = this.board.countOwned(2);
    const w = c1 === c2 ? 0 : (c1 > c2 ? 1 : 2);
    this.winner = w;
    if (w === 0) {
      this.log(`드로우 소진: 점령 ${c1}:${c2} 무승부`);
      showWinModal(`드로우 소진: 무승부 (${c1}:${c2})`);
    } else {
      this.log(`드로우 소진: 점령 ${c1}:${c2} P${w} 승리`);
      showWinModal(`드로우 소진: P${w} 승리 (점령 ${c1}:${c2})`);
    }
}
}
  const api = {
  ROWS, COLS, Phase, Category, BehaviorType, BuildingType, PassiveEffect,
  RACES, SELECTABLE_RACES, CARD_POOL, HERO_BY_RACE, MUTATED_BY_RACE,
  AI_PATCH, Board, CardChessGame, Rules, Effects, nid, eid,
  deepClone, tmpl, makeInstance, actionCapacity, killExtraActionValue,
  hasKeyword, isTreeCard,




  };
  if (typeof module !== "undefined" && module.exports) Object.assign(module.exports, api);
