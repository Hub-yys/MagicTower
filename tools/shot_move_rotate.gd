extends SceneTree

## 第六十三轮：需求 1 的**真实窗口**端到端确认。
##
## 探针（verify_book_ui.gd 2-i）已经把「挪页后悬停三值不变式」测死了，但它跑在
## headless 里、并且是手动 set `_drag`/调 `_finish_drag()` 的半合成路径。这份脚本
## 走真实鼠标事件：左键按住书页本体 → 拖到别处 → 松手 → **不移动鼠标**直接按 R。
## 这正是用户抱怨的那条路径（拖完就按 R），headless 探针覆盖不到「鼠标真的没动」。
##
##   必须窗口模式跑（截图 + 真实输入）：
##     APPDATA=<可写目录> Godot --path . --script res://tools/shot_move_rotate.gd
##
## 输出：_shot_move_rotate_before.png / _shot_move_rotate_after.png（2400×1350）
##       + 控制台 BEFORE_* / AFTER_* 行。

const GRANT_SAVE := "res://_shot_move_rotate_grant.json"


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.4)

	var api = main._api
	var board = main.get_node("Board")
	var book: Control = main.get_node_or_null("BookPanel")
	api.set_monster_ai_enabled(false)

	# 一张 3×1 长条页放在 (0,1)，右边留空好拖动。再放一张方页当路障，
	# 确认旋转只动被拖的那张。
	var doc := {
		"version": 1, "floor": 3,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 40, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
		"pages": [
			{"shape": 2, "rot": 0, "x": 0, "y": 0},  # PAGE_LINE3 3×1
			{"shape": 5, "rot": 0, "x": 3, "y": 3},  # PAGE_BLOCK4 2×2
		],
		"bag": [],
	}
	var f := FileAccess.open(GRANT_SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	print("load_game -> ", api.load_game(GRANT_SAVE))
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.5)

	# ⚠️ 落点必须给旋转留出空间：3×1 在 (0,0) 转 90° 变 1×3，要占 y=0,1,2。
	#    所以把它**往下拖到 (0,1)**（占 y=1,2,3 —— 第 3 行以下全空）。
	#    第一次踩过：拖到 (0,3) 后转成 1×3 要占 y=3,4,5，第 5 行不存在 ⇒
	#    C++ 正确回「转过来就装不下了」，看起来像 R 键又坏了。
	var c: float = book._cell_px()
	var from: Vector2 = book._page.global_position + book._page_rect.position \
		+ Vector2(1.5 * c, 0.5 * c)          # 长条页 (0,0) 那一格
	var to: Vector2 = book._page.global_position + book._page_rect.position \
		+ Vector2(1.5 * c, 1.5 * c)          # 拖到 (0,1) 附近（落点会吸附）
	_drag(from, to)
	await _wait(0.4)

	var pages: Array = api.get_book_info().get("pages", [])
	var p0: Dictionary = pages[0] if pages.size() > 0 else {}
	print("BEFORE_DRAG x=%d y=%d w=%d h=%d rot=%d"
		% [int(p0.get("x", -1)), int(p0.get("y", -1)), int(p0.get("w", -1)),
		   int(p0.get("h", -1)), int(p0.get("rot", -1))])
	# 拖完之后**鼠标就停在这里**，一动都不动 —— 这正是用户的路径。
	print("BEFORE_HOVER _hover_cell=", book.get("_hover_cell"),
		" _hover_page=", book.get("_hover_page"),
		" 页主=", book._page_owner(int(book.get("_hover_cell").x), int(book.get("_hover_cell").y)))
	await _shot("_shot_move_rotate_before.png")

	# 直接按 R：不再 motion。
	_key(KEY_R)
	await _wait(0.45)

	pages = api.get_book_info().get("pages", [])
	p0 = pages[0] if pages.size() > 0 else {}
	print("AFTER_R x=%d y=%d w=%d h=%d rot=%d"
		% [int(p0.get("x", -1)), int(p0.get("y", -1)), int(p0.get("w", -1)),
		   int(p0.get("h", -1)), int(p0.get("rot", -1))])
	print("RESULT rot_is_1=", int(p0.get("rot", -1)) == 1,
		"  bbox_is_1x3=", int(p0.get("w", -1)) == 1 and int(p0.get("h", -1)) == 3,
		"  page_count=", api.get_book_info().get("page_count", -1))
	await _shot("_shot_move_rotate_after.png")

	if FileAccess.file_exists(GRANT_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT_SAVE))
	quit()


func _shot(name: String) -> void:
	var img: Image = root.get_viewport().get_texture().get_image()
	var out := "res://" + name
	img.save_png(out)
	print("SHOT=", out, "  ", img.get_width(), "x", img.get_height())


func _win(pos: Vector2) -> Vector2:
	return root.get_final_transform() * pos


func _drag(from: Vector2, to: Vector2) -> void:
	var w0 := _win(from)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = w0
	press.global_position = w0
	root.push_input(press)
	for i in range(1, 9):
		var p: Vector2 = _win(from.lerp(to, float(i) / 8.0))
		var m := InputEventMouseMotion.new()
		m.position = p
		m.global_position = p
		root.push_input(m)
	var w1 := _win(to)
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = w1
	rel.global_position = w1
	root.push_input(rel)


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var k := InputEventKey.new()
		k.keycode = code
		k.physical_keycode = code
		k.pressed = pressed
		root.push_input(k)
