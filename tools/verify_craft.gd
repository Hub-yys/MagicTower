extends SceneTree
# =============================================================================
#  第六十三轮验收：get_craft_info() —— 右键查看「怎么升阶 / 怎么合成」
# =============================================================================
# 用户 m06766 需求 2：「道具增加右键可以查看合成信息」。
#
# 这份探针只验**规则层**（C++ 说的那段文字对不对、够不够、准不准）。
# 面板上右键能不能弹出那块信息区，由 verify_book_ui.gd 的 2-j 用例负责 ——
# 两件事分层验：规则错了不该表现为「界面没弹」，界面没弹也不该盖住规则错。
#
# 为什么文案断言只查关键片段（「淬潮石」「还差 1 颗」）而不是整句对拍：
# 文案是产品的一部分、会被改，探针钉死整句就会在纯措辞调整时假红。
# 但**数字与判定**（need_count / have_count / missing / ready / capped）必须钉死。
#
# 跑法（headless）：
#   APPDATA=$(pwd)/_regression_appdata \
#   "/d/Godot 4.7/Godot_v4.7.2-stable_win64_console.exe" --headless --path . \
#     --script res://tools/verify_craft.gd --quit-after 900
# 输出末行 CRAFT_RESULT=PASS|FAIL，由 tools/regression.sh 的 MARKERS 抓取。
# =============================================================================

const GRANT := "res://_craft_grant.json"

# 断言数守卫：断言被删到不成样子时要报红，而不是静默变「全绿」。
# 现在实跑 56 条，守卫取 48（留 8 条余量给将来微调断言而不必改这里）。
const MIN_ASSERTIONS := 67

# ---- ItemId（背包侧）与 BookItemId（书页侧）是**两套 id 空间**，别混用
const I_POTION_RED := 1
const I_GEM_ATK := 4
const I_SWORD := 6
const I_SHIELD := 7
const I_UP_GREEN := 11
const B_SWORD := 1

var _checks := 0
var _fails := 0


func _ok(cond: bool, desc: String, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("PASS  ", desc)
	else:
		_fails += 1
		print("FAIL  ", desc, ("  实际=" + detail) if detail != "" else "")


# 铺满 30 格的书页：每行一条 4×1 + 一条 1×1。
# 不铺满的话 place/查询会撞「这里没有书页」—— 与产品无关，是探针数据没准备好。
func _pages_full() -> Array:
	var out: Array = []
	for y in range(5):
		out.append({"shape": 4, "rot": 0, "x": 0, "y": y})
		out.append({"shape": 1, "rot": 0, "x": 4, "y": y})
	return out


func _grant(bag: Array, book: Array = []) -> void:
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 500, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 0, "exp": 0, "level": 1,
		"grid": "",
		"bag": bag,
		"book": book,
		"pages": _pages_full(),
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()


func _initialize() -> void:
	_run.call_deferred()


func _lines_text(d: Dictionary) -> String:
	# lines 是 Array[String]；拼起来方便查片段。
	return "\n".join(PackedStringArray(d.get("lines", [])))


func _run() -> void:
	var game: Object = ClassDB.instantiate("MagicGame")
	if game == null:
		print("CRAFT_ASSERTIONS=0")
		print("CRAFT_RESULT=FAIL 无法实例化 MagicGame")
		quit()
		return

	print("=== 1. 升阶材料本身：告诉玩家它能升到哪一级 ===")
	_grant([{"id": I_UP_GREEN, "count": 3, "grade": 0}])
	game.load_game(GRANT)
	var d: Dictionary = game.get_craft_info(-1, 0)
	_ok(bool(d.get("ok", false)), "材料：查询成功")
	_ok(String(d.get("kind", "")) == "material", "材料 kind=material",
		String(d.get("kind", "")))
	_ok(int(d.get("target_grade", 0)) == 2, "淬潮石目标绿级(2)",
		str(d.get("target_grade", -1)))
	_ok(int(d.get("have_count", -1)) == 3, "拥有 3 颗", str(d.get("have_count", -1)))
	_ok(String(d.get("title", "")).contains("淬潮石"), "标题含淬潮石",
		String(d.get("title", "")))
	_ok(_lines_text(d).contains("品级"), "正文提到品级")

	print("=== 2. 白剑 + 袋里没有材料：要说出「还差几颗」 ===")
	_grant([{"id": I_SWORD, "count": 1, "grade": 1}])
	game.load_game(GRANT)
	d = game.get_craft_info(-1, 0)
	_ok(String(d.get("kind", "")) == "upgrade", "武器 kind=upgrade",
		String(d.get("kind", "")))
	_ok(int(d.get("need_item_id", -1)) == I_UP_GREEN, "白剑需要淬潮石(11)",
		str(d.get("need_item_id", -1)))
	_ok(int(d.get("need_count", -1)) == 1, "需要 1 颗", str(d.get("need_count", -1)))
	_ok(int(d.get("have_count", -1)) == 0, "袋里 0 颗", str(d.get("have_count", -1)))
	_ok(int(d.get("missing", -1)) == 1, "还差 1 颗", str(d.get("missing", -1)))
	_ok(not bool(d.get("ready", true)), "未就绪 ready=false")
	_ok(int(d.get("next_grade", -1)) == 2, "下一品级=绿(2)",
		str(d.get("next_grade", -1)))
	_ok(_lines_text(d).contains("还差"), "正文写明还差多少")

	print("=== 3. 白剑 + 袋里有材料：ready=true ===")
	_grant([{"id": I_SWORD, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 2, "grade": 0}])
	game.load_game(GRANT)
	d = game.get_craft_info(-1, 0)
	_ok(bool(d.get("ready", false)), "材料够了 ready=true")
	_ok(int(d.get("missing", -1)) == 0, "missing=0", str(d.get("missing", -1)))
	_ok(int(d.get("have_count", -1)) == 2, "袋里 2 颗", str(d.get("have_count", -1)))
	_ok(_lines_text(d).contains("够了"), "正文说明材料已够")

	print("=== 4. 红剑：已封顶 ===")
	_grant([{"id": I_SWORD, "count": 1, "grade": 6}])
	game.load_game(GRANT)
	d = game.get_craft_info(-1, 0)
	_ok(bool(d.get("capped", false)), "红剑 capped=true")
	_ok(int(d.get("next_grade", -1)) == 6, "next_grade 停在红(6)",
		str(d.get("next_grade", -1)))
	_ok(int(d.get("need_count", -1)) == 0, "封顶时不需要材料",
		str(d.get("need_count", -1)))

	print("=== 5. 珊瑚重盾（防具）也能升 ===")
	_grant([{"id": I_SHIELD, "count": 1, "grade": 1}])
	game.load_game(GRANT)
	d = game.get_craft_info(-1, 0)
	_ok(String(d.get("kind", "")) == "upgrade", "防具 kind=upgrade",
		String(d.get("kind", "")))
	_ok(int(d.get("need_item_id", -1)) == I_UP_GREEN, "防具也要淬潮石",
		str(d.get("need_item_id", -1)))

	print("=== 6. 红药水 1 瓶：合成要 2 瓶 ===")
	_grant([{"id": I_POTION_RED, "count": 1, "grade": 1}])
	game.load_game(GRANT)
	d = game.get_craft_info(-1, 0)
	_ok(String(d.get("kind", "")) == "merge", "药水 kind=merge",
		String(d.get("kind", "")))
	_ok(int(d.get("need_count", -1)) == 2, "需要 2 瓶", str(d.get("need_count", -1)))
	_ok(int(d.get("have_count", -1)) == 1, "只有 1 瓶", str(d.get("have_count", -1)))
	_ok(int(d.get("missing", -1)) == 1, "还差 1 瓶", str(d.get("missing", -1)))
	_ok(not bool(d.get("ready", true)), "未就绪")
	_ok(int(d.get("need_item_id", -1)) == I_POTION_RED, "需要同款红药水",
		str(d.get("need_item_id", -1)))

	print("=== 7. 红药水 2 瓶：ready=true ===")
	_grant([{"id": I_POTION_RED, "count": 1, "grade": 1},
		{"id": I_POTION_RED, "count": 1, "grade": 1}])
	game.load_game(GRANT)
	d = game.get_craft_info(-1, 0)
	_ok(bool(d.get("ready", false)), "两瓶 ready=true")
	_ok(int(d.get("have_count", -1)) == 2, "have_count=2",
		str(d.get("have_count", -1)))
	_ok(int(d.get("next_grade", -1)) == 2, "下一品级=绿(2)",
		str(d.get("next_grade", -1)))

	print("=== 8. 红药水封顶（红级）：不能再合 ===")
	_grant([{"id": I_POTION_RED, "count": 2, "grade": 6}])
	game.load_game(GRANT)
	d = game.get_craft_info(-1, 0)
	_ok(bool(d.get("capped", false)), "红药水 capped=true")
	_ok(int(d.get("need_count", -1)) == 0, "封顶时不需要同款",
		str(d.get("need_count", -1)))

	print("=== 9. 攻击宝珠：既不能升也不能合 ===")
	_grant([{"id": I_GEM_ATK, "count": 1, "grade": 0}])
	game.load_game(GRANT)
	d = game.get_craft_info(-1, 0)
	_ok(String(d.get("kind", "")) == "none", "宝石 kind=none",
		String(d.get("kind", "")))
	_ok(bool(d.get("ok", false)), "宝石查询本身成功（只是没有成长路线）")
	# 名字走书页表 → 「攻击宝珠」；背包表里叫「攻击宝石」。两种都认，别钉死一种。
	var t := String(d.get("title", ""))
	_ok(t.contains("宝珠") or t.contains("宝石"), "标题含宝珠/宝石", t)

	print("=== 10. 书页上的物件（book_index >= 0）===")
	_grant([{"id": I_UP_GREEN, "count": 1, "grade": 0}],
		[{"id": B_SWORD, "x": 0, "y": 0, "cd": 0, "dur": 0, "grade": 1}])
	game.load_game(GRANT)
	d = game.get_craft_info(0, -1)
	_ok(bool(d.get("ok", false)), "书页上查询成功")
	_ok(bool(d.get("on_book", false)), "on_book=true")
	_ok(int(d.get("book_index", -1)) == 0, "book_index=0",
		str(d.get("book_index", -1)))
	_ok(String(d.get("kind", "")) == "upgrade", "书页上的剑 kind=upgrade",
		String(d.get("kind", "")))
	_ok(bool(d.get("ready", false)), "袋里有淬潮石 → ready")
	_ok(int(d.get("have_count", -1)) == 1, "真的数了袋里的材料",
		str(d.get("have_count", -1)))

	print("=== 11. 书页上的药水：袋里还要再有 1 瓶（自己不算袋里的）===")
	_grant([{"id": I_POTION_RED, "count": 1, "grade": 1}],
		[{"id": 7, "x": 0, "y": 0, "cd": 0, "dur": 0, "grade": 1}])
	game.load_game(GRANT)
	d = game.get_craft_info(0, -1)
	_ok(bool(d.get("on_book", false)), "书页上的药水 on_book=true")
	_ok(int(d.get("need_count", -1)) == 1, "书页上只需要袋里再有 1 瓶",
		str(d.get("need_count", -1)))
	_ok(int(d.get("have_count", -1)) == 1, "袋里 1 瓶",
		str(d.get("have_count", -1)))
	_ok(bool(d.get("ready", false)), "ready=true")

	print("=== 12. 查不到：越界/空位都给可显示的文字，不崩 ===")
	d = game.get_craft_info(99, -1)
	_ok(not bool(d.get("ok", true)), "书页越界 ok=false")
	_ok(String(d.get("title", "")) != "", "书页越界仍有 title",
		String(d.get("title", "")))
	d = game.get_craft_info(-1, 999)
	_ok(not bool(d.get("ok", true)), "背包越界 ok=false")
	d = game.get_craft_info(-1, -5)
	_ok(not bool(d.get("ok", true)), "背包负下标 ok=false")

	print("=== 13. 只读：查询不改状态、不动日志 ===")
	_grant([{"id": I_SWORD, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 1, "grade": 0}])
	game.load_game(GRANT)
	var before: Dictionary = game.get_stats()
	var logs_before: int = game.get_log().size()
	game.get_craft_info(-1, 0)
	game.get_craft_info(-1, 1)
	var after: Dictionary = game.get_stats()
	_ok(int(before.get("atk", -1)) == int(after.get("atk", -2)), "查询不改攻击",
		"%d -> %d" % [before.get("atk", -1), after.get("atk", -2)])
	_ok(int(before.get("max_hp", -1)) == int(after.get("max_hp", -2)), "查询不改上限")
	_ok(game.get_log().size() == logs_before, "查询不产生日志",
		"%d -> %d" % [logs_before, game.get_log().size()])
	var bag: Array = game.get_bag_info().get("items", [])
	_ok(int(bag[0].get("grade", 0)) == 1, "查询不改品级",
		str(bag[0].get("grade", -1)))
	_ok(int(bag[1].get("count", 0)) == 1, "查询不消耗材料",
		str(bag[1].get("count", -1)))

	# ---------------------------------------------------------------- 14. 图标配方
	#
	# 第二十九/三十改（用户需求 2）：右键看到的应该是
	#     [剑] + [淬潮石]  =  [绿剑]
	#     [红药水×2]       =  [绿红药水]
	# 而不是一段需要读懂的中文。数据由 C++ 的 `recipe` 给出，界面只负责画。
	print("=== 14. 图标配方 recipe ===")
	_grant([{"id": I_SWORD, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 1, "grade": 0}])
	game.load_game(GRANT)

	# --- 14-a 升阶：两件**不同**的东西相加
	var up: Dictionary = game.get_craft_info(-1, 0)
	_ok(String(up.get("kind", "")) == "upgrade", "14a 剑的 kind == upgrade",
		str(up.get("kind", "")))
	var rec: Dictionary = up.get("recipe", {})
	_ok(not rec.is_empty(), "14b 升阶带 recipe（不是只有文字）",
		"keys=%s" % str(rec.keys()))
	var ins: Array = rec.get("inputs", []) if rec.get("inputs") is Array else []
	_ok(ins.size() == 2, "14c 升阶是两件相加（装备 + 材料）", "inputs=%d" % ins.size())
	if ins.size() == 2:
		var a: Dictionary = ins[0]
		var b: Dictionary = ins[1]
		_ok(int(a.get("item_id", -1)) == I_SWORD and int(a.get("count", 0)) == 1,
			"14d 第一件是装备本身 ×1", "id=%d count=%d" % [int(a.get("item_id", -1)), int(a.get("count", 0))])
		_ok(int(b.get("item_id", -1)) == I_UP_GREEN and int(b.get("count", 0)) == 1,
			"14e 第二件是升阶材料 ×1", "id=%d count=%d" % [int(b.get("item_id", -1)), int(b.get("count", 0))])
		_ok(not String(a.get("sprite", "")).is_empty() and not String(b.get("sprite", "")).is_empty(),
			"14f 两件都带 sprite（界面靠它画图标）",
			"sprites=[%s, %s]" % [String(a.get("sprite", "")), String(b.get("sprite", ""))])
		_ok(int(a.get("grade", 0)) == 1 and int(b.get("grade", 0)) == 0,
			"14g 装备带品级、材料不带（材料自身无品级）",
			"%d / %d" % [int(a.get("grade", -1)), int(b.get("grade", -1))])
	var out: Dictionary = rec.get("output", {}) if rec.get("output") is Dictionary else {}
	_ok(int(out.get("item_id", -1)) == I_SWORD and int(out.get("grade", 0)) == 2,
		"14h 产物是同款、高一品级（白→绿）",
		"id=%d grade=%d" % [int(out.get("item_id", -1)), int(out.get("grade", -1))])
	_ok(String(rec.get("symbol", "")) == "=", "14i 材料够 => symbol 是 =",
		"symbol=%s ready=%s" % [String(rec.get("symbol", "")), str(up.get("ready", false))])

	# --- 14-j 材料不够时 symbol 变 "…"（但仍给出完整公式，玩家看得出要凑什么）
	_grant([{"id": I_SWORD, "count": 1, "grade": 1}])
	game.load_game(GRANT)
	var up2: Dictionary = game.get_craft_info(-1, 0)
	var rec2: Dictionary = up2.get("recipe", {})
	_ok(String(rec2.get("symbol", "")) == "…", "14j 材料不够 => symbol 是 …（公式照样给出）",
		"symbol=%s ready=%s" % [String(rec2.get("symbol", "")), str(up2.get("ready", false))])

	# --- 14-k 合成：同款两瓶，用 count=2 表达，不画两遍
	_grant([{"id": I_POTION_RED, "count": 1, "grade": 1},
		{"id": I_POTION_RED, "count": 1, "grade": 1}])
	game.load_game(GRANT)
	var mg: Dictionary = game.get_craft_info(-1, 0)
	var recm: Dictionary = mg.get("recipe", {})
	var im: Array = recm.get("inputs", []) if recm.get("inputs") is Array else []
	# ★ 第七十三改：改成**两条输入**（`X + Y = Z`）。
	#
	#   用户：「合成弹出的界面 不是 Z = X + Y 不是这样啊（X Y 也可能时同一个道具）」
	#   原来写成「同一瓶 ×2」（一条、count=2），是为了省面板宽度；
	#   但用户从一开始要的就是把图标一个个摆出来。
	_ok(not recm.is_empty() and im.size() == 2, "14k 合成是**两条输入** X + Y（不是「同一瓶 ×2」）",
		"inputs=%d" % im.size())
	if im.size() == 2:
		var a2: Dictionary = im[0]
		var b2: Dictionary = im[1]
		_ok(int(a2.get("count", 0)) == 1 and int(b2.get("count", 0)) == 1,
			"14l 每条输入各 count=1（图标一个个摆）",
			"%d / %d" % [int(a2.get("count", 0)), int(b2.get("count", 0))])
		# 两条可以是同一件道具，但 id 必须一致（合成只认同款）
		_ok(int(a2.get("item_id", -1)) == int(b2.get("item_id", -2)),
			"14m 两条输入是**同款**（X 与 Y 可以是同一个道具，但必须同 id）",
			"%d vs %d" % [int(a2.get("item_id", -1)), int(b2.get("item_id", -2))])
		_ok(not String(a2.get("sprite", "")).is_empty()
				and not String(b2.get("sprite", "")).is_empty(),
			"14n 两条都带 sprite（界面靠它画图标）",
			"[%s, %s]" % [String(a2.get("sprite", "")), String(b2.get("sprite", ""))])
	var outm: Dictionary = recm.get("output", {}) if recm.get("output") is Dictionary else {}
	_ok(int(outm.get("grade", 0)) == 2 and int(outm.get("item_id", -1)) == I_POTION_RED,
		"14o 产物是高一品级的同款药水",
		"id=%d grade=%d" % [int(outm.get("item_id", -1)), int(outm.get("grade", -1))])

	# --- 14-o 不能升也不能合的道具：recipe 为空
	_grant([{"id": I_GEM_ATK, "count": 1, "grade": 0}])
	game.load_game(GRANT)
	var g2: Dictionary = game.get_craft_info(-1, 0)
	_ok(String(g2.get("kind", "")) == "none", "14p 宝石 kind == none", str(g2.get("kind", "")))
	var rec3: Dictionary = g2.get("recipe", {})
	_ok(rec3.is_empty(), "14q 不能升也不能合 => recipe 为空（界面退回纯文字）",
		"keys=%s" % str(rec3.keys()))

	if _checks < MIN_ASSERTIONS:
		_fails += 1
		print("FAIL  断言数不足：实跑 %d < 守卫 %d" % [_checks, MIN_ASSERTIONS])

	print("CRAFT_ASSERTIONS=%d" % _checks)
	print("CRAFT_RESULT=%s" % ("PASS" if _fails == 0 else "FAIL fails=%d" % _fails))
	quit()
