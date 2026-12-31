class_name PlayerActor
extends CharacterBody2D

## 2.0 玩家即时控制体（汐铃 · CharacterBody2D）。
##
## 核心手感：
##   · WASD / 方向键：360° 自由移动（smooth accel/decel + move_and_slide 贴墙滑行）
##   · Space / Shift：鲸尾冲刺（0.17s 高速位移 + 0.24s 无敌帧 + 海泡残影）
##   · 按住鼠标左键（或 J / F 自动开火开关）：驱动书页上所有武器按独立冷却自动索敌攻击
##   · 挂在自身下的 Camera2D 平滑跟随，限制在 24×16 大房间内，带受击/击杀微震

const SpriteLib = preload("res://scripts/core/sprite_lib.gd")
const MtPalette = preload("res://scripts/core/mt_palette.gd")

signal weapon_fired(spec: Dictionary)
signal melee_aura_triggered(spec: Dictionary)
signal book_potion_triggered(book_id: int, grade: int)
signal dashed(world_pos: Vector2, dash_dir: Vector2)
signal interact_pressed()

# ---- 移动与冲刺参数 ----
const MOVE_SPEED := 385.0
const ACCEL := 2900.0
const FRICTION := 2500.0
const DASH_SPEED := 980.0
const DASH_DURATION := 0.17
const DASH_COOLDOWN := 1.10
const DASH_IFRAMES := 0.24
const HIT_IFRAMES := 0.50

# ---- 精灵对齐（与原 board_view.gd 保持完全一致的比例）----
const ANIM_CANVAS := 256.0
const ANIM_CONTENT_TOP := 67.0
const ANIM_CONTENT_BOTTOM := 249.0
const DRAW_SIZE := 118.0

# ---- 状态 ----
var facing_dir: Vector2 = Vector2.DOWN
var paused: bool = false
var auto_fire_toggle: bool = false
var fire_held: bool = false
var mouse_world_pos: Vector2 = Vector2.ZERO
var combat_speed_mult: float = 1.0

var stats: Dictionary = {}
var book_placements: Array = []

var _dash_t: float = 0.0
var _dash_cd: float = 0.0
var _dash_dir: Vector2 = Vector2.DOWN
var _iframe_t: float = 0.0
var _hit_flash_t: float = 0.0
var _bob_t: float = 0.0
var _walk_phase: float = 0.0
var _orbit_t: float = 0.0

## 自动索敌与武器冷却（key = "base" 或 "slot_<idx>"）
var _weapon_cds: Dictionary = {}
var _locked_target: Node2D = null
var _enemy_provider: Callable = Callable()

## 残影记录：[{pos: Vector2, tex: Texture2D, alpha: float}]
var _ghosts: Array = []
var _ghost_accum: float = 0.0
var _anim_frames: Dictionary = {}

## 相机与震动
var _camera: Camera2D = null
var _shake_amp: float = 0.0
var _shake_t: float = 0.0
var _shake_dur: float = 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 4
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	z_index = 12

	var col := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 23.0
	col.shape = shape
	col.position = Vector2(0.0, 8.0)
	add_child(col)

	_camera = Camera2D.new()
	_camera.name = "ArenaCamera"
	_camera.enabled = true
	_camera.position_smoothing_enabled = true
	_camera.position_smoothing_speed = 9.0
	add_child(_camera)

	_preload_walk_frames()


func is_player_actor() -> bool:
	return true


func set_arena_limits(width_px: int, height_px: int) -> void:
	if _camera == null:
		return
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = width_px
	_camera.limit_bottom = height_px


func snap_camera() -> void:
	if _camera != null:
		_camera.reset_smoothing()


func set_enemy_provider(cb: Callable) -> void:
	_enemy_provider = cb


func update_stats(new_stats: Dictionary) -> void:
	stats = new_stats.duplicate(true)


func update_book_loadout(book_info: Dictionary) -> void:
	var raw: Variant = book_info.get("placements", [])
	book_placements = raw if typeof(raw) == TYPE_ARRAY else []
	# 清理已移除槽位的旧冷却，保留仍在书页上的冷却
	var valid_keys: Dictionary = {"base": true}
	for i in range(book_placements.size()):
		valid_keys["slot_%d" % i] = true
	for k in _weapon_cds.keys():
		if not valid_keys.has(k):
			_weapon_cds.erase(k)


func is_invulnerable() -> bool:
	return _iframe_t > 0.0 or _dash_t > 0.0


func on_damaged() -> void:
	_iframe_t = maxf(_iframe_t, HIT_IFRAMES)
	_hit_flash_t = 0.24
	shake_camera(9.0, 0.20)


func shake_camera(amplitude: float = 7.0, duration: float = 0.18) -> void:
	if amplitude >= _shake_amp or _shake_t <= 0.0:
		_shake_amp = amplitude
		_shake_dur = maxf(0.05, duration)
		_shake_t = _shake_dur


func trigger_dash() -> bool:
	if paused or _dash_t > 0.0 or _dash_cd > 0.0:
		return false
	var input_dir: Vector2 = _read_move_vector()
	if input_dir.length_squared() > 0.01:
		_dash_dir = input_dir.normalized()
	elif facing_dir.length_squared() > 0.01:
		_dash_dir = facing_dir.normalized()
	else:
		_dash_dir = Vector2.DOWN
	facing_dir = _dash_dir
	_dash_t = DASH_DURATION
	_dash_cd = DASH_COOLDOWN
	_iframe_t = maxf(_iframe_t, DASH_IFRAMES)
	_ghost_accum = 0.0
	dashed.emit(global_position, _dash_dir)
	shake_camera(3.5, 0.10)
	return true


func dash_cooldown_ratio() -> float:
	return clampf(1.0 - (_dash_cd / DASH_COOLDOWN), 0.0, 1.0)


func locked_target() -> Node2D:
	if _locked_target != null and is_instance_valid(_locked_target):
		return _locked_target
	return null


func _physics_process(delta: float) -> void:
	_bob_t += delta
	_orbit_t += delta * 2.1

	if _shake_t > 0.0 and _camera != null:
		_shake_t = maxf(0.0, _shake_t - delta)
		var k: float = _shake_t / maxf(0.01, _shake_dur)
		var amp: float = _shake_amp * k
		_camera.offset = Vector2(randf_range(-amp, amp), randf_range(-amp, amp))
	elif _camera != null and _camera.offset != Vector2.ZERO:
		_camera.offset = Vector2.ZERO

	# 更新冲刺残影淡出
	var i: int = _ghosts.size() - 1
	while i >= 0:
		var g: Dictionary = _ghosts[i]
		g["alpha"] = float(g["alpha"]) - delta * 3.8
		if float(g["alpha"]) <= 0.0:
			_ghosts.remove_at(i)
		i -= 1

	if paused:
		velocity = Vector2.ZERO
		queue_redraw()
		return

	if _dash_cd > 0.0:
		_dash_cd = maxf(0.0, _dash_cd - delta)
	if _iframe_t > 0.0:
		_iframe_t = maxf(0.0, _iframe_t - delta)
	if _hit_flash_t > 0.0:
		_hit_flash_t = maxf(0.0, _hit_flash_t - delta)

	# 1) 移动与冲刺
	var prev_pos: Vector2 = global_position
	if _dash_t > 0.0:
		_dash_t = maxf(0.0, _dash_t - delta)
		velocity = _dash_dir * DASH_SPEED
		move_and_slide()
		_ghost_accum += delta
		if _ghost_accum >= 0.032:
			_ghost_accum = 0.0
			_spawn_ghost()
	else:
		var move_vec: Vector2 = _read_move_vector()
		if move_vec.length_squared() > 0.01:
			var target_vel: Vector2 = move_vec.normalized() * MOVE_SPEED
			velocity = velocity.move_toward(target_vel, ACCEL * delta)
			facing_dir = move_vec.normalized()
		else:
			velocity = velocity.move_toward(Vector2.ZERO, FRICTION * delta)
		move_and_slide()

	# 步态相位由真实位移驱动（零打滑）
	var moved: float = (global_position - prev_pos).length()
	if moved > 0.4:
		_walk_phase = fmod(_walk_phase + moved / 176.0, 1.0)

	# 2) 自动索敌与书页武器开火
	_tick_weapons(delta * combat_speed_mult)

	queue_redraw()


func _read_move_vector() -> Vector2:
	var v := Vector2.ZERO
	if Input.is_action_pressed("mt_left") or (InputMap.has_action("ui_left") and Input.is_action_pressed("ui_left")):
		v.x -= 1.0
	if Input.is_action_pressed("mt_right") or (InputMap.has_action("ui_right") and Input.is_action_pressed("ui_right")):
		v.x += 1.0
	if Input.is_action_pressed("mt_up") or (InputMap.has_action("ui_up") and Input.is_action_pressed("ui_up")):
		v.y -= 1.0
	if Input.is_action_pressed("mt_down") or (InputMap.has_action("ui_down") and Input.is_action_pressed("ui_down")):
		v.y += 1.0
	return v


func _spawn_ghost() -> void:
	var tex: Texture2D = _current_sprite_tex()
	if tex == null:
		return
	_ghosts.append({
		"pos": global_position,
		"tex": tex,
		"alpha": 0.55,
	})


func _tick_weapons(dt: float) -> void:
	# 衰减所有武器冷却
	for k in _weapon_cds.keys():
		var left: float = float(_weapon_cds[k]) - dt
		_weapon_cds[k] = maxf(0.0, left)

	var enemies: Array = []
	if _enemy_provider.is_valid():
		var raw: Variant = _enemy_provider.call()
		if typeof(raw) == TYPE_ARRAY:
			enemies = raw

	# 挑选最佳自动索敌目标（距离优先 + 鼠标方向软优先）
	_locked_target = _pick_target(enemies, 720.0)

	# 书页上的自动药水：只要战斗房内还有敌人存活，自动按冷却触发（残血才喝红药/灵药）
	if not enemies.is_empty():
		_tick_book_potions()

	var firing: bool = fire_held or auto_fire_toggle or Input.is_key_pressed(KEY_J)
	if not firing:
		return

	var aim_dir: Vector2 = facing_dir
	var target_pos: Vector2 = global_position + facing_dir * 260.0
	if _locked_target != null and is_instance_valid(_locked_target):
		target_pos = _locked_target.global_position
		var diff: Vector2 = target_pos - global_position
		if diff.length_squared() > 4.0:
			aim_dir = diff.normalized()
	elif mouse_world_pos != Vector2.ZERO:
		var mdiff: Vector2 = mouse_world_pos - global_position
		if mdiff.length_squared() > 25.0:
			aim_dir = mdiff.normalized()
			target_pos = mouse_world_pos

	var base_atk: int = maxi(10, int(stats.get("atk", 10)))
	var spd_val: float = maxf(1.0, float(stats.get("speed", 1.6)))
	var spd_scale: float = clampf(spd_val / 1.6, 0.75, 2.5)

	# 统计书页上是否有主动武器（覆盖全部 6 大类 18 把武器 + 炸弹）
	var has_book_weapon: bool = false
	for idx in range(book_placements.size()):
		var p: Dictionary = book_placements[idx]
		var bid: int = int(p.get("id", 0))
		if bool(p.get("is_weapon", false)) or bid == 10:
			has_book_weapon = true
			_try_fire_book_item(idx, p, base_atk, spd_scale, aim_dir, target_pos, enemies)

	# 若书页还没放任何武器，或作为汐铃固有底牌，保持基础「潮汐剑气」可随时输出
	var base_cd_key := "base"
	if float(_weapon_cds.get(base_cd_key, 0.0)) <= 0.0:
		var base_cd: float = (0.48 if not has_book_weapon else 0.78) / spd_scale
		_weapon_cds[base_cd_key] = base_cd
		weapon_fired.emit({
			"style": "tide_slash",
			"origin": global_position + aim_dir * 26.0,
			"dir": aim_dir,
			"speed": 690.0,
			"damage": maxi(8, base_atk if not has_book_weapon else int(round(float(base_atk) * 0.7))),
			"pierce": 2,
			"pierce_def": false,
			"lifesteal_pct": 0,
			"radius": 24.0,
			"lifetime": 0.62,
			"tint": Color(0.45, 0.94, 1.0, 1.0),
			"sfx": "hit",
		})


func _try_fire_book_item(idx: int, p: Dictionary, base_atk: int, spd_scale: float,
		aim_dir: Vector2, target_pos: Vector2, enemies: Array) -> void:
	var key := "slot_%d" % idx
	if float(_weapon_cds.get(key, 0.0)) > 0.0:
		return

	var bid: int = int(p.get("id", 0))
	var grade: int = clampi(int(p.get("grade", 1)), 1, 6)
	var atk_bonus: int = int(p.get("atk_bonus", 0))
	var cd_turns: int = maxi(1, int(p.get("cooldown", 3)))
	var grade_col := Color.from_string(String(p.get("grade_color", "#60d4f8")), Color(0.48, 0.92, 1.0))
	var pierce_def: bool = grade >= 4 or bid == 4
	var lifesteal: int = 20 if grade == 5 else (30 if grade >= 6 else 0)

	match bid:
		1: # BOOK_SWORD：宽幅穿透剑气波
			var cd_sec: float = maxf(0.32, (0.28 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			weapon_fired.emit({
				"style": "sword_wave",
				"origin": global_position + aim_dir * 30.0,
				"dir": aim_dir,
				"speed": 740.0,
				"damage": maxi(12, base_atk + int(round(float(atk_bonus) * 0.85))),
				"pierce": 3 + (1 if grade >= 4 else 0),
				"pierce_def": pierce_def,
				"lifesteal_pct": lifesteal,
				"radius": 30.0 + float(grade) * 2.5,
				"lifetime": 0.72,
				"tint": grade_col.lerp(Color(0.55, 0.96, 1.0), 0.35),
				"sfx": "hit",
			})
		3: # BOOK_DAGGER：高频淬毒飞刀（高品级齐射多枚）
			var cd_sec: float = maxf(0.20, (0.18 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			var count: int = 1 if grade <= 2 else (2 if grade <= 4 else 3)
			var spread: float = 0.14
			for n in range(count):
				var offset_ang: float = (float(n) - float(count - 1) * 0.5) * spread
				var d: Vector2 = aim_dir.rotated(offset_ang)
				weapon_fired.emit({
					"style": "dagger_bolt",
					"origin": global_position + d * 24.0,
					"dir": d,
					"speed": 960.0,
					"damage": maxi(8, int(round(float(base_atk) * 0.65)) + int(round(float(atk_bonus) * 0.85))),
					"pierce": 1 + (1 if grade >= 5 else 0),
					"pierce_def": pierce_def,
					"lifesteal_pct": lifesteal,
					"radius": 14.0,
					"lifetime": 0.75,
					"tint": grade_col.lerp(Color(0.38, 0.98, 0.68), 0.45),
					"sfx": "hit",
				})
		4: # BOOK_SPEAR：高速穿甲骨刺长矛
			var cd_sec: float = maxf(0.42, (0.30 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			weapon_fired.emit({
				"style": "spear_lance",
				"origin": global_position + aim_dir * 32.0,
				"dir": aim_dir,
				"speed": 1080.0,
				"damage": maxi(16, base_atk + atk_bonus),
				"pierce": 6,
				"pierce_def": true,
				"lifesteal_pct": lifesteal,
				"radius": 18.0,
				"lifetime": 0.82,
				"tint": grade_col.lerp(Color(0.95, 0.90, 0.60), 0.30),
				"sfx": "hit",
			})
		10: # BOOK_BOMB：抛物线深海炸弹 AOE
			if enemies.is_empty():
				return
			var cd_sec: float = maxf(2.0, (0.62 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			var bomb_dmg: int = maxi(40, int(round(float(base_atk) * (2.2 + float(grade) * 0.55))))
			weapon_fired.emit({
				"style": "depth_bomb",
				"is_lob": true,
				"origin": global_position,
				"lob_target": target_pos,
				"lob_duration": 0.58,
				"blast_radius": 148.0 + float(grade) * 10.0,
				"damage": bomb_dmg,
				"tint": grade_col,
				"sfx": "hit",
			})
		13: # BOOK_SWORD_FROST：霜月细剑（极速寒气突刺 + 减速）
			var cd_sec: float = maxf(0.24, (0.22 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			weapon_fired.emit({
				"style": "frost_thrust",
				"origin": global_position + aim_dir * 26.0,
				"dir": aim_dir,
				"speed": 980.0,
				"damage": maxi(12, base_atk + int(round(float(atk_bonus) * 0.85))),
				"pierce": 2 + (1 if grade >= 4 else 0),
				"pierce_def": pierce_def,
				"lifesteal_pct": lifesteal,
				"slow_sec": 2.2 + float(grade) * 0.25,
				"radius": 20.0,
				"lifetime": 0.58,
				"tint": Color(0.58, 0.94, 1.0),
				"sfx": "hit",
			})
		14: # BOOK_SWORD_ABYSS：深渊巨剑（超宽巨浪重劈 + 强击退 + 破甲）
			var cd_sec: float = maxf(0.60, (0.26 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			weapon_fired.emit({
				"style": "abyss_cleave",
				"origin": global_position + aim_dir * 34.0,
				"dir": aim_dir,
				"speed": 620.0,
				"damage": maxi(24, base_atk + atk_bonus),
				"pierce": 5,
				"pierce_def": true,
				"lifesteal_pct": lifesteal,
				"knock_mult": 2.3,
				"radius": 38.0 + float(grade) * 3.0,
				"lifetime": 0.82,
				"tint": Color(0.42, 0.72, 1.0),
				"sfx": "kill",
			})
		15: # BOOK_STAFF_ARCANE：海光法杖（自动追踪奥术法球）
			var cd_sec: float = maxf(0.36, (0.24 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			var count: int = 1 if grade <= 3 else 2
			for n in range(count):
				var d: Vector2 = aim_dir.rotated((float(n) - float(count - 1) * 0.5) * 0.30)
				weapon_fired.emit({
					"style": "arcane_homing",
					"origin": global_position + d * 28.0,
					"dir": d,
					"speed": 560.0,
					"homing_turn": 5.2,
					"damage": maxi(12, base_atk + int(round(float(atk_bonus) * 0.85))),
					"pierce": 1,
					"pierce_def": pierce_def,
					"lifesteal_pct": lifesteal,
					"radius": 16.0,
					"lifetime": 1.35,
					"tint": Color(0.55, 0.88, 1.0),
					"sfx": "hit",
				})
		16: # BOOK_STAFF_STORM：雷鳗魔杖（落雷连锁弹射 3 个目标）
			var cd_sec: float = maxf(0.40, (0.25 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			weapon_fired.emit({
				"style": "storm_chain",
				"origin": global_position + aim_dir * 26.0,
				"dir": aim_dir,
				"speed": 880.0,
				"damage": maxi(14, base_atk + int(round(float(atk_bonus) * 0.85))),
				"pierce": 1,
				"pierce_def": pierce_def,
				"lifesteal_pct": lifesteal,
				"chain_count": 2 + (1 if grade >= 3 else 0),
				"radius": 15.0,
				"lifetime": 0.90,
				"tint": Color(0.84, 0.62, 1.0),
				"sfx": "hit",
			})
		17: # BOOK_STAFF_VORTEX：漩涡权杖（持续聚怪水涡法阵）
			var cd_sec: float = maxf(1.35, (0.48 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			weapon_fired.emit({
				"style": "vortex_zone",
				"is_vortex": true,
				"origin": target_pos,
				"vortex_radius": 128.0 + float(grade) * 8.0,
				"damage": maxi(10, int(round(float(base_atk + atk_bonus) * 0.42))),
				"lifetime": 2.3,
				"tint": Color(0.46, 0.78, 1.0),
				"sfx": "step",
			})
		18: # BOOK_ROD_CORAL：珊瑚长棍（360° 护身横扫气环 + 击退）
			var cd_sec: float = maxf(0.42, (0.26 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			melee_aura_triggered.emit({
				"origin": global_position,
				"radius": 155.0 + float(grade) * 8.0,
				"damage": maxi(14, base_atk + int(round(float(atk_bonus) * 0.9))),
				"pierce_def": pierce_def,
				"lifesteal_pct": lifesteal,
				"knock_mult": 2.1,
				"destroy_bullets": false,
				"color": Color(1.0, 0.56, 0.46, 0.88),
			})
		19: # BOOK_ROD_DRAGON：盘龙定海棍（超大盘龙光轮 + 震碎敌方弹幕！）
			var cd_sec: float = maxf(0.55, (0.26 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			melee_aura_triggered.emit({
				"origin": global_position,
				"radius": 190.0 + float(grade) * 10.0,
				"damage": maxi(20, base_atk + atk_bonus),
				"pierce_def": true,
				"lifesteal_pct": lifesteal,
				"knock_mult": 2.4,
				"destroy_bullets": true,
				"color": Color(1.0, 0.82, 0.28, 0.94),
			})
		20: # BOOK_ROD_WHALE：双节鲸骨棍（高频双连震击）
			var cd_sec: float = maxf(0.22, (0.18 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			for side in [-0.16, 0.16]:
				var d: Vector2 = aim_dir.rotated(float(side))
				weapon_fired.emit({
					"style": "whale_twin",
					"origin": global_position + d * 24.0,
					"dir": d,
					"speed": 780.0,
					"damage": maxi(9, int(round(float(base_atk) * 0.65)) + int(round(float(atk_bonus) * 0.72))),
					"pierce": 2,
					"pierce_def": pierce_def,
					"lifesteal_pct": lifesteal,
					"knock_mult": 1.3,
					"radius": 22.0,
					"lifetime": 0.36,
					"tint": Color(0.95, 0.92, 0.66),
					"sfx": "hit",
				})
		21: # BOOK_DAGGER_BOOMERANG：锯齿回旋镖（穿透折返二段伤）
			var cd_sec: float = maxf(0.55, (0.28 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			weapon_fired.emit({
				"style": "boomerang",
				"is_boomerang": true,
				"return_owner": self,
				"origin": global_position + aim_dir * 26.0,
				"dir": aim_dir,
				"speed": 760.0,
				"damage": maxi(14, base_atk + int(round(float(atk_bonus) * 0.9))),
				"pierce": 12,
				"pierce_def": pierce_def,
				"lifesteal_pct": lifesteal,
				"radius": 22.0,
				"lifetime": 1.15,
				"tint": Color(0.36, 0.95, 0.62),
				"sfx": "hit",
			})
		22: # BOOK_DAGGER_KUNAI：影鳞苦无（1×1 边角齐射 3 枚苦无）
			var cd_sec: float = maxf(0.28, (0.22 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			var count: int = 3 + (2 if grade >= 5 else 0)
			for n in range(count):
				var ang: float = (float(n) - float(count - 1) * 0.5) * 0.16
				var d: Vector2 = aim_dir.rotated(ang)
				weapon_fired.emit({
					"style": "dagger_bolt",
					"origin": global_position + d * 24.0,
					"dir": d,
					"speed": 980.0,
					"damage": maxi(8, int(round(float(base_atk) * 0.58)) + int(round(float(atk_bonus) * 0.78))),
					"pierce": 1,
					"pierce_def": pierce_def,
					"lifesteal_pct": lifesteal,
					"radius": 13.0,
					"lifetime": 0.72,
					"tint": Color(0.34, 0.96, 0.72),
					"sfx": "hit",
				})
		23: # BOOK_CANNON_HAND：舰载手炮（直击即炸 AOE 炮弹）
			var cd_sec: float = maxf(0.55, (0.26 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			weapon_fired.emit({
				"style": "cannon_shell",
				"origin": global_position + aim_dir * 30.0,
				"dir": aim_dir,
				"speed": 720.0,
				"damage": maxi(20, base_atk + atk_bonus),
				"explode_radius": 124.0 + float(grade) * 8.0,
				"pierce": 1,
				"pierce_def": pierce_def,
				"lifesteal_pct": lifesteal,
				"radius": 16.0,
				"lifetime": 0.95,
				"tint": Color(1.0, 0.62, 0.24),
				"sfx": "kill",
			})
		24: # BOOK_CANNON_MORTAR：迫击海雷筒（越障重迫击炮超大 AOE）
			var cd_sec: float = maxf(0.95, (0.34 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			weapon_fired.emit({
				"style": "depth_bomb",
				"is_lob": true,
				"origin": global_position,
				"lob_target": target_pos,
				"lob_duration": 0.56,
				"blast_radius": 175.0 + float(grade) * 12.0,
				"damage": maxi(28, int(round(float(base_atk + atk_bonus) * 1.15))),
				"tint": Color(1.0, 0.52, 0.22),
				"sfx": "kill",
			})
		25: # BOOK_CANNON_FLAK：霰弹火铳（5 发锥形霰弹强击退）
			var cd_sec: float = maxf(0.45, (0.26 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			var pellets: int = 5 + (2 if grade >= 5 else 0)
			for n in range(pellets):
				var ang: float = (float(n) - float(pellets - 1) * 0.5) * 0.13 + randf_range(-0.03, 0.03)
				var d: Vector2 = aim_dir.rotated(ang)
				weapon_fired.emit({
					"style": "flak_pellet",
					"origin": global_position + d * 28.0,
					"dir": d,
					"speed": 840.0,
					"damage": maxi(7, int(round(float(base_atk) * 0.45)) + int(round(float(atk_bonus) * 0.55))),
					"pierce": 1,
					"pierce_def": pierce_def,
					"lifesteal_pct": lifesteal,
					"knock_mult": 1.7,
					"radius": 10.0,
					"lifetime": 0.42,
					"tint": Color(1.0, 0.78, 0.34),
					"sfx": "hit",
				})
		26: # BOOK_GUN_FLINT：深海燧发枪（超高速精准穿甲狙击弹）
			var cd_sec: float = maxf(0.42, (0.25 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			weapon_fired.emit({
				"style": "sniper_round",
				"origin": global_position + aim_dir * 30.0,
				"dir": aim_dir,
				"speed": 1360.0,
				"damage": maxi(18, int(round(float(base_atk + atk_bonus) * 1.15))),
				"pierce": 2 + (1 if grade >= 4 else 0),
				"pierce_def": true,
				"lifesteal_pct": lifesteal,
				"radius": 11.0,
				"lifetime": 0.90,
				"tint": Color(0.84, 0.94, 1.0),
				"sfx": "hit",
			})
		27: # BOOK_GUN_BUBBLE：连发气泡机枪（极高频高压水泡弹雨）
			var cd_sec: float = maxf(0.14, (0.16 * float(cd_turns)) / spd_scale)
			_weapon_cds[key] = cd_sec
			var d: Vector2 = aim_dir.rotated(randf_range(-0.09, 0.09))
			weapon_fired.emit({
				"style": "bubble_shot",
				"origin": global_position + d * 28.0,
				"dir": d,
				"speed": 880.0,
				"damage": maxi(6, int(round(float(base_atk) * 0.42)) + int(round(float(atk_bonus) * 0.65))),
				"pierce": 1,
				"pierce_def": pierce_def,
				"lifesteal_pct": lifesteal,
				"radius": 11.0,
				"lifetime": 0.85,
				"tint": Color(0.55, 0.94, 1.0),
				"sfx": "hit",
			})


func _tick_book_potions() -> void:
	var hp: int = int(stats.get("hp", 100))
	var max_hp: int = maxi(1, int(stats.get("max_hp", 100)))
	for idx in range(book_placements.size()):
		var p: Dictionary = book_placements[idx]
		var bid: int = int(p.get("id", 0))
		if bid != 7 and bid != 8 and bid != 9:
			continue
		var key := "slot_%d" % idx
		if float(_weapon_cds.get(key, 0.0)) > 0.0:
			continue
		var cd_turns: int = maxi(3, int(p.get("cooldown", 5)))
		var grade: int = clampi(int(p.get("grade", 1)), 1, 6)
		if bid == 7 and hp <= int(float(max_hp) * 0.85):
			_weapon_cds[key] = float(cd_turns) * 1.4
			book_potion_triggered.emit(bid, grade)
		elif bid == 8:
			_weapon_cds[key] = float(cd_turns) * 1.8
			book_potion_triggered.emit(bid, grade)
		elif bid == 9 and hp <= int(float(max_hp) * 0.45):
			_weapon_cds[key] = float(cd_turns) * 2.0
			book_potion_triggered.emit(bid, grade)


func _pick_target(enemies: Array, max_range: float) -> Node2D:
	var best: Node2D = null
	var best_score: float = INF
	var mouse_dir: Vector2 = Vector2.ZERO
	if mouse_world_pos != Vector2.ZERO:
		var md: Vector2 = mouse_world_pos - global_position
		if md.length_squared() > 64.0:
			mouse_dir = md.normalized()

	for raw_e in enemies:
		if not (raw_e is Node2D) or not is_instance_valid(raw_e):
			continue
		var e: Node2D = raw_e
		if e.has_method("is_alive") and not bool(e.call("is_alive")):
			continue
		var diff: Vector2 = e.global_position - global_position
		var dist: float = diff.length()
		if dist > max_range:
			continue
		# 距离得分 + 鼠标方向软优先（鼠标指向的敌人得分打 0.62 折，方便手动集火）
		var score: float = dist
		if mouse_dir != Vector2.ZERO and dist > 1.0:
			var align: float = diff.normalized().dot(mouse_dir)
			if align > 0.72:
				score *= 0.62
		if score < best_score:
			best_score = score
			best = e
	return best


func _preload_walk_frames() -> void:
	for act in ["walk_down", "walk_up", "walk_left", "walk_right"]:
		var arr: Array[Texture2D] = []
		for f in range(8):
			var t: Texture2D = SpriteLib.tex("anim_v4/%s_%03d" % [act, f])
			if t != null:
				arr.append(t)
		_anim_frames[act] = arr


func _current_anim_key() -> String:
	if absf(facing_dir.x) > absf(facing_dir.y):
		return "walk_right" if facing_dir.x >= 0.0 else "walk_left"
	return "walk_down" if facing_dir.y >= 0.0 else "walk_up"


func _current_sprite_tex() -> Texture2D:
	var key: String = _current_anim_key()
	var arr: Array = _anim_frames.get(key, [])
	if not arr.is_empty():
		var idx: int = 0
		if velocity.length_squared() > 25.0 or _dash_t > 0.0:
			idx = int(floor(_walk_phase * float(arr.size()))) % arr.size()
		return arr[idx] as Texture2D
	return SpriteLib.tex("player")


func _draw() -> void:
	# 1) 冲刺海泡残影（世界坐标转局部绘制）
	for g in _ghosts:
		var gpos: Vector2 = to_local(g["pos"])
		var gtex: Texture2D = g["tex"]
		var ga: float = float(g["alpha"])
		_draw_aligned_player(gtex, gpos, Color(0.45, 0.94, 1.0, ga))

	# 2) 脚底深海光影 + 冲刺充能弧
	draw_circle(Vector2(0.0, 26.0), 22.0, Color(0.01, 0.06, 0.10, 0.45))
	if _dash_cd > 0.0:
		var ratio: float = dash_cooldown_ratio()
		draw_arc(Vector2(0.0, 26.0), 26.0, -PI * 0.5, -PI * 0.5 + TAU * ratio, 24,
			Color(0.42, 0.92, 1.0, 0.72), 3.0, true)
	elif _iframe_t > 0.0:
		draw_arc(Vector2(0.0, 26.0), 28.0, 0.0, TAU, 24,
			Color(0.75, 0.98, 1.0, 0.75), 2.5, true)

	# 3) 书页已装武器的环绕微影（直观展示构筑生效）
	_draw_orbiting_weapons()

	# 4) 主角精灵（待机轻浮 + 受伤闪烁 + 冲刺流光）
	var tex: Texture2D = _current_sprite_tex()
	var bob: float = sin(_bob_t * 3.8) * 2.2 if velocity.length_squared() < 25.0 else 0.0
	var tint := Color.WHITE
	if _hit_flash_t > 0.0:
		tint = Color(1.8, 0.55, 0.55, 1.0)
	elif _dash_t > 0.0:
		tint = Color(0.78, 0.98, 1.0, 0.92)
	elif _iframe_t > 0.0 and int(floor(_bob_t * 22.0)) % 2 == 0:
		tint = Color(1.0, 1.0, 1.0, 0.65)

	if tex != null:
		_draw_aligned_player(tex, Vector2(0.0, bob), tint)
	else:
		draw_circle(Vector2(0.0, bob), 24.0, MtPalette.ACCENT)

	# 5) 自动开火锁定准星方向指示
	if (fire_held or auto_fire_toggle) and _locked_target != null and is_instance_valid(_locked_target):
		var local_t: Vector2 = to_local(_locked_target.global_position)
		if local_t.length() > 36.0:
			var nd: Vector2 = local_t.normalized()
			draw_line(nd * 30.0, nd * 46.0, Color(0.48, 0.95, 1.0, 0.72), 2.6, true)


func _draw_aligned_player(tex: Texture2D, offset: Vector2, modulate: Color) -> void:
	var content_center_y: float = (ANIM_CONTENT_TOP + ANIM_CONTENT_BOTTOM) * 0.5
	var shift_y: float = (ANIM_CANVAS * 0.5 - content_center_y) * (DRAW_SIZE / ANIM_CANVAS)
	var rect := Rect2(offset + Vector2(-DRAW_SIZE * 0.5, -DRAW_SIZE * 0.5 + shift_y - 10.0),
		Vector2(DRAW_SIZE, DRAW_SIZE))
	draw_texture_rect(tex, rect, false, modulate)


func _draw_orbiting_weapons() -> void:
	var weapons: Array = []
	for p in book_placements:
		var bid: int = int(p.get("id", 0))
		if bool(p.get("is_weapon", false)) or bid == 10:
			weapons.append(p)
	if weapons.is_empty():
		return
	var n: int = weapons.size()
	for i in range(n):
		var p: Dictionary = weapons[i]
		var ang: float = _orbit_t + float(i) * (TAU / float(n))
		var pos := Vector2(cos(ang) * 44.0, sin(ang) * 34.0 - 4.0)
		var sp_name: String = String(p.get("sprite", ""))
		var wtex: Texture2D = SpriteLib.tex(sp_name)
		var gcol := Color.from_string(String(p.get("grade_color", "#70e0ff")), Color(0.5, 0.92, 1.0))
		draw_circle(pos, 11.0, Color(gcol.r, gcol.g, gcol.b, 0.22))
		if wtex != null:
			draw_texture_rect(wtex, Rect2(pos - Vector2(11.0, 11.0), Vector2(22.0, 22.0)), false,
				Color(1.0, 1.0, 1.0, 0.85))
