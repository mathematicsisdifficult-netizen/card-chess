const assert = require("assert/strict");
const { sandbox, vm } = require("./__test_split.js");
sandbox.assert = assert;
vm.runInContext(`
function fresh(race = "slaughter_orc") {
  AI.enabled = false;
  game.startNew(race, "human");
  game.phase = Phase.PLAY;
  game.turnNumber = 5;
  game.board = new Board();
}
function put(template, owner, r, c) {
  const card = makeInstance(template, owner);
  assert.equal(game.board.place(card, r, c)[0], true);
  Effects.resetRuntimeForTurn(card);
  return card;
}
function unit(atk = 2, hp = 3, defense = 0) {
  return tmpl("test", "unit", "human", { atk, hp, defense, behavior: "warrior" });
}
assert.equal(CARD_POOL.treelord_elf.unit.find(c => c.name === "태양의 사제").atk, 1);
assert.equal(HERO_BY_RACE.slaughter_orc.atk, 3);
assert.equal(HERO_BY_RACE.slaughter_orc.hp, 6);
assert.equal(Boolean(HERO_BY_RACE.slaughter_orc.meta.hero_aura), false);
assert.equal(Boolean(HERO_BY_RACE.treelord_elf.meta.pacifist), false);
assert.equal(Boolean(HERO_BY_RACE.pilot_dwarf.meta.rampage), false);

fresh();
let hero = put(HERO_BY_RACE.slaughter_orc, 1, 3, 0);
let ally = put(unit(), 1, 2, 1);
let enemy = put(unit(), 2, 0, 1);
game.emitEvent("SPECIAL_SUMMONED", { target: hero });
assert.equal(ally.max_hp, 5);
assert.equal(ally.hp, 3);
assert.equal(hero.max_hp, 6);
assert.equal(enemy.max_hp, 3);
syncHeroAuras(game);
assert.equal(ally.max_hp, 5);
ally.hp = 1;
game.applyDamageToTarget(ally, enemy, false);
assert.equal(ally.hp, 3);
Effects.moveCardToGrave(game, hero, "effect", enemy);
assert.equal(ally.max_hp, 3);

fresh();
hero = put(HERO_BY_RACE.slaughter_orc, 1, 3, 0);
enemy = put(unit(1, 2, 1), 2, 0, 0);
hero.hp = 1;
assert.equal(game.hookExecuteTargets(3, 0).length, 1);
const moves = hero.move_chances, attacks = hero.attack_chances;
assert.equal(game.activeHookExecute(3, 0, enemy.id)[0], true);
assert.equal(game.board.find(enemy.id), null);
assert.equal(hero.hp, 1);
assert.equal(hero.move_chances, moves);
assert.equal(hero.attack_chances, attacks);
assert.equal(game.activeHookExecute(3, 0)[0], false);

fresh();
hero = put(HERO_BY_RACE.slaughter_orc, 1, 3, 0);
enemy = put(unit(1, 1), 2, 0, 0);
put(unit(), 1, 2, 0);
assert.equal(game.hookExecuteTargets(3, 0).length, 0);
hero.meta.hero_action_locked = true;
assert.equal(canUseActiveEffect(hero), false);
assert.equal(game.activeHookExecute(3, 0)[0], false);
delete hero.meta.hero_action_locked;
game.currentIdx = 1;
assert.equal(game.activeHookExecute(3, 0)[0], false);

fresh("treelord_elf");
hero = put(HERO_BY_RACE.treelord_elf, 1, 0, 0);
ally = put(unit(2, 4, 1), 1, 3, 1);
game.emitEvent("CARD_PLACED", { source: ally });
let tree = game.board.cell(3, 1).building;
assert.ok(tree && isTreeCard(tree));
assert.equal(tree.meta.tree_stage, 3);
assert.equal(tree.atk, 2);
assert.equal(tree.hp, 4);
assert.equal(tree.defense, 1);
assert.equal(game.board.cell(3, 1).unit, null);
game.processTurnEnd();
assert.equal(tree.atk, 3);
assert.equal(tree.hp, 5);
game.currentIdx = 1;
game.processTurnEnd();
assert.equal(tree.atk, 4);
assert.equal(tree.hp, 6);
game.currentIdx = 0;
game.phase = Phase.PLAY;
Effects.resetRuntimeForTurn(hero);
assert.equal(game.activeEntSwarm(0, 0)[0], true);
let ent = game.board.cell(3, 1).unit;
assert.ok(ent && ent.name === "엔트");
assert.equal(ent.atk, 4);
assert.equal(ent.hp, 6);
assert.equal(ent.defense, 1);
assert.equal(hasReturn(ent), true);
assert.equal(hero.move_chances, 0);
assert.equal(hero.attack_chances, 0);
assert.equal(game.activeEntSwarm(0, 0)[0], false);
Effects.moveCardToGrave(game, ent, "effect", null);
assert.ok(isTreeCard(game.board.cell(3, 1).building));

fresh("pilot_dwarf");
hero = put(HERO_BY_RACE.pilot_dwarf, 1, 3, 0);
let fortress = put(CARD_POOL.pilot_dwarf.building[0], 1, 2, 1);
enemy = put(unit(1, 1), 2, 1, 1);
Effects.moveCardToGrave(game, enemy, "combat", fortress);
assert.equal(fortress.extra_actions, 1);
hero.meta.sealed = true;
assert.equal(game.activeFortressFuse(hero.id, fortress.id)[0], false);
delete hero.meta.sealed;
const sums = [hero.atk + fortress.atk, hero.hp + fortress.hp, hero.defense + fortress.defense];
assert.equal(game.activeFortressFuse(hero.id, fortress.id)[0], true);
let fused = game.board.cell(2, 1).unit;
assert.equal(fused.name, "폭주 요새");
assert.equal(fused.atk, sums[0]);
assert.equal(fused.hp, sums[1]);
assert.equal(fused.defense, sums[2]);
assert.equal(fused.behavior, "rider");
assert.equal(game.board.find(hero.id), null);
assert.equal(game.players[0].fortress_fuse_used, true);
hero = put(HERO_BY_RACE.pilot_dwarf, 1, 3, 0);
fortress = put(CARD_POOL.pilot_dwarf.building[0], 1, 2, 0);
assert.equal(game.activeFortressFuse(hero.id, fortress.id)[0], false);
game.startNew("pilot_dwarf", "human");
assert.equal(Boolean(game.players[0].fortress_fuse_used), false);
`, sandbox, { filename: "hero-patch-regressions" });
async function verifyUIAndAI() {
  await vm.runInContext(`(async () => {
    fresh();
    let hero = put(HERO_BY_RACE.slaughter_orc, 1, 3, 0);
    let enemy = put(unit(1, 1), 2, 0, 0);
    AI.player = 1;
    AI.used.clear();
    let action = aiCollectActions().find(a => a.kind === "hook_execute");
    assert.ok(action);
    assert.equal(aiExecuteAction(action), true);
    assert.equal(game.board.find(enemy.id), null);

    fresh();
    hero = put(HERO_BY_RACE.slaughter_orc, 1, 3, 0);
    enemy = put(unit(1, 1), 2, 0, 0);
    game.view.selectedPos = [3, 0];
    game.view.selectedSlot = "unit";
    await dom.btnActive.onclick();
    assert.equal(game.view.actionMode, "active_hook_execute");
    assert.equal(game.view.targetMap.get("0,0")[0], enemy.id);
    await onBoardClick(0, 0, "unit");
    assert.equal(game.board.find(enemy.id), null);

    fresh("pilot_dwarf");
    hero = put(HERO_BY_RACE.pilot_dwarf, 1, 3, 0);
    let fortress = put(CARD_POOL.pilot_dwarf.building[0], 1, 2, 1);
    AI.used.clear();
    assert.ok(aiCollectActions().some(a => a.kind === "fortress_fuse"));
    game.view.selectedPos = [3, 0];
    game.view.selectedSlot = "unit";
    await dom.btnActive.onclick();
    assert.equal(game.view.actionMode, "active_fortress_fuse");
    await onBoardClick(2, 1, "building");
    assert.equal(game.board.cell(2, 1).unit.name, "폭주 요새");

    fresh("treelord_elf");
    hero = put(HERO_BY_RACE.treelord_elf, 1, 0, 0);
    for (let c = 0; c < 3; c++) {
      let ally = put(unit(), 1, 3, c);
      game.emitEvent("CARD_PLACED", { source: ally });
    }
    AI.used.clear();
    assert.ok(aiCollectActions().some(a => a.kind === "ent_swarm"));
    game.view.selectedPos = [0, 0];
    game.view.selectedSlot = "unit";
    await dom.btnActive.onclick();
    for (let c = 0; c < 3; c++) assert.equal(game.board.cell(3, c).unit.name, "엔트");
  })()`, sandbox, { filename: "hero-patch-ui-ai" });
  console.log("hero patch regression tests passed (engine, UI, AI)");
}
verifyUIAndAI().catch(error => { console.error(error); process.exitCode = 1; });