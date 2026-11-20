# -*- coding: utf-8 -*-
"""第三十一改 · 需求 1：走不过去时箭头变红（**它其实一直是绿的**）。

## 用户原话
「走不过去的时候，箭头变成红色」

## 为什么现在不红

`marker_color()` 确实会返回 `DANGER`：

```gdscript
func marker_color() -> Color:
    return MtPalette.DANGER if _failed else MtPalette.MARK_OK
```

`_draw()` 也把它算进 `col`，失败时 `col` 确实是红的。**但 `col` 根本没被用上**：

`GRAD_ON` 从第十二版起是 `true`，而渐变分支只画 `_grad_rings()` 生成的颜色 ——
那张表 `GRAD_RIDGE_LIT` / `GRAD_RIDGE_DARK` 是**硬编码的绿色**，`_grad_color()`
里一个 `col` 参数都没有。平涂路径（`if not GRAD_ON: draw_colored_polygon(sp, col)`）
才用 `col`，而那条路径永远走不到。

于是：「能不能走」从来只体现在**标记会自己淡出、且不再常驻**，颜色一直是绿的。
探针 `A` 组的断言也只查了 `marker_color()` 这个**函数返回值**，没查**屏幕上真实的像素** ——
一条读函数、一条看画面，中间断了一整层。

## 改法

`_grad_color()` 加一个 `failed` 参数：失败态**不走绿表**，改走一张红表。
红表按同样的「脊线垂距 → 亮度」结构造，只是色相换成红：

    脊线(k=0)  (255,138,132)  亮    —— 参考绿表的 (197,252,133)
    边缘(k=1)  (196, 44, 48)  暗    —— 参考绿表的 ( 33,208, 22)

另外三处也吃失败态（否则会剩下一圈绿/一圈暖黄）：

1. **暗边** `edge`：`_draw()` 里失败态已经算成 `col.darkened(0.10)` —— 但它算完没传下去，
   `_draw_piece` 里的 `draw_polyline(loop, edge, ...)` 用的是传进来的 `edge`，
   而 `_draw()` 传的确实是 `edge`，这条链是通的。真正的问题是 `EDGE_COLOR`
   在 `_draw()` 里对失败态换成了 `col.darkened(0.10)`，但 `_draw_piece`
   又用 `edge` 覆盖描边 —— 检查后确认这条**没问题**，保留。
2. **流动亮带** `FLOW_COLOR` 是暖黄绿 —— 失败态不该有"还在成功寻路"的扫光，
   `_draw_flow()` 在失败态已经 `return`（`if not _failed`），OK。
3. **本体渐变**：就是要改的这一处。

⚠️ 不要只改 `_draw()` 里的 `col = DANGER` 就以为完事 —— 它不参与渐变。
"""
import io

P = "scripts/ui/click_marker.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 红表
old_tbl = u"""## 兼容旧名（探针与注释引用过）
const GRAD_DEPTH_TABLE := GRAD_RIDGE_LIT"""
new_tbl = u"""## 失败态（走不过去）专用的红色渐变表。
##
## ★ 第三十一改（用户：「走不过去的时候，箭头变成红色」）。
##   在那之前**整个渐变分支都不看 `col`** —— `marker_color()` 返回 `DANGER`
##   也没用，`_grad_color()` 只会从这两张硬编码的绿表里取色，
##   所以失败标记一直是绿的，只是会自己淡出而已。
##
##   结构与绿表**一一对应**（同样的「脊线垂距 → 亮度」走向），只换色相：
##     k=0（脊线，最亮） 绿 (197,252,133) → 红 (255,150,144)
##     k=1（外缘，最暗） 绿 ( 33,208, 22) → 红 (198, 46, 50)
##   B 通道比绿表高（红需要一点蓝才不发橙），但整体仍读作"红"不是"粉"。
const GRAD_RIDGE_FAIL := [
	Color(1.0000, 0.5882, 0.5647),  # 255,150,144
	Color(0.9765, 0.5451, 0.5216),  # 249,139,133
	Color(0.9255, 0.4784, 0.4549),  # 236,122,116
	Color(0.8510, 0.3765, 0.3608),  # 217, 96, 92
	Color(0.8039, 0.3020, 0.2941),  # 205, 77, 75
	Color(0.7765, 0.1804, 0.1961),  # 198, 46, 50
]
## 失败态的外描边（参考绿表的 EDGE_COLOR 对应物）。压暗但不发黑，
## 保留「红块的边」这个读法。
const EDGE_COLOR_FAIL := Color(0.4706, 0.0706, 0.0863)   # 120,18,22

## 兼容旧名（探针与注释引用过）
const GRAD_DEPTH_TABLE := GRAD_RIDGE_LIT"""
assert old_tbl in s, "TABLES"
s = s.replace(old_tbl, new_tbl, 1)

# ---------------------------------------------------------------- _grad_color 支持失败态
old_gc = u"""func _grad_color(k: float, dk: float = 0.0) -> Color:"""
new_gc = u"""func _grad_color(k: float, dk: float = 0.0) -> Color:
	# ★ 第三十一改：失败态走红表。**判据放在最前面**，后面那些
	#   「分界线 / 落点时刻」的衰减逻辑是给"点亮后褪成纯绿"设计的，
	#   失败态压根没有那个生命周期（它 0.2 秒就淡出了）。
	if _failed:
		var ft: float = pow(clampf(k, 0.0, 1.0), GRAD_GAMMA) * float(GRAD_RIDGE_FAIL.size() - 1)
		var fi0: int = int(floor(ft))
		var fi1: int = mini(fi0 + 1, GRAD_RIDGE_FAIL.size() - 1)
		var ff: float = ft - float(fi0)
		var fc0: Color = GRAD_RIDGE_FAIL[fi0]
		var fc1: Color = GRAD_RIDGE_FAIL[fi1]
		return Color(fc0.r + (fc1.r - fc0.r) * ff, fc0.g + (fc1.g - fc0.g) * ff,
			fc0.b + (fc1.b - fc0.b) * ff, 1.0)"""
assert old_gc in s, "GRADFUNC"
s = s.replace(old_gc, new_gc, 1)

# ---------------------------------------------------------------- _draw() 里失败态的 edge
old_edge = u"""	var edge: Color = col.darkened(0.10) if _failed else EDGE_COLOR  # 失败态保持红味（见 EDGE_COLOR）"""
new_edge = u"""	# ★ 第三十一改：失败态的描边用**专门的红**，不再靠 `col.darkened(0.10)`。
	#   `col` 是 `DANGER`(#ff5d6c)，darkened 后是 (1.0,0.30,0.37) —— G 仍高达 77，
	#   压在红块上读作"亮粉"，不是"红块的暗边"。
	var edge: Color = EDGE_COLOR_FAIL if _failed else EDGE_COLOR"""
assert old_edge in s, "EDGE"
s = s.replace(old_edge, new_edge, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_FAIL_RED_OK")
