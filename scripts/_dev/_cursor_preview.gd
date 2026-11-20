extends SceneTree

## 临时视觉自查脚本（**不属于游戏运行代码**，只给美术调参用）。
##
## 光标和右键落点标记都是运行时程序化绘制的，headless 下的回归套件
## 只能断言状态机（见 tools/verify_cursor.gd），看不出"画出来好不好看"。
## 改完画法后跑这个脚本导出 PNG，肉眼确认即可。
##
## headless 跑 —— 只导出光标贴图（Image 保存不依赖显示服务器）：
##   Godot --headless --path . --script res://scripts/_dev/_cursor_preview.gd
## 窗口跑 —— 另外截落点标记的成功态/失败态整窗图 + 目标格放大裁切：
##   Godot --path . --script res://scripts/_dev/_cursor_preview.gd --resolution 1280x720
##
## 产物一律写到 `user://`（Windows 上是
## `%APPDATA%\Godot\app_userdata\<项目名>\`），不会污染 res:// 工程目录。

const AttackCursor = preload("res://scripts/ui/attack_cursor.gd")

const OUT_CURSOR := "user://preview_cursor.png"
const OUT_CURSOR_BIG := "user://preview_cursor_4x.png"
const OUT_MARKER := "user://preview_marker.png"
const OUT_MARKER_FAIL := "user://preview_marker_fail.png"
## 目标格附近的放大裁切（README 里看得清造型，整窗图太小了）
const OUT_MARKER_ZOOM := "user://preview_marker_zoom.png"
const OUT_MARKER_FAIL_ZOOM := "user://preview_marker_fail_zoom.png"


func _initialize() -> void:
	_run()


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _run() -> void:
	var headless := DisplayServer.get_name() == "headless"

	# ---- 1. 导出光标贴图（headless 也能跑） ----
	#
	# ⚠️ 第五十四轮起 `attack_cursor.gd` 是**动画**的（8 帧），所以这里
	#    导出的是「全部帧横排成一条 + 第 0 帧放大 4 倍」，而不是单帧。
	#    取帧用 `frame_texture(i)` —— 早期这行写的是 `cur.texture()`，
	#    那个名字撞了 `Sprite2D.texture` 属性（会把属性遮成常量、整份脚本
	#    编译不过），实现里已改名；这里也要跟着改，否则脚本一跑就 Parse Error。
	var cur := AttackCursor.new()
	# ⚠️ `_build_frames()` 原本只在 `_ready()` 里调，而这个预览脚本
	#    从来不入树（`AttackCursor.new()` 只是个游离节点），所以必须手动建帧，
	#    否则 `frame_count()` 是 0、`frame_at(i)` 全是 null。
	cur._build_frames()
	var frames: int = cur.frame_count()
	if frames <= 0:
		print("PREVIEW_FAIL 光标没有帧")
		quit()
		return
	var fw: int = cur.cursor_size()
	var sheet := Image.create_empty(fw * frames, fw, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 0))
	var first: Image = null
	for i in range(frames):
		var t: Texture2D = cur.frame_at(i)
		if t == null:
			continue
		var im: Image = t.get_image()
		sheet.blit_rect(im, Rect2i(0, 0, fw, fw), Vector2i(i * fw, 0))
		if i == 0:
			first = im
	if first != null:
		var big: Image = first.duplicate()
		big.resize(fw * 4, fw * 4, Image.INTERPOLATE_NEAREST)   # 4 倍放大看细节
		big.save_png(OUT_CURSOR_BIG)
	sheet.save_png(OUT_CURSOR)
	print("PREVIEW_CURSOR=", ProjectSettings.globalize_path(OUT_CURSOR), " ",
		sheet.get_width(), "x", sheet.get_height(), " frames=", frames)

	if headless:
		print("PREVIEW_DONE=headless")
		quit()
		return

	# ---- 2. 窗口模式：截落点标记（英雄联盟式贴地箭头，**不含文字**） ----
	# ⚠️ 第六十五/六十六轮加了标题菜单：窗口模式下 `_ready()` 会先 `_boot()` 再盖一层
	#    全屏菜单，并且把棋盘/左右栏整块藏起来（`_set_title_screen(true)`）。
	#    不关掉的话截出来是**菜单卡片**，不是落点标记 —— 本脚本 2026-11-15 就踩过。
	#    环境变量必须设在**实例化之前**（`_ready()` 里读它），关菜单/恢复标题态再兜底一遍。
	OS.set_environment("MT_TITLE_MENU", "0")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.2)

	var menu = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null and menu.has_method("close"):
		menu.call("close")
	main.call("_set_title_screen", false)

	var board = main.get_node("Board")
	main._api.set_monster_ai_enabled(false)
	main._running = true
	main._busy = false

	# 找一个离玩家 2~6 步、可走的地面格当标记点
	var start: Vector2i = board.player_cell()
	var target := Vector2i(-1, -1)
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var c := start + Vector2i(dx, dy)
			if c == start:
				continue
			var t: Dictionary = main._api.get_tile_info(c.x, c.y)
			if t.get("type", -1) != 0 or not bool(t.get("walkable", false)):
				continue
			var path: Array = main._bfs_path(start, c)
			if path.size() >= 2 and path.size() <= 6:
				target = c
				break
		if target.x >= 0:
			break

	if target.x < 0:
		print("PREVIEW_FAIL 没找到合适的标记格")
		quit()
		return

	var pos: Vector2 = board.global_position + board.cell_center_px(target) * board.view_scale
	main._marker_show(target, true)
	# ⚠️ 不能设 _marker_persist：_poll_auto_walk() 在 _auto_target<0 的早退分支里
	# 一旦看到 persist 就会立刻淡出（那是"取消寻路"的正确行为）。预览只要它静静亮着。
	await _wait(0.55)          # 等弹入结束、进入呼吸态

	# ★ 裁切中心取**标记自己的 global_position**，别用上面那行手算的 `pos`：
	#   那行假设「棋盘节点位置 + 格心×view_scale」就是屏幕坐标，漏掉了棋盘
	#   节点自己的 position 换算，算出来偏到棋盘外面。2026-11-15 踩过 ——
	#   截出来的"放大图"是一块空地板。标记自己才知道它在哪。
	#   失败态也跟着用这个坐标，两条路径必须同源，否则放大图会和整窗图对不上。
	pos = main._marker.global_position

	var shot: Image = root.get_viewport().get_texture().get_image()
	shot.save_png(OUT_MARKER)
	print("PREVIEW_MARKER target=", target, " scale=", board.view_scale)
	print("PREVIEW_SHOT=", ProjectSettings.globalize_path(OUT_MARKER), " ",
		shot.get_width(), "x", shot.get_height())
	_crop_zoom(shot, pos, OUT_MARKER_ZOOM)

	# ---- 3. 失败态（红）：停留期只有 0.28s，得赶紧截 ----
	main._marker.fail_at(pos, board.view_scale)
	await _wait(0.16)
	var shot2: Image = root.get_viewport().get_texture().get_image()
	shot2.save_png(OUT_MARKER_FAIL)
	print("PREVIEW_SHOT_FAIL=", ProjectSettings.globalize_path(OUT_MARKER_FAIL),
		" failed=", main._marker.is_failed(),
		" label='", main._marker.label_text(), "'")
	_crop_zoom(shot2, pos, OUT_MARKER_FAIL_ZOOM)

	print("PREVIEW_DONE=window")
	quit()


## 把画布坐标 target 附近裁一块并放大，存成 PNG。
##
## ⚠️ 两个坐标系：`target` 是**画布坐标**（2400x1350），而
## `get_image()` 拿到的是**实际窗口像素**（比如 1600x900）。
## 不换算直接裁会偏到棋盘外面去 —— 第一版就是这么截错的。
func _crop_zoom(img: Image, target: Vector2, out_path: String) -> void:
	var vp: Vector2 = root.get_viewport().get_visible_rect().size
	var k: float = float(img.get_width()) / maxf(1.0, vp.x)
	var p: Vector2 = target * k
	var half := 80
	var box := Rect2i(int(p.x) - half, int(p.y) - half, half * 2, half * 2)
	var crop: Image = img.get_region(box)
	crop.resize(half * 8, half * 8, Image.INTERPOLATE_NEAREST)
	crop.save_png(out_path)
	print("PREVIEW_ZOOM=", ProjectSettings.globalize_path(out_path), " scale=", k)
