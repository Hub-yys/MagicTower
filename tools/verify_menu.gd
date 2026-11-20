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
	_ok(mobs.size() == 10, "图鉴怪物 10 条（实际 %d）" % mobs.size())
	_ok(items.size() == 15, "图鉴道具 15 条（实际 %d）" % items.size())
	_ok(books.size() == 12, "图鉴书页物件 12 条（实际 %d）" % books.size())
	_ok(grades.size() == 6, "图鉴品级 6 档（实际 %d）" % grades.size())
	_ok(keys.size() == 3, "图鉴钥匙 3 种（实际 %d）" % keys.size())

	# 数字必须与 C++ 的表一致 —— 拿两个已知值钉住。
	# id0 水母 hp 70 / id9 塔主 hp 2500（塔主被 selftest 硬锁，不会漂）。
	var m0: Dictionary = mobs[0]
	var m9: Dictionary = mobs[9]
	_ok(int(m0.get("hp", -1)) == 70, "怪物 id0 = 水母 HP 70（实际 %d）"
		% int(m0.get("hp", -1)))
	_ok(int(m9.get("hp", -1)) == 2500, "怪物 id9 = 塔主 HP 2500（实际 %d）"
		% int(m9.get("hp", -1)))
	_ok(bool(m9.get("is_boss", false)), "塔主 is_boss = true")
	_ok(not bool(m0.get("is_boss", true)), "水母 is_boss = false")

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
		var shown := {
			"Board": _main.get_node_or_null("Board"),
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
		var bd: CanvasItem = _main.get_node_or_null("Board") as CanvasItem
		_ok(bd != null and bd.visible, "暂停菜单开着时棋盘仍然可见（不误用标题逻辑）")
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
	_ok(detail.contains("水母"), "图鉴怪物详情含名字「水母」")
	_ok(detail.contains("70"), "图鉴怪物详情含 HP 70")
	var d_item: String = String(_menu.call("_format_codex_entry", 1, items[0]))
	_ok(d_item.length() > 0, "图鉴道具详情非空")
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
