# -*- coding: utf-8 -*-
"""第七十三改：补「合成配方必须是两条输入」的断言。

## 背景

用户：「合成弹出的界面 不是 Z = X + Y 不是这样啊（X Y 也可能时同一个道具）」

C++ 改成 `for (k = 0; k < need; ++k) ins.push_back(...)` 之后，
`recipe.inputs` 应该是 **2 条**（各 count=1），而不是 1 条 count=2。

但现有断言 `14k 合成是「同一瓶 ×N」（一条，不是两条）` 是**旧契约**，
它会把这个改动判红。这条必须跟着改成新契约。

⚠️ 这条断言在 `verify_craft.gd`，测的是**后端数据结构**；
   而「点按钮没效果」是 DLL 没链接（旧版），与断言无关。
"""
import io

P = "tools/verify_craft.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	_ok(not recm.is_empty() and im.size() == 1, "14k 合成是「同一瓶 ×N」（一条，不是两条）",
		"inputs=%d" % im.size())
	if im.size() == 1:
		_ok(int(im[0].get("count", 0)) == 2, "14l 需要 2 瓶",
			"count=%d" % int(im[0].get("count", 0)))
		_ok(not String(im[0].get("sprite", "")).is_empty(), "14m 带 sprite",
			"sprite=%s" % String(im[0].get("sprite", "")))"""

new = u"""	# ★ 第七十三改：改成**两条输入**（`X + Y = Z`）。
	#
	#   用户：「合成弹出的界面 不是 Z = X + Y 不是这样啊（X Y 也可能时同一个道具）」
	#   原来写成「同一瓶 ×2」（一条、count=2），是为了省面板宽度；
	#   但用户从一开始要的就是把图标一个个摆出来。
	_ok(not recm.is_empty() and im.size() == 2, "14k 合成是**两条输入** X + Y（不是「同一瓶 ×2」）",
		"inputs=%d" % im.size())
	if im.size() == 2:
		var a2: Dictionary = im[0]
		var b2: Dictionary = im[1]
		_ok(int(a2.get("count", 0)) == 1 and int(b2.get("count", 0)) == 1,
			"14l 每条输入各 count=1（图标一个个摆）",
			"%d / %d" % [int(a2.get("count", 0)), int(b2.get("count", 0))])
		# 两条可以是同一件道具，但 id 必须一致（合成只认同款）
		_ok(int(a2.get("item_id", -1)) == int(b2.get("item_id", -2)),
			"14m 两条输入是**同款**（X 与 Y 可以是同一个道具，但必须同 id）",
			"%d vs %d" % [int(a2.get("item_id", -1)), int(b2.get("item_id", -2))])
		_ok(not String(a2.get("sprite", "")).is_empty()
				and not String(b2.get("sprite", "")).is_empty(),
			"14n 两条都带 sprite（界面靠它画图标）",
			"[%s, %s]" % [String(a2.get("sprite", "")), String(b2.get("sprite", ""))])"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

# 后面那条 14n（产物）重号了，改成 14o'；先看它原名
s = s.replace(u"""	_ok(int(outm.get("grade", 0)) == 2 and int(outm.get("item_id", -1)) == I_POTION_RED,
		"14n 产物是高一品级的同款药水",""",
              u"""	_ok(int(outm.get("grade", 0)) == 2 and int(outm.get("item_id", -1)) == I_POTION_RED,
		"14o 产物是高一品级的同款药水",""", 1)

# 14o/14p（宝石）重号，顺延
s = s.replace(u"""	_ok(String(g2.get("kind", "")) == "none", "14o 宝石 kind == none", str(g2.get("kind", "")))""",
              u"""	_ok(String(g2.get("kind", "")) == "none", "14p 宝石 kind == none", str(g2.get("kind", "")))""", 1)
s = s.replace(u"""	_ok(rec3.is_empty(), "14p 不能升也不能合 => recipe 为空（界面退回纯文字）",""",
              u"""	_ok(rec3.is_empty(), "14q 不能升也不能合 => recipe 为空（界面退回纯文字）",""", 1)

# 断言数：原来 14k/14l/14m 三条 → 现在 14k/14l/14m/14n 四条，+1
s = s.replace(u"const MIN_ASSERTIONS := 66", u"const MIN_ASSERTIONS := 67", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_CRAFT_PROBE_OK")
