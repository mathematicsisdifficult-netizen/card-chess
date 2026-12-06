class_name VfxManager
extends Control

## 5단계: 프레임 드랍 없는 커스텀 2D VFX 엔진.
## 소환 충격파, 근접/마법 타격 파티클, 방패 흡수 파편, 치유 상승 입자,
## 파괴 폭발, 마법 발사체(await 지원), 보드 화면 흔들림(Screen Shake)을 제공한다.

const VFX_SPRITES := {
	"cleaver": "res://assets/vfx/butcher_cleaver.png",
	"fangs": "res://assets/vfx/beast_fangs.png",
	"gear": "res://assets/vfx/dwarf_gear.png",
	"hammer": "res://assets/vfx/dwarf_hammer.png",
	"hook": "res://assets/vfx/rusty_hook.png",
}

var _tex_cache := {}
var _particles: Array[Dictionary] = []
var _rings: Array[Dictionary] = []
var _projectiles: Array[Dictionary] = []
var _cleavers: Array[Dictionary] = []
var _bites: Array[Dictionary] = []
var _hooks: Array[Dictionary] = []
var _splatters: Array[Dictionary] = []
var _hammers: Array[Dictionary] = []
var _vortexes: Array[Dictionary] = []
var _debris: Array[Dictionary] = []
var _flashes: Array[Dictionary] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 360
	_preload_vfx_textures()


func _preload_vfx_textures() -> void:
	for key in VFX_SPRITES.keys():
		var path: String = VFX_SPRITES[key]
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


func _process(delta: float) -> void:
	var dirty := false

	for i in range(_particles.size() - 1, -1, -1):
		var p: Dictionary = _particles[i]
		p["age"] = float(p["age"]) + delta
		if float(p["age"]) >= float(p["life"]):
			_particles.remove_at(i)
		else:
			var vel: Vector2 = p["vel"]
			vel.y += float(p["gravity"]) * delta
			p["vel"] = vel
			p["pos"] = p["pos"] + vel * delta
		dirty = true

	for i in range(_rings.size() - 1, -1, -1):
		var r: Dictionary = _rings[i]
		r["age"] = float(r["age"]) + delta
		if float(r["age"]) >= float(r["life"]):
			_rings.remove_at(i)
		dirty = true

	for i in range(_projectiles.size() - 1, -1, -1):
		var pr: Dictionary = _projectiles[i]
		pr["age"] = float(pr["age"]) + delta
		if float(pr["age"]) >= float(pr["life"]):
			_projectiles.remove_at(i)
		dirty = true

	for arr in [_cleavers, _bites, _hooks, _splatters, _hammers, _vortexes, _flashes]:
		for i in range(arr.size() - 1, -1, -1):
			var it: Dictionary = arr[i]
			it["age"] = float(it["age"]) + delta
			if float(it["age"]) >= float(it["life"]):
				arr.remove_at(i)
			dirty = true

	for i in range(_debris.size() - 1, -1, -1):
		var db: Dictionary = _debris[i]
		db["age"] = float(db["age"]) + delta
		if float(db["age"]) >= float(db["life"]):
			_debris.remove_at(i)
		else:
			var vel: Vector2 = db["vel"]
			vel.y += float(db["gravity"]) * delta
			db["vel"] = vel
			db["pos"] = db["pos"] + vel * delta
			db["rot"] = float(db["rot"]) + float(db["rot_spd"]) * delta
		dirty = true

	if dirty:
		queue_redraw()


func _draw() -> void:
	var origin := global_position

	# 충격파 링
	for r in _rings:
		var t: float = clampf(float(r["age"]) / float(r["life"]), 0.0, 1.0)
		var rad: float = lerpf(float(r["r0"]), float(r["r1"]), 1.0 - pow(1.0 - t, 2.0))
		var col: Color = r["color"]
		col.a *= (1.0 - t)
		draw_arc(r["pos"] - origin, rad, 0.0, TAU, 28, col, lerpf(float(r["width"]), 1.0, t))

	# 파티클
	for p in _particles:
		var t: float = clampf(float(p["age"]) / float(p["life"]), 0.0, 1.0)
		var col: Color = p["color"]
		col.a *= (1.0 - t)
		var sz: float = lerpf(float(p["size"]), 1.0, t)
		draw_circle(p["pos"] - origin, sz, col)

	# 마법 발사체
	for pr in _projectiles:
		var t: float = clampf(float(pr["age"]) / float(pr["life"]), 0.0, 1.0)
		var p0: Vector2 = pr["from"] - origin
		var p2: Vector2 = pr["to"] - origin
		var mid := (p0 + p2) * 0.5 + Vector2(0, -45.0)
		var cur := p0.lerp(mid, t).lerp(mid.lerp(p2, t), t)
		var col: Color = pr["color"]
		# 꼬리 잔상
		for k in range(1, 5):
			var kt := maxf(0.0, t - k * 0.05)
			var tail := p0.lerp(mid, kt).lerp(mid.lerp(p2, kt), kt)
			draw_circle(tail, 8.0 - k * 1.4, Color(col.r, col.g, col.b, 0.55 - k * 0.1))
		draw_circle(cur, 11.0, Color(col.r, col.g, col.b, 0.45))
		draw_circle(cur, 6.5, Color(1.0, 0.96, 1.0, 0.95))

	# 붉은 물감 잔상 (갈고리 처형)
	for sp in _splatters:
		var t: float = clampf(float(sp["age"]) / float(sp["life"]), 0.0, 1.0)
		var alpha: float = (1.0 - pow(t, 1.6)) * 0.88
		var center: Vector2 = sp["pos"] - origin
		for blob in sp["blobs"]:
			var bpos: Vector2 = center + blob["off"]
			var brad: float = float(blob["rad"]) * (1.0 + t * 0.12)
			draw_circle(bpos, brad, Color(0.76, 0.06, 0.08, alpha))
		draw_circle(center, 18.0, Color(0.54, 0.02, 0.04, alpha * 0.85))

	# 톱니바퀴 & 나사 파편 (드워프 망치 파괴)
	for db in _debris:
		var t: float = clampf(float(db["age"]) / float(db["life"]), 0.0, 1.0)
		var alpha: float = 1.0 - pow(t, 2.0)
		var pos: Vector2 = db["pos"] - origin
		var rot: float = float(db["rot"])
		var sz: float = float(db["size"])
		if str(db["kind"]) == "gear":
			_draw_gear(pos, sz, rot, Color(0.84, 0.68, 0.34, alpha), Color(0.32, 0.24, 0.14, alpha))
		else:
			_draw_bolt(pos, sz, rot, Color(0.76, 0.80, 0.86, alpha))

	# 푸줏간 고기 식칼 (도살 / 해체)
	for cl in _cleavers:
		_draw_cleaver(cl, origin)

	# 맹수의 붉은 이빨 물어뜯기 (해체 / 흡혈)
	for bt in _bites:
		_draw_fang_bite(bt, origin)

	# 녹슨 갈고리 + 사슬 (갈고리 처형)
	for hk in _hooks:
		_draw_rusty_hook(hk, origin)

	# 드워프 거대 망치 (건물 파괴)
	for hm in _hammers:
		_draw_giant_hammer(hm, origin)

	# 엘프 나무 성장: 거꾸로 뒤집힌 연한 녹색 나선 회오리 (토네이도)
	for vx in _vortexes:
		_draw_growth_vortex(vx, origin)

	# 고피해/처치 전체 화면 플래시 (1-A 묵직한 연출)
	for fl in _flashes:
		var t: float = clampf(float(fl["age"]) / float(fl["life"]), 0.0, 1.0)
		var col: Color = fl["color"]
		col.a = float(fl["alpha"]) * (1.0 - t)
		draw_rect(Rect2(Vector2.ZERO, size), col, true)


func _spawn_burst(pos: Vector2, count: int, col: Color, speed_min: float, speed_max: float, life: float, size_px: float, gravity: float = 160.0) -> void:
	for _i in count:
		var ang := randf() * TAU
		var spd := randf_range(speed_min, speed_max)
		_particles.append({
			"pos": pos,
			"vel": Vector2(cos(ang), sin(ang)) * spd,
			"color": col.lightened(randf_range(-0.1, 0.2)),
			"age": 0.0,
			"life": life * randf_range(0.7, 1.15),
			"size": size_px * randf_range(0.7, 1.3),
			"gravity": gravity,
		})
	queue_redraw()


func _spawn_ring(pos: Vector2, r0: float, r1: float, col: Color, life: float, width: float = 5.0) -> void:
	_rings.append({
		"pos": pos,
		"r0": r0,
		"r1": r1,
		"color": col,
		"age": 0.0,
		"life": life,
		"width": width,
	})
	queue_redraw()


func spawn_summon_ring(global_pos: Vector2, accent: Color = Color(0.98, 0.84, 0.44)) -> void:
	_spawn_ring(global_pos, 16.0, 62.0, accent, 0.34, 5.5)
	_spawn_burst(global_pos, 14, accent, 55.0, 140.0, 0.38, 4.5, 90.0)


func spawn_hit_burst(global_pos: Vector2, is_magic: bool = false) -> void:
	if is_magic:
		_spawn_ring(global_pos, 10.0, 56.0, Color(0.86, 0.44, 1.0), 0.32, 5.0)
		_spawn_burst(global_pos, 18, Color(0.84, 0.46, 1.0), 70.0, 190.0, 0.40, 5.0, 40.0)
	else:
		_spawn_ring(global_pos, 10.0, 50.0, Color(1.0, 0.62, 0.24), 0.26, 6.0)
		_spawn_burst(global_pos, 16, Color(1.0, 0.42, 0.18), 90.0, 220.0, 0.34, 5.2, 220.0)


func spawn_shield_burst(global_pos: Vector2) -> void:
	_spawn_ring(global_pos, 14.0, 54.0, Color(0.38, 0.78, 1.0), 0.30, 5.5)
	_spawn_burst(global_pos, 14, Color(0.54, 0.86, 1.0), 65.0, 170.0, 0.36, 4.5, 180.0)


func spawn_heal_burst(global_pos: Vector2) -> void:
	_spawn_ring(global_pos, 12.0, 52.0, Color(0.32, 0.98, 0.54), 0.42, 4.5)
	for _i in 16:
		var ox := randf_range(-28.0, 28.0)
		var oy := randf_range(-10.0, 22.0)
		_particles.append({
			"pos": global_pos + Vector2(ox, oy),
			"vel": Vector2(randf_range(-18.0, 18.0), randf_range(-120.0, -55.0)),
			"color": Color(0.38, 1.0, 0.62),
			"age": 0.0,
			"life": randf_range(0.42, 0.65),
			"size": randf_range(3.5, 6.0),
			"gravity": -25.0,
		})
	queue_redraw()


func spawn_destroy_burst(global_pos: Vector2) -> void:
	_spawn_ring(global_pos, 12.0, 70.0, Color(1.0, 0.26, 0.20), 0.38, 6.5)
	_spawn_burst(global_pos, 26, Color(0.95, 0.30, 0.18), 80.0, 250.0, 0.50, 6.0, 240.0)
	_spawn_burst(global_pos, 12, Color(0.25, 0.20, 0.20), 40.0, 120.0, 0.55, 7.0, 120.0)


## 마법 발사체 연출 (await로 명중까지 대기 가능)
func play_projectile(from_global: Vector2, to_global: Vector2, color: Color, duration: float = 0.24) -> void:
	_projectiles.append({
		"from": from_global,
		"to": to_global,
		"color": color,
		"age": 0.0,
		"life": maxf(0.06, duration),
	})
	queue_redraw()
	await get_tree().create_timer(maxf(0.06, duration)).timeout


## 보드 화면 흔들림 (Screen Shake)
func shake_control(target: Control, strength: float = 8.0, duration: float = 0.20) -> void:
	if target == null or not is_instance_valid(target):
		return
	var orig := target.position
	var steps := 6
	var step_t := duration / float(steps)
	var tw := target.create_tween()
	for i in steps:
		var decay := 1.0 - (float(i) / float(steps))
		var offset := Vector2(randf_range(-strength, strength), randf_range(-strength, strength)) * decay
		tw.tween_property(target, "position", orig + offset, step_t)
	tw.tween_property(target, "position", orig, step_t)


# ============================================================
# 커스텀 2D 드로잉 헬퍼
# ============================================================

func _draw_gear(center: Vector2, radius: float, rot: float, fill: Color, rim: Color) -> void:
	if _tex_cache.has("gear"):
		var tex: Texture2D = _tex_cache["gear"]
		var d := radius * 2.4
		draw_set_transform(center, rot, Vector2.ONE)
		draw_texture_rect(tex, Rect2(-d * 0.5, -d * 0.5, d, d), false, Color(1.0, 1.0, 1.0, fill.a))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	var teeth := 8
	for i in teeth:
		var ang := rot + float(i) * TAU / float(teeth)
		var p1 := center + Vector2(cos(ang), sin(ang)) * (radius * 0.72)
		var p2 := center + Vector2(cos(ang), sin(ang)) * (radius * 1.18)
		draw_line(p1, p2, fill, maxf(2.0, radius * 0.34))
	draw_circle(center, radius * 0.82, fill)
	draw_arc(center, radius * 0.82, 0.0, TAU, 16, rim, 1.8)
	draw_circle(center, radius * 0.32, Color(0.10, 0.09, 0.08, fill.a))


func _draw_bolt(center: Vector2, sz: float, rot: float, col: Color) -> void:
	var dir := Vector2(cos(rot), sin(rot))
	var perp := Vector2(-dir.y, dir.x)
	# 나사 몸통 + 머리
	draw_line(center - dir * sz * 0.7, center + dir * sz * 0.7, col, maxf(2.0, sz * 0.32))
	draw_line(center - dir * sz * 0.7 - perp * sz * 0.55, center - dir * sz * 0.7 + perp * sz * 0.55, col.lightened(0.15), maxf(2.5, sz * 0.38))


func _draw_cleaver(cl: Dictionary, origin: Vector2) -> void:
	var t: float = clampf(float(cl["age"]) / float(cl["life"]), 0.0, 1.0)
	var base: Vector2 = cl["pos"] - origin
	var y_off := 0.0
	var rot := 0.0
	var alpha := 1.0
	if t < 0.28:
		# 빠르게 내려찍기
		var k := t / 0.28
		y_off = lerpf(-135.0, -6.0, pow(k, 2.2))
		rot = lerpf(-0.55, 0.08, k)
	elif t < 0.54:
		# 박힌 상태 유지 (임팩트 홀드)
		y_off = -6.0
		rot = 0.08
	else:
		# 칼을 들어올리며 사라짐
		var k := (t - 0.54) / 0.46
		y_off = lerpf(-6.0, -125.0, k)
		rot = lerpf(0.08, -0.35, k)
		alpha = 1.0 - k

	var pivot := base + Vector2(0, y_off)
	if _tex_cache.has("cleaver"):
		var tex: Texture2D = _tex_cache["cleaver"]
		var draw_w := 172.0
		var draw_h := draw_w * (float(tex.get_height()) / maxf(1.0, float(tex.get_width())))
		draw_set_transform(pivot, rot, Vector2.ONE)
		draw_texture_rect(tex, Rect2(-draw_w * 0.44, -draw_h * 0.55, draw_w, draw_h), false, Color(1.0, 1.0, 1.0, alpha))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	var xform := Transform2D(rot, pivot)
	# 사각형 묵직한 식칼 칼날
	var blade := PackedVector2Array([
		xform * Vector2(-46, -26),
		xform * Vector2(36, -26),
		xform * Vector2(40, 22),
		xform * Vector2(-46, 20),
	])
	draw_colored_polygon(blade, Color(0.76, 0.78, 0.82, alpha))
	# 칼날 하단 붉은 핏빛 날끝
	var edge := PackedVector2Array([
		xform * Vector2(-46, 12),
		xform * Vector2(39, 14),
		xform * Vector2(40, 22),
		xform * Vector2(-46, 20),
	])
	draw_colored_polygon(edge, Color(0.86, 0.14, 0.14, alpha * 0.92))
	# 칼날 구멍
	draw_circle(xform * Vector2(-32, -12), 5.0, Color(0.10, 0.08, 0.08, alpha))
	# 나무 손잡이
	var handle := PackedVector2Array([
		xform * Vector2(36, -16),
		xform * Vector2(76, -14),
		xform * Vector2(76, 2),
		xform * Vector2(36, 0),
	])
	draw_colored_polygon(handle, Color(0.36, 0.20, 0.12, alpha))


func _draw_fang_bite(bt: Dictionary, origin: Vector2) -> void:
	var t: float = clampf(float(bt["age"]) / float(bt["life"]), 0.0, 1.0)
	var center: Vector2 = bt["pos"] - origin
	if _tex_cache.has("fangs"):
		var tex: Texture2D = _tex_cache["fangs"]
		var sy := 1.0
		var sx := 1.0
		var alpha := 1.0
		if t < 0.32:
			# 크게 벌어졌다가 콱! 물어뜯기
			var k := t / 0.32
			sy = lerpf(1.38, 0.76, pow(k, 2.2))
			sx = lerpf(1.12, 1.04, k)
		elif t < 0.62:
			sy = 0.76
			sx = 1.04
		else:
			var k := (t - 0.62) / 0.38
			sy = lerpf(0.76, 0.96, k)
			alpha = 1.0 - k
		var draw_w := 124.0 * sx
		var draw_h := draw_w * (float(tex.get_height()) / maxf(1.0, float(tex.get_width()))) * (sy / sx)
		draw_texture_rect(tex, Rect2(center - Vector2(draw_w * 0.5, draw_h * 0.5), Vector2(draw_w, draw_h)), false, Color(1.0, 1.0, 1.0, alpha))
		return
	var gap := 0.0
	var alpha := 1.0
	if t < 0.35:
		gap = lerpf(42.0, 4.0, pow(t / 0.35, 2.0))
	elif t < 0.65:
		gap = 4.0
	else:
		var k := (t - 0.65) / 0.35
		gap = lerpf(4.0, 18.0, k)
		alpha = 1.0 - k

	var crimson := Color(0.96, 0.14, 0.18, alpha)
	var bright := Color(1.0, 0.62, 0.62, alpha)
	var offsets := [-34.0, -14.0, 14.0, 34.0]
	var lengths := [26.0, 18.0, 18.0, 26.0]
	for i in offsets.size():
		var ox: float = offsets[i]
		var fl: float = lengths[i]
		# 윗니 (아래로 찌름)
		var top_tri := PackedVector2Array([
			center + Vector2(ox - 8.0, -gap - fl),
			center + Vector2(ox + 8.0, -gap - fl),
			center + Vector2(ox, -gap + 4.0),
		])
		draw_colored_polygon(top_tri, crimson)
		draw_polyline(top_tri, bright, 1.5)
		# 아랫니 (위로 찌름)
		var bot_tri := PackedVector2Array([
			center + Vector2(ox - 8.0, gap + fl),
			center + Vector2(ox + 8.0, gap + fl),
			center + Vector2(ox, gap - 4.0),
		])
		draw_colored_polygon(bot_tri, crimson)
		draw_polyline(bot_tri, bright, 1.5)


func _draw_rusty_hook(hk: Dictionary, origin: Vector2) -> void:
	var t: float = clampf(float(hk["age"]) / float(hk["life"]), 0.0, 1.0)
	var p_from: Vector2 = hk["from"] - origin
	var p_to: Vector2 = hk["to"] - origin
	var tip: Vector2
	if t < 0.30:
		tip = p_from.lerp(p_to, t / 0.30)
	else:
		var k := (t - 0.30) / 0.70
		tip = p_to.lerp(p_from.lerp(p_to, 0.18), k)

	# 녹슨 쇠사슬 링크
	var rust_dark := Color(0.36, 0.22, 0.16, 0.95)
	var rust_light := Color(0.66, 0.38, 0.22, 0.95)
	draw_line(p_from, tip, rust_dark, 6.0)
	var dist := p_from.distance_to(tip)
	var links := maxi(3, int(dist / 16.0))
	for i in links:
		var lp := p_from.lerp(tip, float(i) / float(links))
		draw_arc(lp, 4.5, 0.0, TAU, 10, rust_light, 2.0)

	# 녹슨 갈고리 끝부분
	var dir := (p_to - p_from).normalized()
	var perp := Vector2(-dir.y, dir.x)
	var hook_pts := PackedVector2Array([
		tip - dir * 8.0,
		tip + dir * 12.0 + perp * 8.0,
		tip + dir * 4.0 + perp * 20.0,
		tip - dir * 6.0 + perp * 12.0,
	])
	draw_polyline(hook_pts, Color(0.74, 0.42, 0.24, 1.0), 4.5)
	draw_circle(tip, 5.5, rust_dark)


func _draw_giant_hammer(hm: Dictionary, origin: Vector2) -> void:
	var t: float = clampf(float(hm["age"]) / float(hm["life"]), 0.0, 1.0)
	var base: Vector2 = hm["pos"] - origin
	var y_off := 0.0
	var scale_f := 1.0
	var alpha := 1.0
	if t < 0.26:
		var k := t / 0.26
		y_off = lerpf(-165.0, 0.0, pow(k, 2.4))
		scale_f = lerpf(1.35, 1.0, k)
	elif t < 0.62:
		y_off = 0.0
		scale_f = 1.0
	else:
		var k := (t - 0.62) / 0.38
		y_off = lerpf(0.0, -45.0, k)
		alpha = 1.0 - k

	var c := base + Vector2(0, y_off)
	if _tex_cache.has("hammer"):
		var tex: Texture2D = _tex_cache["hammer"]
		var draw_h := 168.0 * scale_f
		var draw_w := draw_h * (float(tex.get_width()) / maxf(1.0, float(tex.get_height())))
		draw_texture_rect(tex, Rect2(c - Vector2(draw_w * 0.5, draw_h * 0.68), Vector2(draw_w, draw_h)), false, Color(1.0, 1.0, 1.0, alpha))
		return
	# 카드를 완전히 덮는 거대한 강철 망치 머리 (116 x 76)
	var hw := 58.0 * scale_f
	var hh := 38.0 * scale_f
	# 망치 자루
	draw_rect(Rect2(c + Vector2(-9.0 * scale_f, -hh - 48.0 * scale_f), Vector2(18.0 * scale_f, 52.0 * scale_f)), Color(0.42, 0.26, 0.14, alpha), true)
	# 망치 본체
	var head_rect := Rect2(c - Vector2(hw, hh), Vector2(hw * 2.0, hh * 2.0))
	draw_rect(head_rect, Color(0.36, 0.38, 0.44, alpha), true)
	draw_rect(head_rect, Color(0.92, 0.72, 0.28, alpha), false, 3.5)
	# 중앙 드워프 황금 톱니 문양
	_draw_gear(c, 16.0 * scale_f, t * 2.5, Color(0.90, 0.68, 0.24, alpha), Color(0.24, 0.18, 0.10, alpha))


func _draw_growth_vortex(vx: Dictionary, origin: Vector2) -> void:
	# 거꾸로 뒤집힌 연한 녹색 토네이도 (아래가 넓고 위로 갈수록 좁아지며 상승하는 나선 회오리)
	var t: float = clampf(float(vx["age"]) / float(vx["life"]), 0.0, 1.0)
	var base: Vector2 = vx["pos"] - origin + Vector2(0.0, 36.0)
	var rise_progress: float = minf(1.0, t / 0.52)
	var fade: float = 1.0 if t < 0.62 else (1.0 - (t - 0.62) / 0.38)
	var max_h: float = 128.0 * ease(rise_progress, 0.45)
	var spin: float = t * 14.0

	# 바닥 연녹색 빛 원판
	draw_set_transform(base, 0.0, Vector2(1.0, 0.42))
	draw_circle(Vector2.ZERO, 46.0 * (0.7 + 0.3 * rise_progress), Color(0.58, 0.98, 0.70, 0.28 * fade))
	draw_arc(Vector2.ZERO, 44.0, 0.0, TAU, 24, Color(0.76, 1.0, 0.82, 0.65 * fade), 2.5)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 3가닥 나선 리본 (아래 반경 46px → 위 꼭대기 반경 4px)
	var steps := 32
	for strand in 3:
		var phase := float(strand) * (TAU / 3.0)
		var pts := PackedVector2Array()
		for i in range(steps + 1):
			var u := float(i) / float(steps)
			var y := -u * max_h
			var rad := lerpf(46.0, 4.0, pow(u, 0.85))
			var ang := spin + phase + u * TAU * 2.6
			var x := cos(ang) * rad
			var y_persp := y + sin(ang) * rad * 0.24
			pts.append(base + Vector2(x, y_persp))
		if pts.size() >= 2:
			draw_polyline(pts, Color(0.46, 0.96, 0.62, 0.38 * fade), 9.0, true)
			draw_polyline(pts, Color(0.70, 1.0, 0.78, 0.82 * fade), 4.2, true)
			draw_polyline(pts, Color(0.92, 1.0, 0.94, 0.75 * fade), 1.8, true)

	# 상승하며 감겨 올라가는 반투명 수평 기류 링
	for k in 5:
		var u := fmod(float(k) * 0.22 + t * 1.4, 1.0)
		var y := -u * max_h
		var rad := lerpf(44.0, 6.0, pow(u, 0.85))
		var ring_alpha := sin(u * PI) * 0.55 * fade
		draw_set_transform(base + Vector2(0.0, y), 0.0, Vector2(1.0, 0.34))
		draw_arc(Vector2.ZERO, rad, 0.0, TAU, 20, Color(0.74, 1.0, 0.82, ring_alpha), 2.4)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ============================================================
# 시그니처 연출 공개 API
# ============================================================

func play_screen_flash(color: Color, alpha: float = 0.28, duration: float = 0.18) -> void:
	_flashes.append({
		"color": color,
		"alpha": alpha,
		"age": 0.0,
		"life": maxf(0.06, duration),
	})
	queue_redraw()


## 도살 / 해체: 푸줏간 고기 식칼이 내려찍고 들어올리는 모션
func play_cleaver_chop(global_pos: Vector2, on_lift_cb: Callable = Callable()) -> void:
	_cleavers.append({"pos": global_pos, "age": 0.0, "life": 0.56})
	queue_redraw()
	await get_tree().create_timer(0.16).timeout
	_spawn_ring(global_pos, 10.0, 56.0, Color(0.92, 0.12, 0.14), 0.28, 6.0)
	_spawn_burst(global_pos, 20, Color(0.86, 0.08, 0.10), 80.0, 220.0, 0.38, 5.2, 260.0)
	await get_tree().create_timer(0.14).timeout
	if on_lift_cb.is_valid():
		on_lift_cb.call()
	await get_tree().create_timer(0.24).timeout


## 해체 / 흡혈(흡수): 맹수의 붉은 이빨 물어뜯는 모션
func play_fang_bite(global_pos: Vector2) -> void:
	_bites.append({"pos": global_pos, "age": 0.0, "life": 0.42})
	queue_redraw()
	await get_tree().create_timer(0.14).timeout
	_spawn_ring(global_pos, 8.0, 48.0, Color(0.98, 0.16, 0.20), 0.26, 5.0)
	_spawn_burst(global_pos, 16, Color(0.94, 0.12, 0.16), 60.0, 175.0, 0.34, 4.6, 180.0)
	await get_tree().create_timer(0.24).timeout


## 갈고리 처형: 녹슨 갈고리 발사 → 톱니 감기는 소리와 함께 끌어당김 → 붉은 물감 잔상 + 푸슉!
func play_hook_execute(from_global: Vector2, to_global: Vector2, target_token: Control, sound_mgr: SoundManager) -> void:
	_hooks.append({"from": from_global, "to": to_global, "age": 0.0, "life": 0.58})
	queue_redraw()
	await get_tree().create_timer(0.17).timeout

	if sound_mgr != null:
		sound_mgr.play_sfx("gear_winch", 0.03, 2.0)

	var pull_dest := from_global.lerp(to_global, 0.18)
	if target_token != null and is_instance_valid(target_token):
		var offset := target_token.size * 0.5
		var tw := target_token.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(target_token, "global_position", pull_dest - offset, 0.38)
	await get_tree().create_timer(0.39).timeout

	# 종료 시 붉은 물감 튀긴 잔상 + 푸슉!
	if sound_mgr != null:
		sound_mgr.play_sfx("blood_splat", 0.04, 3.0)
	var blobs: Array[Dictionary] = []
	for _i in 14:
		var ang := randf() * TAU
		var dist := randf_range(6.0, 46.0)
		blobs.append({"off": Vector2(cos(ang), sin(ang)) * dist, "rad": randf_range(4.0, 12.0)})
	_splatters.append({"pos": pull_dest, "blobs": blobs, "age": 0.0, "life": 0.95})
	_spawn_burst(pull_dest, 28, Color(0.84, 0.06, 0.08), 90.0, 260.0, 0.46, 5.5, 220.0)
	play_screen_flash(Color(0.85, 0.06, 0.08), 0.24, 0.22)
	queue_redraw()


## 트리로드 엘프: 나무 성장 시 그 칸에 상승하는 거꾸로 뒤집힌 연녹색 나선 회오리
func play_tree_growth_vortex(global_pos: Vector2) -> void:
	_vortexes.append({"pos": global_pos, "age": 0.0, "life": 0.78})
	for _i in 20:
		var ang := randf() * TAU
		var rad := randf_range(12.0, 42.0)
		_particles.append({
			"pos": global_pos + Vector2(cos(ang) * rad, 28.0 + sin(ang) * 10.0),
			"vel": Vector2(cos(ang + 1.4) * 38.0, randf_range(-195.0, -110.0)),
			"color": Color(0.66, 1.0, 0.76).lightened(randf_range(-0.08, 0.16)),
			"age": 0.0,
			"life": randf_range(0.45, 0.76),
			"size": randf_range(3.5, 6.0),
			"gravity": -35.0,
		})
	queue_redraw()
	await get_tree().create_timer(0.46).timeout


## 트리로드 엘프: 프로모션 & 액티브 발동 시 필드 전반 에메랄드 파동
func play_emerald_wave(board_center: Vector2, max_radius: float = 340.0) -> void:
	_spawn_ring(board_center, 24.0, max_radius, Color(0.18, 0.95, 0.54, 0.95), 0.58, 9.0)
	_spawn_ring(board_center, 10.0, max_radius * 0.78, Color(0.62, 1.0, 0.78, 0.85), 0.48, 5.5)
	for _i in 26:
		var ang := randf() * TAU
		var spd := randf_range(120.0, 320.0)
		_particles.append({
			"pos": board_center + Vector2(cos(ang), sin(ang)) * randf_range(10.0, 40.0),
			"vel": Vector2(cos(ang), sin(ang)) * spd,
			"color": Color(0.24, 0.98, 0.58).lightened(randf_range(-0.1, 0.25)),
			"age": 0.0,
			"life": randf_range(0.45, 0.75),
			"size": randf_range(4.0, 7.0),
			"gravity": -15.0,
		})
	play_screen_flash(Color(0.16, 0.92, 0.52), 0.16, 0.24)
	queue_redraw()


## 조종사 드워프: 건물 파괴 시 카드를 완전히 덮는 거대 망치 강타 + 톱니바퀴·나사 비산
func play_dwarf_hammer_smash(global_pos: Vector2, sound_mgr: SoundManager) -> void:
	_hammers.append({"pos": global_pos, "age": 0.0, "life": 0.62})
	queue_redraw()
	await get_tree().create_timer(0.16).timeout

	if sound_mgr != null:
		sound_mgr.play_sfx("hammer_smash", 0.04, 3.0)
	_spawn_ring(global_pos, 18.0, 88.0, Color(0.98, 0.76, 0.24), 0.36, 7.0)
	_spawn_burst(global_pos, 20, Color(1.0, 0.78, 0.26), 110.0, 260.0, 0.40, 4.5, 240.0)
	play_screen_flash(Color(1.0, 0.76, 0.24), 0.20, 0.18)

	# 톱니바퀴와 나사가 사방으로 날아감
	for i in 12:
		var ang := randf() * TAU
		var spd := randf_range(120.0, 290.0)
		_debris.append({
			"kind": "gear" if i % 2 == 0 else "bolt",
			"pos": global_pos + Vector2(randf_range(-16, 16), randf_range(-16, 16)),
			"vel": Vector2(cos(ang) * spd, sin(ang) * spd - 90.0),
			"rot": randf() * TAU,
			"rot_spd": randf_range(-10.0, 10.0),
			"size": randf_range(8.0, 14.0) if i % 2 == 0 else randf_range(7.0, 11.0),
			"gravity": 420.0,
			"age": 0.0,
			"life": randf_range(0.55, 0.85),
		})
	queue_redraw()
	await get_tree().create_timer(0.24).timeout
