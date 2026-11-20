# -*- coding: utf-8 -*-
"""第一百三十三改：`check_difficulty` 的保守判据跳过了**塔主**。

## 实测

```
F9  清完  atk=792 def=290
F10 清完  atk=1050 def=158   hp=964/2846
通关=false   VERDICT=TOO_HARD
```

数值上完全打得过：
```
塔主 def=220  →  玩家每刀 1050-220 = 830
塔主 hp=2500  →  ceil(2500/830) = 4 回合
塔主 atk=450  →  每回合打 450-158 = 292，4 回合共 876
玩家血 964 > 876  ✓
```

但它**从来没去打塔主**，因为这一段：

```gdscript
if (int(st.get("hp", 1)) - dmg) * 4 < int(st.get("max_hp", 1)):
    if not _is_chokepoint(n):
        continue          # ← 这场太贵，先攒属性
```

`(964-876)*4 = 352 < 2846` → 触发保守 → 塔主不是 `_is_chokepoint` → **跳过**。

而出口 `TILE_EXIT` 要求 `m_boss_dead`，于是 `_goto_type(T_EXIT)` 永远失败 →
`通关=false` → `TOO_HARD`。

## 这和 `autoplay` 那次是同一个 bug

`autoplay.gd` 已经被我修过（第一百零九轮前的 `is_boss` 豁免）：

> 判据的前提是「可以延后」，而塔主不可延后。

`check_difficulty.gd` 里还留着同样的问题。

## 改法

塔主（`monster_id == MONSTER_BOSS_ID`，即 9）跳过保守判据。
"""
import io

P = "tools/check_difficulty.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""					if (int(st.get("hp", 1)) - dmg) * 4 < int(st.get("max_hp", 1)):
						if not _is_chokepoint(n):
							continue"""

new = u"""					# ★ 第一百三十三改：**塔主永不跳过**。
					#
					#   下面这条保守判据的本意是"打不起的怪先绕开、攒属性再来"。
					#   但塔主是通关的唯一路径 —— "先攒属性再来"在它这里等于
					#   "永远不打"，出口（TILE_EXIT 要求 m_boss_dead）就永远走不到。
					#
					#   与 `autoplay.gd` 的同类修复一致：判据的前提是"可以延后"，
					#   而塔主不可延后。
					var is_boss2 := int(mv.get("id", -1)) == 9
					if not is_boss2 and (int(st.get("hp", 1)) - dmg) * 4 < int(st.get("max_hp", 1)):
						if not _is_chokepoint(n):
							continue"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_BOSS_EXEMPT_OK")
