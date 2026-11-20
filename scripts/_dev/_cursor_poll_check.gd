extends SceneTree

## 端到端检查：**真实鼠标位置**驱动 `_poll_hover_cursor()`，验证整条链路。
##
## headless 下 `get_global_mouse_position()` 永远是 (0,0)，所以只能在窗口模式跑：
##   Godot --path . --script res://scripts/_dev/_cursor_poll_check.gd --resolution 1280x720
##
## === 本脚本存在的理由 ===
## tools/verify_cursor.gd 直接喂格子给 `_apply_hover_cell()`，绕过了
## 「取鼠标位置 -> 换算成格子」那一步。而这一步恰恰最容易出错
## （坐标系、view_scale、拉伸变换）。本脚本补的就是这一段。
##
## === 两个坑（都是实测出来的，别再踩） ===
## 1. **鼠标挪不动**：脚本驱动的窗口没有真实焦点，`Input.warp_mouse()` 是 no-op
##    （`DisplayServer.mouse_get_position()` 前后完全不变），
##    `Input.parse_input_event()` 塞进去的合成移动事件**也不会**刷新
##    `Viewport.get_mouse_position()`（它只认最后一次真实 OS 事件）。
##    → 反过来做：**把棋盘挪到鼠标底下**。反解 `board.position` 让目标格中心
##      正好落在当前真实鼠标位置。除了"鼠标在哪"是借位，其余每一环都是真的。
## 2. **鼠标会漂**：窗口从 2400×1350 缩到 1280×720 后，同一屏幕位置映射到的
##    画布坐标还在连续变化；如果机器上有真人动鼠标也会漂。
##    → 所以**每条断言之前都重新对准**（`_aim()` 内含复核循环），
##      绝不在开头读一次 `mp` 后面一直用。
##
## 状态机门禁（_busy / 面板打开 / 结束界面）不在这里测 ——
## 那些和鼠标无关，headless 的 verify_cursor.gd 已经覆盖（E1–E4）。


func _initialize() -> void:
	_run()


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _ok(cond: bool, label: String, detail: String = "") -> void:
	print("  ", "ok   " if cond else "FAIL ", label, ("  " + detail) if detail != "" else "")


## 把 `cell` 摆到真实鼠标底下并复核（最多 12 次）。返回是否对准成功。
func _aim(main: Node, board: Node2D, cell: Vector2i) -> bool:
	for i in range(12):
		var mp: Vector2 = main.get_global_mouse_position()
		board.position = mp - board.cell_center_px(cell) * board.view_scale
		await process_frame
		if board.global_to_cell(main.get_global_mouse_position()) == cell:
			return true
	return false


func _run() -> void:
	await process_frame
	if DisplayServer.get_name() == "headless":
		print("POLL_SKIP=headless")
		quit()
		return

	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.0)                     # 等窗口 / content_scale 稳定

	var board: Node2D = main.get_node("Board")
	main._api.set_monster_ai_enabled(false)
	main._running = true
	main._busy = false

	var home: Vector2 = board.position   # 记下正常布局，末尾还原
	var fails := 0

	# ---- 0. 坐标系一致性（最容易翻车的地方） ----
	var mp0: Vector2 = main.get_global_mouse_position()
	var vp_mp: Vector2 = root.get_mouse_position()
	if not mp0.is_equal_approx(vp_mp):
		fails += 1
	_ok(mp0.is_equal_approx(vp_mp), "get_global_mouse_position() 与根视口同空间",
		"g=%s vp=%s" % [mp0, vp_mp])

	# 找一个四邻有可站格的怪物
	var pair: Array = [Vector2i(-1, -1), Vector2i(-1, -1)]
	for y in range(11):
		for x in range(11):
			if main._api.get_monster_info(x, y).is_empty():
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var stand: Vector2i = Vector2i(x, y) + d
				var t: Dictionary = main._api.get_tile_info(stand.x, stand.y)
				if t.get("type", -1) == 0 and bool(t.get("walkable", false)):
					pair = [Vector2i(x, y), stand]
					break
			if pair[0].x >= 0:
				break
		if pair[0].x >= 0:
			break

	if pair[0].x < 0:
		print("POLL_FAIL 没找到合适的怪物")
		quit()
		return

	var mon_cell: Vector2i = pair[0]
	var stand_cell: Vector2i = pair[1]
	board.set_player_cell(stand_cell, false)
	board._player_px = board._cell_to_px(stand_cell)
	await _wait(0.15)
	print("POLL 怪物=", mon_cell, " 站位=", stand_cell,
		" view_scale=", board.view_scale, " 鼠标=", mp0)

	# ---- 1. 相邻怪摆到鼠标底下 -> hover_cell 由真实鼠标推出 + 交叉双剑 ----
	var aimed := await _aim(main, board, mon_cell)
	await _wait(0.12)
	if main.hover_cell() != mon_cell:
		fails += 1
	_ok(main.hover_cell() == mon_cell, "hover_cell() 由真实鼠标位置推出",
		"aimed=%s hover=%s want=%s" % [aimed, main.hover_cell(), mon_cell])
	if not main.is_attack_cursor_active():
		fails += 1
	_ok(main.is_attack_cursor_active(), "真实鼠标指向相邻怪 -> 交叉双剑")

	# ---- 2. 挪到**非相邻**怪 -> 不该变剑（只认四邻，不判能不能打赢） ----
	var far_mon := Vector2i(-1, -1)
	for y in range(11):
		for x in range(11):
			if main._api.get_monster_info(x, y).is_empty():
				continue
			var dd: Vector2i = Vector2i(x, y) - stand_cell
			if absi(dd.x) + absi(dd.y) >= 2:
				far_mon = Vector2i(x, y)
				break
		if far_mon.x >= 0:
			break
	if far_mon.x >= 0:
		await _aim(main, board, far_mon)
		await _wait(0.12)
		if main.is_attack_cursor_active():
			fails += 1
		_ok(not main.is_attack_cursor_active(), "指向非相邻怪 -> 不变剑", str(far_mon))
	else:
		print("  skip 指向非相邻怪（本层没有可选的远怪）")

	# ---- 3. 挪到普通地面格 -> 不变剑 ----
	var floor_cell := Vector2i(-1, -1)
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var c: Vector2i = stand_cell + Vector2i(dx, dy)
			if c.x < 0 or c.y < 0 or c.x > 10 or c.y > 10:
				continue
			var t: Dictionary = main._api.get_tile_info(c.x, c.y)
			if t.get("type", -1) == 0 and main._api.get_monster_info(c.x, c.y).is_empty():
				floor_cell = c
				break
		if floor_cell.x >= 0:
			break
	if floor_cell.x >= 0:
		await _aim(main, board, floor_cell)
		await _wait(0.12)
		if main.is_attack_cursor_active():
			fails += 1
		_ok(not main.is_attack_cursor_active(), "指向普通地面 -> 不变剑", str(floor_cell))

	board.position = home
	print("POLL_DONE=window  fails=", fails)
	print("CURSOR_POLL=", "PASS" if fails == 0 else "FAIL")
	quit()
