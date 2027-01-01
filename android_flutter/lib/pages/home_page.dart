import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/archive.dart';
import '../core/ocr.dart';
import 'editor_page.dart';

/// 布丁扫描风格首页：浅灰底 + 橙黄主色 + 拟态功能卡
/// 底部三键导航：首页 / 中央黄色相机 / 文档
class HomePage extends StatefulWidget {
  final ArchiveStore store;
  const HomePage({super.key, required this.store});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0; // 0 首页 1 文档
  String category = '全部文档';
  String keyword = '';

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.store.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  List<ScanDoc> get _filtered {
    final kw = keyword.trim().toLowerCase();
    return widget.store.docs.where((d) {
      if (category != '全部文档' && d.category != category) return false;
      if (kw.isEmpty) return true;
      return d.title.toLowerCase().contains(kw) ||
          d.ocrText.toLowerCase().contains(kw);
    }).toList();
  }

  Future<void> _newScan({bool autoOcr = false}) async {
    final picker = ImagePicker();
    final f = await picker.pickImage(source: ImageSource.camera, imageQuality: 92);
    final files = f == null ? <XFile>[] : [f];
    if (files.isEmpty || !mounted) return;
    await _createDoc(files, autoOcr: autoOcr);
  }

  Future<void> _importGallery() async {
    final files = await ImagePicker().pickMultiImage(imageQuality: 92);
    if (files.isEmpty || !mounted) return;
    await _createDoc(files);
  }

  /// 拍照/导入 → OCR 建议标题与分类 → 进入编辑页
  Future<void> _createDoc(List<XFile> files, {bool autoOcr = false}) async {
    final pages = <ScanPage>[];
    for (final f in files) {
      final bytes = await f.readAsBytes();
      pages.add(ScanPage(bytes, bytes));
    }
    final stamp = DateTime.now();
    final defaultTitle =
        '扫描_${stamp.month.toString().padLeft(2, '0')}${stamp.day.toString().padLeft(2, '0')}'
        '_${stamp.hour.toString().padLeft(2, '0')}${stamp.minute.toString().padLeft(2, '0')}';
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('正在识别文字…'), duration: Duration(seconds: 2)));
    }
    final ocrText = await LocalOcr.recognizeJpeg(pages.first.bytes);
    final title = ArchiveStore.suggestTitleFromOcr(ocrText, defaultTitle);
    final cat = ocrText.isNotEmpty
        ? ArchiveStore.suggestCategory(ocrText)
        : ArchiveStore.suggestCategory(title);
    final doc = ScanDoc(
      id: 'working',
      title: title,
      category: cat,
      createdAt: stamp,
      pages: pages,
      ocrText: ocrText.trim(),
    );
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(
      builder: (_) => EditorPage(store: widget.store, doc: doc,
          isNew: true, autoOcr: autoOcr),
    ));
    setState(() {});
  }

  Future<void> _openDoc(ScanDoc doc) async {
    await Navigator.push(context, MaterialPageRoute(
      builder: (_) => EditorPage(store: widget.store, doc: doc),
    ));
    setState(() {});
  }

  Future<void> _docMenu(ScanDoc doc) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('打开编辑'),
              onTap: () => Navigator.pop(ctx, 'edit')),
          ListTile(
              leading: const Icon(Icons.drive_file_move_outline),
              title: const Text('移动分类…'),
              onTap: () => Navigator.pop(ctx, 'move')),
          ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('删除', style: TextStyle(color: Colors.red)),
              onTap: () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'edit') return _openDoc(doc);
    if (action == 'move') {
      final v = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('移动到分类'),
          children: [
            for (final c in kCategories)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, c),
                child: Text(c),
              ),
          ],
        ),
      );
      if (v != null) {
        setState(() { doc.category = v; });
        await widget.store.updateDoc(doc);
      }
      return;
    }
    if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('删除归档'),
          content: Text('确定删除「${doc.title}」？该操作不可撤销。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
          ],
        ),
      );
      if (ok == true) await widget.store.deleteDoc(doc);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      body: tab == 0 ? _homeTab() : _docsTab(),
      bottomNavigationBar: _bottomBar(),
    );
  }

  // ---------------- 首页 tab ----------------

  Widget _homeTab() {
    final recent = _filtered.take(6).toList();
    return SafeArea(
      child: ListView(padding: EdgeInsets.zero, children: [
        // 顶部标题
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
          child: Row(children: [
            const Text('竹子扫描',
                style: TextStyle(
                    fontSize: 24, fontWeight: FontWeight.bold,
                    color: Color(0xFF2B2F36))),
            const Spacer(),
            GestureDetector(
              onTap: _importGallery,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: const [
                    BoxShadow(color: Color(0x14218A00), blurRadius: 8, offset: Offset(0, 2)),
                  ],
                ),
                child: Row(children: const [
                  Icon(Icons.photo_library_outlined, size: 16, color: Color(0xFFE09E00)),
                  SizedBox(width: 4),
                  Text('相册导入',
                      style: TextStyle(fontSize: 12, color: Color(0xFF5A6472))),
                ]),
              ),
            ),
          ]),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: Text('让文档井井有条',
              style: TextStyle(fontSize: 13, color: Color(0xFF8A93A0))),
        ),
        // 四大功能格（2×2 拟态卡片）
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(child: _featureCard(
                Icons.document_scanner_rounded, '文档扫描', '文档、发票、合同扫描',
                const Color(0xFFFFB300), () => _newScan())),
            const SizedBox(width: 12),
            Expanded(child: _featureCard(
                Icons.text_fields_rounded, '文字提取', '书刊、截图提取文字',
                const Color(0xFF4C9EFF), () => _newScan(autoOcr: true))),
          ]),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(child: _featureCard(
                Icons.badge_outlined, '证件扫描', '证件、户口本电子版',
                const Color(0xFF1CAA70), () => _toast('证件扫描即将上线'))),
            const SizedBox(width: 12),
            Expanded(child: _featureCard(
                Icons.table_chart_outlined, '表格识别', '清单、课表转 Excel',
                const Color(0xFF9B6BF3), () => _toast('表格识别即将上线'))),
          ]),
        ),
        // 最近文档
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
          child: Row(children: [
            const Text('最近文档',
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w600,
                    color: Color(0xFF2B2F36))),
            const Spacer(),
            GestureDetector(
              onTap: () => setState(() { tab = 1; }),
              child: const Text('全部 >',
                  style: TextStyle(fontSize: 12, color: Color(0xFF8A93A0))),
            ),
          ]),
        ),
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 30, 20, 40),
            child: Column(children: const [
              Icon(Icons.document_scanner_outlined, size: 56, color: Color(0xFFB6C0CE)),
              SizedBox(height: 12),
              Text('暂无文档，点下方黄色相机开始扫描',
                  style: TextStyle(color: Color(0xFF8A93A0), fontSize: 13)),
            ]),
          )
        else
          SizedBox(
            height: 168,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: recent.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, i) => SizedBox(
                width: 118,
                child: _DocCard(
                  doc: recent[i],
                  onTap: () => _openDoc(recent[i]),
                  onLongPress: () => _docMenu(recent[i]),
                ),
              ),
            ),
          ),
        const SizedBox(height: 16),
      ]),
    );
  }

  Widget _featureCard(IconData icon, String title, String subtitle,
      Color color, VoidCallback onTap) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      elevation: 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: Colors.white,
            boxShadow: const [
              // 拟态：外凸柔和双影
              BoxShadow(color: Color(0x1E5B6472), blurRadius: 10, offset: Offset(3, 3)),
              BoxShadow(color: Color(0x66FFFFFF), blurRadius: 6, offset: Offset(-3, -3)),
            ],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 42, height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 24, color: color),
            ),
            const SizedBox(height: 10),
            Text(title,
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600,
                    color: Color(0xFF2B2F36))),
            const SizedBox(height: 2),
            Text(subtitle,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Color(0xFF8A93A0))),
          ]),
        ),
      ),
    );
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 1)));
  }

  // ---------------- 文档 tab ----------------

  Widget _docsTab() {
    final docs = _filtered;
    return SafeArea(
      child: Column(children: [
        // 标题 + 搜索
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('全部文档（${docs.length}）',
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.bold,
                    color: Color(0xFF2B2F36))),
            const SizedBox(height: 12),
            TextField(
              onChanged: (v) => setState(() { keyword = v; }),
              style: const TextStyle(fontSize: 14, color: Color(0xFF1F2937)),
              decoration: InputDecoration(
                isDense: true,
                hintText: '搜索标题或文档内容',
                hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF9AA6B6)),
                prefixIcon: const Icon(Icons.search, size: 20, color: Color(0xFF9AA6B6)),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ]),
        ),
        // 分类栏
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final c in ['全部文档', ...kCategories])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(c),
                    selected: category == c,
                    selectedColor: const Color(0xFFFFB300),
                    checkmarkColor: Colors.white,
                    labelStyle: TextStyle(
                        color: category == c
                            ? Colors.white
                            : const Color(0xFF1F2937)),
                    onSelected: (_) => setState(() { category = c; }),
                  ),
                ),
            ]),
          ),
        ),
        Expanded(
          child: docs.isEmpty
              ? Center(
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.document_scanner_outlined,
                            size: 64, color: Color(0xFFB6C0CE)),
                        const SizedBox(height: 12),
                        Text(keyword.trim().isEmpty
                            ? '暂无文档，点下方黄色相机开始扫描'
                            : '没有匹配的文档',
                            style: const TextStyle(color: Color(0xFF8A93A0))),
                      ]),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 200,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.72),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final d = docs[i];
                    return _DocCard(
                      doc: d,
                      onTap: () => _openDoc(d),
                      onLongPress: () => _docMenu(d),
                    );
                  },
                ),
        ),
      ]),
    );
  }

  // ---------------- 底部三键导航 ----------------

  Widget _bottomBar() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, -2))],
      ),
      child: SafeArea(
        child: SizedBox(
          height: 64,
          child: Row(children: [
            Expanded(child: _navItem(Icons.home_rounded, '首页', tab == 0,
                () => setState(() { tab = 0; }))),
            // 中央黄色相机主按钮
            GestureDetector(
              onTap: () => _newScan(),
              behavior: HitTestBehavior.opaque,
              child: SizedBox(
                width: 76,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFFFFC53D), Color(0xFFF5A400)]),
                      boxShadow: [
                        BoxShadow(
                            color: const Color(0xFFFFB300).withValues(alpha: 0.45),
                            blurRadius: 10,
                            offset: const Offset(0, 3))
                      ],
                    ),
                    child: const Icon(Icons.camera_alt_rounded,
                        color: Colors.white, size: 26),
                  ),
                  const SizedBox(height: 2),
                  const Text('扫描',
                      style: TextStyle(
                          fontSize: 11, color: Color(0xFFE09E00),
                          fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
            Expanded(child: _navItem(Icons.folder_rounded, '文档', tab == 1,
                () => setState(() { tab = 1; }))),
          ]),
        ),
      ),
    );
  }

  Widget _navItem(IconData icon, String label, bool active, VoidCallback onTap) {
    final color = active ? const Color(0xFFF5A400) : const Color(0xFF9AA6B6);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, size: 24, color: color),
        const SizedBox(height: 2),
        Text(label,
            style: TextStyle(
                fontSize: 11,
                color: color,
                fontWeight: active ? FontWeight.w600 : FontWeight.normal)),
      ]),
    );
  }
}

class _DocCard extends StatelessWidget {
  final ScanDoc doc;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  const _DocCard({required this.doc, required this.onTap, required this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final color = kCategoryColors[doc.category] ?? const Color(0xFF6B7A8F);
    final date = doc.createdAt.toIso8601String().substring(0, 10);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      elevation: 0.6,
      shadowColor: Colors.black26,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(12)),
              child: Image.memory(doc.pages.first.bytes, fit: BoxFit.cover),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(doc.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: Color(0xFF1F2937))),
              const SizedBox(height: 4),
              Row(children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                      color: color.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(4)),
                  child: Text(doc.category,
                      style: TextStyle(
                          fontSize: 10, color: color,
                          fontWeight: FontWeight.w600)),
                ),
                const Spacer(),
                Text('${doc.pages.length}页 · $date',
                    style: const TextStyle(
                        fontSize: 10, color: Color(0xFF6B7A8F))),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
