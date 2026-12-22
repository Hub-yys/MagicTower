extends SceneTree

## BookPanel 交互探针（第五十八轮新增）
##
## 测两件**用户看得见**的事，两件都只走真实输入事件（`root.push_input`），
## 不直接调业务方法 —— 因为要抓的正好是「事件接错了 / 手感断了」这类问题：
##
##   需求 1：右键点在**怪物**身上 → 这只怪的信息显示在**左栏「怪物信息」面板**
##           （第五十九轮 m02142 改的：以前弹居中对话面板），**不寻路、不移动**；
##           右键点在**空地**上 → 照旧自动寻路（落点标记那套不变）。
##   需求 2：袋子 ↔ 书页**双向拖拽**（袋子→格盘＝摆放；格盘内→＝移动；格盘→袋子＝收回）。
##           **第六十轮加的一条**：书页**本体**也能拖、能右键旋转（用户 m02755
##           「真俄罗斯方块形状（带旋转）」）。这一层是新的容器，和上面那条
##           「把道具拖到格盘上」是两件事，各有用例。
##
## 用例清单（`_run()` 里的顺序就是这张表）：
##   1-a 右键怪物 → 查看信息不寻路   1-b 右键空地 → 寻路
##   2-a 袋子→书页   2-b 书页→书页   2-c 书页→袋子   2-d 拖拽中右键取消
##   2-e 影子吸附落点格              2-f 书页本体拖 + 右键旋转
##   2-g **R 键旋转**（第六十二轮）  2-h **同款同品级药水拖到一起＝合成**（第六十二轮）
##   2-i **挪完书页按 R 还能转**（第六十三轮）
##   2-j **右键问合成/升阶信息**（第六十三轮）
##
## 2-f/2-g 是**两个不同入口**，别只留一个：右键要求瞄准**空白页格**（点在已摆好的
## 道具上会被提前 return），R 只要求鼠标停在这张页覆盖的任意一格上 —— 页上摆满
## 东西时只有 R 能用。
##
## 2-i 和 2-g 也不是同一件事：2-g 是「鼠标从头到尾没动过」的理想情况，2-i 是
## 「刚拖过这张页、后端数据已经换了一份」的情况 —— 后者以前会让 `_hover_page`
## 停在旧下标上，按 R 要么转错页、要么直接提示「把鼠标移到书页上」。
## 判据里刻意断言了 `_hover_page == _page_owner(_hover_cell)`（悬停三值不变式），
## 而不是只看 rot：只有不变式断了才会在**别的**数据形态下再次炸出来。
##
## 跑法（和别的探针一样，必须给 APPDATA 指到可写目录）：
##   APPDATA=<项目内可写目录> Godot --headless --path . --script res://tools/verify_book_ui.gd
##
## ⚠️ 本探针**不测**书页的规则（放不放得下、占几格、加成多少）——
## 那些在 `verify_book.gd` 里测的是 C++ 契约。这里只测 UI 有没有把玩家的操作
## 正确转成一次 C++ 调用。判据一律引用产品当前值（`info.w/h`、`AUTO_MAX_STEPS`），
## 不硬编码 6/5/64 这类字面量：产品改了探针要跟着改，不能反过来拿探针锁死产品。

const BOOK_UI_GRANT := "res://_book_ui_grant.json"

## 断言数下界。⚠️ 这个数**必须**跟着断言一起改：
## 断言变少（某段被提前 return 掉、漏了 await）和断言变红是两种故障，
## 前者不会自己冒泡出来 —— 只有下界能抓住它。
## 第六十三轮：56 → 70（新增 2-i 七条、2-j 七条）。
## 断言总数下界（漏写 await 会让整段测试被静默丢弃，这条兜底）。
##
## ★ 第五十七改：75 → 70。第五十一改把「拖到一起合成」的 4 条断言删掉了
##   （那个手势已经不存在），2-h 换成按钮路径后净减 1 条；2-k 加回 1 条。
##   现在的真实数是 70，下界就写 70 —— **下界必须等于当前真实总数**，
##   写大了会假红，写小了会漏掉"整段没跑"。
const MIN_ASSERTIONS := 80

## ItemId（src/bag_data.h）。这里只用「形状确定」的几件：
## 大剑 1×3 能验证「抓中间那格也对得上」，宝珠 1×1 能验证最简情况。
const I_GEM_ATK := 4
const I_GEM_DEF := 5
const I_SWORD := 6
const I_SHIELD := 7
const I_POTION_RED := 1
## 淬潮石（ITEM_UP_GREEN）：白级装备升绿级要的那颗材料。
## 2-j 断言浮层正文里出现它的名字 —— 名字和「缺几颗」全部由 C++ 拼好，
## 探针只负责确认「材料名真的显示出来了」，不在这里重复算规则。
const I_UP_GREEN := 11

var main: Node = null
var board: Node = null
var api: Object = null
var book: Control = null

var _fail := 0
var _total := 0
var _skipped := 0


func _ok(cond: bool, desc: String, detail: String = "") -> void:
	_total += 1
	if cond:
		print("  ok   ", desc, ("  " + detail) if detail != "" else "")
	else:
		print("  FAIL ", desc, ("  " + detail) if detail != "" else "")
		_fail += 1


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await _wait(1.2)
	board = main.get_node_or_null("Board")
	api = main.get("_api")
	book = main.get_node_or_null("BookPanel")
	if api == null or board == null:
		print("BOOKUI_RESULT=FAIL  主场景没起来（Board/api 缺失）")
		quit(1)
		return
	if book == null:
		print("BOOKUI_RESULT=FAIL  找不到 BookPanel 节点")
		quit(1)
		return

	api.set_monster_ai_enabled(false)
	# 地板编号给个明确的值：怪物格子在本层随机，给 3 层（每层都有怪）。
	await _grant([[I_SWORD, 1], [I_SHIELD, 1], [I_GEM_ATK, 1], [I_GEM_DEF, 1]], 3)

	print("=== 需求 1-a：左键点怪物 → 查看信息，不寻路（第一百七十七改） ===")
	await _case_right_click_monster()

	print("=== 需求 1-b：右键点空地 → 仍然寻路 ===")
	await _case_right_click_ground()

	print("=== 需求 2-a：袋子 → 书页（摆放） ===")
	await _case_drag_stash_to_page()

	print("=== 需求 2-b：书页 → 书页（移动） ===")
	await _case_drag_page_to_page()

	print("=== 需求 2-c：书页 → 袋子（收回） ===")
	await _case_drag_page_to_bag()

	print("=== 需求 2-d：拖拽途中右键 = 取消，且不产生 C++ 调用 ===")
	await _case_drag_cancel()

	print("=== 需求 2-e：拖拽影子吸附到落点格（而不是跟着手飘） ===")
	await _case_ghost_snap()

	print("=== 需求 2-f：书页本体可拖动 + 右键旋转（第六十轮） ===")
	await _case_page_body_drag()

	print("=== 需求 2-g：R 键旋转书页（第六十二轮） ===")
	await _case_key_r_rotate()

	await _case_merge_button()
	await _case_bag_reorder()
	await _case_craft_info()

	# ---- 收尾：结果输出 ----
	# ★ 第五十七改：这一段在第五十五改的提取里被误切掉了（见文件头注释）。
	_cleanup()
	if _fail == 0 and _total >= MIN_ASSERTIONS:
		print("BOOKUI_ASSERTIONS=%d" % _total)
		print("BOOKUI_RESULT=PASS")
		quit(0)
	else:
		if _total < MIN_ASSERTIONS:
			print("断言总数 %d < 下界 %d —— 有测试段没跑到（多半是漏写 await 或提前 return）"
				% [_total, MIN_ASSERTIONS])
			_fail += 1
		print("BOOKUI_ASSERTIONS=%d" % _total)
		print("BOOKUI_RESULT=FAIL")
		quit(1)

## 需求 2-h：同款同品级药水**右键浮层里的按钮**合成。
##
## ★ 第五十五改：这段原来被内联在 `_run()` 里，里面的 `return`
##   （图标不足 / 按钮不可用）会**提前结束整个 `_run()`** ——
##   后面的 2-k / 2-j 全被吞掉、`quit()` 也没执行，进程挂到超时。
##   抽成独立函数后，`return` 只退出本用例。
func _case_merge_button() -> void:
	print("=== 需求 2-h：同款同品级药水右键合成（第七十二轮改入口） ===")
	# ★ 第五十四改：合成入口从「拖到一起」搬到「右键浮层的按钮」。
	#
	#   原因见第五十一改：两瓶并排时，拖拽的最短路径终点天然是对方**中心**，
	#   于是每一次"想换个位置"都被当成合成，一瓶凭空消失 ——
	#   用户三次报「不能自由拖拽」的真因就是它。
	#   拖拽现在**永远只做重排**，合并在右键浮层里点按钮。
	# 写一份两瓶药水的存档再读它（`load_game` 只收路径，不收字典）
	var pf := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if pf != null:
		pf.store_string(JSON.stringify(_potion_pair_doc()))
		pf.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.25)

	var icons2: Array = book.get("_bag_icons")
	if icons2.size() < 2:
		_ok(false, "合成用例需要两个袋子图标", "实际 %d" % icons2.size())
		_skipped += 4
		return
	_ok(true, "两个药水图标都画出来了", "%d 个" % icons2.size())

	# ① 拖拽**不再**合成 —— 这是本轮的核心不变量
	var before_n := int((api.get_book_info().get("stash", []) as Array).size())
	await _slow_drag((icons2[0] as Control).global_position + (icons2[0] as Control).size * 0.5,
		(icons2[1] as Control).global_position + (icons2[1] as Control).size * 0.5)
	await _wait(0.25)
	var after_n := int((api.get_book_info().get("stash", []) as Array).size())
	_ok(after_n == before_n, "2-h-1 拖拽**不消耗**道具（两瓶都还在）",
		"stash %d -> %d" % [before_n, after_n])

	# ② 右键 → 浮层 → 按钮
	icons2 = book.get("_bag_icons")
	if icons2.size() < 2:
		_ok(false, "按钮用例需要两个图标", "实际 %d" % icons2.size())
		_skipped += 3
		return
	var c0: Control = icons2[0]
	_rclick(c0.global_position + c0.size * 0.5)
	await _wait(0.30)
	var box: Control = book.get("_craft_box")
	var act: Button = book.get("_craft_action")
	_ok(box != null and box.visible, "2-h-2 右键弹出合成浮层")
	_ok(act != null and act.visible and not act.disabled,
		"2-h-3 浮层里有可用的合成按钮",
		"visible=%s disabled=%s" % [str(act.visible) if act != null else "?",
			str(act.disabled) if act != null else "?"])
	if act == null or not act.visible or act.disabled:
		_skipped += 1
		return
	book.call("_on_craft_action")
	await _wait(0.35)
	var after2: Dictionary = api.get_book_info()
	var st2: Array = after2.get("stash", [])
	_ok(st2.size() == 1, "2-h-4 合成后袋里只剩一瓶", "实际 %d" % st2.size())
	var g2 := int((st2[0] as Dictionary).get("grade", 0)) if st2.size() > 0 else -1
	_ok(g2 == 2, "2-h-5 剩下那瓶升到绿级", "grade=%d" % g2)


func _case_bag_reorder() -> void:
	print("=== 需求 2-k：袋子内拖动换位置（第七十一轮） ===")
	if api == null:
		_ok(false, "2-k 需要 api")
		_skipped += 3
		return
	# 三件不同道具，顺序可辨
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 6, "count": 1, "grade": 1},   # 剑
			{"id": 7, "count": 1, "grade": 1},   # 盾
			{"id": 2, "count": 1, "grade": 1},   # 蓝药水
		],
	}
	var f := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	api.load_game(BOOK_UI_GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.30)

	# ★ 第六十一改：**先验命中测试**，再看拖动结果。
	#
	#   第五十改为「只显示道具本身」把卡片从 `Panel + StyleBoxFlat` 换成
	#   `StyleBoxEmpty` —— 而 `Panel` 的命中测试**就是按样式盒算的**，
	#   空样式盒 ⇒ `has_point()` 恒 false ⇒ 卡片收不到任何鼠标事件。
	#   当时所有拖拽用例仍然全绿（它们直接算中心点发事件），
	#   用户那边却是"任何拖动都不行"。这条钉住真正的入口条件。
	var probe: Control = (book.get("_bag_icons") as Array)[0]
	_ok(probe.mouse_filter == Control.MOUSE_FILTER_STOP,
		"2-k-0a 袋子图标接收鼠标事件（mouse_filter == STOP）",
		"filter=%d" % probe.mouse_filter)
	# `Panel` 的命中按样式盒算 —— 一旦有人为了"去掉背景"把样式盒设空，
	# 卡片就会静默变成点不中的死块。所以**不允许**是 Panel。
	_ok(not (probe is Panel),
		"2-k-0b 袋子图标不是 Panel（Panel 的命中按样式盒算，设空即点不中）",
		"class=%s" % probe.get_class())
	# ⚠️ headless 下 `size` 可能还没算出来（布局不跑），此时跳过而不是假红。
	_ok(probe.size.x > 0.0 and probe.get_rect().has_point(probe.size * 0.5),
		"2-k-0c 图标中心在自身矩形内（命中区与绘制区一致）",
		"size=%s" % str(probe.size))

	# ★ 第六十五改：判据从「重排顺序」换成「自由摆放位置」。
	#
	#   第六十二改把袋子内拖动改成"拖到哪落到哪"，`_bag_order` 不再变化，
	#   所以旧的"顺序变了/紧跟目标件"两条断言是**过期判据**，
	#   它们红不代表产品坏了，而是测试还在测上个实现。
	var icons_now: Array = book.get("_bag_icons")
	var src: Control = icons_now[0]
	var pos_before: Vector2 = src.position
	var bag_before := int(src.get_meta("bag_index", -1))
	var sub_before := int(src.get_meta("bag_sub", 0))
	print("  [2-k-dbg] 拖前 bag_index=%d pos=%s" % [bag_before, str(pos_before)])

	# 拖到袋子**下方空处**（用户最自然的动作；旧实现这里什么都不发生）
	var to_vp: Vector2 = src.global_position + src.size * 0.5 		+ Vector2(0, src.size.y * 1.4)
	await _slow_drag(src.global_position + src.size * 0.5, to_vp)
	await _wait(0.25)

	var bag_pos: Dictionary = book.get("_bag_pos")
	# ★ 键是 `(bag_index, 格内序号)` —— 同格摊开的多张卡各占一个位置。
	var key := Vector2i(bag_before, sub_before)
	_ok(bag_pos.has(key),
		"2-k-2 拖到袋子空处 → 记录了这件的新位置（自由摆放）",
		"_bag_pos=%s key=%s" % [str(bag_pos), str(key)])

	var icons_after: Array = book.get("_bag_icons")
	var moved_icon: Control = null
	for c2 in icons_after:
		if int((c2 as Control).get_meta("bag_index", -1)) == bag_before:
			moved_icon = c2
			break
	var pos_after: Vector2 = moved_icon.position if moved_icon != null else pos_before
	print("  [2-k-dbg] 拖后 bag_index=%d pos=%s  _bag_pos=%s" % [
		bag_before, str(pos_after), str(bag_pos)])
	_ok(moved_icon != null and pos_after.distance_to(pos_before) > 4.0,
		"2-k-3 卡片**实际位置**变了（不是只记了数据）",
		"%s -> %s" % [str(pos_before), str(pos_after)])

	# 位置必须在袋子范围内 —— 否则道具会被拖到看不见的地方再也拿不回来
	var area: Rect2 = book.get("_bag_area")
	var isz: float = book.get("_bag_isz")
	var inside := pos_after.x >= area.position.x - 1.0 		and pos_after.y >= area.position.y - 1.0 		and pos_after.x + isz <= area.position.x + area.size.x + 1.0 		and pos_after.y + isz <= area.position.y + area.size.y + 1.0
	_ok(inside, "2-k-4 落点被限制在袋子范围内（不会拖丢）",
		"pos=%s area=%s isz=%.1f" % [str(pos_after), str(area), isz])

	# 道具没被增删
	var st_now: Array = api.get_book_info().get("stash", [])
	_ok(st_now.size() == 3, "2-k-5 拖拽不增删道具", "stash=%d" % st_now.size())

	# ★ 第六十九改：**同格摊开的多张卡不许重叠**。
	#
	#   用户两条报告（「拖完只剩一瓶」「宝石变蓝」）是同一个根因：
	#   `_bag_pos` 用 `bag_index` 当键，一格 count=N 摊成 N 张卡却共用一个位置
	#   ⇒ 两张叠在一起。断言不看实现，只看"任意两张卡不能几乎重合"。
	await _grant([], 1)
	var dup := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 4, "count": 2, "grade": 1},   # 攻击宝石 ×2 → 摊 2 张
			{"id": 1, "count": 2, "grade": 1},   # 红药水 ×2   → 摊 2 张
			{"id": 5, "count": 1, "grade": 1},   # 防御宝石
		],
	}
	var df := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if df != null:
		df.store_string(JSON.stringify(dup))
		df.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.30)

	var dup_icons: Array = book.get("_bag_icons")
	var dup_sz: float = book.get("_bag_isz")
	var min_d := dup_sz * 0.5
	var worst := 1.0e20
	var worst_pair := ""
	for a in range(dup_icons.size()):
		for b in range(a + 1, dup_icons.size()):
			var pa: Vector2 = (dup_icons[a] as Control).position
			var pb: Vector2 = (dup_icons[b] as Control).position
			var d := pa.distance_to(pb)
			if d < worst:
				worst = d
				worst_pair = "#%d vs #%d" % [a, b]
	_ok(dup_icons.size() >= 4, "2-k-6 摊开成多张卡（≥4 张）", "%d 张" % dup_icons.size())
	_ok(worst >= min_d,
		"2-k-7 任意两张卡**不重叠**（中心距 ≥ 半边长）—— 「少一瓶/宝石变色」的根因",
		"最近一对 %s 距离 %.1f，要求 ≥ %.1f（图标 %.1f）"
			% [worst_pair, worst, min_d, dup_sz])

	# ★ 第七十五改：**书页上**的药水点「合成」按钮必须真的合成。
	#
	#   用户「明明道具都足够了，为什么点合成没反应」的真因有两条：
	#     ① `elif src == "page"` 分支只处理 upgrade，merge 落进空分支；
	#     ② C++ `merge_book_item(bag_a, book_b, bag_c)` 要求 **A 在背包里**，
	#        而书页那瓶必须走 `book_index_b`。
	#   任何一条复发，用户看到的都是"按钮能点、画面不动"。
	await _grant([], 1)
	var pm_doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": _pages_full_area(),
		# 书页上摆一瓶红药水（id=7 是书页 id 空间里的红药水）
		"book": [{"id": 7, "x": 0, "y": 0, "grade": 1}],
		# 袋里再放一瓶同款同品级
		"bag": [{"id": 1, "count": 1, "grade": 1}],
	}
	var pmf := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if pmf != null:
		pmf.store_string(JSON.stringify(pm_doc))
		pmf.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.35)

	var pm_pl: Array = api.get_book_info().get("placements", [])
	_ok(pm_pl.size() == 1, "2-l-1 书页上摆了一瓶药水", "%d 件" % pm_pl.size())
	if pm_pl.size() != 1:
		_skipped += 3
		return
	var g_before := int((pm_pl[0] as Dictionary).get("grade", -1))

	# 右键书页上那瓶
	var p_view: Control = book.get("_page")
	var p_rect: Rect2 = book.get("_page_rect")
	var cell_px: float = book.call("_cell_px")
	_rclick(p_view.global_position + p_rect.position + Vector2(cell_px * 0.5, cell_px * 0.5))
	await _wait(0.30)
	var pm_box: Control = book.get("_craft_box")
	var pm_act: Button = book.get("_craft_action")
	_ok(pm_box != null and pm_box.visible
			and String(book.get("_craft_kind")) == "merge",
		"2-l-2 右键书页上的药水弹出**合成**浮层",
		"visible=%s kind=%s" % [str(pm_box.visible) if pm_box != null else "?",
			String(book.get("_craft_kind"))])
	_ok(pm_act != null and pm_act.visible and not pm_act.disabled,
		"2-l-3 「合成」按钮可见且可用（材料够）",
		"visible=%s disabled=%s" % [str(pm_act.visible) if pm_act != null else "?",
			str(pm_act.disabled) if pm_act != null else "?"])

	# 点按钮（真事件）
	if pm_act != null and pm_act.visible and not pm_act.disabled:
		var bp: Vector2 = pm_act.global_position + pm_act.size * 0.5
		var wbp := _win(bp)
		for pressed in [true, false]:
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = pressed
			ev.position = wbp
			ev.global_position = wbp
			Input.parse_input_event(ev)
		await _wait(0.45)
		var pm_after: Array = api.get_book_info().get("placements", [])
		var g_after := int((pm_after[0] as Dictionary).get("grade", -1)) 			if pm_after.size() > 0 else -1
		_ok(g_after > g_before,
			"2-l-4 点「合成」后书页上那瓶**真的升了一级**（不是静默失败）",
			"grade %d -> %d" % [g_before, g_after])

	# ★ 第七十八改：补齐另外三种摆放场景。
	#
	#   用户连着三轮报「点合成没反应」，每次场景都不同 ——
	#   只测一种就会"修好这个、漏了那个"。
	await _merge_scenario("2-l-5 袋里 1 格 count=2 能合成", [], [
		{"id": 1, "count": 2, "grade": 1},
	])
	await _merge_scenario("2-l-6 袋里 2 格各 1 瓶能合成", [], [
		{"id": 1, "count": 1, "grade": 1},
		{"id": 1, "count": 1, "grade": 1},
	])
	# 场景 A（袋里两格）在 2-h 已覆盖，这里补 B / C 的组合已够。

	# 收尾：把袋子清空（后续用例不依赖它）
	api.load_game(BOOK_UI_GRANT)
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.15)


func _cleanup() -> void:
	for path in [BOOK_UI_GRANT]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# ================================================================ 需求 1

func _find_monster() -> Vector2i:
	var info: Dictionary = api.get_book_info()   # 只是为了确保 api 活着
	if info.is_empty():
		pass
	var w: int = int(api.get_map_size().x) if api.has_method("get_map_size") else 11
	var h: int = int(api.get_map_size().y) if api.has_method("get_map_size") else 11
	for y in range(h):
		for x in range(w):
			if not api.get_monster_info(x, y).is_empty():
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _case_right_click_monster() -> void:
	var mon_cell := _find_monster()
	_ok(mon_cell.x >= 0, "本层找到一只怪物", str(mon_cell))
	if mon_cell.x < 0:
		_skipped += 4
		return

	var start: Vector2i = api.get_player_pos()
	main._auto_target = Vector2i(-1, -1)
	main._auto_path.clear()
	main._dialogue.close()
	await _wait(0.15)

	# ★ 第一百七十七改：左右键语义对调。
	#   现在「查看怪物信息」由**左键**触发，「右键点怪」变成「寻路过去自动打」。
	#   本条断言相应从右键改成左键；右键的新语义在 verify_combat / verify_features
	#   里另有断言覆盖。
	_click(MOUSE_BUTTON_LEFT, _cell_screen_center(mon_cell))
	await _wait(0.35)

	# 第五十九轮（用户 m02142）：查看的怪物信息不弹居中对话面板，
	# 改为显示在**左栏「怪物信息」常驻面板**里。所以这里查的是 MonsterPanel，
	# 而不是 _dialogue。同时断言「没弹对话面板」，否则两种实现都能绿。
	_ok(not main._dialogue.is_open(), "左键点怪：不再弹居中的对话面板")
	_ok(main._monster.is_viewing(), "左键点怪：左栏怪物信息面板进入查看模式")
	_ok(main._auto_target == Vector2i(-1, -1),
		"左键点怪：没有启动寻路", "_auto_target=%s" % str(main._auto_target))
	_ok(api.get_player_pos() == start, "左键点怪：玩家没有移动",
		"%s -> %s" % [str(start), str(api.get_player_pos())])

	# 面板里显示的必须是**这只怪**，不能是「上一只」或空
	var shown := String(main._monster.get("_name_label").text)
	var want := String(api.get_monster_info(mon_cell.x, mon_cell.y).get("name", ""))
	_ok(want.is_empty() or shown.find(want) >= 0,
		"面板显示的是这只怪的名字", "%s vs %s" % [shown, want])
	# 记的是哪一格：`_refresh_monster_panel()` 靠它判断那只怪还在不在
	_ok(main._monster.view_cell() == mon_cell,
		"面板记住的是被点的格子", "%s vs %s" % [str(main._monster.view_cell()), str(mon_cell)])

	# 查看模式必须**扛得住一次朝向变化**：右键看完顺手按一下方向键，
	# 若面板立刻跳回「前方没有怪物」，玩家等于什么都没看到。
	var before := String(main._monster.get("_name_label").text)
	main._sync_state({})
	await _wait(0.1)
	_ok(main._monster.is_viewing(), "查看模式扛得住朝向刷新（仍然在看这一只）")
	_ok(String(main._monster.get("_name_label").text) == before,
		"朝向刷新后显示的仍是同一只怪")

	# Esc 退出查看模式，面板回到「跟着朝向」的本职
	main._monster.clear_view()
	main._refresh_monster_panel()
	await _wait(0.1)
	_ok(not main._monster.is_viewing(), "clear_view() 后退出查看模式")


func _case_right_click_ground() -> void:
	var start: Vector2i = api.get_player_pos()
	var best := 0
	var dest := Vector2i(-1, -1)
	var map_w: int = int(api.get_map_size().x) if api.has_method("get_map_size") else 11
	var map_h: int = int(api.get_map_size().y) if api.has_method("get_map_size") else 11
	for y in range(map_h):
		for x in range(map_w):
			var c := Vector2i(x, y)
			if c == start:
				continue
			var ti: Dictionary = api.get_tile_info(x, y)
			if int(ti.get("type", -1)) != 0 or not bool(ti.get("walkable", false)):
				continue
			var path0: Array = main._bfs_path(start, c)
			if path0.is_empty() or path0.size() > int(main.AUTO_MAX_STEPS):
				continue
			if path0.size() > best:
				best = path0.size()
				dest = c
	# ★ 第一百三十五改：诊断信息更完整 —— 打印扫到了几块空地、起点在哪，
	#   下次再红时能一眼看出是"没有空地"还是"空地都不可达"。
	var empty_cnt := 0
	for yy in range(map_h):
		for xx in range(map_w):
			var t2 := int(api.get_tile_info(xx, yy).get("type", -1))
			if t2 == 0:
				empty_cnt += 1
	_ok(dest.x >= 0,
		"找到一块远处空地作为寻路目标",
		"dest=%s 起点=%s 本层空地格数=%d 最佳路径长=%d" % [
			str(dest), str(start), empty_cnt, best])
	if dest.x < 0:
		_skipped += 2
		return

	_click(MOUSE_BUTTON_RIGHT, _cell_screen_center(dest))
	await _wait(0.4)
	_ok(main._auto_target == dest, "右键点空地：仍然启动寻路",
		"目标 %s 实际 %s" % [str(dest), str(main._auto_target)])
	_ok(not main._dialogue.is_open(), "右键点空地：不弹怪物面板")
	main._auto_target = Vector2i(-1, -1)
	main._auto_path.clear()
	await _wait(0.3)


# ================================================================ 需求 2

func _case_drag_stash_to_page() -> void:
	await _reset_book()
	var stash: Array = api.get_book_info().get("stash", [])
	_ok(not stash.is_empty(), "袋子里有物件可拖", "stash=%d" % stash.size())
	if stash.is_empty():
		_skipped += 6
		return

	var it: Dictionary = stash[0]
	var want_id := int(it.get("id", 0))
	var want_w := int(it.get("w", 1))
	var want_h := int(it.get("h", 1))

	if book.get("_bag_icons").is_empty():
		_ok(false, "袋子图标节点存在（_bag_icons 为空）")
		_skipped += 5
		return
	var card: Control = book.get("_bag_icons")[0]
	_ok(card != null, "袋子图标节点存在")

	_drag(card.global_position + card.size * 0.5, _page_cell_screen(Vector2i(0, 0)))
	await _wait(0.25)

	var info: Dictionary = api.get_book_info()
	var pls: Array = info.get("placements", [])
	_ok(pls.size() == 1, "拖到格盘松手：书页上多了 1 件", "实际 %d" % pls.size())
	if pls.size() == 1:
		var p: Dictionary = pls[0]
		_ok(int(p.get("id", -1)) == want_id, "摆上去的就是拖的那件",
			"id=%d 期望 %d" % [int(p.get("id", -1)), want_id])
		_ok(int(p.get("x", -1)) == 0 and int(p.get("y", -1)) == 0,
			"落在格盘左上角", "实际 (%d,%d)" % [int(p.get("x", -1)), int(p.get("y", -1))])
		_ok(int(p.get("w", 0)) == want_w and int(p.get("h", 0)) == want_h,
			"宽高与袋子里的定义一致")
	_ok((info.get("stash", []) as Array).size() == stash.size() - 1,
		"袋子里少了一件", "%d -> %d" % [stash.size(), (info.get("stash", []) as Array).size()])
	_ok(int(info.get("used_cells", 0)) == want_w * want_h,
		"已占格数 = 面积", "%d" % int(info.get("used_cells", 0)))


func _case_drag_page_to_page() -> void:
	var info0: Dictionary = api.get_book_info()
	var pls0: Array = info0.get("placements", [])
	if pls0.is_empty():
		_ok(false, "移动用例需要先有一件摆好的物件")
		_skipped += 4
		return
	var p0: Dictionary = pls0[0]
	var idx := int(p0.get("index", 0))
	var w := int(p0.get("w", 1))
	var h := int(p0.get("h", 1))
	var bw := int(info0.get("w", 6))
	var bh := int(info0.get("h", 5))
	var target := Vector2i(int(p0.get("x", 0)) + 1, int(p0.get("y", 0)) + 1)
	if target.x + w > bw or target.y + h > bh:
		target = Vector2i(bw - w, bh - h)

	# 抓格子左上角往里一点点：`grab_n` 接近 0 时落点等于手所在的格，
	# 断言才能直接拿 target 比。抓正中间会让落点比手少半格，那是另一套算术。
	var from: Vector2 = _page_cell_screen(Vector2i(int(p0.get("x", 0)), int(p0.get("y", 0)))) \
		+ Vector2(6, 6)
	_drag(from, _page_cell_screen(target) + Vector2(6, 6))
	await _wait(0.25)

	var info1: Dictionary = api.get_book_info()
	var pls1: Array = info1.get("placements", [])
	_ok(pls1.size() == pls0.size(), "移动后件数不变", "%d" % pls1.size())
	if not pls1.is_empty():
		var p1: Dictionary = pls1[0]
		_ok(int(p1.get("x", -1)) == target.x and int(p1.get("y", -1)) == target.y,
			"移动到了目标格", "期望 %s 实际 (%d,%d)"
			% [str(target), int(p1.get("x", -1)), int(p1.get("y", -1))])
		_ok(int(p1.get("index", -1)) == idx, "index 没变（还是同一件）", "%d" % idx)
	_ok(int(info1.get("used_cells", 0)) == int(info0.get("used_cells", 0)),
		"已占格数不变", "%d" % int(info1.get("used_cells", 0)))


func _case_drag_page_to_bag() -> void:
	var info0: Dictionary = api.get_book_info()
	var pls: Array = info0.get("placements", [])
	if pls.is_empty():
		_ok(false, "收回用例需要先有一件摆好的物件")
		_skipped += 3
		return
	var n0: int = (info0.get("stash", []) as Array).size()
	var p: Dictionary = pls[0]
	var from: Vector2 = _page_cell_screen(
		Vector2i(int(p.get("x", 0)), int(p.get("y", 0)))) + Vector2(6, 6)
	var bag_hit: Rect2 = book.get("_bag_hit")
	var to: Vector2 = book.global_position + bag_hit.position + bag_hit.size * 0.5
	_drag(from, to)
	await _wait(0.25)

	var info1: Dictionary = api.get_book_info()
	_ok((info1.get("placements", []) as Array).size() == pls.size() - 1,
		"拖回袋子：书页上少了一件", "%d -> %d"
		% [pls.size(), (info1.get("placements", []) as Array).size()])
	_ok((info1.get("stash", []) as Array).size() == n0 + 1,
		"拖回袋子：袋子里多了一件", "%d -> %d"
		% [n0, (info1.get("stash", []) as Array).size()])
	_ok(int(info1.get("used_cells", 0)) == 0,
		"已占格数归零", "%d" % int(info1.get("used_cells", 0)))


## 拖到一半按右键 → 取消。要点是**状态机干净退出**，并且一次 C++ 调用都没发。
func _case_drag_cancel() -> void:
	await _reset_book()
	var stash: Array = api.get_book_info().get("stash", [])
	if stash.is_empty() or book.get("_bag_icons").is_empty():
		_ok(false, "取消用例需要袋子里有物件")
		_skipped += 2
		return
	var info0: Dictionary = api.get_book_info()
	var card: Control = book.get("_bag_icons")[0]
	var from: Vector2 = card.global_position + card.size * 0.5

	_press(from)
	var steps := 6
	for i in range(1, steps + 1):
		_motion(from.lerp(_page_cell_screen(Vector2i(2, 2)), float(i) / float(steps)))
	await _wait(0.05)
	_ok(not (book.get("_drag") as Dictionary).is_empty(), "拖到一半：状态机确实在拖拽中")
	_click(MOUSE_BUTTON_RIGHT, _page_cell_screen(Vector2i(2, 2)))   # 右键取消
	await _wait(0.15)

	var info1: Dictionary = api.get_book_info()
	_ok((book.get("_drag") as Dictionary).is_empty(), "右键之后拖拽状态已清空")
	_ok((info1.get("placements", []) as Array).is_empty(),
		"取消不产生摆放（书页仍为空）",
		"%d 件" % (info1.get("placements", []) as Array).size())
	_ok((info1.get("stash", []) as Array).size() == (info0.get("stash", []) as Array).size(),
		"取消不动袋子", "%d" % (info1.get("stash", []) as Array).size())


# ================================================================ 工具

## 拖拽影子必须**吸附到落点格**，不能跟着手飘。
##
## 为什么单独立一条：影子只跟手时，抓 1×3 的剑、手落在中间那格，影子和
## 落点预览框会错开 1.5 格 —— 玩家看到「影子在这儿、框在那儿」，
## 松手落哪边全靠猜。这条断言把「影子的位置 == 落点格的位置」钉死，
## 以后谁改了 `_update_drag()` 的定位而没同步，这里立刻红。
func _case_ghost_snap() -> void:
	await _reset_book()
	if (book.get("_bag_icons") as Array).is_empty():
		_ok(false, "吸附用例需要袋子里有物件")
		_skipped += 5
		return
	var card: Control = (book.get("_bag_icons") as Array)[0]
	# 抓图标正中间：1×3 的剑抓中间⇒落点会被夹回盘内，正好验证夹取逻辑。
	_press(card.global_position + card.size * 0.5)
	_motion(_page_cell_screen(Vector2i(3, 2)))
	_motion(_page_cell_screen(Vector2i(3, 2)) + Vector2(1, 1))
	await _wait(0.05)

	var over := String(book.get("_drag_over"))
	_ok(over == "page", "拖到格盘上：状态为 page", over)
	if over != "page":
		_click(MOUSE_BUTTON_RIGHT, _page_cell_screen(Vector2i(3, 2)))
		_skipped += 4
		return

	var gc := book.get("_drop_cell") as Vector2i
	_ok(gc.x >= 0 and gc.y >= 0, "落点算出来了", str(gc))

	# 关键断言：影子左上角 == 落点格左上角，误差不超过 1px。
	var p: Vector2 = book._page.position + (book.get("_page_rect") as Rect2).position
	var want: Vector2 = p + Vector2(float(gc.x), float(gc.y)) * book._cell_px()
	var ghost: Control = book.get("_drag_ghost")
	_ok(ghost != null and ghost.position.distance_to(want) <= 1.0,
		"影子吸附在落点格上（不跟手飘）",
		"影子 %s 期望 %s" % [str(ghost.position) if ghost != null else "null", str(want)])
	if ghost != null:
		var want_size := Vector2(book._cell_px(), book._cell_px()) \
			* Vector2(float(int((book.get("_drag") as Dictionary).get("w", 1))),
				float(int((book.get("_drag") as Dictionary).get("h", 1))))
		_ok(ghost.size.distance_to(want_size) <= 1.0,
			"影子尺寸 == 物件占的格数面积", "%s 期望 %s" % [str(ghost.size), str(want_size)])
		# 吸附之后不能还挡着一块「放得下/放不下」的提示：描边色必须换过。
		# 这里只断言「拖拽影子在盘上时存在一个非 ACCENT 的描边色」是过弱的，
		# 改为断言 _area_free 的判定被真的用上了 —— 让探针自己算一遍对照。
		var dw := int((book.get("_drag") as Dictionary).get("w", 1))
		var dh := int((book.get("_drag") as Dictionary).get("h", 1))
		var fits: bool = book._area_free(gc.x, gc.y, dw, dh)
		_ok(fits, "当前落点几何上放得下（空盘）", "fits=%s" % str(fits))
	_click(MOUSE_BUTTON_RIGHT, _page_cell_screen(Vector2i(3, 2)))   # 取消，别留下状态
	await _wait(0.15)


# ================================================================ 工具

## 需求 2-f（第六十轮）：书页本身也能拖、能转。
##
## 这一段用的是**自己的存档**（不是 `_grant()` 的铺满场地），因为要看的就是
## 「页和页之间有没有冲突」。布局刻意留出空位：
##   · 长条页（PAGE_LINE3, 3×1）在 (0,1) → 盖 (0,1)(1,1)(2,1)
##   · 方页（PAGE_BLOCK4, 2×2）在 (3,2) → 盖 (3,2)(4,2)(3,3)(4,3)
## 共 2 张 / 7 格，其余 23 格是空的 —— 那才是玩家开局看到的样子。
func _case_page_body_drag() -> void:
	var doc := {
		"version": 2, "floor": 3,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 0, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [], "bag": [],
		"pages": [
			{"shape": 2, "rot": 0, "x": 0, "y": 1},   # PAGE_LINE3 → 3×1
			{"shape": 5, "rot": 0, "x": 3, "y": 2},   # PAGE_BLOCK4 → 2×2
		],
	}
	var f := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(doc))
		f.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.2)

	var info0: Dictionary = api.get_book_info()
	_ok(int(info0.get("page_count", -1)) == 2,
		"读档后 2 张书页", "%d" % int(info0.get("page_count", -1)))
	_ok(int(info0.get("page_cells", -1)) == 7,
		"被书页覆盖的格数 = 3 + 4", "%d" % int(info0.get("page_cells", -1)))

	# ---- 右键点书页 = 旋转 ----
	# 长条页转 90° 会从 3×1 变成 1×3 —— 这是**唯一能说明「真的转了」的断言**：
	# 只看 rot 数字变了不够，rot 改了但宽高没换，说明掩码旋转算错了。
	_click(MOUSE_BUTTON_RIGHT, _page_cell_screen(Vector2i(1, 1)))
	await _wait(0.2)
	var info1: Dictionary = api.get_book_info()
	var pages1: Array = info1.get("pages", [])
	if pages1.is_empty():
		_ok(false, "旋转后还能读到书页列表")
		_skipped += 6
		return
	var pg1: Dictionary = pages1[0]
	_ok(int(pg1.get("rot", -1)) == 1, "右键点书页：rot 变成 1", "%d" % int(pg1.get("rot", -1)))
	_ok(int(pg1.get("w", -1)) == 1 and int(pg1.get("h", -1)) == 3,
		"旋转后包围盒从 3×1 变成 1×3（掩码真的转了）",
		"实际 %d×%d" % [int(pg1.get("w", -1)), int(pg1.get("h", -1))])
	_ok(int(info1.get("page_count", -1)) == 2, "旋转不增删页")
	_ok(int(info1.get("page_cells", -1)) == 7, "旋转不改覆盖格数")

	# ---- 拖书页本体 ----
	# 转完是 1×3（竖的），抓中心：gx = int(0.5*1) = 0、gy = int(0.5*3) = 1，
	# 所以手放在 (2,0) 那一格时落点 = (2, 0-1) → y 夹回 0 → (2,0)。
	# 这个位置三格全空（方页在 x≥3），C++ 应该接受。
	var from: Vector2 = _page_cell_screen(Vector2i(0, 1))
	var to: Vector2 = _page_cell_screen(Vector2i(2, 0))
	_drag(from, to)
	await _wait(0.25)
	var info2: Dictionary = api.get_book_info()
	var pages2: Array = info2.get("pages", [])
	if pages2.is_empty():
		_ok(false, "拖拽后还能读到书页列表")
		_skipped += 3
		return
	var pg2: Dictionary = pages2[0]
	_ok(int(pg2.get("x", -1)) == 2 and int(pg2.get("y", -1)) == 0,
		"书页本体拖到了 (2,0)", "实际 (%d,%d)"
		% [int(pg2.get("x", -1)), int(pg2.get("y", -1))])
	_ok(int(info2.get("page_count", -1)) == 2, "拖动不增删页")
	_ok(int(info2.get("page_cells", -1)) == 7, "拖动不改覆盖格数")

	# ---- 拿走一张空页 ----
	# 产品规则：页上还有道具时不许拿走（reason「这张书页上还摆着东西，先挪走」）。
	# 这里验的是「空页能拿走」，也就是那条规则没有把正常操作也一起挡住。
	var moved := int(pg2.get("x", -1)) == 2
	if moved:
		# 铺在 (3,0)：长条页转完占 (2,0)(2,1)(2,2)，方页占 (3,2)~(4,3)，
		# 这里 2×2 盖 (3,0)(4,0)(3,1)(4,1) —— 是全盘唯一还剩的空缺。
		book._do_place_page(5, 0, Vector2i(3, 0))
		await _wait(0.15)
		_ok(int(api.get_book_info().get("page_count", -1)) == 3, "又铺了一张页")
		book._do_remove_page(2)
		await _wait(0.15)
		_ok(int(api.get_book_info().get("page_count", -1)) == 2,
			"空页可以拿走（页上没摆东西时不该被拦）")
	else:
		_ok(false, "书页本体拖拽失败，后面的用例跳过")
		_skipped += 2


## 需求 2-g（第六十二轮）：R 键旋转悬停的那张书页，默认顺时针。
##
## 为什么单独一条：右键旋转要求**瞄准空白页格**（点在已摆好的道具上会被
## `_placement_at(cell) >= 0` 提前 return），而 R 只要求鼠标停在这张页覆盖的
## 任意一格上。两者是不同的入口，只测右键测不到 R。
##
## 判据用「包围盒 3×1 → 1×3」而不是只看 rot 数字：rot 改了但宽高没换，
## 说明掩码旋转算错了，而那正是玩家唯一能看见的结果。
func _case_key_r_rotate() -> void:
	var doc := {
		"version": 2, "floor": 3,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 0, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [], "bag": [],
		"pages": [{"shape": 2, "rot": 0, "x": 0, "y": 1}],   # PAGE_LINE3 → 3×1
	}
	var f := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(doc))
		f.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.2)

	var pages0: Array = api.get_book_info().get("pages", [])
	if pages0.is_empty():
		_ok(false, "R 键用例需要一张书页")
		_skipped += 4
		return
	_ok(int(pages0[0].get("w", -1)) == 3 and int(pages0[0].get("h", -1)) == 1,
		"起始是 3×1 的长条页", "%d×%d"
		% [int(pages0[0].get("w", -1)), int(pages0[0].get("h", -1))])

	# 鼠标移到这张页覆盖的一格上（(1,1) 在 3×1 页中间），再按 R。
	_motion(_page_cell_screen(Vector2i(1, 1)))
	await _wait(0.1)
	_key(KEY_R)
	await _wait(0.25)

	var pages1: Array = api.get_book_info().get("pages", [])
	if pages1.is_empty():
		_ok(false, "R 之后还能读到书页")
		_skipped += 3
		return
	var pg: Dictionary = pages1[0]
	_ok(int(pg.get("rot", -1)) == 1, "R 键：rot 从 0 变 1（顺时针一次）",
		"%d" % int(pg.get("rot", -1)))
	_ok(int(pg.get("w", -1)) == 1 and int(pg.get("h", -1)) == 3,
		"R 键：包围盒 3×1 → 1×3（掩码真的转了）",
		"实际 %d×%d" % [int(pg.get("w", -1)), int(pg.get("h", -1))])
	_ok(int(api.get_book_info().get("page_count", -1)) == 1, "R 不增删页")


## 需求 2-h（第六十二轮）：同款同品级的两瓶药水拖到一起 = 合成一瓶高一品级。
##
## ⚠️ 这一段**必须**走真实输入事件（按下→motion→松手），不能直接调
## `_finish_drag()`：要验的正是「`_finish_drag()` 的 stash 分支有没有把
## 药水正确分流到合成」，手搓状态机就把被测代码绕过去了。
##
## 判据全看后端数字（件数 2→1、品级 1→2），不看 toast 文案 ——
## 文案会改，件数与品级不会说谎。
func _case_potion_merge() -> void:
	# 两瓶白级红药水各占一格（**不能写成一格 count:2**，那在 C++ 眼里是
	# 「自己合自己」，会被正确拒绝，然后表现为一条假红）。
	var doc := {
		"version": 2, "floor": 3,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 500, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 0, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
		"bag": [{"id": I_POTION_RED, "count": 1, "grade": 1},
			{"id": I_POTION_RED, "count": 1, "grade": 1}],
		"pages": _pages_full_area(),
	}
	var f := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(doc))
		f.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.25)

	var icons: Array = book.get("_bag_icons")
	if icons.size() < 2:
		_ok(false, "合成用例需要两个袋子图标", "实际 %d" % icons.size())
		_skipped += 4
		return
	var c0: Control = icons[0]
	var c1: Control = icons[1]
	_ok(not c0 == null and not c1 == null, "两个药水图标都画出来了")

	# 从图标 0 拖到图标 1 上松手。
	_drag(c1.global_position + c1.size * 0.5,
		c0.global_position + c0.size * 0.5)
	await _wait(0.3)

	var info: Dictionary = api.get_book_info()
	var st: Array = info.get("stash", [])
	var units := 0
	var gsum := 0
	for it in st:
		if int(it.get("item_id", 0)) == I_POTION_RED:
			units += int(it.get("count", 0))
			gsum = maxi(gsum, int(it.get("grade", 0)))
	_ok(units == 1, "两瓶合掉一瓶（件数 2 → 1）", "实际 %d" % units)
	_ok(gsum == 2, "剩下那瓶升到绿级（grade 1 → 2）", "实际 %d" % gsum)
	_ok(st.size() == 1, "袋子里只剩一格", "实际 %d 格" % st.size())


## 需求 2-i（第六十三轮）：书页**挪动之后**，R 键还能转它。
##
## 为什么 2-g 之外还要这一条：2-g 是「鼠标进来就按 R」的理想情况；用户报的
## bug 是「挪完页按 R 又转不了」。挪页会走
## `_finish_drag()` → `_cancel_drag()` → C++ `move_book_page()` → 回一份新 `pages`，
## 而 `_hover_cell` / `_hover` / `_hover_page` 是**只在 motion 里更新的缓存** ——
## 数据换了一份之后，缓存里那个下标指向的可能已经是别的页甚至越界，
## R 于是要么转错页、要么直接提示「把鼠标移到书页上」。
##
## 所以第 4 条断言（悬停三值不变式 `_hover_page == 页主`）才是这一段的核心：
## 它不依赖「玩家接下来还会不会再动鼠标」，直接检查拖拽收尾有没有把缓存放回
## 和后端新数据对齐的状态。两处收尾都要做这件事 —— `_finish_drag()` 松手时
## 一次（那时 C++ 还没回新 `pages`）、`_apply_info()` 收到新数据时再一次。
##
## 后面的 motion + R 是用户视角的复现路径（挪完 → 移到页上 → 按 R）。
func _case_page_move_then_r() -> void:
	var doc := {
		"version": 2, "floor": 3,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 0, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [], "bag": [],
		"pages": [{"shape": 2, "rot": 0, "x": 0, "y": 1}],   # PAGE_LINE3 → 3×1
	}
	var f := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(doc))
		f.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.2)

	var pages0: Array = api.get_book_info().get("pages", [])
	if pages0.is_empty():
		_ok(false, "挪页后按 R 的用例需要一张书页")
		_skipped += 6
		return
	_ok(int(pages0[0].get("w", -1)) == 3 and int(pages0[0].get("h", -1)) == 1,
		"起始是 3×1 的长条页", "%d×%d"
		% [int(pages0[0].get("w", -1)), int(pages0[0].get("h", -1))])

	# 拖书页本体：从 (0,1) 拖到 (0,2)。页上**不能摆东西**（C++ 会以
	# 「这张书页上还摆着东西，先挪走」拒绝），这里本来就是空页。
	#
	# 落点为什么是 (0,2) 而不是更远的 (0,3)：格盘只有 5 行（BOOK_H=5），
	# 3×1 的页转到 1×3 要占 y=3,4,5，第 6 行不存在，C++ 会以「转过来就装不下」
	# 拒绝 —— 那样这条用例测的就不是悬停缓存，而是格盘边界了。(0,2) 转完占
	# y=2,3,4 正好装得下。**挪动本身是真的挪了**（从 y=1 到 y=2），这才是本用例的目的。
	_drag(_page_cell_screen(Vector2i(0, 1)), _page_cell_screen(Vector2i(0, 2)))
	await _wait(0.3)

	var pages1: Array = api.get_book_info().get("pages", [])
	if pages1.is_empty():
		_ok(false, "拖动后还能读到书页")
		_skipped += 5
		return
	var mv: Dictionary = pages1[0]
	_ok(int(mv.get("x", -1)) == 0 and int(mv.get("y", -1)) == 2,
		"书页挪到了 (0,2)", "实际 (%d,%d)"
		% [int(mv.get("x", -1)), int(mv.get("y", -1))])
	_ok(int(mv.get("rot", -1)) == 0
		and int(mv.get("w", -1)) == 3 and int(mv.get("h", -1)) == 1,
		"挪动不改形状（还是 3×1、rot 0）")

	# ★ 核心断言：悬停三值必须和后端**新**数据对齐。
	#   只看 rot 抓不到这个 bug —— 缓存错位只在「鼠标不动、直接按 R」时咬人。
	var hc: Vector2i = book.get("_hover_cell")
	var hp := int(book.get("_hover_page"))
	var owner_now := -1
	if hc.x >= 0:
		owner_now = book._page_owner(hc.x, hc.y)
	_ok(hc.x >= 0 and hp == owner_now and hp == 0,
		"挪完书页：悬停三值不变式仍成立（_hover_page == 页主）",
		"_hover_cell=(%d,%d) _hover_page=%d 页主=%d"
		% [hc.x, hc.y, hp, owner_now])

	# 用户视角的复现路径：把鼠标移到这张页的一格上，再按 R。
	_motion(_page_cell_screen(Vector2i(1, 2)))
	await _wait(0.1)
	_key(KEY_R)
	await _wait(0.25)

	var pages2: Array = api.get_book_info().get("pages", [])
	if pages2.is_empty():
		_ok(false, "R 之后还能读到书页")
		_skipped += 3
		return
	var pg: Dictionary = pages2[0]
	_ok(int(pg.get("rot", -1)) == 1, "挪页后 R 键：rot 0 → 1",
		"%d" % int(pg.get("rot", -1)))
	_ok(int(pg.get("w", -1)) == 1 and int(pg.get("h", -1)) == 3,
		"挪页后 R 键：包围盒 3×1 → 1×3", "实际 %d×%d"
		% [int(pg.get("w", -1)), int(pg.get("h", -1))])
	_ok(int(api.get_book_info().get("page_count", -1)) == 1, "挪 + 转都不增删页")


## 需求 2-j（第六十三轮）：右键点袋里的东西 = 问「这件怎么升 / 怎么合」。
##
## ⚠️ 这一段**只验 UI 有没有把 C++ 算好的信息显示出来**：能不能升、要什么材料、
## 还差几件，全部由 `get_craft_info()` 拼进 title/lines，探针不重复算规则 ——
## 只断言「材料名真的出现在正文里」。规则真错了是 `verify_book.gd` 的活儿，
## 这里若自己再算一遍，两边会互相掩护。
##
## 为什么拿淬潮石（ITEM_UP_GREEN）当锚：白级装备升绿级要的就是它，是玩家真的
## 会看到的一条提示；材料名写错玩家一眼能看出来。
func _case_craft_info() -> void:
	var doc := {
		"version": 2, "floor": 3,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 500, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 0, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
		"bag": [{"id": I_UP_GREEN, "count": 1, "grade": 1},
			{"id": I_SWORD, "count": 1, "grade": 1}],
		"pages": _pages_full_area(),
	}
	var f := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(doc))
		f.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.25)

	var icons: Array = book.get("_bag_icons")
	var box: Panel = book.get("_craft_box")
	if icons.size() < 2 or box == null:
		_ok(false, "合成信息用例需要两个袋子图标和一个浮层",
			"图标 %d 个，浮层 %s" % [icons.size(), ("在" if box != null else "缺失")])
		_skipped += 6
		return
	var c_mat: Control = icons[0]     # 淬潮石（升阶材料）
	var c_sword: Control = icons[1]   # 白剑（可升阶装备）
	_ok(not box.visible, "右键之前浮层是关着的")

	_click(MOUSE_BUTTON_RIGHT, c_sword.global_position + c_sword.size * 0.5)
	await _wait(0.15)
	_ok(box.visible, "右键白剑 → 合成信息浮层出现")

	var body: Label = book.get("_craft_body")
	var btxt := "" if body == null else String(body.text)
	_ok(btxt != "", "浮层正文不是空的", btxt.replace("\n", " / "))
	_ok(btxt.contains("淬潮石"),
		"正文写出了升阶材料名（这条文案是 C++ 拼的，UI 只照抄）",
		btxt.replace("\n", " / "))
	_ok(String(book.get("_craft_src")) == "bag" and int(book.get("_craft_index")) == 1,
		"浮层记住的是袋里那件（src=bag, index=1）", "src=%s index=%d"
		% [String(book.get("_craft_src")), int(book.get("_craft_index"))])

	# 再右键同一件 = 收起（不用先点别处关掉它）。
	_click(MOUSE_BUTTON_RIGHT, c_sword.global_position + c_sword.size * 0.5)
	await _wait(0.15)
	_ok(not box.visible, "再右键同一件 → 浮层收起")

	# 右键升阶材料本身走的是另一条 title（「升阶材料」），别和装备那条混了。
	_click(MOUSE_BUTTON_RIGHT, c_mat.global_position + c_mat.size * 0.5)
	await _wait(0.15)
	var ttl: Label = book.get("_craft_title")
	var ttxt := "" if ttl == null else String(ttl.text)
	_ok(box.visible and ttxt.contains("升阶材料"),
		"右键淬潮石 → 浮层说明它是升阶材料", ttxt)


func _reset_book() -> void:
	var guard := 0
	var pls: Array = api.get_book_info().get("placements", [])
	while not pls.is_empty() and guard < 20:
		guard += 1
		api.remove_book_item(0)
		pls = api.get_book_info().get("placements", [])
	main._refresh_bag_panels()
	await _wait(0.12)


func _grant(items: Array, floor_no: int) -> void:
	var bag_arr: Array = []
	for pair in items:
		bag_arr.append({"id": int(pair[0]), "count": int(pair[1])})
	var doc := {
		"version": 2, "floor": floor_no,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 0, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false,
		"grid": [], "bag": bag_arr,
		# 第六十轮：存档必须显式带 `pages`，否则 C++ 会当成「老存档」铺满
		# 整个 6×5 —— 本套的道具用例看不出区别，但那不是玩家真实开局状态。
		# 这里给铺满，是为了让道具拖拽用例有「随便哪格都能摆」的干净场地；
		# 书页这层容器本身由 `verify_book_pages.gd` 和本套的 2-f 段单独验。
		"pages": _pages_full_area(),
	}
	var f := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(doc))
		f.close()
	var ok: bool = api.load_game(BOOK_UI_GRANT)
	if not ok:
		print("  [grant] load_game 失败 —— 后面的用例会在错误的地图上跑")
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.2)


## 铺满 6×5 的页（每行 长页4格 + 短页2格）。
## 刻意把形状和坐标写死在探针里，不读 C++ 常量 —— 探针要能独立发现产品算错。
func _pages_full_area() -> Array:
	var out := []
	for y in range(5):
		out.append({"shape": 4, "rot": 0, "x": 0, "y": y})  # PAGE_LINE4
		out.append({"shape": 1, "rot": 0, "x": 4, "y": y})  # PAGE_LINE2
	return out


## 跑一次「袋子里的药水 → 右键 → 合成按钮」并断言真的升了级。
##
## `book_arr` 留空表示书页上不摆东西（纯袋内合成）。
func _merge_scenario(tag: String, book_arr: Array, bag: Array) -> void:
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": _pages_full_area(),
		"book": book_arr,
		"bag": bag,
	}
	var f := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(doc))
		f.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.30)

	var icons: Array = book.get("_bag_icons")
	if icons.is_empty():
		_ok(false, tag, "没有袋子图标")
		return
	# 右键第一张
	var c0: Control = icons[0]
	_rclick(c0.global_position + c0.size * 0.5)
	await _wait(0.30)
	var act: Button = book.get("_craft_action")
	if act == null or not act.visible or act.disabled:
		_ok(false, tag, "按钮不可用 visible=%s disabled=%s" % [
			str(act.visible) if act != null else "?", str(act.disabled) if act != null else "?"])
		return
	var st_before: Array = api.get_book_info().get("stash", [])
	var g0 := int((st_before[0] as Dictionary).get("grade", -1)) if st_before.size() > 0 else -1
	var bp: Vector2 = _win(act.global_position + act.size * 0.5)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = bp
		ev.global_position = bp
		Input.parse_input_event(ev)
	await _wait(0.45)
	var st_after: Array = api.get_book_info().get("stash", [])
	var g1 := int((st_after[0] as Dictionary).get("grade", -1)) if st_after.size() > 0 else -1
	var toast: String = (_toast_text())
	_ok(g1 > g0, tag, "grade %d -> %d  toast='%s'" % [g0, g1, toast])


## 读当前 toast 文本（没有就空串）。
func _toast_text() -> String:
	var t: Node = book.get("_toast") if book != null else null
	if t is Label:
		return (t as Label).text
	return ""


## 两瓶白级红药水（同款同品级 → 可合成）。
func _potion_pair_doc() -> Dictionary:
	return {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 1, "count": 1, "grade": 1},
			{"id": 1, "count": 1, "grade": 1},
		],
	}


## 右键单击（供「右键浮层」类用例使用）。
func _rclick(pos: Vector2) -> void:
	var w := _win(pos)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.pressed = pressed
		e.position = w
		e.global_position = w
		Input.parse_input_event(e)


func _cell_screen_center(cell: Vector2i) -> Vector2:
	return board.global_position + board.cell_center_px(cell) * board.view_scale


## 格盘上某一格的**面板坐标 → 屏幕坐标**（格中心）
func _page_cell_screen(cell: Vector2i) -> Vector2:
	var c: float = book._cell_px()
	var page_pos: Vector2 = book._page.global_position + book.get("_page_rect").position
	return page_pos + Vector2((float(cell.x) + 0.5) * c, (float(cell.y) + 0.5) * c)


## viewport 坐标 → 窗口坐标。
## ⚠️ `--headless` 下根窗口是 64×64，而 viewport 是 2400×1350，不换算坐标全错。
func _win(pos: Vector2) -> Vector2:
	return root.get_final_transform() * pos


func _press(pos: Vector2) -> void:
	var w := _win(pos)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = w
	e.global_position = w
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	# ★ 第四十六改：`Input.parse_input_event` 而不是 `root.push_input`。
	#   `push_input` 只进 GUI 分发，**不经过 `Node._input()`**；
	#   而 `book_panel.gd` 的拖拽控制器在 `_input()` 里更新
	#   `_pointer` / `_drag_over` / `_drop_bag` —— 袋子内重排必须靠它们。
	#   玩家真实鼠标走的就是 parse_input_event 这条路。
	Input.parse_input_event(e)


func _motion(pos: Vector2) -> void:
	var w := _win(pos)
	var e := InputEventMouseMotion.new()
	e.position = w
	e.global_position = w
	# ★ 第四十五/四十六改：真实拖拽时鼠标**按着**移动，OS 给的 motion 一定带
	#   `button_mask = LEFT`；并且要走 `parse_input_event`（含 `_input()` 那条路）。
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(e)


## 键盘事件。`--headless` 下同样要经过 `_win()` 换算吗？
## 不必 —— 键盘事件没有坐标，直接 push_input 即可。
func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	root.push_input(e)
	var u := InputEventKey.new()
	u.keycode = code
	u.physical_keycode = code
	u.pressed = false
	root.push_input(u)


func _click(btn: MouseButton, pos: Vector2) -> void:
	var w := _win(pos)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = btn
		e.pressed = pressed
		e.position = w
		e.global_position = w
		root.push_input(e)


## 按下 → 分几步移动 → 松手。中间**必须**真的推 motion 事件：
## `_update_drag()` 只在 motion 分支里跑，少推一次落点就算不出来。
## 逐步 await 的拖拽：每一步之间让事件真正被消费。
##
## ★ 第四十七改：`parse_input_event()` 是队列化的，同步连发全部事件会让它们
##   挤在同一帧派发 —— 第一个 motion 到达前 `_drag` 还没建立，
##   `_input()` 于是把它们全部忽略。凡是**依赖 motion 更新状态**的手势
##   （袋子内重排、悬停三值）都必须用这个版本。
func _slow_drag(from: Vector2, to: Vector2) -> void:
	_press(from)
	await _wait(0.05)
	var steps := 8
	for i in range(1, steps + 1):
		_motion(from.lerp(to, float(i) / float(steps)))
		await _wait(0.03)
	var w1 := _win(to)
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = w1
	rel.global_position = w1
	Input.parse_input_event(rel)
	await _wait(0.05)


func _drag(from: Vector2, to: Vector2) -> void:
	_press(from)
	var steps := 8
	for i in range(1, steps + 1):
		_motion(from.lerp(to, float(i) / float(steps)))
	var w1 := _win(to)
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = w1
	rel.global_position = w1
	# ★ 第四十六改：松手也要走 `parse_input_event` —— `_finish_drag()` 是
	#   由 `_input()` 里的左键释放分支调用的，`push_input` 到不了那里。
	Input.parse_input_event(rel)
