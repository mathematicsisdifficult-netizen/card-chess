class_name BattlefieldThemeLayer
extends Control

## 전장 테이블 2분할 종족 테마 & 구석 프롭 데코 레이어
## - 상단 절반 (적 진영 / 아군 기준 3~4행): P2 종족 테마 & 구석 프롭
## - 하단 절반 (아군 진영 / 아군 기준 1~2행): P1 종족 테마 & 구석 프롭
##   * 도살자 오크: 붉은 화로 톤 + 푸줏간 도마 + 고기 식칼
##   * 트리로드 엘프: 숲빛 톤 + 구석 나무들 + 연하늘색 샘(물결 애니메이션)
##   * 조종사 드워프: 대장간 황금 톤 + 회전하는 톱니바퀴 + 망치

var p1_race: String = "slaughter_orc"
var p2_race: String = "treelord_elf"
var _time: float = 0.0
var _tex_cache := {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for pair in [["cleaver", "res://assets/vfx/butcher_cleaver.png"], ["gear", "res://assets/vfx/dwarf_gear.png"], ["hammer", "res://assets/vfx/dwarf_hammer.png"]]:
		var key: String = pair[0]
		var path: String = pair[1]
		if ResourceLoader.exists(path):
			var res := load(path)
			if res is Texture2D:
				_tex_cache[key] = res
				continue
		var abs_path := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null:
				_tex_cache[key] = ImageTexture.create_from_image(img)


func set_races(ally_race: String, enemy_race: String) -> void:
	p1_race = ally_race
	p2_race = enemy_race
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 10.0 or h <= 10.0:
		return

	var mid_y := h * 0.50

	# 1) 상단(적 진영: 3~4행) & 하단(아군 진영: 1~2행) 종족별 전장 틴트
	draw_rect(Rect2(0.0, 0.0, w, mid_y), _race_floor_tint(p2_race), true)
	draw_rect(Rect2(0.0, mid_y, w, h - mid_y), _race_floor_tint(p1_race), true)

	# 중앙 전선 경계선 (은은한 황금/종족 경계)
	draw_line(Vector2(0.0, mid_y), Vector2(w, mid_y), Color(0.92, 0.78, 0.42, 0.34), 2.5)
	draw_line(Vector2(0.0, mid_y - 3.0), Vector2(w, mid_y - 3.0), _race_accent(p2_race, 0.25), 2.0)
	draw_line(Vector2(0.0, mid_y + 3.0), Vector2(w, mid_y + 3.0), _race_accent(p1_race, 0.25), 2.0)

	# 2) 상단 구석 (적 종족 프롭: 좌상단 & 우상단 보드 바깥 구석)
	_draw_race_props(p2_race, Vector2(w * 0.16, h * 0.22), Vector2(w * 0.84, h * 0.22), true)

	# 3) 하단 구석 (아군 종족 프롭: 좌하단 & 우하단 보드 바깥 구석)
	_draw_race_props(p1_race, Vector2(w * 0.16, h * 0.74), Vector2(w * 0.84, h * 0.74), false)


func _race_floor_tint(race_id: String) -> Color:
	match race_id:
		"slaughter_orc":
			return Color(0.38, 0.06, 0.06, 0.30)
		"treelord_elf":
			return Color(0.06, 0.28, 0.14, 0.28)
		"pilot_dwarf":
			return Color(0.32, 0.22, 0.06, 0.28)
		_:
			return Color(0.14, 0.12, 0.10, 0.22)


func _race_accent(race_id: String, alpha: float) -> Color:
	match race_id:
		"slaughter_orc":
			return Color(0.92, 0.22, 0.18, alpha)
		"treelord_elf":
			return Color(0.28, 0.88, 0.48, alpha)
		"pilot_dwarf":
			return Color(0.94, 0.72, 0.24, alpha)
		_:
			return Color(0.76, 0.66, 0.44, alpha)


func _draw_race_props(race_id: String, left_pos: Vector2, right_pos: Vector2, is_top: bool) -> void:
	match race_id:
		"slaughter_orc":
			_draw_orc_butcher_corner(left_pos, is_top)
			_draw_orc_embers(right_pos)
		"treelord_elf":
			_draw_elf_trees_corner(left_pos)
			_draw_elf_spring_corner(right_pos)
		"pilot_dwarf":
			_draw_dwarf_gears_corner(left_pos)
			_draw_dwarf_hammer_corner(right_pos)


func _draw_orc_butcher_corner(pos: Vector2, is_top: bool) -> void:
	# 푸줏간 나무 도마 + 구석에 꽂힌 고기 식칼
	var board_rect := Rect2(pos + Vector2(-58, -32), Vector2(116, 64))
	draw_rect(board_rect, Color(0.28, 0.16, 0.11, 0.86), true)
	draw_rect(board_rect, Color(0.56, 0.14, 0.12, 0.90), false, 2.5)
	# 도마 위 붉은 자국
	draw_circle(pos + Vector2(-14, 6), 14.0, Color(0.58, 0.05, 0.06, 0.62))
	draw_circle(pos + Vector2(6, 12), 9.0, Color(0.64, 0.07, 0.08, 0.56))

	# 고기 자르는 식칼 (카드 일러스트 수준 스프라이트 우선 렌더링)
	var rot := 0.32 if is_top else -0.32
	if _tex_cache.has("cleaver"):
		var tex: Texture2D = _tex_cache["cleaver"]
		var draw_w := 124.0
		var draw_h := draw_w * (float(tex.get_height()) / maxf(1.0, float(tex.get_width())))
		draw_set_transform(pos + Vector2(8, -6), rot, Vector2.ONE)
		draw_texture_rect(tex, Rect2(-draw_w * 0.5, -draw_h * 0.5, draw_w, draw_h), false, Color(0.95, 0.92, 0.90, 0.96))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	var xf := Transform2D(rot, pos + Vector2(12, -8))
	var blade := PackedVector2Array([
		xf * Vector2(-34, -18),
		xf * Vector2(24, -18),
		xf * Vector2(27, 15),
		xf * Vector2(-34, 14),
	])
	draw_colored_polygon(blade, Color(0.72, 0.74, 0.78, 0.92))
	var edge := PackedVector2Array([
		xf * Vector2(-34, 8),
		xf * Vector2(26, 9),
		xf * Vector2(27, 15),
		xf * Vector2(-34, 14),
	])
	draw_colored_polygon(edge, Color(0.84, 0.12, 0.14, 0.92))
	draw_circle(xf * Vector2(-23, -8), 3.8, Color(0.14, 0.08, 0.06, 0.95))
	var handle := PackedVector2Array([
		xf * Vector2(24, -11),
		xf * Vector2(54, -9),
		xf * Vector2(54, 2),
		xf * Vector2(24, 0),
	])
	draw_colored_polygon(handle, Color(0.38, 0.22, 0.12, 0.95))


func _draw_orc_embers(pos: Vector2) -> void:
	# 붉은 화로 빛 + 일렁이는 불티
	var pulse := 0.55 + 0.18 * sin(_time * 3.2)
	draw_circle(pos, 46.0, Color(0.82, 0.12, 0.10, 0.18 * pulse))
	draw_circle(pos, 26.0, Color(0.95, 0.22, 0.12, 0.26 * pulse))
	for i in 5:
		var ang := _time * 0.7 + float(i) * 1.25
		var ep := pos + Vector2(cos(ang) * 28.0, sin(ang * 1.3) * 18.0 - fmod(_time * 18.0 + float(i) * 11.0, 26.0))
		draw_circle(ep, 2.8, Color(1.0, 0.38, 0.22, 0.75))


func _draw_elf_trees_corner(pos: Vector2) -> void:
	# 구석 나무 군락 (3그루)
	var tree_offsets := [Vector2(-32, 8), Vector2(4, -10), Vector2(36, 12)]
	var scales := [0.85, 1.12, 0.90]
	for i in tree_offsets.size():
		var tp: Vector2 = pos + tree_offsets[i]
		var sc: float = scales[i]
		# 줄기
		draw_rect(Rect2(tp + Vector2(-5.0 * sc, 6.0 * sc), Vector2(10.0 * sc, 24.0 * sc)), Color(0.34, 0.22, 0.14, 0.90), true)
		# 잎사귀 캐노피 (3겹)
		var sway := sin(_time * 1.6 + float(i)) * 2.0
		draw_circle(tp + Vector2(sway, 0.0), 22.0 * sc, Color(0.12, 0.44, 0.22, 0.88))
		draw_circle(tp + Vector2(-10.0 * sc + sway, 4.0 * sc), 16.0 * sc, Color(0.16, 0.56, 0.28, 0.88))
		draw_circle(tp + Vector2(10.0 * sc + sway, -4.0 * sc), 15.0 * sc, Color(0.24, 0.68, 0.34, 0.88))


func _draw_elf_spring_corner(pos: Vector2) -> void:
	# 연하늘색 샘 (타원형 물웅덩이 + 은은한 물결)
	var scale_y := 0.64
	# 돌 테두리
	draw_set_transform(pos, 0.0, Vector2(1.0, scale_y))
	draw_circle(Vector2.ZERO, 48.0, Color(0.32, 0.44, 0.40, 0.75))
	draw_circle(Vector2.ZERO, 42.0, Color(0.46, 0.84, 0.96, 0.84))
	draw_circle(Vector2(-6, -4), 28.0, Color(0.66, 0.92, 1.0, 0.78))
	# 물결 링 2개
	var r1 := 10.0 + fmod(_time * 16.0, 28.0)
	var a1 := (1.0 - (r1 - 10.0) / 28.0) * 0.75
	draw_arc(Vector2.ZERO, r1, 0.0, TAU, 24, Color(0.90, 0.98, 1.0, a1), 2.0)
	var r2 := 10.0 + fmod(_time * 16.0 + 14.0, 28.0)
	var a2 := (1.0 - (r2 - 10.0) / 28.0) * 0.75
	draw_arc(Vector2.ZERO, r2, 0.0, TAU, 24, Color(0.90, 0.98, 1.0, a2), 1.8)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_dwarf_gears_corner(pos: Vector2) -> void:
	# 맞물려 회전하는 황금/강철 톱니바퀴 2개
	_draw_prop_gear(pos + Vector2(-16, 4), 28.0, _time * 0.65, Color(0.76, 0.56, 0.22, 0.88))
	_draw_prop_gear(pos + Vector2(26, -16), 20.0, -_time * 0.92, Color(0.56, 0.60, 0.66, 0.88))


func _draw_dwarf_hammer_corner(pos: Vector2) -> void:
	# 대장간 드워프 망치 (카드 일러스트 수준 스프라이트 우선 렌더링)
	if _tex_cache.has("hammer"):
		var tex: Texture2D = _tex_cache["hammer"]
		var draw_h := 112.0
		var draw_w := draw_h * (float(tex.get_width()) / maxf(1.0, float(tex.get_height())))
		draw_set_transform(pos, 0.45, Vector2.ONE)
		draw_texture_rect(tex, Rect2(-draw_w * 0.5, -draw_h * 0.5, draw_w, draw_h), false, Color(0.96, 0.94, 0.90, 0.96))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		_draw_prop_gear(pos + Vector2(-34, 24), 14.0, _time * 0.9, Color(0.84, 0.64, 0.26, 0.86))
		return
	var xf := Transform2D(-0.42, pos)
	# 망치 자루
	draw_colored_polygon(PackedVector2Array([
		xf * Vector2(-42, -6), xf * Vector2(22, -6), xf * Vector2(22, 6), xf * Vector2(-42, 6)
	]), Color(0.42, 0.26, 0.14, 0.92))
	# 망치 머리
	draw_colored_polygon(PackedVector2Array([
		xf * Vector2(12, -26), xf * Vector2(46, -26), xf * Vector2(46, 26), xf * Vector2(12, 26)
	]), Color(0.40, 0.44, 0.50, 0.94))
	draw_polyline(PackedVector2Array([
		xf * Vector2(12, -26), xf * Vector2(46, -26), xf * Vector2(46, 26), xf * Vector2(12, 26), xf * Vector2(12, -26)
	]), Color(0.90, 0.70, 0.26, 0.90), 2.5)
	_draw_prop_gear(pos + Vector2(-28, 22), 13.0, _time * 0.9, Color(0.84, 0.64, 0.26, 0.82))


func _draw_prop_gear(center: Vector2, radius: float, rot: float, fill: Color) -> void:
	if _tex_cache.has("gear"):
		var tex: Texture2D = _tex_cache["gear"]
		var d := radius * 2.4
		draw_set_transform(center, rot, Vector2.ONE)
		draw_texture_rect(tex, Rect2(-d * 0.5, -d * 0.5, d, d), false, Color(1.0, 1.0, 1.0, fill.a))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	var teeth := 9
	for i in teeth:
		var ang := rot + float(i) * TAU / float(teeth)
		var p1 := center + Vector2(cos(ang), sin(ang)) * (radius * 0.76)
		var p2 := center + Vector2(cos(ang), sin(ang)) * (radius * 1.18)
		draw_line(p1, p2, fill, maxf(3.0, radius * 0.28))
	draw_circle(center, radius * 0.84, fill)
	draw_arc(center, radius * 0.84, 0.0, TAU, 20, fill.darkened(0.45), 2.0)
	draw_circle(center, radius * 0.34, Color(0.10, 0.08, 0.06, fill.a))
