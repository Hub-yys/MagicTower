extends SceneTree

## 验证需求 2/3/4（用 Input.action_press 模拟真实按住）
## 跑法： Godot --path . --script res://_lead_features.gd

var main: Node = null
var board: Node = null
var api = null
var fails: Array = []


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()
func _run() -> void:
	await _wait(1.2)
	board = main.get_node("Board")
	api = main._api

	# 本测试验证的是「长按连走 / 鼠标左右键 / 攻击动画」这些**操作语义**。
	# 必须关掉怪物 AI（巡逻）：否则怪物在测试过程中会移动，
	# 点到"怪物原来的位置"时它已经走了，造成假失败。
	api.set_monster_ai_enabled(false)

	# ================= 需求 2：长按连续移动 =================
	api.reset()
	board.refresh_all()
	await _wait(0.3)
	var p0: Vector2i = board.player_cell()

	# 扫**整张图**找最长的一段连续空地来做长按测试，而不是只看出生点四向。
	#
	# 判据变了两次，都记在这里：
	# ① 最早写死 `mt_up` + `steps >= 3` —— 那是 v27 蛇管地图的巧合（F1 顶廊又长又直）。
	# ② 改成「出生点四向里挑最长」—— 仍然假设出生点旁边就有空地。
	#    初版地图的 F1 出生点 `(1,9)` 右边就是一瓶红药水 `p`（type=10），
	#    左右都是墙 ⇒ 连续长度 0，整条用例直接判红。
	#    而「出生点旁边有没有 3 格空地」根本不是这条用例要验的东西 ——
	#    它要验的是「按住不放会连续走」。
	# ⇒ 现在从全图里找，找不到再断言失败（那时候才是真的没法测）。
	var hold_from := Vector2i(-1, -1)
	var hold_dir := Vector2i.ZERO
	var hold_len := 0
	for y0 in range(1, 10):
		for x0 in range(1, 10):
			var ti0: Dictionary = api.get_tile_info(x0, y0)
			if int(ti0.get("type", -1)) != 0 or not bool(ti0.get("walkable", false)):
				continue
			for d0 in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
				var n := 0
				var c0 := Vector2i(x0, y0)
				while n < 24:
					var nxt: Vector2i = c0 + d0
					if nxt.x < 0 or nxt.y < 0 or nxt.x >= 11 or nxt.y >= 11:
						break
					var tin: Dictionary = api.get_tile_info(nxt.x, nxt.y)
					if int(tin.get("type", -1)) != 0 or not bool(tin.get("walkable", false)):
						break
					c0 = nxt
					n += 1
				if n <= hold_len:
					continue
				# 起点必须真的走得到，否则按住也走不过去。
				if _bfs_cells(p0, Vector2i(x0, y0)).is_empty() and Vector2i(x0, y0) != p0:
					continue
				hold_len = n
				hold_dir = d0
				hold_from = Vector2i(x0, y0)
	var act := "mt_up"
	if hold_dir == Vector2i(1, 0):
		act = "mt_right"
	elif hold_dir == Vector2i(0, 1):
		act = "mt_down"
	elif hold_dir == Vector2i(-1, 0):
		act = "mt_left"
	print("[长按] 起点 %s 方向 %s，连续空地 %d 格（需要 >= 3）" % [str(hold_from), str(hold_dir), hold_len])
	_assert(hold_len >= 3, "全图存在 >= 3 格的连续空地（实际最长 %d 格 @%s）" % [hold_len, str(hold_from)])

	# 先真的走到那段空地的起点，再开始按。长按验的是「按住会连走」，
	# 不是「出生点旁边就有直路」—— 后者是地图属性，不该由这条用例兜底。
	if hold_from.x >= 0 and hold_from != p0:
		_walk_api_to(hold_from)
		# ⚠️ `_walk_api_to` 直接调 `api.try_move`，**不经过 main 的演出层**，
		# 所以 `board.player_cell()`（表现层坐标）不会更新 —— 它与 C++ 侧
		# 的 `api.get_player_pos()` 会分叉。这里必须把表现层同步过来，
		# 否则后面按住的起点是旧位置，`steps` 会算出负数（实测 -3 格）。
		board.refresh_all()
		await _wait(0.45)
	p0 = api.get_player_pos()

	Input.action_press(act)              # 模拟按住方向键不放
	await _wait(1.4)
	var p1: Vector2i = api.get_player_pos()
	Input.action_release(act)
	await _wait(0.4)

	var steps := (p1.x - p0.x) * hold_dir.x + (p1.y - p0.y) * hold_dir.y
	print("[长按] ", p0, " -> ", p1, " 沿 %s 移动 %d 格" % [str(hold_dir), steps])
	_assert(steps >= 3, "需求2 长按方向键连续移动 (%d 格)" % steps)

	var p2: Vector2i = api.get_player_pos()
	await _wait(0.6)
	_assert(api.get_player_pos() == p2, "需求2b 松开后立即停止")

	# ================= 需求 3：右键点击可以走到指定位置 =================
	# 语义已变更：右键不再是"查看怪物信息"，而是**自动寻路走过去**
	# （用户第二十五条需求）。怪物信息改由左栏「怪物信息」面板常驻显示。
	api.reset()
	board.refresh_all()
	await _wait_busy_idle()

	# 目标格**不写死坐标**。
	# 第四十七轮重做地图时，(1,1)/(5,5) 这类硬编码坐标全部失效，而挂掉的
	# 原因跟「右键寻路」这个被验的功能毫无关系 —— 测试变成了地图的囚徒。
	# 改成：扫全图空地，用**游戏自己的 BFS** 筛出真的走得到的，取最远的那个。
	# 这里只是用 BFS 挑目标，断言仍然靠「玩家真的走到了目的地」，
	# 不存在「用被测代码证明被测代码正确」的循环。
	var dest := Vector2i(-1, -1)
	var best_len := 0
	var reachable := 0
	var start_cell0: Vector2i = board.player_cell()
	for y in range(11):
		for x in range(11):
			var cand := Vector2i(x, y)
			if cand == start_cell0:
				continue
			var ti0: Dictionary = api.get_tile_info(x, y)
			if int(ti0.get("type", -1)) != 0 or not bool(ti0.get("walkable", false)):
				continue
			var path0: Array = main._bfs_path(start_cell0, cand)
			if path0.is_empty():
				continue
			# 右键寻路有步数上限（main.gd 的 AUTO_MAX_STEPS），超过会被截断，
			# 那就走不到终点 —— 挑目标时必须尊重这个上限，否则测的是截断而不是寻路。
			if path0.size() > int(main.AUTO_MAX_STEPS):
				continue
			reachable += 1
			if path0.size() > best_len:
				best_len = path0.size()
				dest = cand
	_assert(dest.x >= 0, "找到远处可走达的空地 @%s（可达空地 %d 个，最远 %d 步）"
		% [dest, reachable, best_len])

	var start_cell: Vector2i = board.player_cell()
	_click(MOUSE_BUTTON_RIGHT, _cell_screen_center(dest))

	var tw := 0.0
	while tw < 14.0 and board.player_cell() != dest:
		await _wait(0.1)
		tw += 0.1
	_assert(board.player_cell() == dest,
		"需求3 右键点击后自动走到目标 %s（起点 %s，实际 %s）" %
		[dest, start_cell, board.player_cell()])
	_assert(tw > 0.2, "需求3b 是逐格走过去而不是瞬移（耗时 %.1fs）" % tw)
	print("   [diag] 右键段结束：楼层=%d 玩家=%s" % [int(api.get_floor()), api.get_player_pos()])

	var before_wall: Vector2i = board.player_cell()
	_click(MOUSE_BUTTON_RIGHT, _cell_screen_center(Vector2i(0, 0)))
	await _wait(0.6)
	_assert(board.player_cell() == before_wall, "需求3c 点到墙不会移动")
	print("   [diag] 点墙后：楼层=%d 玩家=%s" % [int(api.get_floor()), api.get_player_pos()])

	# ================= 需求 3+4：左键攻击 + 动画 =================
	# 找一只「玩家站得住、且打得过」的怪物。
	# ⚠️ 怪物会**巡逻移动**（MONSTER_TICK 0.85s）。所以这里找到的 mon 只是
	# 「候选」，走过去之后必须**重新定位**它 —— 第四十七轮改地图后，
	# 走到怪旁边的步数变了、巡逻相位跟着变，硬用旧坐标会点到空地。
	var mon := Vector2i(-1, -1)
	var stand := Vector2i(-1, -1)
	for y in range(11):
		for x in range(11):
			if api.get_monster_info(x, y).is_empty():
				continue
			var m0 := Vector2i(x, y)
			if not bool(api.get_monster_info(x, y).get("can_defeat", false)):
				continue
			var s0 := _neighbour_standable(m0)
			if s0.x >= 0:
				mon = m0
				stand = s0
				break
		if mon.x >= 0:
			break
	_assert(mon.x >= 0, "找到打得过的怪物 @%s" % mon)
	_assert(stand.x >= 0, "找到怪物旁落点 @%s" % stand)

	await _walk_api_to(stand)
	board.set_player_cell(api.get_player_pos(), false)
	await _wait_busy_idle()

	# —— 诊断：这一步如果玩家没站到 stand，后面点怪必然打空 ——
	print("   [diag] 楼层=%d 目标落点=%s 实际玩家=%s board=%s ai=%s" % [
		int(api.get_floor()), stand, api.get_player_pos(), board.player_cell(),
		api.is_monster_ai_enabled()])
	var mons: Array = []
	for yy in range(11):
		for xx in range(11):
			if not api.get_monster_info(xx, yy).is_empty():
				mons.append(Vector2i(xx, yy))
	print("   [diag] 本层怪物 = ", mons)
	print("   [diag] 落点格信息 = ", api.get_tile_info(stand.x, stand.y))

	# 走过去之后重新定位：取当前与玩家相邻的那只怪（巡逻可能已把它挪了一格）。
	var found_adj := _adjacent_monster(api.get_player_pos())
	if found_adj.x >= 0:
		mon = found_adj
	else:
		# 巡逻走开了 —— 等它回来（最多 3 秒），等不到就顺延到下一格重找。
		var waited := 0.0
		while waited < 3.0 and found_adj.x < 0:
			await _wait(0.2)
			waited += 0.2
			found_adj = _adjacent_monster(api.get_player_pos())
		_assert(found_adj.x >= 0, "等待巡逻怪回到玩家身边（等了 %.1fs）" % waited)
		if found_adj.x < 0:
			print("FEATURES_RESULT=FAIL")
			for f in fails:
				print("  FAILED: ", f)
			quit()
			return
		mon = found_adj

	var hp_before := int(api.get_stats().hp)
	var cell_before: Vector2i = board.player_cell()
	var tscr := _cell_screen_center(mon)

	# 诊断（第一百七十二改）：实时战斗下耗时 = 刀数/速度，需要知道目标血量
	var mi: Dictionary = api.get_monster_info(mon.x, mon.y)
	var pst: Dictionary = api.get_stats()
	print("   [diag] 目标=%s hp=%d speed=%s | 玩家 atk=%d def=%d speed=%s 命中=%.0f%%" % [
		mi.get("name"), int(mi.get("hp", 0)), str(mi.get("speed")),
		int(pst.atk), int(pst.def), str(pst.get("speed")),
		float(mi.get("hit_chance_to_hit", 1.0)) * 100.0])

	# ★ 第一百七十七改：左右键语义对调 —— 攻击入口改成**右键点怪**（寻路过去自动打）。
	_click(MOUSE_BUTTON_RIGHT, tscr)
	# 攻击已改成「原地拧腰甩尾」——**纯旋转，无位移**（位移会让角色穿进怪物格）。
	# 所以这里量身体扭转角的最大值，而不是绘制坐标的偏移。
	var max_twist := 0.0
	var max_off := 0.0
	for i in range(30):
		await _wait(0.012)
		max_twist = maxf(max_twist, absf(board._body_twist))
		var off: Vector2 = board._player_px - Vector2(cell_before) * float(board.tile_size)
		max_off = maxf(max_off, off.length())
	print("   攻击动画最大扭转 = %.1f 度, 位移 = %.1f px" % [max_twist, max_off])
	_assert(max_twist > 10.0, "需求4 攻击有拧腰甩尾动画 (最大扭转 %.1f 度)" % max_twist)
	# 注：不能断言"攻击期间玩家坐标完全不动"——打死怪物之后玩家要**走进那一格**，
	# 这是正常的收尾位移（下面需求3d 正是在验证它）。这里只记录数值供排查。
	print("   攻击期间位移 = %.1f px（含最后走进怪物格）" % max_off)

	# 等战斗真正结束，而不是等一个拍脑袋的秒数。
	# v28 的怪物血更厚（水母 50 → 100），连砍刀数变多，
	# 原来写死 1.4s 会在「还没砍完」时就去断言 → 假失败。
	#
	# ★ 第一百七十二改：战斗改成实时后，耗时 = 刀数 / 速度，
	#   且命中率有随机性（miss 会多砍几刀）。6 秒对 1.6 次/秒已经够，
	#   但为了不被随机波动打成假失败，放宽到 15 秒。
	var waited := 0.0
	while main._busy and waited < 15.0:
		await _wait(0.05)
		waited += 0.05
	await _wait(0.35)
	print("   战斗收尾耗时 %.2fs（busy=%s）" % [waited, str(main._busy)])
	var hp_after := int(api.get_stats().hp)
	var t_after := int(api.get_tile_info(mon.x, mon.y).get("type", -1))
	print("   攻击结果 hp ", hp_before, "->", hp_after, " 怪物格=", t_after, " 玩家=", board.player_cell())
	_assert(board.player_cell() == mon, "需求3d 右键攻击后玩家进入怪物格")
	_assert(t_after == 0, "需求3e 怪物被击杀清空")
	_assert(hp_after < hp_before, "需求3f 战斗扣血生效")

	print("FEATURES_RESULT=", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  FAILED: ", f)
	quit()


## 找出 cell 四邻里第一个能站人的格子（空地、非怪物、可走）。没有返回 (-1,-1)。
func _neighbour_standable(cell: Vector2i) -> Vector2i:
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var c: Vector2i = cell + d
		if c.x < 0 or c.y < 0 or c.x >= 11 or c.y >= 11:
			continue
		var ti: Dictionary = api.get_tile_info(c.x, c.y)
		if int(ti.get("type", -1)) != 0:
			continue          # 只认纯空地：门/钥匙/道具格踩上去会触发别的逻辑
		if bool(ti.get("walkable", false)) and api.get_monster_info(c.x, c.y).is_empty():
			return c
	return Vector2i(-1, -1)


## 玩家四邻里有没有怪。返回第一只的坐标，没有返回 (-1,-1)。
func _adjacent_monster(p: Vector2i) -> Vector2i:
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var c: Vector2i = p + d
		if c.x < 0 or c.y < 0 or c.x >= 11 or c.y >= 11:
			continue
		if not api.get_monster_info(c.x, c.y).is_empty():
			return c
	return Vector2i(-1, -1)


func _click(btn: MouseButton, pos: Vector2) -> void:
	# push_input 的坐标是「窗口坐标」，而棋盘位置是「viewport 坐标」。
	# 窗口模式下两者一致（stretch 变换为 1:1），但 headless 下根窗口只有
	# 64×64、viewport 是 2400×1350，中间隔着一层 0.0267 的缩放，
	# 直接传 viewport 坐标会让点击全部落到界面外。这里统一换算一次。
	var win_pos: Vector2 = root.get_final_transform() * pos
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = btn
		e.pressed = pressed
		e.position = win_pos
		e.global_position = win_pos
		root.push_input(e)


func _wait_busy_idle() -> void:
	var g := 0
	while main._busy and g < 50:
		g += 1
		await _wait(0.08)
	await _wait(0.15)


func _cell_screen_center(cell: Vector2i) -> Vector2:
	# 棋盘节点现在带一个 view_scale 缩放（格子逻辑尺寸固定 96，
	# 屏幕尺寸由整体缩放决定），所以本地坐标必须乘上缩放才是屏幕坐标。
	return board.global_position + board.cell_center_px(cell) * board.view_scale


## 用真实的 try_move 逐格走到 target。必须 BFS 而不是"先横后竖"——
## 地图加过墙凹/商店之后直线路径经常被墙挡住。
func _walk_api_to(target: Vector2i) -> void:
	var guard := 0
	while api.get_player_pos() != target and guard < 300:
		guard += 1
		var cur: Vector2i = api.get_player_pos()
		var path := _bfs_cells(cur, target)
		if path.is_empty(): break
		var nxt: Vector2i = path[0]
		var dir: Vector2i = nxt - cur
		var r: Dictionary = api.try_move(dir.x, dir.y)
		if String(r.get("type", "")) in ["blocked", "door_locked", "none", "combat_lose"]: break
		if api.get_player_pos() == cur: break


## 只走 walkable 格的四向 BFS，返回不含起点的格子序列。
##
## ⚠️ 楼梯（2 上楼 / 3 下楼）和出口（20）虽然 `walkable == true`，但踩上去会
## **换层**。作为途经格必须排除，否则一条看似正常的路径会在半路把玩家送走，
## 后面的断言全在原层的坐标上，就会以「玩家没站到落点」的形式假失败
## （第四十七轮改地图后真的踩到了：从 (8,1) 去 (3,6) 的最短路经过 (9,1) 的 `<`）。
func _bfs_cells(from: Vector2i, to: Vector2i) -> Array:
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
				var ti_n: Dictionary = api.get_tile_info(n.x, n.y)
				if not bool(ti_n.get("walkable", false)): continue
				var tt_n := int(ti_n.get("type", -1))
				if tt_n == 2 or tt_n == 3 or tt_n == 20: continue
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


func _assert(cond: bool, desc: String) -> void:
	if cond: print("PASS  ", desc)
	else:
		print("FAIL  ", desc)
		fails.append(desc)
