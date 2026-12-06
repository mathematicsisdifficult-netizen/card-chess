class_name StatsModal
extends ColorRect

## 전적 & 통계 대시보드 모달 (메인 로비에서 열람)
## - 전체 승/패/무/승률 요약
## - 종족별 전적 (CardDatabase.get_race_ids() 동적 순회 → 신규 종족 자동 표시)
## - 최근 대전 기록 최대 20건

var _summary_lbl: Label
var _summary_bar: ProgressBar
var _race_list_vbox: VBoxContainer
var _recent_list_vbox: VBoxContainer


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	color = Color(0.03, 0.02, 0.02, 0.78)
	z_index = 540
	visible = false
	_build_ui()


func _ps() -> GDScript:
	return load("res://scripts/core/ProfileStore.gd") as GDScript


func _db() -> GDScript:
	return load("res://scripts/core/CardDatabase.gd") as GDScript


func open_modal() -> void:
	refresh_stats()
	visible = true


func refresh_stats() -> void:
	var ps := _ps()
	var db := _db()
	ps.ensure_loaded()

	var total: Dictionary = ps.get_total_stats()
	var g: int = int(total.get("games", 0))
	var w: int = int(total.get("wins", 0))
	var l: int = int(total.get("losses", 0))
	var d: int = int(total.get("draws", 0))
	var wr: float = float(total.get("win_rate", 0.0))

	if g > 0:
		_summary_lbl.text = "총 %d전  ·  %d승 %d패 %d무  ·  승률 %.1f%%" % [g, w, l, d, wr]
		_summary_bar.value = wr
	else:
		_summary_lbl.text = "아직 기록된 대전 전적이 없습니다."
		_summary_bar.value = 0.0

	# 종족별 전적 리스트 갱신
	for ch in _race_list_vbox.get_children():
		ch.queue_free()

	for rk in db.get_race_ids():
		var rid := str(rk)
		var rs: Dictionary = ps.get_race_stats(rid)
		var theme: Dictionary = db.get_race_theme(rid)
		var border_col: Color = theme.get("border", Color(0.7, 0.6, 0.4))
		var row := _make_race_stat_row(db.get_race_label(rid), rs, border_col)
		_race_list_vbox.add_child(row)

	# 최근 대전 기록 갱신
	for ch in _recent_list_vbox.get_children():
		ch.queue_free()

	var recents: Array = ps.recent_matches
	if recents.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "최근 대전 기록이 없습니다."
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_font_size_override("font_size", 13)
		empty_lbl.add_theme_color_override("font_color", Color(0.68, 0.64, 0.58))
		_recent_list_vbox.add_child(empty_lbl)
	else:
		for m in recents:
			if typeof(m) != TYPE_DICTIONARY:
				continue
			_recent_list_vbox.add_child(_make_recent_match_row(m, db))


func _build_ui() -> void:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(680, 520)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.10, 0.08, 0.97)
	sb.border_color = Color(0.86, 0.68, 0.30, 0.95)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(22)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	# 헤더
	var title := Label.new()
	title.text = "전적 & 통계 대시보드"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.98, 0.84, 0.44))
	vbox.add_child(title)

	# 전체 요약 박스
	var sum_box := PanelContainer.new()
	var sum_sb := StyleBoxFlat.new()
	sum_sb.bg_color = Color(0.18, 0.14, 0.10, 0.92)
	sum_sb.border_color = Color(0.56, 0.44, 0.24, 0.8)
	sum_sb.set_border_width_all(1)
	sum_sb.set_corner_radius_all(8)
	sum_sb.set_content_margin_all(12)
	sum_box.add_theme_stylebox_override("panel", sum_sb)
	vbox.add_child(sum_box)

	var sum_v := VBoxContainer.new()
	sum_v.add_theme_constant_override("separation", 6)
	sum_box.add_child(sum_v)

	_summary_lbl = Label.new()
	_summary_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_lbl.add_theme_font_size_override("font_size", 15)
	_summary_lbl.add_theme_color_override("font_color", Color(0.98, 0.95, 0.86))
	sum_v.add_child(_summary_lbl)

	_summary_bar = _make_winrate_bar(Color(0.86, 0.66, 0.24), 12)
	sum_v.add_child(_summary_bar)

	# 중앙 2단: 좌(종족별 전적) / 우(최근 대전 기록)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	vbox.add_child(body)

	# 좌측: 종족별 전적
	var left_v := VBoxContainer.new()
	left_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_v.size_flags_stretch_ratio = 1.0
	left_v.add_theme_constant_override("separation", 8)
	body.add_child(left_v)

	var left_hdr := Label.new()
	left_hdr.text = "종족별 전적"
	left_hdr.add_theme_font_size_override("font_size", 15)
	left_hdr.add_theme_color_override("font_color", Color(0.94, 0.84, 0.56))
	left_v.add_child(left_hdr)

	var race_scroll := ScrollContainer.new()
	race_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	race_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_v.add_child(race_scroll)

	_race_list_vbox = VBoxContainer.new()
	_race_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_race_list_vbox.add_theme_constant_override("separation", 8)
	race_scroll.add_child(_race_list_vbox)

	# 우측: 최근 대전 기록
	var right_v := VBoxContainer.new()
	right_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_v.size_flags_stretch_ratio = 1.15
	right_v.add_theme_constant_override("separation", 8)
	body.add_child(right_v)

	var right_hdr := Label.new()
	right_hdr.text = "최근 대전 기록"
	right_hdr.add_theme_font_size_override("font_size", 15)
	right_hdr.add_theme_color_override("font_color", Color(0.68, 0.88, 1.0))
	right_v.add_child(right_hdr)

	var recent_scroll := ScrollContainer.new()
	recent_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	recent_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_v.add_child(recent_scroll)

	_recent_list_vbox = VBoxContainer.new()
	_recent_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recent_list_vbox.add_theme_constant_override("separation", 6)
	recent_scroll.add_child(_recent_list_vbox)

	# 하단 닫기 버튼
	var close_btn := Button.new()
	close_btn.text = "닫기"
	close_btn.custom_minimum_size = Vector2(0, 40)
	close_btn.add_theme_font_size_override("font_size", 15)
	close_btn.pressed.connect(func() -> void: visible = false)
	vbox.add_child(close_btn)


func _make_race_stat_row(race_label: String, rs: Dictionary, accent_col: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.17, 0.14, 0.11, 0.94)
	sb.border_color = accent_col
	sb.set_border_width_all(1)
	sb.border_width_left = 4
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	p.add_theme_stylebox_override("panel", sb)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	p.add_child(v)

	var top := HBoxContainer.new()
	v.add_child(top)

	var name_lbl := Label.new()
	name_lbl.text = race_label
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color", Color(0.98, 0.95, 0.88))
	top.add_child(name_lbl)

	var stat_lbl := Label.new()
	stat_lbl.text = _ps().format_stats_short(rs)
	stat_lbl.add_theme_font_size_override("font_size", 12)
	stat_lbl.add_theme_color_override("font_color", Color(0.86, 0.82, 0.72))
	top.add_child(stat_lbl)

	var bar := _make_winrate_bar(accent_col, 8)
	bar.value = float(rs.get("win_rate", 0.0)) if int(rs.get("games", 0)) > 0 else 0.0
	v.add_child(bar)

	return p


func _make_recent_match_row(m: Dictionary, db: GDScript) -> PanelContainer:
	var p := PanelContainer.new()
	var winner: int = int(m.get("winner", 0))
	var badge_col := Color(0.68, 0.68, 0.68)
	var result_txt := "무승부"
	var diff_str: String = str(m.get("difficulty", "normal"))
	if diff_str == "local_2p":
		if winner == 1:
			result_txt = "P1 승"
			badge_col = Color(0.45, 0.82, 1.0)
		elif winner == 2:
			result_txt = "P2 승"
			badge_col = Color(1.0, 0.56, 0.48)
	else:
		if winner == 1:
			result_txt = "승리"
			badge_col = Color(0.42, 0.88, 0.52)
		elif winner == 2:
			result_txt = "패배"
			badge_col = Color(0.96, 0.42, 0.38)

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.13, 0.11, 0.92)
	sb.border_color = Color(0.36, 0.30, 0.24, 0.85)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	p.add_theme_stylebox_override("panel", sb)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	p.add_child(h)

	var res_lbl := Label.new()
	res_lbl.text = result_txt
	res_lbl.custom_minimum_size = Vector2(48, 0)
	res_lbl.add_theme_font_size_override("font_size", 13)
	res_lbl.add_theme_color_override("font_color", badge_col)
	h.add_child(res_lbl)

	var p1_lbl: String = db.get_race_label(str(m.get("p1_race", "")))
	var p2_lbl: String = db.get_race_label(str(m.get("p2_race", "")))
	var matchup_lbl := Label.new()
	matchup_lbl.text = "%s vs %s" % [p1_lbl, p2_lbl]
	matchup_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	matchup_lbl.add_theme_font_size_override("font_size", 12)
	matchup_lbl.add_theme_color_override("font_color", Color(0.92, 0.88, 0.80))
	h.add_child(matchup_lbl)

	var diff_label := "로컬 2P"
	match diff_str:
		"easy":
			diff_label = "AI 하"
		"normal":
			diff_label = "AI 중"
		"hard":
			diff_label = "AI 상"
		"local_2p":
			diff_label = "로컬 2P"
		_:
			diff_label = diff_str

	var meta_lbl := Label.new()
	meta_lbl.text = "%s · %d턴" % [diff_label, int(m.get("turns", 0))]
	meta_lbl.add_theme_font_size_override("font_size", 11)
	meta_lbl.add_theme_color_override("font_color", Color(0.72, 0.68, 0.62))
	h.add_child(meta_lbl)

	return p


func _make_winrate_bar(fill_col: Color, h: int) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, h)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.10, 0.08, 0.07, 0.95)
	bg.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_col
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("fill", fill)
	return bar
