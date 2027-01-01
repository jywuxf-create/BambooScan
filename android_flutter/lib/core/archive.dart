import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 分类常量（与桌面版归档库一致）
const kCategories = ['其他', '合同', '发票', '证明', '证件'];

const kCategoryColors = {
  '合同': Color(0xFF2F7CF6),
  '发票': Color(0xFFE5A00D),
  '证明': Color(0xFF1CAA70),
  '证件': Color(0xFF8B5CF6),
  '其他': Color(0xFF6B7A8F),
};

/// 单页扫描件
class ScanPage {
  Uint8List bytes; // 当前状态 JPEG
  Uint8List? original; // 原始 JPEG（撤销用）
  ScanPage(this.bytes, [this.original]);
}

/// 一份多页文档
class ScanDoc {
  final String id;
  String title;
  String category;
  final DateTime createdAt;
  final List<ScanPage> pages;
  String ocrText; // 本地 OCR 识别出的文字（用于标题/分类建议和搜索）
  ScanDoc({
    required this.id,
    required this.title,
    required this.category,
    required this.createdAt,
    required this.pages,
    this.ocrText = '',
  });
}

/// 归档库：图片存文件、元数据存 library.json（对应桌面版 uArchive 的结构）
class ArchiveStore extends ChangeNotifier {
  final List<ScanDoc> docs = [];
  Directory? _root;

  Directory get root => _root!;

  Future<void> init() async {
    final base = await getApplicationDocumentsDirectory();
    _root = Directory('${base.path}/archive');
    await _root!.create(recursive: true);
    await _load();
  }

  File _metaFile() => File('${_root!.path}/library.json');

  Future<void> _load() async {
    docs.clear();
    final f = _metaFile();
    if (!f.existsSync()) return;
    try {
      final data = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      for (final d in (data['docs'] as List? ?? [])) {
        final m = d as Map<String, dynamic>;
        final pages = <ScanPage>[];
        for (final p in (m['pages'] as List? ?? [])) {
          final pf = File('${_root!.path}/${m['id']}/${p as String}');
          if (pf.existsSync()) {
            pages.add(ScanPage(await pf.readAsBytes()));
          }
        }
        if (pages.isEmpty) continue;
        docs.add(ScanDoc(
          id: m['id'] as String,
          title: m['title'] as String,
          category: m['category'] as String,
          createdAt:
              DateTime.parse(m['createdAt'] as String),
          pages: pages,
          ocrText: (m['text'] as String?) ?? '',
        ));
      }
      docs.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (_) {
      // 元数据损坏时保持空库，不崩溃
    }
  }

  Future<void> _save() async {
    final list = docs.map((d) => {
          'id': d.id,
          'title': d.title,
          'category': d.category,
          'createdAt': d.createdAt.toIso8601String(),
          'pages': [
            for (var i = 0; i < d.pages.length; i++) 'page_$i.jpg'
          ],
          'text': d.ocrText,
        }).toList();
    await _metaFile().writeAsString(jsonEncode({'docs': list}));
  }

  String _newId() => 'doc_${DateTime.now().millisecondsSinceEpoch}';

  /// 新建文档（新建即归档）
  Future<ScanDoc> addDoc({
    required String title,
    required String category,
    required List<ScanPage> pages,
    String ocrText = '',
  }) async {
    final doc = ScanDoc(
      id: _newId(),
      title: title,
      category: category,
      createdAt: DateTime.now(),
      pages: pages,
      ocrText: ocrText,
    );
    docs.insert(0, doc);
    await _writeDocFiles(doc);
    await _save();
    notifyListeners();
    return doc;
  }

  /// 更新文档（编辑后保存，重建页面文件）
  Future<void> updateDoc(ScanDoc doc) async {
    final dir = Directory('${_root!.path}/${doc.id}');
    if (dir.existsSync()) {
      await dir.delete(recursive: true);
    }
    await _writeDocFiles(doc);
    await _save();
    notifyListeners();
  }

  Future<void> _writeDocFiles(ScanDoc doc) async {
    final dir = Directory('${_root!.path}/${doc.id}');
    await dir.create(recursive: true);
    for (var i = 0; i < doc.pages.length; i++) {
      await File('${dir.path}/page_$i.jpg')
          .writeAsBytes(doc.pages[i].bytes, flush: true);
    }
  }

  Future<void> deleteDoc(ScanDoc doc) async {
    docs.remove(doc);
    final dir = Directory('${_root!.path}/${doc.id}');
    if (dir.existsSync()) {
      await dir.delete(recursive: true);
    }
    await _save();
    notifyListeners();
  }

  /// 从 OCR 文本里挑一个像标题的短行；没有合适行则返回 fallback
  static String suggestTitleFromOcr(String text, String fallback) {
    final lines = text.split('\n');
    const keys = [
      '发票', '合同', '协议', '证明', '证书', '身份证', '营业执照',
      '收据', '订单', '通行证', '许可证', '驾驶证', '行驶证',
    ];
    for (final raw in lines) {
      final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (line.length < 4 || line.length > 24) continue;
      if (keys.any(line.contains)) return line;
    }
    for (final raw in lines) {
      final line = raw.trim();
      if (line.length >= 4 && line.length <= 14) {
        final cjk = line.runes.where((r) => r >= 0x4E00).length;
        if (cjk >= 2) return line;
      }
    }
    return fallback;
  }

  /// 按标题/文件名关键词建议分类（与桌面版一致的关键词规则）
  static String suggestCategory(String name) {
    final n = name.toLowerCase();
    bool any(List<String> keys) => keys.any(n.contains);
    if (any(['发票', '增值税', '收据', '票据', 'invoice', 'fapiao'])) return '发票';
    if (any(['身份证', '证件', '执照', '护照', '户口', '许可证', '资格证', '证书', 'idcard'])) {
      return '证件';
    }
    if (any(['合同', '协议', '订单', '订货', '采购', 'contract'])) return '合同';
    if (any(['证明', '在职', '收入', '户籍', '居住', '结婚', '出生', 'certificate', 'cert'])) {
      return '证明';
    }
    return '其他';
  }
}
