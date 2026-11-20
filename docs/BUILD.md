# MagicTower — 环境与构建说明（给团队 / 给 CLion）

> 这份文件是**实测通过**的环境记录。所有路径、坑点都在本机验证过。

## 1. 本机环境（已确认）

| 项目 | 值 |
|---|---|
| Godot | `D:\Godot 4.7\Godot_v4.7.2-stable_win64.exe` （4.7.2.stable.official.ed1daf0bf） |
| Godot 控制台版 | `D:\Godot 4.7\Godot_v4.7.2-stable_win64_console.exe` |
| CLion | `D:\CLion 2026.2.3\` |
| MinGW GCC | `D:\CLion 2026.2.3\bin\mingw\bin\g++.exe` （GCC 15.2.0） |
| CMake | `D:\CLion 2026.2.3\bin\cmake\win\x64\bin\cmake.exe` （4.3.1） |
| Make | `D:\CLion 2026.2.3\bin\mingw\bin\mingw32-make.exe` （GNU Make 4.4.1） |
| CPU | AMD64, 16 逻辑核 |
| 网络 | **GitHub 不可达**，不能 git clone / 下载依赖 |

## 2. 关键坑点（务必先读）

### 2.1 生成器必须用 `MinGW Makefiles`，**不能用 Ninja**
本机环境（DSH 沙箱）下 **ninja.exe 会挂死**：ninja 通过管道捕获子进程输出，
在受限环境里该操作被拦截，导致 ninja 进展 0 且不退出。
GNU Make 用的是直接继承句柄，**正常工作**。
→ 因此 `CMakePresets.json` 与 `build.bat` 都用 `-G "MinGW Makefiles"`。

### 2.2 godot-cpp 是本地拷贝，不要联网
`godot-cpp/` 已是完整源码（含 `gdextension/extension_api-4-7.json`），
拷贝自本机既有的可用工程，**无需也无法**从 GitHub 获取。

### 2.3 MinGW 运行时 DLL
扩展 DLL 动态链接 `libwinpthread-1.dll / libstdc++-6.dll / libgcc_s_seh-1.dll`。
Windows 加载 DLL 时只在自己目录 / 系统目录 / PATH 里找依赖，
Godot 进程的 PATH 里没有 CLion 的 MinGW 目录 → 报 `Error 126`，扩展静默加载失败。
→ `CMakeLists.txt` 的 POST_BUILD 与 `build.bat` 都会把这 3 个 DLL 复制到 `bin/`。

### 2.4 首次运行前必须让 Godot 扫描一次（生成 extension_list.cfg）
新工程第一次直接 `--headless` 跑游戏**不会**注册 GDExtension，
因为 `.godot/extension_list.cfg` 还不存在。必须先跑一次编辑器扫描：

```powershell
& "D:\Godot 4.7\Godot_v4.7.2-stable_win64_console.exe" --headless --editor --path "<项目绝对路径>" --quit
```

生成后 `.godot/extension_list.cfg` 内容为 `res://magictower.gdextension`，之后正常运行即可。

### 2.5 忽略这些无害报错
`user://logs` 建目录失败、`Failed to read the root certificate store` —— 沙箱环境限制，
不影响游戏本身（打包后的正常环境不会有）。

### 2.6 build.bat 保持纯 ASCII
cmd.exe 在部分代码页下解析 UTF-8 注释会报莫名其妙的错。**别在 .bat 里写中文。**

> 这条不是理论。第六十轮写 `build_make.bat` 时在 REM 行里写了中文字，
> cmd 直接把行尾的 `uild ...` 当命令执行，打印 `'uild' 不是内部或外部命令`。
> 因为后面紧跟的命令仍然执行了，这份「有报错但能跑」的脚本差点被当成正常。

### 2.7 cmake.exe 坏了 → 用 `build_make.bat` 绕过

本机 `cmake.exe` 现在**连 `--version` 都会崩**：
`exit -1073741819`（STATUS_ILLEGAL_INSTRUCTION；bash 里看是 Segmentation fault）。
所以 `build.bat` 从第一步就失败，完全不能用。

更麻烦的是 `build/Makefile` 的 `cmake_check_build_system` 目标：
只要 `CMakeLists.txt` 里的 glob 有变化（例如新增了 `src/book_data.h`），
它每次 build 都会重新 configure 一次，也就每次都崩一次。

`build_make.bat` 绕开这两件事：直接调 `mingw32-make`，
用 `-o cmake_check_build_system` 把坏掉的前置目标整个跳过。
GCC 15.2 与 ld 本身都是好的，链接全部正常。

```powershell
cd "D:\AI WorkSpace\DeepseekSpace\MagicTower"
cmd /c build_make.bat
# 然后看 _mk.log 末尾那行 MAKE_EXIT=0
```

## 3. 构建

```powershell
cd "D:\AI WorkSpace\DeepseekSpace\MagicTower"
cmd /c build_make.bat
```

产物：`bin\magictower_core.template_debug.x86_64.dll`

`build_make.bat` 走的是已 configure 好的 `build/Makefile`，只做增量编译
（`build.bat` 因 cmake 崩而不可用，见 2.7）。

**构建不会主动杀 Godot**：Windows 无法覆盖已加载的 DLL，所以链接前若游戏还开着会失败。
处理方式是「先正常构建，只有链接报 `Permission denied` 才关掉本项目的 Godot 并重试一次」
（`tools/kill_project_godot.ps1` 按命令行里的 `--path` 匹配，同机其它 Godot 项目不受影响）。
早先的版本是无条件 `taskkill /F` 掉所有 Godot 进程 —— 从 CLion 点「▶ 运行游戏」
（带 Build Before Run）会把**正在玩的那个窗口**一起杀掉，表现为「直接闪退」
且日志停在 `[main] ready` 一行（`taskkill /F` 不写任何退出日志）。

## 4. 在 CLion 里直接运行

项目根目录已提供 `.idea/` 配置，打开 `D:\AI WorkSpace\DeepseekSpace\MagicTower`
后右上角可直接选：

- **▶ 运行游戏** —— 构建 C++ 扩展后启动 Godot 跑游戏
- **运行游戏（控制台）** —— 同上，带 `print()` 输出，调试用
- **打开 Godot 编辑器** —— 打开 Godot 编辑器改场景（不重新构建）
- **✔ C++ 自测 (337 项)** —— 构建后 headless 跑 `tools/selftest.gd`

前两个和自测都挂了 `Build Before Run`（CLion External Tool `MagicTowerBuild` → `build_make.bat`）。

> C++ 断点调试：Godot 是宿主进程，C++ 扩展是它动态加载的 DLL。
> 用 CLion 的 **Attach to Process** 附加到 `Godot_v4.7.2-stable_win64.exe` 即可。
> 前提是 Debug 构建（`build.bat` / `build_make.bat` 都只出 Debug）。

## 5. 验证

```powershell
# 冒烟测试：正常启动会打印 [main] ready — GameApi: OK ...
& "D:\Godot 4.7\Godot_v4.7.2-stable_win64_console.exe" --headless --path "." --quit-after 300
```

完整回归（**31 套**：自测 347 项 + 自动通关 + 难度 + 打防平衡 + 巡逻 + 战斗 + UI + 走路平滑 ×2 + 屏幕滞后 + 连走节奏 + 拐弯不斜跨格 + 鼠标指示器 + 道具袋 + 商店/村民入口 + 音频 + 地图可玩性 + 书页契约 + 书页层 + 书页面板交互 + 武器品级 + 药水合成 + 合成/升阶信息查询 + 游戏菜单 …）：

```bash
bash tools/regression.sh
```

脚本末尾会打印 `REGRESSION=PASS`（或 `REGRESSION=FAIL` 并以 1 退出）。

### 本机备用跑法：`_reg.py`

**`bash` 在这台开发机上起不来** —— `D:\Git\bin\bash.exe tools/regression.sh`
会报 `*** fatal error - couldn't create signal pipe, Win32 error 5`（msys 的
信号管道在受限环境下建不起来）。PowerShell 重写版也踩了三个坑（`-ArgumentList`
不给含空格的值加引号 ⇒ Godot 收到 `--path D:/AI ` 报「探针找不到」；
`$args` 是 PowerShell 自动变量、赋值被静默忽略；PS 5.1 按 ANSI 读 UTF-8 的
.ps1 ⇒ 中文注释把脚本读坏）。所以备一个 Python 版：

```powershell
cd MagicTower
py _reg.py                 # 跑全部 31 套
py _reg.py verify_menu     # 只跑指定的几套
```

它的判据逐条复刻 `regression.sh`：先删旧日志、超时 300 秒、非 PASS/OK 重跑
一次；**只取 `标记=值` 里等号/冒号后面那一段判 PASS/OK，绝不整行子串判断**
（`BOOK` 含 `OK`、`BROKEN` 含 `OK`，整行判断会造出假绿）。

⚠️ **不要**在跑批器里给所有套统一设 `MT_TITLE_MENU=1`（第六十六轮踩过）：
只有 `verify_menu` 需要它，而它自己会在 `_initialize()` 里设。统一设会让
8 套加载 `main.tscn` 的探针被标题菜单遮罩挡住棋盘事件，一起假红。

`_reg.py` 是**临时工具**，正式的入口仍然是 `tools/regression.sh`。
没有 `PASS`/`OK` 标记的用例会自动重跑一次并打 `(retry)` 标记 —— Godot 在 headless 下
偶发被 Windows 提前终止（`rc=127`、日志只写几行就断），重跑同一条命令就正常。
**看到 `(retry)` 说明第一次是被系统杀的，不是验证没过；重跑仍失败才是真失败。**
