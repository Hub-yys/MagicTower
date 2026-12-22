extends SceneTree
## 复现用户的两条报告：
##   ① 拖红色药瓶放下后，**只剩一瓶**（另一瓶去哪了）
##   ② 拖红色的攻击宝石，结果变成**蓝色的**（图标错位 / 数据串了）
##
## 关键怀疑：自由摆放用 `bag_index` 当键，而**堆叠**会把同 id 同品级的
## 道具合并到一格 —— 一格里 count=2 时，`_bag_pos` 只有一个位置；
## 摊开成 2 张卡后，两张卡共用同一个 `bag_index`，于是：
##   · 拖走其中一张 → 记的位置对两张都生效 → 看起来"少了一瓶"
##   · 或者位置互换后，卡片的 `stash_index` 与视觉错位 → "宝石变色"

const GRANT := "res://_dbg_user_grant.json"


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

	# 按截图：攻击宝石(4)、红药水(1) 各若干
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 28,
		"exp": 0, "level": 1, "key_yellow": 1, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 4, "count": 2, "grade": 1},   # 攻击宝石 ×2（会被摊成 2 张卡）
			{"id": 1, "count": 2, "grade": 1},   # 红药水 ×2
			{"id": 5, "count": 1, "grade": 1},   # 防御宝石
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

	print("== 初始 ==")
	_dump(book, "初始")

	var cards: Array = book.get("_bag_icons")
	if cards.size() < 2:
		print("卡片不足")
		quit(1)
		return

	# 拖第 2 张（红药水）到空处
	var src: Control = cards[1]
	print("拖动目标: 卡片#1 bag_index=%d stash=%d 名=%s" % [
		src.get_meta("bag_index", -1), src.get_meta("stash_index", -1),
		String((book.get("_stash") as Array)[src.get_meta("stash_index", 0)].get("name", "?"))])
	var from_vp: Vector2 = src.global_position + src.size * 0.5
	var to_vp: Vector2 = from_vp + Vector2(src.size.x * 1.6, src.size.y * 1.1)
	var from: Vector2 = vp.get_final_transform() * from_vp
	var to: Vector2 = vp.get_final_transform() * to_vp

	_click(true, from)
	await _wait(0.07)
	for i in range(8):
		_motion(from.lerp(to, float(i + 1) / 8.0))
		await _wait(0.04)
	print("拖动中 over=%s drop_bag=%d 提示='%s'" % [
		book.get("_drag_over"), book.get("_drop_bag"), book.call("_drag_hint")])
	_click(false, to)
	await _wait(0.4)

	print("== 松手后 ==")
	_dump(book, "松手后")
	print("_bag_pos = %s" % str(book.get("_bag_pos")))
	print("USER_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _dump(book: Control, tag: String) -> void:
	var st: Array = book.get("_stash")
	print("-- %s：_stash %d 格" % [tag, st.size()])
	for i in range(st.size()):
		var it: Dictionary = st[i]
		print("   stash[%d] bag=%d %s ×%d book_id=%d item_id=%d sprite=%s grade=%d" % [i,
			int(it.get("bag_index", -1)), String(it.get("name", "?")),
			int(it.get("count", 0)), int(it.get("id", -1)),
			int(it.get("item_id", -1)), String(it.get("sprite", "")),
			int(it.get("grade", 0))])
	var icons: Array = book.get("_bag_icons")
	print("-- %s：%d 张卡片" % [tag, icons.size()])
	for i in range(icons.size()):
		var c: Control = icons[i]
		var si := int(c.get_meta("stash_index", -1))
		var nm := "?"
		if si >= 0 and si < st.size():
			nm = String((st[si] as Dictionary).get("name", "?"))
		print("   卡片[%d] bag_index=%d stash=%d -> %s  pos=%s" % [i,
			int(c.get_meta("bag_index", -1)), si, nm, c.position])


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
