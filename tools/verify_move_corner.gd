extends SceneTree
## 拐弯不许斜着跨格（第六十四轮，用户 m07491：截图红字「走路为什么有时候会
## 从这一格直接走到箭头那一格？」）。
##
## 复现方式（不依赖任何按键时序，纯确定性）：
##   直接对 Board 连发两次 `set_player_cell()`，第二次只在 0.06 秒后 ——
##   这正好是「第一步的位移补间（MOVE_DUR=0.22）只跑到 27% 时来了第二步」
##   的真实情形（`main.gd` 的 STEP_ANIM_WAIT 只有 0.02 秒）。
##   第一次向右：(5,5) → (6,5)；第二次向上：(6,5) → (6,4)。
##
## 旧实现在第二次 set_player_cell 里把补间起点取成 `_player_px`（半路坐标），
## 终点取新格中心 —— 两点连线是**对角线**，直接切过拐角，屏幕上就是人物
## 从半格处斜着飞进斜对面那格。判据是「采样点离 L 形折线多远」（见断言 2）。
##
## 量斜线**不能**用「逐帧位移的 min(|dx|,|dy|)」：拐角那一帧的时间窗骑在拐点上，
## 前半段还在走横、后半段已经走竖，它必然同时含两个分量 —— 拿它当证据会把
## 正确实现判红（实测正确实现 0.010 格，与门限一线之隔）。改用几何距离后，
## 正确实现最大偏离 ≈ 半帧位移（0.03 格），斜线实现 ≈ 0.25 格，两者干净分开。

const A := Vector2i(5, 5)
const B := Vector2i(6, 5)      # 拐角格（第一步的目标）
const C := Vector2i(6, 4)      # 第二步的目标（与 B 正交相邻）

## 第一步发出去之后隔多久发第二步。0.06 秒 = MOVE_DUR 的 27%。
const TURN_GAP := 0.06
## 采样点到 L 形折线（A→B→C）的最大允许偏离（格）。
##
## 0.08 的来历：正确实现里最大的偏离出现在拐角那一帧 —— 该帧记录的是拐点
## **之后**的位置，最多领先半帧位移（60fps 下 436px/s × 8.3ms ≈ 3.6px ≈ 0.038 格），
## 再留一倍余量。斜线实现的偏离是 0.25 格（半格的一半），差 3 倍以上。
const DEVIATE_MAX_CELLS := 0.08
## 轨迹到拐角格中心的最大允许距离（格）。
const CORNER_MAX_CELLS := 0.15

var main: Node = null
var board: Node = null
var fails: int = 0
var checks: int = 0

var _samples: Array = []       # [[t, Vector2], ...]
var _px_prev: Vector2 = Vector2.ZERO
var _t0: float = 0.0
var _sampling := false


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _now() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0


func _cell() -> float:
	return maxf(1.0, float(board.tile_size))


func _ok(cond: bool, desc: String, detail: String = "") -> void:
	checks += 1
	if cond:
		print("  PASS  ", desc)
	else:
		fails += 1
		print("  FAIL  ", desc, "  ", detail)


## 逐帧采样 `_player_px`。单一驱动源（`await process_frame` 续命），
## 不要同时用 call_deferred —— 两条路续命会让同一帧被采样两次，
## 读出「dt=1ms 却位移 30px」的假数据（verify_move_smooth.gd 的教训）。
func _sample() -> void:
	while _sampling:
		await process_frame
		if not _sampling or board == null or not is_instance_valid(board):
			break
		_samples.append([_now() - _t0, board._player_px])


func _start_sample() -> void:
	_samples.clear()
	_t0 = _now()
	_sampling = true
	_sample()


func _stop_sample() -> void:
	_sampling = false


func _run() -> void:
	await _wait(1.4)
	board = main.get_node_or_null("Board")
	if board == null:
		print("CORNER_RESULT=FAIL  找不到 Board 节点")
		quit(1)
		return
	# 让 main 自己的轮询全部停手：怪物回合会 `_sync_state()` → `set_player_cell()`，
	# 那样就分不清「斜线」是拐弯造成的还是被兜底对齐拽的。
	main.set("_running", false)
	if main.get("_api") != null:
		main.get("_api").set_monster_ai_enabled(false)

	print("CORNER tile=", board.tile_size, " MOVE_DUR=", board.MOVE_DUR,
		" STEP_ANIM_WAIT=", main.STEP_ANIM_WAIT)

	# ---- 就位（animate=false 且距离 > 1.6 格 ⇒ 硬跳，不产生补间残留）
	board.set_player_cell(A, false)
	await _wait(0.08)
	var a_center: Vector2 = board._cell_to_px(A)
	var ok_ready: bool = (board._player_px - a_center).length() < 1.0
	_ok(ok_ready, "起点已就位（A 格中心）",
		"_player_px=%s 期望=%s" % [board._player_px, a_center])

	# ---- 向右走一格，0.06 秒后马上拐向上
	_start_sample()
	board.set_player_cell(B, true)
	await _wait(TURN_GAP)
	board.set_player_cell(C, true)
	# 等两段补间都跑完（一格 0.22 秒，两段最多 0.44 + 余量）
	await _wait(0.70)
	_stop_sample()

	# ---- 断言 1：没有单帧瞬移
	var cell := _cell()
	var jump_max := 0.0
	_px_prev = _samples[0][1] if not _samples.is_empty() else Vector2.ZERO
	for i in range(1, _samples.size()):
		var p: Vector2 = _samples[i][1]
		jump_max = maxf(jump_max, (p - _px_prev).length() / cell)
		_px_prev = p
	_ok(jump_max < 0.25, "没有单帧瞬移",
		"单帧最大位移 %.3f 格（门限 0.25）" % jump_max)

	# ---- 断言 2：每个采样点都贴着「先横后竖」的 L 形路径
	#
	# 为什么不直接用「逐帧位移的 min(|dx|,|dy|)」判斜线：**拐角那一帧**必然
	# 同时含 x 和 y 两个分量（这一帧的时间窗骑在拐点上，前半段还在走横、后半段
	# 已经开始走竖）。拿它当「斜线」证据会把正确实现判红 —— 实测正确实现
	# min 分量 0.010 格，与门限 0.01 一线之隔，纯属噪声级。
	#
	# 改成量**几何**：采样点到 L 形折线（A→B→C，全部轴向）的距离。
	#   · 正确实现：点都落在折线上，拐角帧最多偏「半帧位移」≈ 0.03 格；
	#   · 斜线实现：点落在 mid(A,B)→C 的对角线上，最大偏离 ≈ 0.25 格。
	# 0.08 格的门限把两者干净分开，且不受帧率/卡顿影响。
	var p_a: Vector2 = board._cell_to_px(A)
	var p_b: Vector2 = board._cell_to_px(B)
	var p_c: Vector2 = board._cell_to_px(C)
	var dev_max := 0.0
	var dev_at := 0.0
	for s in _samples:
		var q: Vector2 = s[1]
		var d1: float = _dist_to_segment(q, p_a, p_b)
		var d2: float = _dist_to_segment(q, p_b, p_c)
		var dev: float = minf(d1, d2) / cell
		if dev > dev_max:
			dev_max = dev
			dev_at = float(s[0])
	_ok(dev_max < DEVIATE_MAX_CELLS,
		"每一帧都贴着「先横后竖」的 L 形路径（没有斜切）",
		"最大偏离 %.3f 格 @ %.3fs（门限 %.2f）" % [dev_max, dev_at, DEVIATE_MAX_CELLS])

	# ---- 断言 2：轨迹必须经过拐角格 B 的中心
	var b_center: Vector2 = board._cell_to_px(B)
	var corner_min := 1e9
	var corner_at := 0.0
	for s in _samples:
		var dist: float = (s[1] - b_center).length() / cell
		if dist < corner_min:
			corner_min = dist
			corner_at = float(s[0])
	_ok(corner_min < CORNER_MAX_CELLS,
		"轨迹经过拐角格中心（真的拐了弯）",
		"到 B 中心最近 %.3f 格 @ %.3fs（门限 %.2f）" % [corner_min, corner_at, CORNER_MAX_CELLS])

	# ---- 断言 3：最终停在 C 格中心
	var c_center: Vector2 = board._cell_to_px(C)
	_ok((board._player_px - c_center).length() < 1.0,
		"最终停在 C 格中心",
		"_player_px=%s 期望=%s" % [board._player_px, c_center])

	# ---- 断言 4：位移总长度 ≈ |A→B| + |B→C|（而不是 A 半路到 C 的直线）
	var path_len := 0.0
	for i in range(1, _samples.size()):
		var d: Vector2 = _samples[i][1] - _samples[i - 1][1]
		path_len += d.length()
	var straight: float = (board._cell_to_px(C) - board._cell_to_px(A)).length()
	_ok(path_len > straight * 1.25,
		"走过的路程是折线（比 A→C 直线长 25% 以上）",
		"路径 %.1fpx / 直线 %.1fpx" % [path_len, straight])

	# ================================================================
	#  第二阶段：走**真实输入通路**（`_on_dir_pressed` → 输入缓冲回放）
	# ================================================================
	#
	# 第一阶段直接调 `set_player_cell()`，验证的是**补间层**。但玩家手里能触发的
	# 斜线，路径是「快速连按两个方向」：第一下走起来，第二下落在 `_busy` 期间的
	# 输入缓冲里，`_perform()` 收尾时 `_flush_buffer()` 再回放 —— 回放那一步
	# 的补间起点就是第一格走到半路的坐标。这条通路必须单独测：
	# 补间层对了不代表缓冲回放的时序也对了。
	#
	# ⚠️ 这里**不能**再把 `main._running` 关掉（第一阶段的起点就是它关的）：
	# `_perform()` 结尾的 `_flush_buffer()` 有一道 `if _running` 的门，
	# 关掉之后第二步永远不会回放 —— 探针就测不到了（实测 `_player_cell` 停在 B）。
	print("---- 第二阶段：真实输入（_on_dir_pressed 连按）")
	main.set("_running", true)
	# ⚠️ 先把 Board 拽回 **C++ 的真实坐标**再开始。
	# 第一阶段的 A/B/C 是直接 `set_player_cell()` 摆出来的假位置，C++ 那边
	# 玩家根本没动过。真实输入走 `_do_move()` → `try_move()`（读 C++ 坐标）
	# → `_play_move()` → `set_player_cell()`，两个世界错位的话第一步就是把
	# 人物从假位置一帧拽到真位置（实测 6.4 格偏离）—— 那测的不是斜线。
	main.call("_sync_state", {})
	await _wait(0.40)

	var a2: Vector2i = board.player_cell()
	var b2: Vector2i = a2 + Vector2i(1, 0)
	var c2: Vector2i = b2 + Vector2i(0, -1)
	print("     A=%s B=%s C=%s" % [a2, b2, c2])

	_start_sample()
	main.call("_on_dir_pressed", Vector2i(1, 0))
	main.call("_on_dir_pressed", Vector2i(0, -1))
	await _wait(1.20)
	_stop_sample()

	var pa: Vector2 = board._cell_to_px(a2)
	var pb: Vector2 = board._cell_to_px(b2)
	var pc: Vector2 = board._cell_to_px(c2)

	_ok((board._player_px - pc).length() < 1.0,
		"连按两下都生效（缓冲回放没丢步）",
		"_player_px=%s 期望=%s cell=%s" % [board._player_px, pc, board._player_cell])

	var dev2_max := 0.0
	var dev2_at := 0.0
	for s in _samples:
		var q: Vector2 = s[1]
		var dev: float = minf(_dist_to_segment(q, pa, pb),
			_dist_to_segment(q, pb, pc)) / cell
		if dev > dev2_max:
			dev2_max = dev
			dev2_at = float(s[0])
	_ok(dev2_max < DEVIATE_MAX_CELLS,
		"缓冲回放时也没斜切",
		"最大偏离 %.3f 格 @ %.3fs（门限 %.2f）" % [dev2_max, dev2_at, DEVIATE_MAX_CELLS])

	var corner2 := 1e9
	for s in _samples:
		corner2 = minf(corner2, (s[1] - pb).length() / cell)
	_ok(corner2 < CORNER_MAX_CELLS, "缓冲回放也经过拐角格中心",
		"到 B 中心最近 %.3f 格（门限 %.2f）" % [corner2, CORNER_MAX_CELLS])

	if fails == 0:
		print("CORNER_ASSERTIONS=", checks)
		print("CORNER_RESULT=PASS")
	else:
		print("CORNER_ASSERTIONS=", checks, "  fails=", fails)
		print("CORNER_RESULT=FAIL")
	quit(0)


## 点到线段的距离（像素）。线段退化成一个点时退化成点距。
func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return (p - a).length()
	var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return (p - (a + ab * t)).length()
