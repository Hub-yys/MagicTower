extends SceneTree

## 回归：左键查看的怪物移动后，查看面板要跟随同一只怪并刷新信息。
##
## 第 6 层第 1 个怪物回合是真实发生的「换房」：
##   (8,4) 的骨鳍鱼走到 (9,4)，同时 (8,5) 的另一只骨鳍鱼走进 (8,4)。
## 只看格子会出两种错：格子空了就误清掉/格子被别的怪占了就显示错快照。
## 生产代码用怪物回合的 move 事件（from → to）跟随同一只目标；格子上的类型 id
## 作为防线。玩家本次站在 (1,9)、前方为空，因此目标是「面板继续显示查看怪物，
## 查看格从 (8,4) 迁到 (9,4)」，而不是消失或锁死旧格。
##
## 跑法：APPDATA=<可写目录> Godot --headless --path . --script res://tools/verify_monster_view.gd

var main: Node = null
var api: Object = null
var fails := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	print(("  PASS  " if cond else "  FAIL  ") + msg)
	if not cond:
		fails += 1


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	# 隔离自动计时：本探针只手动推进一个怪物回合。
	main.set_process(false)
	api = main._api
	api.set_monster_ai_enabled(false)
	api.reset_to_floor(6)
	main.get_node("Board").refresh_all()
	main._sync_state()
	await _wait(0.2)

	var viewed_cell := Vector2i(8, 4)
	var mover_cell := Vector2i(8, 5)
	var destination := Vector2i(9, 4)
	var target: Dictionary = api.get_monster_info(viewed_cell.x, viewed_cell.y)
	var other: Dictionary = api.get_monster_info(mover_cell.x, mover_cell.y)
	var front: Vector2i = main._pc() + main._facing_of_api()
	_ok(not target.is_empty(), "夹具：第 6 层被查看格 (8,4) 有怪物")
	_ok(not other.is_empty(), "夹具：同回合另一只怪来自 (8,5)")
	_ok(api.get_monster_info(front.x, front.y).is_empty(), "夹具：玩家前方为空（旧信息应消失）")

	# 走真实入口：左键点怪物 → main._do_mouse_inspect。
	main._do_mouse_inspect(main._board_center(viewed_cell))
	var mp: Control = main._monster
	_ok(mp.is_viewing() and mp.view_cell() == viewed_cell, "左键打开查看模式并锁定 (8,4)")
	_ok(mp._title.text == "查看怪物" and mp._detail_root.visible and not mp._empty_label.visible,
		"查看模式显示目标怪物的详情")

	# 推进真实怪物回合：C++ 走位 → 生产事件失效 → 状态同步刷新面板。
	api.set_monster_ai_enabled(true)
	await main._play_monster_turn()
	await _wait(0.15)

	var old_cell_now: Dictionary = api.get_monster_info(viewed_cell.x, viewed_cell.y)
	_ok(not old_cell_now.is_empty(), "复现条件：目标走后另一只骨鳍鱼占住了旧格 (8,4)")
	_ok(not api.get_monster_info(destination.x, destination.y).is_empty(),
		"目标怪物确实移动到了 (9,4)")
	_ok(mp.is_viewing(), "目标移动后仍保持查看模式，信息不消失")
	_ok(mp.view_cell() == destination, "查看锁定跟随目标从 (8,4) 迁到 (9,4)，没有跟错补位怪")
	_ok(mp.view_matches(api.get_monster_info(destination.x, destination.y)),
		"新格上的怪物仍是查看目标（类型一致）")
	_ok(mp._detail_root.visible and mp._empty_label.visible == false,
		"怪物详情持续显示，没有跳回「前方没有怪物」")
	_ok(mp._title.text == "查看怪物", "面板仍标明正在查看怪物")

	# 类型防线：即使没有 move 事件，同格换成别的怪也不能继续显示错目标。
	var fake_view := {"id": 9999, "hp": 1}
	mp.show_monster_view(fake_view, viewed_cell)
	main._refresh_monster_panel()
	_ok(not mp.is_viewing(), "同格怪物类型与查看目标不符时，刷新会退出查看")

	print("MONSTERVIEW_ASSERTIONS=%d" % checks)
	print("MONSTERVIEW_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
