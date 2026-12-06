class_name GameSession
extends RefCounted

## 씬 간 공유되는 매치 설정 및 라우팅 상수 (Autoload 불필요)

const SCENE_MAIN_MENU := "res://scenes/MainMenu.tscn"
const SCENE_BATTLE := "res://scenes/BattleScene.tscn"
const SCENE_CODEX := "res://scenes/CardCodexScene.tscn"

static var p1_race: String = "slaughter_orc"
static var p2_race: String = "treelord_elf"
static var ai_difficulty: String = "normal"
static var codex_initial_race: String = "slaughter_orc"
static var sound_muted: bool = false
