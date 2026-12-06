class_name GameSession
extends RefCounted

## 씬 간 공유되는 매치 설정 및 라우팅 상수 (Autoload 불필요)

const SCENE_MAIN_MENU := "res://scenes/MainMenu.tscn"
const SCENE_BATTLE := "res://scenes/BattleScene.tscn"
const SCENE_CODEX := "res://scenes/CardCodexScene.tscn"

static var p1_race: String = "slaughter_orc"
static var p2_race: String = "treelord_elf"
static var ai_difficulty: String = "normal"
static var match_mode: String = "ai" # "ai" | "local_2p" | "tutorial"
static var tutorial_stage_idx: int = 0
static var codex_initial_race: String = "slaughter_orc"
static var sound_muted: bool = false


static func is_local_2p() -> bool:
	return match_mode == "local_2p"


static func is_tutorial() -> bool:
	return match_mode == "tutorial"
