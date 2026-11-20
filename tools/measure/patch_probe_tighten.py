# -*- coding: utf-8 -*-
"""第四十八改：2-k 判据收紧 —— 不能被"交换语义"骗过。

## 负向测试暴露的问题

把旧 bug（`if a < b: b -= 1`，交换语义）写回去，2-k 仍然全绿：

```
旧 bug:  [0, 1, 2] -> [1, 0, 2]     index 0 -> 1     ← 2-k-2/2-k-4 都"通过"了
正确:    [0, 1, 2] -> [1, 2, 0]     index 0 -> 2
```

「顺序变了」这个判据只否掉了「完全不动」（第 2 个 bug 的一种表现），
挡不住「方向错了」—— 而拖到第 3 件上、期望**排到它后面**才是用户的意思。

## 收紧后的判据

拖 `src` 到 `dst` 上之后：
- `src` 必须**紧跟**在 `dst` 之后（往后拖）；
- 且 `src` 与 `dst` 的先后关系必须**反转**（原来 src 在前）。

两条件一起，才能同时排除：
  · 完全不动（旧 bug 的一种）；
  · 只挪一格 / 交换（旧的交换语义）；
  · 挪到错误的方向。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	var order1: Array = book.get("_bag_order")
	_ok(order1 != order0, "2-k-2 拖完之后顺序**真的变了**（不是原地不动）",
		"%s -> %s" % [str(order0), str(order1)])"""
new = u"""	var order1: Array = book.get("_bag_order")
	_ok(order1 != order0, "2-k-2 拖完之后顺序**真的变了**（不是原地不动）",
		"%s -> %s" % [str(order0), str(order1)])
	# ★ 第四十八改：**紧跟**判据。
	#
	#   只断言「顺序变了」时，旧的交换语义也能通过：
	#     旧 bug  [0,1,2] -> [1,0,2]   正确 [0,1,2] -> [1,2,0]
	#   用户拖到第 3 件上，期望的是「排到它后面」，不是「与它交换」。
	#   这条把两者分开：被拖件必须**紧跟**在目标件之后。
	var src_bag_id := int(order0[0])
	var dst_bag_id := int(order0[2])
	var di := order1.find(dst_bag_id)
	var si_after := order1.find(src_bag_id)
	_ok(di >= 0 and si_after == di + 1,
		"2-k-5 被拖件**紧跟**在目标件之后（不是交换、不是只挪一格）",
		"dst@%d src@%d  order=%s" % [di, si_after, str(order1)])"""
assert old in s, "K2"
s = s.replace(old, new, 1)

s = s.replace(u"const MIN_ASSERTIONS := 74", u"const MIN_ASSERTIONS := 75", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_PROBE_TIGHTEN_OK")
