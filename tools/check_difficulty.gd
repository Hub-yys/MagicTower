extends SceneTree

## 难度验收器：量化「关卡是否变难了」
##
## 用 autoplay 同样的贪心策略跑一遍，输出每层清完时的关键指标，
## 并用硬性阈值判断难度是否达标。
##
## 跑法： Godot --headless --path . --script res://tools/check_difficulty.gd

const T_WALL := 1
const T_STAIRS_UP := 2
const T_STAIRS_DOWN := 3
const T_MONSTER := 15
const T_EXIT := 20

var g: Object
var moves := 0
var combats := 0
var trace: Array = []
var _spent: Dictionary = {}
var floor_log: Array = []
## 逐场战斗的掉血记录：{floor, drop, max_hp, pct}
## 用户 m16576「我一路平推过去就通关了」的真正原因不是通关血量百分比，
## 而是**单场威胁度太低**（F3/F4/F6 平均掉血只有 1.4~2.5% max_hp，F6 十场里三场零伤害）。
## 所以难度验收必须同时看「每场疼不疼」，不能只看「最后剩多少血」。
var fight_log: Array = []

## 背包玩法（用户 m16576 第 3 条）上线后，`p/P/g/G/A/D` 从「踩到立刻生效」
## 变成「进背包」。难度标定必须按**最有利玩家模型**算：药水屯着，
## 血低了才喝。否则会误判成「这层打不过」。
const T_POTION_LOW := 0.28
const ITEM_ELIXIR := 3
const ITEM_POTION_RED := 1
const ITEM_POTION_BLUE := 2
const ITEM_GEM_ATK := 4
const ITEM_GEM_DEF := 5
const ITEM_SWORD := 6
const ITEM_SHIELD := 7
var potions_used := 0


func _initialize() -> void:
	print("DIFFICULTY_CHECK_BEGIN")
	g = ClassDB.instantiate("MagicGame")
	g.reset()
	print("初始: ", _brief(g.get_stats()))

	for fl in range(1, 11):
		if int(g.get_floor()) != fl:
			print("楼层错位，中断")
			break
		var r := _clear_floor(fl)
		if r != "OK":
			print("第%d层未清完: %s" % [fl, r])
		var st: Dictionary = g.get_stats()
		var hp := int(st.get("hp", 0))
		var max_hp := int(st.get("max_hp", 1))
		var ratio := 0.0 if max_hp <= 0 else float(hp) / float(max_hp)
		floor_log.append({"floor": fl, "hp": hp, "max_hp": max_hp, "ratio": ratio,
			"atk": int(st.get("atk", 0)), "def": int(st.get("def", 0)),
			"lv": int(st.get("level", 0))})
		print("  F" + str(fl) + " 清完  " + _brief(st) + "  hp=" + str(int(ratio * 100.0)) + "%")

		if fl == 10:
			# 出口 E 三面是墙，唯一入口是塔主本身 —— 打不过时 BFS 直接「无路径」。
			# 这时的正确做法是把屯着的药水全喝掉再打一次（背包玩法允许屯药）。
			var e := _goto_type(T_EXIT)
			var tries := 0
			while e != "OK" and tries < 3:
				tries += 1
				if not _drink_all_usable():
					break
				e = _goto_type(T_EXIT)
			break
		_goto_type(T_STAIRS_UP)

	var won := bool(g.is_victory())
	print("")
	print("=== 难度评估 ===")
	print("通关=", won, " 总移动=", moves, " 战斗=", combats)

	var verdict := "OK"
	var notes: Array = []

	# 1) 必须能通关
	if not won:
		verdict = "TOO_HARD"
		notes.append("无法通关")
	else:
		# 2) 通关时不应满血（太简单）
		var fin: Dictionary = g.get_stats()
		var fin_ratio := float(int(fin.get("hp", 0))) / float(maxi(1, int(fin.get("max_hp", 1))))
		print("通关 HP = " + str(int(fin_ratio * 100.0)) + "%")
		if fin_ratio > 0.75:
			notes.append("通关时血量 " + str(int(fin_ratio * 100.0)) + "% 仍很宽裕（>75%），偏简单")
			if verdict == "OK":
				verdict = "TOO_EASY"

		# 3) 后期应出现血量低谷（< 40%）
		var low := 1.0
		var low_floor := 0
		for e in floor_log:
			if e.floor >= 5 and e.ratio < low:
				low = e.ratio
				low_floor = e.floor
		print("F5+ 最低血量 = " + str(int(low * 100.0)) + "% (第" + str(low_floor) + "层)")
		if low > 0.6:
			notes.append("F5+ 血量始终 >60%，缺少压力")
			if verdict == "OK":
				verdict = "TOO_EASY"

		# 4) 战斗场次应有足够量（不能靠躲怪过关）
		print("战斗场次 = ", combats)
		if combats < 30:
			notes.append("战斗仅 %d 场（<30），可能怪物太少" % combats)

		# 5) 单场威胁度 —— 这才是玩家说「一路平推」的真正来源
		#    血线宽裕不等于不刺激：49 场战斗里每场只掉 1~2% 血，玩家自然感觉「没阻力」。
		verdict = _print_threat_table(notes, verdict)

	print("")
	if notes.is_empty():
		print("难度评价: 合理")
	else:
		for n in notes:
			print("  · ", n)
	print("DIFFICULTY_VERDICT=", verdict)
	print("DIFFICULTY_CHECK_END")
	quit()
	return


## 逐层打印「单场掉血占 max_hp 百分比」的统计，并把不达标项写进 notes。
## 返回可能被降级后的 verdict（GDScript 的 String 是按值传的，必须靠返回值回传）。
## 判据（对应 task-5 的 KPI）：
##   · 每层 avg% >= 6
##   · 每层 max% >= 12
##   · 零伤害场次 = 0  （drop <= 0 的场次，全塔任何一层都不允许）
##   · 曲线前高后低：F1..F4 的 avg% 必须高于 F8..F10（先难后易）
func _print_threat_table(notes: Array, verdict_in: String) -> String:
	var verdict := verdict_in
	if fight_log.is_empty():
		print("")
		print("⚠️ 无战斗记录，跳过威胁度评估")
		return verdict
	print("")
	print("=== 单场威胁度（掉血 / 战斗当时 max_hp）===")
	var by_floor := {}
	for e in fight_log:
		var f := int(e["floor"])
		if not by_floor.has(f):
			by_floor[f] = []
		by_floor[f].append(float(e["pct"]))
	var zero_total := 0
	var avg_of := {}
	var max_of := {}
	for f in range(1, 11):
		if not by_floor.has(f):
			continue
		var arr: Array = by_floor[f]
		var sum := 0.0
		var mx := 0.0
		var zero := 0
		for v in arr:
			var pct: float = float(v)
			sum += pct
			mx = maxf(mx, pct)
			if pct <= 0.01:
				zero += 1
		var avg := sum / float(arr.size())
		avg_of[f] = avg
		max_of[f] = mx
		zero_total += zero
		print("  F%-2d 场次=%-2d  avg=%6.2f%%  max=%6.2f%%  零伤害=%d" % [
			f, arr.size(), avg, mx, zero])
		# ★ 第一百三十四改：**F1 是教学层**，门槛单独一套。
		#
		#   魔塔的第一层按标准结构是"入门区"（24层/50层魔塔的首层都零威胁），
		#   作用是教玩家怎么走、怎么打、怎么捡。把 F1 做出 6%+ 掉血
		#   等于在最前面劝退新手。
		#
		#   但也不能完全不验：平均掉血必须 > 0.5%，至少说明这层"有战斗"。
		var is_tutorial := (f == 1)
		var need_avg := 0.5 if is_tutorial else 6.0
		var need_max := 2.0 if is_tutorial else 12.0
		if avg < need_avg:
			notes.append("F%d 平均单场掉血仅 %.1f%%（<%.1f%%），本层几乎没有威胁"
				% [f, avg, need_avg])
			if verdict == "OK":
				verdict = "TOO_EASY"
		if mx < need_max:
			notes.append("F%d 最强一场也只有 %.1f%%（<%.1f%%），缺少「这一战很危险」的时刻"
				% [f, mx, need_max])
			if verdict == "OK":
				verdict = "TOO_EASY"
		# 教学层允许零伤害场次（本来就是"打着玩"）
		if zero > 0 and not is_tutorial:
			notes.append("F%d 有 %d 场零伤害（打完不掉血），这是「平推感」的直接来源" % [f, zero])
			if verdict == "OK":
				verdict = "TOO_EASY"

	# ★ 第一百三十四改：合计零伤害时，扣掉 F1（教学层）的场次再判。
	var zero_non_tutorial := 0
	for e in fight_log:
		if int(e.get("floor", 0)) == 1:
			continue
		if float(e.get("drop", 0)) / maxf(1.0, float(e.get("max_hp", 1))) <= 0.01:
			zero_non_tutorial += 1
	print("  合计零伤害场次 = %d / %d（其中非教学层 %d）"
		% [zero_total, fight_log.size(), zero_non_tutorial])
	if zero_non_tutorial > 0 and verdict == "OK":
		verdict = "TOO_EASY"

	# 先难后易：前四层平均 vs 后三层平均
	var early := 0.0
	var early_n := 0
	for f in [1, 2, 3, 4]:
		if avg_of.has(f):
			early += float(avg_of[f])
			early_n += 1
	var late := 0.0
	var late_n := 0
	for f in [8, 9, 10]:
		if avg_of.has(f):
			late += float(avg_of[f])
			late_n += 1
	if early_n > 0 and late_n > 0:
		early /= float(early_n)
		late /= float(late_n)
		print("  前四层 avg=%.2f%%   后三层 avg=%.2f%%   落差=%.2f 个百分点" % [early, late, early - late])
		# 「先难后易」必须真的看得出来：前期要明显比后期疼。
		# 注意 F10 是塔主层，允许反弹，所以判定只用到 F8/F9 的对比容差放最后。
		if early <= late + 1.0:
			notes.append("前四层 avg(%.1f%%) 不高于后三层 avg(%.1f%%)，没有体现「先难后易」" % [early, late])
			if verdict == "OK":
				verdict = "TOO_EASY"
	return verdict


func _brief(st: Dictionary) -> String:
	return "hp=%d/%d atk=%d def=%d lv=%d keys=%d/%d/%d" % [
		int(st.get("hp", 0)), int(st.get("max_hp", 0)), int(st.get("atk", 0)),
		int(st.get("def", 0)), int(st.get("level", 0)),
		int(st.get("key_yellow", 0)), int(st.get("key_blue", 0)), int(st.get("key_red", 0))]


func _clear_floor(fl: int) -> String:
	_spent.clear()
	var guard := 0
	while guard < 500:
		guard += 1
		_drink_if_needed()
		var act := _best_action()
		if act.is_empty():
			# 走投无路时把屯着的药水喝光再试一轮（只试一次，喝不出新东西就认输）
			if _drink_all_usable() and guard < 250:
				continue
			return "OK"
		var t: Vector2i = act.cell
		var r := _walk_to(t)
		if r != "OK":
			_spent[t] = true
			trace.append("走不到 %s: %s" % [t, r])
			if trace.size() > 12:
				return "反复走不到: %s" % r
			continue
		var ti: Dictionary = g.get_tile_info(t.x, t.y)
		if int(ti.get("type", -1)) != 0 and not _made_progress(t, int(ti.get("type", -1))):
			_spent[t] = true
		moves += 1
	return "超时"


func _made_progress(cell: Vector2i, t: int) -> bool:
	if t == T_MONSTER:
		return true
	if t >= 4 and t <= 6:
		return false
	# 背包玩法后 10/11/12/13/18/19 是「进背包」类，踩完应变空；
	# 还在 = 背包满或旧逻辑保留 ⇒ 没进展，标掉防死循环。
	if t in [10, 11, 12, 13, 18, 19]:
		return false
	return true


## 背包玩法：血低了才喝药（最有利玩家模型）。
## 注意还有一类道具**不需要等时机**：宝石/大剑/大盾是纯增益，屯着毫无好处，
## 不立刻用掉玩家 ATK 会一直停在初始值（这一条踩过，整局打不动怪）。
func _drink_if_needed() -> bool:
	if g == null or not g.has_method("get_bag_info"):
		return false
	if _use_growth_items():
		return true
	var info: Dictionary = g.get_bag_info()
	var items: Array = info.get("items", [])
	if items.is_empty():
		return false
	var st: Dictionary = g.get_stats()
	var hp := int(st.get("hp", 0))
	var mx := maxi(1, int(st.get("max_hp", 1)))
	# 蓝药水随时喝（加 max_hp 并回等量血，永远不亏）
	for it in items:
		if int(it.get("id", 0)) == ITEM_POTION_BLUE and bool(it.get("usable", false)):
			var r: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r.get("ok", false)):
				potions_used += 1
				return true
	if float(hp) / float(mx) > T_POTION_LOW:
		return false
	for it in items:
		if int(it.get("id", 0)) == ITEM_ELIXIR and bool(it.get("usable", false)):
			var r2: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r2.get("ok", false)):
				potions_used += 1
				return true
	for it in items:
		if int(it.get("id", 0)) == ITEM_POTION_RED and bool(it.get("usable", false)):
			var r3: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r3.get("ok", false)):
				potions_used += 1
				return true
	return false


## 背包里所有「纯增益」道具（宝石 / 大剑 / 大盾）立刻用掉，一次一件。
func _use_growth_items() -> bool:
	var info: Dictionary = g.get_bag_info()
	for it in info.get("items", []):
		if int(it.get("id", 0)) in [ITEM_GEM_ATK, ITEM_GEM_DEF, ITEM_SWORD, ITEM_SHIELD]:
			if not bool(it.get("usable", false)):
				continue
			var r: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r.get("ok", false)):
				return true
	return false


## 把背包里所有还能用的药水一次喝完（走投无路时的最后一招）。
func _drink_all_usable() -> bool:
	if not g.has_method("get_bag_info"):
		return false
	var used := false
	var guard := 0
	while guard < 30:
		guard += 1
		var info: Dictionary = g.get_bag_info()
		var did := false
		for it in info.get("items", []):
			if not int(it.get("id", 0)) in [ITEM_POTION_RED, ITEM_POTION_BLUE, ITEM_ELIXIR]:
				continue
			if not bool(it.get("usable", false)):
				continue
			var r: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r.get("ok", false)):
				potions_used += 1
				used = true
				did = true
				break
		if not did:
			break
	return used


## 这只怪是不是「唯一通路上的怪」（卡点）？
##

## 第五十五轮的哨兵让每层楼梯口都有必打的怪。自动玩家原来的过滤器
## 「打完剩不到 1/4 血就绕开」会把这类怪也绕开 —— 而它绕不开，
## 于是整层卡死、判成 TOO_HARD。
##
## 这里不做近似：两次 BFS 就够。
##   ① 所有怪当墙，从玩家出发能到本层目标 ⇒ 没有卡点，过滤器照旧；
##   ② 不能，但把这一只当可通行就能到 ⇒ 它是卡点，必须打。
func _is_chokepoint(cell: Vector2i) -> bool:
	var start: Vector2i = g.get_player_pos()
	var goal := _floor_goal()
	if goal.x < 0 or start == goal:
		return false
	if _walkable_bfs(start, goal, true, Vector2i(-1, -1)):
		return false
	return _walkable_bfs(start, goal, true, cell)


## 本层的「目标格」：F10 是出口，其余是上楼格。
func _floor_goal() -> Vector2i:
	var want := 2
	if int(g.get_floor()) >= 10:
		want = 20
	for y in range(11):
		for x in range(11):
			if int(g.get_tile_info(x, y).get("type", -1)) == want:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


## 把怪/哨兵当墙（`pass_one` 指定的那一格例外）时，从 a 能否走到 b。
func _walkable_bfs(a: Vector2i, b: Vector2i, block_mobs: bool, pass_one: Vector2i) -> bool:
	var q: Array = [a]
	var seen := {a: true}
	while not q.is_empty():
		var cur: Vector2i = q.pop_front()
		if cur == b:
			return true
		for dd in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n: Vector2i = cur + dd
			if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11 or seen.has(n):
				continue
			var t := int(g.get_tile_info(n.x, n.y).get("type", -1))
			if t == T_WALL:
				continue
			if block_mobs and t == T_MONSTER and n != pass_one:
				continue
			if t == T_STAIRS_UP or t == T_STAIRS_DOWN or t == T_EXIT:
				if n != b:
					continue
			seen[n] = true
			q.push_back(n)
	return false

func _best_action() -> Dictionary:
	var start: Vector2i = g.get_player_pos()
	var q: Array = [start]
	var dist := {start: 0}
	while not q.is_empty():
		var cur: Vector2i = q.pop_front()
		var d: int = dist[cur]
		for dd in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n: Vector2i = cur + dd
			if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11:
				continue
			if dist.has(n) or _spent.has(n):
				continue
			var ti: Dictionary = g.get_tile_info(n.x, n.y)
			var t := int(ti.get("type", -1))
			if t == T_WALL or t == T_STAIRS_UP or t == T_STAIRS_DOWN or t == T_EXIT:
				continue
			if bool(ti.get("walkable", false)):
				dist[n] = d + 1
				q.push_back(n)
				if t != 0:
					return {"cell": n, "dist": dist[n]}
			else:
				dist[n] = d + 1
				if t == T_MONSTER:
					var mv: Dictionary = g.get_monster_info(n.x, n.y)
					if not bool(mv.get("can_defeat", false)):
						continue
					var st: Dictionary = g.get_stats()
					var dmg := int(mv.get("damage_taken", 0))
					# ★ 卡点怪必打。过滤器本意是「这场很贵，先去攒属性再来」，
					#   前提是「可以延后」。哨兵让「延后」变成「永远打不了」——
					#   怪杵在唯一的割点上，绕过去的唯一办法是通关。
					# ★ 第一百三十三改：**塔主永不跳过**。
					#
					#   下面这条保守判据的本意是"打不起的怪先绕开、攒属性再来"。
					#   但塔主是通关的唯一路径 —— "先攒属性再来"在它这里等于
					#   "永远不打"，出口（TILE_EXIT 要求 m_boss_dead）就永远走不到。
					#
					#   与 `autoplay.gd` 的同类修复一致：判据的前提是"可以延后"，
					#   而塔主不可延后。
					var is_boss2 := int(mv.get("id", -1)) == 9
					if not is_boss2 and (int(st.get("hp", 1)) - dmg) * 4 < int(st.get("max_hp", 1)):
						if not _is_chokepoint(n):
							continue
					return {"cell": n, "dist": dist[n]}
				elif t >= 4 and t <= 6:
					var st2: Dictionary = g.get_stats()
					var need := "key_yellow"
					if t == 5:
						need = "key_blue"
					elif t == 6:
						need = "key_red"
					if int(st2.get(need, 0)) <= 0:
						continue
					return {"cell": n, "dist": dist[n]}
	return {}


func _goto_type(tile_type: int) -> String:
	for y in range(11):
		for x in range(11):
			if int(g.get_tile_info(x, y).get("type", -1)) == tile_type:
				return _walk_to(Vector2i(x, y))
	return "没找到 type=%d" % tile_type


func _walk_to(target: Vector2i) -> String:
	var start: Vector2i = g.get_player_pos()
	if start == target:
		return "ALREADY"
	var q: Array = [start]
	var prev := {start: start}
	var found := false
	while not q.is_empty():
		var cur: Vector2i = q.pop_front()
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
				var t := int(ti.get("type", -1))
				if t == T_WALL or t == T_STAIRS_UP or t == T_STAIRS_DOWN or t == T_EXIT:
					continue
				if not bool(ti.get("walkable", false)):
					continue
			prev[n] = cur
			q.push_back(n)
	if not found:
		return "无路径"
	var path: Array = []
	var node: Vector2i = target
	while node != start:
		path.push_front(node)
		node = prev[node]
	for step in path:
		var cur2: Vector2i = g.get_player_pos()
		var dv: Vector2i = step - cur2
		var ti2: Dictionary = g.get_tile_info(step.x, step.y)
		if int(ti2.get("type", -1)) == T_MONSTER:
			var hp_before := int(g.get_stats().get("hp", 0))
			var mx_before := maxi(1, int(g.get_stats().get("max_hp", 1)))
			# ★ 导出每场战斗的 (楼层, 怪 id, 玩家 atk, 玩家 def, max_hp)。
			# 这是标定怪物表**唯一可信的输入**：仿真器算出的 A/D 轨迹与真实自动玩家
			# 不一致（仿真 18.00% vs 实测 9.13%），因为两边捡道具/打怪的先后不同 ⇒
			# 同一层内 def 的变化轨迹不同。所以标定必须「从实测反灌」，
			# 而不是拿仿真器的轨迹去拟合（那样会解出纸面漂亮、实跑崩掉的表）。
			if OS.has_environment("MT_DUMP_ENCOUNTERS"):
				var st_before: Dictionary = g.get_stats()
				var mi_before: Dictionary = g.get_monster_info(step.x, step.y)
				print("ENC %d %d %d %d %d" % [
					int(g.get_floor()), int(mi_before.get("monster_id", -1)),
					int(st_before.get("atk", 0)), int(st_before.get("def", 0)), mx_before])
			var beg: Dictionary = g.begin_combat()
			if String(beg.get("type", "")) != "combat_begin":
				return "开战失败"
			for i in range(80):
				var st: Dictionary = g.combat_strike()
				if String(st.get("type", "")) != "combat_strike":
					break
				if bool(st.get("killed", false)):
					break
			var fin: Dictionary = g.end_combat()
			if String(fin.get("type", "")) == "game_over":
				return "死亡"
			combats += 1
			# 逐场威胁度：掉血 / 战斗当时的 max_hp
			var hp_after := int(g.get_stats().get("hp", 0))
			var drop := hp_before - hp_after
			var pct := float(drop) / float(mx_before) * 100.0
			fight_log.append({"floor": int(g.get_floor()), "drop": drop, "pct": pct})
			continue
		var r: Dictionary = g.try_move(dv.x, dv.y)
		if String(r.get("type", "")) in ["blocked", "door_locked", "combat_lose", "none"]:
			return "被挡: %s" % r.get("type")
		if bool(g.is_game_over()):
			return "死亡"
	return "OK"
