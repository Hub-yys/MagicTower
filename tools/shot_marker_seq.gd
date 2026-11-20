extends SceneTree
## 落点标记**时间序列**截图。
##
## 之前所有截图都是 `set_process(false)` + 钉死 `_t` 的单帧 ——
## 单帧永远看不出「常驻呼吸」和「亮一下就褪」的区别（用户 m14910 就是这个坑）。
## 这里按真实 1/60 秒步进驱动 `_process`，让标记自己走完生命周期。

## 参考实测的采样点：点亮 0.00 / 0.033 / 0.067 / 0.100 / 0.133 秒（5 帧 @30fps）
## 再加几帧看它是不是真消失了。
const TIMES := [
	0.092, 0.125, 0.158, 0.192, 0.225, 0.258, 0.300, 0.400, 0.600
]
const OUT := "user://seq_%02d.png"

var _main: Node = null
var _board: Node = null
var _marker: Node2D = null
var _n := 0


func _initialize() -> void:
	OS.set_environment("MT_TITLE_MENU", "0")
	var scene: PackedScene = load("res://scenes/main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)
	_run.call_deferred()


func _run() -> void:
	await _wait(1.6)
	_board = _main.get_node_or_null("Board")
	_marker = _main.get_node_or_null("ClickMarker")
	if _board == null or _marker == null:
		print("SEQ_RESULT=FAIL 节点缺失")
		quit(1)
		return
	(_main.get("_api") as Object).call("set_monster_ai_enabled", false)

	# ★ 窗口模式下开机菜单一定盖着（`_title_menu_enabled()` 只在 headless 读环境变量），
	#   棋盘被 `_set_title_screen(true)` 藏了 —— 不关菜单会拍到菜单不是棋盘。
	var menu: Node = _main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	_main.call("_set_title_screen", false)
	await _wait(0.20)

	# ★ 必须用 to_global：`cell_center_px` 是棋盘局部坐标，棋盘整体缩放过。
	var cell := Vector2i(5, 5)
	var world: Vector2 = _board.to_global(_board.call("cell_center_px", cell))
	var sc: float = float(_board.get("view_scale"))

	_marker.call("show_at", world, sc)
	_marker.call("set_process", false)   # 时钟改由本脚本推
	var g: Vector2 = _marker.global_position
	print("SEQ_AT=%.1f,%.1f SCALE=%.3f" % [g.x, g.y, sc])

	var acc := 0.0
	for t in TIMES:
		while acc < t:
			_marker.call("_process", 1.0 / 60.0)
			acc += 1.0 / 60.0
		_marker.call("queue_redraw")
		await RenderingServer.frame_post_draw
		root.get_viewport().get_texture().get_image().save_png(OUT % _n)
		print("SEQ t=%.3f decay=%.3f active=%s" % [t, _marker.call("decay_amount"),
			str(_marker.call("is_active"))])
		_n += 1
	print("SEQ_RESULT=PASS frames=%d" % _n)
	quit()


func _wait(s: float) -> void:
	await create_timer(s).timeout
