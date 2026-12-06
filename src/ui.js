/* Card Chess ? ?? ???? ?? ?? */

let gameModePick = "ai";
let aiDifficultyPick = "normal";
let p1RacePick = "slaughter_orc";
let p2RacePick = "treelord_elf";

function showDetail(card) {
  selectedDetailCard = card || null;
  if (!card) {
    dom.detailBox.textContent =
      "카드를 클릭하면 상세가 표시됩니다.\n우클릭 / Esc / 빈칸: 선택 취소\n공존 칸: 저격/특수효과로 유닛 직접 지정 가능";
    return;
  }
  const lines = [`이름: ${card.name}  |  종류: ${card.category}  |  ID: ${card.id}`];
  if (card.category === Category.UNIT || card.category === Category.BUILDING) {
    lines.push(`ATK: ${card.atk}  /  HP: ${card.hp}/${card.max_hp}  /  DEF: ${card.defense}/${card.max_defense}`);
    lines.push(`고유: ATK ${innateStat(card,"atk")}  /  HP ${innateStat(card,"hp")}  /  DEF ${innateStat(card,"defense")}`);
    const action = actionCapacity(card);
    lines.push(`행동력: 기본 ${action.basic} + 추가 ${action.extra} = ${action.total} (이동기회+공격기회)`);
    lines.push(`현재 이동기회: ${card.move_chances}  /  공격기회: ${card.attack_chances}`);
    const behavior = boardingBehavior(card);
    if (behavior) lines.push(`행동: ${BEHAVIOR_LABEL[behavior] || behavior}${isBoardedFortress(card) ? " (탑승)" : ""}`);
    if (card.building_type) {
      const label = isTreeCard(card) && card.building_type === BuildingType.NORMAL
        ? PassiveEffect.FOREST : card.building_type;
      lines.push(`건물: ${label}`);
    }
    if (isTreeCard(card) && Number(card.meta.tree_stage || 1) < 3) {
      const stageNum = Number(card.meta.tree_stage || 1);
      lines.push(`성장 상태: ${treeStageLabel(getTreeConfig(card), stageNum) || "-"}`);
      if (card.meta.tree_stage_turn) lines.push(`단계 등장 턴: ${card.meta.tree_stage_turn}`);
    }
    if (card.meta?.reconstruct) {
      const used = reconstructUsedCount(card);
      const limit = reconstructLimit(card);
      const state = limit === Infinity ? "횟수 제한 없음" : `${Math.max(0, limit - used)}/${limit}회 남음`;
      lines.push(`재건설: ${state} (자신 칸, 묘지의 아군 건물)`);
    }
  } else {
    const mt = card.meta?.magic_type || "normal";
    const mtLabel = {
      normal: "일반 마법", summon: "소환 마법", space_summon: "공간마법, 소환마법",
      bonus_draw: "보너스 드로우 마법", seal: "봉인 마법",
    }[mt] || mt;
    lines.push(`마법종류: ${mtLabel}${card.meta?.space_target ? " (공간 지정)" : ""}`);
    lines.push(`취급: ${magicEffectKind(card) === "active" ? "액티브 효과" : "패시브 효과 부여"}`);
    if (card.meta?.magic_type === "bonus_draw") {
      const spec = card.meta.bonus_draw || {};
      const turns = Math.max(1, Number(spec.turns ?? card.meta.draw_turns ?? 1));
      const count = Math.max(1, Number(spec.count ?? card.meta.draw_count ?? 1));
      lines.push(`보너스 드로우: 다음 ${turns}번의 자신의 드로우 페이즈에 카드 ${count}장씩 추가`);
    }
    if (card.meta?.summon_as) lines.push(`소환시: 자신을 ${card.meta.summon_as.name || "카드"}로 변경`);
    if (card.meta?.space_effect) {
      const label = {
        heal_area: "광역 치유", damage_area: "광역 피해",
        tree_row: "선택한 행의 빈칸 전체에 씨앗 나무 소환",
      }[card.meta.space_effect.kind] || card.meta.space_effect.kind;
      lines.push(`공간 지정 효과: ${label}`);
    }
    if (card.meta?.secondary_target) lines.push("보조 대상: 아군 유닛 1장");
  }
  lines.push(`종족: ${RACES[card.race] || card.race}${card.owner ? `  |  소유자: P${card.owner}` : ""}`);
  lines.push(`효과: ${card.effect || "-"}`);
  if (card.meta?.guard_trees) lines.push("나무 보호: 같은 열의 아군 나무를 보호");
  if (card.meta?.stealth_while_housed) lines.push("수용 은신: 수용된 상태에서 은신");
  if (card.meta?.limited_stealth) lines.push("제한 은신: 공격 시까지 은신");
  if (card.meta?.boarding_effects) lines.push(`탑승 효과: ${card.meta.boarding_effects.join(", ")}`);
  if (card.meta?.no_attack) lines.push("공격 불가: 일반 공격 사용 불가");
  if (card.meta?.hero) lines.push("영웅: 프로모션으로만 특수 소환, 카드 소진 판정 제외");
  if (card.meta?.mutated) lines.push(`변이된 유닛: 원본(${card.meta.mutated_from || "-"})의 이름/효과 무시, 카드 소진 판정 제외`);
  if (card.meta?.control) {
    const controlText = card.meta.control.id === "extra_action"
      ? `추가 행동력(이동기회+공격기회)+${Number(card.meta.control.value) || 0}`
      : `체력 ${Number(card.meta.control.value) || 0} 회복`;
    lines.push(`조종: ${controlText} (탑승 중 아군 턴당 1회)`);
  }
  const activeSpecs = activeEffectSpecs(card);
  if (activeSpecs.length) {
    lines.push(`액티브: ${activeSpecs.map((s) => `${s.label}(${ACTIVE_COST_LABEL[s.cost] || s.cost})`).join(", ")}`);
  }
  if (card.meta?.dismantle) lines.push("해체: 아군 고기 1장을 파괴 (턴당 1회)");
  if (isMeat(card)) lines.push(`고기: 트리거 ${card.meta?.meat_trigger_name || "-"}의 고유 ATK/HP (${card.atk}/${card.hp}), 석상 행동규칙`);
  if (hasReturn(card)) lines.push("귀환: 파괴/처치 시 그 자리에 고유효과 없는 나무(씨앗) 소환");
  if (card.meta?.return_on_kill) lines.push("귀환 발동: 이 유닛이 파괴한 적에게 귀환 발동 (나무는 아군 소유)");
  if (card.meta?.priest_return_grant) lines.push("귀환 부여: 사거리 내 아군 유닛/건물 1장 (중복 불가)");
  if (card.meta?.priest_heal) lines.push(`사제 치유: 필드 아군 1장 HP+${Number(card.meta.priest_heal.value) || 0}`);
  if (card.meta?.butcher_dismantle) lines.push(`푸줏간 해체: 아군 고기 파괴 후 ${card.meta.butcher_dismantle.stat === "max_hp" ? "HP" : "ATK"} 부여`);
  if (card.meta?.slaughter_on_ally_death) lines.push("오크 푸줏간: 적에게 죽은 아군 유닛을 아군 소유 고기로 도살");
  if (hasEffectiveSafetyFirst(card)) lines.push("안전제일: 유닛 공격 대상 지정 불가 (비지정 피해는 가능)");
  if (demolitionValue(card) > 0) lines.push(`철거 +${demolitionValue(card)}: 건물에 추가 피해`);
  if (hasKeyword(card, "rampage") || hasKeyword(card, "폭주")) lines.push("폭주: 아군 안전제일 제거, 철거 피해를 유닛에게도 적용");
  if (hasAdvance(card)) lines.push("전진: 같은 열에서 플레이어 기준 앞 방향 1칸만 이동");
  if (hasSiege(card)) lines.push("공성: 건물만 공격 가능");
  if (hasOverkill(card)) lines.push("압살: 적 처치 후 그 자리가 비어 있으면 그 칸으로 이동");
  if (card.meta?.excavate && isBoardedFortress(card)) {
    lines.push(`굴착: 추가 소모 없이 대상 행에 따라 임시 ATK+1~+4 (다음 공격 1회, 중첩 불가)`);
  }
  if (Number(card.meta?.pending_attack_boost || 0) > 0) {
    lines.push(`굴착 임시 공격력 +${Number(card.meta.pending_attack_boost)} (다음 공격까지)`);
  }
  if (card.meta?.pacifist) lines.push("평화주의자: 전투 안 한 자신의 턴 종료 시 ATK/DEF +1");
  const granted = card.meta?.granted_effects || [];
  const field = card.meta?.field_effects || [];
  if (granted.length) lines.push(`영구 부여: ${granted.map((e) => `${effectLabel(e)} ← ${e.source_name || "카드"}`).join(", ")}`);
  if (field.length) lines.push(`필드 버프: ${field.map((e) => `${effectLabel(e)} ← ${e.source_name || "카드"}`).join(", ")}`);
  if (card.meta?.field_buff) lines.push(`필드 버프 출처: ${effectLabel(card.meta.field_buff)} (필드에 있어야 유지)`);
  const stanceSpec = defensiveStanceSpec(card);
  if (stanceSpec) lines.push(`방어태세 규칙: 임시 DEF+${stanceSpec.value} (상대 턴 시작, ${stanceSpec.trigger})`);
  const stances = card.meta?.defensive_stances || [];
  if (stances.length) {
    lines.push(`방어태세: 임시 DEF 남은량 ${stances.map((s) => s.remaining).join(", ")} (상대 턴 종료 시 정리)`);
  }
  const protections = card.meta?.protection_effects || [];
  if (protections.length) {
    lines.push(`보호됨: ${protections.map((e) => e.source_name || "유닛").join(", ")} (전투 피해 대신 수신)`);
  }
  if (isPowerless(card)) {
    lines.push(`무기력: 공격 불가${card.meta.powerless_until_turn ? ` (${card.meta.powerless_until_turn}턴 종료까지)` : ""}`);
  }
  if (card.meta?.effect_disabled) lines.push("효과 무력화: 이 카드가 내는 필드 버프가 무력화됨");
  if (card.meta?.rejects_field_buffs) lines.push("부여 효과 무력화: 이 카드에 대한 부여 효과가 무력화됨");
  const pos = game.board.find(card.id);
  if (pos) {
    const cell = game.board.cell(pos.r, pos.c);
    if (cell.unit && cell.building) {
      lines.push(`공존(${cell.coexist_mode || "housing"}): 건물=${cell.building.name}, 유닛=${cell.unit.name}`);
    }
  }
  dom.detailBox.textContent = lines.join("\n");
}

function showWinModal(desc) {
  dom.winModalDesc.textContent = desc;
  dom.winModal.classList.remove("hidden");
}

function askTargetModal(title, desc, options) {
  return new Promise((resolve) => {
    dom.targetModalTitle.textContent = title;
    dom.targetModalDesc.textContent = desc;
    dom.targetList.innerHTML = "";
    const close = (val) => {
      dom.targetModal.classList.add("hidden");
      resolve(val);
    };
    for (const opt of options) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.textContent = opt.label;
      btn.onclick = () => close(opt.id);
      dom.targetList.appendChild(btn);
    }
    dom.btnCancelTarget.onclick = () => close(null);
    dom.targetModal.classList.remove("hidden");
  });
}

function selectedActiveCard() {
  const pos = game.view?.selectedPos;
  if (!pos) return null;
  const cell = game.board.cell(pos[0], pos[1]);
  let card = cell[game.view.selectedSlot || "unit"];
  if (card?.category === Category.UNIT && cell.building &&
      cell.building.boarded_unit_id === card.id && !canUseControl(card)) card = cell.building;
  return card;
}

function usableActiveSpecs(card) {
  if (!card || card.owner !== game.currentPlayer()?.number) return [];
  return activeEffectSpecs(card).filter((s) => canPayActiveCost(card, s.cost));
}

function activeEffectCandidates(pos) {
  if (!pos || !game?.board) return [];
  const cell = game.board.cell(pos[0], pos[1]);
  const out = [];
  const seen = new Set();
  const consider = (card, slot) => {
    if (!card || seen.has(card.id)) return;
    let actor = card;
    let actorSlot = slot;
    // 탑승 유닛이 조종을 못 쓰면 기존 동작대로 건물의 액티브 효과를 대신 사용한다.
    if (card.category === Category.UNIT && cell.building &&
        cell.building.boarded_unit_id === card.id && !canUseControl(card)) {
      actor = cell.building;
      actorSlot = "building";
    }
    if (!actor || seen.has(actor.id)) return;
    const specs = usableActiveSpecs(actor);
    if (specs.length === 0) return;
    seen.add(actor.id);
    out.push({ card: actor, slot: actorSlot, specs });
  };
  consider(cell.unit, "unit");
  consider(cell.building, "building");
  return out;
}

function renderAll() {
  if (game.players.length < 2) return;
  const p = game.currentPlayer();
  const phaseLabel = game.phase === Phase.DRAW
    ? "드로우 페이즈 - 더미 선택"
    : (game.drawDoneThisTurn ? "플레이 페이즈" : "플레이 페이즈");
  const aiTag = AI.enabled && p.number === AI.player ? ` [AI·${AI_LABEL[AI.difficulty]}]` : "";
  dom.statusText.textContent = `Turn ${game.turnNumber} | P${p.number} (${RACES[p.race]})${aiTag} | ${phaseLabel}`;
  const need = game.board.winThreshold();
  dom.p1Score.textContent = `P1 점령: ${game.board.countOwned(1)}/${need}`;
  dom.p2Score.textContent = `P2 점령: ${game.board.countOwned(2)}/${need}`;

  // Draw buttons
  const drawBtns = [
    [dom.drawUnit, "unit", "유닛"],
    [dom.drawBuilding, "building", "건물"],
    [dom.drawMagic, "magic", "마법"],
  ];
  for (const [btn, cat, label] of drawBtns) {
    const n = p.decks[cat].length;
    btn.textContent = `${label} 더미 (${n})`;
    const canDraw = game.phase === Phase.DRAW && game.winner === null && n > 0 &&
      (!game.drawDoneThisTurn || Number(game.currentPlayer().bonus_draws_remaining || 0) > 0);
    btn.disabled = !canDraw;
  }

  // Mode highlight
  const modeMap = {
    spin: dom.btnActive,
    active_spin: dom.btnActive,
    active_excavate: dom.btnActive,
    grab_select: dom.btnActive,
    grab_dest: dom.btnActive,
    active_heal: dom.btnActive,
    active_repair: dom.btnActive,
    active_hook_execute: dom.btnActive,
    active_fortress_fuse: dom.btnActive,
    control: dom.btnActive,
    move: dom.btnMove,
    attack: dom.btnAttack,
    magic: dom.btnMagic,
    summon: dom.btnMagic,
    space: dom.btnMagic,
    unboard: dom.btnUnboard,
  };
  for (const btn of [dom.btnMove, dom.btnAttack, dom.btnActive, dom.btnMagic, dom.btnUnboard]) {
    btn.classList.remove("active-mode");
  }
  const labelCard = selectedActiveCard();
  dom.btnActive.textContent = labelCard?.meta?.hero ? "영웅 효과" : "액티브 효과";
  if (game.view.actionMode && modeMap[game.view.actionMode]) {
    modeMap[game.view.actionMode].classList.add("active-mode");
  }

  renderBoard();
  renderHand();
  maybeRunAI();
}

function renderBoard() {
  dom.boardGrid.innerHTML = "";
  for (let r = 0; r < ROWS; r++) {
    for (let c = 0; c < COLS; c++) {
      const key = `${r},${c}`;
      const cellObj = game.board.cell(r, c);
      const div = document.createElement("div");
      div.className = "cell";
      if (game.view.selectedPos && game.view.selectedPos[0] === r && game.view.selectedPos[1] === c) {
        div.classList.add("selected");
      }
      if (game.view.greenCells.has(key)) div.classList.add("green");
      if (game.view.redCells.has(key)) div.classList.add("red");

      if (cellObj.ash) {
        div.classList.add("ash");
        const tag = document.createElement("div");
        tag.className = "ash-tag";
        tag.textContent = "잿더미";
        div.appendChild(tag);
      }

      const coord = document.createElement("div");
      coord.className = "cell-coord";
      coord.innerHTML = `<span>${r + 1},${c + 1}</span>` +
        (r === 0 ? '<span class="row-tag">P2 1행</span>' : (r === 3 ? '<span class="row-tag">P1 1행</span>' : ""));
      div.appendChild(coord);

      if (cellObj.building) {
        const b = cellObj.building;
        const box = document.createElement("div");
        box.className = `slot-box slot-building p${b.owner}`;
        const coexist = cellObj.unit ? `<span class="coexist-tag">[공존]</span>` : "";
        const buildingTag = b.meta?.reconstructed
          ? `<span class="coexist-tag">[특수소환]</span>`
          : "";
        box.innerHTML = `
          <div class="slot-name">B${b.owner}: ${b.name} ${coexist}${buildingTag}</div>
          <div class="slot-stats"><span>ATK ${b.atk}</span><span>HP ${b.hp}/${b.max_hp}</span><span>DEF ${b.defense}</span></div>
        `;
        box.addEventListener("click", (e) => {
          e.stopPropagation();
          onBoardClick(r, c, "building");
        });
        div.appendChild(box);
      }

      if (cellObj.unit) {
        const u = cellObj.unit;
        const box = document.createElement("div");
        box.className = `slot-box slot-unit p${u.owner}`;
        box.innerHTML = `
          <div class="slot-name">${cellObj.building ? "└ " : ""}U${u.owner}: ${u.name}</div>
          <div class="slot-stats"><span>ATK ${u.atk}</span><span>HP ${u.hp}/${u.max_hp}</span><span>DEF ${u.defense}</span></div>
        `;
        box.addEventListener("click", (e) => {
          e.stopPropagation();
          onBoardClick(r, c, "unit");
        });
        div.appendChild(box);
      }

      div.addEventListener("click", () => onBoardClick(r, c));
      div.addEventListener("contextmenu", (e) => {
        e.preventDefault();
        cancelSelection();
      });
      dom.boardGrid.appendChild(div);
    }
  }
}

function renderHand() {
  const p = game.currentPlayer();
  dom.handStrip.innerHTML = "";
  dom.handCount.textContent = `${p.hand.length}장`;
  if (p.hand.length === 0) {
    const empty = document.createElement("div");
    empty.className = "hand-empty";
    empty.textContent = "핸드 없음";
    dom.handStrip.appendChild(empty);
    return;
  }
  p.hand.forEach((card, i) => {
    const el = document.createElement("div");
    el.className = "hand-card" + (i === game.view.selectedHandIndex ? " selected" : "");
    const catLabel = card.category === Category.UNIT ? "유닛" : (card.category === Category.BUILDING ? "건물" : "마법");
    const statText = (card.category === Category.UNIT || card.category === Category.BUILDING)
      ? `ATK ${card.atk}  HP ${card.hp}  DEF ${card.defense}`
      : (card.meta?.magic_type === "bonus_draw" ? "보너스 드로우 마법"
        : (card.meta?.magic_type === "seal" ? "봉인 마법"
        : (card.meta?.magic_type === "summon" ? "소환 마법"
        : (card.meta?.space_target ? "공간 지정 마법" : "일반 마법"))));
    el.innerHTML = `
      <div class="hc-name">${card.name}</div>
      <div class="hc-cat">${catLabel} · ${RACES[card.race] || card.race}</div>
      <div class="hc-stat">${statText}</div>
    `;
    el.addEventListener("click", () => onHandClick(i));
    dom.handStrip.appendChild(el);
  });
}

// ---------- Interaction Handlers ----------
function cancelSelection(doLog = true) {
  game.clearView();
  if (doLog && game.players.length > 0) game.log("선택 취소");
  renderAll();
}

function previewPlace(card) {
  const p = game.currentPlayer();
  game.view.actionMode = "place";
  game.view.greenCells.clear();
  const fr = Rules.frontRow(p.number);
  for (let c = 0; c < COLS; c++) {
    const [ok] = Rules.canPlace(game.board, card, fr, c, p.number, false);
    if (ok) game.view.greenCells.add(`${fr},${c}`);
  }
}

function previewTreeSummon(card) {
  game.view.actionMode = "summon_hand";
  game.view.greenCells.clear();
  game.view.targetMap.clear();
  for (const [r, c] of game.treeSummonTargets(card)) {
    game.view.greenCells.add(`${r},${c}`);
  }
}

function previewMagic(card) {
  const p = game.currentPlayer();
  const mt = card.meta?.magic_type || "normal";
  game.view.greenCells.clear();
  game.view.targetMap.clear();
  if (mt === "bonus_draw") {
    game.view.actionMode = "no_target_magic";
    return;
  }
  if (mt === "summon") {
    game.view.actionMode = "summon";
    for (const [r, c] of game.summonTargets(card)) {
      game.view.greenCells.add(`${r},${c}`);
    }
  } else if (card.meta?.space_target === true) {
    game.view.actionMode = "space";
    for (const [r, c] of Rules.spaceTargets(game, card, p.number)) {
      game.view.greenCells.add(`${r},${c}`);
    }
  } else {
    game.view.actionMode = "magic";
    for (const t of Rules.magicTargets(game, card, p.number)) {
      const key = `${t.r},${t.c}`;
      game.view.greenCells.add(key);
      if (!game.view.targetMap.has(key)) game.view.targetMap.set(key, []);
      game.view.targetMap.get(key).push(t.id);
    }
  }
}

function onHandClick(idx) {
  if (game.winner !== null || aiBlocksInput()) return;
  const p = game.currentPlayer();
  game.clearView();
  game.view.selectedHandIndex = idx;
  const card = p.hand[idx];
  showDetail(card);
  if (game.phase === Phase.PLAY) {
    if (card.category === Category.MAGIC) previewMagic(card);
    else if (isTreeCard(card)) previewTreeSummon(card);
    else previewPlace(card);
  }
  renderAll();
}

function showSelectedTargets() {
  const pos = game.view.selectedPos;
  if (!pos) return;
  const p = game.currentPlayer();
  game.view.greenCells.clear();
  game.view.redCells.clear();
  for (const [mr, mc] of Rules.moveTargets(game.board, pos[0], pos[1], p.number, game.view.selectedSlot)) {
    game.view.greenCells.add(`${mr},${mc}`);
  }
  for (const [ar, ac] of Rules.attackTargets(game.board, pos[0], pos[1], p.number)) {
    game.view.redCells.add(`${ar},${ac}`);
  }
}

function selectedBoardActor() {
  const pos = game.view.selectedPos;
  if (!pos) return null;
  const cell = game.board.cell(pos[0], pos[1]);
  const actor = cell[game.view.selectedSlot || "unit"];
  return actor && actor.owner === game.currentPlayer().number ? actor : null;
}

function clearTargetHighlights() {
  game.view.greenCells.clear();
  game.view.redCells.clear();
  game.view.targetMap.clear();
}

function moveUnavailableReason(actor) {
  if (!actor) return "이동할 아군 카드를 먼저 선택하세요.";
  if (actor.category === Category.BUILDING) {
    if (actor.building_type === BuildingType.STATUE) return `${actor.name}: 석상은 이동할 수 없습니다.`;
    if (actor.building_type === BuildingType.FORTRESS) return `${actor.name}: 요새는 이동할 수 없습니다.`;
    if (actor.building_type === BuildingType.MOBILE_FORTRESS && !isBoardedFortress(actor)) {
      return `${actor.name}: 미 탑승 기동요새는 요새 규칙상 이동할 수 없습니다.`;
    }
  }
  if (actor.move_chances <= 0) return `${actor.name}: 이동기회가 없습니다.`;
  return null;
}

function attackUnavailableReason(actor) {
  if (!actor) return "공격할 아군 카드를 먼저 선택하세요.";
  if (isPowerless(actor)) return `${actor.name}: 무기력 상태라 공격할 수 없습니다.`;
  if (actor?.meta?.no_attack) return `${actor.name}: 공격할 수 없는 카드입니다.`;
  if (isSpirit(actor)) return `${actor.name}: 정령은 공격할 수 없습니다.`;
  if (actor.category === Category.BUILDING && actor.building_type === BuildingType.STATUE) {
    return `${actor.name}: 석상은 공격할 수 없습니다.`;
  }
  if (actor.attack_chances <= 0) return `${actor.name}: 공격기회가 없습니다.`;
  const behavior = boardingBehavior(actor);
  if (behavior === BehaviorType.RIDER && !actor.moved_this_turn) {
    return `${actor.name}: 기병 규칙상 이번 턴에 먼저 이동해야 공격할 수 있습니다.`;
  }
  return null;
}

function startMoveMode() {
  if (game.phase !== Phase.PLAY) { game.log("플레이 페이즈가 아닙니다."); return; }
  const actor = selectedBoardActor();
  const reason = moveUnavailableReason(actor);
  if (reason) {
    game.log(reason);
    clearTargetHighlights();
    renderAll();
    return;
  }
  clearTargetHighlights();
  const pos = game.view.selectedPos;
  const targets = Rules.moveTargets(game.board, pos[0], pos[1], game.currentPlayer().number, game.view.selectedSlot);
  if (targets.length === 0) {
    game.log(`${actor.name}: 이동할 수 있는 칸이 없습니다.`);
    renderAll();
    return;
  }
  for (const [r, c] of targets) game.view.greenCells.add(`${r},${c}`);
  game.view.actionMode = "move";
  game.log(`이동 모드: ${actor.name} - 초록 칸을 클릭하세요.`);
  renderAll();
}

function startAttackMode() {
  if (game.phase !== Phase.PLAY) { game.log("플레이 페이즈가 아닙니다."); return; }
  const actor = selectedBoardActor();
  const reason = attackUnavailableReason(actor);
  if (reason) {
    game.log(reason);
    clearTargetHighlights();
    renderAll();
    return;
  }
  clearTargetHighlights();
  const pos = game.view.selectedPos;
  const targets = Rules.attackTargets(game.board, pos[0], pos[1], game.currentPlayer().number);
  if (targets.length === 0) {
    game.log(`${actor.name}: 공격할 수 있는 대상이 없습니다.`);
    renderAll();
    return;
  }
  for (const [r, c] of targets) game.view.redCells.add(`${r},${c}`);
  game.view.actionMode = "attack";
  game.log(`공격 모드: ${actor.name} - 빨간 칸을 클릭하세요.`);
  renderAll();
}

function selectBoardCard(r, c, preferredSlot = null) {
  const p = game.currentPlayer();
  const cell = game.board.cell(r, c);
  const inspect = (card, slot) => {
    game.clearView();
    game.view.selectedPos = [r, c];
    game.view.selectedSlot = slot;
    game.view.actionMode = "inspect";
    showDetail(card);
    renderAll();
  };
  // 유닛/건물 박스를 직접 클릭한 경우: 해당 슬롯을 우선 선택한다.
  if (preferredSlot && cell[preferredSlot]) {
    const chosen = cell[preferredSlot];
    if (chosen.owner !== p.number) {
      inspect(chosen, preferredSlot);
      game.log(`상대 카드 상세: ${chosen.name}`);
      return;
    }
    game.clearView();
    game.view.selectedPos = [r, c];
    game.view.selectedSlot = preferredSlot;
    game.view.actionMode = "board";
    showSelectedTargets();
    showDetail(chosen);
    renderAll();
    return;
  }
  let card = null, slot = null;
  const boardingCoexist = cell.coexist_mode === "boarding" ||
    (cell.unit && cell.building && cell.building.boarded_unit_id === cell.unit.id);
  const boardingFocus = cell.building && cell.building.owner === p.number &&
    (boardingCoexist || hasBoardingEffects(cell.building));
  if (boardingFocus && cell.building) { card = cell.building; slot = "building"; }
  else if (cell.unit && cell.unit.owner === p.number) { card = cell.unit; slot = "unit"; }
  else if (cell.building && cell.building.owner === p.number) { card = cell.building; slot = "building"; }
  if (!card) {
    // 상대 공존 칸은 행동 대상이 아니지만, 탑승 칸이면 건물 상세를 우선 보여준다.
    const inspectBuilding = cell.building && (boardingCoexist || hasBoardingEffects(cell.building));
    inspect(inspectBuilding || cell.unit || cell.building,
      inspectBuilding || !cell.unit ? "building" : "unit");
    return;
  }
  game.clearView();
  game.view.selectedPos = [r, c];
  game.view.selectedSlot = slot;
  game.view.actionMode = "board";
  showSelectedTargets();
  showDetail(card);
  renderAll();
}

async function onBoardClick(r, c, preferredSlot = null) {
  if (game.winner !== null || aiBlocksInput()) return;
  if (game.phase === Phase.DRAW) {
    game.log("드로우 페이즈: 상단 유닛/건물/마법 더미를 선택하세요.");
    return;
  }
  const mode = game.view.actionMode;
  const key = `${r},${c}`;
  const p = game.currentPlayer();

  if (mode === "place") {
    const idx = game.view.selectedHandIndex;
    if (idx === null) return;
    const [ok, msg] = game.place(idx, r, c);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "summon_hand") {
    const idx = game.view.selectedHandIndex;
    if (idx === null) return;
    const [ok, msg] = game.summonFromHand(idx, r, c);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "grab_select") {
    const pos = game.view.selectedPos;
    if (!pos) return;
    const grabber = game.board.cell(pos[0], pos[1]).unit;
    const enemy = game.board.cell(r, c).unit;
    if (!grabber || !enemy || !game.grabUnitTargets(grabber.id).some((t) => t.id === enemy.id)) {
      game.log("그랩할 수 있는 적 유닛이 아닙니다.");
      return;
    }
    game.view.grabEnemyId = enemy.id;
    game.view.actionMode = "grab_dest";
    game.view.greenCells.clear();
    for (const [rr, cc] of game.grabTargets(grabber.id, enemy.id)) game.view.greenCells.add(`${rr},${cc}`);
    game.log("빈 칸을 선택하세요. (잿더미 가능)");
    renderAll();
    return;
  }
  if (mode === "grab_dest") {
    const pos = game.view.selectedPos;
    const grabber = game.board.cell(pos[0], pos[1]).unit;
    const enemyId = game.view.grabEnemyId;
    const [ok, msg] = game.grab(grabber.id, enemyId, r, c);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "summon") {
    const idx = game.view.selectedHandIndex;
    if (idx === null) return;
    const [ok, msg] = game.summon(idx, r, c);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "space") {
    const idx = game.view.selectedHandIndex;
    if (idx === null) return;
    const [ok, msg] = game.useSpaceMagic(idx, r, c);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "magic") {
    const idx = game.view.selectedHandIndex;
    if (idx === null) return;
    const ids = game.view.targetMap.get(key) || [];
    if (ids.length === 0) {
      game.log("유효한 마법 대상이 아닙니다.");
      return;
    }
    let targetId = ids[0];
    if (ids.length > 1) {
      const cell = game.board.cell(r, c);
      const opts = [cell.unit, cell.building]
        .filter((t) => t && ids.includes(t.id))
        .map((t) => ({ id: t.id, label: `${t.name} (${t.category === "unit" ? "유닛" : "건물"}, HP ${t.hp}/${t.max_hp})` }));
      if (opts.length > 1) {
        targetId = await askTargetModal("마법 대상 선택", "공존 칸에서 마법을 적용할 대상을 선택하세요.", opts);
        if (targetId === null) { game.log("마법 대상 선택 취소"); return; }
      }
    }
    let secondaryId = null;
    if (game.magicNeedsSecondary(idx)) {
      const opts = game.secondaryMagicTargets(idx).map((t) => ({
        id: t.id,
        label: `${game.board.find(t.id)?.card?.name || "카드"} (아군 유닛)`,
      }));
      if (opts.length === 0) {
        game.log("지정할 수 있는 아군 유닛이 없습니다.");
        return;
      }
      secondaryId = await askTargetModal("아군 유닛 지정", "보조 대상으로 아군 유닛 1장을 선택하세요.", opts);
      if (secondaryId === null) { game.log("보조 대상 선택 취소"); return; }
    }
    const [ok, msg] = game.useMagic(idx, targetId, secondaryId);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "active_hook_execute" || mode === "active_fortress_fuse") {
    const pos = game.view.selectedPos;
    const ids = game.view.targetMap.get(key) || [];
    if (!pos || !ids.length) { game.log("유효한 대상 칸을 선택하세요."); return; }
    const actor = selectedActiveCard();
    const [ok, msg] = mode === "active_hook_execute"
      ? game.activeHookExecute(pos[0], pos[1], ids[0])
      : game.activeFortressFuse(actor.id, ids[0]);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "active_heal" || mode === "active_repair") {
    const pos = game.view.selectedPos;
    if (!pos || !game.view.redCells.has(key)) {
      game.log("유효한 대상 칸을 선택하세요.");
      return;
    }
    const kind = mode === "active_heal" ? "heal" : "repair";
    let targetId = null;
    if (kind === "heal") {
      const cell = game.board.cell(r, c);
      const ids = game.view.targetMap.get(key) || [];
      if (ids.length > 1) {
        const opts = [cell.unit, cell.building]
          .filter((t) => t && ids.includes(t.id))
          .map((t) => ({ id: t.id, label: `${t.name} (${t.category === Category.UNIT ? "유닛" : "건물"}, HP ${t.hp}/${t.max_hp})` }));
        targetId = await askTargetModal("치유 대상 선택", "치유할 카드를 선택하세요.", opts);
        if (targetId === null) return;
      } else if (ids.length === 1) {
        targetId = ids[0];
      }
    }
    const [ok, msg] = kind === "heal"
      ? game.activeHeal(pos[0], pos[1], game.view.selectedSlot, r, c, targetId)
      : game.activeRepair(pos[0], pos[1], game.view.selectedSlot, r, c);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "active_growth" || mode === "active_temple_extra") {
    const pos = game.view.selectedPos;
    if (!pos || !game.view.redCells.has(key)) {
      game.log("유효한 대상 칸을 선택하세요.");
      return;
    }
    const ids = game.view.targetMap.get(key) || [];
    if (!ids.length) { game.log("유효한 대상이 없습니다."); return; }
    let targetId = ids[0];
    if (ids.length > 1) {
      const cell = game.board.cell(r, c);
      const opts = [cell.unit, cell.building]
        .filter((t) => t && ids.includes(t.id))
        .map((t) => ({ id: t.id, label: `${t.name} (HP ${t.hp}/${t.max_hp})` }));
      targetId = await askTargetModal(
        mode === "active_growth" ? "성장시킬 나무 선택" : "추가 행동력을 받을 유닛 선택",
        "대상을 선택하세요.", opts,
      );
      if (targetId === null) return;
    }
    const [ok, msg] = mode === "active_growth"
      ? game.activeTempleGrowTree(pos[0], pos[1], targetId)
      : game.activeTempleGrantExtraAction(pos[0], pos[1], targetId);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "active_dismantle") {
    const pos = game.view.selectedPos;
    if (!pos || !game.view.redCells.has(key)) {
      game.log("파괴할 아군 고기를 선택하세요.");
      return;
    }
    const ids = game.view.targetMap.get(key) || [];
    if (!ids.length) { game.log("유효한 대상이 없습니다."); return; }
    const [ok, msg] = game.activeDismantle(pos[0], pos[1], ids[0]);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "active_butcher_dismantle") {
    const pos = game.view.selectedPos;
    if (!pos || !game.view.redCells.has(key)) {
      game.log("해체할 아군 고기를 선택하세요.");
      return;
    }
    const ids = game.view.targetMap.get(key) || [];
    if (!ids.length) { game.log("유효한 대상이 없습니다."); return; }
    const [ok, msg] = game.activeButcherDismantle(pos[0], pos[1], ids[0]);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "active_priest_return" || mode === "active_priest_heal") {
    const pos = game.view.selectedPos;
    if (!pos || !game.view.redCells.has(key)) {
      game.log("유효한 대상을 선택하세요.");
      return;
    }
    const ids = game.view.targetMap.get(key) || [];
    if (!ids.length) { game.log("유효한 대상이 없습니다."); return; }
    let targetId = ids[0];
    if (ids.length > 1) {
      const cell = game.board.cell(r, c);
      const opts = [cell.unit, cell.building]
        .filter((t) => t && ids.includes(t.id))
        .map((t) => ({ id: t.id, label: `${t.name} (HP ${t.hp}/${t.max_hp})` }));
      targetId = await askTargetModal("대상 선택", "대상을 선택하세요.", opts);
      if (targetId === null) return;
    }
    const [ok, msg] = mode === "active_priest_return"
      ? game.activePriestReturn(pos[0], pos[1], targetId)
      : game.activePriestHeal(pos[0], pos[1], targetId);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "active_priest_summon") {
    const pos = game.view.selectedPos;
    if (!pos || !game.view.redCells.has(key)) {
      game.log("정령을 소환할 사원을 선택하세요.");
      return;
    }
    const ids = game.view.targetMap.get(key) || [];
    if (!ids.length) { game.log("유효한 대상이 없습니다."); return; }
    const [ok, msg] = game.activePriestSummonSpirit(pos[0], pos[1], ids[0]);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "active_temple_summon") {
    const pos = game.view.selectedPos;
    if (!pos || !game.view.greenCells.has(key)) {
      game.log("나무를 소환할 빈 칸을 선택하세요.");
      return;
    }
    const [ok, msg] = game.activeTempleSummonTree(pos[0], pos[1], r, c);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "unboard") {
    if (!game.view.selectedPos) return;
    if (!game.view.greenCells.has(key)) {
      game.log("하차할 수 없는 칸입니다.");
      return;
    }
    const [sr, sc] = game.view.selectedPos;
    const [ok, msg] = game.unboard(sr, sc, r, c);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (mode === "active_excavate" && game.view.selectedPos) {
    if (!game.view.greenCells.has(key)) {
      game.log("굴착할 수 없는 칸입니다.");
      return;
    }
    const [sr, sc] = game.view.selectedPos;
    const [ok, msg] = game.activeExcavate(sr, sc, r, c);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if ((mode === "move" || mode === "attack") && game.view.selectedPos) {
    const actor = game.board.cell(game.view.selectedPos[0], game.view.selectedPos[1])[game.view.selectedSlot];
    if (mode === "attack" && game.view.redCells.has(key)) { await doAttackFromSelected(r, c); return; }
    if (mode === "move" && game.view.greenCells.has(key)) { doMoveFromSelected(r, c); return; }
    const cell = game.board.cell(r, c);
    const own = (cell.unit && cell.unit.owner === p.number) || (cell.building && cell.building.owner === p.number);
    if (own || preferredSlot) { selectBoardCard(r, c, preferredSlot); return; }
    if (mode === "attack") {
      game.log(attackUnavailableReason(actor) || `${actor?.name || "선택한 카드"}: 공격할 수 없는 칸입니다.`);
    } else {
      game.log(moveUnavailableReason(actor) || `${actor?.name || "선택한 카드"}: 이동할 수 없는 칸입니다.`);
    }
    return;
  }
  if (mode === "board" && game.view.selectedPos) {
    if (game.view.redCells.has(key)) { await doAttackFromSelected(r, c); return; }
    if (game.view.greenCells.has(key)) { doMoveFromSelected(r, c); return; }
    const cell = game.board.cell(r, c);
    const own = (cell.unit && cell.unit.owner === p.number) || (cell.building && cell.building.owner === p.number);
    if (own || preferredSlot) { selectBoardCard(r, c, preferredSlot); return; }
    cancelSelection();
    return;
  }
  selectBoardCard(r, c, preferredSlot);
}

function doMoveFromSelected(r, c) {
  const [sr, sc] = game.view.selectedPos;
  const [ok, msg] = game.move(sr, sc, game.view.selectedSlot, r, c);
  game.log(msg);
  game.clearView();
  game.checkWin();
  renderAll();
}

async function doAttackFromSelected(r, c) {
  const [sr, sc] = game.view.selectedPos;
  const slot = game.view.selectedSlot;
  const attacker = game.board.cell(sr, sc)[slot];
  const targetCell = game.board.cell(r, c);
  const pNum = game.currentPlayer().number;
  const candidates = [targetCell.unit, targetCell.building].filter((t) => t && t.owner !== pNum);
  let targetId = null;
  if (attacker && attacker.meta?.snipe && candidates.length > 1) {
    const opts = candidates
      .filter((t) => Rules.canSnipeTarget(attacker, t))
      .map((t) => ({ id: t.id, label: `${t.name} (${t.category === "unit" ? "유닛" : "건물"}, HP ${t.hp}/${t.max_hp})` }));
    if (opts.length > 1) {
      targetId = await askTargetModal("저격 대상 선택", "공존 칸에서 저격할 대상을 선택하세요.", opts);
      if (targetId === null) { game.log("저격 대상 선택 취소"); return; }
    } else if (opts.length === 1) {
      targetId = opts[0].id;
    }
  }
  const [, msg] = game.attack(sr, sc, slot, r, c, targetId);
  game.log(msg);
  game.clearView();
  game.checkWin();
  renderAll();
}

// ---------- Buttons & Events ----------
dom.drawUnit.onclick = () => game.chooseDraw("unit");
dom.drawBuilding.onclick = () => game.chooseDraw("building");
dom.drawMagic.onclick = () => game.chooseDraw("magic");

dom.btnMove.onclick = () => startMoveMode();
dom.btnAttack.onclick = () => startAttackMode();

dom.btnMagic.onclick = () => {
  if (game.phase !== Phase.PLAY) return;
  const p = game.currentPlayer();
  const idx = game.view.selectedHandIndex;
  if (idx === null || !p.hand[idx]) { game.log("사용할 마법 카드를 핸드에서 클릭하세요."); return; }
  const card = p.hand[idx];
  if (card.category !== Category.MAGIC) { game.log("선택한 카드가 마법이 아닙니다."); return; }
  if (card.meta?.magic_type === "bonus_draw" || card.meta?.magic_type === "delayed_global") {
    const [ok, msg] = game.useMagic(idx, null);
    game.log(msg);
    game.clearView();
    renderAll();
    return;
  }
  previewMagic(card);
  if (game.view.greenCells.size === 0) {
    game.log("사용 가능한 대상이 없습니다.");
    game.clearView();
  } else {
    game.log(`마법/소환/공간 지정 모드: ${card.name} - 초록 대상 클릭`);
  }
  renderAll();
};

async function startCorpseFeastMode(actor) {
  const meats = game.corpseFeastTargets(actor.id);
  if (meats.length === 0) { game.log("묘지에 지정할 수 있는 고기가 없습니다."); return; }
  const choice = await askTargetModal(
    "시체 포식 대상 선택", "묘지의 고기 1장을 선택하세요.",
    meats.map((meat) => ({
      id: meat.id,
      label: `${meat.name} (고유 ATK ${innateStat(meat, "atk")}, HP ${innateStat(meat, "hp")})`,
    })),
  );
  if (choice === null) { game.log("시체 포식 대상 선택 취소"); return; }
  const [ok, msg] = game.activeCorpseFeast(actor.id, choice);
  game.log(msg);
  if (ok) { game.clearView(); game.checkWin(); }
  renderAll();
}

async function startReconstructMode() {
  const pos = game.view.selectedPos;
  if (!pos) { game.log("재건설할 유닛을 먼저 선택하세요."); return; }
  const worker = game.board.cell(pos[0], pos[1]).unit;
  if (!worker || worker.owner !== game.currentPlayer().number || !canUseReconstruct(worker)) {
    game.log("선택한 카드는 지금 재건설을 사용할 수 없는 아군 유닛입니다.");
    return;
  }
  const spec = activeEffectSpecs(worker).find((s) => s.id === "reconstruct");
  if (!spec) { game.log("지금은 재건설을 사용할 수 없습니다."); return; }
  if (!canPayActiveCost(worker, spec.cost)) {
    game.log(`${worker.name}: 추가 행동력(이동기회+공격기회)이 없습니다.`);
    return;
  }
  const cards = game.reconstructableCards(worker.id);
  if (cards.length === 0) { game.log("묘지에 재건설 가능한 아군 건물이 없습니다."); return; }
  const choice = await askTargetModal(
    "재건설할 건물 선택", "묘지의 아군 건물 1장을 선택하세요.",
    cards.map((card) => ({ id: card.id, label: card.name })),
  );
  if (choice === null) { game.log("재건설 대상 선택 취소"); return; }
  const [ok, msg] = game.reconstructFromGraveyard(worker.id, choice);
  game.log(msg);
  if (ok) { game.clearView(); game.checkWin(); }
  renderAll();
}

dom.btnActive.onclick = async () => {
  if (game.phase !== Phase.PLAY) return;
  const pos = game.view.selectedPos;
  if (!pos) { game.log("액티브 효과를 사용할 카드를 먼저 선택하세요."); return; }
  const candidates = activeEffectCandidates(pos);
  if (candidates.length === 0) { game.log("사용 가능한 액티브 효과가 없습니다."); return; }
  let chosen = candidates[0];
  if (candidates.length > 1) {
    const choice = await askTargetModal(
      "액티브 카드 선택",
      "공존 칸에서 액티브 효과를 사용할 카드를 선택하세요.",
      candidates.map((entry, index) => ({
        id: String(index),
        label: `${entry.card.name} (${entry.card.category === Category.UNIT ? "유닛" : "건물"}) — ${entry.specs.map((s) => s.label).join(", ")}`,
      })),
    );
    if (choice === null) { game.log("액티브 카드 선택 취소"); return; }
    chosen = candidates[Number(choice)];
    if (!chosen) return;
  }
  game.view.selectedPos = [...pos];
  game.view.selectedSlot = chosen.slot;
  const card = chosen.card;
  const specs = chosen.specs;
  let spec = specs[0];
  if (specs.length > 1) {
    const choice = await askTargetModal(
      card.meta?.hero ? "영웅 효과 선택" : "액티브 효과 선택",
      "사용할 효과를 선택하세요.",
      specs.map((s) => ({ id: s.id, label: `${s.label} (${ACTIVE_COST_LABEL[s.cost] || s.cost})` })),
    );
    if (choice === null) { game.log("액티브 효과 선택 취소"); return; }
    spec = specs.find((s) => s.id === choice);
    if (!spec) return;
  }
  if (spec.id === "ent_swarm") {
    const [ok, msg] = game.activeEntSwarm(pos[0], pos[1]);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (spec.id === "hook_execute" || spec.id === "fortress_fuse") {
    game.view.actionMode = spec.mode;
    game.view.greenCells.clear();
    game.view.redCells.clear();
    game.view.targetMap.clear();
    const targets = spec.id === "hook_execute"
      ? game.hookExecuteTargets(pos[0], pos[1]) : game.fortressFuseTargets(card.id);
    for (const t of targets) {
      const key = `${t.r},${t.c}`;
      game.view.redCells.add(key);
      game.view.targetMap.set(key, [t.id]);
    }
    game.log(targets.length ? `${spec.label}: 대상을 선택하세요.` : "조건을 만족하는 대상이 없습니다.");
    renderAll();
    return;
  }
  if (spec.mode === "active_dismantle") {
    game.view.actionMode = spec.mode;
    game.view.greenCells.clear();
    game.view.redCells.clear();
    game.view.targetMap.clear();
    for (const t of game.dismantleTargets(pos[0], pos[1])) {
      const key = `${t.r},${t.c}`;
      game.view.redCells.add(key);
      game.view.targetMap.set(key, [t.id]);
    }
    game.log(`${spec.label}: 파괴할 아군 고기를 선택하세요.`);
    renderAll();
    return;
  }
  if (spec.mode === "active_butcher_dismantle") {
    game.view.actionMode = spec.mode;
    game.view.greenCells.clear();
    game.view.redCells.clear();
    game.view.targetMap.clear();
    for (const t of game.butcherDismantleTargets(pos[0], pos[1])) {
      const key = `${t.r},${t.c}`;
      game.view.redCells.add(key);
      game.view.targetMap.set(key, [t.id]);
    }
    game.log(`${spec.label}: 해체할 아군 고기를 선택하세요.`);
    renderAll();
    return;
  }
  if (spec.mode === "active_priest_return" || spec.mode === "active_priest_heal") {
    game.view.actionMode = spec.mode;
    game.view.greenCells.clear();
    game.view.redCells.clear();
    game.view.targetMap.clear();
    const targets = spec.mode === "active_priest_return"
      ? game.priestReturnTargets(pos[0], pos[1])
      : game.priestHealTargets(pos[0], pos[1]);
    for (const t of targets) {
      const key = `${t.r},${t.c}`;
      game.view.redCells.add(key);
      if (!game.view.targetMap.has(key)) game.view.targetMap.set(key, []);
      game.view.targetMap.get(key).push(t.id);
    }
    game.log(`${spec.label}: 대상을 선택하세요.`);
    renderAll();
    return;
  }
  if (spec.mode === "active_priest_summon") {
    game.view.actionMode = spec.mode;
    game.view.greenCells.clear();
    game.view.redCells.clear();
    game.view.targetMap.clear();
    for (const t of game.priestSummonTargets(pos[0], pos[1])) {
      const key = `${t.r},${t.c}`;
      game.view.redCells.add(key);
      game.view.targetMap.set(key, [t.id]);
    }
    game.log(`${spec.label}: 정령을 소환할 사원을 선택하세요.`);
    renderAll();
    return;
  }
  if (spec.mode === "active_temple_summon") {
    game.view.actionMode = spec.mode;
    game.view.greenCells.clear();
    game.view.redCells.clear();
    game.view.targetMap.clear();
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        if (game.canPlaceEffectTree(r, c)) game.view.greenCells.add(`${r},${c}`);
      }
    }
    game.log(`${spec.label}: 빈 칸을 선택하세요.`);
    renderAll();
    return;
  }
  if (spec.mode === "active_growth" || spec.mode === "active_temple_extra") {
    game.view.actionMode = spec.mode;
    game.view.greenCells.clear();
    game.view.redCells.clear();
    game.view.targetMap.clear();
    const cur = game.currentPlayer();
    for (let r = 0; r < ROWS; r++) {
      for (let c = 0; c < COLS; c++) {
        const cell = game.board.cell(r, c);
        const ids = [];
        if (spec.mode === "active_growth") {
          const tree = cell.building;
          if (tree && isTreeCard(tree) && tree.owner === cur.number &&
              Number(tree.meta?.tree_stage || 0) < 3) ids.push(tree.id);
        } else {
          const unit = cell.unit;
          if (unit && unit.owner === cur.number) ids.push(unit.id);
        }
        if (!ids.length) continue;
        const key = `${r},${c}`;
        game.view.redCells.add(key);
        game.view.targetMap.set(key, ids);
      }
    }
    game.log(`${spec.label} 대상을 선택하세요.`);
    renderAll();
    return;
  }
  if (spec.mode === "active_excavate") {
    game.view.actionMode = spec.mode;
    game.view.greenCells.clear();
    game.view.redCells.clear();
    game.view.targetMap.clear();
    for (const [rr, cc] of excavateTargetCells(game.board, pos[0], pos[1], game.currentPlayer().number, "building")) {
      const dst = game.board.cell(rr, cc);
      if (!dst.unit && !dst.building && !dst.ash) game.view.greenCells.add(`${rr},${cc}`);
    }
    game.log(`${spec.label}: 굴착할 빈칸을 선택하세요.`);
    renderAll();
    return;
  }
  if (spec.id === "control") {
    const [ok, msg] = game.useControl(pos[0], pos[1]);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (spec.id === "promote") {
    const [ok, msg] = game.promoteUnit(card);
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (spec.id === "spin") {
    const [ok, msg] = game.spin(pos[0], pos[1], card.category === Category.BUILDING ? "building" : "unit");
    game.log(msg);
    if (ok) { game.clearView(); game.checkWin(); }
    renderAll();
    return;
  }
  if (spec.id === "grab") {
    const grabber = game.board.cell(pos[0], pos[1]).unit;
    game.view.actionMode = "grab_select";
    game.view.greenCells.clear();
    game.view.redCells.clear();
    for (const t of game.grabUnitTargets(grabber.id)) game.view.greenCells.add(`${t.r},${t.c}`);
    game.log("그랩 대상 적 유닛을 선택하세요.");
    renderAll();
    return;
  }
  if (spec.mode === "active_corpse_feast") { await startCorpseFeastMode(card); return; }
  if (spec.id === "reconstruct") { await startReconstructMode(); return; }
  game.view.actionMode = spec.mode;
  game.view.greenCells.clear();
  game.view.redCells.clear();
  game.view.targetMap.clear();
  const supportKind = spec.id === "heal" ? "heal" : "repair";
  for (const [rr, cc] of Rules.activeSupportTargets(game.board, pos[0], pos[1], game.currentPlayer().number, supportKind)) {
    const key = `${rr},${cc}`;
    game.view.redCells.add(key);
    const cell = game.board.cell(rr, cc);
    const ids = [cell.unit, cell.building]
      .filter((t) => t && t.owner === game.currentPlayer().number)
      .filter((t) => supportKind !== "heal" || isHealable(t))
      .map((t) => t.id);
    game.view.targetMap.set(key, ids);
  }
  game.log(`${spec.label} 대상을 선택하세요.`);
  renderAll();
};

dom.btnUnboard.onclick = () => {
  if (game.phase !== Phase.PLAY) return;
  const pos = game.view.selectedPos;
  if (!pos) { game.log("하차할 공존체를 보드에서 선택하세요."); return; }
  const [r, c] = pos;
  const cell = game.board.cell(r, c);
  if (!cell.unit || !cell.building) { game.log("선택한 칸에 공존 유닛이 없습니다."); return; }
  game.view.actionMode = "unboard";
  game.view.redCells.clear();
  game.view.greenCells.clear();
  for (const [dr, dc] of DIR_ORTHO) {
    const nr = r + dr, nc = c + dc;
    if (!game.board.inBounds(nr, nc)) continue;
    const dst = game.board.cell(nr, nc);
    if (dst.unit === null && (dst.building === null || game.board.canCoexist(dst.building, cell.unit))) {
      game.view.greenCells.add(`${nr},${nc}`);
    }
  }
  game.log("하차 모드: 초록 칸 클릭 (이동기회·공격기회 소모 없음)");
  renderAll();
};

dom.btnEndTurn.onclick = () => game.endTurn();
dom.btnCancel.onclick = () => cancelSelection();
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape") cancelSelection();
});

function setupChoiceGroup(groupEl, onPick, dataKey = "race") {
  if (!groupEl) return;
  groupEl.querySelectorAll(".choice-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      groupEl.querySelectorAll(".choice-btn").forEach((b) => b.classList.remove("selected"));
      btn.classList.add("selected");
      onPick(btn.dataset[dataKey]);
    });
  });
}
setupChoiceGroup(dom.p1RaceGroup, (r) => { p1RacePick = r; });
setupChoiceGroup(dom.p2RaceGroup, (r) => { p2RacePick = r; });
setupChoiceGroup(dom.gameModeGroup, (mode) => {
  gameModePick = mode;
  const isAI = mode === "ai";
  dom.aiDifficultyRow.style.display = isAI ? "flex" : "none";
  dom.p2RaceLabel.textContent = isAI ? "AI 종족 (1행 배치)" : "P2 종족 (1행 배치)";
}, "mode");
setupChoiceGroup(dom.aiDifficultyGroup, (d) => { aiDifficultyPick = d; }, "difficulty");
if (dom.aiDifficultyRow?.style) dom.aiDifficultyRow.style.display = gameModePick === "ai" ? "flex" : "none";

dom.btnStartGame.onclick = () => {
  dom.setupModal.classList.add("hidden");
  showDetail(null);
  aiReset();
  AI.enabled = gameModePick === "ai";
  AI.difficulty = aiDifficultyPick;
  game.startNew(p1RacePick, p2RacePick);
  if (AI.enabled) game.log(`AI 대전 시작 (난이도: ${AI_LABEL[AI.difficulty]})`);
};
dom.btnNewGame.onclick = () => {
  dom.winModal.classList.add("hidden");
  dom.setupModal.classList.remove("hidden");
};
dom.btnPlayAgain.onclick = () => {
  dom.winModal.classList.add("hidden");
  dom.setupModal.classList.remove("hidden");
};

// AI 턴에는 인간 입력을 막는다. (새 게임/설정 버튼은 제외)
for (const key of ["drawUnit", "drawBuilding", "drawMagic", "btnEndTurn", "btnCancel",
  "btnActive", "btnMove", "btnAttack", "btnMagic", "btnUnboard", "btnCancelTarget"]) {
  const el = dom[key];
  if (!el || typeof el.onclick !== "function") continue;
  const original = el.onclick;
  el.onclick = (...args) => {
    if (aiBlocksInput()) return;
    return original(...args);
  };
}

showDetail(null);
