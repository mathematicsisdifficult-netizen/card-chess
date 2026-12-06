class_name CardCodexScene
extends Control

## 카드 도감 (종족별 고정 덱 + 프로모션 영웅 열람 전용)
## - 덱 빌딩 없음: 각 종족의 고정 덱 투입 매수(×2)와 영웅 카드를 한눈에 확인
## - 기존 CardView + CardPreviewPanel(3×3 키워드 실시간 시연 포함)을 그대로 재사용
## - CardDatabase.get_race_ids() 동적 로드 → 신규 종족 6종+ 추가 시 자동 표시

const BG_PATH := "res://assets/bg/battlefield_tavern.png"

var _selected_race: String = "slaughter_orc"
var _selected_filter: String = "all" # all | unit | building | magic | hero

var _race_tab_btns := {}
var _filter_btns := {}
var _deck_summary_label: Label
var _card_grid: GridContainer
var _preview_panel: CardPreviewPanel
var _detail_text: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var sess := _session()
	var db := _db()
	if db.has_race(sess.codex_initial_race):
		_selected_race = sess.codex_initial_race
	else:
		var ids: Array = db.get_race_ids()
		if not ids.is_empty():
			_selected_race = ids[0]

	_build_ui()
	_refresh_codex()


func _db() -> GDScript:
	return load("res://scripts/core/CardDatabase.gd") as GDScript


func _session() -> GDScript:
	return load("res://scripts/core/GameSession.gd") as GDScript


func _build_ui() -> void:
	if ResourceLoader.exists(BG_PATH):
		var bg := TextureRect.new()
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.texture = load(BG_PATH)
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		add_child(bg)

	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.05, 0.04, 0.03, 0.78)
	add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 12)
	margin.add_child(root_vbox)

	# 1) 상단 바 (로비로 / 타이틀 / 이 종족으로 대전)
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 12)
	root_vbox.add_child(top_bar)

	var back_btn := _make_styled_btn("← 로비로", Color(0.28, 0.22, 0.18), 120, 38)
	back_btn.pressed.connect(func() -> void:
		get_tree().change_scene_to_file(_session().SCENE_MAIN_MENU)
	)
	top_bar.add_child(back_btn)

	var title := Label.new()
	title.text = "카드 도감  —  종족별 고정 덱"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.98, 0.84, 0.44))
	top_bar.add_child(title)

	var play_race_btn := _make_styled_btn("이 종족으로 대전 →", Color(0.76, 0.50, 0.14), 170, 38)
	play_race_btn.pressed.connect(func() -> void:
		var sess := _session()
		sess.p1_race = _selected_race
		get_tree().change_scene_to_file(sess.SCENE_BATTLE)
	)
	top_bar.add_child(play_race_btn)

	# 2) 종족 탭 바 (가로 스크롤 가능 → 9종족+ 확장 대응)
	var race_scroll := ScrollContainer.new()
	race_scroll.custom_minimum_size = Vector2(0, 44)
	race_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_vbox.add_child(race_scroll)

	var race_row := HBoxContainer.new()
	race_row.add_theme_constant_override("separation", 8)
	race_scroll.add_child(race_row)

	var db := _db()
	for rk in db.get_race_ids():
		var rb := _make_styled_btn(db.get_race_label(rk), Color(0.20, 0.16, 0.13), 140, 38)
		rb.pressed.connect(func() -> void:
			_selected_race = rk
			_refresh_codex()
		)
		race_row.add_child(rb)
		_race_tab_btns[rk] = rb

	# 3) 카테고리 필터 + 종족 덱 요약
	var filter_bar := HBoxContainer.new()
	filter_bar.add_theme_constant_override("separation", 8)
	root_vbox.add_child(filter_bar)

	for pair in [["all", "전체"], ["unit", "유닛"], ["building", "건물"], ["magic", "마법"], ["hero", "영웅"]]:
		var fk: String = pair[0]
		var fl: String = pair[1]
		var fb := _make_styled_btn(fl, Color(0.18, 0.15, 0.13), 76, 32)
		fb.pressed.connect(func() -> void:
			_selected_filter = fk
			_refresh_codex()
		)
		filter_bar.add_child(fb)
		_filter_btns[fk] = fb

	_deck_summary_label = Label.new()
	_deck_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_deck_summary_label.add_theme_font_size_override("font_size", 13)
	_deck_summary_label.add_theme_color_override("font_color", Color(0.88, 0.82, 0.68))
	filter_bar.add_child(_deck_summary_label)

	# 4) 본문 (좌: 카드 그리드 / 우: 확대 프리뷰 + 키워드 시연 + 상세 설명)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	root_vbox.add_child(body)

	var grid_panel := PanelContainer.new()
	grid_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var gsb := StyleBoxFlat.new()
	gsb.bg_color = Color(0.11, 0.09, 0.07, 0.88)
	gsb.border_color = Color(0.56, 0.44, 0.24, 0.80)
	gsb.set_border_width_all(2)
	gsb.set_corner_radius_all(10)
	gsb.set_content_margin_all(14)
	grid_panel.add_theme_stylebox_override("panel", gsb)
	body.add_child(grid_panel)

	var grid_scroll := ScrollContainer.new()
	grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	grid_panel.add_child(grid_scroll)

	_card_grid = GridContainer.new()
	_card_grid.columns = 5
	_card_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_grid.add_theme_constant_override("h_separation", 14)
	_card_grid.add_theme_constant_override("v_separation", 16)
	grid_scroll.add_child(_card_grid)

	# 우측 상세 사이드바
	var side_vbox := VBoxContainer.new()
	side_vbox.custom_minimum_size = Vector2(280, 0)
	side_vbox.add_theme_constant_override("separation", 10)
	body.add_child(side_vbox)

	_preview_panel = CardPreviewPanel.new()
	_preview_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_vbox.add_child(_preview_panel)

	var detail_panel := PanelContainer.new()
	detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color(0.13, 0.10, 0.09, 0.94)
	dsb.border_color = Color(0.66, 0.52, 0.28, 0.86)
	dsb.set_border_width_all(2)
	dsb.set_corner_radius_all(10)
	dsb.set_content_margin_all(12)
	detail_panel.add_theme_stylebox_override("panel", dsb)
	side_vbox.add_child(detail_panel)

	_detail_text = Label.new()
	_detail_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_text.add_theme_font_size_override("font_size", 13)
	_detail_text.add_theme_color_override("font_color", Color(0.92, 0.88, 0.80))
	detail_panel.add_child(_detail_text)


func _refresh_codex() -> void:
	var db := _db()

	# 탭 하이라이트
	for rk in _race_tab_btns.keys():
		var b: Button = _race_tab_btns[rk]
		var sel: bool = (rk == _selected_race)
		var theme: Dictionary = db.get_race_theme(rk)
		b.modulate = Color(1.0, 1.0, 1.0) if sel else Color(0.66, 0.66, 0.70)
		var sb: StyleBoxFlat = b.get_theme_stylebox("normal").duplicate()
		sb.border_color = theme["border"] if sel else Color(0.36, 0.30, 0.24)
		sb.set_border_width_all(3 if sel else 1)
		b.add_theme_stylebox_override("normal", sb)

	for fk in _filter_btns.keys():
		var b: Button = _filter_btns[fk]
		var sel: bool = (fk == _selected_filter)
		b.modulate = Color(1.15, 0.98, 0.60) if sel else Color(0.72, 0.72, 0.76)

	# 덱 투입 매수 맵 계산
	var deck_counts := {}
	var deck_ids: Array = db.get_default_deck_ids(_selected_race)
	for cid in deck_ids:
		var k := str(cid)
		deck_counts[k] = int(deck_counts.get(k, 0)) + 1

	# 카드 목록 구성
	for child in _card_grid.get_children():
		child.queue_free()

	var all_cards: Array = db.get_cards_by_race(_selected_race, false)
	var shown_cards: Array[CardData] = []
	for raw_c in all_cards:
		var c: CardData = raw_c
		if not _matches_filter(c):
			continue
		shown_cards.append(c)

	var ps := load("res://scripts/core/ProfileStore.gd") as GDScript
	var r_stat_txt: String = ps.format_stats_short(ps.get_race_stats(_selected_race))
	_deck_summary_label.text = "%s 고정 덱: %d장 + 영웅 1장  |  내 전적: %s" % [
		db.get_race_label(_selected_race), deck_ids.size(), r_stat_txt
	]

	for card in shown_cards:
		var cell_vbox := VBoxContainer.new()
		cell_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		cell_vbox.add_theme_constant_override("separation", 4)
		_card_grid.add_child(cell_vbox)

		var cv := CardView.new()
		cv.setup(card, false, false)
		cv.hovered.connect(func(_v: CardView, hovering: bool) -> void:
			if hovering:
				_show_card_detail(card, int(deck_counts.get(card.card_id, 0)))
		)
		cv.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_show_card_detail(card, int(deck_counts.get(card.card_id, 0)))
		)
		cell_vbox.add_child(cv)

		var badge := Label.new()
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.add_theme_font_size_override("font_size", 12)
		if card.is_hero():
			badge.text = "★ 프로모션 영웅"
			badge.add_theme_color_override("font_color", Color(1.0, 0.84, 0.36))
		else:
			var cnt: int = int(deck_counts.get(card.card_id, 0))
			badge.text = "고정 덱 ×%d" % cnt
			badge.add_theme_color_override("font_color", Color(0.76, 0.86, 0.96))
		cell_vbox.add_child(badge)

	if not shown_cards.is_empty():
		var first_c: CardData = shown_cards[0]
		_show_card_detail(first_c, int(deck_counts.get(first_c.card_id, 0)))
	else:
		_preview_panel.clear_preview()
		_detail_text.text = "표시할 카드가 없습니다."


func _matches_filter(card: CardData) -> bool:
	match _selected_filter:
		"unit":
			return card.category == CardData.Category.UNIT and not card.is_hero()
		"building":
			return card.category == CardData.Category.BUILDING
		"magic":
			return card.category == CardData.Category.MAGIC
		"hero":
			return card.is_hero()
		_:
			return true


func _show_card_detail(card: CardData, deck_count: int) -> void:
	_preview_panel.show_card(card, false)
	var db := _db()
	var lines: Array[String] = []
	lines.append("[%s] %s" % [db.get_race_label(card.race), card.name])
	lines.append("분류: %s / %s" % [card.get_category_label(), card.get_subtype_label()])
	if card.is_hero():
		lines.append("획득: 상대 1행 도달 시 프로모션 특수 소환 (덱 미포함)")
	else:
		lines.append("고정 덱 투입: %d장" % deck_count)
	if card.category != CardData.Category.MAGIC:
		lines.append("능력치: ATK %d / HP %d / DEF %d" % [card.innate_atk, card.innate_hp, card.innate_defense])
	lines.append("")
	lines.append("효과:")
	lines.append(card.effect_text if not card.effect_text.is_empty() else "특수 효과 없음")
	_detail_text.text = "\n".join(lines)


func _make_styled_btn(text_label: String, bg_col: Color, min_w: int, min_h: int) -> Button:
	var b := Button.new()
	b.text = text_label
	b.custom_minimum_size = Vector2(min_w, min_h)
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", Color(0.98, 0.94, 0.86))
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = Color(0.68, 0.54, 0.30, 0.86)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(6)
	b.add_theme_stylebox_override("normal", sb)
	var sb_h := sb.duplicate()
	sb_h.bg_color = bg_col.lightened(0.14)
	b.add_theme_stylebox_override("hover", sb_h)
	return b
