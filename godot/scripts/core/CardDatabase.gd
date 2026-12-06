class_name CardDatabase
extends RefCounted

## JSON 기반 종족/카드 중앙 데이터베이스
## 새 종족 추가 시:
##   1) res://data/races.json 에 종족 메타·기본 덱 등록
##   2) res://data/cards/<race_id>.json 에 카드/영웅 데이터 작성

const RACES_PATH := "res://data/races.json"
const CARDS_DIR := "res://data/cards"
const MAX_COPIES_PER_CARD := 2
const MIN_DECK_SIZE := 6
const MAX_DECK_SIZE := 30

static var _loaded: bool = false
static var _race_order: Array[String] = []
static var _races: Dictionary = {}        # { race_id: Dictionary }
static var _race_themes: Dictionary = {}  # { race_id: Dictionary(Color) }
static var _templates: Dictionary = {}    # { card_id: CardData }
static var _cards_by_race: Dictionary = {} # { race_id: Array[CardData] }


static func ensure_loaded() -> void:
	if _loaded:
		return
	reload()


static func reload() -> void:
	_race_order.clear()
	_races.clear()
	_race_themes.clear()
	_templates.clear()
	_cards_by_race.clear()
	_loaded = true

	var races_json: Variant = _read_json_file(RACES_PATH)
	if typeof(races_json) != TYPE_DICTIONARY:
		push_error("[CardDatabase] Failed to load %s" % RACES_PATH)
		return

	var race_list: Array = races_json.get("races", [])
	for r_entry in race_list:
		if typeof(r_entry) != TYPE_DICTIONARY:
			continue
		var rid: String = str(r_entry.get("id", ""))
		if rid.is_empty():
			continue
		_race_order.append(rid)
		_races[rid] = r_entry
		_race_themes[rid] = _parse_theme(r_entry.get("theme", {}))
		_cards_by_race[rid] = []
		_load_race_cards_file(rid)


static func _load_race_cards_file(race_id: String) -> void:
	var path := "%s/%s.json" % [CARDS_DIR, race_id]
	var data: Variant = _read_json_file(path)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("[CardDatabase] Failed to load cards file: %s" % path)
		return
	var cards: Array = data.get("cards", [])
	for entry in cards:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var tmpl := _build_template_from_dict(entry, race_id)
		if tmpl.card_id.is_empty():
			push_warning("[CardDatabase] Card missing card_id in %s" % path)
			continue
		_templates[tmpl.card_id] = tmpl
		_cards_by_race[race_id].append(tmpl)


static func _read_json_file(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	return parsed


static func _parse_color(arr: Variant, fallback: Color) -> Color:
	if typeof(arr) == TYPE_ARRAY and arr.size() >= 3:
		var a: float = float(arr[3]) if arr.size() >= 4 else 1.0
		return Color(float(arr[0]), float(arr[1]), float(arr[2]), a)
	return fallback


static func _parse_theme(raw: Dictionary) -> Dictionary:
	return {
		"border": _parse_color(raw.get("border", null), Color(0.76, 0.24, 0.18)),
		"inner": _parse_color(raw.get("inner", null), Color(0.18, 0.12, 0.11)),
		"ribbon": _parse_color(raw.get("ribbon", null), Color(0.46, 0.14, 0.12)),
		"art_bg": _parse_color(raw.get("art_bg", null), Color(0.28, 0.11, 0.10)),
		"tag": str(raw.get("tag", "CRD")),
	}


static func parse_category(raw: Variant) -> CardData.Category:
	return CardData.parse_category(raw)


static func _build_template_from_dict(entry: Dictionary, fallback_race: String) -> CardData:
	var meta_dict: Dictionary = {}
	var raw_meta: Variant = entry.get("meta", {})
	if typeof(raw_meta) == TYPE_DICTIONARY:
		meta_dict = raw_meta.duplicate(true)

	var tmpl := CardData._make_template(
		str(entry.get("name", "")),
		parse_category(entry.get("category", "unit")),
		str(entry.get("race", fallback_race)),
		int(entry.get("atk", 0)),
		int(entry.get("hp", 0)),
		int(entry.get("defense", 0)),
		str(entry.get("behavior", "")),
		str(entry.get("building_type", "")),
		str(entry.get("effect_text", "")),
		meta_dict,
		str(entry.get("art_path", ""))
	)
	tmpl.card_id = str(entry.get("card_id", ""))
	tmpl.collectible = bool(entry.get("collectible", true))
	tmpl.vfx_key = str(entry.get("vfx_key", ""))
	tmpl.sfx_key = str(entry.get("sfx_key", ""))
	var raw_kw: Variant = entry.get("keywords", [])
	if typeof(raw_kw) == TYPE_ARRAY:
		for kw in raw_kw:
			tmpl.keywords.append(str(kw))
	return tmpl


# ============================================================
# 조회 API
# ============================================================

static func get_race_ids() -> Array[String]:
	ensure_loaded()
	return _race_order.duplicate()


static func has_race(race_id: String) -> bool:
	ensure_loaded()
	return _races.has(race_id)


static func get_race_label(race_id: String) -> String:
	ensure_loaded()
	if _races.has(race_id):
		return str(_races[race_id].get("label", race_id))
	return race_id


static func get_race_theme(race_id: String) -> Dictionary:
	ensure_loaded()
	if _race_themes.has(race_id):
		return _race_themes[race_id]
	if _race_themes.has("slaughter_orc"):
		return _race_themes["slaughter_orc"]
	return {
		"border": Color(0.76, 0.24, 0.18),
		"inner": Color(0.18, 0.12, 0.11),
		"ribbon": Color(0.46, 0.14, 0.12),
		"art_bg": Color(0.28, 0.11, 0.10),
		"tag": "CRD",
	}


static func get_card_template(card_id: String) -> CardData:
	ensure_loaded()
	return _templates.get(card_id, null)


static func get_cards_by_race(race_id: String, collectible_only: bool = true) -> Array[CardData]:
	ensure_loaded()
	var result: Array[CardData] = []
	var list: Array = _cards_by_race.get(race_id, [])
	for c in list:
		var cd: CardData = c
		if collectible_only and not cd.collectible:
			continue
		result.append(cd)
	return result


static func get_all_collectible_cards() -> Array[CardData]:
	ensure_loaded()
	var result: Array[CardData] = []
	for rid in _race_order:
		result.append_array(get_cards_by_race(rid, true))
	return result


static func create_card_instance(card_id: String, new_id: int, new_owner: int) -> CardData:
	var tmpl := get_card_template(card_id)
	if tmpl == null:
		return null
	return tmpl.clone_instance(new_id, new_owner)


static func create_hero_for_race(race_id: String, new_id: int, new_owner: int) -> CardData:
	ensure_loaded()
	if not _races.has(race_id):
		return null
	var hero_id: String = str(_races[race_id].get("hero_card_id", ""))
	if hero_id.is_empty():
		return null
	return create_card_instance(hero_id, new_id, new_owner)


# ============================================================
# 덱 구성 & 검증 API (Phase 4 덱 빌더 기반)
# ============================================================

static func get_default_deck_ids(race_id: String) -> Array[String]:
	ensure_loaded()
	var target_race := race_id if _races.has(race_id) else "slaughter_orc"
	var ids: Array[String] = []
	if not _races.has(target_race):
		return ids
	var entries: Array = _races[target_race].get("default_deck", [])
	for item in entries:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var cid: String = str(item.get("card_id", ""))
		var cnt: int = int(item.get("count", 1))
		for _i in cnt:
			ids.append(cid)
	return ids


static func validate_deck(card_ids: Array, race_id: String = "") -> Dictionary:
	ensure_loaded()
	var errors: Array[String] = []
	if card_ids.size() < MIN_DECK_SIZE:
		errors.append("덱은 최소 %d장 이상이어야 합니다. (현재 %d장)" % [MIN_DECK_SIZE, card_ids.size()])
	if card_ids.size() > MAX_DECK_SIZE:
		errors.append("덱은 최대 %d장 이하여야 합니다. (현재 %d장)" % [MAX_DECK_SIZE, card_ids.size()])

	var counts := {}
	for raw_id in card_ids:
		var cid := str(raw_id)
		var tmpl := get_card_template(cid)
		if tmpl == null:
			errors.append("존재하지 않는 카드 ID: %s" % cid)
			continue
		if not tmpl.collectible:
			errors.append("덱에 넣을 수 없는 비수집 카드(영웅/토큰): %s" % tmpl.name)
			continue
		if not race_id.is_empty() and tmpl.race != race_id and tmpl.race != "neutral":
			errors.append("종족(%s)과 맞지 않는 카드: %s" % [race_id, tmpl.name])
		counts[cid] = int(counts.get(cid, 0)) + 1
		if int(counts[cid]) > MAX_COPIES_PER_CARD:
			errors.append("동일 카드는 최대 %d장까지 넣을 수 있습니다: %s" % [MAX_COPIES_PER_CARD, tmpl.name])

	return {"ok": errors.is_empty(), "errors": errors}


static func build_decks_from_card_ids(card_ids: Array, owner_id: int, next_id_ref: Array) -> Dictionary:
	ensure_loaded()
	var result := {
		CardData.Category.UNIT: [],
		CardData.Category.BUILDING: [],
		CardData.Category.MAGIC: [],
	}
	for raw_id in card_ids:
		var cid := str(raw_id)
		var inst := create_card_instance(cid, CardData._alloc_id(next_id_ref), owner_id)
		if inst == null:
			push_warning("[CardDatabase] Skipping unknown card_id in deck: %s" % cid)
			continue
		result[inst.category].append(inst)

	for cat in result.keys():
		result[cat].shuffle()

	return result
