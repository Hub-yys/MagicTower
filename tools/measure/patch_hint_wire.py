# -*- coding: utf-8 -*-
"""第四十改：把 `_drag_hint()` 接到副标题上（拖拽中实时显示原因）。

接线三处：

1. `_refresh_detail()` —— 拖拽中**优先**显示提示（悬停详情让位）；
2. `_update_drag()` 末尾 —— 每次移动都刷新一次副标题；
3. `_finish_drag()` / `_cancel_drag()` —— 拖完恢复默认副标题。

⚠️ 用 `_refresh_detail()` 里的一个分支，而不是另写一个 setter：
   副标题只有一行，多处 setter 一定会互相覆盖（历史上 `_show_sub_default`
   与 `_render_detail_dict` 就撞过一次）。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) 详情优先显示拖拽提示
old = u"""func _refresh_detail() -> void:
	if _sub == null:
		return
	# 悬停在「书页」上（而不是某件道具上）时，说这张页是什么。"""
new = u"""func _refresh_detail() -> void:
	if _sub == null:
		return
	# ★ 第三十九改：**拖拽中优先显示提示**。
	#   拖动时玩家最需要知道的是"松手会发生什么 / 为什么这儿不行"，
	#   而悬停详情是静止状态的信息，这时候让位。
	if not _drag.is_empty():
		_sub.text = _drag_hint()
		_sub.add_theme_color_override("font_color",
			MtPalette.SAFE if _drag_fits() else MtPalette.DANGER)
		return
	# 悬停在「书页」上（而不是某件道具上）时，说这张页是什么。"""
assert old in s, "DETAIL"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 2) 移动时刷新
old2 = u"""	# 外观（底色/描边/异形格）统一由 `_apply_ghost_look()` 算，
	# 别在这里再抄一遍 body 的推导 —— 见那个函数的注释。"""
found = s.find(old2)
assert found > 0, "GHOSTLOOK"
# 在 `_update_drag()` 的末尾（`_apply_ghost_look` 调用之后）插一句刷新。
# 找该函数内 `_apply_ghost_look(` 的调用点，插在其后。
call_idx = s.find(u"_apply_ghost_look(_drag, edge, 0.62)", found)
assert call_idx > 0, "CALL"
line_end = s.find(u"\n", call_idx)
insert = (u"\n\t# ★ 第三十九改：每次移动都刷新副标题，让「为什么放不下」实时可见。\n"
          u"\t_refresh_detail()")
# 该行可能带缩进与前缀，这里直接在其行尾插一行即可
s = s[:line_end + 1] + insert + s[line_end + 1:]

# ---------------------------------------------------------------- 3) 结束后恢复
old3 = u"""func _cancel_drag() -> void:"""
new3 = u"""func _cancel_drag() -> void:
	# ★ 第三十九改：拖拽结束（无论成功/取消）都要把副标题从"拖拽提示"换回来，
	#   否则那行字会一直停在「这几格没有书页 —— …」。
	call_deferred("_refresh_detail_after_drag")"""
assert old3 in s, "CANCEL"
s = s.replace(old3, new3, 1)

# 新增一个小函数（deferred 调用，避开 _drag 还没清空的时刻）
old4 = u"""func _cancel_drag() -> void:"""
new4 = u"""## 拖拽结束后恢复副标题（延迟一帧：此刻 `_drag` 可能还没清空）。
func _refresh_detail_after_drag() -> void:
	_refresh_detail()


func _cancel_drag() -> void:"""
s = s.replace(old4, new4, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_HINT_WIRE_OK")
