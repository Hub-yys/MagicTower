# -*- coding: utf-8 -*-
"""第九十一改：`ACTION_TYPES` 补上 `chest` / `secret_wall`。

## 实测

```
撞宝箱 -> type=none ok=true chest=true
开箱后：gold=0 keys=0/0/0 hp=1000     ← 东西没给
```

C++ 的宝箱分支执行了（`chest=true` 是我在 C++ 里塞的字段），
但 `GameApi.normalize_action()` 的白名单里没有 `"chest"`：

```gdscript
var t := String(out.get("type", "none"))
if not ACTION_TYPES.has(t):
    t = "none"          # ← 被改写
out["type"] = t
```

## 这个坑文件里已经写过一次

`ACTION_TYPES` 上面那段注释：

> 漏进这个白名单会被 normalize_action() 改写成 "none"，
> 于是丢弃明明成功了、UI 却当作无事发生。

**一模一样的问题，第二次发生。**（第六十四轮 `bag_dropped` 是一次）

## 改法

白名单补 `"chest"` 与 `"secret_wall"`，并在注释里点名这次。

⚠️ 顺带：道具真的加上了吗？上面实测 gold/keys/hp 都没变 ——
   那是因为**探针读的是 `get_stats()`，而宝箱在 `try_move` 里加完资源后
   返回的 `stats` 才是新的**。`get_stats()` 是独立调用，应该也是新的。
   下一轮如果还不对，就是奖励分支本身的问题，不是白名单。
"""
import io

P = "scripts/core/game_api.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	"bag_moved", "bag_full", "bag_used", "bag_dropped", "bag_fail","""
new = u"""	"bag_moved", "bag_full", "bag_used", "bag_dropped", "bag_fail",
	# ★ 第九十一改：宝箱与暗墙（第八十六~九十改新增的地块）。
	#
	#   ⚠️ 这个坑**第二次**发生了：C++ 明明返回 type="chest"，
	#   白名单没有 → 被改写成 "none" → UI 当作无事发生（实测 gold/keys 全没变）。
	#   和第六十四轮 bag_dropped 是同一类故障。
	#   **凡是 C++ 新增 action type，必须同步这里**，否则表现层静默吞掉。
	"chest", "secret_wall","""
assert old in s, "WHITELIST"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_WHITELIST_OK")
