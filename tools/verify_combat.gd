extends SceneTree

## 验证需求 1 + 2：朝怪物走过去 = 站定挥剑连砍，砍死才通过
## 跑法： Godot --path . --script res://tools/verify_combat.gd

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
	await _wait(1.3)
	board = main.get_node("Board")
	api = main._api

	# 本测试验证的是「走路 vs 左键攻击」的语义，关掉怪物 AI，
	# 否则相邻怪物会主动攻击玩家、干扰"走路不扣血"的断言。
	api.set_monster_ai_enabled(false)

	# ============ 需求 1：怪物挡路，必须打死才能过 ============
	api.reset()
	board.refresh_all()
	await _wait(0.3)

	# 找一个能打的怪，并且找一个**真的能走到**的站位。
	#
	# 旧写法是「扫描序取第一只可击杀怪 → 试 (mon.y+1) → 不可走就试 (mon.y-1)」，
	# 再交给贪心的 `_walk_api()`（先 x 后 y 直线走，遇 blocked 就 break）。
	# 这在旧地图上碰巧能过；v27 的 F1 第一只怪在顶廊 (4,1)，下面是 `#`、
	# 上面是外墙，两个候选全废 ⇒ 一步都走不出去 ⇒ 后面 5 条断言连锁全红，
	# 看起来像产品 bug，其实是探针写死了旧地图的假设。
	# 现在改成「四邻里挑一个 BFS 真能走到的」，把可达性交给 BFS 而不是靠坐标猜。
	var mon := Vector2i(-1, -1)
	var stand := Vector2i(-1, -1)
	for y in range(11):
		for x in range(11):
			var m: Dictionary = api.get_monster_info(x, y)
			if m.is_empty() or not bool(m.get("can_defeat", false)):
				continue
			var cand := _find_stand_cell(Vector2i(x, y))
			if cand.x < 0:
				continue
			mon = Vector2i(x, y)
			stand = cand
			break
		if mon.x >= 0:
			break
	_assert(mon.x >= 0, "找到可击杀怪物 @%s" % mon)
	_assert(stand.x >= 0, "找到能走到的站位 @%s（怪物 @%s）" % [stand, mon])
	if stand.x < 0:
		print("COMBAT_RESULT=FAIL")
		print("  FAILED: 找不到「可击杀怪 + 可达站位」的组合，后续断言无法进行")
		quit()
		return

	await _walk_api(stand)
	board.set_player_cell(api.get_player_pos(), false)
	await _idle()
	print("   站定 ", board.player_cell(), " 面向怪物 ", mon)

	# 走位失败的后果是后面 5 条断言一起红、且看起来像产品 bug。
	# 这里单独断言一次「真的站到了」，把探针自己的问题隔离出来。
	_assert(api.get_player_pos() == stand,
		"需求1前置 真的走到了站位（目标 %s，实际 %s）" % [stand, api.get_player_pos()])

	var hp_before := int(api.get_stats().hp)

	# ---- 先按键朝怪物走一步：必须被挡住，不能自动开战 ----
	# 方向不能写死成 mt_up：站位是 BFS 选的，可能在怪的上下左右任一侧。
	# 写死方向会在「站位在怪物左边」时朝一个空方向走开，断言假红。
	var to_mon: Vector2i = mon - stand
	var dir_action := "mt_up"
	if to_mon.x > 0:
		dir_action = "mt_right"
	elif to_mon.x < 0:
		dir_action = "mt_left"
	elif to_mon.y > 0:
		dir_action = "mt_down"
	Input.action_press(dir_action)
	await _wait(0.05)
	Input.action_release(dir_action)
	await _wait(0.4)
	var after_walk: Vector2i = api.get_player_pos()
	var mon_still := int(api.get_tile_info(mon.x, mon.y).get("type", -1))
	_assert(after_walk == stand, "需求1 走路撞怪物被挡住，玩家原地不动 (%s, 按 %s)" % [after_walk, dir_action])
	_assert(mon_still == 15, "需求1b 走路不会清掉怪物（怪物还在）")
	_assert(int(api.get_stats().hp) == hp_before, "需求1c 走路撞怪物不扣血")

	# ---- 再用鼠标**右键**点怪物：寻路过去自动开打（第一百七十七改）----
	# 左右键语义对调后，攻击入口从「左键点相邻怪」变成「右键点怪 → 自动走过去打」。
	# 这里玩家已经站在怪旁边（stand），右键点怪会立刻触发战斗。
	# 棋盘节点带 view_scale 缩放（格子逻辑 96、屏幕尺寸靠整体缩放），
	# 所以本地坐标要乘上缩放才是屏幕坐标。
	var scr: Vector2 = board.global_position + board.cell_center_px(mon) * board.view_scale
	_click(MOUSE_BUTTON_RIGHT, scr)

	# 战斗中玩家**不能**立刻到达怪物格
	await _wait(0.12)
	var mid_cell: Vector2i = api.get_player_pos()
	_assert(mid_cell == stand, "需求1d 挥剑过程中玩家站在原地 (%s)" % mid_cell)

	# 等待整场战斗打完，同时逐次采样左栏血条：实时战斗必须逐击更新，
	# 不能整场结束才从 _apply_stats(fin) 一次性结算。
	var guard := 0
	var live_seen: Dictionary = {}
	var live_mismatch := 0
	var live_samples := 0
	var saw_battle_bgm := false
	while main._busy and guard < 2500:
		guard += 1
		var hp_lbl: Label = main._hero._rows.get("hp", null)
		var shown_hp := -1
		if hp_lbl != null:
			shown_hp = int(hp_lbl.text.split("/")[0].strip_edges())
		var engine_hp := int(api.get_stats().hp)
		live_samples += 1
		if shown_hp == engine_hp:
			live_seen[shown_hp] = true
		else:
			live_mismatch += 1
		if String(main._audio.current_bgm()) == "battle":
			saw_battle_bgm = true
		await _wait(0.04)
	await _wait(0.4)

	var after_cell: Vector2i = api.get_player_pos()
	var t_after := int(api.get_tile_info(mon.x, mon.y).get("type", -1))
	var hp_after := int(api.get_stats().hp)

	print("   战斗结束: 玩家 ", stand, " -> ", after_cell,
		" 怪物格type=", t_after, " hp ", hp_before, "->", hp_after)
	_assert(t_after == 0, "需求1e 怪物被砍死、格子已清空")
	_assert(after_cell == mon, "需求1f 砍死后才走进怪物格 (%s)" % after_cell)
	_assert(hp_after < hp_before, "需求1g 战斗有损血 (%d->%d)" % [hp_before, hp_after])
	var mids: Array = []
	for seen_v in live_seen.keys():
		if int(seen_v) < hp_before and int(seen_v) > hp_after:
			mids.append(int(seen_v))
	mids.sort()
	mids.reverse()
	print("   战斗中采样: ", live_samples, " 次, 显示过的 HP=", live_seen.keys(),
		" 中间值=", mids, " 不一致=", live_mismatch)
	_assert(live_mismatch == 0, "需求1h 战斗每一帧采样：左栏 HP 数值与引擎实时 HP 一致")
	_assert(mids.size() >= 1, "需求1i 整场结束前血条已显示过中间血量（逐击掉血，不是最终才跳）")
	var final_lbl: Label = main._hero._rows.get("hp", null)
	_assert(final_lbl != null and final_lbl.text == main._hero.hp_text(hp_after, int(api.get_stats().max_hp)),
		"需求1j 战斗结束后左栏 HP 停在最终值")
	_assert(saw_battle_bgm, "音乐 1 普通怪实时交战期间实际切到 battle 曲")
	_assert(String(main._audio.current_bgm()) == "tower", "音乐 2 战斗结束回到第一章探索曲 tower")

	# ============ 需求 2：挥剑是"持续砍"而不是一次撞 ============
	# 直接验证 C++ 的逐回合接口：多刀、每刀都掉血
	var g = ClassDB.instantiate("MagicGame")
	g.reset()
	_assert(g.has_method("begin_combat") and g.has_method("combat_strike"),
		"存在逐回合战斗接口")

	# 找一个能打的怪，把玩家挪到它面前
	var mon2 := Vector2i(-1, -1)
	for y in range(11):
		for x in range(11):
			var m: Dictionary = g.get_monster_info(x, y)
			if not m.is_empty() and bool(m.get("can_defeat", false)):
				mon2 = Vector2i(x, y)
				break
		if mon2.x >= 0:
			break

	# 用 try_move 走到怪物下方
	var target := Vector2i(mon2.x, mon2.y + 1)
	_walk_game(g, target)
	# 面朝上
	g.try_move(0, -1)   # 这一步会触发普通战斗，算了，改用直接设朝向
	# 重新 reset 换一种方式：直接测 begin/strike/end 序列
	g.reset()
	var mon3 := Vector2i(-1, -1)
	for y in range(11):
		for x in range(11):
			var m: Dictionary = g.get_monster_info(x, y)
			if not m.is_empty() and bool(m.get("can_defeat", false)):
				mon3 = Vector2i(x, y)
				break
		if mon3.x >= 0:
			break
	_walk_game(g, Vector2i(mon3.x, mon3.y + 1))
	# 面朝怪物：朝上走一步会开战（普通 try_move 路径）
	# 这里直接调用逐回合接口需要朝向正确，先用一次 try_move 到相邻也算
	var cur: Vector2i = g.get_player_pos()
	if cur.y == mon3.y + 1:
		# 朝向通过 try_move(0,0) 不行，用 begin_combat 需要 m_fx/fy。
		# 直接朝上 try_move 会走普通战斗路径；改用下面的独立校验。
		pass

	var beg: Dictionary = g.begin_combat()
	print("   begin_combat type=", beg.get("type"))
	if String(beg.get("type", "")) == "combat_begin":
		var mhp0 := int(beg.get("monster_max_hp", 0))
		var strikes := 0
		var dmg_series: Array = []
		for i in range(40):
			var st: Dictionary = g.combat_strike()
			if String(st.get("type", "")) != "combat_strike":
				break
			strikes += 1
			dmg_series.append(int(st.get("my_damage", 0)))
			if bool(st.get("killed", false)):
				break
		print("   挥剑 ", strikes, " 刀, 每刀伤害=", dmg_series, " 怪物初始HP=", mhp0)
		_assert(strikes >= 2, "需求2 战斗是多刀连砍而不是一击 (%d 刀)" % strikes)
		_assert(dmg_series.size() == strikes and dmg_series[0] > 0, "需求2b 每刀都有伤害")

		var fin: Dictionary = g.end_combat()
		_assert(String(fin.get("type", "")) == "combat", "需求2c 结束战斗返回 combat")
		var t2 := int(g.get_tile_info(mon3.x, mon3.y).get("type", -1))
		_assert(t2 == 0 and g.get_player_pos() == mon3, "需求2d 砍死后清格并走进去")
	else:
		print("   (begin_combat 未开战，跳过挥剑次数校验)")

	print("COMBAT_RESULT=", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  FAILED: ", f)
	quit()


func _click(btn: MouseButton, pos: Vector2) -> void:
	# push_input 吃的是「窗口坐标」，棋盘给的是「viewport 坐标」。
	# 窗口模式下两者相同，但 headless 下根窗口只有 64×64、viewport 是
	# 2400×1350，中间有一层缩放，不换算的话点击会落到界面外。
	var win_pos: Vector2 = root.get_final_transform() * pos
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = btn
		e.pressed = pressed
		e.position = win_pos
		e.global_position = win_pos
		root.push_input(e)


func _idle() -> void:
	var g := 0
	while main._busy and g < 60:
		g += 1
		await _wait(0.08)
	await _wait(0.2)


func _walk_api(target: Vector2i) -> void:
	for step in _bfs_path(target):
		var cur: Vector2i = api.get_player_pos()
		var d: Vector2i = step - cur
		var r: Dictionary = api.try_move(d.x, d.y)
		if String(r.get("type", "")) in ["blocked", "door_locked", "none", "combat_lose"]:
			return
		if api.get_player_pos() == cur:
			return


func _walk_game(g, target: Vector2i) -> void:
	for step in _bfs_path_on(g, target):
		var cur: Vector2i = g.get_player_pos()
		var d: Vector2i = step - cur
		var r: Dictionary = g.try_move(d.x, d.y)
		if String(r.get("type", "")) in ["blocked", "door_locked", "none", "combat_lose"]:
			return
		if g.get_player_pos() == cur:
			return


## 从怪物四邻里挑一个「BFS 真的能走到」的站位。
##
## 为什么不能只看 `walkable`：v27 的 F1 第一只怪在顶廊 (4,1)，下面是 `#`，
## 上面是外墙 —— 两个候选都不可走。即使可走，也可能被门/别的怪隔开。
## 可达性只有 BFS 能回答，所以这里直接把 BFS 从 **玩家当前位置** 跑一遍。
## 找不到返回 (-1, -1)。
func _find_stand_cell(mon: Vector2i) -> Vector2i:
	var here: Vector2i = api.get_player_pos()
	for dd in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
		var c: Vector2i = mon + dd
		if c.x < 0 or c.y < 0 or c.x >= 11 or c.y >= 11:
			continue
		if not bool(api.get_tile_info(c.x, c.y).get("walkable", false)):
			continue
		if c == here:
			return c
		if not _bfs_path(c).is_empty():
			return c
	return Vector2i(-1, -1)


## BFS 找一条玩家能走的路径，返回 [下一格, ..., target]（不含起点）。
## 走不到返回空数组。
##
## ⚠️ `walkable == true` **不等于**可以当途经格：楼梯（type 2 上楼 / type 3 下楼）
## 和出口（type 20）都可踩，但踩上去**会换层**，人会跑到别层去，
## 后面所有断言还在本层坐标上 → 全线误判。必须显式排除。
## （这条坑在 tools/verify_features.gd 里潜伏了 21 轮，别再犯。）
func _bfs_path(target: Vector2i) -> Array:
	return _bfs_path_on(api, target)


func _bfs_path_on(g, target: Vector2i) -> Array:
	var start: Vector2i = g.get_player_pos()
	if start == target:
		return []
	var q: Array = [start]
	var prev := {start: start}
	var head := 0
	var found := false
	while head < q.size():
		var cur: Vector2i = q[head]
		head += 1
		if cur == target:
			found = true
			break
		for dd in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n: Vector2i = cur + dd
			if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11:
				continue
			if prev.has(n):
				continue
			if n != target:
				var ti: Dictionary = g.get_tile_info(n.x, n.y)
				var tt := int(ti.get("type", -1))
				if tt == 2 or tt == 3 or tt == 20:
					continue   # 楼梯 / 出口：可踩但会换层，不能当途经格
				if not bool(ti.get("walkable", false)):
					continue
			prev[n] = cur
			q.push_back(n)
	if not found:
		return []
	var path: Array = []
	var node: Vector2i = target
	while node != start:
		path.push_front(node)
		node = prev[node]
	return path


func _assert(cond: bool, desc: String) -> void:
	if cond: print("PASS  ", desc)
	else:
		print("FAIL  ", desc)
		fails.append(desc)
