class_name TutorialSelectModal
extends ColorRect

## 온보딩 튜토리얼 / 전술 퍼즐 스테이지 선택 모달 (메인 로비에서 열람)

signal stage_selected(stage_idx: int)

var _stage_list_vbox: VBoxContainer
var _progress_lbl: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	color = Color(0.03, 0.02, 0.02, 0.78)
	z_index = 540
	visible = false
	_build_ui()


func _ts() -> GDScript:
	return load("res://scripts/core/TutorialStages.gd") as GDScript


func _ps() -> GDScript:
	return load("res://scripts/core/ProfileStore.gd") as GDScript


func open_modal() -> void:
	_refresh_list()
	visible = true


func _build_ui() -> void:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(600, 480)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.10, 0.08, 0.97)
	sb.border_color = Color(0.42, 0.78, 0.62, 0.95)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(22)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "튜토리얼 & 전술 퍼즐"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.62, 0.96, 0.78))
	vbox.add_child(title)

	_progress_lbl = Label.new()
	_progress_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_progress_lbl.add_theme_font_size_override("font_size", 13)
	_progress_lbl.add_theme_color_override("font_color", Color(0.84, 0.80, 0.72))
	vbox.add_child(_progress_lbl)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_stage_list_vbox = VBoxContainer.new()
	_stage_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_list_vbox.add_theme_constant_override("separation", 10)
	scroll.add_child(_stage_list_vbox)

	var close_btn := Button.new()
	close_btn.text = "닫기"
	close_btn.custom_minimum_size = Vector2(0, 40)
	close_btn.add_theme_font_size_override("font_size", 15)
	close_btn.pressed.connect(func() -> void: visible = false)
	vbox.add_child(close_btn)


func _refresh_list() -> void:
	for ch in _stage_list_vbox.get_children():
		ch.queue_free()

	var ts := _ts()
	var ps := _ps()
	var count: int = ts.get_stage_count()
	var cleared_cnt := 0

	for i in range(count):
		var st: Dictionary = ts.get_stage(i)
		var sid: String = str(st["id"])
		var cleared: bool = ps.is_tutorial_completed(sid)
		if cleared:
			cleared_cnt += 1

		var card := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.15, 0.19, 0.15, 0.95) if cleared else Color(0.17, 0.14, 0.11, 0.95)
		sb.border_color = Color(0.40, 0.88, 0.52, 0.9) if cleared else Color(0.54, 0.44, 0.28, 0.85)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(10)
		sb.set_content_margin_all(12)
		card.add_theme_stylebox_override("panel", sb)

		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		card.add_child(h)

		var info_v := VBoxContainer.new()
		info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_v.add_theme_constant_override("separation", 3)
		h.add_child(info_v)

		var hdr_lbl := Label.new()
		var badge := " [클리어]" if cleared else ""
		hdr_lbl.text = "%s  (%s)%s" % [str(st["title"]), str(st["subtitle"]), badge]
		hdr_lbl.add_theme_font_size_override("font_size", 15)
		hdr_lbl.add_theme_color_override("font_color", Color(0.56, 0.96, 0.64) if cleared else Color(0.98, 0.88, 0.56))
		info_v.add_child(hdr_lbl)

		var goal_lbl := Label.new()
		goal_lbl.text = str(st["goal"])
		goal_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		goal_lbl.add_theme_font_size_override("font_size", 12)
		goal_lbl.add_theme_color_override("font_color", Color(0.86, 0.84, 0.78))
		info_v.add_child(goal_lbl)

		var idx := i
		var play_btn := Button.new()
		play_btn.text = "다시 도전" if cleared else "도전"
		play_btn.custom_minimum_size = Vector2(90, 42)
		play_btn.add_theme_font_size_override("font_size", 14)
		play_btn.pressed.connect(func() -> void:
			visible = false
			stage_selected.emit(idx)
		)
		h.add_child(play_btn)

		_stage_list_vbox.add_child(card)

	_progress_lbl.text = "진행도: %d / %d 스테이지 클리어" % [cleared_cnt, count]
