"""修丢件：`book_to_item_id` 返回 ITEM_NONE 时不能删。

## 实测

```
移动页到 (3,0) → ok=true
移动后：页上 0 件，背包 0     ← 道具消失了
道具掉出: true   回到背包: false
```

## 根因

```cpp
const int item_id = mt::book_to_item_id(m_book[bi].id);
if (item_id != mt::ITEM_NONE) {
    bag_add(...);
}
book_remove_at(bi);          // ← 不管有没有加进背包，都删了
```

`ITEM_NONE` 的分支里 `bag_add` 被跳过，但 `book_remove_at` 照删 —— **道具凭空消失**。

## 修法

`ITEM_NONE` 时**不删**，留在书页上（宁可位置不对，也不能丢件）。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

old = '''				const int item_id = mt::book_to_item_id(m_book[bi].id);
				if (item_id != mt::ITEM_NONE) {
					const bool added = bag_add(item_id, 1, nullptr, m_book[bi].grade);
					if (!added) {
						// 理论上前面的容量检查已挡住；这里再守一次，避免丢件
						return page_fail(zh("背包已满，无法放下移出来的道具"));
					}
				}
				book_remove_at(bi);'''

new = '''				const int item_id = mt::book_to_item_id(m_book[bi].id);
				if (item_id == mt::ITEM_NONE) {
					// ★ 没有对应的背包 id —— **绝不能删**。
					//   实测这里跳过 bag_add 却照删，道具会凭空消失（丢件）。
					//   宁可让它留在书页上（位置可能不对），也不能吞掉玩家的东西。
					continue;
				}
				if (!bag_add(item_id, 1, nullptr, m_book[bi].grade)) {
					// 理论上前面的容量检查已挡住；这里再守一次，避免丢件
					return page_fail(zh("背包已满，无法放下移出来的道具"));
				}
				book_remove_at(bi);'''

assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("no more item loss")
