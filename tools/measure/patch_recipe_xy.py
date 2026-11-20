# -*- coding: utf-8 -*-
"""第七十二改：合成配方改成真正的 `X + Y = Z` —— **两条输入**，X 和 Y 可以是同一件。

## 用户

「合成弹出的界面 不是 Z = X + Y 不是这样啊（X Y 也有可能时同一个道具）」

指第二张截图里的浮层：输入只画了**一个**「红药水 ×2」，输出一个。
用户要的是**两个图标并排**（中间 `+`），哪怕两个是同一件东西：

```
[红药水] + [红药水]  =  [绿红药水]
```

## 我当初为什么写成一个

第二十九改的注释写着「输入画成同一瓶 ×2，避免面板宽度被撑爆」。
但用户从一开始说的就是 `Z = X + Y + X` 这种形状（第七十二轮原话：
「类似 Z = X + Y + X 这样」），**图标要一个个摆出来**。

## 改法

C++ 侧把输入拆成**两条**（同 id、各 `count=1`）。配方行本来就支持
多输入（升阶已经是两条：装备 + 材料），`RecipeView` 会在中间画 `+`。

⚠️ 面板宽度：三条图标（2 输入 + 1 输出）各 34px + 两个运算符 16px + 间距，
   约 200px，而 `craft_in_w` 约 500px —— 放得下，不需要缩。
   若将来出现三输入配方（`X + Y + Z = W`），需要把图标尺寸调小，见注释。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

old = u"""		// ★ 第二十九改：合成是**同款两瓶**相加。
		//   输入画成「同一瓶 ×2」（不是画两遍，避免面板宽度被撑爆），
		//   数量由 `count` 表达；输出是高一品级的同一瓶。
		{
			Dictionary rec;
			Array ins;
			ins.push_back(recipe_part(item_id, grade, need));
			rec["inputs"] = ins;
			rec["output"] = recipe_part(item_id, next, 1);
			rec["symbol"] = ready ? String::utf8("=") : String::utf8("…");
			d["recipe"] = rec;
		}"""
new = u"""		// ★ 第七十二改：合成画成**两条输入** `X + Y = Z`。
		//
		//   第二十九改画的是「同一瓶 ×2」（一条输入、用 count 表达），
		//   理由是"避免面板宽度被撑爆"。但用户从一开始要的就是
		//   「Z = X + Y + X 这样，X Y Z 代表道具的图标」——
		//   **图标要一个个摆出来**，哪怕两个输入是同一件东西。
		//
		//   两条输入的 id 相同、各 count=1；`RecipeView` 会在中间画 `+`。
		//   面板宽度：3 个图标(34px) + 2 个运算符(16px) + 间距 ≈ 200px，
		//   而 craft_in_w ≈ 500px —— 放得下。
		{
			Dictionary rec;
			Array ins;
			// 需要几瓶就摆几个图标（合成恒为 2；升阶那条在别的分支）。
			for (int k = 0; k < need; ++k) {
				ins.push_back(recipe_part(item_id, grade, 1));
			}
			rec["inputs"] = ins;
			rec["output"] = recipe_part(item_id, next, 1);
			rec["symbol"] = ready ? String::utf8("=") : String::utf8("…");
			d["recipe"] = rec;
		}"""
assert old in s, "MERGE_RECIPE"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_RECIPE_XY_OK")
