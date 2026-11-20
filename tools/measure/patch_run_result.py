# -*- coding: utf-8 -*-
"""第五十七改：给 `_run()` 补回结果输出段（`_cleanup` + RESULT + quit）。

## 症状

```
[run-dbg] 2-h 返回，下一步 2-k
```

`_case_bag_reorder()` / `_case_craft_info()` 补回之后，`_run()` 到那里就**结束了**
—— 没有 `_cleanup()`、没有 `BOOKUI_RESULT`、没有 `quit()`。
探针于是挂着（不退出），`rc=124`。

## 为什么丢了

第五十五改的提取补丁用 `s.find(u"\\nfunc ")` 找"函数结束"，
而 2-h 段后面紧跟的是 `_case_bag_reorder` 的定义 —— 切片把两者之间的
**`_run()` 尾部**一起切掉了（那段正是 cleanup + 结果输出）。

## 教训

**用"下一个函数定义"当右边界来切代码块，会连带切掉调用方的尾部。**
正确做法是显式锚定块尾（比如 `quit(1)\n` 这种独一无二的串），
或者干脆按行号范围操作。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

anchor = u"""	await _case_bag_reorder()
	await _case_craft_info()
"""
assert anchor in s, "ANCHOR"

tail = anchor + u"""
	# ---- 收尾：结果输出 ----
	# ★ 第五十七改：这一段在第五十五改的提取里被误切掉了（见文件头注释）。
	_cleanup()
	if _fail == 0 and _total >= MIN_ASSERTIONS:
		print("BOOKUI_ASSERTIONS=%d" % _total)
		print("BOOKUI_RESULT=PASS")
		quit(0)
	else:
		if _total < MIN_ASSERTIONS:
			print("断言总数 %d < 下界 %d —— 有测试段没跑到（多半是漏写 await 或提前 return）"
				% [_total, MIN_ASSERTIONS])
			_fail += 1
		print("BOOKUI_ASSERTIONS=%d" % _total)
		print("BOOKUI_RESULT=FAIL")
		quit(1)
"""
s = s.replace(anchor, tail, 1)

# 撤掉调试打印
s = s.replace(u"""	print("  [run-dbg] 进入 2-h")
""", u"")
s = s.replace(u"""	print("  [run-dbg] 2-h 返回，下一步 2-k")
""", u"")
s = s.replace(u"""	print("  [2-h-dbg] 用例结束，准备返回")
""", u"")

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_RUN_RESULT_OK")
