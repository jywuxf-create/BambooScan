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
