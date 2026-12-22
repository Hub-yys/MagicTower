extends SceneTree
## 把 58 关的棋盘（**真实游戏贴图**）各截一张，再按章节拼成带关卡号的对照图。
## 跑法： Godot --path . --script res://tools/shot_levels58.gd   （不能加 --headless）

const OUT := "res://_levels58/"
const SHEETS := "res://_levels58/sheets/"

const CHAPTERS := [
	[1, 5], [6, 15], [16, 27], [28, 42], [43, 52], [53, 58],
]


func _initialize() -> void:
	_run.call_deferred()


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHEETS))

	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.5)
	var api: Object = main.get("_api")
	api.call("set_monster_ai_enabled", false)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.3)

	var board: Node2D = main.get_node("Board")
	var paths: Array = []
	var labels: Array = []
	var max_floor := int(api.get_max_floor())
	for fl in range(1, max_floor + 1):
		api.reset_to_floor(fl)
		board.refresh_all()
		main._sync_state()
		await _wait(0.25)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img: Image = root.get_viewport().get_texture().get_image()
		# 棋盘坐标是画布坐标（2400×1350），截图是窗口像素 ⇒ 按比例换算
		var ts := float(board.get("tile_size")) * float(board.get("view_scale"))
		var gp := board.global_position
		var kx := float(img.get_width()) / 2400.0
		var ky := float(img.get_height()) / 1350.0
		var rect := Rect2i(int(gp.x * kx), int(gp.y * ky),
				int(ts * 11.0 * kx), int(ts * 11.0 * ky))
		var path := OUT + "f%02d.png" % fl
		img.get_region(rect).save_png(path)
		paths.append(path)
		labels.append(String(api.get_level_label()))
		print("SAVED ", path, "  ", labels[-1])

	main.queue_free()
	await _wait(0.4)
	RenderingServer.set_default_clear_color(Color(0.07, 0.09, 0.13))

	for ci in CHAPTERS.size():
		var idx: Array = []
		for fl in range(int(CHAPTERS[ci][0]), int(CHAPTERS[ci][1]) + 1):
			idx.append(fl - 1)
		var cols := 5 if idx.size() > 6 else 3
		await _sheet(paths, labels, idx, cols, SHEETS + "chapter%d.png" % (ci + 1))

	var all_idx: Array = []
	for i in range(paths.size()):
		all_idx.append(i)
	await _sheet(paths, labels, all_idx, 8, SHEETS + "all.png")

	print("LEVELS58_SHOTS=DONE")
	quit()


func _sheet(paths: Array, labels: Array, idx: Array, cols: int, out: String) -> void:
	var rows := int(ceilf(float(idx.size()) / float(cols)))
	var cw := floorf((2360.0 - float(cols - 1) * 12.0) / float(cols))
	var ch := floorf((1300.0 - float(rows - 1) * 8.0 - float(rows) * 40.0) / float(rows))
	var side := minf(cw, ch)

	var grid := GridContainer.new()
	grid.columns = cols
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	root.add_child(grid)

	for i in idx:
		var vb := VBoxContainer.new()
		var tr := TextureRect.new()
		var im := Image.load_from_file(ProjectSettings.globalize_path(paths[i]))
		tr.texture = ImageTexture.create_from_image(im)
		tr.custom_minimum_size = Vector2(side, side)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		var lb := Label.new()
		lb.text = String(labels[i])
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb.add_theme_font_size_override("font_size", 30)
		vb.add_child(tr)
		vb.add_child(lb)
		grid.add_child(vb)

	await _wait(0.5)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out)
	grid.queue_free()
	await _wait(0.2)
	print("SHEET ", out)
