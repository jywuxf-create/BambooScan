import 'dart:math' as math;
import 'dart:typed_data';

import 'image_codec.dart';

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

/// 灰度模式：保留灰阶层次，不做二值化
Uint8List grayscaleRgba(Uint8List rgba, int w, int h) {
  final gray = toGrayscale(rgba, w, h);
  final out = Uint8List(rgba.length);
  for (var i = 0; i < gray.length; i++) {
    final v = gray[i];
    final o = i * 4;
    out[o] = v;
    out[o + 1] = v;
    out[o + 2] = v;
    out[o + 3] = 255;
  }
  return out;
}

/// 柔和模式：压低对比度并轻微提亮，观感更柔和
Uint8List soften(Uint8List rgba, int w, int h) {
  return adjustBrightnessContrast(rgba, w, h, brightness: 14, contrast: 0.78);
}

/// 增亮模式：轻微提亮并保持对比，适合暗光拍摄
Uint8List brighten(Uint8List rgba, int w, int h) {
  return adjustBrightnessContrast(rgba, w, h, brightness: 22, contrast: 1.05);
}

// ============ 桌面版工作台同款：校直 / 展平 / 去背景 / 去阴影 / 一键处理 ============

/// 缩小为灰度图（用于快速角度/位移估计）
DecodedImage _downGray(Uint8List rgba, int w, int h, int maxW) {
  final scale = w > maxW ? maxW / w : 1.0;
  final dw = math.max(16, (w * scale).round());
  final dh = math.max(16, (h * scale).round());
  final out = Uint8List(dw * dh);
  for (var y = 0; y < dh; y++) {
    final sy = math.min(h - 1, (y / scale).round());
    for (var x = 0; x < dw; x++) {
      final sx = math.min(w - 1, (x / scale).round());
      final o = (sy * w + sx) * 4;
      out[y * dw + x] = (rgba[o] * 299 + rgba[o + 1] * 587 + rgba[o + 2] * 114) ~/ 1000;
    }
  }
  return DecodedImage(out, dw, dh);
}

/// 行投影法估计文字行倾斜角（±10°，与桌面 pc_estimate_skew 同思路）
double estimateSkewAngle(Uint8List rgba, int w, int h) {
  final g = _downGray(rgba, w, h, 180);
  final gw = g.width, gh = g.height;
  final dark = Float64List(gw * gh);
  for (var i = 0; i < dark.length; i++) {
    dark[i] = 255.0 - g.rgba[i];
  }
  var best = 0.0, bestScore = -1.0;
  for (var a = -10.0; a <= 10.0001; a += 0.25) {
    final t = math.tan(a * math.pi / 180);
    final profile = Float64List(gh + 8);
    for (var y = 0; y < gh; y++) {
      final row = y * gw;
      for (var x = 0; x < gw; x++) {
        var yy = y + (x * t).round();
        yy = yy.clamp(0, gh + 7);
        profile[yy] += dark[row + x];
      }
    }
    var score = 0.0;
    for (var y = 1; y < profile.length; y++) {
      final d = profile[y] - profile[y - 1];
      score += d * d;
    }
    if (score > bestScore) {
      bestScore = score;
      best = a;
    }
  }
  return best;
}

/// 按角度旋转校直（绕中心反向重采样，空白填白）
Uint8List deskew(Uint8List rgba, int w, int h, double angleDeg) {
  if (angleDeg.abs() < 0.1) return Uint8List.fromList(rgba);
  final rad = angleDeg * math.pi / 180;
  final cos = math.cos(rad), sin = math.sin(rad);
  final cx = (w - 1) / 2, cy = (h - 1) / 2;
  final out = Uint8List(rgba.length);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      // 输出像素旋转回源坐标
      final dx = x - cx, dy = y - cy;
      final sx = cos * dx + sin * dy + cx;
      final sy = -sin * dx + cos * dy + cy;
      final o = (y * w + x) * 4;
      if (sx < 0 || sy < 0 || sx >= w - 1 || sy >= h - 1) {
        out[o] = out[o + 1] = out[o + 2] = 255;
        out[o + 3] = 255;
        continue;
      }
      final x0 = sx.floor(), y0 = sy.floor();
      final fx = sx - x0, fy = sy - y0;
      for (var c = 0; c < 3; c++) {
        final v = rgba[(y0 * w + x0) * 4 + c] * (1 - fx) * (1 - fy) +
            rgba[(y0 * w + x0 + 1) * 4 + c] * fx * (1 - fy) +
            rgba[((y0 + 1) * w + x0) * 4 + c] * (1 - fx) * fy +
            rgba[((y0 + 1) * w + x0 + 1) * 4 + c] * fx * fy;
        out[o + c] = v.round().clamp(0, 255);
      }
      out[o + 3] = 255;
    }
  }
  return out;
}

/// 纸张展平：竖条带行剖面互相关，消除文字行弯曲（与桌面 pc_dewarp 同思路的轻量实现）
Uint8List dewarpFlat(Uint8List rgba, int w, int h) {
  final g = _downGray(rgba, w, h, 480);
  final gw = g.width, gh = g.height;
  const strips = 10;
  final stripW = gw ~/ strips;
  if (stripW < 8) return Uint8List.fromList(rgba);
  // 各条带行剖面
  final profiles = List<Float64List>.generate(strips, (s) {
    final p = Float64List(gh);
    final x0 = s * stripW;
    for (var y = 0; y < gh; y++) {
      var sum = 0.0;
      for (var x = x0; x < x0 + stripW; x++) {
        sum += 255.0 - g.rgba[y * gw + x];
      }
      p[y] = sum;
    }
    return p;
  });
  final mid = profiles[strips ~/ 2];
  final search = math.max(2, gh ~/ 10);
  final dy = Float64List(strips);
  for (var s = 0; s < strips; s++) {
    if (s == strips ~/ 2) continue;
    final p = profiles[s];
    var bestShift = 0, bestCost = double.maxFinite;
    for (var d = -search; d <= search; d++) {
      var cost = 0.0;
      for (var y = 0; y < gh; y++) {
        final yy = (y + d).clamp(0, gh - 1);
        cost += (p[yy] - mid[y]).abs();
      }
      if (cost < bestCost) {
        bestCost = cost;
        bestShift = d;
      }
    }
    dy[s] = bestShift.toDouble();
  }
  // 抛物线平滑（中心条带为 0 基准，抑制噪声）
  final dySm = Float64List(strips);
  for (var s = 0; s < strips; s++) {
    var sum = 0.0, cnt = 0.0;
    for (var k = -1; k <= 1; k++) {
      final i = (s + k).clamp(0, strips - 1);
      sum += dy[i];
      cnt++;
    }
    dySm[s] = sum / cnt;
  }
  // 全列插值并重映射行（反向：out(x,y) = in(x, y - dy(x))）
  final out = Uint8List(rgba.length);
  for (var x = 0; x < w; x++) {
    final u = (x / w * strips - 0.5).clamp(0.0, strips - 1.001);
    final s0 = u.floor();
    final f = u - s0;
    final d = (dySm[s0] * (1 - f) + dySm[s0 + 1] * f) * w / gw;
    final di = d.round();
    for (var y = 0; y < h; y++) {
      final sy = y - di;
      final o = (y * w + x) * 4;
      if (sy < 0 || sy >= h) {
        out[o] = out[o + 1] = out[o + 2] = 255;
        out[o + 3] = 255;
        continue;
      }
      final so = (sy * w + x) * 4;
      out[o] = rgba[so];
      out[o + 1] = rgba[so + 1];
      out[o + 2] = rgba[so + 2];
      out[o + 3] = 255;
    }
  }
  return out;
}

/// 去四边背景：检测纸张四角，纸外区域填白（与桌面 pc_remove_background 同思路）
Uint8List? removeBackgroundEdges(Uint8List rgba, int w, int h) {
  final c = detectCorners(rgba, w, h);
  if (c == null) return null;
  final out = Uint8List.fromList(rgba);
  final px = c.toList();
  bool inside(double x, double y) {
    var ok = true;
    for (var i = 0; i < 4 && ok; i++) {
      final a = px[i], b = px[(i + 1) % 4];
      final cross = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x);
      if (cross < 0) ok = false; // 假定四角为顺时针（TL,TR,BR,BL）
    }
    return ok;
  }

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (!inside(x + 0.5, y + 0.5)) {
        final o = (y * w + x) * 4;
        out[o] = out[o + 1] = out[o + 2] = 255;
        out[o + 3] = 255;
      }
    }
  }
  return out;
}

/// 去阴影：积分图大核模糊估计背景 + 除法归一化（strength 0..100，对应桌面 关/轻/中/强）
Uint8List removeShadow(Uint8List rgba, int w, int h, int strength) {
  if (strength <= 0) return Uint8List.fromList(rgba);
  final g = _downGray(rgba, w, h, 512);
  final gw = g.width, gh = g.height;
  final radius = math.max(8, gw ~/ 6);
  // 积分图
  final integral = Float64List((gw + 1) * (gh + 1));
  for (var y = 0; y < gh; y++) {
    var rowSum = 0.0;
    for (var x = 0; x < gw; x++) {
      rowSum += g.rgba[y * gw + x].toDouble();
      integral[(y + 1) * (gw + 1) + x + 1] = integral[y * (gw + 1) + x + 1] + rowSum;
    }
  }
  double areaAvg(int x0, int y0, int x1, int y1) {
    x0 = x0.clamp(0, gw); x1 = x1.clamp(0, gw);
    y0 = y0.clamp(0, gh); y1 = y1.clamp(0, gh);
    final area = math.max(1, (x1 - x0) * (y1 - y0));
    final s = integral[y1 * (gw + 1) + x1] - integral[y0 * (gw + 1) + x1] -
        integral[y1 * (gw + 1) + x0] + integral[y0 * (gw + 1) + x0];
    return s / area;
  }

  final t = strength / 100.0;
  final out = Uint8List.fromList(rgba);
  final sx = w / gw, sy = h / gh;
  for (var y = 0; y < h; y++) {
    final gy = (y / sy).floor();
    for (var x = 0; x < w; x++) {
      final gx = (x / sx).floor();
      final bg = areaAvg(gx - radius, gy - radius, gx + radius, gy + radius);
      if (bg < 8) continue;
      final gain = 242.0 / bg;
      final o = (y * w + x) * 4;
      for (var c = 0; c < 3; c++) {
        final corrected = rgba[o + c] * gain;
        out[o + c] =
            (rgba[o + c] * (1 - t) + corrected * t).round().clamp(0, 255);
      }
    }
  }
  return out;
}

/// 一键处理：自动检测四角 → 透视拉正 → 旋转校直 → 增强（与桌面 BtnAutoFixClick 同管线）
DecodedImage? autoFixPage(Uint8List rgba, int w, int h) {
  final c = detectCorners(rgba, w, h);
  if (c == null) return null;
  double dist(Pt a, Pt b) =>
      math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));
  var outW = ((dist(c[0], c[1]) + dist(c[3], c[2])) / 2).round().clamp(64, 5000);
  var outH = ((dist(c[0], c[3]) + dist(c[1], c[2])) / 2).round().clamp(64, 5000);
  var cur = warpPerspective(rgba, w, h, c, outW, outH);
  final angle = estimateSkewAngle(cur, outW, outH);
  if (angle.abs() >= 0.3) {
    cur = deskew(cur, outW, outH, angle);
  }
  cur = enhance(cur, outW, outH);
  return DecodedImage(cur, outW, outH);
}

// ============ 批注：写字 / 画笔 / 直线 / 箭头 / 矩形 / 椭圆（与桌面批注对话框同功能） ============

/// 批注颜色索引：0=黑 1=红 2=蓝 3=绿 4=橙
const kAnnoColors = [
  [0, 0, 0],
  [213, 45, 45],
  [37, 99, 235],
  [22, 138, 79],
  [240, 138, 30],
];

void _annoSetPx(Uint8List rgba, int w, int h, int x, int y, List<int> col) {
  if (x < 0 || y < 0 || x >= w || y >= h) return;
  final o = (y * w + x) * 4;
  rgba[o] = col[0];
  rgba[o + 1] = col[1];
  rgba[o + 2] = col[2];
}

void _annoFillDisk(Uint8List rgba, int w, int h, int cx, int cy, int r, List<int> col) {
  for (var y = cy - r; y <= cy + r; y++) {
    for (var x = cx - r; x <= cx + r; x++) {
      if ((x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r) {
        _annoSetPx(rgba, w, h, x, y, col);
      }
    }
  }
}

/// 粗线段（圆头），arrow=true 时在终点画箭头
void drawAnnoLine(Uint8List rgba, int w, int h, int x1, int y1, int x2, int y2,
    int colorIdx, int lineWidth, {bool arrow = false}) {
  final col = kAnnoColors[colorIdx.clamp(0, kAnnoColors.length - 1)];
  final r = math.max(1, lineWidth ~/ 2);
  final steps = math.max(1, math.max((x2 - x1).abs(), (y2 - y1).abs()));
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    _annoFillDisk(rgba, w, h,
        (x1 + (x2 - x1) * t).round(), (y1 + (y2 - y1) * t).round(), r, col);
  }
  if (arrow) {
    final ang = math.atan2(y2 - y1, x2 - x1);
    const len = 18.0;
    for (final off in [2.6, -2.6]) {
      final ex = (x2 - math.cos(ang + off) * len).round();
      final ey = (y2 - math.sin(ang + off) * len).round();
      final sub = math.max(1, math.max((ex - x2).abs(), (ey - y2).abs()));
      for (var i = 0; i <= sub; i++) {
        final t = i / sub;
        _annoFillDisk(rgba, w, h,
            (x2 + (ex - x2) * t).round(), (y2 + (ey - y2) * t).round(), r, col);
      }
    }
  }
}

/// 矩形边框
void drawAnnoRect(Uint8List rgba, int w, int h, int x1, int y1, int x2, int y2,
    int colorIdx, int lineWidth) {
  drawAnnoLine(rgba, w, h, x1, y1, x2, y1, colorIdx, lineWidth);
  drawAnnoLine(rgba, w, h, x2, y1, x2, y2, colorIdx, lineWidth);
  drawAnnoLine(rgba, w, h, x2, y2, x1, y2, colorIdx, lineWidth);
  drawAnnoLine(rgba, w, h, x1, y2, x1, y1, colorIdx, lineWidth);
}

/// 椭圆边框
void drawAnnoEllipse(Uint8List rgba, int w, int h, int x1, int y1, int x2, int y2,
    int colorIdx, int lineWidth) {
  final cx = (x1 + x2) / 2, cy = (y1 + y2) / 2;
  final rx = ((x2 - x1).abs() / 2).clamp(2.0, 1e9);
  final ry = ((y2 - y1).abs() / 2).clamp(2.0, 1e9);
  final r = math.max(1, lineWidth ~/ 2);
  final steps = (math.max(rx, ry) * 4).round().clamp(24, 2000);
  var prevX = (cx + rx).round();
  var prevY = cy.round();
  for (var i = 1; i <= steps; i++) {
    final a = i / steps * 2 * math.pi;
    final x = (cx + math.cos(a) * rx).round();
    final y = (cy + math.sin(a) * ry).round();
    drawAnnoLine(rgba, w, h, prevX, prevY, x, y, colorIdx, math.max(1, r * 2));
    prevX = x;
    prevY = y;
  }
}

/// 自由线（折线）
void drawAnnoFreehand(Uint8List rgba, int w, int h, List<Pt> pts,
    int colorIdx, int lineWidth) {
  if (pts.isEmpty) return;
  if (pts.length == 1) {
    final col = kAnnoColors[colorIdx.clamp(0, kAnnoColors.length - 1)];
    _annoFillDisk(rgba, w, h, pts[0].x.round(), pts[0].y.round(),
        math.max(1, lineWidth ~/ 2), col);
    return;
  }
  for (var i = 1; i < pts.length; i++) {
    drawAnnoLine(rgba, w, h, pts[i - 1].x.round(), pts[i - 1].y.round(),
        pts[i].x.round(), pts[i].y.round(), colorIdx, lineWidth);
  }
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
