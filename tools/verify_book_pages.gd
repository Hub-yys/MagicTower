extends SceneTree

# =============================================================================
# verify_book_pages —— 书页（俄罗斯方块式道具）的 C++ 层验证
#
# 需求来源：第六十轮，用户 m02503 需求 4 ——
#   「书页是像俄罗斯方块一样的形状的道具，可以放在上面的书页区域，
#     这样道具袋的东西才能放到书页上」
#
# 用户随后确认的六条设计（m02555 / m02755 / m02795 / m02813）：
#   1. 真俄罗斯方块形状，带旋转
#   2. 格数不一（2 / 3 / 4 格），开局给 2 张
#   3. 开局就已经摆在书页区域中间
#   4. 可从地图格与商店获得（本探针只验数据层，来源见后续改动）
#   5. **可跨页** —— 只要占的每一格都被某张书页覆盖就行
#   6. 商店改卖能进袋的书页道具
#
# 与 verify_book.gd 的分工：
#   · verify_book.gd 验「道具摆进去之后战斗数值对不对」（常驻加成 / 冷却 / 耐久）
#   · 本套验「书页这层容器本身」—— 铺 / 挪 / 转 / 收、覆盖判定、存档往返、老存档兼容
#
# 跑法（必须带 --quit-after，否则 headless 下 SceneTree 不退出会一直挂着）：
#   godot --headless --path . --script res://tools/verify_book_pages.gd --quit-after 400
#
# 三条纪律（踩过的坑，写在这里免得下次又踩）：
#   · reset() 会清空背包。要给道具必须走 load_game（而 load_game 也会 reset），
#     所以「验页操作」和「验道具摆放」必须分成两段，各自 load 一次。
#   · 摆页时不能随手挑 (0,0)：开局 2 张页就摆在那附近，一格重叠就 book_fail。
#     要用「已知空着」的位置，或者手写一份只含指定页的存档。
#   · 「存档里没有 pages 键」和「pages 是空数组」必须分开验 —— 前者是老存档
#     （铺满兼容），后者是玩家把页全收走了（必须真的 0 张）。
# =============================================================================

# 断言数下界守卫：断言变少和断言变红是两种故障，前者不会自己冒出来。
# 实测 33 条；下界取 33 —— 少一条就报红，逼着改的人解释清楚。
const MIN_ASSERTIONS := 38

var _fails := 0
var _checks := 0
var _api = null

const GRANT := "res://_t_pages_grant.json"
const SAVE := "user://_t_pages_save.json"
const OLD := "res://_t_pages_old.json"
const EMPTY := "res://_t_pages_empty.json"

func _ok(cond: bool, label: String) -> void:
	_checks += 1
	if cond:
		print("  ok   %s" % label)
	else:
		_fails += 1
		print("  FAIL %s" % label)

func _initialize() -> void:
	_run.call_deferred()

func _write_doc(path: String, extra: Dictionary) -> void:
	var doc := {
		"version": 1, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": 1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 0, "exp": 0, "level": 1,
		"key_yellow": 1, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "bag": [],
	}
	for k in extra.keys():
		doc[k] = extra[k]
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()

func _covered() -> Dictionary:
	var out := {}
	for p in _api.get_book_info().get("pages", []):
		for rel in p.get("cells_rel", []):
			out[Vector2i(int(p.get("x", 0)) + int(rel[0]),
				int(p.get("y", 0)) + int(rel[1]))] = int(p.get("index", -1))
	return out

func _run() -> void:
	_api = ClassDB.instantiate("MagicGame")

	# ================= 第一段：页操作（不需要背包里有东西）=================
	_api.reset()
	var info: Dictionary = _api.get_book_info()
	_ok(int(info.get("page_count", -1)) == 2, "新开局 2 张书页")
	_ok(int(info.get("page_cells", -1)) == 7, "新开局覆盖 7 格")

	# 开局：方页 2×2 @(1,1) → (1,1)(2,1)(1,2)(2,2)
	#       折角页 @(4,1) → (4,1)(4,2)(5,2)
	# 空着的 2×2 位置：(0,3)(1,3)(0,4)(1,4)
	var r1: Dictionary = _api.place_book_page(5, 0, 0, 3)
	_ok(bool(r1.get("ok", false)), "空地铺方页成功 (%s)" % str(r1.get("type", "")))
	_ok(int(_api.get_book_info().get("page_count", -1)) == 3, "铺完 3 张")

	var r2: Dictionary = _api.place_book_page(5, 0, 0, 3)
	_ok(not bool(r2.get("ok", true)), "同处再铺被拒")
	_ok(str(r2.get("reason", "")).contains("已经有一张"), "拒绝原因：%s" % str(r2.get("reason", "")))

	var r3: Dictionary = _api.place_book_page(5, 0, 5, 0)
	_ok(not bool(r3.get("ok", true)), "越界被拒")

	# 旋转
	var sq := -1
	var ang := -1
	for p in _api.get_book_info().get("pages", []):
		if int(p.get("shape", 0)) == 5:
			sq = int(p.get("index", -1))
		if int(p.get("shape", 0)) == 3:
			ang = int(p.get("index", -1))
	_ok(sq >= 0, "找到方页 index=%d" % sq)
	_ok(ang >= 0, "找到折角页 index=%d" % ang)
	var rr_bad: Dictionary = _api.rotate_book_page(sq)
	_ok(not bool(rr_bad.get("ok", true)), "方页旋转被拒（转了还是原样）")
	_ok(str(rr_bad.get("reason", "")).contains("还是原样"), "拒绝原因：%s" % str(rr_bad.get("reason", "")))
	var rr_ok: Dictionary = _api.rotate_book_page(ang)
	_ok(bool(rr_ok.get("ok", false)), "折角页旋转成功")

	# ★ 第六十五轮（用户 m08021 需求 1）：「旋转几次后就不能旋转了」。
	#
	# 真 bug：判据拿 rot 0 当参照（`page_rot_changes(shape, next_rot)`），
	# 长条页/长页/短页/S 形页只有两种可见朝向，转到 rot 1 之后
	# 「rot 1 → rot 2」又等于 rot 0 的形状，于是被判成「转过来还是原样」而拒绝
	# —— 玩家转一次就再也转不动。
	#
	# 这一段专门守住它：**每种非方页都必须能连转 4 次回到起点**。
	# 只断言「能转一次」是抓不到的（第一次本来就是好的）。
	_write_doc(GRANT, {"pages": [{"shape": 2, "rot": 0, "x": 0, "y": 0}]})  # 长条页 3×1
	_ok(bool(_api.load_game(GRANT)), "读入「1 张长条页」的存档（连转用例）")
	var line_rots: Array = []
	for i in range(4):
		var r4: Dictionary = _api.rotate_book_page(0)
		line_rots.append(bool(r4.get("ok", false)))
	_ok(bool(line_rots[1]) and bool(line_rots[2]) and bool(line_rots[3]),
		"长条页能连转 4 次（不只第一次） ok=%s" % [line_rots])
	var line_pg: Dictionary = _api.get_book_info()["pages"][0]
	_ok(int(line_pg.get("rot", -1)) == 0,
		"转满 4 次回到 rot 0（实测 rot=%d %dx%d）" % [int(line_pg.get("rot", -1)),
			int(line_pg.get("w", -1)), int(line_pg.get("h", -1))])

	# 方页仍然转不动（每一转都必须被拒，不能因为放宽判据而变成能转）
	for i in range(2):
		_ok(not bool(_api.rotate_book_page(sq).get("ok", true)),
			"方页第 %d 次旋转仍被拒（转了还是原样）" % (i + 1))

	# ================= 第二段：道具摆放（需要背包里有东西）=================
	# 手写一份存档：1 张方页 @(0,0) + 背包里 1 颗攻击宝珠（ItemId 4）。
	# 方页覆盖 (0,0)(1,0)(0,1)(1,1)；(2,0) 是空的。
	_write_doc(GRANT, {
		"pages": [{"shape": 5, "rot": 0, "x": 0, "y": 0}],
		"bag": [{"id": 4, "count": 1}],
	})
	_ok(bool(_api.load_game(GRANT)), "读入「1 张页 + 1 颗宝石」的存档")
	var gi: Dictionary = _api.get_book_info()
	_ok(int(gi.get("page_count", -1)) == 1, "页数 = 1（存档里的页，不被开局页叠加）")
	_ok(int(gi.get("page_cells", -1)) == 4, "覆盖 4 格")

	var rbad: Dictionary = _api.place_book_item(5, 2, 0)
	_ok(bool(rbad.get("ok", true)) == false, "没页的格子放道具被拒")
	_ok(str(rbad.get("reason", "")).contains("这里没有书页"), "拒绝原因：%s" % str(rbad.get("reason", "")))
	_ok(_api.get_book_info().get("placements", []).size() == 0, "被拒后没有残留 placement")

	var rok: Dictionary = _api.place_book_item(5, 0, 0)
	_ok(bool(rok.get("ok", false)), "在书页上放宝石成功 (%s)" % str(rok.get("type", "")))
	_ok(int(_api.get_book_info().get("atk_bonus", -1)) == 10, "常驻攻击 +10（GEM_RED_ATK）")

	# ★ 第八十四改：**页上有道具也能拿页**，道具退回背包。
	#
	#   用户截图圈出「这张书页上还摆着东西，先挪走」并写明
	#   「书页有东西，一样可以移动」—— 收走也是移动的一种。
	#
	#   ⚠️ 旧实现"拒绝"不会丢件；新实现"退回"如果写错就会**丢件**，
	#      所以这里必须查"道具真的进了背包、品级没变"。
	var stash_before: Array = _api.get_book_info().get("stash", [])
	var n_before: int = stash_before.size()
	var rrm: Dictionary = _api.remove_book_page(0)
	_ok(bool(rrm.get("ok", false)), "页上有道具**也能拿页**（道具退回背包） [%s]"
		% String(rrm.get("reason", "")))
	_ok(String(rrm.get("type", "")) == "book_page_removed",
		"type == book_page_removed [%s]" % String(rrm.get("type", "")))
	_ok(int(_api.get_book_info().get("page_count", -1)) == 0, "拿掉后 0 张页")
	# 页上那件（宝石）必须回到背包，不能凭空消失
	var stash_after: Array = _api.get_book_info().get("stash", [])
	var found := false
	for it in stash_after:
		if int((it as Dictionary).get("item_id", -1)) == 4:
			found = true
	_ok(found, "页上的道具退回了背包（没丢件） [stash %d -> %d 件]"
		% [n_before, stash_after.size()])
	_ok((_api.get_book_info().get("placements", []) as Array).is_empty(),
		"拿页后没有残留 placement [%d 件]"
		% (_api.get_book_info().get("placements", []) as Array).size())

	# ★ 第八十五改：**移动**书页时，页上的道具要跟着一起平移。
	#
	#   原来移动直接被拒（"先挪走"）；现在改成带着道具走。
	#   失败模式：页动了、道具留在原地 → 道具悬空（非法状态）。
	_write_doc(GRANT, {
		"pages": [{"shape": 4, "rot": 0, "x": 0, "y": 0}],   # 长页 4×1
		"book": [{"id": 7, "x": 0, "y": 0, "grade": 1}],      # 红药水在页上
	})
	_api.load_game(GRANT)
	var mv_before: Array = _api.get_book_info().get("placements", [])
	var mv_y0 := int((mv_before[0] as Dictionary).get("y", -99)) if mv_before.size() > 0 else -99
	var rmv: Dictionary = _api.move_book_page(0, 0, 2)
	_ok(bool(rmv.get("ok", false)), "页上有道具**也能移动页** [%s]"
		% String(rmv.get("reason", "")))
	var mv_after: Array = _api.get_book_info().get("placements", [])
	var mv_y1 := int((mv_after[0] as Dictionary).get("y", -99)) if mv_after.size() > 0 else -99
	_ok(mv_after.size() == 1 and mv_y1 == mv_y0 + 2,
		"道具**跟着页一起平移**（y %d -> %d，不是留在原地）" % [mv_y0, mv_y1])

	# ★ 第八十五改：**旋转**书页时，落在新形状外的道具退回背包。
	_write_doc(GRANT, {
		"pages": [{"shape": 4, "rot": 0, "x": 0, "y": 0}],
		# 两件：一件在页首（转 90° 后仍覆盖），一件在页尾第 4 格（转后落空）
		"book": [{"id": 7, "x": 0, "y": 0, "grade": 1},
			{"id": 7, "x": 3, "y": 0, "grade": 1}],
	})
	_api.load_game(GRANT)
	var rot_before: Dictionary = _api.get_book_info()
	var rb_n: int = (rot_before.get("placements", []) as Array).size()
	var rb_s: int = (rot_before.get("stash", []) as Array).size()
	var rrot: Dictionary = _api.rotate_book_page(0)
	_ok(bool(rrot.get("ok", false)), "页上有道具**也能旋转页** [%s]"
		% String(rrot.get("reason", "")))
	var rot_after: Dictionary = _api.get_book_info()
	var ra_n: int = (rot_after.get("placements", []) as Array).size()
	var ra_s: int = (rot_after.get("stash", []) as Array).size()
	# 转 90° 后 4×1 变 1×4，页尾那件落空 → 退回背包
	_ok(ra_n < rb_n and ra_s > rb_s,
		"落在新形状外的道具**退回背包**（页上 %d -> %d，袋子 %d -> %d）"
			% [rb_n, ra_n, rb_s, ra_s])
	# 关键：总数守恒，不能丢件
	_ok(ra_n + ra_s == rb_n + rb_s, "旋转不丢件（页上+袋子总数守恒）")

	# ================= 第三段：存档往返 =================
	_write_doc(GRANT, {"pages": [{"shape": 5, "rot": 0, "x": 0, "y": 0},
		{"shape": 1, "rot": 0, "x": 3, "y": 0}]})
	_api.load_game(GRANT)
	var before: Dictionary = _api.get_book_info()
	_api.save_game(SAVE)
	var api2 = ClassDB.instantiate("MagicGame")
	_ok(bool(api2.load_game(SAVE)), "读档成功")
	var after: Dictionary = api2.get_book_info()
	_ok(int(after.get("page_count", -1)) == int(before.get("page_count", -2)),
		"往返页数不变（%d）" % int(before.get("page_count", -1)))
	_ok(int(after.get("page_cells", -1)) == int(before.get("page_cells", -2)), "往返覆盖格数不变")

	# ================= 第四段：老存档（没有 pages 键）=================
	_write_doc(OLD, {"book": [{"id": 5, "x": 0, "y": 4, "cd": 0, "dur": 0}]})
	var api3 = ClassDB.instantiate("MagicGame")
	_ok(bool(api3.load_game(OLD)), "读老存档成功")
	var oi: Dictionary = api3.get_book_info()
	_ok(int(oi.get("page_count", -1)) == 10, "老存档铺满 10 张页（实际 %d）" % int(oi.get("page_count", -1)))
	_ok(int(oi.get("page_cells", -1)) == 30, "老存档覆盖全部 30 格（实际 %d）" % int(oi.get("page_cells", -1)))
	_ok(oi.get("placements", []).size() == 1, "老存档里摆好的道具没丢")

	# ================= 第五段：「页全被收走」的存档 =================
	_write_doc(EMPTY, {"pages": [], "book": []})
	var api4 = ClassDB.instantiate("MagicGame")
	_ok(bool(api4.load_game(EMPTY)), "读空页存档成功")
	_ok(int(api4.get_book_info().get("page_count", -1)) == 0, "空 pages 数组 → 0 张页（不被当成老存档铺满）")

	for p in [GRANT, OLD, EMPTY]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))

	if _checks < MIN_ASSERTIONS:
		_fails += 1
		print("  断言总数 %d < 下界 %d —— 有测试段没跑到（多半是漏写 await 或提前 return）"
			% [_checks, MIN_ASSERTIONS])

	print("BOOKPAGES_ASSERTIONS=%d" % _checks)
	print("BOOKPAGES_RESULT=%s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)
