#!/usr/bin/env node
/**
 * DesignGoldenUI —— 默认窗口几何计算器（Node 版，软件窗口 + 游戏窗口）
 *
 *   width  = roundHalfUp(screenW * 0.82)
 *   height = roundHalfUp((screenH - taskbar) * 0.87)
 *   x      = roundHalfUp((screenW - width) / 2)
 *   y      = roundHalfUp(((screenH - taskbar) - height) / 2)
 *
 * 游戏窗口再按宽高比适配：shrink（窗口收缩，无黑边）/ letterbox（窗口不动，画面留边）。
 *
 * 用法：
 *   node golden_geometry.mjs --screen 1920x1080 --taskbar 40
 *   node golden_geometry.mjs --json
 *   node golden_geometry.mjs --framework electron
 *   node golden_geometry.mjs --aspect 16:9
 *   node golden_geometry.mjs --aspect 4:3 --fit letterbox --json
 *
 * Electron 里请用同目录的 golden_geometry.cjs 取屏幕信息后再调 compute()。
 */

const WIDTH_RATIO = 0.82;
const HEIGHT_RATIO = 0.87;
const MIN_WIDTH = 320;
const MIN_HEIGHT = 240;
const FIT_MODES = ['shrink', 'letterbox'];

/** 四舍五入（.5 进位）。不要直接信 Math.round 的负数行为。 */
export function roundHalfUp(value) {
  return Math.floor(value + 0.5);
}

export function compute(screenW, screenH, taskbar = 0) {
  if (!(screenW > 0) || !(screenH > 0)) throw new Error('screen size must be positive');
  const tb = Math.max(0, Math.trunc(taskbar));
  const availableH = screenH - tb;
  if (availableH <= 0) throw new Error('taskbar taller than the screen');

  let width = roundHalfUp(screenW * WIDTH_RATIO);
  let height = roundHalfUp(availableH * HEIGHT_RATIO);

  let clamped = false;
  if (width < MIN_WIDTH || width > screenW) {
    width = Math.max(MIN_WIDTH, Math.min(width, screenW));
    clamped = true;
  }
  if (height < MIN_HEIGHT || height > availableH) {
    height = Math.max(MIN_HEIGHT, Math.min(height, availableH));
    clamped = true;
  }

  return {
    screen: { width: screenW, height: screenH },
    taskbar: tb,
    availableHeight: availableH,
    width,
    height,
    x: roundHalfUp((screenW - width) / 2),
    y: roundHalfUp((availableH - height) / 2),
    clamped,
    ratios: { width: WIDTH_RATIO, height: HEIGHT_RATIO },
  };
}

/**
 * 把 width×height 的框适配到给定宽高比。
 * @param {number} width 框宽
 * @param {number} height 框高
 * @param {number} aspect 宽高比 w/h（16/9 ≈ 1.7778）
 * @param {'shrink'|'letterbox'} fit
 */
export function fitAspect(width, height, aspect, fit = 'shrink') {
  if (!(aspect > 0)) throw new Error('aspect must be positive');
  if (!FIT_MODES.includes(fit)) throw new Error(`fit must be one of ${FIT_MODES.join(', ')}`);

  let contentW = width / height > aspect ? roundHalfUp(height * aspect) : width;
  let contentH = width / height > aspect ? height : roundHalfUp(width / aspect);

  // 二次校正：取整后与理想 AR 的像素误差超过 1px 时，按受限的那一边重算另一边
  if (Math.abs(contentW - aspect * contentH) > 1.5) {
    if (contentW >= width) contentH = Math.max(1, roundHalfUp(width / aspect));
    else contentW = Math.max(1, roundHalfUp(contentH * aspect));
  }

  contentW = Math.min(contentW, width);
  contentH = Math.min(contentH, height);

  const offX = Math.floor((width - contentW) / 2);
  const offY = Math.floor((height - contentH) / 2);

  return {
    aspect,
    fit,
    content: { width: contentW, height: contentH },
    offset: { x: offX, y: offY },
    bars: {
      left: offX,
      right: width - contentW - offX,
      top: offY,
      bottom: height - contentH - offY,
    },
    letterboxed: offY > 0,
    pillarboxed: offX > 0,
  };
}

/**
 * 游戏窗口：黄金框 + 宽高比适配。
 * shrink → 返回的 width/height/x/y 是缩小后的窗口；letterbox → 窗口是黄金框本身。
 */
export function goldenGameGeometry({ screenW, screenH, taskbar, aspect = 16 / 9, fit = 'shrink' } = {}) {
  const base = compute(screenW, screenH, taskbar);
  const fitted = fitAspect(base.width, base.height, aspect, fit);
  const out = { ...base, game: fitted };

  if (fit === 'shrink') {
    const { width: cw, height: ch } = fitted.content;
    out.width = cw;
    out.height = ch;
    out.x = base.x + fitted.offset.x;
    out.y = base.y + fitted.offset.y;
    out.content = { width: cw, height: ch };
    out.offset = { x: 0, y: 0 };
  } else {
    out.content = { ...fitted.content };
    out.offset = { ...fitted.offset };
  }
  return out;
}

/** 自检：比例、居中、不压任务栏；游戏模式额外校验画面宽高比。失败抛错，适合放进 CI。 */
export function check(g) {
  const sw = g.screen.width;
  const ah = g.availableHeight;
  const problems = [];

  if (!g.clamped && !g.game) {
    if (g.width !== roundHalfUp(sw * WIDTH_RATIO)) problems.push('width off ratio');
    if (g.height !== roundHalfUp(ah * HEIGHT_RATIO)) problems.push('height off ratio');
  }
  if (g.game) {
    const c = g.game.content;
    // 允许 1px 的取整误差：受框尺寸限制时最优矩形本来就可能差 1 像素
    if (Math.abs(c.width - g.game.aspect * c.height) > 1.5) problems.push('content aspect drift');
  }
  if (g.x < 0 || g.y < 0) problems.push('negative offset');
  if (g.x + g.width > sw) problems.push('overflows horizontally');
  if (g.y + g.height > ah) problems.push('window would be covered by the taskbar');
  if (problems.length) throw new Error(problems.join('; '));
  return g;
}

const SNIPPETS = {
  electron: `const { app, BrowserWindow, screen } = require('electron');
const { goldenGeometry } = require('./golden_geometry.cjs');

app.whenReady().then(() => {
  const g = goldenGeometry();                    // 主屏 + 任务栏，含多屏偏移
  const win = new BrowserWindow({
    width: g.width, height: g.height, x: g.x, y: g.y,
    show: false, backgroundColor: '#111',
    webPreferences: { contextIsolation: true, nodeIntegration: false },
  });
  win.once('ready-to-show', () => win.show());
  win.loadFile('index.html');
});`,
  godot: `# main.gd —— Godot 4：窗口尺寸与设计分辨率分开
extends Node

func _ready() -> void:
    DisplayServer.window_set_size(Vector2i(1574, 885))     # shrink 后 16:9
    DisplayServer.window_set_position(Vector2i(173, 78))
    var w := get_window()
    w.content_scale_size = Vector2i(1574, 885)
    w.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP`,
  tauri: `// src-tauri/src/lib.rs —— 完整版见 references/frameworks.md §6
let scale = monitor.scale_factor();
let size = monitor.size().to_logical::<f64>(scale);
let tb = taskbar_height().unwrap_or(48.0);
let w = ((size.width as f64 * 0.82) + 0.5).floor();
let h = (((size.height as f64 - tb) * 0.87) + 0.5).floor();
window.set_size(LogicalSize::new(w, h))?;`,
  browser: `// 网页/PWA 只能尽力（受浏览器限制），不作为设计阶段默认值来源
function applyGolden() {
  const sw = window.screen.availWidth || window.screen.width;
  const ah = window.screen.availHeight;
  const w = Math.floor(window.screen.width * 0.82 + 0.5);
  const h = Math.floor(ah * 0.87 + 0.5);
  window.resizeTo(w, h);
  window.moveTo((sw - w) / 2, (ah - h) / 2);
}`,
};

function parseAspect(text) {
  if (text.includes(':')) {
    const [a, b] = text.split(':');
    return Number(a) / Number(b);
  }
  return Number(text);
}

function parseArgs(argv) {
  const out = { json: false, framework: null, table: false, screen: null, taskbar: null, aspect: null, fit: 'shrink' };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--json') out.json = true;
    else if (a === '--table') out.table = true;
    else if (a === '--framework') out.framework = argv[++i] ?? null;
    else if (a === '--screen') out.screen = argv[++i] ?? null;
    else if (a === '--taskbar') out.taskbar = Number(argv[++i]);
    else if (a === '--aspect') out.aspect = argv[++i] ?? null;
    else if (a === '--fit') out.fit = argv[++i] ?? 'shrink';
    else if (a === '--help' || a === '-h') out.help = true;
    else throw new Error(`unknown argument: ${a}`);
  }
  return out;
}

function main() {
  let args;
  try {
    args = parseArgs(process.argv.slice(2));
  } catch (err) {
    console.error(err.message);
    process.exit(2);
  }
  if (args.help) {
    console.log('node golden_geometry.mjs --screen 1920x1080 --taskbar 40 [--json] [--framework electron] [--aspect 16:9 --fit shrink|letterbox]');
    return;
  }

  if (args.table) {
    console.log('mode       screen        tb  -> window         @ position');
    for (const [sw, sh, tb] of [[1920, 1080, 40], [2560, 1440, 48], [1366, 768, 40],
                                [2880, 1800, 40], [3440, 1440, 48], [1920, 1200, 40]]) {
      const g = compute(sw, sh, tb);
      console.log(`software   ${sw}x${sh}${' '.repeat(Math.max(0, 9 - `${sw}x${sh}`.length))} ${tb}  -> ${g.width}x${g.height}${' '.repeat(Math.max(0, 15 - `${g.width}x${g.height}`.length))} @ (${g.x},${g.y})`);
      for (const [label, ar] of [['16:9', 16 / 9], ['21:9', 21 / 9], ['4:3', 4 / 3]]) {
        const gg = goldenGameGeometry({ screenW: sw, screenH: sh, taskbar: tb, aspect: ar });
        console.log(`  ${label.padEnd(8)} ${sw}x${sh}${' '.repeat(Math.max(0, 9 - `${sw}x${sh}`.length))} ${tb}  -> ${gg.width}x${gg.height}${' '.repeat(Math.max(0, 15 - `${gg.width}x${gg.height}`.length))} @ (${gg.x},${gg.y})`);
      }
    }
    return;
  }

  let screenW = 1920;
  let screenH = 1080;
  if (args.screen) {
    const m = /^(\d+)x(\d+)$/i.exec(args.screen);
    if (!m) throw new Error('--screen 格式应为 1920x1080');
    screenW = Number(m[1]);
    screenH = Number(m[2]);
  } else {
    console.error('[golden-ui] Node 无法探测屏幕，按 1920x1080 计算；请显式传 --screen');
  }

  let taskbar;
  if (Number.isFinite(args.taskbar)) {
    taskbar = args.taskbar;
  } else {
    taskbar = 40;
    console.error('[golden-ui] 未传 --taskbar，按 40px 假设；请按实际任务栏厚度传值');
  }

  const aspect = args.aspect ? parseAspect(args.aspect) : null;
  const g = check(
    aspect === null
      ? compute(screenW, screenH, taskbar)
      : goldenGameGeometry({ screenW, screenH, taskbar, aspect, fit: args.fit }),
  );

  if (args.json) {
    console.log(JSON.stringify(g, null, 2));
  } else {
    console.log(`screen      ${g.screen.width}x${g.screen.height}`);
    console.log(`taskbar     ${g.taskbar}px   -> available height ${g.availableHeight}px`);
    console.log(`golden box  ${roundHalfUp(g.screen.width * WIDTH_RATIO)}x${roundHalfUp(g.availableHeight * HEIGHT_RATIO)}`);
    if (g.game) {
      console.log(`aspect      ${args.aspect}  fit=${args.fit}`);
      console.log(`content     ${g.content.width}x${g.content.height}  (offset ${g.offset.x},${g.offset.y})`);
      const b = g.game.bars;
      if (g.game.letterboxed || g.game.pillarboxed) {
        console.log(`bars        L${b.left} R${b.right} T${b.top} B${b.bottom}`);
      }
    }
    console.log(`window      ${g.width}x${g.height}`);
    console.log(`position    +${g.x}+${g.y}`);
  }

  if (args.framework) {
    const snippet = SNIPPETS[args.framework];
    if (!snippet) throw new Error(`unknown framework: ${args.framework} (have: ${Object.keys(SNIPPETS).join(', ')})`);
    console.log(`\n${snippet}`);
  }
}

const isEntryPoint = (() => {
  const entry = process.argv[1];
  if (!entry) return false;
  try {
    return import.meta.url === new URL(`file://${entry.replace(/\\/g, '/')}`).href;
  } catch {
    return false;
  }
})();

if (isEntryPoint) {
  main();
}
