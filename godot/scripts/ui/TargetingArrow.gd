class_name TargetingArrow
extends Control

## 하스스톤풍 곡선 베지어 타겟팅 화살표.
## 기물 공격/이동 또는 마법 시전 시 시작점에서 마우스 커서까지 곡선 화살표를 그린다.

var is_active: bool = false
var start_pos: Vector2 = Vector2.ZERO
var end_pos: Vector2 = Vector2.ZERO
var arrow_color: Color = Color(0.95, 0.25, 0.25, 0.95)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 300


func begin(p_start_global: Vector2, p_color: Color = Color(0.95, 0.25, 0.25, 0.95)) -> void:
	is_active = true
	start_pos = p_start_global
	end_pos = p_start_global
	arrow_color = p_color
	visible = true
	queue_redraw()


func update_target(p_end_global: Vector2, p_color: Color) -> void:
	end_pos = p_end_global
	arrow_color = p_color
	queue_redraw()


func stop() -> void:
	is_active = false
	visible = false
	queue_redraw()


func _draw() -> void:
	if not is_active:
		return

	var p0 := start_pos - global_position
	var p2 := end_pos - global_position
	if p0.distance_to(p2) < 12.0:
		return

	# 위로 살짝 아치를 그리는 2차 베지어 제어점
	var mid := (p0 + p2) * 0.5
	var lift: float = minf(140.0, p0.distance_to(p2) * 0.35)
	var p1 := mid + Vector2(0, -lift)

	var segments := 22
	var pts: PackedVector2Array = []
	for i in range(segments + 1):
		var t := float(i) / float(segments)
		var q0 := p0.lerp(p1, t)
		var q1 := p1.lerp(p2, t)
		pts.append(q0.lerp(q1, t))

	# 발광 외곽선 + 코어 라인
	draw_polyline(pts, Color(arrow_color.r, arrow_color.g, arrow_color.b, 0.28), 16.0, true)
	draw_polyline(pts, arrow_color, 7.0, true)

	# 점선 느낌의 에너지 노드
	for i in range(2, segments, 3):
		draw_circle(pts[i], 5.5, Color(1, 1, 1, 0.75))

	# 화살촉 삼각형
	var dir := (pts[segments] - pts[segments - 1]).normalized()
	var perp := Vector2(-dir.y, dir.x)
	var tip := p2 + dir * 8.0
	var base := p2 - dir * 20.0
	var tri := PackedVector2Array([tip, base + perp * 15.0, base - perp * 15.0])
	draw_colored_polygon(tri, arrow_color)
	draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(1, 1, 1, 0.7), 2.0, true)
