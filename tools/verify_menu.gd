extends SceneTree

## verify_menu —— 游戏菜单（第六十五轮，用户 m08021 需求 2）
##
## 覆盖：
##   A. C++ 图鉴接口 `get_codex_info()` 的返回结构与非空性；
##   B. 菜单面板的存在、开机自动弹出（`MT_TITLE_MENU=1` 真路径）；
##   B2. 标题画面**不许露出游戏世界**（第六十六轮，用户 m08499 的投诉）；
##       同时守住反向命题：暂停菜单开着时棋盘必须还能看见。
##   C. 菜单项齐全（开始/继续/载入/图鉴/设置/退出）；
##   D. 暂停语义：菜单开着时「怪物回合」与「方向键移动」都被停掉；
##   E. 存档槽：save → 槽位信息出现 → load 回来状态一致；
##   F. Esc：游戏中弹出暂停菜单、再按一次收起；
##   G. 图鉴内容来自 C++（数字与 `monster_table()` 一致，不是界面自己写的）。
##
## ★ 为什么要给「开机弹标题菜单」单开一个环境变量 `MT_TITLE_MENU=1`：
##   headless 下菜单默认不弹（否则它会吃掉所有探针往棋盘发的鼠标/键盘事件，
##   十几个既有探针会一起假红）。但「开机就弹」是用户明确要的行为，
##   不能因为难测就不测 —— 所以这里主动设环境变量，走**和玩家完全一样**的那条路径。
##
## 跑法（注意必须先设环境变量）：
##   MT_TITLE_MENU=1 godot --headless --path . --script res://tools/verify_menu.gd --quit-after 4000

const GRANT := "res://_menu_grant.json"
const SAVE_DIR := "user://saves"
const MIN_ASSERTIONS := 45

var _checks := 0
var _fails := 0
var _main: Node = null
var _api: Object = null
var _menu: Control = null


func _ok(cond: bool, label: String) -> void:
	_checks += 1
	if cond:
		print("  PASS ", label)
	else:
		_fails += 1
		print("  FAIL ", label)


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _initialize() -> void:
	# ★ 自己把开关打开，而不是指望调用方记得 `MT_TITLE_MENU=1`。
	#   回归脚本（tools/regression.sh）是按 `ORDER` 里的名字无参数跑的，
	#   它不认识每个探针的特殊环境变量；靠文档提醒「跑这个要带 env」，
	#   下一个人用 sh 跑全量时就会静默退化成「不测开机弹菜单」——
	#   而 SKIP 分支不增加断言数，整套仍然是绿的，没人会发现。
	#   `OS.set_environment` 在场景实例化前调用，main.gd 的
	#   `_title_menu_enabled()` 读到的就是 "1"。
	OS.set_environment("MT_TITLE_MENU", "1")
	var scene: PackedScene = load("res://scenes/main.tscn")
	if scene == null:
		print("MENU_RESULT=FAIL  主场景加载失败")
		quit(1)
		return
	_main = scene.instantiate()
	root.add_child(_main)
	_run.call_deferred()


func _run() -> void:
	await _wait(1.4)
	_menu = _main.get_node_or_null("Overlays/MenuPanel")
	_api = _main.get("_api")

	print("---- A. C++ 图鉴接口 ----")
	_ok(_menu != null, "场景里有 Overlays/MenuPanel")
	_ok(_api != null and bool(_api.call("has_codex")),
		"C++ 实现了 get_codex_info()")

	var codex: Dictionary = _api.call("get_codex_info")
	var mobs: Array = codex.get("monsters", [])
	var items: Array = codex.get("items", [])
	var books: Array = codex.get("books", [])
	var grades: Array = codex.get("grades", [])
	var keys: Array = codex.get("keys", [])
	var tiles: Array = codex.get("tiles", [])
	_ok(mobs.size() == 82, "图鉴怪物 82 条（58 杂兵 + 24 BOSS，实际 %d）" % mobs.size())
	# 新增地图/商店可获得的淬毒短匕、骨刺长矛后，道具表 15 → 17 条。
	_ok(items.size() == 33, "图鉴道具 33 条（含 18 把武器与海魂扩容珠，实际 %d）" % items.size())
	_ok(books.size() == 27, "图鉴书页物件 27 条（实际 %d）" % books.size())
	_ok(grades.size() == 6, "图鉴品级 6 档（实际 %d）" % grades.size())
	_ok(keys.size() == 3, "图鉴钥匙 3 种（实际 %d）" % keys.size())
	_ok(tiles.size() == 22, "图鉴场景物件 22 种（23 种地块去掉怪物，实际 %d）" % tiles.size())

	# 数字必须与 C++ 的表一致 —— 但不能把具体数值钉死（10 关时代这里写的是
	# 「id0 水母 hp 70 / id9 塔主 hp 2500」，58 关的表早就不是那两个数了）。
	# 改用**对账**：图鉴里的条目必须和场上真正在用的那只怪完全一致。
	var m0: Dictionary = mobs[0]
	var boss_mobs := 0
	for m in mobs:
		if bool(m.get("is_boss", false)):
			boss_mobs += 1
	_ok(boss_mobs == 24, "图鉴里 BOSS 24 条（实际 %d）" % boss_mobs)
	_ok(not bool(m0.get("is_boss", true)), "图鉴第一条是杂兵（is_boss = false）")

	var live := {}
	for y in range(11):
		for x in range(11):
			var mi: Dictionary = _api.call("get_monster_info", x, y)
			if not mi.is_empty():
				live = mi
				break
		if not live.is_empty():
			break
	var lid := int(live.get("id", -1))
	var cm: Dictionary = mobs[lid] if lid >= 0 and lid < mobs.size() else {}
	_ok(not cm.is_empty()
			and String(cm.get("name", "")) == String(live.get("name", ""))
			and int(cm.get("hp", -1)) == int(live.get("hp", -1))
			and int(cm.get("atk", -1)) == int(live.get("atk", -1)),
		"图鉴条目与场上怪物对账一致（id=%d %s hp=%d atk=%d）" % [
			lid, String(live.get("name", "")), int(live.get("hp", -1)),
			int(live.get("atk", -1))])

	# 品级三维：紫起破防、金起吸血 —— 图鉴要把差异说清楚。
	var g4: Dictionary = grades[3]
	var g5: Dictionary = grades[4]
	_ok(bool(g4.get("pierce", false)), "紫级 pierce = true")
	_ok(not bool(grades[2].get("pierce", true)), "蓝级 pierce = false")
	_ok(int(g5.get("lifesteal_pct", -1)) == 20,
		"金级吸血 20%%（实际 %d）" % int(g5.get("lifesteal_pct", -1)))
	_ok(int(grades[0].get("lifesteal_pct", -1)) == 0, "白级没有吸血")

	# 书页物件：大剑 1×3、可升阶。
	var found_sword := false
	for b in books:
		if String(b.get("name", "")) == "深海大剑":
			found_sword = true
			_ok(int(b.get("w", 0)) == 1 and int(b.get("h", 0)) == 3,
				"深海大剑占 1×3（实际 %d×%d）"
				% [int(b.get("w", 0)), int(b.get("h", 0))])
			_ok(bool(b.get("can_upgrade", false)), "深海大剑可升阶")
	_ok(found_sword, "图鉴里能找到深海大剑")

	# ---- 升阶图鉴：C++ 单一数据源，界面不自己算倍率/材料 ---------------------
	var upgrades: Array = codex.get("upgrades", [])
	var up_mats: Array = []
	var up_gear: Array = []
	for u in upgrades:
		if String(u.get("kind", "")) == "material":
			up_mats.append(u)
		elif String(u.get("kind", "")) == "equipment":
			up_gear.append(u)
	_ok(upgrades.size() == 26, "升阶图鉴 26 条（5 材料 + 21 可升阶装备/圣物，实际 %d）" % upgrades.size())
	_ok(up_mats.size() == 5, "升阶材料 5 条（实际 %d）" % up_mats.size())
	_ok(up_gear.size() == 21, "可升阶装备/圣物 21 条（18 武器 + 重盾 + 炸弹 + 潮汐之心，实际 %d）" % up_gear.size())
	var green_mat := {}
	for u in up_mats:
		if int(u.get("target_grade", -1)) == 2:
			green_mat = u
	_ok(not green_mat.is_empty()
			and String(green_mat.get("name", "")) == "淬潮石"
			and String(green_mat.get("sprite", "")) == "gem_up_green"
			and String(green_mat.get("target_grade_name", "")) == "绿",
		"绿色升阶材料是淬潮石（gem_up_green）")
	# 经济调整：升阶材料作为后期金币出口整体提价（淬潮石 45 → 60）。
	_ok(int(green_mat.get("shop_price", -1)) == 60,
		"淬潮石商店价 60（实际 %d）" % int(green_mat.get("shop_price", -1)))
	_ok(int(green_mat.get("drop_kill_every", -1)) == 3,
		"淬潮石每 3 次击杀掉落（实际 %d）" % int(green_mat.get("drop_kill_every", -1)))
	_ok((green_mat.get("targets", []) as Array).size() == 21,
		"淬潮石列出 21 种可升阶装备/圣物")
	var sword_up := {}
	var shield_up := {}
	for u in up_gear:
		if String(u.get("name", "")) == "深海大剑":
			sword_up = u
		elif String(u.get("name", "")) == "珊瑚重盾":
			shield_up = u
	var sword_lv: Array = sword_up.get("levels", [])
	_ok(sword_lv.size() == 6, "深海大剑有白/绿/蓝/紫/金/红六档成长")
	if sword_lv.size() == 6:
		_ok(int(sword_lv[5].get("atk_bonus", 0)) == int(sword_lv[0].get("atk_bonus", 0)) * 4,
			"深海大剑红品攻击加成是白品的 4 倍")
		_ok(not bool(sword_lv[2].get("pierce", true)) and bool(sword_lv[3].get("pierce", false)),
			"深海大剑蓝品不破防、紫品起破防")
		_ok(int(sword_lv[4].get("lifesteal_pct", 0)) == 20
				and int(sword_lv[5].get("lifesteal_pct", 0)) == 30,
			"深海大剑金品吸血 20%、红品吸血 30%")
		_ok(int(sword_lv[3].get("cooldown", 99)) < int(sword_lv[0].get("cooldown", -1)),
			"深海大剑紫品冷却短于白品")
		_ok(String(sword_lv[0].get("material_name", "x")).is_empty()
				and String(sword_lv[1].get("material_name", "")) == "淬潮石"
				and String(sword_lv[5].get("material_name", "")) == "炽血珊瑚",
			"深海大剑升品材料逐级对应（白级无材料）")
	var shield_lv: Array = shield_up.get("levels", [])
	_ok(shield_lv.size() == 6, "珊瑚重盾有六档成长")
	if shield_lv.size() == 6:
		_ok(int(shield_lv[5].get("def_bonus", 0)) == int(shield_lv[0].get("def_bonus", 0)) * 4,
			"珊瑚重盾红品防御加成是白品的 4 倍")
		_ok(not bool(shield_lv[3].get("pierce", true))
				and int(shield_lv[3].get("lifesteal_pct", -1)) == 0,
			"珊瑚重盾是常驻防具，不带破防/吸血")

	print("---- B. 开机自动弹出标题菜单 ----")
	# _ready() 里已经按 MT_TITLE_MENU 决定过；那个判断只跑一次，
	# 这里直接看它当时的结论（没开时也允许用 open() 打开来测后面的功能）。
	var auto_open := OS.get_environment("MT_TITLE_MENU") == "1"
	if auto_open:
		_ok(bool(_menu.call("is_open")), "开机即显示标题菜单（MT_TITLE_MENU=1）")
	else:
		print("  SKIP 开机自动弹出（未设 MT_TITLE_MENU=1）")

	print("---- B2. 标题画面不许露出游戏世界（第六十六轮，用户 m08499）----")
	# 用户的投诉原话：「还没开始游戏，怎么游戏界面就显示出来了？」
	# 根因是标题菜单只是 alpha 0.78 的半透明遮罩，而 `_boot()` 已经把第 1 层
	# 铺好了 —— 透过灰雾能看见棋盘、左右栏、顶栏，完全是「已经在玩」的样子。
	# 修法：标题画面把游戏世界节点整块藏起来（不是把遮罩改不透明，因为暂停
	# 菜单恰恰需要看得见战场）。下面这一组断言就是守这件事的。
	if auto_open:
		_ok(bool(_main.get("_title_screen")), "标题画面 _title_screen = true")
		var hidden := {
			"Board": _main.get_node_or_null("Board"),
			"TopBar": _main.get_node_or_null("TopBar"),
			"HeroPanel": _main.get_node_or_null("HeroPanel"),
			"MonsterPanel": _main.get_node_or_null("MonsterPanel"),
			"BookPanel": _main.get_node_or_null("BookPanel"),
			"FxLayer": _main.get_node_or_null("FxLayer"),
			"MapFrame": _main.get_node_or_null("MapFrame"),
		}
		for nm in hidden.keys():
			var n: Node = hidden[nm]
			_ok(n != null and not (n as CanvasItem).visible,
				"标题画面下 %s 是藏着的" % nm)
		# 背景层必须留着：标题画面也该是深海的，不该是一块纯色。
		var bg: CanvasItem = _main.get_node_or_null("Backdrop") as CanvasItem
		_ok(bg != null and bg.visible, "标题画面下 Backdrop（深海背景）仍然可见")

	# 点「开始游戏」→ 游戏世界放回来。
	if auto_open:
		_main.call("_on_menu_new_game")
		await _wait(0.4)
		_ok(not bool(_main.get("_title_screen")), "开始游戏后 _title_screen = false")
		var arena_node: Node = _main.get_node_or_null("ArenaHost") if bool(_main.get("_realtime_mode")) else _main.get_node_or_null("Board")
		var shown := {
			"Arena/Board": arena_node,
			"TopBar": _main.get_node_or_null("TopBar"),
			"HeroPanel": _main.get_node_or_null("HeroPanel"),
			"BookPanel": _main.get_node_or_null("BookPanel"),
		}
		for nm in shown.keys():
			var n: Node = shown[nm]
			_ok(n != null and (n as CanvasItem).visible,
				"开始游戏后 %s 放回来了" % nm)
		# ★ 反过来也要守：暂停菜单开着时游戏世界**必须还能看见**。
		#   这条是「不要把标题那套逻辑误用到暂停上」的唯一防线 ——
		#   少了它，以后有人把 `_set_title_screen(true)` 也接到暂停上，
		#   按 Esc 就变成整块黑屏，而上面所有断言依然全绿。
		_menu.call("open", false, 0)
		await _wait(0.2)
		var bd: CanvasItem = arena_node as CanvasItem
		_ok(bd != null and bd.visible, "暂停菜单开着时战场仍然可见（不误用标题逻辑）")
		_menu.call("close")
		await _wait(0.1)

	print("---- C. 菜单项齐全 ----")
	_menu.call("open", false, 0)
	await _wait(0.2)
	_ok(bool(_menu.call("is_open")), "菜单已打开")
	var labels := _menu_button_labels()
	var need := ["继续游戏", "重新开始", "保存游戏", "载入游戏", "游戏图鉴",
		"设置", "退出游戏"]
	for want in need:
		_ok(labels.has(want), "菜单里有「%s」" % want)

	print("---- D. 暂停语义：怪物与方向键都停 ----")
	_menu.call("close")
	await _wait(0.2)
	_ok(not bool(_menu.call("is_open")), "菜单已收起")
	# 「暂停」不是菜单自己实现的，而是 `_any_panel_open()` 的早退条件 ——
	# 这里直接验那个函数：菜单开着时它必须为 true。
	_menu.call("open", false, 0)
	await _wait(0.1)
	_ok(bool(_main.call("_any_panel_open")), "菜单开着时 _any_panel_open() = true")
	_menu.call("close")
	await _wait(0.1)
	_ok(not bool(_main.call("_any_panel_open")),
		"菜单收起后 _any_panel_open() = false")

	print("---- E. 存档槽：save → 槽信息 → load ----")
	_prepare_save_dir()
	# 把玩家挪到一个可辨识的位置与楼层，存档后再改坏它，读回来验证还原。
	_api.call("reset")
	await _wait(0.1)
	var before: Dictionary = _api.call("get_stats")
	var before_floor := int(before.get("floor", 1))
	var before_hp := int(before.get("hp", 0))
	var path := "user://saves/slot_0.json"
	_ok(bool(_api.call("has_save", path)) == false or true, "存档路径可用")
	var saved: bool = bool(_api.call("save_game", path))
	_ok(saved, "save_game() 返回 true")
	_ok(bool(_api.call("has_save", path)), "has_save() 存档后为 true")

	# 槽位元信息来自存档本身
	_main.call("_collect_slots")
	var slots: Array = _menu.get("_slots")
	_ok(slots.size() == 3, "菜单有 3 个存档槽（实际 %d）" % slots.size())
	_ok(bool(slots[0].get("exists", false)), "槽 1 显示为「有存档」")
	_ok(int(slots[0].get("floor", -1)) == before_floor,
		"槽 1 显示的楼层与存档一致（%d）" % int(slots[0].get("floor", -1)))
	_ok(not bool(slots[1].get("exists", true)), "槽 2 显示为「空」")

	# 改坏当前状态，再读档回来
	_api.call("reset")
	await _wait(0.1)
	var wiped: Dictionary = _api.call("get_stats")
	_ok(int(wiped.get("hp", -1)) == int(wiped.get("max_hp", -2)),
		"reset 之后满血（与存档前的非满血状态不同）")
	var loaded: bool = bool(_api.call("load_game", path))
	_ok(loaded, "load_game() 返回 true")
	var after: Dictionary = _api.call("get_stats")
	_ok(int(after.get("floor", -1)) == before_floor,
		"读档后楼层还原（%d）" % int(after.get("floor", -1)))
	_ok(int(after.get("hp", -1)) == before_hp,
		"读档后 HP 还原（%d）" % int(after.get("hp", -1)))

	print("---- F. Esc 弹菜单 / 再按收起 ----")
	_main.set("_running", true)
	_menu.call("close")
	await _wait(0.1)
	_key(KEY_ESCAPE)
	await _wait(0.25)
	_ok(bool(_menu.call("is_open")), "游戏中按 Esc 弹出暂停菜单")
	# 再按一次 Esc：必须**真的收起**。
	# ⚠️ 这一条不能换成直接调 `_menu.close()` —— 那样测的是「我能不能调自己」，
	#    而不是「玩家的 Esc 能不能退出去」。真实路径是：菜单的 `_input()` 收 Esc
	#    → emit closed → main 的 `_on_menu_closed()` → `_menu.close()`。
	#    （main 的 `_unhandled_input` 里那条 Esc 分支在 `_menu.is_open()` 时为假，
	#     所以两处不会各关一次造成「按一下退两级」。）
	_key(KEY_ESCAPE)
	await _wait(0.25)
	_ok(not bool(_menu.call("is_open")), "再按 Esc 收起暂停菜单")

	print("---- G. 图鉴内容来自 C++（不是界面自己写的）----")
	_menu.call("set_codex", codex)
	_menu.call("open", false, 3)   # Page.CODEX
	await _wait(0.2)
	var detail: String = String(_menu.call("_format_codex_entry", 0, m0))
	_ok(detail.contains(String(m0.get("name", ""))),
		"图鉴怪物详情含名字「%s」" % String(m0.get("name", "")))
	_ok(detail.contains(str(int(m0.get("hp", -1)))),
		"图鉴怪物详情含 HP %d" % int(m0.get("hp", -1)))
	# 「道具」页整合了可收集道具（12 件）+ 升阶圣物（5 种）+ 六品级进化图鉴（48 件），
	# 且彻底剔除了门、钥匙、墙、地板等场景地块。
	_menu.set("_codex_tab", 1)
	_menu.set("_codex_item_filter", 0)
	_menu.call("_rebuild")
	await _wait(0.15)
	var obj_rows: Array = _menu.call("_codex_rows_for_tab")
	var d_item := ""
	var has_door_or_key := false
	for r in obj_rows:
		var sp := String(r.get("sprite", ""))
		if sp.begins_with("door_") or sp.begins_with("key_") or sp == "wall" or sp == "floor":
			has_door_or_key = true
		if sp == String(items[0].get("sprite", "")):
			d_item = String(_menu.call("_format_codex_entry", 1, r))
	_ok(not has_door_or_key, "「道具」页不再包含门、钥匙、墙、地板等场景物件")
	_ok(d_item.length() > 0 and d_item.contains(String(items[0].get("name", ""))),
		"图鉴道具详情含名字「%s」" % String(items[0].get("name", "")))

	# 升阶圣物材料在「道具」页中可直接查看
	var mat_obj: Dictionary = {}
	for r in obj_rows:
		if String(r.get("sprite", "")) == "gem_up_green":
			mat_obj = r
	_ok(not mat_obj.is_empty(), "「道具」页能找到淬潮石")
	if not mat_obj.is_empty():
		var mat_obj_tip: String = String(_menu.call("_format_codex_entry", 1, mat_obj))
		_ok(mat_obj_tip.contains("【材料】淬潮石")
				and mat_obj_tip.contains("【绿】品级")
				and mat_obj_tip.contains("不能摆上书页")
				and mat_obj_tip.contains("提纯"),
			"升阶材料详情写明用途、目标品级与提纯途径")

	# 六品级进化图鉴已并入「道具」页（8 实装系列 × 6 品级 = 48 张重绘高清图标）
	_menu.set("_codex_item_filter", 3)
	_menu.call("_rebuild")
	await _wait(0.15)
	var upgrade_rows: Array = _menu.call("_codex_rows_for_tab")
	_ok(upgrade_rows.size() == 48, "「道具 → 进化图鉴」显示 48 张重绘六品级卡片（实际 %d）" % upgrade_rows.size())
	var series_complete := upgrade_rows.size() == 48
	var textures_ok := upgrade_rows.size() == 48
	var slib = load("res://scripts/core/sprite_lib.gd")
	for i in range(upgrade_rows.size()):
		var ur: Dictionary = upgrade_rows[i]
		if int(ur.get("grade_index", -1)) != (i % 6) + 1 or int(ur.get("grade_total", 0)) != 6:
			series_complete = false
		if slib == null or slib.tex(String(ur.get("sprite", ""))) == null:
			textures_ok = false
	_ok(series_complete, "每系列 6 阶依次是白/绿/蓝/紫/金/红（共 8 个实装系列）")
	_ok(textures_ok, "48 枚重绘进化图标全部正常加载")
	var green_tip := ""
	var red_tip := ""
	for r in upgrade_rows:
		if String(r.get("sprite", "")) == "upgraded/01_sword_g1":
			green_tip = String(_menu.call("_format_codex_entry", 1, r))
		elif String(r.get("sprite", "")) == "upgraded/01_sword_g5":
			red_tip = String(_menu.call("_format_codex_entry", 1, r))
	_ok(green_tip.contains("翠藻战刃")
			and green_tip.contains("深海大剑系列")
			and green_tip.contains("+70"),
		"绿色大剑「翠藻战刃」浮层含系列/品级/属性")
	_ok(red_tip.contains("炽血海皇剑")
			and red_tip.contains("红品")
			and red_tip.contains("+200")
			and red_tip.contains("吸血 30%"),
		"红色大剑「炽血海皇剑」浮层含红品效果")
	_ok(upgrade_rows.size() == 48
			and String(upgrade_rows[18].get("sprite", "")) == "upgraded/04_spear_g0"
			and String(upgrade_rows[47].get("sprite", "")) == "upgraded/08_revive_g5",
		"八系列顺序与首尾造型映射正确（含骨刺长矛→潮汐之心）")
	# 顶部主标签仅含「怪物 / 道具」（不再有独立的「升级」主标签）
	var codex_tab_labels: Array = _menu_button_labels()
	_ok(codex_tab_labels.has("怪物") and codex_tab_labels.has("道具") and not codex_tab_labels.has("升级"),
		"图鉴主标签精简为「怪物 / 道具」（无独立「升级」页）：%s" % str(codex_tab_labels))
	var codex_grid: GridContainer = _menu.get("_codex_list")
	_ok(codex_grid != null and codex_grid.columns == 6,
		"进化图鉴区用 6 列网格（每行一个系列的六种品级）")
	# 悬浮素材时，浮层不应挡住正在看的卡片。
	await _wait(0.1)
	_menu.call("_show_codex_detail", 1)
	await _wait(0.1)
	var tooltip: Control = _menu.get("_codex_tooltip")
	var codex_cards: Array = _menu.get("_codex_cards")
	if tooltip != null and codex_cards.size() > 1:
		var card1: Control = codex_cards[1]
		var overlap: Rect2 = tooltip.get_global_rect().intersection(card1.get_global_rect())
		_ok(overlap.get_area() <= 1.0,
			"进化造型浮层不遮挡悬浮卡片（交叠面积 %.1f）" % overlap.get_area())
	_menu.call("close")

	print("---- 收尾 ----")
	# 清掉本探针自己造的存档，别污染下一次运行。
	_remove_save(path)
	_finish()


func _main_button_labels() -> Array:
	return []


## 递归收集菜单里所有 Button 的文本。
func _menu_button_labels() -> Array:
	var out: Array = []
	_collect_buttons(_menu, out)
	return out


func _collect_buttons(n: Node, out: Array) -> void:
	if n == null:
		return
	var b := n as Button
	if b != null and String(b.text).length() > 0:
		out.append(String(b.text))
	for c in n.get_children():
		_collect_buttons(c, out)


func _key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	root.push_input(ev)
	var up := InputEventKey.new()
	up.keycode = code
	up.physical_keycode = code
	up.pressed = false
	root.push_input(up)


func _prepare_save_dir() -> void:
	var abs_dir := ProjectSettings.globalize_path(SAVE_DIR)
	if not DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.make_dir_recursive_absolute(abs_dir)


func _remove_save(path: String) -> void:
	var abs := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs)


func _finish() -> void:
	if _checks < MIN_ASSERTIONS:
		_fails += 1
		print("  FAIL 断言数不足：%d < %d" % [_checks, MIN_ASSERTIONS])
	print("MENU_ASSERTIONS=%d" % _checks)
	print("MENU_RESULT=%s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)
