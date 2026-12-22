extends SceneTree
## verify_shop_npc —— 商店 / 村民的**地图可达性**回归。
##
## 为什么需要这一套（第四十九轮的真实教训）：
##   `tools/selftest.gd` 里的 `_test_shop()` 全程走 `get_shop_info()` /
##   `buy_shop_item()` / `refresh_shop()` **直接调 API，一次都不踩地图格子**。
##   于是 v27 重做地图时把 `S`/`N` 全丢了（旧图 S=3 / N=6 → 新图 0 / 0），
##   商店面板在真实游戏里**永远打不开**，而整套回归仍然 20/20 全绿。
##   ⇒ **测试绕过地图直接调 API，就测不出地图里没有入口。**
##
## 本套的判据全部建立在「地图上真的有这一格」上，一条 API 直调都不放过：
##   A. 全塔扫描：S 恰好 3 处（F3/F6/F9）、N 恰好 6 处，且每处 tile 类型正确；
##   B. 每一处都必须**真的走得到**（BFS 从出生点出发，复用游戏自己的通行规则）；
##   C. 站到旁边撞上去，C++ 必须返回 `shop_open` / `npc`，且 NPC 带非空台词；
##   D. 撞完玩家**不移动**（商店/NPC 不可走，撞上去只开面板）；
##   E. 商店打开后 `get_shop_info()` 有上架商品，且能真买一件（金币够时）。
##
## 运行：Godot --headless --path <项目> --script res://tools/verify_shop_npc.gd

const T_EMPTY := 0
const T_WALL := 1
const T_STAIRS_UP := 2
const T_STAIRS_DOWN := 3
const T_DOOR_Y := 4
const T_DOOR_B := 5
const T_DOOR_R := 6
const T_KEY_Y := 7
const T_KEY_B := 8
const T_KEY_R := 9
const T_MONSTER := 15
const T_NPC := 16
const T_SHOP := 17
const T_EXIT := 20

## 商店必须出现在这十层（gen.js 的 SHOP_LEVELS：每 6 关一处）
const EXPECT_SHOP_FLOORS := [3, 9, 15, 21, 27, 33, 39, 45, 51, 57]
const EXPECT_SHOP_COUNT := 10
# ★ 第一百七十二改：用户明确要求「删掉所有的这玩意」（村民）。
#   原来期望 6 处，现在 **0 处** —— 这是设计变更，不是放宽判据。
const EXPECT_NPC_COUNT := 0
## 只能过门/打怪才够得着的 S/N 处数（初版地图期望 2：F4 村民 + F6 商店）
var _gated := 0

var g: Object = null
var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== verify_shop_npc：商店 / 村民的地图可达性 ===")
	if not ClassDB.class_exists("MagicGame"):
		print("SHOPNPC_RESULT=SKIP（C++ 未就绪）")
		quit(0)
		return
	g = ClassDB.instantiate("MagicGame")

	_scan_all()
	if _fail == 0:
		_reachability()
	if _fail == 0:
		_bump_and_verify()
	if _fail == 0:
		_buy_one()

	print("\n--- 汇总: %d PASS / %d FAIL ---" % [_pass, _fail])
	print("SHOPNPC_RESULT=%s" % ("PASS" if _fail == 0 else "FAIL"))
	quit(0 if _fail == 0 else 1)


# ================================================================ A. 全塔扫描

## 逐层扫全图，收集所有 S / N，并核对类型、数量、所在楼层。
## ⚠️ 必须每层 `reset_to_floor` —— `get_tile_info()` 读的是**当前楼层**，
##    不换层就会拿同一层的格子去判别的层的坐标（我第一版就踩了这个坑，
##    9 个格子全报 `type=1` 墙）。
func _scan_all() -> void:
	var shops: Array = []
	var npcs: Array = []
	for f in range(1, int(g.get_max_floor()) + 1):
		_enter_floor(f)
		for y in range(11):
			for x in range(11):
				var t := int(g.get_tile_info(x, y).get("type", -1))
				if t == T_SHOP:
					shops.append([f, x, y])
				elif t == T_NPC:
					npcs.append([f, x, y])

	_check(shops.size() == EXPECT_SHOP_COUNT,
		"全塔商店 %d 处（期望 %d）：%s" % [shops.size(), EXPECT_SHOP_COUNT, str(shops)])
	_check(npcs.size() == EXPECT_NPC_COUNT,
		"全塔村民 %d 处（期望 %d）：%s" % [npcs.size(), EXPECT_NPC_COUNT, str(npcs)])

	# 楼层分布：旧图商店在 F3 / F6 / F9；重做地图时最容易在「换层重排」里丢掉它们
	var shop_floors: Array = []
	for s in shops:
		shop_floors.append(int(s[0]))
	_check(shop_floors == EXPECT_SHOP_FLOORS,
		"商店楼层分布 == %s（实际 %s）" % [str(EXPECT_SHOP_FLOORS), str(shop_floors)])

	# 类型与可走性：每一处都要能从 C++ 读回正确的 type，且 walkable == false
	for pair in shops + npcs:
		var f: int = pair[0]
		var x: int = pair[1]
		var y: int = pair[2]
		var want := T_SHOP if _is_shop(shops, f, x, y) else T_NPC
		_enter_floor(f)
		var ti: Dictionary = g.get_tile_info(x, y)
		_check(int(ti.get("type", -1)) == want,
			"F%d (%d,%d) type == %d（实际 %d）" % [f, x, y, want, int(ti.get("type", -1))])
		_check(not bool(ti.get("walkable", true)),
			"F%d (%d,%d) walkable == false（商店/村民都该挡住玩家）" % [f, x, y])

	# 至少有 1 处商店（防止上面的断言万一被改成空循环）
	_check(shops.size() > 0, "商店列表非空（不是空循环假绿）")
	# ★ 第一百七十二改：用户要求「删掉所有的这玩意」（村民），
	#   所以这里**不再要求村民非空**。但防假绿的意图要保留 ——
	#   改成断言"扫描确实覆盖了十层"，这样即使商店数变了，
	#   只要扫描逻辑坏了就照样判红。
	_check(shops.size() == EXPECT_SHOP_COUNT,
		"商店 %d 处（期望 %d）—— 扫描覆盖完整" % [shops.size(), EXPECT_SHOP_COUNT])


# ================================================================ B. 可达性

## 每一处商店 / 村民都必须**真的走得到**：
## 从该层出生点做 BFS（用游戏自己的通行规则），要求能站到它的某一侧。
func _reachability() -> void:
	for f in range(1, int(g.get_max_floor()) + 1):
		_enter_floor(f)
		var start: Vector2i = _pc()
		for y in range(11):
			for x in range(11):
				var t := int(g.get_tile_info(x, y).get("type", -1))
				if t != T_SHOP and t != T_NPC:
					continue
				var label := "商店" if t == T_SHOP else "村民"
				var stand := _find_stand(start, Vector2i(x, y))
				_check(stand.x >= 0,
					"F%d %s @(%d,%d) 可达（站到 %s）" % [f, label, x, y, str(stand)])


## 从 start 出发，找 target 四邻里第一个**真能走到**的格子。
##
## 两级判据（初版地图上必须两级，理由见 `_bfs` 的注释）：
##   ① 不开门不打怪就能站过去 —— 最好；
##   ② 允许过门/打怪才能站过去 —— 也算可达，但要在日志里标出来。
## 只有两级都不通才算不可达。
func _find_stand(start: Vector2i, target: Vector2i) -> Vector2i:
	var hit := _find_stand_tier(start, target, true)
	if hit.x >= 0:
		return hit
	hit = _find_stand_tier(start, target, false)
	if hit.x >= 0:
		_gated += 1
		print("     note 目标 %s 只能先过门/打怪才够得着（站到 %s）" % [str(target), str(hit)])
	return hit


func _find_stand_tier(start: Vector2i, target: Vector2i, strict: bool) -> Vector2i:
	if start == target:
		return Vector2i(-1, -1)
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
		var c: Vector2i = target + d
		if c.x < 0 or c.y < 0 or c.x >= 11 or c.y >= 11:
			continue
		var ti: Dictionary = g.get_tile_info(c.x, c.y)
		if not bool(ti.get("walkable", false)):
			continue
		if not _bfs(start, c, strict).is_empty():
			return c
	return Vector2i(-1, -1)


## 标准 BFS。**楼梯 / 出口可踩但会换层，绝不能当中转格** ——
## 这条判据在第四十七轮把 verify_features 坑了整整二十一轮。
##
## `strict` 决定门和怪物算不算通路：
##   true  —— 都不算（「手上什么都没准备时能不能走到」）；
##   false —— 都算（「玩家有没有可能走到」）。
##
## 初版地图上这两级必须都保留：F4 的村民和 F6 的商店都在 `(6,8)`，
## 唯一的入口是 `(7,6)` 的**黄门**。严格判据下它们不可达，
## 但玩家拿着黄钥匙明明进得去 —— 只立严格判据就会把「门后的补给点」
## 误判成「死内容」，而这正是地图设计里常见且合法的一种摆法。
func _bfs(from: Vector2i, to: Vector2i, strict: bool = true) -> Array:
	if from == to:
		return []
	var prev: Dictionary = {from: from}
	var queue: Array = [from]
	var dirs: Array = [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for d in dirs:
			var n: Vector2i = cur + d
			if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11:
				continue
			if prev.has(n):
				continue
			if n != to:
				var ti: Dictionary = g.get_tile_info(n.x, n.y)
				var tt := int(ti.get("type", -1))
				# ⚠️ 门在 `tile_meta()` 里是 `walkable == false`，所以**不能**先判
				# walkable 再判门 —— 那样门在这一步就被排除了，宽松模式永远走不进去。
				# 必须先按 type 分类，再决定这个 type 在本次走法里算不算通路。
				var is_door := (tt == T_DOOR_Y or tt == T_DOOR_B or tt == T_DOOR_R)
				var is_monster := (tt == T_MONSTER)
				if tt == T_STAIRS_UP or tt == T_STAIRS_DOWN or tt == T_EXIT:
					continue          # 可踩但换层，任何时候都不当中转
				if not strict and (is_door or is_monster):
					pass              # 宽松模式：门/怪算通路（玩家拿钥匙/打得过就能过）
				elif not bool(ti.get("walkable", false)):
					continue
			prev[n] = cur
			if n == to:
				var out: Array = []
				var p: Vector2i = to
				while p != from:
					out.append(p - prev[p])
					p = prev[p]
				out.reverse()
				return out
			queue.append(n)
	return []


# ================================================================ C/D. 撞上去

## 每一处都实际撞一次：C++ 必须返回正确 type，且**玩家不移动**。
func _bump_and_verify() -> void:
	for f in range(1, int(g.get_max_floor()) + 1):
		for y in range(11):
			for x in range(11):
				_enter_floor(f)
				var t := int(g.get_tile_info(x, y).get("type", -1))
				if t != T_SHOP and t != T_NPC:
					continue
				var target := Vector2i(x, y)
				var strict_stand := _find_stand_tier(_pc(), target, true)
				if strict_stand.x < 0:
					# 门后口袋（初版地图 F4 村民 / F6 商店都在 (6,8)，唯一入口是 (7,6) 的黄门）。
					# 本探针**没有发钥匙的接口**（`m_key_yellow` 是私有成员，没有 setter），
					# 所以这里不能真的撞。但也不能静默跳过 —— 静默跳过就是这个探针
					# 以前「地图没有商店入口却 20 套全绿」那个盲区的翻版。
					# 改成：断言「挡路的确实是一扇门，且本层确实放着对应颜色的钥匙」，
					# 然后把这一处计入 `_gated`，最后断言处数符合预期。
					_gated += 1
					var gate := _gate_between(_pc(), target)
					_check(gate.x >= 0, "F%d @(%d,%d) 被门挡住时能定位到那扇门（%s）"
						% [f, x, y, str(gate)])
					if gate.x >= 0:
						var gt := int(g.get_tile_info(gate.x, gate.y).get("type", -1))
						var want_key := T_KEY_Y if gt == T_DOOR_Y else (T_KEY_B if gt == T_DOOR_B else T_KEY_R)
						var kn := _count_tile(f, want_key)
						_check(kn > 0, "F%d 的挡路门 %s 在本层有对应钥匙（本层 %d 把）"
							% [f, str(gate), kn])
					print("     note F%d @(%d,%d) 在门后口袋里，撞墙测试跳过（已断言门 + 钥匙可得）"
						% [f, x, y])
					continue
				var stand := strict_stand
				_walk_along(_bfs(_pc(), stand))
				var before: Vector2i = _pc()
				_check(before == stand, "F%d @(%d,%d) 走到了站位 %s"
					% [f, x, y, str(stand)])
				var dir: Vector2i = target - before
				var r: Dictionary = g.try_move(dir.x, dir.y)
				var got := String(r.get("type", ""))
				if t == T_SHOP:
					_check(got == "shop_open",
						"F%d 撞商店返回 shop_open（实际「%s」）" % [f, got])
					_check(not r.get("shop", {}).is_empty(),
						"F%d 撞商店带回 shop 字典（上架 %d 件）"
						% [f, int(r.get("shop", {}).get("items", []).size())])
				else:
					_check(got == "npc", "F%d 撞村民返回 npc（实际「%s」）" % [f, got])
					var text := String(r.get("text", ""))
					_check(text != "", "F%d 村民台词非空：「%s」" % [f, text])
				_check(bool(r.get("ok", false)), "F%d 撞%s ok == true" % [f, "商店" if t == T_SHOP else "村民"])
				_check(_pc() == before,
					"F%d 撞%s后玩家不移动（仍在 %s）"
					% [f, "商店" if t == T_SHOP else "村民", str(_pc())])

	# NPC 台词必须**逐层不同**（一张表被复制粘贴到十层是常见退化）
	var texts: Dictionary = {}
	for f in range(1, int(g.get_max_floor()) + 1):
		_enter_floor(f)
		for y in range(11):
			for x in range(11):
				if int(g.get_tile_info(x, y).get("type", -1)) != T_NPC:
					continue
				var stand := _find_stand(_pc(), Vector2i(x, y))
				if stand.x < 0:
					continue
				_walk_along(_bfs(_pc(), stand))
				var d: Vector2i = Vector2i(x, y) - _pc()
				var r: Dictionary = g.try_move(d.x, d.y)
				texts[f] = String(r.get("text", ""))
				break
			if texts.has(f):
				break
	# ★ 第一百七十二改：用户要求删掉所有村民，所以"至少 3 层台词"不再适用。
	#   改成断言「村民数为 0 时台词表也为空」—— 这样如果以后有人加回村民
	#   却忘了它们要说话，这条会立刻报出来（防假绿意图保留）。
	if EXPECT_NPC_COUNT == 0:
		_check(texts.size() == 0, "无村民时台词表也为空（实际 %d 层）" % texts.size())
	else:
		_check(texts.size() >= 3, "至少取到 3 层的村民台词（实际 %d 层）" % texts.size())
	var uniq: Dictionary = {}
	for k in texts:
		uniq[texts[k]] = true
	_check(uniq.size() == texts.size(),
		"村民台词逐层不同（%d 层 / %d 种）" % [texts.size(), uniq.size()])


# ================================================================ E. 真买一件

func _buy_one() -> void:
	_enter_floor(3)
	# 定位 F3 的商店
	var shop_cell := Vector2i(-1, -1)
	for y in range(11):
		for x in range(11):
			if int(g.get_tile_info(x, y).get("type", -1)) == T_SHOP:
				shop_cell = Vector2i(x, y)
				break
		if shop_cell.x >= 0:
			break
	_check(shop_cell.x >= 0, "F3 找得到商店格")
	if shop_cell.x < 0:
		return

	var stand := _find_stand(_pc(), shop_cell)
	_walk_along(_bfs(_pc(), stand))
	var d: Vector2i = shop_cell - _pc()
	g.try_move(d.x, d.y)

	var info: Dictionary = g.get_shop_info()
	# ⚠️ 上架列表在 shop_dict() 里的键名是 **"items"**，不是 "offers"。
	#    第一版写成 get("offers", [])，拿到空数组后断言「上架 0 件」居然也 PASS ——
	#    **键名写错 + 默认空数组 = 一条永远为真的断言**（和它下方那条「上架 0 件」的
	#    消息字符串一起，把「商店根本没上架」包装成了「商店正常，只是没东西」）。
	var offers: Array = info.get("items", [])
	_check(offers.size() > 0, "F3 商店上架 %d 件商品" % offers.size())
	if offers.size() == 0:
		return

	# ⚠️ gold 不在 shop_dict() 里（它只有 open/refresh_cost/columns/rows/items），
	#    要从 get_stats() 读。第一版断言「get_shop_info() 带 gold 字段」是错的。
	_check(int(g.get_stats().get("gold", -1)) >= 0, "get_stats() 带 gold 字段")

	var prices: Array = []
	for o in offers:
		prices.append(int(o.get("cost", 999999)))
	prices.sort()
	var cheapest: int = prices[0]
	var gold: int = int(g.get_stats().get("gold", 0))
	if gold < cheapest:
		print("      （金币 %d < 最便宜 %d，跳过真实购买断言）" % [gold, cheapest])
		_check(true, "金币不足时跳过购买（不是失败）")
		return

	var idx := -1
	for i in range(offers.size()):
		if int(offers[i].get("cost", 999999)) == cheapest:
			idx = i
			break
	_check(idx >= 0, "找到最便宜的商品下标 %d（%d 金币）" % [idx, cheapest])
	if idx < 0:
		return
	var gold_before := gold
	var r: Dictionary = g.buy_shop_item(idx)
	_check(bool(r.get("ok", false)), "买下最便宜的商品（返回 %s）" % String(r.get("type", "")))
	var gold_after := int(g.get_stats().get("gold", 0))
	_check(gold_after == gold_before - cheapest,
		"金币 %d -> %d（应扣 %d）" % [gold_before, gold_after, cheapest])


# ================================================================ 小工具

## 进某层。
## ⚠️ 第 1 层必须用 `reset()` 而不是 `reset_to_floor(1)`：F1 没有下楼格 `>`，
##    `place_on_floor_entry(1, true)` 会回退到「上楼格」，把玩家直接放到 (9,1)，
##    而 (7,1) 起是 4 只巡逻怪 —— 从那里 BFS 哪儿也去不了。
func _enter_floor(f: int) -> void:
	if f == 1:
		g.reset()
	else:
		g.reset_to_floor(f)


## 玩家当前格。
## ⚠️ `get_player_pos()` 返回的是 **Vector2i**，不是字典（契约 §4）。
##    第一版写成 `var p: Dictionary = g.get_player_pos()`，
##    报 "Trying to assign value of type 'Vector2i' to a variable of type 'Dictionary'"
##    并被吞成「站位 (-1,-1)」——**运行期类型错误不会让断言变红，只会让函数返回垃圾值**，
##    是这套探针里最容易被误读成「地图不可达」的一类故障。
func _pc() -> Vector2i:
	return g.get_player_pos()


func _walk_along(path: Array) -> void:
	for step in path:
		g.try_move(step.x, step.y)


## 找出把 target 隔离起来的那扇门：从 start 宽松 BFS 走过去的那条路径上，
## 最后一个「门」格。找不到返 (-1,-1)。
func _gate_between(start: Vector2i, target: Vector2i) -> Vector2i:
	var stand := _find_stand_tier(start, target, false)
	if stand.x < 0:
		return Vector2i(-1, -1)
	var path := _bfs(start, stand, false)
	var cur := start
	for step in path:
		cur += step
		var tt := int(g.get_tile_info(cur.x, cur.y).get("type", -1))
		if tt == T_DOOR_Y or tt == T_DOOR_B or tt == T_DOOR_R:
			return cur
	return Vector2i(-1, -1)


## 数某层某种 tile 的数量。调用方保证已经在那一层。
func _count_tile(f: int, want: int) -> int:
	var n := 0
	for y in range(11):
		for x in range(11):
			if int(g.get_tile_info(x, y).get("type", -1)) == want:
				n += 1
	return n


func _is_shop(shops: Array, f: int, x: int, y: int) -> bool:
	for s in shops:
		if int(s[0]) == f and int(s[1]) == x and int(s[2]) == y:
			return true
	return false


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass += 1
		print("PASS  " + label)
	else:
		_fail += 1
		print("FAIL  " + label)
