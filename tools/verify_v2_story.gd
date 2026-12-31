extends SceneTree

## 2.0 Phase5：六章主线剧情文本 + 实时模式跨章触发剧情对话。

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
	print("=== A. 六章原创剧情文本 ===")
	var titles: Dictionary = {}
	var speakers: Dictionary = {}
	var all_ok := true
	for ch in range(1, 7):
		var s: Dictionary = g.get_chapter_story(ch)
		var t: String = String(s.get("title", ""))
		var sp: String = String(s.get("speaker", ""))
		var txt: String = String(s.get("text", ""))
		titles[t] = true
		speakers[sp] = true
		if int(s.get("chapter", 0)) != ch or t.length() < 6 or sp.is_empty() or txt.length() < 30:
			all_ok = false
			print("    bad chapter ", ch, ": ", s)
	_ok(all_ok, "六章各有标题、关键人物/叙述者与完整剧情文本（>=30字）")
	_ok(titles.size() == 6, "六章剧情标题互不相同")
	_ok(speakers.has("沧翁") and speakers.has("幽灵船长") and speakers.has("深渊鮟鱇·堕落海皇"),
		"关键人物覆盖沧翁/珊瑚工匠/幽灵船长/裂谷双子/海皇残影/堕落海皇")
	var c1: Dictionary = g.get_chapter_story(1)
	_ok(String(c1.text).contains("潮汐手札") and String(c1.text).contains("百年不见阳光"), "第一章交代汐铃苏醒、潮汐手札与无光海面")
	var c5: Dictionary = g.get_chapter_story(5)
	_ok(String(c5.text).contains("潮核容器") and String(c5.text).contains("小鲸鱼"), "第五章揭示鲸鱼徽记与潮核容器身世")

	print("=== B. 实时模式跨章触发 NPC 对话 ===")
	OS.set_environment("MT_LEGACY_BOARD", "0")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.8)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.35)
	var api: Object = main._api
	var arena: Node2D = main.call("realtime_arena")
	var emitted: Array = []
	arena.npc_requested.connect(func(t: String) -> void: emitted.append(t))
	# 初始第1章已记录；直接跳到第6层（第2章）模拟换章
	api.reset_to_floor(6)
	arena.call("rebuild_current_floor")
	await _wait(0.25)
	_ok(emitted.size() >= 1 and String(emitted[0]).contains("【珊瑚工匠】") and String(emitted[0]).contains("黑潮并非天灾"),
		"首次进入第2章 → 触发珊瑚工匠对话（%d 条）" % emitted.size())
	_ok(main._dialogue.is_open() and main._dialogue.visible, "剧情通过现有 DialoguePanel 展示并暂停战场")
	# 同一章内再次重建不应重复播剧情
	var n_before: int = emitted.size()
	api.reset_to_floor(7)
	arena.call("rebuild_current_floor")
	await _wait(0.2)
	_ok(emitted.size() == n_before, "同章换关不重复触发章节开场剧情")

	print("=== C. 潮汐手札 · 记忆残片档案 ===")
	g.fate_add_progress(3, 1)
	var mem: Dictionary = g.get_memory_fragments()
	var entries: Array = mem.get("entries", [])
	_ok(entries.size() == 6 and int(mem.get("unlocked", 0)) == 3, "档案含6个条目，其中3条已解锁")
	var unlock_ok := true
	for i in range(6):
		var e: Dictionary = entries[i]
		if bool(e.get("unlocked", false)) != (i < 3):
			unlock_ok = false
		if i >= 3 and not String(e.get("text", "")).contains("尚未寻回"):
			unlock_ok = false
	_ok(unlock_ok, "前3条显示真实记忆文本，后3条锁定为「尚未寻回」占位")
	_ok(int(mem.get("abyss_contract", 0)) == 1 and not bool(mem.get("purify_sigil", true)),
		"档案同时反映深渊契约1层、尚未持有净化圣印")
	# 实际来源章节写位掩码：在第5章黄门只解锁第5条，不再错开前N条
	var gm: Object = ClassDB.instantiate("MagicGame")
	gm.reset()
	gm.fate_add_progress(1, 0, 5)
	var mem5: Dictionary = gm.get_memory_fragments()
	var e5: Array = mem5.get("entries", [])
	_ok(int(mem5.get("unlocked", 0)) == 1 and bool((e5[4] as Dictionary).unlocked) and not bool((e5[0] as Dictionary).unlocked),
		"第5章取得的残片只解锁「鲸骨王庭遗言」，不会错解锁第1条")
	main._dialogue.close()
	main._api.fate_add_progress(3, 1)
	main.call("_open_memory_archive")
	await _wait(0.15)
	_ok(main._dialogue.is_open() and String(main._dialogue.get("_full_text")).contains("记忆残片  3 / 6"),
		"C 键调用入口打开《潮汐手札》对话面板并显示 3/6 进度")
	_ok(String(main._dialogue.get("_full_text")).contains("残破航海日志") and String(main._dialogue.get("_full_text")).contains("？？？"),
		"档案界面混合展示已解锁标题与未解锁占位")
	# 补足到五枚 → HUD 摘要直接提示已持有净化圣印
	main._api.fate_add_progress(2, 0)
	var hud_txt: String = String(main.call("realtime_arena").call("get_hud_summary_text"))
	_ok(hud_txt.contains("线索 5") and hud_txt.contains("净化圣印 ✓"), "HUD 线索达5后显示净化圣印✓（%s）" % hud_txt)

	print("=== D. 实时版新开局开场剧情 ===")
	main._dialogue.close()
	await _wait(0.15)
	main.call("_on_menu_new_game")
	await _wait(0.55)
	var intro_text: String = String(main._dialogue.get("_full_text"))
	_ok(main._dialogue.is_open() and intro_text.contains("汐铃，你终于醒了") and intro_text.contains("潮汐手札"),
		"点击开始游戏 → 沧翁开场对话出现（交代苏醒/潮汐手札）")
	_ok(bool(main.call("realtime_arena").get("player").paused), "开场对话期间实时战场自动暂停，不会被怪物偷袭")
	main._dialogue.close()
	await _wait(0.2)
	_ok(not bool(main.call("realtime_arena").get("player").paused), "关闭开场对话后实时战斗恢复")
	print("V2STORY_ASSERTIONS=%d" % checks)
	print("V2STORY_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
