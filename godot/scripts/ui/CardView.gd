class_name CardView
extends Control

## 하스스톤풍 카드 프레임 UI 컴포넌트
## 호버 확대, 드래그 시작, 종족/카테고리별 테마 색상을 지원한다.

signal drag_started(card_view: CardView)
signal hovered(card_view: CardView, is_hovering: bool)

const CARD_SIZE := Vector2(138, 194)

var card_data: CardData
var is_face_down: bool = false
var is_playable: bool = false
var is_dragging: bool = false

var base_position: Vector2 = Vector2.ZERO
var base_rotation: float = 0.0
var base_z_index: int = 0

var _frame: PanelContainer
var _glow: Panel
var _art_box: ColorRect
var _art_label: Label
var _name_label: Label
var _type_label: Label
var _desc_label: Label
var _atk_badge: Label
var _hp_badge: Label
var _def_badge: Label
var _tween: Tween


func _init() -> void:
	custom_minimum_size = CARD_SIZE
	size = CARD_SIZE
	pivot_offset = CARD_SIZE * 0.5
	mouse_filter = Control.MOUSE_FILTER_STOP


func setup(p_card: CardData, p_face_down: bool = false) -> void:
	card_data = p_card
	is_face_down = p_face_down
	if is_inside_tree():
		_rebuild_visuals()


func _ready() -> void:
	_build_nodes()
	_rebuild_visuals()
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)


func _build_nodes() -> void:
	# 플레이 가능 발광 오라
	_glow = Panel.new()
	_glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	_glow.offset_left = -5
	_glow.offset_top = -5
	_glow.offset_right = 5
	_glow.offset_bottom = 5
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glow_sb := StyleBoxFlat.new()
	glow_sb.bg_color = Color(0.25, 0.95, 0.45, 0.0)
	glow_sb.border_color = Color(0.28, 0.96, 0.50, 0.92)
	glow_sb.set_border_width_all(4)
	glow_sb.set_corner_radius_all(14)
	glow_sb.shadow_color = Color(0.22, 0.95, 0.45, 0.55)
	glow_sb.shadow_size = 10
	_glow.add_theme_stylebox_override("panel", glow_sb)
	_glow.visible = false
	add_child(_glow)

	_frame = PanelContainer.new()
	_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(vbox)

	# 상단 아트 영역 (4단계에서 TextureRect 일러스트로 교체)
	_art_box = ColorRect.new()
	_art_box.custom_minimum_size = Vector2(0, 74)
	_art_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_art_box)

	_art_label = Label.new()
	_art_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_art_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_art_label.add_theme_font_size_override("font_size", 11)
	_art_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.72))
	_art_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_box.add_child(_art_label)

	# 이름 리본
	_name_label = Label.new()
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 13)
	_name_label.add_theme_color_override("font_color", Color(0.98, 0.95, 0.86))
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_name_label)

	# 카테고리 / 행동 타입
	_type_label = Label.new()
	_type_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_type_label.add_theme_font_size_override("font_size", 10)
	_type_label.add_theme_color_override("font_color", Color(0.78, 0.84, 0.92))
	_type_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_type_label)

	# 효과 설명
	_desc_label = Label.new()
	_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desc_label.add_theme_font_size_override("font_size", 10)
	_desc_label.add_theme_color_override("font_color", Color(0.88, 0.88, 0.88))
	_desc_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_desc_label)

	# 하단 스탯 배지 (ATK / DEF / HP)
	_atk_badge = _make_stat_badge(Color(0.85, 0.50, 0.12))
	_atk_badge.position = Vector2(-6, CARD_SIZE.y - 28)
	add_child(_atk_badge)

	_def_badge = _make_stat_badge(Color(0.20, 0.52, 0.85))
	_def_badge.position = Vector2(CARD_SIZE.x * 0.5 - 15, CARD_SIZE.y - 26)
	add_child(_def_badge)

	_hp_badge = _make_stat_badge(Color(0.78, 0.18, 0.22))
	_hp_badge.position = Vector2(CARD_SIZE.x - 26, CARD_SIZE.y - 28)
	add_child(_hp_badge)


func _make_stat_badge(bg: Color) -> Label:
	var lbl := Label.new()
	lbl.custom_minimum_size = Vector2(30, 30)
	lbl.size = Vector2(30, 30)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.95, 0.86, 0.62)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(15)
	lbl.add_theme_stylebox_override("normal", sb)
	return lbl


func _rebuild_visuals() -> void:
	if _frame == null:
		return

	var sb := StyleBoxFlat.new()
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(7)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 4)

	if is_face_down or card_data == null:
		sb.bg_color = Color(0.18, 0.14, 0.24)
		sb.border_color = Color(0.66, 0.52, 0.30)
		_frame.add_theme_stylebox_override("panel", sb)
		_art_box.color = Color(0.24, 0.18, 0.32)
		_art_label.text = "CARD CHESS"
		_name_label.text = ""
		_type_label.text = ""
		_desc_label.text = ""
		_atk_badge.visible = false
		_hp_badge.visible = false
		_def_badge.visible = false
		_glow.visible = false
		return

	var accent := card_data.get_race_color()
	match card_data.category:
		CardData.Category.MAGIC:
			sb.bg_color = Color(0.14, 0.16, 0.28)
			sb.border_color = Color(0.48, 0.68, 0.98)
		CardData.Category.BUILDING:
			sb.bg_color = Color(0.20, 0.18, 0.16)
			sb.border_color = Color(0.76, 0.66, 0.46)
		_:
			sb.bg_color = Color(0.17, 0.15, 0.14)
			sb.border_color = accent.lightened(0.22)

	_frame.add_theme_stylebox_override("panel", sb)
	_art_box.color = accent.darkened(0.28)
	_art_label.text = "[%s]" % card_data.get_category_label()
	_name_label.text = card_data.name
	var b_label := card_data.get_subtype_label()
	_type_label.text = "%s%s" % [card_data.get_category_label(), (" · " + b_label) if b_label != "" else ""]
	_desc_label.text = card_data.effect_text

	var show_stats := card_data.category != CardData.Category.MAGIC
	_atk_badge.visible = show_stats and card_data.atk > 0
	_atk_badge.text = str(card_data.atk)
	_hp_badge.visible = show_stats
	_hp_badge.text = str(card_data.hp)
	_def_badge.visible = show_stats and card_data.defense > 0
	_def_badge.text = str(card_data.defense)
	_glow.visible = is_playable and not is_face_down


func set_playable(playable: bool) -> void:
	is_playable = playable
	if _glow != null:
		_glow.visible = is_playable and not is_face_down


func animate_to_rest(duration: float = 0.22) -> void:
	if _tween != null and _tween.is_running():
		_tween.kill()
	z_index = base_z_index
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "position", base_position, duration)
	_tween.tween_property(self, "rotation", base_rotation, duration)
	_tween.tween_property(self, "scale", Vector2.ONE, duration)


func _on_mouse_entered() -> void:
	if is_face_down or is_dragging:
		return
	hovered.emit(self, true)
	if _tween != null and _tween.is_running():
		_tween.kill()
	z_index = 100
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "position", base_position + Vector2(0, -64), 0.16)
	_tween.tween_property(self, "rotation", 0.0, 0.14)
	_tween.tween_property(self, "scale", Vector2(1.24, 1.24), 0.16)


func _on_mouse_exited() -> void:
	if is_face_down or is_dragging:
		return
	hovered.emit(self, false)
	animate_to_rest(0.18)


func _gui_input(event: InputEvent) -> void:
	if is_face_down:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if is_playable:
			drag_started.emit(self)
			accept_event()
