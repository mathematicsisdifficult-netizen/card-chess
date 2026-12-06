class_name MainMenu
extends Control

## 하스스톤풍 여관 메인 로비
## - 종족 선택 전용(덱 빌딩 없음): 내 종족 / 상대 AI 종족 / AI 난이도 선택 후 즉시 대전
## - 종족별 대표 영웅 프리뷰 및 카드 도감 바로가기 제공
## - CardDatabase.get_race_ids() 동적 로드 → 추후 6종족+ 추가 시 자동 확장

const BG_PATH := "res://assets/bg/battlefield_tavern.png"

var _p1_race_btns := {}
var _p2_race_btns := {}
var _mode_btns := {}
var _diff_btns := {}
var _p2_hdr: Label
var _diff_section: VBoxContainer
var _play_btn: Button

var _hero_card_view: CardView
var _race_summary_title: Label
var _race_summary_desc: Label
var _footer_info: Label
var _settings_modal: ColorRect
var _stats_modal: ColorRect
var _tutorial_modal: ColorRect


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var ps := load("res://scripts/core/ProfileStore.gd") as GDScript
	ps.ensure_loaded()
	ps.apply_display_settings()
	_build_ui()
	_refresh_selection_ui()


func _db() -> GDScript:
	return load("res://scripts/core/CardDatabase.gd") as GDScript


func _session() -> GDScript:
	return load("res://scripts/core/GameSession.gd") as GDScript


func _build_ui() -> void:
	# 1) 여관 배경 + 어두운 비네트 오버레이
	if ResourceLoader.exists(BG_PATH):
		var bg := TextureRect.new()
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.texture = load(BG_PATH)
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		add_child(bg)

	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.06, 0.04, 0.03, 0.72)
	add_child(shade)

	# 2) 메인 마진 레이아웃 (1280x720 기준 하단 잘림 없이 여유 있게 수납)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 10)
	margin.add_child(root_vbox)

	# 상단 타이틀 헤더
	var header_box := VBoxContainer.new()
	header_box.alignment = BoxContainer.ALIGNMENT_CENTER
	header_box.add_theme_constant_override("separation", 2)
	root_vbox.add_child(header_box)

	var title := Label.new()
	title.text = "CARD CHESS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", Color(0.98, 0.84, 0.44))
	title.add_theme_color_override("font_outline_color", Color(0.14, 0.08, 0.03))
	title.add_theme_constant_override("outline_size", 5)
	header_box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "4×4 전략 카드 대전  ·  종족 고정 덱 시스템"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color(0.86, 0.80, 0.68))
	header_box.add_child(subtitle)

	# 중앙 2단 컨텐츠 (좌: 종족·난이도 선택 / 우: 영웅 프리뷰 + 메인 메뉴 버튼)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 24)
	root_vbox.add_child(body)

	# 좌측 패널: 대전 설정
	var left_panel := _make_tavern_panel()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 1.35
	body.add_child(left_panel)

	var left_vbox := VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 10)
	left_panel.add_child(left_vbox)

	var db := _db()
	var race_ids: Array = db.get_race_ids()

	# 대전 모드 선택 (AI 대전 / 로컬 2인 대전)
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	left_vbox.add_child(mode_row)

	for mpair in [["ai", "AI 대전 (1인)"], ["local_2p", "로컬 2인 대전 (Hotseat)"]]:
		var mk: String = mpair[0]
		var ml: String = mpair[1]
		var mb := _make_choice_button(ml, 38)
		mb.pressed.connect(func() -> void:
			_session().match_mode = mk
			_refresh_selection_ui()
		)
		mode_row.add_child(mb)
		_mode_btns[mk] = mb

	# P1 종족 선택
	var p1_hdr := Label.new()
	p1_hdr.text = "내 종족 선택 (P1)"
	p1_hdr.add_theme_font_size_override("font_size", 18)
	p1_hdr.add_theme_color_override("font_color", Color(0.58, 0.88, 1.0))
	left_vbox.add_child(p1_hdr)

	var p1_scroll := ScrollContainer.new()
	p1_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p1_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_vbox.add_child(p1_scroll)

	var p1_grid := GridContainer.new()
	p1_grid.columns = 3
	p1_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p1_grid.add_theme_constant_override("h_separation", 10)
	p1_grid.add_theme_constant_override("v_separation", 10)
	p1_scroll.add_child(p1_grid)

	for rk in race_ids:
		var btn := _make_choice_button(db.get_race_label(rk), 46)
		btn.pressed.connect(func() -> void:
			_session().p1_race = rk
			_refresh_selection_ui()
		)
		p1_grid.add_child(btn)
		_p1_race_btns[rk] = btn

	# P2 종족 선택
	_p2_hdr = Label.new()
	_p2_hdr.text = "상대 AI 종족 선택 (P2)"
	_p2_hdr.add_theme_font_size_override("font_size", 18)
	_p2_hdr.add_theme_color_override("font_color", Color(1.0, 0.62, 0.54))
	left_vbox.add_child(_p2_hdr)

	var p2_scroll := ScrollContainer.new()
	p2_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p2_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_vbox.add_child(p2_scroll)

	var p2_grid := GridContainer.new()
	p2_grid.columns = 3
	p2_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p2_grid.add_theme_constant_override("h_separation", 10)
	p2_grid.add_theme_constant_override("v_separation", 10)
	p2_scroll.add_child(p2_grid)

	for rk in race_ids:
		var btn := _make_choice_button(db.get_race_label(rk), 46)
		btn.pressed.connect(func() -> void:
			_session().p2_race = rk
			_refresh_selection_ui()
		)
		p2_grid.add_child(btn)
		_p2_race_btns[rk] = btn

	# AI 난이도 선택 (AI 대전 모드에서만 활성)
	_diff_section = VBoxContainer.new()
	_diff_section.add_theme_constant_override("separation", 6)
	left_vbox.add_child(_diff_section)

	var diff_hdr := Label.new()
	diff_hdr.text = "AI 난이도"
	diff_hdr.add_theme_font_size_override("font_size", 16)
	diff_hdr.add_theme_color_override("font_color", Color(0.96, 0.86, 0.56))
	_diff_section.add_child(diff_hdr)

	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 10)
	_diff_section.add_child(diff_row)

	for pair in [["easy", "하 (입문)"], ["normal", "중 (표준)"], ["hard", "상 (전략)"]]:
		var dk: String = pair[0]
		var dl: String = pair[1]
		var b := _make_choice_button(dl, 42)
		b.pressed.connect(func() -> void:
			_session().ai_difficulty = dk
			_refresh_selection_ui()
		)
		diff_row.add_child(b)
		_diff_btns[dk] = b

	# 우측 패널: 선택한 내 종족 영웅 프리뷰 + 메인 버튼
	var right_panel := _make_tavern_panel()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_stretch_ratio = 1.0
	body.add_child(right_panel)

	var right_vbox := VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 8)
	right_panel.add_child(right_vbox)

	_race_summary_title = Label.new()
	_race_summary_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_race_summary_title.add_theme_font_size_override("font_size", 18)
	_race_summary_title.add_theme_color_override("font_color", Color(0.98, 0.86, 0.52))
	right_vbox.add_child(_race_summary_title)

	var hero_center := CenterContainer.new()
	hero_center.custom_minimum_size = Vector2(150, 204)
	right_vbox.add_child(hero_center)

	_hero_card_view = CardView.new()
	hero_center.add_child(_hero_card_view)

	_race_summary_desc = Label.new()
	_race_summary_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_race_summary_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_race_summary_desc.add_theme_font_size_override("font_size", 12)
	_race_summary_desc.add_theme_color_override("font_color", Color(0.88, 0.84, 0.76))
	right_vbox.add_child(_race_summary_desc)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vbox.add_child(spacer)

	_play_btn = _make_primary_button("대전 시작", Color(0.84, 0.58, 0.16), 46)
	_play_btn.pressed.connect(_on_play_pressed)
	right_vbox.add_child(_play_btn)

	var mid_row := HBoxContainer.new()
	mid_row.add_theme_constant_override("separation", 10)
	right_vbox.add_child(mid_row)

	var tut_btn := _make_primary_button("튜토리얼 / 퍼즐", Color(0.18, 0.52, 0.36), 40, 14)
	tut_btn.pressed.connect(func() -> void:
		if _tutorial_modal != null:
			_tutorial_modal.open_modal()
	)
	mid_row.add_child(tut_btn)

	var codex_btn := _make_primary_button("카드 도감", Color(0.24, 0.44, 0.62), 40, 14)
	codex_btn.pressed.connect(_on_codex_pressed)
	mid_row.add_child(codex_btn)

	var sub_row := HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 10)
	right_vbox.add_child(sub_row)

	var stats_btn := _make_primary_button("전적", Color(0.36, 0.30, 0.18), 36, 14)
	stats_btn.pressed.connect(func() -> void:
		if _stats_modal != null:
			_stats_modal.open_modal()
	)
	sub_row.add_child(stats_btn)

	var settings_btn := _make_primary_button("설정", Color(0.32, 0.30, 0.24), 36, 14)
	settings_btn.pressed.connect(func() -> void:
		if _settings_modal != null:
			_settings_modal.open_modal()
	)
	sub_row.add_child(settings_btn)

	var quit_btn := _make_primary_button("종료", Color(0.38, 0.20, 0.18), 36, 14)
	quit_btn.pressed.connect(func() -> void: get_tree().quit())
	sub_row.add_child(quit_btn)

	# 공용 환경 설정 / 전적 / 튜토리얼 모달
	var sm_script := load("res://scripts/ui/SettingsModal.gd") as GDScript
	_settings_modal = sm_script.new()
	_settings_modal.profile_reset.connect(_refresh_selection_ui)
	add_child(_settings_modal)

	var st_script := load("res://scripts/ui/StatsModal.gd") as GDScript
	_stats_modal = st_script.new()
	add_child(_stats_modal)

	var tm_script := load("res://scripts/ui/TutorialSelectModal.gd") as GDScript
	_tutorial_modal = tm_script.new()
	_tutorial_modal.stage_selected.connect(_on_tutorial_stage_selected)
	add_child(_tutorial_modal)

	# 하단 상태바
	var total_cards: int = db.get_all_collectible_cards().size()
	_footer_info = Label.new()
	_footer_info.text = "등록된 종족: %d종  ·  수집 카드: %d종  ·  각 종족은 고유 18장 고정 덱 + 프로모션 영웅 1장으로 구성됩니다." % [race_ids.size(), total_cards]
	_footer_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_footer_info.add_theme_font_size_override("font_size", 12)
	_footer_info.add_theme_color_override("font_color", Color(0.72, 0.68, 0.60))
	root_vbox.add_child(_footer_info)


func _refresh_selection_ui() -> void:
	var sess := _session()
	var db := _db()
	if sess.match_mode == "tutorial":
		sess.match_mode = "ai"
	var is_2p: bool = sess.is_local_2p()

	for mk in _mode_btns.keys():
		var mb: Button = _mode_btns[mk]
		var selected: bool = (mk == sess.match_mode)
		mb.modulate = Color(1.08, 0.98, 0.72) if selected else Color(0.70, 0.70, 0.74)
		_apply_button_border(mb, Color(0.96, 0.80, 0.36) if selected else Color(0.36, 0.30, 0.24), 2 if selected else 1)

	if _p2_hdr != null:
		_p2_hdr.text = "플레이어 2 종족 선택 (P2)" if is_2p else "상대 AI 종족 선택 (P2)"
	if _diff_section != null:
		_diff_section.visible = not is_2p
	if _play_btn != null:
		_play_btn.text = "로컬 2인 대전 시작" if is_2p else "AI 대전 시작"

	for rk in _p1_race_btns.keys():
		var b: Button = _p1_race_btns[rk]
		var selected: bool = (rk == sess.p1_race)
		var theme: Dictionary = db.get_race_theme(rk)
		b.modulate = Color(1.0, 1.0, 1.0) if selected else Color(0.68, 0.68, 0.72)
		_apply_button_border(b, theme["border"] if selected else Color(0.36, 0.30, 0.24), 3 if selected else 1)

	for rk in _p2_race_btns.keys():
		var b: Button = _p2_race_btns[rk]
		var selected: bool = (rk == sess.p2_race)
		var theme: Dictionary = db.get_race_theme(rk)
		b.modulate = Color(1.0, 1.0, 1.0) if selected else Color(0.68, 0.68, 0.72)
		_apply_button_border(b, theme["border"] if selected else Color(0.36, 0.30, 0.24), 3 if selected else 1)

	for dk in _diff_btns.keys():
		var b: Button = _diff_btns[dk]
		var selected: bool = (dk == sess.ai_difficulty)
		b.modulate = Color(1.15, 0.98, 0.60) if selected else Color(0.72, 0.72, 0.76)
		_apply_button_border(b, Color(0.96, 0.80, 0.34) if selected else Color(0.36, 0.30, 0.24), 2 if selected else 1)

	# 선택한 내 종족 요약 & 영웅 프리뷰 갱신
	var p1_label: String = db.get_race_label(sess.p1_race)
	var hero: CardData = db.create_hero_for_race(sess.p1_race, 0, 1)
	var deck_ids: Array = db.get_default_deck_ids(sess.p1_race)
	var u_cnt := 0
	var b_cnt := 0
	var m_cnt := 0
	for cid in deck_ids:
		var t: CardData = db.get_card_template(str(cid))
		if t == null:
			continue
		match t.category:
			CardData.Category.UNIT:
				u_cnt += 1
			CardData.Category.BUILDING:
				b_cnt += 1
			CardData.Category.MAGIC:
				m_cnt += 1

	var ps := load("res://scripts/core/ProfileStore.gd") as GDScript
	var r_stats: Dictionary = ps.get_race_stats(sess.p1_race)
	var t_stats: Dictionary = ps.get_total_stats()
	var stat_line := "내 %s 전적: %s" % [p1_label, ps.format_stats_short(r_stats)]

	_race_summary_title.text = "%s  —  대표 영웅" % p1_label
	if hero != null:
		_hero_card_view.visible = true
		_hero_card_view.setup(hero, false, true)
		_race_summary_desc.text = "고정 덱 %d장 (유닛 %d · 건물 %d · 마법 %d)\n프로모션 영웅: %s (%d/%d/%d)\n%s" % [
			deck_ids.size(), u_cnt, b_cnt, m_cnt, hero.name, hero.atk, hero.hp, hero.defense, stat_line
		]
	else:
		_hero_card_view.visible = false
		_race_summary_desc.text = "고정 덱 %d장 (유닛 %d · 건물 %d · 마법 %d)\n%s" % [deck_ids.size(), u_cnt, b_cnt, m_cnt, stat_line]

	if _footer_info != null:
		var race_ids_all: Array = db.get_race_ids()
		var total_cards: int = db.get_all_collectible_cards().size()
		_footer_info.text = "등록 종족: %d종 · 카드: %d종  |  전체 전적: %s" % [
			race_ids_all.size(), total_cards, ps.format_stats_short(t_stats)
		]


func _on_play_pressed() -> void:
	var sess := _session()
	if sess.match_mode != "local_2p":
		sess.match_mode = "ai"
	get_tree().change_scene_to_file(sess.SCENE_BATTLE)


func _on_tutorial_stage_selected(stage_idx: int) -> void:
	var sess := _session()
	sess.match_mode = "tutorial"
	sess.tutorial_stage_idx = stage_idx
	get_tree().change_scene_to_file(sess.SCENE_BATTLE)


func _on_codex_pressed() -> void:
	var sess := _session()
	sess.codex_initial_race = sess.p1_race
	get_tree().change_scene_to_file(sess.SCENE_CODEX)


func _make_tavern_panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.10, 0.08, 0.90)
	sb.border_color = Color(0.68, 0.52, 0.26, 0.88)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(14)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _make_choice_button(label_text: String, min_h: int) -> Button:
	var b := Button.new()
	b.text = label_text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, min_h)
	b.add_theme_font_size_override("font_size", 14)
	_apply_button_border(b, Color(0.36, 0.30, 0.24), 1)
	return b


func _apply_button_border(b: Button, border_col: Color, width: int) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.20, 0.16, 0.13, 0.96)
	sb.border_color = border_col
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(6)
	b.add_theme_stylebox_override("normal", sb)
	var sb_h := sb.duplicate()
	sb_h.bg_color = Color(0.27, 0.22, 0.18, 0.98)
	b.add_theme_stylebox_override("hover", sb_h)
	var sb_p := sb.duplicate()
	sb_p.bg_color = Color(0.16, 0.12, 0.10, 0.98)
	b.add_theme_stylebox_override("pressed", sb_p)


func _make_primary_button(label_text: String, bg_col: Color, min_h: int, font_sz: int = 16) -> Button:
	var b := Button.new()
	b.text = label_text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, min_h)
	b.add_theme_font_size_override("font_size", font_sz)
	b.add_theme_color_override("font_color", Color(1.0, 0.97, 0.88))

	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = Color(0.95, 0.80, 0.42, 0.92)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	b.add_theme_stylebox_override("normal", sb)

	var sb_h := sb.duplicate()
	sb_h.bg_color = bg_col.lightened(0.14)
	b.add_theme_stylebox_override("hover", sb_h)

	var sb_p := sb.duplicate()
	sb_p.bg_color = bg_col.darkened(0.14)
	b.add_theme_stylebox_override("pressed", sb_p)
	return b
