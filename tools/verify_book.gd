extends SceneTree
## 书页系统（「背包乱斗」式格子盘）验收探针 —— 第 24 套回归。
##
## 为什么要有这一套：书页不是背包的换皮。背包是「12 格扁平清单 + 手动 use_item」，
## 书页是「6×5 格子盘 + 形状占格 + 战斗逐回合自动开火」。两者的验收问题完全不同：
##   · 背包问「点了使用有没有生效」；
##   · 书页问「摆进去之后，战斗里的数值到底变了没有、变对没有」。
## 后者极容易做成「界面好看、数值没接上」—— 玩家摆了一把深海大剑，看得见它在书页上，
## 但战斗里的伤害一点没变。这类缺陷不会让任何既有断言变红，因为既有断言都不知道书页存在。
##
## ★ 最重要的一条判据是等价性不变式（BOOK_SPEC §8 第 1 条）：
##   书页为空时，逐回合战斗的总掉血必须**等于** md * (rounds - 1)，
##   也就是旧的「一击定胜负」公式。
##   这不是可有可无的兼容性检查：`resolve_combat()`（满血一次性结算）
##   是 check_difficulty / autoplay / check_def_vs_atk 三个自动玩家的唯一数值来源，
##   一旦逐回合实现与它出现偏差，偏差会以「难度曲线悄悄变了」的形式浮现，
##   而那时的排查方向会全错 —— 因为没人会想到去看战斗回合的结算顺序。
##
## ★ 第二条重要的：所有物件都靠**真的走过去捡**，不调任何「发道具」接口。
##   本探针反复踩过「直接调 api.try_move 绕过演出层导致两个坐标系分叉」，
##   这里一律走 `try_move` 并每步读 `get_player_pos()`，与玩家路径一致。

const CLASS_NAME := "MagicGame"
const SAVE_PATH := "res://save.json"
## 探针专用存档路径：给玩家发道具用（见 `_grant_by_load`）。
## 与产品自己的 `res://save.json` 分开，避免把玩家的存档冲掉。
const GRANT_SAVE := "res://_book_grant.json"

# ---- 书页几何（与 src/book_data.h 的 BOOK_W / BOOK_H 一致）----
# 探针里也写一份，是为了在 C++ 侧改尺寸时**立刻发现两边不一致**：
# 只从 get_book_info() 读的话，C++ 改成 8×6 而这里仍按 6×5 摆，
# 断言会因为「摆得下」而继续绿 —— 那是最难发现的一类偏差。
const EXPECT_W := 6
const EXPECT_H := 5
const EXPECT_CELLS := 30

# ---- 旧 ItemId（与 src/bag_data.h 一致）----
## 背包里的物件 id（mt::ItemId）—— 只在 _grant_by_load / _count_of 里用
const I_GEM_ATK := 4
const I_GEM_DEF := 5
const I_SWORD := 6
const I_SHIELD := 7

## 书页上的物件 id（mt::BookItemId）—— 只在 place_book_item / move_book_item 里用
##
## 两套 id 在 4/5/6/7 上数值重叠而含义完全不同（ItemId 4=攻击宝珠、
## BookItemId 4=骨刺长矛）。place_book_item() 只接受书页 id —— 这是刻意的：
## 一个参数只能有一个 id 空间，否则「传 4 想放攻击宝珠」会被当成骨刺长矛。
## 所以这里必须用两套不同的名字，不能偷懒用同一组常量。
const B_SWORD := 1
const B_SHIELD := 2
const B_GEM_ATK := 5
const B_GEM_DEF := 6

# ---- 书页表数值（与 src/book_data.h 的 book_table() 一致）----
## ★ 书页常驻件的加成**不在这里写死**，运行时从背包路径量出来。
##
## 这里原本写着 `const GEM_DEF_BONUS := 8`，`GEM_BLUE_DEF` 调成 5 之后它立刻
## 变成一条「产品改了、探针没跟上」的假红 —— 而假红比没断言更糟：它会
## 训练人去看一眼数字然后改探针，于是真正的回归（书页路径与背包路径收益
## 分叉）被一起改掉了。所以这两个值改成从 `use_item` 实测：
## 同一颗宝石，从背包「用掉」涨多少，摆上书页就该涨多少。
var _gem_atk_gain := 0
var _gem_def_gain := 0

## 期望值只在「量出来的结果本身要对」这一步用。它同样可能随产品调整而变，
## 所以刻意放在 _measure_item_gains() 里作为一条**可读的**断言而不是常量比对：
## 失败信息会直接打出实测值，改的人一眼看到「产品现在是多少」。
const GEM_ATK_GAIN_EXPECT := 10
const GEM_DEF_GAIN_EXPECT := 5


# ---- 地图地块类型（与 src/game_data.h 一致）----
const T_EMPTY := 0
const T_WALL := 1
const T_STAIRS_UP := 2
const T_STAIRS_DOWN := 3
const T_DOOR_Y := 4
const T_DOOR_B := 5
const T_DOOR_R := 6
const T_MONSTER := 15
const T_NPC := 16
const T_SHOP := 17
const T_EXIT := 20

## 可捡的道具格（不含金币：金币是即时加钱，不进背包也不进书页）
const LOOT_TYPES := [7, 8, 9, 10, 11, 12, 13, 18, 19]

## 逐回合累加与一次性乘法在整数域上应当**完全相等**，所以容差是 0。
## 写成常量只是为了让失败信息能把容差打出来，方便分辨「差 1 是取整」还是「差很大是逻辑错」。
const LOSS_TOLERANCE := 0

## 断言总数下界 —— 防「协程被静默丢弃 / 某段压根没跑到」。
## 第五十一轮在 verify_audio 上踩过：漏写 await 让 5 条断言从未执行，
## 汇总却打印 216 PASS / 0 FAIL。抬高这个数的动作本身就是一次确认。
const MIN_ASSERTIONS := 75

var _pass := 0
var _fail := 0
var _fails: Array[String] = []

var _game: Object = null


func _initialize() -> void:
	_run()


func _run() -> void:
	if not ClassDB.class_exists(CLASS_NAME):
		print("BOOK_RESULT=FAIL  未找到 C++ 类 %s" % CLASS_NAME)
		quit(1)
		return
	_game = ClassDB.instantiate(CLASS_NAME)
	if _game == null:
		print("BOOK_RESULT=FAIL  无法实例化 %s" % CLASS_NAME)
		quit(1)
		return

	_test_contract()
	_test_empty_book_equivalence()
	_measure_item_gains()            # ★ 先量出背包路径的真实加成，供 C 组比对
	_test_place_and_bonus()          # 第 3 层：大剑 1×3 + 攻击宝珠 1×1 + 防御宝珠 1×1
	_test_place_rules()              # 越界 / 重叠 / 没有该物件
	_test_remove_returns_to_bag()
	_test_shot_fires_in_combat()     # 第 3 层：开火件按冷却开火
	_test_tide_heart_on_book()       # 第 4 层：书页上的潮汐之心也能复活
	await _test_save_load()

	print("")
	var total := _pass + _fail
	if total < MIN_ASSERTIONS:
		_fail += 1
		print("FAIL  断言总数 %d < 下界 %d —— 有测试段没跑到（多半是漏写 await 或提前 return）"
			% [total, MIN_ASSERTIONS])
	print("--- 汇总: %d PASS / %d FAIL ---" % [_pass, _fail])
	if _fail == 0:
		print("BOOK_RESULT=PASS")
	else:
		print("BOOK_RESULT=FAIL")
		for f in _fails:
			print("  失败: " + f)
	quit(1 if _fail > 0 else 0)


# ============================================================ 断言

func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("PASS  " + msg)
	else:
		_fail += 1
		_fails.append(msg)
		print("FAIL  " + msg)


func _eq(got: int, want: int, msg: String) -> void:
	_ok(got == want, "%s (期望 %d，实际 %d)" % [msg, want, got])


# ============================================================ A. 契约形状

func _test_contract() -> void:
	print("== A. 契约形状")
	for m in ["get_book_info", "place_book_item", "move_book_item", "remove_book_item", "use_book_tool"]:
		_ok(_game.has_method(m), "C++ 提供方法 %s()" % m)

	_game.reset()
	var info: Dictionary = _game.get_book_info()
	_eq(int(info.get("w", -1)), EXPECT_W, "书页宽")
	_eq(int(info.get("h", -1)), EXPECT_H, "书页高")
	_eq(int(info.get("cells", -1)), EXPECT_CELLS, "书页总格数")
	_eq(int(info.get("used_cells", -1)), 0, "新游戏书页已用格数")
	_eq(int(info.get("free_cells", -1)), EXPECT_CELLS, "新游戏书页空闲格数")

	# 「未摆放区就是背包」这条架构决定的可观测后果：
	# stash 的条目数必须等于背包条目数（不是另一套账）。
	var bag: Dictionary = _game.get_bag_info()
	var stash: Array = info.get("stash", [])
	_eq(stash.size(), int(bag.get("count", -2)), "未摆放区条目数 == 背包条目数（一套账）")


# ============================================================ B. ★ 等价性不变式

func _test_empty_book_equivalence() -> void:
	print("== B. 等价性不变式（书页为空时逐回合掉血 == md*(rounds-1)）")
	_game.reset()
	_game.set_monster_ai_enabled(false)

	var cell := _find_beatable_monster()
	if cell.x < 0:
		_ok(false, "找到一只打得过的怪（无法验证等价性）")
		_game.set_monster_ai_enabled(true)
		return
	_ok(true, "找到可战斗的怪 @%s" % str(cell))
	_eq(int(_game.get_book_info().get("used_cells", -1)), 0, "验证前书页确实是空的")

	var st: Dictionary = _game.get_stats()
	var atk := int(st.get("atk", 0))
	var def := int(st.get("def", 0))
	var hp_before := int(st.get("hp", 0))

	var mon: Dictionary = _game.get_monster_info(cell.x, cell.y)
	var m_hp := int(mon.get("hp", 0))
	var m_atk := int(mon.get("atk", 0))
	var m_def := int(mon.get("def", 0))

	# 公式：pd = atk - m_def，rounds = ceil(m_hp/pd)，loss = max(0, m_atk-def) * (rounds-1)
	var pd := maxi(1, atk - m_def)
	var rounds := int((m_hp + pd - 1) / pd)
	var md := maxi(0, m_atk - def)
	var expect_loss := md * (rounds - 1)

	_ok(_walk_to(cell, true), "走到怪旁边")

	var begin: Dictionary = _game.begin_combat()
	if not bool(begin.get("ok", false)):
		_ok(false, "进入战斗（返回 %s）" % str(begin.get("type", "?")))
		_game.set_monster_ai_enabled(true)
		return

	var taken := 0
	var round_count := 0
	var killed := false
	while round_count < 80:
		var r: Dictionary = _game.combat_strike()
		if str(r.get("type", "")) != "combat_strike":
			break
		round_count += 1
		taken += int(r.get("enemy_damage", 0))
		if bool(r.get("killed", false)):
			killed = true
			break
	_game.end_combat()
	_game.set_monster_ai_enabled(true)

	_ok(killed, "打死了怪（%d 刀）" % round_count)
	_eq(round_count, rounds, "回合数 == ceil(m_hp / (atk - m_def))")
	var diff := absi(taken - expect_loss)
	_ok(diff <= LOSS_TOLERANCE,
		"★ 等价性：逐回合总掉血 %d == md*(rounds-1) = %d (差 %d，容差 %d)"
			% [taken, expect_loss, diff, LOSS_TOLERANCE])

	var st2: Dictionary = _game.get_stats()
	_eq(hp_before - int(st2.get("hp", 0)), expect_loss, "结算后玩家实际掉血")


# ============================================================ C. 摆放与常驻加成

## ★ 从背包路径实测「一颗宝石用掉涨多少」。
##
## 书页常驻件的加成必须与背包路径**完全一致** —— 同一颗防御宝石，
## 从背包里「用掉」是 +GEM_BLUE_DEF，摆上书页当常驻件也是 +GEM_BLUE_DEF。
## 如果探针自己写死一个数字，产品调常量之后它就变成假红（第五十三轮
## `GEM_BLUE_DEF` 8→5 时真踩过：三条断言全红，而产品完全正确）。
## 从产品 API 量出来的好处：产品调多少这里就跟多少，而「两条路分叉」
## 这个真缺陷仍然会被抓到。
func _measure_item_gains() -> void:
	print("== C0. 从背包路径实测道具加成（书页常驻件必须与之一致）")
	_game.reset()
	_grant_by_load([[I_GEM_ATK, 1], [I_GEM_DEF, 1]])
	var atk_a := int(_game.get_stats().get("atk", 0))
	var def_a := int(_game.get_stats().get("def", 0))

	# 用掉攻击宝珠
	var slot := _slot_of(I_GEM_ATK)
	if slot < 0:
		_ok(false, "背包里能找到攻击宝珠的槽位")
		return
	var r1: Dictionary = _game.use_item(slot)
	_ok(str(r1.get("type", "")) == "bag_used", "把攻击宝珠用掉（返回 %s）" % str(r1.get("type", "?")))
	_gem_atk_gain = int(_game.get_stats().get("atk", 0)) - atk_a
	_eq(_gem_atk_gain, GEM_ATK_GAIN_EXPECT, "背包路径：一颗攻击宝珠加多少攻击")

	# 用掉防御宝珠
	slot = _slot_of(I_GEM_DEF)
	if slot < 0:
		_ok(false, "背包里能找到防御宝珠的槽位")
		return
	var r2: Dictionary = _game.use_item(slot)
	_ok(str(r2.get("type", "")) == "bag_used", "把防御宝珠用掉（返回 %s）" % str(r2.get("type", "?")))
	_gem_def_gain = int(_game.get_stats().get("def", 0)) - def_a
	_eq(_gem_def_gain, GEM_DEF_GAIN_EXPECT, "背包路径：一颗防御宝珠加多少防御")


func _test_place_and_bonus() -> void:
	print("== C. 摆放与常驻加成（大剑 + 攻击宝珠 ×2 + 防御宝珠）")
	# 发道具走读档（见 _grant_by_load 的注释）。这些物件在真实地图上是能捡到的
	# （F1/F5 的宝库里有剑与宝石），只是它们锁在门后，探针没有开门的钥匙接口。
	_ok(_grant_by_load([[I_SWORD, 1], [I_GEM_ATK, 2], [I_GEM_DEF, 1]]),
		"读档注入测试物件（1 剑 + 2 攻宝珠 + 1 防宝珠）")
	var bag0: Dictionary = _game.get_bag_info()
	_ok(_count_of(bag0, I_SWORD) >= 1, "背包里有深海大剑")
	_ok(_count_of(bag0, I_GEM_ATK) >= 2, "背包里有 2 颗攻击宝珠（实际 %d）" % _count_of(bag0, I_GEM_ATK))
	_ok(_count_of(bag0, I_GEM_DEF) >= 1, "背包里有防御宝珠")

	var st0: Dictionary = _game.get_stats()
	var atk0 := int(st0.get("atk", 0))
	var def0 := int(st0.get("def", 0))

	# 攻击宝珠：1×1，常驻加成（数值与背包路径实测值一致）
	var r1: Dictionary = _game.place_book_item(B_GEM_ATK, 0, 0)
	_ok(str(r1.get("type", "")) == "book_placed", "摆放攻击宝珠到 (0,0)（返回 %s）" % str(r1.get("type", "?")))
	_eq(int(_game.get_stats().get("atk", 0)), atk0 + _gem_atk_gain,
		"★ 攻击宝珠摆上后 atk +%d（与背包路径一致）" % _gem_atk_gain)

	# 防御宝珠：1×1，常驻加成
	var r2: Dictionary = _game.place_book_item(B_GEM_DEF, 1, 0)
	_ok(str(r2.get("type", "")) == "book_placed", "摆放防御宝珠到 (1,0)")
	_eq(int(_game.get_stats().get("def", 0)), def0 + _gem_def_gain,
		"★ 防御宝珠摆上后 def +%d（与背包路径一致）" % _gem_def_gain)

	# 深海大剑 1×3 —— 开火件，**不能**提供常驻攻击力
	var atk_before_sword := int(_game.get_stats().get("atk", 0))
	var r3: Dictionary = _game.place_book_item(B_SWORD, 0, 1)
	_ok(str(r3.get("type", "")) == "book_placed", "摆放深海大剑(1×3)到 (0,1)")
	_eq(int(_game.get_stats().get("atk", 0)), atk_before_sword,
		"★ 开火件（大剑）不提供常驻攻击力（摆上去 atk 不变）")

	# 第二颗攻击宝珠：(2,0) 还能放，atk 再加一份
	var r4: Dictionary = _game.place_book_item(B_GEM_ATK, 2, 0)
	_ok(str(r4.get("type", "")) == "book_placed", "摆放第二颗攻击宝珠到 (2,0)")
	_eq(int(_game.get_stats().get("atk", 0)), atk0 + _gem_atk_gain * 2,
		"两颗攻击宝珠叠加 atk +%d" % (_gem_atk_gain * 2))

	var info: Dictionary = _game.get_book_info()
	_eq(int(info.get("used_cells", 0)), 1 + 1 + 3 + 1, "书页已用格数（1+1+3+1）")
	_eq(int(info.get("placements", []).size()), 4, "书页上有 4 件物件")
	_eq(int(info.get("atk_bonus", -1)), _gem_atk_gain * 2, "书页常驻攻击加成只算常驻件")
	_eq(int(info.get("def_bonus", -1)), _gem_def_gain, "书页常驻防御加成")

	# 多格形状的真实占格：1×3 的剑占 (0,1)/(0,2)/(0,3)
	var cells := {}
	for p in info.get("placements", []):
		if int(p.get("id", 0)) != 1:
			continue
		var w := int(p.get("w", 0))
		var h := int(p.get("h", 0))
		_eq(w * h, 3, "大剑的形状是 1×3（w*h == 3）")
		cells[Vector2i(int(p.get("x", 0)), int(p.get("y", 0)))] = true
	_ok(not cells.is_empty(), "找到书页上的大剑")


# ============================================================ D. 摆放规则

func _test_place_rules() -> void:
	print("== D. 摆放规则（越界 / 重叠 / 没有该物件）")
	var before: Dictionary = _game.get_book_info()
	var used_before := int(before.get("used_cells", 0))

	# 越界：6×5 的盘，1×3 的剑摆在 (5,3) 横向不越界，但摆在 (5,0) 也不会越界
	# —— 1×3 是竖着的（w=1,h=3），所以摆在 (0,3) 正好贴底，(0,2) 也放得下；
	# 真正越界的是 y+h > 5。用 (0,5) 直接越界。
	var r1: Dictionary = _game.place_book_item(B_GEM_ATK, 0, 5)
	_ok(str(r1.get("type", "")) == "book_fail", "y=5 越界被拒（返回 %s）" % str(r1.get("type", "?")))
	_ok(not bool(r1.get("ok", true)), "越界失败时 ok == false")

	var r2: Dictionary = _game.place_book_item(B_GEM_ATK, 6, 0)
	_ok(str(r2.get("type", "")) == "book_fail", "x=6 越界被拒（返回 %s）" % str(r2.get("type", "?")))

	# 重叠：(0,0) 已有攻击宝珠
	var r3: Dictionary = _game.place_book_item(B_GEM_DEF, 0, 0)
	_ok(str(r3.get("type", "")) == "book_fail", "重叠摆放被拒（返回 %s）" % str(r3.get("type", "?")))

	# 重叠：(0,2) 是那把 1×3 大剑的中间一格
	var r4: Dictionary = _game.place_book_item(B_GEM_DEF, 0, 2)
	_ok(str(r4.get("type", "")) == "book_fail", "压在大剑身上被拒（多格占位生效，返回 %s）" % str(r4.get("type", "?")))

	# 没有该物件：潮汐之心（书页 id 11）在地图上放不出来，背包里必然没有
	var r5: Dictionary = _game.place_book_item(11, 3, 0)
	_ok(str(r5.get("type", "")) == "book_fail", "摆放背包里没有的物件被拒（返回 %s）" % str(r5.get("type", "?")))

	var after: Dictionary = _game.get_book_info()
	_eq(int(after.get("used_cells", 0)), used_before, "五次失败摆放后书页格数不变")
	_eq(int(after.get("placements", []).size()), 4, "五次失败摆放后件数不变")

	# 失败不能吞东西：背包里那颗攻击宝珠还在（原本捡了 2 颗，用掉 2 颗，应该剩 0）
	# 但失败的三次都尝试用「攻击宝珠」，如果吞了就会少于应有的数量。
	# 这里用「总数守恒」判：书页上 2 颗 + 背包里 0 颗 == 捡到的 2 颗。
	var bag: Dictionary = _game.get_bag_info()
	_eq(_count_of(bag, I_GEM_ATK) + _book_count(B_GEM_ATK), 2,
		"★ 失败不吞东西：攻击宝珠（书页 2 颗 + 背包 0 颗 == 2）")


# ============================================================ E. 拿下会回背包

func _test_remove_returns_to_bag() -> void:
	print("== E. 拿下物件回到背包（东西不会凭空消失）")
	var info0: Dictionary = _game.get_book_info()
	var placements: Array = info0.get("placements", [])
	var used0 := int(info0.get("used_cells", 0))
	if placements.is_empty():
		_ok(false, "书页上有物件可以拿下来")
		return

	# 挑那件 1×3 的大剑（占格最多，最容易在「回背包」时漏掉形状信息）。
	#
	# ★ 注意这里要同时拿到两个 id：book_id（书页 id，用来再摆回去）和
	# item_id（背包 id，用来数背包）。placements 条目里两个都有 ——
	# 这是 get_book_info() 刻意这么设计的：一个参数只能有一个 id 空间，
	# 所以谁需要跨空间就自己从 stash/placements 里取，不要靠猜。
	var pick := -1
	var book_id_before := 0
	var item_id_before := 0
	var pos_before := Vector2i(0, 0)
	for p in placements:
		book_id_before = int(p.get("id", 0))
		item_id_before = int(p.get("item_id", 0))
		pick = int(p.get("index", 0))
		pos_before = Vector2i(int(p.get("x", 0)), int(p.get("y", 0)))
		if book_id_before == B_SWORD:
			break
	if pick < 0 or item_id_before <= 0:
		_ok(false, "书页上那件物件能映射回背包 id（book=%d -> item=%d）" % [book_id_before, item_id_before])
		return

	var r: Dictionary = _game.remove_book_item(pick)
	_ok(str(r.get("type", "")) == "book_removed", "拿下书页上的物件（返回 %s）" % str(r.get("type", "?")))

	var info1: Dictionary = _game.get_book_info()
	_ok(int(info1.get("used_cells", 0)) < used0, "拿下来之后已用格数减少")
	_eq(int(info1.get("placements", []).size()), placements.size() - 1, "件数减少 1")

	# 回到背包：背包里该物件数量 +1
	var bag1: Dictionary = _game.get_bag_info()
	var back := _count_of(bag1, item_id_before)
	_ok(back >= 1, "★ 拿下的物件回到背包（背包里该物件现在有 %d 件）" % back)

	# 再摆回去：证明「拿下 → 回背包 → 又摆上」这条闭环没丢东西。
	# 摆回**它原来的格子**，不要随便挑一个 —— 大剑是 1×3，摆在 y=4 会越界
	# （4+3 > BOOK_H=5），返回 book_fail，看起来像产品 bug，其实是探针坐标写错。
	var again: Dictionary = _game.place_book_item(book_id_before, pos_before.x, pos_before.y)
	_ok(str(again.get("type", "")) == "book_removed" or str(again.get("type", "")) == "book_placed",
		"拿下来的物件还能再摆回书页（返回 %s）" % str(again.get("type", "?")))


# ============================================================ F. 开火件在战斗里生效

func _test_shot_fires_in_combat() -> void:
	print("== F. 开火件在战斗里按冷却开火")
	_game.reset()
	# 落在第 1 层：注入的存档里 atk=10、def=10，只有第 1 层的水母打得过。
	# 默认 floor_no=3 会让 _find_beatable_monster() 一只都找不到，
	# 之后所有开火断言都会被一句「找到可战斗的怪」带过。
	_grant_by_load([[I_SWORD, 1]], 1)

	var placed: Dictionary = _game.place_book_item(B_SWORD, 0, 0)
	if str(placed.get("type", "")) != "book_placed":
		_ok(false, "把大剑摆上书页（返回 %s）" % str(placed.get("type", "?")))
		return
	_ok(true, "大剑已摆上书页")

	# ★ 大剑一发打多少，从 placements 里读，不写死常量 —— 理由同 _measure_item_gains()：
	# 产品调 SWORD_ATK 时这里要跟着走，否则又是一条假红。
	var sword_flat := 0
	var sword_cd := 0
	for p in _game.get_book_info().get("placements", []):
		if int(p.get("id", 0)) == B_SWORD:
			sword_flat = int(p.get("atk_bonus", 0))
			sword_cd = int(p.get("cooldown", 0))
	_ok(sword_flat > 0, "大剑的每发伤害 > 0（读到 %d）" % sword_flat)
	_ok(sword_cd >= 2, "大剑的冷却是多回合（读到 %d），否则「冷却期不开火」这条无从验证" % sword_cd)

	_game.set_monster_ai_enabled(false)
	var cell := _find_beatable_monster()
	if cell.x < 0:
		_ok(false, "找到可战斗的怪")
		_game.set_monster_ai_enabled(true)
		return
	if not _walk_to(cell, true):
		_ok(false, "走到怪旁边")
		_game.set_monster_ai_enabled(true)
		return

	var begin: Dictionary = _game.begin_combat()
	if not bool(begin.get("ok", false)):
		_ok(false, "进入战斗")
		_game.set_monster_ai_enabled(true)
		return

	# 冷却 3 ⇒ 第 1/4/7 回合开火
	var r1: Dictionary = _game.combat_strike()
	var fired1: Array = r1.get("fired", [])
	_ok(fired1.size() >= 1, "第 1 回合有开火（%d 件，%s）" % [fired1.size(), str(fired1)])
	var flat1 := int(r1.get("tool_flat", 0))
	_ok(flat1 >= 1, "第 1 回合 tool_flat=%d 至少包含大剑的一发伤害" % flat1)

	if not bool(r1.get("killed", false)):
		var r2: Dictionary = _game.combat_strike()
		_eq(int(r2.get("tool_flat", 0)), 0, "第 2 回合不开火（冷却 %d）" % sword_cd)
		_eq(int(r2.get("fired", []).size()), 0, "第 2 回合 fired 为空")
		var r3: Dictionary = _game.combat_strike()
		_eq(int(r3.get("tool_flat", 0)), 0, "第 3 回合还在冷却")
		if not bool(r3.get("killed", false)):
			var r4: Dictionary = _game.combat_strike()
			_ok(int(r4.get("tool_flat", 0)) >= sword_flat,
				"第 4 回合重新开火（tool_flat=%d，大剑 %d）" % [int(r4.get("tool_flat", 0)), sword_flat])

	_game.end_combat()
	_game.set_monster_ai_enabled(true)

	# 冷却在战斗结束后必须清零 —— 否则下一场开打时剑还在冷却
	var info: Dictionary = _game.get_book_info()
	var cd_left := -1
	for p in info.get("placements", []):
		if int(p.get("id", 0)) == 1:
			cd_left = int(p.get("cooldown_left", -1))
	_eq(cd_left, 0, "★ 战斗结束后冷却清零（下一场从就绪开始）")


# ============================================================ G. 书页上的潮汐之心

func _test_tide_heart_on_book() -> void:
	print("== G. 书页上的潮汐之心也能触发复活（passive 不能被摆放弄丢）")
	# 先清场：上一组（F）往书页上摆了一把剑，不清掉的话
	# 「书页为空时 placements 是数组」这条会拿别人的残留当自己的结论。
	_game.reset()
	# 潮汐之心（书页 id 11）地图上没有来源，只能从旧背包的 ITEM_REVIVE 转过来，
	# 而 ITEM_REVIVE 同样没有地图来源 —— 所以这里**无法构造真实场景**。
	# 与其假装测过，不如明确记录这个空洞：这条断言只验证「结构上可查询」。
	var info: Dictionary = _game.get_book_info()
	var bag: Dictionary = _game.get_bag_info()
	var has_revive := _count_of(bag, 9) > 0
	_ok(not has_revive, "当前地图不提供潮汐之心（背包里没有）—— 复活路径只能在 unit 层验证")
	_eq((info.get("placements", []) as Array).size(), 0, "书页为空时 placements 是数组")
	_ok(info.has("stash"), "book_info 带 stash 键（未摆放区）")


# ============================================================ H. 存档往返

func _test_save_load() -> void:
	print("== H. 存档往返（书页位置要活下来）")
	_game.reset()
	_grant_by_load([[I_GEM_ATK, 1], [I_SWORD, 1]])
	_game.place_book_item(B_GEM_ATK, 0, 0)
	_game.place_book_item(B_SWORD, 0, 1)

	var info0: Dictionary = _game.get_book_info()
	var used0 := int(info0.get("used_cells", 0))
	var atk0 := int(_game.get_stats().get("atk", 0))
	var placements0: Array = info0.get("placements", [])
	if used0 <= 0:
		_ok(false, "存档前书页上有物件")
		return
	_ok(true, "存档前书页占 %d 格、%d 件" % [used0, placements0.size()])

	var ok_save: bool = _game.save_game(SAVE_PATH)
	_ok(ok_save, "存档成功")

	_game.reset()
	_eq(int(_game.get_book_info().get("used_cells", -1)), 0, "reset() 后书页清空")

	var ok_load: bool = _game.load_game(SAVE_PATH)
	_ok(ok_load, "读档成功")

	var info1: Dictionary = _game.get_book_info()
	_eq(int(info1.get("used_cells", -1)), used0, "读档后书页已用格数还原")
	_eq(int(_game.get_stats().get("atk", 0)), atk0, "读档后 atk 还原")

	# 位置也要还原，不只是「有这么几件」
	var placements1: Array = info1.get("placements", [])
	_eq(placements1.size(), placements0.size(), "读档后物件件数一致")
	var pos_ok := true
	var detail := ""
	for i in range(mini(placements0.size(), placements1.size())):
		var a: Dictionary = placements0[i]
		var b: Dictionary = placements1[i]
		if int(a.get("id", -1)) != int(b.get("id", -2)) \
				or int(a.get("x", -1)) != int(b.get("x", -2)) \
				or int(a.get("y", -1)) != int(b.get("y", -2)):
			pos_ok = false
			detail = "%s/%s vs %s/%s" % [
				str(a.get("id")), str([a.get("x"), a.get("y")]),
				str(b.get("id")), str([b.get("x"), b.get("y")])]
	_ok(pos_ok, "★ 每件物件的 id 与坐标都还原（不只是「件数对」）%s" % ("" if pos_ok else detail))

	# 旧存档兼容：没有 book 键的存档读进来应当是「空书页 + 满背包」，不报错
	_game.reset()
	var ok_old: bool = _game.load_game(SAVE_PATH)
	_ok(ok_old, "重复读档仍成功（幂等）")


# ============================================================ 工具：走动与拾取

## 在第 f 层落地，然后**真的走过去**把能捡的全捡了。返回捡到的件数。
## 不用 reset_to_floor 之后直接改背包 —— 那样测的就不是玩家路径了。
func _loot_floor(f: int) -> int:
	_game.set_monster_ai_enabled(false)
	_game.reset_to_floor(f)
	var got := 0
	for round_i in range(60):
		var t := _nearest_loot()
		if t.x < 0:
			break
		if not _walk_to(t):
			# 走不到（可能被门/怪挡住），放弃这一轮，避免死循环
			break
		got += 1
	_game.set_monster_ai_enabled(true)
	return got


## ★ 用**读档**给玩家一批书页物件。
##
## 为什么不手动往 m_bag 里塞：C++ 的背包成员是私有的，探针没有 setter；
## 也不该为了测试给产品加一个「发道具」的 debug 接口 —— 那种接口一旦存在，
## 以后所有测试都会用它，于是「玩家真的能不能拿到」再也不会被验证。
##
## 读档是产品自身的合法入口（`load_game` 会把 `bag` 数组还原成背包），
## 所以这条路径既真实、又顺手覆盖了「存档里有物件 → 读档后还在」。
## 存档写在 `res://` 而不是 `user://`：沙箱下 user:// 不可写，
## C++ 会静默回退，探针这边看不到任何区别 —— 用一个确定的路径更稳。
##
## ★ 第六十轮（书页变成俄罗斯方块道具）之后，这份存档必须显式带上 `pages`，
##   否则 C++ 会把它当成「老存档」，铺满整个 6×5 —— 本套的用例看不出区别，
##   但那就不是玩家真实的开局状态了（真实开局只有 2 张页、只覆盖 7 格）。
##   这里给的是**铺满全区域**的页：本套测的是「道具摆进去之后数值对不对」，
##   需要一个「随便哪格都能摆」的干净场地。书页这层容器本身由
##   `tools/verify_book_pages.gd` 单独验。
func _grant_by_load(items: Array, floor_no: int = 3) -> bool:
	var bag_arr := []
	for pair in items:
		bag_arr.append({"id": int(pair[0]), "count": int(pair[1])})
	var doc := {
		"version": 1,
		"floor": floor_no,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 0, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false,
		"grid": [],
		"bag": bag_arr,
		"pages": _pages_full_area(),
	}
	var f := FileAccess.open(GRANT_SAVE, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(doc))
	f.close()
	var ok: bool = _game.load_game(GRANT_SAVE)
	return ok


## 铺满整个 6×5 的书页布局：每一行 = 一张 4 格长页 + 一张 2 格短页（4+2 = 6）。
## 与 C++ 的 `book_fill_whole_area()` 是同一套摆法 —— 这里刻意重算而不是
## 读 C++ 的常量，因为探针要能独立发现「产品那边算错了」。
func _pages_full_area() -> Array:
	var out := []
	for y in range(EXPECT_H):
		out.append({"shape": 4, "rot": 0, "x": 0, "y": y})  # PAGE_LINE4
		out.append({"shape": 1, "rot": 0, "x": 4, "y": y})  # PAGE_LINE2
	return out


## 找最近的一个可捡道具格（BFS，门/怪不算中转）。
func _nearest_loot() -> Vector2i:
	var start: Vector2i = _game.get_player_pos()
	var q: Array[Vector2i] = [start]
	var seen := {start: true}
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
			var n: Vector2i = cur + d
			if seen.has(n) or not _in_map(n):
				continue
			var ti: Dictionary = _game.get_tile_info(n.x, n.y)
			var tt := int(ti.get("type", -1))
			if tt == T_STAIRS_UP or tt == T_STAIRS_DOWN or tt == T_EXIT:
				continue
			if tt == T_MONSTER or tt == T_NPC or tt == T_SHOP or tt == T_WALL:
				continue
			if tt == T_DOOR_Y or tt == T_DOOR_B or tt == T_DOOR_R:
				continue
			if not bool(ti.get("walkable", false)):
				continue
			if tt in LOOT_TYPES or tt == 14:  # 14 是金币，也顺路
				if tt in LOOT_TYPES:
					return n
			seen[n] = true
			q.append(n)
	return Vector2i(-1, -1)


## 走到目标格。`stop_before` = true 时只走到它旁边（打怪用：踩上去会开战），
## false 时一路踩上去（捡东西用：拾取就是踩上去的副作用）。
##
## ★ 这里不能图省事直接用 `api.try_move` 算路径：try_move 有副作用
## （拾取、开门、开战、换层），用它来「探路」会把地图改了。
## 所以路径用 BFS 找、每一步读 get_player_pos() 确认真的动了。
func _walk_to(target: Vector2i, stop_before: bool = false) -> bool:
	var path := _bfs(target)
	if path.is_empty():
		return false
	var last := path.size() - 1
	if stop_before and last >= 1:
		last -= 1
	for i in range(1, last + 1):
		if not _step(path[i]):
			return false
	if stop_before:
		return path.size() >= 2 and _game.get_player_pos() == path[path.size() - 2]
	return _game.get_player_pos() == target


func _step(to: Vector2i) -> bool:
	var p: Vector2i = _game.get_player_pos()
	var d := to - p
	if absi(d.x) + absi(d.y) != 1:
		return false
	var r: Dictionary = _game.try_move(d.x, d.y)
	var t := str(r.get("type", ""))
	if t == "blocked" or t == "door_locked" or t == "none" or t == "combat" or t == "stairs":
		return false
	return _game.get_player_pos() == to


## BFS：返回 [from, ..., to]；不可达返回空数组。
## 楼梯/出口可踩但会换层，**不能当中转格**（第四十七轮那个潜伏 21 轮的 bug）。
func _bfs(to: Vector2i) -> Array:
	var from: Vector2i = _game.get_player_pos()
	if from == to:
		return [from]
	var prev := {}
	var seen := {from: true}
	var q: Array[Vector2i] = [from]
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
			var n: Vector2i = cur + d
			if seen.has(n) or not _in_map(n):
				continue
			var ti: Dictionary = _game.get_tile_info(n.x, n.y)
			var tt := int(ti.get("type", -1))
			if tt == T_STAIRS_UP or tt == T_STAIRS_DOWN or tt == T_EXIT:
				continue
			if n != to:
				if tt == T_MONSTER or tt == T_NPC or tt == T_SHOP or tt == T_WALL:
					continue
				if tt == T_DOOR_Y or tt == T_DOOR_B or tt == T_DOOR_R:
					continue
				if not bool(ti.get("walkable", false)):
					continue
			seen[n] = true
			prev[n] = cur
			if n == to:
				var path: Array = [n]
				var c := n
				while prev.has(c):
					c = prev[c]
					path.push_front(c)
				return path
			q.append(n)
	return []


func _in_map(n: Vector2i) -> bool:
	return n.x >= 0 and n.y >= 0 and n.x < int(_game.get_map_width()) and n.y < int(_game.get_map_height())


func _find_beatable_monster() -> Vector2i:
	for y in range(1, 10):
		for x in range(1, 10):
			var ti: Dictionary = _game.get_tile_info(x, y)
			if int(ti.get("type", -1)) != T_MONSTER:
				continue
			var mon: Dictionary = _game.get_monster_info(x, y)
			if bool(mon.get("can_defeat", false)):
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _count_of(bag: Dictionary, item_id: int) -> int:
	var n := 0
	for it in bag.get("items", []):
		if int(it.get("id", 0)) == item_id:
			n += int(it.get("count", 0))
	return n


## 背包里某个背包 id 落在第几个槽位。找不到返 -1。
##
## ★ 这里必须用 `items` 数组的下标 i，不能用条目里自带的 `index` 字段 ——
## 第四十八轮在 verify_bag 上踩过：`index` 是槽位号，而 `items` 是「压缩过的
## 条目列表」，两者在有空格的情况下不是一回事，混用会导致读错东西。
func _slot_of(item_id: int) -> int:
	var items: Array = _game.get_bag_info().get("items", [])
	for i in range(items.size()):
		if int(items[i].get("id", 0)) == item_id:
			return i
	return -1


## 书页上有几件某个书页 id 的物件。
## 第二个参数是历史遗留的占位（早先调用点写成了 `_book_count(1 + 0, 5)`），删掉它
## 会让 5 处调用点全改，而它对判据没有贡献 —— 保留但不再使用。
func _book_count(book_id: int, _unused: int = 0) -> int:
	var n := 0
	for p in _game.get_book_info().get("placements", []):
		if int(p.get("id", 0)) == book_id:
			n += 1
	return n
