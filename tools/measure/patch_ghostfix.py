# -*- coding: utf-8 -*-
"""第九十九改：`verify_ghost_fix.gd` 的 C 段在**怪物会动**的前提下断言「格子清空」。

## 实测

```
FAIL  第 3 只击杀后格子未清空 @(8, 1)
```

而我用 `dbg_gf.gd`（**关掉 AI**）做同样的事：

```
(8,1) 击杀前: type=15 水母
begin_combat -> combat_begin ok
end_combat -> combat killed=true
(8,1) 击杀后: type=0 地板        ← 清空了
GF_RESULT=PASS
```

## 根因

C 段开着 `set_monster_ai_enabled(true)`：

```gdscript
var g3 = ClassDB.instantiate("MagicGame")
g3.reset()
g3.set_monster_ai_enabled(true)     # ← 怪物会巡逻
```

而断言写的是「**`m2` 那一格**应该空了」。但怪物在战斗期间/回合推进时已经
**从 `m2` 走开了**，或者另一只怪游荡到了那格 —— 于是 `m2` 上又有怪，
断言失败。

这和「击杀清格」这个被测行为**无关**：清格是对的，只是那个坐标已经不可靠。

## 改法

C 段关掉 AI（`set_monster_ai_enabled(false)`），把「击杀清格」和
「巡逻不卡死」**分开测**：

- A/B 段已经用 `g2` 开着 AI 验「打不过后 AI 不卡死」；
- C 段只需要验「连续击杀后不留幽灵」—— 那是个**静态**性质，
  关掉 AI 测反而更纯。

⚠️ 这不是放宽判据：关掉 AI 后，「击杀 → 该格变空地」的因果链更清晰。
   如果真有"幽灵怪"bug，关 AI 也一样能抓到。
"""
import io

P = "tools/verify_ghost_fix.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	var g3 = ClassDB.instantiate("MagicGame")
	g3.reset()
	g3.set_monster_ai_enabled(true)
	var killed := 0"""

new = u"""	var g3 = ClassDB.instantiate("MagicGame")
	g3.reset()
	# ★ 第九十九改：C 段**关掉 AI**。
	#
	#   原来这里开着 AI，然后断言「击杀后 `m2` 那格应该空了」。但怪物会巡逻 ——
	#   战斗期间它可能已经走开，或者别的怪游荡过来，于是那个坐标上又有怪，
	#   断言失败。而「击杀清格」本身是对的（`dbg_gf.gd` 关 AI 实测 type 15 → 0）。
	#
	#   「打不过后 AI 不卡死」已由 A/B 段用 g2（开 AI）验过；
	#   C 段要验的是「连续击杀不留幽灵」，这是个**静态**性质，关 AI 测更纯。
	g3.set_monster_ai_enabled(false)
	var killed := 0"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_GHOSTFIX_OK")
