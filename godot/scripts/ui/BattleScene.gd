class_name BattleScene
extends Control

## 1단계(하스스톤풍 전장 레이아웃 & 드래그/타겟팅 인터랙션) +
## 2단계(EventQueuePlayer 기반 비동기 순차 연출) 통합 메인 씬.

var engine: GameEngine
var event_player: EventQueuePlayer

# UI 레퍼런스
var _board_frame: PanelContainer
var _board_grid: GridContainer
var _token_layer: Control
var _vfx_layer: Control
var _targeting_arrow: TargetingArrow

var _player_hand: HandView
var _opponent_hand: HandView

var _turn_label: Label
var _phase_hint_label: Label
var _p1_score_label: Label
var _p2_score_label: Label
var _end_turn_btn: Button
var _new_game_btn: Button
var _draw_buttons := {} # { CardData.Category: Button }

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
	engine = GameEngine.new()

	event_player = EventQueuePlayer.new()
	add_child(event_player)
	event_player.set_handler(_handle_event)
	event_player.playback_started.connect(_on_playback_started)
	event_player.playback_finished.connect(_on_playback_finished)

	_build_battlefield_ui()
	resized.connect(_on_viewport_resized)
	# 레이아웃 계산이 끝난 다음 프레임에 게임 시작
	call_deferred("_start_match")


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
	var events := engine.start_new_game("slaughter_orc", "treelord_elf")
	event_player.enqueue(events)


func _clear_visuals() -> void:
	_player_hand.clear_all()
	_opponent_hand.clear_all()
	for tid in _tokens_by_id.keys():
		var tok: BoardToken = _tokens_by_id[tid]
		if is_instance_valid(tok):
			tok.queue_free()
	_tokens_by_id.clear()
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			_tiles[r][c].set_owner_visual(0)
			_tiles[r][c].set_highlight(BoardTile.Highlight.NONE)


## ---------------- 1단계: 하스스톤풍 전장 UI 구성 ----------------

func _build_battlefield_ui() -> void:
	# 1. 전장 테이블 배경
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.11, 0.09, 0.08)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# 은은한 중앙 테이블 매트
	var table_mat := Panel.new()
	table_mat.anchor_left = 0.06
	table_mat.anchor_right = 0.94
	table_mat.anchor_top = 0.05
	table_mat.anchor_bottom = 0.95
	table_mat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat_sb := StyleBoxFlat.new()
	mat_sb.bg_color = Color(0.15, 0.12, 0.10)
	mat_sb.border_color = Color(0.36, 0.28, 0.20, 0.75)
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
	add_child(_player_hand)

	# 6. 좌측 HUD (턴, 점령 게이지, 새 게임)
	_build_left_hud()

	# 7. 우측 컨트롤 (드로우 더미 3종 + 하스스톤식 턴 종료 버튼)
	_build_right_controls()

	# 8. 타겟팅 화살표 & VFX 레이어 & 턴 배너
	_targeting_arrow = TargetingArrow.new()
	add_child(_targeting_arrow)

	_vfx_layer = Control.new()
	_vfx_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vfx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vfx_layer.z_index = 350
	add_child(_vfx_layer)

	_build_turn_banner()


func _build_left_hud() -> void:
	var hud := PanelContainer.new()
	hud.anchor_left = 0.02
	hud.anchor_right = 0.19
	hud.anchor_top = 0.08
	hud.anchor_bottom = 0.56
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.10, 0.10, 0.90)
	sb.border_color = Color(0.45, 0.36, 0.24)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(14)
	hud.add_theme_stylebox_override("panel", sb)
	add_child(hud)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	hud.add_child(vbox)

	var title := Label.new()
	title.text = "CARD CHESS"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.96, 0.84, 0.54))
	vbox.add_child(title)

	_turn_label = Label.new()
	_turn_label.text = "턴 1 — 내 턴"
	_turn_label.add_theme_font_size_override("font_size", 15)
	_turn_label.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(_turn_label)

	_phase_hint_label = Label.new()
	_phase_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_phase_hint_label.add_theme_font_size_override("font_size", 12)
	_phase_hint_label.add_theme_color_override("font_color", Color(0.75, 0.88, 0.78))
	_phase_hint_label.text = "우측 드로우 더미에서 1장을 뽑으세요."
	vbox.add_child(_phase_hint_label)

	vbox.add_child(HSeparator.new())

	_p1_score_label = Label.new()
	_p1_score_label.text = "P1 (나) 점령: 0 / 9"
	_p1_score_label.add_theme_font_size_override("font_size", 14)
	_p1_score_label.add_theme_color_override("font_color", Color(0.48, 0.78, 1.0))
	vbox.add_child(_p1_score_label)

	_p2_score_label = Label.new()
	_p2_score_label.text = "P2 (AI) 점령: 0 / 9"
	_p2_score_label.add_theme_font_size_override("font_size", 14)
	_p2_score_label.add_theme_color_override("font_color", Color(1.0, 0.52, 0.46))
	vbox.add_child(_p2_score_label)

	var guide := Label.new()
	guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide.add_theme_font_size_override("font_size", 11)
	guide.add_theme_color_override("font_color", Color(0.68, 0.68, 0.72))
	guide.text = "\n[조작]\n• 카드 드래그 → 보드 배치/마법\n• 기물 드래그 → 이동/공격\n• 우클릭 / ESC → 취소"
	vbox.add_child(guide)

	_new_game_btn = Button.new()
	_new_game_btn.text = "새 게임"
	_new_game_btn.custom_minimum_size = Vector2(0, 36)
	_new_game_btn.pressed.connect(_start_match)
	vbox.add_child(_new_game_btn)


func _build_right_controls() -> void:
	var panel := VBoxContainer.new()
	panel.anchor_left = 0.81
	panel.anchor_right = 0.98
	panel.anchor_top = 0.16
	panel.anchor_bottom = 0.76
	panel.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_theme_constant_override("separation", 12)
	add_child(panel)

	var deck_title := Label.new()
	deck_title.text = "드로우 더미"
	deck_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	deck_title.add_theme_font_size_override("font_size", 14)
	deck_title.add_theme_color_override("font_color", Color(0.94, 0.84, 0.60))
	panel.add_child(deck_title)

	for cat in [CardData.Category.UNIT, CardData.Category.BUILDING, CardData.Category.MAGIC]:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 48)
		btn.text = CardData.CATEGORY_LABEL[cat]
		btn.pressed.connect(func() -> void: _on_draw_pile_clicked(cat))
		panel.add_child(btn)
		_draw_buttons[cat] = btn

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 26)
	panel.add_child(spacer)

	# 하스스톤식 턴 종료 버튼
	_end_turn_btn = Button.new()
	_end_turn_btn.text = "턴 종료"
	_end_turn_btn.custom_minimum_size = Vector2(0, 62)
	_end_turn_btn.add_theme_font_size_override("font_size", 18)
	_end_turn_btn.pressed.connect(_on_end_turn_pressed)
	panel.add_child(_end_turn_btn)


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
	var events := engine.draw_card(1, cat)
	event_player.enqueue(events)


func _on_end_turn_pressed() -> void:
	if not _can_player_interact() or engine.phase != GameEngine.Phase.PLAY:
		return
	_cancel_drag()
	var events := engine.end_turn()
	if not engine.is_game_over and engine.current_player == 2:
		events.append_array(engine.run_ai_turn())
	event_player.enqueue(events)


func _on_hand_card_drag_started(card_view: CardView) -> void:
	if not _can_player_interact() or engine.phase != GameEngine.Phase.PLAY:
		return
	_cancel_drag()
	_drag_mode = DragMode.HAND_CARD
	_dragged_card_view = card_view
	card_view.is_dragging = true
	card_view.z_index = 250

	_valid_play_cells = engine.get_valid_play_cells(1, card_view.card_data)
	var is_magic := card_view.card_data.category == CardData.Category.MAGIC
	var is_summon_magic: bool = is_magic and card_view.card_data.meta.get("magic_type", "") == "summon"
	var is_targeted_magic: bool = is_magic and not is_summon_magic
	var is_damage_magic: bool = is_targeted_magic and card_view.card_data.meta.get("spell_kind", "damage") == "damage"
	var h_type := BoardTile.Highlight.ATTACK if is_damage_magic else BoardTile.Highlight.PLAY_OR_MOVE
	for pos in _valid_play_cells:
		_tiles[pos.x][pos.y].set_highlight(h_type)

	if is_targeted_magic:
		var start := card_view.global_position + card_view.size * 0.5
		_targeting_arrow.begin(start, Color(0.98, 0.30, 0.25) if is_damage_magic else Color(0.28, 0.92, 0.52))


func _on_token_drag_started(token: BoardToken) -> void:
	if not _can_player_interact() or engine.phase != GameEngine.Phase.PLAY:
		return
	if token.card_data == null or token.card_data.owner != 1 or not token.card_data.can_act():
		return

	_cancel_drag()
	_drag_mode = DragMode.BOARD_TOKEN
	_dragged_token = token
	_valid_move_cells = engine.get_valid_moves(token.card_data.id)
	_valid_attack_cells = engine.get_valid_attacks(token.card_data.id)

	for pos in _valid_move_cells:
		_tiles[pos.x][pos.y].set_highlight(BoardTile.Highlight.PLAY_OR_MOVE)
	for pos in _valid_attack_cells:
		_tiles[pos.x][pos.y].set_highlight(BoardTile.Highlight.ATTACK)

	_targeting_arrow.begin(token.get_center_global(), Color(0.28, 0.94, 0.48))


func _input(event: InputEvent) -> void:
	if _drag_mode == DragMode.NONE:
		return

	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_cancel_drag()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_cancel_drag()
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
			var col := Color(0.98, 0.28, 0.24) if _valid_attack_cells.has(hover_cell) else Color(0.28, 0.95, 0.52)
			_targeting_arrow.update_target(mpos, col)

	elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var drop_cell := _get_tile_under_global_pos(get_global_mouse_position())
		_finish_drag(drop_cell)


func _finish_drag(drop_cell: Vector2i) -> void:
	var events: Array[GameEvent] = []

	if _drag_mode == DragMode.HAND_CARD and is_instance_valid(_dragged_card_view):
		var card := _dragged_card_view.card_data
		if drop_cell != Vector2i(-1, -1) and _valid_play_cells.has(drop_cell):
			events = engine.play_card(1, card.id, drop_cell.x, drop_cell.y)
	elif _drag_mode == DragMode.BOARD_TOKEN and is_instance_valid(_dragged_token):
		var cid := _dragged_token.card_data.id
		if drop_cell != Vector2i(-1, -1):
			if _valid_attack_cells.has(drop_cell):
				events = engine.attack_piece(cid, drop_cell.x, drop_cell.y)
			elif _valid_move_cells.has(drop_cell):
				events = engine.move_piece(cid, drop_cell.x, drop_cell.y)

	_cancel_drag()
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
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			_tiles[r][c].set_highlight(BoardTile.Highlight.NONE)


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
			await _show_banner("대전 시작!", 0.65)

		GameEvent.Type.TURN_START:
			var p: int = ev.payload["player"]
			var t: int = ev.payload["turn"]
			_turn_label.text = "턴 %d — %s" % [t, "내 턴" if p == 1 else "상대 턴 (AI)"]
			await _show_banner("내 턴!" if p == 1 else "상대 턴", 0.55)

		GameEvent.Type.PHASE_CHANGE:
			_refresh_controls_state()

		GameEvent.Type.DRAW_CARD:
			var p: int = ev.payload["player"]
			var card: CardData = ev.payload["card"]
			var is_init: bool = ev.payload.get("initial", false)
			var deck_btn: Button = _draw_buttons[card.category]
			var spawn_pos := deck_btn.global_position if p == 1 else Vector2(size.x * 0.85, 40)
			if p == 1:
				_player_hand.add_card_animated(card, spawn_pos)
			else:
				_opponent_hand.add_card_animated(card, spawn_pos)
			_update_deck_counts()
			await get_tree().create_timer(0.10 if is_init else 0.24).timeout

		GameEvent.Type.SUMMON:
			var p: int = ev.payload["player"]
			var card: CardData = ev.payload["card"]
			var r: int = ev.payload["r"]
			var c: int = ev.payload["c"]
			if p == 1:
				_player_hand.remove_card_by_id(card.id)
			else:
				_opponent_hand.remove_card_by_id(card.id)
			var tok := _spawn_token(card, Vector2i(r, c))
			await tok.play_summon_anim()

		GameEvent.Type.SPELL_CAST:
			var p: int = ev.payload["player"]
			var card: CardData = ev.payload["card"]
			var tr: int = ev.payload["target_r"]
			var tc: int = ev.payload["target_c"]
			if p == 1:
				_player_hand.remove_card_by_id(card.id)
			else:
				_opponent_hand.remove_card_by_id(card.id)
			var target_pos: Vector2 = _tiles[tr][tc].get_center_global()
			FloatingText.spawn(_vfx_layer, target_pos, card.name, Color(0.68, 0.82, 1.0), 22)
			await get_tree().create_timer(0.28).timeout

		GameEvent.Type.MOVE:
			var card: CardData = ev.payload["card"]
			var to_r: int = ev.payload["to_r"]
			var to_c: int = ev.payload["to_c"]
			var tok: BoardToken = _tokens_by_id.get(card.id)
			if is_instance_valid(tok):
				tok.grid_pos = Vector2i(to_r, to_c)
				var dest := _get_token_slot_global_pos(to_r, to_c, card.category)
				var tw := tok.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				tw.tween_property(tok, "global_position", dest, 0.24)
				await tw.finished

		GameEvent.Type.ATTACK:
			var attacker: CardData = ev.payload["attacker"]
			var to_r: int = ev.payload["to_r"]
			var to_c: int = ev.payload["to_c"]
			var tok: BoardToken = _tokens_by_id.get(attacker.id)
			if is_instance_valid(tok):
				var target_pos: Vector2 = _tiles[to_r][to_c].get_center_global()
				await tok.play_attack_lunge(target_pos)

		GameEvent.Type.DAMAGE:
			var card: CardData = ev.payload["card"]
			var def_absorbed: int = int(ev.payload.get("def_absorbed", 0))
			var hp_lost: int = int(ev.payload.get("hp_lost", ev.payload.get("amount", 0)))
			var is_effect_dmg: bool = bool(ev.payload.get("is_effect_damage", false))
			var r: int = ev.payload["r"]
			var c: int = ev.payload["c"]
			var center: Vector2 = _tiles[r][c].get_center_global()
			if def_absorbed > 0:
				FloatingText.spawn(_vfx_layer, center + Vector2(0, -18), "DEF -%d" % def_absorbed, Color(0.42, 0.78, 1.0), 22)
			if hp_lost > 0:
				var col := Color(0.92, 0.48, 1.0) if is_effect_dmg else Color(1.0, 0.26, 0.22)
				FloatingText.spawn(_vfx_layer, center + Vector2(0, 8), "-%d" % hp_lost, col, 30)
			var tok: BoardToken = _tokens_by_id.get(card.id)
			if is_instance_valid(tok):
				tok.refresh(engine.current_player == 1)
				await tok.play_hit_shake()

		GameEvent.Type.HEAL:
			var card: CardData = ev.payload["card"]
			var amount: int = ev.payload["amount"]
			var r: int = ev.payload["r"]
			var c: int = ev.payload["c"]
			var center: Vector2 = _tiles[r][c].get_center_global()
			FloatingText.spawn(_vfx_layer, center, "+%d" % amount, Color(0.32, 0.98, 0.50), 28)
			var tok: BoardToken = _tokens_by_id.get(card.id)
			if is_instance_valid(tok):
				tok.refresh(engine.current_player == 1)
			await get_tree().create_timer(0.24).timeout

		GameEvent.Type.DESTROY:
			var card: CardData = ev.payload["card"]
			var tok: BoardToken = _tokens_by_id.get(card.id)
			_tokens_by_id.erase(card.id)
			if is_instance_valid(tok):
				await tok.play_destroy_anim()

		GameEvent.Type.CAPTURE_UPDATE:
			var p1: int = ev.payload["p1"]
			var p2: int = ev.payload["p2"]
			var goal: int = ev.payload["goal"]
			_p1_score_label.text = "P1 (나) 점령: %d / %d" % [p1, goal]
			_p2_score_label.text = "P2 (AI) 점령: %d / %d" % [p2, goal]
			_sync_tile_owners()

		GameEvent.Type.GAME_OVER:
			var w: int = ev.payload["winner"]
			var msg := "무승부!" if w == -1 else ("승리!" if w == 1 else "패배...")
			await _show_banner(msg, 1.6)


func _spawn_token(card: CardData, grid_pos: Vector2i) -> BoardToken:
	var tok := BoardToken.new()
	tok.setup(card, grid_pos)
	tok.token_drag_started.connect(_on_token_drag_started)
	_token_layer.add_child(tok)
	tok.global_position = _get_token_slot_global_pos(grid_pos.x, grid_pos.y, card.category)
	tok.refresh(engine.current_player == 1)
	_tokens_by_id[card.id] = tok
	return tok


func _get_token_slot_global_pos(r: int, c: int, cat: CardData.Category) -> Vector2:
	var center: Vector2 = _tiles[r][c].get_center_global()
	var offset := Vector2(-6, -4) if cat == CardData.Category.BUILDING else Vector2(4, 2)
	return center - BoardToken.TOKEN_SIZE * 0.5 + offset


func _sync_tile_owners() -> void:
	for r in GameEngine.ROWS:
		for c in GameEngine.COLS:
			_tiles[r][c].set_owner_visual(engine.get_cell_owner(r, c))


func _sync_all_board_visuals() -> void:
	_sync_tile_owners()
	var is_p1_turn := engine.current_player == 1 and engine.phase == GameEngine.Phase.PLAY and not engine.is_game_over
	for tid in _tokens_by_id.keys():
		var tok: BoardToken = _tokens_by_id[tid]
		if is_instance_valid(tok):
			tok.refresh(is_p1_turn)


func _update_deck_counts() -> void:
	for cat in _draw_buttons.keys():
		var btn: Button = _draw_buttons[cat]
		var cnt := engine.get_deck_count(1, cat)
		btn.text = "%s 더미 (%d)" % [CardData.CATEGORY_LABEL[cat], cnt]


func _refresh_controls_state() -> void:
	_update_deck_counts()
	var can_act := _can_player_interact()
	var is_draw := can_act and engine.phase == GameEngine.Phase.DRAW
	var is_play := can_act and engine.phase == GameEngine.Phase.PLAY

	for cat in _draw_buttons.keys():
		var btn: Button = _draw_buttons[cat]
		var cnt := engine.get_deck_count(1, cat)
		btn.disabled = not is_draw or cnt <= 0
		btn.modulate = Color(1.15, 1.15, 0.82) if (is_draw and cnt > 0) else Color(0.82, 0.82, 0.85)

	_end_turn_btn.disabled = not is_play
	_end_turn_btn.modulate = Color(0.75, 1.15, 0.78) if is_play else Color(0.65, 0.65, 0.68)

	_player_hand.update_playability(is_play)

	if engine.is_game_over:
		var res := "무승부" if engine.winner == -1 else ("P1 승리" if engine.winner == 1 else "P2 승리")
		_phase_hint_label.text = "게임 종료! (%s)" % res
	elif event_player.is_playing:
		_phase_hint_label.text = "전장 연출 재생 중..."
	elif is_draw:
		_phase_hint_label.text = "드로우 페이즈: 우측 더미 중 1장을 뽑으세요."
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
