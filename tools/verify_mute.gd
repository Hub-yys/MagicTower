extends SceneTree
## 断言静音：滑块归零 + 数字变 0% + 页面不重建 + 取消静音能恢复。

var _rebuild_count := 0

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _collect(menu: Node) -> Dictionary:
	var out := {"slider": null, "label": null, "speaker": null}
	var body := menu.get("_body") as VBoxContainer
	for c in body.get_children():
		if c is HBoxContainer:
			for cc in (c as HBoxContainer).get_children():
				if cc is HSlider:
					out["slider"] = cc
				elif cc is Label and String((cc as Label).text).contains("%"):
					out["label"] = cc
				elif cc is Button and (cc as Button).name == "SpeakerButton":
					out["speaker"] = cc
	return out


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.0)

	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	menu.call("open", true, 4)
	await _wait(1.0)

	var st := _collect(menu)
	var sl := st["slider"] as HSlider
	var lb := st["label"] as Label
	var sp := st["speaker"] as Button
	if sl == null or lb == null or sp == null:
		print("控件缺失")
		quit(1)
		return

	# 先把滑块设到 60%，模拟用户调过音量
	sl.value = 0.6
	await _wait(0.2)
	print("准备：滑块=%.2f 标签=%s 图标=%s" % [sl.value, lb.text, sp.text])

	# 点喇叭 → 静音
	sp.pressed.emit()
	await _wait(0.4)
	var st2 := _collect(menu)
	var sl2 := st2["slider"] as HSlider
	var lb2 := st2["label"] as Label
	var sp2 := st2["speaker"] as Button
	# 同一实例？重建的话实例会变
	var same_instance := (sl2 == sl)
	print("静音后：滑块=%.2f 标签=%s 图标=%s  同一实例=%s" % [
		sl2.value, lb2.text, sp2.text, str(same_instance)])

	var ok_zero := is_equal_approx(sl2.value, 0.0)
	var ok_text := lb2.text == "0%"
	var ok_icon := sp2.text == "◁×"
	var ok_norebuild := same_instance

	# 取消静音
	sp2.pressed.emit()
	await _wait(0.4)
	var st3 := _collect(menu)
	var sl3 := st3["slider"] as HSlider
	var lb3 := st3["label"] as Label
	print("恢复后：滑块=%.2f 标签=%s 图标=%s" % [sl3.value, lb3.text, (st3["speaker"] as Button).text])

	var ok_restore := is_equal_approx(sl3.value, 0.6)
	var ok_restore_text := lb3.text == "60%"

	print("")
	print("  静音→滑块归零: %s" % str(ok_zero))
	print("  静音→数字 0%%: %s" % str(ok_text))
	print("  静音→图标改: %s" % str(ok_icon))
	print("  没有重建页面: %s" % str(ok_norebuild))
	print("  恢复音量 60%%: %s" % str(ok_restore))
	print("  恢复数字 60%%: %s" % str(ok_restore_text))

	var all_ok := ok_zero and ok_text and ok_icon and ok_norebuild and ok_restore and ok_restore_text
	print("MUTE_RESULT=%s" % ("PASS" if all_ok else "FAIL"))
	quit()
