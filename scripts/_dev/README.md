# `scripts/_dev/` —— 表现层开发期自测工具

> **这些脚本不参与游戏运行**，只在开发/验收阶段手动执行。
> 游戏本身只依赖 `scripts/main.gd`、`scripts/core/`、`scripts/board/`、`scripts/ui/`。
>
> 所有脚本都**不含游戏规则计算**：判定一律读 C++（`get_monster_info().can_defeat`、
> `try_move()` 返回的 `type` 等），数值一律读 `get_stats()`。

可执行文件统一用：
`D:\Godot 4.7\Godot_v4.7.2-stable_win64_console.exe`

---

## 1. `_selftest.gd` —— 契约一致性自检（62 项）

验证 `GameApi` 对 `docs/API_CONTRACT.md` §3~§9 的**接线正确性**：
- §4 stats 的 12 个键、§5 tile 的 5 个键、§6 monster 的 11 个键、§7 shop 结构；
- §8 全部 16 个 `ActionResult.type` 是否都被接受、非法 type 是否安全降级；
- §2 全部 21 个 tile 都有缺图占位色；
- 缺图 / 缺方法 / 畸形返回值下的安全降级。

```powershell
& $exe --headless --path <项目> --script res://scripts/_dev/_selftest.gd
# 期望：SELFTEST_RESULT=PASS
```

## 2. `_e2e.gd` —— 端到端集成（20 项）

把**完全符合契约的桩**冒充 C++ 层，驱动真实的 `main.tscn` + `main.gd`，
验证 move / blocked / combat / pickup / door / stairs / npc / shop / 升级 /
死亡界面 / 通关界面 / 重开 全部不崩、`_busy` 正确复位。

```powershell
& $exe --headless --path <项目> --script res://scripts/_dev/_e2e.gd
# 期望：E2E_RESULT=PASS
```

## 3. `_inputtest.gd` —— 输入映射（19 项）

验证 `InputSetup` 注册的 `mt_*` 动作同时绑定**方向键 + WASD**、
确认键含 Enter / Space / 小键盘 Enter、Esc 在 `mt_cancel` 中、注册幂等；
并用 `Input.parse_input_event()` **模拟真实按键**驱动 `main.gd` 移动/交互。

```powershell
& $exe --headless --path <项目> --script res://scripts/_dev/_inputtest.gd
# 期望：INPUT_RESULT=PASS
```

## 4. `_p0p1.gd` —— P0/P1 专项（22 项）

- **P0**：满血踩红药水时 C++ 返回 `type == "move"` 且格子保留药水
  → 表现层不卡死、不误播消失动画、HP 不变、「红药水先留着」提示正常显示。
- **P1**：商店/对话面板打开时方向键与 WASD 被正确屏蔽（角色不动）、
  Esc 能关闭并恢复输入、商店 5 个条目均可键盘选中且能回绕。

```powershell
& $exe --headless --path <项目> --script res://scripts/_dev/_p0p1.gd
# 期望：P0P1_RESULT=PASS
```

## 5. `_playthrough.gd` —— 实机试玩（22 项，需真实 C++）

不用桩，直接驱动**真实 MagicGame**：验证契约 §10 初始数值
（hp 1000 / atk 10 / def 10 / 黄钥匙 1）、棋盘与 C++ 位置同步、
HUD 文本与 `get_stats()` 完全一致、10 层 × 121 格全部返回合法数据。

```powershell
& $exe --headless --path <项目> --script res://scripts/_dev/_playthrough.gd
# 期望：PLAYTHROUGH_RESULT=PASS
```

## 6. `_p2_victory.gd` —— 完整通关验证（**窗口模式**）

用真实 C++ 从第 1 层自动打到第 10 层通关（贪心 + BFS，
打不打得过只读 `can_defeat`），然后：
- 渲染最终局面 → `_p2_final.png`
- 触发胜利界面 → `_p2_victory.png`
- 输出 `P2_RESULT=PASS`

```powershell
& $exe --path <项目> --script res://scripts/_dev/_p2_victory.gd
# 期望：P2_RESULT=PASS
# 实测结果：moves=136  combats=45  floor=10  Lv.21  atk 600 / def 354  hp 1040/3600
```

> 这个脚本曾经烂掉过一阵：它还在调已经删掉的 `main_node._hud`（第二十一轮拆掉了
> `TopHud`），`_render()` 里换完 `_api` 之后没有重新 `bind()`，
> 所以截出来的图永远是第 1 层的初始画面——**`saved` 那行日志照常打印，看不出任何异常**。
> 现在改成「复用 `tools/autoplay.gd` 那套已经验证过的策略 + 换 api 后调 `_sync_state({})`」。
> **教训：只用来出图的脚本没人跑就会烂掉；出图后先核对 `final stats`
> 是不是通关后的数值，不要只看 `saved`。**

## 7. `_preview.gd` —— 视觉预览（**窗口模式**，无需 C++）

用假数据驱动真实的 BoardView / HUD / Log / 各面板，在 C++ 未就绪时
也能验证渲染、布局与缺图占位。支持模式：

| mode | 内容 |
|---|---|
| `board` | 棋盘 + HUD + 日志（默认） |
| `shop` | 商店面板（5 个条目 + 选中态） |
| `dialogue` | NPC 对话面板（打字机） |
| `dead` / `victory` | 死亡 / 通关界面 |
| `fx` | 伤害飘字 / 拾取提示 / 闪白 |
| `facing` | 4 个方向的玩家精灵 + flip_h |

```powershell
& $exe --path <项目> --script res://scripts/_dev/_preview.gd -- shop "res://_prev_shop.png"
```

## 8. `facing_sample.gd` —— `_preview.gd` 的辅助节点

用于 `facing` 模式并排绘制 4 个朝向的玩家精灵，验证朝向与 `flip_h`。

## 9. `_cursor_preview.gd` —— 光标 / 落点标记视觉自查

`scripts/ui/attack_cursor.gd`（交叉双剑光标）与 `scripts/ui/click_marker.gd`
（右键「到这儿」落点）都是**运行时程序化绘制**的，headless 回归只能断言
状态机（见 `tools/verify_cursor.gd`），看不出「画出来好不好看」。改完画法
跑这个脚本导出 PNG，用 `read_image` 肉眼确认即可。

产物一律写到 `user://`（Windows: `%APPDATA%\Godot\app_userdata\深海魔塔 DeepSea Tower\`），
不污染 `res://` 工程目录。

```powershell
# headless：只导出光标贴图（64×64 + 4 倍放大）
& $exe --headless --path <项目> --script res://scripts/_dev/_cursor_preview.gd
# 期望：PREVIEW_CURSOR=... 64x64 / PREVIEW_DONE=headless

# 窗口模式：另外截「到这儿」的成功态与失败态整窗图
& $exe --path <项目> --script res://scripts/_dev/_cursor_preview.gd
# 期望：PREVIEW_MARKER target=(1,5) scale=1.1157 / PREVIEW_SHOT=... / PREVIEW_DONE=window
```

## 10. `_cursor_poll_check.gd` —— 光标悬停链路端到端（**窗口模式**）

`warp_mouse()` 与 `parse_input_event()` 都挪不动鼠标（脚本驱动的窗口没有
真实焦点，`Viewport.get_mouse_position()` 只认最后一次真实 OS 事件），所以
端到端验证反着来：**把棋盘挪到鼠标底下**，反解 `board.position`，其余每一环
（`_poll_hover_cursor` → `global_to_cell` → `_apply_hover_cell` → `AttackCursor`）
都真跑。

⚠️ 鼠标画布坐标在启动后还会漂（窗口 2400×1350 → 1280×720 收缩），所以
**每条断言前都要重新对准**，不能开头读一次后面一直用。

```powershell
& $exe --path <项目> --script res://scripts/_dev/_cursor_poll_check.gd
# 期望：CURSOR_POLL=PASS
```
