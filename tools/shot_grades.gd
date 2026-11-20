extends SceneTree

## 武器品级系统的实际样子（第六十一轮，用户 m04097 需求 2）。
##
##   必须**窗口模式**跑（不能 --headless，headless 的 viewport 取不到真实画面）：
##     APPDATA=<可写目录> Godot --path . --script res://tools/shot_grades.gd
##
## 输出（项目根）：_shot_grades.png —— 2400×1350。
##
## 这张图要回答三个问题，缺一个都不算通过目视：
##   ① 书页上五把同型号的剑，能不能只靠**描边颜色**分辨品级（白/绿/蓝/紫/金/红）；
##   ② 描边有没有盖住贴图本身（贴图是玩家认东西的唯一凭据，不能被染色）；
##   ③ 袋子里的升阶材料有没有自己的品级边框、能不能和武器区分开。
##
## 为什么不复用 shot_book_panel.gd：那份存档是「形状各异的几张页」，
## 用来展示书页层很合适，但摆不下五把 1×3 的剑。品级图需要铺满 30 格的页。

const GRANT_SAVE := "res://_shot_grades_grant.json"

## 五把剑分别升到白(1)绿(2)蓝(3)紫(4)金(5)。
## ⚠️ 红(6)也画一把：红是「满级」，它和金色只差描边色，正是最该目视确认的一对。
const SWORD_GRADES := [1, 2, 3, 4, 5, 6]

## 袋子里的材料：五种升阶材料各一颗，看它们的边框与武器的边框是不是同一套语言。
const MATERIAL_ITEMS := [11, 12, 13, 14, 15]


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.4)

	var api = main._api
	var board = main.get_node("Board")
	var book: Control = main.get_node_or_null("BookPanel")
	api.set_monster_ai_enabled(false)

	# 书页铺满 30 格：每行一条 4 格长条页(x=0) + 一条 2 格页(x=4)。
	# 铺满而不是留空，是因为这张图要看的是**武器**，不是书页形状。
	var pages := []
	for y in range(0, 5):
		pages.append({"shape": 4, "rot": 0, "x": 0, "y": y})  # PAGE_LINE4 → (0..3, y)
		pages.append({"shape": 1, "rot": 0, "x": 4, "y": y})  # PAGE_LINE2 → (4..5, y)

	var bag := []
	for i in range(SWORD_GRADES.size()):
		bag.append({"id": 6, "count": 1, "grade": int(SWORD_GRADES[i])})  # ITEM_SWORD
	for i in range(MATERIAL_ITEMS.size()):
		bag.append({"id": int(MATERIAL_ITEMS[i]), "count": 1, "grade": 0})

	var doc := {
		"version": 1, "floor": 3,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 40, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
		"pages": pages,
		"bag": bag,
	}
	var f := FileAccess.open(GRANT_SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	print("load_game -> ", api.load_game(GRANT_SAVE))
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.5)

	# 六把剑竖着摆在 x=0..5、y=1..3（1×3）。
	# ⚠️ 必须从**最高品级**那把开始摆：place_book_item 会取背包里同 id 中
	#   grade 最高的那一格。从低往高摆，先摆上的永远是最后一把红剑。
	var order := []
	for i in range(SWORD_GRADES.size()):
		order.append(i)
	order.reverse()
	for i in order:
		var r: Dictionary = api.place_book_item(1, i, 1)  # BookItemId 1 深海大剑
		print("place sword grade=", SWORD_GRADES[i], " x=", i, " -> ",
			r.get("type", "?"), "  grade=", r.get("grade", -1))
	main._refresh_bag_panels()
	await _wait(0.4)

	var info: Dictionary = api.get_book_info()
	var placed: Array = info.get("placements", [])
	print("已摆放 ", placed.size(), " 件")
	for p in placed:
		print("  x=", p.get("x", -1), " grade=", p.get("grade", -1),
			" (", p.get("grade_name", "?"), ")",
			" atk=", p.get("atk_bonus", -1),
			" cd=", p.get("cooldown", -1),
			" pierce=", p.get("pierce", false),
			" lifesteal=", p.get("lifesteal_pct", 0), "%")
	print("袋子剩 ", info.get("stash", []).size(), " 格（材料）")

	await _shot("_shot_grades.png")

	if FileAccess.file_exists(GRANT_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT_SAVE))

	quit()


func _shot(name: String) -> void:
	var img: Image = root.get_viewport().get_texture().get_image()
	var out := "res://" + name
	img.save_png(out)
	print("SHOT=", out, "  ", img.get_width(), "x", img.get_height())
