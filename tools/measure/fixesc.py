# -*- coding: utf-8 -*-
"""修复历史补丁写进源码的**字面转义**。

`_p15c.py` / `_p16d.py` 里有几步是用 `u"...\\u4e2d..."` 拼注释的，结果 `\\u` 落进了文件，
GDScript 把它当普通字符 `\`+`u`+4位十六进制原样显示 —— 注释里就出现了一串 `\u26a0`。

修法：只对**注释行**做 `\\uXXXX` → 真字符 的还原（绝不动代码行，
代码行里的 `\\u` 一旦被还原可能改变语义）。
"""
import io
import re

P = "scripts/ui/click_marker.gd"
lines = io.open(P, encoding="utf-8").read().split("\n")

pat = re.compile(r"\\+u([0-9a-fA-F]{4})")
pat_nl = re.compile(r"\\+n")
fixed, touched = 0, []
out = []
for i, ln in enumerate(lines):
    if "\\u" in ln and "#" in ln:
        body = ln
        body = pat.sub(lambda m: chr(int(m.group(1), 16)), body)
        body = pat_nl.sub("", body)
        if body != ln:
            fixed += 1
            touched.append(i + 1)
        out.append(body)
    else:
        out.append(ln)

io.open(P, "w", encoding="utf-8", newline="").write("\n".join(out))
print("修复行数:", fixed, "行号:", touched)
left = [i + 1 for i, l in enumerate(out) if re.search(r"\\+u[0-9a-fA-F]{4}", l)]
print("残留:", left)
