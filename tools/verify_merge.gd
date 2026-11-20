extends SceneTree

# =============================================================================
# verify_merge —— 重复道具合成 + 防具升阶（第六十二轮）
#
# 需求来源（用户 m05990 第 3 条，被截断后三次追问才补齐）：
#   「重复道具可以合成升级，效果增强」；
#   规则「2 件同款同品级 → 1 件高一级」；
#   只有红药水 / 蓝药水走重复合成，深海灵药与炸弹**不**走；
#   武器与防具走「道具组合合成」，也就是沿用现有的 5 种升阶材料，
#   所以珊瑚重盾这一轮被纳入可升阶范围，且防御要随品级成长。
#
# 与相邻套件的分工：
#   · verify_grades.gd —— 武器品级（数值/冷却/特效/升阶/掉落/UI 边框）
#   · verify_bag.gd    —— 背包槽位动作（使用/丢弃/堆叠）
#   本套只管「重复合成」与「防具升阶」这两条线。
#
# 本套是**纯数据段**（ClassDB.instantiate 裸 MagicGame，不加载 main.tscn）：
#   合成与升阶都是 C++ 规则，表现层只是把 dragover 转发下来，
#   手势那条路径由 verify_book_ui.gd 与 verify_grades.gd 的 UI 段覆盖。
#
# 跑法（--quit-after 必须有，headless 下 SceneTree 不会自己退出）：
#   APPDATA=<项目内可写目录> godot --headless --path . \
#     --script res://tools/verify_merge.gd --quit-after 600
#
# ⚠️ 五条踩过的坑，写在这里免得下次又踩：
#   1. `bag_index_a/bag_index_c` 是**背包槽位**（get_bag_info().items[i].index），
#      不是 `get_book_info().stash[i]` 的下标。两者在部分场景下恰好相等，
#      于是写错也能过，等背包里出现「不能上书页」的东西（材料）就会错位。
#      本套一律从 get_bag_info() 取 index。
#   2. 书页：1×1 的药水 / 2×2 的重盾都要求落点上**每一格**都有书页，
#      所以存档里的 pages 必须是铺满 30 格的那 10 张页，否则
#      `place_book_item` 会报「这里没有书页」，后面整段连锁失败。
#   3. `bag_add()` 会把所有能带品级的东西的非法 grade 归一成白级，
#      所以存档里写 `grade: 0` 读进来是 1 —— 想造「红级药水」必须显式写 6。
#   4. 药水回复量的下限是 300（`POTION_RED_HEAL`），比例是 10%。
#      白级 100% ⇒ 300、绿级 140% ⇒ 420。别按「1000 血回 10% = 100」算，
#      下限会把它抬到 300，算错会以为产品坏了。
#   5. 老存档（没有 grade 键）必须读成白级 1，不能是 0 ——
#      0 是 GRADE_NONE，`grade_atk_pct` 返回 0，数值会当场归零。
# =============================================================================

## 断言数下界。⚠️ 这个数**必须**跟着断言一起改：
## 断言变少（某段被提前 return 掉、漏了 await）和断言变红是两种故障，
## 前者不会自己冒泡出来 —— 只有下界能抓住它。
const MIN_ASSERTIONS := 52

## 临时文件（跑完即删）。
const GRANT := "res://_merge_grant.json"
const SAVE := "res://_merge_save.json"

## ItemId（src/bag_data.h）
const I_POTION_RED := 1
const I_POTION_BLUE := 2
const I_ELIXIR := 3
const I_GEM_ATK := 4
const I_SHIELD := 7
const I_UP_GREEN := 11
const I_UP_RED := 15

## BookItemId（src/book_data.h）—— 与 ItemId 在 4/5/6/7 上数值重叠，别混用。
const B_SHIELD := 2
const B_POTION_RED := 7

var _fails := 0
var _checks := 0
var _api: Object = null


func _ok(cond: bool, label: String, extra: String = "") -> void:
	_checks += 1
	if cond:
		print("  ok   ", label, ("  " + extra) if extra != "" else "")
	else:
		_fails += 1
		print("  FAIL ", label, ("  " + extra) if extra != "" else "")


func _initialize() -> void:
	_run.call_deferred()


# ================================================================ 存档脚手架

## 铺满 30 格的 10 张页。1×1 / 2×2 的物件只有在这上面才找得到满格落点。
func _pages_full() -> Array:
	var out := []
	for y in range(5):
		out.append({"shape": 4, "rot": 0, "x": 0, "y": y})   # 4 格形状
		out.append({"shape": 1, "rot": 0, "x": 4, "y": y})   # 1 格形状
	return out


func _doc() -> Dictionary:
	return {"version": 2, "floor": 1, "px": 1, "py": 1, "fx": 1, "fy": 0,
		"hp": 500, "max_hp": 1000, "atk": 60, "def": 10, "gold": 0, "exp": 0,
		"level": 1, "key_yellow": 0, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "pages": _pages_full(), "bag": []}


func _grant(doc: Dictionary) -> void:
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	_api.load_game(GRANT)


## 背包条目（按 ItemId 找，找不到返回空字典）。
## ⚠️ 返回的是 get_bag_info() 的条目，`index` 就是 C++ 的背包槽位。
func _bag_slot(item_id: int) -> Dictionary:
	for it in _api.get_bag_info().get("items", []):
		if int(it.get("id", -1)) == item_id:
			return it
	return {}


func _bag_all_of(item_id: int) -> Array:
	var out := []
	for it in _api.get_bag_info().get("items", []):
		if int(it.get("id", -1)) == item_id:
			out.append(it)
	return out


func _bag_count() -> int:
	return int(_api.get_bag_info().get("count", 0))


## 书页未摆放区里某 item_id 的条目。
##
## ⚠️ 为什么数值要读 stash 而不是 bag_dict：`bag_dict()` 只报「这一格装着什么」
##   （id/count/name/usable/grade/is_weapon/can_upgrade/is_potion/can_merge），
##   **没有** atk_bonus / def_bonus / w / h —— 那些是书页视角的字段，
##   只出现在 `book_dict()` 的 stash 段与 placements 段。
##   一开始我拿 bag_dict 找 def_bonus，断言全读到 <null>，
##   看起来像「防御没随品级成长」，其实是找错了出口。
func _stash_item(item_id: int) -> Dictionary:
	for it in _api.get_book_info().get("stash", []):
		if int(it.get("item_id", -1)) == item_id:
			return it
	return {}


## 袋里某 id 的总件数（不是格数 —— 堆叠时格数不变）。
func _bag_units(item_id: int) -> int:
	var n := 0
	for it in _bag_all_of(item_id):
		n += int(it.get("count", 0))
	return n


func _fail_reason(r: Dictionary) -> String:
	var s := String(r.get("reason", ""))
	if s.is_empty():
		var logs: Array = r.get("log", [])
		if not logs.is_empty():
			s = String(logs.back())
	return s


# ================================================================ 主流程

func _run() -> void:
	_api = ClassDB.instantiate("MagicGame")
	if _api == null:
		print("  FAIL MagicGame 类没注册（GDExtension 没加载？）")
		_fails += 1
		_checks += 1
		_finish()
		return
	_api.reset()
	_api.set_monster_ai_enabled(false)

	_part_merge()
	_part_upgrade_defense()
	_part_flags()
	_part_save()

	_finish()


func _finish() -> void:
	for path in [GRANT, SAVE]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	if _checks < MIN_ASSERTIONS:
		print("  断言总数 %d < 下界 %d —— 有测试段没跑到（多半是提前 return）"
			% [_checks, MIN_ASSERTIONS])
		_fails += 1

	print("MERGE_ASSERTIONS=%d" % _checks)
	print("MERGE_RESULT=%s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)


# ================================================================ 1. 重复合成

func _part_merge() -> void:
	print("=== 1. 两件白级红药水 → 一件绿级 ===")
	var doc := _doc()
	doc["bag"] = [{"id": I_POTION_RED, "count": 1, "grade": 1},
		{"id": I_POTION_RED, "count": 1, "grade": 1}]
	_grant(doc)
	_ok(_bag_count() == 2, "开局两格红药水", str(_bag_count()))
	var m1: Dictionary = _api.merge_book_item(0, -1, 1)
	_ok(String(m1.get("type", "")) == "book_merged", "合成成功",
		_fail_reason(m1))
	_ok(int(m1.get("grade", 0)) == 2, "目标升到绿级(2)", str(m1.get("grade")))
	_ok(String(m1.get("grade_name", "")) == "绿", "grade_name=绿",
		String(m1.get("grade_name")))
	_ok(int(m1.get("book_index", 0)) == -1, "目标在背包时 book_index=-1",
		str(m1.get("book_index")))
	_ok(_bag_count() == 1, "合成后只剩一格", str(_bag_count()))
	_ok(_bag_units(I_POTION_RED) == 1, "件数从 2 变 1", str(_bag_units(I_POTION_RED)))
	_ok(int(_bag_slot(I_POTION_RED).get("grade", 0)) == 2,
		"剩下那瓶是绿级", str(_bag_slot(I_POTION_RED).get("grade")))

	print("=== 2. 品级不同被拒（白 + 绿） ===")
	doc["bag"] = [{"id": I_POTION_RED, "count": 1, "grade": 1},
		{"id": I_POTION_RED, "count": 1, "grade": 2}]
	_grant(doc)
	var m2: Dictionary = _api.merge_book_item(0, -1, 1)
	_ok(String(m2.get("type", "")) == "book_fail", "品级不同被拒",
		String(m2.get("type", "")))
	_ok(_fail_reason(m2).contains("品级不同"), "理由说明品级不同", _fail_reason(m2))
	_ok(_bag_count() == 2, "被拒后两格都在", str(_bag_count()))
	_ok(int(_bag_all_of(I_POTION_RED)[0].get("grade", 0)) == 1
		and int(_bag_all_of(I_POTION_RED)[1].get("grade", 0)) == 2,
		"被拒后品级没被改坏")

	print("=== 3. 不同种药水被拒（红 + 蓝） ===")
	doc["bag"] = [{"id": I_POTION_RED, "count": 1, "grade": 1},
		{"id": I_POTION_BLUE, "count": 1, "grade": 1}]
	_grant(doc)
	var m3: Dictionary = _api.merge_book_item(0, -1, 1)
	_ok(String(m3.get("type", "")) == "book_fail", "红蓝不能合",
		String(m3.get("type", "")))
	_ok(_fail_reason(m3).contains("不是同一种药水"), "理由说明不是同一种",
		_fail_reason(m3))
	_ok(_bag_count() == 2, "被拒后两格都在", str(_bag_count()))

	print("=== 4. 非药水被拒（深海灵药） ===")
	# 灵药的价值不在「数量换品级」，刻意不在 item_mergeable 里。
	doc["bag"] = [{"id": I_ELIXIR, "count": 1, "grade": 1},
		{"id": I_ELIXIR, "count": 1, "grade": 1}]
	_grant(doc)
	var m4: Dictionary = _api.merge_book_item(0, -1, 1)
	_ok(String(m4.get("type", "")) == "book_fail", "灵药不能重复合成",
		String(m4.get("type", "")))
	_ok(_fail_reason(m4).contains("红药水"), "理由指出只有红蓝药水", _fail_reason(m4))

	print("=== 5. 同格合成：count=1 拒、count>=2 允许 ===")
	# ★ 第七十九改：这段原来守着**错误的规则**。
	#
	#   原注释写「净效果是白 ×2 → 绿 ×1，凭空涨级」—— 但合成本来就该
	#   **消耗 2 瓶得到 1 瓶**。真正会凭空涨级的是 **count=1**：
	#     count=1 → 扣一件变 0、又升一级 = 白 ×1 → 绿 ×1（白送）。
	#
	#   而玩家捡到第二瓶会自动堆叠成 count=2，那是最常见的合法场景；
	#   一刀切拦"同格"等于让它永远不可用（实测提示「不能拿自己和自己合成」，
	#   用户读作"点合成没反应"）。
	#
	#   5a：count=1 → 必须拒
	doc["bag"] = [{"id": I_POTION_RED, "count": 1, "grade": 1}]
	_grant(doc)
	var m5a: Dictionary = _api.merge_book_item(0, -1, 0)
	_ok(String(m5a.get("type", "")) == "book_fail", "5a count=1 同格合成被拒（真·凭空涨级）",
		String(m5a.get("type", "")))
	# ★ 5d/5e 必须**紧跟 5a**：5b 会把这份存档合掉，之后再读就是合成后的状态了。
	_ok(_fail_reason(m5a).contains("自己"), "5d 理由说明不能自己合自己",
		_fail_reason(m5a))
	_ok(_bag_units(I_POTION_RED) == 1 and int(_bag_slot(I_POTION_RED).get("grade", 0)) == 1,
		"5e count=1 被拒后件数与品级都没变",
		"%d 件 grade=%d" % [_bag_units(I_POTION_RED),
			int(_bag_slot(I_POTION_RED).get("grade", 0))])
	# 5b：count=2 → 必须成功，且 2 瓶变 1 瓶绿
	doc["bag"] = [{"id": I_POTION_RED, "count": 2, "grade": 1}]
	_grant(doc)
	var m5b: Dictionary = _api.merge_book_item(0, -1, 0)
	_ok(String(m5b.get("type", "")) == "book_merged", "5b count=2 同格合成**成功**（2 瓶换 1 瓶绿）",
		String(m5b.get("type", "")))
	var bag5: Array = _api.get_bag_info().get("items", [])
	var g5 := int((bag5[0] as Dictionary).get("grade", -1)) if bag5.size() > 0 else -1
	var c5 := int((bag5[0] as Dictionary).get("count", -1)) if bag5.size() > 0 else -1
	_ok(g5 == 2 and c5 == 1, "5c 合成后是「绿 ×1」（2 瓶消耗掉 1 瓶）",
		"grade=%d count=%d" % [g5, c5])


	print("=== 6. 红级封顶（红 + 红） ===")
	doc["bag"] = [{"id": I_POTION_RED, "count": 1, "grade": 6},
		{"id": I_POTION_RED, "count": 1, "grade": 6}]
	_grant(doc)
	var m6: Dictionary = _api.merge_book_item(0, -1, 1)
	_ok(String(m6.get("type", "")) == "book_fail", "红级不能再合",
		String(m6.get("type", "")))
	_ok(_fail_reason(m6).contains("最高品级"), "理由说明已封顶", _fail_reason(m6))
	_ok(_bag_count() == 2, "被拒后仍是两瓶红", str(_bag_count()))

	print("=== 7. 目标是书页上的药水（背包 + 书页 混着合） ===")
	# 先把一瓶摆上书页，再把背包里剩下那瓶拖上去 ⇒ 书页上那瓶升绿。
	doc["bag"] = [{"id": I_POTION_RED, "count": 2, "grade": 1}]
	_grant(doc)
	var pr: Dictionary = _api.place_book_item(B_POTION_RED, 0, 0)
	_ok(String(pr.get("type", "")) == "book_placed", "红药水摆上书页",
		_fail_reason(pr))
	_ok(_bag_units(I_POTION_RED) == 1, "摆上后袋里还剩 1 瓶",
		str(_bag_units(I_POTION_RED)))
	var bag_idx := int(_bag_slot(I_POTION_RED).get("index", -1))
	_ok(bag_idx >= 0, "找到背包里那瓶的槽位", str(bag_idx))
	var m7: Dictionary = _api.merge_book_item(bag_idx, 0, -1)
	_ok(String(m7.get("type", "")) == "book_merged", "书页上的药水能合成",
		_fail_reason(m7))
	_ok(int(m7.get("book_index", -1)) == 0, "返回 book_index=0",
		str(m7.get("book_index")))
	var pls: Array = _api.get_book_info().get("placements", [])
	if pls.size() > 0:
		_ok(int(pls[0].get("grade", 0)) == 2, "书页上那瓶升到绿级",
			str(pls[0].get("grade")))
	else:
		_ok(false, "书页上有物件")
	_ok(_bag_units(I_POTION_RED) == 0, "袋里那瓶被合掉了",
		str(_bag_units(I_POTION_RED)))


# ================================================================ 2. 防具升阶

func _part_upgrade_defense() -> void:
	print("=== 8. 珊瑚重盾能被淬潮石升阶（白 → 绿，防御 40 → 56） ===")
	var doc := _doc()
	doc["bag"] = [{"id": I_SHIELD, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 1, "grade": 0}]
	_grant(doc)
	var sh := _stash_item(I_SHIELD)
	_ok(int(sh.get("def_bonus", 0)) == 40, "白盾 def_bonus=SHIELD_DEF(40)",
		str(sh.get("def_bonus")))
	_ok(bool(sh.get("can_upgrade", false)), "背包侧 can_upgrade=true（防具也算）")
	_ok(not bool(sh.get("is_weapon", true)),
		"盾不是武器（is_weapon 语义没被改）")
	# upgrade_book_item(material_index, book_index, bag_index)
	var up: Dictionary = _api.upgrade_book_item(1, -1, 0)
	_ok(String(up.get("type", "")) == "book_upgraded", "重盾升阶成功",
		_fail_reason(up))
	_ok(int(up.get("grade", 0)) == 2, "重盾 grade=2", str(up.get("grade")))
	var sh2 := _stash_item(I_SHIELD)
	_ok(int(sh2.get("def_bonus", 0)) == 56, "防御 40×140%=56",
		str(sh2.get("def_bonus")))
	_ok(_bag_slot(I_UP_GREEN).is_empty(), "淬潮石被消耗")

	print("=== 9. 重盾摆上书页：防御真的进属性出口 ===")
	# stats.def 走 def_total() = m_def + book_def_bonus()，是唯一出口。
	var pr: Dictionary = _api.place_book_item(B_SHIELD, 0, 0)
	_ok(String(pr.get("type", "")) == "book_placed", "重盾摆上书页",
		_fail_reason(pr))
	var pl: Array = _api.get_book_info().get("placements", [])
	_ok(pl.size() == 1, "书页上 1 件", str(pl.size()))
	if pl.size() == 1:
		_ok(int(pl[0].get("def_bonus", 0)) == 56, "页上 def_bonus=56",
			str(pl[0].get("def_bonus")))
	var total_def := int(_api.get_stats().get("def", -1))
	_ok(total_def == 66, "stats.def = 10 + 56 = 66", str(total_def))

	print("=== 10. 重盾红级：防御 40×400%=160 ===")
	# 金 → 红用炽血珊瑚（材料 15）。跳级会被拒，所以直接造一件金盾。
	doc["bag"] = [{"id": I_SHIELD, "count": 1, "grade": 5},
		{"id": I_UP_RED, "count": 1, "grade": 0}]
	_grant(doc)
	var up2: Dictionary = _api.upgrade_book_item(1, -1, 0)
	_ok(String(up2.get("type", "")) == "book_upgraded", "金盾升红",
		_fail_reason(up2))
	_ok(int(_stash_item(I_SHIELD).get("def_bonus", 0)) == 160,
		"红盾 def_bonus=160（40×400%）",
		str(_stash_item(I_SHIELD).get("def_bonus")))
	_ok(bool(_stash_item(I_SHIELD).get("can_upgrade", false)),
		"红盾 can_upgrade 仍为 true（类别上可升，实际由『已是最高品级』兜底）")
	_ok(String(_api.place_book_item(B_SHIELD, 0, 0).get("type", "")) == "book_placed",
		"红盾摆上书页")
	_ok(int(_api.get_stats().get("def", -1)) == 170,
		"stats.def = 10 + 160 = 170", str(_api.get_stats().get("def", -1)))

	print("=== 11. 攻击宝石仍然不能升阶（防具放宽不能连带放宽别的） ===")
	doc["bag"] = [{"id": I_GEM_ATK, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 1, "grade": 0}]
	_grant(doc)
	var ng: Dictionary = _api.upgrade_book_item(1, -1, 0)
	_ok(String(ng.get("type", "")) == "book_fail", "宝石不能升阶",
		String(ng.get("type", "")))
	_ok(not bool(_bag_slot(I_GEM_ATK).get("can_upgrade", true)),
		"宝石 can_upgrade=false")


# ================================================================ 3. 界面标志位

func _part_flags() -> void:
	print("=== 12. is_potion / can_merge / can_upgrade 三个出口一致 ===")
	# 界面不许自己做 item_id 比较 —— 规则一改就会悄悄不认，且没有报错。
	# 所以三个出口（bag_dict / stash / placements）都必须说同一句话。
	var doc := _doc()
	doc["bag"] = [{"id": I_POTION_RED, "count": 2, "grade": 1},
		{"id": I_POTION_BLUE, "count": 1, "grade": 6},
		{"id": I_ELIXIR, "count": 1, "grade": 1},
		{"id": I_SHIELD, "count": 1, "grade": 1}]
	_grant(doc)

	var red := _bag_slot(I_POTION_RED)
	_ok(bool(red.get("is_potion", false)), "袋：红药水 is_potion=true")
	_ok(bool(red.get("can_merge", false)), "袋：白级红药水 can_merge=true")
	var blue := _bag_slot(I_POTION_BLUE)
	_ok(bool(blue.get("is_potion", false)), "袋：蓝药水 is_potion=true")
	_ok(not bool(blue.get("can_merge", true)),
		"袋：红级蓝药水 can_merge=false（封顶）")
	_ok(not bool(_bag_slot(I_ELIXIR).get("is_potion", true)),
		"袋：深海灵药 is_potion=false")
	_ok(not bool(_bag_slot(I_ELIXIR).get("can_merge", true)),
		"袋：深海灵药 can_merge=false")

	# stash 段（书页未摆放区 = 背包的另一种看法，必须与 bag_dict 同源）
	var bk: Dictionary = _api.get_book_info()
	var st_red := {}
	for it in bk.get("stash", []):
		if int(it.get("item_id", -1)) == I_POTION_RED:
			st_red = it
	_ok(not st_red.is_empty(), "stash 里有红药水")
	if not st_red.is_empty():
		_ok(bool(st_red.get("is_potion", false)), "stash：is_potion=true")
		_ok(bool(st_red.get("can_merge", false)), "stash：can_merge=true")
		_ok(int(st_red.get("bag_index", -1)) == int(red.get("index", -2)),
			"stash 的 bag_index 与 bag_dict 的 index 一致",
			"stash=%d bag=%d" % [int(st_red.get("bag_index", -1)),
				int(red.get("index", -2))])

	# placements 段（摆上书页之后，判据要跟着搬过去）
	_ok(String(_api.place_book_item(B_POTION_RED, 0, 0).get("type", "")) == "book_placed",
		"红药水摆上书页")
	var pl: Array = _api.get_book_info().get("placements", [])
	if pl.size() == 1:
		_ok(bool(pl[0].get("is_potion", false)), "页上：is_potion=true")
		_ok(bool(pl[0].get("can_merge", false)), "页上：can_merge=true")
		_ok(not bool(pl[0].get("is_weapon", true)), "页上：药水不是武器")
	else:
		_ok(false, "页上 1 件")


# ================================================================ 4. 存档与老存档

func _part_save() -> void:
	print("=== 13. 存档往返：药水品级 + 防具品级都留住 ===")
	# ⚠️ 两瓶药水必须占**两格**（count 各 1）。写成一格 count=2 就变成
	#   「自己和自己合成」，C++ 会正确地拒绝 —— 那是第 5 段验过的规则，
	#   在这里会表现为「先合出绿药水」这一条假红。
	var doc := _doc()
	doc["bag"] = [{"id": I_POTION_RED, "count": 1, "grade": 1},
		{"id": I_POTION_RED, "count": 1, "grade": 1},
		{"id": I_SHIELD, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 2, "grade": 0}]
	_grant(doc)
	# 合出一瓶绿药水（第 0 格合进第 1 格）
	var m: Dictionary = _api.merge_book_item(0, -1, 1)
	_ok(String(m.get("type", "")) == "book_merged", "先合出绿药水", _fail_reason(m))
	# 把盾升到绿：材料下标要在**合并之后**重新取（合并可能让槽位前移）
	var mat_idx := int(_bag_slot(I_UP_GREEN).get("index", -1))
	var sh_idx := int(_bag_slot(I_SHIELD).get("index", -1))
	_ok(mat_idx >= 0 and sh_idx >= 0, "重新取到材料与盾的槽位",
		"mat=%d sh=%d" % [mat_idx, sh_idx])
	var up: Dictionary = _api.upgrade_book_item(mat_idx, -1, sh_idx)
	_ok(String(up.get("type", "")) == "book_upgraded", "盾升到绿", _fail_reason(up))

	_api.save_game(SAVE)
	_api.reset()
	_api.load_game(SAVE)
	var pot := _bag_slot(I_POTION_RED)
	_ok(int(pot.get("grade", 0)) == 2, "往返后药水仍绿", str(pot.get("grade")))
	var shf := _stash_item(I_SHIELD)
	_ok(int(shf.get("grade", 0)) == 2, "往返后盾仍绿", str(shf.get("grade")))
	_ok(int(shf.get("def_bonus", 0)) == 56, "往返后盾 def_bonus 仍是 56",
		str(shf.get("def_bonus")))

	print("=== 14. 药水效果随品级（白 300 / 绿 420） ===")
	# 下限 300 会把「1000 血的 10% = 100」抬到 300，白级因此与改革前逐格相同。
	doc = _doc()
	doc["hp"] = 100   # 留足空间，免得被 m_max_hp 截断
	doc["bag"] = [{"id": I_POTION_RED, "count": 1, "grade": 1}]
	_grant(doc)
	var hp0 := int(_api.get_stats().get("hp", -1))
	_api.use_item(0)
	var hp1 := int(_api.get_stats().get("hp", -1))
	_ok(hp1 - hp0 == 300, "白药水回 300", "%d → %d" % [hp0, hp1])

	doc["hp"] = 100
	doc["bag"] = [{"id": I_POTION_RED, "count": 1, "grade": 2}]
	_grant(doc)
	var hp2 := int(_api.get_stats().get("hp", -1))
	_api.use_item(0)
	var hp3 := int(_api.get_stats().get("hp", -1))
	_ok(hp3 - hp2 == 420, "绿药水回 420（300×140%）", "%d → %d" % [hp2, hp3])

	print("=== 15. 老存档兼容：没有 grade 键 → 白级 1，数值不归零 ===")
	# ⚠️ 必须读成 1。0 会让 grade_atk_pct 返回 0，药水回 0 血、武器加成归零。
	var old := _doc()
	old["bag"] = [{"id": I_POTION_RED, "count": 1},
		{"id": I_SHIELD, "count": 1}]
	_grant(old)
	var op := _bag_slot(I_POTION_RED)
	_ok(int(op.get("grade", -1)) == 1, "老存档药水默认白级", str(op.get("grade")))
	_ok(bool(op.get("is_potion", false)), "老存档药水仍是 is_potion=true")
	_ok(bool(op.get("can_merge", false)), "老存档白药水 can_merge=true")
	var os := _stash_item(I_SHIELD)
	_ok(int(os.get("grade", -1)) == 1, "老存档盾默认白级", str(os.get("grade")))
	_ok(int(os.get("def_bonus", 0)) == 40, "老存档盾防御没归零",
		str(os.get("def_bonus")))
