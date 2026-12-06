class_name BoardTile
extends Panel

## 4x4 전장 보드의 개별 타일.
## 진영 점령 색상, 이동/소환/공격 하이라이트, 타일 위 기물 위치를 제공한다.

enum Highlight { NONE, PLAY_OR_MOVE, ATTACK }

var grid_pos: Vector2i = Vector2i.ZERO
var owner_id: int = 0
var highlight: Highlight = Highlight.NONE

var _coord_label: Label
var _highlight_overlay: Panel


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

	_apply_style()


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
		return

	_highlight_overlay.visible = true
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(8)
	sb.set_border_width_all(3)
	if h == Highlight.PLAY_OR_MOVE:
		sb.bg_color = Color(0.18, 0.88, 0.42, 0.22)
		sb.border_color = Color(0.28, 0.96, 0.50, 0.95)
	else:
		sb.bg_color = Color(0.95, 0.22, 0.22, 0.26)
		sb.border_color = Color(1.0, 0.34, 0.30, 0.98)
	_highlight_overlay.add_theme_stylebox_override("panel", sb)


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
