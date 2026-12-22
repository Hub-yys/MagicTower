extends SceneTree

## 右栏「书页 + 道具袋」的实际样子，以及拖拽途中的样子。
##
##   必须**窗口模式**跑（不能 --headless，headless 的 viewport 取不到真实画面）：
##     APPDATA=<可写目录> Godot --path . --script res://tools/shot_book_panel.gd
##
## 输出（项目根）：_shot_bag_idle.png / _shot_bag_hover.png / _shot_bag_drag.png，均 2400×1350。
##
## 第六十轮补：这份存档现在显式带 `pages`，而且是**几张形状不同、彼此留缝**的页，
## 而不是开局那两张 —— 截图要能一眼看出「书页层」长什么样（异形轮廓 + 每张不同颜色），
## 铺满 30 格反而会把这条新东西藏起来。

const GRANT_SAVE := "res://_shot_book_panel_grant.json"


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

	# 发一批形状各异的道具，让袋子看起来是"真的袋子"而不是空框
	var doc := {
		"version": 2, "floor": 3,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 40, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
		# 书页：方页 2×2 @(0,0)、长条页 3 @(3,0)、L 形页 @(0,2)、T 形页 @(3,3)。
		# 四张形状都不一样，颜色按 index 轮转，截图里应当看得出区别。
		# ⚠️ L 形页 rot=0 时包围盒是 2×3，放 y=3 会 y+h=6 越界被 C++ 拒掉
		#    （第一次就踩了：4 张只读回 3 张、11 格）。
		"pages": [
			{"shape": 5, "rot": 0, "x": 0, "y": 0},  # PAGE_BLOCK4 方页  2×2
			{"shape": 2, "rot": 0, "x": 3, "y": 0},  # PAGE_LINE3  长条页 3×1
			{"shape": 7, "rot": 0, "x": 0, "y": 2},  # PAGE_ELL4   L 形页 2×3
			{"shape": 6, "rot": 0, "x": 3, "y": 3},  # PAGE_TEE4   T 形页 3×2
		],
		"bag": [
			{"id": 6, "count": 1},   # 大剑 sword  (BookItemId 1, 1x3)
			{"id": 7, "count": 1},   # 大盾 shield (BookItemId 2, 2x2)
			{"id": 4, "count": 2},   # 攻击宝石 gem_red (5, 1x1)
			{"id": 5, "count": 1},   # 防御宝石 gem_blue (6, 1x1)
			{"id": 1, "count": 3},   # 红药水 potion_red (7, 1x1)
			{"id": 3, "count": 1},   # 深海灵药 elixir (9, 1x2)
		],
	}
	var f := FileAccess.open(GRANT_SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	print("load_game -> ", api.load_game(GRANT_SAVE))
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.5)
	print("页数=", api.get_book_info().get("page_count", -1),
		"  可用格=", api.get_book_info().get("page_cells", -1))

	# 先在书页上摆几件，让截图能回答「摆上去之后还认不认得出是什么道具」
	# （第六十一轮用户 m04097 第 3 条：以前摆上去会变成纯色方块）。
	# 大剑 1×3 竖着放第 0 列：(0,1)(0,2) 属方页、(0,3) 属 L 形页 —— 顺带演示跨页。
	print("place sword -> ", api.place_book_item(1, 0, 1))   # BookItemId 1 深海大剑 1×3
	print("place gem_r -> ", api.place_book_item(5, 1, 1))   # 5 攻击宝珠 1×1
	print("place gem_b -> ", api.place_book_item(6, 4, 0))   # 6 防御宝珠 1×1
	main._refresh_bag_panels()
	await _wait(0.3)

	await _shot("_shot_bag_idle.png")

	# 悬停一件道具：看副标题行的一行式详情
	# 取红药水（1×1）：它 can_place 为真，格子小，拖拽演示时落点好挑。
	var hi := 2
	var card: Control = book._bag_icons[hi]
	var cpos: Vector2 = card.global_position + card.size * 0.5
	var mm := InputEventMouseMotion.new()
	var w := root.get_final_transform() * cpos
	mm.position = w
	mm.global_position = w
	root.push_input(mm)
	await _wait(0.35)
	await _shot("_shot_bag_hover.png")

	# 拖到**有页的空格**上：红药水 1×1，落到 (1,0)。
	# 那一格没有别的东西、归属方页 ⇒ 预览框应当**绿色**。
	# 截图要同时回答两件事：①已经摆上的道具还是它自己（剑/宝石贴图）
	# ②正在拖的那件也是它自己（红药水贴图），不是一块颜色。
	var c2: float = book._cell_px()
	var to: Vector2 = book._page.global_position + book._page_rect.position + Vector2(1.5 * c2, 0.5 * c2)
	_drag(cpos, to)
	await _wait(0.3)
	await _shot("_shot_bag_drag.png")
	print("拖拽中：_drag_over=", book._drag_over, "  _drop_cell=", book._drop_cell,
		"  fits=", book._drag_fits(), "  owner(1,0)=", book._page_owner(1, 0))

	# 别把发道具用的存档留在项目里（下次真开游戏时它会顶掉玩家存档）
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
	for i in range(1, 7):
		var p: Vector2 = _win(from.lerp(to, float(i) / 6.0))
		var m := InputEventMouseMotion.new()
		m.position = p
		m.global_position = p
		root.push_input(m)
