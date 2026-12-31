class_name EnemyActor
extends CharacterBody2D

## 2.0 智能游走敌人（CharacterBody2D）。
##
## 告别固定路线：
##   · 自由漫游（WANDER）：自然选点游动、遇礁石柔和转向、短暂停顿观望
##   · 智能战斗原型：
##       - HUNTER（游猎近战）：斜向包抄 + 红色地面扇形/圆形前摇预警 + 扑击
##       - KITER（风筝远程）：维持 250~420px 距离、近了会后撤、蓄力发光环 + 发射可躲避弹幕
##       - BRUTE（重装/BOSS）：宽幅红圈震荡波 + 多方向弹幕交替
##   · 群体分距（Boids Separation）：同伴间自然散开包抄，不叠成一团

const SpriteLib = preload("res://scripts/core/sprite_lib.gd")
const MtPalette = preload("res://scripts/core/mt_palette.gd")

signal died(enemy: EnemyActor)
signal melee_strike_landed(enemy: EnemyActor, world_pos: Vector2, radius: float, damage: int, is_cone: bool, cone_dir: Vector2, cone_half_angle: float)
signal projectile_fired(spec: Dictionary)
signal inspected(enemy: EnemyActor)
signal boss_phase_changed(enemy: EnemyActor, phase: int)
signal summon_requested(owner: EnemyActor)
signal support_cast(enemy: EnemyActor)

enum AiArchetype { HUNTER, KITER, BRUTE, SUPPORT, SUMMONER }
enum AiState { WANDER, CHASE, WINDUP, RECOVER }

var monster_id: int = 0
var origin_cell: Vector2i = Vector2i(-1, -1) ## -1 表示大房间补充巡逻怪
var monster_name: String = "深海魔物"
var sprite_name: String = "slime"
var max_hp: int = 80
var hp: int = 80
var atk: int = 18
var def: int = 0
var gold_reward: int = 10
var exp_reward: int = 8
var is_boss: bool = false
## Boss 血量阶段：1=满血，2=≤66%，3=≤33%；阶段切换会重置出手冷却并强化弹幕。
var boss_phase: int = 1
var atk_speed: float = 1.0

var archetype: AiArchetype = AiArchetype.HUNTER
var state: AiState = AiState.WANDER
var paused: bool = false
var combat_speed_mult: float = 1.0

var _player_ref: Node2D = null
var _peers_provider: Callable = Callable()

var _move_speed: float = 145.0
var _aggro_range: float = 540.0
var _attack_range: float = 132.0
var _flank_sign: float = 1.0

var _wander_dir: Vector2 = Vector2.RIGHT
var _wander_timer: float = 1.2
var _wander_pause: float = 0.0

var _windup_t: float = 0.0
var _windup_dur: float = 0.56
var _attack_dir: Vector2 = Vector2.RIGHT
var _attack_kind: String = "melee_cone" ## melee_cone | aoe_slam | ranged_orb | boss_ring
var _attack_radius: float = 132.0
var _recover_t: float = 0.0
var _attack_cd: float = 0.0

var _knockback: Vector2 = Vector2.ZERO
var _hit_flash_t: float = 0.0
var _slow_t: float = 0.0
var _bob_t: float = 0.0
var _aggroed: bool = false
var _hovered: bool = false
var _dead: bool = false
var _boss_phase_toggle: int = 0
## 辅助/召唤型专属状态
var shield: int = 0
var _support_cd: float = 1.6
var _summon_cd: float = 3.2
var _haste_t: float = 0.0

var _tex: Texture2D = null
var _draw_radius: float = 34.0


func setup_from_def(def_dict: Dictionary, cell: Vector2i, player: Node2D, peers_cb: Callable) -> void:
	monster_id = int(def_dict.get("id", 0))
	origin_cell = cell
	monster_name = String(def_dict.get("name", "深海魔物"))
	sprite_name = String(def_dict.get("sprite", "slime"))
	max_hp = maxi(20, int(def_dict.get("hp", 80)))
	hp = max_hp
	atk = maxi(8, int(def_dict.get("atk", 18)))
	def = maxi(0, int(def_dict.get("def", 0)))
	gold_reward = int(def_dict.get("gold", 10))
	exp_reward = int(def_dict.get("exp", 8))
	is_boss = bool(def_dict.get("is_boss", false))
	atk_speed = clampf(float(def_dict.get("speed", 1.0)), 0.6, 2.2)

	_player_ref = player
	_peers_provider = peers_cb
	_flank_sign = 1.0 if (randi() % 2 == 0) else -1.0
	_bob_t = randf() * TAU
	_wander_dir = Vector2.RIGHT.rotated(randf() * TAU)
	_wander_timer = randf_range(0.9, 2.4)
	_attack_cd = randf_range(0.35, 0.95)

	_classify_archetype()
	_tex = SpriteLib.tex(sprite_name)
	_draw_radius = 46.0 if is_boss else 32.0


func _classify_archetype() -> void:
	var low := (sprite_name + " " + monster_name).to_lower()
	if is_boss:
		archetype = AiArchetype.BRUTE
		_move_speed = 138.0
		_aggro_range = 820.0
		_attack_range = 175.0
		return

	# Phase3 辅助/召唤：旧怪池里的「海皇侍从」负责给同伴加护盾与急速，
	# 「引魂灯笼鱼」负责周期召唤小水母；普通怪保持原三型。
	if low.find("侍从") >= 0 or low.find("歌姬") >= 0 or low.find("siren") >= 0:
		archetype = AiArchetype.SUPPORT
		_move_speed = 154.0
		_aggro_range = 650.0
		_attack_range = 0.0
		return
	if low.find("灯笼") >= 0 or low.find("祭司") >= 0 or low.find("summon") >= 0:
		archetype = AiArchetype.SUMMONER
		_move_speed = 142.0
		_aggro_range = 660.0
		_attack_range = 0.0
		return

	if low.find("bat") >= 0 or low.find("mage") >= 0 or low.find("wizard") >= 0 \
			or low.find("jelly") >= 0 or low.find("eye") >= 0 or low.find("siren") >= 0 \
			or low.find("witch") >= 0 or low.find("priest") >= 0 or low.find("dragon") >= 0 \
			or low.find("水母") >= 0 or low.find("法") >= 0 or low.find("歌") >= 0 \
			or low.find("祭司") >= 0 or low.find("鳗") >= 0 or low.find("鳐") >= 0:
		archetype = AiArchetype.KITER
		_move_speed = 148.0
		_aggro_range = 620.0
		_attack_range = 420.0
	elif low.find("crab") >= 0 or low.find("golem") >= 0 or low.find("knight") >= 0 \
			or low.find("turtle") >= 0 or low.find("蟹") >= 0 or low.find("傀儡") >= 0 \
			or low.find("甲") >= 0 or low.find("盾") >= 0 or low.find("卫") >= 0:
		archetype = AiArchetype.BRUTE
		_move_speed = 122.0
		_aggro_range = 520.0
		_attack_range = 148.0
	else:
		archetype = AiArchetype.HUNTER
		_move_speed = 168.0
		_aggro_range = 560.0
		_attack_range = 126.0


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1 | 2 | 4
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	z_index = 11

	var col := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 36.0 if is_boss else 25.0
	col.shape = shape
	add_child(col)


func is_enemy_actor() -> bool:
	return true


func is_alive() -> bool:
	return not _dead and hp > 0


func set_hovered(h: bool) -> void:
	if _hovered != h:
		_hovered = h
		queue_redraw()


func get_inspect_dict() -> Dictionary:
	var arch_zh := "游猎近战"
	if archetype == AiArchetype.KITER:
		arch_zh = "远程风筝"
	elif archetype == AiArchetype.BRUTE:
		arch_zh = "重装震击" if not is_boss else "区域首领"
	elif archetype == AiArchetype.SUPPORT:
		arch_zh = "辅助祭司 · 护盾/急速"
	elif archetype == AiArchetype.SUMMONER:
		arch_zh = "召唤灯笼 · 周期唤灵"
	return {
		"id": monster_id,
		"name": monster_name,
		"sprite": sprite_name,
		"hp": hp,
		"max_hp": max_hp,
		"atk": atk,
		"def": def,
		"gold": gold_reward,
		"exp": exp_reward,
		"is_boss": is_boss,
		"can_defeat": true,
		"safe": not is_boss,
		"verdict_text": "实时走位闪避 · %s" % arch_zh,
	}


func take_damage(raw_dmg: int, pierce_def: bool, knock_dir: Vector2, knock_mult: float = 1.0) -> int:
	if _dead:
		return 0
	var eff_def: int = 0 if pierce_def else (def / 2)
	var dealt: int = maxi(4, raw_dmg - eff_def)
	if shield > 0:
		var absorbed: int = mini(shield, dealt)
		shield -= absorbed
		dealt -= absorbed
	var shield_absorbed: bool = dealt <= 0 and shield >= 0
	hp = maxi(0, hp - dealt)
	_aggroed = true
	_hit_flash_t = 0.16
	var kb_scale: float = (0.35 if is_boss else 1.0) * knock_mult
	if knock_dir.length_squared() > 0.001:
		_knockback = knock_dir.normalized() * (220.0 * kb_scale)
	if hp <= 0:
		_dead = true
		died.emit(self)
	elif is_boss:
		var ratio := float(hp) / float(maxi(1, max_hp))
		var next_phase: int = 1
		if ratio <= 0.33:
			next_phase = 3
		elif ratio <= 0.66:
			next_phase = 2
		if next_phase > boss_phase:
			boss_phase = next_phase
			# 转阶段：中断当前后摇/蓄力并更快进入下一轮技能，给玩家清晰节奏变化。
			_attack_cd = 0.0
			_recover_t = 0.0
			if state != AiState.WANDER:
				state = AiState.CHASE
			boss_phase_changed.emit(self, boss_phase)
	queue_redraw()
	return dealt if not shield_absorbed else 0


func grant_support(shield_amount: int, haste_seconds: float) -> void:
	if _dead:
		return
	shield = maxi(shield, shield_amount)
	_haste_t = maxf(_haste_t, haste_seconds)
	queue_redraw()


func apply_slow(duration: float) -> void:
	_slow_t = maxf(_slow_t, duration)


func pull_toward(center: Vector2, strength: float, dt: float) -> void:
	if _dead or is_boss:
		return
	var diff: Vector2 = center - global_position
	var d: float = diff.length()
	if d > 18.0:
		global_position += diff.normalized() * minf(d - 14.0, strength * dt)


func _physics_process(delta: float) -> void:
	_bob_t += delta
	if _dead or paused:
		velocity = Vector2.ZERO
		queue_redraw()
		return

	var dt: float = delta * combat_speed_mult
	if _hit_flash_t > 0.0:
		_hit_flash_t = maxf(0.0, _hit_flash_t - dt)
	if _slow_t > 0.0:
		_slow_t = maxf(0.0, _slow_t - dt)
	if _attack_cd > 0.0:
		_attack_cd = maxf(0.0, _attack_cd - dt)
	if _haste_t > 0.0:
		_haste_t = maxf(0.0, _haste_t - dt)
	# ---- Phase3：辅助祭司给附近友军套盾+急速；召唤灯笼周期请求唤灵 ----
	if archetype == AiArchetype.SUPPORT and not paused and _aggroed:
		_support_cd -= dt
		if _support_cd <= 0.0:
			_support_cd = 3.4
			var gave := false
			if _peers_provider.is_valid():
				var peers: Variant = _peers_provider.call()
				if typeof(peers) == TYPE_ARRAY:
					for mate in peers:
						if not (mate is EnemyActor) or mate == self or not is_instance_valid(mate):
							continue
						var ma: EnemyActor = mate as EnemyActor
						if not ma.is_alive() or ma.global_position.distance_to(global_position) > 360.0:
							continue
						ma.grant_support(maxi(8, int(float(ma.max_hp) * 0.14)), 3.2)
						gave = true
			if gave:
				support_cast.emit(self)
	elif archetype == AiArchetype.SUMMONER and not paused and _aggroed:
		_summon_cd -= dt
		if _summon_cd <= 0.0:
			_summon_cd = 8.5
			summon_requested.emit(self)
	_knockback = _knockback.move_toward(Vector2.ZERO, 960.0 * dt)

	var player_valid: bool = _player_ref != null and is_instance_valid(_player_ref)
	var to_player: Vector2 = (_player_ref.global_position - global_position) if player_valid else Vector2.ZERO
	var dist: float = to_player.length() if player_valid else 9999.0

	if player_valid and dist <= _aggro_range:
		_aggroed = true

	var desired_vel := Vector2.ZERO

	match state:
		AiState.WANDER:
			if _aggroed and player_valid:
				state = AiState.CHASE
			else:
				desired_vel = _step_wander(dt)

		AiState.CHASE:
			if not player_valid:
				state = AiState.WANDER
			else:
				desired_vel = _step_chase(dt, to_player, dist)

		AiState.WINDUP:
			_windup_t += dt
			desired_vel = Vector2.ZERO
			if _windup_t >= _windup_dur:
				_execute_attack()
				state = AiState.RECOVER
				_recover_t = 0.42 if not is_boss else 0.36

		AiState.RECOVER:
			_recover_t -= dt
			desired_vel = Vector2.ZERO
			if _recover_t <= 0.0:
				state = AiState.CHASE

	# 叠加柔和的群体分距力（避免怪物重合成一个点）
	if state == AiState.WANDER or state == AiState.CHASE:
		desired_vel += _separation_force()

	var slow_mult: float = 0.58 if _slow_t > 0.0 else 1.0
	velocity = desired_vel * slow_mult + _knockback
	move_and_slide()

	# 游走撞墙时立刻平滑折返新方向，永不傻顶墙
	if state == AiState.WANDER and get_slide_collision_count() > 0:
		var col := get_slide_collision(0)
		if col != null:
			_wander_dir = _wander_dir.bounce(col.get_normal()).rotated(randf_range(-0.45, 0.45)).normalized()
			_wander_timer = randf_range(0.8, 1.8)

	queue_redraw()


func _step_wander(dt: float) -> Vector2:
	if _wander_pause > 0.0:
		_wander_pause -= dt
		return Vector2.ZERO
	_wander_timer -= dt
	if _wander_timer <= 0.0:
		if randf() < 0.32:
			_wander_pause = randf_range(0.45, 1.15)
		_wander_dir = _wander_dir.rotated(randf_range(-1.8, 1.8)).normalized()
		_wander_timer = randf_range(1.1, 2.5)
	return _wander_dir * (_move_speed * 0.56)


func _step_chase(_dt: float, to_player: Vector2, dist: float) -> Vector2:
	var dir_p: Vector2 = to_player.normalized() if dist > 1.0 else Vector2.RIGHT

	if archetype == AiArchetype.SUPPORT or archetype == AiArchetype.SUMMONER:
		# 辅助/召唤绝不贴近肉搏：保持在队伍中后方 250~430px，距离过近后撤、过远前压。
		_aggroed = true
		if dist < 255.0:
			return (-dir_p + dir_p.orthogonal() * (0.5 * _flank_sign)).normalized() * (_move_speed * 0.92)
		if dist > 440.0:
			return dir_p * _move_speed
		return dir_p.orthogonal() * (_move_speed * 0.62 * _flank_sign)

	if archetype == AiArchetype.KITER:
		# 远程风筝：太近则后撤，适中距离侧移拉扯并蓄力射击，太远则前压
		if _attack_cd <= 0.0 and dist <= _attack_range and dist >= 110.0:
			_begin_windup("ranged_orb", dir_p, 0.62, 0.0)
			return Vector2.ZERO
		if dist < 215.0:
			var retreat: Vector2 = (-dir_p + dir_p.orthogonal() * (0.45 * _flank_sign)).normalized()
			return retreat * (_move_speed * 0.92)
		elif dist > 370.0:
			var approach: Vector2 = (dir_p + dir_p.orthogonal() * (0.25 * _flank_sign)).normalized()
			return approach * _move_speed
		else:
			return dir_p.orthogonal() * (_move_speed * 0.72 * _flank_sign)

	elif archetype == AiArchetype.BRUTE:
		if is_boss and _attack_cd <= 0.0 and dist <= 460.0 and dist > _attack_range:
			_boss_phase_toggle += 1
			if _boss_phase_toggle % 2 == 0:
				_begin_windup("boss_ring", dir_p, 0.72, 0.0)
				return Vector2.ZERO
		if _attack_cd <= 0.0 and dist <= _attack_range:
			_begin_windup("aoe_slam", dir_p, 0.76, _attack_range * 1.05)
			return Vector2.ZERO
		return dir_p * _move_speed

	else: # HUNTER：斜向包抄 + 红扇形扑咬
		if _attack_cd <= 0.0 and dist <= _attack_range:
			_begin_windup("melee_cone", dir_p, 0.56, _attack_range * 1.15)
			return Vector2.ZERO
		var flank_dir: Vector2 = dir_p.rotated(0.36 * _flank_sign)
		if dist < 180.0:
			flank_dir = dir_p
		return flank_dir * _move_speed


func _begin_windup(kind: String, dir: Vector2, dur: float, radius: float) -> void:
	state = AiState.WINDUP
	_attack_kind = kind
	_attack_dir = dir.normalized() if dir.length_squared() > 0.01 else Vector2.RIGHT
	_windup_t = 0.0
	var phase_haste: float = 1.0 + 0.14 * float(maxi(0, boss_phase - 1)) if is_boss else 1.0
	if _haste_t > 0.0:
		phase_haste *= 1.25
	_windup_dur = dur / (clampf(atk_speed, 0.75, 1.55) * phase_haste)
	_attack_radius = radius


func _execute_attack() -> void:
	var phase_haste2: float = 1.0 + 0.20 * float(maxi(0, boss_phase - 1)) if is_boss else 1.0
	if _haste_t > 0.0:
		phase_haste2 *= 1.25
	var base_cd: float = (1.35 if archetype == AiArchetype.HUNTER else 1.75) / (clampf(atk_speed, 0.75, 1.55) * phase_haste2)
	_attack_cd = base_cd

	match _attack_kind:
		"melee_cone":
			# 轻微前冲感 + 扇形判定（玩家走位出红区即可无伤！）
			_knockback += _attack_dir * 180.0
			melee_strike_landed.emit(self, global_position, _attack_radius, atk, true, _attack_dir, 0.85)
		"aoe_slam":
			melee_strike_landed.emit(self, global_position, _attack_radius, int(round(float(atk) * 1.15)), false, _attack_dir, PI)
		"ranged_orb":
			var count: int = (3 + maxi(0, boss_phase - 1)) if is_boss else 1
			for i in range(count):
				var ang: float = (float(i) - float(count - 1) * 0.5) * 0.28
				var d: Vector2 = _attack_dir.rotated(ang)
				projectile_fired.emit({
					"from_player": false,
					"style": "enemy_orb",
					"origin": global_position + d * 28.0,
					"dir": d,
					"speed": 335.0,
					"damage": atk,
					"radius": 13.0,
					"lifetime": 2.4,
					"tint": Color(1.0, 0.30, 0.48, 1.0),
					"source_name": monster_name,
				})
		"boss_ring":
			var spokes: int = 8 + maxi(0, boss_phase - 1) * 4
			var ring_speed: float = 300.0 + float(maxi(0, boss_phase - 1)) * 28.0
			var base_ang: float = _attack_dir.angle()
			for i in range(spokes):
				var d: Vector2 = Vector2.RIGHT.rotated(base_ang + float(i) * (TAU / float(spokes)))
				projectile_fired.emit({
					"from_player": false,
					"style": "enemy_orb",
					"origin": global_position + d * 36.0,
					"dir": d,
					"speed": ring_speed,
					"damage": atk,
					"radius": 14.0,
					"lifetime": 2.6,
					"tint": Color(1.0, 0.24, 0.52, 1.0),
					"source_name": monster_name,
				})
			# 最终首领专属：第3阶段追加一圈交错偏移的寒潮副环（8发），形成双环夹击。
			if monster_id == 81 and boss_phase >= 3:
				for i in range(8):
					var d2: Vector2 = Vector2.RIGHT.rotated(base_ang + (float(i) + 0.5) * (TAU / 8.0))
					projectile_fired.emit({
						"from_player": false,
						"style": "enemy_orb",
						"origin": global_position + d2 * 36.0,
						"dir": d2,
						"speed": 248.0,
						"damage": maxi(1, int(round(float(atk) * 0.82))),
						"radius": 12.0,
						"lifetime": 2.9,
						"tint": Color(0.42, 0.84, 1.0, 1.0),
						"source_name": monster_name,
					})


func _separation_force() -> Vector2:
	if not _peers_provider.is_valid():
		return Vector2.ZERO
	var peers: Variant = _peers_provider.call()
	if typeof(peers) != TYPE_ARRAY:
		return Vector2.ZERO
	var push := Vector2.ZERO
	var min_sep: float = 96.0 if is_boss else 78.0
	for p in peers:
		if p == self or not (p is Node2D) or not is_instance_valid(p):
			continue
		var diff: Vector2 = global_position - (p as Node2D).global_position
		var d: float = diff.length()
		if d > 1.0 and d < min_sep:
			push += diff.normalized() * ((min_sep - d) / min_sep) * 165.0
	return push


func _draw() -> void:
	if _dead:
		return

	# 1) 地面红光预警区（先画在脚下，让玩家清晰预判躲避）
	if state == AiState.WINDUP:
		_draw_telegraph()

	# 2) 脚底阴影与悬浮选中光环
	draw_circle(Vector2(0.0, _draw_radius * 0.72), _draw_radius * 0.72, Color(0.01, 0.05, 0.09, 0.45))
	if _hovered:
		draw_arc(Vector2(0.0, _draw_radius * 0.62), _draw_radius * 0.96, 0.0, TAU, 28,
			Color(0.45, 0.94, 1.0, 0.85), 2.5, true)
	elif is_boss:
		draw_arc(Vector2(0.0, _draw_radius * 0.68), _draw_radius * 0.92, 0.0, TAU, 32,
			Color(1.0, 0.36, 0.38, 0.60), 2.5, true)

	# 3) 怪物精灵本体
	var bob: float = sin(_bob_t * 3.2) * (3.2 if archetype == AiArchetype.KITER else 1.8)
	var tint := Color.WHITE
	if _hit_flash_t > 0.0:
		tint = Color(2.2, 1.2, 1.2, 1.0)
	elif _slow_t > 0.0:
		tint = Color(0.62, 0.90, 1.25, 1.0)
	elif state == AiState.WINDUP:
		var pulse: float = 0.5 + 0.5 * sin(_windup_t * 28.0)
		tint = Color(1.0 + 0.45 * pulse, 0.85, 0.85, 1.0)

	var sz: float = _draw_radius * 2.35
	if _tex != null:
		draw_texture_rect(_tex, Rect2(Vector2(-sz * 0.5, -sz * 0.56 + bob), Vector2(sz, sz)), false, tint)
	else:
		draw_circle(Vector2(0.0, bob), _draw_radius * 0.78, MtPalette.DANGER if is_boss else Color(0.82, 0.38, 0.45))

	# 4) 头顶血条（简洁高对比度）
	var bar_w: float = 86.0 if is_boss else 56.0
	var bar_h: float = 8.0 if is_boss else 6.0
	var bar_y: float = -sz * 0.56 - 10.0
	var ratio: float = clampf(float(hp) / float(maxi(1, max_hp)), 0.0, 1.0)
	draw_rect(Rect2(-bar_w * 0.5 - 1.0, bar_y - 1.0, bar_w + 2.0, bar_h + 2.0), Color(0.02, 0.07, 0.11, 0.85))
	var fill_col := Color(0.95, 0.28, 0.36, 0.96) if is_boss else Color(0.94, 0.40, 0.38, 0.92)
	draw_rect(Rect2(-bar_w * 0.5, bar_y, bar_w * ratio, bar_h), fill_col)
	# Phase3：辅助祭司给的护盾（青蓝外环）与急速（金色小刻印）
	if shield > 0:
		var pulse2: float = 0.55 + 0.35 * sin(_bob_t * 5.0)
		draw_arc(Vector2.ZERO, _draw_radius + 8.0, 0.0, TAU, 28, Color(0.38, 0.86, 1.0, pulse2), 3.0, true)
		draw_rect(Rect2(-bar_w * 0.5, bar_y - 7.0, bar_w, 4.0), Color(0.02, 0.08, 0.12, 0.9))
		draw_rect(Rect2(-bar_w * 0.5, bar_y - 7.0, min(bar_w, float(shield) / maxf(1.0, float(max_hp) * 0.14) * bar_w), 4.0),
			Color(0.40, 0.88, 1.0, 0.96))
	if _haste_t > 0.0:
		draw_circle(Vector2(_draw_radius * 0.62, -_draw_radius * 0.62), 4.5, Color(1.0, 0.86, 0.36, 0.9))


func _draw_telegraph() -> void:
	var p: float = clampf(_windup_t / maxf(0.05, _windup_dur), 0.0, 1.0)
	var fill_col := Color(1.0, 0.22, 0.28, 0.16 + 0.22 * p)
	var edge_col := Color(1.0, 0.38, 0.42, 0.55 + 0.42 * p)

	match _attack_kind:
		"melee_cone":
			var half_ang: float = 0.85
			var base_ang: float = _attack_dir.angle()
			var segs: int = 18
			# 外框扇形
			var outer_pts := PackedVector2Array([Vector2.ZERO])
			var inner_pts := PackedVector2Array([Vector2.ZERO])
			for i in range(segs + 1):
				var a: float = base_ang - half_ang + (half_ang * 2.0) * (float(i) / float(segs))
				outer_pts.append(Vector2.RIGHT.rotated(a) * _attack_radius)
				inner_pts.append(Vector2.RIGHT.rotated(a) * (_attack_radius * p))
			draw_colored_polygon(outer_pts, Color(1.0, 0.22, 0.28, 0.12))
			draw_colored_polygon(inner_pts, fill_col)
			draw_arc(Vector2.ZERO, _attack_radius, base_ang - half_ang, base_ang + half_ang, segs, edge_col, 2.8, true)
			draw_line(Vector2.ZERO, Vector2.RIGHT.rotated(base_ang - half_ang) * _attack_radius, edge_col, 2.2)
			draw_line(Vector2.ZERO, Vector2.RIGHT.rotated(base_ang + half_ang) * _attack_radius, edge_col, 2.2)

		"aoe_slam":
			draw_circle(Vector2.ZERO, _attack_radius, Color(1.0, 0.22, 0.28, 0.10))
			draw_circle(Vector2.ZERO, _attack_radius * p, fill_col)
			draw_arc(Vector2.ZERO, _attack_radius, 0.0, TAU, 36, edge_col, 3.0, true)

		"ranged_orb", "boss_ring":
			var r: float = (54.0 if _attack_kind == "boss_ring" else 36.0) * (1.2 - 0.35 * p)
			draw_arc(Vector2.ZERO, r, 0.0, TAU, 24, Color(1.0, 0.35, 0.62, 0.85), 3.0, true)
			if _attack_kind == "ranged_orb":
				draw_line(_attack_dir * 24.0, _attack_dir * (92.0 + 48.0 * p),
					Color(1.0, 0.38, 0.56, 0.55), 2.2, true)
