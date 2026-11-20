"""书页移动时，放不下的道具自动回落到背包（用户截图）。

## 用户

> 「如果书页移动，放不下去的道具应该自动回落到背包」

## 现状

`move_book_page` 是「**移动后会被挤出书页 → 直接拒绝整个操作**」：

```cpp
if (!mt::book_fits(trial[bi].x, trial[bi].y, dd.w, dd.h)) {
    return page_fail(zh("移动后「") + zh(dd.name) + zh("」会被挤出书页"));
}
```

同文件里 `rotate_book_page`（第八十三改）和 `remove_book_page`（第八十二改）
**已经是"放不下就退回背包"** 的语义。移动还停留在拒绝，三处不一致。

## 改法

照 `rotate_book_page` 的模式：

1. 试算平移后的位置；
2. 仍然完全落在新页范围内的 → 跟着平移；
3. 被挤出范围的 → 收集起来；
4. 背包放得下就退回背包（**放不下则整单拒绝**，因为退不回去就是真丢件）；
5. 落账。

⚠️ 顺序：**先退道具、后改页坐标**。反过来若退失败会丢件。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

old = '''	//   先试算、后落账：直接改 m_book 再检查失败要回滚一堆状态，容易漏。
	const int dx = x - p.x;
	const int dy = y - p.y;
	Array on_page;
	items_on_page(p, m_book, m_book_used, on_page);
	if (!on_page.is_empty()) {
		// ① 把「页 + 其上的道具」一起平移到一个临时数组，逐件检查
		std::vector<mt::BookPlacement> trial(m_book, m_book + m_book_used);
		mt::BookPage moved = p;
		moved.x = x;
		moved.y = y;
		for (int k = 0; k < on_page.size(); ++k) {
			const int bi = static_cast<int>(on_page[k]);
			trial[bi].x += dx;
			trial[bi].y += dy;
			const mt::BookItemDef &dd = mt::book_def(trial[bi].id);
			if (!mt::book_fits(trial[bi].x, trial[bi].y, dd.w, dd.h)) {
				return page_fail(zh("移动后「") + zh(dd.name) + zh("」会被挤出书页"));
			}
		}'''

new = '''	//   先试算、后落账：直接改 m_book 再检查失败要回滚一堆状态，容易漏。
	const int dx = x - p.x;
	const int dy = y - p.y;
	Array on_page;
	items_on_page(p, m_book, m_book_used, on_page);

	// ★ 第一百七十五改：**被挤出书页的道具自动回落到背包**（用户：
	//   「如果书页移动，放不下去的道具应该自动回落到背包」）。
	//
	//   原实现是「有道具会被挤出 → 拒绝整个移动」。
	//   但同文件的 `rotate_book_page`（第八十三改）和 `remove_book_page`
	//   （第八十二改）都已经是"放不下就退回背包"的语义 —— 移动还停在拒绝，
	//   三处行为不一致，玩家会觉得"凭什么转能动、移不能动"。
	//
	//   现在：能跟着平移的跟着走，被挤出去的退回袋子。
	//   ⚠️ 背包放不下 → 整单拒绝（退不回去就是真丢件，不能假装成功）。
	Array orphan_moved;      // 被挤出范围的书页道具下标
	if (!on_page.is_empty()) {
		mt::BookPage moved_page = p;
		moved_page.x = x;
		moved_page.y = y;
		for (int k = 0; k < on_page.size(); ++k) {
			const int bi = static_cast<int>(on_page[k]);
			const mt::BookItemDef &dd = mt::book_def(m_book[bi].id);
			// 平移后**是否还完整落在新页形状内**
			bool fits = true;
			for (int gy = m_book[bi].y + dy; gy < m_book[bi].y + dy + dd.h && fits; ++gy) {
				for (int gx = m_book[bi].x + dx; gx < m_book[bi].x + dx + dd.w && fits; ++gx) {
					if (!mt::book_fits(gx, gy, 1, 1) ||
							!mt::page_covers_cell(moved_page, gx, gy)) {
						fits = false;
					}
				}
			}
			if (!fits) {
				orphan_moved.push_back(bi);
			}
		}
		// 背包能不能装下这些掉出来的东西
		if (!orphan_moved.is_empty()) {
			if (m_bag_used + orphan_moved.size() > mt::BAG_CAP) {
				return page_fail(zh("移动会让 ") + num(orphan_moved.size())
					+ zh(" 件东西掉下来，但背包放不下"));
			}
		}
	}

	if (!on_page.is_empty()) {
		// ① 只把**还能放下**的道具跟着平移
		for (int k = 0; k < on_page.size(); ++k) {
			const int bi = static_cast<int>(on_page[k]);
			bool is_orphan = false;
			for (int q = 0; q < orphan_moved.size(); ++q) {
				if (static_cast<int>(orphan_moved[q]) == bi) {
					is_orphan = true;
					break;
				}
			}
			if (is_orphan) {
				continue;
			}
			m_book[bi].x += dx;
			m_book[bi].y += dy;
		}
		// ② **先**把掉出来的道具退回背包（降序，避免下标移位）
		if (!orphan_moved.is_empty()) {
			Array sorted = orphan_moved.duplicate();
			sorted.sort();
			for (int k = sorted.size() - 1; k >= 0; --k) {
				const int bi = static_cast<int>(sorted[k]);
				const int item_id = mt::book_to_item_id(m_book[bi].id);
				if (item_id != mt::ITEM_NONE) {
					const bool added = bag_add(item_id, 1, nullptr, m_book[bi].grade);
					if (!added) {
						// 理论上前面的容量检查已挡住；这里再守一次，避免丢件
						return page_fail(zh("背包已满，无法放下移出来的道具"));
					}
				}
				book_remove_at(bi);
			}
		}
	}

	if (false) {'''

assert old in s, "ANCHOR1"
s = s.replace(old, new, 1)

# 把原 ③ 落账段里的"页+道具一起平移"改成只处理已平移的（不重复平移）
old2 = '''		// ③ 落账：页 + 道具一起平移
		for (int k = 0; k < on_page.size(); ++k) {
			const int bi = static_cast<int>(on_page[k]);
			m_book[bi].x += dx;
			m_book[bi].y += dy;
		}
	}

	m_pages[index].x = x;
	m_pages[index].y = y;'''

new2 = '''	}

	m_pages[index].x = x;
	m_pages[index].y = y;'''

assert old2 in s, "ANCHOR2"
s = s.replace(old2, new2, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("move_book_page: orphan items fall back to bag")
