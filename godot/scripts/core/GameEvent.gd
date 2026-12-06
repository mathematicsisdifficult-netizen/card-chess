class_name GameEvent
extends RefCounted

## 엔진(GameEngine)이 상태 변경 후 연출 레이어(EventQueuePlayer)로 전달하는 단일 이벤트.
## 로직은 즉시 완료되고, 화면은 이 이벤트 배열을 순서대로 비동기(await) 재생한다.

enum Type {
	GAME_START,
	TURN_START,
	PHASE_CHANGE,
	DRAW_CARD,
	SUMMON,
	MOVE,
	ATTACK,
	DAMAGE,
	HEAL,
	BUFF,
	GROW,
	PROMOTE,
	DESTROY,
	SPELL_CAST,
	CAPTURE_UPDATE,
	LOG,
	GAME_OVER,
}

var type: Type
var payload: Dictionary = {}


func _init(p_type: Type, p_payload: Dictionary = {}) -> void:
	type = p_type
	payload = p_payload


static func make(p_type: Type, p_payload: Dictionary = {}) -> GameEvent:
	return GameEvent.new(p_type, p_payload)


func _to_string() -> String:
	return "GameEvent(%s, %s)" % [Type.keys()[type], str(payload)]
