class_name TurnHistoryBar
extends VBoxContainer

## 하스스톤풍 좌측 턴 히스토리 바 + 턴 구분선 배틀 로그 패널
## - 좌측 아이콘 바: 턴 경계마다 구분선 표시, 아이콘 호버 시 상세 툴팁
## - 상단 [📜] 버튼: 턴별로 선을 그어 구분한 전체 배틀 로그 패널 토글
##   (로그 ... ---- 1턴 끝 ---- / 2턴 시작 / 로그 ... ---- 2턴 끝 ----)

const MAX_BAR_ITEMS := 10

var _bar_entries: Array[Dictionary] = [] # {"kind": "entry"|"divider", ...}
var _log_entries: Array[Dictionary] = [] # 시간순 전체 로그 ({"kind": "turn_start"|"turn_end"|"entry", ...})
var _current_turn: int = 0
var _turn_closed: bool = true

var _icon_list: VBoxContainer
var _toggle_btn: Button
var _tooltip_panel: PanelContainer
var _tooltip_label: Label

var _log_panel: PanelContainer
var _log_vbox: VBoxContainer
var _log_scroll: ScrollContainer


func _ready() -> void:
	add_theme_constant_override("separation", 5)
	mouse_filter = Control.MOUSE_FILTER_PASS

	# 상단 전체 배틀 로그 토글 버튼
	_toggle_btn = Button.new()
	_toggle_btn.text = "📜"
	_toggle_btn.tooltip_text = "배틀 로그 펼치기 / 접기"
	_toggle_btn.custom_minimum_size = Vector2(40, 34)
	_toggle_btn.add_theme_font_size_override("font_size", 16)
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.24, 0.18, 0.12, 0.96)
	tsb.border_color = Color(0.92, 0.74, 0.34, 0.95)
	tsb.set_border_width_all(2)
	tsb.set_corner_radius_all(8)
	_toggle_btn.add_theme_stylebox_override("normal", tsb)
	var tsb_h := tsb.duplicate()
	tsb_h.bg_color = Color(0.34, 0.26, 0.16, 0.98)
	_toggle_btn.add_theme_stylebox_override("hover", tsb_h)
	_toggle_btn.pressed.connect(_on_toggle_log_panel)
	add_child(_toggle_btn)

	_icon_list = VBoxContainer.new()
	_icon_list.add_theme_constant_override("separation", 4)
	add_child(_icon_list)

	# 아이콘 호버 툴팁
	_tooltip_panel = PanelContainer.new()
	_tooltip_panel.visible = false
	_tooltip_panel.z_index = 460
	_tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.10, 0.08, 0.96)
	sb.border_color = Color(0.88, 0.70, 0.32, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(8)
	_tooltip_panel.add_theme_stylebox_override("panel", sb)

	_tooltip_label = Label.new()
	_tooltip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tooltip_label.custom_minimum_size = Vector2(215, 0)
	_tooltip_label.add_theme_font_size_override("font_size", 12)
	_tooltip_label.add_theme_color_override("font_color", Color(0.96, 0.92, 0.82))
	_tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip_panel.add_child(_tooltip_label)

	# 턴별 구분선이 포함된 전체 배틀 로그 패널
	_log_panel = PanelContainer.new()
	_log_panel.visible = false
	_log_panel.z_index = 450
	_log_panel.custom_minimum_size = Vector2(290, 460)
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = Color(0.11, 0.09, 0.07, 0.95)
	lsb.border_color = Color(0.82, 0.66, 0.32, 0.94)
	lsb.set_border_width_all(2)
	lsb.set_corner_radius_all(10)
	lsb.set_content_margin_all(10)
	_log_panel.add_theme_stylebox_override("panel", lsb)

	var panel_root := VBoxContainer.new()
	panel_root.add_theme_constant_override("separation", 6)
	_log_panel.add_child(panel_root)

	var hdr_row := HBoxContainer.new()
	panel_root.add_child(hdr_row)

	var hdr_lbl := Label.new()
	hdr_lbl.text = "📜 배틀 로그"
	hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_lbl.add_theme_font_size_override("font_size", 14)
	hdr_lbl.add_theme_color_override("font_color", Color(0.98, 0.84, 0.44))
	hdr_row.add_child(hdr_lbl)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.custom_minimum_size = Vector2(26, 24)
	close_btn.pressed.connect(func() -> void: _log_panel.visible = false)
	hdr_row.add_child(close_btn)

	var sep := HSeparator.new()
	panel_root.add_child(sep)

	_log_scroll = ScrollContainer.new()
	_log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel_root.add_child(_log_scroll)

	_log_vbox = VBoxContainer.new()
	_log_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_vbox.add_theme_constant_override("separation", 4)
	_log_scroll.add_child(_log_vbox)


func attach_tooltip_to(parent_layer: Control) -> void:
	for node in [_tooltip_panel, _log_panel]:
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		parent_layer.add_child(node)


func clear_history() -> void:
	_bar_entries.clear()
	_log_entries.clear()
	_current_turn = 0
	_turn_closed = true
	_tooltip_panel.visible = false
	for ch in _icon_list.get_children():
		ch.queue_free()
	for ch in _log_vbox.get_children():
		ch.queue_free()


## 새 턴 시작 시: 이전 턴이 열려 있었으면 "---- N턴 끝 ----" 선을 긋고 "M턴 시작" 기록
func start_turn(turn_num: int, player: int) -> void:
	if _current_turn > 0 and not _turn_closed:
		end_current_turn()

	_current_turn = turn_num
	_turn_closed = false
	var side_str := "내 턴" if player == 1 else "상대 턴"
	_log_entries.append({
		"kind": "turn_start",
		"turn": turn_num,
		"text": "%d턴 시작 (%s)" % [turn_num, side_str],
		"color": Color(0.56, 0.88, 1.0) if player == 1 else Color(1.0, 0.62, 0.54),
	})
	_bar_entries.push_front({
		"kind": "divider",
		"label": "%d턴" % turn_num,
		"color": Color(0.56, 0.88, 1.0) if player == 1 else Color(1.0, 0.62, 0.54),
	})
	_trim_bar()
	_rebuild_bar()
	_rebuild_log_panel()


## 현재 턴 종료 시: "---- N턴 끝 ----" 구분선 추가
func end_current_turn() -> void:
	if _current_turn <= 0 or _turn_closed:
		return
	_turn_closed = true
	_log_entries.append({
		"kind": "turn_end",
		"turn": _current_turn,
		"text": "---- %d턴 끝 ----" % _current_turn,
	})
	_rebuild_log_panel()


func push_entry(icon_text: String, summary: String, border_color: Color) -> void:
	_log_entries.append({
		"kind": "entry",
		"icon": icon_text,
		"text": summary,
		"color": border_color,
	})
	_bar_entries.push_front({
		"kind": "entry",
		"icon": icon_text,
		"summary": "[%d턴] %s" % [_current_turn, summary] if _current_turn > 0 else summary,
		"color": border_color,
	})
	_trim_bar()
	_rebuild_bar()
	_rebuild_log_panel()


func _trim_bar() -> void:
	if _bar_entries.size() > MAX_BAR_ITEMS:
		_bar_entries.resize(MAX_BAR_ITEMS)


func _on_toggle_log_panel() -> void:
	_log_panel.visible = not _log_panel.visible
	if _log_panel.visible:
		_log_panel.global_position = _toggle_btn.global_position + Vector2(48, 0)
		_scroll_log_to_bottom()


func _rebuild_bar() -> void:
	for ch in _icon_list.get_children():
		ch.queue_free()

	for entry in _bar_entries:
		if str(entry["kind"]) == "divider":
			# 좌측 아이콘 바 내 턴 구분선
			var div_box := VBoxContainer.new()
			div_box.add_theme_constant_override("separation", 1)
			var line := ColorRect.new()
			line.custom_minimum_size = Vector2(38, 2)
			line.color = entry["color"]
			div_box.add_child(line)
			var lbl := Label.new()
			lbl.text = str(entry["label"])
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lbl.add_theme_font_size_override("font_size", 9)
			lbl.add_theme_color_override("font_color", entry["color"])
			div_box.add_child(lbl)
			_icon_list.add_child(div_box)
			continue

		var btn := Button.new()
		btn.text = str(entry["icon"])
		btn.custom_minimum_size = Vector2(40, 38)
		btn.add_theme_font_size_override("font_size", 15)
		btn.add_theme_color_override("font_color", Color(1.0, 0.96, 0.88))

		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.16, 0.13, 0.11, 0.92)
		sb.border_color = entry["color"]
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(8)
		btn.add_theme_stylebox_override("normal", sb)
		var sb_h := sb.duplicate()
		sb_h.bg_color = Color(0.24, 0.20, 0.16, 0.98)
		btn.add_theme_stylebox_override("hover", sb_h)

		var detail_str: String = str(entry["summary"])
		btn.mouse_entered.connect(func() -> void:
			_tooltip_label.text = detail_str
			_tooltip_panel.visible = true
			_tooltip_panel.global_position = btn.global_position + Vector2(48, -4)
		)
		btn.mouse_exited.connect(func() -> void:
			_tooltip_panel.visible = false
		)
		_icon_list.add_child(btn)


func _rebuild_log_panel() -> void:
	for ch in _log_vbox.get_children():
		ch.queue_free()

	for item in _log_entries:
		var kind: String = str(item["kind"])
		if kind == "turn_start":
			var lbl := Label.new()
			lbl.text = str(item["text"])
			lbl.add_theme_font_size_override("font_size", 12)
			lbl.add_theme_color_override("font_color", item["color"])
			_log_vbox.add_child(lbl)
		elif kind == "turn_end":
			var end_box := VBoxContainer.new()
			end_box.add_theme_constant_override("separation", 2)
			var line_top := ColorRect.new()
			line_top.custom_minimum_size = Vector2(0, 1)
			line_top.color = Color(0.72, 0.58, 0.30, 0.65)
			end_box.add_child(line_top)
			var lbl := Label.new()
			lbl.text = str(item["text"])
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lbl.add_theme_font_size_override("font_size", 11)
			lbl.add_theme_color_override("font_color", Color(0.86, 0.72, 0.42))
			end_box.add_child(lbl)
			var line_bot := ColorRect.new()
			line_bot.custom_minimum_size = Vector2(0, 1)
			line_bot.color = Color(0.72, 0.58, 0.30, 0.45)
			end_box.add_child(line_bot)
			_log_vbox.add_child(end_box)
		else:
			var row := Label.new()
			row.text = "%s  %s" % [str(item["icon"]), str(item["text"])]
			row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			row.add_theme_font_size_override("font_size", 12)
			row.add_theme_color_override("font_color", Color(0.94, 0.90, 0.82))
			_log_vbox.add_child(row)

	if _log_panel.visible:
		_scroll_log_to_bottom()


func _scroll_log_to_bottom() -> void:
	await get_tree().process_frame
	if is_instance_valid(_log_scroll):
		_log_scroll.scroll_vertical = int(_log_scroll.get_v_scroll_bar().max_value)
