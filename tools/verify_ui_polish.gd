extends SceneTree
const MtPalette = preload("res://scripts/core/mt_palette.gd")

## 回归本轮体验改进：标题键盘导航、怪物面板去掉预期伤害、HUD 大数紧凑显示、
## 战斗飘字分道/聚合、战斗倍速状态与按钮文案。

var main: Node = null
var fails := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _wait(s: float) -> void:
	await create_timer(s).timeout

func _ok(cond: bool, msg: String) -> void:
	checks += 1
	print(("  PASS  " if cond else "  FAIL  ") + msg)
	if not cond:
		fails += 1

func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	return e

func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.2)
	var menu: Control = main.get_node("Overlays/MenuPanel")
	menu.call("open", true, 0)
	await _wait(0.45)

	print("=== A. 标题菜单键盘导航 ===")
	var btns: Array = menu.get("_key_buttons")
	_ok(btns.size() >= 5, "标题页收集到可导航按钮 %d 个" % btns.size())
	if btns.size() >= 5:
		_ok(int(menu.get("_key_focus")) == 0, "打开时默认选中第一项「开始游戏」")
		_ok((btns[0] as Button).scale.x > 1.03, "默认选中项有放大高亮 (scale=%.2f)" % (btns[0] as Button).scale.x)
		menu.call("_input", _key(KEY_DOWN))
		await _wait(0.35)
		_ok(int(menu.get("_key_focus")) == 1, "↓ 把选中项移到第二项")
		_ok((btns[1] as Button).scale.x > 1.03 and (btns[0] as Button).scale.x < 1.02,
			"高亮从第一项移到第二项")
		menu.call("_input", _key(KEY_UP))
		await _wait(0.35)
		_ok(int(menu.get("_key_focus")) == 0, "↑ 回到第一项")
		# Enter 在「载入游戏」上应真的切到 LOAD 页。
		menu.call("_input", _key(KEY_DOWN))
		menu.call("_input", _key(KEY_ENTER))
		await _wait(0.25)
		_ok(int(menu.call("current_page")) == 1, "Enter 执行当前选中项（载入游戏 → LOAD 页）")
		menu.call("_input", _key(KEY_ESCAPE))
		await _wait(0.25)
		_ok(int(menu.call("current_page")) == 0, "Esc 从子页回主菜单")
		menu.call("_input", _key(KEY_ENTER))
		await _wait(0.4)
		_ok(not bool(menu.get("visible")), "主菜单 Enter「开始游戏」真的进入游戏")
	main._api.set_monster_ai_enabled(false)

	print("=== B. 怪物面板不再显示预期损血 ===")
	var fake_win := {"name": "测试水母", "hp": 80, "atk": 23, "def": 0, "gold": 4, "exp": 7,
		"can_defeat": true, "safe": false, "damage_taken": 91}
	main._monster.show_monster_view(fake_win, Vector2i(1, 1))
	var vt: String = main._monster._verdict_label.text
	_ok(vt == "可以击败", "可击败但非无伤：只显示「可以击败」（实际「%s」）" % vt)
	_ok(not vt.contains("损失") and not vt.contains("91"), "面板不出现预期掉血或数字 91")
	var fake_lose := fake_win.duplicate()
	fake_lose["can_defeat"] = false
	fake_lose["safe"] = false
	main._monster.show_monster_view(fake_lose, Vector2i(1, 1))
	vt = main._monster._verdict_label.text
	_ok(vt == "打不过", "打不过：不再显示「硬拼会损失 N」（实际「%s」）" % vt)
	main._monster.clear_view()
	main._monster.show_monster({})

	print("=== C. HUD 大数紧凑显示 ===")
	var hero: Control = main._hero
	_ok(hero.call("_compact_int", 18634) == "1.86万", "18634 → %s" % hero.call("_compact_int", 18634))
	_ok(hero.call("_compact_int", 2012) == "2,012", "2012 → %s" % hero.call("_compact_int", 2012))
	_ok(hero.call("_compact_int", 89859) == "8.99万", "89859 → %s" % hero.call("_compact_int", 89859))
	_ok(hero.call("hp_text", 215, 18634) == "215 / 1.86万", "HP 文本 → %s" % hero.call("hp_text", 215, 18634))
	hero.update_stats({"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 28,
		"key_yellow": 1, "key_blue": 0, "key_red": 0})
	_ok((hero._rows["gold"] as Label).text == "28", "小数值保持原样（金币 28）")
	_ok((hero._rows["hp"] as Label).text == "1,000 / 1,000", "千位仅加逗号，不缩写（1,000 / 1,000）")

	print("=== D. 战斗飘字分道并聚合 ===")
	main._fx.clear_all()
	var a: Label = main._fx.damage_number(10, Vector2(500, 500))
	var b: Label = main._fx.damage_number(13, Vector2(500, 500))
	_ok(a == b and a.text == "-23", "敌方连续受击聚合为同一飘字：%s" % (a.text if a != null else "null"))
	_ok(a != null and a.get_theme_color("font_color") == MtPalette.ATK_COLOR, "敌方伤害使用琥珀色（区别于玩家红色）")
	var p1: Label = main._fx.player_damage_number(13, Vector2(520, 520))
	var p2: Label = main._fx.player_damage_number(13, Vector2(520, 520))
	_ok(p1 == p2 and p1.text == "HP -26", "玩家连续受击聚合且带 HP 前缀：%s" % (p1.text if p1 != null else "null"))
	_ok(p1 != a and p1.get_theme_color("font_color") == MtPalette.DANGER, "玩家掉血与怪物掉血分开显示、颜色不同")
	main._fx.clear_damage_numbers()
	_ok(main._fx.get("_enemy_dmg_label") == null and main._fx.get("_player_dmg_label") == null,
		"战斗收尾可一键清掉残留伤害飘字")

	print("=== E. 战斗倍速 ===")
	_ok(main.combat_speed() == 1.0, "默认战斗 ×1")
	main._cycle_combat_speed()
	_ok(main.combat_speed() == 2.0, "切换一次 → ×2")
	main._topbar.emit_signal("speed_cycle_requested")
	_ok(main.combat_speed() == 3.0, "点击顶栏倍速按钮 → ×3")
	_ok(main._topbar._speed_btn.text == "战斗 ×3", "按钮文案同步：%s" % main._topbar._speed_btn.text)
	main._cycle_combat_speed()
	_ok(main.combat_speed() == 1.0, "再切一次回到 ×1（循环）")

	print("UIPOLISH_ASSERTIONS=%d" % checks)
	print("UIPOLISH_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
