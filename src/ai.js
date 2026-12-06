/* Card Chess ? AI ???? */

// ---------- DOM & UI ----------
const dom = {
  statusText: document.getElementById("statusText"),
  p1Score: document.getElementById("p1Score"),
  p2Score: document.getElementById("p2Score"),
  boardGrid: document.getElementById("boardGrid"),
  drawUnit: document.getElementById("drawUnit"),
  drawBuilding: document.getElementById("drawBuilding"),
  drawMagic: document.getElementById("drawMagic"),
  handStrip: document.getElementById("handStrip"),
  handCount: document.getElementById("handCount"),
  detailBox: document.getElementById("detailBox"),
  logBox: document.getElementById("logBox"),
  btnMove: document.getElementById("btnMove"),
  btnAttack: document.getElementById("btnAttack"),
  btnActive: document.getElementById("btnActive"),
  btnMagic: document.getElementById("btnMagic"),
  btnUnboard: document.getElementById("btnUnboard"),
  btnEndTurn: document.getElementById("btnEndTurn"),
  btnCancel: document.getElementById("btnCancel"),
  btnNewGame: document.getElementById("btnNewGame"),
  setupModal: document.getElementById("setupModal"),
  p1RaceGroup: document.getElementById("p1RaceGroup"),
  p2RaceGroup: document.getElementById("p2RaceGroup"),
  gameModeGroup: document.getElementById("gameModeGroup"),
  aiDifficultyGroup: document.getElementById("aiDifficultyGroup"),
  aiDifficultyRow: document.getElementById("aiDifficultyRow"),
  p2RaceLabel: document.getElementById("p2RaceLabel"),
  btnStartGame: document.getElementById("btnStartGame"),
  targetModal: document.getElementById("targetModal"),
  targetModalTitle: document.getElementById("targetModalTitle"),
  targetModalDesc: document.getElementById("targetModalDesc"),
  targetList: document.getElementById("targetList"),
  btnCancelTarget: document.getElementById("btnCancelTarget"),
  winModal: document.getElementById("winModal"),
  winModalDesc: document.getElementById("winModalDesc"),
  btnPlayAgain: document.getElementById("btnPlayAgain"),
};

const game = new CardChessGame();
let selectedDetailCard = null;


// ---------- AI 플레이어 (기본: P2) ----------
// AI는 인간과 동일한 game.* 액션 메서드만 호출하므로 규칙/이벤트/승리 판정이 그대로 적용된다.
const AI = {
  enabled: false,
  difficulty: "normal", // easy | normal | hard
  player: 2,
  running: false,
  token: 0,
  used: new Set(),
  delay: 240,
  scheduleTimer: null,
  pending: [],
};
const AI_LABEL = { easy: "하", normal: "중", hard: "상" };

function aiIsTurn() {
  return AI.enabled && game.winner === null && game.currentPlayer()?.number === AI.player;
}
function aiBlocksInput() { return aiIsTurn(); }
function aiReset() {
  AI.token++;
  AI.running = false;
  AI.used.clear();
  if (AI.scheduleTimer) { clearTimeout(AI.scheduleTimer); AI.scheduleTimer = null; }
  for (const entry of AI.pending) { clearTimeout(entry.timer); entry.resolve(); }
  AI.pending = [];
  game.clearView();
}
function aiWait(token) {
  if (!AI.delay || token !== AI.token) return Promise.resolve();
  return new Promise((resolve) => {
    const entry = {
      timer: setTimeout(() => {
        AI.pending = AI.pending.filter((x) => x !== entry);
        resolve();
      }, AI.delay),
      resolve,
    };
    AI.pending.push(entry);
  });
}
function aiRandom(list) { return list[Math.floor(Math.random() * list.length)]; }

function aiEntriesOnBoard(board, owner) {
  const out = [];
  for (let r = 0; r < ROWS; r++) {
    for (let c = 0; c < COLS; c++) {
      const cell = board.cell(r, c);
      for (const slot of ["unit", "building"]) {
        const card = cell[slot];
        if (card && card.owner === owner) out.push({ card, r, c, slot, cell });
      }
    }
  }
  return out;
}
function aiOwnEntries(playerNum) { return aiEntriesOnBoard(game.board, playerNum); }
function aiCountOwn(playerNum, category) {
  return aiOwnEntries(playerNum).filter((x) => x.card.category === category).length;
}
function aiFortressThreat(card) {
  if (!isBoardedFortress(card)) return 0;
  const behavior = boardingBehavior(card);
  const ready = Math.min(2, (Number(card.move_chances) || 0) + (Number(card.attack_chances) || 0));
  const progress = 4 - Math.min(4, aiDistanceToGoal(game.board.find(card.id)?.r ?? 1.5, card.owner));
  return (Number(card.atk) || 0) * 1.3 + (Number(card.hp) || 0) * 0.5 +
    (Number(card.defense) || 0) * 0.3 + ready * 2 + progress * 0.5 +
    ((behavior === BehaviorType.RIDER) ? 1.5 : 0);
}
function aiCardValue(card) {
  if (!card) return 0;
  if (card.category === Category.MAGIC) return 1.5;
  const atk = Number(card.atk) || 0;
  const hp = Number(card.hp) || 0;
  const def = Number(card.defense) || 0;
  const keywords = Array.isArray(card.keywords) ? card.keywords.length : 0;
  let value = atk * 1.4 + hp + def * 0.8 + keywords * 0.4 +
    (card.meta?.hero ? 5 : 0) + (card.category === Category.BUILDING ? 1 : 0);
  if (AI_PATCH.fortressThreatValue) value += aiFortressThreat(card);
  return value;
}
function aiDistanceToGoal(row, playerNum) {
  return Math.abs(row - Rules.frontRow(playerNum === 1 ? 2 : 1));
}
// 얕은 보드 복사: 상대의 즉시 응수를 계산할 때 실제 게임 상태를 건드리지 않는다.
function aiSimulatedBoard() {
  const grid = [];
  for (let r = 0; r < ROWS; r++) {
    grid[r] = [];
    for (let c = 0; c < COLS; c++) {
      const cell = game.board.cell(r, c);
      grid[r][c] = {
        unit: cell.unit ? { ...cell.unit, meta: { ...cell.unit.meta } } : null,
        building: cell.building ? { ...cell.building, meta: { ...cell.building.meta } } : null,
        coexist_mode: cell.coexist_mode,
        ash: cell.ash,
        locked: cell.locked,
      };
    }
  }
  return {
    grid,
    cell(r, c) { return grid[r][c]; },
    inBounds(r, c) { return r >= 0 && r < ROWS && c >= 0 && c < COLS; },
    countOwn(n) { return aiEntriesOnBoard(this, n).filter((e) => !this.cell(e.r, e.c).ash).length; },
    winThreshold() { return game.board.winThreshold(); },
  };
}

function aiBoardScore(board, viewer) {
  const foe = viewer === 1 ? 2 : 1;
  let score = 0;
  for (let r = 0; r < ROWS; r++) {
    for (let c = 0; c < COLS; c++) {
      const cell = board.cell(r, c);
      if (cell.ash) continue;
      for (const card of [cell.unit, cell.building]) {
        if (!card) continue;
        const sign = card.owner === viewer ? 1 : -1;
        const progress = 3 - Math.abs(r - Rules.frontRow(foe));
        const boost = Math.max(0, Number(card.meta?.pending_attack_boost || 0));
        score += sign * ((aiCardValue(card) + boost * 1.4) * 3 + 4 + progress * 0.8);
      }
    }
  }
  return score;
}
function aiChooseDraw(p) {
  const available = ["unit", "building", "magic"].filter((cat) => p.decks[cat].length > 0);
  if (!available.length) return null;
  if (AI.difficulty === "easy") return aiRandom(available);
  const units = aiCountOwn(p.number, Category.UNIT);
  const buildings = aiCountOwn(p.number, Category.BUILDING);
  const spells = p.hand.filter((card) => card.category === Category.MAGIC).length;
  const front = Rules.frontRow(p.number);
  const emptyFront = game.board.grid[front].filter((cell) => !cell.unit && !cell.building && !cell.ash).length;
  let order;
  if (units === 0 || (emptyFront >= 2 && units < 2)) order = ["unit", "building", "magic"];
  else if (buildings === 0) order = ["building", "unit", "magic"];
  else if (spells === 0) order = ["magic", "unit", "building"];
  else order = ["unit", "magic", "building"];
  if (AI.difficulty === "hard" && units >= 2 && buildings >= 1 && spells >= 1) {
    order = ["magic", "unit", "building"];
  }
  return order.find((cat) => available.includes(cat)) || available[0];
}
function aiAttackScore(attacker, target, sr, sc, board, playerNum) {
  const dmg = Math.max(0, Number(attacker.atk) || 0);
  const def = Math.max(0, Number(target.defense) || 0);
  const hp = Math.max(0, Number(target.hp) || 0);
  const dealt = Math.min(dmg, def + hp);
  const kill = dmg >= def + hp;
  let score = dealt * 2.2 + (kill ? aiCardValue(target) * 6 + 6 : 0);
  if (AI_PATCH.fortressThreatValue && !kill && def + hp > 0) {
    score += aiCardValue(target) * (dealt / (def + hp)) * 0.35;
  }
  if (target.category === Category.BUILDING) score *= 0.9;
  if (AI_PATCH.fortressFocus && isBoardedFortress(target) && target.owner !== playerNum) score += 12;
  if (killExtraActionValue(attacker) > 0 && kill) score += 5;
  if (attacker.meta?.slaughter && kill) score += 3;
  if (!kill) {
    const counter = Math.max(0, (Number(target.atk) || 0) - (Number(attacker.defense) || 0));
    score -= counter * 1.1;
  }
  if (attacker.meta?.pierce && board) {
    try {
      const extra = Rules.collectPierceTargets(board, sr, sc, playerNum).length - 1;
      if (extra > 0) score += extra * 4;
    } catch (_) { /* 계산 실패 시 기본 점수 유지 */ }
  }
  return score;
}
function aiChooseAttackTarget(attacker, r, c, playerNum) {
  const cell = game.board.cell(r, c);
  const pos = game.board.find(attacker.id);
  let candidates = [cell.unit, cell.building].filter((x) => x && x.owner !== playerNum);
  const protectedUnit = cell.unit && cell.building &&
    ["housing", "boarding", "special"].includes(cell.coexist_mode) ? cell.unit : null;
  if (attacker.meta?.snipe) candidates = candidates.filter((x) => Rules.canSnipeTarget(attacker, x));
  else candidates = candidates.filter((x) => x !== protectedUnit && Rules.isAttackTargetable(attacker, x));
  candidates.sort((a, b) =>
    aiAttackScore(attacker, b, pos?.r ?? r, pos?.c ?? c, game.board, playerNum) -
    aiAttackScore(attacker, a, pos?.r ?? r, pos?.c ?? c, game.board, playerNum));
  return candidates[0] || null;
}

function aiMoveScore(card, sr, sc, mr, mc, playerNum) {
  const before = aiDistanceToGoal(sr, playerNum);
  const after = aiDistanceToGoal(mr, playerNum);
  let score = (before - after) * 2.5 + 1 + (1.5 - Math.abs(mc - 1.5)) * 0.7;
  if (game.board.cell(mr, mc).ash) score -= 2;
  const cardBehavior = boardingBehavior(card);
  if (cardBehavior === BehaviorType.RIDER && !card.moved_this_turn) {
    score += 4; // 기병은 이동해야 공격할 수 있다
  }
  if (AI.difficulty === "easy") return 1 + Math.random() * 6 + (before - after);
  const sim = aiSimulatedBoard();
  const key = card.category === Category.BUILDING ? "building" : "unit";
  sim.cell(sr, sc)[key] = null;
  sim.cell(mr, mc)[key] = card;
  if (Rules.attackTargets(sim, mr, mc, playerNum).length > 0) score += 3.5;
  if (AI.difficulty === "hard") {
    const foe = playerNum === 1 ? 2 : 1;
    let threats = 0;
    for (const entry of aiEntriesOnBoard(sim, foe)) {
      if (Rules.attackTargets(sim, entry.r, entry.c, foe).some(([ar, ac]) => ar === mr && ac === mc)) threats++;
    }
    if (threats > 0) score -= threats * (1 + aiCardValue(card) * 0.7);
  }
  return score;
}
function aiSummonScore(spec, r, c, playerNum) {
  let score = 8 + (Number(spec?.atk) || 0) * 1.2 + (Number(spec?.hp) || 0) * 0.8;
  if (r === Rules.frontRow(playerNum)) score += 2;
  return score;
}
function aiMagicScore(card, target, playerNum) {
  const spell = card.meta?.spell;
  const value = Number(card.meta?.spell_value) || 0;
  if (["heal_hp", "heal_area", "heal_field", "heal_race"].includes(spell)) {
    if (!target) return 6;
    const missing = Math.max(0, (Number(target.max_hp) || 0) - (Number(target.hp) || 0));
    return 3 + Math.min(missing, Math.max(1, value)) * 3;
  }
  if (["damage_hp", "destroy_unit", "slaughter_grant"].includes(spell)) {
    if (!target) return 3;
    const dealt = Math.max(1, value);
    const kill = dealt >= (Number(target.hp) || 0);
    return dealt * 2.5 + (kill ? aiCardValue(target) * 5 : 0);
  }
  if (spell === "extra_action") return 9 + (target ? 2 : 0);
  if (spell === "buff_atk" || spell === "grant_permanent") return 5 + value * 2;
  if (spell === "race_buff") return 5 + value * aiCountOwn(playerNum, Category.UNIT);
  if (["limited_stealth", "protect", "rapid_growth", "tree_sacrifice", "nullify_effect"].includes(spell)) return 5;
  return 4;
}
function aiChooseSecondary(card, opts) {
  let best = opts[0], bestScore = -Infinity;
  const role = card.meta?.secondary_target?.role;
  for (const t of opts) {
    const found = game.board.find(t.id);
    if (!found?.card) continue;
    const missing = Math.max(0, (Number(found.card.max_hp) || 0) - (Number(found.card.hp) || 0));
    const score = role === "protector" ? aiCardValue(found.card) : aiCardValue(found.card) - missing * 0.3;
    if (score > bestScore) { bestScore = score; best = t; }
  }
  return best;
}

function aiActionKey(a) {
  return [a.kind, a.idx ?? "-", a.r ?? "-", a.c ?? "-", a.slot ?? "-",
    a.ar ?? "-", a.ac ?? "-", a.tr ?? "-", a.tc ?? "-",
    a.targetId ?? "-", a.blueprintId ?? "-", a.meatId ?? "-"].join("|");
}
function aiCanAttackAfterExcavate(r, c, slot, playerNum) {
  const sim = aiSimulatedBoard();
  const cell = sim.cell(r, c);
  const attacker = cell[slot] || cell.unit || cell.building;
  if (!attacker || !(Number(attacker.attack_chances) > 0)) return false;
  // 굴착은 이동기회를 소모하지 않으므로 이미 이동한 경우에만 공격 가능하다.
  return Rules.attackTargets(sim, r, c, playerNum).length > 0;
}
function aiCollectActions() {
  const p = game.currentPlayer();
  if (!p) return [];
  const actions = [];
  const push = (a) => {
    if (!a) return;
    a.score = Number(a.score) || 0;
    a.key = aiActionKey(a);
    if (AI.used.has(a.key)) return;
    actions.push(a);
  };
  const front = Rules.frontRow(p.number);
  const noise = () => (AI.difficulty === "easy" ? Math.random() * 12 : 0);

  p.hand.forEach((card, idx) => {
    if (card.category === Category.MAGIC) {
      if (card.meta?.magic_type === "delayed_global") {
        push({ kind: "magic", idx, targetId: null, secondaryId: null, card, score: 12 + noise() });
      } else if (card.meta?.magic_type === "bonus_draw") {
        const spec = card.meta.bonus_draw || {};
        const turns = Math.max(1, Number(spec.turns ?? card.meta.draw_turns ?? 1));
        const count = Math.max(1, Number(spec.count ?? card.meta.draw_count ?? 1));
        push({ kind: "magic", idx, targetId: null, secondaryId: null, card,
          score: 5 + turns * count + noise() });
      } else if (card.meta?.magic_type === "summon") {
        for (const [r, c] of game.summonTargets(card)) {
          push({ kind: "summon", idx, r, c, card,
            score: aiSummonScore(card.meta.summon_as, r, c, p.number) +
              (card.meta?.summon_on === "unboarded_mobile_fortress" ? 8 : 0) + noise() });
        }
      } else if (card.meta?.space_target === true) {
        for (const [r, c] of Rules.spaceTargets(game, card, p.number)) {
          const spaceScore = card.meta.space_effect?.kind === "tree_row"
            ? 8 + Rules.spaceTargets(game, card, p.number).filter(([rr]) => rr === r).length * 1.5
            : (card.meta.space_effect?.kind === "heal_area" ? 6 : 4);
          push({ kind: "space", idx, r, c, card, score: spaceScore + noise() });
        }
      } else {
        for (const t of Rules.magicTargets(game, card, p.number)) {
          const found = game.board.find(t.id);
          let secondaryId = null;
          if (game.magicNeedsSecondary(idx)) {
            const opts = game.secondaryMagicTargets(idx);
            if (!opts.length) continue;
            const secondary = aiChooseSecondary(card, opts);
            if (secondary) secondaryId = secondary.id;
          }
          push({ kind: "magic", idx, r: t.r, c: t.c, targetId: t.id, secondaryId, card,
            score: aiMagicScore(card, found?.card, p.number) + noise() });
        }
      }
      return;
    }
    if (isTreeCard(card)) {
      for (const [r, c] of game.treeSummonTargets(card)) {
        push({ kind: "summonHand", idx, r, c, card,
          score: aiSummonScore(getTreeConfig(card) || card, r, c, p.number) + 3 + noise() });
      }
      return;
    }
    for (let c = 0; c < COLS; c++) {
      const [ok] = Rules.canPlace(game.board, card, front, c, p.number, false);
      if (!ok) continue;
      let score = 8 + aiCardValue(card) * 2 + (card.category === Category.UNIT ? 2 : 0);
      if (AI.difficulty === "easy") score = Math.random() * 12;
      push({ kind: "place", idx, r: front, c, card, score });
    }
  });

  for (const entry of aiOwnEntries(p.number)) {
    const { card, r, c, slot } = entry;
    const noise = () => (AI.difficulty === "easy" ? Math.random() * 12 : 0);
    if (card.category === Category.UNIT
      ? card.behavior !== BehaviorType.HEALER && card.behavior !== BehaviorType.SPIRIT
      : hasBuildingAct(card)) {
      for (const [ar, ac] of Rules.attackTargets(game.board, r, c, p.number)) {
        const target = aiChooseAttackTarget(card, ar, ac, p.number);
        if (!target) continue;
        push({ kind: "attack", r, c, slot, ar, ac, targetId: target.id, card,
          score: aiAttackScore(card, target, r, c, game.board, p.number) + noise() });
      }
    }
    for (const [mr, mc] of Rules.moveTargets(game.board, r, c, p.number, slot)) {
      push({ kind: "move", r, c, slot, mr, mc, card,
        score: aiMoveScore(card, r, c, mr, mc, p.number) + noise() });
    }
    for (const spec of activeEffectSpecs(card)) {
      if (!canPayActiveCost(card, spec.cost)) continue;
      if (spec.id === "promote") {
        push({ kind: "promote", r, c, slot, card, score: 35 + noise() });
      } else if (spec.id === "hook_execute") {
        for (const t of game.hookExecuteTargets(r, c)) {
          push({ kind: "hook_execute", r, c, slot, targetId: t.id, card,
            score: 30 + aiCardValue(t.card) * 1.5 + noise() });
        }
      } else if (spec.id === "fortress_fuse") {
        for (const t of game.fortressFuseTargets(card.id)) {
          push({ kind: "fortress_fuse", r, c, slot, targetId: t.id, card,
            score: 45 + noise() });
        }
      } else if (spec.id === "ent_swarm") {
        const trees = game.entSwarmTargets(r, c);
        if (trees.length >= 3) {
          push({ kind: "ent_swarm", r, c, slot, card,
            score: 20 + trees.length * 2 + noise() });
        }
      } else if (spec.id === "heal" || spec.id === "repair") {
        const kind = spec.id === "heal" ? "heal" : "repair";
        const meta = kind === "heal" ? card.meta?.heal_on_attack : card.meta?.repair_on_attack;
        const amount = Number(meta?.value) || 0;
        const targets = Rules.activeSupportTargets(game.board, r, c, p.number, kind);
        for (const [tr, tc] of targets) {
          const tcell = game.board.cell(tr, tc);
          const ally = [tcell.unit, tcell.building]
            .filter((x) => x && x.owner === p.number && (Number(x.max_hp) || 0) > (Number(x.hp) || 0))
            .sort((a, b) => (b.max_hp - b.hp) - (a.max_hp - a.hp))[0];
          if (!ally) continue;
          const missing = Number(ally.max_hp) - Number(ally.hp);
          push({ kind, r, c, slot, tr, tc, targetId: ally.id, card,
            score: Math.min(missing, Math.max(1, amount)) * 3 + noise() });
        }
      } else if (spec.id === "control") {
        const value = Number(card.meta?.control?.value) || 0;
        const score = card.meta?.control?.id === "extra_action" ? 12 : 6 + value * 2;
        push({ kind: "control", r, c, slot, card, score: score + noise() });
      } else if (spec.id === "spin") {
        let gain = 0;
        for (const [dr, dc] of DIR_ORTHO) {
          const nr = r + dr, nc = c + dc;
          if (!game.board.inBounds(nr, nc)) continue;
          const tcell = game.board.cell(nr, nc);
          for (const t of [tcell.unit, tcell.building]) {
            if (t) gain += t.owner === p.number ? -aiCardValue(t) * 0.8 : aiCardValue(t) * 0.5;
          }
        }
        if (gain > 0 || AI.difficulty === "easy") {
          push({ kind: "spin", r, c, slot, card, score: gain + noise() });
        }
      } else if (spec.id === "excavate") {
        // 이동기회를 굴착에 쓰므로 굴착 직후 공격 가능한 적이 없으면 의미가 없다.
        if (!aiCanAttackAfterExcavate(r, c, slot, p.number)) continue;
        for (const [tr, tc] of excavateTargetCells(game.board, r, c, p.number, slot)) {
          const dst = game.board.cell(tr, tc);
          if (dst.unit || dst.building || dst.ash) continue;
          const bonus = excavateRowBonus(card, tr);
          push({ kind: "excavate", r, c, slot, tr, tc, card,
            score: 2 + bonus * 1.5 + noise() });
        }
      } else if (spec.id === "grab") {
        for (const t of game.grabUnitTargets(card.id)) {
          const victim = game.board.find(t.id)?.card;
          for (const [dr, dc] of game.grabTargets(card.id, t.id)) {
            const ownFront = Rules.frontRow(p.number);
            push({ kind: "grab", r, c, grabberId: card.id, enemyId: t.id, tr: dr, tc: dc, card,
              score: 6 + aiCardValue(victim) * 1.5 + (3 - Math.abs(dr - ownFront)) + noise() });
          }
        }
      } else if (spec.id === "corpse_feast") {
        for (const meat of game.corpseFeastTargets(card.id)) {
          const gain = Math.max(0, innateStat(meat, "atk")) + Math.max(0, innateStat(meat, "hp"));
          push({ kind: "corpse_feast", r, c, slot, meatId: meat.id, card, score: 10 + gain * 1.2 + noise() });
        }
      } else if (spec.id === "reconstruct") {
        const cards = game.reconstructableCards(card.id);
        if (cards.length) {
          push({ kind: "reconstruct", r, c, slot, blueprintId: cards[0].id, card,
            score: 18 + noise() });
        }
      } else if (spec.id === "temple_growth") {
        for (const entry of aiOwnEntries(p.number)) {
          const target = entry.card;
          if (!isTreeCard(target) || Number(target.meta?.tree_stage || 0) >= 3) continue;
          push({ kind: "temple_growth", r, c, slot, targetId: target.id, card,
            score: 11 + aiCardValue(target) * 0.5 + noise() });
        }
      } else if (spec.id === "temple_summon") {
        for (let tr = 0; tr < ROWS; tr++) {
          for (let tc = 0; tc < COLS; tc++) {
            if (!game.canPlaceEffectTree(tr, tc)) continue;
            push({ kind: "temple_summon", r, c, slot, tr, tc, card,
              score: 8 + (tr === front ? 2 : 0) + noise() });
          }
        }
      } else if (spec.id === "temple_extra_action") {
        for (const entry of aiOwnEntries(p.number)) {
          const target = entry.card;
          if (!target || target.category !== Category.UNIT) continue;
          push({ kind: "temple_extra_action", r, c, slot, targetId: target.id, card,
            score: 10 + noise() });
        }
      } else if (spec.id === "dismantle") {
        for (const t of game.dismantleTargets(r, c)) {
          push({ kind: "dismantle", r, c, slot, targetId: t.id, card,
            score: 8 + noise() });
        }
      } else if (spec.id === "priest_spirit_summon") {
        for (const t of game.priestSummonTargets(r, c)) {
          push({ kind: "priest_spirit_summon", r, c, slot, targetId: t.id, card,
            score: 12 + noise() });
        }
      } else if (spec.id === "priest_return_grant") {
        for (const t of game.priestReturnTargets(r, c)) {
          push({ kind: "priest_return_grant", r, c, slot, targetId: t.id, card,
            score: 11 + noise() });
        }
      } else if (spec.id === "butcher_dismantle") {
        for (const t of game.butcherDismantleTargets(r, c)) {
          push({ kind: "butcher_dismantle", r, c, slot, targetId: t.id, card,
            score: 10 + noise() });
        }
      } else if (spec.id === "priest_heal") {
        for (const t of game.priestHealTargets(r, c)) {
          const cell = game.board.cell(t.r, t.c);
          const target = cell.unit?.id === t.id ? cell.unit : cell.building;
          if (!target) continue;
          const missing = Number(target.max_hp) - Number(target.hp);
          push({ kind: "priest_heal", r, c, slot, targetId: t.id, card,
            score: 6 + missing * 2 + noise() });
        }
      }
    }
  }
  return actions;
}

// 상 난이도: 행동 적용 후 보드 평가 + 상대의 즉시 최고 응수를 페널티로 반영한다.
function aiEvaluateHard(action) {
  const sim = aiSimulatedBoard();
  const foe = AI.player === 1 ? 2 : 1;
  if (action.kind === "attack") {
    const srcCell = sim.cell(action.r, action.c);
    const attacker = srcCell.unit || srcCell.building;
    const tcell = sim.cell(action.ar, action.ac);
    const target = tcell.unit?.id === action.targetId ? tcell.unit : tcell.building;
    if (attacker && target) {
      const dmg = Math.max(0, Number(attacker.atk) || 0);
      if (dmg >= (Number(target.defense) || 0) + (Number(target.hp) || 0)) {
        if (tcell.unit?.id === target.id) tcell.unit = null;
        else tcell.building = null;
      } else {
        target.hp = Math.max(0, (Number(target.hp) || 0) - Math.max(0, dmg - (Number(target.defense) || 0)));
        target.defense = Math.max(0, (Number(target.defense) || 0) - dmg);
      }
    }
  } else if (action.kind === "move") {
    const key = action.slot === "building" ? "building" : "unit";
    sim.cell(action.r, action.c)[key] = null;
    sim.cell(action.mr, action.mc)[key] = action.card;
  } else if (action.kind === "excavate") {
    const srcCell = sim.cell(action.r, action.c);
    const attacker = srcCell[action.slot] || srcCell.unit || srcCell.building;
    if (attacker) {
      const bonus = excavateRowBonus(action.card, action.tr);
      attacker.meta.pending_attack_boost = bonus;
    }
  } else if (["place", "summonHand", "summon", "space"].includes(action.kind)) {
    const cell = sim.cell(action.r, action.c);
    if (!cell.unit && !cell.building) {
      cell[action.card.category === Category.BUILDING ? "building" : "unit"] = { ...action.card };
    }
  } else if (action.kind === "magic") {
    if (action.r !== undefined && action.c !== undefined) {
      const tcell = sim.cell(action.r, action.c);
      const target = tcell.unit?.id === action.targetId ? tcell.unit
        : (tcell.building?.id === action.targetId ? tcell.building : null);
      if (target) {
        const spell = action.card.meta?.spell;
        const v = Number(action.card.meta?.spell_value) || 0;
        if (["damage_hp", "destroy_unit", "destroy_building", "slaughter_grant"].includes(spell)) {
          target.hp = Math.max(0, (Number(target.hp) || 0) - Math.max(1, v));
        }
        if (["heal_hp", "heal_area"].includes(spell)) {
          target.hp = Math.min(Number(target.max_hp) || Number(target.hp), Number(target.hp) + v);
        }
        if (spell === "buff_atk") target.atk = Number(target.atk) + v;
        if (spell === "race_buff" && action.card.meta?.stat === "defense") target.defense = Number(target.defense) + v;
      }
    }
  }
  const after = aiBoardScore(sim, AI.player);
  let reply = 0;
  for (const entry of aiEntriesOnBoard(sim, foe)) {
    for (const [r, c] of Rules.attackTargets(sim, entry.r, entry.c, foe)) {
      const tcell = sim.cell(r, c);
      const victim = [tcell.unit, tcell.building]
        .find((x) => x && x.owner === AI.player);
      if (!victim) continue;
      const dmg = Math.max(0, (Number(entry.card.atk) || 0) - (Number(victim.defense) || 0));
      const kill = dmg >= (Number(victim.hp) || 0);
      reply = Math.max(reply, dmg * 1.2 + (kill ? aiCardValue(victim) * 3 : 0));
    }
  }
  return action.score * 0.35 + after * 0.8 - reply * 0.9;
}
function aiChooseAction() {
  let actions = aiCollectActions();
  if (!actions.length) return null;
  if (AI.difficulty === "easy") return aiRandom(actions);
  if (AI.difficulty === "hard") {
    actions = actions.map((a) => Object.assign(a, { finalScore: aiEvaluateHard(a) }));
    actions.sort((a, b) => b.finalScore - a.finalScore);
    const top = actions.slice(0, Math.min(3, actions.length));
    let roll = Math.random() * top.reduce((sum, a) => sum + Math.max(0, a.finalScore) + 1, 0);
    for (const a of top) {
      roll -= Math.max(0, a.finalScore) + 1;
      if (roll <= 0) return a;
    }
    return top[0];
  }
  actions.sort((a, b) => b.score - a.score);
  return actions[0];
}

function aiExecuteAction(a) {
  let res = [false, ""];
  try {
    switch (a.kind) {
      case "place": res = game.place(a.idx, a.r, a.c); break;
      case "summonHand": res = game.summonFromHand(a.idx, a.r, a.c); break;
      case "summon": res = game.summon(a.idx, a.r, a.c); break;
      case "space": res = game.useSpaceMagic(a.idx, a.r, a.c); break;
      case "magic": res = game.useMagic(a.idx, a.targetId, a.secondaryId); break;
      case "move": res = game.move(a.r, a.c, a.slot, a.mr, a.mc); break;
      case "attack": res = game.attack(a.r, a.c, a.slot, a.ar, a.ac, a.targetId); break;
      case "heal": res = game.activeHeal(a.r, a.c, a.slot, a.tr, a.tc, a.targetId); break;
      case "repair": res = game.activeRepair(a.r, a.c, a.slot, a.tr, a.tc); break;
      case "control": res = game.useControl(a.r, a.c); break;
      case "spin": res = game.spin(a.r, a.c, a.slot); break;
      case "excavate": res = game.activeExcavate(a.r, a.c, a.tr, a.tc); break;
      case "grab": res = game.grab(a.grabberId, a.enemyId, a.tr, a.tc); break;
      case "promote": res = game.promoteUnit(a.card); break;
      case "hook_execute": res = game.activeHookExecute(a.r, a.c, a.targetId); break;
      case "fortress_fuse": res = game.activeFortressFuse(a.card.id, a.targetId); break;
      case "ent_swarm": res = game.activeEntSwarm(a.r, a.c); break;
      case "corpse_feast": res = game.activeCorpseFeast(a.card.id, a.meatId); break;
      case "reconstruct": res = game.reconstructFromGraveyard(a.card.id, a.blueprintId); break;
      case "temple_growth": res = game.activeTempleGrowTree(a.r, a.c, a.targetId); break;
      case "temple_summon": res = game.activeTempleSummonTree(a.r, a.c, a.tr, a.tc); break;
      case "temple_extra_action": res = game.activeTempleGrantExtraAction(a.r, a.c, a.targetId); break;
      case "priest_spirit_summon": res = game.activePriestSummonSpirit(a.r, a.c, a.targetId); break;
      case "priest_return_grant": res = game.activePriestReturn(a.r, a.c, a.targetId); break;
      case "priest_heal": res = game.activePriestHeal(a.r, a.c, a.targetId); break;
      case "butcher_dismantle": res = game.activeButcherDismantle(a.r, a.c, a.targetId); break;
      case "dismantle": res = game.activeDismantle(a.r, a.c, a.targetId); break;
      default: res = [false, "알 수 없는 AI 행동"];
    }
  } catch (err) {
    console.error("AI action error:", err);
    res = [false, String(err)];
  }
  AI.used.add(a.key); // 실패한 수는 같은 턴에 반복하지 않는다.
  if (res && res[0]) {
    game.log(`AI [${AI_LABEL[AI.difficulty]}]: ${res[1] || a.kind}`);
    game.clearView();
    game.checkWin();
    renderAll();
  }
  return Boolean(res && res[0]);
}
async function aiTakeTurn(token) {
  const p = game.currentPlayer();
  const wasDraw = game.phase === Phase.DRAW;
  game.clearView();
  while (wasDraw && game.phase === Phase.DRAW && token === AI.token) {
    const cat = aiChooseDraw(p);
    if (!cat) break;
    game.chooseDraw(cat);
    game.log(`AI [${AI_LABEL[AI.difficulty]}]: ${cat} 더미 드로우`);
  }
  if (wasDraw) {
    renderAll();
    await aiWait(token);
  }
  const maxActions = AI.difficulty === "hard" ? 14 : AI.difficulty === "normal" ? 9 : 5;
  let count = 0;
  while (count < maxActions && token === AI.token && aiIsTurn()) {
    game.checkWin();
    if (game.winner !== null) return;
    if (AI.difficulty === "easy" && count >= 2 && Math.random() < 0.35) break;
    const action = aiChooseAction();
    if (!action) break;
    if (aiExecuteAction(action)) count++;
    await aiWait(token);
  }
  if (token === AI.token && aiIsTurn()) {
    game.log(`AI: 턴 종료 (${count}개 행동)`);
    game.endTurn();
  }
}
function maybeRunAI() {
  if (!aiIsTurn() || AI.running) return;
  AI.running = true;
  AI.used.clear();
  const token = ++AI.token;
  AI.scheduleTimer = setTimeout(async () => {
    AI.scheduleTimer = null;
    try {
      await aiTakeTurn(token);
    } catch (err) {
      console.error("AI turn error:", err);
      game.log("AI가 행동 중 오류가 발생해 턴을 종료합니다.");
      if (token === AI.token && aiIsTurn()) game.endTurn();
    }
    AI.running = false;
  }, AI.delay || 0);
}
