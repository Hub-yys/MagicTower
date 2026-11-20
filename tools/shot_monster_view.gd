extends SceneTree

## 第五十九轮：右键点怪物 → 信息显示在左栏「怪物信息」面板。三张截图覆盖整个生命周期。
##
##   必须**窗口模式**跑（不能 --headless，headless 的 viewport 取不到真实画面）：
##     APPDATA=<可写目录> Godot --path . --script res://tools/shot_monster_view.gd
##
## 输出（项目根）：_shot_monster_before.png / _shot_monster_view.png
##                 / _shot_monster_after_move.png，均 2400×1350。
##
## 三张图分别证明：①空态「前方没有怪物」；②右键后标题变「查看怪物」并驻留显示那一只；
## ③按一下方向键后退出查看模式（面板没有被永久锁死）。

const OUT1 := "res://_shot_monster_before.png"
const OUT2 := "res://_shot_monster_view.png"
const OUT3 := "res://_shot_monster_after_move.png"

var main: Node = null
var board: Node = null


func _initialize() -> void:
	_run()


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.5)
	board = main.get_node_or_null("Board")
	var api: Object = main.get("_api")
	api.set_monster_ai_enabled(false)
	await _wait(0.3)

	# 找一只怪（棋盘尺寸：有 get_map_size 就用，没有就退回 11×11）
	var mon_cell := Vector2i(-1, -1)
	var ms := Vector2i(11, 11)
	if api.has_method("get_map_size"):
		ms = api.get_map_size()
	for y in range(ms.y):
		for x in range(ms.x):
			if not api.get_monster_info(x, y).is_empty():
				mon_cell = Vector2i(x, y)
				break
		if mon_cell.x >= 0:
			break
	print("MONSTER_CELL=", mon_cell)

	await _wait(0.4)
	_shoot(OUT1)

	# 右键点它
	_click_right(_cell_screen_center(mon_cell))
	await _wait(0.6)
	_shoot(OUT2)
	print("VIEWING=", main._monster.is_viewing(), " view_cell=", main._monster.view_cell())
	print("DIALOGUE_OPEN=", main._dialogue.is_open())

	# 按一下方向键：查看模式应该扛得住（不被朝向刷新冲掉）
	_main_press_dir()
	await _wait(0.6)
	_shoot(OUT3)
	print("AFTER_MOVE VIEWING=", main._monster.is_viewing())
	print("AFTER_MOVE NAME=", main._monster.get("_name_label").text)

	quit()


func _main_press_dir() -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_UP
	e.physical_keycode = KEY_UP
	e.pressed = true
	root.push_input(e)
	var e2 := InputEventKey.new()
	e2.keycode = KEY_UP
	e2.physical_keycode = KEY_UP
	e2.pressed = false
	root.push_input(e2)


func _cell_screen_center(cell: Vector2i) -> Vector2:
	return board.global_position + board.cell_center_px(cell) * board.view_scale


func _click_right(pos: Vector2) -> void:
	var w: Vector2 = root.get_final_transform() * pos
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.pressed = pressed
		e.position = w
		e.global_position = w
		root.push_input(e)


func _shoot(path: String) -> void:
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT=", path, "  ", img.get_width(), "x", img.get_height())
