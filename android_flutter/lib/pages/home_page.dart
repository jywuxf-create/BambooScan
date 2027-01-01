import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/archive.dart';
import '../core/ocr.dart';
import 'editor_page.dart';

/// 归档库首页（对应桌面版的归档库视图：分类 + 文档卡片网格）
class HomePage extends StatefulWidget {
  final ArchiveStore store;
  const HomePage({super.key, required this.store});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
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

  Future<void> _newScan() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.photo_camera, color: Color(0xFF2F7CF6)),
              title: const Text('拍照扫描'),
              onTap: () => Navigator.pop(ctx, 'camera')),
          ListTile(
              leading: const Icon(Icons.photo_library, color: Color(0xFF1CAA70)),
              title: const Text('从相册导入'),
              onTap: () => Navigator.pop(ctx, 'gallery')),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    final picker = ImagePicker();
    List<XFile> files;
    if (action == 'camera') {
      final f = await picker.pickImage(source: ImageSource.camera, imageQuality: 92);
      files = f == null ? [] : [f];
    } else {
      files = await picker.pickMultiImage(imageQuality: 92);
    }
    if (files.isEmpty || !mounted) return;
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
    final category = ocrText.isNotEmpty
        ? ArchiveStore.suggestCategory(ocrText)
        : ArchiveStore.suggestCategory(title);
    final doc = ScanDoc(
      id: 'working',
      title: title,
      category: category,
      createdAt: stamp,
      pages: pages,
      ocrText: ocrText.trim(),
    );
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(
      builder: (_) => EditorPage(store: widget.store, doc: doc, isNew: true),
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
    final docs = _filtered;
    return Scaffold(
      backgroundColor: const Color(0xFFF3F5F9),
      appBar: AppBar(
        backgroundColor: const Color(0xFF2F7CF6),
        foregroundColor: Colors.white,
        title: const Text('竹子扫描',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      ),
      bottomNavigationBar: _bottomBar(),
      body: Column(children: [
        // 搜索框（按标题或 OCR 文本过滤）
        Container(
          color: const Color(0xFF2F7CF6),
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: TextField(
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
        ),
        // 分类栏
        Container(
          color: Colors.white,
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
                    selectedColor: const Color(0xFF2F7CF6),
                    labelStyle: TextStyle(
                        color: category == c ? Colors.white : const Color(0xFF1F2937)),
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
                            ? '暂无文档，点「新建扫描」开始'
                            : '没有匹配的文档',
                            style: const TextStyle(color: Color(0xFF6B7A8F))),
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

  /// 底部导航栏（布丁扫描风格：左 tab + 中央大扫描按钮 + 右 tab）
  Widget _bottomBar() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, -2))],
      ),
      child: SafeArea(
        child: SizedBox(
          height: 62,
          child: Stack(children: [
            Row(children: [
              Expanded(
                child: _navItem(Icons.home_rounded, '首页', true),
              ),
              const SizedBox(width: 76),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('竹子扫描 v1.0 · 作者：日尧')));
                  },
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: const [
                        Icon(Icons.person_rounded, size: 24, color: Color(0xFF9AA6B6)),
                        SizedBox(height: 2),
                        Text('我的',
                            style: TextStyle(
                                fontSize: 11, color: Color(0xFF9AA6B6))),
                      ]),
                ),
              ),
            ]),
            // 中央大扫描按钮
            Align(
              alignment: Alignment.topCenter,
              child: GestureDetector(
                onTap: _newScan,
                child: Container(
                  width: 62,
                  height: 62,
                  margin: const EdgeInsets.only(top: 2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF4C9EFF), Color(0xFF1E62D8)]),
                    boxShadow: [
                      BoxShadow(
                          color: const Color(0xFF2F7CF6).withValues(alpha: 0.4),
                          blurRadius: 10,
                          offset: const Offset(0, 3))
                    ],
                  ),
                  child:
                      const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 28),
                ),
              ),
            ),
            Positioned(
              bottom: 4,
              left: 0,
              right: 0,
              child: Center(
                child: Text('扫描',
                    style: TextStyle(
                        fontSize: 11,
                        color: const Color(0xFF2F7CF6),
                        fontWeight: FontWeight.w600)),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _navItem(IconData icon, String label, bool active) {
    final color = active ? const Color(0xFF2F7CF6) : const Color(0xFF9AA6B6);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() {});
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已在首页')));
      },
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
