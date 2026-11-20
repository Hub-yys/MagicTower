/**
 * DesignGoldenUI —— Electron 用的 CommonJS 版几何计算（软件窗口 + 游戏窗口）。
 *
 * 放在 Electron 主进程目录（如 src/main/golden_geometry.cjs），直接 require。
 *
 *   const { goldenGeometry, goldenGameGeometry } = require('./golden_geometry.cjs');
 *   const g = goldenGeometry();                                   // 主屏 + 任务栏
 *   new BrowserWindow({ width: g.width, height: g.height, x: g.x, y: g.y });
 *
 *   const gg = goldenGameGeometry(aspect: 16/9, fit: 'shrink');   // 游戏窗口
 */

const { screen } = require('electron');

const WIDTH_RATIO = 0.82;
const HEIGHT_RATIO = 0.87;
const MIN_WIDTH = 320;
const MIN_HEIGHT = 240;
const FIT_MODES = ['shrink', 'letterbox'];

function roundHalfUp(value) {
  return Math.floor(value + 0.5);
}

function compute(screenW, screenH, taskbar = 0) {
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

function fitAspect(width, height, aspect, fit = 'shrink') {
  if (!(aspect > 0)) throw new Error('aspect must be positive');
  if (!FIT_MODES.includes(fit)) throw new Error(`fit must be one of ${FIT_MODES.join(', ')}`);

  let contentW = width / height > aspect ? roundHalfUp(height * aspect) : width;
  let contentH = width / height > aspect ? height : roundHalfUp(width / aspect);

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
 * @param {{ display?: Electron.Display }} [opts] 指定屏幕，默认 primary
 */
function goldenGeometry(opts = {}) {
  const display = opts.display ?? screen.getPrimaryDisplay();
  const taskbar = Math.max(0, display.size.height - display.workAreaSize.height);
  const g = compute(display.size.width, display.size.height, taskbar);
  // 副屏：返回全局坐标，BrowserWindow 的 x/y 是跨屏绝对坐标
  return {
    ...g,
    x: g.x + display.bounds.x,
    y: g.y + display.bounds.y,
    ratios: { width: WIDTH_RATIO, height: HEIGHT_RATIO },
  };
}

/**
 * 游戏窗口（Electron 里跑的网页游戏）。
 * @param {{ aspect?: number, fit?: 'shrink'|'letterbox', display?: Electron.Display }} [opts]
 */
function goldenGameGeometry(opts = {}) {
  const { aspect = 16 / 9, fit = 'shrink' } = opts;
  const base = goldenGeometry(opts);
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

module.exports = {
  compute,
  fitAspect,
  goldenGeometry,
  goldenGameGeometry,
  roundHalfUp,
  WIDTH_RATIO,
  HEIGHT_RATIO,
};
