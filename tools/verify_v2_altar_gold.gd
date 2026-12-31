extends SceneTree

## 2.0 Phase3：紫色祭坛第二种交易——180金币换炽血珊瑚。

var checks := 0
var fails := 0

func _initialize() -> void:
	_run.call_deferred()

func _ok(cond: bool, msg: String) -> void:
	checks += 1
	print(("  PASS  " if cond else "  FAIL  ") + msg)
	if not cond:
		fails += 1

func _run() -> void:
	var g: Object = ClassDB.instantiate("MagicGame")
	g.reset()
	var stats0: Dictionary = g.get_stats()
	_ok(int(stats0.get("gold", -1)) == 0, "新开局金币为0")
	var poor: Dictionary = g.rt_altar_bargain(1)
	_ok(not bool(poor.get("ok", true)) and String(poor.get("type", "")) == "altar_fail",
		"金币不足180时金币献礼被拒绝（altar_fail）")
	_ok(int(g.get_stats().get("gold", -1)) == 0, "被拒绝时不扣金币")
	# 用 C++ 权威击杀奖励攒到至少180金币；不直接改字段。
	var kills := 0
	while int(g.get_stats().get("gold", 0)) < 180 and kills < 200:
		g.rt_kill_monster(10, -1, -1)
		kills += 1
	var gold_before: int = int(g.get_stats().get("gold", 0))
	_ok(gold_before >= 180, "击杀 %d 只怪后攒到 %d 金币" % [kills, gold_before])
	var bag_before: Array = g.get_bag_info().get("items", [])
	var r: Dictionary = g.rt_altar_bargain(1)
	var gold_after: int = int(g.get_stats().get("gold", 0))
	_ok(bool(r.get("ok", false)) and String(r.get("type", "")) == "altar_craft",
		"金币≥180 → 祭坛接受金币献礼（altar_craft）")
	_ok(gold_after == gold_before - 180 and int(r.get("gold_spent", 0)) == 180,
		"恰好扣除180金币（%d → %d）" % [gold_before, gold_after])
	var got_red := false
	for it in g.get_bag_info().get("items", []):
		if String(it.get("name", "")) == "炽血珊瑚":
			got_red = true
	_ok(got_red and g.get_bag_info().get("items", []).size() >= bag_before.size(),
		"背包获得高阶升阶材料「炽血珊瑚」")
	_ok(g.rt_altar_bargain(0).has("cost_bonus"), "原生命上限→Cost祭坛 API(mode=0)仍可用")
	print("V2ALTARGOLD_ASSERTIONS=%d" % checks)
	print("V2ALTARGOLD_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
