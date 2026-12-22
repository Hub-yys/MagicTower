extends SceneTree

## 开发期视觉自测工具（不参与游戏运行）。
##
## 用**假数据**驱动真实的 BoardView / HUD / Log / 面板，
## 在 C++ 层尚未就绪时就能验证渲染、布局、缺图占位、商店/对话/结束界面。
##
## 用法：
##   Godot --path <项目> --script res://scripts/_dev/_preview.gd -- <mode> <输出png>
##   mode: board | shop | dialogue | dead | victory | log
##
## 注意：本文件里的数字仅用于「喂给渲染器」，不模拟任何规则；
## 游戏的真正规则永远来自 C++（见 scripts/core/game_api.gd）。

# 与契约 §2 一致的 tile 值（仅用于造测试数据）
const T_EMPTY := 0
const T_WALL := 1
const T_STAIRS_UP := 2
const T_STAIRS_DOWN := 3
const T_DOOR_YELLOW := 4
const T_DOOR_BLUE := 5
const T_DOOR_RED := 6
const T_KEY_YELLOW := 7
const T_POTION_RED := 10
const T_GEM_RED := 12
const T_GOLD := 14
const T_MONSTER := 15
const T_NPC := 16
const T_SHOP := 17
const T_SWORD := 18
const T_EXIT := 20

# tile type -> 契约 §9 精灵名
const SPRITE_OF := {
	0: "floor", 1: "wall", 2: "stairs_up", 3: "stairs_down",
	4: "door_yellow", 5: "door_blue", 6: "door_red",
	7: "key_yellow", 8: "key_blue", 9: "key_red",
	10: "potion_red", 11: "potion_blue", 12: "gem_red", 13: "gem_blue",
	14: "gold", 15: "slime", 16: "npc", 17: "shop",
	18: "sword", 19: "shield", 20: "exit",
}

var _out_path := "res://_preview.png"
var _mode := "board"
var _main: Node = null


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_mode = args[0]
	if args.size() > 1:
		_out_path = args[1]

	var scene: PackedScene = load("res://scenes/main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)
	await process_frame
	await process_frame

	_drive()

	for i in range(10):
		await process_frame
	await create_timer(0.9).timeout

	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(_out_path)
	print("PREVIEW_OK=", ProjectSettings.globalize_path(_out_path), " mode=", _mode)
	quit(0)


## 用假数据填充各视图（绕过 main.gd 的 _boot，因为它会因 C++ 缺失而报错）。
func _drive() -> void:
	# main.gd 在 _boot 失败后会隐藏棋盘并显示错误画面，这里反过来
	var board = _main.get_node("Board")
	var hud = _main.get_node("HudRoot/HudPanel")
	var log_panel = _main.get_node("HudRoot/LogPanel")
	var shop = _main.get_node("Overlays/ShopPanel")
	var dialogue = _main.get_node("Overlays/DialoguePanel")
	var end_screen = _main.get_node("Overlays/EndScreen")
	var error_screen = _main.get_node("Overlays/ErrorScreen")
	var top_bar = _main.get_node("TopBar")

	board.visible = true
	error_screen.visible = false
	top_bar.visible = true

	# ---- 造一份棋盘
	var grid := _make_grid()
	board.bind(_StubApi.new(grid))

	# ---- HUD
	hud.update_stats({
		"hp": 742, "max_hp": 1000, "atk": 24, "def": 18, "gold": 63,
		"exp": 28, "level": 3, "exp_next": 50,
		"key_yellow": 2, "key_blue": 1, "key_red": 0, "floor": 4,
	})
	top_bar.set_level_label("1-4")

	# ---- 日志
	log_panel.replace_all([
		"你踏入了魔塔第 4 层。",
		"获得了黄钥匙 ×1",
		"与史莱姆交战，损失 32 点生命",
		"获得 5 经验、3 金币",
		"升到 3 级！最大生命 +100",
		"红门紧锁，需要红钥匙。",
		"击败骷髅兵，损失 140 点生命",
	])

	match _mode:
		"shop":
			shop.visible = true
			shop.open_with(null, {
				"open": true,
				"items": [
					{"name": "红药水", "desc": "+300 HP", "cost": 25, "kind": "hp", "amount": 300},
					{"name": "攻击强化", "desc": "+3 ATK", "cost": 30, "kind": "atk", "amount": 3},
					{"name": "防御强化", "desc": "+3 DEF", "cost": 30, "kind": "def", "amount": 3},
					{"name": "黄钥匙", "desc": "+1 黄钥匙", "cost": 20, "kind": "key_yellow", "amount": 1},
					{"name": "蓝钥匙", "desc": "+1 蓝钥匙", "cost": 50, "kind": "key_blue", "amount": 1},
				],
			})
		"dialogue":
			dialogue.show_dialogue(
				"勇者啊，前方的巨龙非常强大。先去收集红宝石提升攻击力，"
				+ "再回来挑战它。记住：没有把握的时候，不要轻易送死！", "塔中老人")
			# 等打字机结束，截图里展示完整文本
			await create_timer(1.6).timeout
			dialogue._finish_typing()
		"dead":
			end_screen.show_result("dead", {
				"hp": 0, "max_hp": 1100, "atk": 24, "def": 18, "gold": 63,
				"exp": 28, "level": 3, "floor": 4,
				"key_yellow": 2, "key_blue": 1, "key_red": 0,
			})
		"victory":
			end_screen.show_result("victory", {
				"hp": 820, "max_hp": 1900, "atk": 88, "def": 62, "gold": 1440,
				"exp": 780, "level": 12, "floor": 10,
				"key_yellow": 0, "key_blue": 0, "key_red": 0,
			})
		"fx":
			var fx = _main.get_node("FxLayer")
			fx.damage_number(140, Vector2(300, 260))
			fx.gain_number("exp +", 18, Vector2(250, 300), Color(0.62, 0.89, 0.416))
			fx.gain_number("gold +", 20, Vector2(350, 300), Color(1.0, 0.82, 0.4))
			fx.notice("门开了", Vector2(400, 360), Color(1.0, 0.82, 0.4), 16)
			board.flash_cell(Vector2i(5, 4))
			await create_timer(0.25).timeout
		"facing":
			# 在空地上并排画出 4 个朝向的玩家，验证下/上/左/右与 flip_h
			board.set_player_cell(Vector2i(3, 5), false)
			_draw_facing_samples(board)


## 在棋盘上并排画出 4 个朝向的玩家精灵，用于肉眼验证朝向与翻转是否正确。
func _draw_facing_samples(board) -> void:
	var dirs := [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]
	var labels := ["下", "上", "左", "右"]
	var cells := [Vector2i(2, 7), Vector2i(4, 7), Vector2i(6, 7), Vector2i(8, 7)]

	for i in range(dirs.size()):
		var c: Vector2i = cells[i]
		var d: Vector2i = dirs[i]

		var holder := Node2D.new()
		holder.set_script(load("res://scripts/_dev/facing_sample.gd"))
		holder.set("facing", d)
		holder.set("label_text", String(labels[i]))
		board.add_child(holder)
		holder.position = board._cell_to_px(c)


## 11×11 测试地图（纯粹喂渲染器用，不代表真实关卡内容）。
func _make_grid() -> Array:
	var g: Array = []
	for y in range(11):
		var row: Array = []
		for x in range(11):
			var t := T_EMPTY
			if x == 0 or y == 0 or x == 10 or y == 10:
				t = T_WALL
			row.append(t)
		g.append(row)

	# 内部墙
	for x in range(3, 8):
		if x != 5:
			g[3][x] = T_WALL

	# 摆放物件
	g[1][1] = T_STAIRS_DOWN
	g[1][5] = T_STAIRS_UP
	g[1][7] = T_DOOR_YELLOW
	g[2][2] = T_KEY_YELLOW
	g[2][4] = T_MONSTER
	g[2][6] = T_POTION_RED
	g[2][8] = T_GOLD
	g[4][2] = T_MONSTER
	g[4][5] = T_MONSTER
	g[4][8] = T_NPC
	g[5][1] = T_SHOP
	g[5][6] = T_DOOR_BLUE
	g[5][9] = T_DOOR_RED
	g[6][2] = T_GEM_RED
	g[6][5] = T_MONSTER
	g[6][8] = T_KEY_YELLOW
	g[7][3] = T_SWORD
	g[7][7] = T_MONSTER
	g[8][5] = T_EXIT
	g[8][2] = T_MONSTER
	g[8][8] = T_GOLD
	return g


## 只提供 BoardView 需要的那几个方法（契约 §3 子集），返回固定的假数据。
class _StubApi extends RefCounted:
	var _grid: Array = []

	func _init(grid: Array) -> void:
		_grid = grid

	func get_map_width() -> int: return 11
	func get_map_height() -> int: return 11
	func get_tile_size() -> int: return 48
	func get_player_pos() -> Vector2i: return Vector2i(4, 5)
	func get_player_facing() -> Vector2i: return Vector2i(1, 0)

	func get_tile_info(x: int, y: int) -> Dictionary:
		if y < 0 or y >= _grid.size() or x < 0 or x >= 11:
			return {"type": 1, "walkable": false, "sprite": "wall", "monster_id": -1, "name": "墙"}
		var t: int = _grid[y][x]
		var spr: String = SPRITE_OF.get(t, "floor")
		# 多种怪物用不同精灵，验证不同图/占位色
		if t == 15:
			var names := ["slime", "bat", "skeleton", "zombie", "orc"]
			spr = names[(x + y) % names.size()]
		return {"type": t, "walkable": t == 0, "sprite": spr, "monster_id": -1, "name": ""}

	func get_stats() -> Dictionary:
		return {"hp": 742, "max_hp": 1000, "atk": 24, "def": 18, "gold": 63,
			"exp": 28, "level": 3, "exp_next": 50,
			"key_yellow": 2, "key_blue": 1, "key_red": 0, "floor": 4}
