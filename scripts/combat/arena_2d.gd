class_name Arena2D
extends Node2D

## 2.0 实时动作大房间（24×16 格 · TileMapLayer + 自由移动 + 自动索敌 + 智能游走敌人）。
##
## 架构分工：
##   · 本场景在 SubViewport 内以 60fps 跑 Godot 4.7 原生 2D 物理（TileMapLayer 墙体 +
##     CharacterBody2D 玩家/敌人 + Area2D 弹幕/拾取物 + Camera2D 平滑跟随）；
##   · 所有数值/受伤/死亡/复活/击杀奖励/拾取/商店/NPC/切层全部调用 C++ GameApi 的
##     rt_* 与权威接口，并向上通过强类型信号通知 main.gd 更新 HUD。

const SpriteLib = preload("res://scripts/core/sprite_lib.gd")
const MtPalette = preload("res://scripts/core/mt_palette.gd")
const PlayerActor = preload("res://scripts/combat/player_actor.gd")
const EnemyActor = preload("res://scripts/combat/enemy_actor.gd")
const CombatProjectile = preload("res://scripts/combat/combat_projectile.gd")

signal stats_changed(stats: Dictionary)
signal book_changed()
signal monster_inspected(info: Dictionary)
signal shop_requested(shop_info: Dictionary)
signal npc_requested(text: String)
signal floor_changed(new_floor: int)
signal victory_reached()
signal game_over_reached(cause: String)
signal combat_notice(text: String, color: Color)
signal sfx_requested(sfx_name: String)

const ARENA_W := 24
const ARENA_H := 16
const TILE_PX := 96

var api: Object = null
var player: PlayerActor = null

var _chapter: int = 1
var _floor_no: int = 1
var _paused: bool = false
var _combat_speed_mult: float = 1.0

var _floor_layer: TileMapLayer = null
var _wall_layer: TileMapLayer = null
var _entities_root: Node2D = null
var _projectiles_root: Node2D = null
var _fx_overlay: Node2D = null

var _walls: Array = [] ## [y][x] -> bool
var _enemies: Array[EnemyActor] = []
var _pickups: Array = [] ## [{node: Area2D, cell: Vector2i, type: int, sprite: String, name: String, is_station: bool, bob_phase: float}]
var _nearby_station: Dictionary = {}
var _hovered_enemy: EnemyActor = null

## 世界空间飘字与粒子特效
var _popups: Array = []
var _rings: Array = []
var _bolts: Array = [] ## 连锁闪电电弧 [{a: Vector2, b: Vector2, t: float, dur: float}]
var _particles: Array = []
var _plankton: Array = []
var _ambient_t: float = 0.0
var _font: Font = null


## 世界空间特效渲染层（挂在所有实体之上）
class ArenaFxOverlay extends Node2D:
	var host: Arena2D = null

	func _draw() -> void:
		if host != null:
			host._draw_world_fx(self)


func _ready() -> void:
	_font = ThemeDB.fallback_font
	_setup_layers()
	_init_plankton()


func _setup_layers() -> void:
	_floor_layer = TileMapLayer.new()
	_floor_layer.name = "FloorLayer"
	_floor_layer.z_index = 0
	add_child(_floor_layer)

	_wall_layer = TileMapLayer.new()
	_wall_layer.name = "WallLayer"
	_wall_layer.z_index = 4
	add_child(_wall_layer)

	_entities_root = Node2D.new()
	_entities_root.name = "Entities"
	_entities_root.z_index = 8
	add_child(_entities_root)

	_projectiles_root = Node2D.new()
	_projectiles_root.name = "Projectiles"
	_projectiles_root.z_index = 18
	add_child(_projectiles_root)

	player = PlayerActor.new()
	player.name = "PlayerActor"
	player.set_enemy_provider(Callable(self, "_get_live_enemies"))
	player.weapon_fired.connect(_on_player_weapon_fired)
	player.melee_aura_triggered.connect(_on_player_melee_aura)
	player.book_potion_triggered.connect(_on_book_potion_triggered)
	player.dashed.connect(_on_player_dashed)
	_entities_root.add_child(player)

	_fx_overlay = ArenaFxOverlay.new()
	_fx_overlay.name = "WorldFxOverlay"
	_fx_overlay.z_index = 30
	_fx_overlay.host = self
	add_child(_fx_overlay)


func _init_plankton() -> void:
	_plankton.clear()
	for i in range(44):
		_plankton.append({
			"pos": Vector2(randf() * float(ARENA_W * TILE_PX), randf() * float(ARENA_H * TILE_PX)),
			"vel": Vector2(randf_range(-12.0, 14.0), randf_range(-18.0, -5.0)),
			"r": randf_range(1.6, 3.8),
			"phase": randf() * TAU,
		})


func bind(game_api: Object) -> void:
	api = game_api
	rebuild_current_floor()


func set_combat_paused(p: bool) -> void:
	_paused = p
	if player != null:
		player.paused = p
	for e in _enemies:
		if is_instance_valid(e):
			e.paused = p
	if _projectiles_root != null:
		for child in _projectiles_root.get_children():
			if child.has_method("set_paused"):
				child.call("set_paused", p)


func set_combat_speed_mult(mult: float) -> void:
	_combat_speed_mult = clampf(mult, 1.0, 3.0)
	if player != null:
		player.combat_speed_mult = _combat_speed_mult
	for e in _enemies:
		if is_instance_valid(e):
			e.combat_speed_mult = _combat_speed_mult


func set_fire_held(held: bool) -> void:
	if player != null:
		player.fire_held = held


func toggle_auto_fire() -> bool:
	if player == null:
		return false
	player.auto_fire_toggle = not player.auto_fire_toggle
	return player.auto_fire_toggle


func trigger_dash() -> bool:
	if player == null or _paused:
		return false
	return player.trigger_dash()


func trigger_interact() -> bool:
	if _paused or _nearby_station.is_empty():
		return false
	_activate_pickup_or_station(_nearby_station)
	return true


func update_mouse_world(world_pos: Vector2) -> void:
	if player != null:
		player.mouse_world_pos = world_pos
	# 悬停检测怪物，刷新左侧 MonsterPanel
	var found: EnemyActor = null
	var best_d: float = 54.0
	for e in _enemies:
		if not is_instance_valid(e) or not e.is_alive():
			continue
		var d: float = e.global_position.distance_to(world_pos)
		if d < best_d:
			best_d = d
			found = e
	if found != _hovered_enemy:
		if _hovered_enemy != null and is_instance_valid(_hovered_enemy):
			_hovered_enemy.set_hovered(false)
		_hovered_enemy = found
		if _hovered_enemy != null:
			_hovered_enemy.set_hovered(true)
			monster_inspected.emit(_hovered_enemy.get_inspect_dict())


func refresh_book_loadout() -> void:
	if api == null or player == null:
		return
	player.update_stats(api.get_stats())
	player.update_book_loadout(api.get_book_info())


func get_enemy_count() -> int:
	var n: int = 0
	for e in _enemies:
		if is_instance_valid(e) and e.is_alive():
			n += 1
	return n


func get_player_world_pos() -> Vector2:
	return player.global_position if player != null else Vector2.ZERO


func get_camera() -> Camera2D:
	return player.get_node_or_null("ArenaCamera") as Camera2D if player != null else null


func rebuild_current_floor() -> void:
	if api == null:
		return

	_clear_entities()

	var stats: Dictionary = api.get_stats()
	_floor_no = int(api.get_floor())
	_chapter = clampi(int(stats.get("chapter", 1)), 1, 6)

	_build_tileset_for_chapter(_chapter)
	_generate_room_layout(_floor_no)
	_paint_tilemap()

	# 玩家出生在左侧开阔安全广场
	var spawn_cell := Vector2i(3, ARENA_H / 2)
	var spawn_px := _cell_center(spawn_cell)
	player.global_position = spawn_px
	player.velocity = Vector2.ZERO
	player.set_arena_limits(ARENA_W * TILE_PX, ARENA_H * TILE_PX)
	player.snap_camera()
	player.update_stats(stats)
	player.update_book_loadout(api.get_book_info())
	player.combat_speed_mult = _combat_speed_mult

	_populate_from_cpp_floor(spawn_cell)
	set_combat_paused(_paused)
	queue_redraw()


func _clear_entities() -> void:
	for e in _enemies:
		if is_instance_valid(e):
			e.queue_free()
	_enemies.clear()
	_hovered_enemy = null

	for item in _pickups:
		var node: Variant = item.get("node", null)
		if node is Node and is_instance_valid(node):
			(node as Node).queue_free()
	_pickups.clear()
	_nearby_station = {}

	if _projectiles_root != null:
		for child in _projectiles_root.get_children():
			child.queue_free()

	_popups.clear()
	_rings.clear()
	_bolts.clear()
	_particles.clear()


func _build_tileset_for_chapter(chapter: int) -> void:
	var floor_tex: Texture2D = SpriteLib.tex("chapter/ch%d_floor" % chapter)
	if floor_tex == null:
		floor_tex = SpriteLib.tex("floor")
	var wall_tex: Texture2D = SpriteLib.tex("chapter/ch%d_wall" % chapter)
	if wall_tex == null:
		wall_tex = SpriteLib.tex("wall")

	var floor_ts := TileSet.new()
	floor_ts.tile_size = Vector2i(TILE_PX, TILE_PX)
	if floor_tex != null:
		var src := TileSetAtlasSource.new()
		src.texture = _ensure_tile_size(floor_tex, TILE_PX)
		src.texture_region_size = Vector2i(TILE_PX, TILE_PX)
		src.create_tile(Vector2i(0, 0))
		floor_ts.add_source(src, 0)
		# 生成 3 个翻转变体（水平 / 垂直 / 双翻），打散 24×16 大地面重复感
		for alt_id in [1, 2, 3]:
			src.create_alternative_tile(Vector2i(0, 0), alt_id)
			var atd: TileData = src.get_tile_data(Vector2i(0, 0), alt_id)
			atd.flip_h = (alt_id & 1) != 0
			atd.flip_v = (alt_id & 2) != 0
			var tint_v: float = 0.94 + 0.04 * float(alt_id)
			atd.modulate = Color(tint_v * 0.95, tint_v, tint_v * 1.02, 1.0)
		var base_td: TileData = src.get_tile_data(Vector2i(0, 0), 0)
		base_td.modulate = Color(0.92, 0.96, 0.98, 1.0)
	_floor_layer.tile_set = floor_ts

	var wall_ts := TileSet.new()
	wall_ts.tile_size = Vector2i(TILE_PX, TILE_PX)
	wall_ts.add_physics_layer()
	wall_ts.set_physics_layer_collision_layer(0, 1)
	wall_ts.set_physics_layer_collision_mask(0, 0)
	if wall_tex != null:
		var wsrc := TileSetAtlasSource.new()
		wsrc.texture = _ensure_tile_size(wall_tex, TILE_PX)
		wsrc.texture_region_size = Vector2i(TILE_PX, TILE_PX)
		wsrc.create_tile(Vector2i(0, 0))
		wall_ts.add_source(wsrc, 0)
		var td: TileData = wsrc.get_tile_data(Vector2i(0, 0), 0)
		var half: float = float(TILE_PX) * 0.5
		td.add_collision_polygon(0)
		td.set_collision_polygon_points(0, 0, PackedVector2Array([
			Vector2(-half, -half),
			Vector2(half, -half),
			Vector2(half, half),
			Vector2(-half, half),
		]))
	_wall_layer.tile_set = wall_ts


func _ensure_tile_size(tex: Texture2D, target_px: int) -> Texture2D:
	if tex.get_width() == target_px and tex.get_height() == target_px:
		return tex
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return tex
	img.resize(target_px, target_px, Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)


func _generate_room_layout(floor_no: int) -> void:
	_walls.clear()
	for y in range(ARENA_H):
		var row: Array = []
		for x in range(ARENA_W):
			var border: bool = (x == 0 or y == 0 or x == ARENA_W - 1 or y == ARENA_H - 1)
			row.append(border)
		_walls.append(row)

	var rng := RandomNumberGenerator.new()
	rng.seed = int(floor_no) * 7919 + 1337

	# 在大房间内布置 4~6 组深海礁石柱/短掩体，保留宽阔 3+ 格走位通道
	var templates: Array = [
		[Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)],
		[Vector2i(0, 0), Vector2i(1, 0)],
		[Vector2i(0, 0), Vector2i(0, 1)],
		[Vector2i(0, 0)],
	]
	var cluster_count: int = 5 + (floor_no % 3)
	var placed: int = 0
	var attempts: int = 0
	while placed < cluster_count and attempts < 60:
		attempts += 1
		var cx: int = rng.randi_range(6, ARENA_W - 5)
		var cy: int = rng.randi_range(3, ARENA_H - 4)
		# 避开玩家左侧出生广场与右侧楼梯出口广场
		if cx <= 6 and absi(cy - ARENA_H / 2) <= 3:
			continue
		if cx >= ARENA_W - 5 and absi(cy - ARENA_H / 2) <= 3:
			continue
		var shape: Array = templates[rng.randi_range(0, templates.size() - 1)]
		var ok: bool = true
		for off in shape:
			var tx: int = cx + (off as Vector2i).x
			var ty: int = cy + (off as Vector2i).y
			# 保证掩体之间至少隔开 2 格通道，绝不卡死走位
			for ny in range(ty - 2, ty + 3):
				for nx in range(tx - 2, tx + 3):
					if nx >= 1 and nx < ARENA_W - 1 and ny >= 1 and ny < ARENA_H - 1:
						if bool(_walls[ny][nx]):
							ok = false
							break
				if not ok:
					break
			if not ok:
				break
		if ok:
			for off in shape:
				var tx: int = cx + (off as Vector2i).x
				var ty: int = cy + (off as Vector2i).y
				_walls[ty][tx] = true
			placed += 1


func _paint_tilemap() -> void:
	_floor_layer.clear()
	_wall_layer.clear()
	for y in range(ARENA_H):
		for x in range(ARENA_W):
			var h: int = abs((x * 374761393 + y * 668265263) ^ (_floor_no * 1274126177))
			var alt: int = h % 4
			_floor_layer.set_cell(Vector2i(x, y), 0, Vector2i(0, 0), alt)
			if bool(_walls[y][x]):
				_wall_layer.set_cell(Vector2i(x, y), 0, Vector2i(0, 0))


func _populate_from_cpp_floor(spawn_cell: Vector2i) -> void:
	var mw: int = int(api.get_map_width())
	var mh: int = int(api.get_map_height())
	var rng := RandomNumberGenerator.new()
	rng.seed = _floor_no * 3571 + 97

	var monsters_to_spawn: Array = []
	var pickups_to_spawn: Array = []
	var stations_to_spawn: Array = []
	var fallback_mon_id: int = clampi(_floor_no - 1, 0, 57)

	for gy in range(mh):
		for gx in range(mw):
			var info: Dictionary = api.get_tile_info(gx, gy)
			var t: int = int(info.get("type", 0))
			if t == 0 or t == 1:
				continue
			if t == 15: # TILE_MONSTER
				var mon: Dictionary = api.get_monster_info(gx, gy)
				if not mon.is_empty():
					var mid: int = int(mon.get("id", fallback_mon_id))
					var mdef: Dictionary = api.rt_get_monster_def(mid)
					if mdef.is_empty():
						mdef = mon
					else:
						# 保留当前可能已掉血的 hp
						if int(mon.get("hp", 0)) > 0:
							mdef["hp"] = int(mon.get("hp", mdef["hp"]))
					monsters_to_spawn.append({"def": mdef, "cell": Vector2i(gx, gy)})
					if not bool(mdef.get("is_boss", false)):
						fallback_mon_id = mid
			elif t == 2 or t == 3 or t == 16 or t == 17 or t == 20 \
					or t == 4 or t == 5 or t == 6 \
					or (t >= 31 and t <= 40):
				stations_to_spawn.append({"info": info, "cell": Vector2i(gx, gy), "type": t})
			elif t != 22: # 其余皆为可拾取物/宝箱
				pickups_to_spawn.append({"info": info, "cell": Vector2i(gx, gy), "type": t})

	# 保证大房间敌人密度充足（用户反馈“场景太小、敌人数量也不多”）：至少 6 只活怪游走
	var desired_min: int = 6
	var extra_need: int = maxi(0, desired_min - monsters_to_spawn.size())
	var extra_def: Dictionary = api.rt_get_monster_def(fallback_mon_id)
	if not extra_def.is_empty():
		for _i in range(extra_need):
			monsters_to_spawn.append({"def": extra_def.duplicate(true), "cell": Vector2i(-1, -1)})

	# 1) 放置交互站点（楼梯/出口在右端，商店/NPC 在安全边区，机关散落中场）
	var used_cells: Dictionary = {}
	for sy in range(spawn_cell.y - 2, spawn_cell.y + 3):
		for sx in range(spawn_cell.x - 2, spawn_cell.x + 3):
			used_cells[Vector2i(sx, sy)] = true

	for st in stations_to_spawn:
		var t: int = int(st["type"])
		var target_cell: Vector2i
		if t == 2 or t == 20: # 上楼 / 出口放最右侧中央
			target_cell = _find_free_cell_near(Vector2i(ARENA_W - 3, ARENA_H / 2), used_cells)
		elif t == 3: # 下楼放左侧出生点旁
			target_cell = _find_free_cell_near(Vector2i(2, ARENA_H / 2 - 2), used_cells)
		elif t == 16 or t == 17: # NPC / 商店放左上半场方便休整
			target_cell = _find_free_cell_near(Vector2i(5, 2 if t == 16 else ARENA_H - 3), used_cells)
		else:
			target_cell = _find_random_free_cell(rng, used_cells, 6, ARENA_W - 3, 2, ARENA_H - 3)
		used_cells[target_cell] = true
		_spawn_world_item(target_cell, st["cell"], st["info"], true)

	# 2) 放置拾取道具（武器类优先离出生广场近一点，鼓励玩家捡起放进书页）
	for pk in pickups_to_spawn:
		var t: int = int(pk["type"])
		var is_gear: bool = (t == 18 or t == 19 or t == 23 or t == 24)
		var acell: Vector2i
		if is_gear and _floor_no == 1:
			acell = _find_free_cell_near(Vector2i(6, ARENA_H / 2), used_cells)
		else:
			acell = _find_random_free_cell(rng, used_cells, 4, ARENA_W - 3, 2, ARENA_H - 3)
		used_cells[acell] = true
		_spawn_world_item(acell, pk["cell"], pk["info"], false)

	# 2b) 2.0 扩充武器库世界惊喜掉落（每层额外放 1~2 件新大类武器，首层让玩家立刻体验流派选择）
	var bonus_pool: Array = [
		[18, "sword_frost", "霜月细剑"],
		[20, "staff_arcane", "海光法杖"],
		[23, "rod_coral", "珊瑚长棍"],
		[27, "dagger_kunai", "影鳞苦无"],
		[28, "cannon_hand", "舰载手炮"],
		[31, "gun_flint", "深海燧发枪"],
		[21, "staff_storm", "雷鳗魔杖"],
		[24, "rod_dragon", "盘龙定海棍"],
		[26, "dagger_boomerang", "锯齿回旋镖"],
		[30, "cannon_flak", "霰弹火铳"],
		[32, "gun_bubble", "连发气泡机枪"],
		[19, "sword_abyss", "深渊巨剑"],
		[22, "staff_vortex", "漩涡权杖"],
		[29, "cannon_mortar", "迫击海雷筒"],
		[25, "rod_whale", "双节鲸骨棍"],
	]
	var bonus_count: int = 2 if _floor_no == 1 else 1
	for bi in range(bonus_count):
		var pick: Array = bonus_pool[(int(_floor_no) * 3 + bi * 5) % bonus_pool.size()]
		var bcell: Vector2i = _find_free_cell_near(Vector2i(6 + bi * 2, ARENA_H / 2 + (bi * 3 - 2)), used_cells) if _floor_no == 1 \
			else _find_random_free_cell(rng, used_cells, 6, ARENA_W - 4, 2, ARENA_H - 3)
		used_cells[bcell] = true
		_spawn_bonus_item(bcell, int(pick[0]), String(pick[1]), String(pick[2]))
	# 每逢偶数层额外刷新 1 枚「海魂扩容珠」（永久 Cost 上限 +1）
	if _floor_no % 2 == 0:
		var pcell: Vector2i = _find_random_free_cell(rng, used_cells, 8, ARENA_W - 4, 2, ARENA_H - 3)
		used_cells[pcell] = true
		_spawn_bonus_item(pcell, 33, "cost_pearl", "海魂扩容珠")

	# 3) 放置游走敌人（保证距离出生点 >= 420px，BOSS 坐镇右半场）
	var spawn_px := _cell_center(spawn_cell)
	for entry in monsters_to_spawn:
		var mdef: Dictionary = entry["def"]
		var is_boss: bool = bool(mdef.get("is_boss", false))
		var acell: Vector2i
		if is_boss:
			acell = _find_free_cell_near(Vector2i(ARENA_W - 6, ARENA_H / 2), used_cells)
		else:
			acell = _find_random_free_cell(rng, used_cells, 8, ARENA_W - 3, 2, ARENA_H - 3, spawn_px, 420.0)
		used_cells[acell] = true
		_spawn_enemy(acell, entry["cell"], mdef)


func _spawn_enemy(arena_cell: Vector2i, cpp_cell: Vector2i, mdef: Dictionary) -> void:
	var e: EnemyActor = EnemyActor.new()
	e.setup_from_def(mdef, cpp_cell, player, Callable(self, "_get_live_enemies"))
	e.global_position = _cell_center(arena_cell)
	e.combat_speed_mult = _combat_speed_mult
	e.died.connect(_on_enemy_died)
	e.melee_strike_landed.connect(_on_enemy_melee_strike)
	e.projectile_fired.connect(_on_enemy_projectile_fired)
	_entities_root.add_child(e)
	_enemies.append(e)


func _spawn_world_item(arena_cell: Vector2i, cpp_cell: Vector2i, info: Dictionary, is_station: bool) -> void:
	var area := Area2D.new()
	area.collision_layer = 32
	area.collision_mask = 2
	area.monitoring = true
	area.monitorable = false
	area.global_position = _cell_center(arena_cell)
	area.z_index = 6

	var col := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 44.0 if is_station else 34.0
	col.shape = shape
	area.add_child(col)

	var rec := {
		"node": area,
		"pos": area.global_position,
		"cell": cpp_cell,
		"type": int(info.get("type", 0)),
		"sprite": String(info.get("sprite", "")),
		"name": String(info.get("name", "")),
		"is_station": is_station,
		"bob_phase": randf() * TAU,
	}

	if not is_station:
		area.body_entered.connect(func(body: Node) -> void:
			if body == player and not _paused:
				_activate_pickup_or_station(rec)
		)

	_entities_root.add_child(area)
	_pickups.append(rec)


func _spawn_bonus_item(arena_cell: Vector2i, grant_item_id: int, sprite: String, title: String) -> void:
	var area := Area2D.new()
	area.collision_layer = 32
	area.collision_mask = 2
	area.monitoring = true
	area.monitorable = false
	area.global_position = _cell_center(arena_cell)
	area.z_index = 6

	var col := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 34.0
	col.shape = shape
	area.add_child(col)

	var rec := {
		"node": area,
		"pos": area.global_position,
		"cell": Vector2i(-1, -1),
		"grant_item_id": grant_item_id,
		"type": 18,
		"sprite": sprite,
		"name": title,
		"is_station": false,
		"bob_phase": randf() * TAU,
	}
	area.body_entered.connect(func(body: Node) -> void:
		if body == player and not _paused:
			_activate_pickup_or_station(rec)
	)
	_entities_root.add_child(area)
	_pickups.append(rec)


func _find_free_cell_near(pref: Vector2i, used: Dictionary) -> Vector2i:
	for r in range(0, 10):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := Vector2i(clampi(pref.x + dx, 1, ARENA_W - 2), clampi(pref.y + dy, 1, ARENA_H - 2))
				if not bool(_walls[c.y][c.x]) and not used.has(c):
					return c
	return Vector2i(2, 2)


func _find_random_free_cell(rng: RandomNumberGenerator, used: Dictionary,
		x0: int, x1: int, y0: int, y1: int,
		avoid_px: Vector2 = Vector2(-9999.0, -9999.0), min_dist: float = 0.0) -> Vector2i:
	for _i in range(80):
		var c := Vector2i(rng.randi_range(x0, x1), rng.randi_range(y0, y1))
		if bool(_walls[c.y][c.x]) or used.has(c):
			continue
		if min_dist > 0.0 and _cell_center(c).distance_to(avoid_px) < min_dist:
			continue
		return c
	return _find_free_cell_near(Vector2i((x0 + x1) / 2, (y0 + y1) / 2), used)


func _cell_center(c: Vector2i) -> Vector2:
	return Vector2((float(c.x) + 0.5) * float(TILE_PX), (float(c.y) + 0.5) * float(TILE_PX))


func _get_live_enemies() -> Array:
	var out: Array = []
	for e in _enemies:
		if is_instance_valid(e) and e.is_alive():
			out.append(e)
	return out


func _process(delta: float) -> void:
	_ambient_t += delta
	_step_ambient_and_fx(delta)

	# 检测玩家是否靠近交互站点（商店/NPC/楼梯/门/机关）
	_nearby_station = {}
	if player != null and not _paused:
		var best_d: float = 92.0
		for rec in _pickups:
			if not bool(rec["is_station"]):
				continue
			var node: Variant = rec.get("node", null)
			if not (node is Node2D) or not is_instance_valid(node):
				continue
			var d: float = (node as Node2D).global_position.distance_to(player.global_position)
			if d < best_d:
				best_d = d
				_nearby_station = rec

	if _fx_overlay != null:
		_fx_overlay.queue_redraw()


func _step_ambient_and_fx(delta: float) -> void:
	var w_px: float = float(ARENA_W * TILE_PX)
	var h_px: float = float(ARENA_H * TILE_PX)
	for pk in _plankton:
		var p: Vector2 = pk["pos"] + pk["vel"] * delta
		if p.y < 0.0:
			p.y = h_px
		if p.x < 0.0:
			p.x = w_px
		elif p.x > w_px:
			p.x = 0.0
		pk["pos"] = p

	var i: int = _popups.size() - 1
	while i >= 0:
		var pop: Dictionary = _popups[i]
		pop["t"] = float(pop["t"]) + delta
		pop["pos"] = (pop["pos"] as Vector2) + Vector2(0.0, -48.0 * delta)
		if float(pop["t"]) >= float(pop["dur"]):
			_popups.remove_at(i)
		i -= 1

	i = _rings.size() - 1
	while i >= 0:
		var ring: Dictionary = _rings[i]
		ring["t"] = float(ring["t"]) + delta
		if float(ring["t"]) >= float(ring["dur"]):
			_rings.remove_at(i)
		i -= 1

	i = _bolts.size() - 1
	while i >= 0:
		var b: Dictionary = _bolts[i]
		b["t"] = float(b["t"]) + delta
		if float(b["t"]) >= float(b["dur"]):
			_bolts.remove_at(i)
		i -= 1

	i = _particles.size() - 1
	while i >= 0:
		var pt: Dictionary = _particles[i]
		pt["t"] = float(pt["t"]) + delta
		pt["pos"] = (pt["pos"] as Vector2) + (pt["vel"] as Vector2) * delta
		pt["vel"] = (pt["vel"] as Vector2) * (1.0 - minf(0.9, delta * 3.5))
		if float(pt["t"]) >= float(pt["dur"]):
			_particles.remove_at(i)
		i -= 1


# ================================================================ 战斗回调

func _on_player_dashed(world_pos: Vector2, dash_dir: Vector2) -> void:
	sfx_requested.emit("step")
	_spawn_ring(world_pos, 18.0, 56.0, Color(0.46, 0.94, 1.0, 0.72), 0.24)
	_spawn_burst(world_pos, -dash_dir * 120.0, Color(0.65, 0.96, 1.0, 0.85), 10)


func _on_player_weapon_fired(spec: Dictionary) -> void:
	var proj: CombatProjectile = CombatProjectile.new()
	proj.from_player = true
	proj.style = String(spec.get("style", "tide_slash"))
	proj.global_position = spec.get("origin", player.global_position)
	proj.dir = (spec.get("dir", Vector2.RIGHT) as Vector2).normalized()
	proj.speed = float(spec.get("speed", 700.0))
	proj.damage = int(spec.get("damage", 12))
	proj.pierce_left = int(spec.get("pierce", 1))
	proj.pierce_def = bool(spec.get("pierce_def", false))
	proj.lifesteal_pct = int(spec.get("lifesteal_pct", 0))
	proj.knock_mult = float(spec.get("knock_mult", 1.0))
	proj.slow_sec = float(spec.get("slow_sec", 0.0))
	proj.chain_count = int(spec.get("chain_count", 0))
	proj.explode_radius = float(spec.get("explode_radius", 0.0))
	proj.homing_turn = float(spec.get("homing_turn", 0.0))
	proj.enemy_provider = Callable(self, "_get_live_enemies")
	proj.radius = float(spec.get("radius", 20.0))
	proj.lifetime = float(spec.get("lifetime", 0.75))
	proj.tint = spec.get("tint", Color(0.45, 0.94, 1.0))

	if bool(spec.get("is_vortex", false)):
		proj.is_vortex = true
		proj.vortex_radius = float(spec.get("vortex_radius", 128.0))
		proj.vortex_ticked.connect(_on_vortex_ticked)
	elif bool(spec.get("is_lob", false)):
		proj.is_lob = true
		proj.lob_start = proj.global_position
		proj.lob_target = spec.get("lob_target", proj.global_position + proj.dir * 220.0)
		proj.lob_duration = float(spec.get("lob_duration", 0.6))
		proj.lob_blast_radius = float(spec.get("blast_radius", 148.0))
		proj.detonated.connect(_on_projectile_detonated)
	else:
		if bool(spec.get("is_boomerang", false)):
			proj.is_boomerang = true
			proj.return_owner = spec.get("return_owner", player)
		proj.hit_enemy.connect(_on_projectile_hit_enemy)
		if proj.explode_radius > 0.0:
			proj.detonated.connect(_on_projectile_detonated)

	_projectiles_root.add_child(proj)
	var sfx: String = String(spec.get("sfx", ""))
	if not sfx.is_empty():
		sfx_requested.emit(sfx)


func _on_player_melee_aura(spec: Dictionary) -> void:
	var origin: Vector2 = spec.get("origin", player.global_position)
	var rad: float = float(spec.get("radius", 160.0))
	var dmg: int = int(spec.get("damage", 16))
	var pierce_def: bool = bool(spec.get("pierce_def", false))
	var lifesteal: int = int(spec.get("lifesteal_pct", 0))
	var knock_mult: float = float(spec.get("knock_mult", 2.0))
	var destroy_bullets: bool = bool(spec.get("destroy_bullets", false))
	var col: Color = spec.get("color", Color(1.0, 0.82, 0.28, 0.92))

	sfx_requested.emit("hit")
	_spawn_ring(origin, 26.0, rad, col, 0.28)
	_spawn_ring(origin, 14.0, rad * 0.72, Color(1.0, 0.96, 0.82, 0.72), 0.22)

	# 盘龙定海棍特色：震碎范围内所有敌方弹幕！
	if destroy_bullets and _projectiles_root != null:
		var blocked: int = 0
		for child in _projectiles_root.get_children():
			if child is CombatProjectile and not (child as CombatProjectile).from_player:
				var cp := child as CombatProjectile
				if cp.global_position.distance_to(origin) <= rad + 18.0:
					_spawn_burst(cp.global_position, Vector2.ZERO, Color(1.0, 0.88, 0.40, 0.95), 6)
					cp.queue_free()
					blocked += 1
		if blocked > 0:
			_spawn_popup("定海格挡 ×%d!" % blocked, origin + Vector2(0.0, -56.0), MtPalette.GOLD, 19)

	for e in _get_live_enemies():
		var enemy: EnemyActor = e as EnemyActor
		if enemy.global_position.distance_to(origin) <= rad + 26.0:
			var kdir: Vector2 = (enemy.global_position - origin).normalized()
			var dealt: int = enemy.take_damage(dmg, pierce_def, kdir, knock_mult)
			_spawn_popup("-%d" % dealt, enemy.global_position + Vector2(0.0, -36.0), col, 22)
			_spawn_burst(enemy.global_position, kdir * 110.0, col, 6)
			if lifesteal > 0 and api != null:
				var heal_amt: int = maxi(2, int(round(float(dealt) * float(lifesteal) / 100.0)))
				var res: Dictionary = api.rt_heal(heal_amt, 0)
				if int(res.get("healed", 0)) > 0:
					_emit_stats_from_result(res)


func _on_vortex_ticked(world_pos: Vector2, radius: float, damage: int, pull_strength: float, dt: float) -> void:
	for e in _get_live_enemies():
		var enemy: EnemyActor = e as EnemyActor
		if enemy.global_position.distance_to(world_pos) <= radius + 24.0:
			enemy.pull_toward(world_pos, pull_strength, dt)
			if damage > 0:
				var dealt: int = enemy.take_damage(damage, false, Vector2.ZERO, 0.0)
				_spawn_popup("-%d" % dealt, enemy.global_position + Vector2(randf_range(-12.0, 12.0), -30.0), Color(0.54, 0.88, 1.0), 17)


func _on_enemy_projectile_fired(spec: Dictionary) -> void:
	var proj: CombatProjectile = CombatProjectile.new()
	proj.from_player = false
	proj.style = String(spec.get("style", "enemy_orb"))
	proj.global_position = spec.get("origin", Vector2.ZERO)
	proj.dir = (spec.get("dir", Vector2.RIGHT) as Vector2).normalized()
	proj.speed = float(spec.get("speed", 320.0))
	proj.damage = int(spec.get("damage", 15))
	proj.radius = float(spec.get("radius", 13.0))
	proj.lifetime = float(spec.get("lifetime", 2.4))
	proj.tint = spec.get("tint", Color(1.0, 0.30, 0.48))
	proj.source_name = String(spec.get("source_name", "深海魔物"))
	proj.hit_player.connect(_on_enemy_hit_player)
	_projectiles_root.add_child(proj)


func _on_projectile_hit_enemy(enemy_node: Node, damage: int, pierce_def: bool,
		lifesteal_pct: int, hit_pos: Vector2, hit_dir: Vector2, meta: Dictionary = {}) -> void:
	if not (enemy_node is EnemyActor):
		return
	var enemy: EnemyActor = enemy_node as EnemyActor
	if not enemy.is_alive():
		return
	var knock_mult: float = float(meta.get("knock_mult", 1.0))
	var slow_sec: float = float(meta.get("slow_sec", 0.0))
	var chain_count: int = int(meta.get("chain_count", 0))

	var dealt: int = enemy.take_damage(damage, pierce_def, hit_dir, knock_mult)
	if slow_sec > 0.0:
		enemy.apply_slow(slow_sec)
	var col := Color(0.95, 0.82, 1.0) if pierce_def else Color(0.96, 0.98, 1.0)
	if slow_sec > 0.0:
		col = Color(0.58, 0.94, 1.0)
	_spawn_popup("-%d" % dealt, enemy.global_position + Vector2(randf_range(-16.0, 16.0), -34.0), col, 21)
	_spawn_burst(hit_pos, hit_dir * 95.0, col, 6)
	monster_inspected.emit(enemy.get_inspect_dict())

	# 雷鳗魔杖：连锁落雷弹射附近敌人
	if chain_count > 0:
		var visited: Dictionary = {enemy.get_instance_id(): true}
		var cur_pos: Vector2 = enemy.global_position
		var chain_dmg: int = maxi(8, int(round(float(damage) * 0.78)))
		for _c in range(chain_count):
			var next_e: EnemyActor = null
			var best_d: float = 280.0
			for cand in _get_live_enemies():
				var ce: EnemyActor = cand as EnemyActor
				if visited.has(ce.get_instance_id()):
					continue
				var d: float = ce.global_position.distance_to(cur_pos)
				if d < best_d:
					best_d = d
					next_e = ce
			if next_e == null:
				break
			visited[next_e.get_instance_id()] = true
			_bolts.append({"a": cur_pos, "b": next_e.global_position, "t": 0.0, "dur": 0.24})
			var cdealt: int = next_e.take_damage(chain_dmg, pierce_def, (next_e.global_position - cur_pos).normalized(), 0.4)
			_spawn_popup("⚡-%d" % cdealt, next_e.global_position + Vector2(0.0, -34.0), Color(1.0, 0.92, 0.46), 19)
			cur_pos = next_e.global_position

	if lifesteal_pct > 0 and api != null:
		var heal_amt: int = maxi(2, int(round(float(dealt) * float(lifesteal_pct) / 100.0)))
		var res: Dictionary = api.rt_heal(heal_amt, 0)
		if int(res.get("healed", 0)) > 0:
			_spawn_popup("+%d" % int(res["healed"]), player.global_position + Vector2(0.0, -44.0), Color(0.42, 0.96, 0.62), 18)
			_emit_stats_from_result(res)


func _on_projectile_detonated(world_pos: Vector2, radius: float, damage: int, from_player: bool) -> void:
	sfx_requested.emit("kill")
	_spawn_ring(world_pos, 16.0, radius, Color(1.0, 0.66, 0.24, 0.92), 0.34)
	_spawn_burst(world_pos, Vector2.ZERO, Color(1.0, 0.62, 0.22, 0.95), 18)
	if player != null:
		player.shake_camera(9.0, 0.22)
	if from_player:
		for e in _get_live_enemies():
			var enemy: EnemyActor = e as EnemyActor
			var d: float = enemy.global_position.distance_to(world_pos)
			if d <= radius + 28.0:
				var kdir: Vector2 = (enemy.global_position - world_pos).normalized()
				var dealt: int = enemy.take_damage(damage, true, kdir)
				_spawn_popup("-%d!" % dealt, enemy.global_position + Vector2(0.0, -38.0), Color(1.0, 0.78, 0.28), 24)


func _on_enemy_melee_strike(enemy: EnemyActor, world_pos: Vector2, radius: float,
		damage: int, is_cone: bool, cone_dir: Vector2, cone_half_angle: float) -> void:
	_spawn_ring(world_pos, 18.0, radius, Color(1.0, 0.32, 0.38, 0.75), 0.22)
	if player == null or not is_instance_valid(player):
		return
	var diff: Vector2 = player.global_position - world_pos
	var dist: float = diff.length()
	if dist > radius + 18.0:
		return
	if is_cone and dist > 12.0:
		var ang: float = absf(diff.normalized().angle_to(cone_dir.normalized()))
		if ang > cone_half_angle:
			return
	_on_enemy_hit_player(damage, enemy.monster_name, player.global_position)


func _on_enemy_hit_player(damage: int, source_name: String, hit_pos: Vector2) -> void:
	if player == null or api == null or _paused:
		return
	if player.is_invulnerable():
		# 冲刺无敌帧完美躲避！
		_spawn_popup("闪避!", player.global_position + Vector2(0.0, -48.0), Color(0.45, 0.96, 1.0), 20)
		return
	var res: Dictionary = api.rt_take_damage(damage, source_name)
	if not bool(res.get("ok", false)):
		return
	var taken: int = int(res.get("dmg", 0))
	player.on_damaged()
	sfx_requested.emit("hurt")
	_spawn_popup("-%d" % taken, hit_pos + Vector2(0.0, -42.0), Color(1.0, 0.36, 0.40), 23)
	_spawn_burst(hit_pos, Vector2.ZERO, Color(1.0, 0.38, 0.42, 0.90), 10)
	_emit_stats_from_result(res)

	if bool(res.get("revived", false)):
		combat_notice.emit("潮汐之心触发！生命恢复至满值", MtPalette.GOLD)
		book_changed.emit()
		refresh_book_loadout()
	elif bool(res.get("game_over", false)):
		set_combat_paused(true)
		game_over_reached.emit(source_name)


func _on_book_potion_triggered(book_id: int, grade: int) -> void:
	if api == null or player == null:
		return
	var st: Dictionary = api.get_stats()
	var max_hp: int = maxi(100, int(st.get("max_hp", 1000)))
	var pct_mult: float = [1.0, 1.0, 1.4, 1.9, 2.5, 3.2, 4.0][clampi(grade, 1, 6)]
	var res: Dictionary = {}
	if book_id == 7: # 红药水
		var heal_amt: int = maxi(180, int(round(float(max_hp) * 0.10 * pct_mult)))
		res = api.rt_heal(heal_amt, 0)
		if int(res.get("healed", 0)) > 0:
			_spawn_popup("+%d HP" % int(res["healed"]), player.global_position + Vector2(0.0, -52.0), Color(0.38, 0.96, 0.58), 20)
	elif book_id == 8: # 蓝药水
		var bonus: int = maxi(60, int(round(float(max_hp) * 0.04 * pct_mult)))
		res = api.rt_heal(bonus, bonus)
		_spawn_popup("+%d 上限" % bonus, player.global_position + Vector2(0.0, -52.0), Color(0.42, 0.84, 1.0), 19)
	elif book_id == 9: # 深海灵药
		res = api.rt_heal(max_hp, 0)
		_spawn_popup("生命回满!", player.global_position + Vector2(0.0, -56.0), MtPalette.GOLD, 22)
	if not res.is_empty():
		sfx_requested.emit("pickup")
		_emit_stats_from_result(res)


func _on_enemy_died(enemy: EnemyActor) -> void:
	if api == null:
		return
	sfx_requested.emit("kill")
	_spawn_ring(enemy.global_position, 14.0, 74.0 if enemy.is_boss else 48.0, Color(0.48, 0.94, 1.0, 0.85), 0.28)
	_spawn_burst(enemy.global_position, Vector2.ZERO, MtPalette.GOLD if enemy.is_boss else Color(0.55, 0.94, 1.0), 16 if enemy.is_boss else 10)
	if player != null:
		player.shake_camera(7.5 if enemy.is_boss else 3.8, 0.18)

	var res: Dictionary = api.rt_kill_monster(enemy.monster_id, enemy.origin_cell.x, enemy.origin_cell.y)
	var gold_g: int = int(res.get("gold_gain", 0))
	var exp_g: int = int(res.get("exp_gain", 0))
	_spawn_popup("+%d金 +%d经验" % [gold_g, exp_g], enemy.global_position + Vector2(0.0, -28.0), MtPalette.GOLD, 18)

	if int(res.get("levels_gained", 0)) > 0:
		sfx_requested.emit("levelup")
		combat_notice.emit("升级！属性提升", MtPalette.GOLD)
		_spawn_ring(player.global_position, 20.0, 120.0, MtPalette.GOLD, 0.45)

	var mat_drop: Variant = res.get("material_drop", null)
	if mat_drop is Dictionary and not (mat_drop as Dictionary).is_empty():
		combat_notice.emit("掉落升阶圣物！已收进道具袋", Color(0.76, 0.56, 1.0))
		book_changed.emit()

	_emit_stats_from_result(res)
	_enemies.erase(enemy)
	enemy.queue_free()


func _activate_pickup_or_station(rec: Dictionary) -> void:
	if api == null:
		return
	var res: Dictionary
	var grant_id: int = int(rec.get("grant_item_id", 0))
	if grant_id > 0:
		res = api.rt_grant_item(grant_id, 1)
	else:
		var cell: Vector2i = rec["cell"]
		res = api.rt_interact_cell(cell.x, cell.y)
	var t: String = String(res.get("type", "none"))
	var ok: bool = bool(res.get("ok", false))
	var logs: Array = res.get("log", [])
	var msg: String = String(logs.back()) if not logs.is_empty() else ""

	match t:
		"pickup", "bag_moved", "chest":
			sfx_requested.emit("pickup")
			_spawn_ring(rec["pos"], 10.0, 44.0, MtPalette.GOLD, 0.25)
			if not msg.is_empty():
				combat_notice.emit(msg, MtPalette.GOLD)
			_remove_world_item(rec)
			_emit_stats_from_result(res)
			book_changed.emit()
			refresh_book_loadout()
		"bag_full":
			sfx_requested.emit("bagfull")
			if not msg.is_empty():
				combat_notice.emit(msg, MtPalette.DANGER)
		"door":
			sfx_requested.emit("door")
			if not msg.is_empty():
				combat_notice.emit(msg, MtPalette.ACCENT)
			_remove_world_item(rec)
			_emit_stats_from_result(res)
		"door_locked", "boss_locked", "blocked":
			sfx_requested.emit("locked")
			if not msg.is_empty():
				combat_notice.emit(msg, MtPalette.DANGER)
		"mechanism":
			sfx_requested.emit("door")
			if not msg.is_empty():
				combat_notice.emit(msg, MtPalette.ACCENT)
			var mtype: int = int(rec.get("type", 0))
			if mtype >= 38 and mtype <= 40:
				_remove_world_item(rec)
			_emit_stats_from_result(res)
		"shop_open":
			sfx_requested.emit("npc")
			shop_requested.emit(res.get("shop", api.get_shop_info()))
		"npc":
			sfx_requested.emit("npc")
			npc_requested.emit(String(res.get("text", msg)))
		"stairs":
			sfx_requested.emit("stairs")
			_emit_stats_from_result(res)
			floor_changed.emit(int(api.get_floor()))
			rebuild_current_floor()
		"victory":
			sfx_requested.emit("levelup")
			set_combat_paused(true)
			_emit_stats_from_result(res)
			victory_reached.emit()
		_:
			if ok:
				_emit_stats_from_result(res)


func _remove_world_item(rec: Dictionary) -> void:
	var node: Variant = rec.get("node", null)
	if node is Node and is_instance_valid(node):
		(node as Node).queue_free()
	_pickups.erase(rec)
	if _nearby_station == rec:
		_nearby_station = {}


func _emit_stats_from_result(res: Dictionary) -> void:
	var st: Variant = res.get("stats", null)
	var final_stats: Dictionary = st if (st is Dictionary and not (st as Dictionary).is_empty()) else api.get_stats()
	if player != null:
		player.update_stats(final_stats)
	stats_changed.emit(final_stats)


# ================================================================ 世界空间特效与拾取物绘制

func _draw_world_fx(canvas: Node2D) -> void:
	# 1) 绘制地面拾取物与交互站点（带深海光晕与浮动）
	for rec in _pickups:
		var node: Variant = rec.get("node", null)
		if not (node is Node2D) or not is_instance_valid(node):
			continue
		var pos: Vector2 = (node as Node2D).global_position
		var is_station: bool = bool(rec["is_station"])
		var bob: float = sin(_ambient_t * 3.0 + float(rec["bob_phase"])) * (2.0 if is_station else 4.0)
		var t: int = int(rec["type"])
		var glow_col := Color(0.45, 0.92, 1.0, 0.28)
		if t == 2 or t == 20:
			glow_col = Color(1.0, 0.84, 0.36, 0.36)
		elif t == 17:
			glow_col = Color(0.95, 0.76, 0.32, 0.34)
		elif t == 21:
			glow_col = Color(1.0, 0.80, 0.30, 0.36)

		var r: float = 34.0 if is_station else 24.0
		canvas.draw_circle(pos + Vector2(0.0, 12.0), r * 0.95, Color(0.01, 0.05, 0.09, 0.36))
		canvas.draw_circle(pos, r, glow_col)
		if is_station:
			canvas.draw_arc(pos, r + 4.0 + sin(_ambient_t * 3.5) * 2.5, 0.0, TAU, 28,
				Color(glow_col.r, glow_col.g, glow_col.b, 0.72), 2.2, true)

		var tex: Texture2D = SpriteLib.tex(String(rec["sprite"]))
		var sz: float = 68.0 if is_station else 52.0
		if tex != null:
			canvas.draw_texture_rect(tex, Rect2(pos + Vector2(-sz * 0.5, -sz * 0.5 + bob), Vector2(sz, sz)), false)
		else:
			canvas.draw_circle(pos + Vector2(0.0, bob), sz * 0.32, MtPalette.GOLD)

		if is_station and _font != null:
			var lbl: String = String(rec["name"])
			if not lbl.is_empty():
				var tw: float = _font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
				canvas.draw_string(_font, pos + Vector2(-tw * 0.5, r + 20.0), lbl,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.88, 0.96, 1.0, 0.85))

	# 2) 靠近站点时的浮动 [E] 交互提示
	if not _nearby_station.is_empty() and _font != null:
		var spos: Vector2 = _nearby_station["pos"]
		var prompt: String = "[E] %s" % String(_nearby_station.get("name", "交互"))
		var pw: float = _font.get_string_size(prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var pill := Rect2(spos + Vector2(-pw * 0.5 - 12.0, -68.0), Vector2(pw + 24.0, 28.0))
		canvas.draw_rect(pill, Color(0.04, 0.14, 0.22, 0.92), true)
		canvas.draw_rect(pill, MtPalette.ACCENT, false, 1.6)
		canvas.draw_string(_font, pill.position + Vector2(12.0, 20.0), prompt,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.95, 0.99, 1.0, 1.0))

	# 3) 自动索敌目标锁定圈
	if player != null and (player.fire_held or player.auto_fire_toggle):
		var target: Node2D = player.locked_target()
		if target != null and is_instance_valid(target):
			var r_lock: float = 40.0 + sin(_ambient_t * 9.0) * 3.0
			canvas.draw_arc(target.global_position, r_lock, 0.0, TAU, 28,
				Color(0.45, 0.95, 1.0, 0.72), 2.2, true)

	# 4) 漂浮深海微光浮游粒子
	for pk in _plankton:
		var a: float = 0.16 + 0.16 * (0.5 + 0.5 * sin(_ambient_t * 2.4 + float(pk["phase"])))
		canvas.draw_circle(pk["pos"], float(pk["r"]), Color(0.55, 0.94, 1.0, a))

	# 5) 冲击波与光环 + 连锁闪电电弧
	for ring in _rings:
		var k: float = clampf(float(ring["t"]) / maxf(0.01, float(ring["dur"])), 0.0, 1.0)
		var r: float = lerpf(float(ring["r0"]), float(ring["r1"]), k)
		var col: Color = ring["col"]
		canvas.draw_arc(ring["pos"], r, 0.0, TAU, 32, Color(col.r, col.g, col.b, col.a * (1.0 - k)), 3.2 * (1.0 - k * 0.5), true)

	for b in _bolts:
		var k: float = clampf(float(b["t"]) / maxf(0.01, float(b["dur"])), 0.0, 1.0)
		var a: Vector2 = b["a"]
		var bp: Vector2 = b["b"]
		var mid1: Vector2 = a.lerp(bp, 0.35) + (bp - a).orthogonal().normalized() * 16.0
		var mid2: Vector2 = a.lerp(bp, 0.68) - (bp - a).orthogonal().normalized() * 14.0
		var pts := PackedVector2Array([a, mid1, mid2, bp])
		canvas.draw_polyline(pts, Color(0.84, 0.58, 1.0, 0.55 * (1.0 - k)), 8.0, true)
		canvas.draw_polyline(pts, Color(1.0, 0.96, 0.58, 0.98 * (1.0 - k)), 3.2, true)

	# 6) 击中/击杀/冲刺爆发粒子
	for pt in _particles:
		var k: float = clampf(float(pt["t"]) / maxf(0.01, float(pt["dur"])), 0.0, 1.0)
		var col: Color = pt["col"]
		canvas.draw_circle(pt["pos"], float(pt["r"]) * (1.0 - k * 0.65), Color(col.r, col.g, col.b, col.a * (1.0 - k)))

	# 7) 飘字伤害/治疗/奖励
	if _font != null:
		for pop in _popups:
			var k: float = clampf(float(pop["t"]) / maxf(0.01, float(pop["dur"])), 0.0, 1.0)
			var col: Color = pop["col"]
			var fs: int = int(pop["size"])
			var txt: String = String(pop["text"])
			var tw: float = _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var p: Vector2 = (pop["pos"] as Vector2) + Vector2(-tw * 0.5, 0.0)
			var alpha: float = 1.0 - k * k
			canvas.draw_string(_font, p + Vector2(1.5, 1.5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.0, 0.0, 0.0, 0.72 * alpha))
			canvas.draw_string(_font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col.r, col.g, col.b, alpha))


func _spawn_popup(text: String, pos: Vector2, color: Color, size: int = 20) -> void:
	_popups.append({
		"text": text,
		"pos": pos,
		"col": color,
		"size": size,
		"t": 0.0,
		"dur": 0.78,
	})


func _spawn_ring(pos: Vector2, r0: float, r1: float, color: Color, dur: float = 0.28) -> void:
	_rings.append({
		"pos": pos,
		"r0": r0,
		"r1": r1,
		"col": color,
		"t": 0.0,
		"dur": dur,
	})


func _spawn_burst(pos: Vector2, base_vel: Vector2, color: Color, count: int = 10) -> void:
	for _i in range(count):
		var v: Vector2 = base_vel + Vector2.RIGHT.rotated(randf() * TAU) * randf_range(55.0, 195.0)
		_particles.append({
			"pos": pos,
			"vel": v,
			"r": randf_range(2.6, 5.4),
			"col": color,
			"t": 0.0,
			"dur": randf_range(0.24, 0.48),
		})
