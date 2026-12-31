extends SceneTree

## 2.0 Phase5：四结局判定（C++ 权威）与结局画面展示。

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
	var g: Object = ClassDB.instantiate("MagicGame")
	g.reset()
	print("=== A. C++ 四结局条件 ===")
	var a: Dictionary = g.get_ending_info()
	_ok(String(a.id) == "surface" and String(a.title) == "浮出海面",
		"线索<3 → A 普通结局「浮出海面」")
	_ok(not bool(a.get("purify_sigil", true)), "初始未持有净化圣印")
	g.fate_add_progress(3, 0)
	var b: Dictionary = g.get_ending_info()
	_ok(String(b.id) == "new_king" and String(b.title) == "新王登基",
		"线索3~4 → B 羁绊结局「新王登基」")
	g.fate_add_progress(2, 0)
	var c: Dictionary = g.get_ending_info()
	_ok(String(c.id) == "tide_reborn" and String(c.title) == "潮汐新生",
		"线索≥5 → C 真结局「潮汐新生」")
	_ok(String(c.badge).contains("真结局") and String(c.subtitle).contains("净化黑潮"),
		"真结局带专属徽标与净化黑潮文案")
	_ok(bool(c.get("purify_sigil", false)) and bool(g.get_fate_progress().get("purify_sigil", false)),
		"集齐五枚记忆残片自动授予「净化圣印」，结局信息与进度均可见")
	var sigil_path := "user://verify_v2_sigil.json"
	g.save_game(sigil_path)
	var g_load: Object = ClassDB.instantiate("MagicGame")
	_ok(bool(g_load.load_game(sigil_path)) and bool(g_load.get_fate_progress().get("purify_sigil", false))
		and String(g_load.get_ending_info().get("id", "")) == "tide_reborn",
		"净化圣印随存档保存，读档后仍满足真结局 C 条件")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(sigil_path))
	g.fate_add_progress(0, 3)
	var d: Dictionary = g.get_ending_info()
	_ok(String(d.id) == "abyss_whisper" and String(d.title) == "黑潮低语",
		"深渊契约≥3 优先触发 D 隐藏异变结局「黑潮低语」")
	_ok(String(d.color) == "#b388ff" and String(d.badge).contains("异变结局"),
		"D 结局使用紫黑异变色与专属徽标")
	g.reset()
	g.fate_add_progress(4, 2)
	var b2: Dictionary = g.get_ending_info()
	_ok(String(b2.id) == "new_king", "线索4、契约2 → 仍是 B（契约未到3不触发异变）")
	_ok(not bool(b2.get("purify_sigil", true)), "线索不足5枚时尚未获得净化圣印")

	print("=== B. 通关画面显示对应结局；失败画面不被覆盖 ===")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.4)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.25)
	main._api.fate_add_progress(5, 0)
	main.call("_show_end", "victory")
	await _wait(0.15)
	var es: Control = main._end_screen
	_ok(bool(es.visible) and es._title.text == "潮汐新生", "主线胜利：结局画面标题=潮汐新生（实际 %s）" % es._title.text)
	_ok(es._badge.text.contains("真结局") and es._subtitle.text.contains("记忆残片"),
		"结局画面徽标/说明来自 C++ 结局数据")
	_ok(es._ending_id == "tide_reborn" and es._ending_art != null,
		"真结局切换为专属程序化潮汐徽记画面（EndingArt 已装挂）")
	_ok(bool(main._api.get_fate_progress().get("purify_sigil", false)), "主线真结局进度已持有净化圣印")
	var stat_texts: Array = []
	for row_h in es._stats_box.get_children():
		for cell in row_h.get_children():
			if cell is Label:
				stat_texts.append((cell as Label).text)
	_ok(stat_texts.has("5 / 6　·　已持有") and stat_texts.has("0 / 3 层"),
		"通关统计卡显示记忆残片/圣印/深渊契约（%s）" % str(stat_texts))
	_ok(main._api.get_chapter_name() != "" and es._mode == "victory", "结局统计保留关卡/章节信息")
	# 失败：应仍是原来的失败画面
	main.call("_show_end", "dead")
	await _wait(0.15)
	_ok(es._title.text == "你 倒 下 了" and es._badge.text.contains("沉 眠"), "失败画面不被胜利结局文案覆盖")
	_ok(es._ending_id == "", "失败画面不显示任何结局专属徽记")
	print("V2ENDINGS_ASSERTIONS=%d" % checks)
	print("V2ENDINGS_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
