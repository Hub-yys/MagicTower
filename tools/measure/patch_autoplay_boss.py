# -*- coding: utf-8 -*-
"""第九十八改：`autoplay` 的「省血」判据不该跳过**塔主**。

## 实测

```
第10层清完  hp=1168/3000 atk=484 def=353
AUTOPLAY_RESULT=FAIL reason=第10层找出口: 被挡(none)@(9, 8)
```

数值上完全打得过（塔主伤害 97/回合，10 回合共 970 < 1168），
但 autoplay 从来没去打它 —— 出口才报"被挡"（因为 `m_boss_dead == false`）。

## 根因

`_best_action()` 里有一段保守判据：

```gdscript
if (st.hp - dmg) * 4 < st.max_hp:
    if not _is_chokepoint(n):
        continue          # ← 这场太贵，先攒属性再来
```

设计意图是「打不起的怪先绕开」。但**塔主是通关唯一路径**，
"先攒属性再来"在它这里等于"永远不打"。这和第八十轮那次
「哨兵把延后变成永远打不了」是**同一类错误**：
**判据的前提是"可以延后"，而塔主不可延后。**

## 改法

塔主（`monster_id == MONSTER_BOSS_ID`）**跳过保守判据**。
判断方式：`get_monster_info` 返回的 `id` 等于 boss id。

⚠️ 只豁免塔主，不豁免普通怪 —— 普通怪确实可以绕。
"""
import io

P = "tools/autoplay.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""					if (int(st.get("hp", 1)) - dmg) * 4 < int(st.get("max_hp", 1)):
						if not _is_chokepoint(n):
							continue"""

new = u"""					# ★ 第九十八改：**塔主永不跳过**。
					#
					#   下面这条保守判据的本意是"打不起的怪先绕开、攒属性再来"。
					#   但塔主是通关的唯一路径 —— "先攒属性再来"在它这里等于
					#   "永远不打"，出口就会一直报"被挡"。
					#   这与第八十轮「哨兵把延后变成永远打不了」是同一类错误：
					#   **判据的前提是"可以延后"，而塔主不可延后。**
					var is_boss := int(mv.get("id", -1)) == 9
					if not is_boss and (int(st.get("hp", 1)) - dmg) * 4 < int(st.get("max_hp", 1)):
						if not _is_chokepoint(n):
							continue"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_AUTOPLAY_BOSS_OK")
