# -*- coding: utf-8 -*-
"""第九十六改：宝箱 `walkable` 改成 `true` —— 它是**可以踩上去的**。

## 探针报错

```
AUTOPLAY_RESULT=FAIL reason=第6层上楼: 无路径
```

`autoplay` 的 BFS 遇到 `walkable == false` 直接跳过：

```gdscript
if not bool(ti.get("walkable", false)):
    continue
```

而我把宝箱的 `walkable` 设成 `false`（当时想的是"没开的箱子不可穿过"），
于是**宝箱在 BFS 眼里就是一堵墙** —— 它挡在任何通路上都能切断全图。

## 这个设定本来就是错的

宝箱的正确语义是"走上去就打开"，它**不该阻挡通行**：

- 玩家看到箱子，自然会想走过去；
- 阻挡通行会让它变成"墙"的变体，与暗墙重复；
- 而且一旦宝箱挡住关键通道，整个关卡就不可通了（本次就是这样）。

## 改法

`tile_meta` 里宝箱的 `walkable` 改成 `true`。
C++ 的 `step_onto` 里宝箱分支本来就在**移动之后**结算，不受这个标志影响。

⚠️ 暗墙 `TILE_FAKE_WALL` 必须保持 `walkable == false` ——
   它就是墙，只是"撞得开"。这条不能跟着改。
"""
import io

P = "src/game_data.h"
s = io.open(P, encoding="utf-8").read()

old = u"""			// 宝箱：踩上去即开（不可穿过「未开的箱」—— 开了才是空地）
			{ "gem_up_green", "宝箱", false },     // 21"""
new = u"""			// ★ 第九十六改：宝箱 **walkable = true**。
			//
			//   原来设的 false（"没开的箱子不可穿过"）导致 `autoplay` 的 BFS
			//   把宝箱当墙 —— 它挡在任何通路上都能切断全图（实测 F6 直接无路径）。
			//
			//   宝箱的正确语义是"走上去就打开"，不该阻挡通行：
			//   玩家看到箱子自然会想走过去；阻挡会让它退化成"墙的变体"，
			//   与暗墙重复；而且一旦挡住关键通道，整层就不可通了。
			{ "gem_up_green", "宝箱", true },      // 21"""
assert old in s, "CHEST"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_CHEST_WALKABLE_OK")
