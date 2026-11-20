extends SceneTree

## 输入映射自检（开发期用，不参与游戏运行）。
##
## 验证：
##   1. InputSetup 注册了 mt_* 动作，且同时含方向键与 WASD；
##   2. 动作注册幂等（重复调用不重复添加）；
##   3. 模拟真实按键事件能驱动 main.gd 的移动/交互分派。
##
## 用法：Godot --path <项目> --headless --script res://scripts/_dev/_inputtest.gd

const GameApi = preload("res://scripts/core/game_api.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")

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
	print("=== 输入映射自检 ===")

	InputSetup.ensure_actions()

	# ---- 1) 动作存在
	print("[1] 动作注册")
	for a in ["mt_left", "mt_right", "mt_up", "mt_down", "mt_confirm", "mt_cancel"]:
		_ok(InputMap.has_action(a), "动作存在: " + a)

	# ---- 2) 每个移动动作同时含方向键与 WASD
	print("[2] 方向键 + WASD 双绑定")
	var expect := {
		"mt_left": [KEY_LEFT, KEY_A],
		"mt_right": [KEY_RIGHT, KEY_D],
		"mt_up": [KEY_UP, KEY_W],
		"mt_down": [KEY_DOWN, KEY_S],
	}
	for action_name in expect.keys():
		var keys: Array = []
		for ev in InputMap.action_get_events(action_name):
			if ev is InputEventKey:
				keys.append((ev as InputEventKey).physical_keycode)
		var want: Array = expect[action_name]
		var all_there := true
		for k in want:
			if not keys.has(k):
				all_there = false
				print("      ", action_name, " missing key ", k)
		_ok(all_there, "%s 同时绑定方向键与 WASD" % action_name)

	# ---- 3) 确认键含 Enter / Space
	print("[3] 确认键")
	var confirm_keys: Array = []
	for ev in InputMap.action_get_events("mt_confirm"):
		if ev is InputEventKey:
			confirm_keys.append((ev as InputEventKey).physical_keycode)
	_ok(confirm_keys.has(KEY_ENTER), "Enter 在 mt_confirm 中")
	_ok(confirm_keys.has(KEY_SPACE), "Space 在 mt_confirm 中")
	_ok(confirm_keys.has(KEY_KP_ENTER), "小键盘 Enter 在 mt_confirm 中")

	# ---- 4) Esc 在 cancel 中
	var cancel_keys: Array = []
	for ev in InputMap.action_get_events("mt_cancel"):
		if ev is InputEventKey:
			cancel_keys.append((ev as InputEventKey).physical_keycode)
	_ok(cancel_keys.has(KEY_ESCAPE), "Esc 在 mt_cancel 中")

	# ---- 5) 幂等：重复注册不重复添加事件
	print("[4] 幂等性")
	var before: int = InputMap.action_get_events("mt_left").size()
	InputSetup.ensure_actions()
	InputSetup.ensure_actions()
	var after: int = InputMap.action_get_events("mt_left").size()
	_ok(before == after, "重复注册不增加事件（幂等）")

	# ---- 6) 模拟真实按键驱动 main.gd
	print("[5] 模拟按键驱动主控")
	var scene: PackedScene = load("res://scenes/main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)
	await process_frame
	await process_frame

	# 注入契约桩，让游戏处于可运行状态
	var stub = _MinStub.new()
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
	_main._hud.update_stats(_main._last_stats)

	await process_frame

	var pos_before: Vector2i = stub.get_player_pos()
	_send_key(KEY_D)     # WASD 右
	await _frames(30)
	_ok(stub.get_player_pos() != pos_before, "WASD(D) 触发了移动")

	pos_before = stub.get_player_pos()
	_send_key(KEY_LEFT)  # 方向键左
	await _frames(30)
	_ok(stub.get_player_pos() != pos_before, "方向键触发了移动")

	# 交互键
	var interact_before: int = stub._interact_count
	_send_key(KEY_SPACE)
	await _frames(30)
	_ok(stub._interact_count > interact_before, "Space 触发交互")
	# 关掉可能打开的面板
	if _main._dialogue.is_open():
		_main._dialogue.close()
	if _main._shop.is_open():
		_main._shop.close()

	interact_before = stub._interact_count
	_send_key(KEY_ENTER)
	await _frames(30)
	_ok(stub._interact_count > interact_before, "Enter 触发交互")

	print("--------------------------------")
	print("INPUT pass=%d fail=%d" % [_pass, _fail])
	print("INPUT_RESULT=" + ("PASS" if _fail == 0 else "FAIL"))
	quit(0 if _fail == 0 else 1)


func _send_key(keycode: int) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	ev.keycode = keycode
	ev.pressed = true
	Input.parse_input_event(ev)

	var up := InputEventKey.new()
	up.physical_keycode = keycode
	up.keycode = keycode
	up.pressed = false
	Input.parse_input_event(up)


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


class _MinStub extends RefCounted:
	var _pos := Vector2i(5, 5)
	var _interact_count := 0

	func reset() -> void:
		_pos = Vector2i(5, 5)
		_interact_count = 0

	func reset_to_floor(_f: int) -> void: pass
	func get_map_width() -> int: return 11
	func get_map_height() -> int: return 11
	func get_tile_size() -> int: return 48
	func get_max_floor() -> int: return 10
	func get_version() -> String: return "input-stub"
	func get_floor() -> int: return 1
	func get_player_pos() -> Vector2i: return _pos
	func get_player_facing() -> Vector2i: return Vector2i(0, 1)

	func get_stats() -> Dictionary:
		return {"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
			"exp": 0, "level": 1, "exp_next": 20, "key_yellow": 1,
			"key_blue": 0, "key_red": 0, "floor": 1}

	func get_tile_info(x: int, y: int) -> Dictionary:
		if x < 0 or y < 0 or x >= 11 or y >= 11:
			return {"type": 1, "walkable": false, "sprite": "wall",
				"monster_id": -1, "name": "墙"}
		return {"type": 0, "walkable": true, "sprite": "floor",
			"monster_id": -1, "name": ""}

	func get_monster_info(_x: int, _y: int) -> Dictionary: return {}
	func get_shop_info() -> Dictionary: return {"open": false, "items": []}
	func get_log() -> Array: return []
	func is_game_over() -> bool: return false
	func is_victory() -> bool: return false

	func try_move(dx: int, dy: int) -> Dictionary:
		_pos += Vector2i(dx, dy)
		return {"ok": true, "type": "move", "log": ["移动"],
			"stats": get_stats(), "from": _pos - Vector2i(dx, dy), "to": _pos}

	func interact() -> Dictionary:
		_interact_count += 1
		return {"ok": true, "type": "npc", "log": ["对话"],
			"stats": get_stats(), "text": "你好。"}

	func buy_shop_item(_i: int) -> Dictionary:
		return {"ok": false, "type": "shop_fail", "log": ["金币不足"],
			"stats": get_stats(), "index": 0}

	func use_selected_item(_i: int) -> Dictionary:
		return {"ok": false, "type": "none"}

	func save_game(_p: String) -> bool: return true
	func load_game(_p: String) -> bool: return true
	func has_save(_p: String) -> bool: return false
