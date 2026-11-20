# -*- coding: utf-8 -*-
"""第八十二改：收走书页时，页上的道具**退回背包**（不再拒绝）。

## 用户

「书页有东西，一样可以移动」——移动已由第八十一改解决（跟着平移）。
**收走**（拖回袋子）也是移动的一种，同样不该被道具挡住。

## 原行为

```cpp
if (any_item_on_page(m_pages[index], m_book, m_book_used))
    return page_fail("这张书页上还摆着东西，先挪走");
```

原注释写：另一种做法是"连带把道具退回背包"，但那样玩家会莫名其妙多出几件东西。

**但现在玩家明确要求这样做。** 而且"多出几件"是可控的：
这些道具本来就属于玩家，只是从书页回到袋子，不是凭空生成。

## 改法

1. 先把页上的道具退进背包（带品级）；背包**放不下**就整体拒绝并说明；
2. 全部退成功后再移除页。

⚠️ 顺序很重要：先退道具、后删页。若先删页再退，退失败就会丢件。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

old = u"""	// 页上还有道具时拒绝。另一种做法是「连带把道具退回背包」，
	// 但那样玩家会莫名其妙多出几件东西，还会让「一套账」变复杂。
	if (any_item_on_page(m_pages[index], m_book, m_book_used)) {
		return page_fail(zh("这张书页上还摆着东西，先挪走"));
	}

	book_page_remove_at(index);"""

new = u"""	// ★ 第八十二改：**页上的道具退回背包**，不再拒绝（用户：「书页有东西，
	//   一样可以移动」—— 收走也是移动）。
	//
	//   原注释担心"玩家会莫名其妙多出几件东西"。但这些道具本来就属于玩家，
	//   从书页回到袋子不是凭空生成 —— 而且玩家的要求很明确。
	//
	//   ⚠️ 顺序：**先退道具、后删页**。反过来若退失败就会丢件。
	{
		Array on_page;
		items_on_page(m_pages[index], m_book, m_book_used, on_page);
		if (!on_page.is_empty()) {
			// 先检查背包能不能全放下（`bag_add` 内部有上限，满了会静默少加）。
			const int need_slots = on_page.size();
			if (m_bag_used + need_slots > mt::BAG_CAP) {
				return page_fail(zh("背包空间不够，先把东西用掉一些"));
			}
			// 从后往前退，避免下标在孩子里失效。
			for (int k = on_page.size() - 1; k >= 0; --k) {
				const int bi = static_cast<int>(on_page[k]);
				const int item_id = mt::book_to_item_id(m_book[bi].id);
				if (item_id == mt::ITEM_NONE) {
					continue;
				}
				bag_add(item_id, 1, nullptr, m_book[bi].grade);
				book_remove_at(bi);
			}
		}
	}

	book_page_remove_at(index);"""
assert old in s, "REMOVE"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("STEP3_REMOVE_OK")
