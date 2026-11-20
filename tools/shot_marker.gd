extends SceneTree

## shot_marker —— 右键落点标记的目视截图（临时脚本，看完即删）
##
## 为什么要它：探针能证明「状态对」（可见/颜色 G>B/无 draw_arc），
## 但证明不了「好看」。用户投诉的是观感，必须看真图。
##
## 拍三种状态：
##   1. 成功态刚弹出（弹入结束后、亮带有中段）
##   2. 成功态稳定（呼吸 + 亮带在前进）
##   3. 失败态（变红）
##
## 跑法（窗口模式，headless 截不出图）：
##   cd MagicTower
##   $env:APPDATA="$(Get-Location)\.appdata"
##   & "D:\Godot 4.7\Godot_v4.7.2-stable_win64_console.exe" --path . `
##       --script res://tools/shot_marker.gd --quit-after 3000

var _main: Node = null
var _board: Node = null
var _marker: Node2D = null


func _initialize() -> void:
	# 标题菜单会挡住棋盘，这里不需要它。
	OS.set_environment("MT_TITLE_MENU", "0")
	var scene: PackedScene = load("res://scenes/main.tscn")
	if scene == null:
		print("SHOT_RESULT=FAIL  主场景加载失败")
		quit(1)
		return
	_main = scene.instantiate()
	root.add_child(_main)
	_run.call_deferred()


func _run() -> void:
	await _wait(1.6)
	_board = _main.get_node_or_null("Board")
	_marker = _main.get_node_or_null("ClickMarker")
	if _board == null or _marker == null:
		print("SHOT_RESULT=FAIL  Board/ClickMarker 缺失")
		quit(1)
		return
	var api: Object = _main.get("_api")
	api.call("set_monster_ai_enabled", false)

	# ★ 窗口模式下 _title_menu_enabled() 恒为 true（它只在 headless 里读环境变量），
	#   所以开机菜单一定盖着，棋盘被 _set_title_screen(true) 藏了，标记又被
	#   Overlays 的遮罩压住 —— 第一版截出来整张图只有菜单卡片，标记根本看不见。
	#   这里显式退到游戏画面。
	var menu: Node = _main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	_main.call("_set_title_screen", false)
	await _wait(0.20)

	# 标记放大一点再拍，96px 一格在 2400 宽的画面里太小，看不清细节。
	# 用棋盘里靠近中央的一格，避免被左右栏压住。
	var cell := Vector2i(5, 5)
	var cell_px: Vector2 = _board.call("cell_center_px", cell)
	var world: Vector2 = _board.to_global(cell_px)
	var sc: float = float(_board.get("view_scale"))

	print("---- 1. 成功态刚弹出 ----")
	_marker.call("show_at", world, sc)
	await _wait(0.20)
	# 把标记在屏幕上的位置与尺寸打出来，Python 侧据此精确裁切 ——
	# 按「找绿色像素」自动裁会命中整块棋盘（棋盘地砖本身就偏绿）。
	var g: Vector2 = _marker.global_position
	print("MARKER_AT=%.1f,%.1f SCALE=%.3f VIEW=%d,%d" % [
		g.x, g.y, float(_marker.get("scale").x),
		root.get_viewport().get_visible_rect().size.x,
		root.get_viewport().get_visible_rect().size.y])
	print("MODE1 visible=%s active=%s failed=%s" % [
		str(_marker.visible), str(_marker.call("is_active")),
		str(_marker.call("is_failed"))])
	await _shot("_shot_marker_pop.png")

	print("---- 2. 成功态稳定（亮带在中段） ----")
	await _wait(0.42)
	# ★ 相位钉死：`await _wait()` 的推进步长与 SHOCK_PERIOD(0.267s) 没有公约数，
	#   同一份代码前后两次截图的相位可能差半圈 —— 一次落在「稳定态」，一次落在
	#   「冲击波压暗到 0.18」，颜色统计能差 20 个百分点。截图是要拿去跟录像比配色的，
	#   所以必须显式落在稳定窗口内：拼装结束(POP_DUR+ASSEMBLE_PERIOD=0.46)往后
	#   跑满 3 个周期再躲开活跃段(live=0.267*0.375≈0.10s)。
	_marker.call("set_process", false)
	_marker.set("_t", 0.46 + 0.267 * 3.0 + 0.15)
	_marker.call("_apply_transform")
	_marker.queue_redraw()
	await RenderingServer.frame_post_draw
	print("MODE2 pinned t=%.3f shock_active=%s dim=%.2f" % [
		float(_marker.get("_t")), str(_marker.call("shock_active")),
		float(_marker.call("shock_body_dim"))])
	print("MODE2 phase=%.3f bands=%s" % [
		float(_marker.call("flow_phase")),
		str(_marker.call("flow_band_centers"))])
	await _shot("_shot_marker_hold.png")

	print("---- 3. 失败态 ----")
	_marker.call("hide_now")
	await _wait(0.05)
	_marker.call("fail_at", world, sc)
	await _wait(0.14)
	print("MODE3 failed=%s" % [str(_marker.call("is_failed"))])
	await _shot("_shot_marker_fail.png")

	print("SHOT_RESULT=PASS")
	quit(0)


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null:
		print("SHOT %s FAILED" % name)
		return
	var path := ProjectSettings.globalize_path("res://") + name
	var err := img.save_png(path)
	print("SHOT=%s %dx%d err=%d" % [name, img.get_width(), img.get_height(), err])
