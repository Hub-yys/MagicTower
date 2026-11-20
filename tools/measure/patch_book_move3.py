"""恢复"道具跟着页平移"，只让**平移后越界**的回落到背包。

## 判断依据

`verify_book_pages.gd` 有一条既有断言：

```
FAIL 道具**跟着页一起平移**（y 0 -> -99，不是留在原地）
```

这是第八十一改的契约，明确要求「道具跟着页一起平移」。

而用户说的是「**放不下去**的道具应该自动回落到背包」——
"放不下去" ≠ "没跟着走"，指的是「平移后**超出书页边界**」的那些。

所以我第一百七十六改把"道具留在原位"是**错的**，破坏了既有契约。
正确语义：

1. 道具跟着页平移（保持既有行为）；
2. 平移后**超出书页范围**的（`book_fits` 不通过）→ 回落到背包；
3. 被其他页遮挡但仍在范围内的 → 留着。

这样两条要求都满足。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

# --- orphan 判定：恢复"跟着平移后是否越界" ---
old = '''	for (int k = 0; k < on_page.size(); ++k) {
			const int bi = static_cast<int>(on_page[k]);
			const mt::BookItemDef &dd = mt::book_def(m_book[bi].id);
			// **道具留在原位**，看它是否还被**新页**完整覆盖
			bool fits = true;
			for (int gy = m_book[bi].y; gy < m_book[bi].y + dd.h && fits; ++gy) {
				for (int gx = m_book[bi].x; gx < m_book[bi].x + dd.w && fits; ++gx) {
					if (!mt::page_covers_cell(moved_page, gx, gy)) {
						fits = false;
					}
				}
			}
			if (!fits) {
				orphan_moved.push_back(bi);
			}
		}'''

new = '''	for (int k = 0; k < on_page.size(); ++k) {
			const int bi = static_cast<int>(on_page[k]);
			const mt::BookItemDef &dd = mt::book_def(m_book[bi].id);
			// ★ 道具**跟着页平移**（第八十一改的契约），
			//   只有平移后**超出书页边界**的才算"放不下去"。
			const int nx = m_book[bi].x + dx;
			const int ny = m_book[bi].y + dy;
			if (!mt::book_fits(nx, ny, dd.w, dd.h)) {
				orphan_moved.push_back(bi);
			}
		}'''

assert old in s, "ANCHOR1"
s = s.replace(old, new, 1)

# --- 恢复平移 ---
old2 = '''		// ① **道具留在原位**（不跟着页平移）——
		//    页走后，仍被新页覆盖的留着，露在外面的回落到背包。
		//
		//    ★ 语义澄清（第一百七十六改）：用户截图里的场景是
		//    「页从一处移到另一处，原来盖住的道具露出来了」。
		//    跟着平移永远不会有东西掉出，也就永远不会触发"回落到背包"。'''

new2 = '''		// ① 道具**跟着页平移**（超出边界的已在上面记为 orphan，这里跳过它们）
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
		}'''

assert old2 in s, "ANCHOR2"
s = s.replace(old2, new2, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("restored rigid move + out-of-bounds fallback")
