extends SceneTree

## ============================================================================
##  DEF vs 怪物 ATK 检查器（长期资产，每次改关卡都应跑）
##
##  为什么看这个而不是只看血量百分比：
##    魔塔战斗公式  loss = max(0, m.atk - def) * (rounds - 1)
##    一旦 def >= m.atk，怪物每回合伤害 = 0 → 整场战斗零损耗 → 血量永远是满的，
##    关卡做得再复杂也没有压力。这是魔塔最经典的「数值崩坏点」。
##
##  判据：
##    OK        —— 该层所有怪物 ATK 都 > 玩家 DEF（每只怪都能造成伤害）
##    EDGE      —— 玩家 DEF 落在该层怪 ATK 区间内（部分怪零伤害，开始崩）
##    BROKEN    —— 玩家 DEF >= 该层所有怪 ATK（全部零伤害，本层无压力）
##
##    ★ 如果某层「零伤害怪物占比 > 50%」，该层就没有压力，报警。
##    ★ 任一层出现 BROKEN，或零伤害占比 > 50%，整体判 TOO_EASY。
##
##  玩家 DEF 取 autoplay 策略走到该层、清完该层时的实际值
##  （也就是"一个不买商店的正常玩家"到这里的真实强度）。
##
##  跑法：
##    Godot --headless --path . --script res://tools/check_def_vs_atk.gd
## ============================================================================

const T_WALL := 1
const T_STAIRS_UP := 2
const T_STAIRS_DOWN := 3
const T_MONSTER := 15
const T_EXIT := 20

## ---- 背包玩法（用户 m16576 第 3 条）----
## 背包上线后 `p/P/g/G/A/D` 六种格子不再「踩到立刻生效」，而是先进背包等着用。
##
## 本探针原先**全程 0 次背包操作**（`grep -cE "use_item|get_bag_info"` = 0），
## 后果是一整条连锁误判：
##   宝石/大剑/大盾永远留在背包里 ⇒ ATK 一直停在初始 10
##   ⇒ `_best_action()` 里 `(hp - dmg) * 4 < max_hp` 这个「付不起这场架」的
##      过滤器把所有怪都滤掉 ⇒ `_clear_floor()` 误报「本层清完」
##   ⇒ 怪还堵着路 ⇒ `_goto_type(T_STAIRS_UP)` 走不过去 ⇒ 楼层错位。
## 这不是地图错了，是探针没跟上玩法。下面这套照抄 autoplay.gd /
## check_difficulty.gd 里已经跑通的实现，保持三套探针的玩家模型一致。
const T_POTION_LOW := 0.28   ## 血量低于此比例才喝药（屯到快死才喝 = 最有利模型）
const ITEM_ELIXIR := 3
const ITEM_POTION_RED := 1
const ITEM_POTION_BLUE := 2
const ITEM_GEM_ATK := 4
const ITEM_GEM_DEF := 5
const ITEM_SWORD := 6
const ITEM_SHIELD := 7
var potions_used := 0

## 怪物数值不在这里复制一份。唯一的真相是 src/game_data.h 的 monster_table()，
## 本探针全程通过 g.get_monster_info() 从 C++ 读实时数值。
##
## 这里曾经有一份手抄的 const MONSTERS（10 行数值 + MONSTER_BOSS_ID），
## 从头到尾没有任何代码引用它 —— 死代码，且每次改怪物表都会静默过期，
## 下一个人很容易误以为「探针的期望值和引擎对不上」而去改错地方。已删除。

var g: Object
var moves := 0
var _spent: Dictionary = {}
## 每层的统计结果
var rows: Array = []


func _initialize() -> void:
	print("DEFATK_BEGIN")
	g = ClassDB.instantiate("MagicGame")
	g.reset()
	print("初始: ", _brief(g.get_stats()))

	# 防御性：任何异常都保证进程退出，不要挂住（headless 脚本挂住会拖死 CI）
	var ok := _run_all()
	if not ok:
		print("DEFATK_VERDICT=ERROR")
		print("DEFATK_END")
	quit()


func _run_all() -> bool:
	for fl in range(1, 11):
		if int(g.get_floor()) != fl:
			# 第四十七轮：原来只打印「楼层错位」，不说是哪一端、也没有当前坐标，
			# 排查时等于没说。现在把「期望 / 实际 / 坐标 / 已记录层数」全打出来。
			print("楼层错位，中止：期望 F%d，实际 F%d，玩家坐标=%s，已完成 %d 层"
				% [fl, int(g.get_floor()), str(g.get_player_pos()), rows.size()])
			return false
		# 必须在清怪**之前**统计本层怪物（清完就没怪了）
		var mons := _scan_monsters()
		var st: Dictionary = g.get_stats()
		var rec := {
			"floor": fl,
			"def": int(st.get("def", 0)),
			"atk": int(st.get("atk", 0)),
			"hp": int(st.get("hp", 0)),
			"max_hp": int(st.get("max_hp", 0)),
			"mon_count": mons.size(),
			"mon_atks": mons,
		}
		var r := _clear_floor()
		rec["cleared"] = (r == "OK")
		print("      [diag] F%d 清完: %s  floor=%d pos=%s" % [fl, r, int(g.get_floor()), str(g.get_player_pos())])
		var st2: Dictionary = g.get_stats()
		rec["def_after"] = int(st2.get("def", 0))
		rec["hp_after"] = int(st2.get("hp", 0))
		rec["max_hp_after"] = int(st2.get("max_hp", 0))
		rows.append(rec)

		if fl == 10:
			_goto_type(T_EXIT)
			break
		_goto_type(T_STAIRS_UP)

	_report()
	return true


## 扫描本层所有怪物的 ATK
func _scan_monsters() -> Array:
	var out: Array = []
	for y in range(11):
		for x in range(11):
			var m: Dictionary = g.get_monster_info(x, y)
			if m.is_empty():
				continue
			out.append(int(m.get("atk", 0)))
	out.sort()
	return out


func _report() -> void:
	print("")
	print("=== 逐层：玩家 DEF vs 本层怪物 ATK ===")
	print("层    玩家DEF   怪ATK区间     零伤害怪/总数   占比   状态")
	print("-------------------------------------------------------------------")

	var broken_floors: Array = []
	var verdict := "OK"

	for rec in rows:
		var fl := int(rec["floor"])
		var pdef := int(rec["def"])
		var atks: Array = rec["mon_atks"]
		if atks.is_empty():
			print("F%-2d  %6d   （本层无怪）" % [fl, pdef])
			continue
		var lo := int(atks[0])
		var hi := int(atks[atks.size() - 1])

		# 统计零伤害怪物（玩家 DEF >= 怪 ATK）
		var zero := 0
		for a in atks:
			if pdef >= int(a):
				zero += 1
		var total := atks.size()
		var pct := 0.0 if total == 0 else float(zero) / float(total)

		var state := "OK"
		if zero == total:
			state = "BROKEN"
		elif zero > 0:
			state = "EDGE"

		print("F%-2d  %6d   %4d~%-4d   %2d/%-2d          %3d%%   %s"
			% [fl, pdef, lo, hi, zero, total, int(pct * 100.0), state])

		# ★ 判据：零伤害怪物占比 > 50% → 该层没压力
		if pct > 0.5:
			broken_floors.append({"floor": fl, "pct": pct, "zero": zero, "total": total})
			if verdict == "OK":
				verdict = "TOO_EASY"

	print("-------------------------------------------------------------------")

	if broken_floors.is_empty():
		print("结论：每层都有超过一半的怪物能对玩家造成伤害，压力健康。")
	else:
		print("结论：以下层「零伤害怪物占比 > 50%」，该层没有实质压力：")
		for b in broken_floors:
			print("   F%-2d  零伤害 %d/%d (%.0f%%)  —— 建议削减该层 G(蓝宝石)/D(大盾)，或提高怪物档次"
				% [int(b["floor"]), int(b["zero"]), int(b["total"]), float(b["pct"]) * 100.0])

	print("")
	print("通关=", bool(g.is_victory()), "  总移动=", moves)
	print("DEFATK_VERDICT=", verdict)
	print("DEFATK_END")


func _brief(st: Dictionary) -> String:
	return "hp=%d/%d atk=%d def=%d gold=%d lv=%d keys=%d/%d/%d" % [
		int(st.get("hp", 0)), int(st.get("max_hp", 0)), int(st.get("atk", 0)),
		int(st.get("def", 0)), int(st.get("gold", 0)), int(st.get("level", 0)),
		int(st.get("key_yellow", 0)), int(st.get("key_blue", 0)), int(st.get("key_red", 0))]


# ---------------------------------------------------------------------------
#  以下是 autoplay 同款贪心策略（保证玩家强度路径与 autoplay 一致）
# ---------------------------------------------------------------------------
func _clear_floor() -> String:
	_spent.clear()
	var guard := 0
	while guard < 400:
		guard += 1
		# 每轮先考虑喝药：背包玩法下药水是屯着的，血低了才喝（最有利玩家模型）。
		# 不调这一步 ⇒ 宝石永远躺在背包里、ATK 冻在 10 ⇒ 本函数误报 OK。
		_drink_if_needed()
		var act := _best_action()
		if act.is_empty():
			# 走投无路时再喝一轮（把屯着的药水喝光）——「最优玩家」不会揣着
			# 一背包药水卡死。只重试一次，喝不出新东西就认输，避免死循环。
			if _drink_all_usable() and guard < 200:
				continue
			return "OK"
		var t: Vector2i = act.cell
		var r := _walk_to(t)
		if r != "OK":
			_spent[t] = true
			if _spent.size() > 12:
				return "反复走不到目标"
			continue
		var ti: Dictionary = g.get_tile_info(t.x, t.y)
		var tt := int(ti.get("type", -1))
		if tt != 0 and not _made_progress(t, tt):
			_spent[t] = true
		moves += 1
	return "超时"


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
	if g == null or not g.has_method("get_bag_info"):
		return false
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
	if g == null or not g.has_method("get_bag_info"):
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


## 该格是否还值得再去一次
## 注意：调用方是在**走过去之后**再读该格类型，所以这里收到非空格子
## 就意味着「上一次踩它没把格子清掉」= 没有进展。
func _made_progress(cell: Vector2i, t: int) -> bool:
	if t == T_MONSTER:
		return true
	if t >= 4 and t <= 6:
		return false
	# 背包玩法后 10/11/12/13/18/19 是「进背包」类，踩完应变空；
	# 还在 = 背包满 ⇒ 没进展，标掉防死循环。
	if t in [10, 11, 12, 13, 18, 19]:
		return false
	return true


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
	# 先结算背包里的纯增益道具：宝石/大剑/大盾会直接改变 atk/def，
	# 下面那条 `(hp - dmg) * 4 < max_hp` 的过滤器必须基于**最新**属性算，
	# 否则会把本来打得过的怪判成「付不起」。这是本探针最致命的那个洞。
	_use_growth_items()
	# 血线太低时也顺手喝一口，让「能不能打」的判断基于真实可用的血量。
	var _st_pre: Dictionary = g.get_stats()
	if int(_st_pre.get("hp", 0)) * 1 < int(_st_pre.get("max_hp", 1)) * T_POTION_LOW:
		_drink_if_needed()
	var start: Vector2i = g.get_player_pos()
	var q: Array = [start]
	var dist := {start: 0}
	var best := {}
	var head := 0
	while head < q.size():
		var cur: Vector2i = q[head]
		head += 1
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
					if (int(st.get("hp", 1)) - dmg) * 4 < int(st.get("max_hp", 1)):
						if not _is_chokepoint(n):
							continue
					return {"cell": n, "dist": dist[n]}
				elif t >= 4 and t <= 6:
					var st2: Dictionary = g.get_stats()
					var need := ""
					if t == 4:
						need = "key_yellow"
					elif t == 5:
						need = "key_blue"
					else:
						need = "key_red"
					if int(st2.get(need, 0)) <= 0:
						continue
					return {"cell": n, "dist": dist[n]}
	return best


func _goto_type(tile_type: int) -> String:
	for y in range(11):
		for x in range(11):
			var ti: Dictionary = g.get_tile_info(x, y)
			if int(ti.get("type", -1)) == tile_type:
				return _walk_to(Vector2i(x, y))
	return "没找到 type=%d" % tile_type


func _walk_to(target: Vector2i) -> String:
	var start: Vector2i = g.get_player_pos()
	if start == target:
		return "ALREADY"
	var q: Array = [start]
	var prev := {start: start}
	var found := false
	var head := 0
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
		var ti: Dictionary = g.get_tile_info(step.x, step.y)
		if int(ti.get("type", -1)) == T_MONSTER:
			var res := _attack(step)
			if res != "OK":
				return res
			continue
		var r: Dictionary = g.try_move(dv.x, dv.y)
		var ty := String(r.get("type", "none"))
		if ty in ["blocked", "door_locked", "combat_lose", "none"]:
			return "被挡(%s)@%s" % [ty, step]
		if bool(g.is_game_over()):
			return "死亡"
	return "OK"


func _attack(mon_cell: Vector2i) -> String:
	var beg: Dictionary = g.begin_combat()
	if String(beg.get("type", "")) != "combat_begin":
		return "开战失败"
	for i in range(80):
		var st: Dictionary = g.combat_strike()
		if String(st.get("type", "")) != "combat_strike":
			break
		if bool(st.get("killed", false)):
			break
		if bool(g.is_game_over()):
			return "死亡"
	var fin: Dictionary = g.end_combat()
	if String(fin.get("type", "")) == "game_over":
		return "死亡"
	return "OK"
