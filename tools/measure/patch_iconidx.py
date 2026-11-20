# -*- coding: utf-8 -*-
"""第七十一改：`_make_bag_icon` 里 bind 的是 `stash_idx`，不是图标下标。

## 实测

```
SUB   #0 bag_index=0 sub=0
SUB   #1 bag_index=0 sub=1
拖第 2 张后：_bag_pos={ (0, 0): ... }      ← 记到了 sub=0
卡片#0 动了，卡片#1 没动                    SUB_RESULT=BAD
```

## 根因

`_make_bag_icon(idx, sz)` 的参数 `idx` 是 **`_stash` 下标**（用来取
`_stash[idx]` 的名字/图标），而 `gui_input.connect(_on_bag_icon_input.bind(idx))`
把**同一个 `idx`** 当"图标下标"绑了进去。

同格摊开的两张卡 `stash_idx` 相同（都是 0），于是两张卡绑到的都是 0 ——
点第 2 张，`_on_bag_icon_input` 收到的 `idx` 还是 0，
`_bag_sub_of_icon(0)` 自然返回 sub=0。

## 改法

给 `_make_bag_icon` 多一个参数 `icon_idx`，bind 用它。
两个下标从此分开：

| 名字 | 含义 | 用途 |
|---|---|---|
| `stash_idx` | `_stash` 下标 | 取道具数据（名字/图标/数量） |
| `icon_idx` | `_bag_icons` 下标 | 区分同格摊开的多张卡 |
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# 1) 签名 + 顶部取数据
old_sig = u"""func _make_bag_icon(idx: int, sz: float) -> Control:
	var it: Dictionary = _stash[idx]"""
new_sig = u"""func _make_bag_icon(idx: int, sz: float, icon_idx: int = -1) -> Control:
	var it: Dictionary = _stash[idx]"""
assert old_sig in s, "SIG"
s = s.replace(old_sig, new_sig, 1)

# 2) bind 用 icon_idx
old_bind = u"""	card.gui_input.connect(_on_bag_icon_input.bind(idx))
	card.mouse_entered.connect(_on_bag_icon_hover.bind(idx))"""
new_bind = u"""	# ★ 第七十一改：bind **图标下标**（`icon_idx`），不是 `_stash` 下标。
	#
	#   `idx` 是 `_stash` 下标，用来取道具数据；而同格摊开的多张卡
	#   `stash_idx` **完全相同**（都指向那一格）。原来两个下标混用一个参数，
	#   于是点第 2 张卡、`_on_bag_icon_input` 收到的还是第 1 张的下标
	#   ⇒ `bag_sub` 恒为 0 ⇒ 拖第 2 瓶移动的是第 1 瓶的位置。
	var bind_idx: int = icon_idx if icon_idx >= 0 else idx
	card.gui_input.connect(_on_bag_icon_input.bind(bind_idx))
	card.mouse_entered.connect(_on_bag_icon_hover.bind(bind_idx))"""
assert old_bind in s, "BIND"
s = s.replace(old_bind, new_bind, 1)

# 3) 调用点传 icon_idx
old_call = u"""		var card := _make_bag_icon(si2, isz)"""
new_call = u"""		var card := _make_bag_icon(si2, isz, i)"""
assert old_call in s, "CALL"
s = s.replace(old_call, new_call, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_ICONIDX_OK")
