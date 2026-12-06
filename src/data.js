/* Card Chess ? ??? ?? ??? */

const ROWS = 4;
const COLS = 4;
const Phase = { DRAW: "draw", PLAY: "play", PLAY_END: "play_end" };
const Category = { UNIT: "unit", BUILDING: "building", MAGIC: "magic" };
const BehaviorType = {
  WARRIOR: "warrior",
  ARCHER: "archer",
  RIDER: "rider",
  ARCHER_CAVALRY: "archer_cavalry",
  HEALER: "healer",
  MAGE: "mage",
  SPIRIT: "spirit",
};
const BEHAVIOR_LABEL = {
  warrior: "전사", archer: "궁수", rider: "기병",
  archer_cavalry: "궁기병", healer: "치유사", mage: "마법사", spirit: "정령",
};
const BuildingType = {
  STATUE: "statue",
  FORTRESS: "fortress",
  TENT: "tent",
  MOBILE_FORTRESS: "mobile_fortress",
  TOWER: "tower",
  NORMAL: "normal",
};
// 나무는 건물의 세부 종류가 아니라 패시브 효과 `숲.`로 판정한다. (이름 충돌 방지)
const PassiveEffect = { FOREST: "숲." };
// 굴착 전차의 임시 공격력: 대상 칸이 행동 주체 기준 몇 행인지에 따라 결정된다.
const EXCAVATE_ROW_ATTACK_BONUS = { 1: 1, 2: 2, 3: 3, 4: 4 };
const DIR_ORTHO = [[1, 0], [-1, 0], [0, 1], [0, -1]];
const DIR_DIAG = [[1, 1], [1, -1], [-1, 1], [-1, -1]];
const DIR_8 = [...DIR_ORTHO, ...DIR_DIAG];
// 접두가 붙은 종족은 완전히 다른 종족이다. (도살자 오크 !== 오크)
const RACES = {
  orc: "오크", human: "인간", slaughter_orc: "도살자 오크", treelord_elf: "트리로드 엘프",
  pilot_dwarf: "조종사 드워프",
};

// 개별 규칙 패치 활성화 플래그 (기본: 모두 적용). 승률 실험에서 하나씩만 켜서 비교할 수 있다.
const RULE_PATCH = {
  treeSummon: true,   // 1) 나무 소환 위치 제한
  slaughter: true,    // 2) 도살/도살 건물 발동 횟수 제한
};

const ENGINE_PATCH = {
  // 아래 플래그는 변경 전/후를 같은 빌드에서 분리 검증하기 위한 실험 스위치다. 기본값은 수정 후 규칙.
  heroOwnerTurnOnly: true,     // 영웅 보너스를 현재 턴 소유자에게만 지급
  mobileFortressOnlyBonus: true, // 영웅 보너스 대상을 기동요새로 제한
  anyCrewBoardingRule: true,   // 탑승 중 아군 기동요새는 승무원과 무관하게 기병 규칙
  boardingGraceTurn: false,    // 탑승한 턴에는 추가 행동력(이동기회+공격기회)을 유예하고 다음 아군 턴부터 지급
  firstTurnBoardingLock: false, // 각 플레이어의 첫 자기 턴에는 기동요새 탑승 완료를 다음 자기 턴으로 유예
};

const AI_PATCH = {
  // AI 운영 패치: 상대 탑승 기동요새를 공격 후보로 인식했을 때 우선 타격하도록 점수를 보정한다.
  fortressFocus: false,
  // 완성 기동요새의 위협을 카드 가치에 반영(고정 보너스가 아니라 능력치/추가 행동력(이동·공격 기회)/전진도 기반)
  fortressThreatValue: false,
};

let _nextId = 1;
let _nextEffectId = 1;
function nid() {
  return _nextId++;
}
function eid() {
  return `fx-${_nextEffectId++}`;
}

function deepClone(obj) {
  return JSON.parse(JSON.stringify(obj));
}

function tmpl(name, category, race, opts = {}) {
  const {
    atk = 0,
    hp = 0,
    defense = 0,
    behavior = null,
    building_type = null,
    effect = "",
    keywords = [],
    deck_copies = 2,
    ...meta
  } = opts;
  return {
    id: 0,
    name,
    category,
    race,
    owner: null,
    deck_copies: Math.max(0, Number(deck_copies) || 0),
    atk,
    hp,
    max_hp: hp,
    defense,
    max_defense: defense,
    behavior,
    building_type,
    effect,
    keywords: [...keywords],
    meta: deepClone(meta),
    move_chances: 0,
    attack_chances: 0,
    basic_actions: 0,
    extra_actions: 0,
    used_move_actions: 0,
    used_attack_actions: 0,
    acted: false,
    moved_this_turn: false,
    attacked_this_turn: false,
    summoned: false,
    turn_entered: 0,
    temp_buffs: [],
    merged_parts: [],
    boarded_unit_id: null,
    boarding_origin: null,
    base_atk: null,
    base_hp: null,
    base_defense: null,
  };
}

function ensureBaseStats(card) {
  if (card.base_atk === null || card.base_atk === undefined) card.base_atk = Number(card.atk);
  if (card.base_hp === null || card.base_hp === undefined) card.base_hp = Number(card.max_hp || card.hp);
  if (card.base_defense === null || card.base_defense === undefined) card.base_defense = Number(card.max_defense || card.defense);
}

// 고유 능력치: 덱에 있을 때의 값. 피해·버프·합체 등 어떤 효과도 바꾸지 못한다.
function innateStat(card, stat) {
  ensureBaseStats(card);
  return Number(card["base_" + stat]);
}

function makeInstance(template, owner) {
  const c = deepClone(template);
  c.id = nid();
  c.owner = owner;
  c.max_hp = c.hp;
  c.max_defense = c.defense;
  c.basic_actions = 0;
  c.extra_actions = 0;
  c.used_move_actions = 0;
  c.used_attack_actions = 0;
  c.summoned = false;
  c.temp_buffs = [];
  c.merged_parts = [];
  c.boarded_unit_id = null;
  c.boarding_origin = null;
  c.meta.granted_effects = [];
  c.meta.field_effects = [];
  c.meta.effect_disabled = false;
  c.meta.rejects_field_buffs = false;
  c.meta._permanent_grants_applied = false;
  c.meta.defensive_stances = [];
  c.meta.protection_effects = [];
  ensureBaseStats(c);
  return c;
}

// 소환시 효과: 마법 카드 자신이 필드 카드로 바뀔 때의 최종 능력치를 계산한다.
function summonFormValues(card, spec) {
  const pick = (key, deltaKey, fallback) =>
    spec[key] !== undefined ? Number(spec[key]) : Number(fallback || 0) + Number(spec[deltaKey] || 0);
  return {
    name: spec.name || card.name,
    category: spec.category || card.category,
    race: spec.race || card.race,
    atk: pick("atk", "atk_delta", card.atk),
    hp: pick("hp", "hp_delta", card.hp),
    defense: pick("defense", "defense_delta", card.defense),
  };
}

function createSummonPreview(card, spec) {
  const v = summonFormValues(card, spec);
  const { name, category, race, ...rest } = spec;
  const cfg = getTreeConfig(rest);
  const stage = cfg ? treeStageSpec(cfg, 1) : null;
  return tmpl(treeDisplayName(v.name, 1, cfg), v.category, v.race, {
    ...rest,
    atk: stage ? Number(stage.atk ?? 1) : v.atk,
    hp: stage ? Number(stage.hp ?? 1) : v.hp,
    defense: stage ? Number(stage.defense ?? 0) : v.defense,
    building_type: stage?.building_type || rest.building_type,
  });
}

function applySummonForm(card, spec, owner) {
  if (!card || !spec) return card;
  const originalName = card.name;
  const v = summonFormValues(card, spec);
  const { name, category, race, atk, hp, defense, atk_delta, hp_delta, defense_delta, ...rest } = spec;
  card.owner = owner ?? card.owner;
  card.name = v.name;
  card.category = v.category;
  card.race = v.race;
  card.atk = v.atk;
  card.hp = v.hp;
  card.max_hp = v.hp;
  card.defense = v.defense;
  card.max_defense = v.defense;
  card.behavior = spec.behavior !== undefined ? spec.behavior : (card.behavior ?? null);
  card.building_type = spec.building_type !== undefined ? spec.building_type : (card.building_type ?? null);
  card.effect = spec.effect !== undefined ? spec.effect : card.effect;
  card.keywords = Array.isArray(spec.keywords) ? [...spec.keywords] : [...(card.keywords || [])];
  card.meta = { ...(card.meta || {}), ...deepClone(rest) };
  card.meta.summoned_from_magic = originalName;
  delete card.meta.magic_type;
  delete card.meta.spell;
  card.temp_buffs = [];
  card.merged_parts = [];
  card.boarded_unit_id = null;
  card.boarding_origin = null;
  card.meta.granted_effects = [];
  card.meta.field_effects = [];
  card.meta.effect_disabled = false;
  card.meta.rejects_field_buffs = false;
  card.meta._permanent_grants_applied = false;
  card.meta.defensive_stances = [];
  card.meta.protection_effects = [];
  card.base_atk = card.atk;
  card.base_hp = card.hp;
  card.base_defense = card.defense;
  return card;
}

// 녹지화·숲의 사원이 소환하는 고유효과 없는 나무. 덱에는 넣지 않는 전용 템플릿이다.
// 씨앗(1/1) → 묘목(2/2, 수용 가능) → 고목(ATK 3 / HP 3 / DEF 3)으로 성장한다.
const PLAIN_TREE_TEMPLATE = tmpl("나무", "building", "treelord_elf", {
  atk: 3, hp: 3, defense: 0, building_type: BuildingType.STATUE, deck_copies: 0,
  passive_effects: [PassiveEffect.FOREST],
  effect: "고유효과 없음. 묘목 이상의 성장 단계에서 유닛을 수용할 수 있다.",
  tree: {
    atk: 3, hp: 3, defense: 3,
    mature_building_type: BuildingType.STATUE,
    behavior: null,
    stages: [
      {
        stage: 1, name: "씨앗", atk: 1, hp: 1, defense: 0,
        building_type: BuildingType.STATUE, host: false, effects: false,
      },
      {
        stage: 2, name: "묘목", atk: 2, hp: 2, defense: 0,
        building_type: BuildingType.STATUE, host: true, effects: false,
      },
      {
        stage: 3, name: "", atk: 3, hp: 3, defense: 3,
        building_type: BuildingType.STATUE, host: true, effects: true, effect: "",
      },
    ],
  },
});

// 도살로 소환되는 고기. 석상 행동규칙을 따르며 능력치는 트리거 유닛의 고유값으로 설정된다.
const MEAT_TEMPLATE = tmpl("고기", "building", "slaughter_orc", {
  atk: 0, hp: 1, defense: 0, building_type: BuildingType.STATUE, deck_copies: 0,
  keywords: ["meat"], meat: true,
  effect: "석상. 도살의 트리거가 된 유닛의 고유 ATK/HP를 가진 채 소환된다. 이동·공격 불가.",
});



// 사제들이 소환하는 정령 유닛. 덱에는 넣지 않는 전용 템플릿이다.
const PRIEST_SPIRIT_TEMPLATES = {
  forest: tmpl("숲의 정령", "unit", "treelord_elf", {
    atk: 0, hp: 2, defense: 0, behavior: BehaviorType.SPIRIT, deck_copies: 0,
    effect: "정령. 8방향 1칸 이동, 공격 불가. 이동 1회에 행동력 1을 소모한다.",
  }),
  sun: tmpl("태양 정령", "unit", "treelord_elf", {
    atk: 0, hp: 2, defense: 0, behavior: BehaviorType.SPIRIT, deck_copies: 0,
    effect: "정령. 8방향 1칸 이동, 공격 불가. 이동 1회에 행동력 1을 소모한다.",
  }),
  wind: tmpl("바람 정령", "unit", "treelord_elf", {
    atk: 0, hp: 2, defense: 0, behavior: BehaviorType.SPIRIT, deck_copies: 0,
    effect: "정령. 8방향 1칸 이동, 공격 불가. 이동 1회에 행동력 1을 소모한다.",
  }),
};



const CARD_POOL = {
  orc: {
    unit: [
      tmpl("오크 전사", "unit", "orc", { atk: 2, hp: 3, defense: 1, behavior: "warrior", effect: "기본 전사. 배치시: 인접 아군 전사 ATK+1(이번 턴)." }),
      tmpl("오크 궁수", "unit", "orc", { atk: 2, hp: 2, defense: 0, behavior: "archer", effect: "이동 또는 공격 중 하나만 가능." }),
      tmpl("오크 기병", "unit", "orc", { atk: 2, hp: 3, defense: 1, behavior: "rider", effect: "공격 전 이동 필요." }),
      tmpl("오크 기사", "unit", "orc", { atk: 3, hp: 3, defense: 1, behavior: "rider", kill_extra_action: 1, effect: "기병 규칙(공격 전 이동 필요). 적을 처치할 때마다 추가 행동력(이동기회+공격기회)+1." }),
      tmpl("오크 창병", "unit", "orc", { atk: 3, hp: 3, defense: 3, behavior: "warrior", slaughter: true, effect: "도살: 전투로 적 유닛을 처치하면 그 자리에 고기를 소환한다. (아군 턴당 1회)" }),

    ],
    building: [
      tmpl("오크 요새", "building", "orc", { atk: 1, hp: 4, defense: 2, building_type: "fortress", effect: "아군의 턴마다 공격기회 1(8방향, 사거리 1). 이동 불가. 추가 행동력으로 규칙이 바뀌지 않고 지정 대상이 될 수 없다." }),
      tmpl("오크 천막", "building", "orc", { atk: 0, hp: 3, defense: 1, building_type: "tent", effect: "아군의 턴마다 이동기회 1(8방향, 사거리 1). 공격 불가. 추가 행동력으로 규칙이 바뀌지 않고 지정 대상이 될 수 없다." }),
      tmpl("오크 석상", "building", "orc", { atk: 0, hp: 5, defense: 3, building_type: "statue", effect: "이동/공격 불가. 추가 행동력 지정 대상이 될 수 없고, 받아도 행동하지 않는다." }),
      // 규칙 예시 카드: 기본 덱에는 넣지 않고, 효과 엔진 확인/향후 덱 구성용으로 정의한다.
      tmpl("오크 결속 탑", "building", "orc", {
        atk: 0, hp: 4, defense: 1, building_type: "fortress", deck_copies: 0,
        effect: "필드 버프: 필드의 아군 유닛 ATK+1. 이 건물의 효과가 무력화/파괴/처치/묘지 이동되면 버프도 사라진다.",
        field_buff: { stat: "atk", value: 1, target_kinds: ["unit"], effect_tag: "orc_field_atk" },
      }),
      tmpl("오크 대장간", "building", "orc", {
        atk: 0, hp: 3, defense: 1, building_type: "fortress", deck_copies: 0,
        effect: "배치시: 인접한 아군 유닛 ATK+2를 영구 부여. 이 건물이 파괴되어도 부여는 유지.",
        permanent_grants: { stat: "atk", value: 2, target_kinds: ["unit"], target_scope: "adjacent", effect_tag: "permanent_atk" },
      }),
    ],
    magic: [
      tmpl("전쟁 함성", "magic", "orc", { effect: "아군 유닛 1장 ATK+1(이번 턴).", spell: "buff_atk", spell_value: 1 }),
      tmpl("거친 회복", "magic", "orc", { effect: "아군 유닛/건물 1장 HP+2(최대 HP까지, 방어력 무시).", spell: "heal_hp", spell_value: 2 }),
      tmpl("야전 병원", "magic", "orc", { effect: "지정 칸과 인접 아군 전체 HP+2. 최대 HP인 카드는 회복되지 않음.", spell: "heal_area", spell_value: 2 }),
      tmpl("혈통 회복", "magic", "orc", { effect: "내 오크 종족 전체 HP+2. 최대 HP인 카드는 회복되지 않음.", spell: "heal_race", spell_value: 2, target_race: "orc" }),

      tmpl("돌진 명령", "magic", "orc", { effect: "아군 유닛 1장에게 추가 행동력+1(이동기회+공격기회).", spell: "extra_action", spell_value: 1 }),
      tmpl("화염 타격", "magic", "orc", { effect: "적 유닛/건물 1장에게 2 효과 피해(방어력 무시).", spell: "damage_hp", spell_value: 2 }),
      tmpl("오크 결속", "magic", "orc", { effect: "내 오크 종족 전체 DEF+2(이번 턴). 다른 플레이어의 오크는 영향 없음.", spell: "race_buff", spell_value: 2, stat: "defense", target_race: "orc", duration: "this_turn" }),
      tmpl("영구 강화", "magic", "orc", {
        effect: "아군 유닛/건물 1장에게 ATK+2를 영구 부여. 부여한 마법이 묘지로 가도 사라지지 않음.",
        spell: "grant_permanent", spell_value: 2, stat: "atk",
        target_kinds: ["unit", "building"], effect_tag: "permanent_atk", deck_copies: 0,
      }),
      tmpl("효과 무력화", "magic", "orc", {
        effect: "지정한 카드의 부여 효과를 제거하거나, 그 카드가 발생시키는 필드 버프를 무력화한다.",
        spell: "nullify_effect", target_side: "any", deck_copies: 0,
      }),

      tmpl("덫", "magic", "orc", {
        effect: "소환 마법. 빈 칸에 소환되면 0/1 요새가 됨. 마법 파괴 면역. 전투 파괴 시 공격자 마법 파괴.",
        magic_type: "summon",
        summon_as: {
          name: "덫", category: "building", race: "orc",
          atk: 0, hp: 1, defense: 0, building_type: "fortress",
          effect: "마법 파괴 면역. 전투로 파괴 시 공격 유닛 마법 파괴.",
          immune_magic: true, trap_retaliation: true, allow_coexist: true,
        },
      }),
      tmpl("골렘 소환", "magic", "orc", {
        effect: "소환 마법. 빈 칸을 지정해 자신을 4/4 유닛(전사)으로 소환한다.",
        magic_type: "summon", deck_copies: 0,
        summon_as: {
          name: "골렘", category: "unit", race: "orc",
          atk: 4, hp: 4, defense: 0, behavior: "warrior",
          effect: "소환된 골렘. 행동규칙은 전사.",
        },
      }),
      tmpl("나무 소환", "magic", "orc", {
        effect: "소환 마법. 나무를 소환한다. 이름 뒤 (씨앗) 1/1 → (묘목) 2/2·수용 → 성장 완료 시 고유 이름·효과·능력치(3/3).",
        magic_type: "summon", deck_copies: 0,
        summon_as: {
          name: "나무", category: "building", race: "orc",
          atk: 3, hp: 3, defense: 0, building_type: "normal",
          effect: "성장 완료 효과: 필드의 아군 유닛 ATK+1.",
          passive_effects: [PassiveEffect.FOREST],
          tree: {
            behavior: "warrior",
            mature_building_type: "normal",
            mature_meta: {
              field_buff: { stat: "atk", value: 1, target_kinds: ["unit"], effect_tag: "tree_mature_atk" },
            },
          },
        },
      }),
      tmpl("진형 치유", "magic", "orc", {
        effect: "공간 지정 마법. 빈 칸과 상하좌우 인접한 아군 전체 HP+1(over heal 없음).",
        space_target: true, space_effect: { kind: "heal_area", value: 1 }, deck_copies: 0,
      }),
      tmpl("보호", "magic", "orc", {
        effect: "아군 유닛 1장을 보호한다. 보호할 아군 유닛 1장을 추가 지정한다. 보호된 유닛이 전투 공격을 받으면 보호자가 대신 피해를 받는다.",
        spell: "protect", target_kinds: ["unit"],
        secondary_target: { side: "ally", kinds: ["unit"], role: "protector" }, deck_copies: 0,
      }),
    ],
  },
  human: {
    unit: [
      tmpl("인간 전사", "unit", "human", { atk: 2, hp: 3, defense: 1, behavior: "warrior", effect: "기본 전사." }),
      tmpl("인간 궁수", "unit", "human", { atk: 2, hp: 2, defense: 0, behavior: "archer", effect: "이동 또는 공격 중 하나만 가능." }),
      tmpl("인간 기사", "unit", "human", { atk: 2, hp: 3, defense: 1, behavior: "rider", kill_extra_action: 1, effect: "기병 규칙(공격 전 이동 필요). 적을 처치할 때마다 추가 행동력(이동기회+공격기회)+1." }),
      tmpl("인간 도살꾼", "unit", "human", { atk: 3, hp: 3, defense: 3, behavior: "warrior", slaughter: true, effect: "도살: 전투로 적 유닛을 처치하면 그 자리에 고기를 소환한다. (아군 턴당 1회)" }),

      tmpl("인간 기병", "unit", "human", { atk: 2, hp: 3, defense: 1, behavior: "rider", effect: "공격 전 이동 필요." }),
    ],
    building: [
      tmpl("인간 요새", "building", "human", { atk: 1, hp: 4, defense: 2, building_type: "fortress", effect: "추가 행동력(이동기회+공격기회) 부여 시 공격 가능." }),
      tmpl("인간 천막", "building", "human", { atk: 0, hp: 3, defense: 1, building_type: "tent", effect: "추가 행동력(이동기회+공격기회) 부여 시 이동 가능." }),
      tmpl("인간 석상", "building", "human", { atk: 0, hp: 5, defense: 3, building_type: "statue", effect: "이동/공격/추가 행동력 불가." }),
      tmpl("인간 결속 탑", "building", "human", {
        atk: 0, hp: 4, defense: 1, building_type: "fortress", deck_copies: 0,
        effect: "필드 버프: 필드의 아군 유닛 ATK+1. 이 건물의 효과가 무력화/파괴/처치/묘지 이동되면 버프도 사라진다.",
        field_buff: { stat: "atk", value: 1, target_kinds: ["unit"], effect_tag: "human_field_atk" },
      }),
      tmpl("인간 대장간", "building", "human", {
        atk: 0, hp: 3, defense: 1, building_type: "fortress", deck_copies: 0,
        effect: "배치시: 인접한 아군 유닛 ATK+2를 영구 부여. 이 건물이 파괴되어도 부여는 유지.",
        permanent_grants: { stat: "atk", value: 2, target_kinds: ["unit"], target_scope: "adjacent", effect_tag: "permanent_atk" },
      }),
    ],
    magic: [
      tmpl("축복", "magic", "human", { effect: "아군 유닛/건물 1장 HP+2(최대 HP까지, 방어력 무시).", spell: "heal_hp", spell_value: 2 }),
      tmpl("정밀 사격", "magic", "human", { effect: "적 유닛/건물 1장에게 2 효과 피해(방어력 무시).", spell: "damage_hp", spell_value: 2 }),
      tmpl("재정비", "magic", "human", { effect: "아군 유닛 1장에게 추가 행동력+1(이동기회+공격기회).", spell: "extra_action", spell_value: 1 }),
      tmpl("수호 방패", "magic", "human", {
        effect: "아군 유닛/건물 1장에게 DEF+1을 영구 부여. 방패 마법이 묘지로 가도 사라지지 않음.",
        spell: "grant_permanent", spell_value: 1, stat: "defense",
        target_kinds: ["unit", "building"], effect_tag: "shield", deck_copies: 2,
      }),
      tmpl("광역 축복", "magic", "human", { effect: "지정 칸과 인접 아군 전체 HP+2. 최대 HP인 카드는 회복되지 않음.", spell: "heal_area", spell_value: 2 }),
      tmpl("성체 축복", "magic", "human", { effect: "필드의 아군 전체 HP+1. 모두 최대 HP여도 발동하며 over heal은 없음.", spell: "heal_field", spell_value: 1 }),

      tmpl("인간 결속", "magic", "human", { effect: "내 인간 종족 전체 DEF+2(이번 턴). 다른 플레이어의 인간은 영향 없음.", spell: "race_buff", spell_value: 2, stat: "defense", target_race: "human", duration: "this_turn" }),
      tmpl("영구 강화", "magic", "human", {
        effect: "아군 유닛/건물 1장에게 ATK+2를 영구 부여. 부여한 마법이 묘지로 가도 사라지지 않음.",
        spell: "grant_permanent", spell_value: 2, stat: "atk",
        target_kinds: ["unit", "building"], effect_tag: "permanent_atk", deck_copies: 0,
      }),
      tmpl("효과 무력화", "magic", "human", {
        effect: "지정한 카드의 부여 효과를 제거하거나, 그 카드가 발생시키는 필드 버프를 무력화한다.",
        spell: "nullify_effect", target_side: "any", deck_copies: 0,
      }),

      tmpl("덫", "magic", "human", {
        effect: "소환 마법. 빈 칸에 소환되면 0/1 요새가 됨. 마법 파괴 면역. 전투 파괴 시 공격자 마법 파괴.",
        magic_type: "summon",
        summon_as: {
          name: "덫", category: "building", race: "human",
          atk: 0, hp: 1, defense: 0, building_type: "fortress",
          effect: "마법 파괴 면역. 전투로 파괴 시 공격 유닛 마법 파괴.",
          immune_magic: true, trap_retaliation: true, allow_coexist: true,
        },
      }),
      tmpl("골렘 소환", "magic", "human", {
        effect: "소환 마법. 빈 칸을 지정해 자신을 4/4 유닛(전사)으로 소환한다.",
        magic_type: "summon", deck_copies: 0,
        summon_as: {
          name: "골렘", category: "unit", race: "human",
          atk: 4, hp: 4, defense: 0, behavior: "warrior",
          effect: "소환된 골렘. 행동규칙은 전사.",
        },
      }),
      tmpl("나무 소환", "magic", "human", {
        effect: "소환 마법. 나무를 소환한다. 이름 뒤 (씨앗) 1/1 → (묘목) 2/2·수용 → 성장 완료 시 고유 이름·효과·능력치(3/3).",
        magic_type: "summon", deck_copies: 0,
        summon_as: {
          name: "나무", category: "building", race: "human",
          atk: 3, hp: 3, defense: 0, building_type: "normal",
          effect: "성장 완료 효과: 필드의 아군 유닛 ATK+1.",
          passive_effects: [PassiveEffect.FOREST],
          tree: {
            behavior: "warrior",
            mature_building_type: "normal",
            mature_meta: {
              field_buff: { stat: "atk", value: 1, target_kinds: ["unit"], effect_tag: "tree_mature_atk" },
            },
          },
        },
      }),
      tmpl("진형 치유", "magic", "human", {
        effect: "공간 지정 마법. 빈 칸과 상하좌우 인접한 아군 전체 HP+1(over heal 없음).",
        space_target: true, space_effect: { kind: "heal_area", value: 1 }, deck_copies: 0,
      }),
      tmpl("보호", "magic", "human", {
        effect: "아군 유닛 1장을 보호한다. 보호할 아군 유닛 1장을 추가 지정한다. 보호된 유닛이 전투 공격을 받으면 보호자가 대신 피해를 받는다.",
        spell: "protect", target_kinds: ["unit"],
        secondary_target: { side: "ally", kinds: ["unit"], role: "protector" }, deck_copies: 0,
      }),
    ],
  },
  // 접두 종족: '도살자 오크'는 '오크'와 다른 종족이다.
  slaughter_orc: {
    unit: [
      tmpl("double blade", "unit", "slaughter_orc", {
        atk: 3, hp: 3, defense: 0, behavior: "warrior", slaughter: true,
        effect: "도살: 전투로 적 유닛을 처치하면 그 자리에 고기를 소환한다. (아군 턴당 1회)",
      }),
      tmpl("wolf hunter", "unit", "slaughter_orc", {
        atk: 2, hp: 2, defense: 0, behavior: "rider", slaughter: true,
        effect: "도살: 공격 전 이동 필요. 전투로 적 유닛을 처치하면 그 자리에 고기를 소환한다.",
      }),
      tmpl("갈고리 투척자", "unit", "slaughter_orc", {
        atk: 2, hp: 1, defense: 0, behavior: "archer", slaughter: true,
        effect: "도살: 이동 또는 공격 중 하나만 가능. 전투로 적 유닛을 처치하면 그 자리에 고기를 소환한다.",
      }),
    ],
    building: [
      tmpl("늑대 푸줏간", "building", "slaughter_orc", {
        atk: 0, hp: 3, defense: 0, building_type: BuildingType.STATUE,
        effect: "아군의 턴마다 한 번 해체할 수 있다. 해체한 고기의 고유 공격력만큼 아군 유닛에게 영구 부여한다.",
        butcher_dismantle: { cost: "none", stat: "atk", label: "해체" },
      }),
      tmpl("돼지 푸줏간", "building", "slaughter_orc", {
        atk: 0, hp: 3, defense: 0, building_type: BuildingType.STATUE,
        effect: "아군의 턴마다 한 번 해체할 수 있다. 해체한 고기의 고유 체력만큼 아군 유닛에게 영구 부여한다.",
        butcher_dismantle: { cost: "none", stat: "max_hp", label: "해체" },
      }),
      tmpl("오크 푸줏간", "building", "slaughter_orc", {
        atk: 0, hp: 3, defense: 0, building_type: BuildingType.STATUE,
        effect: "이 카드가 필드에 있는 한, 적에게 처치·파괴된 모든 아군 유닛은 도살되어 아군 소유의 고기로 소환된다.",
        slaughter_on_ally_death: true,
      }),
    ],
    magic: [
      tmpl("내장 손질", "magic", "slaughter_orc", {
        effect: "지정 공격 마법. 최대 HP가 아닌 적 유닛 1장을 파괴한다. 비전투 파괴이므로 도살은 발동하지 않는다.",
        spell: "destroy_unit", spell_value: 0, target_kinds: ["unit"],
      }),
      tmpl("뼈와 살", "magic", "slaughter_orc", {
        effect: "너프. 피해를 입은 적 유닛과 아군 유닛을 각각 지정한다. 적을 마법 파괴한 뒤 그 고유 HP만큼 아군 유닛에 ATK를 영구 부여한다. 비전투 파괴이므로 도살은 발동하지 않는다.",
        spell: "slaughter_grant", stat: "atk", target_kinds: ["unit"],
        secondary_target: { side: "ally", kinds: ["unit"] },
      }),
      tmpl("덫", "magic", "slaughter_orc", {
        effect: "소환 마법. 석상 타입 건물(0/1). 전투로 처치될 때 처치한 유닛/건물을 처치한다. 도살은 발동하지 않는다.",
        magic_type: "summon",
        summon_as: {
          name: "덫", category: "building", race: "slaughter_orc",
          atk: 0, hp: 1, defense: 0, building_type: "statue",
          effect: "전투로 처치될 때 공격자를 처치한다. 도살은 발동하지 않는다.",
          trap_retaliation: true, trap_retaliation_kill: true,
          allow_coexist: true,
        },
      }),
      tmpl("보호", "magic", "slaughter_orc", {
        effect: "아군 유닛 1장을 보호한다. 보호할 아군 유닛 1장을 추가 지정한다. 보호된 유닛이 전투 공격을 받으면 보호자가 대신 피해를 받는다.",
        spell: "protect", target_kinds: ["unit"],
        secondary_target: { side: "ally", kinds: ["unit"], role: "protector" }, deck_copies: 0,
      }),
    ],
  },
  // 트리로드 엘프: 나무와 함께 운영하는 종족
  treelord_elf: {
    unit: [
      tmpl("숲의 사제", "unit", "treelord_elf", {
        atk: 0, hp: 3, defense: 0, behavior: BehaviorType.MAGE,
        effect: "마법사. 패시브: 이 유닛이 파괴한 적 유닛/건물에 귀환을 발동시킨다. 소환된 나무는 아군 소유. 액티브: 사거리 1 내 아군 유닛/건물 1장에 귀환 부여(중복 불가). 아군 턴 1회, 행동력 1 소모.",
        return_on_kill: true,
        priest_return_grant: { cost: "extra_action", range: 1, label: "귀환 부여" },
      }),
      tmpl("태양의 사제", "unit", "treelord_elf", {
        atk: 1, hp: 3, defense: 0, behavior: BehaviorType.MAGE,
        effect: "마법사. 액티브: 필드 위 아군 유닛/건물 1장을 지정해 HP+1. 아군 턴 1회, 행동력 1 소모.",
        priest_heal: { cost: "extra_action", value: 1, label: "치유" },
      }),
      tmpl("바람의 사제", "unit", "treelord_elf", {
        atk: 0, hp: 3, defense: 0, behavior: BehaviorType.MAGE,
        effect: "마법사. 액티브: 공존 중이지 않은 아군 바람 사원 1장에 바람 정령(정령, 0/2)을 소환한다. 아군 턴에 1회. 필드의 바람 정령 수가 바람 사원 수 이상이면 사용할 수 없다.",
        priest_spirit_summon: { cost: "extra_action", building: "바람 사원", spirit: "wind", label: "바람 정령 소환" },
      }),
    ],
    building: [
      tmpl("태양 사원", "building", "treelord_elf", {
        atk: 3, hp: 4, defense: 0, building_type: BuildingType.STATUE,
        allows_unit_coexist: true, coexist_mode: "housing",
        effect: "패시브: 수용 가능. 액티브: 아군의 턴에 한 번, 지정한 나무의 성장 단계를 고목 상태로 만든다.",
        temple_growth: { cost: "none" },
      }),
      tmpl("숲의 사원", "building", "treelord_elf", {
        atk: 3, hp: 4, defense: 0, building_type: BuildingType.STATUE,
        allows_unit_coexist: true, coexist_mode: "housing",
        effect: "패시브: 수용 가능. 액티브: 아군의 턴에 한 번, 빈 칸에 고유효과 없는 나무를 씨앗 상태로 소환한다. 이 나무는 수용·성장 효과만 가진다. 고목의 HP/DEF는 (3/3)이다.",
        temple_summon: { cost: "none", tree: "plain_tree" },
      }),
      tmpl("바람 사원", "building", "treelord_elf", {
        atk: 3, hp: 4, defense: 0, building_type: BuildingType.STATUE,
        allows_unit_coexist: true, coexist_mode: "housing",
        effect: "패시브: 수용 가능. 액티브: 아군의 턴에 한 번, 아군 유닛 1장에게 추가 행동력(이동기회+공격기회)+1을 부여한다.",
        temple_extra_action: { cost: "none", value: 1 },
      }),
    ],
    magic: [
      tmpl("녹지화", "magic", "treelord_elf", {
        effect: "공간마법, 소환마법. 선택한 행의 모든 빈칸에 고유효과 없는 나무(3/3)를 씨앗 상태로 소환한다. 단, 그 행에 적군 카드가 존재하면 사용할 수 없다.",
        magic_type: "space_summon", space_target: true,
        space_effect: { kind: "tree_row", tree: "plain_tree" }, deck_copies: 2,
      }),
      tmpl("과속성장", "magic", "treelord_elf", {
        effect: "버프 마법. 지정한 아군 나무를 즉시 고유 이름·효과·능력치(3/3)로 성장 완료시킨다.",
        spell: "rapid_growth", target_kinds: ["building"], deck_copies: 2,
      }),
      tmpl("나무의 희생", "magic", "treelord_elf", {
        effect: "버프 마법. 지정한 나무를 파괴하고 지정한 아군 유닛에게 그 나무의 고유 능력치를 부여한다. 나무의 효과는 이전되지 않는다. 유닛을 수용한 나무는 지정할 수 없다.",
        spell: "tree_sacrifice", target_kinds: ["building"],
        secondary_target: { side: "ally", kinds: ["unit"] }, deck_copies: 2,
      }),
    ],
  },
  // 조종사 드워프: 탑승 시 각기 다른 효과를 얻는 기동요새
  pilot_dwarf: {
    unit: [
      tmpl("수석 조종사", "unit", "pilot_dwarf", {
        atk: 5, hp: 5, defense: 2, behavior: "warrior", deck_copies: 2,
        effect: "조종효과: 기동요새는 추가 행동력+1(이동기회+공격기회)을 획득한다.",
        control: { id: "extra_action", value: 1 },
        no_attack: true,
      }),
      tmpl("수석 정비사", "unit", "pilot_dwarf", {
        atk: 2, hp: 4, defense: 2, behavior: "warrior", deck_copies: 2,
        effect: "조종효과: 기동요새는 체력을 2 회복한다.",
        control: { id: "heal", value: 2 },
      }),
      tmpl("수석 노동자", "unit", "pilot_dwarf", {
        atk: 3, hp: 3, defense: 3, behavior: "warrior", deck_copies: 2,
        effect: "이 유닛은 자신의 위치에 재건설 효과를 사용할 수 있다. 이 카드는 재건설을 게임 종료시까지 한 번만 사용할 수 있다.",
        reconstruct: { location: "self", uses: 1 },
      }),
    ],
    building: [
      tmpl("돌진 전차", "building", "pilot_dwarf", {
        atk: 4, hp: 4, defense: 4, building_type: "mobile_fortress",
        coexist_mode: "boarding", deck_copies: 2,
        keywords: ["demolition:2"], demolition: 2,
        passive_effects: ["demolition"],
        boarding_effects: ["siege", "advance_only", "overkill"],
        effect: "패시브: 철거+2. 탑승 시 패시브: 공성, 전진만 가능, 압살.",
      }),
      tmpl("굴착 전차", "building", "pilot_dwarf", {
        atk: 1, hp: 6, defense: 2, building_type: "mobile_fortress",
        coexist_mode: "boarding", deck_copies: 2,
        keywords: ["demolition:2"], demolition: 2,
        passive_effects: ["demolition"],
        boarding_effects: ["siege", "excavate"],
        excavate: { row_bonus: { ...EXCAVATE_ROW_ATTACK_BONUS } },
        effect: "패시브: 철거+2. 탑승 시 공성. 탑승 시 액티브: 추가 소모 없이 이동가능 범위의 빈칸을 굴착한다. 그 칸의 행에 따라 임시 공격력을 얻고, 다음 공격을 한 번 강화한다.",
      }),
      tmpl("칼날 전차", "building", "pilot_dwarf", {
        atk: 2, hp: 4, defense: 4, building_type: "mobile_fortress",
        coexist_mode: "boarding", deck_copies: 2,
        keywords: ["demolition:2"], demolition: 2,
        passive_effects: ["demolition"],
        boarding_effects: ["siege", "spin"],
        effect: "패시브: 철거+2. 탑승 시 공성. 탑승 시 이동기회 1을 소모해 회전할 수 있다. (기병 규칙 적용)",
      }),
    ],
    magic: [
      tmpl("퇴거명령", "magic", "pilot_dwarf", {
        effect: "광역 너프. 아군의 플레이 턴에 사용하고 다음 턴(적 턴)에 발동한다. 적의 모든 공존 가능 건물에 퇴거 표식을 남기며, 표식이 남은 건물이 유닛과 공존하면 강제로 분리한다.",
        magic_type: "delayed_global", spell: "eviction_order", trigger_delay: 1,
        deck_copies: 2,
      }),
      tmpl("강제 철거", "magic", "pilot_dwarf", {
        effect: "지정 마법. 아군의 플레이 턴에 적 건물 1장을 파괴한다. 공존 중인 건물이면 유닛을 강제 분리한 뒤 파괴한다.",
        spell: "destroy_building", target_kinds: ["building"], deck_copies: 2,
      }),
      tmpl("just sit", "magic", "pilot_dwarf", {
        effect: "소환 마법. 미 탑승 아군 탑승 요새 1장을 지정한다. 고유 능력이 없는 견습 조종사(2/2+2, 전사)를 그 요새에 탑승시킨다.",
        magic_type: "summon", summon_on: "unboarded_mobile_fortress", deck_copies: 2,
        summon_as: {
          name: "견습 조종사", category: "unit", race: "pilot_dwarf",
          atk: 2, hp: 2, defense: 2, behavior: "warrior",
          effect: "고유 능력이 없는 견습 조종사.", allow_coexist: true,
        },
      }),
    ],
  },
};

const SELECTABLE_RACES = ["slaughter_orc", "treelord_elf", "pilot_dwarf"];
// 프로모션 전용 영웅 유닛: 각 종족 1장, 드로우 불가
const HERO_BY_RACE = {
  orc: tmpl("오크 영웅", "unit", "orc", {
    atk: 4, hp: 4, defense: 2, behavior: "warrior", hero: true, not_drawable: true, deck_copies: 0,
  }),
  human: tmpl("인간 영웅", "unit", "human", {
    atk: 4, hp: 4, defense: 2, behavior: "warrior", hero: true, not_drawable: true, deck_copies: 0,
  }),
  slaughter_orc: tmpl("갈고리 도살자", "unit", "slaughter_orc", {
    atk: 3, hp: 6, defense: 0, behavior: "warrior",
    hook_execute: true, hero_maxhp_aura: 2, hero_lifesteal: true,
    hero: true, not_drawable: true, deck_copies: 0,
    effect: "패시브: 자신을 제외한 모든 아군 유닛·건물의 최대 HP를 +2한다(치유하지 않는다). 모든 아군 유닛은 전투로 적에게 준 피해만큼 체력을 회복한다(갈고리 처형으로 입힌 피해로는 회복하지 않는다). 액티브(갈고리 처형): 같은 행이나 열에 있고 사이에 장애물이 없으며 내 공격력으로 처치할 수 있는 적 1장을 파괴한다. 행동력 소모 없이 아군의 턴당 1회 발동한다.",
  }),
  treelord_elf: tmpl("엔트로드", "unit", "treelord_elf", {
    atk: 5, hp: 5, defense: 0, behavior: "warrior",
    forest_lord: true,
    hero: true, not_drawable: true, deck_copies: 0,
    effect: "패시브(숲의 지배): 아군 유닛과 건물을 모두 현재 능력치를 가진 고유 효과 없는 고목 나무로 만든다. 모든 아군 고목 나무는 매 턴 종료 시마다 ATK+1/HP+1을 영구 부여받는다. 액티브(엔트 소환): 모든 아군 고목 나무를 파괴하고 그 자리에 그 나무의 능력치를 가진 엔트(전사, 고유 효과: 귀환)를 소환한다. 행동력 1 소모.",
  }),
  pilot_dwarf: tmpl("폭주 전차", "unit", "pilot_dwarf", {
    atk: 4, hp: 4, defense: 2, behavior: "rider",
    hero: true, not_drawable: true, deck_copies: 0,
    building_kill_action_aura: 1, fortress_fuse: true,
    effect: "기병 규칙(공격 전 이동 필요). 패시브: 모든 아군 건물이 적을 처치할 때마다 추가 행동력+1을 얻는다. 액티브(폭주 요새, 게임당 1회): 미탑승 아군 기동요새에 탑승 상태를 영구히 부여해 융합한다. 탑승자(이 유닛)와 기동요새를 모두 파괴하고, 그 자리에 둘의 공격력/체력/방어력을 합산한 폭주 요새(고유 효과 없는 기병 유닛)를 소환한다.",
  }),
};

// 변이 결과 유닛: 원본 카드의 이름/효과를 사용하지 않는 별개 카드
const MUTATED_BY_RACE = {
  treelord_elf: tmpl("엔트", "unit", "treelord_elf", {
    atk: 0, hp: 0, defense: 0, behavior: "warrior",
    keywords: ["return"], return: true, not_drawable: true, deck_copies: 0,
    effect: "전사. 고유 효과: 귀환. 엔트 소환의 트리거가 된 나무의 능력치로 소환된다. 파괴되면 그 자리에 나무가 돋아난다.",
  }),
};

// 폭주 전차 액티브의 융합 결과 유닛: 능력치는 탑승자+기동요새 합산으로 소환 시 결정된다.
const FORTRESS_FUSE_TEMPLATE = tmpl("폭주 요새", "unit", "pilot_dwarf", {
  atk: 0, hp: 0, defense: 0, behavior: "rider",
  not_drawable: true, deck_copies: 0,
  effect: "기병 규칙(공격 전 이동 필요). 고유 효과 없음.",
});

function shuffle(arr) {
  for (let i = arr.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [arr[i], arr[j]] = [arr[j], arr[i]];
  }
  return arr;
}

function buildDecks(race, owner) {
  const pool = CARD_POOL[race];
  const decks = { unit: [], building: [], magic: [] };
  for (const cat of ["unit", "building", "magic"]) {
    const cards = [];
    for (const t of pool[cat]) {
      const copies = Number(t.deck_copies ?? 2);
      for (let i = 0; i < copies; i++) cards.push(makeInstance(t, owner));
    }
    shuffle(cards);
    decks[cat] = cards;
  }
  return decks;
}

function hasKeyword(card, key) {
  if (!card) return false;
  return (card.keywords && card.keywords.includes(key)) || Boolean(card.meta && card.meta[key]);
}
function removeKeywordEffect(card, key) {
  if (!card || !hasKeyword(card, key)) return false;
  if (Array.isArray(card.keywords)) card.keywords = card.keywords.filter((k) => k !== key);
  if (card.meta) {
    delete card.meta[key];
    card.meta[`deleted_${key}`] = true;
  }
  return true;
}
function keywordValue(card, key) {
  if (!card) return 0;
  const metaValue = Number(card.meta?.[key]);
  if (Number.isFinite(metaValue) && metaValue > 0) return metaValue;
  for (const entry of (Array.isArray(card.keywords) ? card.keywords : [])) {
    const match = String(entry).match(new RegExp(`^${key}[:=]([0-9]+)$`));
    if (match) return Math.max(0, Number(match[1]) || 0);
  }
  return 0;
}
function demolitionValue(card) {
  return keywordValue(card, "demolition") || keywordValue(card, "철거");
}
function advanceDirection(playerNum) {
  return playerNum === 1 ? -1 : 1;
}
function hasAdvance(card, gameRef = game) {
  return hasEffectiveKeyword(card, "advance", gameRef) || hasEffectiveKeyword(card, "전진", gameRef);
}
function hasSiege(card, gameRef = game) {
  return hasEffectiveKeyword(card, "siege", gameRef) || hasEffectiveKeyword(card, "공성", gameRef);
}
function hasOverkill(card, gameRef = game) {
  if (!card || !canUsePassiveEffects(card)) return false;
  return hasEffectiveKeyword(card, "overkill", gameRef) || hasEffectiveKeyword(card, "압살", gameRef);
}
function hasActiveRampage(gameRef, owner = null) {
  if (!gameRef?.board) return false;
  for (let r = 0; r < ROWS; r++) {
    for (let c = 0; c < COLS; c++) {
      const cell = gameRef.board.cell(r, c);
      for (const card of [cell.unit, cell.building]) {
        if (!card || (owner !== null && card.owner !== owner)) continue;
        if (hasKeyword(card, "rampage") || hasKeyword(card, "폭주")) return true;
      }
    }
  }
  return false;
}
function hasEffectiveSafetyFirst(card, gameRef = game) {
  if (!card) return false;
  if (!hasKeyword(card, "safety_first") && !hasKeyword(card, "안전제일")) return false;
  if (card.meta?.deleted_safety_first || card.meta?.deleted_안전제일) return false;
  return !hasActiveRampage(gameRef, card.owner);
}
function boardingEffectSpecs(card) {
  const raw = card?.meta?.boarding_effects;
  if (Array.isArray(raw)) return raw.map((v) => typeof v === "string" ? { id: v } : (v && typeof v === "object" ? v : {}));
  if (!raw) return [];
  return [typeof raw === "string" ? { id: raw } : (raw && typeof raw === "object" ? raw : {})];
}
function hasBoardingKeyword(card, key) {
  if (!isBoardedFortress(card)) return false;
  return boardingEffectSpecs(card).some((spec) => {
    if (spec.id === key || spec.key === key || spec[key]) return true;
    if (spec.id === "advance_only" && (key === "advance" || key === "전진")) return true;
    if (spec.id === "overkill" && (key === "overkill" || key === "압살")) return true;
    return Array.isArray(spec.keywords) && spec.keywords.includes(key);
  });
}
function hasEffectiveKeyword(card, key, gameRef = game) {
  if (!card) return false;
  const direct = hasKeyword(card, key);
  if (!direct && !hasBoardingKeyword(card, key)) return false;
  if (card?.meta?.[`deleted_${key}`]) return false;
  if ((key === "safety_first" || key === "안전제일") && hasActiveRampage(gameRef, card.owner)) return false;
  return true;
}

// 패시브 효과 판정의 단일 원천. 세부 카테고리(building_type)와 혼동하지 않는다.
function hasPassiveEffect(card, id) {
  if (!card || !id) return false;
  const specs = card?.meta?.passive_effects ?? card?.passive_effects;
  if (Array.isArray(specs)) {
    return specs.some((spec) => spec === id || spec?.id === id);
  }
  if (specs && typeof specs === "object") return Boolean(specs[id]);
  return specs === id || Boolean(card.meta?.[`passive_${id}`] || card[`passive_${id}`]);
}

function isHousedUnit(card) {
  if (!card || card.category !== Category.UNIT) return false;
  if (typeof game === "undefined" || !game?.board) return false;
  const pos = game.board.find(card.id);
  if (!pos) return false;
  const cell = game.board.cell(pos.r, pos.c);
  return Boolean(cell.building && cell.unit === card &&
                 ["housing", "special"].includes(cell.coexist_mode));
}
// 액티브가 아닌 모든 카드 효과는 패시브로 취급한다.
const ACTIVE_EFFECT_KEYS = new Set([
  "heal_on_attack", "repair_on_attack", "control", "active_snipe",
  "reconstruct", "spin", "grab", "promote", "dismantle",
  "temple_growth", "temple_summon", "temple_extra_action",
  "priest_spirit_summon", "priest_return_grant", "priest_heal", "butcher_dismantle",
  "corpse_feast", "hook_execute", "fortress_fuse", "forest_lord",
]);
function activeCostOf(spec) {
  return (typeof game !== "undefined" && spec && Object.prototype.hasOwnProperty.call(spec, "cost"))
    ? (spec.cost || "none")
    : "none";
}
function enforceMageActiveCost(card, specs) {
  if (!isMage(card)) return specs;
  // 마법사는 모든 액티브 효과에 행동력 1(이동기회 1 + 공격기회 1)을 지불한다.
  for (const spec of specs) spec.cost = "extra_action";
  return specs;
}
function effectiveActiveCost(card, specId, spec) {
  const found = activeEffectSpecs(card).find((s) => s.id === specId);
  return found ? found.cost : activeCostOf(spec);
}
function canUseActiveEffect(card) {
  if (!card) return false;
  if (isSealed(card)) return false;
  if (isHeroSummonLocked(card)) return false;
  return Number(card.meta?.active_used_turn || 0) !== Number(game?.turnNumber || 0);
}
function markActiveUsed(card) {
  if (card?.meta) card.meta.active_used_turn = game.turnNumber;
}
// 수용된 유닛은 패시브 효과를 발동할 수 없다.
// 단, 카드가 '수용 상태에서 발동'을 명시한 효과는 예외로 허용한다.
function canUsePassiveEffects(card) {
  if (!card) return false;
  return !isHousedUnit(card) || Boolean(card.meta?.passive_while_housed);
}
function canActiveSnipeTarget(attacker, target) {
  if (!target || !attacker || target.owner === attacker.owner) return false;
  if (isStealthed(target)) return false;
  if (hasKeyword(target, "untargetable_by_attack")) return false;
  // 액티브 저격은 전투 피해가 아니라 효과 피해이므로 전투 면역은 막지 않는다.
  return canMageAffect(attacker, target);
}
function isStealthed(card) {
  if (hasKeyword(card, "stealth")) return true;
  if (card?.meta?.limited_stealth) return true;
  return Boolean(card?.meta?.stealth_while_housed && isHousedUnit(card));
}
// 무기력: 추가 행동력(이동/공격 기회)과 무관하게 공격 불가.
function isPowerless(card) {
  if (!card?.meta) return false;
  if (card.meta.powerless) return true;
  const until = Number(card.meta.powerless_until_turn || 0);
  if (!(until > 0)) return false;
  return typeof game === "undefined" || game.turnNumber <= until;
}
function isSealed(card) {
  if (!card?.meta) return false;
  if (card.meta.sealed === true || card.meta.sealed_until_phase_end === true) return true;
  const until = Number(card.meta.sealed_until_turn || 0);
  return until > 0 && (typeof game === "undefined" || game.turnNumber <= until);
}
function isTemporarilyInvincible(card) {
  const spec = card?.meta?.temporary_invincible;
  if (!spec) return false;
  const now = Number(game?.turnNumber || 0);
  const start = Number(spec.start_turn || 0);
  const until = Number(spec.expires_turn || 0);
  if (start > 0 && now < start) return false;
  return !(until > 0 && now >= until);
}
function isInvincible(card) { return hasKeyword(card, "invincible") || isTemporarilyInvincible(card); }
function hasMagicResist(card) { return hasKeyword(card, "magic_resist"); }
function isMage(card) {
  return Boolean(card && card.category === Category.UNIT && card.behavior === BehaviorType.MAGE);
}
function isSpirit(card) {
  return Boolean(card && card.category === Category.UNIT && card.behavior === BehaviorType.SPIRIT);
}
function isMeat(card) {
  return Boolean(card && hasKeyword(card, "meat"));
}
function hasCorpseFeast(card) {
  return Boolean(card && (hasKeyword(card, "corpse_feast") || hasKeyword(card, "시체포식")));
}
function grantKeywordToCard(card, key) {
  if (!card || hasKeyword(card, key)) return false;
  if (Array.isArray(card.keywords)) card.keywords.push(key);
  if (card.meta) card.meta[key] = true;
  return true;
}
function hasReturn(card) {
  return Boolean(card && hasKeyword(card, "return"));
}
function grantReturnKeyword(card) {
  if (!card || hasReturn(card)) return false;
  if (!Array.isArray(card.keywords)) card.keywords = [];
  card.keywords.push("return");
  card.meta.return = true;
  return true;
}
function hasEvictionMark(card) {
  return Boolean(card?.meta?.eviction_marked);
}
function isEvictionCapableBuilding(card) {
  if (!card || card.category !== Category.BUILDING) return false;
  const mode = card.meta?.coexist_mode;
  if (["housing", "boarding", "special", "merge", "synthesis"].includes(mode)) return true;
  return Boolean(card.meta?.allows_unit_coexist || card.meta?.coexist_accepts || card.meta?.accepts);
}
const PASSIVE_GRANT_SPELLS = new Set([
  "grant_permanent", "grant_keyword", "protect", "race_buff",
  "ai_unlock", "tree_sacrifice", "slaughter_grant",
]);
function magicEffectKind(spellCard) {
  return PASSIVE_GRANT_SPELLS.has(spellCard?.meta?.spell) ? "passive" : "active";
}
function compareEffectPriority(a, b, activePlayerNum) {
  const layerA = a.kind === "active" ? 0 : 1;
  const layerB = b.kind === "active" ? 0 : 1;
  if (layerA !== layerB) return layerA - layerB;
  const ownerA = a.owner === activePlayerNum ? 0 : 1;
  const ownerB = b.owner === activePlayerNum ? 0 : 1;
  if (ownerA !== ownerB) return ownerA - ownerB;
  return (a.seq || 0) - (b.seq || 0);
}
// 마법사의 공격·액티브·패시브는 마법 저항 카드에 영향을 줄 수 없다.
function canMageAffect(source, target) {
  return !isMage(source) || !hasMagicResist(target);
}
function immuneCombatDamage(card) { return hasKeyword(card, "immune_combat_damage"); }

// Single source of truth for coexist compatibility (used by preview and engine)
function canCoexist(building, unit) {
  if (!building || !unit) return true;
  // 공존은 적/아군 무관이 아니라 같은 소유자(아군)끼리만 성립한다.
  if (building.owner !== null && unit.owner !== null && building.owner !== unit.owner) return false;
  let mode = building.meta?.coexist_mode || unit.meta?.coexist_mode;
  // 손패의 나무 템플릿은 아직 단계가 정해지지 않았으므로, 성장 후 수용 가능한 카드로 미리본다.
  // (필드의 씨앗은 tree_stage=1이고 allows_unit_coexist가 없으므로 그대로 거부된다.)
  const treePreview = Boolean(building.meta?.tree && building.meta?.tree_stage === undefined);
  const allowsBuilding = Boolean(building.meta?.allows_unit_coexist || unit.meta?.allows_building_coexist || treePreview);
  if (!["housing", "boarding", "special", "merge", "synthesis"].includes(mode)) {
    if (!allowsBuilding) return false;
    mode = mode || "housing";
  }
  const allows = building.meta?.coexist_accepts || building.meta?.accepts;
  if (allows && Array.isArray(allows)) {
    let ok = false;
    for (const a of allows) {
      if (a === unit.name || a === unit.category || a === unit.race) ok = true;
      if (typeof a === "string" && a.startsWith("tag:")) {
        if (hasKeyword(unit, a.split(":")[1])) ok = true;
      }
    }
    if (!ok && !allowsBuilding) return false;
  }
  return true;
}

function isCoexistPair(cell) {
  return Boolean(cell.unit && cell.building && ["housing", "boarding", "special"].includes(cell.coexist_mode));
}


const SINGLE_HEAL_SPELLS = ["heal_hp"];
const AREA_HEAL_SPELLS = ["heal_area"];
const FIELD_HEAL_SPELLS = ["heal_field", "heal_race"];
function isHealable(card) { return Boolean(card && card.max_hp > 0 && card.hp < card.max_hp); }
function healAreaCoords(board, r, c) {
  const out = [[r, c]];
  for (const [dr, dc] of DIR_ORTHO) {
    const nr = r + dr, nc = c + dc;
    if (nr >= 0 && nr < ROWS && nc >= 0 && nc < COLS) out.push([nr, nc]);
  }
  return out;
}
function areaHasHealableAlly(board, coords, playerNum) {
  for (const [rr, cc] of coords) {
    const cell = board.cell(rr, cc);
    for (const cand of [cell.unit, cell.building]) {
      if (cand && cand.owner === playerNum && isHealable(cand)) return true;
    }
  }
  return false;
}
function healCandidates(game, spell, anchor, playerNum) {
  let coords;
  if (spell === "heal_area") {
    const pos = anchor && Number.isInteger(anchor.r) && Number.isInteger(anchor.c)
      ? { r: anchor.r, c: anchor.c }
      : game.board.find(anchor?.id);
    coords = pos ? healAreaCoords(game.board, pos.r, pos.c) : [];
  } else {
    coords = [];
    for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) coords.push([r, c]);
  }
  const race = game.players[playerNum - 1].race;
  const out = [], seen = new Set();
  for (const [rr, cc] of coords) {
    const cell = game.board.cell(rr, cc);
    for (const cand of [cell.unit, cell.building]) {
      if (!cand || seen.has(cand.id)) continue;
      seen.add(cand.id);
      if (cand.owner !== playerNum) continue;
      if (spell === "heal_race" && !factionMatches(cand, race, playerNum)) continue;
      out.push(cand);
    }
  }
  return out;
}

function factionMatches(card, race, playerNum) {
  return Boolean(card && card.owner === playerNum && card.race === race);
}

// 아군 = 같은 플레이어 소속 + 같은 종족. 뒤에 제한이 붙으면 카테고리도 함께 확인한다.
// ex) "아군 건물/유닛"은 아군 마법 카드를 포함하지 않는다.
function normalizeEffectKinds(kinds) {
  if (!kinds) return null;
  const list = Array.isArray(kinds) ? kinds : [kinds];
  const out = [];
  for (const raw of list) {
    const value = String(raw).toLowerCase().replace(/^ally[_-]?/, "");
    if (value === "unit" || value === "building" || value === "magic") out.push(value);
    else if (value === "units" || value === "unit_card") out.push("unit");
    else if (value === "buildings" || value === "building_card") out.push("building");
    else if (value.includes("unit") && value.includes("building")) out.push("unit", "building");
    else if (value.includes("unit")) out.push("unit");
    else if (value.includes("building")) out.push("building");
    else if (value.includes("magic")) out.push("magic");
  }
  return out.length > 0 ? [...new Set(out)] : null;
}

function isFieldCard(card) {
  return Boolean(card && (card.category === Category.UNIT || card.category === Category.BUILDING));
}

function isAlly(card, playerNum, race = null, kinds = null) {
  if (!card || card.owner !== playerNum) return false;
  if (race && card.race !== race) return false;
  const allowed = normalizeEffectKinds(kinds);
  if (allowed && !allowed.includes(card.category)) return false;
  return true;
}

function effectFilterMatches(effect, filter) {
  if (!filter) return true;
  if (filter.id && effect.id !== filter.id) return false;
  if (filter.tag && effect.tag !== filter.tag) return false;
  if (filter.stat && effect.stat !== filter.stat) return false;
  if (filter.source_id && effect.source_id !== filter.source_id) return false;
  return true;
}

function effectLabel(effect) {
  const stat = { atk: "ATK", hp: "HP", max_hp: "HP", defense: "DEF" }[effect.stat] || effect.stat;
  const value = Number(effect.value || 0);
  return `${stat}${value >= 0 ? "+" : ""}${value}`;
}

function defensiveStanceSpec(card) {
  if (!card?.meta) return null;
  const spec = card.meta.defensive_stance;
  if (spec === undefined || spec === null) return null;
  if (typeof spec === "number" || typeof spec === "string") {
    return { value: Number(spec), trigger: "opponent_turn" };
  }
  const value = Number(spec.value ?? spec.amount ?? spec.defense ?? 0);
  if (!(value > 0)) return null;
  return { ...spec, value, trigger: spec.trigger || "opponent_turn" };
}

// 나무: 패시브 효과 `숲.`로 판정한다. (세부 건물 종류로 분류하지 않음)
function isTreeCard(card) {
  return hasPassiveEffect(card, PassiveEffect.FOREST);
}
function hasNoCoexist(card) {
  return Boolean(card?.meta?.no_coexist || card?.meta?.cannot_coexist || card?.meta?.coexist_disabled);
}
function cellForbidsBuilding(cell) {
  return Boolean(cell?.no_building || cell?.building_forbidden);
}
function hasGrab(card) {
  return Boolean(card?.meta?.grab);
}
const EXTRA_ACTION_LABEL = "추가 행동력(이동기회+공격기회)";
const ACTIVE_COST_LABEL = { move: "이동기회", attack: "공격기회", extra_action: EXTRA_ACTION_LABEL, none: "추가 소모 없음" };
function hasBoardingEffects(building) {
  if (!building) return false;
  const specs = building.meta?.boarding_effects;
  return Boolean((Array.isArray(specs) ? specs.length : specs) || building.meta?.spin ||
    building.meta?.pierce || building.meta?.extra_action || building.meta?.boarding_behavior_override);
}
function spinCost(card) {
  // 탑승 중인 칼날 전차는 기병 규칙을 따르므로 추가 행동력 대신 이동기회만 소모한다.
  if (card?.meta?.spin && card.category === Category.BUILDING &&
      isBoardedFortress(card)) return "move";
  return "extra_action";
}
function isHeroSummonLocked(card) {
  return Boolean(card && card.meta?.hero && card.meta.hero_action_locked);
}
function hasFieldHero(owner) {
  if (!game?.board || owner === null) return false;
  for (let r = 0; r < ROWS; r++) {
    for (let c = 0; c < COLS; c++) {
      const cell = game.board.cell(r, c);
      for (const card of [cell.unit, cell.building]) {
        if (card && card.owner === owner && card.meta?.hero) return true;
      }
    }
  }
  return false;
}
function canPromote(unit) {
  if (!unit || unit.category !== Category.UNIT || unit.meta?.hero || unit.owner === null) return false;
  if (hasFieldHero(unit.owner)) return false;
  if (isSealed(unit)) return false;
  if (!canMageAffect(unit, unit)) return false;
  if (!HERO_BY_RACE[unit.race]) return false;
  const pos = game.board.find(unit.id);
  if (!pos) return false;
  const promotionRow = Rules.frontRow(unit.owner === 1 ? 2 : 1); // 아군 기준 4행
  if (pos.r !== promotionRow) return false;
  const cell = game.board.cell(pos.r, pos.c);
  if (cell.building) return false; // 공존 가능 카드가 있으면 빈 칸이 아니다
  if (cell.unit && cell.unit.id !== unit.id) return false;
  return true;
}
function boardingBuildingForUnit(unit) {
  if (!unit || unit.category !== Category.UNIT || !game?.board) return null;
  const pos = game.board.find(unit.id);
  if (!pos) return null;
  const building = game.board.cell(pos.r, pos.c).building;
  if (!building || building.boarded_unit_id !== unit.id ||
      building.building_type !== BuildingType.MOBILE_FORTRESS) return null;
  return building;
}
function canUseControl(unit) {
  if (!unit?.meta?.control || game?.phase !== Phase.PLAY) return false;
  if (isSealed(unit)) return false;
  if (game.currentPlayer()?.number !== unit.owner) return false;
  if (unit.meta.control_used_turn === game.turnNumber) return false;
  const building = boardingBuildingForUnit(unit);
  if (!building) return false;
  return Number(building.move_chances || 0) > 0 && Number(building.attack_chances || 0) > 0;
}
function reconstructLimit(card) {
  const spec = card?.meta?.reconstruct;
  if (!spec) return 0;
  if (spec.uses === "unlimited" || spec.uses === null || spec.uses === undefined) return Infinity;
  return Math.max(0, Number(spec.uses) || 0);
}
function reconstructUsedCount(card) {
  return Math.max(0, Number(card?.meta?.reconstruct_uses || 0));
}
function canUseReconstruct(card) {
  return Boolean(card?.meta?.reconstruct) && reconstructUsedCount(card) < reconstructLimit(card);
}
function activeEffectSpecs(card) {
  if (!card) return [];
  const specs = [];
  if (!canUseActiveEffect(card)) return specs;
  // 탑승 중인 유닛은 조종 외의 고유 효과를 발동할 수 없다.
  if (card.category === Category.UNIT && boardingBuildingForUnit(card)) {
    if (canUseControl(card)) {
      specs.push({ id: "control", label: "조종", cost: activeCostOf(card.meta.control), mode: "control" });
    }
    return enforceMageActiveCost(card, specs);
  }
  if (canPromote(card)) specs.push({ id: "promote", label: "프로모션", cost: "extra_action", mode: "promotion" });
  // 영웅 액티브: 갈고리 처형(오크), 폭주 요새 융합(드워프), 엔트 소환(엘프)
  if (card.meta?.hook_execute) {
    specs.push({ id: "hook_execute", label: "갈고리 처형", cost: "none", mode: "active_hook_execute" });
  }
  if (card.meta?.fortress_fuse && !game.players[(card.owner || 1) - 1]?.fortress_fuse_used) {
    specs.push({ id: "fortress_fuse", label: "폭주 요새 융합", cost: "none", mode: "active_fortress_fuse" });
  }
  if (card.meta?.forest_lord) {
    specs.push({ id: "ent_swarm", label: "엔트 소환", cost: "extra_action", mode: "active_ent_swarm" });
  }
  if (hasGrab(card)) specs.push({ id: "grab", label: "그랩", cost: "move", mode: "grab_select" });
  if (hasCorpseFeast(card)) {
    specs.push({ id: "corpse_feast", label: "시체 포식", cost: "none", mode: "active_corpse_feast" });
  }
  if (hasDismantleEffect(card)) specs.push({ id: "dismantle", label: "해체", cost: "none", mode: "active_dismantle" });
  if (card.meta?.heal_on_attack) {
    specs.push({ id: "heal", label: "치유", cost: activeCostOf(card.meta.heal_on_attack), mode: "active_heal" });
  }
  if (card.meta?.repair_on_attack) {
    specs.push({ id: "repair", label: "정비", cost: activeCostOf(card.meta.repair_on_attack), mode: "active_repair" });
  }
  if (card.meta?.spin) specs.push({ id: "spin", label: "회전", cost: spinCost(card), mode: "active_spin" });
  if (card.meta?.active_snipe) {
    specs.push({ id: "active_snipe", label: "저격", cost: activeCostOf(card.meta.active_snipe), mode: "active_snipe" });
  }
  if (canUseReconstruct(card)) {
    specs.push({ id: "reconstruct", label: "재건설", cost: "extra_action", mode: "reconstruct" });
  }
  if (card.meta?.temple_growth) {
    specs.push({ id: "temple_growth", label: "고목 성장", cost: activeCostOf(card.meta.temple_growth), mode: "active_growth" });
  }
  if (card.meta?.temple_summon) {
    specs.push({ id: "temple_summon", label: "나무 소환", cost: activeCostOf(card.meta.temple_summon), mode: "active_temple_summon" });
  }
  if (card.meta?.temple_extra_action) {
    specs.push({ id: "temple_extra_action", label: "추가 행동력 부여", cost: activeCostOf(card.meta.temple_extra_action), mode: "active_temple_extra" });
  }
  if (card.meta?.priest_spirit_summon) {
    const spec = card.meta.priest_spirit_summon;
    specs.push({
      id: "priest_spirit_summon",
      label: spec.label || "정령 소환",
      cost: activeCostOf(spec),
      mode: "active_priest_summon",
    });
  }
  if (card.meta?.priest_return_grant) {
    const spec = card.meta.priest_return_grant;
    specs.push({
      id: "priest_return_grant",
      label: spec.label || "귀환 부여",
      cost: activeCostOf(spec),
      mode: "active_priest_return",
    });
  }
  if (card.meta?.priest_heal) {
    const spec = card.meta.priest_heal;
    specs.push({
      id: "priest_heal",
      label: spec.label || "치유",
      cost: activeCostOf(spec),
      mode: "active_priest_heal",
    });
  }
  if (card.meta?.butcher_dismantle) {
    const spec = card.meta.butcher_dismantle;
    specs.push({
      id: "butcher_dismantle",
      label: spec.label || "해체",
      cost: activeCostOf(spec),
      mode: "active_butcher_dismantle",
    });
  }
  if (card.meta?.excavate && isBoardedFortress(card) && Number(card.attack_chances || 0) > 0) {
    specs.push({ id: "excavate", label: "굴착", cost: "none", mode: "active_excavate" });
  }
  return enforceMageActiveCost(card, specs);
}
function excavateRowForOwner(owner, r) {
  return owner === 1 ? ROWS - r : r + 1;
}
function excavateRowBonus(card, r) {
  const table = card?.meta?.excavate?.row_bonus || EXCAVATE_ROW_ATTACK_BONUS;
  return Math.max(0, Number(table[excavateRowForOwner(card?.owner, r)]) || 0);
}
// 굴착은 이동기회를 소모하지 않으므로 Rules.moveTargets()와 달리 행동력 검사를 하지 않는다.
function excavateTargetCells(board, r, c, playerNum, slot) {
  const cell = board.cell(r, c);
  const card = cell[slot];
  if (!card) return [];
  const dirs = card.category === Category.BUILDING && card.building_type === BuildingType.TENT
    ? DIR_8 : DIR_ORTHO;
  const moveDirs = hasAdvance(card) ? [[advanceDirection(playerNum), 0]] : dirs;
  const out = [];
  for (const [dr, dc] of moveDirs) {
    const nr = r + dr, nc = c + dc;
    if (!board.inBounds(nr, nc)) continue;
    const dst = board.cell(nr, nc);
    if (dst.ash) continue;
    if (card.category === Category.UNIT) {
      if (dst.unit === null && (dst.building === null || board.canCoexist(dst.building, card))) out.push([nr, nc]);
    } else if (isCoexistPair(cell)) {
      if (dst.unit === null && dst.building === null) out.push([nr, nc]);
    } else if (dst.building === null && (dst.unit === null || canCoexist(card, dst.unit))) {
      out.push([nr, nc]);
    }
  }
  return out;
}
function canPayActiveCost(card, cost) {
  if (!card) return false;
  if (isSealed(card)) return false;
  if (isHeroSummonLocked(card)) return false;
  const move = Number(card.move_chances || 0);
  const attack = Number(card.attack_chances || 0);
  if (cost === "move") return move > 0;
  if (cost === "attack") return attack > 0;
  if (cost === "none") return true;
  // 추가 행동력 1 = 이동기회 1 + 공격기회 1. 두 기회가 모두 있어야 지불할 수 있다.
  if (cost === "extra_action") return move > 0 && attack > 0;
  return false;
}
function hasDismantleEffect(card) {
  return Boolean(card?.meta?.dismantle);
}
function getTreeConfig(cardOrSpec) {
  const raw = cardOrSpec?.meta?.tree || cardOrSpec?.meta?.growth_tree ||
              cardOrSpec?.tree || cardOrSpec?.growth_tree;
  if (!raw) return null;
  const stages = Array.isArray(raw.stages) ? raw.stages : [
    {
      stage: 1, name: "씨앗", atk: 1, hp: 1, defense: 0,
      building_type: BuildingType.STATUE, host: false, effects: false,
    },
    {
      stage: 2, name: "묘목", atk: 2, hp: 2, defense: 0,
      building_type: BuildingType.STATUE, host: true, effects: false,
    },
    {
      stage: 3, name: raw.name || cardOrSpec?.name || "성장 완료",
      atk: raw.atk ?? 3, hp: raw.hp ?? 3, defense: raw.defense ?? 0,
      building_type: raw.mature_building_type || BuildingType.NORMAL,
      behavior: raw.behavior ?? null, effect: raw.effect ?? "",
      host: true, effects: true,
      ...(raw.mature || {}),
    },
  ];
  return { ...raw, stages };
}
function treeStageSpec(cfg, stage) {
  if (!cfg) return null;
  return cfg.stages[stage - 1] || null;
}
// 성장해도 카드의 고유 이름은 유지하고, 단계는 이름 뒤 괄호로만 표시한다.
// 고목(3단계)에서는 성장 상태 표기를 제거한다.
function treeBaseName(card) {
  if (!card) return "";
  if (card.meta?.tree_base_name) return card.meta.tree_base_name;
  const cfg = getTreeConfig(card);
  let name = String(card.name || "");
  for (const stage of (cfg?.stages || [])) {
    if (!stage?.name) continue;
    const suffix = `(${stage.name})`;
    if (name.endsWith(suffix)) {
      name = name.slice(0, -suffix.length);
      break;
    }
  }
  return name || cfg?.name || "나무";
}
function treeStageLabel(cfg, stageIndex) {
  if (Number(stageIndex) >= 3) return "";
  return treeStageSpec(cfg, stageIndex)?.name || ["", "씨앗", "묘목"][stageIndex] || "";
}
function treeDisplayName(baseName, stageIndex, cfg) {
  const label = treeStageLabel(cfg, stageIndex);
  return label ? `${baseName}(${label})` : baseName;
}

function activePlayerNumber(turnNumber) { return turnNumber % 2 === 1 ? 1 : 2; }
function isPlayerTurn(turnNumber, playerNum) { return activePlayerNumber(turnNumber) === playerNum; }
function withinNTurns(currentTurn, startTurn, n) {
  if (n <= 0) return false;
  return startTurn <= currentTurn && currentTurn <= startTurn + n - 1;
}

// 건물은 유형별로 사용 가능한 행동 횟수가 고정된다.
// 추가 행동력을 받아도 이 한계를 넘지 못하며, 지정 대상이 될 수도 없다.
// 탑승 기동요새는 유닛(기병) 규칙을 따르므로 여기서 제한하지 않는다.
function buildingActionRule(card) {
  if (!card || card.category !== Category.BUILDING) return null;
  if (card.building_type === BuildingType.MOBILE_FORTRESS && isBoardedFortress(card)) return null;
  if (card.building_type === BuildingType.TENT) return { move: 1, attack: 0 };
  if (card.building_type === BuildingType.STATUE) return { move: 0, attack: 0 };
  const fortressLike = card.building_type === BuildingType.FORTRESS ||
    card.building_type === BuildingType.TOWER ||
    card.building_type === BuildingType.MOBILE_FORTRESS ||
    hasPassiveEffect(card, PassiveEffect.FOREST);
  if (fortressLike) return { move: 0, attack: 1 };
  return { move: 0, attack: 0 };
}
function canBeExtraActionTarget(card) {
  if (!card) return false;
  if (card.category === Category.UNIT) return true;
  return buildingActionRule(card) === null;
}
// 행동력 계산의 단일 원천.
// 기본행동력: 같은 행동 규칙을 가진 카드에게 공통으로 지급되는 (이동기회+공격기회).
// 추가행동력: 효과로 해당 카드에만 추가 지급되는 (이동기회+공격기회).
function actionCapacity(card) {
  const basic = Math.max(0, Number(card?.basic_actions || 0));
  const extra = Math.max(0, Number(card?.extra_actions || 0));
  return { basic, extra, total: basic + extra };
}
function killExtraActionValue(card) {
  if (!card) return 0;
  return Math.max(0, Number(card.meta?.kill_extra_action || card.meta?.boarding_kill_extra_action || 0));
}
function syncActionChances(card) {
  if (!card) return;
  const total = actionCapacity(card).total;
  const usedMove = Math.max(0, Number(card.used_move_actions || 0));
  const usedAttack = Math.max(0, Number(card.used_attack_actions || 0));
  const rule = buildingActionRule(card);
  const moveLimit = rule ? Math.min(rule.move, total) : total;
  const attackLimit = rule ? Math.min(rule.attack, total) : total;
  card.move_chances = Math.max(0, moveLimit - usedMove);
  card.attack_chances = Math.max(0, attackLimit - usedAttack);
  if (card.behavior === BehaviorType.ARCHER && card.acted) {
    card.move_chances = 0;
    card.attack_chances = 0;
  }
}
function grantBasicAction(card, n = 1) {
  if (!card || (card.category !== Category.UNIT && card.category !== Category.BUILDING)) return;
  const value = Math.max(0, Number(n) || 0);
  if (!value) return;
  card.basic_actions = Number(card.basic_actions || 0) + value;
  syncActionChances(card);
}
// 실제 유닛이 탑승했거나 인공지능으로 기병 상태를 부여받은 기동요새
function isBoardedFortress(card) {
  return Boolean(card && card.category === Category.BUILDING &&
    card.building_type === BuildingType.MOBILE_FORTRESS &&
    (card.boarded_unit_id || card.meta?.ai_rider));
}
// 아군 영웅이 필드에 있는 동안 탑승 기동요새가 따라야 하는 행동규칙
function heroBoardingBehavior(card) {
  if (!ENGINE_PATCH.anyCrewBoardingRule || !card || !isBoardedFortress(card)) return null;
  for (let r = 0; r < ROWS; r++) {
    for (let c = 0; c < COLS; c++) {
      const hero = game.board.cell(r, c).unit;
      const spec = hero?.meta?.boarding_behavior_override;
      if (!hero || hero.owner !== card.owner || !spec) continue;
      if (spec.building_type && card.building_type !== spec.building_type) continue;
      return spec.to || null;
    }
  }
  return null;
}
// 탑승/인공지능 기동요새는 기본적으로 기병 규칙을 따른다. 처치 보너스는 영웅의 건물 오라에서 처리한다.
function boardingBehavior(card) {
  if (!card) return null;
  if (isBoardedFortress(card)) {
    if (ENGINE_PATCH.anyCrewBoardingRule) return heroBoardingBehavior(card) || BehaviorType.RIDER;
    return card.meta?.boarding_behavior_override?.to || BehaviorType.RIDER;
  }
  return card.behavior || null;
}
function hasBuildingAct(card) {
  if (!card || card.category !== Category.BUILDING) return true;
  if (card.building_type === BuildingType.STATUE) return false;
  return card.move_chances > 0 || card.attack_chances > 0;
}
