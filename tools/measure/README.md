# tools/measure —— 落点标记的**量具**（不是探针）

这里的脚本不判对错（那是 `tools/verify_*.gd` 的事），它们只负责**量**，
以及把量出来的数和参考录像并排给你看。第六十七轮第十五改的全部结论都出自这里。

## 为什么单独放一个目录

第十四改之前，这些脚本是散在项目根目录的 `_xxx.py`（写完就删的临时文件），
结果是**同一个量被写了四五遍、口径全不一样**：

- 有的用 `g>150`，有的用 `g>90` —— 而我们的地图装饰 G 到 144，宽松阈值会把
  菱形地砖算成标记（空白帧都能量出 507 个"绿像素"）。
- 有的取「目测中心」当原点，有的取「连通块质心」—— 前者差 1~2px，
  在 IoU 这种对数尺度上就是 0.05 的差别。
- 有的没扣背景，有的扣了但扣的是另一帧。

所以第十五改把它们收进来，**共用一套口径**，并写死在这里：

| 参数 | 值 | 理由 |
|---|---|---|
| 绿掩码 | `G>170 且 G-R>25 且 G-B>20` | 我们的装饰最高 G=144，标记本体 G≥192 |
| 背景扣除 | 逐像素减去空白帧 | 我们 `seq_08`（t=0.60，已消失）/ 参考 `a001`（点击前） |
| 原点 | `RC=(101,105)` / `OC=(1193,707)` + ±10~12px 平移搜索 | 直接比会差 1~2px |
| 半径 | 46~48px | 外面是地图装饰，不是标记 |

## 用法（**必须**在项目根目录跑）

```bash
cd MagicTower
PY=~/.dsh/dsh-runtimes/dsh-primary-runtime/dependencies/python/python.exe

$PY tools/measure/diff3.py       # 逐帧 IoU + 差异叠加图 _diff15.png
$PY tools/measure/geo2.py        # 像素/外径/洞/bbox/连通块，参考与我们的并排
$PY tools/measure/pair.py        # 五帧真 1:1 上下对照 _pair15.png
$PY tools/measure/z8.py          # 8× 放大并排 _z8.png
$PY tools/measure/color.py       # 亮度结构（bright/pure/dark）+ mean RGB
$PY tools/measure/perpiece.py    # 逐块面积/质心/PCA 长细
$PY tools/measure/polar.py       # 四块的极坐标排布（角度 @ 半径）
```

## 参数扫描（会**改源码**，跑完自动还原）

```bash
$PY tools/measure/sweep.py       # 尖端凸起/加宽/起点
$PY tools/measure/sweep2.py      # 生长曲线端点
$PY tools/measure/sweep3.py      # PIECE_SCALE / PIECE_SCALE_Y
$PY tools/measure/sweep4.py      # 曲线指数
$PY tools/measure/sweep5.py      # 峰值位置与大小
$PY tools/measure/sweep6.py      # GROW_THIN 收窄系数
```

每个都在 `finally` 里把 `click_marker.gd` 还原；跑之前自己先 `cp` 一份更稳。

⚠️ **`shoot()` 里的两条保护别删**：
1. `SEQ_RESULT=PASS` 必须出现（Godot 被系统杀掉时 rc 仍可能是 0）；
2. `seq_00.png` 的 mtime 必须变新（否则会拿上一层循环的旧帧打分，
   结论会是「这个参数没影响」这种**假绿**，历史上踩过）。

## 离线几何

```bash
$PY tools/measure/geom_exp.py    # 直接搬顶点表重放 _grow_piece()，不启动引擎
$PY tools/measure/fit_grow.py    # 用参考的逐帧 (L,W) 反解该取什么 (g, thin)
```

`geom_exp.py` 是这轮最有用的一件：**不启动 Godot** 就能知道某个 g 会把形状变成
多长多宽，一次几毫秒。第十五改里「参考是拉长、我们是长胖」的结论就出自它。

## 修复历史转义

```bash
$PY tools/measure/fixesc.py      # 只还原注释行里的 \uXXXX，代码行一律不动
```

## 负向验证

```bash
$PY tools/measure/negM7.py       # 把 GROW_THIN 改回 1.00，确认 M7 会红
```

一条永远绿的断言比没有断言更坏。新增/修改 `verify_cursor.gd` 里的判据时，
先想清楚「什么改动会让它红」，然后把那个改动真的做一遍。

---

## 第十八改新增的量具（环）

| 脚本 | 干什么 |
|---|---|
| `lifecycle.py` | 79 帧全时间轴：每帧的绿像素数 / 外径 / 均值色，找出「哪几帧有东西」 |
| `ring_vs_arrow.py` | 按连通块把「环」和「箭头」分开（环 rmin=0，会跟箭头连在一起，只能粗分） |
| `ring_track.py` | 半径直方图窄峰找环 + 同心性反解圆心 |
| `ring_measure.py` | Kasa 最小二乘圆拟合 + 径向剖面 FWHM + 中位色 |
| `ring_angles.py` | 按 1° 分桶统计角度覆盖（**必须用拟合圆心**） |
| `ring_big.py` | 120px 大窗口（60px 会把环直接切掉） |
| `ring_hough.py` | 圆周投票：72 个 5° 扇区里有几个在该半径上真有像素（箭头最多 8 个，环 60+） |
| `ring_visual.py` | 把拟合出的圆/覆盖角度**画回原帧**，肉眼确认不是统计幻觉 |
| `ring_profile.py` | 径向剖面 + FWHM + 三种单位换算（ref px / our px / node-local） |
| `ring_ellipse.py` | **椭圆**拟合（环是被地面透视压扁的，rx/ry 1.29~1.40） |
| `ring_curve.py` | 逐个脉冲的完整收缩曲线 |
| `shock_dim.py` | 环出现时箭头有没有被压暗（只统计半径 <30px，环进不去） |
| `edge_profile.py` | 从边界往里第几像素什么色（判断清晰 vs 发糊）+ 边界锯齿度 |

### 三条方法论，写在这里免得下次再犯

1. **窗口要大于目标**。60px 窗口量 84px 的环，量出来的"没有"是窗口的结论，
   不是画面的结论。先看 `lifecycle.py` 的接触表，再决定窗口开多大。
2. **圆心必须拟合，不能假设**。位置类参数（圆心/半径）一律用拟合 +
   残差检验；用"窗口中心"当圆心时，环会凭空变成"一段弧"。
3. **量完画回去看一眼**（`ring_visual.py`）。统计能给出 36/36 的覆盖，
   也能给出 8/24 的覆盖，差别只在圆心；但把线画回原图上，一眼就知道对不对。

---

## 第二十四~二十六改新增（时序）

| 脚本 | 干什么 |
|---|---|
| `arrow_timeline.py` | 只统计半径 <30px（环进不去），逐帧看箭头什么时候长起来 |
| `arrow_radial.py` | 点击后每帧的箭头径向分布（6~8px 一档），圆环带剔除 |
| `arrow_ellipse.py` | 同上，但用**椭圆归一化半径**剔除环带（圆环带会把椭圆环的上下段算成箭头） |
| `arrow_wide.py` | 大窗口（r<150）+ 椭圆剔除，与参考三个脉冲的点击帧并排 |
| `sweep_grow_start.py` / `sweep_spread.py` / `sweep_spread2.py` | 扫 `GROW_START` / `ASSEMBLE_SPREAD` × `ASSEMBLE_SCALE0` |

### 这一轮踩的四个坑（都值得记住）

1. **判分口径的剔除半径必须与目标形状同族**。用**圆**环带剔**椭圆**环，
   椭圆上下两段（ry 只有 rx 的 0.77）会落到容差带外，被算进"箭头"——
   实测伪造出「我们总像素多 84%」，其实是环的顶弧 351 + 底弧 367 个像素。
2. **窗口必须大于被测物的外沿**。`spread=1.60` 时碎片被推到 80px 外，
   而窗口是 80 —— 统计结果是「总像素 59」，看起来像"碎片太小"，其实是被切了。
   判分窗口统一放到 r<150。
3. **扫参前的基线必须是干净的**。`sweep_spread2.py` 第一轮跑完
   `finally` 里只还原了源码、没还原截图，下一轮读的 `tl_00.png` 还是上一组参数画的。
   `sweep_*.py` 现在都靠 `shoot()` 里的 mtime 检查挡这一条。
4. **参数"改了没反应"要先怀疑函数没被调用**。
   `sweep_grow_start.py` 扫 5 个值、五次输出**逐位相同** —— 那不是"参数无效"，
   是 `_piece_xform()` 里 `if absf(g - GROW_START) > 0.0005` 这个短路，
   而 `grow_amount()` 在头 0.092 秒返回的**恰好就是 `GROW_START`**，
   于是生长模型在点击后的前三帧被整个跳过。第二次栽在同一个判断上
   （第一次是 `g > 1.001` 永不触发）——**"跳过恒等变换"这种优化，
   在参数各有默认值时要非常小心，它会把默认值变成一条捷径。**

### 截图脚本

| 脚本 | 输出 | 用在哪 |
|---|---|---|
| `shot_marker_seq.gd` | `user://seq_%02d.png`，t=0.092~0.600 九点 | 衰减曲线（第十四改） |
| `shot_click_cycle.gd` | `user://cyc_%02d.png`，t=0.055+ 十帧 | 环（第十八改） |
| `shot_click_timeline.gd` | `user://tl_%02d.png`，**t=0 起**十二帧 | 时序（第二十四改） |

三个都是"按真实 1/60 秒步进驱动 `_process`"，不是钉死 `_t` 的单帧截图 ——
单帧看不出生命周期，这个坑第十四改已经付过一次学费。
