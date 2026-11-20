extends SceneTree
## 落点标记的**成功态 / 失败态**并排截图（验证「走不过去变红」）。
##
## 之前没有这个脚本，所以「失败态到底红不红」从来没被**画面**验证过：
## `verify_cursor.gd` 的 A 组只查了 `marker_color()` 这个函数返回值，
## 而 `GRAD_ON=true` 之后渐变分支根本不用 `col` —— 函数返回红、屏幕上是绿。
##
## 输出 `user://mr_ok.png` / `user://mr_fail.png`。

var _main: Node = null
var _board: Node = null
var _marker: Node2D = null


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
		print("MR_RESULT=FAIL 节点缺失")
		quit(1)
		return
	(_main.get("_api") as Object).call("set_monster_ai_enabled", false)

	var menu: Node = _main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	_main.call("_set_title_screen", false)
	await _wait(0.20)

	var cell := Vector2i(5, 5)
	var world: Vector2 = _board.to_global(_board.call("cell_center_px", cell))
	var sc: float = float(_board.get("view_scale"))

	# 成功态：钉在成型后一帧（拼装已完、衰减未开始）
	_marker.call("show_at", world, sc)
	_marker.call("set_process", false)
	_marker.set("_t", 0.10)
	_marker.call("_apply_transform")
	_marker.call("queue_redraw")
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("user://mr_ok.png")
	print("MR ok   failed=%s color=%s" % [str(_marker.call("is_failed")),
		str(_marker.call("marker_color"))])

	# 失败态
	_marker.call("hide_now")
	_marker.call("fail_at", world, sc)
	_marker.set("_t", 0.10)
	_marker.call("_apply_transform")
	_marker.call("queue_redraw")
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("user://mr_fail.png")
	print("MR fail failed=%s color=%s" % [str(_marker.call("is_failed")),
		str(_marker.call("marker_color"))])
	print("MR_RESULT=PASS")
	quit()


func _wait(s: float) -> void:
	await create_timer(s).timeout
