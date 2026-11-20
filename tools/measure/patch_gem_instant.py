# -*- coding: utf-8 -*-
"""第一百七十一改：**宝石改成立刻生效**，不再堆在袋子里。

## 用户

> 「这么多重复道具不能升级?」

截图里袋子里堆了 **5 颗蓝宝石 + 4 颗红宝石**，全是同一个图标，
不能叠加、不能升级、不能合成。

## 根因（`magic_game.cpp` 的注释写得很清楚）

```cpp
// 只处理钥匙与金币——它们是计数器资源，进背包只会多出一堆格子而没有决策价值。
// 药水 / 宝石 / 武器盾牌走背包（见 step_onto 的 bag_moved 分支）。
```

**宝石被故意放进背包。** 但这个理由对宝石同样成立：

- 宝石是**计数器资源**（+10 atk / +5 def），没有"留着以后用"的决策；
- 进背包只会刷屏（用户截图里 9 格全是同一张图）；
- 魔塔原版里宝石**踩上去就加属性**，不进背包。

药水有决策价值（什么时候喝），武器有升阶价值 —— 宝石两者都没有。

## 改法

在 `apply_pickup()` 里加宝石分支：

```cpp
case mt::TILE_GEM_RED:
    m_gem_atk_gain += mt::GEM_RED_ATK;
    m_atk += mt::GEM_RED_ATK;
    out_amount = mt::GEM_RED_ATK;
    push_log(zh("红宝石：攻击 +") + num(mt::GEM_RED_ATK) + ...);
    return zh("gem_red");
```

然后在 `step_onto()` 的"即时资源"分支里让宝石走 `apply_pickup`，
不再走 `bag_moved`。

## 兼容性

- `verify_bag.gd` 等探针如果假定"宝石进背包"，会红 —— 需要一起改。
- `m_gem_atk_gain` / `m_gem_def_gain` 是既有的统计字段（宝箱奖励也在用），
  这里同步累加，保证合计不变。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

# ---- ① apply_pickup 里加宝石分支 ----
old = u"""		case mt::TILE_GOLD: {
			const int gain = mt::gold_for_floor(m_floor);
			m_gold += gain;
			out_amount = gain;
			push_log(zh("捡到了 ") + num(gain) + zh(" 金币"));
			return zh("gold");
		}
		default:
			out_amount = 0;
			return String();
	}
}"""

new = u"""		case mt::TILE_GOLD: {
			const int gain = mt::gold_for_floor(m_floor);
			m_gold += gain;
			out_amount = gain;
			push_log(zh("捡到了 ") + num(gain) + zh(" 金币"));
			return zh("gold");
		}
		// ★ 第一百七十一改：**宝石立刻生效**，不再进背包。
		//
		//   原来的注释说"药水/宝石/武器盾牌走背包"，但那个理由对宝石不成立：
		//     · 宝石是**计数器资源**（+10 atk / +5 def），没有"以后用"的决策；
		//     · 进背包只会刷屏（用户截图里 9 格全是同一张图，问"不能升级？"）；
		//     · 魔塔原版里宝石就是踩上去立刻加属性。
		//   药水有决策价值（什么时候喝）、武器有升阶价值 —— 这两类保留在背包。
		case mt::TILE_GEM_RED: {
			m_gem_atk_gain += mt::GEM_RED_ATK;
			m_atk += mt::GEM_RED_ATK;
			out_amount = mt::GEM_RED_ATK;
			push_log(zh("红宝石：攻击 +") + num(mt::GEM_RED_ATK) +
					zh("（当前 ") + num(m_atk) + zh("）"));
			return zh("gem_red");
		}
		case mt::TILE_GEM_BLUE: {
			m_gem_def_gain += mt::GEM_BLUE_DEF;
			m_def += mt::GEM_BLUE_DEF;
			out_amount = mt::GEM_BLUE_DEF;
			push_log(zh("蓝宝石：防御 +") + num(mt::GEM_BLUE_DEF) +
					zh("（当前 ") + num(m_def) + zh("）"));
			return zh("gem_blue");
		}
		default:
			out_amount = 0;
			return String();
	}
}"""
assert old in s, "ANCHOR_PICKUP"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_GEM_INSTANT_OK")
