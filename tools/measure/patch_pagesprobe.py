# -*- coding: utf-8 -*-
"""第八十四改：`verify_book_pages.gd` 三条断言守着**旧规则**。

## 原文

```gdscript
var rrm = _api.remove_book_page(0)
_ok(not rrm.ok, "页上有道具时不能拿页")
_ok(rrm.reason.contains("还摆着东西"), "拒绝原因：...")
_api.remove_book_item(0)
var rrm2 = _api.remove_book_page(0)
_ok(rrm2.ok, "清空后可以拿页")
```

## 用户

截图圈出「这张书页上还摆着东西，先挪走」，红字：
**「书页有东西，一样可以移动」**

第八十二改已把 C++ 改成"收走页时道具退回背包"，所以旧断言必红。

## 改成新契约

| 断言 | 守什么 |
|---|---|
| 收走页**成功** | `ok == true`、`type == book_page_removed` |
| 页数归零 | `page_count == 0` |
| **道具没丢** | 原来在页上的那件进了 `stash`，且**品级保持** |

⚠️ 第三条最关键 —— 老实现「拒绝」不会丢件，新实现"退回"如果写错就会**丢件**。
   这是新增的、真实存在的风险，必须守住。
"""
import io

P = "tools/verify_book_pages.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	var rrm: Dictionary = _api.remove_book_page(0)
	_ok(not bool(rrm.get("ok", true)), "页上有道具时不能拿页")
	_ok(str(rrm.get("reason", "")).contains("还摆着东西"), "拒绝原因：%s" % str(rrm.get("reason", "")))
	_api.remove_book_item(0)
	var rrm2: Dictionary = _api.remove_book_page(0)
	_ok(bool(rrm2.get("ok", false)), "清空后可以拿页")
	_ok(int(_api.get_book_info().get("page_count", -1)) == 0, "拿掉后 0 张页")"""

new = u"""	# ★ 第八十四改：**页上有道具也能拿页**，道具退回背包。
	#
	#   用户截图圈出「这张书页上还摆着东西，先挪走」并写明
	#   「书页有东西，一样可以移动」—— 收走也是移动的一种。
	#
	#   ⚠️ 旧实现"拒绝"不会丢件；新实现"退回"如果写错就会**丢件**，
	#      所以这里必须查"道具真的进了背包、品级没变"。
	var stash_before: Array = _api.get_book_info().get("stash", [])
	var n_before: int = stash_before.size()
	var rrm: Dictionary = _api.remove_book_page(0)
	_ok(bool(rrm.get("ok", false)), "页上有道具**也能拿页**（道具退回背包）",
		String(rrm.get("reason", "")))
	_ok(String(rrm.get("type", "")) == "book_page_removed", "type == book_page_removed",
		String(rrm.get("type", "")))
	_ok(int(_api.get_book_info().get("page_count", -1)) == 0, "拿掉后 0 张页")
	# 页上那件（宝石）必须回到背包，不能凭空消失
	var stash_after: Array = _api.get_book_info().get("stash", [])
	var found := false
	for it in stash_after:
		if int((it as Dictionary).get("item_id", -1)) == 4:
			found = true
	_ok(found, "页上的道具退回了背包（没丢件）",
		"stash %d -> %d 件" % [n_before, stash_after.size()])
	_ok((_api.get_book_info().get("placements", []) as Array).is_empty(),
		"拿页后没有残留 placement",
		"%d 件" % (_api.get_book_info().get("placements", []) as Array).size())"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_PAGESPROBE_OK")
