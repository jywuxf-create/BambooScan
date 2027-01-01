/**
 * 图像核心算法（与桌面版 uGeometry/uCorrector、Flutter 版 perspective.dart 对应）
 * 输入输出均为 RGBA_8888 字节缓冲。
 */

export interface Pt {
  x: number;
  y: number;
}

export interface WarpResult {
  rgba: Uint8Array;
  width: number;
  height: number;
}

function pt(x: number, y: number): Pt {
  const p: Pt = { x: x, y: y };
  return p;
}

/** 8x8 线性方程组求解（部分主元高斯消元），由 4 组点对求单应，返回 9 元素行主序矩阵 */
function solveHomography(src: Pt[], dst: Pt[]): Float64Array {
  const a = new Float64Array(8 * 9);
  for (let i = 0; i < 4; i++) {
    const x = src[i].x, y = src[i].y;
    const u = dst[i].x, v = dst[i].y;
    const r1 = i * 18;
    const r2 = r1 + 9;
    a[r1] = x; a[r1 + 1] = y; a[r1 + 2] = 1;
    a[r1 + 3] = 0; a[r1 + 4] = 0; a[r1 + 5] = 0;
    a[r1 + 6] = -u * x; a[r1 + 7] = -u * y; a[r1 + 8] = u;
    a[r2] = 0; a[r2 + 1] = 0; a[r2 + 2] = 0;
    a[r2 + 3] = x; a[r2 + 4] = y; a[r2 + 5] = 1;
    a[r2 + 6] = -v * x; a[r2 + 7] = -v * y; a[r2 + 8] = v;
  }
  for (let col = 0; col < 8; col++) {
    let piv = col;
    for (let r = col + 1; r < 8; r++) {
      if (Math.abs(a[r * 9 + col]) > Math.abs(a[piv * 9 + col])) {
        piv = r;
      }
    }
    if (Math.abs(a[piv * 9 + col]) < 1e-10) {
      continue;
    }
    if (piv !== col) {
      for (let c = 0; c < 9; c++) {
        const t = a[col * 9 + c];
        a[col * 9 + c] = a[piv * 9 + c];
        a[piv * 9 + c] = t;
      }
    }
    for (let r = 0; r < 8; r++) {
      if (r === col) {
        continue;
      }
      const f = a[r * 9 + col] / a[col * 9 + col];
      if (f === 0) {
        continue;
      }
      for (let c = col; c < 9; c++) {
        a[r * 9 + c] -= f * a[col * 9 + c];
      }
    }
  }
  const h = new Float64Array(9);
  for (let i = 0; i < 8; i++) {
    const diag = Math.abs(a[i * 9 + i]) > 1e-10 ? a[i * 9 + i] : 1;
    h[i] = a[i * 9 + 8] / diag;
  }
  h[8] = 1;
  return h;
}

function applyH(h: Float64Array, x: number, y: number): Pt {
  const w = h[6] * x + h[7] * y + h[8];
  return pt((h[0] * x + h[1] * y + h[2]) / w, (h[3] * x + h[4] * y + h[5]) / w);
}

/** Otsu 阈值 */
function otsuThreshold(gray: Uint8Array): number {
  const hist = new Array<number>(256);
  for (let i = 0; i < 256; i++) {
    hist[i] = 0;
  }
  for (let i = 0; i < gray.length; i++) {
    hist[gray[i]]++;
  }
  const total = gray.length;
  let sum = 0;
  for (let i = 0; i < 256; i++) {
    sum += i * hist[i];
  }
  let sumB = 0;
  let wB = 0;
  let best = 0;
  let threshold = 128;
  for (let i = 0; i < 256; i++) {
    wB += hist[i];
    if (wB === 0) {
      continue;
    }
    const wF = total - wB;
    if (wF === 0) {
      break;
    }
    sumB += i * hist[i];
    const mB = sumB / wB;
    const mF = (sum - sumB) / wF;
    const between = wB * wF * (mB - mF) * (mB - mF);
    if (between > best) {
      best = between;
      threshold = i;
    }
  }
  return threshold;
}

function toGrayscale(rgba: Uint8Array, w: number, h: number): Uint8Array {
  const g = new Uint8Array(w * h);
  for (let i = 0; i < g.length; i++) {
    const o = i * 4;
    g[i] = Math.round(rgba[o] * 0.299 + rgba[o + 1] * 0.587 + rgba[o + 2] * 0.114);
  }
  return g;
}

/** 自动四角检测（Otsu + 极值点，保守策略，不可靠时返回 null） */
export function detectCorners(rgba: Uint8Array, w: number, h: number): Pt[] | null {
  const scale = Math.min(1.0, 240 / Math.max(w, h));
  const dw = Math.max(8, Math.round(w * scale));
  const dh = Math.max(8, Math.round(h * scale));
  const small = new Uint8Array(dw * dh * 4);
  for (let y = 0; y < dh; y++) {
    const sy = Math.min(h - 1, Math.floor(y / scale));
    for (let x = 0; x < dw; x++) {
      const sx = Math.min(w - 1, Math.floor(x / scale));
      const s = (sy * w + sx) * 4;
      const d = (y * dw + x) * 4;
      small[d] = rgba[s];
      small[d + 1] = rgba[s + 1];
      small[d + 2] = rgba[s + 2];
      small[d + 3] = 255;
    }
  }
  const gray = toGrayscale(small, dw, dh);
  const th = otsuThreshold(gray);
  let borderSum = 0;
  let borderN = 0;
  let centerSum = 0;
  let centerN = 0;
  for (let y = 0; y < dh; y++) {
    for (let x = 0; x < dw; x++) {
      const g = gray[y * dw + x];
      const isBorder = x < 3 || y < 3 || x >= dw - 3 || y >= dh - 3;
      if (isBorder) {
        borderSum += g;
        borderN++;
      } else {
        centerSum += g;
        centerN++;
      }
    }
  }
  const paperBright = (centerSum / Math.max(1, centerN)) >= (borderSum / Math.max(1, borderN));
  let tl: Pt | null = null;
  let tr: Pt | null = null;
  let br: Pt | null = null;
  let bl: Pt | null = null;
  let bestTL = 1e18;
  let bestTR = -1e18;
  let bestBR = 1e18;
  let bestBL = -1e18;
  for (let y = 0; y < dh; y++) {
    for (let x = 0; x < dw; x++) {
      const g = gray[y * dw + x];
      const isPaper = paperBright ? g >= th : g <= th;
      if (!isPaper) {
        continue;
      }
      const s = x + y;
      const d = x - y;
      if (s < bestTL) {
        bestTL = s;
        tl = pt(x, y);
      }
      if (s > bestBR) {
        bestBR = s;
        br = pt(x, y);
      }
      if (d > bestTR) {
        bestTR = d;
        tr = pt(x, y);
      }
      if (d < bestBL) {
        bestBL = d;
        bl = pt(x, y);
      }
    }
  }
  if (tl === null || tr === null || br === null || bl === null) {
    return null;
  }
  const margin = 0.02;
  const edge = (p: Pt): boolean => {
    return p.x < dw * margin || p.y < dh * margin ||
      p.x > dw * (1 - margin) || p.y > dh * (1 - margin);
  };
  if (edge(tl) && edge(tr) && edge(br) && edge(bl)) {
    return null;
  }
  const out: Pt[] = [
    pt(tl.x / scale, tl.y / scale),
    pt(tr.x / scale, tr.y / scale),
    pt(br.x / scale, br.y / scale),
    pt(bl.x / scale, bl.y / scale)
  ];
  return out;
}

/** 透视拉正：四角 [TL,TR,BR,BL] 重采样为矩形 */
export function warpPerspective(rgba: Uint8Array, w: number, h: number,
  quad: Pt[], outW: number, outH: number): WarpResult {
  const dstRect: Pt[] = [pt(0, 0), pt(outW, 0), pt(outW, outH), pt(0, outH)];
  const inv = solveHomography(dstRect, quad);
  const out = new Uint8Array(outW * outH * 4);
  for (let y = 0; y < outH; y++) {
    for (let x = 0; x < outW; x++) {
      const s = applyH(inv, x, y);
      const sx = s.x;
      const sy = s.y;
      const o = (y * outW + x) * 4;
      if (sx < -1 || sy < -1 || sx > w || sy > h) {
        out[o] = 255;
        out[o + 1] = 255;
        out[o + 2] = 255;
        out[o + 3] = 255;
        continue;
      }
      const x0 = Math.min(w - 1, Math.max(0, Math.floor(sx)));
      const y0 = Math.min(h - 1, Math.max(0, Math.floor(sy)));
      const x1 = Math.min(x0 + 1, w - 1);
      const y1 = Math.min(y0 + 1, h - 1);
      const fx = Math.min(1.0, Math.max(0.0, sx - x0));
      const fy = Math.min(1.0, Math.max(0.0, sy - y0));
      for (let c = 0; c < 3; c++) {
        const p00 = rgba[(y0 * w + x0) * 4 + c];
        const p10 = rgba[(y0 * w + x1) * 4 + c];
        const p01 = rgba[(y1 * w + x0) * 4 + c];
        const p11 = rgba[(y1 * w + x1) * 4 + c];
        const v = p00 * (1 - fx) * (1 - fy) + p10 * fx * (1 - fy) +
          p01 * (1 - fx) * fy + p11 * fx * fy;
        out[o + c] = Math.max(0, Math.min(255, Math.round(v)));
      }
      out[o + 3] = 255;
    }
  }
  const result: WarpResult = { rgba: out, width: outW, height: outH };
  return result;
}

/** 顺时针旋转 90°（times 次） */
export function rotate90(rgba: Uint8Array, w: number, h: number, times: number): WarpResult {
  let cur = rgba;
  let cw = w;
  let ch = h;
  const n = ((times % 4) + 4) % 4;
  for (let t = 0; t < n; t++) {
    const out = new Uint8Array(cw * ch * 4);
    const nw = ch;
    const nh = cw;
    for (let y = 0; y < ch; y++) {
      for (let x = 0; x < cw; x++) {
        const s = (y * cw + x) * 4;
        const dx = ch - 1 - y;
        const dy = x;
        const d = (dy * nw + dx) * 4;
        out[d] = cur[s];
        out[d + 1] = cur[s + 1];
        out[d + 2] = cur[s + 2];
        out[d + 3] = 255;
      }
    }
    cur = out;
    cw = nw;
    ch = nh;
  }
  const result: WarpResult = { rgba: cur, width: cw, height: ch };
  return result;
}

/** 图像增强：自动色阶（1%~99% 分位）+ 去饱和 */
export function enhance(rgba: Uint8Array, w: number, h: number): Uint8Array {
  const gray = toGrayscale(rgba, w, h);
  const hist = new Array<number>(256);
  for (let i = 0; i < 256; i++) {
    hist[i] = 0;
  }
  for (let i = 0; i < gray.length; i++) {
    hist[gray[i]]++;
  }
  const total = gray.length;
  const loN = Math.max(1, Math.round(total * 0.01));
  const hiN = Math.round(total * 0.99);
  let acc = 0;
  let lo = 0;
  let hi = 255;
  for (let i = 0; i < 256; i++) {
    acc += hist[i];
    if (acc >= loN) {
      lo = i;
      break;
    }
  }
  acc = 0;
  for (let i = 0; i < 256; i++) {
    acc += hist[i];
    if (acc >= hiN) {
      hi = i;
      break;
    }
  }
  if (hi - lo < 8) {
    lo = 0;
    hi = 255;
  }
  const range = hi - lo;
  const out = new Uint8Array(rgba.length);
  const sat = 0.15;
  for (let i = 0; i < gray.length; i++) {
    const o = i * 4;
    let g = (gray[i] - lo) / range;
    if (g < 0) {
      g = 0;
    }
    if (g > 1) {
      g = 1;
    }
    g = g * 255;
    for (let c = 0; c < 3; c++) {
      const v = rgba[o + c] * sat + g * (1 - sat);
      out[o + c] = Math.max(0, Math.min(255, Math.round(v)));
    }
    out[o + 3] = 255;
  }
  return out;
}

/** 黑白文档模式：Otsu 全局阈值二值化 */
export function binarize(rgba: Uint8Array, w: number, h: number): Uint8Array {
  const gray = toGrayscale(rgba, w, h);
  const t = otsuThreshold(gray);
  const out = new Uint8Array(rgba.length);
  for (let i = 0; i < gray.length; i++) {
    const v = gray[i] <= t ? 0 : 255;
    const o = i * 4;
    out[o] = v;
    out[o + 1] = v;
    out[o + 2] = v;
    out[o + 3] = 255;
  }
  return out;
}

/** 灰度模式：保留灰阶层次，不做二值化 */
export function grayscaleRgba(rgba: Uint8Array, w: number, h: number): Uint8Array {
  const gray = toGrayscale(rgba, w, h);
  const out = new Uint8Array(rgba.length);
  for (let i = 0; i < gray.length; i++) {
    const v = gray[i];
    const o = i * 4;
    out[o] = v;
    out[o + 1] = v;
    out[o + 2] = v;
    out[o + 3] = 255;
  }
  return out;
}

/** 亮度/对比度调整（brightness -255..255, contrast 0..2，1 为不变） */
export function adjustBrightnessContrast(rgba: Uint8Array, w: number, h: number,
  brightness: number, contrast: number): Uint8Array {
  const out = new Uint8Array(rgba.length);
  for (let i = 0; i < out.length; i += 4) {
    for (let c = 0; c < 3; c++) {
      const v = (out[i + c] - 128) * contrast + 128 + brightness;
      out[i + c] = Math.round(Math.min(255, Math.max(0, v)));
    }
  }
  return out;
}

/** 柔和模式：压低对比度并轻微提亮 */
export function soften(rgba: Uint8Array, w: number, h: number): Uint8Array {
  return adjustBrightnessContrast(rgba, w, h, 14, 0.78);
}

/** 增亮模式：轻微提亮并保持对比 */
export function brighten(rgba: Uint8Array, w: number, h: number): Uint8Array {
  return adjustBrightnessContrast(rgba, w, h, 22, 1.05);
}

// ===== 桌面版工作台同款：校直 / 展平 / 去背景 / 去阴影 / 一键处理 / 批注 =====

/** 缩小灰度结果 */
interface SmallGray {
  data: Uint8Array;
  w: number;
  h: number;
}

/** 一键处理结果 */
export interface ProcResult {
  rgba: Uint8Array;
  w: number;
  h: number;
}

function downGray(rgba: Uint8Array, w: number, h: number, maxW: number): SmallGray {
  const scale = w > maxW ? maxW / w : 1.0;
  const dw = Math.max(16, Math.round(w * scale));
  const dh = Math.max(16, Math.round(h * scale));
  const out = new Uint8Array(dw * dh);
  for (let y = 0; y < dh; y++) {
    const sy = Math.min(h - 1, Math.round(y / scale));
    for (let x = 0; x < dw; x++) {
      const sx = Math.min(w - 1, Math.round(x / scale));
      const o = (sy * w + sx) * 4;
      out[y * dw + x] = (rgba[o] * 299 + rgba[o + 1] * 587 + rgba[o + 2] * 114) / 1000 | 0;
    }
  }
  return { data: out, w: dw, h: dh };
}

/** 行投影法估计文字行倾斜角（±10°，对应桌面 pc_estimate_skew） */
export function estimateSkewAngle(rgba: Uint8Array, w: number, h: number): number {
  const g = downGray(rgba, w, h, 180);
  const gw = g.w, gh = g.h;
  const dark = new Float64Array(gw * gh);
  for (let i = 0; i < dark.length; i++) {
    dark[i] = 255.0 - g.data[i];
  }
  let best = 0.0, bestScore = -1.0;
  for (let a = -10.0; a <= 10.0001; a += 0.25) {
    const t = Math.tan(a * Math.PI / 180);
    const profile = new Float64Array(gh + 8);
    for (let y = 0; y < gh; y++) {
      const row = y * gw;
      for (let x = 0; x < gw; x++) {
        let yy = y + Math.round(x * t);
        yy = Math.max(0, Math.min(gh + 7, yy));
        profile[yy] += dark[row + x];
      }
    }
    let score = 0.0;
    for (let y = 1; y < profile.length; y++) {
      const d = profile[y] - profile[y - 1];
      score += d * d;
    }
    if (score > bestScore) {
      bestScore = score;
      best = a;
    }
  }
  return best;
}

/** 按角度旋转校直（绕中心反向重采样，空白填白） */
export function deskew(rgba: Uint8Array, w: number, h: number, angleDeg: number): Uint8Array {
  if (Math.abs(angleDeg) < 0.1) {
    return rgba.slice();
  }
  const rad = angleDeg * Math.PI / 180;
  const cos = Math.cos(rad), sin = Math.sin(rad);
  const cx = (w - 1) / 2, cy = (h - 1) / 2;
  const out = new Uint8Array(rgba.length);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const dx = x - cx, dy = y - cy;
      const sx = cos * dx + sin * dy + cx;
      const sy = -sin * dx + cos * dy + cy;
      const o = (y * w + x) * 4;
      if (sx < 0 || sy < 0 || sx >= w - 1 || sy >= h - 1) {
        out[o] = 255; out[o + 1] = 255; out[o + 2] = 255; out[o + 3] = 255;
        continue;
      }
      const x0 = Math.floor(sx), y0 = Math.floor(sy);
      const fx = sx - x0, fy = sy - y0;
      for (let c = 0; c < 3; c++) {
        const v = rgba[(y0 * w + x0) * 4 + c] * (1 - fx) * (1 - fy) +
          rgba[(y0 * w + x0 + 1) * 4 + c] * fx * (1 - fy) +
          rgba[((y0 + 1) * w + x0) * 4 + c] * (1 - fx) * fy +
          rgba[((y0 + 1) * w + x0 + 1) * 4 + c] * fx * fy;
        out[o + c] = Math.round(Math.min(255, Math.max(0, v)));
      }
      out[o + 3] = 255;
    }
  }
  return out;
}

/** 纸张展平：竖条带行剖面互相关，消除文字行弯曲 */
export function dewarpFlat(rgba: Uint8Array, w: number, h: number): Uint8Array {
  const g = downGray(rgba, w, h, 480);
  const gw = g.w, gh = g.h;
  const strips = 10;
  const stripW = Math.floor(gw / strips);
  if (stripW < 8) {
    return rgba.slice();
  }
  const profiles: Float64Array[] = [];
  for (let s = 0; s < strips; s++) {
    const p = new Float64Array(gh);
    const x0 = s * stripW;
    for (let y = 0; y < gh; y++) {
      let sum = 0.0;
      for (let x = x0; x < x0 + stripW; x++) {
        sum += 255.0 - g.data[y * gw + x];
      }
      p[y] = sum;
    }
    profiles.push(p);
  }
  const mid = profiles[Math.floor(strips / 2)];
  const search = Math.max(2, Math.floor(gh / 10));
  const dy = new Float64Array(strips);
  for (let s = 0; s < strips; s++) {
    if (s === Math.floor(strips / 2)) {
      continue;
    }
    const p = profiles[s];
    let bestShift = 0, bestCost = Number.MAX_VALUE;
    for (let d = -search; d <= search; d++) {
      let cost = 0.0;
      for (let y = 0; y < gh; y++) {
        const yy = Math.max(0, Math.min(gh - 1, y + d));
        cost += Math.abs(p[yy] - mid[y]);
      }
      if (cost < bestCost) {
        bestCost = cost;
        bestShift = d;
      }
    }
    dy[s] = bestShift;
  }
  const dySm = new Float64Array(strips);
  for (let s = 0; s < strips; s++) {
    let sum = 0.0;
    for (let k = -1; k <= 1; k++) {
      const i = Math.max(0, Math.min(strips - 1, s + k));
      sum += dy[i];
    }
    dySm[s] = sum / 3;
  }
  const out = new Uint8Array(rgba.length);
  for (let x = 0; x < w; x++) {
    const u = Math.max(0, Math.min(strips - 1.001, x / w * strips - 0.5));
    const s0 = Math.floor(u);
    const f = u - s0;
    const d = Math.round((dySm[s0] * (1 - f) + dySm[s0 + 1] * f) * w / gw);
    for (let y = 0; y < h; y++) {
      const sy = y - d;
      const o = (y * w + x) * 4;
      if (sy < 0 || sy >= h) {
        out[o] = 255; out[o + 1] = 255; out[o + 2] = 255; out[o + 3] = 255;
        continue;
      }
      const so = (sy * w + x) * 4;
      out[o] = rgba[so];
      out[o + 1] = rgba[so + 1];
      out[o + 2] = rgba[so + 2];
      out[o + 3] = 255;
    }
  }
  return out;
}

/** 去四边背景：检测纸张四角，纸外填白；未检出返回 null（corners 为像素坐标） */
export function removeBackgroundEdges(rgba: Uint8Array, w: number, h: number): Uint8Array | null {
  const c = detectCorners(rgba, w, h);
  if (c === null) {
    return null;
  }
  const out = rgba.slice();
  const px = c.slice();
  const inside = (x: number, y: number): boolean => {
    for (let i = 0; i < 4; i++) {
      const a = px[i], b = px[(i + 1) % 4];
      const cross = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x);
      if (cross < 0) {
        return false;
      }
    }
    return true;
  };
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      if (!inside(x + 0.5, y + 0.5)) {
        const o = (y * w + x) * 4;
        out[o] = 255; out[o + 1] = 255; out[o + 2] = 255; out[o + 3] = 255;
      }
    }
  }
  return out;
}

/** 去阴影：积分图大核模糊估计背景 + 除法归一化（strength 0..100） */
export function removeShadow(rgba: Uint8Array, w: number, h: number, strength: number): Uint8Array {
  if (strength <= 0) {
    return rgba.slice();
  }
  const g = downGray(rgba, w, h, 512);
  const gw = g.w, gh = g.h;
  const radius = Math.max(8, Math.floor(gw / 6));
  const integral = new Float64Array((gw + 1) * (gh + 1));
  for (let y = 0; y < gh; y++) {
    let rowSum = 0.0;
    for (let x = 0; x < gw; x++) {
      rowSum += g.data[y * gw + x];
      integral[(y + 1) * (gw + 1) + x + 1] = integral[y * (gw + 1) + x + 1] + rowSum;
    }
  }
  const areaAvg = (x0: number, y0: number, x1: number, y1: number): number => {
    x0 = Math.max(0, Math.min(gw, x0)); x1 = Math.max(0, Math.min(gw, x1));
    y0 = Math.max(0, Math.min(gh, y0)); y1 = Math.max(0, Math.min(gh, y1));
    const area = Math.max(1, (x1 - x0) * (y1 - y0));
    const s = integral[y1 * (gw + 1) + x1] - integral[y0 * (gw + 1) + x1] -
      integral[y1 * (gw + 1) + x0] + integral[y0 * (gw + 1) + x0];
    return s / area;
  };
  const t = strength / 100.0;
  const out = rgba.slice();
  const sx = w / gw, sy = h / gh;
  for (let y = 0; y < h; y++) {
    const gy = Math.floor(y / sy);
    for (let x = 0; x < w; x++) {
      const gx = Math.floor(x / sx);
      const bg = areaAvg(gx - radius, gy - radius, gx + radius, gy + radius);
      if (bg < 8) {
        continue;
      }
      const gain = 242.0 / bg;
      const o = (y * w + x) * 4;
      for (let c = 0; c < 3; c++) {
        const corrected = rgba[o + c] * gain;
        out[o + c] = Math.round(Math.min(255, Math.max(0,
          rgba[o + c] * (1 - t) + corrected * t)));
      }
    }
  }
  return out;
}

/** 一键处理：检测四角 → 透视拉正 → 旋转校直 → 增强（对应桌面 BtnAutoFixClick） */
export function autoFixPage(rgba: Uint8Array, w: number, h: number): ProcResult | null {
  const c = detectCorners(rgba, w, h);
  if (c === null) {
    return null;
  }
  const dist = (a: Pt, b: Pt): number =>
    Math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));
  const outW = Math.max(64, Math.min(5000, Math.round((dist(c[0], c[1]) + dist(c[3], c[2])) / 2)));
  const outH = Math.max(64, Math.min(5000, Math.round((dist(c[0], c[3]) + dist(c[1], c[2])) / 2)));
  let cur = warpPerspective(rgba, w, h, c, outW, outH).rgba;
  const angle = estimateSkewAngle(cur, outW, outH);
  if (Math.abs(angle) >= 0.3) {
    cur = deskew(cur, outW, outH, angle);
  }
  cur = enhance(cur, outW, outH);
  return { rgba: cur, w: outW, h: outH };
}

/** 批注颜色索引：0=黑 1=红 2=蓝 3=绿 4=橙 */
const ANNO_COLORS: number[][] = [
  [0, 0, 0], [213, 45, 45], [37, 99, 235], [22, 138, 79], [240, 138, 30]
];

function annoSetPx(rgba: Uint8Array, w: number, h: number,
  x: number, y: number, col: number[]): void {
  if (x < 0 || y < 0 || x >= w || y >= h) {
    return;
  }
  const o = (y * w + x) * 4;
  rgba[o] = col[0];
  rgba[o + 1] = col[1];
  rgba[o + 2] = col[2];
}

function annoFillDisk(rgba: Uint8Array, w: number, h: number,
  cx: number, cy: number, r: number, col: number[]): void {
  for (let y = cy - r; y <= cy + r; y++) {
    for (let x = cx - r; x <= cx + r; x++) {
      if ((x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r) {
        annoSetPx(rgba, w, h, x, y, col);
      }
    }
  }
}

/** 粗线段（圆头），arrow 为 1 时终点画箭头 */
export function drawAnnoLine(rgba: Uint8Array, w: number, h: number,
  x1: number, y1: number, x2: number, y2: number,
  colorIdx: number, lineWidth: number, arrow: boolean): void {
  const col = ANNO_COLORS[Math.max(0, Math.min(ANNO_COLORS.length - 1, colorIdx))];
  const r = Math.max(1, Math.floor(lineWidth / 2));
  const steps = Math.max(1, Math.max(Math.abs(x2 - x1), Math.abs(y2 - y1)));
  for (let i = 0; i <= steps; i++) {
    const t = i / steps;
    annoFillDisk(rgba, w, h, Math.round(x1 + (x2 - x1) * t),
      Math.round(y1 + (y2 - y1) * t), r, col);
  }
  if (arrow) {
    const ang = Math.atan2(y2 - y1, x2 - x1);
    const len = 18.0;
    const offs: number[] = [2.6, -2.6];
    for (const off of offs) {
      const ex = Math.round(x2 - Math.cos(ang + off) * len);
      const ey = Math.round(y2 - Math.sin(ang + off) * len);
      const sub = Math.max(1, Math.max(Math.abs(ex - x2), Math.abs(ey - y2)));
      for (let i = 0; i <= sub; i++) {
        const t = i / sub;
        annoFillDisk(rgba, w, h, Math.round(x2 + (ex - x2) * t),
          Math.round(y2 + (ey - y2) * t), r, col);
      }
    }
  }
}

/** 矩形边框 */
export function drawAnnoRect(rgba: Uint8Array, w: number, h: number,
  x1: number, y1: number, x2: number, y2: number,
  colorIdx: number, lineWidth: number): void {
  drawAnnoLine(rgba, w, h, x1, y1, x2, y1, colorIdx, lineWidth, false);
  drawAnnoLine(rgba, w, h, x2, y1, x2, y2, colorIdx, lineWidth, false);
  drawAnnoLine(rgba, w, h, x2, y2, x1, y2, colorIdx, lineWidth, false);
  drawAnnoLine(rgba, w, h, x1, y2, x1, y1, colorIdx, lineWidth, false);
}

/** 椭圆边框 */
export function drawAnnoEllipse(rgba: Uint8Array, w: number, h: number,
  x1: number, y1: number, x2: number, y2: number,
  colorIdx: number, lineWidth: number): void {
  const cx = (x1 + x2) / 2, cy = (y1 + y2) / 2;
  const rx = Math.max(2, Math.abs(x2 - x1) / 2);
  const ry = Math.max(2, Math.abs(y2 - y1) / 2);
  const r = Math.max(1, Math.floor(lineWidth / 2));
  const steps = Math.max(24, Math.min(2000, Math.round(Math.max(rx, ry) * 4)));
  let prevX = Math.round(cx + rx), prevY = Math.round(cy);
  for (let i = 1; i <= steps; i++) {
    const a = i / steps * 2 * Math.PI;
    const x = Math.round(cx + Math.cos(a) * rx);
    const y = Math.round(cy + Math.sin(a) * ry);
    drawAnnoLine(rgba, w, h, prevX, prevY, x, y, colorIdx, Math.max(1, r * 2), false);
    prevX = x;
    prevY = y;
  }
}

/** 自由线（折线） */
export function drawAnnoFreehand(rgba: Uint8Array, w: number, h: number,
  pts: Pt[], colorIdx: number, lineWidth: number): void {
  if (pts.length === 0) {
    return;
  }
  if (pts.length === 1) {
    const col = ANNO_COLORS[Math.max(0, Math.min(ANNO_COLORS.length - 1, colorIdx))];
    annoFillDisk(rgba, w, h, Math.round(pts[0].x), Math.round(pts[0].y),
      Math.max(1, Math.floor(lineWidth / 2)), col);
    return;
  }
  for (let i = 1; i < pts.length; i++) {
    drawAnnoLine(rgba, w, h, Math.round(pts[i - 1].x), Math.round(pts[i - 1].y),
      Math.round(pts[i].x), Math.round(pts[i].y), colorIdx, lineWidth, false);
  }
}
