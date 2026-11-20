# -*- coding: utf-8 -*-
"""第二十五改：修一个让「生长模型」在**第一帧完全不生效**的短路判断。

## 蛛丝马迹

`tools/measure/sweep_grow_start.py` 扫 5 个 `GROW_START`（0.58/0.48/0.40/0.34/0.28），
五次输出的像素分布**逐位相同**：

```
GROW_START=0.58  t=0.000 n=1456 内圈占比 1.4%  0 3 18 16 94 150 1175
GROW_START=0.28  t=0.000 n=1456 内圈占比 1.4%  0 3 18 16 94 150 1175   ← 一模一样
```

参数明明是 `_grow_piece()` 的唯一输入，改了却没反应 ⇒ 那个函数根本没被调用。

## 根因

```gdscript
if absf(g - GROW_START) > 0.0005:
    out = _grow_piece(out, g)
```

这句的本意是「不动就不用算」。但 `grow_amount()` 在 `_t < CONVERGE_BEGIN` 时
返回的**恰好就是 `GROW_START`** —— 于是点击后头 0.092 秒（前三帧）里，
`g == GROW_START`，条件为假，`_grow_piece()` 被整个跳过，
箭头按**顶点表的原始大小**（等价于 g=1.00）画出来。

这正好解释了实测里那两条怪现象：
- 点击帧中心 0-28px 已有 21 个绿像素（参考那三档是 0）；
- 点击帧 56-70px 有 1175 个像素（参考 239）—— 那是**满长的箭头**。

注释里已经记着一次同类错误：「判据必须写成进度是否为零，不能写 `g > 1.001`；
写成大于就等于永远不触发」。那次把 `g > 1.001` 改成了 `g != GROW_START`，
方向对了、**基准值挑错了** —— 该跳过的静止点是 `GROW_END`（=1.0），不是 `GROW_START`。

## 改法

直接无条件调用。当前参数下 `g=GROW_END=1.00` 时 `prog=0.688`，
横向加宽与 `GROW_THIN` 仍然非零 ⇒ **任何时刻都不是恒等变换**，
"跳过"这个优化在所有参数组合下都是错的。多边形只有 24 个顶点，省这点没有意义。
"""
import io

P = "scripts/ui/click_marker.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	var g := grow_amount()
	# ⚠️ 判据必须是「进度是否为零」，不能写 `g > 1.001`：
	#   生长是**从 0.56 长上来的**（起点小于 1），写成大于就等于永远不触发
	#   —— 实测 hole 五帧恒 3.6、面积一模一样，看着像"截断模型没生效"。
	#   同样不能写 `absf(g-1.0) > 0.001`：`GROW_END` 若等于 1.0，
	#   最后一帧会把横向加宽也一并跳过，画面在末帧"啪"地缩回去。
	if absf(g - GROW_START) > 0.0005:
		out = _grow_piece(out, g)
	return out"""
new = u"""	var g := grow_amount()
	# ★★ 这行**必须无条件执行**（第二十五改）。
	#
	#   原来写的是 `if absf(g - GROW_START) > 0.0005:`，本意是"不动就不用算"。
	#   但 `grow_amount()` 在 `_t < CONVERGE_BEGIN`（点击后头 0.092 秒）返回的
	#   **恰好就是 `GROW_START`** ⇒ 点击后的前三帧里条件恒为假，
	#   `_grow_piece()` 整个被跳过，箭头按顶点表的**原始满长**画出来。
	#
	#   实测后果（`tools/measure/arrow_radial.py`）：
	#     点击帧 0-28px 已有 21 个绿像素（参考这三档是 0/0/0）
	#     点击帧 56-70px 有 1175 个像素（参考 239）—— 那就是满长的箭头
	#   更直接的证据：扫 5 个 `GROW_START`（0.58→0.28）像素分布**逐位相同**，
	#   说明这个函数在那一刻根本没运行。
	#
	#   也不能改成 `absf(g - GROW_END) > 0.0005`：`g=GROW_END=1.00` 时
	#   `prog=(1.00-0.58)/(1.19-0.58)=0.688`，横向加宽与 `GROW_THIN` 都还非零，
	#   跳过它等于让末帧"啪"地缩回去。**任何参数组合下都不是恒等变换。**
	#   四个多边形共 ~120 个顶点，省这点开销毫无意义。
	out = _grow_piece(out, g)
	return out"""
assert old in s, "ANCHOR_XFORM"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_XFORM_OK")
