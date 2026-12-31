extends SceneTree

## Lead 终极验证：驱动**真实 C++ API** 从第 1 层打到通关。
## 策略：反复 BFS 找「最近的可获益目标」（可走到的道具/能打的怪/能开的门），
## 走过去吃/打/开，直到本层再无收益，再上楼。
## 跑法： Godot --headless --path . --script res://_lead_autoplay.gd

const T_EMPTY := 0
const T_WALL := 1
const T_STAIRS_UP := 2
const T_STAIRS_DOWN := 3
const T_MONSTER := 15
const T_EXIT := 20
const T_FAKE_WALL := 22

## 每关进场时的玩家属性。怪物数值标定（_mt_58/gen.js）要拿它当输入：
## 「这一关的怪打不打得过、掉多少血」取决于玩家**进这一关时**有多强。
var _trace: Array = []

var g: Object
var moves := 0
var combats := 0
var trace: Array = []
## 本层已尝试过但「没产生收益」的格子（例如满血时的红药水会被保留，
## 不能反复去踩，否则会死循环）。
var _spent: Dictionary = {}
## 每个格子连续「计划赶不上变化」的次数（怪游走 / 背包满 / 暗墙）。
var _fails: Dictionary = {}

## ---- 背包玩法（用户 m16576 第 3 条）----
## 背包上线后 `p/P/g/G/A/D` 六种格子不再「踩到立刻生效」，而是进背包等着用。
## 这意味着「最有利玩家模型」变了：**药水是可选资源，可以屯**。
## 本探针（和 check_difficulty.gd）必须模拟这个模型，否则会误判为「打不过」。
const T_POTION_LOW := 0.28   ## 血量低于此比例才喝药（屯到快死才喝，最有利模型）
const ITEM_ELIXIR := 3
const ITEM_POTION_RED := 1
const ITEM_POTION_BLUE := 2
const ITEM_GEM_ATK := 4
const ITEM_GEM_DEF := 5
const ITEM_SWORD := 6
const ITEM_SHIELD := 7
const ITEM_BOMB := 8
const ITEM_REVIVE := 9
const ITEM_SCROLL_TP := 10
const ITEM_UP_FIRST := 11
const ITEM_UP_LAST := 15
var potions_used := 0
## 因背包满而丢掉的道具件数（升阶材料最先丢）。
var bag_drops := 0


func _initialize() -> void:
	print("AUTOPLAY_BEGIN")
	g = ClassDB.instantiate("MagicGame")
	g.reset()

	# 排查用：MT_START_SAVE 指向一份存档时，从那一关接着打（省掉前 40 关的
	# 重复跑）。正常回归不设这个变量，从第 1 关开始。
	var start_floor := 1
	var start_save := OS.get_environment("MT_START_SAVE")
	if start_save != "" and g.load_game(start_save):
		start_floor = int(g.get_floor())
		print("从存档起步: ", start_save, " 层=", start_floor)
	print("初始: ", _brief(g.get_stats()))

	var max_floor := int(g.get_max_floor())
	for fl in range(start_floor, max_floor + 1):
		if int(g.get_floor()) != fl:
			_fail("楼层错位 期望%d 实际%d" % [fl, int(g.get_floor())])
			return
		_record_entry(fl)
		var r := _clear_floor(fl)
		if r != "OK":
			_fail("第%d层: %s" % [fl, r])
			return
		print("  第%d层清完  %s" % [fl, _brief(g.get_stats())])

		if fl == max_floor:
			var e := _go_to_type(T_EXIT)
			# 出口 E 的三面都是墙，唯一的入口就是最终 BOSS 本身 —— 打不过它时
			# BFS 直接「无路径」。此时的正确做法不是放弃，而是把屯着的药水
			# 全喝掉再打一次（背包玩法让「屯药」成为可能，探针必须会用）。
			var tries := 0
			while e != "OK" and tries < 3:
				tries += 1
				if not _drink_all_usable():
					break
				e = _go_to_type(T_EXIT)
			if e != "OK":
				_fail("第%d层找出口: %s" % [fl, e])
				return
			break

		var s := _go_to_type(T_STAIRS_UP)
		if s != "OK":
			_fail("第%d层上楼: %s" % [fl, s])
			return

	_dump_trace()

	var st: Dictionary = g.get_stats()
	print("通关属性: ", st)
	print("is_victory=", g.is_victory(), " 总移动=", moves, " 战斗=", combats,
			" 喝药=", potions_used, " 丢道具=", bag_drops)
	if bool(g.is_victory()):
		print("AUTOPLAY_RESULT=PASS")
	else:
		print("AUTOPLAY_RESULT=FAIL reason=is_victory false")
	quit()


## 记录进这一关时的玩家属性（标定用的输入）。
func _record_entry(fl: int) -> void:
	var st: Dictionary = g.get_stats()
	_trace.append({
		"level": fl,
		"atk": int(st.get("atk", 0)),
		"def": int(st.get("def", 0)),
		"max_hp": int(st.get("max_hp", 0)),
		"hp": int(st.get("hp", 0)),
		"gold": int(st.get("gold", 0)),
		"player_level": int(st.get("level", 1)),
	})


## 把 trace 写到 MT_TRACE_OUT 指定的路径（没设环境变量就不写）。
## 标定脚本 gen.js 读它来反推怪物数值；探针本身不依赖它。
func _dump_trace() -> void:
	var out := OS.get_environment("MT_TRACE_OUT")
	if out == "":
		return
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f == null:
		print("  （写不出 trace：%s）" % out)
		return
	f.store_string(JSON.stringify(_trace))
	f.close()
	print("  trace 已写入 ", out)


## 排查用：只在 MT_DEBUG_FLOOR 指向当前层时打印。默认完全静默。
func _dbg(msg: String) -> void:
	if OS.get_environment("MT_DEBUG_FLOOR") == str(int(g.get_floor())):
		print("    [dbg] ", msg)


func _brief(st: Dictionary) -> String:
	return "hp=%d/%d atk=%d def=%d gold=%d lv=%d keys=%d/%d/%d" % [
		int(st.get("hp", 0)), int(st.get("max_hp", 0)), int(st.get("atk", 0)),
		int(st.get("def", 0)), int(st.get("gold", 0)), int(st.get("level", 0)),
		int(st.get("key_yellow", 0)), int(st.get("key_blue", 0)), int(st.get("key_red", 0))]


func _fail(msg: String) -> void:
	print("AUTOPLAY_RESULT=FAIL reason=", msg)
	print("停在: ", _brief(g.get_stats()), " 层=", int(g.get_floor()))
	_dbg_dump()
	# 失败时的 trace 同样要落盘：标定要看的正是「卡在哪一关、当时多强」。
	_dump_trace()
	quit()


## 排查用：打印当前层的格子与可达区域（只在 MT_DEBUG_FLOOR 命中时）。
func _dbg_dump() -> void:
	if OS.get_environment("MT_DEBUG_FLOOR") != str(int(g.get_floor())):
		return
	print("--- 当前层地图（类型+是否可走）---")
	for y in range(11):
		var line := ""
		for x in range(11):
			var ti: Dictionary = g.get_tile_info(x, y)
			line += "%2d%s " % [int(ti.get("type", -1)),
					"w" if bool(ti.get("walkable", false)) else "-"]
		print(line)
	var start: Vector2i = g.get_player_pos()
	var seen := {start: true}
	var q: Array = [start]
	while not q.is_empty():
		var cur: Vector2i = q.pop_front()
		for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n: Vector2i = cur + d
			if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11 or seen.has(n):
				continue
			if not bool(g.get_tile_info(n.x, n.y).get("walkable", false)):
				continue
			seen[n] = true
			q.push_back(n)
	print("玩家=", start, " 可达格数=", seen.size())
	print("--- 怪物 ---")
	for y in range(11):
		for x in range(11):
			var mi: Dictionary = g.get_monster_info(x, y)
			if mi.is_empty():
				continue
			print("  (%d,%d) %s hp=%d atk=%d can_defeat=%s dmg=%d boss=%s" % [
				x, y, String(mi.get("name", "")), int(mi.get("hp", 0)),
				int(mi.get("atk", 0)), str(mi.get("can_defeat", false)),
				int(mi.get("damage_taken", 0)), str(mi.get("is_boss", false))])


## 反复吃/打/开，直到本层无可获益目标
func _clear_floor(fl: int) -> String:
	_spent.clear()
	_fails.clear()
	var guard := 0
	while guard < 900:
		guard += 1
		# 每轮先考虑喝药：背包玩法下药水是屯着的，血低了才喝（最有利玩家模型）
		_drink_if_needed()
		# 背包满时道具格踩不动（bag_full），那张格子就成了一堵墙 ——
		# 实测 5-8 就是这样把楼梯口整片区域切掉的。先腾一格出来。
		_free_bag_if_full()
		var act := _best_action()
		if act.is_empty():
			# 走投无路时再喝一轮（把屯着的药水喝光）——「最优玩家」不会揣着
			# 一背包药水卡死。只重试一次，喝不出新东西就认输，避免死循环。
			if _drink_all_usable() and guard < 400:
				continue
			return "OK"
		var t: Vector2i = act.cell
		_dbg("目标 %s" % t)
		_prep_for_fight(t)
		var r := _walk_to(t)
		if r != "OK":
			_dbg("  走不到 %s: %s" % [t, r])
			trace.append("走不到 %s: %s" % [t, r])
			# ★ 第六十六轮：**不能一失败就永久拉黑**。
			#   58 关的地图里怪会游走、道具会因背包满而留在原地 ——
			#   一次「计划赶不上变化」就把格子当墙，会把整片区域切掉
			#   （实测 4-12 就是这么把楼梯口那只哨兵判成不可达的）。
			#   结构性的「无路径」才直接拉黑；其它失败攒够 3 次再拉黑。
			if r == "无路径":
				_spent[t] = true
			else:
				var n := int(_fails.get(t, 0)) + 1
				_fails[t] = n
				if n >= 3:
					_spent[t] = true
			if trace.size() > 60:
				return "反复走不到目标，最后: %s" % r
			continue
		_fails.erase(t)
		# 结算后若该格依然是同类「无收益」目标（例如满血的红药水被保留），
		# 标记掉，避免下一轮又选它。
		var ti: Dictionary = g.get_tile_info(t.x, t.y)
		var tt := int(ti.get("type", -1))
		if tt != T_EMPTY and not _made_progress(t, tt):
			_spent[t] = true
		moves += 1
	return "超时"


## 背包玩法：血低于阈值时从背包里喝药。
## 优先级：灵药（回满）> 红药水（+300）。蓝药水是加 max_hp 的，血线健康时也值得喝。
## 返回是否喝了。
func _drink_if_needed() -> bool:
	if not g.has_method("get_bag_info"):
		return false
	# 成长类道具（宝石/大剑/大盾）永远立刻用掉 —— 它们是纯增益，屯着没有任何好处。
	# 不做这一步，玩家 ATK 会一直停在初始值，整局打不动怪（这条踩过）。
	if _use_growth_items():
		return true
	var info: Dictionary = g.get_bag_info()
	var items: Array = info.get("items", [])
	if items.is_empty():
		return false
	var st: Dictionary = g.get_stats()
	var hp := int(st.get("hp", 0))
	var mx := maxi(1, int(st.get("max_hp", 1)))
	var low := float(hp) / float(mx) <= T_POTION_LOW

	# 蓝药水：随时喝（加 max_hp 且回等量血，永远不亏）
	for it in items:
		if int(it.get("id", 0)) == ITEM_POTION_BLUE and bool(it.get("usable", false)):
			var r: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r.get("ok", false)):
				potions_used += 1
				return true

	if not low:
		return false
	# 灵药优先（回满）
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
## 它们不像药水需要等时机 —— 早上手就早受益，屯着只会让战斗变贵。
func _use_growth_items() -> bool:
	if not g.has_method("get_bag_info"):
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


## 开打前先把血补到「打完还剩四分之一以上」。
##
## ★ 第六十六轮：以前只在血量低于 28% 时才喝药，于是打 BOSS 时常常是
##   「血 20% 撞上要掉 28% 的 BOSS」——`can_defeat` 直接是 false，
##   楼梯报「无路径」。真人会在打 BOSS 前把药喝够，探针也得会。
func _prep_for_fight(cell: Vector2i) -> void:
	var mv: Dictionary = g.get_monster_info(cell.x, cell.y)
	if mv.is_empty():
		return
	var dmg := int(mv.get("damage_taken", 0))
	var guard := 0
	while guard < 30:
		guard += 1
		var st: Dictionary = g.get_stats()
		var hp := int(st.get("hp", 0))
		var mx := maxi(1, int(st.get("max_hp", 1)))
		if hp - dmg >= mx / 4:
			return
		if not _drink_one_heal():
			return


## 喝掉一瓶回血道具（灵药优先，其次红药水）。不看血线，调用方自己判断。
func _drink_one_heal() -> bool:
	if not g.has_method("get_bag_info"):
		return false
	var items: Array = g.get_bag_info().get("items", [])
	for want in [ITEM_ELIXIR, ITEM_POTION_RED]:
		for it in items:
			if int(it.get("id", 0)) != want or not bool(it.get("usable", false)):
				continue
			var r: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r.get("ok", false)):
				potions_used += 1
				return true
	return false


## 背包满了就腾出一格：能用的先用掉，仍然满就丢最不值钱的一件。
##
## ★ 第六十六轮：背包满**不是**「这一格拿不到」，而是「这一格变成了墙」——
##   try_move 遇到 bag_full 时人不动、道具留在原地，而道具格 walkable=true，
##   BFS 会把它当通路。于是它挡在咽喉上就把整片区域（连同楼梯）切掉。
##   升阶材料 11..15 既不能用也不会被 use_all_items 吃掉，只会越攒越多，
##   是背包被撑满的主因；探针不做合成，丢它们没有任何损失。
func _free_bag_if_full() -> bool:
	if not g.has_method("get_bag_info"):
		return false
	var freed := false
	for round in range(60):
		var info: Dictionary = g.get_bag_info()
		if int(info.get("count", 0)) < int(info.get("cap", 12)):
			return freed
		# 先把能用的用掉（红蓝药水/灵药/宝石/大剑/大盾）
		_drink_all_usable()
		_use_growth_items()
		info = g.get_bag_info()
		if int(info.get("count", 0)) < int(info.get("cap", 12)):
			return true
		var items: Array = info.get("items", [])
		if items.is_empty():
			return freed
		var victim := -1
		# 丢的优先级：升阶材料 > 炸弹 > 回城卷轴 > 红药水；潮汐之心（被动）绝不丢。
		for want in [ITEM_UP_FIRST, ITEM_BOMB, ITEM_SCROLL_TP, ITEM_POTION_RED]:
			for it in items:
				var iid := int(it.get("id", 0))
				if iid == ITEM_REVIVE:
					continue
				if want == ITEM_UP_FIRST:
					if iid >= ITEM_UP_FIRST and iid <= ITEM_UP_LAST:
						victim = int(it.get("index", -1))
						break
				elif iid == want:
					victim = int(it.get("index", -1))
					break
			if victim >= 0:
				break
		if victim < 0:
			for it in items:
				if int(it.get("id", 0)) != ITEM_REVIVE:
					victim = int(it.get("index", -1))
					break
		if victim < 0:
			return freed
		var r: Dictionary = g.drop_item(victim)
		if not bool(r.get("ok", false)):
			return freed
		bag_drops += 1
		freed = true
	return freed


## 把背包里所有还能用的药水一次喝完（走投无路时的最后一招）。
## 返回是否真的用掉了至少一件。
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
			var iid := int(it.get("id", 0))
			if not iid in [ITEM_POTION_RED, ITEM_POTION_BLUE, ITEM_ELIXIR]:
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
		return true          # 怪物没死说明没打过，但正常不会到这
	if t >= 4 and t <= 6:
		return false         # 门还在 = 没钥匙，别再去
	# 背包玩法（m16576）后 10/11/12/13/18/19 与新增的书页装备 23..30 是「进背包」，
	# 踩完格子应该变空；格子还在只有两种可能：背包满（bag_full）或旧逻辑满血保留。
	# 两种都是「没进展」，标掉避免死循环。
	if t in [10, 11, 12, 13, 18, 19, 23, 24, 25, 26, 27, 28, 29, 30]:
		return false
	# 六章机关：珊瑚/潮汐开关与动态通路踩上去不会消失，但状态已改变；
	# 标成「本次不再选为目标」，BFS 仍可把它当普通可通行格穿过。
	# 骨碑踩完会变空地，不需要列在这里。
	if t >= 31 and t <= 37:
		return false
	return true


## 选一个「最近且获益」的目标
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


## 本层的「目标格」：末层是出口，其余是上楼格。
func _floor_goal() -> Vector2i:
	var want := 2
	if int(g.get_floor()) >= int(g.get_max_floor()):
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
	var best := {}

	while not q.is_empty():
		var cur: Vector2i = q.pop_front()
		var d: int = dist[cur]
		for dd in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n: Vector2i = cur + dd
			if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11:
				continue
			if dist.has(n):
				continue
			var ti: Dictionary = g.get_tile_info(n.x, n.y)
			var t := int(ti.get("type", -1))
			if t == T_WALL or t == T_STAIRS_UP or t == T_STAIRS_DOWN or t == T_EXIT:
				continue

			if bool(ti.get("walkable", false)):
				dist[n] = d + 1
				q.push_back(n)
				# ★ 第六十六轮：拉黑的格子**不再当墙**。
				#   以前 `_spent` 直接 `continue`，等于把「满血时没喝的红药水」
				#   变成一堵墙 —— 它挡在通路上就把整片区域切掉了。
				#   现在：能走就能穿过，只是不会再被选成目标。
				if _spent.has(n):
					continue
				# 走到空格子上时，如果这格本身是可捡的道具，那就是目标
				if t != T_EMPTY:
					if best.is_empty() or dist[n] < best.dist:
						return {"cell": n, "dist": dist[n]}
			else:
				# 怪物 / 门 / 暗墙
				dist[n] = d + 1
				if _spent.has(n):
					continue
				if t == T_MONSTER:
					var mv: Dictionary = g.get_monster_info(n.x, n.y)
					if not bool(mv.get("can_defeat", false)):
						_dbg("  跳过打不过的怪 %s（%s）" % [n, String(mv.get("name", ""))])
						continue
					var st: Dictionary = g.get_stats()
					var dmg := int(mv.get("damage_taken", 0))
					# 保守：打完后至少留 25% 血
					# ★ 卡点怪必打。过滤器本意是「这场很贵，先去攒属性再来」，
					#   前提是「可以延后」。哨兵让「延后」变成「永远打不了」——
					#   怪杵在唯一的割点上，绕过去的唯一办法是通关。
					# ★ 第九十八改：**BOSS 永不跳过**。
					#
					#   下面这条保守判据的本意是"打不起的怪先绕开、攒属性再来"。
					#   但 BOSS 是通关的唯一路径 —— "先攒属性再来"在它这里等于
					#   "永远不打"，楼梯/出口就会一直报"被挡"。
					#   这与第八十轮「哨兵把延后变成永远打不了」是同一类错误：
					#   **判据的前提是"可以延后"，而 BOSS 不可延后。**
					# ★ 第六十六轮：BOSS 不再是固定 id（10 关时代写死 id == 9），
					#   24 个 BOSS 各有各的 id，判据改问 monster_info 的 is_boss。
					var is_boss := bool(mv.get("is_boss", false))
					if not is_boss and (int(st.get("hp", 1)) - dmg) * 4 < int(st.get("max_hp", 1)):
						if not _is_chokepoint(n):
							_dbg("  跳过太贵的怪 %s（dmg=%d）" % [n, dmg])
							continue
					if best.is_empty() or dist[n] < best.dist:
						return {"cell": n, "dist": dist[n]}
				elif t >= 4 and t <= 6:
					# 门：有对应钥匙才去
					var st2: Dictionary = g.get_stats()
					var need := ""
					if t == 4: need = "key_yellow"
					elif t == 5: need = "key_blue"
					else: need = "key_red"
					if int(st2.get(need, 0)) <= 0:
						continue
					if best.is_empty() or dist[n] < best.dist:
						return {"cell": n, "dist": dist[n]}
				elif t == T_FAKE_WALL:
					# ★ 第六十六轮：暗墙也是收益 —— 撞开才有隐藏房间。
					#   以前探针完全无视暗墙，一旦楼梯/道具藏在暗墙后面就永远走不到。
					if best.is_empty() or dist[n] < best.dist:
						return {"cell": n, "dist": dist[n]}
	return best


func _go_to_type(tile_type: int) -> String:
	for y in range(11):
		for x in range(11):
			var ti: Dictionary = g.get_tile_info(x, y)
			if int(ti.get("type", -1)) == tile_type:
				return _walk_to(Vector2i(x, y))
	return "没找到 type=%d" % tile_type


## 走到 target。**计划赶不上变化时重新规划**（最多 8 次）。
##
## ★ 第六十六轮：以前只规划一次，走不通就整条作废。58 关的地图里
##   「计划失效」是常态而不是意外：
##     · 怪会游走 —— 走到它旁边时它已经走了（`begin_combat` 返回 none）；
##     · 背包满 —— 踩道具格人不前进（`bag_full`）；
##     · 暗墙 —— 撞开当回合原地不动（`secret_wall`）。
##   这三种都会让「下一步的位移」不再是单步，于是 `try_move` 报 none，
##   旧代码把它当"被挡"，整层就此卡死。改成重新规划后自然化解。
func _walk_to(target: Vector2i) -> String:
	for attempt in range(8):
		var r := _walk_to_once(target)
		if r == "OK" or r == "ALREADY":
			return "OK"
		# 结构性问题不重试：地图上就是没有路 / 玩家已经死了。
		if r == "无路径" or r == "死亡":
			return r
	return "重规划 8 次仍走不到"


## BFS 到目标并逐格 try_move（中间只走 walkable，最后一步允许结算）。
## 每一步都核对「人真的走到了这一格」，没走到就交给上层重新规划。
func _walk_to_once(target: Vector2i) -> String:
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
		if cur2 == step:
			continue
		var dv: Vector2i = step - cur2
		if absi(dv.x) + absi(dv.y) != 1:
			return "路径失效@%s" % step

		# 怪物格：走路进不去（会 blocked），必须显式发起攻击
		var ti: Dictionary = g.get_tile_info(step.x, step.y)
		if int(ti.get("type", -1)) == T_MONSTER:
			var res := _attack(g, step)
			if res == "OK":
				continue
			# 开战失败 = 身边没有怪（它游走开了）→ 重新规划
			if res.begins_with("开战失败"):
				return "目标移动@%s" % step
			return res

		var r: Dictionary = g.try_move(dv.x, dv.y)
		var ty := String(r.get("type", "none"))
		if ty == "bag_full" and _free_bag_if_full():
			r = g.try_move(dv.x, dv.y)
			ty = String(r.get("type", "none"))
		if ty == "stairs" or ty == "victory":
			return "OK"
		if ty in ["blocked", "door_locked", "combat_lose", "none"]:
			return "被挡(%s)@%s" % [ty, step]
		if bool(g.is_game_over()):
			return "死亡"
		if g.get_player_pos() != step:
			# 背包满 / 暗墙：结算发生了，但人没动 → 重新规划
			return "原地未动(%s)@%s" % [ty, step]
	return "OK"


## 对相邻怪物发起一次完整攻击（逐回合接口）。
func _attack(g, mon_cell: Vector2i) -> String:
	var beg: Dictionary = g.begin_combat()
	if String(beg.get("type", "")) != "combat_begin":
		return "开战失败(%s)" % beg.get("type")

	for i in range(5000):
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
	combats += 1
	return "OK"
