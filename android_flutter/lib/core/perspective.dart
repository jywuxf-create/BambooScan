import 'dart:math' as math;
import 'dart:typed_data';

/// 图像坐标点
class Pt {
  final double x, y;
  const Pt(this.x, this.y);
}

/// 3x3 单应矩阵（对应桌面版 uGeometry.pas 的列主元高斯消元求解）
class Homography {
  final Float64List m; // 行主序 9 元素
  const Homography(this.m);

  /// 用当前矩阵把点 (x,y) 映射过去
  Pt apply(double x, double y) {
    final w = m[6] * x + m[7] * y + m[8];
    return Pt((m[0] * x + m[1] * y + m[2]) / w, (m[3] * x + m[4] * y + m[5]) / w);
  }

  /// 求逆矩阵（对校正用的正向求解再求逆，实现反向映射重采样）
  Homography invert() {
    final a = Float64List.fromList(m);
    final inv = Float64List(9);
    // 伴随矩阵法求 3x3 逆
    inv[0] = a[4] * a[8] - a[5] * a[7];
    inv[1] = a[2] * a[7] - a[1] * a[8];
    inv[2] = a[1] * a[5] - a[2] * a[4];
    inv[3] = a[5] * a[6] - a[3] * a[8];
    inv[4] = a[0] * a[8] - a[2] * a[6];
    inv[5] = a[2] * a[3] - a[0] * a[5];
    inv[6] = a[3] * a[7] - a[4] * a[6];
    inv[7] = a[1] * a[6] - a[0] * a[7];
    inv[8] = a[0] * a[4] - a[1] * a[3];
    final det = a[0] * inv[0] + a[1] * inv[3] + a[2] * inv[6];
    if (det.abs() < 1e-12) return Homography(Float64List.fromList([1, 0, 0, 0, 1, 0, 0, 0, 1]));
    for (var i = 0; i < 9; i++) {
      inv[i] /= det;
    }
    return Homography(inv);
  }
}

/// 8x8 线性方程组求解（部分主元高斯消元），由 4 组点对求单应
Homography solveHomography(List<Pt> src, List<Pt> dst) {
  final a = Float64List(8 * 9);
  for (var i = 0; i < 4; i++) {
    final x = src[i].x, y = src[i].y, u = dst[i].x, v = dst[i].y;
    final r1 = i * 18, r2 = r1 + 9;
    a[r1] = x; a[r1 + 1] = y; a[r1 + 2] = 1;
    a[r1 + 3] = 0; a[r1 + 4] = 0; a[r1 + 5] = 0;
    a[r1 + 6] = -u * x; a[r1 + 7] = -u * y; a[r1 + 8] = u;
    a[r2] = 0; a[r2 + 1] = 0; a[r2 + 2] = 0;
    a[r2 + 3] = x; a[r2 + 4] = y; a[r2 + 5] = 1;
    a[r2 + 6] = -v * x; a[r2 + 7] = -v * y; a[r2 + 8] = v;
  }
  // 高斯消元（部分主元）
  for (var col = 0; col < 8; col++) {
    var piv = col;
    for (var r = col + 1; r < 8; r++) {
      if (a[r * 9 + col].abs() > a[piv * 9 + col].abs()) piv = r;
    }
    if (a[piv * 9 + col].abs() < 1e-10) continue;
    if (piv != col) {
      for (var c = 0; c < 9; c++) {
        final t = a[col * 9 + c]; a[col * 9 + c] = a[piv * 9 + c]; a[piv * 9 + c] = t;
      }
    }
    for (var r = 0; r < 8; r++) {
      if (r == col) continue;
      final f = a[r * 9 + col] / a[col * 9 + col];
      if (f == 0) continue;
      for (var c = col; c < 9; c++) {
        a[r * 9 + c] -= f * a[col * 9 + c];
      }
    }
  }
  final h = Float64List(9);
  for (var i = 0; i < 8; i++) {
    h[i] = a[i * 9 + 8] / (a[i * 9 + i].abs() > 1e-10 ? a[i * 9 + i] : 1);
  }
  h[8] = 1;
  return Homography(h);
}

/// 透视拉正：把 [TL,TR,BR,BL] 四边形区域重采样为 outW×outH 的矩形
Uint8List warpPerspective(
    Uint8List rgba, int w, int h, List<Pt> quad, int outW, int outH) {
  assert(quad.length == 4);
  final dstRect = [
    Pt(0, 0), Pt(outW.toDouble(), 0),
    Pt(outW.toDouble(), outH.toDouble()), Pt(0, outH.toDouble()),
  ];
  // 求 dst→src 的映射（反向映射采样）
  final inv = solveHomography(dstRect, quad);
  final out = Uint8List(outW * outH * 4);
  for (var y = 0; y < outH; y++) {
    for (var x = 0; x < outW; x++) {
      final s = inv.apply(x.toDouble(), y.toDouble());
      final sx = s.x, sy = s.y;
      final o = (y * outW + x) * 4;
      if (sx < -1 || sy < -1 || sx > w || sy > h) {
        out[o] = 255; out[o + 1] = 255; out[o + 2] = 255; out[o + 3] = 255;
        continue;
      }
      // 双线性重采样
      final x0 = sx.floor().clamp(0, w - 1), y0 = sy.floor().clamp(0, h - 1);
      final x1 = math.min(x0 + 1, w - 1), y1 = math.min(y0 + 1, h - 1);
      final fx = (sx - x0).clamp(0.0, 1.0), fy = (sy - y0).clamp(0.0, 1.0);
      for (var c = 0; c < 3; c++) {
        final p00 = rgba[(y0 * w + x0) * 4 + c].toDouble();
        final p10 = rgba[(y0 * w + x1) * 4 + c].toDouble();
        final p01 = rgba[(y1 * w + x0) * 4 + c].toDouble();
        final p11 = rgba[(y1 * w + x1) * 4 + c].toDouble();
        final v = p00 * (1 - fx) * (1 - fy) +
            p10 * fx * (1 - fy) +
            p01 * (1 - fx) * fy +
            p11 * fx * fy;
        out[o + c] = v.round().clamp(0, 255);
      }
      out[o + 3] = 255;
    }
  }
  return out;
}

/// Otsu 阈值（对应桌面版 uCorrector 的两均值中点细化）
int otsuThreshold(Uint8List gray) {
  final hist = List<int>.filled(256, 0);
  for (final g in gray) {
    hist[g]++;
  }
  final total = gray.length;
  var sum = 0.0;
  for (var i = 0; i < 256; i++) {
    sum += i * hist[i];
  }
  var sumB = 0.0, wB = 0.0, best = 0.0;
  var threshold = 128;
  for (var i = 0; i < 256; i++) {
    wB += hist[i];
    if (wB == 0) continue;
    final wF = total - wB;
    if (wF == 0) break;
    sumB += i * hist[i];
    final mB = sumB / wB, mF = (sum - sumB) / wF;
    final between = wB * wF * (mB - mF) * (mB - mF);
    if (between > best) {
      best = between;
      threshold = i;
    }
  }
  return threshold;
}

Uint8List toGrayscale(Uint8List rgba, int w, int h) {
  final g = Uint8List(w * h);
  for (var i = 0; i < g.length; i++) {
    final o = i * 4;
    g[i] = (rgba[o] * 0.299 + rgba[o + 1] * 0.587 + rgba[o + 2] * 0.114).round();
  }
  return g;
}

/// 自动四角检测：Otsu 二值化 + 极值点法（简化保守策略，找不到就用整幅画布）
/// 返回 [TL, TR, BR, BL]，坐标为原图像素
List<Pt>? detectCorners(Uint8List rgba, int w, int h) {
  // 缩小到约 240px 宽做检测，避免大图太慢
  final scale = math.min(1.0, 240 / math.max(w, h));
  final dw = math.max(8, (w * scale).round()), dh = math.max(8, (h * scale).round());
  final small = Uint8List(dw * dh * 4);
  for (var y = 0; y < dh; y++) {
    final sy = (y / scale).floor().clamp(0, h - 1);
    for (var x = 0; x < dw; x++) {
      final sx = (x / scale).floor().clamp(0, w - 1);
      final s = (sy * w + sx) * 4, d = (y * dw + x) * 4;
      small[d] = rgba[s]; small[d + 1] = rgba[s + 1];
      small[d + 2] = rgba[s + 2]; small[d + 3] = 255;
    }
  }
  final gray = toGrayscale(small, dw, dh);
  final th = otsuThreshold(gray);
  // 判断纸张极性：边缘环带平均亮度 vs 中心平均亮度
  var borderSum = 0.0, borderN = 0, centerSum = 0.0, centerN = 0;
  for (var y = 0; y < dh; y++) {
    for (var x = 0; x < dw; x++) {
      final g = gray[y * dw + x].toDouble();
      final isBorder = x < 3 || y < 3 || x >= dw - 3 || y >= dh - 3;
      if (isBorder) { borderSum += g; borderN++; } else { centerSum += g; centerN++; }
    }
  }
  final paperBright = (centerSum / math.max(1, centerN)) >= (borderSum / math.max(1, borderN));
  // 纸张掩码上的极值点
  Pt? tl, tr, br, bl;
  var bestTL = 1e18, bestTR = -1e18, bestBR = 1e18, bestBL = -1e18;
  for (var y = 0; y < dh; y++) {
    for (var x = 0; x < dw; x++) {
      final g = gray[y * dw + x];
      final isPaper = paperBright ? g >= th : g <= th;
      if (!isPaper) continue;
      final s = (x + y).toDouble(), d = (x - y).toDouble();
      if (s < bestTL) { bestTL = s; tl = Pt(x.toDouble(), y.toDouble()); }
      if (s > bestBR) { bestBR = s; br = Pt(x.toDouble(), y.toDouble()); }
      if (d > bestTR) { bestTR = d; tr = Pt(x.toDouble(), y.toDouble()); }
      if (d < bestBL) { bestBL = d; bl = Pt(x.toDouble(), y.toDouble()); }
    }
  }
  if (tl == null || tr == null || br == null || bl == null) return null;
  // 检测结果过于贴边时认为不可靠，交给整幅画布
  final margin = 0.02;
  bool edge(Pt p) => p.x < dw * margin || p.y < dh * margin ||
      p.x > dw * (1 - margin) || p.y > dh * (1 - margin);
  if (edge(tl) && edge(tr) && edge(br) && edge(bl)) return null;
  return [
    Pt(tl.x / scale, tl.y / scale), Pt(tr.x / scale, tr.y / scale),
    Pt(br.x / scale, br.y / scale), Pt(bl.x / scale, bl.y / scale),
  ];
}

/// 顺时针旋转 90°（times 次）
Uint8List rotate90(Uint8List rgba, int w, int h, {int times = 1}) {
  var cur = rgba, cw = w, ch = h;
  for (var t = 0; t < times % 4; t++) {
    final out = Uint8List(cw * ch * 4);
    final nw = ch, nh = cw;
    for (var y = 0; y < ch; y++) {
      for (var x = 0; x < cw; x++) {
        final s = (y * cw + x) * 4;
        final dx = ch - 1 - y, dy = x;
        final d = (dy * nw + dx) * 4;
        out[d] = cur[s]; out[d + 1] = cur[s + 1];
        out[d + 2] = cur[s + 2]; out[d + 3] = 255;
      }
    }
    cur = out; cw = nw; ch = nh;
  }
  return cur;
}

/// 图像增强：自动色阶（1%~99% 分位拉伸）+ 去饱和（文档扫描常用“增强黑白”模式）
Uint8List enhance(Uint8List rgba, int w, int h, {double saturation = 0.15}) {
  final gray = toGrayscale(rgba, w, h);
  final hist = List<int>.filled(256, 0);
  for (final g in gray) {
    hist[g]++;
  }
  final total = gray.length;
  final loN = (total * 0.01).round(), hiN = (total * 0.99).round();
  var acc = 0, lo = 0, hi = 255;
  for (var i = 0; i < 256; i++) {
    acc += hist[i];
    if (acc >= loN) { lo = i; break; }
  }
  acc = 0;
  for (var i = 0; i < 256; i++) {
    acc += hist[i];
    if (acc >= hiN) { hi = i; break; }
  }
  if (hi - lo < 8) { lo = 0; hi = 255; }
  final range = (hi - lo).toDouble();
  final out = Uint8List.fromList(rgba);
  for (var i = 0; i < gray.length; i++) {
    final o = i * 4;
    var g = (gray[i] - lo) / range;
    g = g.clamp(0.0, 1.0) * 255;
    for (var c = 0; c < 3; c++) {
      final v = (rgba[o + c] * saturation + g * (1 - saturation)).round();
      out[o + c] = v.clamp(0, 255);
    }
  }
  return out;
}

/// 黑白文档模式：Otsu 全局阈值二值化
Uint8List binarize(Uint8List rgba, int w, int h) {
  final gray = toGrayscale(rgba, w, h);
  final t = otsuThreshold(gray);
  final out = Uint8List(rgba.length);
  for (var i = 0; i < gray.length; i++) {
    final v = gray[i] <= t ? 0 : 255;
    final o = i * 4;
    out[o] = v;
    out[o + 1] = v;
    out[o + 2] = v;
    out[o + 3] = 255;
  }
  return out;
}

/// 亮度/对比度调整（brightness -255..255, contrast 0..2，1 为不变）
Uint8List adjustBrightnessContrast(Uint8List rgba, int w, int h,
    {double brightness = 0, double contrast = 1}) {
  final out = Uint8List.fromList(rgba);
  for (var i = 0; i < out.length; i += 4) {
    for (var c = 0; c < 3; c++) {
      var v = (out[i + c] - 128) * contrast + 128 + brightness;
      out[i + c] = v.round().clamp(0, 255);
    }
  }
  return out;
}
