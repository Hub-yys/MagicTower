# -*- coding: utf-8 -*-
"""第八十一改：`move_book_page` 改成**带着道具一起平移**。

## 用户

「书页有东西，一样可以移动」

## 改法

1. 先做页自身的合法性检查（已有）；
2. 算出位移 `(dx, dy)`；
3. **用临时副本试算**：把页和它上面所有道具一起平移，逐件检查
   `book_fits` + 不与其他页/道具重叠；
4. 全部合法才落账，否则给**具体**理由（比如「那件道具会被挤出书页」）。

⚠️ 必须"先试算再落账"：直接改 `m_book` 再检查失败的话，
   要回滚一堆状态（`m_book`、`m_pages`），很容易漏。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

old = u"""	// ★ 挪动会改变覆盖范围，脚下已摆好的道具可能「悬空」。
	//   与其让那些道具悄悄变非法，不如拒绝 —— 玩家看得见的因果才讲得通。
	if (any_item_on_page(p, m_book, m_book_used)) {
		return page_fail(zh("这张书页上还摆着东西，先挪走"));
	}

	m_pages[index].x = x;
	m_pages[index].y = y;

	Dictionary r;
	r["ok"] = true;
	r["type"] = "book_page_moved";"""

new = u"""	// ★ 第八十一改：**带着道具一起平移**（用户：「书页有东西，一样可以移动」）。
	//
	//   原来这里是「页上有东西就拒绝」，理由是道具会悬空。顾虑对，但拒绝
	//   不是唯一解 —— 把道具跟着页一起挪才是玩家期望的行为。
	//
	//   先试算、后落账：直接改 m_book 再检查失败要回滚一堆状态，容易漏。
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
		}
		// ② 页移位后，新覆盖区域里不能压着**别处**已有的道具
		for (int i = 0; i < m_book_used; ++i) {
			bool is_on = false;
			for (int k = 0; k < on_page.size(); ++k) {
				if (static_cast<int>(on_page[k]) == i) {
					is_on = true;
					break;
				}
			}
			if (is_on) {
				continue;
			}
			const mt::BookPlacement &pl = m_book[i];
			const mt::BookItemDef &dd = mt::book_def(pl.id);
			for (int gy = pl.y; gy < pl.y + dd.h; ++gy) {
				for (int gx = pl.x; gx < pl.x + dd.w; ++gx) {
					if (mt::page_covers_cell(moved, gx, gy)) {
						return page_fail(zh("移动后会压住「") + zh(dd.name) + zh("」"));
					}
				}
			}
		}
		// ③ 落账：页 + 道具一起平移
		for (int k = 0; k < on_page.size(); ++k) {
			const int bi = static_cast<int>(on_page[k]);
			m_book[bi].x += dx;
			m_book[bi].y += dy;
		}
	}

	m_pages[index].x = x;
	m_pages[index].y = y;

	Dictionary r;
	r["ok"] = true;
	r["type"] = "book_page_moved";"""
assert old in s, "MOVE"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("STEP2_MOVE_OK")
