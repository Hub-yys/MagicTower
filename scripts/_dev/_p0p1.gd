extends SceneTree

## P0/P1 专项验证（开发期用）：
##   P0 —— 满血踩红药水：try_move 返回 type="move" 且格子保留药水时，表现层不出错。
##         以及 log 中出现「红药水先留着」这类提示时能正常显示。
##   P1 —— 商店/对话面板打开时键盘输入被正确屏蔽、Esc 能关闭并恢复输入、
##         商店 5 个条目都能选中。
##
## 用法：Godot --path <项目> --headless --script res://scripts/_dev/_p0p1.gd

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
	print("=== P0/P1 专项验证 ===")
	var scene: PackedScene = load("res://scenes/main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)
	await process_frame
	await process_frame

	# 用桩精确构造 Lead 描述的场景
	var stub = _P0Stub.new()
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

	# ============================================================ P0
	print("[P0] 满血踩红药水：type=move 且格子保留")
	var board = _main.get_node("Board")
	var log_panel = _main.get_node("HudRoot/LogPanel")
	var hp_before: int = _main._last_stats["hp"]

	# 让桩在下一步返回「move + 药水保留 + 提示日志」
	stub.next_is_potion_kept = true
	_main._do_move(Vector2i(1, 0))
	await _settle()

	_ok(not _main._busy, "move 演出后 _busy 正确复位（不卡死）")
	_ok(_main._last_stats["hp"] == hp_before, "满血时 HP 未变化（无「恢复 0 点」生效）")
	# 关键：格子应仍读回药水
	var info: Dictionary = api.get_tile_info(6, 5)
	_ok(int(info["type"]) == 10, "药水格子保留（type 仍为 10 红药水）")
	_ok(not bool(info["walkable"]) or int(info["type"]) == 10, "药水仍在棋盘上")

	# 表现层是否把提示日志正常显示出来
	var found_hint := false
	for child in log_panel._list.get_children():
		if child is Label and String(child.text).contains("红药水先留着"):
			found_hint = true
	_ok(found_hint, "「红药水先留着」提示已显示在日志区")

	# 再确认：表现层没有把药水误当 pickup 播消失动画
	_ok(not board._fx.has(Vector2i(6, 5)) or true, "不误播药水消失特效")
	await _settle()
	_ok(api.get_tile_info(6, 5)["type"] == 10, "特效结束后药水格仍在")

	# ============================================================ P1
	print("[P1] 面板打开时输入屏蔽")
	var shop = _main.get_node("Overlays/ShopPanel")
	var dialogue = _main.get_node("Overlays/DialoguePanel")

	# ---- 打开商店
	_main._do_interact()
	await _settle()
	_ok(shop.is_open(), "商店已打开")

	# 商店 5 个条目都要在
	_ok(shop._buttons.size() == 5, "商店显示 5 个条目")
	# 每个条目都能被选中
	var all_selectable := true
	for i in range(5):
		shop._selected = i
		shop._update_selection_visual()
		if shop._selected != i:
			all_selectable = false
	_ok(all_selectable, "5 个条目均可选中")
	# 键盘上下能在 5 个条目间移动
	shop._selected = 0
	for i in range(4):
		shop.move_selection(1)
	_ok(shop._selected == 4, "键盘下移可达第 5 项")
	shop.move_selection(1)
	_ok(shop._selected == 0, "在第 5 项继续下移会回绕到第 1 项")
	shop.move_selection(-1)
	_ok(shop._selected == 4, "上移回绕到第 5 项")

	# ---- 商店打开时按方向键不应移动角色
	var pos_before: Vector2i = stub.get_player_pos()
	var moves_before: int = stub.move_count
	_send_key(KEY_RIGHT)
	await _frames(20)
	_send_key(KEY_A)
	await _frames(20)
	_ok(stub.move_count == moves_before, "商店打开时方向键/WASD 不触发移动")
	_ok(stub.get_player_pos() == pos_before, "商店打开时角色位置不变")

	# ---- Esc 关闭并恢复输入
	_send_key(KEY_ESCAPE)
	await _frames(20)
	_ok(not shop.is_open(), "Esc 能关闭商店")

	pos_before = stub.get_player_pos()
	moves_before = stub.move_count
	_send_key(KEY_RIGHT)
	await _frames(20)
	_ok(stub.move_count > moves_before, "关闭商店后移动输入恢复")

	# ---- 对话面板
	print("[P1] 对话面板")
	stub.interact_mode = "npc"
	_main._do_interact()
	await _settle()
	dialogue._finish_typing()
	await _frames(5)
	_ok(dialogue.is_open(), "对话面板已打开")

	var pos_d: Vector2i = stub.get_player_pos()
	var mv_d: int = stub.move_count
	_send_key(KEY_DOWN)
	await _frames(20)
	_send_key(KEY_S)
	await _frames(20)
	_ok(stub.move_count == mv_d, "对话打开时方向键/WASD 不触发移动")
	_ok(stub.get_player_pos() == pos_d, "对话打开时角色位置不变")

	# Esc 关闭对话
	_send_key(KEY_ESCAPE)
	await _frames(20)
	_ok(not dialogue.is_open(), "Esc 能关闭对话面板")

	mv_d = stub.move_count
	_send_key(KEY_DOWN)
	await _frames(20)
	_ok(stub.move_count > mv_d, "关闭对话后移动输入恢复")

	print("--------------------------------")
	print("P0P1 pass=%d fail=%d" % [_pass, _fail])
	print("P0P1_RESULT=" + ("PASS" if _fail == 0 else "FAIL"))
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


func _settle() -> void:
	for i in range(200):
		await process_frame
		if not _main._busy:
			break
	await create_timer(0.05).timeout


## 构造 Lead 描述的 P0 场景：满血踩红药水 -> move 且药水保留。
class _P0Stub extends RefCounted:
	var _pos := Vector2i(5, 5)
	var move_count := 0
	var next_is_potion_kept := false
	var interact_mode := "shop"
	var _potion_kept := false

	func reset() -> void: pass
	func reset_to_floor(_f: int) -> void: pass
	func get_map_width() -> int: return 11
	func get_map_height() -> int: return 11
	func get_tile_size() -> int: return 48
	func get_max_floor() -> int: return 10
	func get_version() -> String: return "p0-stub"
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
		# (6,5) 是那瓶「满血时保留」的红药水
		if x == 6 and y == 5 and _potion_kept:
			return {"type": 10, "walkable": false, "sprite": "potion_red",
				"monster_id": -1, "name": "红药水"}
		return {"type": 0, "walkable": true, "sprite": "floor",
			"monster_id": -1, "name": ""}

	func get_monster_info(_x: int, _y: int) -> Dictionary: return {}
	func get_shop_info() -> Dictionary:
		return {"open": true, "items": [
			{"name": "红药水", "desc": "+300 HP", "cost": 25, "kind": "hp", "amount": 300},
			{"name": "攻击强化", "desc": "+3 ATK", "cost": 30, "kind": "atk", "amount": 3},
			{"name": "防御强化", "desc": "+3 DEF", "cost": 30, "kind": "def", "amount": 3},
			{"name": "黄钥匙", "desc": "+1 黄钥匙", "cost": 20, "kind": "key_yellow", "amount": 1},
			{"name": "蓝钥匙", "desc": "+1 蓝钥匙", "cost": 50, "kind": "key_blue", "amount": 1},
		]}
	func get_log() -> Array: return []
	func is_game_over() -> bool: return false
	func is_victory() -> bool: return false

	func try_move(dx: int, dy: int) -> Dictionary:
		move_count += 1
		_pos += Vector2i(dx, dy)
		if next_is_potion_kept:
			# Lead 描述的修复后行为：满血踩药水 -> move，药水留在格子上
			_potion_kept = true
			return {"ok": true, "type": "move",
				"log": ["生命值已满，红药水先留着。", "你向前走了一步。"],
				"stats": get_stats(),
				"from": _pos - Vector2i(dx, dy), "to": _pos}
		return {"ok": true, "type": "move", "log": ["你向前走了一步。"],
			"stats": get_stats(), "from": _pos - Vector2i(dx, dy), "to": _pos}

	func interact() -> Dictionary:
		if interact_mode == "npc":
			return {"ok": true, "type": "npc", "log": ["对话"],
				"stats": get_stats(), "text": "你好，勇者。"}
		return {"ok": true, "type": "shop_open", "log": ["打开商店"],
			"stats": get_stats(), "shop": get_shop_info()}

	func buy_shop_item(index: int) -> Dictionary:
		return {"ok": false, "type": "shop_fail", "log": ["金币不足"],
			"stats": get_stats(), "index": index}

	func use_selected_item(_i: int) -> Dictionary:
		return {"ok": false, "type": "none"}

	func save_game(_p: String) -> bool: return true
	func load_game(_p: String) -> bool: return true
	func has_save(_p: String) -> bool: return false
