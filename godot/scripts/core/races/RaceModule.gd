class_name RaceModule
extends RefCounted

## 종족별 특수 기믹(액티브 효과·전용 마법) 모듈 베이스 클래스.
## 새 종족 추가 시 이 클래스를 상속해 RaceRegistry에 등록하면
## GameEngine.gd 본체를 수정하지 않고 종족 기믹을 확장할 수 있다.


func get_race_id() -> String:
	return ""


## 카드가 현재 사용할 수 있는 종족 전용 액티브 목록을 specs에 추가
func collect_active_specs(
	_engine: GameEngine,
	_card: CardData,
	_r: int,
	_c: int,
	_has_full_action: bool,
	_specs: Array[Dictionary]
) -> void:
	pass


## 종족 전용 액티브의 유효 타겟 좌표 반환.
## 처리했으면 {"handled": true, "cells": Array[Vector2i]}, 아니면 {"handled": false}
func get_active_targets(
	_engine: GameEngine,
	_card: CardData,
	_r: int,
	_c: int,
	_active_id: String,
	_step: int
) -> Dictionary:
	return {"handled": false}


## 종족 전용 액티브 실행.
## 처리했으면 {"handled": true, "events": Array[GameEvent]}, 아니면 {"handled": false}
func execute_active(
	_engine: GameEngine,
	_card: CardData,
	_r: int,
	_c: int,
	_active_id: String,
	_t1: Vector2i,
	_t2: Vector2i
) -> Dictionary:
	return {"handled": false}


## 종족 전용 일반 마법(spell_kind) 실행.
## 처리했으면 {"handled": true, "events": Array[GameEvent]}, 아니면 {"handled": false}
func execute_spell(
	_engine: GameEngine,
	_player: int,
	_card: CardData,
	_kind: String,
	_target_r: int,
	_target_c: int,
	_second_r: int,
	_second_c: int
) -> Dictionary:
	return {"handled": false}
