extends SceneTree
## 验证「卡片还能不能被点中」—— `StyleBoxEmpty` 之后 `Panel` 的命中测试。
##
## 第五十改为了「只显示道具本身」，把卡片的样式盒换成了 `StyleBoxEmpty`。
## 而 `Panel` 的 `_has_point()` 是**按样式盒算的**（`StyleBox.get_offset()` +
## `Panel` 自己不管矩形）。空样式盒可能让整张卡片**不可点击** ——
## 那用户看到的就是"任何拖动都不行"，而所有程序内验证（直接调 `_begin_drag`）
## 都还是绿的，因为那条路根本不经过命中测试。
##
## 这个脚本直接调 `card.get_global_rect().has_point()` 之外的东西：
## 用 `gui_get_hovered_control()` / 手工 `push_input` 看事件被谁接收。

const GRANT := "res://_dbg_hit_grant.json"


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
		"bag": [{"id": 6, "count": 1, "grade": 1}, {"id": 7, "count": 1, "grade": 1}],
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
	print("HIT 卡片数 = %d" % cards.size())
	var card: Control = cards[0]
	var sb: StyleBox = card.get_theme_stylebox("panel")
	print("HIT 样式盒类型 = %s" % (sb.get_class() if sb != null else "null"))
	print("HIT card rect = %s  size=%s mouse_filter=%d" % [
		card.get_global_rect(), card.size, card.mouse_filter])

	# ① Godot 自己的命中判定
	var center: Vector2 = card.global_position + card.size * 0.5
	var local: Vector2 = card.get_global_transform().affine_inverse() * center
	print("HIT 到 has_point 之前, local=%s" % str(local))
	print("HIT card 类型 = %s" % card.get_class())
	print("HIT card.get_rect().has_point(local) = %s" % str(card.get_rect().has_point(local)))

	# ② 事件到底被谁吃了
	var w: Vector2 = vp.get_final_transform() * center
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = w
	mb.global_position = w
	mb.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(mb)
	await _wait(0.08)
	print("HIT push_input 后 drag=%s" % str(book.get("_drag")))

	# ③ 松手清理
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = w
	rel.global_position = w
	root.push_input(rel)
	await _wait(0.10)
	print("HIT_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()
