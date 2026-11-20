# -*- coding: utf-8 -*-
"""第一百一十六改：**材料的袋子内拖拽**被一句 `return` 拦死了。

## 用户

「这个为什么不能拖拽？」（红框圈着袋子里的淬潮石）

## 根因

`_finish_drag()` 的 `kind == "stash"` 分支里：

```gdscript
if bool(d.get("is_material", false)):
    ...
    if tgt_book >= 0 or tgt_bag >= 0:
        _do_upgrade(...)
        return
    # 没落在可升阶的东西上
    if over == "page" or over == "bag":
        toast("升阶材料要拖到武器或防具上")
    return            # ← 无条件 return
```

材料是"只能用来升阶"的东西，所以这里**任何情况下都 return**，
后面的「袋子内重排」分支永远走不到 —— 材料成了袋子里唯一拖不动的道具。

## 这是"功能分流"的经典错误

升阶手势和重排手势是**互斥**的（材料 vs 普通道具），
但**重排是通用的**：任何道具都应该能在袋子里换位置，包括材料。

我把"材料只做升阶"和"材料不能做任何别的事"混为一谈了。

## 改法

材料落在可升阶目标上 → 升阶（原样）；
材料落在**袋子空处或别的卡片**上 → **往下走重排**，不再 `return`。

只在**书页上**且不是可升阶目标时才提示（那是真"放不了"）。

## 提示文案也要改

原来的「升阶材料要拖到武器或防具上」在**袋子里拖动**时出现，
用户会误以为"这个道具不能拖"。改成只在书页上提示，
且文案说明"它能升阶"而不是"它不能拖"。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""			if tgt_book >= 0 or tgt_bag >= 0:
				_do_upgrade(mat_bag, tgt_book, tgt_bag)
				return
			# 没落在可升阶的东西上：给一句解释，别让人以为“拖了没反应”。
			if over == "page" or over == "bag":
				toast("升阶材料要拖到武器或防具上", MtPalette.DIM)
			return"""

new = u"""			if tgt_book >= 0 or tgt_bag >= 0:
				_do_upgrade(mat_bag, tgt_book, tgt_bag)
				return
			# ★ 第一百一十六改：**不再无条件 return**。
			#
			#   原来这里 `return` 掉了，于是材料成为袋子里**唯一拖不动**的道具 ——
			#   用户圈着淬潮石问「这个为什么不能拖拽？」就是这个。
			#
			#   错误的根源：把「材料只做升阶」和「材料不能做任何别的事」混为一谈。
			#   升阶手势与重排手势确实互斥，但**重排是通用的** ——
			#   任何道具（包括材料）都应该能在袋子里换位置。
			#
			#   现在：落在可升阶目标上 → 升阶；否则**往下走重排**。
			#   只在**书页上**（真放不了）才提示，且文案说明"它能升阶"。
			if over == "page":
				toast("升阶材料要拖到武器或防具上（在袋子里可以自由摆放）",
					MtPalette.DIM)
				return
			# over == "bag" → 落到下面的重排分支"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_MATERIAL_DRAG_OK")
