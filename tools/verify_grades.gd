extends SceneTree

# =============================================================================
# verify_grades —— 武器品级（BookGrade）系统的正式回归套（第六十一轮）
#
# 需求来源：用户 m04097 需求 2 —— 武器有白/绿/蓝/紫/金/红六品级，
#   品级同时决定**数值**（grade_atk_pct 100%→400%）、**冷却**（紫起 -1、金起 -2）、
#   **特效**（紫起破防、金起吸血），升阶消耗专属材料且**不许跳级**。
#
# 本套分两段，各自验证不同的东西：
#   · 数据段（用裸 MagicGame，不加载场景）—— C++ 契约：品级数值、升阶规则、
#     材料消耗、取下不丢品级、存档往返、老存档兼容、击杀掉落。
#   · UI 段（加载 main.tscn）—— 表现层：grade_system 能力探测、袋子图标品级色边框、
#     材料拖到武器上真的触发升阶、副标题显示 [绿]。
#
# 与相邻套件的分工：
#   · verify_book.gd      —— 书页物件的**摆放/加成/冷却/耐久**（不含品级）
#   · verify_book_pages.gd —— 书页这层**容器**（铺/挪/转/收、覆盖判定）
#   · verify_book_ui.gd    —— 书页与袋子的**拖拽手势**（不含品级）
#   本套只管「品级」这一条线。
#
# 跑法（必须带 --quit-after：加载场景的探针在 headless 下不会自己退出）：
#   APPDATA=<项目内可写目录> godot --headless --path . \
#     --script res://tools/verify_grades.gd --quit-after 3000
#
# ⚠️ 四条踩过的坑，写在这里免得下次又踩：
#   1. 书页：1×3 的剑要找到「三格全被页覆盖」的位置，所以存档里的 pages
#      必须是**铺满 30 格**的那 10 张页（每行 shape4@x0 + shape1@x4），
#      否则 `place_book_item` 会报「这里没有书页」而让后面整段连锁失败。
#   2. 击杀掉落那段**不能**在循环里 load_game：存档会把 m_kills 还原成 0，
#      「每 3 只掉一颗」永远等不到。必须一次性摆好 9 只怪再打。
#   3. `combat_strike()` 返回的 type 是 "combat_strike"（不是 "combat"），
#      怪死字段是 `killed`（`dead` 是别的语义）；`end_combat()` 打死才带
#      `material_drop`。
#   4. 白级描边色是 #e6e9ec（三个通道都亮），**不能**断言成绿色 ——
#      早期探针把它当绿写过，红得莫名其妙。
# =============================================================================

## 断言数下界。⚠️ 这个数**必须**跟着断言一起改：
## 断言变少（某段被提前 return 掉、漏了 await）和断言变红是两种故障，
## 前者不会自己冒泡出来 —— 只有下界能抓住它。
const MIN_ASSERTIONS := 37

## 临时文件（跑完即删）。
const GRANT := "res://_grades_grant.json"
const SAVE := "res://_grades_save.json"
const UI_GRANT := "res://_grades_ui_grant.json"

## ItemId（src/bag_data.h）
const I_SWORD := 6        # 深海大剑
const I_SHIELD := 7       # 珊瑚重盾（第六十二轮起可升阶的防具）
const I_GEM_ATK := 4      # 攻击宝石（非武器）
const I_UP_GREEN := 11    # 淬潮石 → 绿
const I_UP_RED := 15      # 炽血珊瑚 → 红

var _fails := 0
var _checks := 0

# 数据段的裸实例
var _api: Object = null
# UI 段的场景实例
var main: Node = null
var _uapi: Object = null
var _book: Control = null


func _ok(cond: bool, label: String, extra: String = "") -> void:
	_checks += 1
	if cond:
		print("  ok   ", label, ("  " + extra) if extra != "" else "")
	else:
		_fails += 1
		print("  FAIL ", label, ("  " + extra) if extra != "" else "")


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


# ================================================================ 存档脚手架

## 铺满 30 格的 10 张页。1×3 的剑只有在这上面才找得到连续三格。
func _pages_full() -> Array:
	var out := []
	for y in range(5):
		out.append({"shape": 4, "rot": 0, "x": 0, "y": y})   # 4 格形状
		out.append({"shape": 1, "rot": 0, "x": 4, "y": y})   # 1 格形状
	return out


func _doc() -> Dictionary:
	return {"version": 2, "floor": 1, "px": 1, "py": 1, "fx": 1, "fy": 0,
		"hp": 1000, "max_hp": 1000, "atk": 60, "def": 10, "gold": 0, "exp": 0,
		"level": 1, "key_yellow": 0, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "pages": _pages_full(), "bag": []}


func _grant(doc: Dictionary) -> void:
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	_api.load_game(GRANT)


## 袋子里某 id 的条目（找不到返回空字典）。
func _stash_of(book: Dictionary, item_id: int) -> Dictionary:
	for it in book.get("stash", []):
		if int(it.get("item_id", -1)) == item_id:
			return it
	return {}


func _stash_grade(book: Dictionary, item_id: int) -> int:
	return int(_stash_of(book, item_id).get("grade", -1))


## 袋里 11..15 号升阶材料的**件数**（不是格数）。
func _mat_units(book: Dictionary) -> int:
	var n := 0
	for it in book.get("stash", []):
		var iid := int(it.get("item_id", 0))
		if iid >= 11 and iid <= 15:
			n += int(it.get("count", 0))
	return n


# ================================================================ 主流程

func _run() -> void:
	await _wait(1.2)
	_uapi = main.get("_api")
	_book = main.get_node_or_null("BookPanel")
	if _uapi == null or _book == null:
		print("  FAIL 主场景没起来（api/BookPanel 缺失）")
		_fails += 1
		_checks += 1
		_finish()
		return
	_uapi.set_monster_ai_enabled(false)

	await _part_data()
	await _part_ui()

	_finish()


func _finish() -> void:
	for path in [GRANT, SAVE, UI_GRANT]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	if _checks < MIN_ASSERTIONS:
		print("  断言总数 %d < 下界 %d —— 有测试段没跑到（多半是漏写 await 或提前 return）"
			% [_checks, MIN_ASSERTIONS])
		_fails += 1

	print("GRADES_ASSERTIONS=%d" % _checks)
	print("GRADES_RESULT=%s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)


# ================================================================ 数据段（C++ 契约）

func _part_data() -> void:
	_api = ClassDB.instantiate("MagicGame")
	_api.reset()
	_api.set_monster_ai_enabled(false)

	print("=== 1. 白装基线：数值等于表值（白 = 100%） ===")
	var doc := _doc()
	doc["bag"] = [{"id": I_SWORD, "count": 1, "grade": 1}]
	_grant(doc)
	var bk: Dictionary = _api.get_book_info()
	var sw := _stash_of(bk, I_SWORD)
	_ok(not sw.is_empty(), "背包里有白剑")
	_ok(int(sw.get("grade", 0)) == 1, "白剑 grade=GRADE_WHITE(1)", str(sw.get("grade")))
	_ok(int(sw.get("atk_bonus", 0)) == 50, "白剑 atk_bonus=SWORD_ATK(50)", str(sw.get("atk_bonus")))
	_ok(int(sw.get("cooldown", 0)) == 3, "白剑 cooldown=3", str(sw.get("cooldown")))

	print("=== 2. 淬潮石把白剑升绿：atk 140%，冷却不变，材料消耗 ===")
	doc["bag"] = [{"id": I_SWORD, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 1, "grade": 0}]
	_grant(doc)
	# upgrade_book_item(material_index, book_index, bag_index)
	var up: Dictionary = _api.upgrade_book_item(1, -1, 0)
	_ok(String(up.get("type", "")) == "book_upgraded", "升阶成功", String(up.get("reason", "")))
	_ok(int(up.get("grade", 0)) == 2, "返回 grade=GRADE_GREEN(2)", str(up.get("grade")))
	var bk2: Dictionary = _api.get_book_info()
	_ok(_stash_grade(bk2, I_SWORD) == 2, "武器 grade=2", str(_stash_grade(bk2, I_SWORD)))
	_ok(int(_stash_of(bk2, I_SWORD).get("atk_bonus", 0)) == 70,
		"atk 50×140%=70（不是 69）", str(_stash_of(bk2, I_SWORD).get("atk_bonus")))
	_ok(int(_stash_of(bk2, I_SWORD).get("cooldown", 0)) == 3,
		"绿级不改冷却（仍 3）", str(_stash_of(bk2, I_SWORD).get("cooldown")))
	_ok(_stash_of(bk2, I_UP_GREEN).is_empty(), "淬潮石被消耗")

	print("=== 3. 红材料跳级被拒（白 → 红 必须先绿蓝紫金） ===")
	doc["bag"] = [{"id": I_SWORD, "count": 1, "grade": 1},
		{"id": I_UP_RED, "count": 1, "grade": 0}]
	_grant(doc)
	var skip: Dictionary = _api.upgrade_book_item(1, -1, 0)
	_ok(String(skip.get("type", "")) == "book_fail", "跳级被拒", String(skip.get("type", "")))
	_ok(String(skip.get("reason", "")).contains("材料与下一品级不匹配"),
		"理由说明是品级不匹配", String(skip.get("reason", "")))
	_ok(_stash_grade(_api.get_book_info(), I_SWORD) == 1,
		"被拒后武器仍是白级", str(_stash_grade(_api.get_book_info(), I_SWORD)))

	print("=== 4. 非武器不能升阶 ===")
	doc["bag"] = [{"id": I_GEM_ATK, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 1, "grade": 0}]
	_grant(doc)
	var ng: Dictionary = _api.upgrade_book_item(1, -1, 0)
	_ok(String(ng.get("type", "")) == "book_fail", "攻击宝石不能升阶", String(ng.get("reason", "")))

	print("=== 5. 书页上的武器也能升（品级随身走） ===")
	doc["bag"] = [{"id": I_SWORD, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 1, "grade": 0}]
	_grant(doc)
	var pr: Dictionary = _api.place_book_item(1, 0, 0)   # 参数是 BookItemId
	_ok(String(pr.get("type", "")) == "book_placed", "剑摆上书页", String(pr.get("reason", "")))
	var up2: Dictionary = _api.upgrade_book_item(0, 0, -1)  # 材料在袋 0，目标是书页 0
	_ok(String(up2.get("type", "")) == "book_upgraded", "书页上升阶成功", String(up2.get("reason", "")))
	var pls: Array = _api.get_book_info().get("placements", [])
	if pls.size() > 0:
		_ok(int(pls[0].get("grade", 0)) == 2, "页上 grade=2", str(pls[0].get("grade")))
		_ok(int(pls[0].get("atk_bonus", 0)) == 70, "页上 atk=70", str(pls[0].get("atk_bonus")))
	else:
		_ok(false, "页上有物件")

	print("=== 6. 取下不丢品级 ===")
	_ok(String(_api.remove_book_item(0).get("type", "")) == "book_removed", "取下成功")
	_ok(_stash_grade(_api.get_book_info(), I_SWORD) == 2,
		"取下的剑仍是绿", str(_stash_grade(_api.get_book_info(), I_SWORD)))

	print("=== 7. 存档往返仍是绿 ===")
	_api.save_game(SAVE)
	_api.load_game(SAVE)
	_ok(_stash_grade(_api.get_book_info(), I_SWORD) == 2,
		"往返后仍绿", str(_stash_grade(_api.get_book_info(), I_SWORD)))

	print("=== 8. 老存档兼容：没有 grade 键 → 默认白级（1，不是 0） ===")
	# ⚠️ 必须是 1。0 会让 grade_atk_pct 返回 0，武器加成一夜归零。
	var old := _doc()
	old["bag"] = [{"id": I_SWORD, "count": 1}]   # 刻意不带 grade 键
	_grant(old)
	var so := _stash_of(_api.get_book_info(), I_SWORD)
	_ok(int(so.get("grade", 0)) == 1, "老存档默认白级", str(so.get("grade")))
	_ok(int(so.get("atk_bonus", 0)) == 50, "老存档加成不归零", str(so.get("atk_bonus")))

	print("=== 9. 击杀掉落：每 3 只掉一颗升阶材料 ===")
	# ⚠️ 一次性摆 9 只怪。循环里 load_game 会把 m_kills 还原成 0，
	#    「每 3 只掉一颗」就永远等不到。
	var d9 := _doc()
	var grid9 := []
	for gx in range(2, 11):
		grid9.append({"f": 1, "x": gx, "y": 1, "t": 15, "m": 0})
	d9["grid"] = grid9
	_grant(d9)
	var kills := 0
	var drops := 0
	for i in range(9):
		_api.face_to(1, 0)
		var bc: Dictionary = _api.begin_combat()
		if String(bc.get("type", "")) != "combat_begin":
			_ok(false, "开打失败", String(bc.get("type", "")))
			break
		var guard := 0
		while guard < 60:
			guard += 1
			var st: Dictionary = _api.combat_strike()
			if String(st.get("type", "")) != "combat_strike":
				break
			if bool(st.get("killed", false)):
				break
		var ec: Dictionary = _api.end_combat()
		if String(ec.get("type", "")) == "combat" and bool(ec.get("killed", false)):
			kills += 1
			if ec.has("material_drop"):
				drops += 1
	_ok(kills == 9, "打死 9 只", "kills=%d" % kills)
	_ok(drops == 3, "掉 3 颗材料（m_kills % 3 == 0）", "drops=%d" % drops)
	_ok(_mat_units(_api.get_book_info()) == 3,
		"袋里正好 3 颗", "materials=%d" % _mat_units(_api.get_book_info()))


# ================================================================ UI 段（表现层）

func _part_ui() -> void:
	print("=== 10. UI：品级数据到位（GameApi 能力探测） ===")
	var doc := _doc()
	doc["bag"] = [{"id": I_SWORD, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 1, "grade": 0}]
	var f := FileAccess.open(UI_GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	_uapi.load_game(UI_GRANT)
	main._refresh_bag_panels()
	await _wait(0.4)

	var info: Dictionary = _uapi.get_book_info()
	_ok(bool(info.get("grade_system", false)), "get_book_info 报 grade_system=true")
	var stash: Array = _book.get("_stash")
	_ok(stash.size() == 2, "袋子里 2 件", str(stash.size()))
	var sword_ok := false
	var mat_ok := false
	for it in stash:
		if int(it.get("item_id", 0)) == I_SWORD:
			sword_ok = int(it.get("grade", 0)) == 1 and bool(it.get("is_weapon", false))
		if int(it.get("item_id", 0)) == I_UP_GREEN:
			mat_ok = bool(it.get("is_material", false))
	_ok(sword_ok, "白剑：grade=1 且 is_weapon")
	_ok(mat_ok, "淬潮石：is_material=true")

	print("=== 11. UI：袋子图标边框用**品级色** ===")
	var icons: Array = _book.get("_bag_icons")
	_ok(icons.size() == 2, "画了 2 个图标", str(icons.size()))
	# ★ 第五十八改：这条断言从"白级有白边框"改成**新契约**。
	#
	#   第五十改（用户：「只显示道具本身，不需要道具周围的填充」）去掉了卡片的
	#   样式盒；第五十三改又发现 `_grade_col()` 的判据写错 —— `BookGrade` 的白级
	#   是 **1**、不是 0，于是原来 `< 1` 把白级也放过去，画出一圈**白框**。
	#   现在白级**不画**框，高品级才画。
	#
	#   所以旧断言（白剑必须有白边框）是**故意**不再成立的，必须跟着改。
	# ★ 第六十一改：改成查**卡片类型**，不再查样式盒。
	#
	#   第五十改为「只显示道具本身」把样式盒设空，结果 `Panel` 的命中测试
	#   （按样式盒算）恒 false —— 卡片点不中、任何拖动都不行。
	#   第六十改换成了 `BagCard extends Control`（纯矩形命中），
	#   它**根本没有** `panel` 样式盒，所以"没有可见底色"这条自然成立；
	#   真正该守的是"别退回 Panel"。
	var any_panel := false
	for c in icons:
		if c == null:
			continue
		if c is Panel:
			any_panel = true
	_ok(not any_panel,
		"袋里图标不是 Panel（无卡片底色，且命中测试按矩形而非样式盒）",
		"是 Panel 的卡片数 > 0")
	# 白级不画笔级框：直接查唯一来源 `_grade_col()`。
	var white_col: Color = _book.call("_grade_col", {"grade": 1, "grade_color": "#e6e9ec"})
	_ok(white_col.a < 0.01,
		"白级（grade=1）**不画**品级框",
		"alpha=%.3f" % white_col.a)
	# 绿级要画，而且必须是绿色系（R 明显小于 G）。
	var green_col: Color = _book.call("_grade_col", {"grade": 2, "grade_color": "#4ade80"})
	_ok(green_col.a > 0.5 and green_col.g > green_col.r + 0.2,
		"绿级（grade=2）画绿色系描边",
		"rgba=(%.2f,%.2f,%.2f,%.2f)" % [green_col.r, green_col.g, green_col.b, green_col.a])


	print("=== 12. UI：材料拖到武器上 = 升阶 ===")
	var before := _grade_in_stash(I_SWORD)
	var mat_i := -1
	var sword_i := -1
	for i in range(stash.size()):
		if int(stash[i].get("item_id", 0)) == I_UP_GREEN:
			mat_i = i
		if int(stash[i].get("item_id", 0)) == I_SWORD:
			sword_i = i
	_ok(mat_i >= 0 and sword_i >= 0, "找到材料与武器图标下标",
		"mat=%d sword=%d" % [mat_i, sword_i])
	if mat_i >= 0 and sword_i >= 0:
		# 走真实的 _finish_drag() 分派：把「正在拖的材料」落在武器图标上。
		_book.set("_drag", {"kind": "stash", "index": mat_i,
			"bag_index": int(stash[mat_i].get("bag_index", -1)),
			"is_material": true, "is_weapon": false,
			"id": int(stash[mat_i].get("id", 0)), "w": 1, "h": 1,
			"name": "淬潮石", "sprite": "gem_up_green"})
		_book.set("_drag_over", "bag")
		_book.set("_drop_bag", sword_i)
		_book.call("_finish_drag")
		await _wait(0.3)
	_ok(_grade_in_stash(I_SWORD) == before + 1,
		"升阶成功：%d → %d" % [before, _grade_in_stash(I_SWORD)])

	print("=== 13. UI：副标题显示品级 ===")
	var s2: Array = _book.get("_stash")
	var sw: Dictionary = {}
	for it in s2:
		if int(it.get("item_id", 0)) == I_SWORD:
			sw = it
	_ok(not sw.is_empty(), "升阶后剑还在袋子里")
	if not sw.is_empty():
		var sub_line: String = _book.call("_compact_detail", sw)
		_ok(sub_line.contains("[绿]"), "副标题含 [绿]", sub_line)
		# 完整形态：[绿]　·　深海大剑 1×3　·　攻击 +70（开火）　·　冷却 3 回合
		_ok(sub_line.contains("攻击 +70") and sub_line.contains("冷却 3 回合"),
			"副标题数值按品级现算", sub_line)

	print("=== 14. UI：防具也能吃升阶材料（判 can_upgrade，不是 is_weapon） ===")
	# ★ 第六十二轮补的一条：**这是界面层的判据错误**，不是 C++ 的。
	#   珊瑚重盾的 `is_weapon` 是 false（`book_is_weapon` 刻意不含 BOOK_SHIELD），
	#   但它是可升阶的（`book_upgradable`）。升阶材料拖上去时，`_finish_drag()`
	#   若按 `is_weapon` 分流，就会把这次拖拽**自己拦掉** ——
	#   C++ 那边明明支持，玩家却永远升不了防具，而且没有任何报错。
	#   断言必须走真实的 `_finish_drag()` 分派，不能直接调 `upgrade_book_item`，
	#   否则测的是 C++（已经验过），测不到界面这一层。
	var doc2 := _doc()
	doc2["bag"] = [{"id": I_SHIELD, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 1, "grade": 0}]
	var f2 := FileAccess.open(UI_GRANT, FileAccess.WRITE)
	f2.store_string(JSON.stringify(doc2))
	f2.close()
	_uapi.load_game(UI_GRANT)
	main._refresh_bag_panels()
	await _wait(0.4)
	var st3: Array = _book.get("_stash")
	var sh_i := -1
	var mat_i2 := -1
	for i in range(st3.size()):
		if int(st3[i].get("item_id", 0)) == I_SHIELD:
			sh_i = i
		if int(st3[i].get("item_id", 0)) == I_UP_GREEN:
			mat_i2 = i
	_ok(sh_i >= 0 and mat_i2 >= 0, "袋里有盾与材料",
		"shield=%d mat=%d" % [sh_i, mat_i2])
	if sh_i >= 0 and mat_i2 >= 0:
		_ok(not bool(st3[sh_i].get("is_weapon", true)),
			"盾的 is_weapon=false（语义没被改）")
		_ok(bool(st3[sh_i].get("can_upgrade", false)),
			"盾的 can_upgrade=true（升阶分流必须看这个）")
		var sh_grade_before := int(st3[sh_i].get("grade", 0))
		_book.set("_drag", {"kind": "stash", "index": mat_i2,
			"bag_index": int(st3[mat_i2].get("bag_index", -1)),
			"is_material": true, "is_weapon": false,
			"id": int(st3[mat_i2].get("id", 0)), "w": 1, "h": 1,
			"name": "淬潮石", "sprite": "gem_up_green"})
		_book.set("_drag_over", "bag")
		_book.set("_drop_bag", sh_i)
		_book.call("_finish_drag")
		await _wait(0.3)
		_ok(_grade_in_stash(I_SHIELD) == sh_grade_before + 1,
			"盾升阶成功：%d → %d" % [sh_grade_before, _grade_in_stash(I_SHIELD)])


## 从 GameApi 的 stash 里读某件的品级（-1 = 不在袋里）。
func _grade_in_stash(item_id: int) -> int:
	var st: Array = _uapi.get_book_info().get("stash", [])
	for it in st:
		if int(it.get("item_id", 0)) == item_id:
			return int(it.get("grade", 0))
	return -1
