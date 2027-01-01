import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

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

class EditorPage extends StatefulWidget {
  final ArchiveStore store;
  final ScanDoc doc;
  final bool isNew;
  const EditorPage({super.key, required this.store, required this.doc, this.isNew = false});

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

  ScanDoc get doc => widget.doc;
  ScanPage get page => doc.pages[cur];

  @override
  void initState() {
    super.initState();
    _loadCurrent();
  }

  Future<void> _loadCurrent() async {
    setState(() { busy = true; corners = null; });
    try {
      dec = decodeToRgba(page.bytes);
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
    setState(() { cur = i; });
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

  Future<void> _doEnhance() async {
    final d = dec;
    if (d == null) return;
    final e = enhance(d.rgba, d.width, d.height);
    _pushUndo();
    page.bytes = encodeJpegRgba(e, d.width, d.height);
    dec = DecodedImage(e, d.width, d.height);
    setState(() {});
  }

  Future<void> _doBinarize() async {
    final d = dec;
    if (d == null) return;
    final b = binarize(d.rgba, d.width, d.height);
    _pushUndo();
    page.bytes = encodeJpegRgba(b, d.width, d.height);
    dec = DecodedImage(b, d.width, d.height);
    setState(() {});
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
      final base = await widget.store.root.parent.create(recursive: true);
      final dir = Directory('${base.path}/exports');
      await dir.create(recursive: true);
      final stamp = DateTime.now()
          .toIso8601String()
          .substring(0, 19)
          .replaceAll(RegExp(r'[:T]'), '-');
      final f = File('${dir.path}/${_safeName(doc.title)}_$stamp.pdf');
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

  @override
  Widget build(BuildContext context) {
    final d = dec;
    return Scaffold(
      backgroundColor: const Color(0xFF1C2230),
      appBar: AppBar(
        backgroundColor: const Color(0xFF2F7CF6),
        foregroundColor: Colors.white,
        title: InkWell(
          onTap: () => _editTitle(),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
                child: Text(doc.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis)),
            const Icon(Icons.edit, size: 16),
          ]),
        ),
        actions: [
          DropdownButton<String>(
            value: doc.category,
            dropdownColor: const Color(0xFF26303F),
            underline: const SizedBox.shrink(),
            icon: const Icon(Icons.arrow_drop_down, color: Colors.white),
            style: const TextStyle(color: Colors.white),
            items: [
              for (final c in kCategories)
                DropdownMenuItem(value: c, child: Text('  $c  '))
            ],
            onChanged: (v) => setState(() { if (v != null) doc.category = v; }),
          ),
          IconButton(
            tooltip: '保存并归档',
            icon: const Icon(Icons.save),
            onPressed: () async {
              await _saveDoc();
              if (mounted) Navigator.of(context).pop(true);
            },
          ),
          IconButton(
            tooltip: '导出 PDF',
            icon: const Icon(Icons.picture_as_pdf),
            onPressed: _exportPdf,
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
                        color: selected ? const Color(0xFF4C9EFF) : Colors.white24,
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
                  child: CircularProgressIndicator(color: Color(0xFF4C9EFF)))
            else if (d != null)
              Center(child: _buildEditor(d))
            else
              const Center(child: Text('图片无法显示', style: TextStyle(color: Colors.white54))),
            Positioned(
              right: 16, bottom: 16,
              child: Text(
                '第 ${cur + 1}/${doc.pages.length} 页 · ${d != null ? '${d.width}×${d.height}' : ''}',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ),
            if (_pendingSig != null || _pendingSeal != null)
              Positioned(
                top: 12, left: 0, right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xCC2F7CF6),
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
          ]),
        ),
        // 工具条
        SafeArea(
          child: Container(
            color: const Color(0xFF222A38),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              _toolBtn(Icons.crop_free, '自动四角', _doDetect),
              _toolBtn(Icons.done_all, '拉正', () => _apply(_doWarp),
                  highlight: editCorners && corners != null),
              _toolBtn(Icons.rotate_left, '左转', () => _apply(() async => _doRotate(1))),
              _toolBtn(Icons.rotate_right, '右转', () => _apply(() async => _doRotate(3))),
              _toolBtn(Icons.auto_fix_high, '增强', _doEnhance),
              _toolBtn(Icons.contrast, '黑白', _doBinarize),
              _toolBtn(Icons.undo, '撤销', _doUndo),
              _toolBtn(Icons.delete_outline, '删页', _deletePage),
              _toolBtn(Icons.photo_camera, '拍照加页', () => _addPage(camera: true)),
              _toolBtn(Icons.photo_library, '相册加页', () => _addPage(camera: false)),
              _toolBtn(Icons.text_fields, '识别文字', _doOcr),
              _toolBtn(Icons.gesture, '签名', _startSignature,
                  highlight: _pendingSig != null),
              _toolBtn(Icons.approval, '印章', _startSeal,
                  highlight: _pendingSeal != null),
              _toolBtn(Icons.image_outlined, '存图片', _exportImages),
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
      return GestureDetector(
        onTapUp: (details) {
          final seal = _pendingSeal;
          final sig = _pendingSig;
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
          if (!editCorners || cns == null) return;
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
          }
        },
        onPanUpdate: (details) {
          final idx = _dragCorner;
          if (!editCorners || cns == null || idx == null) return;
          final p = details.localPosition;
          setState(() {
            corners![idx] = Pt(
              ((p.dx - offX) / dispW).clamp(0.0, 1.0),
              ((p.dy - offY) / dispH).clamp(0.0, 1.0),
            );
          });
        },
        onPanEnd: (_) => _dragCorner = null,
        child: Stack(children: [
          Positioned(
            left: offX, top: offY, width: dispW, height: dispH,
            child: Image.memory(page.bytes, fit: BoxFit.fill),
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

  Widget _toolBtn(IconData icon, String label, VoidCallback onTap,
      {bool highlight = false}) {
    return Material(
      color: highlight ? const Color(0xFF2F7CF6) : Colors.white10,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: Colors.white),
            const SizedBox(width: 5),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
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
            leading: const Icon(Icons.description_outlined, color: Color(0xFF2F7CF6)),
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

  Future<void> _exportImages() async {
    if (busy) return;
    setState(() { busy = true; });
    try {
      final base = await widget.store.root.parent.create(recursive: true);
      final dir = Directory('${base.path}/exports');
      await dir.create(recursive: true);
      final stamp = DateTime.now()
          .toIso8601String()
          .substring(0, 19)
          .replaceAll(RegExp(r'[:T]'), '-');
      final baseName = _safeName(doc.title);
      final files = <XFile>[];
      for (var i = 0; i < doc.pages.length; i++) {
        final f = File('${dir.path}/${baseName}_${stamp}_p${i + 1}.jpg');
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
      ..color = const Color(0xFF4C9EFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final path = Path()
      ..addPolygon(quad, true);
    canvas.drawPath(path, line);
    for (var i = 0; i < 4; i++) {
      final active = i == drag;
      canvas.drawCircle(
          quad[i], active ? 12 : 9,
          Paint()..color = active ? const Color(0xFF4C9EFF) : Colors.white);
      canvas.drawCircle(
          quad[i], active ? 12 : 9,
          Paint()
            ..color = const Color(0xFF2F7CF6)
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
