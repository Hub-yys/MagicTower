# -*- coding: utf-8 -*-
"""第三十八改 · 需求：「道具袋的东西也不能拖拽」的真正原因。

## 用户原话
「道具带的东西也不能拖拽啊」

## 排查过程（六条路都走了一遍，全部正常）

| 验证 | 结果 |
|---|---|
| `dbg_bag_drag.gd` — 按下/移动/松手，`push_input` | `_drag` 建立，`drag_over=bag`，正常收尾 |
| `dbg_bag_hittest.gd` — 卡片上 5×5 网格逐点按 | **25/25** 可拖，无遮挡 |
| `dbg_bag_place.gd` — 端到端拖到书页 | `placements=1`，toast「已摆上：深海大剑」 |
| `dbg_bag_real.gd` — `Input.parse_input_event`（真实输入管线） | 同样成功 |
| `dbg_bag_stack.gd` — 1 格 count=3 摊成 3 张卡逐张拖 | 3→2→1，卡片数同步 |
| `dbg_bag_window.gd` — **窗口模式** | 同样成功 |

所以拖拽机制本身没坏。

## 真正的复现：拖到**没有书页**的格子上

`dbg_bag_nopage.gd`（书页只覆盖 3 格，模拟用户截图里「0 / 7 格」的状态）：

```
[有页区 (0,0)] 起拖=true drop_cell=(0,0) → placements=1  toast='已摆上：红药水'
[无页区 (5,4)] 起拖=true drop_cell=(5,4) → placements=0  toast='操作失败'
```

道具**弹回袋子**，屏幕上只闪一句「操作失败」。玩家读到的就是「拖不动」。

## 而 C++ 早就给了准确原因

`src/magic_game.cpp:2923` 就在说人话：

```cpp
if (out_of_page)  d["reason"] = zh("超出书页范围");
else if (no_page) d["reason"] = zh("这里没有书页");     // ← 用户遇到的就是这条
else              d["reason"] = zh("这里放不下");
```

但它被**丢掉了**。`book_panel.gd::_report()` 这样取：

```gdscript
var data: Dictionary = r.get("data", {})
var reason := String(data.get("reason", ""))
```

而 `make_result()` / `page_fail()` 把 `reason` 放在**顶层**：

```cpp
static Dictionary page_fail(const String &reason) {
    d["ok"] = false;
    d["type"] = "book_fail";
    d["reason"] = reason;      // ← 顶层
}
```

`data` 里从来没有 `reason`，于是 `reason` 恒为空 → 退化到兜底文案「操作失败」。

**「这里没有书页」和「操作失败」差的是整条信息：前者告诉玩家去铺一张页，
后者只告诉他"不行"。**

## 改法

`_report()` 的失败分支按 **顶层 → data → log** 三级取原因：

```gdscript
var reason := String(r.get("reason", ""))          # 顶层（C++ 实际放的位置）
if reason.is_empty():
    reason = String(data.get("reason", ""))        # 兼容放在 data 里的写法
if reason.is_empty():
    ... 从 log 尾巴取
if reason.is_empty():
    reason = "操作失败"
```
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	if t == "book_fail" or t == "book_merge_fail":
		var reason := String(data.get("reason", ""))
		if reason.is_empty():
			var logs: Array = r.get("log", [])
			if not logs.is_empty():
				reason = String(logs.back())
		if reason.is_empty():
			reason = "操作失败\""""
new = u"""	if t == "book_fail" or t == "book_merge_fail":
		# ★ 第三十八改：`reason` 在**顶层**，不在 `data` 里。
		#
		#   C++ 的 `make_result()` / `page_fail()` 都是 `d["reason"] = ...`，
		#   而这里原来只读 `data.get("reason")` —— 恒为空，于是所有失败
		#   都退化成兜底文案「操作失败」。
		#
		#   后果很具体：玩家把道具拖到**没铺书页的格子**上，C++ 明明回了
		#   「这里没有书页」（该去铺一张页），界面却说「操作失败」（什么都没说清）。
		#   用户报的「拖不动」有一半是这句模糊提示造成的 —— 他以为功能坏了。
		var reason := String(r.get("reason", ""))
		if reason.is_empty():
			reason = String(data.get("reason", ""))
		if reason.is_empty():
			var logs: Array = r.get("log", [])
			if not logs.is_empty():
				reason = String(logs.back())
		if reason.is_empty():
			reason = "操作失败\""""
assert old in s, "REPORT"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_REASON_OK")
