extends SceneTree
## 验证「多件摊开 + 拖走一件」之后的状态。
##
## 用户报「道具袋的东西也不能拖拽」。单件（`count=1`）实测三种输入路径都能拖
## （push_input / parse_input_event / 端到端摆放）。所以问题很可能只出现在
## **摊开的那些副本**上：
##
##   1 格 `count=3` → 摊成 3 张卡片，它们共用**同一个** `bag_index`；
##   拖走第 1 张 → 后端 count 3→2 → `_stash` 重建 → 卡片数变 2；
##   但 `_bag_icons` 里第 2、3 张卡片的 meta 还是旧的 `stash_index`。
##
## 这个脚本对 1 格 count=3 逐张拖，每步打印后端与卡片数。

const GRANT := "res://_dbg_stack_grant.json"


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
		"victory": false, "boss_dead": false, "grid": [],
		"pages": [
			{"shape": 4, "rot": 0, "x": 0, "y": 0}, {"shape": 1, "rot": 0, "x": 4, "y": 0},
			{"shape": 4, "rot": 0, "x": 0, "y": 1}, {"shape": 1, "rot": 0, "x": 4, "y": 1},
			{"shape": 4, "rot": 0, "x": 0, "y": 2}, {"shape": 1, "rot": 0, "x": 4, "y": 2},
			{"shape": 4, "rot": 0, "x": 0, "y": 3}, {"shape": 1, "rot": 0, "x": 4, "y": 3},
			{"shape": 4, "rot": 0, "x": 0, "y": 4}, {"shape": 1, "rot": 0, "x": 4, "y": 4},
		],
		# 一格 3 瓶红药水（会被摊成 3 张卡）
		"bag": [{"id": 1, "count": 3, "grade": 1}],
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
	_report(book, main, "初始")

	for rnd in range(3):
		var cards: Array = book.get("_bag_icons")
		if cards.size() <= rnd:
			print("STK 第%d轮没有第 %d 张卡，停" % [rnd + 1, rnd])
			break
		var card: Control = cards[rnd]
		if card == null or not is_instance_valid(card):
			print("STK 第%d轮卡已失效" % [rnd + 1])
			break
		var idx: int = card.get_meta("stash_index", -1)
		var bi: int = card.get_meta("bag_index", -1)
		print("STK 第%d轮：拖 卡片#%d (meta stash_index=%d bag_index=%d)" % [rnd + 1, rnd, idx, bi])
		var from: Vector2 = card.global_position + card.size * 0.5
		var page: Control = book.get("_page")
		var prect: Rect2 = book.get("_page_rect")
		var to: Vector2 = page.global_position + prect.position + prect.size * 0.5
		_real_click(true, from)
		await _wait(0.05)
		for i in range(6):
			_real_motion(from.lerp(to, float(i + 1) / 6.0))
			await _wait(0.04)
		_real_click(false, to)
		await _wait(0.35)
		_report(book, main, "  拖完")

	print("STK_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _report(book: Control, main: Node, tag: String) -> void:
	var info: Dictionary = main._api.get_book_info()
	var stash: Array = info.get("stash", [])
	var counts: Array = []
	for s in stash:
		counts.append("%s×%d" % [String(s.get("name", "?")), int(s.get("count", 0))])
	print("STK %s placements=%d stash=%s 卡片数=%d" % [
		tag, (info.get("placements", []) as Array).size(), str(counts),
		(book.get("_bag_icons") as Array).size()])


func _real_click(pressed: bool, pos: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	if pressed:
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mb)


func _real_motion(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mm)
