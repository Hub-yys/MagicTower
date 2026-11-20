extends SceneTree
## 窗口模式下逐项验证「袋子内拖动」，**每一步都打印**，看清哪个环节断。
##
## 用户第三次报「还是不能自由拖拽」。之前所有脚本都绿，所以要换一种查法：
## 不预设"应该走哪条路"，而是把**每个可能挡住拖动的东西**都列出来：
##   ① 卡片本身的 mouse_filter / 是否被遮挡
##   ② 拖起来之后 `_drag_over` / `_drop_bag` 有没有值
##   ③ 松手后 `_bag_order` 变没变
##   ④ 有没有别的东西（toast / craft 浮层 / 拖拽影子）盖在袋子上吃掉点击

const GRANT := "res://_dbg_free_grant.json"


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
		"version": 1, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 1, "count": 1, "grade": 1},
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
	var cards: Array = book.get("_bag_icons")
	print("FREE 卡片数 = %d  order=%s" % [cards.size(), str(book.get("_bag_order"))])
	if cards.size() < 2:
		print("FREE 卡片不足")
		quit(1)
		return

	# ① 遮挡检查：把面板上所有可见控件按 z 排一遍，找谁盖在袋子区上方
	var bag_hit: Rect2 = book.get("_bag_hit")
	print("FREE _bag_hit = %s" % bag_hit)
	for ch in book.get_children():
		if ch is Control and (ch as Control).visible:
			var r: Rect2 = (ch as Control).get_global_rect()
			if r.intersects(bag_hit):
				print("FREE 与袋子相交的兄弟控件: %s z=%d filter=%s rect=%s" % [
					ch.name, (ch as Control).z_index, (ch as Control).mouse_filter, r])

	var src: Control = cards[0]
	var dst: Control = cards[1]
	print("FREE src rect=%s  dst rect=%s" % [src.get_global_rect(), dst.get_global_rect()])

	var from: Vector2 = vp.get_final_transform() * (src.global_position + src.size * 0.5)
	var to: Vector2 = vp.get_final_transform() * (dst.global_position + dst.size * 0.5)
	print("FREE from=%s to=%s" % [from, to])

	_click(true, from)
	await _wait(0.06)
	print("FREE 按下后 drag=%s" % str(book.get("_drag")))
	for i in range(8):
		_motion(from.lerp(to, float(i + 1) / 8.0))
		await _wait(0.04)
	print("FREE 移动后 over=%s drop_bag=%s 提示='%s'" % [
		book.get("_drag_over"), book.get("_drop_bag"), book.call("_drag_hint")])
	_click(false, to)
	await _wait(0.35)
	print("FREE 松手后 order=%s" % str(book.get("_bag_order")))
	print("FREE_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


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
