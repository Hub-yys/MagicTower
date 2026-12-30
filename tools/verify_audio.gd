extends SceneTree

## verify_audio —— 音乐与音效的回归。
##
## 为什么需要这一套：
##   「有 wav 文件」和「游戏里真的有声音」之间隔着四道坎，每一道都曾经
##   在这类项目里静默失败：
##     ① 生成失败（文件 0 字节 / 全静音 / 削顶爆音）—— 看文件存在看不出来；
##     ② 没导入（Godot 没生成 .import）—— `load()` 返回 null，但游戏照常跑；
##     ③ 代码没接线（资源齐全但没有任何一处调用 play_sfx）—— 完全听不出；
##     ④ 循环点不连续（首尾样本跳变）—— 每 58 秒「咔」一下，几乎没人会去查。
##   所以本套不只看「文件在不在」，而是逐项量：PCM 头、时长、峰值、RMS、
##   首尾样本跳变、loop_mode、播放位置推进，以及**源码里是否真的调了音效**。
##
## 判据分层：
##   A. 18 个资源全部能被 Godot 载入（导入成功）
##   B. WAV PCM 头正确（22050Hz / 16bit / 单声道），时长与设计一致
##   C. 电平健康：不静音（peak>=0.70）、不削顶（peak<=0.99）、有内容（rms>=0.04）
##   D. 循环曲首尾连续（跳变远小于内部最大样本差）
##   E. BGM 表与 loop_mode 对得上（tower/boss 循环，victory/gameover 不循环）
##   F. 真的能播：play 之后 playing==true 且播放位置在推进
##   G. 同一首重复 play 不重置播放位置（换层不该把曲子从头开始）
##   H. 音效真能出声（voice 活跃数 > 0）
##   I. 资源缺失时优雅降级（不崩、不抛错）
##   J. **反例自检**：人为造一个首尾跳变，D 组的判据必须抓到它
##   K. main.gd 源码里真的有音效调用（接线检查，纯静态）
##
## 运行：Godot --headless --path <项目> --script res://tools/verify_audio.gd

const AUDIO_DIR := "res://assets/audio/"
const AudioManager = preload("res://scripts/core/audio_manager.gd")

## 时长期望（秒）。来自 tools/art/make_audio.py 的曲式结构，
## 改了曲子必须同步改这里 —— 这正是「时长是设计的一部分」的意思。
const EXPECT_DUR := {
	"bgm_title": 32.00,
	"bgm_shop": 22.857,
	"bgm_battle": 15.00,
	"bgm_coral": 36.00,
	"bgm_wreck": 32.00,
	"bgm_rift": 30.00,
	"bgm_whale": 40.00,
	"bgm_throne": 32.00,
	"bgm_tower": 58.18,
	"bgm_boss": 20.87,
	"bgm_victory": 14.00,
	"bgm_gameover": 16.00,
	"sfx_step": 0.11,
	"sfx_blocked": 0.15,
	"sfx_hit": 0.17,
	"sfx_kill": 0.42,
	"sfx_hurt": 0.30,
	"sfx_pickup": 0.30,
	"sfx_door": 0.42,
	"sfx_locked": 0.30,
	"sfx_stairs": 0.62,
	"sfx_levelup": 0.80,
	"sfx_npc": 0.24,
	"sfx_shop": 0.34,
	"sfx_bagfull": 0.28,
	"sfx_combat_lose": 0.34,
}

const LOOP_BGM := ["title", "tower", "coral", "wreck", "rift", "whale", "throne", "battle", "shop", "boss"]
const ONESHOT_BGM := ["victory", "gameover"]

## 电平门槛。
const PEAK_MIN := 0.70
const PEAK_MAX := 0.99
const RMS_MIN := 0.04

## 循环点跳变门槛：首尾之差必须小于「**本曲自己的峰值**」的这个比例。
##
## 为什么是「相对峰值」而不是「相对内部最大斜率」：
## 我第一版写的是 `jump <= 内部最大相邻差 * 0.30`，结果一条首尾完全连续的
## 正弦被判成有缝 —— 因为正弦过零点那一格的最大斜率本来就是 151，
## 而首尾差 150 恰好等于「一格正常步进」，这是**连续**的表现，不是断层。
## 用内部最大斜率做基准会惩罚「本来就有陡峭波形」的曲子。
##
## 为什么是「相对峰值」而不是「相对满量程」：一个 -40dB 的安静长音里，
## 满量程 2% 的台阶听上去比曲子本身还响。判据要跟着曲子自己的响度走。
##
## 0.02 ⇒ 台阶比本曲最响处低 34dB 以上，在 22050Hz 单声道下听不出来。
const LOOP_GAP_RATIO := 0.02

## main.gd 里必须出现的音效调用（接线检查）。
const WIRED_SFX := [
	"sfx_step", "sfx_blocked", "sfx_hit", "sfx_kill", "sfx_hurt",
	"sfx_pickup", "sfx_door", "sfx_locked", "sfx_stairs", "sfx_levelup",
	"sfx_npc", "sfx_shop", "sfx_bagfull", "sfx_combat_lose",
]

var _pass := 0
var _fail := 0
var am: Node = null


func _initialize() -> void:
	print("=== verify_audio：音乐 / 音效 ===")
	_run()


func _run() -> void:
	# 先等一帧再做事。
	#
	# `_initialize()` 是在 SceneTree 刚开始初始化时被调用的，那一刻虽然
	# `root` 存在、`add_child()` 也不报错，但整棵树还没真正进入「运行中」
	# 状态 —— 此时 `AudioStreamPlayer.play()` 会被引擎拒绝：
	#     ERROR: Playback can only happen when a node is inside the scene tree
	# 而 `play()` 失败**不会抛异常**，只是 `playing` 保持 false，
	# 于是断言只能看到「真的没在播」，完全看不出根因是「树还没活」。
	#
	# 这正是我在 audio_manager 里加 `_ensure_players()` 的同一个坑的第二个面：
	# 一个是「播放器还没建」，一个是「播放器建了但树还没活」。
	await process_frame

	# A：全部资源都能载入
	_audit()

	# B / C / D：逐文件量 PCM
	for key in EXPECT_DUR:
		_check_pcm(key)

	# 资源层全过才往下测运行时行为（不然会在 null 上滚雪球）
	#
	# ⚠️ 下面三个函数体里都有 `await`，所以调用处**必须**写 `await`。
	# 少写一个 `await` 的后果不是报错，而是那个协程被直接丢弃 ——
	# 函数里剩下的断言一条都不执行，汇总数字变小、结果却是 PASS。
	# 我第一次跑就是这么「通过」的：216 PASS / 0 FAIL，而成
	# 「播放位置在推进」「多路并发」「重复播不重置」三组共 5 条根本不存在。
	# 这正是 verify_move_real 那个「0 帧全绿」的同一个病：**没有断言的通过
	# 比没有测试更危险，因为它会给你信心。**
	if _fail == 0:
		_loop_modes()
		await _playback()
		await _sfx_playback()
		await _degrade()
		_self_check()
		_wiring()

	var total := _pass + _fail
	# 断言总数下界：见 MIN_ASSERTIONS 的注释（防「协程被静默丢弃」）
	if total < MIN_ASSERTIONS:
		_fail += 1
		print("FAIL  断言总数 %d < 下界 %d —— 有测试段没跑到（多半是漏写 await）"
			% [total, MIN_ASSERTIONS])

	print("\n--- 汇总: %d PASS / %d FAIL ---" % [_pass, _fail])
	print("AUDIO_RESULT=%s" % ("PASS" if _fail == 0 else "FAIL"))
	quit(0 if _fail == 0 else 1)


# ================================================================ A. 载入

func _audit() -> void:
	am = AudioManager.new()
	am.name = "AudioUnderTest"
	root.add_child(am)

	var r: Dictionary = am.audit()
	var ok: Array = r.get("ok", [])
	var missing: Array = r.get("missing", [])
	_check(missing.is_empty(), "26 个音频资源全部可载入（缺 %d 个：%s）"
		% [missing.size(), str(missing)])
	_check(ok.size() == EXPECT_DUR.size(),
		"载入成功的资源数 == %d（实际 %d）" % [EXPECT_DUR.size(), ok.size()])


# ================================================================ B/C/D. PCM

## 直接读 .wav 原始字节解 PCM。
##
## ⚠️ **不能用 `load()` 拿 AudioStreamWAV.data**：导入参数是
##    `compress/mode=2`（QOA 有损压缩），`data` 里是 QOA 码流不是 PCM 样本。
##    想在样本级别验「首尾连续」，只能回到源文件自己解 RIFF。
func _check_pcm(key: String) -> void:
	var path := AUDIO_DIR + key + ".wav"
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_check(false, "%s 源文件可读（open 失败）" % key)
		return
	var raw := f.get_buffer(f.get_length())
	f.close()

	if raw.size() < 44:
		_check(false, "%s 文件头不足 44 字节（%d）" % [key, raw.size()])
		return
	# RIFF/WAVE 魔数
	var tag := raw.slice(0, 4).get_string_from_ascii()
	var wave := raw.slice(8, 12).get_string_from_ascii()
	_check(tag == "RIFF" and wave == "WAVE", "%s 是合法 RIFF/WAVE" % key)
	if tag != "RIFF" or wave != "WAVE":
		return

	# 逐个 chunk 找 fmt / data
	var pos := 12
	var fmt_ok := false
	var n_ch := 0
	var rate := 0
	var bits := 0
	var data_off := -1
	var data_len := 0
	while pos + 8 <= raw.size():
		var cid := raw.slice(pos, pos + 4).get_string_from_ascii()
		var clen := raw.decode_u32(pos + 4)
		var body := pos + 8
		if cid == "fmt ":
			var audio_format := raw.decode_u16(body)
			n_ch = raw.decode_u16(body + 2)
			rate = raw.decode_u32(body + 4)
			bits = raw.decode_u16(body + 14)
			fmt_ok = audio_format == 1
		elif cid == "data":
			data_off = body
			data_len = clen
			break
		pos = body + clen + (clen & 1)

	_check(fmt_ok, "%s fmt 是 PCM（format==1）" % key)
	_check(n_ch == 1, "%s 单声道（实际 %d 声道）" % [key, n_ch])
	_check(rate == 22050, "%s 采样率 22050（实际 %d）" % [key, rate])
	_check(bits == 16, "%s 16bit（实际 %d）" % [key, bits])
	if data_off < 0 or bits != 16 or n_ch != 1:
		_check(false, "%s 能定位到 data 块" % key)
		return

	var n := data_len / 2
	var dur := float(n) / float(rate)
	var want: float = EXPECT_DUR[key]
	# 时长容差 0.02s：make_audio.py 的尾巴折叠是按整数采样截断的，
	# 允许最后一两个采样帧的取整误差。
	_check(absf(dur - want) <= 0.02,
		"%s 时长 %.3fs（期望 %.2fs）" % [key, dur, want])

	# 样本：求峰值、RMS、首尾跳变
	var peak := 0.0
	var sq := 0.0
	var prev := 0
	var first := 0
	var last := 0
	for i in range(n):
		var v := raw.decode_s16(data_off + i * 2)
		if i == 0:
			first = v
		prev = v
		last = v
		var a := absf(float(v) / 32768.0)
		if a > peak:
			peak = a
		sq += float(v) * float(v)

	var rms := sqrt(sq / float(n)) / 32768.0
	_check(peak >= PEAK_MIN, "%s 不静音 peak=%.3f >= %.2f" % [key, peak, PEAK_MIN])
	_check(peak <= PEAK_MAX, "%s 不削顶 peak=%.3f <= %.2f" % [key, peak, PEAK_MAX])
	_check(rms >= RMS_MIN, "%s 有实际内容 rms=%.3f >= %.2f" % [key, rms, RMS_MIN])

	# D：首尾连续（只对循环曲判）。
	#
	# 判据：首尾差 <= 本曲自身峰值 * LOOP_GAP_RATIO。
	#
	# 我先后试过两种基准，都错了，记在这里免得再走一遍：
	#   ① 「相对满量程」：安静的长音里一个 -34dB 的台阶，相对曲子本身太响。
	#   ② 「相对内部最大斜率」：一条完全连续的正弦会被判成有缝 ——
	#      正弦过零点的正常步进就是它的最大斜率，首尾差等于一格正常步进
	#      恰恰证明它是连续的。
	# 用「本曲峰值」既跟随响度、又不被波形陡峭度误导。
	var jump := absi(first - last)
	var gap_limit := _gap_limit(int(peak * 32768.0))
	if key in LOOP_BGM:
		_check(jump <= gap_limit,
			"%s 循环点连续：首尾差 %d <= %d（峰值 %.3f 的 %.0f%%）"
			% [key, jump, gap_limit, peak, LOOP_GAP_RATIO * 100.0])
	elif key.begins_with("bgm_"):
		# 不循环的曲子首尾不需要连续，但**必须淡到静音**：
		# 结束时还剩一大截的波形被切掉，就是切歌那一下的「咔」。
		_check(absf(float(last) / 32768.0) <= 0.02,
			"%s 尾端已淡到静音（|last|=%.3f）" % [key, absf(float(last) / 32768.0)])
	else:
		# 音效：起点和尾端都必须接近静音。
		# 起点不静音 = 一触发就「咔」；尾端不静音 = 叠放或被打断时爆音。
		_check(absf(float(first) / 32768.0) <= 0.02,
			"%s 起点从静音开始（|first|=%.3f）" % [key, absf(float(first) / 32768.0)])
		_check(absf(float(last) / 32768.0) <= 0.02,
			"%s 尾端已淡到静音（|last|=%.3f）" % [key, absf(float(last) / 32768.0)])


# ================================================================ E. loop_mode

func _loop_modes() -> void:
	for key in LOOP_BGM:
		am.play_bgm(key, 0.0)
		_check(am.current_bgm() == key, "play_bgm(%s) 生效" % key)
		_check(am.bgm_loop_mode() == AudioStreamWAV.LOOP_FORWARD,
			"%s loop_mode == LOOP_FORWARD（实际 %d）" % [key, am.bgm_loop_mode()])
	for key in ONESHOT_BGM:
		am.play_bgm(key, 0.0)
		_check(am.current_bgm() == key, "play_bgm(%s) 生效" % key)
		_check(am.bgm_loop_mode() == AudioStreamWAV.LOOP_DISABLED,
			"%s loop_mode == LOOP_DISABLED（实际 %d）" % [key, am.bgm_loop_mode()])


# ================================================================ F/G. 播放

func _playback() -> void:
	am.play_bgm("tower", 0.0)
	_check(am.is_bgm_playing(), "tower 真的在播（playing == true）")

	var p0: float = am.bgm_position()
	await _wait(0.25)
	var p1: float = am.bgm_position()
	# 0.25 秒里播放位置要推进；用 >= 0.05 而不是 >= 0.2 是因为 headless 的
	# Dummy 驱动按帧推进，慢机器上可能只走几帧。
	_check(p1 > p0 + 0.05, "播放位置在推进 %.3f -> %.3f" % [p0, p1])

	# G：同一首重复 play 不能重置
	am.play_bgm("tower", 0.0)
	var p2: float = am.bgm_position()
	_check(p2 >= p1 - 0.05,
		"重复播同一首不重置位置（%.3f 不该小于 %.3f）" % [p2, p1])

	# 探索按章分主题；显式传 has_boss=true 时仍可直接选 Boss 曲。
	_check(am.bgm_for_floor(1) == "tower", "第一章探索曲 = tower")
	_check(am.bgm_for_floor(6) == "coral", "第二章探索曲 = coral")
	_check(am.bgm_for_floor(16) == "wreck", "第三章探索曲 = wreck")
	_check(am.bgm_for_floor(28) == "rift", "第四章探索曲 = rift")
	_check(am.bgm_for_floor(43) == "whale", "第五章探索曲 = whale")
	_check(am.bgm_for_floor(58) == "throne", "第六章/末章探索曲 = throne（不是 tower）")
	_check(am.bgm_for_floor(5, true) == "boss", "Boss 战可切 boss")
	_check(am.explore_bgm_for_chapter(2) == "coral" and am.explore_bgm_for_chapter(6) == "throne",
		"主流程按 C++ 章节号选探索主题")


func _sfx_playback() -> void:
	# 先把所有 voice 停掉，避免前面测试残留影响计数
	await _wait(1.0)
	am.play_sfx("sfx_hit")
	var n: int = am.active_sfx_voices()
	_check(n >= 1, "play_sfx(sfx_hit) 有活跃 voice（%d）" % n)

	# 多路并发：8 路池，连开 5 个短音必须都能拿到 voice
	await _wait(0.5)
	for i in range(5):
		am.play_sfx("sfx_step")
	await _wait(0.02)
	var n2: int = am.active_sfx_voices()
	_check(n2 >= 2, "多个音效可并发（活跃 %d 个）" % n2)


# ================================================================ I. 降级

func _degrade() -> void:
	# 不存在的 key：不能崩，current_bgm 应变成空
	am.play_bgm("no_such_song", 0.0)
	_check(am.current_bgm() == "", "播放不存在的 BGM 不发疯（current_bgm 为空）")
	am.play_sfx("no_such_sfx")
	_check(true, "播放不存在的音效不崩")
	# 恢复
	am.play_bgm("tower", 0.0)
	_check(am.is_bgm_playing(), "降级后还能正常恢复播放")


# ================================================================ J. 反例自检

## 人为造三条假样本，两条「有缝」、一条「无缝」，D 组的判据必须分别抓到 / 放过。
##
## 不做这一步的判据等于没有判据：如果门槛写错（比如写成
## `jump <= limit * 1000`），真实曲子全绿，而曲子在出问题时也全绿。
## 反例自检是唯一能证明「这条判据真的在判」的办法。
func _self_check() -> void:
	var n := 1000

	# ---- 反例 1：正常的响曲子，但首尾差占了满量程的一半。
	# 峰值 16384、首尾差 16384 ⇒ 100% 峰值，远超 2% ⇒ 必须判有缝。
	var jag := PackedInt32Array()
	jag.resize(n)
	for i in range(n):
		jag[i] = 0 if i < n / 2 else 16384
	var js_peak := _peak_of(jag)
	var js_jump := absi(jag[0] - jag[n - 1])
	var js_limit := _gap_limit(js_peak)
	_check(js_jump > js_limit,
		"自检①：响度正常的曲子首尾断层被抓到（首尾 %d > 限 %d，峰值 %d）"
		% [js_jump, js_limit, js_peak])

	# ---- 反例 2：**很安静**的曲子（峰值只有 2000），首尾差 100。
	# 100 只占满量程 0.3% —— 按「相对满量程」的判据会放过它。
	# 但它占了本曲峰值的 5%，比曲子本身还突兀 ⇒ 必须判有缝。
	# 这一条专门守「基准必须是本曲峰值，不能是满量程」。
	var quiet := PackedInt32Array()
	quiet.resize(n)
	for i in range(n):
		quiet[i] = 1000 + (i % 2) * 1000      # 1000..2000 之间来回，峰值 2000
	quiet[n - 1] = quiet[0] - 100
	var q_peak := _peak_of(quiet)
	var q_jump := absi(quiet[0] - quiet[n - 1])
	var q_limit := _gap_limit(q_peak)
	_check(q_jump > q_limit,
		"自检②：安静曲子里的相对大台阶仍被抓到（首尾 %d > 限 %d，峰值仅 %d）"
		% [q_jump, q_limit, q_peak])

	# ---- 正例：真正首尾连续的正弦，**必须**被判成无缝。
	# 峰值 8000 ⇒ 限 160；首尾差 150 恰好是一格正常步进，落在限内。
	# 这一条守的是「不能把好的判成坏的」—— 我第一版用「内部最大斜率」
	# 做基准时就是在这里翻车：正弦过零点的正常步进 151 被当成「缝」的尺度。
	var sine := PackedInt32Array()
	sine.resize(n)
	for i in range(n):
		sine[i] = int(8000.0 * sin(TAU * 3.0 * float(i) / float(n)))
	var si_peak := _peak_of(sine)
	var si_jump := absi(sine[0] - sine[n - 1])
	var si_limit := _gap_limit(si_peak)
	_check(si_jump <= si_limit,
		"自检③：首尾连续的正弦不被误判（首尾 %d <= 限 %d，峰值 %d）"
		% [si_jump, si_limit, si_peak])


## 取一段样本的峰值（绝对值）。
func _peak_of(samples: PackedInt32Array) -> int:
	var p := 0
	for v in samples:
		var a := absi(v)
		if a > p:
			p = a
	return p


## 首尾跳变的上限：本曲峰值的 LOOP_GAP_RATIO 倍。
## 抽成函数是为了让自检和真实断言用**同一份公式** —— 两处各写一遍，
## 改了判据却忘了改自检，自检就会变成「永远绿」的摆设。
func _gap_limit(peak_samples: int) -> int:
	return maxi(2, int(float(peak_samples) * LOOP_GAP_RATIO))


# ================================================================ K. 接线

## 静态检查 main.gd 里是否真的调了每个音效。
##
## 为什么这条必要：加了 18 个 wav、写了 audio_manager、**但一行都不接线**，
## 上面 A~J 全绿，游戏里照样一点声音都没有。这就是「资源存在」与
## 「功能可用」之间那条最容易漏的缝。
func _wiring() -> void:
	var f := FileAccess.open("res://scripts/main.gd", FileAccess.READ)
	if f == null:
		_check(false, "能读到 scripts/main.gd")
		return
	var src := f.get_as_text()
	f.close()

	var miss: Array = []
	for key in WIRED_SFX:
		if not src.contains('_sfx("%s"' % key):
			miss.append(key)
	_check(miss.is_empty(), "main.gd 接线了全部 %d 个音效（缺 %s）"
		% [WIRED_SFX.size(), str(miss)])

	_check(src.contains("_sync_bgm()"), "main.gd 有 _sync_bgm()（换层切曲）")
	_check(src.contains('play_bgm("title"'), "main.gd 标题画面切 title 曲")
	_check(src.contains('play_bgm("shop"'), "main.gd 商店打开切 shop 曲")
	_check(src.contains('"boss" if _combat_is_boss else "battle"'), "main.gd 交战按 Boss/普通怪切 boss/battle")
	_check(src.contains("explore_bgm_for_chapter(chapter)"), "main.gd 探索按章节切六章主题")
	_check(src.contains("_combat_music_active = true") and src.contains("_combat_music_active = false"),
		"main.gd 开战进战斗曲、结束释放回探索曲")
	_check(src.contains('play_bgm("victory"'), "main.gd 结局切 victory 曲")
	_check(src.contains('play_bgm("gameover"'), "main.gd 结局切 gameover 曲")
	_check(src.contains("AudioManager.new()"), "main.gd 创建了 AudioManager")


# ================================================================ 工具

## 本次应该跑到的断言总数（下界）。
##
## 存在的理由：我踩过一次「协程被丢弃」——
## `_playback()` 内部有 `await`，但调用处忘了写 `await`，于是函数只执行到
## 第一个 `await` 就被丢弃，后面 5 条断言一条都没跑；汇总打印
## `216 PASS / 0 FAIL`，`AUDIO_RESULT=PASS`，一切看起来完美。
##
## **断言变少和断言变红是两种故障，前者不会自己冒出来。**
## 所以这里钉一个下界：新增断言时必须同步抬高它，忘记抬就报一点红；
## 哪天协程又被悄悄丢了，这个数字会先塌下来。
##
## 抬高它的动作本身就是一次「我确实加了断言」的确认。
## 新增 8 首配乐后 PCM + 循环 + 映射 + 接线断言增加；当前实测 329 条。
const MIN_ASSERTIONS := 329

func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", msg)
	else:
		_fail += 1
		print("FAIL  ", msg)
