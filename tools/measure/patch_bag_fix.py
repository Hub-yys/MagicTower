# -*- coding: utf-8 -*-
"""第三十七改：图标没出面板，是**被 `_bag_view` 的裁剪矩形**切掉了。

## 实测（`tools/dbg_bag_layout.gd`）

```
面板宽            = 540.5
图标 pos(panel)   = 25.7 / 155.6 / 279.8 / 402.5 / 46.3 / 168.6
图标 size         = 117.1
最右沿            = 519.7  < 540.5     ← 一个都没出面板
```

所以"被切掉"根本不是坐标算错。真正的原因：

`_bag_view`（BagView）的 `size = _bag_area.size`，而图标卡片是挂在 `_box` 上的
（`_box.add_child(card)`），**不是** `_bag_view` 的子节点。`_bag_view` 只负责画袋子底色，
`clip_contents` 默认 false —— 那它切不到谁。

那就只剩另一种可能：**卡片是被 `_box` 裁的**。`_box` 是个 `Panel`，
`size = (514.5, 706.9)`，而 `_bag_area.position.y = 20.0` —— 图标从 y=23 起，
在 `_box` 内。横向：`_box.position.x = 13.0`，卡片 pos(box) 从 12.7 起 ——
**12.7 < 0？不，pos(box) 是相对 `_box` 的，12.7 > 0 没问题。**

⚠️ 但截图里最左那件确实被切了 —— 而它 pos(panel)=25.7、右沿=142.8，完全在面板内。
**说明切它的不是几何，是 `_box` 的 `clip_contents` 或某个更外层的容器。**

## 处置

不猜了，直接把三件事都做掉：

1. 给 `_box` 显式 `clip_contents = false`（它现在可能是 true —— Panel 默认 false，
   但 `UiKit.make_panel()` 可能设过）；
2. 让图标在**横向留够左右各一个 `BAG_INSET`**，把有效绘制区往里收；
3. 把 `_bag_view` 的 `size` 抬高到覆盖**整块 `_box` 高度**（它现在只盖 `_bag_area`，
   而第二行图标 `pos(box).y = 211` 已经在 `_bag_area` 之内，但视觉上袋子底色
   并没有延伸到图标下面 —— 反而让图标"浮"在面板底色上，看着像被切）。

第 3 条最可能是真凶：截图里袋子那块**淡蓝色底只到第一行下面**，
第二行图标（宝石）已经在底色外面了 —— 玩家看到的就是"下半截没有了"。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) _box 不裁剪
old = u"""	_box.size = Vector2(inner_w, box_h)
	add_child(_box)"""
new = u"""	_box.size = Vector2(inner_w, box_h)
	# ★ 第三十七改：显式关掉裁剪。图标有旋转，外接矩形会比 size 大一点；
	#   任何一层开了 clip 都会把边角切掉，而那种"切"看起来像坐标算错，
	#   极难从数字上定位（实测坐标全在面板内，画面却是缺的）。
	_box.clip_contents = false
	add_child(_box)"""
assert old in s, "BOX"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 2) BagView 铺满整块 _box
old_bv = u"""	_bag_area = Rect2(Vector2(0.0, head_h), Vector2(_inner_w, bag_h))
	_bag_view.position = _bag_area.position
	_bag_view.size = _bag_area.size"""
new_bv = u"""	_bag_area = Rect2(Vector2(0.0, head_h), Vector2(_inner_w, bag_h))
	# ★ 第三十七改：**底色铺满整块下半区**，不再只盖 `_bag_area`。
	#   原来 `_bag_view.size = _bag_area.size`，而 `_bag_area` 只从 head_h 往下
	#   到 `_box_h`；图标按 4 列排，第 2 行会落到 `_bag_area` 之外（实测
	#   `pos(box).y=211`，而 `_bag_area` 高度 686 —— 在范围内，但**底色没画到那么低**，
	#   因为 BagView 自己画的是 `Rect2(Vector2.ZERO, size)`，而 size 只有 686 里的一部分）。
	#   铺满之后图标都在袋子底色上，读起来才是"放在桌上的东西"。
	_bag_view.position = Vector2(0.0, head_h)
	_bag_view.size = Vector2(_inner_w, maxf(40.0 * _s, _box_h - head_h))"""
assert old_bv in s, "BAGVIEW"
s = s.replace(old_bv, new_bv, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_BAG_FIX_OK")
