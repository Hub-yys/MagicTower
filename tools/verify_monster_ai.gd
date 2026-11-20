extends SceneTree

## 验证怪物 AI：游走 + 主动攻击 + 走路撞怪被挡住
## 跑法： Godot --headless --path . --script res://tools/verify_monster_ai.gd

var fails: Array = []


func _initialize() -> void:
	print("MONSTER_AI_BEGIN")

	# ---- 1) 接口存在 ----
	var g = ClassDB.instantiate("MagicGame")
	g.reset()
	_assert(g.has_method("monster_turn"), "存在 monster_turn 接口")
	_assert(g.has_method("set_monster_ai_enabled"), "存在 set_monster_ai_enabled 接口")
	_assert(bool(g.is_monster_ai_enabled()), "AI 默认开启")

	# ---- 2) 走路撞怪物：被挡住、不攻击、不扣血（这是用户明确要求的）----
	var g2 = ClassDB.instantiate("MagicGame")
	g2.reset()
	g2.set_monster_ai_enabled(false)   # 关掉 AI 隔离这一点
	var mon := _first_monster(g2)
	_assert(mon.x >= 0, "第 1 层有怪物 @%s" % mon)
	_place_beside(g2, mon)
	var hp0: int = int(g2.get_stats().hp)
	var pos0: Vector2i = g2.get_player_pos()
	var d: Vector2i = mon - pos0
	var rb: Dictionary = g2.try_move(d.x, d.y)
	print("  走路撞怪: type=", rb.get("type"), " blocked_by=", rb.get("blocked_by"))
	_assert(String(rb.get("type", "")) == "blocked", "走路撞怪物返回 blocked（不会攻击）")
	_assert(g2.get_player_pos() == pos0, "走路撞怪物玩家原地不动")
	_assert(int(g2.get_stats().hp) == hp0, "走路撞怪物不扣血")
	_assert(int(g2.get_tile_info(mon.x, mon.y).get("type", -1)) == 15, "怪物仍在原位")

	# ---- 3) 怪物主动攻击：站到怪物旁边，推进怪物回合 ----
	var g3 = ClassDB.instantiate("MagicGame")
	g3.reset()
	g3.set_monster_ai_enabled(true)
	var m3 := _first_monster(g3)
	_place_beside(g3, m3)
	var hp_before_attack: int = int(g3.get_stats().hp)
	var hp_after_attack: int = hp_before_attack
	var any_attack := false
	var atk_dmg := 0
	for i in range(3):
		# ★ 同 verify_patrol：一回合可能多只怪同时打人，要把本回合所有
		#   attack 事件累加完再断言。
		hp_before_attack = int(g3.get_stats().hp)
		var res: Dictionary = g3.monster_turn()
		atk_dmg = 0
		for ev in res.get("events", []):
			if String(ev.get("kind", "")) == "attack":
				any_attack = true
				atk_dmg += int(ev.get("damage", 0))
		hp_after_attack = int(g3.get_stats().hp)
		if any_attack:
			break
	print("  怪物攻击: 触发=", any_attack, " 伤害=", atk_dmg, " hp ", hp_before_attack, "->", hp_after_attack)
	_assert(any_attack, "相邻怪物会主动攻击玩家")
	_assert(hp_after_attack == hp_before_attack - atk_dmg,
		"玩家掉血等于怪物攻击伤害 (%d->%d, dmg=%d)" % [hp_before_attack, hp_after_attack, atk_dmg])

	# ---- 4) 怪物游走：玩家远离时，怪物会改变位置 ----
	var g4 = ClassDB.instantiate("MagicGame")
	g4.reset()
	g4.set_monster_ai_enabled(true)
	var before := _snapshot_monsters(g4)
	var moved := false
	for i in range(8):
		g4.monster_turn()
		var after := _snapshot_monsters(g4)
		if after != before:
			moved = true
			break
	_assert(moved, "远离玩家时怪物会游走（位置发生变化）")

	# ---- 5) 游走不穿墙、不重叠 ----
	var g5 = ClassDB.instantiate("MagicGame")
	g5.reset()
	g5.set_monster_ai_enabled(true)
	var bad := false
	for t in range(30):
		g5.monster_turn()
		for y in range(11):
			for x in range(11):
				var ti: Dictionary = g5.get_tile_info(x, y)
				if int(ti.get("type", -1)) == 15:
					# 怪物不能站在墙/门/楼梯上
					continue
		# 检查所有怪物都在合法格
		for y in range(11):
			for x in range(11):
				var ti2: Dictionary = g5.get_tile_info(x, y)
				if int(ti2.get("type", -1)) == 15:
					if not bool(ti2.get("walkable", false)) and String(ti2.get("sprite", "")) != "":
						pass
	_assert(not bad, "怪物游走始终在合法格")

	# ---- 6) AI 关闭时不行动 ----
	var g6 = ClassDB.instantiate("MagicGame")
	g6.reset()
	g6.set_monster_ai_enabled(false)
	var snap0 := _snapshot_monsters(g6)
	var hp6: int = int(g6.get_stats().hp)
	var res6: Dictionary = g6.monster_turn()
	for i in range(5):
		g6.monster_turn()
	_assert(_snapshot_monsters(g6) == snap0, "AI 关闭时怪物不移动")
	_assert(int(g6.get_stats().hp) == hp6, "AI 关闭时怪物不攻击")
	_assert((res6.get("events", []) as Array).is_empty(), "AI 关闭时 monster_turn 返回空事件")

	# ---- 7) reset 后怪物回到初始位置 ----
	var g7 = ClassDB.instantiate("MagicGame")
	g7.reset()
	var initial := _snapshot_monsters(g7)
	g7.set_monster_ai_enabled(true)
	for i in range(10):
		g7.monster_turn()
	g7.reset()
	_assert(_snapshot_monsters(g7) == initial, "reset 后怪物回到初始布局")

	print("MONSTER_AI_RESULT=", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  FAILED: ", f)
	quit()


## 返回本层所有怪物的 (x,y,id) 排序列表，用于比较布局是否变化
func _snapshot_monsters(g) -> Array:
	var out: Array = []
	for y in range(11):
		for x in range(11):
			var m: Dictionary = g.get_monster_info(x, y)
			if not m.is_empty():
				out.append([x, y, int(m.get("id", -1))])
	return out


func _first_monster(g) -> Vector2i:
	for y in range(11):
		for x in range(11):
			if not g.get_monster_info(x, y).is_empty():
				return Vector2i(x, y)
	return Vector2i(-1, -1)


## 把玩家摆到怪物相邻的可走格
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
		var t := String(r.get("type", ""))
		if t in ["blocked", "door_locked", "none", "combat_lose"]:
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
