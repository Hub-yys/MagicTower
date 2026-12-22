extends SceneTree

## 验证修复：
##   A) 开战期间怪物 AI 冻结（不会巡逻走开 → 不会留幽灵）
##   B) 打不过时 m_in_combat 正确复位（不会永久卡在战斗状态）
##   C) 完整击杀后全场无幽灵
## 跑法： Godot --headless --path . --script res://tools/verify_ghost_fix.gd

var fails: Array = []


func _initialize() -> void:
	print("GHOSTFIX_BEGIN")

	# ================= A) 开战期间 AI 冻结 =================
	var g = ClassDB.instantiate("MagicGame")
	g.reset()
	g.set_monster_ai_enabled(true)
	var mon := _first_beatable(g)
	_place_beside(g, mon)
	var snap_before := _snapshot(g)
	var beg: Dictionary = g.begin_combat()
	_assert(String(beg.get("type", "")) == "combat_begin", "成功开战")

	# 战斗中推 AI —— 不应有任何怪物移动
	var moved_during := false
	for i in range(5):
		var res: Dictionary = g.monster_turn()
		var evs: Array = res.get("events", [])
		for ev in evs:
			if String(ev.get("kind", "")) == "move":
				moved_during = true
	_assert(not moved_during, "开战期间怪物不会巡逻移动（避免清理错格）")

	# 打完
	var rounds := 0
	for i in range(60):
		var st: Dictionary = g.combat_strike()
		if String(st.get("type", "")) != "combat_strike":
			break
		rounds += 1
		if bool(st.get("killed", false)):
			break
	var fin: Dictionary = g.end_combat()
	_assert(String(fin.get("type", "")) == "combat", "战斗胜利收尾")
	_assert(not bool(g.is_in_combat()), "战后 is_in_combat 复位")

	# 战后：被杀的怪必须从场上消失
	var after := _snapshot(g)
	var still_there := false
	for s in after:
		if s[0] == mon.x and s[1] == mon.y:
			still_there = true
	_assert(not still_there, "被杀的怪物已从场上消失（无幽灵）")
	print("  战前怪物=", snap_before, " 战后=", after)

	# ================= B) 打不过时状态复位 =================
	#
	# ★ 第一百零一改：原来写死 `reset_to_floor(10)` +「打 4 个回合后怪物位置必须变」。
	#   58 关里这条会假红，原因是**判据的前提不成立**：
	#     · 哨兵与 BOSS 本来就不游走（`monster_is_boss` / `sentry` 直接 continue）；
	#     · 站在玩家身边的怪只会攻击、不会移动；
	#     · 巡逻方向两头都被堵的怪原地不动。
	#   于是「位置没变」既可能是 AI 卡死，也可能是这一层根本没有会走的怪。
	#   现在先用一个干净实例确认「这一层确实有怪在巡逻」，再用另一个干净实例
	#   在同一层验「打不过之后 AI 依旧在动」。
	var max_floor := 0
	var tested := false
	for fl in range(2, int(ClassDB.instantiate("MagicGame").get_max_floor()) + 1):
		max_floor = fl
		var probe = ClassDB.instantiate("MagicGame")
		probe.reset_to_floor(fl)
		probe.set_monster_ai_enabled(true)
		var moves_seen := 0
		for i in range(4):
			for ev in probe.monster_turn().get("events", []):
				if String(ev.get("kind", "")) == "move":
					moves_seen += 1
			if bool(probe.is_game_over()):
				break
		if moves_seen < 2:
			continue

		var g2 = ClassDB.instantiate("MagicGame")
		g2.reset_to_floor(fl)
		g2.set_monster_ai_enabled(true)
		var hard := _find_unbeatable(g2)
		if hard.x < 0 or not _place_beside(g2, hard):
			continue
		# `begin_combat()` 没有方向参数：它按「先看面前，再四向扫描」挑目标，
		# 所以身边只要有一只打得过的怪，就可能开战成功、验不到 combat_lose。
		var pp: Vector2i = g2.get_player_pos()
		var adj_hard := 0
		var adj_easy := 0
		for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
			var c: Vector2i = pp + d
			if c.x < 0 or c.y < 0 or c.x >= 11 or c.y >= 11:
				continue
			var mi: Dictionary = g2.get_monster_info(c.x, c.y)
			if mi.is_empty():
				continue
			if bool(mi.get("can_defeat", false)):
				adj_easy += 1
			else:
				adj_hard += 1
		if adj_hard == 0 or adj_easy > 0:
			continue

		var b: Dictionary = g2.begin_combat()
		print("  第%d层 打不过的怪 @%s begin=%s" % [fl, str(hard), b.get("type")])
		_assert(String(b.get("type", "")) == "combat_lose", "打不过返回 combat_lose")
		_assert(not bool(g2.is_in_combat()), "打不过后 is_in_combat 复位（不会卡住）")
		# 卡住的话 AI 会永久停止
		var snap0 := _snapshot(g2)
		var moved_after := false
		for i in range(4):
			for ev in g2.monster_turn().get("events", []):
				if String(ev.get("kind", "")) == "move":
					moved_after = true
		_assert(_snapshot(g2) != snap0 and moved_after,
			"打不过之后 AI 仍能正常巡逻（未被卡死）")
		tested = true
		break
	_assert(tested, "找到一层能同时验证「打不过」与「AI 仍巡逻」的关卡（共扫 %d 层）" % max_floor)

	# ================= C) 连续击杀 8 只，全程无幽灵 =================
	#
	# ⚠️ 「连杀 N 只」这条用例曾经写死「只在出生层杀」，靠的是旧地图 F1 上
	# 有 3 只怪且都能走到旁边。换成初版地图后 F1 只有 3 只、其中一只被墙围住
	# 走不到旁边，于是 killed 停在 2 → 判红。
	# 而这条用例真正要验的是「连着杀多只，场上不会留幽灵」，
	# 不是「第一层有三只怪可以顺次打掉」——后者是地图属性。
	# ⇒ 本层打不动就换下一层继续（reset_to_floor 会重置属性，但我们只统计
	#   「击杀后该格是否清空」和总击杀数，跨层不影响这两个判据）。
	var g3 = ClassDB.instantiate("MagicGame")
	g3.reset()
	# ★ 第九十九改：C 段**关掉 AI**。
	#
	#   原来这里开着 AI，然后断言「击杀后 `m2` 那格应该空了」。但怪物会巡逻 ——
	#   战斗期间它可能已经走开，或者别的怪游荡过来，于是那个坐标上又有怪，
	#   断言失败。而「击杀清格」本身是对的（`dbg_gf.gd` 关 AI 实测 type 15 → 0）。
	#
	#   「打不过后 AI 不卡死」已由 A/B 段用 g2（开 AI）验过；
	#   C 段要验的是「连续击杀不留幽灵」，这是个**静态**性质，关 AI 测更纯。
	g3.set_monster_ai_enabled(false)
	var killed := 0
	var floor_try := 1
	var stop_reason := ""
	# ★ 第一百改：本次运行内已杀过的坐标（换层重置后不再重复选它们）
	var killed_cells := {}
	for round_i in range(12):
		var m2 := _first_beatable(g3, killed_cells)
		if m2.x < 0 or not _place_beside(g3, m2):
			# 本层没有「打得过且走得到旁边」的怪 —— 换一层再试
			if m2.x >= 0:
				stop_reason = "第 %d 层有怪但走不到旁边 @%s" % [floor_try, str(m2)]
			else:
				stop_reason = "第 %d 层没有打得过的怪" % floor_try
			var moved := false
			while floor_try < int(g3.get_max_floor()):
				floor_try += 1
				g3.reset_to_floor(floor_try)
				g3.set_monster_ai_enabled(false)
				# ★ 第一百改（修订）：**不清空**已杀集合。
				#   坐标是不带层的 Vector2i，跨层会"串味" —— 但正是这个串味
				#   让我们不会去重复杀 `reset_to_floor` 恢复出来的同一格怪。
				#   若清空，回到 F1 时又选 (8,1)，再次误判成"幽灵"。
				var m3 := _first_beatable(g3, killed_cells)
				if m3.x >= 0 and _place_beside(g3, m3):
					moved = true
					break
			if not moved:
				break
			continue
		var hp_before: int = int(g3.get_stats().hp)
		if g3.begin_combat().get("type", "") != "combat_begin":
			break
		for i in range(60):
			var st2: Dictionary = g3.combat_strike()
			if String(st2.get("type", "")) != "combat_strike":
				break
			if bool(st2.get("killed", false)):
				break
		var f2: Dictionary = g3.end_combat()
		if String(f2.get("type", "")) != "combat":
			break
		killed += 1
		killed_cells[m2] = true
		# 检查该格确实空了
		if int(g3.get_tile_info(m2.x, m2.y).get("type", -1)) != 0:
			_assert(false, "第 %d 只击杀后格子未清空 @%s" % [killed, m2])
	print("  连续击杀 %d 只（停在第 %d 层：%s）" % [killed, floor_try, stop_reason])
	_assert(killed >= 3, "连续击杀多只怪物（%d 只）" % killed)

	# 全场一致性：C++ 说没怪的地方，不能再有怪物信息
	var bad := 0
	for y in range(11):
		for x in range(11):
			var t := int(g3.get_tile_info(x, y).get("type", -1))
			var mi: Dictionary = g3.get_monster_info(x, y)
			if (t == 15) != (not mi.is_empty()):
				bad += 1
	_assert(bad == 0, "tile_info 与 monster_info 全场一致（%d 处不一致）" % bad)

	print("GHOSTFIX_RESULT=", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  FAILED: ", f)
	quit()


func _snapshot(g) -> Array:
	var out: Array = []
	for y in range(11):
		for x in range(11):
			if not g.get_monster_info(x, y).is_empty():
				out.append([x, y])
	out.sort()
	return out


## 找第一只「打不过」的怪（调试跳关后玩家是初始属性，几乎都打不过）。
func _find_unbeatable(g) -> Vector2i:
	for y in range(11):
		for x in range(11):
			var m: Dictionary = g.get_monster_info(x, y)
			if not m.is_empty() and not bool(m.get("can_defeat", false)):
				return Vector2i(x, y)
	return Vector2i(-1, -1)


## 找第一只「打得过」的怪。
##
## ★ 第一百改：`skip` 是本次运行内**已经杀过**的坐标集合。
##   换层时 `reset_to_floor()` 会按地图重置该层 —— 刚杀掉的怪会回来，
##   于是同一格被反复选中、反复"击杀"，断言「击杀后清空」就会读到
##   一个刚被重置过的坐标。跳过它们即可。
func _first_beatable(g, skip: Dictionary = {}) -> Vector2i:
	for y in range(11):
		for x in range(11):
			var p := Vector2i(x, y)
			if skip.has(p):
				continue
			var m: Dictionary = g.get_monster_info(x, y)
			if not m.is_empty() and bool(m.get("can_defeat", false)):
				return p
	return Vector2i(-1, -1)


func _place_beside(g, mon: Vector2i) -> bool:
	var stand := Vector2i(-1, -1)
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var c: Vector2i = mon + d
		if c.x < 0 or c.y < 0 or c.x >= 11 or c.y >= 11:
			continue
		if bool(g.get_tile_info(c.x, c.y).get("walkable", false)):
			stand = c
			break
	if stand.x < 0:
		return false
	var start: Vector2i = g.get_player_pos()
	if start == stand:
		return true
	var q: Array = [start]
	var prev := {start: start}
	while not q.is_empty():
		var cur: Vector2i = q.pop_front()
		if cur == stand:
			break
		for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n: Vector2i = cur + d
			if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11:
				continue
			if prev.has(n):
				continue
			if not bool(g.get_tile_info(n.x, n.y).get("walkable", false)):
				continue
			prev[n] = cur
			q.push_back(n)
	if not prev.has(stand):
		return false
	var path: Array = []
	var node := stand
	while node != start:
		path.push_front(node)
		node = prev[node]
	for step in path:
		var c2: Vector2i = g.get_player_pos()
		var dv: Vector2i = step - c2
		var r: Dictionary = g.try_move(dv.x, dv.y)
		if String(r.get("type", "")) in ["blocked", "door_locked", "none", "combat_lose"]:
			return false
		if g.get_player_pos() == c2:
			return false
	return true


func _assert(cond: bool, desc: String) -> void:
	if cond:
		print("PASS  ", desc)
	else:
		print("FAIL  ", desc)
		fails.append(desc)
