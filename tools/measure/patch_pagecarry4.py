# -*- coding: utf-8 -*-
"""第八十三改：旋转书页时，**落在新形状外的道具退回背包**（不再拒绝）。

## 用户

「书页有东西，一样可以移动」——移动、收走已分别由第八十一、八十二改解决。
旋转是第三种「移动」，同样不该被页上的道具挡住。

## 原行为

```cpp
if (any_item_on_page(p, m_book, m_book_used))
    return page_fail("这张书页上还摆着东西，先挪走");
```

## 为什么旋转不能像移动那样「跟着平移」

移动只改 `(x, y)`，页和道具整体平移，相对关系不变。
旋转改的是**形状掩码** —— 长条页转 90° 后，原来竖着的 3 格变成横着的 3 格，
道具相对页的位置全部变了，无法用简单平移保持。

## 改法

旋转后逐件检查：**这件道具还有没有被新形状覆盖到任何一格**。

| 情况 | 处理 |
|---|---|
| 仍有格被覆盖 | 留在原处（哪怕只搭住一角） |
| **完全落在新形状外** | **退回背包**（带品级） |
| 背包放不下 | 整体拒绝并说明 |

⚠️ 顺序：先用**旧** `p` 收集页上的道具（`items_on_page`），
   再用**新** `rot_page` 判断去留 —— 两个 page 对象不能混。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

old = u"""	if (any_item_on_page(p, m_book, m_book_used)) {
		return page_fail(zh("这张书页上还摆着东西，先挪走"));
	}

	m_pages[index].rot = next_rot;"""

new = u"""	// ★ 第八十三改：**旋转时落在新形状外的道具退回背包**，不再拒绝。
	//
	//   移动可以"跟着平移"（第八十一改），旋转不行 —— 形状掩码变了，
	//   道具相对页的位置无法用平移保持。所以逐件判断"还有没有格被覆盖"：
	//   仍搭住的留着，完全落在外面的退回背包。
	{
		Array on_page;
		items_on_page(p, m_book, m_book_used, on_page);
		if (!on_page.is_empty()) {
			mt::BookPage rot_page = p;
			rot_page.rot = next_rot;
			// 找出「完全落在新形状外」的那些
			Array orphan;
			for (int k = 0; k < on_page.size(); ++k) {
				const int bi = static_cast<int>(on_page[k]);
				const mt::BookPlacement &pl = m_book[bi];
				const mt::BookItemDef &dd = mt::book_def(pl.id);
				bool covered = false;
				for (int gy = pl.y; gy < pl.y + dd.h && !covered; ++gy) {
					for (int gx = pl.x; gx < pl.x + dd.w && !covered; ++gx) {
						if (mt::page_covers_cell(rot_page, gx, gy)) {
							covered = true;
						}
					}
				}
				if (!covered) {
					orphan.push_back(bi);
				}
			}
			if (!orphan.is_empty()) {
				const int need_slots = orphan.size();
				if (m_bag_used + need_slots > mt::BAG_CAP) {
					return page_fail(zh("转过来会让 ") + num(need_slots)
						+ zh(" 件东西掉下来，但背包放不下"));
				}
				// 降序退，避免下标移位
				Array sorted = orphan.duplicate();
				sorted.sort();
				for (int k = sorted.size() - 1; k >= 0; --k) {
					const int bi = static_cast<int>(sorted[k]);
					const int item_id = mt::book_to_item_id(m_book[bi].id);
					if (item_id == mt::ITEM_NONE) {
						continue;
					}
					bag_add(item_id, 1, nullptr, m_book[bi].grade);
					book_remove_at(bi);
				}
			}
		}
	}

	m_pages[index].rot = next_rot;"""
assert old in s, "ROT"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("STEP4_ROTATE_OK")
