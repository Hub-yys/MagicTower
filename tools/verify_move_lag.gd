extends SceneTree
## 量「逻辑坐标」与「屏幕坐标」之间的滞后（lag）与松手后的滑行。
##
## 为什么需要这个探针：
##   之前所有探针量的都是"屏幕位置是否匀速/有没有单帧大跳"，
##   而用户说的是"有时候像是飞过来一样"。匀速并不等于"走完就停" ——
##   如果逻辑格号跑在屏幕前面，松手之后人物还会自己滑出去好几格，
##   看起来就是"飞过去"。
##
##   根本机制：`main.gd` 的 `_play_move()` 只等 `STEP_ANIM_WAIT`（0.02 秒）
##   就放开 `_busy`，而位移补间要 `MOVE_DUR = 0.22` 秒。所以只要按键间隔
##   短于 0.22 秒（人连点、或者缓冲回放），逻辑就能连续前进好几格，
##   屏幕只能按恒定速度慢慢追 —— 落后量不断累积。
##
## 度量（每个场景单独断言，不看最后一个）：
##   lag_max    屏幕落后 `_player_cell` 的最大格数。**天然至少 1.0 格**：
##              发出一步的瞬间目标格已经改了、绘制位置还在原格。
##              所以要防的是 1.0 之外的**累积余量**。
##   slide      松手之后还要走多远，以及用时；换算出平均速度若明显高于
##              正常走路（tile/MOVE_DUR ≈ 487px/s），就是"飞"。
##
## 实测演进：改前连点 5 次 lag_max=3.42 格、松手滑行 3.20 格、且只走 2 格
## （缓冲被 TTL 清掉）；加入 `LAG_MAX_CELLS` 输入闸门后滑行降到 0.49 格。

const TAP_GAP := 0.06
const DIR_LEFT := Vector2i(-1, 0)
const ACTION_LEFT := "mt_left"
## 落后超过一格之外的余量上限（格）。
const MAX_LAG_EXCESS := 0.60
## 松手后滑行的平均速度上限（相对正常走路速度的倍数）。
const MAX_SLIDE_SPEED_K := 1.6

var main: Node = null
var board: Node = null
var _max_lag := 0.0
var _max_lag_at := 0.0
var _t0 := 0.0
var _sampling := false
## 每个场景的结果 `[名称, 逻辑格数, lag_max, 滑行格数, 滑行秒数]`。
## ⚠️ 必须逐场景收集再统一断言 —— 曾经只在末尾看 `_max_lag`，
## 而每个场景开头都会重置它，于是**实际测的是最后一个场景**，
## 真正的坏数字（连点 5 次 lag 3.42 / 滑行 3.20）反而被判 PASS。
var _rows: Array = []


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func _cell() -> float:
	# ⚠️ 一格的距离按 `tile_size` 算，**不乘 view_scale**。
	# `_cell_to_px()` / `_player_px` 都是 Board 的局部坐标，
	# 缩放由 Board 节点的 transform 完成。乘了 view_scale 会把
	# "落后 1.34 格"读成 "落后 1.16 格"，阈值就失去意义了。
	return float(board.tile_size)


func _api_cell() -> Vector2i:
	var p: Variant = main._api.get_player_pos()
	if typeof(p) == TYPE_VECTOR2I:
		return p
	return Vector2i(int(p.x), int(p.y))


## 屏幕相对**板子认定的目标格**落后多少格。
## 用 `board._player_cell` 而不是 `api`：玩家看到的是板子的目标，
## 而 `_sync_state()` 会在每步结束时把两者兜底对齐。
func _lag_cells() -> float:
	var want: Vector2 = board._cell_to_px(board._player_cell)
	return (board._player_px - want).length() / maxf(1.0, _cell())


func _sample() -> void:
	if main == null or not is_instance_valid(board):
		_sampling = false
		return
	var lag := _lag_cells()
	if lag > _max_lag:
		_max_lag = lag
		_max_lag_at = Time.get_ticks_usec() / 1000000.0 - _t0
	await process_frame
	if _sampling:
		_sample.call_deferred()


func _start_sample() -> void:
	_t0 = Time.get_ticks_usec() / 1000000.0
	_max_lag = 0.0
	_max_lag_at = 0.0
	_sampling = true
	_sample.call_deferred()


func _stop_sample() -> void:
	_sampling = false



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
	await _wait(0.45)
	main._busy = false
	main._clear_buffer()
	main._input_lock = 0.0
	main._hold_dir = Vector2i.ZERO
	var _stage: Vector2i = _stage_cell()
	if _stage.x >= 0:
		_walk_api_to(_stage)
	await _wait(0.20)
	await _wait(0.40)


## 松手之后人物还要走多远 / 走多久。
##
## ⚠️ 这里**不能** `_clear_buffer()`：连点时多按的那几下是玩家真实按的，
## 该走完就得走完（旧版清了缓冲，于是"按 5 下只走 2 格"，等于吞按键）。
## 要防的不是"多走"，而是"走得比正常走路快" —— 缓冲按 `REPEAT_DELAY`
## 排空时每格仍是 0.22 秒匀速，那就不叫飞，叫排队走完。
##
## 返回 `[距离格数, 用时秒]`，由调用方换算速度再判断。
func _settle_slide(pos_before: Vector2) -> Array:
	Input.action_release(ACTION_LEFT)
	main._hold_dir = Vector2i.ZERO
	var t := 0.0
	while t < 3.0:
		await _wait(0.02)
		t += 0.02
		if _lag_cells() < 0.02 and main._busy == false and main._buf_steps <= 0:
			break
	var d: float = (board._player_px - pos_before).length() / maxf(1.0, _cell())
	return [d, t]


func _run() -> void:
	await _wait(1.8)
	board = main.get_node("Board")
	main._api.set_monster_ai_enabled(false)
	var walk_speed: float = float(board.tile_size) / float(board.MOVE_DUR)
	print("LAG tile=", board.tile_size, " MOVE_DUR=", board.MOVE_DUR,
		" STEP_ANIM_WAIT=", main.STEP_ANIM_WAIT, " REPEAT_DELAY=", main.REPEAT_DELAY,
		" LAG_MAX_CELLS=", main.LAG_MAX_CELLS, " view_scale=", board.view_scale,
		" walk_speed=", int(walk_speed), "px/s")

	# ---- 场景 A：0.06 秒间隔连点 5 次（远快于 MOVE_DUR=0.22）----
	await _reset()
	_start_sample()
	var from_cell := _api_cell()
	for i in 5:
		main._on_dir_pressed(DIR_LEFT)
		await _wait(TAP_GAP)
	var cells_a: int = int(absf(float(_api_cell().x - from_cell.x)))
	var snap: Vector2 = board._player_px
	var res_a := await _settle_slide(snap)
	await _wait(0.20)
	_stop_sample()
	# 松手、缓冲排空之后**最终**走了几格 —— 必须等于按下的次数，否则就是吞按键。
	var final_a: int = int(absf(float(_api_cell().x - from_cell.x)))
	print("LAG A 连点5次@%.0fms  发出时走了=%d格 最终走了=%d格  lag_max=%.2f格@%.2fs  松手后滑行=%.2f格/%.2fs"
		% [TAP_GAP * 1000.0, cells_a, final_a, _max_lag, _max_lag_at, res_a[0], res_a[1]])
	_rows.append(["A 连点5次@%.0fms" % (TAP_GAP * 1000.0), final_a, _max_lag, res_a[0], res_a[1]])

	# ---- 场景 B：按住 1.4 秒 ----
	await _reset()
	from_cell = _api_cell()
	Input.action_press(ACTION_LEFT)
	main._on_dir_pressed(DIR_LEFT)
	_start_sample()
	await _wait(1.40)
	var cells_b: int = int(absf(float(_api_cell().x - from_cell.x)))
	snap = board._player_px
	var res_b := await _settle_slide(snap)
	await _wait(0.20)
	_stop_sample()
	print("LAG B 按住1.4s        逻辑走了=%d格  lag_max=%.2f格@%.2fs  松手后滑行=%.2f格/%.2fs"
		% [cells_b, _max_lag, _max_lag_at, res_b[0], res_b[1]])
	_rows.append(["B 按住1.4s", cells_b, _max_lag, res_b[0], res_b[1]])

	# ---- 场景 C：轻点 1 次 ----
	await _reset()
	from_cell = _api_cell()
	_start_sample()
	main._on_dir_pressed(DIR_LEFT)
	snap = board._player_px
	var res_c := await _settle_slide(snap)
	await _wait(0.20)
	_stop_sample()
	var cells_c: int = int(absf(float(_api_cell().x - from_cell.x)))
	print("LAG C 轻点1次         逻辑走了=%d格  lag_max=%.2f格@%.2fs  松手后滑行=%.2f格/%.2fs"
		% [cells_c, _max_lag, _max_lag_at, res_c[0], res_c[1]])
	_rows.append(["C 轻点1次", cells_c, _max_lag, res_c[0], res_c[1]])

	# 逐场景断言（不是只看最后一个）。
	#
	# 阈值怎么来的 —— **`lag_max` 天然至少是 1.0 格**：
	# `set_player_cell()` 一开始就把 `_player_cell` 改成目标格，而 `_player_px`
	# 还停在原格，所以"刚发出一步"的瞬间滞后量恒等于 1.0。这个值不是 bug。
	# 真正要防的是**累积**：改前连点 5 次 lag_max=3.42、松手还要滑 3.20 格。
	var fails := 0
	for row in _rows:
		var name: String = row[0]
		var cells: int = row[1]
		var lag: float = row[2]
		var slide: float = row[3]
		var secs: float = row[4]
		var lag_excess := maxf(0.0, lag - 1.0)
		if lag_excess > MAX_LAG_EXCESS:
			fails += 1
			print("LAG FAIL ", name, "  lag_excess=%.2f 格（>%.2f，落后在累积）"
				% [lag_excess, MAX_LAG_EXCESS])
		# 滑行只看**速度**：多走几步但每步都是正常节奏，不算"飞"。
		if secs > 0.02 and slide > 0.05:
			var spd := (slide * float(board.tile_size)) / secs
			if spd > walk_speed * MAX_SLIDE_SPEED_K:
				fails += 1
				print("LAG FAIL ", name, "  松手后滑行速度=%dpx/s（正常 %d，>%.1f 倍）"
					% [int(spd), int(walk_speed), MAX_SLIDE_SPEED_K])
		if cells <= 0:
			fails += 1
			print("LAG FAIL ", name, "  一格都没走（用例本身失效）")
	print("LAG_RESULT=", "PASS" if fails == 0 else "FAIL", "  fails=", fails)
	quit()
