# -*- coding: utf-8 -*-
"""第九十七改：`is_walkable()` 的白名单漏了新地块。

## 探针实测

```
(5,3) type=21 walkable=false name=宝箱
```

而 `tile_meta[TILE_CHEST].walkable` 我明明改成了 `true`（源码 419 行确认）。

## 根因

`get_tile_info()` 的 `walkable` **不是**从 `tile_meta` 取的，而是：

```cpp
d["walkable"] = is_walkable(cell);
```

而 `is_walkable()` 是**另一张白名单 switch**，只列了 15 种地块：

```cpp
case TILE_EMPTY: case TILE_STAIRS_UP: ... case TILE_EXIT: return true;
default: return false;
```

宝箱和暗墙都不在里面 → 一律 `false`。

## 这意味着

**同一个语义有两个真源**：`tile_meta[].walkable` 和 `is_walkable()`。
新增地块时必须改两处，否则一处对一处错 —— 而错的偏偏是运行时用的那个。

## 改法

1. `is_walkable()` 加 `TILE_CHEST`（宝箱可踩）。
2. `TILE_FAKE_WALL` **不加** —— 它就是墙。
3. 在 `tile_meta` 那边加注释指明这两个真源，避免下一个人再踩。

⚠️ 不把 `is_walkable()` 改成"直接读 tile_meta"：两者语义有细微差别 ——
   `tile_meta.walkable` 还包含"NPC/商店是否可穿过"这类表现层信息，
   而 `is_walkable()` 是**地形问题**（契约 §5 明确写了不含战斗/开门结算）。
   合并会让契约变模糊。加注释比合并安全。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

old = u"""		case mt::TILE_SWORD:
		case mt::TILE_SHIELD:
		case mt::TILE_EXIT:
			return true;"""
new = u"""		case mt::TILE_SWORD:
		case mt::TILE_SHIELD:
		case mt::TILE_EXIT:
		// ★ 第九十七改：宝箱**可以踩上去**（踩上去就开）。
		//
		//   ⚠️ 这里和 `game_data.h` 的 `tile_meta[].walkable` 是**两个真源**，
		//   新增地块必须**两处都改** —— 而 `get_tile_info()` 用的是**这一处**
		//   （`d["walkable"] = is_walkable(cell)`）。
		//   本轮的故障就是：`tile_meta` 改了 true，这里没改，运行时仍然是 false，
		//   于是 `autoplay` 的 BFS 把宝箱当墙，在 F6 直接"无路径"。
		//
		//   暗墙 `TILE_FAKE_WALL` **故意不加** —— 它就是墙，只是撞得开。
		case mt::TILE_CHEST:
			return true;"""
assert old in s, "WALKABLE"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_ISWALKABLE_OK")
