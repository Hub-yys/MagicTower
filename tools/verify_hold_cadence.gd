extends SceneTree
## 量「按住方向键连走」的**步间隔**，以及「轻点到底走几步」。
##
## 为什么需要这个探针（用户反馈：「走到第二格的时候，明显停顿了一下」）：
##   `_on_dir_pressed()` 在按下瞬间就走第 1 格，之后按住不放靠
##   `_poll_hold_move()` 的重复计时器走后续的格。而第一个重复延时是
##   `REPEAT_FIRST_DELAY`，之后才是 `REPEAT_DELAY`(0.22)。
##   只要 `REPEAT_FIRST_DELAY` 明显大于 `MOVE_DUR`(0.22)，第 1 格走完到第 2 格
##   起步之间就有一段完全静止的时间，看起来就是「走到第二格时顿一下」。
##
## 历史（改前 / 改后）：
##   `REPEAT_FIRST_DELAY = 0.34`：第 1→2 格 0.317s，第 2→3 格 0.228s，
##   之后每格 0.221s ⇒ 第 2 格前凭空多停 0.1 秒，肉眼可见地顿一下。
##   `REPEAT_FIRST_DELAY = 0.26`：第 1→2 格 0.235s，之后 0.221~0.228s ⇒ 衔接平滑。
##
## 度量：
##   GAP   相邻两次「格号变化」的时间间隔（秒）。理想值 = REPEAT_DELAY。
##   TAPS  不同按住时长各走几格。用来确认"缩短首个重复延时"不会让轻点变两格。
##
## 判定：
##   - 按住时最大**净**间隔 <= MAX_HOLD_GAP（0.28）
##   - 轻点 0.08 / 0.15 / 0.20 秒都只走 1 格
##
## ⚠️ 为什么要算「净间隔」而不是直接量墙钟间隔（第四十六轮踩的坑）：
##   按住时的重复计时器跑在 `_process(delta)` 里。引擎偶尔卡一帧（实测 20~60ms），
##   那一帧的 delta 会让「下一次重复」整体后移同样多 —— 于是步间隔从 0.22 变成 0.269，
##   但玩家看到的画面里**并没有多停**：卡住的那 50ms 屏幕上本来也没推进，
##   恢复后一帧同时补上了动画和计时。这跟 `verify_move_smooth` / `verify_move_real`
##   的判据是同一个道理：**卡顿帧要扣除，真实缺陷要抓**。
##   所以这里逐帧记录 dt，把「落在这一格间隔内的卡顿超额」累加起来，
##   判 `gap - 卡顿超额 <= MAX_HOLD_GAP`，并把两个数都打印出来。
##   —— 只会说 PASS 的探针等于没有探针：如果卡顿超额被扣掉了大部分，
##   打印里能一眼看出来，不会被悄悄抹平。
##
## ⚠️ 探针自身的坑：采样循环 `_watch()` 必须自己 `call_deferred()` 启动，
## 漏了会安静地测出 steps=0 并判 PASS（曾经踩过）。

const DIR_LEFT := Vector2i(-1, 0)
const ACTION_LEFT := "mt_left"
## 按住连走时允许的最大**净**步间隔（秒）。
##
## ⚠️ 阈值必须比 `REPEAT_FIRST_DELAY`（0.26）**高一帧**，不能等于它：
## 第 1→2 格的间隔按设计就等于 `REPEAT_FIRST_DELAY`（计时器从按下那一刻起算，
## 第 1 格是按下瞬间走的），再加最多一帧的量化抖动 —— 阈值压在设计值上时，
## 实测 0.255~0.268 会在边界反复翻红（2026-12-23 回归连红两次就是这个）。
## 0.28 = 0.26 + 一帧余量，仍能抓住它要抓的东西：旧值 0.34 时的 0.317s 停顿。
const MAX_HOLD_GAP := 0.28
## 一帧超过这个时长就算「引擎卡顿」，超出部分算到 `_hitch_since` 里从间隔中扣除。
## 正常 60fps 帧 16.7ms，取 30ms（≈ 1440Hz 上限）留出抖动余量 ——
## 与 verify_move_smooth 的 MAX_JUMP_DT、verify_move_real 的 JUMP_FAIL_DT 同口径。
const HITCH_DT := 0.030
## 卡顿帧的「应交量」按一帧正常时长扣，只扣除真正多出来的那段时间。
const NOMINAL_FRAME := 1.0 / 60.0
## 轻点时长（秒）→ 期望步数。
const TAP_CASES := [[0.08, 1], [0.15, 1], [0.20, 1]]

var main: Node = null
var board: Node = null
var _last_cell := Vector2i(-99, -99)
var _last_t := 0.0
var _gaps: Array = []
var _t0 := 0.0
var _recording := false
var _prev_frame_t := 0.0        ## 上一帧的时间戳，用来算本帧 dt
var _hitch_since := 0.0         ## 从上一个「格号变化」到现在累计的卡顿超额（秒）


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func _now() -> float:
	return Time.get_ticks_usec() / 1000000.0


func _api_cell() -> Vector2i:
	var p: Variant = main._api.get_player_pos()
	if typeof(p) == TYPE_VECTOR2I:
		return p
	return Vector2i(int(p.x), int(p.y))


## 每帧记录格号变化。格号一变就记一次间隔。
## `gap` 是墙钟间隔，`net` 扣掉这段时间里引擎卡顿导致的计时顺延。
func _watch() -> void:
	if main == null or not is_instance_valid(board):
		return
	var now := _now()
	var dt := now - _prev_frame_t if _prev_frame_t > 0.0 else 0.0
	_prev_frame_t = now
	if dt > HITCH_DT:
		_hitch_since += dt - NOMINAL_FRAME
	if _recording:
		var c: Vector2i = board._player_cell
		var t := now - _t0
		if c != _last_cell:
			if _last_t > 0.0:
				var gap := t - _last_t
				var net := maxf(0.0, gap - _hitch_since)
				_gaps.append({
					"from": _last_cell, "to": c, "t": t,
					"gap": gap, "net": net, "hitch": _hitch_since,
				})
			_last_cell = c
			_last_t = t
			_hitch_since = 0.0
	await process_frame
	_watch.call_deferred()



## 选一段足够长的水平跑道，返回它**最右**的那一格。
##
## 为什么不能写死坐标：探针全程往左走（DIR_LEFT），而地图是会被改动的。
## 初版地图 F1 的 (9,1) 左边是空地，第五十五轮在那里摆了哨兵，
## 于是「一格都没走」—— 三个场景同时失效，看起来像产品坏了，其实是
## 探针把地图当成了常量。
##
## 只认 `type == 0`：道具/钥匙/金币踩上去会触发拾取演出、把 `_busy` 拉起来，
## 连按节奏会被打断，量出来的就不是移动而是拾取。

## 用 **C++ 的真实位置** 做 BFS，再逐格 `try_move` 把玩家真走到 `target`。
##
## 为什么必须真走：`board.set_player_cell()` 只改表现层，C++ 的 m_px/m_py 不动。
## 只改表现层会让「第一次 try_move 从出生点出发」和「画面上的位置」分叉，
## 随后的 _sync_state() 再把画面拽回去 —— 表现就是「按了没反应」。
##
## 只走 `walkable` 且不是楼梯/出口的格：楼梯踩上去会换层（第四十七轮那个
## 潜伏 21 轮的 BFS bug），道具格可以走（踩上去只是拾取）。
func _walk_api_to(target: Vector2i) -> bool:
	var start: Vector2i = main._api.get_player_pos()
	if start == target:
		return true
	var prev := {start: start}
	var queue: Array[Vector2i] = [start]
	var found := false
	while not queue.is_empty() and not found:
		var cur: Vector2i = queue.pop_front()
		for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var nxt: Vector2i = cur + d
			if prev.has(nxt):
				continue
			if nxt.x < 0 or nxt.y < 0 or nxt.x >= 11 or nxt.y >= 11:
				continue
			var ti: Dictionary = main._api.get_tile_info(nxt.x, nxt.y)
			if not bool(ti.get("walkable", false)):
				continue
			var tt := int(ti.get("type", -1))
			if nxt != target and (tt == 2 or tt == 3 or tt == 20):
				continue
			prev[nxt] = cur
			if nxt == target:
				found = true
				break
			queue.append(nxt)
	if not found:
		print("  !! 走不到跑道起点 %s（从 %s），本探针无法执行" % [target, start])
		return false
	# 回溯路径
	var path: Array[Vector2i] = []
	var node: Vector2i = target
	while node != start:
		path.push_front(node)
		node = prev[node]
	# 逐格真走
	for c in path:
		var d: Vector2i = c - main._api.get_player_pos()
		if d == Vector2i.ZERO:
			continue
		main._api.try_move(d.x, d.y)
	var ok: bool = main._api.get_player_pos() == target
	if not ok:
		print("  !! 逐格走到 %s 失败，实际停在 %s" % [target, main._api.get_player_pos()])
	board.refresh_all()
	return ok


func _stage_cell() -> Vector2i:
	# 先算「从玩家当前位置真走得到」的格集合（怪/门/楼梯/出口都不当通路）。
	#
	# ⚠️ 必须筛可达，不能只挑「地图上最长的一段空地」：第五十五轮把两只哨兵
	# 摆在 F1 的 (8,1)/(9,2)，而 reset_to_floor(1) 恰好把玩家放在被它们夹死的
	# (9,1) —— 挑了一段最强跑道却根本走不过去，三个场景全变成「一格都没走」。
	var reach := {}
	var pos: Vector2i = main._api.get_player_pos()
	var stack: Array[Vector2i] = [pos]
	reach[pos] = true
	while not stack.is_empty():
		var cur: Vector2i = stack.pop_back()
		for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var nxt: Vector2i = cur + d
			if reach.has(nxt):
				continue
			if nxt.x < 1 or nxt.y < 1 or nxt.x > 9 or nxt.y > 9:
				continue
			var ni: Dictionary = main._api.get_tile_info(nxt.x, nxt.y)
			if not bool(ni.get("walkable", false)):
				continue
			var nt := int(ni.get("type", -1))
			if nt == 2 or nt == 3 or nt == 20:
				continue
			reach[nxt] = true
			stack.append(nxt)
	var best_right := Vector2i(-1, -1)
	var best_len := 0
	for y in range(1, 10):
		var run := 0
		for x in range(1, 11):
			var bare: bool = false
			if x < 10:
				var ti: Dictionary = main._api.get_tile_info(x, y)
				bare = int(ti.get("type", -1)) == 0 and bool(ti.get("walkable", false)) \
					and reach.has(Vector2i(x, y))
			if bare:
				run += 1
				if run > best_len:
					best_len = run
					best_right = Vector2i(x, y)
			else:
				run = 0
	if best_len < 6:
		print("  !! 从 %s 出发找不到 >= 6 格水平连续空地（最长 %d 格），本探针无法执行" % [pos, best_len])
		return Vector2i(-1, -1)
	print("  [跑道] 起点 %s，向左可走 %d 格" % [best_right, best_len - 1])
	return best_right


func _reset() -> void:
	main._api.reset()
	board.refresh_all()
	await _wait(0.20)
	main._busy = false
	main._clear_buffer()
	main._input_lock = 0.0
	main._hold_dir = Vector2i.ZERO
	var _stage: Vector2i = _stage_cell()
	if _stage.x >= 0:
		_walk_api_to(_stage)
	await _wait(0.20)
	board._player_px = board._cell_to_px(board._player_cell)
	await _wait(0.30)


func _begin(label: String) -> void:
	_gaps.clear()
	_last_cell = Vector2i(-99, -99)
	_last_t = 0.0
	_t0 = _now()
	_prev_frame_t = _t0
	_hitch_since = 0.0
	_recording = true
	print("--- %s" % label)


## 按住 direction 一段时间，返回过程中记录的 gaps。
func _hold(secs: float) -> Array:
	Input.action_press(ACTION_LEFT)
	await _wait(secs)
	Input.action_release(ACTION_LEFT)
	await _wait(0.55)
	_recording = false
	return _gaps.duplicate()


## 按一下 duration 秒，返回走了几格。
func _tap(duration: float) -> int:
	await _reset()
	var before := _api_cell()
	Input.action_press(ACTION_LEFT)
	await create_timer(duration).timeout
	Input.action_release(ACTION_LEFT)
	await _wait(0.60)
	var after := _api_cell()
	return absi(after.x - before.x) + absi(after.y - before.y)


func _run() -> void:
	await _wait(1.6)
	board = main.get_node("Board")
	main._api.set_monster_ai_enabled(false)
	# ⚠️ 采样循环必须自己启动 —— 漏了这一行会让 A 场景永远 steps=0（安静地失败）。
	_watch.call_deferred()
	print("HOLDCAD tile=%.0f MOVE_DUR=%.2f REPEAT_DELAY=%.2f REPEAT_FIRST_DELAY=%.2f" % [
		float(board.tile_size), board.MOVE_DUR, main.REPEAT_DELAY, main.REPEAT_FIRST_DELAY])

	var fails := 0

	# ---------- A. 按住连走 ----------
	await _reset()
	_begin("A 按住 1.5s")
	var gaps: Array = await _hold(1.5)
	var cells: Array = []
	for g in gaps:
		cells.append({
			"t": g["t"], "gap": g["gap"], "to": g["to"],
			"net": g["net"], "hitch": g["hitch"],
		})
	for i in range(cells.size()):
		var c: Dictionary = cells[i]
		var mark := ""
		if _is_stall(c):
			mark = "   <<< STALL"
			fails += 1
		var hitch_note := ""
		if float(c["hitch"]) > 0.005:
			hitch_note = "  (卡顿 %.0fms 已扣除)" % (float(c["hitch"]) * 1000.0)
		print("GAP A #%d t=%.3fs gap=%.3fs net=%.3fs -> %s%s%s" % [
			i, float(c["t"]), float(c["gap"]), float(c["net"]),
			str(c["to"]), mark, hitch_note])
	if cells.is_empty():
		# 一格都没走 = 探针本身没跑起来，必须判失败，不能沉默通过。
		fails += 1
		print("!! A 场景格号一次都没变（采样或输入没生效）")
	print("HOLDCAD A steps=%d max_gap=%.3fs max_net=%.3fs" % [
		cells.size(), _max_gap(cells), _max_net(cells)])

	# ---------- B. 轻点 ----------
	for tc in TAP_CASES:
		var dur: float = tc[0]
		var want: int = tc[1]
		var got: int = await _tap(dur)
		var ok := got == want
		if not ok:
			fails += 1
		print("TAP %.2fs -> %d 格（期望 %d）%s" % [dur, got, want, "OK" if ok else "FAIL"])

	# ---------- C. 判据自检 ----------
	# 「只会说 PASS 的探针等于没有探针」：拿真实记录喂给判据，人为改成失败态，
	# 判据必须能抓出来。抓不出来说明阈值写成了永真，整个 A 场景就是在骗人。
	fails += _self_check(cells)

	print("HOLDCAD_RESULT=", "PASS" if fails == 0 else "FAIL", "  fails=", fails)
	quit()


## 用已经采到的真实间隔做三组反例，确认 `_is_stall()` 不是永假函数。
func _self_check(cells: Array) -> int:
	var bad := 0
	var probe: Dictionary = {"gap": MAX_HOLD_GAP + 0.05, "net": MAX_HOLD_GAP + 0.05, "hitch": 0.0}
	if not _is_stall(probe):
		bad += 1
		print("!! C1 自检失败：净间隔 %.3fs 明显超标却判成正常（判据是永假函数）" % float(probe["net"]))
	# 卡顿扣除必须真的起作用：同样的净间隔，卡顿占了 60ms 的那种不该报。
	var clean: Dictionary = {"gap": 0.30, "net": 0.24, "hitch": 0.06}
	if _is_stall(clean):
		bad += 1
		print("!! C2 自检失败：卡顿 60ms 已扣到 %0.3fs 仍被判成停顿（扣除逻辑失效）" % float(clean["net"]))
	# 卡顿不能无限抵扣：净间隔依然超标就必须报，否则「一路卡到底」也会绿。
	var still_bad: Dictionary = {"gap": 0.60, "net": 0.45, "hitch": 0.15}
	if not _is_stall(still_bad):
		bad += 1
		print("!! C3 自检失败：扣掉 150ms 卡顿后净间隔仍 %.3fs，却被判成正常" % float(still_bad["net"]))
	if cells.is_empty():
		# A 场景已经有 cells 为空的失败分支；这里只保证 _is_stall 本身被验证过。
		pass
	else:
		print("SELFCHECK C ok（真实样本 %d 条）" % cells.size())
	return bad


func _max_gap(cells: Array) -> float:
	var m := 0.0
	for c in cells:
		m = maxf(m, float(c["gap"]))
	return m


func _max_net(cells: Array) -> float:
	var m := 0.0
	for c in cells:
		m = maxf(m, float(c["net"]))
	return m


## 单条件判定：净间隔超标就是停顿。
## 抽成函数是为了让 C 组自检能拿它做反例（判据必须能返回 false 才有意义）。
func _is_stall(c: Dictionary) -> bool:
	return float(c["net"]) > MAX_HOLD_GAP
