# -*- coding: utf-8 -*-
"""第五十六改：修 `_run()` 被截断 —— 2-k / 2-j 的调用点丢了。

## 症状

```
[run-dbg] 2-h 返回，下一步 2-k
（然后什么都没有，rc=124 超时）
```

`_case_bag_reorder()` 和 `_case_craft_info()` 两个函数**定义了但从未被调用** ——
第五十五改的提取补丁把 `_run()` 里从 2-h 开始到函数结尾的**整段**都搬进了
新函数，包括原本在 2-h 之后的 `_case_bag_reorder()` / `_case_craft_info()`
调用、以及 `_cleanup()` / `BOOKUI_RESULT` / `quit()`。

## 改法

在 `_run()` 里 2-h 的调用之后，把剩下的三步补回来：

```
await _case_bag_reorder()
await _case_craft_info()
<_cleanup() + 结果输出 + quit()>   ← 这段还在，没被搬走
```

先确认结果输出段还在不在，再决定补到哪。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

# 检查 _cleanup + 结果输出是否还在
has_tail = u"""BOOKUI_RESULT=PASS""" in s
print("结果输出段还在:", has_tail)

# 在 "[run-dbg] 2-h 返回" 之后补回剩余调用
anchor = u"""	print("  [run-dbg] 2-h 返回，下一步 2-k")
"""
assert anchor in s, "ANCHOR"
add = anchor + u"""	await _case_bag_reorder()
	await _case_craft_info()
"""
s = s.replace(anchor, add, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_RUN_TAIL_OK")
