class_name HandView
extends Control

## 하스스톤식 부채꼴(Fan Arc) 핸드 컨테이너.
## 하단 플레이어 핸드(앞면, 인터랙티브)와 상단 상대 핸드(뒷면)를 모두 지원한다.

signal card_drag_started(card_view: CardView)
signal card_hovered(card_view: CardView, is_hovering: bool)

@export var is_opponent: bool = false
@export var max_spread_width: float = 560.0
@export var max_angle_deg: float = 16.0
@export var arc_height: float = 28.0

var card_views: Array[CardView] = []


func add_card_animated(card_data: CardData, spawn_global_pos: Vector2) -> CardView:
	var cv := CardView.new()
	cv.setup(card_data, is_opponent)
	add_child(cv)
	if not is_opponent:
		cv.drag_started.connect(func(v: CardView) -> void: card_drag_started.emit(v))
		cv.hovered.connect(func(v: CardView, h: bool) -> void: card_hovered.emit(v, h))
	card_views.append(cv)

	# 덱 위치에서 날아오는 드로우 연출
	cv.global_position = spawn_global_pos
	cv.scale = Vector2(0.35, 0.35)
	layout_cards(0.28)
	return cv


func remove_card_by_id(card_id: int) -> void:
	for i in range(card_views.size() - 1, -1, -1):
		var cv := card_views[i]
		if cv.card_data != null and cv.card_data.id == card_id:
			card_views.remove_at(i)
			cv.queue_free()
			break
	layout_cards(0.22)


func clear_all() -> void:
	for cv in card_views:
		if is_instance_valid(cv):
			cv.queue_free()
	card_views.clear()


func update_playability(can_play_now: bool) -> void:
	for cv in card_views:
		cv.set_playable(can_play_now and not is_opponent)


func layout_cards(duration: float = 0.22) -> void:
	var count := card_views.size()
	if count == 0:
		return

	var center_x := size.x * 0.5
	var base_y := size.y * 0.5 - CardView.CARD_SIZE.y * 0.5
	var spacing: float = minf(104.0, max_spread_width / float(maxi(1, count)))
	var total_w: float = spacing * (count - 1)

	for i in count:
		var cv := card_views[i]
		var t: float = 0.0 if count == 1 else (float(i) / float(count - 1)) * 2.0 - 1.0 # -1 ~ +1
		var x := center_x - total_w * 0.5 + spacing * i - CardView.CARD_SIZE.x * 0.5
		var curve_offset := (t * t) * arc_height
		var y := base_y + (-curve_offset if is_opponent else curve_offset)
		var angle_rad := deg_to_rad(t * max_angle_deg * (-0.7 if is_opponent else 1.0))

		cv.base_position = Vector2(x, y)
		cv.base_rotation = angle_rad
		cv.base_z_index = i + 1
		if not cv.is_dragging:
			cv.animate_to_rest(duration)
