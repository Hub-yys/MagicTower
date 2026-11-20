extends SceneTree
## 复现「点合成按钮没效果」。
##
## 用户截图：浮层里 `[红药水]×2 = [红药水]`，右上「合成」按钮可见，
## 但点下去没反应。
##
## 怀疑：`_craft_box` 是 `MOUSE_FILTER_STOP` 且 `gui_input` 里**任何点击都先
## `_hide_craft()`** —— 按钮在浮层内部，点击先冒泡到浮层的 gui_input，
## 浮层隐藏后按钮的 `pressed` 可能已经来不及（或按钮被隐藏、信号不再派发）。
##
## 同时验证 `_craft_kind` 是否被正确设成 "merge"。

const GRANT := "res://_dbg_btn_grant.json"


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
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 28,
		"exp": 0, "level": 1, "key_yellow": 1, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 1, "count": 1, "grade": 1},
			{"id": 1, "count": 1, "grade": 1},
			{"id": 4, "count": 1, "grade": 1},
		],
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	main._api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.45)

	var book: Control = main.get_node_or_null("BookPanel")
	var vp := root.get_viewport()
	var cards: Array = book.get("_bag_icons")
	if cards.is_empty():
		print("BTN 无卡片")
		quit(1)
		return

	# 右键药水 → 浮层
	var c: Control = cards[0]
	_rclick(c.global_position + c.size * 0.5)
	await _wait(0.35)
	print("BTN kind='%s' recipe.symbol='%s'" % [
		book.get("_craft_kind"),
		String((book.get("_craft_recipe") as Dictionary).get("symbol", "?"))])
	print("BTN recipe.inputs 条数 = %d" % ((book.get("_craft_recipe") as Dictionary).get("inputs", []) as Array).size())
	var act: Button = book.get("_craft_action")
	var box: Control = book.get("_craft_box")
	print("BTN 按钮 visible=%s disabled=%s text='%s' rect=%s" % [
		str(act.visible), str(act.disabled), act.text, act.get_global_rect()])
	print("BTN 浮层 visible=%s" % str(box.visible))

	var before: Array = main._api.get_book_info().get("stash", [])
	print("BTN 点击前 stash 件数=%d" % before.size())

	# 点按钮（真事件）
	var bp: Vector2 = vp.get_final_transform() * (act.global_position + act.size * 0.5)
	print("BTN 点击点(视口)=%s" % (act.global_position + act.size * 0.5))
	_click(true, bp)
	await _wait(0.08)
	_click(false, bp)
	await _wait(0.5)

	var after: Array = main._api.get_book_info().get("stash", [])
	print("BTN 点击后 stash 件数=%d  grade=%s" % [after.size(),
		str((after[0] as Dictionary).get("grade", -1)) if after.size() > 0 else "-"])
	print("BTN 浮层现在 visible=%s" % str(box.visible))

	# 再直接调一次函数，区分"信号没触发" vs "函数本身有问题"
	var before2: Array = main._api.get_book_info().get("stash", [])
	book.call("_on_craft_action")
	await _wait(0.4)
	var after2: Array = main._api.get_book_info().get("stash", [])
	print("BTN 直调函数：%d -> %d" % [before2.size(), after2.size()])
	print("BTN_RESULT=DONE")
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


func _rclick(pos: Vector2) -> void:
	var w := root.get_viewport().get_final_transform() * pos
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.pressed = pressed
		e.position = w
		e.global_position = w
		Input.parse_input_event(e)
