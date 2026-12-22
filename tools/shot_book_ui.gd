extends SceneTree
## 看「书页格盘 + 道具袋 + 右键合成浮层」的真实样子。
##
## 为什么不用 `shot_craft.gd`：那个脚本在**窗口模式**下跑，
## 而窗口模式下 `_title_menu_enabled()` 恒为 true —— 标题菜单会盖住整个棋盘，
## 截出来的是一张"深海魔塔 / 开始游戏"的菜单图。它以前能用是因为那时还没做标题菜单。
## 这里在截图前先 `menu.close()` + `_set_title_screen(false)`。
##
## 跑法：
##   export APPDATA='D:\AI WorkSpace\DeepseekSpace\MagicTower\.appdata'
##   "/d/Godot 4.7/Godot_v4.7.2-stable_win64_console.exe" --path . \
##     --script res://tools/shot_book_ui.gd --resolution 2400x1350 --quit-after 600

const GRANT_SAVE := "res://_shot_book_grant.json"


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.5)

	var api = main._api
	var board = main.get_node("Board")
	var book: Control = main.get_node_or_null("BookPanel")
	api.set_monster_ai_enabled(false)

	# 关掉标题菜单（窗口模式下它一定在）
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null and menu.has_method("close"):
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.25)

	# 袋里：白剑（可升阶）、淬潮石（材料）、两瓶白红药水（可合成）、攻击宝石（不能升）
	var doc := {
		"version": 2, "floor": 3,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 40, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
		"pages": _pages_full_area(),
		"bag": [
			{"id": 6, "count": 1, "grade": 1},
			{"id": 11, "count": 1, "grade": 1},
			{"id": 1, "count": 1, "grade": 1},
			{"id": 1, "count": 1, "grade": 1},
			{"id": 4, "count": 2, "grade": 1},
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
		print("BOOKUI SKIP: 没有袋子图标")
		_cleanup()
		quit(1)
		return

	# 1) 干净状态：书页格盘 + 袋子
	await _shot("_shot_book_clean.png")

	# 2) 右键白剑（可升阶）→ 浮层
	_right_click(icons[0])
	await _wait(0.45)
	print("白剑 title=", book.get("_craft_title").text)
	print("      body =", book.get("_craft_body").text)
	await _shot("_shot_book_sword.png")

	# 3) 右键材料
	if icons.size() > 1:
		_right_click(icons[1])
		await _wait(0.40)
		print("材料 title=", book.get("_craft_title").text)
		print("      body =", book.get("_craft_body").text)
		await _shot("_shot_book_material.png")

	# 4) 右键药水（可合成）
	if icons.size() > 2:
		_right_click(icons[2])
		await _wait(0.40)
		print("药水 title=", book.get("_craft_title").text)
		print("      body =", book.get("_craft_body").text)
		await _shot("_shot_book_potion.png")

	print("BOOKUI_RESULT=DONE")
	_cleanup()
	quit()


func _pages_full_area() -> Array:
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
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("res://" + name)
	print("SHOT=", name, "  ", img.get_width(), "x", img.get_height())


func _cleanup() -> void:
	if FileAccess.file_exists(GRANT_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT_SAVE))
