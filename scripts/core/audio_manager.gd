extends Node

## audio_manager.gd —— 音频总线：背景音乐（BGM）+ 音效（SFX）。
##
## 设计边界（和 main.gd 的铁律一致）：
##   本文件**不知道任何游戏规则**。它只会「播放一个名字」，
##   至于什么时候该播什么，由 main.gd 在演出钩子里决定。
##
## 为什么不用 Godot 的 autoload：
##   project.godot 里没有 autoload 段，加 autoload 会让**所有** headless 探针
##   都多出一个常驻节点（包括那些根本不关心音频的），并且改 project.godot
##   需要重新导入。改成 main.gd 在 _ready() 里 `add_child(AudioManager.new())`，
##   只影响真实游戏，21 套逻辑探针一行都不用动。
##
## 为什么运行时设 loop_mode 而不是改 .import：
##   WAV 导入默认 `edit/loop_mode=0`（禁用）。如果在 `.import` 里开循环，
##   「导入配置」和「代码行为」就成了两个必须同时正确的地方，而 `.import`
##   是 Godot 自己生成的、改了容易被下次导入覆盖。运行时赋值只有一个真相源：
##   `AudioManager.BGM` 表里标了 `loop = true` 的那几首。
##
## headless 下能不能验：
##   能。`AudioServer` 的驱动会退化成 `Dummy`（不发声），但
##   `AudioStreamPlayer.playing` 与 `get_playback_position()` 照常推进 ——
##   所以 `tools/verify_audio.gd` 可以在无显示器环境里验证「真的在播」。

# ---------------------------------------------------------------- 资源表

const DIR := "res://assets/audio/"

## BGM 表：key -> 文件名（不含 .wav）。`loop = true` 的会在播放前设成
## LOOP_FORWARD + 整段循环。前四首见 tools/art/make_audio.py，扩展八首见
## tools/art/make_music.py：标题 / 商店 / 普通战斗 / 六章探索 / Boss / 胜负。
const BGM := {
	"title": {"file": "bgm_title", "loop": true},       # 标题/主菜单，32s，D 小调
	"tower": {"file": "bgm_tower", "loop": true},       # 第一章 潮汐浅层，58.18s，D 小调
	"coral": {"file": "bgm_coral", "loop": true},       # 第二章 珊瑚回廊，36s，D 大调
	"wreck": {"file": "bgm_wreck", "loop": true},       # 第三章 沉船墓场，32s，A 小调
	"rift": {"file": "bgm_rift", "loop": true},         # 第四章 深渊裂谷，30s，暗色脉冲
	"whale": {"file": "bgm_whale", "loop": true},       # 第五章 鲸骨王庭，40s，极慢空灵
	"throne": {"file": "bgm_throne", "loop": true},     # 第六章 海皇王座，32s，庄重行进
	"battle": {"file": "bgm_battle", "loop": true},     # 普通战斗，15s，128 BPM
	"shop": {"file": "bgm_shop", "loop": true},         # 商店，22.857s，G 大调
	"boss": {"file": "bgm_boss", "loop": true},         # Boss 战，20.87s，三全音
	"victory": {"file": "bgm_victory", "loop": false},  # 通关，14s，D 大调
	"gameover": {"file": "bgm_gameover", "loop": false},# 失败，16s，下行
}

## 六章探索主题；index = chapter - 1。
const CHAPTER_BGM := ["tower", "coral", "wreck", "rift", "whale", "throne"]

## 音效表：key = 文件名。全部 0.11~0.80s 的短音，可以叠放。
const SFX := [
	"sfx_step", "sfx_blocked", "sfx_hit", "sfx_kill", "sfx_hurt",
	"sfx_pickup", "sfx_door", "sfx_locked", "sfx_stairs", "sfx_levelup",
	"sfx_npc", "sfx_shop", "sfx_bagfull", "sfx_combat_lose",
]

## 音效同时发声的路数。战斗里「命中 + 受伤 + 升级」可能挤在一起，
## 4 路会在砍击中途把前一刀掐掉，8 路够用且仍是常数内存。
const SFX_VOICES := 8

## 音量。曲子的峰值统一归一化到 0.86（见 make_audio.py 的 write_wav(peak=)），
## 所以这里只需要给「音乐 / 音效」两组相对电平，不用逐文件调。
const MUSIC_DB := -8.0
const SFX_DB := -5.0

## 换曲淡入淡出。0.55s 够听出「换了一段」但不拖沓；
## 太短会有爆音（上一首还在响就被切），太长会和画面节奏脱节。
const FADE := 0.55

# ---------------------------------------------------------------- 状态

var _bgm_player: AudioStreamPlayer = null
var _sfx_pool: Array[AudioStreamPlayer] = []

var _cache: Dictionary = {}          ## 路径 -> AudioStream（含失败的 null）
var _missing: Dictionary = {}        ## 已报过缺失的路径，避免每帧刷日志

var _cur_bgm := ""                   ## 当前 BGM key（空 = 没在播）
var _music_gain := 1.0
var _sfx_gain := 1.0
var _enabled := true

var _fade_tween: Tween = null


func _ready() -> void:
	_ensure_players()


## 懒创建播放器。
##
## 为什么不只在 `_ready()` 里建：`_ready()` 只有在节点**进入场景树之后**才会被
## 引擎调用。而 `tools/verify_audio.gd` 在 `SceneTree._initialize()` 里
## `root.add_child(am)` —— 那时候树的 ready 阶段还没跑到，`_ready()` 不会被同步
## 调用，`_bgm_player` 就是 null。于是探针里所有 `_bgm_player.playing` 全炸成
## `Invalid access to property or key 'playing' on a base object of type 'Nil'`。
##
## 这不是探针的问题：**任何在 ready 之前用到音频的代码都会踩到同一个坑**。
## 所以创建动作必须幂等且从每个入口都能触发，而不是依赖某个特定调用时机。
func _ensure_players() -> void:
	if _bgm_player != null:
		return
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.name = "BgmPlayer"
	_bgm_player.bus = "Master"
	_bgm_player.volume_db = -80.0      # 从静音起，靠淡入拉起来
	add_child(_bgm_player)

	for i in range(SFX_VOICES):
		var p := AudioStreamPlayer.new()
		p.name = "Sfx%d" % i
		p.bus = "Master"
		p.volume_db = _sfx_db()
		add_child(p)
		_sfx_pool.append(p)


# ================================================================ BGM

## 切一首 BGM。同一首正在播时**什么都不做**（不重置播放位置）——
## 否则「从 F9 上到 F10」这种同一首曲子的场景会突然重头开始。
func play_bgm(key: String, fade: float = FADE) -> void:
	# ⚠️ 这里**不能**因为 `_enabled == false` 就 return。
	#
	# 我第一版写了 `if not _enabled: return`，后果是：静音时切到第 10 层，
	# `_sync_bgm()` 被丢掉；再取消静音时局面变成「人在 F10、曲子还是 F1 的」，
	# 而且因为 `key == _cur_bgm` 的判断，连重按 M 都修不回来。
	#
	# 静音是「听不见」，不是「什么都不发生」。状态该照样推进，
	# 只是音量由 `_music_db()` 压到 -80dB。
	# 幂等创建：节点可能还没进树（`_ready()` 未被调用），此时播放器为 null。
	# 每次入口都兜一次，比依赖「调用者保证 ready 已跑」可靠得多。
	_ensure_players()
	if key == _cur_bgm and _bgm_player.playing:
		return

	var st := _stream("res://assets/audio/%s.wav" % String(BGM.get(key, {}).get("file", "")))
	if st == null:
		_cur_bgm = ""
		return

	_prepare_loop(st, bool(BGM[key].get("loop", false)))
	_cur_bgm = key

	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()

	var target := _music_db()
	if _bgm_player.playing and _bgm_player.stream != null and fade > 0.01:
		# 正在放别的曲子：先淡出到 -80，再换 stream 淡入。
		# 直接换 stream 会有咔的一声（上一个波形被硬切）。
		_fade_tween = create_tween()
		_fade_tween.tween_property(_bgm_player, "volume_db", -80.0, fade * 0.5)
		_fade_tween.tween_callback(func() -> void:
			_bgm_player.stream = st
			_bgm_player.play())
		_fade_tween.tween_property(_bgm_player, "volume_db", target, fade * 0.5)
	else:
		_bgm_player.stream = st
		_bgm_player.volume_db = -80.0 if fade > 0.01 else target
		_bgm_player.play()
		if fade > 0.01:
			_fade_tween = create_tween()
			_fade_tween.tween_property(_bgm_player, "volume_db", target, fade)


func stop_bgm(fade: float = 0.4) -> void:
	_cur_bgm = ""
	if _bgm_player == null or not _bgm_player.playing:
		return
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.tween_property(_bgm_player, "volume_db", -80.0, fade)
	_fade_tween.tween_callback(_bgm_player.stop)


func explore_bgm_for_chapter(chapter: int) -> String:
	return String(CHAPTER_BGM[clampi(chapter - 1, 0, CHAPTER_BGM.size() - 1)])


## 按章选探索主题。章节边界由 C++ 的 get_level_info()["chapter"] 给出；
## 这个纯函数映射仅供没有 API 的旧调用/回归使用，边界与 level_data 一致。
func chapter_for_floor(floor_no: int) -> int:
	if floor_no <= 5:
		return 1
	if floor_no <= 15:
		return 2
	if floor_no <= 27:
		return 3
	if floor_no <= 42:
		return 4
	if floor_no <= 52:
		return 5
	return 6


## 兼容旧接口：has_boss 只代表「进入 Boss 战」时使用；探索阶段主流程会
## 直接调用 explore_bgm_for_chapter，Boss 所在楼层平时也播放本章主题。
func bgm_for_floor(floor_no: int, has_boss: bool = false) -> String:
	if has_boss:
		return "boss"
	return explore_bgm_for_chapter(chapter_for_floor(floor_no))


# ================================================================ SFX

## 播一个音效。`pitch` 用来给重复音（脚步声）加轻微随机，
## 否则连着走 5 格会像机器在打点。
func play_sfx(key: String, pitch: float = 1.0, db_offset: float = 0.0) -> void:
	if not _enabled:
		return
	_ensure_players()
	if _sfx_pool.is_empty():
		return
	var st := _stream("res://assets/audio/%s.wav" % key)
	if st == null:
		return

	var slot := _free_voice()
	if slot == null:
		return
	slot.stream = st
	slot.pitch_scale = pitch
	slot.volume_db = _sfx_db() + db_offset
	slot.play()


## 找一个没在播的 voice；全在播就抢最早那个（音效都是短音，
## 抢掉一个正在响的尾巴，听感上比「不发声」好）。
func _free_voice() -> AudioStreamPlayer:
	for p in _sfx_pool:
		if not p.playing:
			return p
	return _sfx_pool[0] if not _sfx_pool.is_empty() else null


# ================================================================ 音量

func set_music_gain(v: float) -> void:
	_music_gain = clampf(v, 0.0, 1.0)
	if _bgm_player != null and _bgm_player.playing:
		_bgm_player.volume_db = _music_db()


func set_sfx_gain(v: float) -> void:
	_sfx_gain = clampf(v, 0.0, 1.0)
	for p in _sfx_pool:
		p.volume_db = _sfx_db()


## 总开关。
##
## ★ 静音**不停播**，只把音量压到听不见。
##
## 为什么：静音时若 `stop_bgm()`，播放位置就归零了，再取消静音是从头开始 ——
## 玩家按两次 M，曲子被硬生生打断重来。他要的是「先别吵」，不是「换一首」。
## 让 BGM 继续走下去、只是把音量压到 -80dB，取消静音时接的就是当前这一小节。
##
## 音效则相反：静音时直接不播。音效没有「位置」可保留，
## 播了也是白白占用 voice（8 路池），还会挤掉别的音效。
func set_enabled(on: bool) -> void:
	_enabled = on
	if _bgm_player != null and _bgm_player.playing:
		_bgm_player.volume_db = _music_db()


func _music_db() -> float:
	# 静音时压到 -80dB（不是 -inf：-inf 乘任何系数还是 -inf，
	# 之后想调回来就再也调不动了）。
	if not _enabled:
		return -80.0
	# linear_to_db(0) 是 -inf，必须夹一下，否则 volume_db 会变成 -inf 后
	# 再乘任何系数都还是 -inf（静音后调不回来）。
	return MUSIC_DB + _gain_db(_music_gain)


func _sfx_db() -> float:
	return SFX_DB + _gain_db(_sfx_gain)


func _gain_db(g: float) -> float:
	return linear_to_db(maxf(g, 0.0001))


# ================================================================ 内部

## 载入并缓存。**失败必须返回 null 且只警告一次** ——
## 音频是可选资源，缺了游戏该照常能玩（这是「加音乐」不是「改成音乐游戏」）。
func _stream(path: String) -> AudioStream:
	if _cache.has(path):
		return _cache[path]

	if not ResourceLoader.exists(path):
		if not _missing.has(path):
			_missing[path] = true
			push_warning("[audio] 缺少资源：%s（先跑 tools/art/make_audio.py 并重新导入）" % path)
		_cache[path] = null
		return null

	var st: AudioStream = load(path)
	_cache[path] = st
	return st


func _prepare_loop(st: AudioStream, loop: bool) -> void:
	if not (st is AudioStreamWAV):
		return
	var w := st as AudioStreamWAV
	if not loop:
		w.loop_mode = AudioStreamWAV.LOOP_DISABLED
		return
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	# loop_end 单位是**采样帧**，不是秒。用 -1 留一帧余量，
	# 越界会被引擎钳成流长度（不会崩，但会让循环点少一帧的连续性）。
	w.loop_end = maxi(1, int(w.get_length() * float(w.mix_rate)) - 1)


# ================================================================ 供探针用

func current_bgm() -> String:
	return _cur_bgm


func is_bgm_playing() -> bool:
	return _bgm_player != null and _bgm_player.playing


func bgm_position() -> float:
	return _bgm_player.get_playback_position() if _bgm_player != null else -1.0


func bgm_loop_mode() -> int:
	if _bgm_player == null or not (_bgm_player.stream is AudioStreamWAV):
		return -1
	return int((_bgm_player.stream as AudioStreamWAV).loop_mode)


func active_sfx_voices() -> int:
	var n := 0
	for p in _sfx_pool:
		if p.playing:
			n += 1
	return n


## 校验表里每一首/每一个音效是否都能真的载入。
## 返回 {"ok": [...], "missing": [...]} —— 探针据此断言「资源齐全」。
func audit() -> Dictionary:
	var ok: Array[String] = []
	var missing: Array[String] = []
	for key in BGM:
		var path := "res://assets/audio/%s.wav" % String(BGM[key].get("file", ""))
		if _stream(path) != null:
			ok.append(path)
		else:
			missing.append(path)
	for key in SFX:
		var path := "res://assets/audio/%s.wav" % key
		if _stream(path) != null:
			ok.append(path)
		else:
			missing.append(path)
	return {"ok": ok, "missing": missing}
