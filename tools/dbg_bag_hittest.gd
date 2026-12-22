extends SceneTree
## 逐点探测：在卡片上**哪些位置点下去能拖动**。
##
## 上一版（`dbg_bag_drag.gd`）点的是 `card.size * 0.5`（正中心）—— 能拖。
## 但用户说拖不动，说明他点的**不是正中心**。卡片有 rotation + pivot_offset，
## 而 Control 的命中测试用的是未旋转的矩形（Godot 4 的 `_has_point` 默认按矩形，
## 旋转只影响绘制）。理论上仍然整块可点。
##
## 所以真正要查的是别的东西：`_box` 是 Panel，图标是它的子节点，
## 而 `_bag_view`（BagView，画袋子底色）也在 `_box` 里、**后 add_child**？
## 如果 BagView 盖在图标上面且 mouse_filter 不是 IGNORE，它会吃掉点击。
##
## 这个脚本对卡片的 5×5 网格逐点按一下，报告哪几个点能建立 `_drag`。

const GRANT := "res://_dbg_probe_grant.json"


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
	var cards: Array = book.get("_bag_icons")
	if cards.is_empty():
		print("PROBE 没有图标")
		quit(1)
		return
	var card: Control = cards[0]

	# 谁盖在上面？
	print("PROBE 树序（_box 的子节点，后者在上）：")
	var box: Control = book.get("_box")
	for i in range(box.get_child_count()):
		var ch := box.get_child(i)
		print("   [%d] %s  filter=%s  rect=%s" % [i, ch.name, ch.mouse_filter,
			(ch as Control).get_global_rect() if ch is Control else "n/a"])

	print("PROBE 卡片 global_rect = ", card.get_global_rect(), " rot=", card.rotation)
	var hits := 0
	for gy in range(5):
		var row := ""
		for gx in range(5):
			var local := Vector2(card.size.x * (0.1 + 0.2 * gx), card.size.y * (0.1 + 0.2 * gy))
			var w: Vector2 = root.get_final_transform() * (card.global_position + local)
			_click(true, w)
			await _wait(0.02)
			var ok: bool = not (book.get("_drag") as Dictionary).is_empty()
			_click(false, w)
			await _wait(0.02)
			row += ("#" if ok else ".")
			if ok:
				hits += 1
		print("PROBE   %s" % row)
	print("PROBE 可拖点数 %d / 25" % hits)
	print("PROBE_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _click(pressed: bool, pos: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	root.push_input(mb)
