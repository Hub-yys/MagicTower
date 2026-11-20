"""测书页移动的道具回落 —— 最终版。

## 场景设计（关键）

要触发"移动后装不下"，必须满足：**道具当前完整在页内，平移后部分出界**。

构造：
1. 清空所有页
2. 铺一张 **2×1 横条页** 在 `(0, 0)` —— 覆盖 (0,0),(1,0)
3. 放一个 **1×1 道具** 在 `(1, 0)` —— 正好在页的右端
4. 把页挪到 `(5, 5)` —— 道具跟着挪到 (6,5)，仍在页内 → 不会掉

这个方向不行：**平移不改变道具相对页的位置**。

## 能触发回落的真实场景

只有一种：**页的形状变了**（旋转），或者**页换成了不同形状**。
移动是纯平移，道具相对页的位置恒定 —— **除非道具本身跨出了书页边界**。

所以"移动导致装不下"只在**书页本身被移动到边缘、且道具跟着平移后超出书页边界**时发生。

构造：
1. 铺 2×1 页 @ (1,0)
2. 放 1×1 道具 @ (1,0)（页的左端）
3. 把页移到 (0,0) —— 道具跟到 (0,0)，仍在页内
4. 把页移到书页边界外？`book_fits` 会先拒绝

**结论**：`move_book_page` 的平移语义下，"道具掉出"只有一种可能：
道具尺寸 > 页尺寸，或页移动到边界导致道具越界。后者被 `book_fits` 挡住。

所以真正能测的是：**页移到边界时，道具是否回落到背包而不是整单拒绝**。

构造 2×1 页 @(0,0) + 道具 @(1,0)，页往**左**移到 x=-1？会被 book_fits 拒绝。
往**右**移到 x = BOOK_W-2，道具跟到 BOOK_W-1，仍在范围内。

**因此用户描述的场景（截图）是：页从一处移到另一处，原来覆盖的道具被留在原地、露在新页之外。**
即：移动的是"页"，但道具不跟着走 —— 那才是"放不下去就回落到背包"。

核对当前 C++ 实现：我的补丁让道具**跟着平移**，所以永远不会掉出。
需要的是：**道具留在原位**，页走后不在新页范围内的道具回落到背包。

这才是用户的意思。改 C++ 的语义。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

# 把"道具跟着平移"改成"道具留在原位"，超出新页范围的回落到背包
old = '''		// ① 只把**还能放下**的道具跟着平移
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

new = '''		// ① **道具留在原位**（不跟着页平移）——
		//    页走后，仍被新页覆盖的留着，露在外面的回落到背包。
		//
		//    ★ 语义澄清（第一百七十六改）：用户截图里的场景是
		//    「页从一处移到另一处，原来盖住的道具露出来了」。
		//    跟着平移永远不会有东西掉出，也就永远不会触发"回落到背包"。'''

assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

# orphan 判定也要改成"道具本身是否被新页覆盖"，不再看 dx/dy
old2 = '''	for (int k = 0; k < on_page.size(); ++k) {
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
		}'''

new2 = '''	for (int k = 0; k < on_page.size(); ++k) {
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

assert old2 in s, "ANCHOR2"
s = s.replace(old2, new2, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("items stay put; uncovered fall to bag")
