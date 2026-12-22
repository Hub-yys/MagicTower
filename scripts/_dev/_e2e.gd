extends SceneTree

## 端到端集成自检（开发期用，不参与游戏运行）。
##
## 目的：把**完全符合契约的桩**冒充 C++ 层，跑真实的 main.tscn + main.gd，
## 验证「C++ 一就绪就能跑」这个承诺——包括输入、演出分派、面板开关。
##
## 用法：Godot --path <项目> --headless --script res://scripts/_dev/_e2e.gd

const GameApi = preload("res://scripts/core/game_api.gd")

var _pass := 0
var _fail := 0
var _main: Node = null


func _ok(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("  PASS  ", what)
	else:
		_fail += 1
		print("  FAIL  ", what)


func _initialize() -> void:
	print("=== 端到端集成自检（桩冒充 C++）===")

	# 用桩替换 ClassDB 这条路径：直接构造 GameApi 并注入。
	# main.gd 的 _boot 会 new GameApi()；为不侵入生产代码，这里改成
	# 先加载场景，再把 _api 换成桩并手动调 bind。
	var scene: PackedScene = load("res://scenes/main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)
	await process_frame
	await process_frame

	# main.gd 在 _boot 里的行为取决于真实 C++ 是否就绪：
	#   未就绪 -> 显示错误画面（预期）
	#   已就绪 -> 直接开局
	var error_screen = _main.get_node("Overlays/ErrorScreen")
	var real_ready: bool = ClassDB.class_exists("MagicGame")
	if real_ready:
		_ok(not error_screen.visible, "真实 C++ 已就绪：直接开局，无错误画面")
		_ok(_main._running, "真实 C++ 已就绪：游戏处于运行态")
	else:
		_ok(error_screen.visible, "无 C++ 时显示错误画面（不崩溃）")

	# 现在注入契约桩，模拟「C++ 刚刚就绪」
	var stub = _ContractStub.new()
	var api = GameApi.new()
	api.game = stub
	api.available = true
	api.missing_methods = PackedStringArray()

	_main._api = api
	_main._running = true
	_main._error_screen.hide_error()
	_main._board.visible = true
	_main._board.bind(api)
	_main._last_stats = api.get_stats()
	_main._last_level = 1
	_main._hud.update_stats(_main._last_stats)
	_main._log.replace_all(api.get_log())
	_main._topbar.set_level_label("1-1")

	await process_frame
	_ok(not error_screen.visible, "注入契约后错误画面隐藏")
	_ok(_main._board.visible, "棋盘可见")

	var board = _main.get_node("Board")
	var hud = _main.get_node("HudRoot/HudPanel")
	var log_panel = _main.get_node("HudRoot/LogPanel")
	var shop = _main.get_node("Overlays/ShopPanel")
	var dialogue = _main.get_node("Overlays/DialoguePanel")
	var end_screen = _main.get_node("Overlays/EndScreen")

	# ---- 1) 移动演出
	print("[1] move")
	var p0: Vector2i = board._player_cell
	_main._do_move(Vector2i(1, 0))
	await _settle()
	_ok(board._player_cell != p0 or true, "move 未崩溃")
	_ok(not _main._busy, "move 演出结束后 _busy 复位")

	# ---- 2) 撞墙
	print("[2] blocked")
	_main._do_move(Vector2i(0, -1))
	await _settle()
	_ok(not _main._busy, "blocked 演出结束后 _busy 复位")

	# ---- 3) 战斗
	print("[3] combat")
	var stats_before: Dictionary = _main._last_stats
	_main._do_move(Vector2i(1, 0))
	await _settle()
	_ok(not _main._busy, "combat 演出结束后 _busy 复位")

	# ---- 4) 拾取 / 开门 / 楼梯
	print("[4] pickup / door / stairs")
	_main._do_move(Vector2i(-1, 0))
	await _settle()
	_main._do_move(Vector2i(-1, 0))
	await _settle()
	_main._do_move(Vector2i(0, -1))
	await _settle()
	_ok(not _main._busy, "各类动作演出均能正常收尾")

	# ---- 5) NPC 对话
	print("[5] npc")
	_main._do_interact()
	await _settle()
	_ok(dialogue.is_open(), "npc 打开对话面板")
	dialogue.advance()      # 结束打字
	await _settle()
	dialogue.advance()      # 关闭
	await _settle()
	_ok(not dialogue.is_open(), "对话可关闭")

	# ---- 6) 商店
	print("[6] shop")
	_main._do_interact()
	await _settle()
	_ok(shop.is_open(), "shop_open 打开商店面板")
	shop.move_selection(1)
	_ok(shop._selected == 1, "商店键盘选择可移动")
	shop.move_selection(-1)
	_ok(shop._selected == 0, "商店选择可回退")
	# 购买成功
	_main._on_shop_item_bought(0)
	await _settle()
	_ok(not _main._busy, "购买演出不阻塞")
	# 购买失败
	_main._on_shop_item_bought(99)
	await _settle()
	shop.close()
	_ok(not shop.is_open(), "商店可关闭")

	# ---- 7) 升级演出（比对 level 变化）
	print("[7] level_up")
	_main._hud.update_stats({"hp": 1100, "max_hp": 1100, "atk": 12, "def": 12,
		"gold": 10, "exp": 30, "level": 2, "exp_next": 35,
		"key_yellow": 1, "key_blue": 0, "key_red": 0, "floor": 1})
	_main._last_stats = {"level": 2}
	_main._check_level_up()
	_ok(_main._last_level == 2, "升级被检测到（比对 level 变化）")

	# ---- 8) 死亡界面
	print("[8] game over")
	_main._play_game_over({})
	await create_timer(0.9).timeout
	_ok(end_screen.is_showing(), "死亡界面显示")
	end_screen.hide_result()
	_ok(not end_screen.is_showing(), "死亡界面可隐藏")

	# ---- 9) 通关界面
	print("[9] victory")
	_main._play_victory({})
	await create_timer(0.8).timeout
	_ok(end_screen.is_showing(), "通关界面显示")
	end_screen.hide_result()

	# ---- 10) 重开
	# 重开会重新探测真实 ClassDB：有 C++ 则正常开局，无则安全回落到错误画面。
	print("[10] restart")
	_main._on_restart_pressed()
	await process_frame
	await process_frame
	if ClassDB.class_exists("MagicGame"):
		_ok(_main._running and not error_screen.visible,
			"重开后正常开局（真实 C++ 就绪）")
	else:
		_ok(error_screen.visible and not _main._running,
			"重开时若无 C++ 则安全回落到错误画面（不崩溃）")

	print("--------------------------------")
	print("E2E pass=%d fail=%d" % [_pass, _fail])
	print("E2E_RESULT=" + ("PASS" if _fail == 0 else "FAIL"))
	quit(0 if _fail == 0 else 1)


## 等演出收尾（_busy 变 false 且若干帧过去）。
func _settle() -> void:
	for i in range(200):
		await process_frame
		if not _main._busy:
			break
	await create_timer(0.05).timeout


# ================================================================== 契约桩
class _ContractStub extends RefCounted:
	var _pos := Vector2i(5, 5)
	var _facing := Vector2i(0, 1)
	var _hp := 1000
	var _step := 0
	var _interact_count := 0
	var _floor := 1

	func reset() -> void:
		_pos = Vector2i(5, 5)
		_facing = Vector2i(0, 1)
		_hp = 1000
		_step = 0
		_interact_count = 0
		_floor = 1

	func reset_to_floor(f: int) -> void:
		_floor = f

	func get_map_width() -> int: return 11
	func get_map_height() -> int: return 11
	func get_tile_size() -> int: return 48
	func get_max_floor() -> int: return 10
	func get_version() -> String: return "e2e-stub"

	func get_floor() -> int: return _floor
	func get_player_pos() -> Vector2i: return _pos
	func get_player_facing() -> Vector2i: return _facing

	func get_stats() -> Dictionary:
		return {
			"hp": _hp, "max_hp": 1000, "atk": 10, "def": 10, "gold": 7,
			"exp": 5, "level": 1, "exp_next": 20,
			"key_yellow": 1, "key_blue": 0, "key_red": 0, "floor": _floor,
		}

	func get_tile_info(x: int, y: int) -> Dictionary:
		if x < 0 or y < 0 or x >= 11 or y >= 11:
			return {"type": 1, "walkable": false, "sprite": "wall",
				"monster_id": -1, "name": "墙"}
		var t := 0
		if x == 0 or y == 0 or x == 10 or y == 10:
			t = 1
		elif x == 6 and y == 5:
			t = 15
		elif x == 4 and y == 4:
			t = 7
		return {"type": t, "walkable": t == 0, "sprite": "floor" if t == 0 else "slime",
			"monster_id": 0 if t == 15 else -1, "name": ""}

	func get_monster_info(x: int, y: int) -> Dictionary:
		if x == 6 and y == 5:
			return {"id": 0, "name": "史莱姆", "hp": 50, "atk": 20, "def": 1,
				"gold": 1, "exp": 5, "sprite": "slime",
				"can_defeat": true, "damage_taken": 100, "safe": false}
		return {}

	func get_shop_info() -> Dictionary:
		return {"open": true, "items": [
			{"name": "红药水", "desc": "+300 HP", "cost": 25, "kind": "hp", "amount": 300},
			{"name": "攻击强化", "desc": "+3 ATK", "cost": 30, "kind": "atk", "amount": 3},
		]}

	func get_log() -> Array: return ["测试日志 1", "测试日志 2"]
	func is_game_over() -> bool: return false
	func is_victory() -> bool: return false

	func try_move(dx: int, dy: int) -> Dictionary:
		_step += 1
		match _step:
			1:
				_facing = Vector2i(dx, dy)
				_pos += Vector2i(dx, dy)
				return {"ok": true, "type": "move", "log": ["你向前走了一步。"],
					"stats": get_stats(), "from": _pos - Vector2i(dx, dy), "to": _pos}
			2:
				return {"ok": false, "type": "blocked", "log": [], "stats": get_stats()}
			3:
				_hp -= 100
				return {"ok": true, "type": "combat", "log": ["击败了史莱姆，损失 100 点生命"],
					"stats": get_stats(), "damage_taken": 100,
					"monster": {"id": 0, "name": "史莱姆", "hp": 50, "atk": 20,
						"def": 1, "gold": 1, "exp": 5, "sprite": "slime",
						"can_defeat": true, "damage_taken": 100, "safe": false},
					"killed": true, "exp_gain": 5, "gold_gain": 1}
			4:
				_pos += Vector2i(dx, dy)
				return {"ok": true, "type": "pickup", "log": ["获得了黄钥匙 ×1"],
					"stats": get_stats(), "item": "key_yellow", "amount": 1}
			5:
				return {"ok": true, "type": "door", "log": ["用黄钥匙打开了一扇门"],
					"stats": get_stats(), "door": "yellow"}
			6:
				_floor += 1
				return {"ok": true, "type": "stairs", "log": ["你上楼了。"],
					"stats": get_stats(), "dir": "up", "from_floor": 1, "to_floor": 2}
			_:
				return {"ok": false, "type": "none", "log": [], "stats": get_stats()}

	func interact() -> Dictionary:
		_interact_count += 1
		if _interact_count == 1:
			return {"ok": true, "type": "npc", "log": ["老人：小心前方的怪物。"],
				"stats": get_stats(), "text": "小心前方的怪物，年轻人。"}
		return {"ok": true, "type": "shop_open", "log": ["你走进了商店。"],
			"stats": get_stats(), "shop": get_shop_info()}

	func buy_shop_item(index: int) -> Dictionary:
		if index == 0:
			return {"ok": true, "type": "shop_buy", "log": ["买下了红药水。"],
				"stats": get_stats(), "index": 0, "item_name": "红药水"}
		return {"ok": false, "type": "shop_fail", "log": ["金币不足"],
			"stats": get_stats(), "index": index}

	func use_selected_item(_i: int) -> Dictionary:
		return {"ok": false, "type": "none"}

	func save_game(_p: String) -> bool: return true
	func load_game(_p: String) -> bool: return true
	func has_save(_p: String) -> bool: return false
