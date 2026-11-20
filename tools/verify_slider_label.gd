extends SceneTree
## 断言：拖动音量滑块，右侧百分比标签跟着变。

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.0)

	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	menu.call("open", true, 4)   # SETTINGS
	await _wait(1.0)

	# 找 HSlider 和它右侧的 Label
	var body := menu.get("_body") as VBoxContainer
	var slider: HSlider = null
	var pct_label: Label = null
	for c in body.get_children():
		if c is HBoxContainer:
			var hb := c as HBoxContainer
			var has_slider := false
			for cc in hb.get_children():
				if cc is HSlider:
					has_slider = true
			if has_slider:
				for cc in hb.get_children():
					if cc is HSlider:
						slider = cc as HSlider
					elif cc is Label and String((cc as Label).text).contains("%"):
						pct_label = cc as Label

	if slider == null or pct_label == null:
		print("没找到 slider=%s label=%s" % [str(slider), str(pct_label)])
		print("SLIDER_RESULT=FAIL")
		quit(1)
		return

	print("初始：滑块 %.2f  标签 %s" % [slider.value, pct_label.text])
	var ok_all := true

	for target in [0.35, 0.70, 1.0, 0.0]:
		slider.value = target
		await _wait(0.15)
		var want := "%d%%" % int(round(target * 100.0))
		var got := pct_label.text
		var ok := got == want
		if not ok:
			ok_all = false
		print("  设 %.2f → 标签「%s」期望「%s」 %s" % [
			target, got, want, "ok" if ok else "FAIL"])

	print("SLIDER_RESULT=%s" % ("PASS" if ok_all else "FAIL"))
	quit()
