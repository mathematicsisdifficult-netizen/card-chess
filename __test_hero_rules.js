'use strict';
// 영웅 3종의 패시브/엑티브 규칙을 Node VM에서 실제 엔진 메서드로 검증한다.
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

const html = fs.readFileSync(path.join(__dirname, 'index.html'), 'utf8');
const start = html.indexOf('<script>');
const end = html.indexOf('</script>', start);
if (start < 0 || end < 0) throw new Error('index.html script 블록을 찾지 못했습니다.');
let script = html.slice(start + '<script>'.length, end);
const close = script.lastIndexOf('})();');
if (close < 0) throw new Error('script IIFE 종료 부분을 찾지 못했습니다.');
script = script.slice(0, close) + `
  globalThis.__cc = {
    game, HERO_BY_RACE, CARD_POOL, Phase, Category, BehaviorType,
    makeInstance, Effects, activeEffectSpecs, isHardwoodCard,
    killExtraActionValue, canHookExecuteTarget,
  };
` + script.slice(close);

class FakeElement {
  constructor() {
    this.children = [];
    this.innerHTML = '';
    this.textContent = '';
    this.className = '';
    this.dataset = {};
    this.style = {};
    this.disabled = false;
    this.onclick = null;
    this.scrollTop = 0;
    this.scrollHeight = 0;
    this.classList = { add() {}, remove() {}, contains() { return false; }, toggle() {} };
  }
  appendChild(child) { this.children.push(child); return child; }
  querySelectorAll() { return []; }
  querySelector() { return null; }
  addEventListener() {}
  removeEventListener() {}
  setAttribute() {}
  getAttribute() { return null; }
  focus() {}
  blur() {}
  remove() {}
}
const elements = new Map();
const documentStub = {
  getElementById(id) {
    if (!elements.has(id)) elements.set(id, new FakeElement());
    return elements.get(id);
  },
  createElement() { return new FakeElement(); },
  querySelectorAll() { return []; },
  querySelector() { return null; },
  addEventListener() {},
  body: new FakeElement(),
};
const sandbox = {
  console: { log() {}, warn() {}, error() {}, info() {}, debug() {} },
  document: documentStub,
  Math,
  setTimeout: () => 0,
  clearTimeout: () => {},
  setInterval: () => 0,
  clearInterval: () => {},
  requestAnimationFrame: () => 0,
};
sandbox.window = sandbox;
vm.createContext(sandbox);
vm.runInContext(script, sandbox, { filename: 'index.html:script' });
const cc = sandbox.__cc;
if (!cc) throw new Error('엔진 심볼 노출에 실패했습니다.');

const { game, HERO_BY_RACE, CARD_POOL, Phase, Category, BehaviorType,
  makeInstance, Effects, activeEffectSpecs, isHardwoodCard,
  killExtraActionValue, canHookExecuteTarget } = cc;

function setup(p1, p2) {
  game.startNew(p1, p2);
  game.players.forEach((p) => { p.hand.length = 0; });
  game.phase = Phase.PLAY;
}
function cardOf(race, cat, name) {
  const card = CARD_POOL[race][cat].find((c) => c.name === name);
  assert(card, `카드를 찾지 못했습니다: ${race}/${cat}/${name}`);
  return card;
}
function put(template, owner, r, c) {
  const card = makeInstance(template, owner);
  const [ok, msg] = game.board.place(card, r, c);
  assert(ok, msg);
  Effects.resetRuntimeForTurn(card);
  return card;
}

// 1) 도살자 오크: 최대 HP+2는 체력을 회복하지 않고, 준 피해만큼 회복한다.
setup('slaughter_orc', 'treelord_elf');
const orcHero = put(HERO_BY_RACE.slaughter_orc, 1, 0, 0);
const orcAlly = put(cardOf('orc', 'unit', '오크 전사'), 1, 1, 1);
const orcBuilding = put(cardOf('orc', 'building', '오크 요새'), 1, 2, 0);
const orcFoe = put(cardOf('orc', 'unit', '오크 기병'), 2, 2, 1);
Effects.applyMutationAuras(game);
assert.strictEqual(orcAlly.max_hp, cardOf('orc', 'unit', '오크 전사').hp + 2, '아군 유닛 최대 HP+2');
assert.strictEqual(orcBuilding.max_hp, cardOf('orc', 'building', '오크 요새').hp + 2, '아군 건물 최대 HP+2');
assert.strictEqual(orcAlly.hp, cardOf('orc', 'unit', '오크 전사').hp, '최대 HP 증가는 회복이 아니다');
orcAlly.hp = orcAlly.max_hp - 2;
orcFoe.hp = 5;
orcFoe.defense = 0;
const [atkOk, atkMsg] = game.attack(1, 1, 'unit', 2, 1, orcFoe.id);
assert(atkOk, atkMsg);
assert.strictEqual(orcAlly.hp, orcAlly.max_hp, '준 피해 3 중 부족한 체력 2만 회복');

// 2) 갈고리 처형: 같은 행/열, 무장애, 처치 가능 조건을 만족하면 소모 없이 여러 번 발동한다.
setup('slaughter_orc', 'treelord_elf');
const executor = put(HERO_BY_RACE.slaughter_orc, 1, 0, 0);
const victimA = put(cardOf('orc', 'unit', '오크 전사'), 2, 0, 2);
victimA.hp = 3; victimA.defense = 0;
const victimB = put(cardOf('orc', 'unit', '오크 전사'), 2, 2, 0);
victimB.hp = 3; victimB.defense = 0;
assert(canHookExecuteTarget(executor, victimA), '같은 행의 처형 가능 적');
const [execOk1, execMsg1] = game.activeHookExecution(0, 0, victimA.id);
assert(execOk1, execMsg1);
assert.strictEqual(executor.meta.active_used_turn, undefined, '처형은 턴당 1회 제한을 받지 않는다');
const [execOk2, execMsg2] = game.activeHookExecution(0, 0, victimB.id);
assert(execOk2, execMsg2);
assert.strictEqual(game.board.find(victimA.id), null);
assert.strictEqual(game.board.find(victimB.id), null);
const blocked = put(cardOf('orc', 'unit', '오크 전사'), 2, 0, 3);
blocked.hp = 1; blocked.defense = 0;
put(cardOf('orc', 'unit', '오크 전사'), 1, 0, 1);
assert.strictEqual(canHookExecuteTarget(executor, blocked), false, '중간 장애물이 있으면 처형 불가');


// 3) 폭주 전차: 아군 건물 처치 보상, 영웅 공존 불가, 탑승 공존체 합체.
setup('pilot_dwarf', 'slaughter_orc');
const tankHero = put(HERO_BY_RACE.pilot_dwarf, 1, 0, 0);
const mobile = put(cardOf('pilot_dwarf', 'building', '돌진 전차'), 1, 1, 1);
const rider = put(cardOf('pilot_dwarf', 'unit', '수석 조종사'), 1, 0, 1);
assert.strictEqual(killExtraActionValue(mobile, game), 1, '아군 건물은 처치 시 행동력+1');
assert.strictEqual(killExtraActionValue(tankHero, game), 0, '영웅 자신은 보상을 받지 않는다');
assert.strictEqual(game.board.canCoexist(mobile, tankHero), false, '영웅은 기동요새와 공존할 수 없다');
const [boardOk, boardMsg] = game.move(0, 1, 'unit', 1, 1);
assert(boardOk, boardMsg);
assert.strictEqual(mobile.boarded_unit_id, rider.id, '기동요새에 탑승자 유닛이 있다');
assert.strictEqual(game.rampageFortressTargets(0, 0).length, 1);
const [mergeOk, mergeMsg] = game.activeRampageFortress(0, 0, mobile.id);
assert(mergeOk, mergeMsg);
const rampage = game.board.cell(1, 1).unit;
assert(rampage && rampage.name === '폭주 요새', '폭주 요새가 기동요새 자리에 소환된다');
assert.strictEqual(rampage.atk, 9, '탑승자 5 + 기동요새 4');
assert.strictEqual(rampage.hp, 9, '탑승자 5 + 기동요새 4');
assert.strictEqual(rampage.defense, 6, '탑승자 2 + 기동요새 4');
assert.strictEqual(rampage.behavior, BehaviorType.RIDER);
assert.strictEqual(rampage.keywords.length, 0, '폭주 요새는 고유효과가 없다');
assert.strictEqual(game.board.find(rider.id), null, '탑승자 유닛은 파괴된다');
assert.strictEqual(game.board.find(mobile.id), null, '기동요새는 파괴된다');
assert(game.board.find(tankHero.id), '영웅은 파괴되지 않는다');
assert.strictEqual(game.rampage_fortress_used[1], true);
assert.strictEqual(activeEffectSpecs(tankHero).some((s) => s.id === 'rampage_fortress'), false);

// 4) 트리로드 엘프: 고목화 → 턴 종료 성장 → 엔트 일괄 소환.
setup('treelord_elf', 'slaughter_orc');
const treeHero = put(HERO_BY_RACE.treelord_elf, 1, 0, 0);
const hardwoodUnit = put(cardOf('orc', 'unit', '오크 전사'), 1, 1, 1);
const hardwoodBuilding = put(cardOf('orc', 'building', '오크 요새'), 1, 2, 2);
Effects.applyMutationAuras(game);
for (const card of [treeHero, hardwoodUnit, hardwoodBuilding]) {
  assert(isHardwoodCard(card), '아군 카드는 고목 상태가 된다');
  assert.strictEqual(card.keywords.length, 0, '고목은 고유효과가 없다');
}
assert.strictEqual(hardwoodUnit.atk, cardOf('orc', 'unit', '오크 전사').atk, '현재 능력치 유지');
assert.strictEqual(hardwoodBuilding.max_hp, cardOf('orc', 'building', '오크 요새').hp, '현재 체력 유지');
const beforeAtk = hardwoodUnit.atk;
const beforeHp = hardwoodUnit.max_hp;
game.processTurnEnd();
assert.strictEqual(hardwoodUnit.atk, beforeAtk + 1, '턴 종료 시 공격력+1');
assert.strictEqual(hardwoodUnit.max_hp, beforeHp + 1, '턴 종료 시 최대 HP+1');
assert.strictEqual(hardwoodUnit.hp, beforeHp + 1, '턴 종료 시 현재 HP+1');
game.currentIdx = 0;
game.phase = Phase.PLAY;
const [entOk, entMsg] = game.activeHardwoodEntSummon(0, 0);
assert(entOk, entMsg);
const ent = game.board.cell(1, 1).unit;
assert(ent && ent.name === '엔트', '고목 자리에 엔트가 소환된다');
assert.strictEqual(ent.behavior, BehaviorType.WARRIOR);
assert.strictEqual(ent.atk, beforeAtk + 1, '엔트는 트리거 고목의 능력치를 가진다');
assert.strictEqual(ent.hp, beforeHp + 1);
assert(ent.keywords.includes('return'), '엔트의 고유효과는 귀환');

console.log('영웅 규칙 회귀 테스트 통과: 도살자 오크, 폭주 전차, 트리로드 엘프');

