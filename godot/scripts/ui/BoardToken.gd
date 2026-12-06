class_name BoardToken
extends Control

## 보드 위에 소환되는 유닛/건물 토큰 (하스스톤 미니언 스타일).
## 돌진 공격, 피격 흔들림, 소환 착지, 파괴 연출 메서드를 내장한다.

signal token_drag_started(token: BoardToken)

const TOKEN_SIZE := Vector2(88, 96)

var card_data: CardData
var grid_pos: Vector2i = Vector2i(-1, -1)

var _aura: Panel
var _body: PanelContainer
var _name_lbl: Label
var _sub_lbl: Label
var _atk_lbl: Label
var _hp_lbl: Label
var _def_lbl: Label


func _init() -> void:
	custom_minimum_size = TOKEN_SIZE
	size = TOKEN_SIZE
	pivot_offset = TOKEN_SIZE * 0.5
	mouse_filter = Control.MOUSE_FILTER_STOP


func setup(p_card: CardData, p_grid_pos: Vector2i) -> void:
	card_data = p_card
	grid_pos = p_grid_pos
	if is_inside_tree():
		refresh()


func _ready() -> void:
	_build_nodes()
	refresh()


func _build_nodes() -> void:
	# 행동 가능 초록 발광 오라
	_aura = Panel.new()
	_aura.set_anchors_preset(Control.PRESET_FULL_RECT)
	_aura.offset_left = -5
	_aura.offset_top = -5
	_aura.offset_right = 5
	_aura.offset_bottom = 5
	_aura.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var aura_sb := StyleBoxFlat.new()
	aura_sb.bg_color = Color(0.2, 0.95, 0.45, 0.0)
	aura_sb.border_color = Color(0.25, 0.98, 0.48, 0.95)
	aura_sb.set_border_width_all(4)
	aura_sb.set_corner_radius_all(26)
	aura_sb.shadow_color = Color(0.2, 0.95, 0.45, 0.65)
	aura_sb.shadow_size = 9
	_aura.add_theme_stylebox_override("panel", aura_sb)
	_aura.visible = false
	add_child(_aura)

	_body = PanelContainer.new()
	_body.set_anchors_preset(Control.PRESET_FULL_RECT)
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_body)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 2)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(vbox)

	_name_lbl = Label.new()
	_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_lbl.add_theme_font_size_override("font_size", 11)
	_name_lbl.add_theme_color_override("font_color", Color(0.98, 0.95, 0.88))
	_name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_name_lbl)

	_sub_lbl = Label.new()
	_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_lbl.add_theme_font_size_override("font_size", 9)
	_sub_lbl.add_theme_color_override("font_color", Color(0.80, 0.85, 0.92))
	_sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_sub_lbl)

	_atk_lbl = _make_badge(Color(0.86, 0.50, 0.12))
	_atk_lbl.position = Vector2(-5, TOKEN_SIZE.y - 25)
	add_child(_atk_lbl)

	_hp_lbl = _make_badge(Color(0.80, 0.18, 0.22))
	_hp_lbl.position = Vector2(TOKEN_SIZE.x - 23, TOKEN_SIZE.y - 25)
	add_child(_hp_lbl)

	_def_lbl = _make_badge(Color(0.22, 0.54, 0.88))
	_def_lbl.position = Vector2(TOKEN_SIZE.x - 23, -5)
	add_child(_def_lbl)


func _make_badge(bg: Color) -> Label:
	var lbl := Label.new()
	lbl.custom_minimum_size = Vector2(28, 28)
	lbl.size = Vector2(28, 28)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.95, 0.88, 0.65)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	lbl.add_theme_stylebox_override("normal", sb)
	return lbl


func refresh(is_current_players_turn: bool = false) -> void:
	if card_data == null or _body == null:
		return

	var sb := StyleBoxFlat.new()
	var is_building := card_data.category == CardData.Category.BUILDING
	sb.set_corner_radius_all(10 if is_building else 24)
	sb.set_border_width_all(3)
	sb.set_content_margin_all(6)
	sb.shadow_color = Color(0, 0, 0, 0.55)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 4)

	var owner_tint := Color(0.18, 0.34, 0.54) if card_data.owner == 1 else Color(0.48, 0.18, 0.20)
	sb.bg_color = owner_tint.lerp(card_data.get_race_color().darkened(0.35), 0.35)
	sb.border_color = Color(0.46, 0.78, 1.0) if card_data.owner == 1 else Color(1.0, 0.48, 0.42)
	_body.add_theme_stylebox_override("panel", sb)

	_name_lbl.text = card_data.name
	var b_lbl := card_data.get_subtype_label()
	_sub_lbl.text = b_lbl if b_lbl != "" else card_data.get_category_label()

	_atk_lbl.visible = card_data.atk > 0
	_atk_lbl.text = str(card_data.atk)

	_hp_lbl.text = str(maxi(0, card_data.hp))
	var hp_damaged := card_data.hp < card_data.max_hp
	_hp_lbl.add_theme_color_override("font_color", Color(1.0, 0.65, 0.65) if hp_damaged else Color.WHITE)

	_def_lbl.visible = card_data.defense > 0
	_def_lbl.text = str(card_data.defense)

	_aura.visible = is_current_players_turn and card_data.owner == 1 and card_data.can_act()


func get_center_global() -> Vector2:
	return global_position + size * 0.5


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		token_drag_started.emit(self)
		accept_event()


## --- 2단계 연출 애니메이션 메서드들 ---

func play_summon_anim() -> void:
	scale = Vector2(1.45, 1.45)
	modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, 0.14)
	await tw.finished


func play_attack_lunge(target_global: Vector2) -> void:
	var orig_pos := global_position
	var dir := (target_global - get_center_global()).normalized()
	var pullback := orig_pos - dir * 16.0
	var impact := orig_pos + (target_global - get_center_global()) * 0.72
	var prev_z := z_index
	z_index = 220

	var tw := create_tween()
	tw.tween_property(self, "global_position", pullback, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "global_position", impact, 0.11).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "global_position", orig_pos, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await tw.finished
	z_index = prev_z


func play_hit_shake() -> void:
	var orig_pos := position
	var tw := create_tween()
	tw.tween_property(self, "modulate", Color(1.6, 0.45, 0.45, 1.0), 0.05)
	tw.parallel().tween_property(self, "position", orig_pos + Vector2(8, -3), 0.04)
	tw.tween_property(self, "position", orig_pos + Vector2(-8, 3), 0.05)
	tw.tween_property(self, "position", orig_pos + Vector2(5, 0), 0.04)
	tw.tween_property(self, "position", orig_pos, 0.04)
	tw.parallel().tween_property(self, "modulate", Color.WHITE, 0.10)
	await tw.finished


func play_destroy_anim() -> void:
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "scale", Vector2(0.2, 0.2), 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "modulate:a", 0.0, 0.24)
	await tw.finished
	queue_free()
