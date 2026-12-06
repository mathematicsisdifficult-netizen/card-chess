class_name BattleScene
extends Control

## 1단계(하스스톤풍 전장 레이아웃 & 드래그/타겟팅 인터랙션) +
## 2단계(EventQueuePlayer 기반 비동기 순차 연출) 통합 메인 씬.

var engine: GameEngine
var event_player: EventQueuePlayer
var sound_mgr: SoundManager
var vfx_mgr: VfxManager
var _speed_mult: float = 1.0

# UI 레퍼런스
var _board_frame: PanelContainer
var _board_grid: GridContainer
var _token_layer: Control
var _vfx_layer: Control
var _targeting_arrow: TargetingArrow
var _theme_layer: Control
var _history_bar: VBoxContainer
var _attack_preview_badge: Label

var _player_hand: HandView
var _opponent_hand: HandView

var _turn_label: Label
var _phase_hint_label: Label
var _p1_score_label: Label
var _p2_score_label: Label
var _p1_capture_bar: ProgressBar
var _p2_capture_bar: ProgressBar
var _preview_panel: CardPreviewPanel
var _end_turn_btn: Button
var _new_game_btn: Button
var _surrender_btn: Button
var _grave_btn: Button
var _speed_btn: Button
var _mute_btn: Button
var _settings_modal: ColorRect
var _active_box: VBoxContainer

# 드로우 턴 전용 오버레이 & 카드 뭉치 3종
var _draw_overlay: ColorRect
var _draw_piles := {} # { CardData.Category: { "root": Control, "count_lbl": Label, "panel": PanelContainer } }

# 7단계 최종 연출 모달/오버레이
var _vs_overlay: ColorRect
var _vs_p1_label: Label
var _vs_p2_label: Label
var _hero_cutin_overlay: ColorRect
var _hero_cutin_card: CardView
var _hero_cutin_title: Label
var _grave_modal: ColorRect
var _grave_p1_list: Label
var _grave_p2_list: Label
var _result_modal: ColorRect
var _result_title: Label
var _result_stats: Label
var _warn_modal: ColorRect
var _warn_label: Label
var _warn_timer: SceneTreeTimer

# 6-1단계: 선택된 보드 기물 & 2단계 타겟 선택 상태 & 공존 뒤집기 상태
var _selected_token_id: int = -1
var _pending_target: Dictionary = {} # { "kind": "active"|"spell2", ... }
var _flipped_cells := {} # { Vector2i: bool } true면 비우선(뒷면) 카드 표시 중

var _race_modal_backdrop: ColorRect
var _p1_race_pick: String = "slaughter_orc"
var _p2_race_pick: String = "treelord_elf"
var _p1_race_btns := {}
var _p2_race_btns := {}
var _ai_difficulty: String = "normal"
var _ai_diff_btns := {}

var _banner_panel: PanelContainer
var _banner_label: Label

# 보드 상태 매핑
var _tiles: Array = [] # 4x4 of BoardTile
var _tokens_by_id := {} # { card_id: BoardToken }

# 드래그 / 타겟팅 상태
enum DragMode { NONE, HAND_CARD, BOARD_TOKEN }
var _drag_mode: DragMode = DragMode.NONE
var _dragged_card_view: CardView = null
var _dragged_token: BoardToken = null
var _valid_play_cells: Array[Vector2i] = []
var _valid_move_cells: Array[Vector2i] = []
var _valid_attack_cells: Array[Vector2i] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var sess := load("res://scripts/core/GameSession.gd") as GDScript
	_p1_race_pick = sess.p1_race
	_p2_race_pick = sess.p2_race
	_ai_difficulty = sess.ai_difficulty
	engine = GameEngine.new()

	event_player = EventQueuePlayer.new()
	add_child(event_player)
	event_player.set_handler(_handle_event)
	event_player.playback_started.connect(_on_playback_started)
	event_player.playback_finished.connect(_on_playback_finished)

	sound_mgr = SoundManager.new()
	add_child(sound_mgr)

	_build_battlefield_ui()
	resized.connect(_on_viewport_resized)
	# 레이아웃 계산이 끝난 다음 프레임에 게임 시작
	call_deferred("_start_match")


func _exit_tree() -> void:
	CardView._tex_cache.clear()


func _on_viewport_resized() -> void:
	_player_hand.layout_cards(0.0)
	_opponent_hand.layout_cards(0.0)
	for tid in _tokens_by_id.keys():
		var tok: BoardToken = _tokens_by_id[tid]
		if is_instance_valid(tok) and tok.card_data != null:
			tok.global_position = _get_token_slot_global_pos(tok.grid_pos.x, tok.grid_pos.y, tok.card_data.category)


func _start_match() -> void:
	_cancel_drag()
	event_player.clear()
	_clear_visuals()
	if _preview_panel != null:
		_preview_panel.clear_preview()
	if _result_modal != null:
		_result_modal.visible = false
	if _grave_modal != null:
		_grave_modal.visible = false
	if _draw_overlay != null:
		_draw_overlay.visible = false
	var events := engine.start_new_game(_p1_race_pick, _p2_race_pick)
	event_player.enqueue(events)


func _clear_visuals() -> void:
	_player_hand.clear_all()
	_opponent_hand.clear_all()
	for tid in _tokens_by_id.keys():
		var tok: BoardToken = _tokens_by_id[tid]
		if is_instance_valid(tok):
			tok.queue_free()
	_tokens_by_id.clear()
	_flipped_cells.clear()
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			_tiles[r][c].set_owner_visual(0)
			_tiles[r][c].set_highlight(BoardTile.Highlight.NONE)


## ---------------- 1단계: 하스스톤풍 전장 UI 구성 ----------------

func _build_battlefield_ui() -> void:
	# 1. 전장 테이블 배경 (선술집 나무/석재 일러스트 + 가독성 비네팅)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.11, 0.09, 0.08)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var bg_tex_path := "res://assets/bg/battlefield_tavern.png"
	if ResourceLoader.exists(bg_tex_path):
		var bg_tex := TextureRect.new()
		bg_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg_tex.texture = load(bg_tex_path)
		bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_tex.modulate = Color(0.76, 0.72, 0.68, 1.0)
		bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg_tex)

	# 5) 전장 테이블 2분할 종족 테마 & 구석 프롭 데코 (1~2행 아군 / 3~4행 적군)
	var theme_script := load("res://scripts/ui/BattlefieldThemeLayer.gd") as GDScript
	_theme_layer = theme_script.new()
	add_child(_theme_layer)

	# 은은한 중앙 테이블 매트
	var table_mat := Panel.new()
	table_mat.anchor_left = 0.06
	table_mat.anchor_right = 0.94
	table_mat.anchor_top = 0.05
	table_mat.anchor_bottom = 0.95
	table_mat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat_sb := StyleBoxFlat.new()
	mat_sb.bg_color = Color(0.11, 0.08, 0.07, 0.34)
	mat_sb.border_color = Color(0.56, 0.42, 0.24, 0.65)
	mat_sb.set_border_width_all(3)
	mat_sb.set_corner_radius_all(24)
	table_mat.add_theme_stylebox_override("panel", mat_sb)
	add_child(table_mat)

	# 2. 상단 상대 핸드 (뒷면 부채꼴)
	_opponent_hand = HandView.new()
	_opponent_hand.is_opponent = true
	_opponent_hand.max_spread_width = 420.0
	_opponent_hand.anchor_left = 0.24
	_opponent_hand.anchor_right = 0.76
	_opponent_hand.anchor_top = -0.10
	_opponent_hand.anchor_bottom = 0.12
	_opponent_hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_opponent_hand)

	# 3. 중앙 4x4 보드 프레임
	var board_center := CenterContainer.new()
	board_center.anchor_left = 0.20
	board_center.anchor_right = 0.80
	board_center.anchor_top = 0.10
	board_center.anchor_bottom = 0.76
	board_center.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(board_center)

	_board_frame = PanelContainer.new()
	var bf_sb := StyleBoxFlat.new()
	bf_sb.bg_color = Color(0.13, 0.10, 0.09)
	bf_sb.border_color = Color(0.58, 0.46, 0.28)
	bf_sb.set_border_width_all(4)
	bf_sb.set_corner_radius_all(14)
	bf_sb.set_content_margin_all(12)
	bf_sb.shadow_color = Color(0, 0, 0, 0.65)
	bf_sb.shadow_size = 16
	_board_frame.add_theme_stylebox_override("panel", bf_sb)
	board_center.add_child(_board_frame)

	_board_grid = GridContainer.new()
	_board_grid.columns = GameEngine.COLS
	_board_grid.add_theme_constant_override("h_separation", 8)
	_board_grid.add_theme_constant_override("v_separation", 8)
	_board_frame.add_child(_board_grid)

	_tiles.clear()
	for r in GameEngine.ROWS:
		var row_tiles: Array = []
		for c in GameEngine.COLS:
			var tile := BoardTile.new()
			tile.setup(r, c)
			tile.tile_pressed.connect(_on_tile_pressed)
			tile.tile_hovered.connect(_on_tile_hovered)
			_board_grid.add_child(tile)
			row_tiles.append(tile)
		_tiles.append(row_tiles)

	# 4. 보드 위 기물 레이어 (자유로운 이동/돌진 연출을 위해 보드 위에 별도 레이어 배치)
	_token_layer = Control.new()
	_token_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_token_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_token_layer.z_index = 40
	add_child(_token_layer)

	# 5. 하단 플레이어 핸드 (부채꼴)
	_player_hand = HandView.new()
	_player_hand.is_opponent = false
	_player_hand.max_spread_width = 620.0
	_player_hand.anchor_left = 0.14
	_player_hand.anchor_right = 0.86
	_player_hand.anchor_top = 0.72
	_player_hand.anchor_bottom = 1.02
	_player_hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player_hand.z_index = 80
	_player_hand.card_drag_started.connect(_on_hand_card_drag_started)
	_player_hand.card_hovered.connect(_on_hand_card_hovered)
	add_child(_player_hand)

	# 6. 좌측 HUD (턴, 점령 게이지, 새 게임)
	_build_left_hud()

	# 7. 우측 컨트롤 (드로우 더미 3종 + 하스스톤식 턴 종료 버튼)
	_build_right_controls()

	# 8. 타겟팅 화살표 & VFX 레이어 & 턴 배너
	_targeting_arrow = TargetingArrow.new()
	add_child(_targeting_arrow)

	# 2-A) 하스스톤풍 좌측 턴 히스토리 바
	var hist_script := load("res://scripts/ui/TurnHistoryBar.gd") as GDScript
	_history_bar = hist_script.new()
	_history_bar.anchor_left = 0.008
	_history_bar.anchor_right = 0.048
	_history_bar.anchor_top = 0.14
	_history_bar.anchor_bottom = 0.86
	_history_bar.z_index = 260
	add_child(_history_bar)
	_history_bar.attach_tooltip_to(self)

	# 4-① 공격 시 예상 피해 미리보기 배지
	_attack_preview_badge = Label.new()
	_attack_preview_badge.visible = false
	_attack_preview_badge.z_index = 440
	_attack_preview_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_attack_preview_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_attack_preview_badge.add_theme_font_size_override("font_size", 13)
	_attack_preview_badge.add_theme_color_override("font_color", Color(1.0, 0.96, 0.86))
	var ap_sb := StyleBoxFlat.new()
	ap_sb.bg_color = Color(0.14, 0.05, 0.05, 0.94)
	ap_sb.border_color = Color(1.0, 0.36, 0.28, 0.96)
	ap_sb.set_border_width_all(2)
	ap_sb.set_corner_radius_all(8)
	ap_sb.set_content_margin_all(6)
	_attack_preview_badge.add_theme_stylebox_override("normal", ap_sb)
	add_child(_attack_preview_badge)

	_vfx_layer = Control.new()
	_vfx_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vfx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vfx_layer.z_index = 350
	add_child(_vfx_layer)

	vfx_mgr = VfxManager.new()
	add_child(vfx_mgr)

	_build_turn_banner()
	_build_race_select_modal()
	_build_stage7_overlays()


func _build_left_hud() -> void:
	# 좌측 상단: 확대창 (카드 확대 + 키워드 실시간 시연)
	_preview_panel = CardPreviewPanel.new()
	_preview_panel.anchor_left = 0.012
	_preview_panel.anchor_right = 0.198
	_preview_panel.anchor_top = 0.03
	_preview_panel.anchor_bottom = 0.63
	add_child(_preview_panel)

	# 좌측 하단: 턴 + 점령 게이지 바 + 종족 선택 / 항복
	var hud := PanelContainer.new()
	hud.anchor_left = 0.012
	hud.anchor_right = 0.198
	hud.anchor_top = 0.65
	hud.anchor_bottom = 0.97
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.14, 0.10, 0.08, 0.94)
	sb.border_color = Color(0.64, 0.50, 0.28)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(10)
	hud.add_theme_stylebox_override("panel", sb)
	add_child(hud)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	hud.add_child(vbox)

	_turn_label = Label.new()
	_turn_label.text = "턴 1 — 내 턴"
	_turn_label.add_theme_font_size_override("font_size", 14)
	_turn_label.add_theme_color_override("font_color", Color(0.98, 0.86, 0.52))
	vbox.add_child(_turn_label)

	_phase_hint_label = Label.new()
	_phase_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_phase_hint_label.add_theme_font_size_override("font_size", 10)
	_phase_hint_label.add_theme_color_override("font_color", Color(0.84, 0.90, 0.76))
	_phase_hint_label.text = "우측 드로우 더미에서 1장을 뽑으세요."
	vbox.add_child(_phase_hint_label)

	_p1_score_label = Label.new()
	_p1_score_label.text = "P1 (나) 점령: 0 / 9"
	_p1_score_label.add_theme_font_size_override("font_size", 11)
	_p1_score_label.add_theme_color_override("font_color", Color(0.50, 0.82, 1.0))
	vbox.add_child(_p1_score_label)

	_p1_capture_bar = _make_capture_bar(Color(0.24, 0.62, 0.96))
	vbox.add_child(_p1_capture_bar)

	_p2_score_label = Label.new()
	_p2_score_label.text = "P2 (AI) 점령: 0 / 9"
	_p2_score_label.add_theme_font_size_override("font_size", 11)
	_p2_score_label.add_theme_color_override("font_color", Color(1.0, 0.54, 0.46))
	vbox.add_child(_p2_score_label)

	_p2_capture_bar = _make_capture_bar(Color(0.90, 0.30, 0.26))
	vbox.add_child(_p2_capture_bar)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	vbox.add_child(btn_row)

	_new_game_btn = Button.new()
	_new_game_btn.text = "새 게임"
	_new_game_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_game_btn.custom_minimum_size = Vector2(0, 30)
	_new_game_btn.pressed.connect(_open_race_modal)
	btn_row.add_child(_new_game_btn)

	_surrender_btn = Button.new()
	_surrender_btn.text = "항복"
	_surrender_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_surrender_btn.custom_minimum_size = Vector2(0, 30)
	_surrender_btn.modulate = Color(1.0, 0.62, 0.58)
	_surrender_btn.pressed.connect(_on_surrender_pressed)
	btn_row.add_child(_surrender_btn)

	var lobby_btn := Button.new()
	lobby_btn.text = "로비로"
	lobby_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_btn.custom_minimum_size = Vector2(0, 30)
	lobby_btn.pressed.connect(_go_to_lobby)
	btn_row.add_child(lobby_btn)

	_grave_btn = Button.new()
	_grave_btn.text = "묘지 (0 / 0)"
	_grave_btn.custom_minimum_size = Vector2(0, 28)
	_grave_btn.pressed.connect(_open_graveyard_modal)
	vbox.add_child(_grave_btn)


func _make_capture_bar(fill_col: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = GameEngine.WIN_CAPTURE_COUNT
	bar.value = 0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 12)
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.08, 0.07, 0.06)
	bg_sb.border_color = Color(0.42, 0.34, 0.22)
	bg_sb.set_border_width_all(1)
	bg_sb.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg_sb)
	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = fill_col
	fill_sb.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", fill_sb)
	return bar


func _build_right_controls() -> void:
	var panel := VBoxContainer.new()
	panel.anchor_left = 0.81
	panel.anchor_right = 0.98
	panel.anchor_top = 0.16
	panel.anchor_bottom = 0.76
	panel.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_theme_constant_override("separation", 12)
	add_child(panel)

	# 6-1단계: 선택된 기물의 액티브 효과 버튼 컨테이너
	_active_box = VBoxContainer.new()
	_active_box.add_theme_constant_override("separation", 6)
	panel.add_child(_active_box)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 20)
	panel.add_child(spacer)

	# 하스스톤식 턴 종료 버튼
	_end_turn_btn = Button.new()
	_end_turn_btn.text = "턴 종료"
	_end_turn_btn.custom_minimum_size = Vector2(0, 62)
	_end_turn_btn.add_theme_font_size_override("font_size", 18)
	_end_turn_btn.pressed.connect(_on_end_turn_pressed)
	panel.add_child(_end_turn_btn)

	# 5단계: 배속(1x/2x) & 음소거 토글
	var util_row := HBoxContainer.new()
	util_row.add_theme_constant_override("separation", 6)
	panel.add_child(util_row)

	_speed_btn = Button.new()
	_speed_btn.text = "속도 1x"
	_speed_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speed_btn.custom_minimum_size = Vector2(0, 34)
	_speed_btn.pressed.connect(_on_speed_toggled)
	util_row.add_child(_speed_btn)

	_mute_btn = Button.new()
	_mute_btn.text = "소리 ON"
	_mute_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mute_btn.custom_minimum_size = Vector2(0, 34)
	_mute_btn.pressed.connect(_on_mute_toggled)
	util_row.add_child(_mute_btn)

	var gear_btn := Button.new()
	gear_btn.text = "⚙"
	gear_btn.tooltip_text = "환경 설정"
	gear_btn.custom_minimum_size = Vector2(36, 34)
	gear_btn.pressed.connect(func() -> void:
		if _settings_modal != null:
			_settings_modal.open_modal()
	)
	util_row.add_child(gear_btn)

	var sm_script := load("res://scripts/ui/SettingsModal.gd") as GDScript
	_settings_modal = sm_script.new()
	_settings_modal.settings_changed.connect(_apply_profile_settings)
	add_child(_settings_modal)
	_apply_profile_settings()

	_build_draw_turn_overlay()


func _build_draw_turn_overlay() -> void:
	_draw_overlay = ColorRect.new()
	_draw_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw_overlay.color = Color(0.03, 0.02, 0.02, 0.74)
	_draw_overlay.z_index = 460
	_draw_overlay.mouse_filter = Control.MOUSE_FILTER_STOP # 화면 전체 가리고 카드 뭉치만 선택 가능
	_draw_overlay.visible = false
	add_child(_draw_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw_overlay.add_child(center)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 18)
	center.add_child(vbox)

	var title := Label.new()
	title.text = "드로우 턴"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 42)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.44))
	title.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.03, 0.95))
	title.add_theme_constant_override("outline_size", 8)
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "뽑을 카드 뭉치를 선택하세요"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", Color(0.92, 0.88, 0.78))
	vbox.add_child(sub)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 42)
	vbox.add_child(row)

	var pile_specs := [
		{"cat": CardData.Category.UNIT, "label": "유닛", "color": Color(0.94, 0.62, 0.24)},
		{"cat": CardData.Category.BUILDING, "label": "건물", "color": Color(0.46, 0.84, 0.50)},
		{"cat": CardData.Category.MAGIC, "label": "마법", "color": Color(0.56, 0.74, 1.0)},
	]
	var back_tex := CardView._load_tex(CardView.CARD_BACK_ART)

	for sp in pile_specs:
		var cat: CardData.Category = sp["cat"]
		var rim_col: Color = sp["color"]
		var slot := Control.new()
		slot.custom_minimum_size = Vector2(170, 246)
		slot.pivot_offset = Vector2(85, 123)
		slot.mouse_filter = Control.MOUSE_FILTER_STOP
		slot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		row.add_child(slot)

		# 뒤쪽에 겹쳐 쌓인 카드 뭉치 입체 레이어 2장
		for layer_idx in [2, 1]:
			var stack_bg := Panel.new()
			stack_bg.position = Vector2(layer_idx * 5, layer_idx * 5)
			stack_bg.size = Vector2(160, 232)
			stack_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var s_sb := StyleBoxFlat.new()
			s_sb.bg_color = Color(0.16, 0.12, 0.14)
			s_sb.border_color = Color(0.54, 0.42, 0.24)
			s_sb.set_border_width_all(2)
			s_sb.set_corner_radius_all(12)
			stack_bg.add_theme_stylebox_override("panel", s_sb)
			slot.add_child(stack_bg)

		# 최상단 카드 뒷면 패널
		var top_panel := PanelContainer.new()
		top_panel.position = Vector2.ZERO
		top_panel.size = Vector2(160, 232)
		top_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var t_sb := StyleBoxFlat.new()
		t_sb.bg_color = Color(0.20, 0.14, 0.18)
		t_sb.border_color = rim_col
		t_sb.set_border_width_all(4)
		t_sb.set_corner_radius_all(12)
		t_sb.shadow_color = Color(0, 0, 0, 0.65)
		t_sb.shadow_size = 12
		top_panel.add_theme_stylebox_override("panel", t_sb)
		slot.add_child(top_panel)

		var tex_rect := TextureRect.new()
		tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if back_tex != null:
			tex_rect.texture = back_tex
		top_panel.add_child(tex_rect)

		# 종류 리본 (유닛 / 건물 / 마법)
		var type_lbl := Label.new()
		type_lbl.position = Vector2(16, 22)
		type_lbl.custom_minimum_size = Vector2(128, 36)
		type_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		type_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		type_lbl.text = str(sp["label"])
		type_lbl.add_theme_font_size_override("font_size", 22)
		type_lbl.add_theme_color_override("font_color", Color.WHITE)
		type_lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.04, 0.95))
		type_lbl.add_theme_constant_override("outline_size", 5)
		type_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var lbl_sb := StyleBoxFlat.new()
		lbl_sb.bg_color = Color(0.08, 0.06, 0.06, 0.84)
		lbl_sb.border_color = rim_col
		lbl_sb.set_border_width_all(2)
		lbl_sb.set_corner_radius_all(8)
		type_lbl.add_theme_stylebox_override("normal", lbl_sb)
		slot.add_child(type_lbl)

		# 남은 장수 배지
		var count_lbl := Label.new()
		count_lbl.position = Vector2(22, 174)
		count_lbl.custom_minimum_size = Vector2(116, 34)
		count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		count_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		count_lbl.text = "남은 0장"
		count_lbl.add_theme_font_size_override("font_size", 16)
		count_lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72))
		count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var cnt_sb := StyleBoxFlat.new()
		cnt_sb.bg_color = Color(0.08, 0.06, 0.06, 0.86)
		cnt_sb.border_color = Color(0.86, 0.72, 0.36)
		cnt_sb.set_border_width_all(2)
		cnt_sb.set_corner_radius_all(10)
		count_lbl.add_theme_stylebox_override("normal", cnt_sb)
		slot.add_child(count_lbl)

		slot.mouse_entered.connect(func() -> void:
			if engine.get_deck_count(1, cat) > 0:
				var tw := slot.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				tw.tween_property(slot, "scale", Vector2(1.08, 1.08), 0.14)
		)
		slot.mouse_exited.connect(func() -> void:
			var tw := slot.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.tween_property(slot, "scale", Vector2.ONE, 0.14)
		)
		slot.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_on_draw_pile_clicked(cat)
		)

		_draw_piles[cat] = {"root": slot, "count_lbl": count_lbl, "panel": top_panel}


func _build_turn_banner() -> void:
	_banner_panel = PanelContainer.new()
	_banner_panel.anchor_left = 0.25
	_banner_panel.anchor_right = 0.75
	_banner_panel.anchor_top = 0.40
	_banner_panel.anchor_bottom = 0.54
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.z_index = 450
	_banner_panel.visible = false

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.06, 0.06, 0.88)
	sb.border_color = Color(0.95, 0.78, 0.36)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(16)
	_banner_panel.add_theme_stylebox_override("panel", sb)
	add_child(_banner_panel)

	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 32)
	_banner_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.65))
	_banner_panel.add_child(_banner_label)


## ---------------- 드래그 앤 드롭 & 타겟팅 화살표 인터랙션 ----------------

func _can_player_interact() -> bool:
	return not event_player.is_playing and not engine.is_game_over and engine.current_player == 1


func _on_draw_pile_clicked(cat: CardData.Category) -> void:
	if not _can_player_interact() or engine.phase != GameEngine.Phase.DRAW:
		return
	if engine.get_deck_count(1, cat) <= 0:
		_show_warning_notice("주의!: %s 카드 뭉치가 비어 있습니다. 다른 뭉치를 선택하세요." % CardData.CATEGORY_LABEL[cat])
		return
	if _draw_overlay != null:
		_draw_overlay.visible = false
	var events := engine.draw_card(1, cat)
	event_player.enqueue(events)


func _on_end_turn_pressed() -> void:
	if not _can_player_interact() or engine.phase != GameEngine.Phase.PLAY:
		return
	_cancel_drag()
	var events := engine.end_turn()
	if not engine.is_game_over and engine.current_player == 2:
		events.append_array(engine.run_ai_turn(2, _ai_difficulty))
	event_player.enqueue(events)


func _on_surrender_pressed() -> void:
	if engine.is_game_over or event_player.is_playing:
		return
	_cancel_drag()
	var events := engine.surrender(1)
	event_player.enqueue(events)


func _apply_profile_settings() -> void:
	var ps := load("res://scripts/core/ProfileStore.gd") as GDScript
	ps.ensure_loaded()
	_speed_mult = ps.anim_speed
	if _speed_btn != null:
		_speed_btn.text = "속도 %.1fx" % _speed_mult
	if sound_mgr != null:
		sound_mgr.apply_audio_settings(ps.bgm_volume, ps.sfx_volume, ps.muted)
	if _mute_btn != null:
		_mute_btn.text = "음소거" if ps.muted else "소리 ON"


func _on_speed_toggled() -> void:
	_speed_mult = 1.5 if _speed_mult < 1.25 else (2.0 if _speed_mult < 1.75 else 1.0)
	_speed_btn.text = "속도 %.1fx" % _speed_mult
	var ps := load("res://scripts/core/ProfileStore.gd") as GDScript
	ps.anim_speed = _speed_mult
	ps.save_settings()


func _on_mute_toggled() -> void:
	var muted := sound_mgr.toggle_mute()
	_mute_btn.text = "음소거" if muted else "소리 ON"


func _dur(base_sec: float) -> float:
	return base_sec / _speed_mult


func _on_hand_card_hovered(card_view: CardView, is_hovering: bool) -> void:
	if _preview_panel == null:
		return
	if is_hovering and is_instance_valid(card_view):
		_preview_panel.show_card(card_view.card_data, false)
	else:
		_preview_panel.clear_preview()


func _on_hand_card_drag_started(card_view: CardView) -> void:
	if event_player.is_playing or engine.is_game_over:
		return
	if engine.current_player != 1 or engine.phase != GameEngine.Phase.PLAY:
		_show_warning_notice(engine.explain_cannot_play_card(1, card_view.card_data, -1, -1))
		return
	_cancel_drag()
	_drag_mode = DragMode.HAND_CARD
	_dragged_card_view = card_view
	card_view.is_dragging = true
	card_view.z_index = 250

	_valid_play_cells = engine.get_valid_play_cells(1, card_view.card_data)
	if _valid_play_cells.is_empty():
		var reason := engine.explain_cannot_play_card(1, card_view.card_data, -1, -1)
		_cancel_drag()
		_show_warning_notice(reason)
		return
	var is_magic := card_view.card_data.category == CardData.Category.MAGIC
	var is_summon_magic: bool = is_magic and card_view.card_data.meta.get("magic_type", "") == "summon"
	var is_targeted_magic: bool = is_magic and not is_summon_magic
	var is_damage_magic: bool = is_targeted_magic and str(card_view.card_data.meta.get("spell_kind", "damage")) in ["damage", "destroy_damaged_unit", "slaughter_grant", "destroy_building", "eviction_order"]
	var h_type := BoardTile.Highlight.ATTACK if is_damage_magic else BoardTile.Highlight.PLAY_OR_MOVE
	for pos in _valid_play_cells:
		_tiles[pos.x][pos.y].set_highlight(h_type)

	if is_targeted_magic:
		var start := card_view.global_position + card_view.size * 0.5
		_targeting_arrow.begin(start, Color(0.98, 0.30, 0.25) if is_damage_magic else Color(0.28, 0.92, 0.52))


func _on_tile_pressed(cell: Vector2i) -> void:
	if not _pending_target.is_empty():
		return
	var front := _get_front_card_at(cell.x, cell.y)
	if front != null:
		var tok: BoardToken = _tokens_by_id.get(front.id)
		if is_instance_valid(tok):
			_on_token_drag_started(tok)


func _on_tile_hovered(cell: Vector2i, is_hovering: bool) -> void:
	var front := _get_front_card_at(cell.x, cell.y)
	if is_hovering and front != null:
		var tok: BoardToken = _tokens_by_id.get(front.id)
		if is_instance_valid(tok):
			_on_token_hovered(tok, true)
	elif not is_hovering:
		_preview_panel.clear_preview()


func _on_token_drag_started(token: BoardToken) -> void:
	if event_player.is_playing or engine.is_game_over or not _pending_target.is_empty():
		return
	if token.card_data == null:
		return

	# 공존 칸은 아군/적군 모두 클릭 시 뒤집기 버튼(아군은 액티브 버튼 포함) 표시
	_selected_token_id = token.card_data.id
	_rebuild_active_buttons()

	if engine.current_player != 1 or engine.phase != GameEngine.Phase.PLAY:
		if token.card_data.owner == 1:
			_show_warning_notice("주의!: 드로우 단계입니다. 먼저 우측 더미에서 카드를 1장 뽑으세요.")
		return

	if token.card_data.owner != 1:
		return

	if not token.card_data.can_act():
		# 액티브 효과가 있으면 버튼만 쓰면 되므로 경고 생략, 액티브도 없을 때만 이유 안내
		if engine.get_active_specs(token.card_data.id).is_empty() and not engine.is_cell_coexisting(token.grid_pos.x, token.grid_pos.y):
			_show_warning_notice(engine.explain_cannot_board_action(token.card_data.id, -1, -1))
		return

	_cancel_drag()
	_drag_mode = DragMode.BOARD_TOKEN
	_dragged_token = token
	_valid_move_cells = engine.get_valid_moves(token.card_data.id)
	_valid_attack_cells = engine.get_valid_attacks(token.card_data.id)
	var atk_range_cells := engine.get_attack_range_cells(token.card_data.id)

	for pos in _valid_move_cells:
		_tiles[pos.x][pos.y].set_highlight(BoardTile.Highlight.PLAY_OR_MOVE)
	for pos in atk_range_cells:
		_tiles[pos.x][pos.y].set_attack_range_preview(true, false)
	for pos in _valid_attack_cells:
		_tiles[pos.x][pos.y].set_highlight(BoardTile.Highlight.ATTACK)

	_targeting_arrow.begin(token.get_center_global(), Color(0.28, 0.94, 0.48))


func _input(event: InputEvent) -> void:
	if _warn_modal != null and _warn_modal.visible:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_cancel_pending_target()
		_cancel_drag()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_cancel_pending_target()
		_cancel_drag()
		return

	# 액티브 / 2단계 마법 타겟 클릭 모드 처리 (단일 진입점 + 이벤트 소비로 이중 호출 원천 차단)
	if not _pending_target.is_empty():
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var cell := _get_tile_under_global_pos(get_global_mouse_position())
			if cell != Vector2i(-1, -1):
				get_viewport().set_input_as_handled()
				_handle_pending_target_click(cell)
		return

	if _drag_mode == DragMode.NONE:
		return

	if event is InputEventMouseMotion:
		var mpos := get_global_mouse_position()
		var hover_cell := _get_tile_under_global_pos(mpos)

		if _drag_mode == DragMode.HAND_CARD and is_instance_valid(_dragged_card_view):
			var is_targeted_magic: bool = _dragged_card_view.card_data.category == CardData.Category.MAGIC \
				and _dragged_card_view.card_data.meta.get("magic_type", "") != "summon"
			if is_targeted_magic:
				var is_dmg: bool = _dragged_card_view.card_data.meta.get("spell_kind", "damage") == "damage"
				_targeting_arrow.update_target(mpos, Color(0.98, 0.28, 0.24) if is_dmg else Color(0.28, 0.95, 0.52))
			else:
				_dragged_card_view.global_position = mpos - _dragged_card_view.size * 0.5
				_dragged_card_view.rotation = 0.0
				_dragged_card_view.scale = Vector2(0.85, 0.85)
		elif _drag_mode == DragMode.BOARD_TOKEN:
			var is_atk_hover := _valid_attack_cells.has(hover_cell)
			var col := Color(0.98, 0.28, 0.24) if is_atk_hover else Color(0.28, 0.95, 0.52)
			_targeting_arrow.update_target(mpos, col)
			_update_attack_preview_badge(hover_cell, is_atk_hover)

	elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var drop_cell := _get_tile_under_global_pos(get_global_mouse_position())
		_finish_drag(drop_cell)


func _finish_drag(drop_cell: Vector2i) -> void:
	var events: Array[GameEvent] = []
	var warn_msg := ""

	if _drag_mode == DragMode.HAND_CARD and is_instance_valid(_dragged_card_view):
		var card := _dragged_card_view.card_data
		if drop_cell != Vector2i(-1, -1):
			if _valid_play_cells.has(drop_cell):
				if card.category == CardData.Category.MAGIC and bool(card.meta.get("two_step", false)):
					_cancel_drag()
					var s_kind: String = str(card.meta.get("spell_kind", ""))
					var step2_hint := "2단계: 스탯을 받을 아군 유닛을 클릭하세요 (우클릭: 취소)" if s_kind == "tree_sacrifice" \
						else "2단계: ATK 버프를 받을 아군 유닛을 클릭하세요 (우클릭: 취소)"
					_begin_pending_target({
						"kind": "spell2",
						"card_id": card.id,
						"t1": drop_cell,
						"valid_cells": engine.get_valid_second_targets(1, card),
						"hint": step2_hint,
						"highlight": BoardTile.Highlight.PLAY_OR_MOVE,
					})
					return
				events = engine.play_card(1, card.id, drop_cell.x, drop_cell.y)
			else:
				warn_msg = engine.explain_cannot_play_card(1, card, drop_cell.x, drop_cell.y)
	elif _drag_mode == DragMode.BOARD_TOKEN and is_instance_valid(_dragged_token):
		var cid := _dragged_token.card_data.id
		var orig_pos := _dragged_token.grid_pos
		if drop_cell != Vector2i(-1, -1) and drop_cell != orig_pos:
			if _valid_attack_cells.has(drop_cell):
				events = engine.attack_piece(cid, drop_cell.x, drop_cell.y)
			elif _valid_move_cells.has(drop_cell):
				events = engine.move_piece(cid, drop_cell.x, drop_cell.y)
			else:
				warn_msg = engine.explain_cannot_board_action(cid, drop_cell.x, drop_cell.y)

	_cancel_drag()
	if warn_msg != "":
		_show_warning_notice(warn_msg)
	if not events.is_empty():
		event_player.enqueue(events)


func _cancel_drag() -> void:
	if is_instance_valid(_dragged_card_view):
		_dragged_card_view.is_dragging = false
		_dragged_card_view.animate_to_rest(0.18)
	_dragged_card_view = null
	_dragged_token = null
	_drag_mode = DragMode.NONE
	_valid_play_cells.clear()
	_valid_move_cells.clear()
	_valid_attack_cells.clear()
	_targeting_arrow.stop()
	if _attack_preview_badge != null:
		_attack_preview_badge.visible = false
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			_tiles[r][c].set_highlight(BoardTile.Highlight.NONE)
			_tiles[r][c].set_attack_range_preview(false)


func _get_tile_under_global_pos(gpos: Vector2) -> Vector2i:
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			var tile: BoardTile = _tiles[r][c]
			if tile.get_global_rect().has_point(gpos):
				return Vector2i(r, c)
	return Vector2i(-1, -1)


## ---------------- 2단계: 비동기 이벤트 큐 연출 핸들러 ----------------

func _on_playback_started() -> void:
	_refresh_controls_state()


func _on_playback_finished() -> void:
	_sync_all_board_visuals()
	_refresh_controls_state()


func _handle_event(ev: GameEvent) -> void:
	match ev.type:
		GameEvent.Type.GAME_START:
			var db := load("res://scripts/core/CardDatabase.gd") as GDScript
			var r1_id := str(ev.payload.get("p1_race", "slaughter_orc"))
			var r2_id := str(ev.payload.get("p2_race", "treelord_elf"))
			if _theme_layer != null:
				_theme_layer.set_races(r1_id, r2_id)
			if _history_bar != null:
				_history_bar.clear_history()
			var r1: String = db.get_race_label(r1_id)
			var r2: String = db.get_race_label(r2_id)
			sound_mgr.play_sfx("turn_start", 0.02)
			await _show_vs_intro(r1, r2)

		GameEvent.Type.TURN_START:
			var p: int = ev.payload["player"]
			var t: int = ev.payload["turn"]
			_turn_label.text = "턴 %d — %s" % [t, "내 턴" if p == 1 else "상대 턴 (AI)"]
			if _history_bar != null:
				_history_bar.start_turn(t, p)
			sound_mgr.play_sfx("turn_start", 0.03)
			await _show_banner("내 턴!" if p == 1 else "상대 턴", _dur(0.50))

		GameEvent.Type.PHASE_CHANGE:
			_refresh_controls_state()

		GameEvent.Type.DRAW_CARD:
			var p: int = ev.payload["player"]
			var card: CardData = ev.payload["card"]
			var is_init: bool = ev.payload.get("initial", false)
			var spawn_pos := Vector2(size.x * 0.5, size.y * 0.45) if p == 1 else Vector2(size.x * 0.85, 40)
			if p == 1 and _draw_piles.has(card.category):
				var pile_root: Control = _draw_piles[card.category]["root"]
				spawn_pos = pile_root.global_position
			sound_mgr.play_sfx("card_draw", 0.08, -2.0 if is_init else 0.0)
			if p == 1:
				_player_hand.add_card_animated(card, spawn_pos)
			else:
				_opponent_hand.add_card_animated(card, spawn_pos)
			_update_deck_counts()
			await get_tree().create_timer(_dur(0.09 if is_init else 0.22)).timeout

		GameEvent.Type.SUMMON:
			var p: int = ev.payload["player"]
			var card: CardData = ev.payload["card"]
			var r: int = ev.payload["r"]
			var c: int = ev.payload["c"]
			var is_meat_drop: bool = bool(ev.payload.get("is_meat", false))
			if p == 1:
				_player_hand.remove_card_by_id(card.id)
			else:
				_opponent_hand.remove_card_by_id(card.id)
			var tok := _spawn_token(card, Vector2i(r, c))
			var tile_center: Vector2 = _tiles[r][c].get_center_global()
			if bool(ev.payload.get("emerald_wave", false)):
				_trigger_emerald_wave()
			if is_meat_drop:
				# 도살: 고기가 위에서 묵직하게 떨어지고 고기와 보드 모두 출렁임
				sound_mgr.play_sfx("attack_hit", 0.04, 1.0)
				vfx_mgr.spawn_summon_ring(tile_center, Color(0.86, 0.14, 0.14))
				vfx_mgr.shake_control(_board_frame, 9.5, _dur(0.24))
				await tok.play_drop_bounce()
			else:
				sound_mgr.play_sfx("card_summon", 0.06)
				vfx_mgr.spawn_summon_ring(tile_center, card.get_race_color().lightened(0.2))
				vfx_mgr.shake_control(_board_frame, 5.5, _dur(0.16))
				await tok.play_summon_anim()
			_push_history("✦", "[%s] %s 소환 (%d,%d)" % ["P1" if p == 1 else "P2", card.name, r + 1, c + 1], card.get_race_color())

		GameEvent.Type.SPELL_CAST:
			var p: int = ev.payload["player"]
			var card: CardData = ev.payload["card"]
			var tr: int = ev.payload["target_r"]
			var tc: int = ev.payload["target_c"]
			var kind: String = str(ev.payload.get("spell_kind", "damage"))
			var fx_tag: String = str(ev.payload.get("fx_tag", ""))
			if p == 1:
				_player_hand.remove_card_by_id(card.id)
			else:
				_opponent_hand.remove_card_by_id(card.id)
			var target_pos: Vector2 = _tiles[tr][tc].get_center_global()
			if fx_tag == "hook_execute":
				# 갈고리 처형: 녹슨 갈고리 발사 → 톱니바퀴 소리 + 끌어당김 → 붉은 물감 잔상 + 푸슉!
				var fr: int = int(ev.payload.get("from_r", tr))
				var fc: int = int(ev.payload.get("from_c", tc))
				var from_pos: Vector2 = _tiles[fr][fc].get_center_global()
				var victim_card := engine.get_card_at(tr, tc)
				var victim_tok: BoardToken = null
				for tid in _tokens_by_id.keys():
					var t: BoardToken = _tokens_by_id[tid]
					if is_instance_valid(t) and t.grid_pos == Vector2i(tr, tc):
						victim_tok = t
						break
				FloatingText.spawn(_vfx_layer, target_pos + Vector2(0, -26), "갈고리 처형!", Color(0.98, 0.22, 0.22), 24)
				vfx_mgr.shake_control(_board_frame, 10.0, _dur(0.24))
				await vfx_mgr.play_hook_execute(from_pos, target_pos, victim_tok, sound_mgr)
				_push_history("⛓", "%s → 갈고리 처형 (%d,%d)" % [card.name, tr + 1, tc + 1], Color(0.92, 0.16, 0.16))
			else:
				var from_pos := Vector2(size.x * 0.5, size.y * 0.85 if p == 1 else size.y * 0.12)
				sound_mgr.play_sfx("magic_cast", 0.05)
				FloatingText.spawn(_vfx_layer, target_pos + Vector2(0, -24), card.name, Color(0.72, 0.86, 1.0), 20)
				var proj_col := Color(0.32, 0.96, 0.54) if kind == "heal" else Color(0.92, 0.42, 1.0)
				await vfx_mgr.play_projectile(from_pos, target_pos, proj_col, _dur(0.24))
				_push_history("⚡", "[%s] 마법: %s" % ["P1" if p == 1 else "P2", card.name], Color(0.72, 0.52, 0.98))

		GameEvent.Type.MOVE:
			var card: CardData = ev.payload["card"]
			var to_r: int = ev.payload["to_r"]
			var to_c: int = ev.payload["to_c"]
			var fx_tag: String = str(ev.payload.get("fx_tag", ""))
			var tok: BoardToken = _tokens_by_id.get(card.id)
			if is_instance_valid(tok):
				sound_mgr.play_sfx("card_draw", 0.06, -4.0)
				tok.grid_pos = Vector2i(to_r, to_c)
				var dest := _get_token_slot_global_pos(to_r, to_c, card.category)
				if fx_tag == "housing_enter":
					# 트리로드 엘프 수용: 나무가 공중에 살짝 뜨며 엘프 유닛이 그 밑으로 진입
					var tree_id: int = int(ev.payload.get("host_tree_id", -1))
					var tree_tok: BoardToken = _tokens_by_id.get(tree_id)
					if is_instance_valid(tree_tok):
						tree_tok.play_housing_lift()
					tok.z_index = 35
					var tw := tok.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
					tw.tween_property(tok, "global_position", dest, _dur(0.24))
					await tw.finished
					await get_tree().create_timer(_dur(0.14)).timeout
				else:
					var tw := tok.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
					tw.tween_property(tok, "global_position", dest, _dur(0.22))
					await tw.finished

		GameEvent.Type.ATTACK:
			var attacker: CardData = ev.payload["attacker"]
			var defender: CardData = ev.payload.get("defender", null)
			var from_r: int = ev.payload["from_r"]
			var from_c: int = ev.payload["from_c"]
			var to_r: int = ev.payload["to_r"]
			var to_c: int = ev.payload["to_c"]
			var is_effect_dmg: bool = bool(ev.payload.get("is_effect_damage", false))
			var tok: BoardToken = _tokens_by_id.get(attacker.id)
			var target_pos: Vector2 = _tiles[to_r][to_c].get_center_global()
			if is_effect_dmg:
				var from_pos: Vector2 = _tiles[from_r][from_c].get_center_global()
				sound_mgr.play_sfx("magic_cast", 0.07)
				await vfx_mgr.play_projectile(from_pos, target_pos, Color(0.88, 0.44, 1.0), _dur(0.22))
			elif is_instance_valid(tok):
				await tok.play_attack_lunge(target_pos)
				# 1-A 묵직한 타격감: 충돌 직후 짧은 히트스톱
				await get_tree().create_timer(_dur(0.05)).timeout
			var def_name := defender.name if defender != null else "대상"
			_push_history("⚔", "%s → %s 공격" % [attacker.name, def_name], Color(0.96, 0.46, 0.24))

		GameEvent.Type.DAMAGE:
			var card: CardData = ev.payload["card"]
			var def_absorbed: int = int(ev.payload.get("def_absorbed", 0))
			var hp_lost: int = int(ev.payload.get("hp_lost", ev.payload.get("amount", 0)))
			var is_effect_dmg: bool = bool(ev.payload.get("is_effect_damage", false))
			var r: int = ev.payload["r"]
			var c: int = ev.payload["c"]
			var center: Vector2 = _tiles[r][c].get_center_global()
			if def_absorbed > 0:
				sound_mgr.play_sfx("shield_block", 0.06)
				vfx_mgr.spawn_shield_burst(center)
				FloatingText.spawn(_vfx_layer, center + Vector2(0, -18), "DEF -%d" % def_absorbed, Color(0.42, 0.78, 1.0), 22)
			if hp_lost > 0:
				sound_mgr.play_sfx("attack_hit", 0.07)
				vfx_mgr.spawn_hit_burst(center, is_effect_dmg)
				var col := Color(0.92, 0.48, 1.0) if is_effect_dmg else Color(1.0, 0.26, 0.22)
				FloatingText.spawn(_vfx_layer, center + Vector2(0, 8), "-%d" % hp_lost, col, 32 if hp_lost >= 4 else 28)
			# 1-A 묵직한 타격감: 고피해(4+) 시 화면 플래시 + 강한 보드 흔들림
			if hp_lost + def_absorbed >= 4:
				vfx_mgr.play_screen_flash(Color(1.0, 0.24, 0.16), 0.22, 0.16)
			var shake_str := minf(16.0, 6.0 + float(hp_lost) * 2.6 + float(def_absorbed) * 1.0)
			vfx_mgr.shake_control(_board_frame, shake_str, _dur(0.22))
			var tok: BoardToken = _tokens_by_id.get(card.id)
			if is_instance_valid(tok):
				tok.refresh(engine.current_player == 1)
				await tok.play_hit_shake()

		GameEvent.Type.HEAL:
			var card: CardData = ev.payload["card"]
			var amount: int = ev.payload["amount"]
			var r: int = ev.payload["r"]
			var c: int = ev.payload["c"]
			var fx_tag: String = str(ev.payload.get("fx_tag", ""))
			var center: Vector2 = _tiles[r][c].get_center_global()
			if bool(ev.payload.get("emerald_wave", false)):
				_trigger_emerald_wave()
			var tok: BoardToken = _tokens_by_id.get(card.id)
			if fx_tag == "lifesteal_bite":
				# 흡혈(흡수): 맹수의 붉은 이빨 물어뜯는 모션 + 붉은 스탯 번뜩임
				sound_mgr.play_sfx("bite_crunch", 0.06, 1.5)
				await vfx_mgr.play_fang_bite(center)
				FloatingText.spawn(_vfx_layer, center, "흡혈 +%d" % amount, Color(1.0, 0.24, 0.28), 26)
				if is_instance_valid(tok):
					tok.refresh(engine.current_player == 1)
					tok.play_stat_buff_flash("hp", Color(1.0, 0.22, 0.22))
			else:
				sound_mgr.play_sfx("heal", 0.03)
				vfx_mgr.spawn_heal_burst(center)
				FloatingText.spawn(_vfx_layer, center, "회복 +%d" % amount, Color(0.32, 0.98, 0.50), 26)
				if is_instance_valid(tok):
					tok.refresh(engine.current_player == 1)
					tok.play_stat_buff_flash("hp", Color(0.36, 1.0, 0.52))
				await get_tree().create_timer(_dur(0.22)).timeout

		GameEvent.Type.BUFF:
			var card: CardData = ev.payload["card"]
			var stat: String = str(ev.payload.get("stat", "atk"))
			var amount: int = int(ev.payload.get("amount", 0))
			var r: int = ev.payload["r"]
			var c: int = ev.payload["c"]
			var fx_tag: String = str(ev.payload.get("fx_tag", ""))
			var center: Vector2 = _tiles[r][c].get_center_global()
			if bool(ev.payload.get("emerald_wave", false)):
				_trigger_emerald_wave()
			var label := "ATK +%d" % amount
			match stat:
				"max_hp": label = "최대HP +%d" % amount
				"def": label = "DEF +%d" % amount
				"action": label = "행동력 +%d" % amount
				"return": label = "귀환 부여!"
				"eviction": label = "퇴거명령 예약!"
			var tok: BoardToken = _tokens_by_id.get(card.id)
			if fx_tag == "dismantle_bite":
				# 해체: 맹수의 붉은 이빨 물어뜯는 모션 + 숫자가 붉은색으로 번뜩였다 사라짐
				sound_mgr.play_sfx("bite_crunch", 0.05, 2.0)
				await vfx_mgr.play_fang_bite(center)
				FloatingText.spawn(_vfx_layer, center, label, Color(1.0, 0.22, 0.24), 26)
				if is_instance_valid(tok):
					tok.refresh(engine.current_player == 1)
					tok.play_stat_buff_flash(stat, Color(1.0, 0.20, 0.22))
			else:
				sound_mgr.play_sfx("heal", 0.08)
				vfx_mgr.spawn_summon_ring(center, Color(1.0, 0.82, 0.28))
				FloatingText.spawn(_vfx_layer, center, label, Color(1.0, 0.86, 0.34), 24)
				if is_instance_valid(tok):
					tok.refresh(engine.current_player == 1)
					tok.play_stat_buff_flash(stat, Color(1.0, 0.86, 0.34))
				await get_tree().create_timer(_dur(0.24)).timeout
			_push_history("▲", "%s %s" % [card.name, label], Color(1.0, 0.80, 0.28))

		GameEvent.Type.GROW:
			var card: CardData = ev.payload["card"]
			var stage: int = int(ev.payload.get("stage", 2))
			var r: int = ev.payload["r"]
			var c: int = ev.payload["c"]
			var center: Vector2 = _tiles[r][c].get_center_global()
			sound_mgr.play_sfx("emerald_chime", 0.05, 0.5)
			FloatingText.spawn(_vfx_layer, center + Vector2(0, -16), "고목 성장!" if stage >= 3 else "묘목 성장!", Color(0.66, 1.0, 0.74), 24)
			var tok: BoardToken = _tokens_by_id.get(card.id)
			if is_instance_valid(tok):
				tok.refresh(engine.current_player == 1)
			await vfx_mgr.play_tree_growth_vortex(center)

		GameEvent.Type.PROMOTE:
			var card: CardData = ev.payload["card"]
			var r: int = ev.payload["r"]
			var c: int = ev.payload["c"]
			var tok := _spawn_token(card, Vector2i(r, c))
			var center: Vector2 = _tiles[r][c].get_center_global()
			sound_mgr.play_sfx("victory", 0.0)
			if card.race == "treelord_elf":
				_trigger_emerald_wave()
			vfx_mgr.spawn_summon_ring(center, Color(1.0, 0.84, 0.24))
			vfx_mgr.play_screen_flash(Color(1.0, 0.86, 0.34), 0.26, 0.24)
			vfx_mgr.shake_control(_board_frame, 14.0, _dur(0.32))
			await tok.play_summon_anim()
			await _show_hero_cutin(card)
			_push_history("★", "영웅 프로모션: %s!" % card.name, Color(1.0, 0.84, 0.28))

		GameEvent.Type.DESTROY:
			var card: CardData = ev.payload["card"]
			var r: int = ev.payload["r"]
			var c: int = ev.payload["c"]
			var fx_tag: String = str(ev.payload.get("fx_tag", ""))
			var center: Vector2 = _tiles[r][c].get_center_global()
			var tok: BoardToken = _tokens_by_id.get(card.id)
			_tokens_by_id.erase(card.id)

			if fx_tag in ["slaughter_cleaver", "dismantle_cleaver"]:
				# 도살 / 해체: 푸줏간 고기 식칼이 내려찍고 들어올리는 모션과 함께 카드 사라짐
				sound_mgr.play_sfx("cleaver_chop", 0.04, 2.5)
				vfx_mgr.shake_control(_board_frame, 12.0, _dur(0.24))
				var on_lift := func() -> void:
					if is_instance_valid(tok):
						tok.play_destroy_anim()
				await vfx_mgr.play_cleaver_chop(center, on_lift)
			elif fx_tag == "dwarf_hammer_smash":
				# 드워프 건물 파괴: 거대한 망치가 카드를 완전히 덮고 강타 + 톱니바퀴·나사 비산
				vfx_mgr.shake_control(_board_frame, 15.0, _dur(0.30))
				await vfx_mgr.play_dwarf_hammer_smash(center, sound_mgr)
				if is_instance_valid(tok):
					await tok.play_destroy_anim()
			elif fx_tag == "hook_splatter":
				# 갈고리 처형 종료: 이미 끌어당겨져 붉은 물감 잔상과 함께 사라짐
				if is_instance_valid(tok):
					await tok.play_destroy_anim()
			else:
				sound_mgr.play_sfx("destroy", 0.06)
				vfx_mgr.spawn_destroy_burst(center)
				vfx_mgr.shake_control(_board_frame, 11.5, _dur(0.24))
				if is_instance_valid(tok):
					await tok.play_destroy_anim()
			_push_history("💀", "%s 파괴" % card.name, Color(0.86, 0.24, 0.24))

		GameEvent.Type.CAPTURE_UPDATE:
			var p1: int = ev.payload["p1"]
			var p2: int = ev.payload["p2"]
			var goal: int = ev.payload["goal"]
			_p1_score_label.text = "P1 (나) 점령: %d / %d" % [p1, goal]
			_p2_score_label.text = "P2 (AI) 점령: %d / %d" % [p2, goal]
			if _p1_capture_bar != null:
				_p1_capture_bar.max_value = goal
				_p1_capture_bar.value = p1
			if _p2_capture_bar != null:
				_p2_capture_bar.max_value = goal
				_p2_capture_bar.value = p2
			_sync_tile_owners()

		GameEvent.Type.GAME_OVER:
			var w: int = ev.payload["winner"]
			var reason: String = str(ev.payload.get("reason", ""))
			if _history_bar != null:
				_history_bar.end_current_turn()
			var ps := load("res://scripts/core/ProfileStore.gd") as GDScript
			ps.record_match(_p1_race_pick, _p2_race_pick, w, _ai_difficulty, engine.turn_number)
			var msg := "무승부!" if w == -1 else ("승리!" if w == 1 else "패배...")
			if reason == "surrender":
				msg = "상대 항복 — 승리!" if w == 1 else "항복 — 패배..."
			if w == 1:
				sound_mgr.play_sfx("victory", 0.0)
			else:
				sound_mgr.play_sfx("destroy", 0.0)
			await _show_banner(msg, _dur(1.1))
			_show_result_modal(w, reason)


func _spawn_token(card: CardData, grid_pos: Vector2i) -> BoardToken:
	var tok := BoardToken.new()
	tok.setup(card, grid_pos)
	tok.token_drag_started.connect(_on_token_drag_started)
	tok.token_hovered.connect(_on_token_hovered)
	_token_layer.add_child(tok)
	tok.global_position = _get_token_slot_global_pos(grid_pos.x, grid_pos.y, card.category)
	tok.refresh(engine.current_player == 1)
	_tokens_by_id[card.id] = tok
	return tok


func _on_token_hovered(token: BoardToken, is_hovering: bool) -> void:
	if _preview_panel == null:
		return
	if is_hovering and is_instance_valid(token) and token.card_data != null:
		var r := token.grid_pos.x
		var c := token.grid_pos.y
		var co_mode := engine.get_coexist_mode(r, c)
		var partner: CardData = null
		if co_mode != "":
			partner = engine.get_building_at(r, c) if token.card_data.category == CardData.Category.UNIT else engine.get_unit_at(r, c)
		_preview_panel.show_card(token.card_data, true, partner, co_mode)
	else:
		_preview_panel.clear_preview()


func _build_race_select_modal() -> void:
	_race_modal_backdrop = ColorRect.new()
	_race_modal_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_race_modal_backdrop.color = Color(0.03, 0.02, 0.02, 0.72)
	_race_modal_backdrop.z_index = 500
	_race_modal_backdrop.visible = false
	add_child(_race_modal_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_race_modal_backdrop.add_child(center)

	var box := PanelContainer.new()
	box.custom_minimum_size = Vector2(460, 320)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.15, 0.11, 0.09)
	sb.border_color = Color(0.84, 0.66, 0.34)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(16)
	sb.set_content_margin_all(20)
	box.add_theme_stylebox_override("panel", sb)
	center.add_child(box)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	box.add_child(vbox)

	var title := Label.new()
	title.text = "대전 설정 — 종족 선택"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.98, 0.86, 0.52))
	vbox.add_child(title)

	var db := load("res://scripts/core/CardDatabase.gd") as GDScript
	var race_keys: Array = db.get_race_ids()

	var p1_lbl := Label.new()
	p1_lbl.text = "P1 (나) 종족"
	p1_lbl.add_theme_color_override("font_color", Color(0.54, 0.84, 1.0))
	vbox.add_child(p1_lbl)

	var p1_row := HBoxContainer.new()
	p1_row.add_theme_constant_override("separation", 8)
	vbox.add_child(p1_row)
	for rk in race_keys:
		var b := Button.new()
		b.text = db.get_race_label(rk)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 40)
		b.pressed.connect(func() -> void:
			_p1_race_pick = rk
			_refresh_race_modal_buttons()
		)
		p1_row.add_child(b)
		_p1_race_btns[rk] = b

	var p2_lbl := Label.new()
	p2_lbl.text = "P2 (AI) 종족"
	p2_lbl.add_theme_color_override("font_color", Color(1.0, 0.56, 0.48))
	vbox.add_child(p2_lbl)

	var p2_row := HBoxContainer.new()
	p2_row.add_theme_constant_override("separation", 8)
	vbox.add_child(p2_row)
	for rk in race_keys:
		var b := Button.new()
		b.text = db.get_race_label(rk)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 40)
		b.pressed.connect(func() -> void:
			_p2_race_pick = rk
			_refresh_race_modal_buttons()
		)
		p2_row.add_child(b)
		_p2_race_btns[rk] = b

	var diff_lbl := Label.new()
	diff_lbl.text = "AI 난이도"
	diff_lbl.add_theme_color_override("font_color", Color(0.95, 0.86, 0.56))
	vbox.add_child(diff_lbl)

	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 8)
	vbox.add_child(diff_row)
	for pair in [["easy", "하"], ["normal", "중"], ["hard", "상"]]:
		var dk: String = pair[0]
		var dl: String = pair[1]
		var db_btn := Button.new()
		db_btn.text = dl
		db_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		db_btn.custom_minimum_size = Vector2(0, 38)
		db_btn.pressed.connect(func() -> void:
			_ai_difficulty = dk
			_refresh_race_modal_buttons()
		)
		diff_row.add_child(db_btn)
		_ai_diff_btns[dk] = db_btn

	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 10)
	vbox.add_child(action_row)

	var cancel_btn := Button.new()
	cancel_btn.text = "닫기"
	cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel_btn.custom_minimum_size = Vector2(0, 44)
	cancel_btn.pressed.connect(func() -> void: _race_modal_backdrop.visible = false)
	action_row.add_child(cancel_btn)

	var start_btn := Button.new()
	start_btn.text = "대전 시작"
	start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_btn.custom_minimum_size = Vector2(0, 44)
	start_btn.pressed.connect(func() -> void:
		var sess := load("res://scripts/core/GameSession.gd") as GDScript
		sess.p1_race = _p1_race_pick
		sess.p2_race = _p2_race_pick
		sess.ai_difficulty = _ai_difficulty
		_race_modal_backdrop.visible = false
		_start_match()
	)
	action_row.add_child(start_btn)
	_refresh_race_modal_buttons()


func _open_race_modal() -> void:
	_refresh_race_modal_buttons()
	_race_modal_backdrop.visible = true


func _go_to_lobby() -> void:
	var sess := load("res://scripts/core/GameSession.gd") as GDScript
	sess.p1_race = _p1_race_pick
	sess.p2_race = _p2_race_pick
	sess.ai_difficulty = _ai_difficulty
	get_tree().change_scene_to_file(sess.SCENE_MAIN_MENU)


func _refresh_race_modal_buttons() -> void:
	for rk in _p1_race_btns.keys():
		var b: Button = _p1_race_btns[rk]
		b.modulate = Color(0.65, 1.15, 0.72) if rk == _p1_race_pick else Color(0.75, 0.75, 0.78)
	for rk in _p2_race_btns.keys():
		var b: Button = _p2_race_btns[rk]
		b.modulate = Color(1.15, 0.72, 0.65) if rk == _p2_race_pick else Color(0.75, 0.75, 0.78)
	for dk in _ai_diff_btns.keys():
		var b: Button = _ai_diff_btns[dk]
		b.modulate = Color(1.15, 0.98, 0.58) if dk == _ai_difficulty else Color(0.75, 0.75, 0.78)


func _get_token_slot_global_pos(r: int, c: int, _cat: CardData.Category) -> Vector2:
	var center: Vector2 = _tiles[r][c].get_center_global()
	return center - BoardToken.TOKEN_SIZE * 0.5


func _get_front_card_at(r: int, c: int) -> CardData:
	var primary := engine.get_card_at(r, c)
	if not engine.is_cell_coexisting(r, c):
		return primary
	var is_flipped: bool = bool(_flipped_cells.get(Vector2i(r, c), false))
	if not is_flipped:
		return primary
	return engine.get_building_at(r, c) if primary.category == CardData.Category.UNIT else engine.get_unit_at(r, c)


func _sync_tile_owners() -> void:
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			_tiles[r][c].set_owner_visual(engine.get_cell_owner(r, c))


func _sync_all_board_visuals() -> void:
	_sync_tile_owners()
	# 더 이상 공존하지 않는 칸의 뒤집기 상태 정리
	for cell_pos in _flipped_cells.keys().duplicate():
		if not engine.is_cell_coexisting(cell_pos.x, cell_pos.y):
			_flipped_cells.erase(cell_pos)

	var is_p1_turn := engine.current_player == 1 and engine.phase == GameEngine.Phase.PLAY and not engine.is_game_over
	for tid in _tokens_by_id.keys():
		var tok: BoardToken = _tokens_by_id[tid]
		if is_instance_valid(tok) and tok.card_data != null:
			var r := tok.grid_pos.x
			var c := tok.grid_pos.y
			var co_mode := engine.get_coexist_mode(r, c)
			var front_card := _get_front_card_at(r, c)
			var is_visible_face := (co_mode == "") or (front_card == tok.card_data)
			tok.visible = is_visible_face
			tok.scale = Vector2.ONE
			tok.z_index = 42 if is_visible_face else 38
			tok.global_position = _get_token_slot_global_pos(r, c, tok.card_data.category)

			var has_act := is_p1_turn and not engine.get_active_specs(tid).is_empty()
			tok.refresh(is_p1_turn, has_act)
			var is_flipped: bool = bool(_flipped_cells.get(Vector2i(r, c), false))
			tok.set_coexist_badge(co_mode, is_flipped)
			var partner_c: CardData = null
			if co_mode != "":
				partner_c = engine.get_unit_at(r, c) if tok.card_data.category == CardData.Category.BUILDING else engine.get_building_at(r, c)
			tok.set_coexist_partner(partner_c, co_mode)
	_rebuild_active_buttons()


func _trigger_emerald_wave() -> void:
	sound_mgr.play_sfx("emerald_chime", 0.04, 1.0)
	var board_center := _board_frame.global_position + _board_frame.size * 0.5
	vfx_mgr.play_emerald_wave(board_center, maxf(_board_frame.size.x, _board_frame.size.y) * 0.85)


func _push_history(icon_text: String, summary: String, border_col: Color) -> void:
	if _history_bar != null:
		_history_bar.push_entry(icon_text, summary, border_col)


func _update_attack_preview_badge(hover_cell: Vector2i, is_atk_hover: bool) -> void:
	if _attack_preview_badge == null:
		return
	if not is_atk_hover or not is_instance_valid(_dragged_token) or hover_cell == Vector2i(-1, -1):
		_attack_preview_badge.visible = false
		return
	var attacker := _dragged_token.card_data
	var defender := engine.get_card_at(hover_cell.x, hover_cell.y)
	if attacker == null or defender == null:
		_attack_preview_badge.visible = false
		return

	var is_effect_dmg := attacker.category == CardData.Category.UNIT and attacker.behavior == "mage"
	var total_dmg := attacker.atk + attacker.pending_attack_boost
	if defender.category == CardData.Category.BUILDING:
		total_dmg += int(attacker.meta.get("demolition", 0))

	var def_after := defender.defense if is_effect_dmg else maxi(0, defender.defense - total_dmg)
	var hp_dmg := total_dmg if is_effect_dmg else maxi(0, total_dmg - defender.defense)
	var hp_after := maxi(0, defender.hp - hp_dmg)

	if hp_after <= 0:
		_attack_preview_badge.text = "💀 처치! (%d 피해)" % total_dmg
	elif defender.defense > 0 and not is_effect_dmg:
		_attack_preview_badge.text = "DEF %d→%d  |  HP %d→%d" % [defender.defense, def_after, defender.hp, hp_after]
	else:
		_attack_preview_badge.text = "HP %d → %d (-%d)" % [defender.hp, hp_after, hp_dmg]

	_attack_preview_badge.visible = true
	var center: Vector2 = _tiles[hover_cell.x][hover_cell.y].get_center_global()
	_attack_preview_badge.global_position = center + Vector2(-_attack_preview_badge.size.x * 0.5, -72.0)


func _rebuild_active_buttons() -> void:
	if _active_box == null:
		return
	for ch in _active_box.get_children():
		ch.queue_free()
	if _selected_token_id <= 0:
		return

	# 공존 칸이면 내 턴이 아니어도(관전/확인용) 카드 뒤집기 버튼 표시!
	var found := engine.find_card_on_board(_selected_token_id)
	if not found.is_empty():
		var cell := Vector2i(int(found["r"]), int(found["c"]))
		if engine.is_cell_coexisting(cell.x, cell.y):
			var flip_btn := Button.new()
			flip_btn.text = "⇄ 카드 뒤집기"
			flip_btn.custom_minimum_size = Vector2(0, 38)
			flip_btn.modulate = Color(0.66, 0.92, 1.18)
			flip_btn.pressed.connect(func() -> void: _flip_coexist_cell(cell))
			_active_box.add_child(flip_btn)

	if not _can_player_interact() or engine.phase != GameEngine.Phase.PLAY:
		return
	var specs := engine.get_active_specs(_selected_token_id)
	for sp in specs:
		var btn := Button.new()
		btn.text = "[액티브] %s" % str(sp["label"])
		btn.custom_minimum_size = Vector2(0, 38)
		btn.modulate = Color(1.15, 0.95, 0.45)
		var aid: String = str(sp["id"])
		var steps: int = int(sp["steps"])
		var cid: int = _selected_token_id
		btn.pressed.connect(func() -> void: _on_active_button_pressed(cid, aid, steps))
		_active_box.add_child(btn)


func _flip_coexist_cell(cell: Vector2i) -> void:
	if not engine.is_cell_coexisting(cell.x, cell.y):
		return
	var cur_front := _get_front_card_at(cell.x, cell.y)
	var cur_tok: BoardToken = _tokens_by_id.get(cur_front.id) if cur_front != null else null
	sound_mgr.play_sfx("card_draw", 0.05)
	if is_instance_valid(cur_tok):
		await cur_tok.play_flip_out()
	_flipped_cells[cell] = not bool(_flipped_cells.get(cell, false))
	var new_front := _get_front_card_at(cell.x, cell.y)
	if new_front != null:
		_selected_token_id = new_front.id
	_sync_all_board_visuals()
	var new_tok: BoardToken = _tokens_by_id.get(new_front.id) if new_front != null else null
	if is_instance_valid(new_tok):
		await new_tok.play_flip_in()
		var partner := engine.get_building_at(cell.x, cell.y) if new_front.category == CardData.Category.UNIT else engine.get_unit_at(cell.x, cell.y)
		_preview_panel.show_card(new_front, true, partner, engine.get_coexist_mode(cell.x, cell.y))


func _on_active_button_pressed(card_id: int, active_id: String, steps: int) -> void:
	_cancel_drag()
	_cancel_pending_target()
	if steps == 0:
		var evs := engine.execute_active(card_id, active_id)
		_selected_token_id = -1
		_rebuild_active_buttons()
		if not evs.is_empty():
			event_player.enqueue(evs)
		return
	var valid1 := engine.get_active_targets(card_id, active_id, 1)
	if valid1.is_empty():
		return
	var is_atk := active_id == "hook_execute"
	var hint := "대상을 클릭하세요 (우클릭: 취소)"
	match active_id:
		"hook_execute": hint = "처형할 적 대상을 클릭하세요 (우클릭: 취소)"
		"dismantle": hint = "1단계: 해체할 아군 고기를 클릭하세요 (우클릭: 취소)"
		"priest_return_grant": hint = "귀환을 부여할 인접 아군을 클릭하세요 (우클릭: 취소)"
		"priest_heal": hint = "회복할 부상 아군을 클릭하세요 (우클릭: 취소)"
		"priest_spirit_summon": hint = "바람 정령을 소환할 바람 사원을 클릭하세요 (우클릭: 취소)"
		"temple_growth": hint = "고목으로 성장시킬 아군 나무를 클릭하세요 (우클릭: 취소)"
		"temple_summon": hint = "씨앗 나무를 소환할 빈 칸을 클릭하세요 (우클릭: 취소)"
		"temple_extra_action": hint = "추가 행동력을 줄 아군 유닛을 클릭하세요 (우클릭: 취소)"
		"unboard": hint = "하차할 인접 빈 칸을 클릭하세요 (우클릭: 취소)"
		"excavate": hint = "굴착할 인접 빈 칸을 클릭하세요 (행 번호만큼 임시 ATK+)"
		"fortress_fuse": hint = "융합할 미탑승 아군 기동요새를 클릭하세요 (우클릭: 취소)"
	_begin_pending_target({
		"kind": "active",
		"card_id": card_id,
		"active_id": active_id,
		"steps": steps,
		"step": 1,
		"valid_cells": valid1,
		"hint": hint,
		"highlight": BoardTile.Highlight.ATTACK if is_atk else BoardTile.Highlight.PLAY_OR_MOVE,
	})


func _begin_pending_target(spec: Dictionary) -> void:
	_clear_lifted_tokens()
	_pending_target = spec
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			_tiles[r][c].set_highlight(BoardTile.Highlight.NONE)
			_tiles[r][c].set_attack_range_preview(false)
	var h: BoardTile.Highlight = spec["highlight"]
	for pos in spec["valid_cells"]:
		_tiles[pos.x][pos.y].set_highlight(h)
	# 2단계 대상 지정 중 1차 지정된 카드가 있으면 미세하게 공중에 띄워 선택 상태를 명확히 표시!
	if spec.has("t1"):
		var t1: Vector2i = spec["t1"]
		var front := _get_front_card_at(t1.x, t1.y)
		if front != null:
			var tok: BoardToken = _tokens_by_id.get(front.id)
			if is_instance_valid(tok):
				tok.set_selected_lift(true)
				sound_mgr.play_sfx("card_draw", 0.04, -3.0)
	_phase_hint_label.text = str(spec["hint"])


func _clear_lifted_tokens() -> void:
	for tid in _tokens_by_id.keys():
		var tok: BoardToken = _tokens_by_id[tid]
		if is_instance_valid(tok):
			tok.set_selected_lift(false)


func _handle_pending_target_click(cell: Vector2i) -> void:
	if _pending_target.is_empty():
		return
	var valid: Array = _pending_target["valid_cells"]
	if not valid.has(cell):
		_show_warning_notice("주의!: 선택한 칸은 유효한 대상이 아닙니다. (%s)" % str(_pending_target.get("hint", "")))
		return

	var kind: String = str(_pending_target["kind"])
	if kind == "spell2":
		var cid: int = int(_pending_target["card_id"])
		var t1: Vector2i = _pending_target["t1"]
		_cancel_pending_target()
		var evs := engine.play_card(1, cid, t1.x, t1.y, cell.x, cell.y)
		if not evs.is_empty():
			event_player.enqueue(evs)
	elif kind == "active":
		var cid: int = int(_pending_target["card_id"])
		var aid: String = str(_pending_target["active_id"])
		var steps: int = int(_pending_target["steps"])
		var cur_step: int = int(_pending_target["step"])
		if cur_step == 1 and steps == 2:
			var valid2 := engine.get_active_targets(cid, aid, 2)
			_begin_pending_target({
				"kind": "active",
				"card_id": cid,
				"active_id": aid,
				"steps": 2,
				"step": 2,
				"t1": cell,
				"valid_cells": valid2,
				"hint": "2단계: 버프를 받을 아군 유닛을 클릭하세요 (우클릭: 취소)",
				"highlight": BoardTile.Highlight.PLAY_OR_MOVE,
			})
		else:
			var t1: Vector2i = _pending_target.get("t1", cell)
			var t2: Vector2i = cell if steps == 2 else Vector2i(-1, -1)
			_cancel_pending_target()
			_selected_token_id = -1
			_rebuild_active_buttons()
			var evs := engine.execute_active(cid, aid, t1, t2)
			if not evs.is_empty():
				event_player.enqueue(evs)


func _cancel_pending_target() -> void:
	_clear_lifted_tokens()
	if _pending_target.is_empty():
		return
	_pending_target.clear()
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			_tiles[r][c].set_highlight(BoardTile.Highlight.NONE)
			_tiles[r][c].set_attack_range_preview(false)
	_refresh_controls_state()


func _update_deck_counts() -> void:
	for cat in _draw_piles.keys():
		var info: Dictionary = _draw_piles[cat]
		var cnt := engine.get_deck_count(1, cat)
		var count_lbl: Label = info["count_lbl"]
		var root: Control = info["root"]
		count_lbl.text = "남은 %d장" % cnt
		root.modulate = Color.WHITE if cnt > 0 else Color(0.45, 0.45, 0.48, 0.72)
		root.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if cnt > 0 else Control.CURSOR_ARROW


func _refresh_controls_state() -> void:
	_update_deck_counts()
	var can_act := _can_player_interact()
	var is_draw := can_act and engine.phase == GameEngine.Phase.DRAW
	var is_play := can_act and engine.phase == GameEngine.Phase.PLAY

	if _draw_overlay != null:
		_draw_overlay.visible = is_draw

	_end_turn_btn.disabled = not is_play
	_end_turn_btn.modulate = Color(0.75, 1.15, 0.78) if is_play else Color(0.65, 0.65, 0.68)
	if _surrender_btn != null:
		_surrender_btn.disabled = engine.is_game_over or event_player.is_playing
	if _grave_btn != null:
		_grave_btn.text = "묘지 (%d / %d)" % [engine.graveyard[1].size(), engine.graveyard[2].size()]

	_player_hand.update_playability(is_play)

	if engine.is_game_over:
		var res := "무승부" if engine.winner == -1 else ("P1 승리" if engine.winner == 1 else "P2 승리")
		_phase_hint_label.text = "게임 종료! (%s)" % res
	elif event_player.is_playing:
		_phase_hint_label.text = "전장 연출 재생 중..."
	elif is_draw:
		_phase_hint_label.text = "드로우 턴: 카드 뭉치 1개를 선택하세요."
	elif is_play:
		if engine.exhaustion_final_turn:
			_phase_hint_label.text = "양쪽 덱 소진! 이번 턴 종료 시 점령 칸 비교로 게임 종료"
		else:
			_phase_hint_label.text = "플레이 페이즈: 카드를 보드로 드래그하거나 기물을 드래그해 이동/공격하세요."


func _show_banner(text: String, hold_sec: float) -> void:
	_banner_label.text = text
	_banner_panel.visible = true
	_banner_panel.modulate.a = 0.0
	_banner_panel.scale = Vector2(0.88, 0.88)
	_banner_panel.pivot_offset = _banner_panel.size * 0.5

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_banner_panel, "modulate:a", 1.0, 0.16)
	tw.tween_property(_banner_panel, "scale", Vector2.ONE, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tw.finished

	await get_tree().create_timer(hold_sec).timeout

	var tw_out := create_tween()
	tw_out.tween_property(_banner_panel, "modulate:a", 0.0, 0.18)
	await tw_out.finished
	_banner_panel.visible = false


## ---------------- 7단계: VS 인트로 · 영웅 컷인 · 묘지 열람 · 결과 화면 ----------------

func _build_stage7_overlays() -> void:
	# 1) VS 매치 인트로 오버레이
	_vs_overlay = ColorRect.new()
	_vs_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vs_overlay.color = Color(0.04, 0.03, 0.03, 0.78)
	_vs_overlay.z_index = 480
	_vs_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vs_overlay.visible = false
	add_child(_vs_overlay)

	var vs_center := CenterContainer.new()
	vs_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vs_overlay.add_child(vs_center)

	var vs_row := HBoxContainer.new()
	vs_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vs_row.add_theme_constant_override("separation", 32)
	vs_center.add_child(vs_row)

	_vs_p1_label = Label.new()
	_vs_p1_label.add_theme_font_size_override("font_size", 32)
	_vs_p1_label.add_theme_color_override("font_color", Color(0.52, 0.84, 1.0))
	vs_row.add_child(_vs_p1_label)

	var vs_mid := Label.new()
	vs_mid.text = "VS"
	vs_mid.add_theme_font_size_override("font_size", 46)
	vs_mid.add_theme_color_override("font_color", Color(1.0, 0.84, 0.34))
	vs_row.add_child(vs_mid)

	_vs_p2_label = Label.new()
	_vs_p2_label.add_theme_font_size_override("font_size", 32)
	_vs_p2_label.add_theme_color_override("font_color", Color(1.0, 0.54, 0.46))
	vs_row.add_child(_vs_p2_label)

	# 2) 영웅 프로모션 풀스크린 컷인
	_hero_cutin_overlay = ColorRect.new()
	_hero_cutin_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hero_cutin_overlay.color = Color(0.05, 0.03, 0.02, 0.80)
	_hero_cutin_overlay.z_index = 490
	_hero_cutin_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero_cutin_overlay.visible = false
	add_child(_hero_cutin_overlay)

	var hc_center := CenterContainer.new()
	hc_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hero_cutin_overlay.add_child(hc_center)

	var hc_vbox := VBoxContainer.new()
	hc_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hc_vbox.add_theme_constant_override("separation", 16)
	hc_center.add_child(hc_vbox)

	_hero_cutin_title = Label.new()
	_hero_cutin_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hero_cutin_title.add_theme_font_size_override("font_size", 34)
	_hero_cutin_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
	hc_vbox.add_child(_hero_cutin_title)

	var hc_card_wrap := CenterContainer.new()
	hc_card_wrap.custom_minimum_size = Vector2(200, 270)
	hc_vbox.add_child(hc_card_wrap)

	_hero_cutin_card = CardView.new()
	_hero_cutin_card.scale = Vector2(1.3, 1.3)
	hc_card_wrap.add_child(_hero_cutin_card)

	# 3) 묘지 열람 모달
	_grave_modal = ColorRect.new()
	_grave_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_grave_modal.color = Color(0.03, 0.02, 0.02, 0.72)
	_grave_modal.z_index = 510
	_grave_modal.visible = false
	add_child(_grave_modal)

	var g_center := CenterContainer.new()
	g_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_grave_modal.add_child(g_center)

	var g_box := PanelContainer.new()
	g_box.custom_minimum_size = Vector2(560, 380)
	var g_sb := StyleBoxFlat.new()
	g_sb.bg_color = Color(0.14, 0.11, 0.09)
	g_sb.border_color = Color(0.82, 0.66, 0.34)
	g_sb.set_border_width_all(3)
	g_sb.set_corner_radius_all(14)
	g_sb.set_content_margin_all(18)
	g_box.add_theme_stylebox_override("panel", g_sb)
	g_center.add_child(g_box)

	var g_vbox := VBoxContainer.new()
	g_vbox.add_theme_constant_override("separation", 10)
	g_box.add_child(g_vbox)

	var g_title := Label.new()
	g_title.text = "묘지 열람 (재건설 대상 건물 확인 가능)"
	g_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	g_title.add_theme_font_size_override("font_size", 18)
	g_title.add_theme_color_override("font_color", Color(0.98, 0.86, 0.52))
	g_vbox.add_child(g_title)

	var g_cols := HBoxContainer.new()
	g_cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	g_cols.add_theme_constant_override("separation", 16)
	g_vbox.add_child(g_cols)

	var s1 := ScrollContainer.new()
	s1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s1.size_flags_vertical = Control.SIZE_EXPAND_FILL
	g_cols.add_child(s1)
	_grave_p1_list = Label.new()
	_grave_p1_list.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_grave_p1_list.add_theme_font_size_override("font_size", 12)
	_grave_p1_list.add_theme_color_override("font_color", Color(0.76, 0.90, 1.0))
	s1.add_child(_grave_p1_list)

	var s2 := ScrollContainer.new()
	s2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	g_cols.add_child(s2)
	_grave_p2_list = Label.new()
	_grave_p2_list.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_grave_p2_list.add_theme_font_size_override("font_size", 12)
	_grave_p2_list.add_theme_color_override("font_color", Color(1.0, 0.78, 0.74))
	s2.add_child(_grave_p2_list)

	var g_close := Button.new()
	g_close.text = "닫기"
	g_close.custom_minimum_size = Vector2(0, 38)
	g_close.pressed.connect(func() -> void: _grave_modal.visible = false)
	g_vbox.add_child(g_close)

	# 4) 승리 / 패배 / 무승부 결과 화면 모달
	_result_modal = ColorRect.new()
	_result_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_modal.color = Color(0.03, 0.02, 0.02, 0.76)
	_result_modal.z_index = 520
	_result_modal.visible = false
	add_child(_result_modal)

	var r_center := CenterContainer.new()
	r_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_modal.add_child(r_center)

	var r_box := PanelContainer.new()
	r_box.custom_minimum_size = Vector2(440, 270)
	r_box.add_theme_stylebox_override("panel", g_sb)
	r_center.add_child(r_box)

	var r_vbox := VBoxContainer.new()
	r_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	r_vbox.add_theme_constant_override("separation", 14)
	r_box.add_child(r_vbox)

	_result_title = Label.new()
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title.add_theme_font_size_override("font_size", 32)
	_result_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.44))
	r_vbox.add_child(_result_title)

	_result_stats = Label.new()
	_result_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_stats.add_theme_font_size_override("font_size", 14)
	_result_stats.add_theme_color_override("font_color", Color(0.92, 0.88, 0.80))
	r_vbox.add_child(_result_stats)

	var r_btns := HBoxContainer.new()
	r_btns.add_theme_constant_override("separation", 10)
	r_vbox.add_child(r_btns)

	var r_retry := Button.new()
	r_retry.text = "바로 재대전"
	r_retry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_retry.custom_minimum_size = Vector2(0, 44)
	r_retry.pressed.connect(func() -> void:
		_result_modal.visible = false
		_start_match()
	)
	r_btns.add_child(r_retry)

	var r_race := Button.new()
	r_race.text = "종족 변경"
	r_race.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_race.custom_minimum_size = Vector2(0, 44)
	r_race.pressed.connect(func() -> void:
		_result_modal.visible = false
		_open_race_modal()
	)
	r_btns.add_child(r_race)

	var r_lobby := Button.new()
	r_lobby.text = "로비로"
	r_lobby.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_lobby.custom_minimum_size = Vector2(0, 44)
	r_lobby.pressed.connect(_go_to_lobby)
	r_btns.add_child(r_lobby)

	# 5) 규칙 위반 / 발동 불가 경고 팝업 ('주의!: ...', 화면 가려도 됨)
	_warn_modal = ColorRect.new()
	_warn_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_warn_modal.color = Color(0.04, 0.02, 0.02, 0.62)
	_warn_modal.z_index = 550
	_warn_modal.visible = false
	_warn_modal.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			_warn_modal.visible = false
	)
	add_child(_warn_modal)

	var w_center := CenterContainer.new()
	w_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	w_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_warn_modal.add_child(w_center)

	var w_box := PanelContainer.new()
	w_box.custom_minimum_size = Vector2(480, 150)
	var w_sb := StyleBoxFlat.new()
	w_sb.bg_color = Color(0.22, 0.09, 0.08, 0.97)
	w_sb.border_color = Color(1.0, 0.44, 0.28)
	w_sb.set_border_width_all(3)
	w_sb.set_corner_radius_all(14)
	w_sb.set_content_margin_all(20)
	w_box.add_theme_stylebox_override("panel", w_sb)
	w_center.add_child(w_box)

	var w_vbox := VBoxContainer.new()
	w_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	w_vbox.add_theme_constant_override("separation", 12)
	w_box.add_child(w_vbox)

	_warn_label = Label.new()
	_warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warn_label.add_theme_font_size_override("font_size", 18)
	_warn_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.72))
	w_vbox.add_child(_warn_label)

	var w_ok := Button.new()
	w_ok.text = "확인"
	w_ok.custom_minimum_size = Vector2(120, 34)
	w_ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	w_ok.pressed.connect(func() -> void: _warn_modal.visible = false)
	w_vbox.add_child(w_ok)


func _show_warning_notice(msg: String) -> void:
	if msg == "" or _warn_modal == null:
		return
	_warn_label.text = msg
	_warn_modal.visible = true
	sound_mgr.play_sfx("shield_block", 0.02, -4.0)


func _show_vs_intro(p1_race_name: String, p2_race_name: String) -> void:
	_vs_p1_label.text = "P1 · %s" % p1_race_name
	_vs_p2_label.text = "AI · %s" % p2_race_name
	_vs_overlay.visible = true
	_vs_overlay.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_vs_overlay, "modulate:a", 1.0, _dur(0.18))
	await tw.finished
	await get_tree().create_timer(_dur(0.75)).timeout
	var tw_out := create_tween()
	tw_out.tween_property(_vs_overlay, "modulate:a", 0.0, _dur(0.22))
	await tw_out.finished
	_vs_overlay.visible = false


func _show_hero_cutin(hero_card: CardData) -> void:
	_hero_cutin_title.text = "영웅 강림 — %s!" % hero_card.name
	_hero_cutin_card.setup(hero_card, false, true)
	_hero_cutin_overlay.visible = true
	_hero_cutin_overlay.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_hero_cutin_overlay, "modulate:a", 1.0, _dur(0.18))
	await tw.finished
	await get_tree().create_timer(_dur(1.05)).timeout
	var tw_out := create_tween()
	tw_out.tween_property(_hero_cutin_overlay, "modulate:a", 0.0, _dur(0.22))
	await tw_out.finished
	_hero_cutin_overlay.visible = false


func _open_graveyard_modal() -> void:
	var p1_lines: Array[String] = ["[내 묘지 (%d장)]" % engine.graveyard[1].size()]
	for c in engine.graveyard[1]:
		p1_lines.append("• %s (%s %d/%d/%d)" % [c.name, c.get_category_label(), c.innate_atk, c.innate_hp, c.innate_defense])
	var p2_lines: Array[String] = ["[상대 묘지 (%d장)]" % engine.graveyard[2].size()]
	for c in engine.graveyard[2]:
		p2_lines.append("• %s (%s %d/%d/%d)" % [c.name, c.get_category_label(), c.innate_atk, c.innate_hp, c.innate_defense])
	_grave_p1_list.text = "\n".join(p1_lines)
	_grave_p2_list.text = "\n".join(p2_lines)
	_grave_modal.visible = true


func _show_result_modal(w: int, reason: String) -> void:
	_result_title.text = "무승부!" if w == -1 else ("승리!" if w == 1 else "패배...")
	var reason_txt := "과반 점령 달성"
	match reason:
		"deck_exhausted": reason_txt = "양쪽 덱 소진 — 점령 칸 비교"
		"surrender": reason_txt = "항복"
	var scores := engine.get_capture_scores()
	_result_stats.text = "종료 사유: %s\n총 진행 턴: %d턴\n최종 점령: P1 %d칸  vs  P2 %d칸" % [
		reason_txt, engine.turn_number, scores[1], scores[2]
	]
	_result_modal.visible = true
