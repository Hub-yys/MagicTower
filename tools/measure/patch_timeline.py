# -*- coding: utf-8 -*-
"""第二十四改：两处时序整体**早了两帧**，以及碎片起步太靠内。

## 实测（`tools/measure/arrow_radial.py` + `shot_click_timeline.gd`）

以点击帧为 t=0，参考脉冲 A（a026 起）与我们的 tl 序列同口径径向分布：

```
档位        0-12  12-20 20-28 28-36 36-46 46-56 56-70   合计
REF a026 f0    0     0     0    64   191   153   239    647
OUR tl00   0    0    36   112    90    25     0     0    269
REF a027 f1    0    70   193   142   185     0   325    915
REF a029 f3    3    54   244   367   181     0     0    849
```

两个差：

1. **我们的碎片挤在 12~46，参考在 28~70** —— 起步时不够"开"。
   现在 `ASSEMBLE_SPREAD=0.62`、`ASSEMBLE_SCALE0=0.72`，且被 `POP_DUR` 的
   全身缩放（0.55）又乘了一次 ⇒ 净大小只有 0.40，视觉上是一小撮。
2. **环晚两帧**。`_shock_phase()` 起点是 `POP_DUR`(0.055)，
   而参考在点击帧（f0）环就已经是最大半径 84 了。
   拼装同理：`_assemble_phase()` 也是从 `POP_DUR` 才开始推进。

## 改法

- 环 / 拼装 / 弹入**三个起始点全部归零**（`POP_DUR` 从 0.055 改成 0.0）：
  参考里这三件事是同一个瞬间开始的，没有"先弹一下再拼、拼完再来环"这种先后。
- `ASSEMBLE_SPREAD 0.62 → 1.15`、`ASSEMBLE_SCALE0 0.72 → 0.88`：
  起步要"散得开、不算太小"，这样 f0 的像素才能落到 28~70 那几档。
- `DECAY_DELAY` 保持 0.092（它是相对 `t` 的绝对时刻，与起点无关）。
"""
import io
import re

P = "scripts/ui/click_marker.gd"
s = io.open(P, encoding="utf-8").read()

# --- POP_DUR → 0
old = u"""const POP_DUR := 0.055          ## 弹入缩放时长（参考 4 帧就成型）"""
new = u"""## 弹入缩放时长。
##
## ⚠️ **0.0**：参考里"弹入 / 拼装 / 环展开"是**同一个瞬间**开始的三件事，
##   没有先后。曾经写 0.055，等于让整个动画晚两帧起步 —— 实测点击帧
##   （t=0）我们的环半径还是 0（没出来），而参考同一帧环已经到最大 84。
const POP_DUR := 0.0"""
assert old in s, "POP"
s = s.replace(old, new, 1)

# `_t < POP_DUR` 在 POP_DUR=0 时恒 false，逻辑自然退化成"立即生效"，无需改判断。
# 但 `_assemble_phase()` 与 `_shock_phase()` 里 `_t < start` 的分支要顺手简化说明。

# --- 拼装起点
old_a = u"""	if _t < POP_DUR:
		return 0.0
	return clampf((_t - POP_DUR) / maxf(0.05, ASSEMBLE_PERIOD), 0.0, 1.0)"""
new_a = u"""	if _t < POP_DUR:
		return 0.0
	return clampf((_t - POP_DUR) / maxf(0.05, ASSEMBLE_PERIOD), 0.0, 1.0)


## 拼装窗口：`POP_DUR`(=0) → `ASSEMBLE_PERIOD`(=0.070)，与参考 f0→f2 对齐。"""
assert old_a in s, "ASM"
s = s.replace(old_a, new_a, 1)

# --- 散开与缩放
s = re.sub(r"^const ASSEMBLE_SPREAD := [\d.]+.*$",
           "const ASSEMBLE_SPREAD := 1.15   ## 碎片刚出现时沿径向多站的比例（实测参考 f0 的箭头在 28~70 档）",
           s, count=1, flags=re.M)
s = re.sub(r"^const ASSEMBLE_SCALE0 := [\d.]+.*$",
           "const ASSEMBLE_SCALE0 := 0.88   ## 碎片刚出现时的缩放（0.72 时叠上 pop 只剩 0.40，太小）",
           s, count=1, flags=re.M)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_TIMELINE_OK")
