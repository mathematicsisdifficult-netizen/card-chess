'use strict';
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
    game, CARD_POOL, HERO_BY_RACE, BehaviorType,
    actionCapacity, killExtraActionValue, Effects,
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

const { BehaviorType, CARD_POOL, HERO_BY_RACE, actionCapacity, killExtraActionValue, Effects } = cc;

function assertCapacity(card, basic, extra) {
  const capacity = actionCapacity(card);
  assert.strictEqual(capacity.basic, basic);
  assert.strictEqual(capacity.extra, extra);
  assert.strictEqual(capacity.total, basic + extra);
}

assert.strictEqual(BehaviorType.KNIGHT, undefined, '기사 행동규칙이 남아 있습니다.');
assert.strictEqual(cc.game.constructor.name, 'CardChessGame', '게임 엔진 로드 실패');

for (const name of ['오크 기사', '인간 기사']) {
  const race = name.startsWith('오크') ? 'orc' : 'human';
  const card = CARD_POOL[race].unit.find((c) => c.name === name);
  assert(card, `${name} 카드를 찾지 못했습니다.`);
  assert.strictEqual(card.behavior, BehaviorType.RIDER, `${name}는 기병 규칙이어야 합니다.`);
  assert.strictEqual(card.meta.kill_extra_action, 1, `${name}는 처치 시 추가행동력+1을 가져야 합니다.`);
}

const hero = HERO_BY_RACE.pilot_dwarf;
assert.strictEqual(hero.behavior, BehaviorType.RIDER, '폭주 전차는 기병 규칙이어야 합니다.');
assert.strictEqual(hero.meta.kill_extra_action, undefined, '폭주 전차自身의 처치 보상은 제거되어야 합니다.');
assert.strictEqual(hero.meta.hero_aura.building_kill_extra_action, 1, '아군 건물 처치 시 추가행동력+1 오라를 가져야 합니다.');
assert.strictEqual(hero.meta.boarding_behavior_override, undefined, '이전 탑승 보상 규칙은 제거되어야 합니다.');
assert.strictEqual(killExtraActionValue(hero), 0);
for (const template of Object.values(HERO_BY_RACE)) {
  assert.strictEqual(template.meta.no_coexist, true, `${template.name}는 공존 불가여야 합니다.`);
}

const warrior = JSON.parse(JSON.stringify(CARD_POOL.orc.unit.find((c) => c.name === '오크 기병')));
warrior.owner = 1;
Effects.resetRuntimeForTurn(warrior);
assertCapacity(warrior, 1, 0);
assert.strictEqual(warrior.move_chances, 1);
assert.strictEqual(warrior.attack_chances, 1);

Effects.grantExtraAction(warrior, 1);
assertCapacity(warrior, 1, 1);
assert.strictEqual(warrior.move_chances, 2, '기본 + 추가 행동력이 이동기회에 합산되어야 합니다.');
assert.strictEqual(warrior.attack_chances, 2, '기본 + 추가 행동력이 공격기회에 합산되어야 합니다.');

Effects.spendMove(warrior);
assert.strictEqual(warrior.move_chances, 1);
assert.strictEqual(warrior.attack_chances, 2, '기병은 이동해도 공격기회가 유지됩니다.');
Effects.spendAttack(warrior);
assert.strictEqual(warrior.move_chances, 1);
assert.strictEqual(warrior.attack_chances, 1);

const archer = JSON.parse(JSON.stringify(CARD_POOL.orc.unit.find((c) => c.name === '오크 궁수')));
archer.owner = 1;
Effects.resetRuntimeForTurn(archer);
Effects.grantExtraAction(archer, 1);
assert.strictEqual(archer.move_chances, 2);
assert.strictEqual(archer.attack_chances, 2);
Effects.spendMove(archer);
assert.strictEqual(archer.move_chances, 0, '궁수는 이동하면 이동기회가 소멸합니다.');
assert.strictEqual(archer.attack_chances, 0, '궁수는 이동하면 공격기회도 소멸합니다.');

console.log('행동력 규칙 회귀 테스트 통과: 기본+추가 합산, 기병/궁수 소모, 기사 규칙 제거');
