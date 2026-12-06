class_name BoardTile
extends Panel

## 4x4 전장 보드의 개별 타일.
## 진영 점령 색상, 이동/소환/공격 하이라이트, 타일 위 기물 위치를 제공한다.

enum Highlight { NONE, PLAY_OR_MOVE, ATTACK }

signal tile_pressed(grid_pos: Vector2i)
signal tile_hovered(grid_pos: Vector2i, is_hovering: bool)

var grid_pos: Vector2i = Vector2i.ZERO
var owner_id: int = 0
var highlight: Highlight = Highlight.NONE

var _coord_label: Label
var _highlight_overlay: Panel
var _range_draw: Control
var _show_attack_range: bool = false
var _range_is_preview_only: bool = false


func _init() -> void:
	custom_minimum_size = Vector2(114, 108)
	mouse_filter = Control.MOUSE_FILTER_PASS


func setup(r: int, c: int) -> void:
	grid_pos = Vector2i(r, c)
	if is_inside_tree():
		_coord_label.text = "%d,%d" % [r + 1, c + 1]
		_apply_style()


func _ready() -> void:
	_coord_label = Label.new()
	_coord_label.position = Vector2(6, 4)
	_coord_label.add_theme_font_size_override("font_size", 10)
	_coord_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.24))
	_coord_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_coord_label.text = "%d,%d" % [grid_pos.x + 1, grid_pos.y + 1]
	add_child(_coord_label)

	_highlight_overlay = Panel.new()
	_highlight_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_highlight_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_highlight_overlay.visible = false
	add_child(_highlight_overlay)

	_range_draw = Control.new()
	_range_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_range_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_range_draw.draw.connect(_draw_attack_range)
	add_child(_range_draw)

	_apply_style()
	mouse_entered.connect(func() -> void: tile_hovered.emit(grid_pos, true))
	mouse_exited.connect(func() -> void: tile_hovered.emit(grid_pos, false))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		tile_pressed.emit(grid_pos)


func set_owner_visual(p_owner: int) -> void:
	if owner_id == p_owner:
		return
	owner_id = p_owner
	_apply_style()


func set_highlight(h: Highlight) -> void:
	highlight = h
	if _highlight_overlay == null:
		return
	if h == Highlight.NONE:
		_highlight_overlay.visible = false
		if _range_draw != null:
			_range_draw.queue_redraw()
		return

	_highlight_overlay.visible = true
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(8)
	sb.set_border_width_all(3)
	if h == Highlight.PLAY_OR_MOVE:
		sb.bg_color = Color(0.18, 0.88, 0.42, 0.22)
		sb.border_color = Color(0.28, 0.96, 0.50, 0.95)
	else:
		sb.bg_color = Color(0.95, 0.22, 0.22, 0.30)
		sb.border_color = Color(1.0, 0.34, 0.30, 0.98)
	_highlight_overlay.add_theme_stylebox_override("panel", sb)
	if _range_draw != null:
		_range_draw.queue_redraw()


func set_attack_range_preview(show: bool, is_preview_only: bool = false) -> void:
	_show_attack_range = show
	_range_is_preview_only = is_preview_only
	if _range_draw != null:
		_range_draw.queue_redraw()


func _draw_attack_range() -> void:
	if not _show_attack_range or highlight == Highlight.ATTACK:
		return
	var w := _range_draw.size.x
	var h := _range_draw.size.y
	var col := Color(1.0, 0.66, 0.24, 0.72) if _range_is_preview_only else Color(1.0, 0.36, 0.30, 0.88)
	var m := 6.0
	var cl := 16.0 # 코너 조준선 길이

	# 이동과 겹치지 않는 순수 사거리 빈 칸에는 얇은 테두리 + 중앙 소형 십자 조준점 추가
	if highlight == Highlight.NONE:
		var fill := Color(col.r, col.g, col.b, 0.10 if _range_is_preview_only else 0.14)
		_range_draw.draw_rect(Rect2(m, m, w - m * 2.0, h - m * 2.0), fill, true)
		_range_draw.draw_rect(Rect2(m, m, w - m * 2.0, h - m * 2.0), Color(col.r, col.g, col.b, 0.55), false, 1.5)
		var c := Vector2(w * 0.5, h * 0.5)
		_range_draw.draw_line(c + Vector2(-7, 0), c + Vector2(7, 0), col, 2.0)
		_range_draw.draw_line(c + Vector2(0, -7), c + Vector2(0, 7), col, 2.0)

	# 4개 모서리 조준선 (초록 이동 칸과 겹쳐도 선명하게 구분!)
	var lw := 3.0
	_range_draw.draw_line(Vector2(m, m), Vector2(m + cl, m), col, lw)
	_range_draw.draw_line(Vector2(m, m), Vector2(m, m + cl), col, lw)
	_range_draw.draw_line(Vector2(w - m, m), Vector2(w - m - cl, m), col, lw)
	_range_draw.draw_line(Vector2(w - m, m), Vector2(w - m, m + cl), col, lw)
	_range_draw.draw_line(Vector2(m, h - m), Vector2(m + cl, h - m), col, lw)
	_range_draw.draw_line(Vector2(m, h - m), Vector2(m, h - m - cl), col, lw)
	_range_draw.draw_line(Vector2(w - m, h - m), Vector2(w - m - cl, h - m), col, lw)
	_range_draw.draw_line(Vector2(w - m, h - m), Vector2(w - m, h - m - cl), col, lw)


func _apply_style() -> void:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(8)
	sb.set_border_width_all(2)
	var checker := (grid_pos.x + grid_pos.y) % 2 == 0

	match owner_id:
		1:
			sb.bg_color = Color(0.14, 0.24, 0.34) if checker else Color(0.12, 0.21, 0.30)
			sb.border_color = Color(0.32, 0.66, 0.95, 0.85)
		2:
			sb.bg_color = Color(0.32, 0.16, 0.17) if checker else Color(0.28, 0.14, 0.15)
			sb.border_color = Color(0.92, 0.38, 0.32, 0.85)
		_:
			sb.bg_color = Color(0.22, 0.19, 0.16) if checker else Color(0.19, 0.16, 0.13)
			sb.border_color = Color(0.40, 0.34, 0.26, 0.65)
	add_theme_stylebox_override("panel", sb)


func get_center_global() -> Vector2:
	return global_position + size * 0.5
