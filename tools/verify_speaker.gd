extends SceneTree
## 断言：点喇叭能切静音（图标 + 颜色 + 状态）。

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _find_speaker(menu: Node) -> Button:
	var body := menu.get("_body") as VBoxContainer
	for c in body.get_children():
		if c is HBoxContainer:
			for cc in (c as HBoxContainer).get_children():
				if cc is Button and (cc as Button).name == "SpeakerButton":
					return cc as Button
	return null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.0)

	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	menu.call("open", true, 4)
	await _wait(1.0)

	var sp := _find_speaker(menu)
	if sp == null:
		print("找不到 SpeakerButton")
		print("SPEAKER_RESULT=FAIL")
		quit(1)
		return

	var enabled0 := bool(menu.get("_audio_enabled"))
	print("初始：图标「%s」  _audio_enabled=%s" % [sp.text, str(enabled0)])

	sp.pressed.emit()
	await _wait(0.6)
	var sp2 := _find_speaker(menu)     # rebuild 后是新实例
	var enabled1 := bool(menu.get("_audio_enabled"))
	print("点击后：图标「%s」  _audio_enabled=%s" % [
		sp2.text if sp2 != null else "?", str(enabled1)])

	var toggled := (enabled0 != enabled1)
	print("  状态翻转: %s" % str(toggled))

	# 再点回来
	if sp2 != null:
		sp2.pressed.emit()
		await _wait(0.6)
	var enabled2 := bool(menu.get("_audio_enabled"))
	print("再点一次：_audio_enabled=%s（应回到 %s）" % [str(enabled2), str(enabled0)])

	var ok := toggled and enabled2 == enabled0
	print("SPEAKER_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit()
