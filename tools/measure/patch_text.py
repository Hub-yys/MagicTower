# -*- coding: utf-8 -*-
"""第五十九改：C++ 里三条「拖……就能合/升阶」的文案必须跟着改。

## 为什么

第五十一改把「拖到一起 = 合成」删掉了（那是用户三次报「不能自由拖拽」的真凶），
动作搬到右键浮层的按钮上。但 `get_craft_info()` 拼的中文还在教玩家拖：

```
src/magic_game.cpp:3634  材料够了 —— 拖到这件装备上就能升阶。
src/magic_game.cpp:3696  够了，拖到它身上就能合。
src/magic_game.cpp:3700  够了，两瓶拖到一起就能合。
```

玩家照着做，松手只会**换个位置**（第五十一改后的正确行为），
于是又是一轮"拖了没反应"。

## 改成什么

指向面板上那个按钮（第五十二改）。文案仍然住在 C++ —— 界面只照抄。

⚠️ 只改"怎么做"的指引，不改数值/规则（当前品级、材料数量那些照旧）。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

pairs = [
    (u"""lines.push_back(ready ? zh("材料够了 —— 拖到这件装备上就能升阶。")""",
     u"""lines.push_back(ready ? zh("材料够了 —— 点右上角的「升阶」按钮。")"""),
    (u"""(ready ? zh("够了，拖到它身上就能合。")""",
     u"""(ready ? zh("够了，点右上角的「合成」按钮。")"""),
    (u"""(ready ? zh("够了，两瓶拖到一起就能合。")""",
     u"""(ready ? zh("够了，点右上角的「合成」按钮。")"""),
]
for old, new in pairs:
    assert old in s, old[:40]
    s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_TEXT_OK")
