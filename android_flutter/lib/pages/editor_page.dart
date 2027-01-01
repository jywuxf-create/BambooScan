import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../core/archive.dart';
import '../core/image_codec.dart';
import '../core/ocr.dart';
import '../core/perspective.dart';
import '../core/seal.dart';
import '../core/signature.dart';

/// 批注模式：与桌面版批注对话框一致
const kAnnoModes = [
  ['text', '写字'],
  ['pen', '画笔'],
  ['line', '直线'],
  ['arrow', '箭头'],
  ['rect', '矩形'],
  ['ellipse', '椭圆'],
];

class EditorPage extends StatefulWidget {
  final ArchiveStore store;
  final ScanDoc doc;
  final bool isNew;
  final bool autoOcr;
  const EditorPage({super.key, required this.store, required this.doc,
      this.isNew = false, this.autoOcr = false});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  int cur = 0;
  DecodedImage? dec;
  List<Pt>? corners; // 归一化坐标 [TL,TR,BR,BL]
  final Map<int, List<Uint8List>> _undo = {};
  bool busy = false;
  bool editCorners = false;
  int? _dragCorner;
  SignatureImage? _pendingSig;
  SealImage? _pendingSeal;
  bool _sealAllPages = false;
  final Map<int, Uint8List> _original = {}; // 各页进入编辑器时的原图
  String _filter = '原图';
  int _shadow = 0; // 去阴影强度 0=关 15 轻 30 中 55 强
  bool _comparing = false; // 前后对比
  String _annoMode = ''; // '' / kAnnoModes 里的值
  String _annoText = ''; // 写字内容
  int _annoColor = 1; // 默认红色批注
  int _annoWidth = 4;
  List<Pt>? _annoPts; // 画笔轨迹（页面像素坐标）
  Pt? _annoStart; // 形状起点

  ScanDoc get doc => widget.doc;
  ScanPage get page => doc.pages[cur];

  @override
  void initState() {
    super.initState();
    _loadCurrent();
    if (widget.autoOcr) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _doOcr());
    }
  }

  Future<void> _loadCurrent() async {
    setState(() { busy = true; corners = null; });
    try {
      dec = decodeToRgba(page.bytes);
      if (!_original.containsKey(cur)) {
        _original[cur] = Uint8List.fromList(page.bytes);
      }
    } catch (_) {
      dec = null;
    }
    if (mounted) setState(() { busy = false; });
  }

  void _pushUndo() {
    _pushUndoAt(cur, page.bytes);
  }

  void _pushUndoAt(int i, Uint8List bytes) {
    final stack = _undo.putIfAbsent(i, () => []);
    stack.add(bytes);
    if (stack.length > 10) stack.removeAt(0);
  }

  Future<void> _apply(Future<void> Function() op) async {
    if (busy) return;
    setState(() { busy = true; });
    try {
      await op();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('操作失败：$e')));
      }
    }
    if (mounted) setState(() { busy = false; });
  }

  void _switchPage(int i) {
    if (i < 0 || i >= doc.pages.length || i == cur) return;
    setState(() { cur = i; _comparing = false; });
    _loadCurrent();
  }

  Future<void> _doDetect() async {
    final d = dec;
    if (d == null) return;
    final c = detectCorners(d.rgba, d.width, d.height);
    setState(() {
      if (c == null) {
        corners = [
          const Pt(0.02, 0.02), Pt(0.98, 0.02),
          const Pt(0.98, 0.98), const Pt(0.02, 0.98),
        ];
        editCorners = true;
      } else {
        corners = c
            .map((p) => Pt(p.x / d.width, p.y / d.height))
            .toList();
        editCorners = true;
      }
    });
    if (mounted && c == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('未能可靠检测到纸张边缘，已给出默认四角，请手动拖动调整')));
    }
  }

  Future<void> _doWarp() async {
    final d = dec;
    if (d == null) return;
    final px = (corners ?? []).map((p) => Pt(p.x * d.width, p.y * d.height)).toList();
    if (px.length != 4) return;
    // 输出尺寸 = 上/下边与左/右边的平均长度
    double dist(Pt a, Pt b) =>
        math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));
    var outW = ((dist(px[0], px[1]) + dist(px[3], px[2])) / 2).round();
    var outH = ((dist(px[0], px[3]) + dist(px[1], px[2])) / 2).round();
    outW = outW.clamp(64, 5000);
    outH = outH.clamp(64, 5000);
    final warped = warpPerspective(d.rgba, d.width, d.height, px, outW, outH);
    _pushUndo();
    page.bytes = encodeJpegRgba(warped, outW, outH);
    dec = DecodedImage(warped, outW, outH);
    corners = null;
    editCorners = false;
    setState(() {});
  }

  Future<void> _doRotate(int times) async {
    final d = dec;
    if (d == null) return;
    final r = rotate90(d.rgba, d.width, d.height, times: times);
    _pushUndo();
    page.bytes = encodeJpegRgba(r, d.height, d.width);
    dec = DecodedImage(r, d.height, d.width);
    corners = null;
    setState(() {});
  }

  /// 校直当前页：行投影估计倾斜角并旋转回水平
  Future<void> _doDeskew() async {
    final d = dec;
    if (d == null) return;
    final angle = estimateSkewAngle(d.rgba, d.width, d.height);
    if (angle.abs() < 0.3) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('页面已接近水平，无需校直')));
      return;
    }
    final out = deskew(d.rgba, d.width, d.height, angle);
    _pushUndo();
    page.bytes = encodeJpegRgba(out, d.width, d.height);
    dec = DecodedImage(out, d.width, d.height);
    setState(() {});
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已校直 ${angle.toStringAsFixed(1)}°')));
    }
  }

  /// 纸张展平：条带行剖面互相关消除文字行弯曲
  Future<void> _doDewarp() async {
    final d = dec;
    if (d == null) return;
    final out = dewarpFlat(d.rgba, d.width, d.height);
    _pushUndo();
    page.bytes = encodeJpegRgba(out, d.width, d.height);
    dec = DecodedImage(out, d.width, d.height);
    setState(() {});
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已完成纸张展平')));
    }
  }

  /// 去四边背景：纸外区域填白
  Future<void> _doRemoveBg() async {
    final d = dec;
    if (d == null) return;
    final out = removeBackgroundEdges(d.rgba, d.width, d.height);
    if (out == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('未检测到纸张边缘，无法去背景')));
      return;
    }
    _pushUndo();
    page.bytes = encodeJpegRgba(out, d.width, d.height);
    dec = DecodedImage(out, d.width, d.height);
    setState(() {});
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已去除四边背景')));
    }
  }

  /// 一键处理：检测四角 → 拉正 → 校直 → 增强
  Future<void> _doAutoFix() async {
    final d = dec;
    if (d == null) return;
    final r = autoFixPage(d.rgba, d.width, d.height);
    if (r == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('未检测到纸张边缘，一键处理失败')));
      return;
    }
    _pushUndo();
    page.bytes = encodeJpegRgba(r.rgba, r.width, r.height);
    dec = r;
    corners = null;
    editCorners = false;
    setState(() {});
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('一键处理完成：拉正+校直+增强')));
    }
  }

  /// 去阴影：关/轻/中/强
  Future<void> _doShadow(int s) async {
    final d = dec;
    if (d == null) return;
    final out = removeShadow(d.rgba, d.width, d.height, s);
    _pushUndo();
    page.bytes = encodeJpegRgba(out, d.width, d.height);
    dec = DecodedImage(out, d.width, d.height);
    setState(() { _shadow = s; });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(s == 0 ? '已关闭去阴影' : '去阴影强度：${s >= 55 ? '强' : s >= 30 ? '中' : '轻'}')));
    }
  }

  /// 重置本页：恢复进入编辑器时的原图
  Future<void> _restoreOriginal() async {
    final orig = _original[cur];
    if (orig == null) return;
    _pushUndo();
    page.bytes = Uint8List.fromList(orig);
    setState(() { _filter = '原图'; });
    await _loadCurrent();
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('本页已重置为原图')));
    }
  }

  /// 竹子扫描滤镜行：原图 / 增强 / 柔和 / 增亮 / 灰度 / 黑白
  Future<void> _applyFilter(String name) async {
    if (busy) return;
    if (name == '原图') {
      await _restoreOriginal();
      return;
    }
    final d = dec;
    if (d == null) return;
    final Uint8List out;
    switch (name) {
      case '增强':
        out = enhance(d.rgba, d.width, d.height);
        break;
      case '柔和':
        out = soften(d.rgba, d.width, d.height);
        break;
      case '增亮':
        out = brighten(d.rgba, d.width, d.height);
        break;
      case '灰度':
        out = grayscaleRgba(d.rgba, d.width, d.height);
        break;
      case '黑白':
        out = binarize(d.rgba, d.width, d.height);
        break;
      default:
        return;
    }
    _pushUndo();
    page.bytes = encodeJpegRgba(out, d.width, d.height);
    dec = DecodedImage(out, d.width, d.height);
    setState(() { _filter = name; });
  }

  Future<void> _doUndo() async {
    final stack = _undo[cur];
    if (stack == null || stack.isEmpty) return;
    page.bytes = stack.removeLast();
    await _loadCurrent();
  }

  /// 本地 OCR：识别当前页文字，建议标题与分类
  Future<void> _doOcr() async {
    if (busy) return;
    setState(() { busy = true; });
    String text = '';
    try {
      text = await LocalOcr.recognizeJpeg(page.bytes);
    } finally {
      if (mounted) setState(() { busy = false; });
    }
    if (!mounted) return;
    if (text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('未识别到文字')));
      return;
    }
    setState(() {
      final trimmed = text.trim();
      if (doc.ocrText.isEmpty) {
        doc.ocrText = trimmed;
      } else if (!doc.ocrText.contains(trimmed)) {
        doc.ocrText = '${doc.ocrText}\n$trimmed';
      }
      if (doc.title.isEmpty || doc.title.startsWith('扫描_')) {
        doc.title = ArchiveStore.suggestTitleFromOcr(text, doc.title);
      }
      final cat = ArchiveStore.suggestCategory(text);
      if (cat != '其他') doc.category = cat;
    });
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('识别：${LocalOcr.summary(text, 30)}')));
  }

  Future<void> _deletePage() async {
    if (doc.pages.length <= 1) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('至少保留一页')));
      return;
    }
    _undo.remove(cur);
    doc.pages.removeAt(cur);
    if (cur >= doc.pages.length) cur = doc.pages.length - 1;
    await _loadCurrent();
  }

  Future<void> _addPage({bool camera = false}) async {
    final picker = ImagePicker();
    final files = camera
        ? [await picker.pickImage(source: ImageSource.camera, imageQuality: 92)]
        : await picker.pickMultiImage(imageQuality: 92);
    final list = files.whereType<XFile>().toList();
    if (list.isEmpty) return;
    for (var i = 0; i < list.length; i++) {
      final bytes = await list[i].readAsBytes();
      doc.pages.insert(cur + 1 + i, ScanPage(bytes, bytes));
    }
    setState(() { cur = cur + 1; });
    await _loadCurrent();
  }

  Future<bool> _saveDoc() async {
    await _apply(() async {
      if (widget.isNew) {
        await widget.store.addDoc(
            title: doc.title,
            category: doc.category,
            pages: doc.pages,
            ocrText: doc.ocrText);
      } else {
        await widget.store.updateDoc(doc);
      }
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存归档')));
    }
    return true;
  }

  Future<void> _exportPdf() async {
    if (busy) return;
    setState(() { busy = true; });
    try {
      final pdfDoc = pw.Document();
      for (final p in doc.pages) {
        final d = decodeToRgba(p.bytes);
        final image = pw.MemoryImage(p.bytes);
        final landscape = d.width > d.height;
        final format = landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
        pdfDoc.addPage(pw.Page(
            pageFormat: format,
            build: (ctx) => pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain))));
      }
      final f = await _exportFile('${_safeName(doc.title)}.pdf');
      await f.writeAsBytes(await pdfDoc.save());
      if (mounted) {
        await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], text: doc.title));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导出失败：$e')));
      }
    }
    if (mounted) setState(() { busy = false; });
  }

  /// 保存当前页：仅导出正在编辑的这一页图片
  Future<void> _exportCurrentPage() async {
    if (busy) return;
    setState(() { busy = true; });
    try {
      final f = await _exportFile(
          '${_safeName(doc.title)}_第${cur + 1}页.jpg');
      await f.writeAsBytes(page.bytes, flush: true);
      if (mounted) {
        await SharePlus.instance.share(ShareParams(
            files: [XFile(f.path)], text: '${doc.title} 第${cur + 1}页'));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导出失败：$e')));
      }
    }
    if (mounted) setState(() { busy = false; });
  }

  Future<void> _exportImages() async {
    if (busy) return;
    setState(() { busy = true; });
    try {
      final files = <XFile>[];
      for (var i = 0; i < doc.pages.length; i++) {
        final f = await _exportFile('${_safeName(doc.title)}_p${i + 1}.jpg');
        await f.writeAsBytes(doc.pages[i].bytes, flush: true);
        files.add(XFile(f.path));
      }
      if (mounted) {
        await SharePlus.instance.share(ShareParams(files: files, text: doc.title));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导出图片失败：$e')));
      }
    }
    if (mounted) setState(() { busy = false; });
  }

  Future<File> _exportFile(String name) async {
    final base = await widget.store.root.parent.create(recursive: true);
    final dir = Directory('${base.path}/exports');
    await dir.create(recursive: true);
    final stamp = DateTime.now()
        .toIso8601String()
        .substring(0, 19)
        .replaceAll(RegExp(r'[:T]'), '-');
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    return File('${dir.path}/${stem}_$stamp$ext');
  }

  // ---------------- 批注 ----------------

  Future<void> _openAnnoPanel() async {
    if (_annoMode.isNotEmpty) {
      setState(() { _annoMode = ''; });
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('批注（桌面版同款）',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final m in kAnnoModes)
                  ChoiceChip(
                    label: Text(m[1]),
                    selected: _annoMode == m[0],
                    selectedColor: const Color(0xFFFFB300),
                    labelStyle: TextStyle(
                        color: _annoMode == m[0]
                            ? Colors.white
                            : const Color(0xFF1F2937)),
                    onSelected: (_) async {
                      if (m[0] == 'text') {
                        final t = await _askText();
                        if (t == null || t.isEmpty) return;
                        _annoText = t;
                      }
                      setSheet(() {});
                      setState(() { _annoMode = m[0]; });
                      if (mounted) Navigator.pop(ctx);
                    },
                  ),
              ]),
              const SizedBox(height: 12),
              const Text('颜色', style: TextStyle(fontSize: 13, color: Color(0xFF5A6472))),
              const SizedBox(height: 6),
              Row(children: [
                for (var i = 0; i < kAnnoColors.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: GestureDetector(
                      onTap: () { _annoColor = i; setSheet(() {}); },
                      child: Container(
                        width: 30, height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color.fromARGB(255, kAnnoColors[i][0],
                              kAnnoColors[i][1], kAnnoColors[i][2]),
                          border: Border.all(
                              color: _annoColor == i
                                  ? const Color(0xFF2B2F36)
                                  : Colors.white,
                              width: _annoColor == i ? 3 : 1),
                        ),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 10),
              const Text('线宽 / 字号', style: TextStyle(fontSize: 13, color: Color(0xFF5A6472))),
              Slider(
                value: _annoWidth.toDouble(),
                min: 2, max: 16, divisions: 14,
                label: '$_annoWidth',
                activeColor: const Color(0xFFFFB300),
                onChanged: (v) { _annoWidth = v.round(); setSheet(() {}); },
              ),
              const Text(
                  '写字：先输入文字再点页面放置；画笔/直线/箭头/矩形/椭圆：在页面上拖动绘制',
                  style: TextStyle(fontSize: 11, color: Color(0xFF8A93A0))),
            ]),
          ),
        );
      }),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_annoMode == 'text'
              ? '点击页面放置文字「${_annoText.length > 8 ? _annoText.substring(0, 8) : _annoText}…」'
              : '在页面上${_annoMode == 'pen' ? '拖动手绘' : '拖动绘制'}（再点「批注」退出）')));
    }
  }

  Future<String?> _askText() async {
    final ctrl = TextEditingController(text: _annoText);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('批注文字'),
        content: TextField(controller: ctrl, autofocus: true,
            decoration: const InputDecoration(hintText: '输入要写到页面上的文字')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('确定')),
        ],
      ),
    );
  }

  /// 把批注文字渲染成 RGBA 并混合到页面（与桌面 pc_text_mark 同思路）
  Future<void> _placeText(double cx, double cy) async {
    final d = dec;
    if (d == null || _annoText.isEmpty) return;
    final fontSize = (d.height * 0.028).round().clamp(18, 120).toDouble();
    final col = kAnnoColors[_annoColor.clamp(0, kAnnoColors.length - 1)];
    final builder = ui.ParagraphBuilder(ui.ParagraphStyle(
        fontSize: fontSize))
      ..pushStyle(ui.TextStyle(color: Color.fromARGB(255, col[0], col[1], col[2])))
      ..addText(_annoText);
    final para = builder.build();
    para.layout(ui.ParagraphConstraints(width: d.width * 0.9));
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawParagraph(para, ui.Offset.zero);
    final img = await recorder.endRecording().toImage(
        para.width.ceil().clamp(1, d.width), para.height.ceil().clamp(1, d.height));
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return;
    final txt = data.buffer.asUint8List();
    final tw = img.width, th = img.height;
    final ox = (cx * d.width - tw / 2).round().clamp(0, d.width - tw);
    final oy = (cy * d.height - th / 2).round().clamp(0, d.height - th);
    _pushUndo();
    final out = Uint8List.fromList(d.rgba);
    for (var y = 0; y < th; y++) {
      for (var x = 0; x < tw; x++) {
        final t = (y * tw + x) * 4;
        final a = txt[t + 3] / 255.0;
        if (a <= 0) continue;
        final o = ((oy + y) * d.width + (ox + x)) * 4;
        for (var c = 0; c < 3; c++) {
          out[o + c] = (txt[t + c] * a + out[o + c] * (1 - a)).round();
        }
      }
    }
    page.bytes = encodeJpegRgba(out, d.width, d.height);
    dec = DecodedImage(out, d.width, d.height);
    setState(() {});
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已添加批注文字，可继续点选放置')));
    }
  }

  /// 把拖动产生的批注图形栅格化到页面
  void _commitAnnoShape() {
    final d = dec;
    if (d == null) return;
    final start = _annoStart;
    if (start == null) return;
    final out = Uint8List.fromList(d.rgba);
    if (_annoMode == 'pen' && _annoPts != null && _annoPts!.isNotEmpty) {
      drawAnnoFreehand(out, d.width, d.height, _annoPts!, _annoColor, _annoWidth);
    } else if (_annoMode == 'line' || _annoMode == 'arrow') {
      drawAnnoLine(out, d.width, d.height, start.x.round(), start.y.round(),
          _annoPts!.last.x.round(), _annoPts!.last.y.round(),
          _annoColor, _annoWidth, arrow: _annoMode == 'arrow');
    } else if (_annoMode == 'rect') {
      drawAnnoRect(out, d.width, d.height, start.x.round(), start.y.round(),
          _annoPts!.last.x.round(), _annoPts!.last.y.round(),
          _annoColor, _annoWidth);
    } else if (_annoMode == 'ellipse') {
      drawAnnoEllipse(out, d.width, d.height, start.x.round(), start.y.round(),
          _annoPts!.last.x.round(), _annoPts!.last.y.round(),
          _annoColor, _annoWidth);
    } else {
      return;
    }
    _pushUndo();
    page.bytes = encodeJpegRgba(out, d.width, d.height);
    dec = DecodedImage(out, d.width, d.height);
    setState(() { _annoPts = null; _annoStart = null; });
  }

  @override
  Widget build(BuildContext context) {
    final d = dec;
    return Scaffold(
      backgroundColor: const Color(0xFF14171C),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF2B2F36),
        elevation: 0.5,
        title: InkWell(
          onTap: () => _editTitle(),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
                child: Text(doc.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFF2B2F36)))),
            const Icon(Icons.edit, size: 16, color: Color(0xFF8A93A0)),
          ]),
        ),
        actions: [
          DropdownButton<String>(
            value: doc.category,
            underline: const SizedBox.shrink(),
            icon: const Icon(Icons.arrow_drop_down, color: Color(0xFF5A6472)),
            style: const TextStyle(color: Color(0xFF2B2F36), fontSize: 14),
            items: [
              for (final c in kCategories)
                DropdownMenuItem(value: c, child: Text('  $c  '))
            ],
            onChanged: (v) => setState(() { if (v != null) doc.category = v; }),
          ),
          IconButton(
            tooltip: '保存并归档',
            icon: const Icon(Icons.check_rounded, color: Color(0xFFE09E00)),
            onPressed: () async {
              await _saveDoc();
              if (mounted) Navigator.of(context).pop(true);
            },
          ),
        ],
      ),
      body: Column(children: [
        // 页面缩略图条
        SizedBox(
          height: 76,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            itemCount: doc.pages.length,
            itemBuilder: (context, i) {
              final selected = i == cur;
              return GestureDetector(
                onTap: () => _switchPage(i),
                child: Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    border: Border.all(
                        color: selected ? const Color(0xFFFFB300) : Colors.white24,
                        width: selected ? 2 : 1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.memory(doc.pages[i].bytes,
                        width: 54, fit: BoxFit.cover),
                  ),
                ),
              );
            },
          ),
        ),
        // 主预览区
        Expanded(
          child: Stack(children: [
            if (busy)
              const Center(
                  child: CircularProgressIndicator(color: Color(0xFFFFB300)))
            else if (d != null)
              Center(child: _buildEditor(d))
            else
              const Center(child: Text('图片无法显示', style: TextStyle(color: Colors.white54))),
            Positioned(
              right: 16, bottom: 16,
              child: Text(
                '${_comparing ? "【对比原图】" : ""}第 ${cur + 1}/${doc.pages.length} 页 · ${d != null ? '${d.width}×${d.height}' : ''}',
                style: TextStyle(color: _comparing ? const Color(0xFFFFB300) : Colors.white54, fontSize: 12),
              ),
            ),
            if (_pendingSig != null || _pendingSeal != null)
              Positioned(
                top: 12, left: 0, right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xCCFFB300),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                        _pendingSeal != null
                            ? (_sealAllPages
                                ? '点击页面放置印章到全部 ${doc.pages.length} 页（再点「印章」取消）'
                                : '点击页面放置印章（再点「印章」取消）')
                            : '点击页面放置签名（再点「签名」取消）',
                        style: const TextStyle(color: Colors.white, fontSize: 12)),
                  ),
                ),
              ),
            if (_annoMode.isNotEmpty && _pendingSig == null && _pendingSeal == null)
              Positioned(
                top: 12, left: 0, right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xCCFFB300),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                        _annoMode == 'text'
                            ? '点击页面放置批注文字'
                            : '在页面拖动绘制${kAnnoModes.firstWhere((m) => m[0] == _annoMode)[1]}',
                        style: const TextStyle(color: Colors.white, fontSize: 12)),
                  ),
                ),
              ),
          ]),
        ),
        // 底部工具区（白色圆角）：滤镜+去阴影行 / 矫正行 / 编辑保存行，与桌面工作台对应
        SafeArea(
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, -2))],
            ),
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // 第一行：图像滤镜 + 去阴影（桌面同款分组）
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final f in ['原图', '增强', '柔和', '增亮', '灰度', '黑白'])
                    _filterChip(f),
                  const SizedBox(width: 4),
                  Container(width: 1, height: 22, color: const Color(0xFFE2E6EC)),
                  const SizedBox(width: 4),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Text('去阴影',
                        style: TextStyle(fontSize: 12, color: Color(0xFF8A93A0),
                            fontWeight: FontWeight.w600)),
                  ),
                  for (final s in [[0, '关'], [15, '轻'], [30, '中'], [55, '强']])
                    _shadowChip(s[0] as int, s[1] as String),
                ]),
              ),
              const SizedBox(height: 4),
              // 第二行：校直/矫正 + 对比 + 重置 + 页管理（桌面同款）
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  _toolBtn(Icons.crop_free, '自动检测', _doDetect),
                  _toolBtn(Icons.straighten, '校直', () => _apply(_doDeskew)),
                  _toolBtn(Icons.waves, '展平', () => _apply(_doDewarp)),
                  _toolBtn(Icons.done_all, '拉正', () => _apply(_doWarp),
                      highlight: editCorners && corners != null),
                  _toolBtn(Icons.rotate_left, '90°', () => _apply(() async => _doRotate(1))),
                  _toolBtn(Icons.refresh, '180°', () => _apply(() async => _doRotate(2))),
                  _toolBtn(Icons.border_style, '去背景', () => _apply(_doRemoveBg)),
                  _toolBtn(Icons.auto_awesome, '一键处理', () => _apply(_doAutoFix),
                      highlight: true),
                  _toolBtn(Icons.compare, _comparing ? '退出对比' : '前后对比',
                      () => setState(() { _comparing = !_comparing; }),
                      highlight: _comparing),
                  _toolBtn(Icons.restart_alt, '重置本页', () => _apply(_restoreOriginal)),
                  _toolBtn(Icons.undo, '撤销', _doUndo),
                  _toolBtn(Icons.delete_outline, '删页', _deletePage),
                ]),
              ),
              const SizedBox(height: 4),
              // 第三行：编辑/盖章 + 保存（桌面同款）
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  _toolBtn(Icons.text_fields, '识别文字', _doOcr),
                  _toolBtn(Icons.draw_outlined, '批注', _openAnnoPanel,
                      highlight: _annoMode.isNotEmpty),
                  _toolBtn(Icons.gesture, '签字', _startSignature,
                      highlight: _pendingSig != null),
                  _toolBtn(Icons.approval, '印章', _startSeal,
                      highlight: _pendingSeal != null),
                  _toolBtn(Icons.photo_camera, '拍照加页', () => _addPage(camera: true)),
                  _toolBtn(Icons.photo_library, '相册加页', () => _addPage(camera: false)),
                  _toolBtn(Icons.picture_as_pdf, '保存PDF', _exportPdf),
                  _toolBtn(Icons.image_outlined, '保存当前页', _exportCurrentPage),
                  _toolBtn(Icons.ios_share, '导出图片', _exportImages),
                ]),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _buildEditor(DecodedImage d) {
    return LayoutBuilder(builder: (context, box) {
      final cw = box.maxWidth, ch = box.maxHeight;
      final scale = math.min(cw / d.width, ch / d.height);
      final dispW = d.width * scale, dispH = d.height * scale;
      final offX = (cw - dispW) / 2, offY = (ch - dispH) / 2;
      final cns = corners;
      Pt toImagePx(Offset p) => Pt(
          ((p.dx - offX) / dispW * d.width).clamp(0.0, d.width - 1.0),
          ((p.dy - offY) / dispH * d.height).clamp(0.0, d.height - 1.0));
      return GestureDetector(
        onTapUp: (details) {
          final seal = _pendingSeal;
          final sig = _pendingSig;
          if (_annoMode == 'text' && seal == null && sig == null && !editCorners) {
            final p = details.localPosition;
            final cx = ((p.dx - offX) / dispW).clamp(0.0, 1.0);
            final cy = ((p.dy - offY) / dispH).clamp(0.0, 1.0);
            _apply(() => _placeText(cx, cy));
            return;
          }
          if ((seal == null && sig == null) || editCorners) return;
          final p = details.localPosition;
          final cx = ((p.dx - offX) / dispW).clamp(0.0, 1.0);
          final cy = ((p.dy - offY) / dispH).clamp(0.0, 1.0);
          if (seal != null) {
            _placeSeal(seal, cx, cy);
          } else if (sig != null) {
            _placeSignature(sig, cx, cy);
          }
        },
        onPanStart: (details) {
          if (editCorners && cns != null) {
            final p = details.localPosition;
            int? best; var bestD = 1e18;
            for (var i = 0; i < 4; i++) {
              final cp = Pt(offX + cns[i].x * dispW, offY + cns[i].y * dispH);
              final dx = p.dx - cp.x, dy = p.dy - cp.y;
              final dist = dx * dx + dy * dy;
              if (dist < bestD) { bestD = dist; best = i; }
            }
            if (best != null && bestD < 80 * 80) {
              _dragCorner = best;
              return;
            }
          }
          if (_annoMode.isNotEmpty && _annoMode != 'text' &&
              _pendingSig == null && _pendingSeal == null) {
            final p = toImagePx(details.localPosition);
            if (_annoMode == 'pen') {
              _annoPts = [p];
            } else {
              _annoStart = p;
              _annoPts = [p, p]; // 起点终点同点，拖动时更新终点
            }
          }
        },
        onPanUpdate: (details) {
          final idx = _dragCorner;
          if (editCorners && cns != null && idx != null) {
            final p = details.localPosition;
            setState(() {
              corners![idx] = Pt(
                ((p.dx - offX) / dispW).clamp(0.0, 1.0),
                ((p.dy - offY) / dispH).clamp(0.0, 1.0),
              );
            });
            return;
          }
          if (_annoMode == 'pen' && _annoPts != null) {
            _annoPts!.add(toImagePx(details.localPosition));
          } else if (_annoMode != '' && _annoMode != 'text' && _annoPts != null) {
            _annoPts![1] = toImagePx(details.localPosition); // 形状终点实时更新
          }
        },
        onPanEnd: (_) {
          if (_dragCorner != null) {
            _dragCorner = null;
            return;
          }
          if (_annoMode != '' && _annoMode != 'text') {
            _commitAnnoShape();
          }
        },
        child: Stack(children: [
          Positioned(
            left: offX, top: offY, width: dispW, height: dispH,
            child: _comparing && _original[cur] != null
                ? Image.memory(_original[cur]!, fit: BoxFit.fill)
                : Image.memory(page.bytes, fit: BoxFit.fill),
          ),
          if (cns != null)
            Positioned.fill(
              child: CustomPaint(
                painter: _CornerPainter(
                    corners: cns, offset: Offset(offX, offY),
                    size: Size(dispW, dispH), drag: _dragCorner),
              ),
            ),
        ]),
      );
    });
  }

  /// 滤镜 chip（竹子扫描：选中黄底白字）
  Widget _filterChip(String name) {
    final selected = _filter == name;
    return GestureDetector(
      onTap: () => _apply(() => _applyFilter(name)),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFB300) : const Color(0xFFF2F4F7),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(name,
            style: TextStyle(
                fontSize: 13,
                color: selected ? Colors.white : const Color(0xFF3A414B),
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal)),
      ),
    );
  }

  /// 去阴影 chip（关/轻/中/强）
  Widget _shadowChip(int strength, String label) {
    final selected = _shadow == strength;
    return GestureDetector(
      onTap: () => _apply(() => _doShadow(strength)),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF2B2F36) : const Color(0xFFF2F4F7),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 13,
                color: selected ? Colors.white : const Color(0xFF3A414B))),
      ),
    );
  }

  Widget _toolBtn(IconData icon, String label, VoidCallback onTap,
      {bool highlight = false}) {
    return Material(
      color: highlight ? const Color(0xFFFFB300) : const Color(0xFFF2F4F7),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18,
                color: highlight ? Colors.white : const Color(0xFF3A414B)),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(
                color: highlight ? Colors.white : const Color(0xFF3A414B),
                fontSize: 13)),
          ]),
        ),
      ),
    );
  }

  /// 手写签名：弹出签名板，确定后进入"点击页面放置"状态
  Future<void> _startSignature() async {
    if (_pendingSig != null) {
      setState(() { _pendingSig = null; });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已取消签名')));
      return;
    }
    final strokes = await showDialog<List<List<SigPoint>>>(
      context: context,
      builder: (_) => const _SignaturePadDialog(),
    );
    if (strokes == null || strokes.isEmpty || !mounted) return;
    final sig = rasterizeSignature(strokes);
    if (sig == null) return;
    setState(() {
      _pendingSig = sig;
      _pendingSeal = null;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('点击页面放置签名')));
  }

  void _placeSignature(SignatureImage sig, double cx, double cy) {
    final d = dec;
    if (d == null) return;
    _pushUndo();
    final out = compositeSignature(d.rgba, d.width, d.height, sig, cx, cy);
    page.bytes = encodeJpegRgba(out, d.width, d.height);
    setState(() {
      dec = DecodedImage(out, d.width, d.height);
      _pendingSig = null;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已添加签名')));
  }

  /// 印章：相册选图 → 去白底 → 选择作用范围 → 点击页面放置
  Future<void> _startSeal() async {
    if (_pendingSeal != null) {
      setState(() { _pendingSeal = null; });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已取消印章')));
      return;
    }
    final XFile? file;
    try {
      file = await ImagePicker().pickImage(source: ImageSource.gallery);
    } catch (_) {
      return;
    }
    if (file == null || !mounted) return;
    SealImage? seal;
    try {
      final bytes = await file.readAsBytes();
      final d = decodeToRgba(bytes);
      seal = prepareSeal(d.rgba, d.width, d.height);
    } catch (_) {
      seal = null;
    }
    if (!mounted) return;
    if (seal == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('未在图片中检测到印章内容')));
      return;
    }
    final scope = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.description_outlined, color: Color(0xFFE09E00)),
            title: const Text('仅当前页'),
            onTap: () => Navigator.pop(ctx, 'one'),
          ),
          ListTile(
            leading: const Icon(Icons.copy_all_outlined, color: Color(0xFF1CAA70)),
            title: Text('全部 ${doc.pages.length} 页（每页同一位置）'),
            onTap: () => Navigator.pop(ctx, 'all'),
          ),
        ]),
      ),
    );
    if (scope == null || !mounted) return;
    setState(() {
      _pendingSeal = seal;
      _pendingSig = null;
      _sealAllPages = scope == 'all';
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('点击页面放置印章')));
  }

  Future<void> _placeSeal(SealImage seal, double cx, double cy) async {
    if (busy) return;
    final all = _sealAllPages;
    setState(() { busy = true; });
    try {
      if (all) {
        for (var i = 0; i < doc.pages.length; i++) {
          final p = doc.pages[i];
          final DecodedImage d;
          if (i == cur && dec != null) {
            d = dec!;
          } else {
            d = decodeToRgba(p.bytes);
          }
          _pushUndoAt(i, Uint8List.fromList(p.bytes));
          final out = compositeSeal(d.rgba, d.width, d.height, seal, cx, cy);
          p.bytes = encodeJpegRgba(out, d.width, d.height);
        }
        _pendingSeal = null;
        await _loadCurrent();
      } else {
        final d = dec;
        if (d == null) return;
        _pushUndo();
        final out = compositeSeal(d.rgba, d.width, d.height, seal, cx, cy);
        page.bytes = encodeJpegRgba(out, d.width, d.height);
        dec = DecodedImage(out, d.width, d.height);
        _pendingSeal = null;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(all ? '已为全部 ${doc.pages.length} 页盖章' : '已添加印章')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('盖章失败：$e')));
      }
    } finally {
      if (mounted) setState(() { busy = false; });
    }
  }

  String _safeName(String name) =>
      name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

  Future<void> _editTitle() async {
    final ctrl = TextEditingController(text: doc.title);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('文档标题'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('确定')),
        ],
      ),
    );
    if (v != null && v.isNotEmpty) {
      setState(() {
        doc.title = v;
        doc.category = ArchiveStore.suggestCategory(v);
      });
    }
  }
}

class _CornerPainter extends CustomPainter {
  final List<Pt> corners;
  final Offset offset;
  final Size size;
  final int? drag;
  _CornerPainter({required this.corners, required this.offset, required this.size, this.drag});

  @override
  void paint(Canvas canvas, _) {
    final quad = corners.map((p) => Offset(offset.dx + p.x * size.width,
        offset.dy + p.y * size.height)).toList();
    final line = Paint()
      ..color = const Color(0xFFFFB300)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final path = Path()
      ..addPolygon(quad, true);
    canvas.drawPath(path, line);
    for (var i = 0; i < 4; i++) {
      final active = i == drag;
      canvas.drawCircle(
          quad[i], active ? 12 : 9,
          Paint()..color = active ? const Color(0xFFFFB300) : Colors.white);
      canvas.drawCircle(
          quad[i], active ? 12 : 9,
          Paint()
            ..color = const Color(0xFFE09E00)
            ..style = PaintingStyle.stroke..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(covariant _CornerPainter old) =>
      old.corners != corners || old.drag != drag || old.offset != offset;
}

/// 手写签名板：在白色画布上手指书写，确定返回归一化笔画
class _SignaturePadDialog extends StatefulWidget {
  const _SignaturePadDialog();

  @override
  State<_SignaturePadDialog> createState() => _SignaturePadDialogState();
}

class _SignaturePadDialogState extends State<_SignaturePadDialog> {
  final List<List<SigPoint>> _strokes = [];

  void _onPanStart(DragStartDetails d, Size size) {
    final s = size.width;
    setState(() {
      _strokes.add([SigPoint(
        (d.localPosition.dx / s).clamp(0.0, 1.0),
        (d.localPosition.dy / s).clamp(0.0, 1.0),
      )]);
    });
  }

  void _onPanUpdate(DragUpdateDetails d, Size size) {
    if (_strokes.isEmpty) return;
    final s = size.width;
    setState(() {
      _strokes.last.add(SigPoint(
        (d.localPosition.dx / s).clamp(0.0, 1.0),
        (d.localPosition.dy / s).clamp(0.0, 1.0),
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('手写签名',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('在下方白色区域用手指书写',
              style: TextStyle(fontSize: 12, color: Color(0xFF6B7A8F))),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (ctx, box) {
            final size = Size(box.maxWidth, 240);
            return ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: GestureDetector(
                onPanStart: (d) => _onPanStart(d, size),
                onPanUpdate: (d) => _onPanUpdate(d, size),
                child: Container(
                  width: size.width,
                  height: size.height,
                  color: const Color(0xFFF7F9FC),
                  child: CustomPaint(
                    size: size,
                    painter: _SignaturePainter(_strokes),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(
              onPressed: () => setState(_strokes.clear),
              child: const Text('清除'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, _strokes),
              child: const Text('确定'),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _SignaturePainter extends CustomPainter {
  final List<List<SigPoint>> strokes;
  _SignaturePainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF1F2937)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        final p = Offset(stroke[0].x * size.width, stroke[0].y * size.width);
        canvas.drawCircle(p, 2.5, Paint()..color = const Color(0xFF1F2937));
        continue;
      }
      final path = Path()
        ..moveTo(stroke[0].x * size.width, stroke[0].y * size.width);
      for (var i = 1; i < stroke.length; i++) {
        path.lineTo(stroke[i].x * size.width, stroke[i].y * size.width);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter old) => true;
}
