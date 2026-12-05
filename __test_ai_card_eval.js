'use strict';
// index.html의 실제 AI 평가 함수를 Node VM에서 직접 검증한다.
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

const html = fs.readFileSync(path.join(__dirname, 'index.html'), 'utf8');
const s = html.indexOf('<script>');
const e = html.indexOf('</script>', s);
if (s < 0 || e < 0) throw new Error('index.html script 블록을 찾지 못했습니다.');
let script = html.slice(s + '<script>'.length, e);
const close = script.lastIndexOf('})();');
if (close < 0) throw new Error('script IIFE 종료 부분을 찾지 못했습니다.');
script = script.slice(0, close) + `
  globalThis.__cc = {
    game, AI, Phase, Category, BuildingType, CARD_POOL,
    makeInstance, Effects,
    aiAttackResult, aiAttackScore, aiDeathOutcome, aiKillOutcomeScore,
    aiOccupationBonus, aiOccupationSnapshot, aiGreeningRows,
    aiFortressThreat, aiBoardingValue,
  };
` + script.slice(close);

class FakeElement {
  constructor() {
    this.children = []; this.innerHTML = ''; this.textContent = ''; this.className = '';
    this.dataset = {}; this.style = {}; this.disabled = false; this.onclick = null;
    this.classList = { add() {}, remove() {}, contains() { return false; }, toggle() {} };
  }
  appendChild(x) { this.children.push(x); }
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
const sandbox = {
  console: { log() {}, warn() {}, error() {}, info() {}, debug() {} },
  document: {
    getElementById(id) { if (!elements.has(id)) elements.set(id, new FakeElement()); return elements.get(id); },
    createElement() { return new FakeElement(); },
    querySelectorAll() { return []; }, querySelector() { return null; },
    addEventListener() {}, body: new FakeElement(),
  },
  Math, setTimeout: () => 0, clearTimeout: () => {},
  setInterval: () => 0, clearInterval: () => {}, requestAnimationFrame: () => 0,
};
sandbox.window = sandbox;
vm.createContext(sandbox);
vm.runInContext(script, sandbox, { filename: 'index.html:script' });
const cc = sandbox.__cc;
if (!cc) throw new Error('엔진 심볼 노출에 실패했습니다.');

const { game, AI, Phase, Category, CARD_POOL, makeInstance, Effects } = cc;
function setup(p1 = 'slaughter_orc', p2 = 'treelord_elf') {
  game.startNew(p1, p2);
  game.players.forEach((p) => { p.hand.length = 0; });
  game.phase = Phase.PLAY;
  game.currentIdx = 1; // 테스트 기준 AI = P2
  AI.enabled = true; AI.difficulty = 'normal'; AI.player = 2; AI.delay = 0;
}
function cardOf(race, cat, name) {
  const found = CARD_POOL[race][cat].find((x) => x.name === name);
  assert(found, `카드 ${name}을 찾지 못했습니다.`);
  return found;
}
function put(spec, owner, r, c) {
  const card = makeInstance(spec, owner);
  Effects.resetRuntimeForTurn(card);
  const [ok, msg] = game.board.place(card, r, c);
  assert(ok, `배치 실패 (${r},${c}): ${msg}`);
  return card;
}

// 1) 공격: 철거 + 굴착 임시 공격력이 실제 처치 여부와 점수에 반영된다.
setup('pilot_dwarf', 'slaughter_orc');
const drill = put(cardOf('pilot_dwarf', 'building', '굴착 전차'), 2, 0, 0);
const fort = put(cardOf('pilot_dwarf', 'building', '돌진 전차'), 1, 1, 0);
drill.atk = 1; fort.hp = 5; fort.defense = 0;
drill.meta.pending_attack_boost = 3;
const boosted = cc.aiAttackResult(drill, fort, 2);
assert.strictEqual(boosted.amount, 6, 'ATK 1 + 철거 2 + 굴착 3');
assert.strictEqual(boosted.kill, true, '기본 ATK만으로 못 죽인 대상도 실제 데미지로 처치');
const boostedScore = cc.aiAttackScore(drill, fort, 0, 0, game.board, 2, 1, 0);
delete drill.meta.pending_attack_boost;
const plainScore = cc.aiAttackScore(drill, fort, 0, 0, game.board, 2, 1, 0);
assert(boostedScore > plainScore, '굴착 강화가 공격 점수를 올려야 한다');

// 2) 공격: 도살/귀환 충돌과 칸 소유에 따라 같은 처치의 가치가 달라진다.
setup('orc', 'treelord_elf');
const returning = put(cardOf('orc', 'unit', '오크 창병'), 1, 2, 0);
returning.hp = 1; returning.defense = 0;
returning.keywords.push('return');
const plainKiller = put(cardOf('orc', 'unit', '오크 기병'), 2, 1, 0);
plainKiller.atk = 10;
const enemyTree = cc.aiDeathOutcome(returning, plainKiller, { r: 2, c: 0 }, 2);
assert.strictEqual(enemyTree.owner, 1, '귀환 나무는 처치된 카드 소유');
const enemyTreeScore = cc.aiKillOutcomeScore(enemyTree, plainKiller, 2, { r: 2, c: 0 });

const emptyVictim = put(cardOf('orc', 'unit', '오크 기병'), 1, 2, 1);
emptyVictim.hp = 1; emptyVictim.defense = 0;
const empty = cc.aiDeathOutcome(emptyVictim, plainKiller, { r: 2, c: 1 }, 2);
assert.strictEqual(empty.owner, null, '아무 효과도 없으면 빈칸');
const emptyScore = cc.aiKillOutcomeScore(empty, plainKiller, 2, { r: 2, c: 1 });

const butcher = put(cardOf('orc', 'unit', '오크 창병'), 2, 1, 1);
const meat = cc.aiDeathOutcome(emptyVictim, butcher, { r: 2, c: 1 }, 2);
assert.strictEqual(meat.owner, 2, '도살 고기는 처치한 AI 소유');
assert.strictEqual(meat.kind, 'meat');
const meatScore = cc.aiKillOutcomeScore(meat, butcher, 2, { r: 2, c: 1 });
const conflict = cc.aiDeathOutcome(returning, butcher, { r: 2, c: 0 }, 2);
assert.strictEqual(conflict.owner, 2, '현재 턴 소유자의 도살이 귀환보다 우선');
assert(enemyTreeScore < emptyScore && emptyScore < meatScore,
  `처치 후 소유별 점수가 구분되어야 한다: ${enemyTreeScore} < ${emptyScore} < ${meatScore}`);

// 3) 점령: 즉시 점령승을 만드는 행동을 단순 전진보다 우선한다.
setup('slaughter_orc', 'treelord_elf');
for (let r = 0; r < 2; r++) {
  for (let c = 0; c < 4; c++) put(cardOf('orc', 'unit', '오크 기병'), 2, r, c);
}
const foe = put(cardOf('orc', 'unit', '오크 기병'), 1, 2, 0);
foe.hp = 1; foe.defense = 0;
const attacker = game.board.cell(1, 0).unit;
attacker.atk = 10;
const attackAction = { kind: 'attack', r: 1, c: 0, slot: 'unit', ar: 2, ac: 0, targetId: foe.id, card: attacker };
const winAction = { kind: 'place', r: 2, c: 3, card: { id: -77, name: 'test', category: Category.UNIT, owner: 2, atk: 1, hp: 1, defense: 0, meta: {} } };
assert.strictEqual(cc.aiOccupationSnapshot(game.board, 2).mine, 8);
const winBonus = cc.aiOccupationBonus(winAction, 2);
const killBonus = cc.aiOccupationBonus(attackAction, 2);
assert(winBonus >= 1000, '즉시 점령승 보너스');
assert(winBonus > killBonus, '점령승 행동이 처치보다 우선');

// 4) 점령: 상대의 녹지화 대상 행으로 진입하면 저지 보너스를 받는다.
setup('treelord_elf', 'slaughter_orc');
const runner = put(cardOf('orc', 'unit', '오크 기병'), 2, 0, 0);
put(cardOf('treelord_elf', 'unit', '숲의 사제'), 1, 1, 0);
assert(cc.aiGreeningRows(1).includes(1), '상대 기준 1행은 녹지화 가능');
const deny = { kind: 'move', r: 0, c: 0, slot: 'unit', mr: 1, mc: 2, card: runner };
const stay = { kind: 'move', r: 0, c: 0, slot: 'unit', mr: 0, mc: 2, card: runner };
assert(cc.aiOccupationBonus(deny, 2) > cc.aiOccupationBonus(stay, 2),
  '녹지화 가능 행을 막는 진입이 같은 행 내 이동보다 높아야 한다');

// 5) 기동요새: 탑승 후 이동 가능 여부로 평가하고, 고정 보너스가 크지 않다.
setup('slaughter_orc', 'pilot_dwarf');
const mobile = put(cardOf('pilot_dwarf', 'building', '굴착 전차'), 2, 0, 0);
const mobileValue = cc.aiBoardingValue(mobile, 0, 0, 2);
assert(mobileValue > 0 && mobileValue < 10, `이동 가능한 탑승 가치: ${mobileValue}`);
setup('slaughter_orc', 'pilot_dwarf');
const boxed = put(cardOf('pilot_dwarf', 'building', '굴착 전차'), 2, 0, 0);
put(cardOf('orc', 'unit', '오크 기병'), 1, 1, 0);
put(cardOf('orc', 'unit', '오크 기병'), 1, 0, 1);
const boxedValue = cc.aiBoardingValue(boxed, 0, 0, 2);
assert(boxedValue < mobileValue, `이동 불가 탑승은 낮게 평가: ${boxedValue} < ${mobileValue}`);

// 6) 기동요새: 탑승을 마쳤어도 위협이 없으면 무조건 공격하지 않는다.
setup('slaughter_orc', 'pilot_dwarf');
const idle = put(cardOf('pilot_dwarf', 'building', '돌진 전차'), 1, 0, 0);
idle.boarded_unit_id = -999;
idle.move_chances = 0; idle.attack_chances = 0;
assert.strictEqual(cc.aiFortressThreat(idle, game.board), 0, '위협 없는 탑승 요새');
const plainFort = put(cardOf('pilot_dwarf', 'building', '돌진 전차'), 1, 0, 2);
plainFort.atk = idle.atk; plainFort.hp = idle.hp; plainFort.defense = idle.defense;
const striker = put(cardOf('orc', 'unit', '오크 기병'), 2, 1, 0);
striker.atk = 1;
const boardedScore = cc.aiAttackScore(striker, idle, 1, 0, game.board, 2, 0, 0);
const plainScore2 = cc.aiAttackScore(striker, plainFort, 1, 0, game.board, 2, 0, 2);
assert(boardedScore < plainScore2, `무위협 탑승 요새를 덜 노려야 한다: ${boardedScore} < ${plainScore2}`);

console.log('AI 카드 효과 평가 테스트 통과: 철거/굴착, 도살·귀환 소유, 점령승·녹지화 저지, 기동요새 위협');
