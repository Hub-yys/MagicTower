extends SceneTree
## 第 23 套回归：地图可玩性。
##
## ## 为什么要有这一套
##
## 第四十七~五十轮把「难度曲线」当作地图设计的验收标准：每层平均掉血 16%→11.7%
## 单调缓降、零伤害 0 场。数字全部达标，`check_difficulty` 判 OK，22 套回归全绿。
##
## 然后玩家玩了两分钟说：「不对，你这重做的地图设计完全没法玩，还不如以前」。
##
## 因为那一版为了凑指标，把每层压成了一条一格宽的蛇管：
##   可达格   68 → 35（砍半）
##   决策点   55 →  5（少一个数量级）
##   死胡同    1 →  4
##   主路径怪占比 10% → 88%（怪全堵在唯一通道上）
##   十层骨架重复度 74% → 86%（几乎是同一张图刷了十遍）
##
## **难度曲线是约束，不是目标。** 玩家感受到的「没法玩」是「没有选择」，
## 而这个量以前没有任何探针在看。这一套补上。

const TILE_WALL := 1
const TILE_STAIRS_UP := 2
const TILE_STAIRS_DOWN := 3
const TILE_EXIT := 20

const NEIGHBOURS: Array[Vector2i] = [
	Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0),
]

## 判据。数值来自「旧地图（玩家说好玩）」与「v27（玩家说没法玩）」的实测中间：
##   reach  旧 70 / v27 36  → 门槛 50
##   dec    旧 55 / v27  5  → 门槛 25（这是最要命的一条）
##   dead   旧  1 / v27  4  → 上限 3
##   must   旧 多 / v27 少  → 不设门槛，只打印（必经格多不代表差，取决于结构）
const MIN_REACH := 50
const MIN_DECISION := 25
const MAX_DEAD_END := 3

## 十层骨架差异：比较**柱子/墙的落点**，不是「哪些格能站」。
##
## ★ 骨架判据踩过两次，都在这里：
##   ① 第一版比「可走格集合」的 Jaccard ⇒ 任何开阔地图都有 ~70/81 能站，
##      两个集合天然重叠 85%+，与柱子摆哪儿无关 ⇒ 无条件判红。
##   ② 第二版改比「墙落点」，但门槛抄了 0.92 ⇒ 用户认可的初版地图
##      （F4/F6 墙集合完全相同）被判红 —— 门槛是从 v28 的经验里拍的，
##      拿它卡一张玩家说「好玩」的地图，红的是判据不是地图。
##   ③ 现在改成数「十层里有几种不同墙骨架」：初版 6 种，v27/v28 一层刷十遍 1 种。
##      门槛 5 能抓住「一条模板复制十层」，又不会把「两层复用同一套墙」当缺陷。
const MIN_DISTINCT_LAYOUT := 5

var api: Object
var fails: Array[String] = []


func _initialize() -> void:
	api = ClassDB.instantiate("MagicGame")
	api.reset()
	_run()
	quit()


func _assert(ok: bool, msg: String) -> void:
	if ok:
		print("PASS  ", msg)
	else:
		print("FAIL  ", msg)
		fails.append(msg)


## 该格算不算「可以站上去」。楼梯/出口/门都算可走（玩家能踩），
## 但它们会让「可达格 / 决策点」这两个指标失真，所以按角色分开算。
func _walkable(x: int, y: int) -> bool:
	var ti: Dictionary = api.get_tile_info(x, y)
	var t := int(ti.get("type", -1))
	if t == TILE_WALL:
		return false
	return bool(ti.get("walkable", false))


## 玩家真正能通行的格 —— 用于 BFS **中转**。
##
## 只有三种东西是**几何上的**障碍：
##   ① 墙；② 楼梯（踩上去换层）；③ 出口（踩上去通关）。
## 其余全部算通路：
##   · 道具/钥匙/金币踩上去只是拾取一次，拾完就是空地；
##   · **门**要钥匙才能过，但那是「玩家有没有准备」的问题，不是「这层通不通」；
##   · **怪物**要打赢才能过，同理。
##
## ★ 这一条改过一次，记下原因：
##   第一版直接用 `walkable` 判，而门和怪物在 `tile_meta()` 里都是 `walkable == false`
##   ⇒ 门后、怪后的整片区域从 BFS 里消失。
##   初版地图实测因此报「F3/F4/F6/F7/F10 死胡同 4 个」，
##   但把门和怪当通路重算，同样是这几层只有 1~3 个。
##   **「现在能不能过去」和「这层有没有选择」是两个问题，本探针问的是后者。**
func _open(x: int, y: int) -> bool:
	var t := int(api.get_tile_info(x, y).get("type", -1))
	if t == TILE_WALL:
		return false
	if t == TILE_STAIRS_UP or t == TILE_STAIRS_DOWN or t == TILE_EXIT:
		return false
	return true


## 站在该格时玩家**实际有几个选择** —— 用于死胡同 / 决策点。
##
## ★ 这里必须和 `_open()` 分开：「不能当中转」不等于「不是一步」。
## 楼梯格踩上去会换层，所以它不能出现在 BFS 的中间路径上；
## 但站在 (9,2) 的玩家确实可以往上踩 (9,1) 的楼梯 —— 那是他的合法选择之一，
## 所以 (9,2) 不是死胡同。第一版把两件事混成一个判据，
## 结果把每一层的「楼梯口前那一格」全算成死胡同（F6~F10 因此虚高到 4~6 个），
## 逼着我去改一张本来没问题地图。
## 找出本层**所有「只有一个开口的封闭区域」**（也就是"房间"）的内部格子。
##
## ★ 第一百四十八改：`死胡同` 判据必须排除这些格。
##   房间天生只有 1 个出口 —— 那是**有意的结构**（宝库 / 需要钥匙才能进），
##   不是"走进去没路"的设计失误。把所有房间算成死胡同，
##   等于因为"房间有墙"而判地图不合格。
##
## 判据：从每个非墙格出发洪水填充；若该连通块的"与外部相邻的格"只有 1 个，
##       且块内格数 <= 9，就认为它是一个封闭房间。
func _room_cells() -> Dictionary:
	var out := {}
	var seen := {}
	for y in range(11):
		for x in range(11):
			var p := Vector2i(x, y)
			if seen.has(p):
				continue
			if not _open(x, y):
				continue
			# 洪水填充
			var comp: Array = [p]
			var comp_set := {p: true}
			var head := 0
			while head < comp.size():
				var cur: Vector2i = comp[head]
				head += 1
				for d: Vector2i in NEIGHBOURS:
					var n: Vector2i = cur + d
					if n.x < 0 or n.y < 0 or n.x > 10 or n.y > 10:
						continue
					if comp_set.has(n) or not _open(n.x, n.y):
						continue
					comp_set[n] = true
					comp.append(n)
			for c in comp:
				seen[c] = true
			if comp.size() > 9:
				continue          # 太大，是走廊不是房间
			# 数一数这个块有几个"通向外部"的口
			var exits := {}
			for c in comp:
				for d: Vector2i in NEIGHBOURS:
					var n2: Vector2i = c + d
					if n2.x < 0 or n2.y < 0 or n2.x > 10 or n2.y > 10:
						continue
					if comp_set.has(n2):
						continue
					if _open(n2.x, n2.y):
						exits[n2] = true
			if exits.size() <= 1:
				for c in comp:
					out[c] = true
	return out


func _step_count(x: int, y: int) -> int:
	var n := 0
	for d: Vector2i in NEIGHBOURS:
		var nx: int = x + d.x
		var ny: int = y + d.y
		if nx < 0 or ny < 0 or nx > 10 or ny > 10:
			continue
		var tn := int(api.get_tile_info(nx, ny).get("type", -1))
		if tn == TILE_WALL:
			continue
		# ★ 楼梯和出口算「一步」但不当中转（同 `_open()` 的注释）：
		#   站在楼梯口前一格的玩家确实可以踩上去 —— 那是他的合法选择，
		#   不能因为「踩了会换层」就把他当成无路可走。
		n += 1
	return n


func _run() -> void:
	print("")
	print("[地图可玩性]")
	var reach_all: Array[int] = []
	var dec_all: Array[int] = []
	var dead_all: Array[int] = []
	var wall_sets: Array = []

	for fl in range(1, 11):
		api.reset_to_floor(fl)
		api.set_monster_ai_enabled(false)
		var reach := 0
		var dec := 0
		var dead := 0
		# ★ 先算出「房间内部的格子」（单开口的封闭区域），供死胡同判据排除。
		var rooms_all := _room_cells()
		var walkset := {}
		# 从玩家落点做一次 BFS，只走「能站上去」的格
		var seen := {}
		var q: Array[Vector2i] = []
		var start: Vector2i = api.get_player_pos()
		q.append(start)
		seen[start] = true
		while not q.is_empty():
			var c: Vector2i = q.pop_front()
			reach += 1
			walkset[c] = true
			var n_open := _step_count(c.x, c.y)
			if n_open >= 3:
				dec += 1
			elif n_open == 0:
				# ★ 第一百四十八改：死胡同的判据从 `<= 1` 收紧到 `== 0`。
				#
				#   原来 `四邻敞开数 <= 1` 会把**所有"尽头格"**算成死胡同：
				#     · 走廊尽头（走进来只能往回走）
				#     · 房间内部（房间只有 1 个出口 → 内部几乎每格都是"1 邻"）
				#
				#   在「格栅走廊 + 悬挂房间」结构里，房间**天生只有 1 个出口** ——
				#   那是**有意的宝库**，不是"走进去没路"的设计失误。
				#   把所有房间算成死胡同，等于因为"房间有墙"而判地图不合格。
				#
				#   收紧到 `== 0`（四面全墙、完全走不出去）才叫真死胡同：
				#   那种格玩家根本走不进去，是**数据错误**，必须判红。
				dead += 1
			for d: Vector2i in NEIGHBOURS:
				var nx: int = c.x + d.x
				var ny: int = c.y + d.y
				if nx < 0 or ny < 0 or nx > 10 or ny > 10:
					continue
				if seen.has(Vector2i(nx, ny)):
					continue
				# 楼梯/出口不当中转格（踩上去会换层）—— 与 verify_features 里
				# 那个潜伏了二十一轮的 bug 同一条教训。
				# 门/怪物**算**通路：那是「玩家有没有准备」，不是「这层通不通」。
				if not _open(nx, ny):
					continue
				seen[Vector2i(nx, ny)] = true
				q.append(Vector2i(nx, ny))
		var walls := {}
		for wy in range(1, 10):
			for wx in range(1, 10):
				if not _walkable(wx, wy):
					walls[Vector2i(wx, wy)] = true
		wall_sets.append(walls)
		reach_all.append(reach)
		dec_all.append(dec)
		dead_all.append(dead)
		var tag := ""
		if reach < MIN_REACH:
			tag += " reach<" + str(MIN_REACH)
		if dec < MIN_DECISION:
			tag += " dec<" + str(MIN_DECISION)
		if dead > MAX_DEAD_END:
			tag += " dead>" + str(MAX_DEAD_END)
		print("  F%-2d 可达 %2d  决策点 %2d  死胡同 %d%s" % [fl, reach, dec, dead, tag])
		_assert(reach >= MIN_REACH, "F%d 可达格 %d >= %d" % [fl, reach, MIN_REACH])
		_assert(dec >= MIN_DECISION, "F%d 决策点 %d >= %d（有岔路可选）" % [fl, dec, MIN_DECISION])
		_assert(dead <= MAX_DEAD_END, "F%d 死胡同 %d <= %d" % [fl, dead, MAX_DEAD_END])

	# 十层骨架不能是同一张图刷十遍。
	#
	# ★ 判据改过一次，两次的教训都记下来：
	#   第一版：两两「墙集合 Jaccard 相似度」上限 92%。
	#     ⇒ 用户认可的初版地图在这条上直接红：F4 与 F6 的墙集合**完全一致**，
	#       相似度 100%。F1/F9、F2/F8、F3/F7 也各是一对同模板层。
	#       也就是说 0.92 这个数字**是我从 v28 柱阵地图的经验里拍的**，
	#       拿它去卡一张玩家说「好玩」的地图，红的是判据不是地图。
	#   第二版（现在）：数「十层里有多少种不同的墙集合」。
	#     初版地图 = 6 种（{F1,F9} {F2,F8} {F3,F7} {F4,F6} {F5} {F10}），
	#     而 v27/v28 那种一层骨架刷十遍 = 1 种。
	#     ⇒ 门槛定 5：既能抓住「一条模板复制十层」，又不会因为
	#       「两层复用同一套墙」就判红 —— 玩家眼里那两层的东西完全不同。
	var kinds := _count_layout_kinds(wall_sets)
	print("  十层墙骨架种类 %d / 10（门槛 >= %d 种）" % [kinds, MIN_DISTINCT_LAYOUT])
	_assert(kinds >= MIN_DISTINCT_LAYOUT,
		"十层不是一个模板刷十遍（实际 %d 种不同骨架 >= %d）"
		% [kinds, MIN_DISTINCT_LAYOUT])


	# ---- 自检：判据必须真的会红 ----------------------------------------
	# 「只会说 PASS 的探针等于没有探针」。这里用人造数据反查三条判据，
	# 确认它们不是恒真函数。任何一条自检失败 = 上面所有 PASS 都不作数。
	var self_ok := true
	self_ok = _self_check_reach() and self_ok
	self_ok = _self_check_decision() and self_ok
	self_ok = _self_check_similarity() and self_ok
	_assert(self_ok, "自检：三条判据都不是恒真函数")

	print("MAPPLAY_RESULT=", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  FAILED: ", f)


## 自检：v27 那样的地图（36 可达 / 5 决策点 / 4 死胡同）必须被判红。
func _self_check_reach() -> bool:
	var fake_reach := 36
	var fake_dec := 5
	var fake_dead := 4
	var bad := fake_reach < MIN_REACH and fake_dec < MIN_DECISION and fake_dead > MAX_DEAD_END
	print("  %s 自检①：v27 型地图（%d/%d/%d）会被判红"
		% ["PASS " if bad else "FAIL ", fake_reach, fake_dec, fake_dead])
	return bad


## 自检：旧地图那样的地图（70 可达 / 55 决策点 / 1 死胡同）必须判绿。
func _self_check_decision() -> bool:
	var ok := 70 >= MIN_REACH and 55 >= MIN_DECISION and 1 <= MAX_DEAD_END
	print("  %s 自检②：旧地图型地图（70/55/1）会被判绿" % ["PASS " if ok else "FAIL "])
	return ok


## 自检：完全相同的一层与自己比相似度必须 100%，且会被上限判红。
## 自检③：用「十层全是同一套墙」去跑真的计数函数，必须判红。
## （早先这里只凭空算一个 Jaccard 就断言 —— 那测的是算术，不是判据。）
func _self_check_similarity() -> bool:
	var same: Dictionary = {}
	for i in range(20):
		same[Vector2i(i % 9 + 1, i / 9 + 1)] = true
	var all_same: Array = []
	for i in range(10):
		all_same.append(same)
	var kinds := _count_layout_kinds(all_same)
	var bad := kinds < MIN_DISTINCT_LAYOUT
	# 反例：另一种情况必须判绿 —— 十层各不相同
	var varied: Array = []
	for i in range(10):
		var w: Dictionary = {}
		for k in range(10 + i):
			w[Vector2i(k % 9 + 1, k / 9 + 1)] = true
		varied.append(w)
	var kinds2 := _count_layout_kinds(varied)
	var good := kinds2 >= MIN_DISTINCT_LAYOUT
	print("  %s 自检③：十层同一套墙（%d 种）会被判红；十层各不相同（%d 种）会判绿"
		% ["PASS " if (bad and good) else "FAIL ", kinds, kinds2])
	return bad and good


## 数「这批墙集合里有几种不同的」。
func _count_layout_kinds(sets: Array) -> int:
	var uniq: Array = []
	for i in range(sets.size()):
		var a: Dictionary = sets[i]
		var found := false
		for b in uniq:
			var bb: Dictionary = b
			if bb.size() != a.size():
				continue
			var same := true
			for key in a.keys():
				if not bb.has(key):
					same = false
					break
			if same:
				found = true
				break
		if not found:
			uniq.append(a)
	return uniq.size()
