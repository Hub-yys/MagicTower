# -*- coding: utf-8 -*-
"""第三十二改：失败态的**脊线亮带**也得红。

## 现象（`docs/marker_ok_fail.png` 右半）

四支箭本体已经变红了，但每支箭中间那条脊线高光仍然是**亮黄绿** ——
画面上像"红块上贴了一条绿线"，比全绿更怪。

## 原因

亮带走的是另一条路径（`CORE_BAND_ALPHA` 段），颜色是：

```gdscript
var bc: Color = core.lerp(DECAY_LIGHT_COLOR, 0.85)   // DECAY_LIGHT_COLOR 是暖黄绿
bc = bc.lerp(DECAY_DARK_COLOR, _decay_k * BAND_DECAY_SCALE)
```

`core` 在失败态确实被换成了 `col.lerp(CORE_COLOR, 0.35)`（红混一点绿），
但 `DECAY_LIGHT_COLOR`（0.698,1.0,0.463 亮黄绿）以 **0.85** 的权重压上，
颜色几乎被它接管 —— 于是无论 `core` 是什么，亮带都是黄绿。

## 改法

失败态**不用** `core` / `DECAY_LIGHT_COLOR` 这条混合链，直接给一个固定的红高光
（`BAND_FAIL_COLOR`）。理由：那条链是为「点亮后褪成纯绿」设计的，
失败态没有那个生命周期，它 0.2 秒就退场了。

同时 `_draw_flow()`（流动扫光）在失败态已经不画（`_draw()` 里有 `if not _failed`），
确认过，不用动。
"""
import io

P = "scripts/ui/click_marker.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 常量
old = u"""## 失败态的外描边（参考绿表的 EDGE_COLOR 对应物）。压暗但不发黑，
## 保留「红块的边」这个读法。
const EDGE_COLOR_FAIL := Color(0.4706, 0.0706, 0.0863)   # 120,18,22"""
new = u"""## 失败态的外描边（参考绿表的 EDGE_COLOR 对应物）。压暗但不发黑，
## 保留「红块的边」这个读法。
const EDGE_COLOR_FAIL := Color(0.4706, 0.0706, 0.0863)   # 120,18,22
## 失败态的**脊线高光**。
##
## ★ 第三十二改：原来亮带走的是 `core.lerp(DECAY_LIGHT_COLOR, 0.85)`，
##   而 `DECAY_LIGHT_COLOR` 是暖黄绿且权重 0.85 —— 无论 `core` 换成什么，
##   亮带都被它接管，于是失败态是「红块上贴一条绿脊」。
##   失败态直接给固定红高光，不走那条为"褪成纯绿"设计的混合链。
const BAND_FAIL_COLOR := Color(1.0, 0.6392, 0.6118)   # 255,163,156 淡红高光"""
assert old in s, "CONST"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 亮带颜色
old_bc = u"""					# 亮带也吃 decay —— 它原来完全不衰减，褪到底时
					# 还留一条亮黄脊，是尾巴 bright 11%（参考 1.3%）的另一半来源。
					var bc: Color = core.lerp(DECAY_LIGHT_COLOR, 0.85)
					bc = bc.lerp(DECAY_DARK_COLOR, _decay_k * BAND_DECAY_SCALE)"""
new_bc = u"""					# 亮带也吃 decay —— 它原来完全不衰减，褪到底时
					# 还留一条亮黄脊，是尾巴 bright 11%（参考 1.3%）的另一半来源。
					#
					# ★ 第三十二改：失败态**不走**这条混合链。
					#   `DECAY_LIGHT_COLOR` 是暖黄绿、权重 0.85，会把 `core` 完全盖掉，
					#   于是失败标记上留一条绿脊（实测截图 `marker_ok_fail.png` 右半）。
					var bc: Color = BAND_FAIL_COLOR
					if not _failed:
						bc = core.lerp(DECAY_LIGHT_COLOR, 0.85)
						bc = bc.lerp(DECAY_DARK_COLOR, _decay_k * BAND_DECAY_SCALE)"""
assert old_bc in s, "BAND"
s = s.replace(old_bc, new_bc, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_FAIL_BAND_OK")
