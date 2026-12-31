extends SceneTree

## 2.0 Phase5：第五枚记忆残片 → 净化圣印觉醒演出（信号/光环/粒子/飘字/中央横幅挂钩）。

var checks := 0
var fails := 0

func _initialize() -> void:
	_run.call_deferred()

func _wait(s: float) -> void:
	await create_timer(s).timeout

func _ok(cond: bool, msg: String) -> void:
	checks += 1
	print(("  PASS  " if cond else "  FAIL  ") + msg)
	if not cond:
		fails += 1

func _run() -> void:
	OS.set_environment("MT_LEGACY_BOARD", "0")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.8)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.3)
	var api: Object = main._api
	var arena: Node2D = main.call("realtime_arena")
	# 先通过权威接口拿到 4 枚（尚未觉醒），重建同步 Arena 内部线索数并重置五门未用。
	api.fate_add_progress(4, 0)
	arena.call("rebuild_current_floor")
	await _wait(0.2)
	_ok(int((arena.call("get_fate_state") as Dictionary).get("clues", 0)) == 4
		and not bool(api.get_fate_progress().get("purify_sigil", true)),
		"前置：已有4枚残片，尚未持有净化圣印")
	var awakened: Array = []
	arena.sigil_awakened.connect(func() -> void: awakened.append(true))
	var yellow: Dictionary = {}
	for d in arena.get("_fate_doors"):
		if String(d.kind) == "yellow":
			yellow = d
	_ok(not yellow.is_empty() and not bool(yellow.used), "找到未使用的黄色线索门")
	arena.call("_activate_fate_door", yellow)
	await _wait(0.12)
	var prog: Dictionary = api.get_fate_progress()
	_ok(bool(prog.get("purify_sigil", false)) and int(prog.get("clues", 0)) == 5, "第5枚残片落盘后：线索=5、净化圣印=true")
	_ok(awakened.size() == 1, "圣印觉醒信号恰好触发一次（%d）" % awakened.size())
	_ok(main.has_method("_on_arena_sigil_awakened"), "主线已连接 sigil_awakened → 中央大字横幅")
	var rings: Array = arena.get("_rings")
	var pops: Array = arena.get("_popups")
	var has_aw_pop := false
	for p in pops:
		if String(p.get("text", "")).contains("净化圣印"):
			has_aw_pop = true
	_ok(rings.size() >= 2 and has_aw_pop, "觉醒演出实际生成2道扩散光环与「净化圣印·觉醒」飘字")
	_ok(String(arena.call("get_hud_summary_text")).contains("净化圣印 ✓"), "HUD摘要同步显示净化圣印 ✓")
	var before: int = awakened.size()
	arena.call("_activate_fate_door", yellow)
	await _wait(0.1)
	_ok(awakened.size() == before and int(api.get_fate_progress().get("clues", 0)) == 5, "重复互动已用黄门不会再次触发觉醒")
	print("V2SIGILAWAKEN_ASSERTIONS=%d" % checks)
	print("V2SIGILAWAKEN_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
