/**
 * 印章/图片盖章：白底转透明、自动裁剪，再双线性缩放到页面并叠加。
 */

export interface SealImage {
  width: number;
  height: number;
  rgba: Uint8Array;
}

/** 把白底图片转成透明底印章并裁掉四周空白；全白返回 null */
export function prepareSeal(src: Uint8Array, w: number, h: number): SealImage | null {
  if (w <= 0 || h <= 0) {
    return null;
  }
  const alpha = new Uint8Array(w * h);
  let minX = w;
  let minY = h;
  let maxX = -1;
  let maxY = -1;
  for (let y = 0; y < h; y++) {
    const row = y * w;
    for (let x = 0; x < w; x++) {
      const i = row + x;
      const r = src[i * 4];
      const g = src[i * 4 + 1];
      const b = src[i * 4 + 2];
      const lum = Math.floor((r * 299 + g * 587 + b * 114) / 1000);
      let a = Math.round((255 - lum) * 1.5);
      if (a > 255) {
        a = 255;
      }
      if (a < 12) {
        a = 0;
      } else {
        if (x < minX) {
          minX = x;
        }
        if (x > maxX) {
          maxX = x;
        }
        if (y < minY) {
          minY = y;
        }
        if (y > maxY) {
          maxY = y;
        }
      }
      alpha[i] = a;
    }
  }
  if (maxX < 0) {
    return null;
  }
  const pad = 2;
  minX = Math.max(0, minX - pad);
  minY = Math.max(0, minY - pad);
  maxX = Math.min(w - 1, maxX + pad);
  maxY = Math.min(h - 1, maxY + pad);
  const cw = maxX - minX + 1;
  const ch = maxY - minY + 1;
  const limit = 1200;
  const scale = Math.min(1.0, limit / Math.max(cw, ch));
  const ow = Math.max(1, Math.round(cw * scale));
  const oh = Math.max(1, Math.round(ch * scale));
  const out = new Uint8Array(ow * oh * 4);
  for (let y = 0; y < oh; y++) {
    const sy = Math.min(ch - 1, Math.floor(y / scale));
    for (let x = 0; x < ow; x++) {
      const sx = Math.min(cw - 1, Math.floor(x / scale));
      const si = (sy + minY) * w + (sx + minX);
      const a = alpha[si];
      if (a === 0) {
        continue;
      }
      const di = (y * ow + x) * 4;
      out[di] = src[si * 4];
      out[di + 1] = src[si * 4 + 1];
      out[di + 2] = src[si * 4 + 2];
      out[di + 3] = a;
    }
  }
  const img: SealImage = { width: ow, height: oh, rgba: out };
  return img;
}

/** 把印章叠加到页面 RGBA 上；cx/cy 为印章中心归一化位置，widthFrac 为宽度占页面比例 */
export function compositeSeal(page: Uint8Array, pw: number, ph: number,
  seal: SealImage, cx: number, cy: number, widthFrac: number): Uint8Array {
  const out = new Uint8Array(page.length);
  out.set(page);
  const targetW = Math.max(16, Math.round(pw * widthFrac));
  const targetH = Math.max(16, Math.round(targetW * seal.height / seal.width));
  const left = Math.round(cx * pw - targetW / 2);
  const top = Math.round(cy * ph - targetH / 2);
  for (let y = 0; y < targetH; y++) {
    const dy = top + y;
    if (dy < 0 || dy >= ph) {
      continue;
    }
    const fy = (y + 0.5) * seal.height / targetH - 0.5;
    const y0 = Math.max(0, Math.min(seal.height - 1, Math.floor(fy)));
    const y1 = Math.min(seal.height - 1, y0 + 1);
    const wy = Math.max(0, Math.min(1, fy - y0));
    for (let x = 0; x < targetW; x++) {
      const dx = left + x;
      if (dx < 0 || dx >= pw) {
        continue;
      }
      const fx = (x + 0.5) * seal.width / targetW - 0.5;
      const x0 = Math.max(0, Math.min(seal.width - 1, Math.floor(fx)));
      const x1 = Math.min(seal.width - 1, x0 + 1);
      const wx = Math.max(0, Math.min(1, fx - x0));
      const i00 = (y0 * seal.width + x0) * 4;
      const i10 = (y0 * seal.width + x1) * 4;
      const i01 = (y1 * seal.width + x0) * 4;
      const i11 = (y1 * seal.width + x1) * 4;
      const w00 = (1 - wx) * (1 - wy);
      const w10 = wx * (1 - wy);
      const w01 = (1 - wx) * wy;
      const w11 = wx * wy;
      const sa = seal.rgba[i00 + 3] * w00 + seal.rgba[i10 + 3] * w10 +
        seal.rgba[i01 + 3] * w01 + seal.rgba[i11 + 3] * w11;
      if (sa < 2) {
        continue;
      }
      const sr = seal.rgba[i00] * w00 + seal.rgba[i10] * w10 +
        seal.rgba[i01] * w01 + seal.rgba[i11] * w11;
      const sg = seal.rgba[i00 + 1] * w00 + seal.rgba[i10 + 1] * w10 +
        seal.rgba[i01 + 1] * w01 + seal.rgba[i11 + 1] * w11;
      const sb = seal.rgba[i00 + 2] * w00 + seal.rgba[i10 + 2] * w10 +
        seal.rgba[i01 + 2] * w01 + seal.rgba[i11 + 2] * w11;
      const a = Math.max(0, Math.min(1, sa / 255.0));
      const di = (dy * pw + dx) * 4;
      out[di] = Math.max(0, Math.min(255, Math.round(sr * a + out[di] * (1 - a))));
      out[di + 1] = Math.max(0, Math.min(255,
        Math.round(sg * a + out[di + 1] * (1 - a))));
      out[di + 2] = Math.max(0, Math.min(255,
        Math.round(sb * a + out[di + 2] * (1 - a))));
    }
  }
  return out;
}
