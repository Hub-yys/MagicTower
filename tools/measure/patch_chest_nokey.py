# -*- coding: utf-8 -*-
"""第一百七十四改：**宝箱不再开出钥匙**。

## 用户

> 「我拾取房间里的箱子时，提示是黄钥匙？为什么会有这么严重低级的错误？
>   我还说过几次了」

## 真因（不是贴图问题）

`roll_chest_reward()` 里，F1~F3 的开箱表：

```cpp
if (floor_no <= 3) {
    if (roll < 45)      out_tile = TILE_POTION_RED;
    else if (roll < 75) out_tile = TILE_KEY_YELLOW;   // ← 30% 给黄钥匙
    else                out_tile = TILE_GOLD;
}
```

**宝箱有 30% 概率开出黄钥匙。** 所以玩家开房间里的箱子，弹出
「打开宝箱：获得 黄钥匙」—— 他看到画面上的箱子变成"黄钥匙"，
自然以为"这个箱子就是黄钥匙"。

贴图早就修对了，错的是**奖励表**。

## 为什么这是设计错误

宝箱的定位是"绕路去开的额外收获"，它给的东西应该**强化"这是宝箱"的认知**：

- 给钥匙 → 玩家分不清"宝箱"和"地上的钥匙"
- 给宝石/药水/金币 → 都是"补给"，符合宝箱的语义

而且钥匙已经是**地图上独立可拾取的**（`y` 字符），
再从宝箱里开出来属于**重复投放**，让钥匙数量失控。

## 改法：宝箱只给"补给类"，钥匙全部留给地图

| 层 | 原来 | 现在 |
|---|---|---|
| F1~F3 | 红药 45% / **黄钥匙 30%** / 金币 25% | 红药 55% / 金币 45% |
| F4~F6 | 蓝药 35% / **黄钥匙 25%** / 蓝钥匙 20% / 盾 20% | 蓝药 45% / 盾 30% / 金币 25% |
| F7~F9 | 蓝钥匙 30% / **红钥匙 25%** / 红宝石 25% / 蓝药 20% | 红宝石 40% / 蓝药 30% / 金币 30% |
| F10 | （保持） | 红宝石 / 蓝宝石 / 金币 |

**规则：宝箱永不产出钥匙。** 钥匙只在地图上（`y`/`b`/`r`）。
"""
import io
import re

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

# 定位整个 roll_chest_reward 的分档体，整体替换
start = s.index("void MagicGame::roll_chest_reward(int floor_no, int &out_tile, int &out_count) {")
# 找到函数结束（下一个顶格 }）
depth = 0
i = s.index("{", start)
j = i
while j < len(s):
    if s[j] == "{":
        depth += 1
    elif s[j] == "}":
        depth -= 1
        if depth == 0:
            break
    j += 1
body_end = j + 1

new_body = '''void MagicGame::roll_chest_reward(int floor_no, int &out_tile, int &out_count) {
	// 先进性一次 RNG（保证不同层/不同宝箱的序列不同）
	uint32_t x = m_shop_rng;
	x ^= x << 13;
	x ^= x >> 17;
	x ^= x << 5;
	m_shop_rng = x;
	const int roll = static_cast<int>(x % 100u);

	out_count = 1;

	// ★ 第一百七十四改：**宝箱永不产出钥匙**。
	//
	//   原来 F1~F3 有 30% 给黄钥匙、F4~F6 有 25%、F7~F9 有 25% 给红钥匙。
	//   后果：玩家开房间里的箱子，弹出「打开宝箱：获得 黄钥匙」，
	//   看到箱子变成钥匙的图标，自然以为"这个箱子就是黄钥匙"——
	//   用户连续几轮都在问这个问题。
	//
	//   设计上的错误有两层：
	//     1. **认知混乱**：宝箱给钥匙，玩家分不清"宝箱"和"地上的钥匙"；
	//     2. **重复投放**：钥匙已经是地图上独立可拾取的资源（y/b/r），
	//        再从宝箱里开出来会让钥匙数量失控，破坏"钥匙周转"的设计。
	//
	//   现在：宝箱只给**补给类**（药水 / 宝石 / 金币 / 盾）。
	//   钥匙全部留给地图。
	if (floor_no <= 3) {
		// 低层：救急补给
		if (roll < 55) {
			out_tile = mt::TILE_POTION_RED;
		} else {
			out_tile = mt::TILE_GOLD;
			out_count = 2;
		}
	} else if (floor_no <= 6) {
		// 中层：可选增幅
		if (roll < 45) {
			out_tile = mt::TILE_POTION_BLUE;
		} else if (roll < 75) {
			out_tile = mt::TILE_SHIELD;
		} else {
			out_tile = mt::TILE_GOLD;
			out_count = 3;
		}
	} else if (floor_no <= 9) {
		// 高层：属性硬通货
		if (roll < 40) {
			out_tile = mt::TILE_GEM_RED;
		} else if (roll < 70) {
			out_tile = mt::TILE_POTION_BLUE;
		} else {
			out_tile = mt::TILE_GOLD;
			out_count = 4;
		}
	} else {
		// 终层：全是硬通货
		if (roll < 40) {
			out_tile = mt::TILE_GEM_RED;
		} else if (roll < 70) {
			out_tile = mt::TILE_GEM_BLUE;
		} else {
			out_tile = mt::TILE_GOLD;
			out_count = 5;
		}
	}
}'''

s = s[:start] + new_body + s[body_end:]
io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_CHEST_NO_KEY_OK")
