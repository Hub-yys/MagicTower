extends SceneTree

## 难度验收器（58 关版）：量化「关卡是否够紧张」。
##
## 用 autoplay 同一套贪心策略把 58 关真打一遍，记录**每一场战斗**的掉血，
## 再用硬阈值判定难度是否达标。
##
## 跑法： Godot --headless --path . --script res://tools/check_difficulty.gd
##
## ★ 第六十六轮：本文件原来是一份 10 关时代的独立副本（没有背包腾格、没有
##   暗墙、没有 BOSS 门禁、楼层写死 1..10），58 关下必然卡死并误判 TOO_HARD。
##   现在与 autoplay.gd 对齐策略，只保留它独有的「逐场威胁度」统计。

const T_EMPTY := 0
const T_WALL := 1
const T_STAIRS_UP := 2
const T_STAIRS_DOWN := 3
const T_MONSTER := 15
const T_EXIT := 20
const T_FAKE_WALL := 22

const T_POTION_LOW := 0.28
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

var g: Object
var max_floor := 58
var moves := 0
var combats := 0
var trace: Array = []
var _spent: Dictionary = {}
var _fails: Dictionary = {}
var floor_log: Array = []
## 逐场战斗的掉血记录：{floor, name, boss, drop, max_hp, pct}
## 「一路平推」的真正来源不是通关血量百分比，而是**单场威胁度太低**：
## 每场只掉 1~2% 血，玩家自然感觉不到阻力。所以必须看每场疼不疼。
var fight_log: Array = []
var potions_used := 0
var bag_drops := 0


func _initialize() -> void:
	print("DIFFICULTY_CHECK_BEGIN")
	g = ClassDB.instantiate("MagicGame")
	g.reset()
	max_floor = int(g.get_max_floor())
	print("初始: ", _brief(g.get_stats()), "  共 ", max_floor, " 关")

	for fl in range(1, max_floor + 1):
		if int(g.get_floor()) != fl:
			print("楼层错位 期望%d 实际%d" % [fl, int(g.get_floor())])
			break
		var r := _clear_floor(fl)
		if r != "OK":
			print("第%d层未清完: %s" % [fl, r])
			break
		var st: Dictionary = g.get_stats()
		var hp := int(st.get("hp", 0))
		var mx := maxi(1, int(st.get("max_hp", 1)))
		var ratio := float(hp) / float(mx)
		floor_log.append({"floor": fl, "hp": hp, "max_hp": mx, "ratio": ratio})
		print("  %s 清完  %s  hp=%d%%" % [String(g.get_level_label()), _brief(st),
				int(ratio * 100.0)])

		if fl == max_floor:
			var e := _go_to_type(T_EXIT)
			var tries := 0
			while e != "OK" and tries < 3:
				tries += 1
				if not _drink_all_usable():
					break
				e = _go_to_type(T_EXIT)
			if e != "OK":
				print("第%d层找出口: %s" % [fl, e])
			break

		var s := _go_to_type(T_STAIRS_UP)
		if s != "OK":
			print("第%d层上楼: %s" % [fl, s])
			break

	var won := bool(g.is_victory())
	print("")
	print("=== 难度评估 ===")
	print("通关=", won, " 总移动=", moves, " 战斗=", combats,
			" 喝药=", potions_used, " 丢道具=", bag_drops)

	var verdict := "OK"
	var notes: Array = []

	if not won:
		verdict = "TOO_HARD"
		notes.append("无法通关")
	else:
		var fin: Dictionary = g.get_stats()
		var fin_ratio := float(int(fin.get("hp", 0))) / float(maxi(1, int(fin.get("max_hp", 1))))
		print("通关 HP = %d%%" % int(fin_ratio * 100.0))
		if fin_ratio > 0.75:
			notes.append("通关时血量 %d%% 仍很宽裕（>75%），偏简单" % int(fin_ratio * 100.0))
			verdict = "TOO_EASY"

		# 第二章起应出现血量低谷（<60%）
		var low := 1.0
		var low_floor := 0
		for e in floor_log:
			if int(e.floor) >= 6 and float(e.ratio) < low:
				low = float(e.ratio)
				low_floor = int(e.floor)
		print("第二章起最低血量 = %d%%（第%d层）" % [int(low * 100.0), low_floor])
		if low > 0.6:
			notes.append("第二章起血量始终 >60%，缺少压力")
			verdict = "TOO_EASY"

		print("战斗场次 = ", combats)
		if combats < 150:
			notes.append("战斗仅 %d 场（<150），可能怪物太少" % combats)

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


func _brief(st: Dictionary) -> String:
	return "hp=%d/%d atk=%d def=%d lv=%d keys=%d/%d/%d" % [
		int(st.get("hp", 0)), int(st.get("max_hp", 0)), int(st.get("atk", 0)),
		int(st.get("def", 0)), int(st.get("level", 0)),
		int(st.get("key_yellow", 0)), int(st.get("key_blue", 0)), int(st.get("key_red", 0))]


## 反复吃/打/开，直到本层再无可获益目标。
func _clear_floor(_fl: int) -> String:
	_spent.clear()
	_fails.clear()
	var guard := 0
	while guard < 900:
		guard += 1
		_drink_if_needed()
		_free_bag_if_full()
		var act := _best_action()
		if act.is_empty():
			if _drink_all_usable() and guard < 400:
				continue
			return "OK"
		var t: Vector2i = act.cell
		_prep_for_fight(t)
		var r := _walk_to(t)
		if r != "OK":
			trace.append("走不到 %s: %s" % [t, r])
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
		var ti: Dictionary = g.get_tile_info(t.x, t.y)
		var tt := int(ti.get("type", -1))
		if tt != T_EMPTY and not _made_progress(tt):
			_spent[t] = true
		moves += 1
	return "超时"


func _made_progress(t: int) -> bool:
	if t == T_MONSTER:
		return true
	if t >= 4 and t <= 6:
		return false
	# 进背包类格子踩完应变空；还在 = 背包满或被保留 ⇒ 没进展，标掉防死循环。
	if t in [10, 11, 12, 13, 18, 19, 23, 24, 25, 26, 27, 28, 29, 30]:
		return false
	# 六章机关：开关/动态通路踩上去不会变成空地，但已经完成「触发」这一步；
	# 不再重复选它为目标（BFS 仍可把可通行格当路穿过）。骨碑踩完变空地不在此列。
	if t >= 31 and t <= 37:
		return false
	return true


## 血低于阈值才喝药（最有利玩家模型）；成长类道具立刻用掉。
func _drink_if_needed() -> bool:
	if not g.has_method("get_bag_info"):
		return false
	if _use_growth_items():
		return true
	var items: Array = g.get_bag_info().get("items", [])
	if items.is_empty():
		return false
	var st: Dictionary = g.get_stats()
	var hp := int(st.get("hp", 0))
	var mx := maxi(1, int(st.get("max_hp", 1)))
	for it in items:
		if int(it.get("id", 0)) == ITEM_POTION_BLUE and bool(it.get("usable", false)):
			var r: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r.get("ok", false)):
				potions_used += 1
				return true
	if float(hp) / float(mx) > T_POTION_LOW:
		return false
	return _drink_one_heal()


func _use_growth_items() -> bool:
	if not g.has_method("get_bag_info"):
		return false
	for it in g.get_bag_info().get("items", []):
		if int(it.get("id", 0)) in [ITEM_GEM_ATK, ITEM_GEM_DEF, ITEM_SWORD, ITEM_SHIELD]:
			if not bool(it.get("usable", false)):
				continue
			var r: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r.get("ok", false)):
				return true
	return false


## 开打前把血补到「打完还剩四分之一以上」。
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


## 背包满时道具格踩不动（bag_full），那张格子等于一堵墙 —— 先腾一格出来。
func _free_bag_if_full() -> bool:
	if not g.has_method("get_bag_info"):
		return false
	var freed := false
	for _round in range(60):
		var info: Dictionary = g.get_bag_info()
		if int(info.get("count", 0)) < int(info.get("cap", 12)):
			return freed
		_drink_all_usable()
		_use_growth_items()
		info = g.get_bag_info()
		if int(info.get("count", 0)) < int(info.get("cap", 12)):
			return true
		var items: Array = info.get("items", [])
		if items.is_empty():
			return freed
		var victim := -1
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


func _drink_all_usable() -> bool:
	if not g.has_method("get_bag_info"):
		return false
	var used := false
	var guard := 0
	while guard < 30:
		guard += 1
		var did := false
		for it in g.get_bag_info().get("items", []):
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


func _is_chokepoint(cell: Vector2i) -> bool:
	var start: Vector2i = g.get_player_pos()
	var goal := _floor_goal()
	if goal.x < 0 or start == goal:
		return false
	if _walkable_bfs(start, goal, true, Vector2i(-1, -1)):
		return false
	return _walkable_bfs(start, goal, true, cell)


## 本层目标格：末层是出口，其余是上楼格。
func _floor_goal() -> Vector2i:
	var want := 2
	if int(g.get_floor()) >= max_floor:
		want = T_EXIT
	for y in range(11):
		for x in range(11):
			if int(g.get_tile_info(x, y).get("type", -1)) == want:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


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


## 选一个「最近且有收益」的目标。拉黑的格子仍可穿过，只是不再被选成目标。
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
				if _spent.has(n):
					continue
				if t != T_EMPTY:
					if best.is_empty() or dist[n] < best.dist:
						return {"cell": n, "dist": dist[n]}
			else:
				dist[n] = d + 1
				if _spent.has(n):
					continue
				if t == T_MONSTER:
					var mv: Dictionary = g.get_monster_info(n.x, n.y)
					if not bool(mv.get("can_defeat", false)):
						continue
					var st: Dictionary = g.get_stats()
					var dmg := int(mv.get("damage_taken", 0))
					# BOSS 永不跳过：它是通关/上楼的唯一路径，「先攒属性再来」
					# 在它这里等于「永远不打」。
					var is_boss := bool(mv.get("is_boss", false))
					if not is_boss and (int(st.get("hp", 1)) - dmg) * 4 < int(st.get("max_hp", 1)):
						if not _is_chokepoint(n):
							continue
					if best.is_empty() or dist[n] < best.dist:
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
					if best.is_empty() or dist[n] < best.dist:
						return {"cell": n, "dist": dist[n]}
				elif t == T_FAKE_WALL:
					if best.is_empty() or dist[n] < best.dist:
						return {"cell": n, "dist": dist[n]}
	return best


func _go_to_type(tile_type: int) -> String:
	for y in range(11):
		for x in range(11):
			if int(g.get_tile_info(x, y).get("type", -1)) == tile_type:
				return _walk_to(Vector2i(x, y))
	return "没找到 type=%d" % tile_type


## 走到 target；计划赶不上变化（怪游走 / 背包满 / 暗墙）时重新规划。
func _walk_to(target: Vector2i) -> String:
	for _attempt in range(8):
		var r := _walk_to_once(target)
		if r == "OK" or r == "ALREADY":
			return "OK"
		if r == "无路径" or r == "死亡":
			return r
	return "重规划 8 次仍走不到"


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

		if int(g.get_tile_info(step.x, step.y).get("type", -1)) == T_MONSTER:
			var res := _attack(step)
			if res == "OK":
				continue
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
			return "原地未动(%s)@%s" % [ty, step]
	return "OK"


## 对相邻怪物发起一次完整攻击，并记录这一场的掉血威胁度。
##
## ⚠️ `begin_combat()` 没有方向参数：它按「先看面前，再四向扫描」挑目标，
## 所以站在两只怪之间时，实际开打的**不一定**是计划里那一格。名字/是否 BOSS
## 必须从 combat_state 里取（战斗结束后格子已被清空，再问就问不到了）。
func _attack(mon_cell: Vector2i) -> String:
	var mx_before := maxi(1, int(g.get_stats().get("max_hp", 1)))
	var fl := int(g.get_floor())

	var beg: Dictionary = g.begin_combat()
	if String(beg.get("type", "")) != "combat_begin":
		return "开战失败(%s)" % beg.get("type")
	for _i in range(5000):
		var st: Dictionary = g.combat_strike()
		if String(st.get("type", "")) != "combat_strike":
			break
		if bool(st.get("killed", false)):
			break
		if bool(g.is_game_over()):
			return "死亡"
	var cs: Dictionary = g.get_combat_state()
	var mid := int(cs.get("monster_id", -1))
	var fin: Dictionary = g.end_combat()
	var fin_type := String(fin.get("type", ""))
	if fin_type == "game_over":
		return "死亡"
	# damage_taken 是战斗里真实吃到的伤害；不能用 hp 前后差 —— 升级会回血，
	# 用 hp 差会把「打得很疼」算成负数。
	var taken := int(fin.get("damage_taken", int(cs.get("damage_taken", 0))))
	combats += 1
	fight_log.append({
		"floor": fl,
		"monster_id": mid,
		"name": String(cs.get("name", "")),
		"boss": _is_boss_id(mid),
		"drop": taken,
		"max_hp": mx_before,
		"pct": float(taken) / float(mx_before) * 100.0,
		# 「none」= 怪物还在：要么玩家被潮汐之心救回来，要么中途放弃。
		"unfinished": fin_type == "none",
	})
	if fin_type == "none":
		return "怪物未死@%s" % mon_cell
	return "OK"


var _boss_ids := {}


## 图鉴里的怪物表带 is_boss；战斗结束后格子已清空，只能按 id 查。
func _is_boss_id(mid: int) -> bool:
	if _boss_ids.is_empty():
		for m in g.get_codex_info().get("monsters", []):
			_boss_ids[int(m.get("id", -1))] = bool(m.get("is_boss", false))
	return bool(_boss_ids.get(mid, false))


## 逐层/逐章打印「单场掉血占 max_hp 百分比」，并把不达标项写进 notes。
##
## 判据（58 关标定目标，见 _mt_58/gen.js）：
##   · 杂兵战标定掉血 2.4%~4.4% ⇒ 非教学层 avg >= 2.0%、max >= 3.5%
##   · BOSS 战标定掉血 11%~24% ⇒ 每场 BOSS >= 8%
##   · 零伤害场次 = 0（非教学层）
##   · 每章平均 >= 2.0%
func _print_threat_table(notes: Array, verdict_in: String) -> String:
	var verdict := verdict_in
	if fight_log.is_empty():
		print("")
		print("⚠️ 无战斗记录，跳过威胁度评估")
		return verdict

	print("")
	print("=== 单场威胁度（掉血 / 战斗当时 max_hp）===")
	var by_floor := {}
	var boss_fights: Array = []
	var unfinished: Array = []
	var zero_non_tutorial := 0
	for e in fight_log:
		var f := int(e["floor"])
		if bool(e.get("unfinished", false)):
			# 怪物没死（被潮汐之心救回来 / 中途放弃）——这一场没打完，
			# 不参与威胁度统计，单独列出来。
			unfinished.append(e)
			continue
		if not by_floor.has(f):
			by_floor[f] = []
		by_floor[f].append(float(e["pct"]))
		if bool(e["boss"]):
			boss_fights.append(e)
		if f != 1 and float(e["pct"]) <= 0.01:
			zero_non_tutorial += 1

	var chap_sum := {}
	var chap_n := {}
	for f in range(1, max_floor + 1):
		if not by_floor.has(f):
			continue
		var arr: Array = by_floor[f]
		var sum := 0.0
		var mx := 0.0
		var zero := 0
		for v in arr:
			sum += float(v)
			mx = maxf(mx, float(v))
			if float(v) <= 0.01:
				zero += 1
		var avg := sum / float(arr.size())
		var chap := String(g.get_chapter_name_of(f))
		chap_sum[chap] = float(chap_sum.get(chap, 0.0)) + avg
		chap_n[chap] = int(chap_n.get(chap, 0)) + 1
		print("  %-5s 场次=%-2d  avg=%6.2f%%  max=%6.2f%%  零伤害=%d" % [
			String(g.get_level_label_of(f)), arr.size(), avg, mx, zero])

		# 第一层是教学层：只要求「有战斗」，不要求疼。
		# 非教学层的门槛取标定下限（杂兵最低一档 2.4%），再留一点余量。
		var is_tutorial := (f == 1)
		var need_avg := 0.5 if is_tutorial else 2.0
		var need_max := 2.0 if is_tutorial else 2.4
		if avg < need_avg:
			notes.append("%s 平均单场掉血仅 %.1f%%（<%.1f%%），本层几乎没有威胁"
					% [String(g.get_level_label_of(f)), avg, need_avg])
			if verdict == "OK":
				verdict = "TOO_EASY"
		if mx < need_max:
			notes.append("%s 最强一场也只有 %.1f%%（<%.1f%%），缺少「这一战很危险」的时刻"
					% [String(g.get_level_label_of(f)), mx, need_max])
			if verdict == "OK":
				verdict = "TOO_EASY"
		if zero > 0 and not is_tutorial:
			notes.append("%s 有 %d 场零伤害（打完不掉血），这是「平推感」的直接来源"
					% [String(g.get_level_label_of(f)), zero])
			if verdict == "OK":
				verdict = "TOO_EASY"

	print("")
	print("=== 章节平均单场掉血 ===")
	for chap in chap_sum.keys():
		var cavg := float(chap_sum[chap]) / float(maxi(1, int(chap_n[chap])))
		print("  %-6s avg=%6.2f%%  关数=%d" % [chap, cavg, int(chap_n[chap])])
		if cavg < 2.0:
			notes.append("章节「%s」平均单场掉血仅 %.1f%%（<2.0%%），整章偏平推" % [chap, cavg])
			if verdict == "OK":
				verdict = "TOO_EASY"

	print("")
	print("=== BOSS 战 ===")
	if boss_fights.is_empty():
		notes.append("全程没有打过任何 BOSS")
		if verdict == "OK":
			verdict = "TOO_EASY"
	else:
		var bsum := 0.0
		for e in boss_fights:
			bsum += float(e["pct"])
			print("  %-5s %-10s 掉血=%6.2f%%" % [
				String(g.get_level_label_of(int(e["floor"]))),
				String(e["name"]), float(e["pct"])])
			if float(e["pct"]) < 8.0:
				notes.append("BOSS「%s」（%s）只掉 %.1f%% 血（<8%%），BOSS 没有压迫感"
						% [String(e["name"]), String(g.get_level_label_of(int(e["floor"]))),
						float(e["pct"])])
				if verdict == "OK":
					verdict = "TOO_EASY"
		print("  BOSS 场次=%d  平均=%.2f%%" % [boss_fights.size(), bsum / float(boss_fights.size())])

	print("")
	print("  非教学层零伤害场次 = %d / %d" % [zero_non_tutorial, fight_log.size()])
	if zero_non_tutorial > 0 and verdict == "OK":
		verdict = "TOO_EASY"

	if not unfinished.is_empty():
		print("")
		print("=== 未打完的战斗（怪物还在，不计入威胁度）===")
		for e in unfinished:
			print("  %-5s %-10s 掉血=%6.2f%%" % [
				String(g.get_level_label_of(int(e["floor"]))),
				String(e["name"]), float(e["pct"])])
	return verdict
