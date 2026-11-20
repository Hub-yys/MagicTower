extends SceneTree

## P2 —— 真实 C++ 逻辑下完整通关 + 胜利界面截图（**窗口模式**）。
##
## 自动玩家说明（**全程不含任何游戏规则计算**）：
##   · 打不打得过 -> 读 get_monster_info().can_defeat（契约 §6 的预测字段）
##   · 走不走得动 / 门开不开 -> 看 try_move() 返回的 type（契约 §8）
##   · 血量/攻击/经验/钥匙 -> 一律读 get_stats()（契约 §4）
##   本文件里没有 atk-def、ceil、exp>=next 之类的任何公式。
##
## 算法：每步 BFS 找最近的可获益目标 -> 走到相邻格 -> try_move 触发交互；
## 本层无收益则上楼，第 10 层上出口。
##
## 用法：Godot --path <项目> --script res://scripts/_dev/_p2_victory.gd

const GameApi = preload("res://scripts/core/game_api.gd")

const T_EMPTY := 0
const T_WALL := 1
const T_STAIRS_UP := 2
const T_STAIRS_DOWN := 3
const T_MONSTER := 15
const T_EXIT := 20

## 背包道具 id（见 docs/BAG_SPEC.md §2）
const ITEM_POTION_RED := 1
const ITEM_POTION_BLUE := 2
const ITEM_ELIXIR := 3
const ITEM_GEM_ATK := 4
const ITEM_GEM_DEF := 5
const ITEM_SWORD := 6
const ITEM_SHIELD := 7

var g: Object = null
var moves := 0
var combats := 0
var _spent: Dictionary = {}


func _initialize() -> void:
	print("=== P2 完整通关验证（真实 C++）===")
	if not ClassDB.class_exists("MagicGame"):
		print("SKIP: C++ 未就绪")
		quit(0)
		return
	g = GameApi.new()
	if not g.is_contract_complete():
		print("SKIP: 契约不完整")
		quit(0)
		return

	g.reset()
	var ok := _auto_play()
	print("PLAY RESULT: ", ok)
	print("final stats = ", g.get_stats())

	await _render()
	quit(0)


# ================================================================ 自动玩家

func _auto_play() -> String:
	for fl in range(1, 11):
		if int(g.get_floor()) != fl:
			return "楼层错位 期望%d 实际%d" % [fl, int(g.get_floor())]
		var r := _clear_floor(fl)
		if r != "OK":
			return "第%d层: %s" % [fl, r]
		print("  第%d层清完  %s" % [fl, _brief(g.get_stats())])
		if fl == 10:
			var e := _go_to_type(T_EXIT)
			if e != "OK":
				return "第10层找出口: %s" % e
			break

		var s := _go_to_type(T_STAIRS_UP)
		if s != "OK":
			return "第%d层上楼: %s" % [fl, s]

	if not bool(g.is_victory()):
		return "is_victory false"
	return "VICTORY moves=%d combats=%d" % [moves, combats]


func _brief(st: Dictionary) -> String:
	return "hp=%d/%d atk=%d def=%d gold=%d lv=%d keys=%d/%d/%d" % [
		int(st.get("hp", 0)), int(st.get("max_hp", 0)), int(st.get("atk", 0)),
		int(st.get("def", 0)), int(st.get("gold", 0)), int(st.get("level", 0)),
		int(st.get("key_yellow", 0)), int(st.get("key_blue", 0)), int(st.get("key_red", 0))]


## 反复吃/打/开，直到本层无可获益目标
func _clear_floor(fl: int) -> String:
	_spent.clear()
	var guard := 0
	while guard < 400:
		guard += 1
		# 背包玩法上线后，道具踩上去只是「进包」，不会立刻生效。
		# 这个自动玩家如果只会走路不会用包，ATK 会永远停在初始值，
		# 最后打不动塔主 —— 先把纯增益道具吃干净，血低了再喝药。
		_drink_if_needed()
		var act := _best_action()
		if act.is_empty():
			# 没有「划算」的目标了。先确认是不是「血量不够所以不敢打」：
			# 把屯着的药水喝光再试一次。还不行就放宽 25% 血线打最后一场
			# ——塔主背后才是出口，不打它这一层永远走不到 E。
			if _drink_all_usable() and guard < 380:
				continue
			act = _best_action(true)
			if act.is_empty():
				return "OK"
		var t: Vector2i = act.cell
		var r := _walk_to(t)
		if r != "OK":
			_spent[t] = true
			if guard > 380:
				return "反复走不到目标: %s" % r
			continue
		var ti: Dictionary = g.get_tile_info(t.x, t.y)
		var tt := int(ti.get("type", -1))
		if tt != T_EMPTY and not _made_progress(t, tt):
			_spent[t] = true
		moves += 1
	return "超时"


## 该格是否还值得再去一次
func _made_progress(cell: Vector2i, t: int) -> bool:
	if t == T_MONSTER:
		return true
	if t >= 4 and t <= 6:
		return false         # 门还在 = 没钥匙，别再去
	if t == 10 or t == 11 or t == 12 or t == 13 or t == 18 or t == 19:
		# 背包玩法：这些格子踩完应该变成空地。还留着 = 背包装不下，别再来。
		return false
	return true


## 吃掉背包里的纯增益道具，血低了再喝药。返回是否真的用掉了一件。
## 与 tools/autoplay.gd、tools/check_difficulty.gd 同一套策略。
func _drink_if_needed() -> bool:
	if not g.has_method("get_bag_info"):
		return false
	var info: Dictionary = g.get_bag_info()
	var items: Array = info.get("items", [])
	if items.is_empty():
		return false
	# 宝石 / 大剑 / 大盾：早上手早受益，屯着只会让战斗变贵。
	for it in items:
		if int(it.get("id", 0)) in [ITEM_GEM_ATK, ITEM_GEM_DEF, ITEM_SWORD, ITEM_SHIELD]:
			if not bool(it.get("usable", false)):
				continue
			var r: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r.get("ok", false)):
				return true
	var st: Dictionary = g.get_stats()
	var hp := int(st.get("hp", 0))
	var mx := maxi(1, int(st.get("max_hp", 1)))
	# 蓝药水随时喝（加 max_hp 并回等量血，永远不亏）。
	for it in items:
		if int(it.get("id", 0)) == ITEM_POTION_BLUE and bool(it.get("usable", false)):
			var r2: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r2.get("ok", false)):
				return true
	if float(hp) / float(mx) > 0.28:
		return false
	for it in items:
		var iid := int(it.get("id", 0))
		if iid in [ITEM_ELIXIR, ITEM_POTION_RED] and bool(it.get("usable", false)):
			var r3: Dictionary = g.use_item(int(it.get("index", 0)))
			if bool(r3.get("ok", false)):
				return true
	return false


## 把背包里的药水全喝掉。走投无路时的最后一招。
func _drink_all_usable() -> bool:
	if not g.has_method("get_bag_info"):
		return false
	for i in range(30):
		var info: Dictionary = g.get_bag_info()
		var used := false
		for it in info.get("items", []):
			var iid := int(it.get("id", 0))
			if iid in [ITEM_POTION_RED, ITEM_ELIXIR, ITEM_POTION_BLUE] and bool(it.get("usable", false)):
				var r: Dictionary = g.use_item(int(it.get("index", 0)))
				if bool(r.get("ok", false)):
					used = true
					break
		if not used:
			break
	return true


## 选一个「最近且获益」的目标。
## reckless=true 时忽略「打完留 25% 血」这条保守线，只要求打得过。
func _best_action(reckless: bool = false) -> Dictionary:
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
			if _spent.has(n):
				continue
			var ti: Dictionary = g.get_tile_info(n.x, n.y)
			var t := int(ti.get("type", -1))
			if t == T_WALL or t == T_STAIRS_UP or t == T_STAIRS_DOWN or t == T_EXIT:
				continue

			if bool(ti.get("walkable", false)):
				dist[n] = d + 1
				q.push_back(n)
				if t != T_EMPTY:
					if best.is_empty() or dist[n] < best.dist:
						return {"cell": n, "dist": dist[n]}
			else:
				dist[n] = d + 1
				if t == T_MONSTER:
					var mv: Dictionary = g.get_monster_info(n.x, n.y)
					if not bool(mv.get("can_defeat", false)):
						continue
					var st: Dictionary = g.get_stats()
					var dmg := int(mv.get("damage_taken", 0))
					# 保守：打完后至少留 25% 血。走投无路时放宽（塔主背后才是出口）。
					if not reckless and (int(st.get("hp", 1)) - dmg) * 4 < int(st.get("max_hp", 1)):
						continue
					if best.is_empty() or dist[n] < best.dist:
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


## BFS 到目标并逐格 try_move（中间只走 walkable，最后一步允许结算）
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

		# 怪物格：走路进不去（会 blocked），必须显式发起攻击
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


## 对相邻怪物发起一次完整攻击（逐回合接口）。
func _attack(mon_cell: Vector2i) -> String:
	var beg: Dictionary = g.begin_combat()
	if String(beg.get("type", "")) != "combat_begin":
		return "开战失败(%s)" % beg.get("type")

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
	combats += 1
	return "OK"


# ================================================================ 截图

func _render() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main_node = scene.instantiate()
	root.add_child(main_node)
	await process_frame
	await process_frame

	# main.gd 的 _ready() 已经 _boot() 过一份全新的 api，这里换成通关后的那一份。
	# 换完必须重新 bind 棋盘 + 全量同步，否则画面还停在第 1 层。
	main_node._api = g
	main_node._running = true
	main_node._board.bind(g)
	main_node._sync_state({})
	main_node._log.replace_all(g.get_log())

	for i in range(20):
		await process_frame
	await create_timer(0.35).timeout
	_save("res://_p2_final.png")

	if not bool(g.is_victory()):
		print("P2_RESULT=NOT_VICTORY")
		return

	main_node._show_end("victory")
	for i in range(40):
		await process_frame
	await create_timer(0.8).timeout
	_save("res://_p2_victory.png")
	print("P2_RESULT=PASS")


func _save(path: String) -> void:
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("saved ", ProjectSettings.globalize_path(path))
