extends SceneTree
## 复现「袋子内拖动换位置」—— 用户说「还是不能拖动换位置」。
##
## 读 `_finish_drag()` 的 `kind == "stash"` 分支就能看出来：
##   材料 → 升阶分支；药水 → 合成分支；其余 → **只在 `over == "page"` 时摆放**，
##   然后无条件 `return`。**没有任何 `over == "bag"` 的分支。**
## 所以「从袋子里拖到袋子另一处」= 什么都不做，图标弹回原位。
##
## 这个脚本量化确认：拖动前后，卡片位置的**实际坐标**变了没有。

const GRANT := "res://_dbg_reorder_grant.json"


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
	await _wait(0.3)

	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 6, "count": 1, "grade": 1},
			{"id": 4, "count": 2, "grade": 1},
			{"id": 1, "count": 1, "grade": 1},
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
	var vp := root.get_viewport()
	var before: Array = []
	var cards: Array = book.get("_bag_icons")
	for c in cards:
		before.append((c as Control).position)
	print("REORDER 拖前顺序（按 slot）: ", _names(book))
	print("REORDER 拖前 %d 张卡：" % cards.size())
	for i in range(cards.size()):
		print("   #%d pos=%s" % [i, (cards[i] as Control).position])

	# 把第 0 张（剑）拖到袋子右下角空白处
	var card: Control = cards[0]
	var from: Vector2 = card.global_position + card.size * 0.5
	var area: Rect2 = book.get("_bag_area")
	var box: Control = book.get("_box")
	# 目标改为**第 2 张卡**（宝石）的中心 —— 明确测"换到那个位置"
	var dst_card: Control = cards[mini(2, cards.size() - 1)]
	var target_box: Vector2 = (dst_card.position + dst_card.size * 0.5)
	var to_vp: Vector2 = box.global_position + target_box
	var from_w: Vector2 = vp.get_final_transform() * from
	var to_w: Vector2 = vp.get_final_transform() * to_vp
	print("REORDER 拖到 box 局部 %s" % target_box)
	print("REORDER _bag_area=%s  _box.position=%s  _bag_hit=%s" % [
		book.get("_bag_area"), box.position, book.get("_bag_hit")])
	print("REORDER 目标换面板坐标 = %s  in _bag_hit? %s" % [
		box.position + target_box, (book.get("_bag_hit") as Rect2).has_point(box.position + target_box)])

	_click(true, from_w)
	await _wait(0.06)
	for i in range(8):
		_motion(from_w.lerp(to_w, float(i + 1) / 8.0))
		await _wait(0.04)
	print("REORDER 移动后 over=%s drop_bag=%s 提示='%s'" % [
		book.get("_drag_over"), book.get("_drop_bag"), book.call("_drag_hint")])
	_click(false, to_w)
	await _wait(0.35)

	cards = book.get("_bag_icons")
	var moved := 0
	for i in range(mini(cards.size(), before.size())):
		var now: Vector2 = (cards[i] as Control).position
		if now.distance_to(before[i]) > 2.0:
			moved += 1
	# 关键：卡片内容（名字）顺序变了吗？位置是槽位决定的，只比坐标看不出来。
	var names_before: Array = []
	var names_after: Array = []
	var raw: Array = (book.get("_bag_icons") as Array)
	print("REORDER 拖后顺序（按 slot）: ", _names(book))
	print("REORDER 拖后：位置变了的卡片数 = %d / %d" % [moved, cards.size()])
	for i in range(cards.size()):
		print("   #%d pos=%s" % [i, (cards[i] as Control).position])
	print("REORDER_RESULT=%s" % ("MOVED" if moved > 0 else "NO_MOVE"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _names(book: Control) -> String:
	var out: Array = []
	for c in (book.get("_bag_icons") as Array):
		var si: int = book.call("_stash_index_of", (book.get("_bag_icons") as Array).find(c))
		var nm := "?"
		var st: Array = book.get("_stash")
		if si >= 0 and si < st.size():
			nm = String((st[si] as Dictionary).get("name", "?"))
		out.append(nm)
	return str(out)


func _click(pressed: bool, pos: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	if pressed:
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mb)


func _motion(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mm)
