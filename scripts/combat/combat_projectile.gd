class_name CombatProjectile
extends Area2D

## 2.0 即时动作弹幕 / 剑气 / 追踪法球 / 连锁闪电 / 回旋镖 / 爆裂炮弹 / 漩涡法阵。
##
## 物理分层约定：
##   Layer 1 (bit 1)  = 墙壁与礁石障碍
##   Layer 2 (bit 2)  = 玩家受击体
##   Layer 3 (bit 4)  = 敌人受击体
##   Layer 4 (bit 8)  = 玩家弹幕
##   Layer 5 (bit 16) = 敌方弹幕

signal hit_enemy(enemy: Node, damage: int, pierce_def: bool, lifesteal_pct: int, hit_pos: Vector2, hit_dir: Vector2, meta: Dictionary)
signal hit_player(damage: int, source_name: String, hit_pos: Vector2)
signal detonated(world_pos: Vector2, radius: float, damage: int, from_player: bool)
signal vortex_ticked(world_pos: Vector2, radius: float, damage: int, pull_strength: float, dt: float)

var from_player: bool = true
var style: String = "tide_slash"
var dir: Vector2 = Vector2.RIGHT
var speed: float = 680.0
var damage: int = 12
var pierce_left: int = 1
var pierce_def: bool = false
var lifesteal_pct: int = 0
var knock_mult: float = 1.0
var slow_sec: float = 0.0
var chain_count: int = 0
var explode_radius: float = 0.0
var tint: Color = Color(0.45, 0.92, 1.0, 1.0)
var radius: float = 16.0
var lifetime: float = 1.2
var source_name: String = "深海魔物"

## 追踪参数（法杖奥术弹）
var homing_turn: float = 0.0
var enemy_provider: Callable = Callable()

## 回旋镖参数（飞刀系）
var is_boomerang: bool = false
var return_owner: Node2D = null
var _returning: bool = false

## 抛物线炸弹/迫击炮参数
var is_lob: bool = false
var lob_start: Vector2 = Vector2.ZERO
var lob_target: Vector2 = Vector2.ZERO
var lob_duration: float = 0.65
var lob_blast_radius: float = 148.0

## 漩涡法阵参数（漩涡权杖）
var is_vortex: bool = false
var vortex_radius: float = 128.0
var _vortex_tick_t: float = 0.0

var _age: float = 0.0
var _paused: bool = false
var _hit_ids: Dictionary = {}
var _spin_ang: float = 0.0


func _ready() -> void:
	monitoring = not is_lob and not is_vortex
	monitorable = false
	if from_player:
		collision_layer = 8
		collision_mask = 1 | 4
	else:
		collision_layer = 16
		collision_mask = 1 | 2

	if not is_vortex:
		var shape := CircleShape2D.new()
		shape.radius = radius
		var col := CollisionShape2D.new()
		col.shape = shape
		add_child(col)
		if not is_lob:
			body_entered.connect(_on_body_entered)

	rotation = dir.angle()
	z_index = 14 if is_vortex else 18


func set_paused(p: bool) -> void:
	_paused = p


func _physics_process(delta: float) -> void:
	if _paused:
		return
	_age += delta
	_spin_ang += delta * 14.0

	if is_vortex:
		_vortex_tick_t += delta
		var do_dmg: int = 0
		if _vortex_tick_t >= 0.38:
			_vortex_tick_t -= 0.38
			do_dmg = damage
		vortex_ticked.emit(global_position, vortex_radius, do_dmg, 165.0, delta)
		queue_redraw()
		if _age >= lifetime:
			queue_free()
		return

	if is_lob:
		var t: float = clampf(_age / maxf(0.05, lob_duration), 0.0, 1.0)
		var ground_pos: Vector2 = lob_start.lerp(lob_target, t)
		var arc_h: float = sin(t * PI) * 108.0
		global_position = ground_pos + Vector2(0.0, -arc_h)
		queue_redraw()
		if t >= 1.0:
			detonated.emit(lob_target, lob_blast_radius, damage, from_player)
			queue_free()
		return

	if is_boomerang:
		if not _returning and _age >= lifetime * 0.45:
			_returning = true
			_hit_ids.clear() # 返航可造成第二段伤害！
		if _returning and return_owner != null and is_instance_valid(return_owner):
			var back: Vector2 = return_owner.global_position - global_position
			if back.length() < 34.0:
				queue_free()
				return
			dir = back.normalized()
		global_position += dir * speed * delta
		rotation = _spin_ang
		queue_redraw()
		if _age >= lifetime * 1.45:
			queue_free()
		return

	if _age >= lifetime:
		if explode_radius > 0.0:
			detonated.emit(global_position, explode_radius, damage, from_player)
		queue_free()
		return

	# 自动追踪微调（海光法杖）
	if homing_turn > 0.0 and enemy_provider.is_valid():
		var target: Node2D = _nearest_enemy()
		if target != null:
			var want: Vector2 = (target.global_position - global_position).normalized()
			var max_step: float = homing_turn * delta
			var diff_ang: float = wrapf(dir.angle_to(want), -PI, PI)
			dir = dir.rotated(clampf(diff_ang, -max_step, max_step)).normalized()
			rotation = dir.angle()

	global_position += dir * speed * delta
	queue_redraw()


func _nearest_enemy() -> Node2D:
	var raw: Variant = enemy_provider.call()
	if typeof(raw) != TYPE_ARRAY:
		return null
	var best: Node2D = null
	var best_d: float = 520.0
	for e in (raw as Array):
		if e is Node2D and is_instance_valid(e):
			var d: float = (e as Node2D).global_position.distance_to(global_position)
			if d < best_d:
				best_d = d
				best = e
	return best


func _on_body_entered(body: Node) -> void:
	if _paused or is_queued_for_deletion():
		return

	if body is TileMapLayer or body is StaticBody2D:
		if is_boomerang and not _returning:
			_returning = true
			_hit_ids.clear()
			return
		if explode_radius > 0.0:
			detonated.emit(global_position, explode_radius, damage, from_player)
		queue_free()
		return

	if from_player:
		if body.has_method("is_enemy_actor") and bool(body.call("is_enemy_actor")):
			var iid: int = body.get_instance_id()
			if _hit_ids.has(iid):
				return
			_hit_ids[iid] = true
			if explode_radius > 0.0:
				detonated.emit(global_position, explode_radius, damage, true)
				queue_free()
				return
			var meta := {
				"knock_mult": knock_mult,
				"slow_sec": slow_sec,
				"chain_count": chain_count,
				"style": style,
			}
			hit_enemy.emit(body, damage, pierce_def, lifesteal_pct, global_position, dir, meta)
			pierce_left -= 1
			if pierce_left <= 0 and not is_boomerang:
				queue_free()
	else:
		if body.has_method("is_player_actor") and bool(body.call("is_player_actor")):
			hit_player.emit(damage, source_name, global_position)
			queue_free()


func _draw() -> void:
	if is_vortex:
		_draw_vortex()
		return
	if is_lob:
		_draw_depth_bomb()
		return

	match style:
		"tide_slash", "sword_wave", "abyss_cleave":
			_draw_crescent_wave()
		"frost_thrust":
			_draw_frost_thrust()
		"arcane_homing":
			_draw_arcane_orb()
		"storm_chain":
			_draw_storm_bolt()
		"dagger_bolt":
			_draw_dagger_bolt()
		"boomerang":
			_draw_boomerang()
		"spear_lance":
			_draw_spear_lance()
		"cannon_shell":
			_draw_cannon_shell()
		"flak_pellet":
			_draw_flak_pellet()
		"sniper_round":
			_draw_sniper_round()
		"bubble_shot":
			_draw_bubble_shot()
		"whale_twin":
			_draw_whale_twin()
		"enemy_orb":
			_draw_enemy_orb()
		_:
			draw_circle(Vector2.ZERO, radius * 0.7, tint)


func _draw_crescent_wave() -> void:
	var scale_k: float = 1.65 if style == "abyss_cleave" else (1.35 if style == "sword_wave" else 1.15)
	var r: float = radius * scale_k
	var fade: float = clampf(1.0 - (_age / maxf(0.05, lifetime)) * 0.42, 0.25, 1.0)
	var glow := Color(tint.r, tint.g, tint.b, 0.30 * fade)
	var main := Color(tint.r, tint.g, tint.b, 0.90 * fade)
	var core := Color(0.95, 0.99, 1.0, 0.95 * fade)

	draw_arc(Vector2(-r * 0.35, 0.0), r * 1.12, -1.08, 1.08, 20, glow, 16.0 if style == "abyss_cleave" else 13.0, true)
	draw_arc(Vector2(-r * 0.30, 0.0), r, -1.0, 1.0, 20, main, 8.0 if style == "abyss_cleave" else 6.0, true)
	draw_arc(Vector2(-r * 0.26, 0.0), r * 0.96, -0.84, 0.84, 16, core, 3.0, true)


func _draw_frost_thrust() -> void:
	draw_line(Vector2(-32.0, 0.0), Vector2(22.0, 0.0), Color(0.55, 0.92, 1.0, 0.35), 11.0, true)
	var pts := PackedVector2Array([
		Vector2(28.0, 0.0), Vector2(6.0, -7.0), Vector2(-24.0, 0.0), Vector2(6.0, 7.0),
	])
	draw_colored_polygon(pts, tint)
	draw_line(Vector2(-16.0, 0.0), Vector2(24.0, 0.0), Color(0.94, 0.99, 1.0, 0.96), 2.6, true)


func _draw_arcane_orb() -> void:
	var pulse: float = 1.0 + 0.14 * sin(_age * 18.0)
	draw_circle(Vector2.ZERO, radius * 1.45 * pulse, Color(tint.r, tint.g, tint.b, 0.28))
	draw_circle(Vector2.ZERO, radius * 0.92 * pulse, tint)
	draw_arc(Vector2.ZERO, radius * 1.12, _spin_ang, _spin_ang + PI * 1.3, 14, Color(0.92, 0.96, 1.0, 0.80), 2.2, true)
	draw_circle(Vector2(-3.0, -3.0), radius * 0.42, Color(0.95, 0.99, 1.0, 0.95))


func _draw_storm_bolt() -> void:
	draw_circle(Vector2.ZERO, radius * 1.3, Color(0.76, 0.50, 1.0, 0.30))
	var zig := PackedVector2Array([
		Vector2(-22.0, -3.0), Vector2(-8.0, 6.0), Vector2(4.0, -6.0), Vector2(22.0, 0.0),
	])
	draw_polyline(zig, Color(1.0, 0.94, 0.48, 0.98), 4.2, true)
	draw_circle(Vector2(6.0, 0.0), 6.0, Color(0.98, 0.96, 1.0, 0.95))


func _draw_vortex() -> void:
	var fade: float = clampf(1.0 - maxf(0.0, (_age - lifetime * 0.72) / (lifetime * 0.28)), 0.0, 1.0)
	draw_circle(Vector2.ZERO, vortex_radius, Color(0.24, 0.52, 0.96, 0.14 * fade))
	for i in range(3):
		var a0: float = _spin_ang * 0.7 + float(i) * (TAU / 3.0)
		draw_arc(Vector2.ZERO, vortex_radius * 0.90, a0, a0 + 1.45, 18, Color(0.54, 0.86, 1.0, 0.65 * fade), 4.0, true)
		draw_arc(Vector2.ZERO, vortex_radius * 0.55, -a0, -a0 + 1.65, 14, Color(0.76, 0.60, 1.0, 0.75 * fade), 3.4, true)
	draw_circle(Vector2.ZERO, 16.0, Color(0.82, 0.96, 1.0, 0.55 * fade))


func _draw_dagger_bolt() -> void:
	var pts := PackedVector2Array([
		Vector2(18.0, 0.0), Vector2(-6.0, -5.5), Vector2(-14.0, 0.0), Vector2(-6.0, 5.5),
	])
	draw_colored_polygon(pts, tint)
	draw_line(Vector2(-24.0, 0.0), Vector2(12.0, 0.0), Color(0.92, 1.0, 0.96, 0.85), 2.4, true)


func _draw_boomerang() -> void:
	var pts := PackedVector2Array([
		Vector2(-18.0, -8.0), Vector2(2.0, -16.0), Vector2(18.0, -2.0),
		Vector2(10.0, 16.0), Vector2(2.0, 2.0), Vector2(-10.0, 0.0),
	])
	draw_colored_polygon(pts, tint)
	draw_arc(Vector2.ZERO, 18.0, 0.0, TAU, 16, Color(0.85, 1.0, 0.90, 0.42), 2.0, true)


func _draw_spear_lance() -> void:
	draw_line(Vector2(-36.0, 0.0), Vector2(26.0, 0.0), Color(tint.r, tint.g, tint.b, 0.32), 11.0, true)
	draw_line(Vector2(-32.0, 0.0), Vector2(24.0, 0.0), tint, 4.6, true)
	var tip := PackedVector2Array([
		Vector2(30.0, 0.0), Vector2(10.0, -7.0), Vector2(14.0, 0.0), Vector2(10.0, 7.0),
	])
	draw_colored_polygon(tip, Color(0.96, 0.99, 1.0, 0.96))


func _draw_cannon_shell() -> void:
	draw_line(Vector2(-26.0, 0.0), Vector2(0.0, 0.0), Color(1.0, 0.56, 0.22, 0.55), 11.0, true)
	draw_circle(Vector2.ZERO, 12.5, Color(0.16, 0.20, 0.26, 1.0))
	draw_arc(Vector2.ZERO, 12.5, 0.0, TAU, 18, Color(1.0, 0.72, 0.26, 0.95), 2.6, true)
	draw_circle(Vector2(3.0, -2.0), 4.5, Color(1.0, 0.88, 0.46, 0.95))


func _draw_flak_pellet() -> void:
	draw_line(Vector2(-18.0, 0.0), Vector2(6.0, 0.0), Color(1.0, 0.72, 0.26, 0.65), 6.0, true)
	draw_circle(Vector2(4.0, 0.0), 6.0, Color(1.0, 0.90, 0.55, 0.98))


func _draw_sniper_round() -> void:
	draw_line(Vector2(-48.0, 0.0), Vector2(18.0, 0.0), Color(0.65, 0.86, 1.0, 0.42), 6.0, true)
	draw_line(Vector2(-30.0, 0.0), Vector2(22.0, 0.0), Color(1.0, 0.96, 0.72, 0.98), 3.0, true)


func _draw_bubble_shot() -> void:
	draw_circle(Vector2.ZERO, radius * 0.92, Color(0.45, 0.92, 1.0, 0.45))
	draw_arc(Vector2.ZERO, radius * 0.92, 0.0, TAU, 14, Color(0.82, 0.98, 1.0, 0.92), 2.2, true)
	draw_circle(Vector2(-3.0, -3.0), radius * 0.30, Color(1.0, 1.0, 1.0, 0.92))


func _draw_whale_twin() -> void:
	draw_arc(Vector2(-6.0, 0.0), radius * 1.15, -0.9, 0.9, 14, Color(1.0, 0.86, 0.44, 0.85), 5.5, true)
	draw_arc(Vector2(-3.0, 0.0), radius * 1.1, -0.75, 0.75, 12, Color(0.96, 0.99, 1.0, 0.95), 2.4, true)


func _draw_depth_bomb() -> void:
	var t: float = clampf(_age / maxf(0.05, lob_duration), 0.0, 1.0)
	var local_target: Vector2 = to_local(lob_target)
	draw_circle(local_target, lob_blast_radius * t, Color(1.0, 0.52, 0.18, 0.14))
	draw_arc(local_target, lob_blast_radius, 0.0, TAU, 36, Color(1.0, 0.72, 0.25, 0.65), 2.5, true)
	draw_circle(Vector2.ZERO, 15.0, Color(0.14, 0.20, 0.26, 1.0))
	draw_arc(Vector2.ZERO, 15.0, 0.0, TAU, 20, Color(1.0, 0.75, 0.28, 0.95), 2.5, true)
	var pulse: float = 0.5 + 0.5 * sin(_age * 24.0)
	draw_circle(Vector2.ZERO, 6.0 + pulse * 2.5, Color(1.0, 0.42, 0.16, 0.95))


func _draw_enemy_orb() -> void:
	var pulse: float = 1.0 + 0.12 * sin(_age * 14.0)
	draw_circle(Vector2.ZERO, radius * 1.45 * pulse, Color(tint.r, tint.g, tint.b, 0.26))
	draw_circle(Vector2.ZERO, radius * 0.96 * pulse, tint)
	draw_arc(Vector2.ZERO, radius * 0.98 * pulse, 0.0, TAU, 18, Color(1.0, 0.88, 0.92, 0.85), 2.0, true)
	draw_circle(Vector2(-radius * 0.2, -radius * 0.2), radius * 0.42, Color(1.0, 0.96, 0.98, 0.95))
