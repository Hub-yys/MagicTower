# -*- coding: utf-8 -*-
"""第一百一十七改：宝箱分支**漏了移动玩家** —— 视觉与逻辑错开一格。

## 实测

```
层=2 玩家=(9,8) 朝向下
发起移动到 (9,9)        ← 宝箱在这
try_move -> type=chest ok=true
...
玩家现在=(9,8)          ← **没动！**
再查目标格 (9,9)：type=0 地板   ← 格子确实开了
```

## 后果（用户看到的）

C++ 开了箱子但不移动玩家；而 `_play_chest()` 里有：

```gdscript
_board.refresh_tile(cell)
_board.set_player_cell(cell, true)     # ← 视觉上把玩家"挪"进箱子格
```

于是**视觉位置和逻辑位置差一格**。玩家下一次移动从 `(9,8)` 出发，
但画面上人在 `(9,9)` —— 他标出的"空格"和实际触发的格子对不上：

> 「我刚才标记处拾取道具袋里这个道具，怎么提示拾取宝箱黄钥匙？」

对照 `pickup` / `bag_moved` 分支，它们**都有**：

```cpp
m_px = tx;
m_py = ty;
```

宝箱分支漏了。

## 改法

宝箱分支在 `slot.type = TILE_EMPTY;` 之后补上 `m_px = tx; m_py = ty;`。

⚠️ 同时**不能**删 `_play_chest` 里的 `set_player_cell` ——
   那是表现层的兜底（C++ 已经移动过，这里再设一次是幂等的）。

## 顺带：清掉调试字段

`dbg_chest_branch` / `dbg_reward_tile` / `dbg_reward_count` 是排查时加的，
不该留在正式返回里。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

old = u"""		// 宝箱格变空地（可以走过去）
		mt::Cell &slot = cell_at(tx, ty);
		slot.type = mt::TILE_EMPTY;
		slot.monster_id = -1;
		push_log(zh("打开宝箱：获得 ") + zh(rmeta.name)
			+ (reward_count > 1 ? (zh(" ×") + num(reward_count)) : String()));
		Dictionary r = make_result("chest", true);
		r["chest"] = true;
		r["dbg_chest_branch"] = true;
		r["dbg_reward_tile"] = reward_tile;
		r["dbg_reward_count"] = reward_count;
		r["reward"] = reward_tile;"""

new = u"""		// 宝箱格变空地（可以走过去）
		mt::Cell &slot = cell_at(tx, ty);
		slot.type = mt::TILE_EMPTY;
		slot.monster_id = -1;
		// ★ 第一百一十七改：**必须移动玩家**。
		//
		//   漏了这两行的后果：格子开了、玩家没动，而表现层 `_play_chest()`
		//   里有 `set_player_cell(cell, true)` —— 于是**视觉位置和逻辑位置差一格**。
		//   玩家画面上站在箱子格，逻辑上还站在前一格，
		//   下一次移动触发的是"面前那格"，他标出的位置就对不上了。
		//   （用户：「我刚才标记处拾取…怎么提示拾取宝箱黄钥匙？」）
		//
		//   对照 `pickup` / `bag_moved` 分支，它们都有这两行 —— 宝箱是漏的。
		m_px = tx;
		m_py = ty;
		push_log(zh("打开宝箱：获得 ") + zh(rmeta.name)
			+ (reward_count > 1 ? (zh(" ×") + num(reward_count)) : String()));
		Dictionary r = make_result("chest", true);
		r["chest"] = true;
		r["reward"] = reward_tile;"""
assert old in s, "CHEST"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_CHEST_MOVE_OK")
