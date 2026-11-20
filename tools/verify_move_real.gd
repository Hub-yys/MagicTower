extends SceneTree
## "飞过来"的**整机**回归：走真实输入通路（main._on_dir_pressed -> _do_move ->
## _play_move / _play_combat / _play_monster_turn -> _sync_state），逐帧采样
## `board._player_px`，断言**没有任何一帧把人物瞬移超过半格**。
##
## 与 `verify_move_smooth.gd` 的分工：
##   - verify_move_smooth 是 board_view 的单元测试，逐个硬吸附函数单挑；
##   - 本文件是整机测试，专门抓"单元都没问题、串起来却瞬移"的那一类，
##     最典型的就是 `_sync_state()` 的兜底对齐和怪物回合的 `turn_facing()`。
##
## 排查史（写在这里，免得后人重走）：
##   1. 一开始以为是 `_sync_state()` 的 `set_player_cell(want_cell, false)`；
##   2. 后来以为是 `STEP_ANIM_WAIT(0.02)` 与 `MOVE_DUR(0.22)` 不一致；
##   3. 真正原因是 `_busy` 只等 0.02s 就放开，而位移补间还要再跑 0.20s ——
##      这 0.20s 窗口里任何一次硬吸附都会把人物一帧拽回格心（实测 71.9px = 75% 格）。
##
## 本探针自己踩过的三个坑（都是**假失败**，不是产品问题）：
##   A. 循环体每帧跑两次 —— `await process_frame` 之后又 `call_deferred` 自己，
##      而 deferred 落在同一帧的 idle 阶段。两次采样只隔 0.1~5ms，位移却已推进
##      一整帧，于是读出 `dt=2ms jump=32px` 这种自相矛盾的数。
##      修法：**内部 while 循环**，`await process_frame` 是唯一调度来源。
##   B. `dt` 太小 —— 即便一帧一次，紧邻两帧仍可能是 2ms（时钟粒度 + 帧时间抖动）。
##      所以判据里带 `dt <= JUMP_FAIL_DT` 约束。
##   C. 用速度判定不稳 —— 这台机器帧时间在 2~40ms 之间剧烈抖动，
##      "40ms 走 6px + 2ms 走 21px" 合起来是正常的 638px/s，单帧除就是 9348px/s。
##      修法：判据回到**单帧位移**（> 半格才算），速度只用来打印。

const TILE := 96.0

## 判定阈值：**单帧位移超过半格（48px），且这一帧时长不超过 30ms**。
##
## 为什么是这两个数的组合：
##   - 正常走路 436px/s，30ms 的帧最多走 13px，离 48px 差 3.7 倍；
##   - 真 bug 是 96px（整格瞬移）或 71.9px（补间中途被拽回格心），都远大于 48px；
##   - 掉帧（实测最长 40ms）走 17px，且被 `dt <= 30ms` 排除，不会误报；
##   - 换层那种 1020px 的大跳由 `FLOOR_JUMP_WINDOW` 豁免。
const JUMP_FAIL_PX := TILE * 0.5
const JUMP_FAIL_DT := 0.030

## `dt` 下限：小于这个值的采样不参与统计（时钟粒度导致的重复读数）。
## headless 下 `process_frame` 稳定 6.7~7.1ms，所以 6ms 不会误删正常帧。
const MIN_DT := 0.006

## 「硬吸附」的**第二个必要条件**：屏幕位置离目标格的滞后量在**一帧内塌陷**。
##
## 为什么单看「单帧位移大」不够：引擎偶尔卡顿 100~140ms（加载/GC），
## 恢复的那一帧补间会用掉整段时间的 delta，一帧推进 50~60px（0.22 秒补间的 60%）。
## 那是**正常补间**，`_player_cell` 与 `_player_px` 同步前进，滞后量几乎不变。
## 而真瞬移（`_player_px = _cell_to_px(_player_cell)` 之类）是**目标格早就到了、
## 只有绘制坐标被硬拽过去**，所以滞后量会在一帧内从 0.3~0.7 格直接塌到 0。
const SNAP_LAG_DROP := 0.30

## 换层会让 `refresh_all()` 直接把玩家放到新层坐标上 —— 那不是 bug。
## 但**不能无脑豁免**：层号在 `try_move` 时就变了，而 `refresh_all()` 在 0.22 秒后
## 才动 `_player_px`，两者不在同一帧。所以按"层号变化多久之内"来豁免，
## 并把豁免掉的跳变数量打印出来 —— 否则豁免会悄悄吞掉真正的瞬移。
const FLOOR_JUMP_WINDOW := 0.8

var main: Node = null
var board: Node = null
var fails: int = 0

var _px: Vector2 = Vector2.ZERO
var _px_t: float = 0.0
var _last_floor: int = -1
var _floor_t: float = -999.0
var _sampling: bool = false
var _max_jump: float = 0.0
var _max_at: float = 0.0
var _max_dt: float = 0.0
var _peak_speed: float = 0.0
var _t0: float = 0.0
var _over_count: int = 0
var _exempt_count: int = 0
var _n_samples: int = 0
var _prev_lag: float = 0.0
var _jumps: Array = []      # 仅记录超阈值的帧：[t, jump, dt, speed, floor]

## 采样链的代际号：`_start()` / `_stop()` 都会 +1，
## 旧链发现代际号对不上就退出（防止 `_start()` 之后两条链共用 `_px`/`_px_t`）。
var _gen: int = 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _now() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0


## 逐帧采样循环。
##
## ⚠️ 必须是**内部 while**，不能在函数末尾再 `call_deferred` 一次自己 ——
## 那样会每帧执行两次（见文件头坑 A）。
func _sample(gen: int) -> void:
	while gen == _gen and _sampling:
		if board == null or not is_instance_valid(board):
			_sampling = false
			return

		var now_t := _now()
		var now: Vector2 = board._player_px
		var fl := int(main._api.get_floor())
		if fl != _last_floor:
			_floor_t = now_t

		var jump := (now - _px).length()
		var dt := now_t - _px_t
		var lag: float = board.visual_lag_cells()
		var lag_drop: float = _prev_lag - lag
		if _px != Vector2.ZERO and jump > 0.0 and dt >= MIN_DT:
			_n_samples += 1
			var speed := jump / dt
			if (now_t - _floor_t) <= FLOOR_JUMP_WINDOW:
				_exempt_count += 1
			else:
				if speed > _peak_speed:
					_peak_speed = speed
				# 最大单帧**无条件记录**（不只记超阈值的），
				# 否则全绿时这一列永远打 0.0px，看不出余量还有多少。
				if jump > _max_jump:
					_max_jump = jump
					_max_at = now_t - _t0
					_max_dt = dt
				# 真瞬移 = 单帧位移 > 半格 **且** 滞后量同帧塌陷。
				if jump > JUMP_FAIL_PX and dt <= JUMP_FAIL_DT and lag_drop > SNAP_LAG_DROP:
					_over_count += 1
					_jumps.append([now_t - _t0, jump, dt, speed, fl])

		_px = now
		_px_t = now_t
		_prev_lag = lag
		_last_floor = fl
		await process_frame


func _start() -> void:
	_max_jump = 0.0
	_max_at = 0.0
	_max_dt = 0.0
	_peak_speed = 0.0
	_over_count = 0
	_exempt_count = 0
	_n_samples = 0
	_t0 = _now()
	_px = board._player_px
	_px_t = _t0
	_prev_lag = board.visual_lag_cells()
	_last_floor = int(main._api.get_floor())
	_floor_t = -999.0
	_jumps.clear()
	_sampling = true
	_gen += 1                       # 作废旧链
	_sample.call_deferred(_gen)


func _stop() -> void:
	_sampling = false
	_gen += 1                       # 让还在 await 的那条链彻底失效


## `expect` = "" 表示期望通过；传一段文字表示这是**自检场景**，
## 期望它抓到瞬移（抓到才算 PASS）。没有自检场景的话，
## 判据一旦写得太松，整个探针会永远绿而没人发现。
func _report(label: String, expect: String = "") -> void:
	var n := _n_samples
	_stop()
	var caught := _over_count > 0
	# ★★ 第四十七轮新增的**采样充分性**门槛。
	#
	# 老版本只判 `caught`：样本为 0 时 `_over_count` 必然是 0 ⇒ 打印 OK。
	# v27 地图上场景 1/3 一步都没走成，于是「全绿」，而它们其实**什么都没测**。
	# 一个在 0 帧上宣布通过的探针，和一个被删掉的探针等价 —— 甚至更糟，
	# 因为它还给了你信心。
	#
	# 所以：非自检场景至少要采到 10 帧，否则直接判 FAIL 并说明原因。
	# 自检场景本来就走一步就停，门槛放低到 3 帧。
	var min_samples := 3 if expect != "" else 10
	var sufficient := n >= min_samples
	var ok := false
	var tag := ""
	if not sufficient:
		tag = "FAIL（采样不足：%d 帧 < %d，本场景什么都没测到）" % [n, min_samples]
	elif expect != "":
		ok = caught
		tag = "OK（自检：抓到了）" if caught else "FAIL（自检：判据失灵，人为瞬移没抓到）"
	else:
		ok = not caught
		tag = "OK" if ok else "FAIL  <-- %d 帧瞬移" % _over_count
	print("  %-26s 帧数=%4d  峰值速度=%5.0fpx/s  最大单帧=%5.1fpx(%4.1f%% 格,%.0fms)  %s  [换层豁免 %d]" % [
		label, n, _peak_speed, _max_jump, _max_jump / TILE * 100.0,
		_max_dt * 1000.0, tag, _exempt_count])
	if not ok:
		fails += 1
		var shown := 0
		for j in _jumps:
			print("      t=%.3fs jump=%.1fpx dt=%.0fms speed=%.0fpx/s floor=%d" % [
				float(j[0]), float(j[1]), float(j[2]) * 1000.0,
				float(j[3]), int(j[4])])
			shown += 1
			if shown >= 8:
				break


## 走一步：走真实入口，等价于玩家按了一次方向键。
func _step(dir: Vector2i) -> void:
	main._on_dir_pressed(dir)


## ⚠️⚠️ 老版本 `_leave_stairs()` 是这么写的：`reset_to_floor(1)` 把玩家放到**楼梯格**，
## 然后往左走 3 步离开楼梯。它在旧地图上成立，因为楼梯在角落、旁边就是走廊。
##
## 第四十七轮 v27 地图上它**彻底失效**，而且失效方式是静默的：
##   F1 的 `<` 在 (9,1)，左边只有 (8,1) 一格空地，(7,1) 起就是巡逻怪。
##   于是「离开楼梯」变成「一头撞在怪身上」，玩家一步也没动。
##   后果不是报错，而是**采样帧数恒为 0** —— `_n_samples == 0` 时
##   `_over_count` 当然是 0，于是场景 1/3/4 全部打印 OK，
##   连**自检场景**（人为硬吸附）也是 0 帧，被判成「判据失灵」才暴露出来。
##
##   这就是最难发现的一类探针腐化：**它没有失败，它只是什么都没测。**
##
## 修法（地图无关）：不再依赖任何坐标和方向，而是
##   1. `reset()` 落在出生点（空地，(1,9)），不是楼梯；
##   2. 从当前位置四向探路，取「连续 `type==0 && walkable` 格子最多」的方向；
##   3. 连续格数不够就**明确报 FAIL**，绝不静默 0 帧。
## 记录下来的方向供四个场景共用，场景 3 用它的反向去撞墙。
var _run_dir: Vector2i = Vector2i.ZERO
var _run_len: int = 0

## 从 p 沿 dir 数连续「纯空地」格数（type==0 且 walkable）。
## 为什么限定 type==0：物品/钥匙/金币/门都会触发拾取或开门动画，
## 那些动画的 `_busy` 会打断连按节奏，把「移动采样」污染成「事件采样」。
func _open_run(p: Vector2i, dir: Vector2i) -> int:
	var n := 0
	var c := p
	for i in range(24):
		c += dir
		var ti: Dictionary = main._api.get_tile_info(c.x, c.y)
		if ti.is_empty():
			break
		if int(ti.get("type", -1)) != 0 or not bool(ti.get("walkable", false)):
			break
		n += 1
	return n


## 找「紧邻就是障碍」的方向：用来自造撞墙。四个方向里第一个 `_open_run == 0`
## 且目标格**不可通行**的方向；全都能走就退回 `-_run_dir`。
func _zero_open_dir(p: Vector2i) -> Vector2i:
	for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		var c: Vector2i = p + d
		var ti: Dictionary = main._api.get_tile_info(c.x, c.y)
		if ti.is_empty():
			return d
		if not bool(ti.get("walkable", false)):
			return d
	return -_run_dir


## 把玩家放到「有一条足够长的空地走廊」的位置，并把方向记在 `_run_dir/_run_len`。
## need 是本场景真正要走的步数（场景 1 是 5 步，自检只要 1 步）。
func _enter_open_area(need: int) -> void:
	main._api.reset()
	board.refresh_all()
	await _wait(0.40)
	main._api.set_monster_ai_enabled(false)
	var p: Vector2i = main._api.get_player_pos()

	# 扫**整张图**找最长的一段连续空地，而不是只看出生点四向。
	#
	# 这里改过一次，原因记下来：
	#   老版本只看出生点四向 —— 这在 v27/v28 的开阔图上成立（出生点旁边就是长廊），
	#   但初版地图的 F1 出生点 `(1,9)` 四向全是墙/楼梯/道具，
	#   `_open_run` 一路返回 0，四个场景全部打印
	#   「地图上没有 N 格连续空地，本场景无法执行」。
	#   而「出生点旁边有没有空地」根本不是这条探针要验的东西 ——
	#   它验的是「移动补间会不会瞬移」。
	# ⇒ 改成全图找，找到就走过去（走真实入口，保证表现层同步）。
	var best_from := Vector2i(-1, -1)
	var best_dir := Vector2i.ZERO
	var best_len := 0
	for y0 in range(1, 10):
		for x0 in range(1, 10):
			var cell := Vector2i(x0, y0)
			var ti0: Dictionary = main._api.get_tile_info(x0, y0)
			if int(ti0.get("type", -1)) != 0 or not bool(ti0.get("walkable", false)):
				continue
			for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var n := _open_run(cell, d)
				if n <= best_len:
					continue
				if cell != p and _bfs_path(p, cell).is_empty():
					continue
				best_len = n
				best_dir = d
				best_from = cell

	_run_dir = best_dir
	_run_len = best_len
	print("   探路：出生点 %s，最长连续空地在 %s 方向 %s 共 %d 格（本场景需要 %d）" % [
		str(p), str(best_from), str(best_dir), best_len, need])
	if best_len < need:
		print("     FAIL 全图没有 %d 格连续空地，本场景无法执行（不是产品问题，是地图变了要改场景）" % need)
		fails += 1
		return

	# 走过去。用 `_step()`（= `main._on_dir_pressed`，真实入口）而不是 `api.try_move`，
	# 这样表现层与 C++ 侧始终同步 —— 直接调 API 时 `board.player_cell()` 不会更新，
	# 两个坐标系分叉会让后面的位移统计算出负数（verify_features 里实测 -3 格）。
	if best_from.x >= 0 and best_from != main._api.get_player_pos():
		var path := _bfs_path(main._api.get_player_pos(), best_from)
		for c in path:
			_step(c - main._api.get_player_pos())
			await _wait(0.26)
		await _wait(0.30)


## 标准 BFS，返回不含起点的格子序列。楼梯/出口不作中转格。
func _bfs_path(from: Vector2i, to: Vector2i) -> Array:
	if from == to: return []
	var prev := {from: from}
	var q: Array = [from]
	var guard := 0
	while not q.is_empty() and guard < 2000:
		guard += 1
		var c: Vector2i = q.pop_front()
		for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n: Vector2i = c + d
			if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11: continue
			if prev.has(n): continue
			if n != to:
				var ti: Dictionary = main._api.get_tile_info(n.x, n.y)
				if not bool(ti.get("walkable", false)): continue
				var tt := int(ti.get("type", -1))
				if tt == 2 or tt == 3 or tt == 20: continue
			prev[n] = c
			if n == to:
				var out: Array = []
				var w: Vector2i = n
				while w != from:
					out.push_front(w)
					w = prev[w]
				return out
			q.push_back(n)
	return []


func _run() -> void:
	await _wait(1.8)
	board = main.get_node("Board")
	print("REALMOVE tile=%.1f MOVE_DUR=%.2f STEP_ANIM_WAIT=%.2f 正常走路=%.0fpx/s 判据=单帧>%.0fpx 且 dt<=%.0fms" % [
		TILE, board.MOVE_DUR, main.STEP_ANIM_WAIT,
		float(maxi(1, board.tile_size)) / maxf(0.01, board.MOVE_DUR),
		JUMP_FAIL_PX, JUMP_FAIL_DT * 1000.0])

	# ---- 场景 1：一条足够长的空地走廊，沿它连按若干次（真实输入，含缓冲）----
	# 需要几步由地图决定（`_run_len`），不再写死 5 —— 写死就等于把探针绑在旧地图上。
	await _enter_open_area(2)
	_start()
	for i in range(mini(5, _run_len)):
		_step(_run_dir)
		await _wait(0.13)
	await _wait(0.55)
	_report("连按 %d 次方向（无 AI）" % mini(5, _run_len))

	# ---- 场景 2：怪物 AI 开着来回走（turn_facing 最频繁的来源）----
	await _enter_open_area(2)
	main._api.set_monster_ai_enabled(true)
	_start()
	for i in range(24):
		_step(_run_dir if i % 2 == 0 else -_run_dir)
		await _wait(0.24)
	await _wait(0.60)
	main._api.set_monster_ai_enabled(false)
	_report("怪物 AI 开启来回走")

	# ---- 场景 3：边走边撞墙（play_bump + _play_blocked 里的 turn_facing）----
	#
	# ⚠️ 老版本是「连按 6 次往左撞墙」——**一步都没走成，采样 0 帧**，
	# 于是这条场景在旧判据下永远打印 OK，实际上什么都没测。
	# 撞墙本身不产生位移，所以不可能有「单帧位移」样本。
	# 真正的风险场景是：**补间还在跑的时候撞墙**，`turn_facing()` 如果直接
	# 把 `_player_px` 钉回格心，就会在移动中途瞬移。
	# 所以这一场必须「走一步、撞一下」交替，让撞墙发生在补间进行中。
	await _enter_open_area(2)
	var bump_dir := _zero_open_dir(main._api.get_player_pos())
	print("   撞墙方向 %s（该方向紧邻就是障碍）" % str(bump_dir))
	_start()
	for i in range(6):
		_step(_run_dir)
		await _wait(0.09)              # 让补间跑到约 40%，此时撞墙最危险
		_step(bump_dir)
		await _wait(0.16)
	await _wait(0.45)
	_report("边走边撞墙 6 次")

	# ---- 场景 4（自检）：人为制造一次硬吸附，判据**必须**抓到 ----
	# 完全复刻修复前的 `turn_facing()`：杀掉补间，把绘制坐标直接钉回格心。
	# 若这个场景也 OK，说明判据已经松到抓不住任何东西了，整份探针不可信。
	#
	# ⚠️ 这里踩过两个坑，都记下来：
	#   坑 1：老版本用固定 `await _wait(0.09)` 赌「补间跑到 40%」。这个赌注会输 ——
	#         实测同一份代码两次跑，一次抓到 55.4px、一次只抓到 3.4px。
	#   坑 2：「等 lag 达标」的条件**不能写成 `lag >= 0.35`** —— 补间**还没启动**时
	#         lag 就已经是 1.0（绘制坐标还停在上一格），那个条件第一帧就成立，
	#         于是在补间起步之前就把补间杀了，整段零位移 —— 这才是「0 帧」的真因。
	#         lag 是从 1.0 单调**下降**到 0.0 的，要等它降到中段（<= 0.62）。
	#
	# ⚠️ 坑 3（为什么这一段要**重试**）：
	#   判据里有一条 `dt <= JUMP_FAIL_DT(30ms)` 的反误报门槛 —— 引擎卡顿后补间
	#   在恢复帧里一次推进 50~60px，那是正常补间而不是瞬移。headless 下帧时长在
	#   6~40ms 之间抖动，**同一个瞬移落在 40ms 的帧上就会被这条门槛正确地放过**。
	#   自检要求的不是「收紧判据」，而是「给它一次落在干净帧上的机会」。
	#   所以重试最多 6 次，只要有一次被抓到就 PASS；6 次全不中才算判据失灵。
	#   坑 3（为什么要「一轮里反复吸附」）：
	#   判据里有一条 `dt <= JUMP_FAIL_DT(30ms)` 的**反误报**门槛 —— 引擎卡顿之后，
	#   补间会在恢复的那一帧里一次推进 50~60px，那是正常补间，不是瞬移。
	#   headless 下帧时长在 6~40ms 之间抖，所以**同一个瞬移落在 40ms 的帧上
	#   就会被这条门槛正确地放过**。这不是判据太松，是采样点的运气。
	#   自检要的不是「收紧判据」，而是「给它若干次落在干净帧上的机会」：
	#   一轮里连做 8 次「等补间走到中段 → 硬吸附 → 看下一帧」，
	#   只要有一次被记成瞬移就 PASS；3 轮共 24 次全不中，才判判据失灵。
	var snap_caught := false
	for attempt in range(3):
		await _enter_open_area(1)
		_start()
		var caught_here := false
		var ready_rounds := 0
		for round_i in range(8):
			# 来回走：出生点往北只有 3 格空地，单方向连走 8 次会撞墙，
			# 撞墙时没有位移补间、滞后恒为 1.0，那个 round 就白费了。
			_step(_run_dir if round_i % 2 == 0 else -_run_dir)
			var got_lag := 1.0
			var ready := false
			for i in range(60):
				await process_frame
				got_lag = board.visual_lag_cells()
				if got_lag <= 0.62:
					ready = true
					break
			if not ready:
				continue
			ready_rounds += 1
			board._kill_move_tween()
			board._player_px = board._cell_to_px(board._player_cell)   # ← 老版本的硬吸附
			await process_frame
			await process_frame
			if _over_count > 0:
				caught_here = true
				break
		if caught_here:
			snap_caught = true
			break
		print("   自检第 %d 轮：%d 次有效硬吸附都没被抓到（最大单帧 %.1fpx / %.0fms，滞后 %.2f 格）" % [
			attempt + 1, ready_rounds, _max_jump, _max_dt * 1000.0,
			board.visual_lag_cells()])
		_stop()
	if snap_caught:
		await _wait(0.10)
		_report("自检：人为硬吸附", "snap")
	else:
		_stop()
		print("  %-26s 帧数=   -  峰值速度=    -px/s  最大单帧=  -px(  -%%)  FAIL（自检：3 轮 24 次硬吸附都没抓到，判据已失灵）" % "自检：人为硬吸附")
		fails += 1

	print("REALMOVE_RESULT=", "PASS" if fails == 0 else "FAIL", "  fails=", fails)
	quit()
