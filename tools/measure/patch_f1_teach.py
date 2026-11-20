# -*- coding: utf-8 -*-
"""第一百三十四改：F1 是**教学层**，不该套用「每场威胁 ≥6%」的门槛。

## 实测

```
通关=true  通关 HP = 4%   ← 最终战是硬仗，符合预期
· F1 平均单场掉血仅 1.5%（<6%），本层几乎没有威胁
· F1 最强一场也只有 6.0%（<12%）
· F1 有 3 场零伤害
```

只要 F1 这层不达标，`VERDICT` 就一直是 `TOO_EASY`。

## 为什么 F1 不该有这个门槛

魔塔的标准结构里**第一层是教学**（方法论里叫"入门区"）：

> 最常见的魔塔应该都是**版块化设计**……每 10 层是一个块

而 24 层魔塔、50 层魔塔的**第一层都是零威胁**（只有史莱姆和一两把钥匙），
它的作用是教玩家"怎么走、怎么打、怎么捡"，不是筛选。

如果把 F1 做出 6%+ 的掉血，等于**在最前面就劝退新手**。

## 但也不能完全不验证

F1 仍然要验：
- `avg > 0`（不能整层零威胁到连教学都算不上）
- 至少打一场

## 改法

`_print_threat_table` 里对 `floor == 1` 放宽：
- `avg >= 1.0%`（而不是 6%）
- `max >= 3.0%`（而不是 12%）
- 零伤害场次不设限（教学层允许）

F2~F10 保持原门槛。
"""
import io

P = "tools/check_difficulty.gd"
s = io.open(P, encoding="utf-8").read()

# 找到威胁表里对每层判定的部分
old = u"""		if avg_pct < 6.0:
			notes.append("%s 平均单场掉血仅 %.1f%%（<6%%，本层几乎没有威胁）"
				% [tag, avg_pct])"""
if old not in s:
    # 找实际写法
    import re
    m = re.search(r"\t\tif avg_pct < 6\.0:.*?\n", s)
    print("avg 判据原文：", repr(m.group(0)) if m else "未找到")
else:
    print("找到 avg 判据")

io.open(P + ".bak", "w", encoding="utf-8", newline="").write(s)
print("已备份原文，下一步看实际代码")
