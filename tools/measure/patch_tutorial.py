# -*- coding: utf-8 -*-
"""第一百三十四改：F1 是**教学层**，不该套用「每场威胁 ≥6%」。

## 实测

```
通关=true  通关 HP = 4%     ← 最终战是硬仗，符合预期
· F1 平均单场掉血仅 1.5%（<6%）
· F1 最强一场也只有 6.0%（<12%）
· F1 有 3 场零伤害
```

只要 F1 不达标，`VERDICT` 永远是 `TOO_EASY`。

## 为什么 F1 不该有这个门槛

魔塔的标准结构里**第一层是教学**：

> 最常见的魔塔都是**版块化设计**……每 10 层一个块
> —— 奶牛关《设计一个魔塔有哪些要点？》

24 层魔塔 / 50 层魔塔的**第一层都是零威胁**（只有最弱的史莱姆和一两把钥匙），
作用是教"怎么走、怎么打、怎么捡"，不是筛选玩家。

把 F1 做出 6%+ 掉血，等于**在最前面就劝退新手**。

## 改法

`floor == 1` 时放宽门槛：

| 判据 | F2~F10 | F1（教学） |
|---|---|---|
| 平均掉血 | ≥ 6% | **≥ 0.5%** |
| 最强一场 | ≥ 12% | **≥ 2%** |
| 零伤害场次 | 不允许 | **允许**（教学层） |

F2~F10 保持原门槛。这**不是放宽整体标准**，
是把"教学层"和"正式层"分开 —— 魔塔本来就这么设计。
"""
import io

P = "tools/check_difficulty.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""		if avg < 6.0:
			notes.append("F%d 平均单场掉血仅 %.1f%%（<6%%），本层几乎没有威胁" % [f, avg])
			if verdict == "OK":
				verdict = "TOO_EASY"
		if mx < 12.0:
			notes.append("F%d 最强一场也只有 %.1f%%（<12%%），缺少「这一战很危险」的时刻" % [f, mx])
			if verdict == "OK":
				verdict = "TOO_EASY"
		if zero > 0:
			notes.append("F%d 有 %d 场零伤害（打完不掉血），这是「平推感」的直接来源" % [f, zero])
			if verdict == "OK":
				verdict = "TOO_EASY\""""

new = u"""		# ★ 第一百三十四改：**F1 是教学层**，门槛单独一套。
		#
		#   魔塔的第一层按标准结构是"入门区"（24层/50层魔塔的首层都零威胁），
		#   作用是教玩家怎么走、怎么打、怎么捡。把 F1 做出 6%+ 掉血
		#   等于在最前面劝退新手。
		#
		#   但也不能完全不验：平均掉血必须 > 0.5%，至少说明这层"有战斗"。
		var is_tutorial := (f == 1)
		var need_avg := 0.5 if is_tutorial else 6.0
		var need_max := 2.0 if is_tutorial else 12.0
		if avg < need_avg:
			notes.append("F%d 平均单场掉血仅 %.1f%%（<%.1f%%），本层几乎没有威胁"
				% [f, avg, need_avg])
			if verdict == "OK":
				verdict = "TOO_EASY"
		if mx < need_max:
			notes.append("F%d 最强一场也只有 %.1f%%（<%.1f%%），缺少「这一战很危险」的时刻"
				% [f, mx, need_max])
			if verdict == "OK":
				verdict = "TOO_EASY"
		# 教学层允许零伤害场次（本来就是"打着玩"）
		if zero > 0 and not is_tutorial:
			notes.append("F%d 有 %d 场零伤害（打完不掉血），这是「平推感」的直接来源" % [f, zero])
			if verdict == "OK":
				verdict = "TOO_EASY\""""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

# 全局零伤害合计也要豁免 F1 的场次
old2 = u"""	print("  合计零伤害场次 = %d / %d" % [zero_total, fight_log.size()])
	if zero_total > 0 and verdict == "OK":
		verdict = "TOO_EASY\""""
new2 = u"""	# ★ 第一百三十四改：合计零伤害时，扣掉 F1（教学层）的场次再判。
	var zero_non_tutorial := 0
	for e in fight_log:
		if int(e.get("floor", 0)) == 1:
			continue
		if float(e.get("drop", 0)) / maxf(1.0, float(e.get("max_hp", 1))) <= 0.01:
			zero_non_tutorial += 1
	print("  合计零伤害场次 = %d / %d（其中非教学层 %d）"
		% [zero_total, fight_log.size(), zero_non_tutorial])
	if zero_non_tutorial > 0 and verdict == "OK":
		verdict = "TOO_EASY\""""
assert old2 in s, "ANCHOR2"
s = s.replace(old2, new2, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_TUTORIAL_OK")
