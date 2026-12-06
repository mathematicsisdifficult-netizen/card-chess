class_name KeywordDemoView
extends Control

## 좌측 상단 확대창에서 카드의 행동규칙 / 마법 효과를
## 3x3 미니 보드 애니메이션으로 실시간 시연하는 위젯.

const DEMO_SIZE := Vector2(180, 128)
const GRID_N := 3
const CELL_SIZE := 32.0
const LOOP_DURATION := 2.4

var demo_mode: String = "" # warrior, archer, rider, mage, spirit, statue, fortress, tent, damage, heal, summon
var caption_text: String = ""
var _time: float = 0.0
var _caption_lbl: Label


func _init() -> void:
	custom_minimum_size = DEMO_SIZE
	size = DEMO_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	_caption_lbl = Label.new()
	_caption_lbl.anchor_left = 0.0
	_caption_lbl.anchor_right = 1.0
	_caption_lbl.anchor_top = 0.78
	_caption_lbl.anchor_bottom = 1.0
	_caption_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption_lbl.add_theme_font_size_override("font_size", 10)
	_caption_lbl.add_theme_color_override("font_color", Color(0.98, 0.90, 0.66))
	_caption_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_caption_lbl)


func set_card_demo(card: CardData) -> void:
	_time = 0.0
	if card == null:
		demo_mode = ""
		caption_text = ""
		if _caption_lbl != null:
			_caption_lbl.text = ""
		queue_redraw()
		return

	if card.category == CardData.Category.UNIT:
		demo_mode = card.behavior
		match demo_mode:
			"warrior": caption_text = "상하좌우 1칸 이동 / 공격"
			"archer": caption_text = "8방향 공격 (이동·공격 택1)"
			"rider": caption_text = "먼저 이동 → 황금오라 → 공격!"
			"mage": caption_text = "8방향 마법공격 (DEF 무시)"
			"spirit": caption_text = "8방향 1칸 이동 (공격 불가)"
			_: caption_text = ""
	elif card.category == CardData.Category.BUILDING:
		demo_mode = card.building_type
		match demo_mode:
			"statue": caption_text = "이동·공격 불가 / 높은 방어"
			"fortress": caption_text = "이동 불가 / 8방향 1칸 공격"
			"tent": caption_text = "8방향 1칸 이동 / 공격 불가"
			_: caption_text = ""
	else:
		if card.meta.get("magic_type", "") == "summon":
			demo_mode = "summon"
			caption_text = "빈 칸 소환 → 즉시 행동 가능"
		elif card.meta.get("spell_kind", "damage") == "heal":
			demo_mode = "heal"
			caption_text = "다친 아군만 회복 (풀피 X)"
		else:
			demo_mode = "damage"
			caption_text = "적 1장 효과피해 (DEF 무시)"

	if _caption_lbl != null:
		_caption_lbl.text = caption_text
	queue_redraw()


func _process(delta: float) -> void:
	if demo_mode == "":
		return
	_time = fmod(_time + delta, LOOP_DURATION)
	queue_redraw()


func _cell_rect(r: int, c: int) -> Rect2:
	var grid_w := CELL_SIZE * GRID_N
	var ox := (size.x - grid_w) * 0.5
	var oy := 4.0
	return Rect2(ox + c * CELL_SIZE, oy + r * CELL_SIZE, CELL_SIZE - 2.0, CELL_SIZE - 2.0)


func _cell_center(r: int, c: int) -> Vector2:
	var rect := _cell_rect(r, c)
	return rect.position + rect.size * 0.5


func _draw() -> void:
	if demo_mode == "":
		return

	var t := _time / LOOP_DURATION # 0.0 ~ 1.0

	# 1) 3x3 미니 보드 바닥
	for r in GRID_N:
		for c in GRID_N:
			var rect := _cell_rect(r, c)
			var col := Color(0.22, 0.19, 0.16) if (r + c) % 2 == 0 else Color(0.18, 0.15, 0.13)
			draw_rect(rect, col, true)
			draw_rect(rect, Color(0.42, 0.35, 0.26, 0.8), false, 1.0)

	# 2) 모드별 시연 렌더링
	match demo_mode:
		"warrior":
			_draw_highlight_cells([Vector2i(0, 1), Vector2i(2, 1), Vector2i(1, 0), Vector2i(1, 2)], Color(0.25, 0.92, 0.45, 0.30))
			var ally_pos := _cell_center(1, 1).lerp(_cell_center(1, 2), clampf((t - 0.15) * 3.0, 0.0, 1.0))
			var enemy_pos := _cell_center(0, 2)
			_draw_token(enemy_pos, Color(0.88, 0.26, 0.24), false)
			if t > 0.62:
				var strike := sin(clampf((t - 0.62) * 4.0, 0.0, 1.0) * PI)
				ally_pos = ally_pos.lerp(enemy_pos, strike * 0.55)
				if strike > 0.5:
					draw_circle(enemy_pos, 11.0, Color(1.0, 0.85, 0.35, 0.65))
			_draw_token(ally_pos, Color(0.28, 0.72, 1.0), false)

		"archer":
			var atk_used := t > 0.52
			if not atk_used:
				_draw_highlight_cells([Vector2i(0, 1), Vector2i(2, 1), Vector2i(1, 0), Vector2i(1, 2)], Color(0.25, 0.92, 0.45, 0.28))
			_draw_highlight_cells([Vector2i(0, 2)], Color(0.96, 0.28, 0.24, 0.42))
			var ally_pos := _cell_center(1, 1)
			var enemy_pos := _cell_center(0, 2)
			_draw_token(ally_pos, Color(0.28, 0.72, 1.0), false)
			_draw_token(enemy_pos, Color(0.88, 0.26, 0.24), false)
			if t > 0.35 and t < 0.75:
				var p := clampf((t - 0.35) / 0.35, 0.0, 1.0)
				var arrow_pos := ally_pos.lerp(enemy_pos, p)
				draw_line(ally_pos, arrow_pos, Color(1.0, 0.84, 0.36), 2.5)
				draw_circle(arrow_pos, 4.0, Color(1.0, 0.4, 0.25))

		"rider":
			# 기병: 이동 전 적에게 X -> 이동 -> 황금 오라 -> 공격!
			var enemy_pos := _cell_center(0, 2)
			var start_pos := _cell_center(1, 1)
			var moved_pos := _cell_center(1, 2)
			_draw_token(enemy_pos, Color(0.88, 0.26, 0.24), false)

			if t < 0.32:
				# 이동 전: 공격 불가 표시 + 이동 가능 칸 초록
				_draw_highlight_cells([Vector2i(1, 2)], Color(0.25, 0.92, 0.45, 0.45))
				_draw_token(start_pos, Color(0.28, 0.72, 1.0), false)
				_draw_cross(enemy_pos, Color(1.0, 0.35, 0.35))
			elif t < 0.62:
				# 이동 중 + 이동 완료 황금 오라 점등
				var p := clampf((t - 0.32) / 0.22, 0.0, 1.0)
				var cur := start_pos.lerp(moved_pos, p)
				if p >= 0.95:
					draw_circle(cur, 13.0, Color(1.0, 0.80, 0.20, 0.75))
					_draw_highlight_cells([Vector2i(0, 2)], Color(0.98, 0.28, 0.24, 0.48))
				_draw_token(cur, Color(0.28, 0.72, 1.0), false)
			else:
				# 황금 오라 상태에서 적 타격!
				var strike := sin(clampf((t - 0.62) / 0.30, 0.0, 1.0) * PI)
				var cur := moved_pos.lerp(enemy_pos, strike * 0.60)
				draw_circle(cur, 13.0, Color(1.0, 0.80, 0.20, 0.65))
				_draw_token(cur, Color(0.28, 0.72, 1.0), false)
				if strike > 0.55:
					draw_circle(enemy_pos, 11.0, Color(1.0, 0.85, 0.30, 0.75))

		"mage":
			_draw_highlight_cells([Vector2i(0, 0), Vector2i(0, 2), Vector2i(2, 0), Vector2i(2, 2)], Color(0.75, 0.42, 1.0, 0.28))
			var ally_pos := _cell_center(1, 1)
			var enemy_pos := _cell_center(0, 2)
			_draw_token(ally_pos, Color(0.28, 0.72, 1.0), false)
			_draw_token(enemy_pos, Color(0.88, 0.26, 0.24), false)
			# 파란 방패(DEF)
			draw_circle(enemy_pos + Vector2(8, -8), 5.0, Color(0.25, 0.62, 1.0))
			if t > 0.28 and t < 0.80:
				var p := clampf((t - 0.28) / 0.42, 0.0, 1.0)
				var bolt := ally_pos.lerp(enemy_pos, p)
				draw_circle(bolt, 5.0, Color(0.88, 0.42, 1.0))
				if p > 0.88:
					draw_circle(enemy_pos, 11.0, Color(0.88, 0.42, 1.0, 0.6))

		"spirit", "tent":
			var is_bldg := demo_mode == "tent"
			_draw_highlight_cells([
				Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2),
				Vector2i(1, 0), Vector2i(1, 2),
				Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2),
			], Color(0.25, 0.92, 0.45, 0.25))
			var p := clampf((t - 0.25) / 0.40, 0.0, 1.0)
			var cur := _cell_center(1, 1).lerp(_cell_center(0, 2), p)
			_draw_token(cur, Color(0.28, 0.72, 1.0), is_bldg)

		"statue":
			var pos := _cell_center(1, 1)
			_draw_token(pos, Color(0.28, 0.72, 1.0), true)
			var pulse := 10.0 + 3.0 * sin(t * TAU)
			draw_arc(pos, pulse, 0.0, TAU, 24, Color(0.32, 0.72, 1.0, 0.85), 2.5)

		"fortress":
			_draw_highlight_cells([
				Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2),
				Vector2i(1, 0), Vector2i(1, 2),
				Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2),
			], Color(0.95, 0.28, 0.24, 0.24))
			var pos := _cell_center(1, 1)
			var enemy_pos := _cell_center(0, 2)
			_draw_token(pos, Color(0.28, 0.72, 1.0), true)
			_draw_token(enemy_pos, Color(0.88, 0.26, 0.24), false)
			if t > 0.30 and t < 0.78:
				var p := clampf((t - 0.30) / 0.38, 0.0, 1.0)
				draw_circle(pos.lerp(enemy_pos, p), 4.5, Color(1.0, 0.58, 0.22))

		"damage":
			var enemy_pos := _cell_center(1, 1)
			_draw_token(enemy_pos, Color(0.88, 0.26, 0.24), false)
			draw_circle(enemy_pos + Vector2(8, -8), 5.0, Color(0.25, 0.62, 1.0))
			var drop_p := clampf(t / 0.55, 0.0, 1.0)
			var bolt := (enemy_pos + Vector2(0, -34)).lerp(enemy_pos, drop_p)
			if t < 0.65:
				draw_circle(bolt, 6.0, Color(0.92, 0.42, 1.0))
			if t >= 0.52:
				var ring := 6.0 + (t - 0.52) * 26.0
				draw_arc(enemy_pos, minf(ring, 14.0), 0.0, TAU, 20, Color(0.95, 0.45, 1.0, 0.8), 2.5)

		"heal":
			var hurt_pos := _cell_center(1, 0)
			var full_pos := _cell_center(1, 2)
			_draw_token(hurt_pos, Color(0.28, 0.72, 1.0), false)
			_draw_token(full_pos, Color(0.28, 0.72, 1.0), false)
			_draw_cross(full_pos, Color(0.92, 0.32, 0.32))
			var glow_r := 8.0 + 5.0 * sin(t * TAU)
			draw_circle(hurt_pos, glow_r, Color(0.28, 0.96, 0.50, 0.45))

		"summon":
			var target_pos := _cell_center(1, 1)
			if t < 0.45:
				var p := clampf(t / 0.40, 0.0, 1.0)
				var cur := (target_pos + Vector2(0, -28)).lerp(target_pos, p)
				var pts := PackedVector2Array([
					cur + Vector2(0, -10), cur + Vector2(8, 0),
					cur + Vector2(0, 10), cur + Vector2(-8, 0)
				])
				draw_colored_polygon(pts, Color(0.42, 0.72, 1.0))
			else:
				draw_circle(target_pos, 13.0, Color(0.28, 0.98, 0.48, 0.55))
				_draw_token(target_pos, Color(0.28, 0.72, 1.0), false)


func _draw_highlight_cells(cells: Array, col: Color) -> void:
	for p in cells:
		draw_rect(_cell_rect(p.x, p.y), col, true)


func _draw_token(center: Vector2, col: Color, is_building: bool) -> void:
	if is_building:
		var r := Rect2(center - Vector2(9, 9), Vector2(18, 18))
		draw_rect(r, col, true)
		draw_rect(r, Color(0.95, 0.86, 0.60), false, 1.5)
	else:
		draw_circle(center, 9.5, col)
		draw_arc(center, 9.5, 0.0, TAU, 20, Color(0.95, 0.86, 0.60), 1.5)


func _draw_cross(center: Vector2, col: Color) -> void:
	draw_line(center + Vector2(-6, -6), center + Vector2(6, 6), col, 2.5)
	draw_line(center + Vector2(6, -6), center + Vector2(-6, 6), col, 2.5)
