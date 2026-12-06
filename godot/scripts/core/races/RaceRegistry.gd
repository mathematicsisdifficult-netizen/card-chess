class_name RaceRegistry
extends RefCounted

## 등록된 종족 기믹 모듈 레지스트리.
## 신규 종족 추가 시 아래 _MODULE_SCRIPTS 목록에 1줄만 추가하면 엔진에 자동 연결된다.

const _MODULE_SCRIPTS := [
	preload("res://scripts/core/races/SlaughterOrcModule.gd"),
	preload("res://scripts/core/races/TreelordElfModule.gd"),
	preload("res://scripts/core/races/PilotDwarfModule.gd"),
]

static var _modules: Array = []


static func get_modules() -> Array:
	if _modules.is_empty():
		for script_res in _MODULE_SCRIPTS:
			_modules.append(script_res.new())
	return _modules


static func get_module(race_id: String) -> RefCounted:
	for m in get_modules():
		if m.get_race_id() == race_id:
			return m
	return null
