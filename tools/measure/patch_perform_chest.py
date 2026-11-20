# -*- coding: utf-8 -*-
"""第一百零二改：`chest` / `secret_wall` 没有演出分支 —— 格子不刷新。

## 用户

「道具我明明在地图上拾取了，图标却没有消失」

## 根因

`scripts/main.gd` 的 `_perform()` 是一张 `match t:` 分派表。
我第八十六~九十改在 C++ 里新增了两种 action type，也补进了
`GameApi.ACTION_TYPES` 白名单 —— **但没补 `_perform()` 的分支**。

于是 `chest` / `secret_wall` 落进：

```gdscript
_: pass
```

`pass` = 什么都不做 = **不 `refresh_tile()`、不移动玩家**。
C++ 那边格子已经是空地了，但画面还停在旧贴图上，
玩家看到的就是"东西捡了、图标还在"。

## 这条和第九十一改是同一个坑的两半

| 层 | 漏了会怎样 |
|---|---|
| `ACTION_TYPES`（GameApi） | `type` 被改写成 `none`，分支根本不进 |
| `_perform()`（main.gd） | `type` 对，但没分支 → `pass` → 画面不动 |

**新增 action type 必须两处都加**，只加一处就是这种"半死"状态：
逻辑对了、画面没跟上。

## 改法

1. `chest`：像 `pickup` 一样演 —— 格子淡出、刷新、玩家走进去。
2. `secret_wall`：墙破除，**玩家不移动**（墙撞开当回合原地停），
   格子刷新 + 一个"墙塌"的反馈。

⚠️ `secret_wall` 不能复用 `_play_move` —— C++ 明确写了"撞开当回合不进"，
   表现层跟着走进去会造成"穿墙"的错觉。
"""
import io

P = "scripts/main.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""		"pickup":
			await _play_pickup(r, ctx)"""

new = u"""		"pickup":
			await _play_pickup(r, ctx)

		# ★ 第一百零二改：**宝箱**（第十一轮新增的地块）。
		#
		#   漏掉这两个分支的后果就是用户报的「东西捡了、图标还在」：
		#   落进 `_: pass` → 不 refresh_tile → 画面停在旧贴图，
		#   而 C++ 那边格子已经是空地了。
		#
		#   ⚠️ 新增 action type 必须**两处都加**：
		#     · `GameApi.ACTION_TYPES` 白名单（否则 type 被改写成 none）
		#     · 这里的分派表（否则 pass，画面不动）
		"chest":
			await _play_chest(r, ctx)

		# ★ 第一百零二改：**暗墙**撞开。玩家**不移动** ——
		#   C++ 的 `secret_wall` 分支明确写了「撞开当回合停在原地」，
		#   表现层跟着走进去会造成"穿墙而过"的错觉。
		"secret_wall":
			await _play_secret_wall(r, ctx)"""
assert old in s, "DISPATCH"
s = s.replace(old, new, 1)

# 在 _play_pickup 之前插入两个新函数
old_fn = u"""func _play_pickup(r: Dictionary, ctx: Dictionary = {}) -> void:"""
new_fn = u"""## 宝箱：格子开箱 → 刷新成空地 → 玩家走进去 → 飘出奖励名。
##
## 与 `_play_pickup` 的区别只在反馈：宝箱要说"开出了什么"，
## 而 `_play_pickup` 说的是"这东西立刻生效了"。
func _play_chest(r: Dictionary, ctx: Dictionary = {}) -> void:
	var cell: Vector2i = _ctx_target(ctx)
	var center: Vector2 = _board_center(cell)
	var reward_name := String(r.get("reward_name", "道具"))
	var reward_count := int(r.get("reward_count", 1))

	_sfx("sfx_pickup", 0.92)          # 比普通拾取低一点，箱子更"沉"
	_board.play_vanish(cell, "pop")
	await _wait(0.14)

	# ★ 这一行是关键：不刷新的就是它 —— 用户看到的"图标没消失"。
	_board.refresh_tile(cell)
	_board.set_player_cell(cell, true)
	_apply_stats(r, r.get("stats", {}))
	_refresh_bag_panels()

	var txt := reward_name if reward_count <= 1 else "%s ×%d" % [reward_name, reward_count]
	_fx.notice("宝箱：%s" % txt, center + Vector2(0, -20), MtPalette.GOLD, 17)
	await _wait(0.10)


## 暗墙：墙塌 → 刷新成空地 → **玩家不移动**。
func _play_secret_wall(r: Dictionary, ctx: Dictionary = {}) -> void:
	var cell: Vector2i = _ctx_target(ctx)
	var center: Vector2 = _board_center(cell)

	_sfx("sfx_bagfull", 0.8)          # 低沉的"碎"感
	_board.shake(4.0, 0.16)
	_board.play_vanish(cell, "pop")
	await _wait(0.12)

	_board.refresh_tile(cell)
	# ⚠️ 不调 `set_player_cell` —— 玩家原地不动（见 C++ 的 secret_wall 分支注释）
	_fx.notice("暗门！", center + Vector2(0, -18), MtPalette.ACCENT, 17)
	await _wait(0.12)


func _play_pickup(r: Dictionary, ctx: Dictionary = {}) -> void:"""
assert old_fn in s, "FN"
s = s.replace(old_fn, new_fn, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_PERFORM_CHEST_OK")
