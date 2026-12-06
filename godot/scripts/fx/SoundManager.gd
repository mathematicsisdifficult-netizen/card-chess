class_name SoundManager
extends Node

## 5단계: 다중 채널 효과음(SFX) 풀 + 음소거 토글 + BGM 슬롯 매니저.
## godot/assets/sfx/*.wav 파일을 덮어쓰기만 하면 코드 수정 없이 실제 음원으로 교체된다.

const POOL_SIZE := 8
const BGM_PATHS := ["res://assets/bgm/tavern_theme.ogg", "res://assets/bgm/tavern_theme.wav"]

const SFX_PATHS := {
	"card_draw": "res://assets/sfx/card_draw.wav",
	"card_summon": "res://assets/sfx/card_summon.wav",
	"attack_hit": "res://assets/sfx/attack_hit.wav",
	"shield_block": "res://assets/sfx/shield_block.wav",
	"magic_cast": "res://assets/sfx/magic_cast.wav",
	"heal": "res://assets/sfx/heal.wav",
	"destroy": "res://assets/sfx/destroy.wav",
	"turn_start": "res://assets/sfx/turn_start.wav",
	"victory": "res://assets/sfx/victory.wav",
	"cleaver_chop": "res://assets/sfx/cleaver_chop.wav",
	"bite_crunch": "res://assets/sfx/bite_crunch.wav",
	"gear_winch": "res://assets/sfx/gear_winch.wav",
	"blood_splat": "res://assets/sfx/blood_splat.wav",
	"hammer_smash": "res://assets/sfx/hammer_smash.wav",
	"emerald_chime": "res://assets/sfx/emerald_chime.wav",
}

var is_muted: bool = false
var bgm_volume: float = 0.70
var sfx_volume: float = 0.85
var _players: Array[AudioStreamPlayer] = []
var _bgm_player: AudioStreamPlayer
var _streams := {} # { key: AudioStream }
var _pool_index: int = 0


func _ready() -> void:
	for _i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.volume_db = -4.0
		add_child(p)
		_players.append(p)

	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.volume_db = -12.0
	_bgm_player.finished.connect(func() -> void:
		if not is_muted and _bgm_player.stream != null:
			_bgm_player.play()
	)
	add_child(_bgm_player)

	for key in SFX_PATHS.keys():
		var path: String = SFX_PATHS[key]
		if ResourceLoader.exists(path):
			var res := load(path)
			if res is AudioStream:
				_streams[key] = res

	_ensure_procedural_sfx()

	for bpath in BGM_PATHS:
		if ResourceLoader.exists(bpath):
			var bgm := load(bpath)
			if bgm is AudioStream:
				_bgm_player.stream = bgm
				_bgm_player.play()
				break

	var ps := load("res://scripts/core/ProfileStore.gd") as GDScript
	ps.ensure_loaded()
	apply_audio_settings(ps.bgm_volume, ps.sfx_volume, ps.muted)


func apply_audio_settings(p_bgm: float, p_sfx: float, p_muted: bool) -> void:
	bgm_volume = clampf(p_bgm, 0.0, 1.0)
	sfx_volume = clampf(p_sfx, 0.0, 1.0)
	is_muted = p_muted
	if _bgm_player != null:
		_bgm_player.volume_db = -80.0 if bgm_volume <= 0.001 else (linear_to_db(bgm_volume) - 8.0)
		_bgm_player.stream_paused = is_muted or bgm_volume <= 0.001


func set_muted(muted: bool) -> void:
	is_muted = muted
	if _bgm_player != null:
		_bgm_player.stream_paused = is_muted or bgm_volume <= 0.001
	var ps := load("res://scripts/core/ProfileStore.gd") as GDScript
	ps.muted = muted
	ps.save_settings()
	if is_muted:
		for p in _players:
			p.stop()


func toggle_mute() -> bool:
	set_muted(not is_muted)
	return is_muted


func play_sfx(key: String, pitch_jitter: float = 0.06, vol_offset_db: float = 0.0) -> void:
	if is_muted or sfx_volume <= 0.001 or not _streams.has(key) or _players.is_empty():
		return
	var p: AudioStreamPlayer = _players[_pool_index]
	_pool_index = (_pool_index + 1) % _players.size()
	p.stream = _streams[key]
	p.volume_db = linear_to_db(sfx_volume) - 3.0 + vol_offset_db
	p.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter) if pitch_jitter > 0.0 else 1.0
	p.play()


## 전용 WAV 파일이 없는 시그니처 효과음을 PCM AudioStreamWAV로 자동 합성
func _ensure_procedural_sfx() -> void:
	if not _streams.has("gear_winch"):
		_streams["gear_winch"] = _synth_gear_winch()
	if not _streams.has("blood_splat"):
		_streams["blood_splat"] = _synth_blood_splat()
	if not _streams.has("cleaver_chop"):
		_streams["cleaver_chop"] = _synth_cleaver_chop()
	if not _streams.has("bite_crunch"):
		_streams["bite_crunch"] = _synth_bite_crunch()
	if not _streams.has("hammer_smash"):
		_streams["hammer_smash"] = _synth_hammer_smash()
	if not _streams.has("emerald_chime"):
		_streams["emerald_chime"] = _synth_emerald_chime()


func _make_wav(samples: PackedFloat32Array, mix_rate: int = 22050) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var v: int = clampi(int(roundf(samples[i] * 32767.0)), -32768, 32767)
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	wav.data = bytes
	return wav


func _synth_gear_winch() -> AudioStreamWAV:
	# 톱니바퀴가 찰칵-찰칵-찰칵 돌아가는 사슬 감김음 (0.42초)
	var sr := 22050
	var n := int(sr * 0.42)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / float(sr)
		var click_phase := fmod(t * 22.0, 1.0)
		var click_env := exp(-click_phase * 28.0)
		var metal := sin(TAU * 920.0 * t) * 0.45 + sin(TAU * 1480.0 * t) * 0.35 + randf_range(-0.25, 0.25)
		out[i] = clampf(metal * click_env * 0.72, -1.0, 1.0)
	return _make_wav(out, sr)


func _synth_blood_splat() -> AudioStreamWAV:
	# 갈고리 처형 종료 시 "푸슉!" 소리 (0.28초)
	var sr := 22050
	var n := int(sr * 0.28)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / float(sr)
		var env := exp(-t * 14.0) * minf(1.0, t * 90.0)
		var noise := randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.28)
		var hiss := (noise - lp) * 0.75 + sin(TAU * (180.0 - 110.0 * t / 0.28) * t) * 0.4
		out[i] = clampf(hiss * env * 0.9, -1.0, 1.0)
	return _make_wav(out, sr)


func _synth_cleaver_chop() -> AudioStreamWAV:
	# 묵직한 푸줏간 식칼 내려찍기 (0.22초)
	var sr := 22050
	var n := int(sr * 0.22)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / float(sr)
		var thud := sin(TAU * (150.0 * exp(-t * 12.0)) * t) * exp(-t * 18.0)
		var blade := sin(TAU * 2200.0 * t) * exp(-t * 38.0) * 0.35 + randf_range(-0.4, 0.4) * exp(-t * 25.0)
		out[i] = clampf((thud * 0.85 + blade * 0.5), -1.0, 1.0)
	return _make_wav(out, sr)


func _synth_bite_crunch() -> AudioStreamWAV:
	# 맹수 이빨 물어뜯는 소리 (0.20초)
	var sr := 22050
	var n := int(sr * 0.20)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / float(sr)
		var env := exp(-t * 22.0) * (1.0 + 0.5 * sin(TAU * 42.0 * t))
		var crunch := randf_range(-0.85, 0.85) + sin(TAU * 240.0 * t) * 0.45
		out[i] = clampf(crunch * env * 0.65, -1.0, 1.0)
	return _make_wav(out, sr)


func _synth_hammer_smash() -> AudioStreamWAV:
	# 드워프 거대 망치 강타 + 톱니 파편음 (0.38초)
	var sr := 22050
	var n := int(sr * 0.38)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / float(sr)
		var slam := sin(TAU * (110.0 * exp(-t * 8.0)) * t) * exp(-t * 9.0) * 0.9
		var clang := (sin(TAU * 780.0 * t) + 0.6 * sin(TAU * 1310.0 * t)) * exp(-t * 11.0) * 0.45
		var scatter := randf_range(-0.35, 0.35) * exp(-t * 14.0)
		out[i] = clampf(slam + clang + scatter, -1.0, 1.0)
	return _make_wav(out, sr)


func _synth_emerald_chime() -> AudioStreamWAV:
	# 엘프 에메랄드 파동 공명음 (0.45초)
	var sr := 22050
	var n := int(sr * 0.45)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / float(sr)
		var env := exp(-t * 5.2) * minf(1.0, t * 40.0)
		var chord := sin(TAU * 523.25 * t) * 0.38 + sin(TAU * 659.25 * t) * 0.32 + sin(TAU * 783.99 * t) * 0.28
		out[i] = clampf(chord * env * 0.65, -1.0, 1.0)
	return _make_wav(out, sr)
