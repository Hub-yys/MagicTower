extends SceneTree
## 实测「袋子图标能不能拖」—— 端到端：模拟按下 → 移动 → 松手，看后端变没变。
##
## 用户报「道具袋的东西也不能拖拽」。上一版把摊开的下标修对了
## （`_stash_index_of`），但那只保证"指对了格子"，不保证**拖拽本身**能启动。
## 可能的断点：
##   ① `card.rotation` 让 `mb.position`（局部坐标）与面板坐标对不上；
##   ② `_bag_view` / `_box` 的 `mouse_filter` 把事件吃掉；
##   ③ `_pointer` 算错导致 `_drag_over` 判成 "none"，松手时走不到摆放分支。
##
## 这个脚本每一步都打日志，一眼看出断在哪。

const GRANT := "res://_dbg_drag_grant.json"


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.5)
	(main._api as Object).call("set_monster_ai_enabled", false)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.2)

	var doc := {
		"version": 1, "floor": 3, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 40,
		"exp": 0, "level": 1, "key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [{"id": 6, "count": 1, "grade": 1}],
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	main._api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.4)

	var book: Control = main.get_node_or_null("BookPanel")
	var icons: Array = book.get("_bag_icons")
	if icons.is_empty():
		print("DRAG 没有图标")
		quit(1)
		return
	var card: Control = icons[0]
	print("DRAG card mouse_filter = ", card.mouse_filter, "  (STOP=0 IGNORE=2)")
	print("DRAG card rot = ", card.rotation, "  pivot = ", card.pivot_offset)
	print("DRAG card global_rect = ", card.get_global_rect())

	# 按下
	var cpos: Vector2 = card.global_position + card.size * 0.5
	var w := root.get_final_transform() * cpos
	_click(MOUSE_BUTTON_LEFT, true, w)
	await _wait(0.05)
	print("DRAG after press: _drag = ", book.get("_drag"))
	_click(MOUSE_BUTTON_LEFT, false, w)
	await _wait(0.05)
	print("DRAG after release(fast tap): _drag = ", book.get("_drag"))

	# 真正拖：按住 → 移动几步 → 松手在袋子空白处
	_click(MOUSE_BUTTON_LEFT, true, w)
	await _wait(0.05)
	print("DRAG press2: drag 非空 = ", not (book.get("_drag") as Dictionary).is_empty())
	for i in range(4):
		_motion(w + Vector2(12 * (i + 1), 8 * (i + 1)))
		await _wait(0.03)
	print("DRAG 移动中 pointer = ", book.get("_pointer"), " drag_over = ", book.get("_drag_over"))
	_click(MOUSE_BUTTON_LEFT, false, w + Vector2(60, 40))
	await _wait(0.25)
	print("DRAG after release: _drag = ", book.get("_drag"))
	var bag: Array = main._api.get_bag_info().get("items", [])
	print("DRAG 后端袋子件数 = ", bag.size(), " len=", bag.size())
	print("DRAG_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _click(btn: int, pressed: bool, pos: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = btn
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	root.push_input(mb)


func _motion(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(mm)
