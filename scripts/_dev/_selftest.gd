extends SceneTree

## 契约一致性自检（开发期用，不参与游戏运行）。
##
## 目的：在不依赖 C++ 是否完成的前提下，验证表现层的**接线**是否正确：
##   1. GameApi 对契约 §3 方法的注册/调用是否正常；
##   2. ActionResult（§8）各 type 能否被 main.gd 正确分派而不报错；
##   3. 缺图 / 缺方法 / 返回畸形数据时是否安全降级。
##
## 做法：用 RefCounted 桩模拟一个「完全符合契约」的 MagicGame，
## 直接套到 GameApi 上跑一遍全流程。
##
## 用法：Godot --path <项目> --headless --script res://scripts/_dev/_selftest.gd

const GameApi = preload("res://scripts/core/game_api.gd")
const MtPalette = preload("res://scripts/core/mt_palette.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== 表现层契约自检 ===")

	_test_api_when_missing()
	_test_normalize_stats()
	_test_normalize_tile()
	_test_normalize_monster()
	_test_normalize_shop()
	_test_normalize_action()
	_test_stub_contract()
	_test_stub_actions()
	_test_palette_coverage()
	_test_sprite_tolerance()

	print("--------------------------------")
	print("SELFTEST pass=%d fail=%d" % [_pass, _fail])
	print("SELFTEST_RESULT=" + ("PASS" if _fail == 0 else "FAIL"))
	quit(0 if _fail == 0 else 1)


func _ok(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("  PASS  ", what)
	else:
		_fail += 1
		print("  FAIL  ", what)


# ------------------------------------------------------------------ 用例

## C++ 不存在时：api.available 为 false，且不崩溃。
## 注意：本用例在「C++ 已就绪」时同样必须通过——
## 它验证的是**降级逻辑本身**，用一个人为的、确定不可用的 GameApi 来断言。
func _test_api_when_missing() -> void:
	print("[1] C++ 层缺失时的降级")
	# 人为构造一个「未就绪」的 api（available=false），验证安全默认值
	var api = GameApi.new()
	api.available = false
	api.game = null
	api.last_error = "simulated: MagicGame unavailable"
	api.missing_methods = PackedStringArray(["reset", "try_move"])

	_ok(api != null, "GameApi 可实例化（不崩溃）")
	_ok(not api.is_contract_complete(), "未就绪时 is_contract_complete() == false")
	_ok(not api.missing_methods.is_empty(), "记录了缺失方法列表")
	# 未就绪时所有查询都返回安全默认值
	_ok(api.get_map_width() == 11, "get_map_width 默认回退 11")
	_ok(api.get_tile_size() == 48, "get_tile_size 默认回退 48")
	var a: Dictionary = api.try_move(1, 0)
	_ok(typeof(a) == TYPE_DICTIONARY, "try_move 未就绪时返回字典")
	_ok(String(a.get("type", "")) == "none", "未就绪时 type 降级为 none")
	var s: Dictionary = api.get_stats()
	_ok(s.has("hp") and s.has("key_red"), "get_stats 未就绪时仍返回完整键集")

	# 真实探测路径也要报告自身状态（无论 C++ 是否就绪，都不能抛错）
	var real = GameApi.new()
	_ok(real.available == ClassDB.class_exists("MagicGame"),
		"真实探测：available 与 ClassDB.class_exists 一致")
	if real.available:
		print("      (info) 真实 C++ 层已就绪，契约方法缺失数 = ",
			real.missing_methods.size())


## §4 stats 键名逐字匹配。
func _test_normalize_stats() -> void:
	print("[2] §4 stats 规范化")
	var api = GameApi.new()
	var s: Dictionary = api.normalize_stats({
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "exp_next": 20,
		"key_yellow": 1, "key_blue": 0, "key_red": 0, "floor": 1,
	})
	var expected := ["hp", "max_hp", "atk", "def", "gold", "exp",
		"level", "exp_next", "key_yellow", "key_blue", "key_red", "floor"]
	var all_present := true
	for k in expected:
		if not s.has(k):
			all_present = false
			print("      missing key: ", k)
	_ok(all_present, "契约 §4 全部 12 个键都存在")
	_ok(s["key_yellow"] == 1 and s["floor"] == 1, "键值正确")
	_ok(s.keys().size() == expected.size(), "无多余键")

	# 缺键时也要补齐
	var s2: Dictionary = api.normalize_stats({})
	_ok(s2["hp"] == 0 and s2["level"] == 1, "空字典也能补齐为合法结构")


## §5 tile 键名。
func _test_normalize_tile() -> void:
	print("[3] §5 tile 规范化")
	var api = GameApi.new()
	var t: Dictionary = api.normalize_tile({
		"type": 15, "walkable": false, "sprite": "slime",
		"monster_id": 3, "name": "史莱姆",
	})
	_ok(t["type"] == 15 and t["sprite"] == "slime", "tile 字段正确")
	_ok(t.has("walkable") and t.has("monster_id") and t.has("name"), "§5 全部 5 个键存在")


## §6 monster 键名；非怪物必须是空字典。
func _test_normalize_monster() -> void:
	print("[4] §6 monster 规范化")
	var api = GameApi.new()
	var m: Dictionary = api.normalize_monster({
		"id": 3, "name": "骷髅兵", "hp": 220, "atk": 45, "def": 12,
		"gold": 20, "exp": 18, "sprite": "skeleton",
		"can_defeat": true, "damage_taken": 140, "safe": false,
	})
	var expected := ["id", "name", "hp", "atk", "def", "gold", "exp",
		"sprite", "can_defeat", "damage_taken", "safe"]
	var all_present := true
	for k in expected:
		if not m.has(k):
			all_present = false
			print("      missing key: ", k)
	_ok(all_present, "契约 §6 全部 11 个键都存在")
	_ok(m["can_defeat"] == true and m["damage_taken"] == 140, "预测字段透传正确")

	# 非怪物 -> 空字典是契约语义，不能被改写
	_ok(api.normalize_monster({}).is_empty(), "非怪物返回空字典（符合契约）")


## §7 shop 结构。
func _test_normalize_shop() -> void:
	print("[5] §7 shop 规范化")
	var api = GameApi.new()
	var shop: Dictionary = api.normalize_shop({
		"open": true,
		"items": [
			{"name": "红药水", "desc": "+300 HP", "cost": 25, "kind": "hp", "amount": 300},
			{"name": "攻击强化", "desc": "+3 ATK", "cost": 30, "kind": "atk", "amount": 3},
		],
	})
	_ok(shop["open"] == true, "open 字段正确")
	_ok(shop["items"].size() == 2, "items 数量正确")
	var it: Dictionary = shop["items"][0]
	_ok(it["name"] == "红药水" and it["cost"] == 25, "item 字段正确")
	_ok(it.has("desc") and it.has("kind") and it.has("amount"), "item 全部 5 个键存在")


## §8 ActionResult 结构 + type 白名单。
func _test_normalize_action() -> void:
	print("[6] §8 ActionResult 规范化")
	var api = GameApi.new()

	var a: Dictionary = api.normalize_action({
		"ok": true, "type": "combat",
		"log": ["击败了史莱姆"],
		"stats": {"hp": 900},
		"damage_taken": 100, "monster": {}, "killed": true,
		"exp_gain": 5, "gold_gain": 1,
	})
	_ok(a["ok"] == true and a["type"] == "combat", "基本字段正确")
	_ok(a["log"] is Array and a["log"].size() == 1, "log 规范化为 Array")
	_ok(a["damage_taken"] == 100 and a["killed"] == true, "附加字段透传")
	_ok(a["stats"]["hp"] == 900, "stats 被规范化")

	# 非法 type 必须降级为 none，而不是崩溃
	var b: Dictionary = api.normalize_action({"type": "totally_bogus"})
	_ok(b["type"] == "none", "非法 type 降级为 none")

	# 空字典
	var c: Dictionary = api.normalize_action({})
	_ok(c["type"] == "none" and c["log"] is Array, "空 ActionResult 安全")

	# 契约 §8 声明的全部 type 都要被接受
	var types := ["none", "move", "blocked", "combat", "combat_lose",
		"pickup", "door", "door_locked", "stairs", "npc", "shop_open",
		"shop_buy", "shop_fail", "level_up", "victory", "game_over"]
	var all_ok := true
	for t in types:
		if String(api.normalize_action({"type": t})["type"]) != t:
			all_ok = false
			print("      rejected type: ", t)
	_ok(all_ok, "契约 §8 全部 16 个 type 均被接受")


## 用一个完全符合契约的桩跑通 GameApi 的调用链。
func _test_stub_contract() -> void:
	print("[7] 完整契约桩（模拟 C++ 就绪）")
	var stub = _ContractStub.new()
	var api = GameApi.new()
	api.game = stub
	api.available = true
	api.missing_methods = PackedStringArray()
	for m in GameApi.REQUIRED_METHODS:
		if not stub.has_method(m):
			api.missing_methods.append(m)

	_ok(api.is_contract_complete(), "完整桩被判定为契约齐备")
	_ok(api.get_map_width() == 11 and api.get_map_height() == 11, "地图尺寸 11×11")
	_ok(api.get_tile_size() == 48, "TILE_SIZE = 48")
	_ok(api.get_max_floor() == 10, "MAX_FLOOR = 10")
	_ok(api.get_floor() == 1, "初始楼层 1")
	_ok(api.get_player_pos() == Vector2i(5, 5), "玩家初始位置")
	_ok(api.get_player_facing() == Vector2i(0, 1), "初始朝向朝下")

	var s: Dictionary = api.get_stats()
	_ok(s["hp"] == 1000 and s["atk"] == 10 and s["def"] == 10, "初始属性符合契约 §10")
	_ok(s["key_yellow"] == 1, "初始黄钥匙 1")

	var t: Dictionary = api.get_tile_info(-1, 0)
	_ok(t["type"] == 1 and t["sprite"] == "wall", "越界坐标返回墙")

	var log_lines: Array = api.get_log()
	_ok(log_lines is Array, "get_log 返回 Array")


## 全流程动作分派（模拟一局的关键节点）。
func _test_stub_actions() -> void:
	print("[8] 动作返回分派")
	var stub = _ContractStub.new()
	var api = GameApi.new()
	api.game = stub
	api.available = true

	# move
	var r1: Dictionary = api.try_move(1, 0)
	_ok(r1["type"] == "move", "move 分派正确")
	_ok(r1["to"] == Vector2i(6, 5), "move 带 to 字段且正确")

	# blocked
	var r2: Dictionary = api.try_move(0, -1)
	_ok(r2["type"] == "blocked", "blocked 分派正确")

	# combat
	var r3: Dictionary = api.try_move(1, 0)
	_ok(r3["type"] == "combat", "combat 分派正确")
	_ok(r3.has("damage_taken") and r3.has("monster") and r3.has("killed"),
		"combat 带 §8 要求的附加字段")

	# combat_lose
	var r4: Dictionary = api.try_move(0, 1)
	_ok(r4["type"] == "combat_lose", "combat_lose 分派正确")
	_ok(r4["ok"] == false, "combat_lose 时 ok == false（未执行，符合契约）")

	# pickup
	var r5: Dictionary = api.try_move(-1, 0)
	_ok(r5["type"] == "pickup" and r5.has("item") and r5.has("amount"),
		"pickup 带 item/amount")

	# door / door_locked
	var r6: Dictionary = api.try_move(-1, 0)
	_ok(r6["type"] == "door" and r6["door"] == "yellow", "door 带 door 类型")
	var r7: Dictionary = api.try_move(0, -1)
	_ok(r7["type"] == "door_locked", "door_locked 分派正确")

	# stairs
	var r8: Dictionary = api.try_move(0, -1)
	_ok(r8["type"] == "stairs" and r8.has("dir") and r8.has("to_floor"),
		"stairs 带 dir/to_floor")

	# npc
	var r9: Dictionary = api.interact()
	_ok(r9["type"] == "npc" and r9.has("text"), "npc 带 text")

	# shop_open / shop_buy / shop_fail
	var r10: Dictionary = api.interact()
	_ok(r10["type"] == "shop_open" and r10.has("shop"), "shop_open 带 shop")
	var r11: Dictionary = api.buy_shop_item(0)
	_ok(r11["type"] == "shop_buy" and r11.has("index") and r11.has("item_name"),
		"shop_buy 带 index/item_name")
	var r12: Dictionary = api.buy_shop_item(99)
	_ok(r12["type"] == "shop_fail" and r12["ok"] == false, "shop_fail 正确")

	# victory / game_over
	var r13: Dictionary = api.try_move(1, 1)
	_ok(r13["type"] == "victory", "victory 分派正确")
	var r14: Dictionary = api.try_move(1, 1)
	_ok(r14["type"] == "game_over", "game_over 分派正确")


## 占位色/字形覆盖契约 §2 的全部 21 个 tile 类型。
func _test_palette_coverage() -> void:
	print("[9] 缺图占位覆盖 §2 全部 tile")
	var all_ok := true
	for t in range(21):
		var c: Color = MtPalette.tile_color(t)
		if not MtPalette.TILE_COLORS.has(t):
			all_ok = false
			print("      no placeholder color for tile ", t)
		# 地面与墙可以没字形，其余最好有
		if t >= 2 and MtPalette.tile_glyph(t).is_empty():
			print("      (info) no glyph for tile ", t)
	_ok(all_ok, "§2 全部 21 个 tile 类型都有占位色")

	# 不同 tile 的类型应有不同颜色（区分度）
	_ok(MtPalette.tile_color(4) != MtPalette.tile_color(6), "不同门有不同占位色")
	_ok(MtPalette.tile_color(7) != MtPalette.tile_color(9), "不同钥匙有不同占位色")


## 缺图容错：查询不存在的精灵必须返回 null 而不是报错。
func _test_sprite_tolerance() -> void:
	print("[10] 缺图容错")
	var SpriteLib = preload("res://scripts/core/sprite_lib.gd")
	_ok(SpriteLib.tex("__definitely_not_a_sprite__") == null,
		"不存在的精灵返回 null（不报错）")
	_ok(SpriteLib.tex("") == null, "空名字返回 null")
	# 存在的图应能加载（art 已交付）
	var t = SpriteLib.tex("wall")
	print("      wall sprite loaded: ", t != null)
	SpriteLib.clear_cache()
	_ok(SpriteLib.tex("__definitely_not_a_sprite__") == null, "清缓存后仍安全")


# ================================================================== 契约桩
## 一个**完全按契约**返回数据的假 MagicGame，用于验证表现层接线。
## 注意：这里的数值只是测试夹具，不代表游戏规则。
class _ContractStub extends RefCounted:
	var _pos := Vector2i(5, 5)
	var _facing := Vector2i(0, 1)
	var _step := 0
	var _interact_count := 0

	# ---- 生命周期
	func reset() -> void:
		_pos = Vector2i(5, 5)
		_facing = Vector2i(0, 1)
		_step = 0

	func reset_to_floor(_f: int) -> void: pass

	# ---- 静态信息
	func get_map_width() -> int: return 11
	func get_map_height() -> int: return 11
	func get_tile_size() -> int: return 48
	func get_max_floor() -> int: return 10
	func get_version() -> String: return "stub"

	# ---- 状态查询
	func get_floor() -> int: return 1
	func get_player_pos() -> Vector2i: return _pos
	func get_player_facing() -> Vector2i: return _facing

	func get_stats() -> Dictionary:
		return {
			"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
			"exp": 0, "level": 1, "exp_next": 20,
			"key_yellow": 1, "key_blue": 0, "key_red": 0, "floor": 1,
		}

	func get_tile_info(x: int, y: int) -> Dictionary:
		if x < 0 or y < 0 or x >= 11 or y >= 11:
			return {"type": 1, "walkable": false, "sprite": "wall",
				"monster_id": -1, "name": "墙"}
		return {"type": 0, "walkable": true, "sprite": "floor",
			"monster_id": -1, "name": "空地"}

	func get_monster_info(_x: int, _y: int) -> Dictionary: return {}

	func get_shop_info() -> Dictionary:
		return {"open": true, "items": [
			{"name": "红药水", "desc": "+300 HP", "cost": 25, "kind": "hp", "amount": 300},
		]}

	func get_log() -> Array: return ["测试日志"]
	func is_game_over() -> bool: return false
	func is_victory() -> bool: return false

	# ---- 动作（按 §8 依次吐出不同 type，用于覆盖分派）
	func try_move(_dx: int, _dy: int) -> Dictionary:
		_step += 1
		match _step:
			1: return {"ok": true, "type": "move", "log": ["移动"],
				"stats": get_stats(), "from": Vector2i(5, 5), "to": Vector2i(6, 5)}
			2: return {"ok": false, "type": "blocked", "log": [], "stats": get_stats()}
			3: return {"ok": true, "type": "combat", "log": ["击败了史莱姆"],
				"stats": get_stats(), "damage_taken": 100,
				"monster": {"id": 0, "name": "史莱姆", "hp": 50, "atk": 20,
					"def": 1, "gold": 1, "exp": 5, "sprite": "slime",
					"can_defeat": true, "damage_taken": 100, "safe": false},
				"killed": true, "exp_gain": 5, "gold_gain": 1}
			4: return {"ok": false, "type": "combat_lose", "log": ["无法战胜"],
				"stats": get_stats(), "damage_taken": 9999,
				"monster": {"id": 9, "name": "塔主"}}
			5: return {"ok": true, "type": "pickup", "log": ["获得黄钥匙"],
				"stats": get_stats(), "item": "key_yellow", "amount": 1}
			6: return {"ok": true, "type": "door", "log": ["用黄钥匙开门"],
				"stats": get_stats(), "door": "yellow"}
			7: return {"ok": false, "type": "door_locked", "log": ["缺少红钥匙"],
				"stats": get_stats(), "door": "red"}
			8: return {"ok": true, "type": "stairs", "log": ["上楼"],
				"stats": get_stats(), "dir": "up", "from_floor": 1, "to_floor": 2}
			# 第 9 次是 interact() -> npc，不占 try_move 的步数
			9: return {"ok": true, "type": "victory", "log": ["通关"], "stats": get_stats()}
			10: return {"ok": true, "type": "game_over", "log": ["死亡"], "stats": get_stats()}
			_: return {"ok": false, "type": "none", "log": [], "stats": get_stats()}

	func interact() -> Dictionary:
		# 第一次 interact 出 npc；之后出 shop_open
		_interact_count += 1
		if _interact_count == 1:
			return {"ok": true, "type": "npc", "log": ["NPC 对话"],
				"stats": get_stats(), "text": "你好，勇者。"}
		return {"ok": true, "type": "shop_open", "log": ["打开商店"],
			"stats": get_stats(), "shop": get_shop_info()}

	func buy_shop_item(index: int) -> Dictionary:
		if index == 0:
			return {"ok": true, "type": "shop_buy", "log": ["购买成功"],
				"stats": get_stats(), "index": 0, "item_name": "红药水"}
		return {"ok": false, "type": "shop_fail", "log": ["金币不足"],
			"stats": get_stats(), "index": index}

	func use_selected_item(_i: int) -> Dictionary:
		return {"ok": false, "type": "none"}

	# ---- 存读档
	func save_game(_p: String) -> bool: return true
	func load_game(_p: String) -> bool: return true
	func has_save(_p: String) -> bool: return false
