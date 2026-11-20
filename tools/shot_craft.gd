extends SceneTree

## 第六十三轮：右键「查看合成信息」的实际样子。
##
##   必须**窗口模式**跑（不能 --headless，headless 的 viewport 取不到真实画面）：
##     APPDATA=<可写目录> Godot --path . --windowed --script res://tools/shot_craft.gd
##
## 输出（项目根）：_shot_craft.png（2400×1350）。
##
## 这张图要回答三个问题：
##   ① 浮层出现在副标题下面，没有把书页盘/道具袋挤变形（布局是绝对定位，不该动）；
##   ② 文字是 C++ 拼好的一整段规约说明（"当前：白品级 / 材料：淬潮石 ×1（袋中 1）/
##      材料够了 —— 拖到这件装备上就能升阶。"），不是界面自己拼的碎字段；
##   ③ 品级色标题与面板整体配色一致。

const GRANT_SAVE := "res://_shot_craft_grant.json"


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

	# 袋里放：一件白剑（可升阶）、一颗淬潮石（正好够升绿）、两瓶白红药水（可合成）、
	# 一颗攻击宝石（既不能升也不能合 —— 顺手验证"没有这条成长线"的文案）。
	var doc := {
		"version": 1, "floor": 3,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 40, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
		"pages": _pages_full_area(),
		"bag": [
			{"id": 6, "count": 1, "grade": 1},    # 大剑（白）→ 可升阶
			{"id": 11, "count": 1, "grade": 1},   # 淬潮石      → 升阶材料
			{"id": 1, "count": 1, "grade": 1},    # 红药水 ×1   → 还差 1 瓶
			{"id": 1, "count": 1, "grade": 1},    # 红药水 ×1（另占一格，才能合成）
			{"id": 4, "count": 2, "grade": 1},    # 攻击宝石    → 不能升不能合
		],
	}
	var f := FileAccess.open(GRANT_SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	print("load_game -> ", api.load_game(GRANT_SAVE))
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.5)

	var icons: Array = book._bag_icons
	print("袋子图标数 = ", icons.size())
	if icons.is_empty():
		print("SHOT SKIPPED: 没有袋子图标")
		_cleanup()
		quit()
		return

	# 右键点第 0 个图标（白剑）→ 浮层应当弹出来
	_right_click(icons[0])
	await _wait(0.45)
	var box: Control = book.get("_craft_box")
	print("白剑浮层 visible=", box.visible if box != null else "缺失",
		"  title=", book.get("_craft_title").text if box != null else "",
		"\n  body=", book.get("_craft_body").text if box != null else "")
	await _shot("_shot_craft_sword.png")

	# 换成材料自己：文案会变成「拖到武器或防具上」
	_right_click(icons[1])
	await _wait(0.45)
	print("材料浮层 title=", book.get("_craft_title").text,
		"\n  body=", book.get("_craft_body").text)
	await _shot("_shot_craft_material.png")

	# 再换药水：两瓶同款同品级 → 可合成
	_right_click(icons[2])
	await _wait(0.45)
	print("药水浮层 title=", book.get("_craft_title").text,
		"\n  body=", book.get("_craft_body").text)
	await _shot("_shot_craft_potion.png")

	# 最后留一张白剑的（最常看的那个）
	_right_click(icons[0])
	await _wait(0.45)
	await _shot("_shot_craft.png")

	# 顺手验一条：浮层开着的时候书页盘布局没被挤动
	print("布局自检：_page_rect=", book.get("_page_rect"),
		"  _box.position=", book.get("_box").position,
		"  _box.size=", book.get("_box").size)

	_cleanup()
	quit()


func _pages_full_area() -> Array:
	# 铺满 30 格：每行一张 4 格长条 + 一张 2 格长条（6 列宽）。
	var out: Array = []
	for y in range(5):
		out.append({"shape": 4, "rot": 0, "x": 0, "y": y})
		out.append({"shape": 1, "rot": 0, "x": 4, "y": y})
	return out


func _right_click(card: Control) -> void:
	var cpos: Vector2 = card.global_position + card.size * 0.5
	var w := root.get_final_transform() * cpos
	for pressed in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_RIGHT
		mb.pressed = pressed
		mb.position = w
		mb.global_position = w
		root.push_input(mb)


func _shot(name: String) -> void:
	var img: Image = root.get_viewport().get_texture().get_image()
	var out := "res://" + name
	img.save_png(out)
	print("SHOT=", out, "  ", img.get_width(), "x", img.get_height())


func _cleanup() -> void:
	if FileAccess.file_exists(GRANT_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT_SAVE))
