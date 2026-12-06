# Card Chess — Godot 4 (1~2단계 프로토타입)

기존 웹 프로토타입(`index.html`, `src/`)은 그대로 보존한 채, **Godot 4.3+** 기반으로 하스스톤풍 전장 UI(1단계)와 엔진–연출 분리 이벤트 큐 파이프라인(2단계)을 구축한 프로젝트입니다.

## 실행 방법
1. **Godot 4.3 이상** (Standard 버전) 실행
2. `Import` → 이 폴더의 `project.godot` 선택 → 열기
3. `F5` (Play) 클릭 → 바로 대전 테스트 가능

## 구현된 구조

### 2단계: 엔진–연출 분리 (`scripts/core/`)
- `GameEvent.gd`: 엔진이 방출하는 이벤트 모델 (`DRAW_CARD`, `SUMMON`, `MOVE`, `ATTACK`, `DAMAGE`, `HEAL`, `DESTROY`, `SPELL_CAST`, `CAPTURE_UPDATE`, `TURN_START`, `GAME_OVER`)
- `CardData.gd`: 카드/스탯/종족 모델 + 3~4단계 에셋 메타데이터(`art_path`, `vfx_key`, `sfx_key`)
- `GameEngine.gd`: UI/노드 의존성 0%의 순수 로직 엔진. 모든 액션 및 AI 턴이 `Array[GameEvent]`를 반환
- `EventQueuePlayer.gd`: `Array[GameEvent]`를 `await` 기반으로 하나씩 순차 재생하며 재생 중 입력을 잠그는 오케스트레이터

### 1단계: 하스스톤풍 전장 UI & 인터랙션 (`scripts/ui/`, `scenes/`)
- `BattleScene.tscn` / `BattleScene.gd`: 전체 화면 전장 테이블, 상단 상대 핸드, 중앙 4×4 보드, 하단 내 핸드, 우측 드로우 더미 3종 & 턴 종료 버튼, 중앙 턴 배너
- `CardView.gd` & `HandView.gd`: 부채꼴(Fan Arc) 핸드 배치, 호버 확대/부상, 드래그 앤 드롭
- `BoardTile.gd` & `BoardToken.gd`: 점령 색상 시각화, 이동/소환(초록) & 공격(빨강) 하이라이트, 행동 가능 초록 오라, 돌진·피격 흔들림·소환·파괴 애니메이션
- `TargetingArrow.gd`: 곡선 베지어 타겟팅 화살표 (마법 시전 및 보드 기물 이동/공격)
- `FloatingText.gd`: 데미지(`-3`), 치유(`+3`), 마법명 플로팅 텍스트

## 다음 단계 (3~4단계) 확장 포인트
- **카드 일러스트 연결**: `CardData.art_path`에 이미지 경로를 넣고 `CardView.gd`의 `_art_box`를 `TextureRect`로 교체
- **전체 룰 이식**: `src/data.js`와 `src/engine.js`의 특수 기믹(기동요새 탑승, 나무 성장 3단계, 고기 도살/해체, 영웅 프로모션 등)을 `GameEngine.gd`로 옮기고 대응하는 `GameEvent.Type` 추가
- **사운드/VFX 추가**: `BattleScene.gd`의 `_handle_event()` 각 분기에 `AudioStreamPlayer`와 `GPUParticles2D` 연결
