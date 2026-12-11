import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../entries_database.dart';
import '../models/entry.dart';
import '../models/image.dart';
import '../widgets/local_image_loader.dart';
import 'common.dart';
import 'diary_body.dart';
import 'diary_canvas.dart';
import 'editor_page.dart';
import 'canvas_page.dart';
import 'models/layout.dart';

class DiaryDetail extends StatefulWidget {
  final Entry entry;
  const DiaryDetail({super.key, required this.entry});
  @override
  State<DiaryDetail> createState() => _DiaryDetailState();
}

class _DiaryDetailState extends State<DiaryDetail> {
  final db = EntriesDatabase.instance;
  late Entry entry;
  String category = '未分类';
  List<EntryImage> images = [];
  DiaryCanvas? savedCanvas;
  bool busy = true;
  @override
  void initState() {
    super.initState();
    entry = widget.entry;
    load();
  }

  Future<void> load() async {
    if (!busy) setState(() => busy = true);
    try {
      final value = await db.getEntry(entry.id!);
      if (value == null) {
        if (mounted) Navigator.pop(context);
        return;
      }
      final photos = await db.getImagesForEntry(entry.id!);
      final categories = await db.getCategories();
      if (!mounted) return;
      final canvas = await loadSavedCanvas(value, photos);
      if (!mounted) {
        disposeCanvas(canvas);
        return;
      }
      final previous = savedCanvas;
      setState(() {
        entry = value;
        images = photos;
        savedCanvas = canvas;
        busy = false;
        category = categories
                .where((e) => e.id == entry.categoryId)
                .firstOrNull
                ?.name ??
            '未分类';
      });
      if (previous != null) {
        WidgetsBinding.instance
            .addPostFrameCallback((_) => disposeCanvas(previous));
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        showMessage(context, '读取失败，请返回重试');
      }
    }
  }

  Future<DiaryCanvas?> loadSavedCanvas(
      Entry value, List<EntryImage> photos) async {
    final decoded = <String, ui.Image>{};
    try {
      final design = await db.getDiaryDesign(value.id!);
      if (design.layout == null || !mounted) return null;
      final layout = DiaryLayout.decode(design.layout!);
      final photoNames = photos.map((photo) => photo.imgPath).toSet();
      layout.blocks.removeWhere(
          (block) => block.photo && !photoNames.contains(block.value));
      final background = design.background;
      for (final name in {
        ...layout.blocks
            .where((block) => block.photo)
            .map((block) => block.value!),
        if (background != null) background,
      }) {
        final bytes = await db.getImgBytes(name);
        if (bytes == null) throw StateError('排版图片无法读取');
        decoded[name] = await decodeCanvasImage(bytes);
        if (!mounted) throw StateError('查看页已关闭');
      }
      fitCanvasPhotos(layout, value, decoded, oldFrame: true);
      return DiaryCanvas(value, layout, decoded, background);
    } catch (_) {
      for (final image in decoded.values) {
        image.dispose();
      }
      return null;
    }
  }

  void disposeCanvas(DiaryCanvas? canvas) {
    if (canvas == null) return;
    for (final image in canvas.photos.values) {
      image.dispose();
    }
  }

  @override
  void dispose() {
    disposeCanvas(savedCanvas);
    super.dispose();
  }

  Future<void> edit() async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => DiaryEditor(entry: entry)));
    if (mounted) await load();
  }

  Future<void> delete() async {
    if (!await confirm(
        context, '删除这篇日记？', '文字和日记中的照片副本将被删除。此操作无法撤销，建议先导出备份。')) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      await EntriesDatabase.instance.deleteDiary(entry.id!);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        showMessage(context, '删除失败，请重试');
      }
    }
  }

  Future<void> openLayout({bool quickExport = false}) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) =>
                LayoutPage(entry: entry, quickExport: quickExport)));
    if (mounted && !quickExport) await load();
  }

  @override
  Widget build(BuildContext context) {
    final canvas = savedCanvas;
    return Scaffold(
      appBar: AppBar(title: const Text('这一页'), actions: [
        IconButton(
            tooltip: '导出图片',
            onPressed: busy ? null : () => openLayout(quickExport: true),
            icon: const Icon(Icons.ios_share)),
        IconButton(
            tooltip: '编辑日记',
            onPressed: busy ? null : edit,
            icon: const Icon(Icons.edit_outlined)),
        IconButton(
            tooltip: '删除日记',
            onPressed: busy ? null : delete,
            icon: const Icon(Icons.delete_outline)),
      ]),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: canvas == null ? 760 : 640),
              child: ListView(
                  padding: EdgeInsets.fromLTRB(canvas == null ? 24 : 16, 12,
                      canvas == null ? 24 : 16, 50),
                  children: [
                    OutlinedButton.icon(
                        onPressed: openLayout,
                        icon: const Icon(Icons.dashboard_customize_outlined),
                        label: Text(canvas == null ? '排版 / 生成图片' : '重新排版')),
                    const SizedBox(height: 16),
                    if (canvas == null) ...[
                      Text(diaryDate(entry.timeCreate),
                          style: shiyeSerif.copyWith(
                              color: muted,
                              fontSize: 13,
                              letterSpacing: 1)),
                      const SizedBox(height: 18),
                      SelectableText(entry.title.isEmpty ? '无题' : entry.title,
                          style: shiyeSerif.copyWith(
                              fontSize: 28,
                              height: 1.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: .5,
                              color: ink)),
                      const SizedBox(height: 12),
                    ],
                    Align(
                        alignment: Alignment.centerLeft,
                        child: Chip(
                            label: Text(category,
                                style: const TextStyle(
                                    fontSize: 12, color: ink)),
                            backgroundColor: ShiyePalette.tint,
                            side: BorderSide.none,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                    ShiyeRadius.chip)),
                            avatar: const Icon(Icons.folder_outlined,
                                size: 15, color: ShiyePalette.moss))),
                    if (entry.isDraft)
                      const Text('草稿 · 可继续编辑',
                          style: TextStyle(fontSize: 12, color: ShiyePalette.seal)),
                    const SizedBox(height: 20),
                    if (canvas != null)
                      LayoutBuilder(builder: (context, constraints) {
                        final width = constraints.maxWidth;
                        return CustomPaint(
                          key: const ValueKey('savedDiaryCanvas'),
                          painter: canvas,
                          size: Size(width, canvas.height * width / paperWidth),
                        );
                      })
                    else ...[
                      SelectionArea(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final paragraph in diaryParagraphs(
                                entry,
                                const TextStyle(
                                    fontSize: 16.5,
                                    height: 1.95,
                                    color: ShiyePalette.text),
                                TextAlign.left))
                              Text.rich(paragraph.text,
                                  textAlign: paragraph.align),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      for (var i = 0; i < images.length; i++)
                        Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: InkWell(
                                    onTap: () => openPhotos(context, images, i),
                                    child: LocalImageLoader(
                                        imagePath: images[i].imgPath,
                                        cacheSize: 1000)))),
                    ],
                  ]),
            )),
    );
  }
}
