# -*- coding: utf-8 -*-
"""第五十五改：把内联进 `_run()` 的 2-h 抽成独立函数。

## 症状

探针跑到 2-h 最后一行就**停住**（rc=124 超时，后面 2-k / 2-j 一个都没跑）。

## 原因

第五十四改的补丁把 2-h 的实现**直接内联进了 `_run()`**，而 2-h 里有几处
`return`（图标不足 / 按钮不可用）。那些 `return` 原本是"跳过本用例"，
现在变成了**提前结束 `_run()`** —— 后面的用例全被吞掉，`quit()` 也没执行，
进程就一直挂着。

## 改法

把这整段搬到 `_case_merge_button()`，`_run()` 里只留一行 `await _case_merge_button()`。
和 2-a ~ 2-i 的写法保持一致 —— **每个用例一个函数**，`return` 只退出自己。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

# 1) 找到 _run() 里 2-h 的整段（从 print 到 "剩下那瓶升到绿级" 之后）
START = u"""	print("=== 需求 2-h：同款同品级药水右键合成（第七十二轮改入口） ===")"""
start = s.find(START)
assert start > 0, "START"
END = u"""	_ok(g2 == 2, "2-h-5 剩下那瓶升到绿级", "grade=%d" % g2)
"""
end = s.find(END, start)
assert end > 0, "END"
end += len(END)
body = s[start:end]

# 2) _run() 里换成一行调用
s = s[:start] + u"""	await _case_merge_button()
""" + s[end:]

# 3) 把 body 封成函数，插到 _case_bag_reorder 之前
fn_body = body.replace(
    u"""	print("=== 需求 2-h：同款同品级药水右键合成（第七十二轮改入口） ===")""",
    u"""	print("=== 需求 2-h：同款同品级药水右键合成（第七十二轮改入口） ===")""").replace("\n\t", "\n\t")
new_fn = u"""## 需求 2-h：同款同品级药水**右键浮层里的按钮**合成。
##
## ★ 第五十五改：这段原来被内联在 `_run()` 里，里面的 `return`
##   （图标不足 / 按钮不可用）会**提前结束整个 `_run()`** ——
##   后面的 2-k / 2-j 全被吞掉、`quit()` 也没执行，进程挂到超时。
##   抽成独立函数后，`return` 只退出本用例。
func _case_merge_button() -> void:
""" + body.replace(u"""	print("=== 需求 2-h：同款同品级药水右键合成（第七十二轮改入口） ===")""",
                    u"""	print("=== 需求 2-h：同款同品级药水右键合成（第七十二轮改入口） ===")""") + "\n\n"

old_fn = u"""func _case_bag_reorder() -> void:"""
assert old_fn in s, "FN"
# 去掉 new_fn 开头重复的 print（body 里已有）
s = s.replace(old_fn, new_fn + old_fn, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_H_EXTRACT_OK")
