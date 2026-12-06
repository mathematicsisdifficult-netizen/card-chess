// 브라우저/Node 양쪽에서 같은 순서로 로드할 수 있는 스모크 테스트
const fs = require("fs");
const path = require("path");
const vm = require("vm");

class FakeElement {
  constructor() {
    this.children = [];
    this.innerHTML = "";
    this.textContent = "";
    this.className = "";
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
const sandbox = {
  console: { log() {}, warn() {}, error() {}, info() {}, debug() {} },
  Math,
  setTimeout: () => 0,
  clearTimeout: () => {},
  setInterval: () => 0,
  clearInterval: () => {},
  requestAnimationFrame: () => 0,
};
sandbox.document = {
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
sandbox.window = sandbox;

const html = fs.readFileSync(path.join(__dirname, "index.html"), "utf8");
const scriptPaths = [...html.matchAll(/<script src="([^"]+)"><\/script>/g)].map((m) => m[1]);
if (scriptPaths.length !== 4) throw new Error("index.html의 스크립트 4개를 찾지 못했습니다.");

vm.createContext(sandbox);
for (const src of scriptPaths) {
  const filename = path.join(__dirname, src);
  vm.runInContext(fs.readFileSync(filename, "utf8"), sandbox, { filename: src });
}
if (typeof sandbox.ROWS === "undefined" && typeof vm.runInContext("ROWS", sandbox) === "undefined") {
  throw new Error("data load failed");
}
if (typeof vm.runInContext("AI", sandbox) === "undefined") {
  throw new Error("AI load failed");
}
console.log("split smoke test passed: 4 scripts loaded, data and AI initialized");
module.exports = { sandbox, vm };
