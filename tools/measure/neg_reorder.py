# -*- coding: utf-8 -*-
"""2-k 的负向验证：把 `_reorder_bag()` 改回旧的"交换语义"，2-k-2 必须变红。

## 为什么必须做

这条断言的三个 bug 里，第 2 个（list-move 写成交换）**返回 true 但顺序没变**。
如果断言只查返回值，它永远绿。虽然现在查的是 `_bag_order` 本身，
但还要证明"顺序真变了"这个判据**真的能红** —— 否则它可能只是恒真。

## 做法

把 `_reorder_bag()` 里那行 `_bag_order.insert(b, src_bag)` 前面插回
`if a < b: b -= 1`（旧 bug），跑探针，看 2-k-2 / 2-k-4 是否变红。
"""
import io
import os
import subprocess

P = "D:/AI WorkSpace/DeepseekSpace/MagicTower/scripts/ui/book_panel.gd"
GODOT = "D:/Godot 4.7/Godot_v4.7.2-stable_win64_console.exe"
PROJ = "D:/AI WorkSpace/DeepseekSpace/MagicTower"
env = dict(os.environ, APPDATA=os.path.join(PROJ, ".appdata"))


def run():
    p = subprocess.run([GODOT, "--headless", "--path", ".", "--script",
                        "res://tools/verify_book_ui.gd"],
                       cwd=PROJ, env=env, capture_output=True, timeout=900)
    out = (p.stdout or b"").decode("utf-8", "replace")
    lines = [l.strip() for l in out.split("\n") if "2-k" in l or "BOOKUI_RESULT" in l]
    return lines


s0 = io.open(P, encoding="utf-8").read()
print("基线：")
for l in run():
    print("   ", l)

try:
    bug = u"""	_bag_order.insert(b, src_bag)"""
    fixed_bug = u"""	if a < b:
		b -= 1
	_bag_order.insert(b, src_bag)"""
    assert bug in s0, "锚点没找到"
    s1 = s0.replace(bug, fixed_bug, 1)
    io.open(P, "w", encoding="utf-8", newline="").write(s1)
    print("\n负向（把旧 bug 写回去）：")
    for l in run():
        print("   ", l)
finally:
    io.open(P, "w", encoding="utf-8", newline="").write(s0)
    print("\n已还原 book_panel.gd")
