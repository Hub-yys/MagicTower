# -*- coding: utf-8 -*-
"""第七十七改：C++ 允许「同一格 count>=2」合成。

## 实测

```
B 袋里 1 格 count=2  →  toast='不能拿自己和自己合成'  没反应
```

界面侧已经能找到伙伴（同 `bag_index`），但 C++ 的这道闸拦住了：

```cpp
if (bag_index_c == bag_index_a) {
    d["reason"] = "不能拿自己和自己合成";
    return d;
}
```

## 这条闸原本是对的

注释写得很清楚：

> 自己拖到自己身上：同一格时下面「同 id 同品级」会通过，
> 然后扣一件、升一级 —— 净效果是「白 ×1 → 绿 ×1」，凭空涨级。

`count == 1` 时确实如此：扣一件变 0，又升一级，等于白送。

## 但 `count >= 2` 是合法的

一格 2 瓶同款同品级 —— 这正是玩家最常见的状态（捡到第二瓶时自动堆叠）。
合成后应该是 `count 2 → 1`、`grade 白 → 绿`，完全正确。

## 改法

闸门加条件：**只有 `count <= 1` 时才拦**。

```cpp
if (bag_index_c == bag_index_a && m_bag[bag_index_a].count <= 1) { ...拦... }
```

并且落账时同格的情况要**扣自己那一格**（不是扣另一格）。
看下面的落账代码：`on_book == false` 时会 `m_bag[bag_index_c].count -= 1`，
同格时等价于扣自己，正好正确 —— 只要不把它当"自己和自己"拦掉即可。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

old = u"""		// ★ 自己拖到自己身上：同一格时下面「同 id 同品级」会通过，
		//   然后扣一件、升一级 —— 净效果是「白 ×1 → 绿 ×1」，凭空涨级。
		//   必须先拦住。
		if (bag_index_c == bag_index_a) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("不能拿自己和自己合成");
			return d;
		}"""
new = u"""		// ★ 自己拖到自己身上：同一格时下面「同 id 同品级」会通过，
		//   然后扣一件、升一级 —— 净效果是「白 ×1 → 绿 ×1」，凭空涨级。
		//   必须先拦住。
		//
		// ★ 第七十七改：**但 count >= 2 时同格合成是合法的**。
		//   一格 2 瓶同款同品级正是玩家最常见的状态（捡到第二瓶自动堆叠），
		//   合成后 2 → 1、白 → 绿，完全正确。原来一刀切拦住，
		//   用户点「合成」只会看到「不能拿自己和自己合成」（实测 B 场景）。
		//
		//   落账那边 `m_bag[bag_index_c].count -= 1` 在同格时等价于扣自己，
		//   不需要额外分支。
		if (bag_index_c == bag_index_a && m_bag[bag_index_a].count <= 1) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("不能拿自己和自己合成");
			return d;
		}"""
assert old in s, "GUARD"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_CPP_SELFMERGE_OK")
