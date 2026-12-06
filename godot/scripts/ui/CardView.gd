class_name CardView
extends Control

## 3단계: 클래식 판타지(하스스톤 스타일) 다층 카드 프레임 컴포넌트.
## 종족별 메탈/우드 베젤, 아치형 일러스트 창, 이름 리본, 양피지 효과창, 입체 스탯 보석을 제공한다.

signal drag_started(card_view: CardView)
signal hovered(card_view: CardView, is_hovering: bool)

const CARD_SIZE := Vector2(142, 202)
const CARD_BACK_ART := "res://assets/cards/card_back.png"

static var _tex_cache := {}

var card_data: CardData
var is_face_down: bool = false
var is_playable: bool = false
var is_dragging: bool = false
var is_preview_mode: bool = false

var base_position: Vector2 = Vector2.ZERO
var base_rotation: float = 0.0
var base_z_index: int = 0

var _glow: Panel
var _magic_bg: Control
var _outer_bezel: PanelContainer
var _back_tex: TextureRect
var _art_panel: Panel
var _art_tex: TextureRect
var _art_emblem: Label
var _art_sub: Label
var _race_tag: Label
var _ribbon_panel: PanelContainer
var _name_label: Label
var _parchment_panel: PanelContainer
var _type_label: Label
var _desc_label: Label
var _atk_badge: Label
var _hp_badge: Label
var _def_badge: Label
var _tween: Tween
var _pulse_time: float = 0.0


func _init() -> void:
	custom_minimum_size = CARD_SIZE
	size = CARD_SIZE
	pivot_offset = CARD_SIZE * 0.5
	mouse_filter = Control.MOUSE_FILTER_STOP


func setup(p_card: CardData, p_face_down: bool = false, p_preview: bool = false) -> void:
	card_data = p_card
	is_face_down = p_face_down
	is_preview_mode = p_preview
	if is_preview_mode:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_inside_tree():
		_rebuild_visuals()


func _ready() -> void:
	_build_nodes()
	_rebuild_visuals()
	if not is_preview_mode:
		mouse_entered.connect(_on_mouse_entered)
		mouse_exited.connect(_on_mouse_exited)


func _process(delta: float) -> void:
	if _glow != null and _glow.visible:
		_pulse_time += delta * 4.2
		_glow.modulate.a = 0.68 + 0.32 * sin(_pulse_time)
	if _magic_bg != null and _magic_bg.visible and is_playable and not is_preview_mode:
		_pulse_time += delta * 4.2
		_magic_bg.queue_redraw()


func _build_nodes() -> void:
	# 1) 플레이 가능 맥동 발광 오라
	_glow = Panel.new()
	_glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	_glow.offset_left = -5
	_glow.offset_top = -5
	_glow.offset_right = 5
	_glow.offset_bottom = 5
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glow_sb := StyleBoxFlat.new()
	glow_sb.bg_color = Color(0.24, 0.96, 0.44, 0.0)
	glow_sb.border_color = Color(0.32, 0.98, 0.52, 0.95)
	glow_sb.set_border_width_all(4)
	glow_sb.set_corner_radius_all(15)
	glow_sb.shadow_color = Color(0.24, 0.95, 0.45, 0.65)
	glow_sb.shadow_size = 11
	_glow.add_theme_stylebox_override("panel", glow_sb)
	_glow.visible = false
	add_child(_glow)

	# 1-b) 마법 카드 전용 육각-마름모 배경 (중앙 70% 가로 폭 유지 -> 텍스트 창 축소 방지)
	_magic_bg = Control.new()
	_magic_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_magic_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_magic_bg.visible = false
	_magic_bg.draw.connect(_draw_magic_diamond)
	add_child(_magic_bg)

	# 2) 외곽 프레임 (종족별 메탈/우드 베젤)
	_outer_bezel = PanelContainer.new()
	_outer_bezel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_outer_bezel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_outer_bezel)

	# 카드 뒷면 전용 풀 일러스트
	_back_tex = TextureRect.new()
	_back_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	_back_tex.offset_left = 4
	_back_tex.offset_top = 4
	_back_tex.offset_right = -4
	_back_tex.offset_bottom = -4
	_back_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_back_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_back_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_back_tex.visible = false
	add_child(_back_tex)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_outer_bezel.add_child(vbox)

	# 3) 상단 아치형 일러스트 슬롯 (clip_children으로 둥근 아치에 일러스트 마스킹)
	_art_panel = Panel.new()
	_art_panel.custom_minimum_size = Vector2(0, 78)
	_art_panel.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	_art_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_art_panel)

	_art_tex = TextureRect.new()
	_art_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_tex.visible = false
	_art_panel.add_child(_art_tex)

	var art_center := VBoxContainer.new()
	art_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	art_center.alignment = BoxContainer.ALIGNMENT_CENTER
	art_center.add_theme_constant_override("separation", 1)
	art_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_panel.add_child(art_center)

	_art_emblem = Label.new()
	_art_emblem.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_art_emblem.add_theme_font_size_override("font_size", 18)
	_art_emblem.add_theme_color_override("font_color", Color(0.98, 0.90, 0.68, 0.92))
	_art_emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_center.add_child(_art_emblem)

	_art_sub = Label.new()
	_art_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_art_sub.add_theme_font_size_override("font_size", 10)
	_art_sub.add_theme_color_override("font_color", Color(0.90, 0.86, 0.76, 0.72))
	_art_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_center.add_child(_art_sub)

	# 우상단 종족 태그
	_race_tag = Label.new()
	_race_tag.position = Vector2(CARD_SIZE.x - 42, 6)
	_race_tag.custom_minimum_size = Vector2(34, 16)
	_race_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_race_tag.add_theme_font_size_override("font_size", 9)
	_race_tag.add_theme_color_override("font_color", Color(0.98, 0.92, 0.72))
	_race_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tag_sb := StyleBoxFlat.new()
	tag_sb.bg_color = Color(0.10, 0.08, 0.07, 0.80)
	tag_sb.border_color = Color(0.84, 0.68, 0.34, 0.85)
	tag_sb.set_border_width_all(1)
	tag_sb.set_corner_radius_all(4)
	_race_tag.add_theme_stylebox_override("normal", tag_sb)
	add_child(_race_tag)

	# 4) 중앙 이름 리본 배너
	_ribbon_panel = PanelContainer.new()
	_ribbon_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_ribbon_panel)

	_name_label = Label.new()
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 12)
	_name_label.add_theme_color_override("font_color", Color(1.0, 0.96, 0.86))
	_name_label.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.04, 0.95))
	_name_label.add_theme_constant_override("outline_size", 3)
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ribbon_panel.add_child(_name_label)

	# 5) 하단 양피지 효과창
	_parchment_panel = PanelContainer.new()
	_parchment_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_parchment_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var parch_sb := StyleBoxFlat.new()
	parch_sb.bg_color = Color(0.91, 0.85, 0.73)
	parch_sb.border_color = Color(0.56, 0.44, 0.28)
	parch_sb.set_border_width_all(1)
	parch_sb.set_corner_radius_all(6)
	parch_sb.set_content_margin_all(4)
	_parchment_panel.add_theme_stylebox_override("panel", parch_sb)
	vbox.add_child(_parchment_panel)

	var p_vbox := VBoxContainer.new()
	p_vbox.add_theme_constant_override("separation", 1)
	p_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_parchment_panel.add_child(p_vbox)

	_type_label = Label.new()
	_type_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_type_label.add_theme_font_size_override("font_size", 9)
	_type_label.add_theme_color_override("font_color", Color(0.42, 0.26, 0.14))
	_type_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p_vbox.add_child(_type_label)

	_desc_label = Label.new()
	_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desc_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_desc_label.add_theme_font_size_override("font_size", 10)
	_desc_label.add_theme_color_override("font_color", Color(0.16, 0.11, 0.08))
	_desc_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p_vbox.add_child(_desc_label)

	# 6) 입체 스탯 보석 (좌하단 ATK, 중앙하단 DEF, 우하단 HP)
	_atk_badge = _make_gem_badge(Color(0.86, 0.50, 0.10), Color(1.0, 0.86, 0.48), 16)
	_atk_badge.position = Vector2(-6, CARD_SIZE.y - 29)
	add_child(_atk_badge)

	_def_badge = _make_gem_badge(Color(0.18, 0.48, 0.86), Color(0.74, 0.90, 1.0), 8)
	_def_badge.position = Vector2(CARD_SIZE.x * 0.5 - 15, CARD_SIZE.y - 26)
	add_child(_def_badge)

	_hp_badge = _make_gem_badge(Color(0.78, 0.16, 0.20), Color(1.0, 0.78, 0.56), 16)
	_hp_badge.position = Vector2(CARD_SIZE.x - 26, CARD_SIZE.y - 29)
	add_child(_hp_badge)


func _make_gem_badge(bg: Color, rim: Color, radius: int) -> Label:
	var lbl := Label.new()
	lbl.custom_minimum_size = Vector2(32, 32)
	lbl.size = Vector2(32, 32)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.04, 0.95))
	lbl.add_theme_constant_override("outline_size", 4)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = rim
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0, 0, 0, 0.55)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 2)
	lbl.add_theme_stylebox_override("normal", sb)
	return lbl


func _rebuild_visuals() -> void:
	if _outer_bezel == null:
		return

	var outer_sb := StyleBoxFlat.new()
	outer_sb.set_border_width_all(3)
	outer_sb.set_corner_radius_all(12)
	outer_sb.set_content_margin_all(6)
	outer_sb.shadow_color = Color(0, 0, 0, 0.55)
	outer_sb.shadow_size = 8
	outer_sb.shadow_offset = Vector2(0, 5)

	if is_face_down or card_data == null:
		outer_sb.bg_color = Color(0.20, 0.14, 0.12)
		outer_sb.border_color = Color(0.76, 0.58, 0.28)
		_outer_bezel.add_theme_stylebox_override("panel", outer_sb)
		if _magic_bg != null:
			_magic_bg.visible = false
		_art_tex.visible = false
		var back_texture := _load_tex(CARD_BACK_ART)
		if back_texture != null:
			_back_tex.texture = back_texture
			_back_tex.visible = true
			_art_panel.visible = false
		else:
			_back_tex.visible = false
			_art_panel.visible = true
			_art_panel.custom_minimum_size = Vector2(0, 78)
			var back_art := StyleBoxFlat.new()
			back_art.bg_color = Color(0.26, 0.17, 0.28)
			back_art.border_color = Color(0.72, 0.56, 0.28)
			back_art.set_border_width_all(2)
			back_art.set_corner_radius_all(10)
			_art_panel.add_theme_stylebox_override("panel", back_art)
			_art_emblem.text = "CC"
			_art_sub.text = "CARD CHESS"
			_art_emblem.visible = true
			_art_sub.visible = true
		_race_tag.visible = false
		_ribbon_panel.visible = false
		_parchment_panel.visible = false
		_atk_badge.visible = false
		_hp_badge.visible = false
		_def_badge.visible = false
		_glow.visible = false
		return

	_back_tex.visible = false
	_art_panel.visible = true
	_race_tag.visible = true
	_ribbon_panel.visible = true
	_parchment_panel.visible = true

	var theme: Dictionary = card_data.get_race_theme()
	var border_col: Color = theme["border"]
	var inner_col: Color = theme["inner"]
	var ribbon_col: Color = theme["ribbon"]
	var art_bg_col: Color = theme["art_bg"]

	match card_data.category:
		CardData.Category.MAGIC:
			outer_sb.bg_color = Color(0.14, 0.16, 0.26)
			outer_sb.border_color = Color(0.56, 0.74, 0.98)
			ribbon_col = Color(0.18, 0.28, 0.54)
			art_bg_col = Color(0.16, 0.22, 0.40)
		CardData.Category.BUILDING:
			outer_sb.bg_color = inner_col.lerp(Color(0.24, 0.21, 0.17), 0.5)
			outer_sb.border_color = Color(0.84, 0.72, 0.44)
		_:
			outer_sb.bg_color = inner_col
			outer_sb.border_color = border_col.lightened(0.15)
	_outer_bezel.add_theme_stylebox_override("panel", outer_sb)
	var is_magic_card := card_data.category == CardData.Category.MAGIC
	if _magic_bg != null:
		_magic_bg.visible = is_magic_card
		_magic_bg.queue_redraw()
	if is_magic_card:
		# 마법 카드는 육각-마름모 배경을 사용하고 외곽 사각 패널은 투명 처리 (중앙 텍스트 폭 그대로 유지)
		var trans_sb := StyleBoxEmpty.new()
		trans_sb.content_margin_left = 7
		trans_sb.content_margin_right = 7
		trans_sb.content_margin_top = 18
		trans_sb.content_margin_bottom = 18
		_outer_bezel.add_theme_stylebox_override("panel", trans_sb)
		_art_panel.custom_minimum_size = Vector2(0, 62)
	else:
		_art_panel.custom_minimum_size = Vector2(0, 78)

	# 아치형 일러스트 슬롯 스타일
	var art_sb := StyleBoxFlat.new()
	art_sb.bg_color = art_bg_col
	art_sb.border_color = Color(0.86, 0.72, 0.40, 0.85)
	art_sb.set_border_width_all(2)
	art_sb.corner_radius_top_left = 26 if card_data.category == CardData.Category.UNIT else 8
	art_sb.corner_radius_top_right = 26 if card_data.category == CardData.Category.UNIT else 8
	art_sb.corner_radius_bottom_left = 6
	art_sb.corner_radius_bottom_right = 6
	_art_panel.add_theme_stylebox_override("panel", art_sb)

	# 이름 리본 스타일
	var rib_sb := StyleBoxFlat.new()
	rib_sb.bg_color = ribbon_col
	rib_sb.border_color = Color(0.88, 0.74, 0.42)
	rib_sb.set_border_width_all(1)
	rib_sb.set_corner_radius_all(5)
	rib_sb.set_content_margin_all(2)
	_ribbon_panel.add_theme_stylebox_override("panel", rib_sb)

	_race_tag.text = str(theme.get("tag", ""))
	var sub_lbl := card_data.get_subtype_label()
	var card_tex := _load_tex(card_data.art_path)
	if card_tex != null:
		_art_tex.texture = card_tex
		_art_tex.visible = true
		_art_emblem.visible = false
		_art_sub.visible = false
	else:
		_art_tex.visible = false
		_art_emblem.visible = true
		_art_sub.visible = true
		_art_emblem.text = sub_lbl if sub_lbl != "" else card_data.get_category_label()
		_art_sub.text = card_data.get_category_label()
	_name_label.text = card_data.name
	_type_label.text = "%s · %s" % [card_data.get_category_label(), sub_lbl]
	_desc_label.text = card_data.effect_text

	var show_stats := card_data.category != CardData.Category.MAGIC
	_atk_badge.visible = show_stats and (card_data.category == CardData.Category.UNIT or card_data.atk > 0)
	_atk_badge.text = str(card_data.atk)
	_atk_badge.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55) if card_data.atk > card_data.innate_atk else Color.WHITE)

	_hp_badge.visible = show_stats
	_hp_badge.text = str(maxi(0, card_data.hp))
	var hp_col := Color(1.0, 0.52, 0.52) if card_data.hp < card_data.max_hp else (Color(0.45, 1.0, 0.55) if card_data.hp > card_data.innate_hp else Color.WHITE)
	_hp_badge.add_theme_color_override("font_color", hp_col)

	_def_badge.visible = show_stats and card_data.defense > 0
	_def_badge.text = str(card_data.defense)

	_glow.visible = is_playable and not is_face_down and not is_preview_mode and not is_magic_card


static func _load_tex(path: String) -> Texture2D:
	if path == "":
		return null
	if _tex_cache.has(path):
		return _tex_cache[path]
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			_tex_cache[path] = res
			return res
	return null


func _draw_magic_diamond() -> void:
	if _magic_bg == null or not _magic_bg.visible:
		return
	var w := _magic_bg.size.x
	var h := _magic_bg.size.y
	# 위·아래는 마름모 꼭짓점, 중앙(15%~85%)은 가로 100% 유지 -> 텍스트 창이 작아지지 않음
	var pts := PackedVector2Array([
		Vector2(w * 0.5, 0.0),
		Vector2(w, h * 0.15),
		Vector2(w, h * 0.85),
		Vector2(w * 0.5, h),
		Vector2(0.0, h * 0.85),
		Vector2(0.0, h * 0.15),
	])
	var shadow_pts := PackedVector2Array()
	for p in pts:
		shadow_pts.append(p + Vector2(0, 5))
	_magic_bg.draw_colored_polygon(shadow_pts, Color(0, 0, 0, 0.45))

	if is_playable and not is_face_down and not is_preview_mode:
		var pulse_a := 0.65 + 0.35 * sin(_pulse_time)
		var glow_loop := PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[4], pts[5], pts[0]])
		_magic_bg.draw_polyline(glow_loop, Color(0.28, 0.98, 0.52, pulse_a), 9.0, true)

	_magic_bg.draw_colored_polygon(pts, Color(0.13, 0.16, 0.30))
	var loop := PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[4], pts[5], pts[0]])
	_magic_bg.draw_polyline(loop, Color(0.58, 0.78, 1.0), 3.5, true)


func _set_keyword_highlight(active: bool) -> void:
	if _parchment_panel == null:
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.98, 0.93, 0.78) if active else Color(0.91, 0.85, 0.73)
	sb.border_color = Color(1.0, 0.76, 0.18) if active else Color(0.56, 0.44, 0.28)
	sb.set_border_width_all(2 if active else 1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(4)
	_parchment_panel.add_theme_stylebox_override("panel", sb)


func set_playable(playable: bool) -> void:
	is_playable = playable
	var is_magic_card := card_data != null and card_data.category == CardData.Category.MAGIC
	if _glow != null:
		_glow.visible = is_playable and not is_face_down and not is_preview_mode and not is_magic_card
	if _magic_bg != null and _magic_bg.visible:
		_magic_bg.queue_redraw()


func animate_to_rest(duration: float = 0.22) -> void:
	if _tween != null and _tween.is_running():
		_tween.kill()
	z_index = base_z_index
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "position", base_position, duration)
	_tween.tween_property(self, "rotation", base_rotation, duration)
	_tween.tween_property(self, "scale", Vector2.ONE, duration)


func _on_mouse_entered() -> void:
	if is_face_down or is_dragging or is_preview_mode:
		return
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_set_keyword_highlight(true)
	hovered.emit(self, true)
	if _tween != null and _tween.is_running():
		_tween.kill()
	z_index = 100
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "position", base_position + Vector2(0, -68), 0.16)
	_tween.tween_property(self, "rotation", 0.0, 0.14)
	_tween.tween_property(self, "scale", Vector2(1.26, 1.26), 0.16)


func _on_mouse_exited() -> void:
	if is_face_down or is_dragging or is_preview_mode:
		return
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	_set_keyword_highlight(false)
	hovered.emit(self, false)
	animate_to_rest(0.18)


func _gui_input(event: InputEvent) -> void:
	if is_face_down or is_preview_mode:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		drag_started.emit(self)
		accept_event()
