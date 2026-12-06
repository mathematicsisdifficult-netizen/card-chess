class_name FloatingText
extends Label

## 데미지(-3), 치유(+3), 상태 변화 등을 전장 위에 띄우는 플로팅 텍스트 연출.

static func spawn(parent: Node, global_pos: Vector2, text_value: String, color: Color, font_size: int = 28) -> void:
	var ft := FloatingText.new()
	ft.text = text_value
	ft.add_theme_font_size_override("font_size", font_size)
	ft.add_theme_color_override("font_color", color)
	ft.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.05, 0.95))
	ft.add_theme_constant_override("outline_size", 6)
	ft.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ft.z_index = 400
	ft.mouse_filter = Control.MOUSE_FILTER_IGNORE

	parent.add_child(ft)
	ft.global_position = global_pos - Vector2(36, 18)
	ft.scale = Vector2(0.5, 0.5)
	ft.pivot_offset = Vector2(36, 18)

	var tw := ft.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ft, "scale", Vector2(1.2, 1.2), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(ft, "global_position", ft.global_position + Vector2(0, -54), 0.68).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(ft, "modulate:a", 0.0, 0.35).set_delay(0.35)
	tw.chain().tween_callback(ft.queue_free)
