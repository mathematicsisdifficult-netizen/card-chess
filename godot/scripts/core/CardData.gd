class_name CardData
extends RefCounted

## Card Chess 카드 데이터 모델 (RULES.md A~D 정식 규칙 기준)

enum Category { UNIT, BUILDING, MAGIC }

const CATEGORY_LABEL := {
	Category.UNIT: "유닛",
	Category.BUILDING: "건물",
	Category.MAGIC: "마법",
}

const BEHAVIOR_LABEL := {
	"warrior": "전사",
	"archer": "궁수",
	"rider": "기병",
	"mage": "마법사",
	"spirit": "정령",
}

const BUILDING_LABEL := {
	"statue": "석상",
	"fortress": "요새",
	"tent": "천막",
}

const RACE_LABEL := {
	"slaughter_orc": "도살자 오크",
	"treelord_elf": "트리로드 엘프",
	"pilot_dwarf": "조종사 드워프",
}

const RACE_ACCENT := {
	"slaughter_orc": Color(0.78, 0.22, 0.18),
	"treelord_elf": Color(0.20, 0.68, 0.36),
	"pilot_dwarf": Color(0.82, 0.58, 0.18),
}

var id: int = 0
var name: String = ""
var category: Category = Category.UNIT
var race: String = "slaughter_orc"
var owner: int = 1 # 1 = P1(플레이어), 2 = P2(상대/AI)

# 현재 능력치
var atk: int = 0
var hp: int = 0
var max_hp: int = 0
var defense: int = 0
var max_defense: int = 0

# 고유 능력치 (innate: 덱 원본 불변값)
var innate_atk: int = 0
var innate_hp: int = 0
var innate_defense: int = 0

var behavior: String = "" # warrior, archer, rider, mage, spirit
var building_type: String = "" # statue, fortress, tent
var effect_text: String = ""
var keywords: Array[String] = []
var meta: Dictionary = {}

# 턴 내 행동 상태
var move_chances: int = 0
var attack_chances: int = 0
var moved_this_turn: bool = false
var summoned_turn: int = 0

# 3~4단계 아트워크/사운드 연결용 메타데이터
var art_path: String = ""
var vfx_key: String = ""
var sfx_key: String = ""


func clone_instance(new_id: int, new_owner: int) -> CardData:
	var c := CardData.new()
	c.id = new_id
	c.name = name
	c.category = category
	c.race = race
	c.owner = new_owner
	c.atk = atk
	c.hp = hp
	c.max_hp = max_hp
	c.defense = defense
	c.max_defense = max_defense
	c.innate_atk = innate_atk
	c.innate_hp = innate_hp
	c.innate_defense = innate_defense
	c.behavior = behavior
	c.building_type = building_type
	c.effect_text = effect_text
	c.keywords = keywords.duplicate()
	c.meta = meta.duplicate(true)
	c.art_path = art_path
	c.vfx_key = vfx_key
	c.sfx_key = sfx_key
	return c


## 소환 마법이 필드의 유닛/건물로 자기 자신을 변환 (파괴 시 변환된 상태 그대로 묘지 이동)
func transform_from_summon_spec(spec: Dictionary) -> void:
	name = str(spec.get("name", name))
	category = spec.get("category", Category.UNIT)
	atk = int(spec.get("atk", 0))
	hp = int(spec.get("hp", 1))
	max_hp = hp
	defense = int(spec.get("defense", 0))
	max_defense = defense
	behavior = str(spec.get("behavior", ""))
	building_type = str(spec.get("building_type", ""))
	effect_text = str(spec.get("effect_text", ""))
	meta["transformed_from_summon"] = true


func can_act() -> bool:
	if category == Category.UNIT:
		if behavior == "spirit":
			return move_chances > 0
		if behavior == "rider":
			return move_chances > 0 or (moved_this_turn and attack_chances > 0 and atk > 0)
		return move_chances > 0 or (attack_chances > 0 and atk > 0)
	if category == Category.BUILDING:
		if building_type == "tent":
			return move_chances > 0
		if building_type == "fortress":
			return attack_chances > 0 and atk > 0
		return false
	return false


func get_subtype_label() -> String:
	if category == Category.UNIT:
		return BEHAVIOR_LABEL.get(behavior, "")
	if category == Category.BUILDING:
		return BUILDING_LABEL.get(building_type, "")
	if meta.get("magic_type", "") == "summon":
		return "소환 마법"
	return "일반 마법"


func get_category_label() -> String:
	return CATEGORY_LABEL.get(category, "")


func get_race_color() -> Color:
	return RACE_ACCENT.get(race, Color(0.45, 0.45, 0.55))


static func _make_template(
	p_name: String,
	p_cat: Category,
	p_race: String,
	p_atk: int,
	p_hp: int,
	p_def: int,
	p_behavior: String,
	p_btype: String,
	p_effect: String,
	p_meta: Dictionary = {}
) -> CardData:
	var c := CardData.new()
	c.name = p_name
	c.category = p_cat
	c.race = p_race
	c.atk = p_atk
	c.hp = p_hp
	c.max_hp = p_hp
	c.defense = p_def
	c.max_defense = p_def
	c.innate_atk = p_atk
	c.innate_hp = p_hp
	c.innate_defense = p_def
	c.behavior = p_behavior
	c.building_type = p_btype
	c.effect_text = p_effect
	c.meta = p_meta
	return c


## A~D 정식 규칙 전체(유닛 5행동규칙, 건물 3유형, 피해/치유/소환 마법)를 검증할 수 있는 덱 구성
static func build_sample_decks(race: String, owner_id: int, next_id_ref: Array) -> Dictionary:
	var unit_templates: Array[CardData] = []
	var building_templates: Array[CardData] = []
	var magic_templates: Array[CardData] = []

	match race:
		"treelord_elf":
			unit_templates = [
				_make_template("숲의 전사", Category.UNIT, race, 2, 3, 1, "warrior", "", "전사. 상하좌우 1칸 이동/공격."),
				_make_template("엘프 궁수", Category.UNIT, race, 2, 2, 0, "archer", "", "궁수. 8방향 공격. 이동/공격 택 1."),
				_make_template("순록 기병", Category.UNIT, race, 3, 3, 1, "rider", "", "기병. 이번 턴 먼저 이동해야 공격."),
				_make_template("태양 마법사", Category.UNIT, race, 2, 3, 0, "mage", "", "마법사. 8방향 마법 공격(DEF 무시)."),
				_make_template("바람 정령", Category.UNIT, race, 0, 3, 1, "spirit", "", "정령. 8방향 1칸 이동. 공격 불가."),
			]
			building_templates = [
				_make_template("고목 석상", Category.BUILDING, race, 0, 5, 3, "", "statue", "석상. 이동/공격 불가. 높은 방어."),
				_make_template("감시 요새", Category.BUILDING, race, 2, 4, 2, "", "fortress", "요새. 이동 불가. 8방향 1칸 공격."),
				_make_template("야영 천막", Category.BUILDING, race, 0, 3, 1, "", "tent", "천막. 8방향 1칸 이동. 공격 불가."),
			]
			magic_templates = [
				_make_template("가시 화살", Category.MAGIC, race, 0, 0, 0, "", "", "적 1장에게 효과 피해 2 (DEF 무시).", {"magic_type": "normal", "spell_kind": "damage", "value": 2}),
				_make_template("생명의 축복", Category.MAGIC, race, 0, 0, 0, "", "", "다친 아군 1장 HP +2 (초과 회복 불가).", {"magic_type": "normal", "spell_kind": "heal", "value": 2}),
				_make_template("나무 골렘 소환", Category.MAGIC, race, 0, 0, 0, "", "", "소환 마법. 빈 칸에 3/3/1 전사로 변환.", {
					"magic_type": "summon",
					"summon_as": {"name": "나무 골렘", "category": Category.UNIT, "atk": 3, "hp": 3, "defense": 1, "behavior": "warrior", "effect_text": "소환된 전사."}
				}),
			]
		_:
			# 기본: 도살자 오크
			unit_templates = [
				_make_template("오크 전사", Category.UNIT, race, 2, 3, 1, "warrior", "", "전사. 상하좌우 1칸 이동/공격."),
				_make_template("오크 궁수", Category.UNIT, race, 2, 2, 0, "archer", "", "궁수. 8방향 공격. 이동/공격 택 1."),
				_make_template("늑대 기병", Category.UNIT, race, 3, 3, 1, "rider", "", "기병. 이번 턴 먼저 이동해야 공격."),
				_make_template("피의 마법사", Category.UNIT, race, 2, 3, 0, "mage", "", "마법사. 8방향 마법 공격(DEF 무시)."),
				_make_template("화염 정령", Category.UNIT, race, 0, 3, 1, "spirit", "", "정령. 8방향 1칸 이동. 공격 불가."),
			]
			building_templates = [
				_make_template("오크 석상", Category.BUILDING, race, 0, 5, 3, "", "statue", "석상. 이동/공격 불가. 높은 방어."),
				_make_template("오크 요새", Category.BUILDING, race, 2, 4, 2, "", "fortress", "요새. 이동 불가. 8방향 1칸 공격."),
				_make_template("오크 천막", Category.BUILDING, race, 0, 3, 1, "", "tent", "천막. 8방향 1칸 이동. 공격 불가."),
			]
			magic_templates = [
				_make_template("화염 타격", Category.MAGIC, race, 0, 0, 0, "", "", "적 1장에게 효과 피해 2 (DEF 무시).", {"magic_type": "normal", "spell_kind": "damage", "value": 2}),
				_make_template("거친 회복", Category.MAGIC, race, 0, 0, 0, "", "", "다친 아군 1장 HP +2 (초과 회복 불가).", {"magic_type": "normal", "spell_kind": "heal", "value": 2}),
				_make_template("골렘 소환", Category.MAGIC, race, 0, 0, 0, "", "", "소환 마법. 빈 칸에 4/4/0 전사로 변환.", {
					"magic_type": "summon",
					"summon_as": {"name": "강철 골렘", "category": Category.UNIT, "atk": 4, "hp": 4, "defense": 0, "behavior": "warrior", "effect_text": "소환된 전사."}
				}),
			]

	var result := {
		Category.UNIT: [],
		Category.BUILDING: [],
		Category.MAGIC: [],
	}

	for tmpl in unit_templates:
		for _i in 2:
			result[Category.UNIT].append(tmpl.clone_instance(_alloc_id(next_id_ref), owner_id))
	for tmpl in building_templates:
		for _i in 2:
			result[Category.BUILDING].append(tmpl.clone_instance(_alloc_id(next_id_ref), owner_id))
	for tmpl in magic_templates:
		for _i in 2:
			result[Category.MAGIC].append(tmpl.clone_instance(_alloc_id(next_id_ref), owner_id))

	for cat in result.keys():
		result[cat].shuffle()

	return result


static func _alloc_id(next_id_ref: Array) -> int:
	var val: int = next_id_ref[0]
	next_id_ref[0] = val + 1
	return val
