# -*- coding: utf-8 -*-
"""给 `verify_craft.gd` 补一组「图标配方」断言（需求 2）。

用户要的是 `Z = X + Y + X` 这种**用图标表达的等式**，所以后端现在必须给出
结构化的 `recipe`，而不是只有一串中文句子。这一组守的就是那个契约：

  · 升阶（剑 + 材料）：inputs 恰好两条 —— 装备 ×1、材料 ×1；output 是高一品级的同一件
  · 合成（两瓶药水）：inputs 只有一条、count=2（不是画两遍，避免面板被撑爆）
  · `symbol` 是 `=`（能做）或 `…`（材料不够），**不是**由 `ready` 推的 ——
    界面只读 symbol
  · 每一条 part 都必须带 `sprite`，否则界面画不出图标（这是本需求的核心）
  · 不能升也不能合的道具：`recipe` 为空字典（界面退回纯文字）

⚠️ 断言必须**从后端读**，不能在探针里重算规则 —— 那正是第六十二轮
   `is_weapon` 那次分叉的复现方式。
"""
import io

P = "tools/verify_craft.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	if _checks < MIN_ASSERTIONS:
		_fails += 1
		print("FAIL  断言数不足：实跑 %d < 守卫 %d" % [_checks, MIN_ASSERTIONS])"""
new = u"""	# ---------------------------------------------------------------- 14. 图标配方
	#
	# 第二十九/三十改（用户需求 2）：右键看到的应该是
	#     [剑] + [淬潮石]  =  [绿剑]
	#     [红药水×2]       =  [绿红药水]
	# 而不是一段需要读懂的中文。数据由 C++ 的 `recipe` 给出，界面只负责画。
	print("=== 14. 图标配方 recipe ===")
	_grant([{"id": I_SWORD, "count": 1, "grade": 1},
		{"id": I_UP_GREEN, "count": 1, "grade": 0}])
	game.load_game(GRANT)

	# --- 14-a 升阶：两件**不同**的东西相加
	var up: Dictionary = game.get_craft_info(-1, 0)
	_ok(String(up.get("kind", "")) == "upgrade", "14a 剑的 kind == upgrade",
		str(up.get("kind", "")))
	var rec: Dictionary = up.get("recipe", {})
	_ok(not rec.is_empty(), "14b 升阶带 recipe（不是只有文字）",
		"keys=%s" % str(rec.keys()))
	var ins: Array = rec.get("inputs", []) if rec.get("inputs") is Array else []
	_ok(ins.size() == 2, "14c 升阶是两件相加（装备 + 材料）", "inputs=%d" % ins.size())
	if ins.size() == 2:
		var a: Dictionary = ins[0]
		var b: Dictionary = ins[1]
		_ok(int(a.get("item_id", -1)) == I_SWORD and int(a.get("count", 0)) == 1,
			"14d 第一件是装备本身 ×1", "id=%d count=%d" % [int(a.get("item_id", -1)), int(a.get("count", 0))])
		_ok(int(b.get("item_id", -1)) == I_UP_GREEN and int(b.get("count", 0)) == 1,
			"14e 第二件是升阶材料 ×1", "id=%d count=%d" % [int(b.get("item_id", -1)), int(b.get("count", 0))])
		_ok(not String(a.get("sprite", "")).is_empty() and not String(b.get("sprite", "")).is_empty(),
			"14f 两件都带 sprite（界面靠它画图标）",
			"sprites=[%s, %s]" % [String(a.get("sprite", "")), String(b.get("sprite", ""))])
		_ok(int(a.get("grade", 0)) == 1 and int(b.get("grade", 0)) == 0,
			"14g 装备带品级、材料不带（材料自身无品级）",
			"%d / %d" % [int(a.get("grade", -1)), int(b.get("grade", -1))])
	var out: Dictionary = rec.get("output", {}) if rec.get("output") is Dictionary else {}
	_ok(int(out.get("item_id", -1)) == I_SWORD and int(out.get("grade", 0)) == 2,
		"14h 产物是同款、高一品级（白→绿）",
		"id=%d grade=%d" % [int(out.get("item_id", -1)), int(out.get("grade", -1))])
	_ok(String(rec.get("symbol", "")) == "=", "14i 材料够 => symbol 是 =",
		"symbol=%s ready=%s" % [String(rec.get("symbol", "")), str(up.get("ready", false))])

	# --- 14-j 材料不够时 symbol 变 "…"（但仍给出完整公式，玩家看得出要凑什么）
	_grant([{"id": I_SWORD, "count": 1, "grade": 1}])
	game.load_game(GRANT)
	var up2: Dictionary = game.get_craft_info(-1, 0)
	var rec2: Dictionary = up2.get("recipe", {})
	_ok(String(rec2.get("symbol", "")) == "…", "14j 材料不够 => symbol 是 …（公式照样给出）",
		"symbol=%s ready=%s" % [String(rec2.get("symbol", "")), str(up2.get("ready", false))])

	# --- 14-k 合成：同款两瓶，用 count=2 表达，不画两遍
	_grant([{"id": I_POTION_RED, "count": 1, "grade": 1},
		{"id": I_POTION_RED, "count": 1, "grade": 1}])
	game.load_game(GRANT)
	var mg: Dictionary = game.get_craft_info(-1, 0)
	var recm: Dictionary = mg.get("recipe", {})
	var im: Array = recm.get("inputs", []) if recm.get("inputs") is Array else []
	_ok(not recm.is_empty() and im.size() == 1, "14k 合成是「同一瓶 ×N」（一条，不是两条）",
		"inputs=%d" % im.size())
	if im.size() == 1:
		_ok(int(im[0].get("count", 0)) == 2, "14l 需要 2 瓶",
			"count=%d" % int(im[0].get("count", 0)))
		_ok(not String(im[0].get("sprite", "")).is_empty(), "14m 带 sprite",
			"sprite=%s" % String(im[0].get("sprite", "")))
	var outm: Dictionary = recm.get("output", {}) if recm.get("output") is Dictionary else {}
	_ok(int(outm.get("grade", 0)) == 2 and int(outm.get("item_id", -1)) == I_POTION_RED,
		"14n 产物是高一品级的同款药水",
		"id=%d grade=%d" % [int(outm.get("item_id", -1)), int(outm.get("grade", -1))])

	# --- 14-o 不能升也不能合的道具：recipe 为空
	_grant([{"id": I_GEM_ATK, "count": 1, "grade": 0}])
	game.load_game(GRANT)
	var g2: Dictionary = game.get_craft_info(-1, 0)
	_ok(String(g2.get("kind", "")) == "none", "14o 宝石 kind == none", str(g2.get("kind", "")))
	var rec3: Dictionary = g2.get("recipe", {})
	_ok(rec3.is_empty(), "14p 不能升也不能合 => recipe 为空（界面退回纯文字）",
		"keys=%s" % str(rec3.keys()))

	if _checks < MIN_ASSERTIONS:
		_fails += 1
		print("FAIL  断言数不足：实跑 %d < 守卫 %d" % [_checks, MIN_ASSERTIONS])"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

# 断言下界：48 → 66（新增 18 条）
s = s.replace(u"const MIN_ASSERTIONS := 48", u"const MIN_ASSERTIONS := 66", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PROBE_CRAFT_PATCH_OK")
