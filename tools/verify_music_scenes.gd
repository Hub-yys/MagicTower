extends SceneTree

## 场景配乐回归：标题 / 六章探索 / 商店 / 普通战斗 / Boss / 结局的 BGM 选择。
## AudioManager 自己的资源与播放已在 verify_audio 验证；这里验证 main 的状态接线。

var main: Node
var api: Object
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

func _bgm() -> String:
	return String(main._audio.current_bgm())

func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	api = main._api
	api.set_monster_ai_enabled(false)
	_ok(_bgm() == "tower", "开局第一章探索曲 = tower（实际 %s）" % _bgm())

	print("=== A. 标题专属主题 ===")
	main._set_title_screen(true)
	await _wait(0.10)
	_ok(_bgm() == "title" and main._audio.is_bgm_playing(), "标题画面播放 title（实际 %s）" % _bgm())
	main._set_title_screen(false)
	await _wait(0.10)
	_ok(_bgm() == "tower", "离开标题回第一章探索 tower（实际 %s）" % _bgm())

	print("=== B. 六章探索各有主题 ===")
	var want := [[1, "tower"], [6, "coral"], [16, "wreck"], [28, "rift"], [43, "whale"], [53, "throne"]]
	for row in want:
		api.reset_to_floor(int(row[0]))
		main._sync_bgm()
		await _wait(0.05)
		_ok(_bgm() == String(row[1]), "第 %d 层（第 %d 章）→ %s（实际 %s）" % [
			int(row[0]), int(api.get_level_info().get("chapter", 0)), String(row[1]), _bgm()])
	# Boss 所在层探索时仍放本章主题；真正开打才由战斗态切 boss。
	api.reset_to_floor(53)
	main._combat_music_active = false
	main._sync_bgm()
	await _wait(0.05)
	_ok(_bgm() == "throne", "Boss 楼层未交战时仍是本章探索曲 throne")

	print("=== C. 商店专属曲，关闭后回原章 ===")
	main._shop.open_with(api, api.get_shop_info())
	main._sync_bgm()
	await _wait(0.05)
	_ok(_bgm() == "shop", "打开商店 → shop（实际 %s）" % _bgm())
	main._shop.close()
	main._sync_bgm()
	await _wait(0.05)
	_ok(_bgm() == "throne", "关闭商店回当前第六章探索曲（实际 %s）" % _bgm())

	print("=== D. 普通战斗 / Boss 战 / 战后恢复 ===")
	api.reset_to_floor(1)
	main._combat_is_boss = false
	main._combat_music_active = true
	main._sync_bgm()
	await _wait(0.05)
	_ok(_bgm() == "battle", "普通怪交战 → battle（实际 %s）" % _bgm())
	main._combat_is_boss = true
	main._sync_bgm()
	await _wait(0.05)
	_ok(_bgm() == "boss", "Boss 交战 → boss（实际 %s）" % _bgm())
	main._combat_music_active = false
	main._combat_is_boss = false
	main._sync_bgm()
	await _wait(0.05)
	_ok(_bgm() == "tower", "结束交战回第一章探索曲 tower（实际 %s）" % _bgm())

	print("=== E. 胜负结局曲不被探索同步覆盖 ===")
	main._show_end("victory")
	await _wait(0.05)
	_ok(_bgm() == "victory", "通关结局 → victory（实际 %s）" % _bgm())
	main._on_restart_pressed()
	await _wait(0.15)
	_ok(_bgm() == "tower" and not main._end_screen.is_showing(),
		"从胜利画面重开 → 回到探索曲 tower（实际 %s）" % _bgm())
	main._show_end("dead")
	await _wait(0.05)
	_ok(_bgm() == "gameover", "失败结局 → gameover（实际 %s）" % _bgm())

	print("MUSICSCENES_ASSERTIONS=%d" % checks)
	print("MUSICSCENES_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
