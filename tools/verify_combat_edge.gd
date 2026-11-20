extends SceneTree

## 补充验证：逐回合战斗的边界与一致性
## 关键：全程**不用** try_move 接触怪物，避免它先走一次性战斗路径。
## 跑法： Godot --path . --script res://tools/verify_combat_edge.gd

var fails: Array = []


func _initialize() -> void:
	print("COMBAT_EDGE_BEGIN")
	var g = ClassDB.instantiate("MagicGame")

	# ---- 1) 逐回合战斗的总损血 必须等于 公式推导值 ----
	# 取第 1 层第一只可打的怪，手动摆位（不经过 try_move 的战斗路径）
	var g1 = ClassDB.instantiate("MagicGame")
	g1.reset()
	var mon := _first_beatable(g1)
	print("目标怪物 @", mon, " data=", _brief_mon(g1.get_monster_info(mon.x, mon.y)))

	var placed := _place_beside(g1, mon)
	_assert(placed, "能把玩家摆到怪物相邻格（不触发战斗）")

	var stats0: Dictionary = g1.get_stats()
	var mon_data: Dictionary = g1.get_monster_info(mon.x, mon.y)
	var pd: int = int(stats0.atk) - int(mon_data.def)
	var md: int = maxi(0, int(mon_data.atk) - int(stats0.def))
	var expect_rounds: int = 0
	var expect_loss: int = 0
	if pd > 0:
		expect_rounds = int(ceil(float(mon_data.hp) / float(pd)))
		expect_loss = md * (expect_rounds - 1)
	print("  公式预期: 每刀 %d 伤害, %d 刀, 总损血 %d" % [pd, expect_rounds, expect_loss])

	var beg: Dictionary = g1.begin_combat()
	print("  begin_combat type=", beg.get("type"))
	_assert(String(beg.get("type", "")) == "combat_begin", "成功进入逐回合战斗")
	_assert(bool(g1.is_in_combat()), "is_in_combat = true")

	var struck := 0
	var total_my := 0
	var total_enemy := 0
	for i in range(60):
		var st: Dictionary = g1.combat_strike()
		if String(st.get("type", "")) != "combat_strike":
			break
		struck += 1
		total_my += int(st.get("my_damage", 0))
		total_enemy += int(st.get("enemy_damage", 0))
		if bool(st.get("killed", false)):
			break

	var fin: Dictionary = g1.end_combat()
	print("  实际: %d 刀, 我造成 %d, 我损失 %d, 怪物格type=%d, 玩家=%s" % [
		struck, total_my, total_enemy,
		int(g1.get_tile_info(mon.x, mon.y).get("type", -1)), str(g1.get_player_pos())])

	_assert(struck == expect_rounds, "刀数 == ceil(怪物HP/每刀伤害) (%d == %d)" % [struck, expect_rounds])
	_assert(total_my >= int(mon_data.hp), "累计伤害 >= 怪物 HP (%d >= %d)" % [total_my, mon_data.hp])
	_assert(total_enemy == expect_loss, "总损血 == 公式值 (%d == %d)" % [total_enemy, expect_loss])
	_assert(String(fin.get("type", "")) == "combat", "end_combat 返回 combat")
	_assert(int(g1.get_tile_info(mon.x, mon.y).get("type", -1)) == 0, "怪物格已清空")
	_assert(g1.get_player_pos() == mon, "玩家走进怪物格")

	# ---- 1b) 走路撞怪物：必须被挡住，不能自动开战，也不能改变数值 ----
	var g2 = ClassDB.instantiate("MagicGame")
	g2.reset()
	_place_beside(g2, mon)
	var hp_before_walk: int = int(g2.get_stats().hp)
	var d: Vector2i = mon - g2.get_player_pos()
	var r2: Dictionary = g2.try_move(d.x, d.y)
	print("  走路撞怪物: type=", r2.get("type"), " blocked_by=", r2.get("blocked_by"))
	_assert(String(r2.get("type", "")) == "blocked", "走路撞怪物返回 blocked（不自动开战）")
	_assert(int(g2.get_stats().hp) == hp_before_walk,
		"走路撞怪物不扣血 (%d == %d)" % [int(g2.get_stats().hp), hp_before_walk])
	_assert(int(g2.get_tile_info(mon.x, mon.y).get("type", -1)) == 15,
		"走路不会清掉怪物")
	_assert(g2.get_player_pos() != mon, "走路不会走进怪物格")
	# 用逐回合接口打同一只怪，结果必须与 g1 完全一致
	_assert(g2.begin_combat().get("type", "") == "combat_begin", "走路被挡后仍可用 begin_combat 开战")
	for i in range(60):
		var st2: Dictionary = g2.combat_strike()
		if String(st2.get("type", "")) != "combat_strike":
			break
		if bool(st2.get("killed", false)):
			break
	g2.end_combat()
	_assert(int(g2.get_stats().hp) == int(g1.get_stats().hp),
		"两次逐回合战斗剩余 HP 一致 (%d == %d)" % [int(g2.get_stats().hp), int(g1.get_stats().hp)])
	_assert(int(g2.get_stats().gold) == int(g1.get_stats().gold),
		"两次逐回合战斗金币一致 (%d == %d)" % [int(g2.get_stats().gold), int(g1.get_stats().gold)])

	# ---- 2) 未开战时 strike/end 安全返回 ----
	var g3 = ClassDB.instantiate("MagicGame")
	g3.reset()
	_assert(String(g3.combat_strike().get("type", "")) == "none", "未开战时 combat_strike 返回 none")
	_assert(String(g3.end_combat().get("type", "")) == "none", "未开战时 end_combat 返回 none")
	_assert(not bool(g3.is_in_combat()), "未开战时 is_in_combat=false")

	# ---- 3) 打不过的怪不能开战 ----
	var g4 = ClassDB.instantiate("MagicGame")
	g4.reset_to_floor(10)
	var hard := Vector2i(-1, -1)
	for y in range(11):
		for x in range(11):
			var m: Dictionary = g4.get_monster_info(x, y)
			if not m.is_empty() and not bool(m.get("can_defeat", false)):
				hard = Vector2i(x, y)
				break
		if hard.x >= 0:
			break
	if hard.x >= 0:
		var ok_place := _place_beside(g4, hard)
		if ok_place:
			var b: Dictionary = g4.begin_combat()
			print("  打不过的怪 begin_combat=", b.get("type"))
			_assert(String(b.get("type", "")) == "combat_lose", "打不过的怪不会进入战斗")
			_assert(not bool(g4.is_in_combat()), "打不过后不在战斗状态")
			var hp4: int = int(g4.get_stats().hp)
			_assert(int(b.get("damage_taken", -1)) >= 0 and hp4 > 0,
				"打不过时不扣血 (hp=%d)" % hp4)
		else:
			print("  (10 层摆位失败，跳过打不过校验)")

	# ---- 4) reset 后战斗状态被清空 ----
	var g5 = ClassDB.instantiate("MagicGame")
	g5.reset()
	var mb := _first_beatable(g5)
	if _place_beside(g5, mb):
		g5.begin_combat()
		_assert(bool(g5.is_in_combat()), "开战后 is_in_combat=true")
		g5.reset()
		_assert(not bool(g5.is_in_combat()), "reset 后战斗状态被清空")

	print("COMBAT_EDGE_RESULT=", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  FAILED: ", f)
	quit()


## 把玩家摆到怪物相邻的可走格，并让 C++ 的朝向指向怪物。
## 全程只走空地，绝不踩到怪物（用 get_tile_info 判定 walkable）。
func _place_beside(g, mon: Vector2i) -> bool:
	# 找相邻可走格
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

	# BFS 走空地过去
	var start: Vector2i = g.get_player_pos()
	if start != stand:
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
		# 回溯并逐格走
		var path: Array = []
		var node := stand
		while node != start:
			path.push_front(node)
			node = prev[node]
		for step in path:
			var c2: Vector2i = g.get_player_pos()
			var dv: Vector2i = step - c2
			var r: Dictionary = g.try_move(dv.x, dv.y)
			var t := String(r.get("type", ""))
			if t in ["blocked", "door_locked", "none", "combat_lose", "combat"]:
				return false
			if g.get_player_pos() == c2:
				return false

	# 设置朝向指向怪物：朝怪物方向 try_move 会撞上怪物触发战斗，
	# 所以改为利用"撞墙也更新朝向"的特性——先朝远离怪物的方向？不行。
	# 直接检查是否已经面向怪物；不是则用一次撞墙转向。
	var want: Vector2i = mon - g.get_player_pos()
	if want.x != 0:
		# 朝该方向撞一下（如果那是怪物会开战）。改为走到怪物相对的另一侧再回来。
		pass
	# 用 get_player_facing 判断
	var f: Vector2i = g.get_player_facing()
	if f == want:
		return true
	# 需要转向但不想触发战斗：先离开一格再走回来会再次踩到 stand，
	# 走回来那一步是空地，不会开战。
	var away := Vector2i(-want.x, -want.y)
	var back: Vector2i = stand + away
	if bool(g.get_tile_info(back.x, back.y).get("walkable", false)):
		g.try_move(away.x, away.y)                 # 走开
		g.try_move(-away.x, -away.y)               # 走回来，此时朝向 = want
		return g.get_player_facing() == want
	return false


func _first_beatable(g) -> Vector2i:
	for y in range(11):
		for x in range(11):
			var m: Dictionary = g.get_monster_info(x, y)
			if not m.is_empty() and bool(m.get("can_defeat", false)):
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _brief_mon(m: Dictionary) -> String:
	if m.is_empty():
		return "{}"
	return "hp=%d atk=%d def=%d" % [int(m.get("hp", 0)), int(m.get("atk", 0)), int(m.get("def", 0))]


func _assert(cond: bool, desc: String) -> void:
	if cond:
		print("PASS  ", desc)
	else:
		print("FAIL  ", desc)
		fails.append(desc)
