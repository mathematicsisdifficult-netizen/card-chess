class_name BattleOverlayController
extends Node

## BattleScene에서 분리된 오버레이 / 모달 / 배너 전담 컨트롤러
## - 중앙 턴 배너, VS 인트로, 영웅 컷인, 묘지 열람, 결과 화면, 경고 팝업
## - 로컬 2인 대전(Hotseat) 턴 전환 가림막
## - 튜토리얼 / 전술 퍼즐 목표 HUD 및 클리어 모달

signal retry_requested
signal change_race_requested
signal lobby_requested
signal hotseat_confirmed
signal tutorial_next_requested
signal tutorial_retry_requested

var _host: Control

# 턴 배너
var _banner_panel: PanelContainer
var _banner_label: Label

# VS 인트로 / 영웅 컷인 / 묘지 / 결과 / 경고
var _vs_overlay: ColorRect
var _vs_p1_label: Label
var _vs_p2_label: Label
var _hero_cutin_overlay: ColorRect
var _hero_cutin_card: CardView
var _hero_cutin_title: Label
var _grave_modal: ColorRect
var _grave_p1_list: Label
var _grave_p2_list: Label
var _result_modal: ColorRect
var _result_title: Label
var _result_stats: Label
var _warn_modal: ColorRect
var _warn_label: Label

# 로컬 2인 대전 턴 전환 가림막
var _hotseat_overlay: ColorRect
var _hotseat_title: Label
var _hotseat_sub: Label

# 튜토리얼 목표 HUD & 클리어 모달
var _tut_hud: PanelContainer
var _tut_title_lbl: Label
var _tut_goal_lbl: Label
var _tut_hint_lbl: Label
var _tut_hint_btn: Button
var _tut_clear_modal: ColorRect
var _tut_clear_title: Label
var _tut_clear_desc: Label
var _tut_next_btn: Button


func setup(host: Control) -> void:
	_host = host
	_build_turn_banner()
	_build_stage7_overlays()
	_build_hotseat_overlay()
	_build_tutorial_overlays()


func is_blocking_input() -> bool:
	if _warn_modal != null and _warn_modal.visible:
		return true
	if _hotseat_overlay != null and _hotseat_overlay.visible:
		return true
	if _tut_clear_modal != null and _tut_clear_modal.visible:
		return true
	return false


func hide_match_modals() -> void:
	if _result_modal != null:
		_result_modal.visible = false
	if _grave_modal != null:
		_grave_modal.visible = false
	if _hotseat_overlay != null:
		_hotseat_overlay.visible = false
	if _tut_clear_modal != null:
		_tut_clear_modal.visible = false


func show_banner(text: String, hold_sec: float) -> void:
	if _banner_panel == null:
		return
	_banner_label.text = text
	_banner_panel.visible = true
	_banner_panel.modulate.a = 0.0
	_banner_panel.scale = Vector2(0.88, 0.88)
	_banner_panel.pivot_offset = _banner_panel.size * 0.5

	var tw := _host.create_tween()
	tw.set_parallel(true)
	tw.tween_property(_banner_panel, "modulate:a", 1.0, 0.16)
	tw.tween_property(_banner_panel, "scale", Vector2.ONE, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tw.finished

	await _host.get_tree().create_timer(hold_sec).timeout

	var tw_out := _host.create_tween()
	tw_out.tween_property(_banner_panel, "modulate:a", 0.0, 0.18)
	await tw_out.finished
	_banner_panel.visible = false


func show_warning(msg: String) -> void:
	if msg == "" or _warn_modal == null:
		return
	_warn_label.text = msg
	_warn_modal.visible = true


func show_vs_intro(p1_label: String, p2_label: String, dur_scale: float = 1.0) -> void:
	_vs_p1_label.text = p1_label
	_vs_p2_label.text = p2_label
	_vs_overlay.visible = true
	_vs_overlay.modulate.a = 0.0
	var tw := _host.create_tween()
	tw.tween_property(_vs_overlay, "modulate:a", 1.0, 0.18 / dur_scale)
	await tw.finished
	await _host.get_tree().create_timer(0.75 / dur_scale).timeout
	var tw_out := _host.create_tween()
	tw_out.tween_property(_vs_overlay, "modulate:a", 0.0, 0.22 / dur_scale)
	await tw_out.finished
	_vs_overlay.visible = false


func show_hero_cutin(hero_card: CardData, dur_scale: float = 1.0) -> void:
	_hero_cutin_title.text = "영웅 강림 — %s!" % hero_card.name
	_hero_cutin_card.setup(hero_card, false, true)
	_hero_cutin_overlay.visible = true
	_hero_cutin_overlay.modulate.a = 0.0
	var tw := _host.create_tween()
	tw.tween_property(_hero_cutin_overlay, "modulate:a", 1.0, 0.18 / dur_scale)
	await tw.finished
	await _host.get_tree().create_timer(1.05 / dur_scale).timeout
	var tw_out := _host.create_tween()
	tw_out.tween_property(_hero_cutin_overlay, "modulate:a", 0.0, 0.22 / dur_scale)
	await tw_out.finished
	_hero_cutin_overlay.visible = false


func open_graveyard_modal(engine: GameEngine, active_player: int = 1) -> void:
	var p1_hdr := "[P1 묘지 (%d장)]" % engine.graveyard[1].size()
	var p2_hdr := "[P2 묘지 (%d장)]" % engine.graveyard[2].size()
	if active_player == 1:
		p1_hdr = "[내 묘지 — P1 (%d장)]" % engine.graveyard[1].size()
	else:
		p2_hdr = "[내 묘지 — P2 (%d장)]" % engine.graveyard[2].size()

	var p1_lines: Array[String] = [p1_hdr]
	for c in engine.graveyard[1]:
		p1_lines.append("• %s (%s %d/%d/%d)" % [c.name, c.get_category_label(), c.innate_atk, c.innate_hp, c.innate_defense])
	var p2_lines: Array[String] = [p2_hdr]
	for c in engine.graveyard[2]:
		p2_lines.append("• %s (%s %d/%d/%d)" % [c.name, c.get_category_label(), c.innate_atk, c.innate_hp, c.innate_defense])
	_grave_p1_list.text = "\n".join(p1_lines)
	_grave_p2_list.text = "\n".join(p2_lines)
	_grave_modal.visible = true


func show_result_modal(w: int, reason: String, engine: GameEngine, is_local_2p: bool = false) -> void:
	if is_local_2p:
		_result_title.text = "무승부!" if w == -1 else ("플레이어 1 승리!" if w == 1 else "플레이어 2 승리!")
	else:
		_result_title.text = "무승부!" if w == -1 else ("승리!" if w == 1 else "패배...")
	var reason_txt := "과반 점령 달성"
	match reason:
		"deck_exhausted": reason_txt = "양쪽 덱 소진 — 점령 칸 비교"
		"surrender": reason_txt = "항복"
	var scores := engine.get_capture_scores()
	_result_stats.text = "종료 사유: %s\n총 진행 턴: %d턴\n최종 점령: P1 %d칸  vs  P2 %d칸" % [
		reason_txt, engine.turn_number, scores[1], scores[2]
	]
	_result_modal.visible = true


func show_hotseat_curtain(player_num: int, race_label: String, turn_num: int) -> void:
	_hotseat_title.text = "플레이어 %d (%s) 차례 — 턴 %d" % [player_num, race_label, turn_num]
	_hotseat_sub.text = "상대방이 화면을 보지 않도록 주의하세요.\n준비되면 아래 버튼을 눌러 손패를 확인하고 턴을 진행하세요."
	_hotseat_overlay.visible = true


func show_tutorial_hud(stage: Dictionary) -> void:
	_tut_title_lbl.text = "%s  (%s)" % [str(stage.get("title", "")), str(stage.get("subtitle", ""))]
	_tut_goal_lbl.text = "목표: %s" % str(stage.get("goal", ""))
	_tut_hint_lbl.text = "힌트: %s" % str(stage.get("hint", ""))
	_tut_hint_lbl.visible = false
	_tut_hint_btn.text = "힌트 보기"
	_tut_hud.visible = true


func hide_tutorial_hud() -> void:
	if _tut_hud != null:
		_tut_hud.visible = false


func show_tutorial_clear(stage: Dictionary, has_next: bool) -> void:
	_tut_clear_title.text = "스테이지 클리어!"
	_tut_clear_desc.text = "%s\n목표를 완벽하게 달성했습니다!" % str(stage.get("title", ""))
	_tut_next_btn.visible = has_next
	_tut_clear_modal.visible = true


func _build_turn_banner() -> void:
	_banner_panel = PanelContainer.new()
	_banner_panel.anchor_left = 0.25
	_banner_panel.anchor_right = 0.75
	_banner_panel.anchor_top = 0.40
	_banner_panel.anchor_bottom = 0.54
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.z_index = 450
	_banner_panel.visible = false

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.08, 0.05, 0.94)
	sb.border_color = Color(0.95, 0.78, 0.34)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(12)
	_banner_panel.add_theme_stylebox_override("panel", sb)
	_host.add_child(_banner_panel)

	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 32)
	_banner_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.52))
	_banner_panel.add_child(_banner_label)


func _build_stage7_overlays() -> void:
	# 1) VS 매치 인트로 오버레이
	_vs_overlay = ColorRect.new()
	_vs_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vs_overlay.color = Color(0.04, 0.03, 0.03, 0.78)
	_vs_overlay.z_index = 480
	_vs_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vs_overlay.visible = false
	_host.add_child(_vs_overlay)

	var vs_center := CenterContainer.new()
	vs_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vs_overlay.add_child(vs_center)

	var vs_row := HBoxContainer.new()
	vs_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vs_row.add_theme_constant_override("separation", 32)
	vs_center.add_child(vs_row)

	_vs_p1_label = Label.new()
	_vs_p1_label.add_theme_font_size_override("font_size", 32)
	_vs_p1_label.add_theme_color_override("font_color", Color(0.52, 0.84, 1.0))
	vs_row.add_child(_vs_p1_label)

	var vs_mid := Label.new()
	vs_mid.text = "VS"
	vs_mid.add_theme_font_size_override("font_size", 46)
	vs_mid.add_theme_color_override("font_color", Color(1.0, 0.84, 0.34))
	vs_row.add_child(vs_mid)

	_vs_p2_label = Label.new()
	_vs_p2_label.add_theme_font_size_override("font_size", 32)
	_vs_p2_label.add_theme_color_override("font_color", Color(1.0, 0.54, 0.46))
	vs_row.add_child(_vs_p2_label)

	# 2) 영웅 프로모션 풀스크린 컷인
	_hero_cutin_overlay = ColorRect.new()
	_hero_cutin_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hero_cutin_overlay.color = Color(0.05, 0.03, 0.02, 0.80)
	_hero_cutin_overlay.z_index = 490
	_hero_cutin_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero_cutin_overlay.visible = false
	_host.add_child(_hero_cutin_overlay)

	var hc_center := CenterContainer.new()
	hc_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hero_cutin_overlay.add_child(hc_center)

	var hc_vbox := VBoxContainer.new()
	hc_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hc_vbox.add_theme_constant_override("separation", 16)
	hc_center.add_child(hc_vbox)

	_hero_cutin_title = Label.new()
	_hero_cutin_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hero_cutin_title.add_theme_font_size_override("font_size", 34)
	_hero_cutin_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
	hc_vbox.add_child(_hero_cutin_title)

	var hc_card_wrap := CenterContainer.new()
	hc_card_wrap.custom_minimum_size = Vector2(200, 270)
	hc_vbox.add_child(hc_card_wrap)

	_hero_cutin_card = CardView.new()
	_hero_cutin_card.scale = Vector2(1.3, 1.3)
	hc_card_wrap.add_child(_hero_cutin_card)

	# 3) 묘지 열람 모달
	_grave_modal = ColorRect.new()
	_grave_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_grave_modal.color = Color(0.03, 0.02, 0.02, 0.72)
	_grave_modal.z_index = 510
	_grave_modal.visible = false
	_host.add_child(_grave_modal)

	var g_center := CenterContainer.new()
	g_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_grave_modal.add_child(g_center)

	var g_box := PanelContainer.new()
	g_box.custom_minimum_size = Vector2(560, 380)
	var g_sb := StyleBoxFlat.new()
	g_sb.bg_color = Color(0.14, 0.11, 0.09)
	g_sb.border_color = Color(0.82, 0.66, 0.34)
	g_sb.set_border_width_all(3)
	g_sb.set_corner_radius_all(14)
	g_sb.set_content_margin_all(18)
	g_box.add_theme_stylebox_override("panel", g_sb)
	g_center.add_child(g_box)

	var g_vbox := VBoxContainer.new()
	g_vbox.add_theme_constant_override("separation", 10)
	g_box.add_child(g_vbox)

	var g_title := Label.new()
	g_title.text = "묘지 열람 (재건설 대상 건물 확인 가능)"
	g_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	g_title.add_theme_font_size_override("font_size", 18)
	g_title.add_theme_color_override("font_color", Color(0.98, 0.86, 0.52))
	g_vbox.add_child(g_title)

	var g_cols := HBoxContainer.new()
	g_cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	g_cols.add_theme_constant_override("separation", 16)
	g_vbox.add_child(g_cols)

	var s1 := ScrollContainer.new()
	s1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s1.size_flags_vertical = Control.SIZE_EXPAND_FILL
	g_cols.add_child(s1)
	_grave_p1_list = Label.new()
	_grave_p1_list.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_grave_p1_list.add_theme_font_size_override("font_size", 12)
	_grave_p1_list.add_theme_color_override("font_color", Color(0.76, 0.90, 1.0))
	s1.add_child(_grave_p1_list)

	var s2 := ScrollContainer.new()
	s2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	g_cols.add_child(s2)
	_grave_p2_list = Label.new()
	_grave_p2_list.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_grave_p2_list.add_theme_font_size_override("font_size", 12)
	_grave_p2_list.add_theme_color_override("font_color", Color(1.0, 0.78, 0.74))
	s2.add_child(_grave_p2_list)

	var g_close := Button.new()
	g_close.text = "닫기"
	g_close.custom_minimum_size = Vector2(0, 38)
	g_close.pressed.connect(func() -> void: _grave_modal.visible = false)
	g_vbox.add_child(g_close)

	# 4) 승리 / 패배 / 무승부 결과 화면 모달
	_result_modal = ColorRect.new()
	_result_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_modal.color = Color(0.03, 0.02, 0.02, 0.76)
	_result_modal.z_index = 520
	_result_modal.visible = false
	_host.add_child(_result_modal)

	var r_center := CenterContainer.new()
	r_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_modal.add_child(r_center)

	var r_box := PanelContainer.new()
	r_box.custom_minimum_size = Vector2(440, 270)
	r_box.add_theme_stylebox_override("panel", g_sb)
	r_center.add_child(r_box)

	var r_vbox := VBoxContainer.new()
	r_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	r_vbox.add_theme_constant_override("separation", 14)
	r_box.add_child(r_vbox)

	_result_title = Label.new()
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title.add_theme_font_size_override("font_size", 32)
	_result_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.44))
	r_vbox.add_child(_result_title)

	_result_stats = Label.new()
	_result_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_stats.add_theme_font_size_override("font_size", 14)
	_result_stats.add_theme_color_override("font_color", Color(0.92, 0.88, 0.80))
	r_vbox.add_child(_result_stats)

	var r_btns := HBoxContainer.new()
	r_btns.add_theme_constant_override("separation", 10)
	r_vbox.add_child(r_btns)

	var r_retry := Button.new()
	r_retry.text = "바로 재대전"
	r_retry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_retry.custom_minimum_size = Vector2(0, 44)
	r_retry.pressed.connect(func() -> void:
		_result_modal.visible = false
		retry_requested.emit()
	)
	r_btns.add_child(r_retry)

	var r_race := Button.new()
	r_race.text = "종족 변경"
	r_race.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_race.custom_minimum_size = Vector2(0, 44)
	r_race.pressed.connect(func() -> void:
		_result_modal.visible = false
		change_race_requested.emit()
	)
	r_btns.add_child(r_race)

	var r_lobby := Button.new()
	r_lobby.text = "로비로"
	r_lobby.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_lobby.custom_minimum_size = Vector2(0, 44)
	r_lobby.pressed.connect(func() -> void:
		_result_modal.visible = false
		lobby_requested.emit()
	)
	r_btns.add_child(r_lobby)

	# 5) 규칙 위반 / 발동 불가 경고 팝업
	_warn_modal = ColorRect.new()
	_warn_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_warn_modal.color = Color(0.04, 0.02, 0.02, 0.62)
	_warn_modal.z_index = 550
	_warn_modal.visible = false
	_warn_modal.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			_warn_modal.visible = false
	)
	_host.add_child(_warn_modal)

	var w_center := CenterContainer.new()
	w_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	w_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_warn_modal.add_child(w_center)

	var w_box := PanelContainer.new()
	w_box.custom_minimum_size = Vector2(480, 150)
	var w_sb := StyleBoxFlat.new()
	w_sb.bg_color = Color(0.22, 0.09, 0.08, 0.97)
	w_sb.border_color = Color(1.0, 0.44, 0.28)
	w_sb.set_border_width_all(3)
	w_sb.set_corner_radius_all(14)
	w_sb.set_content_margin_all(20)
	w_box.add_theme_stylebox_override("panel", w_sb)
	w_center.add_child(w_box)

	var w_vbox := VBoxContainer.new()
	w_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	w_vbox.add_theme_constant_override("separation", 12)
	w_box.add_child(w_vbox)

	_warn_label = Label.new()
	_warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warn_label.add_theme_font_size_override("font_size", 18)
	_warn_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.72))
	w_vbox.add_child(_warn_label)

	var w_ok := Button.new()
	w_ok.text = "확인"
	w_ok.custom_minimum_size = Vector2(120, 34)
	w_ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	w_ok.pressed.connect(func() -> void: _warn_modal.visible = false)
	w_vbox.add_child(w_ok)


func _build_hotseat_overlay() -> void:
	_hotseat_overlay = ColorRect.new()
	_hotseat_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hotseat_overlay.color = Color(0.05, 0.04, 0.03, 0.94)
	_hotseat_overlay.z_index = 530
	_hotseat_overlay.visible = false
	_host.add_child(_hotseat_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hotseat_overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 220)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.14, 0.11, 0.08, 0.98)
	sb.border_color = Color(0.92, 0.74, 0.34)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)

	_hotseat_title = Label.new()
	_hotseat_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hotseat_title.add_theme_font_size_override("font_size", 24)
	_hotseat_title.add_theme_color_override("font_color", Color(0.98, 0.86, 0.44))
	v.add_child(_hotseat_title)

	_hotseat_sub = Label.new()
	_hotseat_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hotseat_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hotseat_sub.add_theme_font_size_override("font_size", 14)
	_hotseat_sub.add_theme_color_override("font_color", Color(0.88, 0.84, 0.76))
	v.add_child(_hotseat_sub)

	var btn := Button.new()
	btn.text = "턴 시작 (손패 확인)"
	btn.custom_minimum_size = Vector2(220, 46)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 16)
	btn.pressed.connect(func() -> void:
		_hotseat_overlay.visible = false
		hotseat_confirmed.emit()
	)
	v.add_child(btn)


func _build_tutorial_overlays() -> void:
	# 상단 목표 HUD 배너
	_tut_hud = PanelContainer.new()
	_tut_hud.anchor_left = 0.24
	_tut_hud.anchor_right = 0.76
	_tut_hud.anchor_top = 0.01
	_tut_hud.anchor_bottom = 0.01
	_tut_hud.offset_bottom = 96
	_tut_hud.z_index = 420
	_tut_hud.visible = false

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.16, 0.13, 0.94)
	sb.border_color = Color(0.42, 0.86, 0.62, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(10)
	_tut_hud.add_theme_stylebox_override("panel", sb)
	_host.add_child(_tut_hud)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	_tut_hud.add_child(h)

	var text_v := VBoxContainer.new()
	text_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_v.add_theme_constant_override("separation", 3)
	h.add_child(text_v)

	_tut_title_lbl = Label.new()
	_tut_title_lbl.add_theme_font_size_override("font_size", 14)
	_tut_title_lbl.add_theme_color_override("font_color", Color(0.62, 0.98, 0.76))
	text_v.add_child(_tut_title_lbl)

	_tut_goal_lbl = Label.new()
	_tut_goal_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tut_goal_lbl.add_theme_font_size_override("font_size", 13)
	_tut_goal_lbl.add_theme_color_override("font_color", Color(0.96, 0.96, 0.90))
	text_v.add_child(_tut_goal_lbl)

	_tut_hint_lbl = Label.new()
	_tut_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tut_hint_lbl.visible = false
	_tut_hint_lbl.add_theme_font_size_override("font_size", 12)
	_tut_hint_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.48))
	text_v.add_child(_tut_hint_lbl)

	var btn_v := VBoxContainer.new()
	btn_v.add_theme_constant_override("separation", 4)
	h.add_child(btn_v)

	_tut_hint_btn = Button.new()
	_tut_hint_btn.text = "힌트 보기"
	_tut_hint_btn.custom_minimum_size = Vector2(88, 30)
	_tut_hint_btn.pressed.connect(func() -> void:
		_tut_hint_lbl.visible = not _tut_hint_lbl.visible
		_tut_hint_btn.text = "힌트 숨기기" if _tut_hint_lbl.visible else "힌트 보기"
	)
	btn_v.add_child(_tut_hint_btn)

	var retry_btn := Button.new()
	retry_btn.text = "초기화"
	retry_btn.custom_minimum_size = Vector2(88, 30)
	retry_btn.pressed.connect(func() -> void: tutorial_retry_requested.emit())
	btn_v.add_child(retry_btn)

	# 튜토리얼 클리어 모달
	_tut_clear_modal = ColorRect.new()
	_tut_clear_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tut_clear_modal.color = Color(0.03, 0.04, 0.03, 0.78)
	_tut_clear_modal.z_index = 535
	_tut_clear_modal.visible = false
	_host.add_child(_tut_clear_modal)

	var c_center := CenterContainer.new()
	c_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tut_clear_modal.add_child(c_center)

	var c_box := PanelContainer.new()
	c_box.custom_minimum_size = Vector2(440, 230)
	var c_sb := StyleBoxFlat.new()
	c_sb.bg_color = Color(0.11, 0.16, 0.13, 0.98)
	c_sb.border_color = Color(0.44, 0.92, 0.62)
	c_sb.set_border_width_all(3)
	c_sb.set_corner_radius_all(14)
	c_sb.set_content_margin_all(22)
	c_box.add_theme_stylebox_override("panel", c_sb)
	c_center.add_child(c_box)

	var c_v := VBoxContainer.new()
	c_v.alignment = BoxContainer.ALIGNMENT_CENTER
	c_v.add_theme_constant_override("separation", 14)
	c_box.add_child(c_v)

	_tut_clear_title = Label.new()
	_tut_clear_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tut_clear_title.add_theme_font_size_override("font_size", 28)
	_tut_clear_title.add_theme_color_override("font_color", Color(0.56, 0.98, 0.68))
	c_v.add_child(_tut_clear_title)

	_tut_clear_desc = Label.new()
	_tut_clear_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tut_clear_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tut_clear_desc.add_theme_font_size_override("font_size", 14)
	_tut_clear_desc.add_theme_color_override("font_color", Color(0.92, 0.94, 0.88))
	c_v.add_child(_tut_clear_desc)

	var c_btns := HBoxContainer.new()
	c_btns.add_theme_constant_override("separation", 10)
	c_v.add_child(c_btns)

	_tut_next_btn = Button.new()
	_tut_next_btn.text = "다음 스테이지"
	_tut_next_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tut_next_btn.custom_minimum_size = Vector2(0, 42)
	_tut_next_btn.pressed.connect(func() -> void:
		_tut_clear_modal.visible = false
		tutorial_next_requested.emit()
	)
	c_btns.add_child(_tut_next_btn)

	var c_retry := Button.new()
	c_retry.text = "다시 하기"
	c_retry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c_retry.custom_minimum_size = Vector2(0, 42)
	c_retry.pressed.connect(func() -> void:
		_tut_clear_modal.visible = false
		tutorial_retry_requested.emit()
	)
	c_btns.add_child(c_retry)

	var c_lobby := Button.new()
	c_lobby.text = "로비로"
	c_lobby.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c_lobby.custom_minimum_size = Vector2(0, 42)
	c_lobby.pressed.connect(func() -> void:
		_tut_clear_modal.visible = false
		lobby_requested.emit()
	)
	c_btns.add_child(c_lobby)
