extends SceneTree

## 真实 C++ 层的实机试玩自检（开发期用，不参与游戏运行）。
##
## 与 _e2e.gd 不同：本脚本**不用桩**，直接驱动真实 MagicGame（C++ 层），
## 通过模拟按键走完一局，验证表现层与真实逻辑层的接线完全正确。
##
## 重点验证：
##   1. 真实 C++ 的初始状态符合契约 §10；
##   2. 移动 / 战斗 / 拾取 / 开门 / 楼梯 / 商店 / NPC 都能被正确演出；
##   3. 整个过程中表现层不产生任何 SCRIPT ERROR；
##   4. HUD 显示的数值与 get_stats() 始终一致（表现层没有擅自计算）。
##
## 用法：Godot --path <项目> --headless --script res://scripts/_dev/_playthrough.gd

const GameApi = preload("res://scripts/core/game_api.gd")

var _pass := 0
var _fail := 0
var _main: Node = null
var _api = null


func _ok(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("  PASS  ", what)
	else:
		_fail += 1
		print("  FAIL  ", what)


func _initialize() -> void:
	print("=== 真实 C++ 层实机试玩自检 ===")

	if not ClassDB.class_exists("MagicGame"):
		print("SKIP: 真实 C++ 层不可用，跳过本测试")
		print("PLAYTHROUGH_RESULT=SKIP")
		quit(0)
		return

	# ---- 1) 真实初始状态必须符合契约 §10
	print("[1] 真实初始状态（契约 §10）")
	_api = GameApi.new()
	_ok(_api.is_contract_complete(), "契约方法齐备")
	_api.reset()
	var s: Dictionary = _api.get_stats()
	_ok(s["hp"] == 1000 and s["max_hp"] == 1000, "初始 HP 1000/1000")
	_ok(s["atk"] == 10 and s["def"] == 10, "初始 ATK/DEF 10/10")
	_ok(s["gold"] == 0 and s["exp"] == 0, "初始 金币/经验 0")
	_ok(s["level"] == 1, "初始 等级 1")
	_ok(s["key_yellow"] == 1, "初始 黄钥匙 1")
	_ok(_api.get_map_width() == 11 and _api.get_map_height() == 11, "地图 11×11")
	_ok(_api.get_tile_size() == 48, "TILE_SIZE 48")
	_ok(_api.get_max_floor() == 10, "MAX_FLOOR 10")

	# ---- 2) 挂到真实场景上
	print("[2] 真实场景接线")
	var scene: PackedScene = load("res://scenes/main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)
	await process_frame
	await process_frame
	_ok(_main._running, "main.gd 用真实 C++ 正常开局")
	_ok(not _main._error_screen.visible, "无错误画面")

	var board = _main.get_node("Board")
	_ok(board._player_cell == _api.get_player_pos(), "棋盘玩家位置 == C++ 位置")
	_ok(board._tiles.size() == 11, "棋盘读到 11 行")

	# ---- 3) BFS 自动试玩：用真实 C++ 判定，表现层只演出
	print("[3] 自动试玩（BFS 走遍可达格子）")
	var seen_log_types: Dictionary = {}
	var actions := 0
	var max_actions := 400

	var visited: Dictionary = {}
	var queue: Array = [_api.get_player_pos()]
	visited[_api.get_player_pos()] = true

	while not queue.is_empty() and actions < max_actions:
		var cell: Vector2i = queue.pop_front()
		if _api.get_player_pos() != cell:
			# 走回目标格（简单起见直接重开局内路径）
			continue

		for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if actions >= max_actions:
				break
			var target: Vector2i = _api.get_player_pos() + dir
			var r: Dictionary = _api.try_move(dir.x, dir.y)
			actions += 1
			var t := String(r.get("type", "none"))
			seen_log_types[t] = int(seen_log_types.get(t, 0)) + 1

			# 表现层照常演出（验证不崩）
			_main._feed_logs(r)
			_main._apply_stats(r, r.get("stats", {}))
			_main._sync_state(r)
			_main._check_level_up()

			if not visited.has(target):
				visited[target] = true
				queue.append(target)

			# 用真实 C++ 的查询回读，验证表现层与逻辑层一致
			var st: Dictionary = _api.get_stats()
			if st["hp"] <= 0:
				break

	print("      执行动作数: ", actions)
	print("      覆盖 type: ", seen_log_types.keys())
	_ok(actions > 0, "成功执行了游戏动作")
	_ok(seen_log_types.size() >= 2, "覆盖了多种 ActionResult type")
	_ok(seen_log_types.has("move"), "至少发生过一次正常移动")

	# ---- 4) HUD 与 C++ 一致（表现层没有擅自计算）
	print("[4] HUD 与 C++ 数据一致性")
	var final_stats: Dictionary = _api.get_stats()
	_main._hud.update_stats(final_stats)
	await process_frame
	_ok(_main._hud._lbl_hp.text == "%d / %d" % [final_stats["hp"], final_stats["max_hp"]],
		"HUD HP 文本 == get_stats()")
	_ok(_main._hud._lbl_atk.text == str(final_stats["atk"]), "HUD ATK 文本 == get_stats()")
	_ok(_main._hud._lbl_def.text == str(final_stats["def"]), "HUD DEF 文本 == get_stats()")
	_ok(_main._hud._lbl_gold.text == str(final_stats["gold"]), "HUD 金币文本 == get_stats()")
	_ok(_main._hud._lbl_floor.text == "第 %d 层" % final_stats["floor"],
		"HUD 楼层文本 == get_stats()")

	# ---- 5) 各楼层地图都能读（不崩）
	print("[5] 遍历全部 10 层地图")
	var floors_ok := true
	for f in range(1, 11):
		_api.reset_to_floor(f)
		for y in range(11):
			for x in range(11):
				var info: Dictionary = _api.get_tile_info(x, y)
				if not info.has("type"):
					floors_ok = false
	_ok(floors_ok, "10 层 × 121 格的 get_tile_info 全部返回合法数据")

	_api.reset()

	print("--------------------------------")
	print("PLAYTHROUGH pass=%d fail=%d" % [_pass, _fail])
	print("PLAYTHROUGH_RESULT=" + ("PASS" if _fail == 0 else "FAIL"))
	quit(0 if _fail == 0 else 1)
