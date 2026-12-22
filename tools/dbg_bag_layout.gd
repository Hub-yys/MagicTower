extends SceneTree
## 打印袋子布局的**真实数值**，别靠猜。
##
## 连续三版都在"看起来还是出界"和"改哪里"之间打转：
## 内缩加了、限幅加了，最左一列还是被切。原因多半是某个坐标系的量用错了
## （`_bag_area` 是 `_box` 局部坐标，而 `_box` 自己又有 position/size）。
## 这个脚本把每个量都打出来，一眼定位。

const GRANT := "res://_dbg_bag_grant.json"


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
		"version": 2, "floor": 3, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 40,
		"exp": 0, "level": 1, "key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 6, "count": 1, "grade": 1},
			{"id": 11, "count": 1, "grade": 1},
			{"id": 1, "count": 1, "grade": 1},
			{"id": 1, "count": 1, "grade": 1},
			{"id": 4, "count": 2, "grade": 1},
		],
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
	var box: Control = book.get("_box")
	var area: Rect2 = book.get("_bag_area")
	print("DBG 面板 size          = ", book.size)
	print("DBG _box.position       = ", box.position, "   _box.size = ", box.size)
	print("DBG _bag_area (box局部) = ", area)
	print("DBG _bag_area 换成面板  = ", Rect2(box.position + area.position, area.size))
	print("DBG _bag_isz            = ", book.get("_bag_isz"))
	print("DBG _inner_w            = ", book.get("_inner_w"))
	var icons: Array = book.get("_bag_icons")
	print("DBG 图标数 = ", icons.size())
	for i in range(icons.size()):
		var c: Control = icons[i]
		# 面板坐标 = _box.position + card.position（card 是 _box 的子节点）
		var pnl := box.position + c.position
		print("DBG   #%d pos(box)=%s  pos(panel)=%s  size=%s rot=%.3f 右沿=%s"
			% [i, c.position, pnl, c.size, c.rotation, pnl.x + c.size.x])
	print("DBG 面板宽 = %.1f   （任何 pos(panel)+size.x 超过它就出界）" % book.size.x)
	print("DBG_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()
