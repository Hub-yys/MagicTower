extends SceneTree

## 六章机关 C++ 规则：珊瑚开关/门（可反复切换）、潮汐开关与双态通路、
## 沉船暗墙地标、鲸骨三碑（实时削弱怪物且可拆除/落盘）。
## 样板：2-4=F9、3-5=F19、4-4=F31、5-10=F52。

const SAVE := "user://verify_chapter_mechanics.json"
var g: Object
var checks := 0
var fails := 0

func _initialize() -> void:
	_run.call_deferred()

func _ok(cond: bool, msg: String) -> void:
	checks += 1
	print(("  PASS  " if cond else "  FAIL  ") + msg)
	if not cond:
		fails += 1

func _doc(floor_no: int, px: int, py: int) -> Dictionary:
	return {"version": 2, "floor": floor_no, "px": px, "py": py, "fx": 0, "fy": 1,
		"hp": 999999, "max_hp": 999999, "atk": 9999, "def": 9999, "gold": 50000,
		"exp": 0, "level": 20, "key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "grid": [], "bag": [], "book": [], "pages": []}

func _enter(floor_no: int, px: int, py: int) -> bool:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify(_doc(floor_no, px, py)))
	f.close()
	var ok := bool(g.load_game(SAVE))
	g.set_monster_ai_enabled(false)
	return ok

func _run() -> void:
	g = ClassDB.instantiate("MagicGame")
	g.reset()
	g.set_monster_ai_enabled(false)

	print("=== A. 2-4 珊瑚回廊：守卫把守赤机关；开关切换赤门，蓝门是钥匙备选 ===")
	_ok(_enter(9, 2, 8), "注入测试位：2-4 守卫旁")
	_ok(int(g.get_tile_info(4, 5).type) == 33 and not bool(g.get_tile_info(4, 5).walkable),
		"(4,5) 赤珊瑚门初始闭合、不可通行")
	_ok(int(g.get_tile_info(6, 6).type) == 5, "(6,6) 另设蓝门作为钥匙备选入口")
	_ok(int(g.get_tile_info(2, 6).type) == 31, "(2,6) 赤珊瑚机关藏在守卫身后")
	g.face_to(0, -1)
	var beg: Dictionary = g.begin_combat()
	_ok(String(beg.get("type", "")) == "combat_begin", "可与把守机关的怪物开战")
	for i in range(200):
		var st: Dictionary = g.combat_strike()
		if String(st.get("type", "")) != "combat_strike" or bool(st.get("killed", false)):
			break
	var fin: Dictionary = g.end_combat()
	_ok(String(fin.get("type", "")) == "combat", "击败守卫（%s）" % String(fin.get("type", "")))
	_ok(g.get_player_pos() == Vector2i(2, 7), "击杀后走入原守卫格 (2,7)")
	var sr: Dictionary = g.try_move(0, -1)
	_ok(String(sr.get("type", "")) == "mechanism" and String(sr.get("channel", "")) == "a" and bool(sr.get("open", false)),
		"踩上赤机关 → mechanism/coral/a/open（%s）" % String(sr.get("type", "")))
	_ok(bool(g.get_tile_info(4, 5).walkable) and bool(g.get_tile_info(4, 5).open),
		"赤珊瑚门变为可通行")
	_ok(bool(g.get_mechanism_info().coral_a) and not bool(g.get_mechanism_info().coral_b),
		"机关状态记录 coral_a=true、coral_b=false")
	# 走离机关再踩回来 → 关闭；再踩一次 → 重开
	var back: Dictionary = g.try_move(0, 1)
	_ok(g.get_player_pos() == Vector2i(2, 7), "从机关退回已清空原守卫格")
	var close: Dictionary = g.try_move(0, -1)
	_ok(String(close.get("type", "")) == "mechanism" and not bool(close.get("open", true)),
		"再次踩机关可反复切换 → 赤门闭合")
	_ok(not bool(g.get_tile_info(4, 5).walkable), "闭合后门重新阻挡")
	var reopen: Dictionary = g.try_move(0, 1)
	# 上面的 move 是离开；再踩一次会正对守卫格(2,7)为空，能从那里上行回机关吗？玩家此时在(2,7)，再上行切换
	if g.get_player_pos() == Vector2i(2, 7):
		reopen = g.try_move(0, -1)
	_ok(bool(g.get_tile_info(4, 5).walkable), "第三次踩机关 → 赤门重新打开")
	# 落盘：开关状态必须保留
	_ok(bool(g.save_game(SAVE)), "机关开启状态可保存")
	g.reset()
	_ok(bool(g.load_game(SAVE)), "读档成功")
	_ok(bool(g.get_mechanism_info().coral_a) and bool(g.get_tile_info(4, 5).walkable),
		"读档后 coral_a 仍为 true、赤门仍可通行")

	print("=== B. 3-5 沉船墓场：裂缝暗墙 + 金币线索 ===")
	_ok(_enter(19, 9, 1), "进入 3-5 入口")
	var hidden: Dictionary = g.get_tile_info(8, 9)
	_ok(int(hidden.type) == 22 and String(hidden.name) == "暗墙",
		"(8,9) 为可攻击破除的裂缝暗墙（type=%d）" % int(hidden.type))
	_ok(int(g.get_tile_info(9, 7).type) == 14, "(9,7) 金币作为通往裂口的线索")
	_ok(String(g.get_tile_info(9, 9).name) == "上楼" or int(g.get_tile_info(9, 9).type) == 2,
		"楼梯仍在 (9,9)，未破坏主通路")

	print("=== C. 4-4 深渊裂谷：退潮岩桥 / 涨潮水道 ===")
	_ok(_enter(31, 9, 9), "注入测试位：4-4 入口")
	var mi: Dictionary = g.get_mechanism_info()
	_ok(not bool(mi.tide_high) and String(mi.tide_mode) == "退潮", "初始退潮")
	_ok(bool(g.get_tile_info(8, 8).walkable) and int(g.get_tile_info(8, 8).type) == 36,
		"退潮时 (8,8) 岩桥可走")
	_ok(not bool(g.get_tile_info(7, 9).walkable) and int(g.get_tile_info(7, 9).type) == 37,
		"退潮时 (7,9) 水道断流、不可走")
	var tr: Dictionary = g.try_move(-1, 0)
	_ok(String(tr.get("type", "")) == "mechanism" and bool(tr.get("tide_high", false)),
		"踩潮汐机关 → 涨潮")
	_ok(not bool(g.get_tile_info(8, 8).walkable), "涨潮后岩桥被淹、不可走")
	_ok(bool(g.get_tile_info(7, 9).walkable), "涨潮后水道接通、可走")
	var high_path_ok := true
	for i in range(4):
		var r: Dictionary = g.try_move(-1, 0)
		if not (String(r.get("type", "")) in ["move", "chest"]):
			high_path_ok = false
			print("    step ", i, " -> ", r.get("type", ""), " at ", g.get_player_pos())
			break
	_ok(high_path_ok and g.get_player_pos() == Vector2i(4, 9), "涨潮水道一路通到 (4,9) 宝箱")
	# 原路返回踩开关 → 退潮
	for i in range(4):
		g.try_move(1, 0)
	_ok(g.get_player_pos() == Vector2i(8, 9) and not bool(g.get_mechanism_info().tide_high), "回踩机关切回退潮")
	_ok(bool(g.get_tile_info(8, 8).walkable) and not bool(g.get_tile_info(7, 9).walkable),
		"退潮后岩桥重开、水道重新断流")

	print("=== D. 5-10 鲸骨王庭：三座支援碑强化 Boss，可逐座拆除 ===")
	_ok(_enter(52, 9, 5), "注入测试位：Boss 前厅")
	var bi: Dictionary = g.get_monster_info(9, 8)
	_ok(bool(bi.get("is_boss", false)), "Boss 位于 (9,8)（%s）" % String(bi.get("name", "?")))
	_ok(int(bi.get("buff_mask", 0)) == 7 and (bi.get("buffs", []) as Array).size() == 3,
		"三碑均在范围：Boss 带铁骨/狂潮/复苏（mask=%d）" % int(bi.get("buff_mask", 0)))
	_ok(int(bi.get("def", 0)) > int(bi.get("base_def", 0)), "铁骨碑使 Boss 防御 %d → %d" % [
		int(bi.get("base_def", 0)), int(bi.get("def", 0))])
	_ok(float(bi.get("speed", 0.0)) > float(bi.get("base_speed", 0.0)), "狂潮碑使 Boss 攻速 %.1f → %.1f" % [
		float(bi.get("base_speed", 0.0)), float(bi.get("speed", 0.0))])
	var bone_before: Dictionary = g.get_mechanism_info()
	_ok((bone_before.active_bones as Array).size() == 3, "面板可查到三座骨碑位置与类型")
	# (9,6)=复苏 → (9,7)=铁骨 → (8,7)拿钥匙 → (8,8)=狂潮
	var b1: Dictionary = g.try_move(0, 1)
	_ok(String(b1.get("mechanism", "")) == "bone" and String(b1.get("support", "")) == "revive",
		"踩碎复苏碑")
	var bi1: Dictionary = g.get_monster_info(9, 8)
	_ok(int(bi1.get("buff_mask", 0)) == 3 and not (bi1.get("buffs", []) as Array).has("复苏"),
		"复苏支援立即从 Boss 面板消失，余铁骨+狂潮")
	var b2: Dictionary = g.try_move(0, 1)
	_ok(String(b2.get("support", "")) == "iron", "踩碎铁骨碑")
	var bi2: Dictionary = g.get_monster_info(9, 8)
	_ok(int(bi2.get("buff_mask", 0)) == 2 and int(bi2.get("def", 0)) == int(bi2.get("base_def", 0)),
		"铁骨移除后 Boss 防御回到基础上限（mask=2）")
	g.try_move(-1, 0)
	var b3: Dictionary = g.try_move(0, 1)
	_ok(String(b3.get("support", "")) == "fury", "踩碎狂潮碑")
	var bi3: Dictionary = g.get_monster_info(9, 8)
	_ok((bi3.get("buffs", []) as Array).is_empty() and float(bi3.get("speed", 0.0)) == float(bi3.get("base_speed", 0.0)),
		"三碑尽拆：Boss 无 buffs、攻速回到基础值")
	_ok((g.get_mechanism_info().active_bones as Array).is_empty(), "机关面板 active_bones 清空")
	_ok(bool(g.save_game(SAVE)), "拆碑结果可保存")
	g.reset()
	_ok(bool(g.load_game(SAVE)), "读档成功")
	_ok((g.get_mechanism_info().active_bones as Array).is_empty()
		and (g.get_monster_info(9, 8).get("buffs", []) as Array).is_empty(),
		"读档后已拆的碑不复活、Boss 无支援")

	print("=== E. 真实实时战斗读取强化后的防御 ===")
	_ok(_enter(52, 9, 7), "注入测试位：仍有三碑，玩家站在铁骨碑格旁（玩家不消耗碑）")
	# 注意：注入位置在碑格上并不会自动拆除（拆除只在角色主动踩入时）；三碑仍在。
	var boss_now: Dictionary = g.get_monster_info(9, 8)
	g.face_to(0, 1)
	var cb: Dictionary = g.begin_combat()
	_ok(String(cb.get("type", "")) == "combat_begin", "与受强化 Boss 正常开战")
	var evs: Array = g.combat_tick(0.8)
	var hit_dmg := -1
	for ev in evs:
		if String(ev.get("kind", "")) == "player_hit":
			hit_dmg = int(ev.get("dmg", 0))
			break
	_ok(hit_dmg == 9999 - int(boss_now.get("def", 0)),
		"实时战斗首刀伤害 %d == 玩家攻击 9999 - 强化后防御 %d" % [hit_dmg, int(boss_now.get("def", 0))])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	print("CHAPTERMECH_ASSERTIONS=%d" % checks)
	print("CHAPTERMECH_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
