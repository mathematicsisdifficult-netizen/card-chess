class_name CardPreviewPanel
extends PanelContainer

## 좌측 상단 고정 확대창.
## 보드 기물이나 핸드 카드에 마우스를 올리면:
## 1) 확대된 카드 프레임
## 2) 키워드/행동규칙 실시간 3x3 미니보드 시연(KeywordDemoView)
## 3) 고유 스탯 & 남은 행동력 정보
## 를 한눈에 시각적으로 보여준다.

var _card_holder: CenterContainer
var _card_view: CardView
var _demo_view: KeywordDemoView
var _partner_panel: PanelContainer
var _partner_label: Label
var _keyword_panel: PanelContainer
var _keyword_label: Label
var _meta_label: Label
var _empty_hint: Label

const KEYWORD_GLOSSARY := {
	"도살": "도살: 전투로 적 유닛 처치 시 그 자리에 고기 소환 (아군 턴당 1회)",
	"해체": "해체: 아군 고기를 파괴하고 고유 ATK 또는 HP를 아군 유닛에 영구 부여",
	"흡혈": "흡혈: 아군 유닛이 적에게 준 전투 피해만큼 체력 회복",
	"갈고리처형": "갈고리 처형: 직선 첫 적의 HP+DEF ≤ 내 ATK이면 즉시 처치",
	"귀환": "귀환: 파괴 시 그 자리에 씨앗 나무(1/1) 소환",
	"수용": "수용: 건물 칸에 아군 유닛이 함께 공존(일반 공격으로부터 보호)",
	"탑승": "탑승: 기동요새에 유닛이 탑승해 기병 규칙·조종 효과 활성화",
	"기동요새": "기동요새: 탑승 시 기병 규칙(이동+공격), 미탑승 시 요새 규칙",
	"조종": "조종: 탑승 기동요새가 이동·공격 기회를 모두 가질 때 턴당 1회 발동",
	"철거": "철거: 건물 공격 시 추가 피해 부여",
	"공성": "공성: 건물만 공격 대상으로 지정 가능",
	"압살": "압살: 적 처치 후 그 칸이 비면 자동으로 전진",
	"굴착": "굴착: 인접 빈 칸을 지정해 해당 행 번호(1~4)만큼 임시 ATK 획득",
	"회전": "회전: 이동 기회 1 소모, 상하좌우 인접 모든 카드 공격",
	"재건설": "재건설: 묘지의 아군 건물을 자기 칸에 특수 소환",
	"기병": "기병: 이번 턴 먼저 이동해야 공격 가능",
	"궁수": "궁수: 8방향 공격. 이동 또는 공격 중 하나만 선택",
	"마법사": "마법사: 8방향 공격(방어력 무시 효과 피해), 액티브는 행동력 1 소모",
	"정령": "정령: 8방향 1칸 이동(행동력 1 소모), 공격 불가",
}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.10, 0.09, 0.94)
	sb.border_color = Color(0.72, 0.56, 0.30, 0.90)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(8)
	add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 5)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vbox)

	var header := Label.new()
	header.text = "카드 확대 · 키워드 시연"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 11)
	header.add_theme_color_override("font_color", Color(0.96, 0.84, 0.52))
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(header)

	_card_holder = CenterContainer.new()
	_card_holder.custom_minimum_size = Vector2(148, 204)
	_card_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_card_holder)

	_card_view = CardView.new()
	_card_view.visible = false
	_card_holder.add_child(_card_view)

	_empty_hint = Label.new()
	_empty_hint.text = "카드나 보드 기물에\n마우스를 올리면\n키워드 시연이\n여기에 표시됩니다."
	_empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_hint.add_theme_font_size_override("font_size", 11)
	_empty_hint.add_theme_color_override("font_color", Color(0.68, 0.64, 0.58))
	_empty_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_holder.add_child(_empty_hint)

	var demo_center := CenterContainer.new()
	demo_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(demo_center)

	_demo_view = KeywordDemoView.new()
	_demo_view.visible = false
	demo_center.add_child(_demo_view)

	# 1번의 장점 결합: 공존 시 뒷면 카드의 원래 능력치·키워드 동시 표기 박스
	_partner_panel = PanelContainer.new()
	_partner_panel.visible = false
	_partner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.18, 0.14, 0.12, 0.95)
	psb.border_color = Color(0.86, 0.68, 0.34, 0.90)
	psb.set_border_width_all(1)
	psb.set_corner_radius_all(6)
	psb.set_content_margin_all(5)
	_partner_panel.add_theme_stylebox_override("panel", psb)
	vbox.add_child(_partner_panel)

	_partner_label = Label.new()
	_partner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_partner_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_partner_label.add_theme_font_size_override("font_size", 10)
	_partner_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.72))
	_partner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_partner_panel.add_child(_partner_label)

	_meta_label = Label.new()
	_meta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_meta_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_meta_label.add_theme_font_size_override("font_size", 10)
	_meta_label.add_theme_color_override("font_color", Color(0.88, 0.84, 0.76))
	_meta_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_meta_label)

	# 4-② 키워드 용어 툴팁 박스
	_keyword_panel = PanelContainer.new()
	_keyword_panel.visible = false
	_keyword_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ksb := StyleBoxFlat.new()
	ksb.bg_color = Color(0.10, 0.09, 0.08, 0.96)
	ksb.border_color = Color(0.54, 0.68, 0.84, 0.85)
	ksb.set_border_width_all(1)
	ksb.set_corner_radius_all(6)
	ksb.set_content_margin_all(6)
	_keyword_panel.add_theme_stylebox_override("panel", ksb)
	vbox.add_child(_keyword_panel)

	_keyword_label = Label.new()
	_keyword_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_keyword_label.add_theme_font_size_override("font_size", 9)
	_keyword_label.add_theme_color_override("font_color", Color(0.82, 0.90, 0.98))
	_keyword_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_keyword_panel.add_child(_keyword_label)


func show_card(card: CardData, is_on_board: bool = true, partner_card: CardData = null, coexist_mode: String = "") -> void:
	if card == null:
		clear_preview()
		return
	_empty_hint.visible = false
	_card_view.visible = true
	_card_view.setup(card, false, true)
	_demo_view.visible = true
	_demo_view.set_card_demo(card)

	if partner_card != null and coexist_mode != "":
		_partner_panel.visible = true
		var mode_lbl := "탑승" if coexist_mode == "boarding" else "수용"
		_partner_label.text = "[뒷면 · %s] %s\nATK %d / HP %d/%d / DEF %d\n%s" % [
			mode_lbl, partner_card.name, partner_card.atk, partner_card.hp, partner_card.max_hp, partner_card.defense, partner_card.effect_text
		]
	else:
		_partner_panel.visible = false

	var lines: Array[String] = []
	if card.category != CardData.Category.MAGIC:
		lines.append("고유: ATK %d / HP %d / DEF %d" % [card.innate_atk, card.innate_hp, card.innate_defense])
	if is_on_board:
		lines.append("남은 이동: %d  |  공격: %d" % [card.move_chances, card.attack_chances])
		if card.behavior == "rider":
			lines.append("기병: %s" % ("이동 완료 → 공격 가능!" if card.moved_this_turn else "먼저 이동 필요"))
	_meta_label.text = "\n".join(lines)

	# 키워드 툴팁 자동 수집 (최대 3개)
	var kw_lines: Array[String] = []
	var search_text := "%s %s %s" % [card.effect_text, card.get_subtype_label(), card.name]
	for kw in KEYWORD_GLOSSARY.keys():
		if search_text.find(kw) >= 0:
			kw_lines.append("• " + str(KEYWORD_GLOSSARY[kw]))
			if kw_lines.size() >= 3:
				break
	if not kw_lines.is_empty():
		_keyword_panel.visible = true
		_keyword_label.text = "\n".join(kw_lines)
	else:
		_keyword_panel.visible = false


func clear_preview() -> void:
	_card_view.visible = false
	_demo_view.visible = false
	_demo_view.set_card_demo(null)
	if _partner_panel != null:
		_partner_panel.visible = false
	if _keyword_panel != null:
		_keyword_panel.visible = false
	_empty_hint.visible = true
	_meta_label.text = ""
