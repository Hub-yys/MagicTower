# -*- coding: utf-8 -*-
"""第八十改：书页上有道具时，页**照样能移动 / 收走**。

## 用户

截图圈出「这张书页上还摆着东西，先挪走」，并用红字标：
**「书页有东西，一样可以移动」**

## 现在的行为（C++ 三处硬拒）

```cpp
// move_book_page / rotate_book_page
if (any_item_on_page(p, m_book, m_book_used))
    return page_fail("这张书页上还摆着东西，先挪走");

// remove_book_page
if (any_item_on_page(m_pages[index], m_book, m_book_used))
    return page_fail("这张书页上还摆着东西，先挪走");
```

原注释的理由是：

> 挪动会改变覆盖范围，脚下已摆好的道具可能「悬空」。
> 与其让那些道具悄悄变非法，不如拒绝 —— 玩家看得见的因果才讲得通。

这个顾虑是对的：**页挪走了，道具悬空**是非法状态。
但"拒绝"不是唯一解 —— 正确解是**把道具一起带走**。

## 改法

| 操作 | 新行为 |
|---|---|
| **移动页** | 算出位移 `(dx, dy)`，页和它上面的道具**一起平移** |
| **旋转页** | 先绕自身锚点转，再把落在页外的道具**退回背包**（旋转会改形状，无法简单平移） |
| **收走页** | 页上的道具**退回背包**（`bag_add`，带品级） |

⚠️ 关键约束：
1. 平移后页和道具都不能越界（`book_fits`）。整块超出就拒绝，并给出**具体**理由。
2. 旋转/收走退回道具时，背包可能满 —— 满了就**拒绝整个操作**并说明，
   不能"页收走了、道具丢了"。
3. 平移是原子的：先算目标位置，全部合法才落账。

## 实现要点

新增 `shift_items_on_page(page, dx, dy)`：把被该页覆盖的道具整体平移。
新增 `return_items_on_page(page)`：把它们退回背包（返回成功与否）。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) 两个辅助函数
anchor = u"""Dictionary MagicGame::place_book_page(int shape, int rot, int x, int y) {"""
helpers = u"""// ★ 第八十改：书页移动/旋转/收走时，页上的道具要跟着走（或退回背包）。
//
//   原来这三处都是「页上有东西就拒绝」，理由是"道具会悬空"。
//   顾虑对，但拒绝不是唯一解 —— 玩家要的是「书页有东西，一样可以移动」。
//
//   辅助函数放在这里（`place_book_page` 之前），因为它们只依赖 m_book/m_bag。

// 把「被该页覆盖」的道具整体平移 (dx, dy)。
// 只平移，不判越界 —— 越界由调用方在**落账前**统一检查。
static void shift_items_on_page(const mt::BookPage &page, mt::BookPlacement *items, int n,
		int dx, int dy) {
	for (int i = 0; i < n; ++i) {
		mt::BookPlacement &pl = items[i];
		const mt::BookItemDef &dd = mt::book_def(pl.id);
		bool on = false;
		for (int gy = pl.y; gy < pl.y + dd.h && !on; ++gy) {
			for (int gx = pl.x; gx < pl.x + dd.w && !on; ++gx) {
				if (mt::page_covers_cell(page, gx, gy)) {
					on = true;
				}
			}
		}
		if (on) {
			pl.x += dx;
			pl.y += dy;
		}
	}
}

// 收集「被该页覆盖」的道具下标。
static void items_on_page(const mt::BookPage &page, const mt::BookPlacement *items, int n,
		Array &out) {
	for (int i = 0; i < n; ++i) {
		const mt::BookPlacement &pl = items[i];
		const mt::BookItemDef &dd = mt::book_def(pl.id);
		for (int gy = pl.y; gy < pl.y + dd.h; ++gy) {
			for (int gx = pl.x; gx < pl.x + dd.w; ++gx) {
				if (mt::page_covers_cell(page, gx, gy)) {
					out.push_back(i);
					gy = pl.y + dd.h;   // 跳出外层
					break;
				}
			}
		}
	}
}


Dictionary MagicGame::place_book_page(int shape, int rot, int x, int y) {"""
assert anchor in s, "ANCHOR"
s = s.replace(anchor, helpers, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("STEP1_HELPERS_OK")
