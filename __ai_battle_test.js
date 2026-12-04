'use strict';
// index.html의 실제 엔진/AI를 Node VM에서 그대로 실행해 AI vs AI 배틀을 진행한다.
// 승리 원인은 game.checkWin() / game.checkDrawExhaustion() 후킹으로 판정한다.
const fs = require('fs');
const path = require('path');
const vm = require('vm');

function readArg(name, fallback) {
  const i = process.argv.indexOf(name);
  return i >= 0 ? process.argv[i + 1] : fallback;
}
const GAMES = Math.max(1, Number(readArg('--games', '30')) || 30);
const DIFFICULTY = readArg('--difficulty', 'all');
const SEED = Number(readArg('--seed', '20261204')) || 20261204;
const MAX_TURNS = Math.max(1, Number(readArg('--max-turns', '200')) || 200);
const JSON_OUT = readArg('--json', '');
const VERBOSE = process.argv.includes('--verbose');

const html = fs.readFileSync(path.join(__dirname, 'index.html'), 'utf8');
const scriptStart = html.indexOf('<script>');
const scriptEnd = html.indexOf('</script>', scriptStart);
if (scriptStart < 0 || scriptEnd < 0) throw new Error('index.html에서 script 블록을 찾지 못했습니다.');
let engineScript = html.slice(scriptStart + '<script>'.length, scriptEnd);

// IIFE 내부 값을 테스트 하네스로 노출한다. 게임 로직 자체는 수정하지 않는다.
const closeMarker = '})();';
const closeAt = engineScript.lastIndexOf(closeMarker);
if (closeAt < 0) throw new Error('script IIFE 종료 parte를 찾지 못했습니다.');
engineScript = engineScript.slice(0, closeAt) + `
  globalThis.__cc = {
    game, AI, RACES, SELECTABLE_RACES, AI_LABEL, Phase,
    aiChooseDraw, aiChooseAction, aiExecuteAction, aiTakeTurn,
  };
` + engineScript.slice(closeAt);

class FakeElement {
  constructor(tag = 'div') {
    this.tagName = String(tag).toUpperCase();
    this.children = [];
    this._innerHTML = '';
    this.textContent = '';
    this.className = '';
    this.dataset = {};
    this.style = {};
    this.scrollTop = 0;
    this.scrollHeight = 0;
    this.disabled = false;
    this.onclick = null;
    this._listeners = {};
    this.classList = { add() {}, remove() {}, contains() { return false; }, toggle() {} };
  }
  appendChild(child) { this.children.push(child); return child; }
  get innerHTML() { return this._innerHTML; }
  set innerHTML(value) { this._innerHTML = String(value); if (value === '') this.children = []; }
  querySelectorAll() { return []; }
  querySelector() { return null; }
  addEventListener(type, fn) { (this._listeners[type] || (this._listeners[type] = [])).push(fn); }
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
    if (!elements.has(id)) elements.set(id, new FakeElement(id));
    return elements.get(id);
  },
  createElement(tag) { return new FakeElement(tag); },
  querySelectorAll() { return []; },
  querySelector() { return null; },
  addEventListener() {},
  body: new FakeElement('body'),
};

// 재현 가능한 난수: 엔진 shuffle과 AI 선택이 동일한 시드를 사용한다.
let seedState = 1;
function setSeed(seed) { seedState = seed >>> 0; }
function random() {
  seedState = (seedState + 0x6D2B79F5) >>> 0;
  let t = seedState;
  t = Math.imul(t ^ (t >>> 15), t | 1);
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
}
const sandboxMath = Object.create(Math);
sandboxMath.random = random;
const consoleStub = {
  log: (...a) => { if (VERBOSE) console.log(...a); },
  info: (...a) => { if (VERBOSE) console.info(...a); },
  warn: (...a) => { if (VERBOSE) console.warn(...a); },
  error: (...a) => { if (VERBOSE) console.error(...a); },
  debug: (...a) => { if (VERBOSE) console.debug(...a); },
};
const sandbox = {
  console: consoleStub,
  document: documentStub,
  Math: sandboxMath,
  __setSeed: setSeed,
  setTimeout: () => 0,
  clearTimeout: () => {},
  setInterval: () => 0,
  clearInterval: () => {},
  requestAnimationFrame: () => 0,
};
sandbox.window = sandbox;
vm.createContext(sandbox);
vm.runInContext(engineScript, sandbox, { filename: 'index.html:script' });
const cc = sandbox.__cc;
if (!cc) throw new Error('엔진 심볼 노출에 실패했습니다.');
let lastReason = null;
const originalCheckWin = cc.game.checkWin.bind(cc.game);
cc.game.checkWin = function (...args) {
  const before = this.winner;
  const result = originalCheckWin(...args);
  if (before === null && this.winner !== null) lastReason = "capture";
  return result;
};
const originalCheckDrawExhaustion = cc.game.checkDrawExhaustion.bind(cc.game);
cc.game.checkDrawExhaustion = function (...args) {
  const before = this.winner;
  const result = originalCheckDrawExhaustion(...args);
  if (before === null && this.winner !== null) lastReason = "exhaustion";
  return result;
};

const DIFFICULTIES = DIFFICULTY === "all" ? ["hard", "normal", "easy"] : [DIFFICULTY];
const RACES = cc.SELECTABLE_RACES.slice();
const RACE_NAME = cc.RACES;
const REASON_LABEL = { capture: "9칸 점령", exhaustion: "소진 시 더 많은 칸 점령", other: "기타" };
const REASON_KEYS = Object.keys(REASON_LABEL);
function matchKey(a, b) { return [a, b].sort().join("|"); }

async function playOne(p1, p2, difficulty, seed) {
  setSeed(seed);
  lastReason = null;
  cc.AI.enabled = true;
  cc.AI.difficulty = difficulty;
  cc.AI.delay = 0;
  cc.AI.player = 1;
  cc.AI.running = false;
  cc.AI.used.clear();
  cc.game.startNew(p1, p2);

  let turnsPlayed = 0;
  while (cc.game.winner === null && turnsPlayed < MAX_TURNS) {
    const current = cc.game.currentPlayer();
    cc.AI.player = current.number;
    cc.AI.token++;
    cc.AI.used.clear();
    await cc.aiTakeTurn(cc.AI.token);
    turnsPlayed++;
  }
  const winner = cc.game.winner;
  const winnerRace = winner === 0 || winner === null ? null : cc.game.players[winner - 1].race;
  const reason = winner === null ? "other" : (lastReason || "other");
  return { winner, winnerRace, reason, turns: cc.game.turnNumber, turnsPlayed };
}

function blankRace() {
  return { wins: 0, losses: 0, draws: 0, reasons: { capture: 0, exhaustion: 0, other: 0 } };
}
function blankStats() {
  const byRace = {};
  for (const r of RACES) byRace[r] = blankRace();
  return { games: 0, draws: 0, unresolved: 0, byRace, reasons: { capture: 0, exhaustion: 0, other: 0 }, turns: 0 };
}
function addStat(stats, a, result) {
  stats.games++;
  stats.turns += result.turns;
  if (result.winner === null) stats.unresolved++;
  if (result.winner === 0) stats.draws++;
  stats.reasons[result.reason]++;
  if (result.winner === 0) for (const r of RACES) stats.byRace[r].draws++;
  if (result.winner === null || result.winner === 0) return;
  const winnerRace = result.winnerRace;
  if (!stats.byRace[winnerRace]) stats.byRace[winnerRace] = blankRace();
  stats.byRace[winnerRace].wins++;
  stats.byRace[winnerRace].reasons[result.reason]++;
  for (const r of RACES) if (r !== winnerRace) stats.byRace[r].losses++;
}

function pct(n, d) { return d > 0 ? Math.round((n * 1000) / d) / 10 : 0; }
function reasonText(reasons, wins) {
  if (!wins) return "해당 승리 없음";
  return REASON_KEYS.map((k) => `${REASON_LABEL[k]} ${pct(reasons[k] || 0, wins)}%`).join(" / ");
}

(async () => {
  const all = {};
  for (const difficulty of DIFFICULTIES) {
    const perMatch = {};
    for (let i = 0; i < RACES.length; i++) {
      for (let j = i + 1; j < RACES.length; j++) {
        const a = RACES[i], b = RACES[j];
        const stats = blankStats();
        for (const [p1, p2] of [[a, b], [b, a]]) {
          for (let n = 0; n < Math.ceil(GAMES / 2); n++) {
            const seed = SEED + difficulty.length * 1000003 + i * 200003 + j * 30011
              + n * 7919 + (p1 === a ? 1 : 500009);
            const result = await playOne(p1, p2, difficulty, seed);
            addStat(stats, a, result);
            if (VERBOSE) {
              console.log(`${difficulty} ${p1} vs ${p2}: winner=${result.winnerRace || result.winner} reason=${result.reason} turns=${result.turns}`);
            }
          }
        }
        perMatch[matchKey(a, b)] = { a, b, ...stats };
      }
    }

    const overall = {};
    for (const r of RACES) overall[r] = blankRace();
    for (const stats of Object.values(perMatch)) {
      for (const r of RACES) {
        const s = stats.byRace[r], o = overall[r];
        o.wins += s.wins; o.losses += s.losses; o.draws += s.draws;
        for (const k of REASON_KEYS) o.reasons[k] += s.reasons[k];
      }
    }
    all[difficulty] = { perMatch, overall };
  }

  if (JSON_OUT) {
    fs.writeFileSync(JSON_OUT, JSON.stringify(all, null, 2), "utf8");
    console.log(`JSON written: ${JSON_OUT}`);
  }

  for (const difficulty of DIFFICULTIES) {
    const data = all[difficulty];
    const first = data.perMatch[Object.keys(data.perMatch)[0]];
    console.log(`\n=== 난이도 ${difficulty} / 매 조합 ${first.games}판 (양방향 균등) ===`);
    for (const stats of Object.values(data.perMatch)) {
      const sa = stats.byRace[stats.a], sb = stats.byRace[stats.b];
      console.log(`\n${RACE_NAME[stats.a]} vs ${RACE_NAME[stats.b]} (${stats.games}판, 평균 ${Math.round(stats.turns / stats.games)}턴)`);
      console.log(`  ${RACE_NAME[stats.a]} 승률 ${pct(sa.wins, stats.games)}% — 승리원인: ${reasonText(sa.reasons, sa.wins)}`);
      console.log(`  ${RACE_NAME[stats.b]} 승률 ${pct(sb.wins, stats.games)}% — 승리원인: ${reasonText(sb.reasons, sb.wins)}`);
      console.log(`  무승부 ${pct(stats.draws, stats.games)}% / 미해결 ${pct(stats.unresolved, stats.games)}%`);
    }
    console.log("\n[종족 종합]");
    for (const r of RACES) {
      const o = data.overall[r];
      const games = o.wins + o.losses + o.draws;
      console.log(`  ${RACE_NAME[r]}: 승률 ${pct(o.wins, games)}% (${o.wins}/${games}), 승리원인: ${reasonText(o.reasons, o.wins)}`);
    }
  }
})().catch((err) => { console.error(err); process.exit(1); });


