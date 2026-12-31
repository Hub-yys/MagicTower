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
signal boss_entrance(banner: String, color: Color)
signal sigil_awakened()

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
## Phase3 首批：命运门事件（每层红/黑/黄各一扇，可自选是否互动）
var _fate_doors: Array = []
var _nearby_fate: Dictionary = {}
var _fate_clues: int = 0       ## 黄色线索门取得的记忆残片
var _abyss_contract: int = 0   ## 开启黑色未知门累积的深渊契约层数
var _trial_active: bool = false ## 蓝·潮汐试炼进行中（30 秒存活挑战）
var _trial_time: float = 30.0
const TRIAL_DURATION := 30.0
var _trial_wave: int = 0
var _trial_wave_cd: float = 0.0
const TRIAL_WAVE_TOTAL := 3
const TRIAL_WAVE_INTERVAL := 9.0
## Phase4：Boss 层先进入安全整备阶段，Boss 延迟等待玩家通过整备点主动开战。
var _pending_bosses: Array = []
var _prep_rec: Dictionary = {}
var _boss_started: bool = false
var _boss_arena_active: bool = false
var _story_chapter_seen: int = 0
## Phase3：普通层按 1~3 个连续房间推进；实体分批生成，清空当前房后才能开启下一房。
var _room_total: int = 1
var _room_index: int = 0
var _room_gate_rec: Dictionary = {}
var _elite_gate_rec: Dictionary = {}
var _elite_gate_cell: Vector2i = Vector2i(-1, -1)
var _elite_next_room: bool = false
var _deferred_rooms: Array = []

## 世界空间飘字与粒子特效
var _popups: Array = []
var _rings: Array = []
var _bolts: Array = [] ## 连锁闪电电弧 [{a: Vector2, b: Vector2, t: float, dur: float}]
var _particles: Array = []
var _plankton: Array = []
var _ambient_t: float = 0.0
var _font: Font = null
var _hud_layer: CanvasLayer = null
var _hud_control: Control = null


## 世界空间特效渲染层（挂在所有实体之上）
class ArenaFxOverlay extends Node2D:
	var host: Arena2D = null

	func _draw() -> void:
		if host != null:
			host._draw_world_fx(self)


## Phase3：屏幕空间小地图 / 探索进度 HUD（不受 Camera2D 平移影响）
class ArenaHud extends Control:
	var host: Arena2D = null
	func _draw() -> void:
		if host != null:
			host._draw_hud(self)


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

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "ArenaHudLayer"
	_hud_layer.layer = 40
	add_child(_hud_layer)
	_hud_control = ArenaHud.new()
	_hud_control.name = "MinimapProgressHud"
	_hud_control.host = self
	_hud_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_control.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_layer.add_child(_hud_control)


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
	if not _paused and not _nearby_fate.is_empty():
		_activate_fate_door(_nearby_fate)
		return true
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
	_pending_bosses.clear()
	_prep_rec = {}
	_boss_started = false
	_boss_arena_active = false
	_room_total = 1
	_room_index = 0
	_room_gate_rec = {}
	_elite_gate_rec = {}
	_elite_gate_cell = Vector2i(-1, -1)
	_elite_next_room = false
	_deferred_rooms = []

	var stats: Dictionary = api.get_stats()
	_floor_no = int(api.get_floor())
	# normalize_stats 是白名单、不含 chapter；章节必须问 get_level_info()（C++ 权威）。
	_chapter = clampi(int(api.get_level_info().get("chapter", 1)), 1, 6)
	var prev_story_chapter: int = _story_chapter_seen
	_story_chapter_seen = _chapter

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
	_spawn_fate_doors(spawn_cell)
	# 首次进入一个此前未展示的新章节：弹出该章主线对话（C++ get_chapter_story）。
	# 新开局的第1章不打断战斗教学；只有真正跨章时触发。
	if prev_story_chapter != 0 and prev_story_chapter != _chapter and api.has_method("get_chapter_story"):
		var story: Dictionary = api.get_chapter_story(_chapter)
		if not story.is_empty():
			npc_requested.emit("【%s】%s" % [String(story.get("speaker", "沧翁")), String(story.get("text", ""))])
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


func _generate_room_layout(floor_no: int, room_salt: int = 0) -> void:
	_walls.clear()
	for y in range(ARENA_H):
		var row: Array = []
		for x in range(ARENA_W):
			var border: bool = (x == 0 or y == 0 or x == ARENA_W - 1 or y == ARENA_H - 1)
			row.append(border)
		_walls.append(row)

	var rng := RandomNumberGenerator.new()
	rng.seed = int(floor_no) * 7919 + 1337 + int(room_salt) * 104729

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
			var h: int = abs((x * 374761393 + y * 668265263) ^ (_floor_no * 1274126177) ^ (_room_index * 83492791))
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
	var has_boss_floor: bool = bool(api.get_level_info().get("has_boss", false))
	_room_total = 1 if has_boss_floor else (1 + ((_floor_no - 1) % 3))
	_deferred_rooms = []
	for _ri in range(_room_total):
		_deferred_rooms.append({"monsters": [], "stations": []})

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
					if bool(mdef.get("is_boss", false)):
						# Boss 不在开局混战里出现：先整备，再通过战前整备点开启 Boss 战。
						_pending_bosses.append({"def": mdef, "cell": Vector2i(gx, gy)})
					else:
						monsters_to_spawn.append({"def": mdef, "cell": Vector2i(gx, gy)})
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
		# 普通多房间层的楼梯/出口只在最终房间出现；其余站点留在前厅。
		if _room_total > 1 and (t == 2 or t == 20):
			(_deferred_rooms[_room_total - 1] as Dictionary)["stations"].append({
				"arena_cell": target_cell, "cpp_cell": st["cell"], "info": st["info"],
			})
		else:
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
	var mon_per_room: int = maxi(1, int(ceil(float(monsters_to_spawn.size()) / float(maxi(1, _room_total)))))
	for mi in range(monsters_to_spawn.size()):
		var entry: Dictionary = monsters_to_spawn[mi]
		var mdef: Dictionary = entry["def"]
		var is_boss: bool = bool(mdef.get("is_boss", false))
		var acell: Vector2i
		if is_boss:
			acell = _find_free_cell_near(Vector2i(ARENA_W - 6, ARENA_H / 2), used_cells)
		else:
			acell = _find_random_free_cell(rng, used_cells, 8, ARENA_W - 3, 2, ARENA_H - 3, spawn_px, 420.0)
		used_cells[acell] = true
		var target_room: int = 0 if _room_total <= 1 else mini(_room_total - 1, mi / mon_per_room)
		if target_room == 0:
			_spawn_enemy(acell, entry["cell"], mdef)
		else:
			(_deferred_rooms[target_room] as Dictionary)["monsters"].append({
				"arena_cell": acell, "cpp_cell": entry["cell"], "def": mdef,
			})
	if not _pending_bosses.is_empty():
		_spawn_boss_prep_station(spawn_cell, used_cells)
	if _room_total > 1:
		_spawn_room_gate(used_cells)


func _spawn_boss_prep_station(spawn_cell: Vector2i, used_cells: Dictionary) -> void:
	var cell: Vector2i = _find_free_cell_near(spawn_cell + Vector2i(3, -2), used_cells)
	used_cells[cell] = true
	_prep_rec = {
		"node": null, "pos": _cell_center(cell), "cell": Vector2i(-1, -1), "type": 299,
		"sprite": "chest", "name": "战前整备 · 开启首领战", "is_station": true,
		"prep_gate": true, "used": false, "bob_phase": 0.0,
	}
	_pickups.append(_prep_rec)


func _spawn_room_gate(used_cells: Dictionary = {}, reuse_cell: Vector2i = Vector2i(-1, -1)) -> void:
	var cell: Vector2i = reuse_cell
	if cell.x < 0:
		cell = _find_free_cell_near(Vector2i(ARENA_W - 7, ARENA_H / 2), used_cells)
		if used_cells != null:
			used_cells[cell] = true
	_room_gate_rec = {
		"node": null, "pos": _cell_center(cell), "cell": Vector2i(-1, -1), "type": 298,
		"sprite": "chest", "name": "探索前方房间 · 清空当前房间后进入", "is_station": true,
		"room_gate": true, "used": false, "bob_phase": 0.0,
	}
	_pickups.append(_room_gate_rec)
	# Phase3 分支：每个非终房额外提供「精英猎杀门」，玩家可自选高风险强化下一房。
	var ec: Vector2i = _elite_gate_cell
	if ec.x < 0:
		ec = _find_free_cell_near(Vector2i(ARENA_W - 7, ARENA_H / 2 + 3), used_cells)
	else:
		ec = _find_free_cell_near(ec, {cell: true})
	if ec == cell:
		ec = _find_free_cell_near(cell + Vector2i(0, 2), {cell: true})
	_elite_gate_cell = ec
	used_cells[ec] = true
	_elite_gate_rec = {
		"node": null, "pos": _cell_center(ec), "cell": Vector2i(-1, -1), "type": 297,
		"sprite": "chest", "name": "精英猎杀门 · 下一房敌人+35%HP/+25%攻，额外奖励", "is_station": true,
		"room_gate": true, "elite_gate": true, "used": false, "bob_phase": 1.7,
	}
	_pickups.append(_elite_gate_rec)


func _try_advance_room(rec: Dictionary) -> void:
	if _room_index >= _room_total - 1 or rec.get("used", false):
		return
	if not _get_live_enemies().is_empty():
		combat_notice.emit("前方房门被潮压封住：先清空当前房间的 %d 只敌人。" % _get_live_enemies().size(), Color(1.0, 0.62, 0.42))
		sfx_requested.emit("locked")
		return
	var keep_cell: Vector2i = Vector2i(int(rec["pos"].x / float(TILE_PX)), int(rec["pos"].y / float(TILE_PX)))
	var was_elite: bool = bool(rec.get("elite_gate", false))
	var elite_cell_keep: Vector2i = _elite_gate_cell
	for gate in [_room_gate_rec, _elite_gate_rec]:
		if not (gate as Dictionary).is_empty() and not bool((gate as Dictionary).get("used", false)):
			(gate as Dictionary)["used"] = true
			_remove_world_item(gate)
	_elite_gate_rec = {}
	_elite_gate_cell = elite_cell_keep
	_elite_next_room = was_elite
	_room_index += 1
	var bucket: Dictionary = _deferred_rooms[_room_index]
	# 每个后续房间用不同种子重排礁石地形，同时保护所有待生成实体、剩余拾取物、
	# 命运门、玩家脚下的格子，并清出 3×3 安全落点，避免被新墙体卡住。
	var protected: Dictionary = {keep_cell: true}
	for m in bucket.get("monsters", []):
		protected[m["arena_cell"]] = true
	for st in bucket.get("stations", []):
		protected[st["arena_cell"]] = true
	for recp in _pickups:
		if recp.has("pos"):
			var pcell: Vector2i = Vector2i(clampi(int(recp["pos"].x / float(TILE_PX)), 1, ARENA_W - 2),
				clampi(int(recp["pos"].y / float(TILE_PX)), 1, ARENA_H - 2))
			protected[pcell] = true
	for fd in _fate_doors:
		protected[fd["cell"]] = true
	if player != null:
		protected[Vector2i(clampi(int(player.global_position.x / float(TILE_PX)), 1, ARENA_W - 2),
			clampi(int(player.global_position.y / float(TILE_PX)), 1, ARENA_H - 2))] = true
	_generate_room_layout(_floor_no, _room_index)
	for pc in protected.keys():
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var nx: int = clampi((pc as Vector2i).x + dx, 1, ARENA_W - 2)
				var ny: int = clampi((pc as Vector2i).y + dy, 1, ARENA_H - 2)
				_walls[ny][nx] = false
	_paint_tilemap()
	for m in bucket.get("monsters", []):
		var md: Dictionary = m["def"]
		if was_elite:
			md = (md as Dictionary).duplicate(true)
			md["hp"] = int(float(md.get("hp", 1)) * 1.35)
			md["atk"] = int(float(md.get("atk", 1)) * 1.25)
			md["name"] = "精英·" + String(md.get("name", "深海魔物"))
		_spawn_enemy(m["arena_cell"], m["cpp_cell"], md)
	for st in bucket.get("stations", []):
		_spawn_world_item(st["arena_cell"], st["cpp_cell"], st["info"], true)
	bucket["monsters"] = []
	bucket["stations"] = []
	if _room_index < _room_total - 1:
		_spawn_room_gate({}, keep_cell)
	else:
		_room_gate_rec = {}
		_elite_gate_rec = {}
	if was_elite:
		api.rt_grant_item(14, 1)
		book_changed.emit()
		_spawn_popup("精英猎杀奖励：鎏金珊瑚 ×1", player.global_position + Vector2(0, -74), Color(1.0, 0.80, 0.34), 22)
	_spawn_ring(player.global_position if player != null else _cell_center(keep_cell), 20.0, 180.0, Color(0.48, 0.94, 0.90), 0.5)
	sfx_requested.emit("stairs")
	combat_notice.emit("进入第 %d / %d 个房间：地形已重排，%s敌人已现身。" % [_room_index + 1, _room_total, "精英强化的" if was_elite else "新的"], Color(0.56, 0.94, 1.0))


func _start_deferred_boss_battle(rec: Dictionary) -> void:
	if _boss_started or _pending_bosses.is_empty():
		return
	_boss_started = true
	var boss_title: String = String((_pending_bosses[0]["def"] as Dictionary).get("name", "深渊首领"))
	rec["used"] = true
	_remove_world_item(rec)
	_reshape_boss_arena()
	var used: Dictionary = {}
	for entry in _pending_bosses:
		var c: Vector2i = _find_free_cell_near(Vector2i(ARENA_W - 6, ARENA_H / 2), used)
		used[c] = true
		_spawn_enemy(c, entry["cell"], entry["def"])
	_pending_bosses.clear()
	_spawn_ring(_cell_center(Vector2i(ARENA_W - 6, ARENA_H / 2)), 30.0, 380.0, Color(1.0, 0.34, 0.32), 0.72)
	_spawn_popup("深渊首领 · 降临！", _cell_center(Vector2i(ARENA_W - 7, ARENA_H / 2)), Color(1.0, 0.46, 0.36), 30)
	if player != null:
		player.shake_camera(10.0, 0.35)
	sfx_requested.emit("levelup")
	combat_notice.emit("战前整备结束，首领现身！击败它才能开启上层通道。", Color(1.0, 0.50, 0.40))
	boss_entrance.emit("深渊首领 · %s  [第1/3阶段]" % boss_title, Color(1.0, 0.56, 0.34))


## Boss 独立斗兽场布局：移除普通房间的随机礁石群，清出对称的中央走位区，
## 仅保留四根仪式立柱作为掩体；重绘 TileMapLayer，物理碰撞同步更新。
func _reshape_boss_arena() -> void:
	_boss_arena_active = true
	var protected: Dictionary = {}
	if player != null:
		protected[Vector2i(int(player.global_position.x / float(TILE_PX)), int(player.global_position.y / float(TILE_PX)))] = true
	for d in _fate_doors:
		protected[d["cell"]] = true
	for y in range(ARENA_H):
		for x in range(ARENA_W):
			_walls[y][x] = (x == 0 or y == 0 or x == ARENA_W - 1 or y == ARENA_H - 1)
	for p in [Vector2i(6, 4), Vector2i(ARENA_W - 7, 4), Vector2i(6, ARENA_H - 5), Vector2i(ARENA_W - 7, ARENA_H - 5)]:
		if not protected.has(p):
			_walls[p.y][p.x] = true
	_paint_tilemap()
	_spawn_ring(_cell_center(Vector2i(ARENA_W / 2, ARENA_H / 2)), 40.0, 720.0, Color(1.0, 0.66, 0.40, 0.72), 0.75)
	if player != null:
		player.shake_camera(6.0, 0.26)
	combat_notice.emit("斗兽场重排：中央走位区已清空，四根仪式立柱可作掩体。", Color(1.0, 0.78, 0.52))


func _spawn_enemy(arena_cell: Vector2i, cpp_cell: Vector2i, mdef: Dictionary) -> void:
	var e: EnemyActor = EnemyActor.new()
	e.setup_from_def(mdef, cpp_cell, player, Callable(self, "_get_live_enemies"))
	e.global_position = _cell_center(arena_cell)
	e.combat_speed_mult = _combat_speed_mult
	e.died.connect(_on_enemy_died)
	e.melee_strike_landed.connect(_on_enemy_melee_strike)
	e.projectile_fired.connect(_on_enemy_projectile_fired)
	e.boss_phase_changed.connect(_on_boss_phase_changed)
	e.summon_requested.connect(_on_enemy_summon_requested)
	e.support_cast.connect(_on_enemy_support_cast)
	_entities_root.add_child(e)
	_enemies.append(e)


func _on_boss_phase_changed(enemy: EnemyActor, phase: int) -> void:
	var col: Color = Color(1.0, 0.53, 0.32) if phase == 2 else Color(1.0, 0.30, 0.56)
	var extra: String = ""
	# 部分首领的专属阶段能力（在通用弹幕强化之外）
	match enemy.monster_id:
		58: # 潮汐守卫：每阶段潮汐怒涛，加速出手
			enemy.grant_support(0, 5.0 + float(phase))
			extra = " 潮汐怒涛：首领攻势加速！"
			_spawn_popup("潮汐怒涛 +急速", enemy.global_position + Vector2(0, -104), Color(0.48, 0.90, 1.0), 20)
		61: # 珊瑚巨像：每阶段长出更厚的活体珊瑚盾
			enemy.grant_support(int(float(enemy.max_hp) * 0.14 * float(phase)), 0.0)
			extra = " 活体珊瑚甲盾生成！"
			_spawn_popup("珊瑚甲盾 +%d" % enemy.shield, enemy.global_position + Vector2(0, -104), Color(1.0, 0.62, 0.68), 20)
		70, 71: # 潮汐双子·涨/落：狂潮加速
			enemy.grant_support(int(float(enemy.max_hp) * 0.08 * float(phase)), 5.5)
			extra = " 双子潮涌：急速与潮盾加身！"
			_spawn_popup("潮涌护盾 +急速", enemy.global_position + Vector2(0, -104), Color(0.48, 0.84, 1.0), 20)
		64: # 幽灵船长：相位幽魂甲板护盾
			enemy.grant_support(int(float(enemy.max_hp) * 0.10 * float(phase)), 0.0)
			extra = " 幽灵船长展开幽魂甲板：吸收伤害！"
			_spawn_popup("幽魂甲板 +%d" % enemy.shield, enemy.global_position + Vector2(0, -104), Color(0.64, 0.90, 1.0), 20)
		75: # 鲸骨王：不灭骨盾 + 战场加速
			enemy.grant_support(int(float(enemy.max_hp) * 0.11 * float(phase)), 3.5)
			extra = " 鲸骨不灭：骨盾再生、攻速提升！"
			_spawn_popup("鲸骨不灭", enemy.global_position + Vector2(0, -104), Color(0.82, 0.96, 1.0), 20)
		59, 63, 65, 72: # 甲壳/守卫型小Boss：阶段甲盾
			enemy.grant_support(int(float(enemy.max_hp) * 0.09 * float(phase)), 0.0)
			extra = " %s 硬化甲壳：护盾再生！" % enemy.monster_name
			_spawn_popup("硬化甲壳 +%d" % enemy.shield, enemy.global_position + Vector2(0, -104), Color(0.96, 0.72, 0.48), 19)
		66, 69, 74: # 潜伏者/督军/猎手型小Boss：阶段疾潮
			enemy.grant_support(0, 4.0 + float(phase))
			extra = " %s 进入疾潮：出手加速！" % enemy.monster_name
			_spawn_popup("疾潮 +急速", enemy.global_position + Vector2(0, -104), Color(0.56, 0.88, 1.0), 19)
		67, 73: # 触须/祭司型小Boss：阶段唤灵
			enemy.grant_support(int(float(enemy.max_hp) * 0.06 * float(phase)), 2.5)
			enemy.emit_signal("summon_requested", enemy)
			extra = " %s 吹响唤灵号角：眷属现身！" % enemy.monster_name
			_spawn_popup("唤灵 + 潮盾", enemy.global_position + Vector2(0, -104), Color(0.84, 0.66, 1.0), 19)
		68: # 熔岩海葵：灼热甲膜 + 急速
			enemy.grant_support(int(float(enemy.max_hp) * 0.08 * float(phase)), 3.0)
			extra = " 熔岩海葵沸腾：灼热甲膜与急速！"
			_spawn_popup("熔岩沸腾", enemy.global_position + Vector2(0, -104), Color(1.0, 0.58, 0.30), 19)
		76, 77, 78, 79, 80: # 海皇近卫：奇数盾 / 偶数疾潮
			if enemy.monster_id % 2 == 0:
				enemy.grant_support(int(float(enemy.max_hp) * 0.07 * float(phase)), 0.0)
				extra = " 海皇近卫结阵：阶段甲盾生成！"
			else:
				enemy.grant_support(0, 3.5 + float(phase))
				extra = " 海皇近卫突击：阶段急速提升！"
			_spawn_popup("海皇近卫强化", enemy.global_position + Vector2(0, -104), Color(0.72, 0.90, 1.0), 19)
		81: # 最终首领：第3阶段额外展示寒潮副环预告
			if phase >= 3:
				extra = " 寒潮副环觉醒——注意交错弹幕！"
	_spawn_ring(enemy.global_position, 28.0, 236.0, col, 0.62)
	_spawn_popup("BOSS 第 %d 阶段 · 黑潮狂化！" % phase, enemy.global_position + Vector2(0, -82), col, 26)
	player.shake_camera(8.0 + phase * 2.0, 0.24)
	sfx_requested.emit("levelup")
	combat_notice.emit("%s 进入第 %d 阶段：弹幕数量与出手频率提升！%s" % [enemy.monster_name, phase, extra], col)


func _on_enemy_support_cast(enemy: EnemyActor) -> void:
	_spawn_ring(enemy.global_position, 20.0, 190.0, Color(0.42, 0.88, 1.0, 0.82), 0.46)
	_spawn_popup("守护祷歌：友军护盾+急速", enemy.global_position + Vector2(0, -64), Color(0.56, 0.92, 1.0), 17)
	sfx_requested.emit("npc")


func _on_enemy_summon_requested(owner: EnemyActor) -> void:
	if not is_instance_valid(owner) or not owner.is_alive():
		return
	if _get_live_enemies().size() >= 20:
		return
	var ocell: Vector2i = Vector2i(clampi(int(owner.global_position.x / float(TILE_PX)), 1, ARENA_W - 2),
		clampi(int(owner.global_position.y / float(TILE_PX)), 1, ARENA_H - 2))
	var used: Dictionary = {}
	var offsets: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for i in range(2):
		var c: Vector2i = ocell + offsets[(i + randi() % 2) % offsets.size()]
		c = _find_free_cell_near(c, used)
		used[c] = true
		var def: Dictionary = {
			"id": 0, "name": "唤灵小水母", "sprite": "m00",
			"hp": maxi(24, int(float(owner.max_hp) * 0.12)),
			"atk": maxi(8, int(float(owner.atk) * 0.35)), "def": 0, "gold": 2, "exp": 2,
			"is_boss": false, "speed": 1.05, "accuracy": 102, "evasion": 8,
		}
		_spawn_enemy(c, Vector2i(-1, -1), def)
	_spawn_ring(owner.global_position, 18.0, 126.0, Color(0.74, 0.52, 1.0, 0.88), 0.42)
	_spawn_popup("唤灵！召唤 2 只小水母", owner.global_position + Vector2(0, -66), Color(0.84, 0.72, 1.0), 18)
	sfx_requested.emit("npc")


## Phase3 蓝门试炼波次：每波 3 只潮汐幻影，从场边不同方向压入。
func _spawn_trial_wave(wave: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x51F0 + _floor_no * 131 + wave * 977
	var anchors: Array = [Vector2i(16, 3), Vector2i(17, 8), Vector2i(16, 13), Vector2i(12, 3),
		Vector2i(12, 13), Vector2i(19, 5), Vector2i(19, 11)]
	var used: Dictionary = {}
	for i in range(3):
		var pref: Vector2i = anchors[(wave * 2 + i + rng.randi_range(0, 2)) % anchors.size()]
		var c: Vector2i = _find_free_cell_near(pref, used)
		used[c] = true
		var def: Dictionary = {
			"id": 0, "name": "潮汐试炼幻影", "sprite": "m00",
			"hp": 64 + wave * 38 + _floor_no * 6,
			"atk": 13 + wave * 7 + _floor_no * 2, "def": 0, "gold": 0, "exp": 0,
			"is_boss": false, "speed": 1.05 + wave * 0.05, "accuracy": 102, "evasion": 6,
		}
		_spawn_enemy(c, Vector2i(-1, -1), def)
		_spawn_ring(_cell_center(c), 16.0, 86.0, Color(0.40, 0.86, 1.0, 0.82), 0.36)
	_spawn_popup("第 %d / 3 波 · 潮汐幻影来袭！" % wave, _cell_center(Vector2i(15, 8)),
		Color(0.56, 0.92, 1.0), 22)
	sfx_requested.emit("npc")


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
	if _trial_active and not _paused:
		_trial_time = maxf(0.0, _trial_time - delta)
		_trial_wave_cd -= delta
		if _trial_wave_cd <= 0.0 and _trial_wave < TRIAL_WAVE_TOTAL and _trial_time > 0.0:
			_trial_wave += 1
			_trial_wave_cd = TRIAL_WAVE_INTERVAL
			_spawn_trial_wave(_trial_wave)
			combat_notice.emit("潮汐试炼 · 第 %d / %d 波来袭！" % [_trial_wave, TRIAL_WAVE_TOTAL], Color(0.50, 0.88, 1.0))
		if _trial_time <= 0.0:
			_trial_active = false
			for door in _fate_doors:
				if String(door.get("kind", "")) == "blue" and not bool(door.get("used", false)):
					door["used"] = true
					if api.has_method("fate_mark_used"):
						api.fate_mark_used(_floor_no, int(door["id"]))
					api.rt_grant_item(14, 1)
					api.rt_grant_item(14, 1)
					var done_msg: String = "潮汐试炼完成：承受住了 30 秒潮压，获得「鎏金珊瑚×2」。"
					_fate_door_feedback(door, done_msg, door["color"])
					combat_notice.emit(done_msg, door["color"])
					break

	# 检测玩家是否靠近交互站点（商店/NPC/楼梯/门/机关）
	_nearby_station = {}
	_nearby_fate = {}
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
		# 未使用的命运门优先于普通站点显示 E 交互
		for door in _fate_doors:
			if bool(door.get("used", false)):
				continue
			var dd: float = (door["pos"] as Vector2).distance_to(player.global_position)
			if dd < 108.0 and (not bool(_nearby_fate.is_empty()) or dd < float(_nearby_fate.get("_near_d", 999.0))):
				door["_near_d"] = dd
				_nearby_fate = door

	if _fx_overlay != null:
		_fx_overlay.queue_redraw()
	if _hud_control != null:
		_hud_control.queue_redraw()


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
	if bool(rec.get("room_gate", false)):
		_try_advance_room(rec)
		return
	if bool(rec.get("prep_gate", false)):
		_start_deferred_boss_battle(rec)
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

## Phase3 首批：在出生广场周围布置红/黑/黄三扇命运门。位置避开墙体与已有站点。
func _spawn_fate_doors(spawn_cell: Vector2i) -> void:
	_fate_doors.clear()
	_nearby_fate = {}
	_trial_active = false
	_trial_time = TRIAL_DURATION
	_trial_wave = 0
	_trial_wave_cd = 0.0
	var saved_mask: int = 0
	if api != null and api.has_method("get_fate_progress"):
		var fp: Dictionary = api.get_fate_progress()
		_fate_clues = int(fp.get("clues", _fate_clues))
		_abyss_contract = int(fp.get("abyss_contract", _abyss_contract))
		saved_mask = int(fp.get("used_mask", 0))
	var used: Dictionary = {}
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			used[spawn_cell + Vector2i(dx, dy)] = true
	var defs: Array = [
		{"id": 0, "kind": "red", "title": "血潮门", "sub": "极危 · 高额回报", "color": Color(1.0, 0.30, 0.32), "cell": Vector2i(2, 3)},
		{"id": 1, "kind": "black", "title": "未知深渊门", "sub": "未知奇遇 · 黑潮契约", "color": Color(0.66, 0.42, 1.0), "cell": Vector2i(6, 4)},
		{"id": 2, "kind": "yellow", "title": "谜影线索门", "sub": "中高挑战 · 记忆残片", "color": Color(1.0, 0.82, 0.38), "cell": Vector2i(2, 12)},
		{"id": 3, "kind": "blue", "title": "潮汐试炼门", "sub": "存活 30 秒 · 无伤/限时试炼", "color": Color(0.34, 0.86, 1.0), "cell": Vector2i(8, 2)},
		{"id": 4, "kind": "purple", "title": "潮汐祭坛门", "sub": "E 生命换Cost+2 · Shift+E 180金换炽血珊瑚", "color": Color(0.82, 0.52, 1.0), "cell": Vector2i(8, 13)},
	]
	for d in defs:
		var cell: Vector2i = _find_free_cell_near(d["cell"], used)
		used[cell] = true
		_fate_doors.append({
			"id": int(d["id"]), "kind": String(d["kind"]), "title": String(d["title"]),
			"sub": String(d["sub"]), "color": d["color"], "cell": cell,
			"pos": _cell_center(cell), "used": (saved_mask & (1 << int(d["id"]))) != 0,
		})


func get_fate_state() -> Dictionary:
	var rows: Array = []
	for d in _fate_doors:
		rows.append({"id": d["id"], "kind": d["kind"], "used": bool(d["used"]), "cell": d["cell"], "pos": d["pos"], "title": d["title"]})
	return {"clues": _fate_clues, "abyss_contract": _abyss_contract,
		"trial_active": _trial_active, "trial_time": _trial_time,
		"trial_wave": _trial_wave, "trial_waves_total": TRIAL_WAVE_TOTAL, "doors": rows}


## 小地图/探索进度快照：给 HUD 与回归测试共用同一份数据。
func get_room_progress() -> Dictionary:
	var door_rows: Array = []
	var used_n := 0
	for d in _fate_doors:
		var u: bool = bool(d.get("used", false))
		if u:
			used_n += 1
		door_rows.append({"id": d["id"], "kind": d["kind"], "used": u, "color": d["color"]})
	var fp: Dictionary = api.get_fate_progress() if api != null and api.has_method("get_fate_progress") else {}
	var deferred_enemies := 0
	for dri in range(_room_index + 1, _room_total):
		if dri < _deferred_rooms.size():
			deferred_enemies += (_deferred_rooms[dri] as Dictionary).get("monsters", []).size()
	return {
		"chapter": _chapter, "floor": _floor_no,
		"room_index": _room_index, "room_total": _room_total,
		"enemies_alive": _get_live_enemies().size(), "enemies_total": _enemies.size(),
		"enemies_deferred": deferred_enemies,
		"doors": door_rows, "doors_used": used_n, "doors_total": _fate_doors.size(),
		"clues": int(fp.get("clues", _fate_clues)), "abyss_contract": int(fp.get("abyss_contract", _abyss_contract)),
		"purify_sigil": bool(fp.get("purify_sigil", false)),
		"trial_active": _trial_active, "trial_time": _trial_time,
		"trial_wave": _trial_wave, "trial_waves_total": TRIAL_WAVE_TOTAL,
		"has_boss": bool(api.get_level_info().get("has_boss", false)) if api != null else false,
		"prep_phase": not _pending_bosses.is_empty() and not _boss_started,
		"boss_pending": _pending_bosses.size(),
		"boss_started": _boss_started,
		"boss_arena_active": _boss_arena_active,
	}


## HUD 摘要文字：与 get_room_progress 同源，便于回归验证显示规则。
func get_hud_summary_text() -> String:
	var alive: int = _get_live_enemies().size()
	var used_n := 0
	for d in _fate_doors:
		if bool(d.get("used", false)):
			used_n += 1
	var fp: Dictionary = api.get_fate_progress() if api != null and api.has_method("get_fate_progress") else {}
	var clues_now: int = int(fp.get("clues", _fate_clues))
	var contract_now: int = int(fp.get("abyss_contract", _abyss_contract))
	var sigil: bool = bool(fp.get("purify_sigil", false))
	var room_prefix: String = "房间 %d/%d   ·   " % [_room_index + 1, _room_total] if _room_total > 1 else ""
	var txt: String = "%s敌 %d   ·   命运门 %d/%d   ·   线索 %d" % [room_prefix, alive, used_n, _fate_doors.size(), clues_now]
	if sigil:
		txt += "   ·   净化圣印 ✓"
	elif contract_now > 0:
		txt += "   ·   深渊契约 %d/3" % contract_now
	return txt


func _draw_hud(canvas: Control) -> void:
	if _font == null or canvas == null:
		return
	var vp: Vector2 = canvas.size
	if vp.x < 420.0 or vp.y < 220.0:
		return
	var pw: float = clampf(vp.x * 0.265, 290.0, 372.0)
	var ph: float = 126.0
	var x0: float = vp.x - pw - 18.0
	# 让出 ArenaHost 右上角的「收起书页 [Tab]」按钮，避免两个悬浮 UI 叠字。
	var y0: float = 58.0
	var bg := Color(0.025, 0.075, 0.11, 0.90)
	canvas.draw_rect(Rect2(x0 + 3.0, y0 + 4.0, pw, ph), Color(0, 0, 0, 0.30), true)
	canvas.draw_rect(Rect2(x0, y0, pw, ph), bg, true)
	canvas.draw_rect(Rect2(x0, y0, pw, ph), Color(0.30, 0.66, 0.72, 0.72), false, 1.6)
	canvas.draw_rect(Rect2(x0, y0, 4.0, ph), Color(0.50, 0.92, 0.86, 0.90), true)
	canvas.draw_string(_font, Vector2(x0 + 17.0, y0 + 27.0),
		"探索小地图  %s  %d层" % [api.get_level_label(), _floor_no], HORIZONTAL_ALIGNMENT_LEFT, -1, 17,
		Color(0.86, 0.97, 1.0, 0.96))
	var summary: String = get_hud_summary_text()
	canvas.draw_string(_font, Vector2(x0 + 17.0, y0 + 48.0), summary, HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
		Color(0.63, 0.82, 0.87, 0.94))
	# 节点链：入口 → 五色命运门 → 楼梯/Boss
	var y_mid: float = y0 + 84.0
	var sx: float = x0 + 27.0
	var ex: float = x0 + pw - 30.0
	canvas.draw_line(Vector2(sx, y_mid), Vector2(ex, y_mid), Color(0.32, 0.62, 0.68, 0.48), 3.0, true)
	# 入口（玩家当前在房间内）
	canvas.draw_circle(Vector2(sx, y_mid), 9.0, Color(0.08, 0.19, 0.25, 1.0))
	canvas.draw_arc(Vector2(sx, y_mid), 9.5, 0.0, TAU, 20, Color(0.64, 0.96, 0.92, 0.95), 2.2, true)
	canvas.draw_circle(Vector2(sx, y_mid), 3.5, Color(0.86, 1.0, 0.96, 0.98))
	# 五色命运门节点
	var n: int = _fate_doors.size()
	for i in range(n):
		var d: Dictionary = _fate_doors[i]
		var t: float = float(i + 1) / float(n + 1)
		var px: float = lerpf(sx + 10.0, ex - 10.0, t)
		var col: Color = d["color"]
		var used: bool = bool(d.get("used", false))
		if used:
			canvas.draw_circle(Vector2(px, y_mid), 7.5, Color(col.r * 0.42, col.g * 0.42, col.b * 0.42, 0.98))
			# 已探索画对勾
			canvas.draw_polyline(PackedVector2Array([Vector2(px - 3.5, y_mid), Vector2(px - 0.8, y_mid + 2.7), Vector2(px + 4.0, y_mid - 2.8)]),
				Color(0.86, 1.0, 0.94, 0.95), 2.0, true)
		else:
			canvas.draw_circle(Vector2(px, y_mid), 7.5, Color(0.03, 0.09, 0.13, 0.96))
			canvas.draw_arc(Vector2(px, y_mid), 7.5, 0.0, TAU, 20, Color(col.r, col.g, col.b, 0.95), 2.5, true)
	# 终点：普通关=金色出口，Boss 关=赤金 Boss 节点
	var has_boss: bool = bool(api.get_level_info().get("has_boss", false))
	var end_col: Color = Color(1.0, 0.34, 0.36, 0.98) if has_boss else Color(1.0, 0.83, 0.40, 0.98)
	canvas.draw_circle(Vector2(ex, y_mid), 9.0, Color(0.08, 0.08, 0.12, 1.0))
	canvas.draw_arc(Vector2(ex, y_mid), 9.0, 0.0, TAU, 22, end_col, 2.5, true)
	if has_boss:
		# 小皇冠
		canvas.draw_polyline(PackedVector2Array([Vector2(ex - 5.5, y_mid + 3.0), Vector2(ex - 5.5, y_mid - 2.2), Vector2(ex - 2.6, y_mid + 0.5),
			Vector2(ex, y_mid - 4.2), Vector2(ex + 2.6, y_mid + 0.5), Vector2(ex + 5.5, y_mid - 2.2), Vector2(ex + 5.5, y_mid + 3.0),
			Vector2(ex - 5.5, y_mid + 3.0)]), end_col, 1.7, true)
	else:
		canvas.draw_circle(Vector2(ex, y_mid), 3.6, end_col)
	# 图例
	canvas.draw_string(_font, Vector2(x0 + 17.0, y0 + ph - 11.0), "● 已探索   ○ 未探索   ◆ 终局节点",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.50, 0.69, 0.74, 0.88))
	_draw_boss_hud(canvas, vp)


## Boss 大血条快照（无存活 Boss 返回空字典）。HUD 与测试共用。
func get_boss_hud_state() -> Dictionary:
	for e in _enemies:
		if is_instance_valid(e) and e.is_alive() and e.is_boss:
			return {
				"name": e.monster_name, "hp": e.hp, "max_hp": e.max_hp,
				"ratio": float(e.hp) / float(maxi(1, e.max_hp)), "phase": e.boss_phase,
				"phase2_at": 0.66, "phase3_at": 0.33,
			}
	return {}


func is_boss_prep_phase() -> bool:
	return not _pending_bosses.is_empty() and not _boss_started


## Phase4：Boss 专属大血条 + 阶段分割线（66% / 33%）+ 当前阶段标签。
func _draw_boss_hud(canvas: Control, vp: Vector2) -> void:
	var bs: Dictionary = get_boss_hud_state()
	if bs.is_empty() and is_boss_prep_phase() and _font != null:
		var prep_txt: String = "战前整备阶段 · 可按 E 整理书页/合成/回复，准备好后到金色整备点按 E 开启首领战"
		var pw0: float = _font.get_string_size(prep_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		canvas.draw_string(_font, Vector2((vp.x - pw0) * 0.5, 54.0), prep_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17,
			Color(1.0, 0.84, 0.58, 0.96))
		return
	if bs.is_empty() or _font == null:
		return
	var bw: float = clampf(vp.x * 0.43, 420.0, 650.0)
	var bh: float = 18.0
	var bx: float = (vp.x - bw) * 0.5
	var by: float = 24.0
	var phase: int = int(bs.phase)
	var ratio: float = clampf(float(bs.ratio), 0.0, 1.0)
	var accent := Color(1.0, 0.72, 0.36) if phase == 1 else (Color(1.0, 0.48, 0.30) if phase == 2 else Color(1.0, 0.30, 0.52))
	var title: String = "深渊首领 · %s    [ 第 %d / 3 阶段 ]" % [String(bs.name), phase]
	var tw: float = _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	canvas.draw_string(_font, Vector2((vp.x - tw) * 0.5 + 2.0, by - 8.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(0, 0, 0, 0.78))
	canvas.draw_string(_font, Vector2((vp.x - tw) * 0.5, by - 10.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, accent)
	canvas.draw_rect(Rect2(bx - 5.0, by - 5.0, bw + 10.0, bh + 10.0), Color(0.02, 0.05, 0.08, 0.90), true)
	canvas.draw_rect(Rect2(bx - 5.0, by - 5.0, bw + 10.0, bh + 10.0), Color(accent.r, accent.g, accent.b, 0.68), false, 1.8)
	canvas.draw_rect(Rect2(bx, by, bw, bh), Color(0.12, 0.05, 0.08, 0.96), true)
	# 血量填充：阶段越高颜色越危险，并带一条较亮的顶部高光
	canvas.draw_rect(Rect2(bx, by, bw * ratio, bh), Color(accent.r, accent.g, accent.b, 0.96), true)
	canvas.draw_rect(Rect2(bx, by + 1.0, bw * ratio, 3.0), Color(1.0, 0.94, 0.88, 0.36), true)
	# 阶段分割线（66% / 33%）
	for mark in [0.66, 0.33]:
		var mx: float = bx + bw * float(mark)
		canvas.draw_line(Vector2(mx, by - 3.0), Vector2(mx, by + bh + 3.0), Color(0.02, 0.03, 0.05, 0.92), 3.0)
		canvas.draw_line(Vector2(mx, by - 2.0), Vector2(mx, by + bh + 2.0), Color(1.0, 0.95, 0.82, 0.82), 1.2)
	var hp_txt: String = "%d / %d    %.0f%%" % [int(bs.hp), int(bs.max_hp), ratio * 100.0]
	var tw2: float = _font.get_string_size(hp_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	canvas.draw_string(_font, Vector2((vp.x - tw2) * 0.5, by + bh + 22.0), hp_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.94, 0.98, 1.0, 0.94))


func _activate_fate_door(door: Dictionary) -> void:
	if bool(door.get("used", false)):
		return
	var kind: String = String(door["kind"])
	var col: Color = door["color"]
	var pos: Vector2 = door["pos"]
	if kind == "blue":
		if _trial_active:
			combat_notice.emit("潮汐试炼已经开始了，先活下来！", col)
			return
		_trial_active = true
		_trial_time = TRIAL_DURATION
		_trial_wave = 1
		_trial_wave_cd = TRIAL_WAVE_INTERVAL
		_spawn_trial_wave(1)
		_nearby_fate = {}
		var tm: String = "潮汐试炼开始：3 波潮压，存活 30 秒即得「鎏金珊瑚×2」。第 1/3 波来袭！"
		_fate_door_feedback(door, tm, col)
		combat_notice.emit(tm, col)
		return
	door["used"] = true
	_nearby_fate = {}
	var st: Dictionary = api.get_stats()
	var hp: int = int(st.get("hp", 1))
	var max_hp: int = maxi(1, int(st.get("max_hp", hp)))
	var msg: String = ""
	match kind:
		"red":
			# 极危血潮：固定献祭一部分当前生命，换一件高品级构筑核心（造血珠/紫品武器）。
			var blood: int = maxi(1, mini(hp - 1, int(float(max_hp) * 0.16)))
			var dr: Dictionary = api.rt_take_damage(blood, "血潮门的猩红反噬")
			_emit_stats_from_result(dr)
			api.rt_grant_item(33, 2) # 海魂扩容珠：永久 Cost +1（高额构筑回报）
			msg = "血潮退去：失去 %d 生命，获得「海魂扩容珠」（Cost 上限永久 +1）。" % blood
		"black":
			_abyss_contract += 1
			# 确定性奇遇：同一层同一门重开结果一致；40% 惊喜 / 35% 厄运 / 25% 平静。
			var roll: int = (_floor_no * 37 + int(door["id"]) * 53 + 11) % 100
			if roll < 40:
				var gifts: Array = [[19, "深渊巨剑·紫品", 3], [22, "漩涡权杖·紫品", 3], [33, "海魂扩容珠", 2]]
				var g: Array = gifts[(_floor_no + int(door["id"])) % gifts.size()]
				api.rt_grant_item(int(g[0]), int(g[2]))
				msg = "深渊回赠惊喜：「%s」落入行囊。深渊契约 %d/3。" % [String(g[1]), _abyss_contract]
			elif roll < 75:
				var curse: int = maxi(1, mini(hp - 1, int(float(max_hp) * 0.10)))
				var dr2: Dictionary = api.rt_take_damage(curse, "未知深渊门的黑潮诅咒")
				_emit_stats_from_result(dr2)
				api.rt_grant_item(14, 1) # 厄运补偿：鎏金珊瑚
				msg = "黑潮诅咒：失去 %d 生命，但拾得慰藉「鎏金珊瑚」。深渊契约 %d/3。" % [curse, _abyss_contract]
			else:
				api.rt_grant_item(3, 1) # 奇异平静：一瓶红药水
				msg = "门后只有寂静海底花园与低语，拾到一瓶红药水。深渊契约 %d/3。" % _abyss_contract
			if _abyss_contract >= 3:
				msg += " ……深渊契约已达三层，黑潮正在回应你。"
		"yellow":
			_fate_clues += 1
			var lore: Array = [
				"潮汐浅层残页：海面已百年不见阳光，旧航路图上有一扇黄色门。",
				"珊瑚密信：这些珊瑚不是天灾——它们是被某种意志唤醒的守卫。",
				"船长日记：陆地舰队曾想强夺潮核，从此深海不再迎接来客。",
				"裂谷石刻：海皇为封住黑潮、护住陆海，自愿令圣塔沉入海渊。",
				"王庭遗言：汐铃，你围裙上的小鲸鱼，是海皇亲手为你绣下的护身符。",
				"潮核回响：被黑潮吞噬的海皇仍在王座深处压制灾厄，等待最后抉择。",
			]
			var page: String = lore[clampi(_chapter - 1, 0, lore.size() - 1)]
			api.rt_grant_item(14, 1) # 线索奖励：鎏金珊瑚
			msg = "拾得记忆残片 [%d/6]：%s" % [_fate_clues, page]
		"purple":
			var shift_trade: bool = Input.is_key_pressed(KEY_SHIFT)
			var ar: Dictionary = api.rt_altar_bargain(1 if shift_trade else 0)
			if bool(ar.get("ok", false)):
				_emit_stats_from_result(ar)
				if shift_trade:
					msg = "潮汐祭坛·金币献礼：支付 180 金币，获得高阶升阶材料「炽血珊瑚」×1。"
				else:
					var new_bonus: int = int(ar.get("cost_bonus", 0))
					msg = "潮汐祭坛：永久失去 20%% 生命上限，武器 Cost 上限 +2（累计加成 +%d）。" % new_bonus
			else:
				door["used"] = false
				msg = String(ar.get("reason", "潮汐祭坛沉默着，此刻无法交易。"))
		_:
			msg = "命运门轻轻合上了。"
	if bool(door.get("used", false)) and api.has_method("fate_mark_used"):
		api.fate_mark_used(_floor_no, int(door["id"]))
	if api.has_method("fate_add_progress"):
		var pr: Dictionary = api.fate_add_progress(1 if kind == "yellow" else 0, 1 if kind == "black" else 0, _chapter if kind == "yellow" else 0)
		if kind == "yellow" and bool(pr.get("purify_sigil", false)) and _fate_clues == 5:
			msg += " 五枚残片共鸣拼合——获得【净化圣印】！"
			sigil_awakened.emit()
			var aw_pos: Vector2 = player.global_position if player != null else door["pos"]
			_spawn_ring(aw_pos, 24.0, 440.0, Color(0.62, 0.98, 0.92, 0.94), 0.95)
			_spawn_ring(aw_pos, 10.0, 270.0, Color(1.0, 0.88, 0.54, 0.88), 0.72)
			_spawn_burst(aw_pos, Vector2.UP * 70.0, Color(0.72, 1.0, 0.94), 36)
			_spawn_popup("净化圣印 · 觉醒", aw_pos + Vector2(0, -88), Color(0.72, 1.0, 0.94), 30)
	_fate_door_feedback(door, msg, col)
	combat_notice.emit(msg, col)


func _fate_door_feedback(rec: Dictionary, text: String, color: Color) -> void:
	var pos: Vector2 = rec["pos"]
	_spawn_ring(pos, 24.0, 118.0, color, 0.55)
	_spawn_burst(pos, Vector2.UP * 42.0, color, 24)
	_spawn_popup(rec["title"], pos + Vector2(0, -64), color, 22)
	sfx_requested.emit("levelup" if String(rec["kind"]) == "yellow" else "door")
	book_changed.emit()
	stats_changed.emit(api.get_stats())


func _draw_fate_doors(canvas: Node2D) -> void:
	for door in _fate_doors:
		var pos: Vector2 = door["pos"]
		var col: Color = door["color"]
		var used: bool = bool(door["used"])
		var kind: String = String(door["kind"])
		var pulse: float = 0.5 + 0.5 * sin(_ambient_t * 2.4 + float(door["id"]) * 1.7)
		if used:
			canvas.draw_arc(pos, 34.0, 0.0, TAU, 24, Color(col.r, col.g, col.b, 0.20), 3.0, true)
			if _font != null:
				var ut: String = String(door["title"]) + "·已探明"
				var uw: float = _font.get_string_size(ut, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				canvas.draw_string(_font, pos + Vector2(-uw * 0.5, 58.0), ut, HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
					Color(col.r, col.g, col.b, 0.48))
			continue
		# 光门：竖立椭圆漩涡 + 外环 + 地面光晕
		canvas.draw_circle(pos + Vector2(0, 26), 48.0, Color(col.r, col.g, col.b, 0.10 + 0.06 * pulse))
		canvas.draw_arc(pos, 52.0 + pulse * 3.0, 0.0, TAU, 32, Color(col.r, col.g, col.b, 0.26), 5.0, true)
		canvas.draw_colored_polygon(PackedVector2Array([
			pos + Vector2(-34.0, 32.0), pos + Vector2(-28.0, -30.0), pos + Vector2(-15.0, -46.0),
			pos + Vector2(0.0, -52.0), pos + Vector2(15.0, -46.0), pos + Vector2(28.0, -30.0),
			pos + Vector2(34.0, 32.0),
		]), Color(col.r * 0.20, col.g * 0.20, col.b * 0.20, 0.94))
		for k in 3:
			var rr: float = 29.0 - k * 8.0
			canvas.draw_arc(pos + Vector2(0, -8), rr, _ambient_t * (0.8 + k * 0.35), _ambient_t * (0.8 + k * 0.35) + PI * 1.35, 20,
				Color(col.r, col.g, col.b, 0.82 - k * 0.18), 3.0 + k * 0.5, true)
		# 三种门的标志：红=双剑交叉；黑=未知问号星；黄=贝壳/眼睛符文
		if kind == "red":
			canvas.draw_line(pos + Vector2(-13, -28), pos + Vector2(13, 2), Color(1.0, 0.86, 0.82, 0.92), 3.0, true)
			canvas.draw_line(pos + Vector2(13, -28), pos + Vector2(-13, 2), Color(1.0, 0.86, 0.82, 0.92), 3.0, true)
		elif kind == "black":
			for k in 4:
				var ang: float = float(k) * PI * 0.5 + _ambient_t * 0.4
				canvas.draw_line(pos + Vector2(cos(ang), sin(ang)) * 7.0, pos + Vector2(cos(ang), sin(ang)) * 17.0,
					Color(0.86, 0.76, 1.0, 0.86), 2.8, true)
			canvas.draw_circle(pos, 5.0, Color(0.9, 0.8, 1.0, 0.9))
		elif kind == "yellow":
			canvas.draw_arc(pos + Vector2(0, -14), 12.0, PI, TAU, 16, Color(1.0, 0.95, 0.74, 0.92), 3.0, true)
			canvas.draw_line(pos + Vector2(-12, -14), pos + Vector2(12, -14), Color(1.0, 0.95, 0.74, 0.92), 3.0)
			for k in 3:
				canvas.draw_line(pos + Vector2(-9 + k * 9, -14), pos + Vector2(-6 + k * 6, 3), Color(1.0, 0.92, 0.66, 0.76), 1.8)
		elif kind == "blue":
			# 沙漏纹：上下三角 + 流光中线
			canvas.draw_polyline(PackedVector2Array([pos + Vector2(-11, -27), pos + Vector2(11, -27), pos + Vector2(0, -10), pos + Vector2(11, 5), pos + Vector2(-11, 5), pos + Vector2(0, -10), pos + Vector2(-11, -27)]),
				Color(0.84, 0.97, 1.0, 0.92), 2.8, true)
			canvas.draw_circle(pos + Vector2(-2.5, 0), 2.0, Color(0.9, 1.0, 1.0, 0.9))
		elif kind == "purple":
			# 天平/星钻：菱形天平盘
			canvas.draw_polyline(PackedVector2Array([pos + Vector2(0, -27), pos + Vector2(12, -12), pos + Vector2(0, 3), pos + Vector2(-12, -12), pos + Vector2(0, -27)]),
				Color(0.96, 0.86, 1.0, 0.94), 2.8, true)
			canvas.draw_line(pos + Vector2(-15, -12), pos + Vector2(15, -12), Color(0.96, 0.86, 1.0, 0.78), 2.2, true)
		if _font != null:
			var title: String = String(door["title"])
			var tw: float = _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			canvas.draw_string(_font, pos + Vector2(-tw * 0.5, -62.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)
		if _nearby_fate.get("id", -1) == door.get("id", -2):
			if _font != null:
				var prompt: String = "[E] 推开「%s」· %s" % [String(door["title"]), String(door["sub"])]
				var pw: float = _font.get_string_size(prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
				var pill := Rect2(pos + Vector2(-pw * 0.5 - 12.0, -104.0), Vector2(pw + 24.0, 28.0))
				canvas.draw_rect(pill, Color(0.04, 0.10, 0.15, 0.94), true)
				canvas.draw_rect(pill, col, false, 1.6)
				canvas.draw_string(_font, pill.position + Vector2(12.0, 20.0), prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15,
					Color(0.97, 0.99, 1.0, 1.0))
	# 蓝门试炼倒计时 HUD（固定在房间上方中央）
	if _trial_active and _font != null:
		var trial_txt: String = "潮汐试炼 · 存活倒计时 %.1fs" % _trial_time
		var tw2: float = _font.get_string_size(trial_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		var cx: float = float(ARENA_W * TILE_PX) * 0.5
		canvas.draw_string(_font, Vector2(cx - tw2 * 0.5, 72.0), trial_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22,
			Color(0.56, 0.94, 1.0, 0.96))


func _draw_world_fx(canvas: Node2D) -> void:
	_draw_fate_doors(canvas)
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
		elif t == 299:
			glow_col = Color(1.0, 0.40, 0.32, 0.58)
		elif t == 298:
			glow_col = Color(0.40, 0.92, 0.92, 0.54)
		elif t == 297:
			glow_col = Color(1.0, 0.48, 0.26, 0.62)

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
