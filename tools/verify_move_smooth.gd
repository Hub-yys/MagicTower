extends SceneTree
## 走路补间中途被"硬吸附"打断时的一帧瞬移检测（board_view 单元级）。
##
## 背景（用户反馈）："移动还是有问题，有时候像是飞过来一样"。
##
## 机制：`main.gd` 的 `_play_move()` 只等 `STEP_ANIM_WAIT = 0.02` 秒就放开 `_busy`，
## 而 `board_view.gd` 的 `MOVE_DUR = 0.22` 还要再跑 0.20 秒。在这 0.20 秒窗口里，
## 任何一次硬吸附（`turn_facing` / `play_bump` / `play_attack` / `hit_recoil`）
## 都会把 `_player_px` 从补间中途**一帧拽到格心** —— 最多一整格 96px。
##
## 本探针绕开 main 的流水线，直接驱动 Board，逐帧采样 `_player_px`，
## 断言单帧位移 < 25% 格（24px）。修好前这里会测出 60~90px。

const TILE := 96.0
const MAX_JUMP_RATIO := 0.25
## 单帧位移要判成「瞬移」，除了位移大，还要**这一帧足够短**。
## 引擎偶尔卡顿 100~140ms，恢复帧一次用完整段 delta 推进 40~60px 是正常补间。
## 24ms ≈ 1440Hz 上限，正常 60fps 帧是 16.7ms，留出抖动余量。
const MAX_JUMP_DT := 0.024

var board: Node = null
var main: Node = null
var fails: int = 0
var _px: Vector2 = Vector2.ZERO
var _max_jump: float = 0.0
var _max_t: float = 0.0
var _t0: float = 0.0
var _last_t: float = 0.0
var _prev_dt: float = 0.0          # 上一帧的 dt，用来抓「卡顿的后遗症帧」
var _hitch_max: float = 0.0        # 卡顿帧（dt 超阈值）里的最大位移，只打印不判定
var _sampling: bool = false
var _traj: Array = []      # 逐帧 [t, 位移]，只在失败时用来打印那段曲线


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _now() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0


## 逐帧采样 `_player_px`。
##
## ⚠️ 必须是**单一驱动源**：旧版同时用 `call_deferred` 和 `await process_frame`
## 两条路续命，结果**每帧跑两次**。补间一帧只推进一次，所以两次回调里第一次
## 看到的是推进前的位置、第二次看到的是推进后的位置，两者 wall clock 只差 1ms
## ⇒ 读出 `dt=1ms 位移 35px` 的矛盾数据，被判成「一帧瞬移」的假 FAIL。
## 那几次间歇性失败（41.9/40.3/35.3px）全是这个，不是真的瞬移。
func _sample() -> void:
	while _sampling:
		await process_frame
		if not _sampling or board == null or not is_instance_valid(board):
			break
		var now_v: Vector2 = board._player_px
		var now := _now()
		if _px != Vector2.ZERO:
			var d := (now_v - _px).length()
			var dt := now - _last_t
			_traj.append([now - _t0, d])
			# ⚠️ 必须看 dt：引擎偶尔卡顿 100~140ms，恢复帧把整段 delta 一次用完，
			# **一帧推进 40~60px 是正常补间**，不是瞬移。真瞬移的特征是
			# 「位移很大」且「这一帧很短」（硬吸附是一帧内直接赋值，与耗时无关）。
			# 这条教训来自 verify_move_real.gd，那边早就加了这个门。
			#
			# ⚠️ 还要看**上一帧**的 dt。实测到一次 53.9ms 的卡顿之后，下一帧
			# wall clock 只隔 1.8ms，却一口气位移 29.8px —— 补间把上一帧积压的
			# delta 在下一帧补掉了。只看本帧 dt 会让这种「卡顿后遗症帧」被当成
			# 瞬移（连跑 5 次红 2~3 次，值都落在 24~30px）。
			# 真瞬移是**一帧内直接赋值**，前后帧都正常，所以双条件不会漏抓。
			if dt <= MAX_JUMP_DT and _prev_dt <= MAX_JUMP_DT and d > _max_jump:
				_max_jump = d
				_max_t = now - _t0
			elif d > _hitch_max:
				# 卡顿帧（含卡顿后遗症帧）单独记一笔，失败时能分清是补间还是瞬移
				_hitch_max = d
			_prev_dt = dt
		_px = now_v
		_last_t = now
	_sampling = false


## 只在失败时打印：跳变前后各 4 帧的逐帧位移，用来判断是哪段曲线在拉。
func _dump_traj() -> void:
	var worst := -1
	for i in range(_traj.size()):
		if float(_traj[i][1]) >= _max_jump - 0.01:
			worst = i
			break
	if worst < 0:
		return
	var lo: int = maxi(0, worst - 4)
	var hi: int = mini(_traj.size() - 1, worst + 4)
	var parts: PackedStringArray = PackedStringArray()
	for i in range(lo, hi + 1):
		parts.append("%.3fs:%.1f" % [float(_traj[i][0]), float(_traj[i][1])])
	print("      逐帧位移 " + " ".join(parts))


func _start_sample() -> void:
	_max_jump = 0.0
	_max_t = 0.0
	_hitch_max = 0.0
	_prev_dt = 0.0
	_t0 = _now()
	_last_t = _t0
	_px = board._player_px
	_traj.clear()
	_sampling = true
	_sample()


func _stop_sample() -> float:
	_sampling = false
	return _max_jump


func _check(label: String, jump: float) -> void:
	var ratio := jump / TILE
	var ok := ratio <= MAX_JUMP_RATIO
	var hitch := ""
	if _hitch_max > 0.0:
		hitch = "  卡顿帧最大=%.1fpx(不计判定)" % _hitch_max
	print("  %-24s 单帧最大跳变=%6.1fpx (%5.1f%% 格)  %s%s" % [
		label, jump, ratio * 100.0, "OK" if ok else "FAIL  <-- 一帧瞬移", hitch])
	if not ok:
		fails += 1


## 站到 A 格，然后播一段 A -> B 的走路补间，中途（at 秒）执行 action。
func _case(label: String, a: Vector2i, b: Vector2i, at: float, action: Callable) -> void:
	# ⚠️ 必须等"归位"彻底结束再开始下一步，否则走路补间的起点不是 A 而是中途，
	# 量出来的位移会假性变小（曾因此让 91% 进度冒充 27%，测试失去意义）。
	#
	# ⚠️⚠️ 但「等 0.15 秒」并**不等够**：`set_player_cell(a, false)` 走的是
	# `_settle_to_cell()`，从上一格挪回来有 96px，span 会算到 **0.22 秒**。
	# 0.15 秒时补间才跑到 68%，此时手动把 `_player_px` 赋成格心，**下一帧就被
	# 还活着的补间覆盖回 68% 的位置**（离 A 还有 30px）。
	# 于是「打断时进度」从 ~31% 起步，`at=0.06` 读出 53%、`at=0.12` 读出 81%，
	# 15%~70% 的用例自检必然报警 —— 这条曾长期被误读成「补间有问题」。
	# 正确做法：等足够久（> span 上限）后**先杀掉补间**再手动摆位。
	board.set_player_cell(a, false)
	await _wait(0.45)
	board._kill_move_tween()
	board._player_px = board._cell_to_px(a)      # 测试专用：确保真的站在 A
	board.queue_redraw()
	await process_frame
	var start_off: float = (board._player_px - board._cell_to_px(a)).length()
	if start_off > 0.5:
		print("  %-24s 用例失效：起点没落在 A 格心（偏 %.1fpx）" % [label, start_off])
		fails += 1
	_start_sample()
	board.set_player_cell(b, true)
	await _wait(at)
	var before: Vector2 = board._player_px
	action.call()
	var after: Vector2 = board._player_px
	var call_jump := (after - before).length()
	await _wait(0.45)
	var max_jump := _stop_sample()
	var progress: float = (before - board._cell_to_px(a)).length() / TILE
	print("[%s] action@%.2fs 瞬间跳变=%.1fpx 全程单帧最大=%.1fpx@%.3fs (打断时进度 %.0f%%)" % [
		label, at, call_jump, max_jump, _max_t, progress * 100.0])
	# ⚠️ 防"测试自己失效"：打断必须真的发生在补间中途，否则这条用例什么都没测。
	if progress < 0.15 or progress > 0.70:
		print("  %-24s 用例失效：打断时进度 %.0f%% 不在 15%%..70%% 之间" % [
			label, progress * 100.0])
		fails += 1
	_check(label, max_jump)
	if max_jump / TILE > MAX_JUMP_RATIO:
		_dump_traj()


func _run() -> void:
	await _wait(1.6)
	board = main.get_node("Board")
	main._api.set_monster_ai_enabled(false)
	# ⚠️ 必须停掉 main 的 _process：它每秒跑一次 _play_monster_turn() → _sync_state()，
	# 发现"API 里的玩家没动、棋盘却动了"就把棋盘强行 @ 回 API 坐标（96px 位移）。
	# 本探针只驱动 Board、不动 API，留着它会把测试变成在量 _sync_state 的兜底对齐。
	main.set_process(false)
	print("SMOOTH tile=%.1f MOVE_DUR=%.2f STEP_ANIM_WAIT=%.2f 阈值=%.0f%% 格" % [
		TILE, board.MOVE_DUR, main.STEP_ANIM_WAIT, MAX_JUMP_RATIO * 100.0])

	var A := Vector2i(9, 1)
	var B := Vector2i(8, 1)

	# 基线：普通一步，什么都不插
	board.set_player_cell(A, false)
	await process_frame
	_start_sample()
	board.set_player_cell(B, true)
	await _wait(0.6)
	_check("基线（无打断）", _stop_sample())

	# 补间中途（约 0.06s / 27% 进度）插入硬吸附
	await _case("turn_facing@0.06", A, B, 0.06, func() -> void:
		board.turn_facing(Vector2i(0, 1)))
	await _case("play_bump@0.06", A, B, 0.06, func() -> void:
		board.play_bump())
	await _case("play_attack@0.06", A, B, 0.06, func() -> void:
		board.play_attack(Vector2i(-1, 0)))
	await _case("hit_recoil@0.06", A, B, 0.06, func() -> void:
		board.hit_recoil(Vector2i(-1, 0)))
	# 更晚的打断：进度约 55%
	await _case("turn_facing@0.12", A, B, 0.12, func() -> void:
		board.turn_facing(Vector2i(0, 1)))

	print("SMOOTH_RESULT=", "PASS" if fails == 0 else "FAIL", "  fails=", fails)
	quit()
