import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../entries_database.dart';
import '../models/entry.dart';
import '../models/image.dart';
import 'background_crop_page.dart';
import 'common.dart';
import 'diary_canvas.dart';
import 'editor_page.dart';
import 'models/layout.dart';

class LayoutPage extends StatefulWidget {
  final Entry entry;
  final bool quickExport;
  const LayoutPage({super.key, required this.entry, this.quickExport = false});

  @override
  State<LayoutPage> createState() => _LayoutPageState();
}

class _LayoutPageState extends State<LayoutPage> {
  final db = EntriesDatabase.instance;
  final images = <String, ui.Image>{};
  final imageNames = <String>[];
  final pendingBackgrounds = <String>{};
  final history = <({String json, String? background})>[];
  late DiaryLayout layout;
  String? background;
  String? loadError;
  int? selected;
  bool ready = false, busy = false, dirty = false, leaving = false;
  bool _resizing = false, _gestureChanged = false;
  bool moveMode = false;
  LayoutBlock? _gestureFrom;
  Offset? _gestureStart;
  late Entry entry = widget.entry;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final design = await db.getDiaryDesign(entry.id!);
      final photos = await db.getImagesForEntry(entry.id!);
      if (!mounted) return;
      imageNames.addAll(photos.map((photo) => photo.imgPath));
      background = design.background;
      layout = design.layout == null
          ? seedLayout(entry, imageNames, 0)
          : DiaryLayout.decode(design.layout!);
      layout.blocks.removeWhere(
          (block) => block.photo && !imageNames.contains(block.value));
      for (final name in {
        ...layout.blocks.where((b) => b.photo).map((b) => b.value!),
        if (background != null) background!
      }) {
        await decode(name);
      }
      fitCanvasPhotos(layout, entry, images, oldFrame: design.layout != null);
      if (mounted) setState(() => ready = true);
    } catch (_) {
      if (mounted) setState(() => loadError = '无法打开排版，请返回后重试。');
    }
  }

  Future<bool> decode(String name) async {
    if (!mounted) return false;
    if (images.containsKey(name)) return true;
    try {
      final bytes = await db.getImgBytes(name);
      if (bytes == null) return false;
      final image = await decodeCanvasImage(bytes);
      if (mounted) {
        images[name] = image;
        return true;
      }
      image.dispose();
    } catch (_) {
      return false;
    }
    return false;
  }

  Future<void> editBody() async {
    if (busy) return;
    final updated = await Navigator.push<Entry>(
      context,
      MaterialPageRoute(
          builder: (_) => DiaryEditor(entry: entry, bodyOnly: true)),
    );
    if (!mounted || updated == null) return;
    setState(() {
      entry = updated;
      final bodyIndex =
          layout.blocks.indexWhere((block) => block.role == 'body');
      if (!layout.linkBody) {
        remember();
        layout.linkBody = true;
      }
      if (bodyIndex >= 0) {
        selected = bodyIndex;
      } else if (layout.blocks.length < canvasLimit) {
        remember();
        final body = seedLayout(entry, [], 0).blocks.last;
        final height = DiaryCanvas(entry, layout, images, background).height;
        body.y = (height - 24).clamp(0, positionLimit);
        layout.blocks.add(body);
        selected = layout.blocks.length - 1;
      }
    });
  }

  void remember() {
    history.add((json: layout.encode(), background: background));
    if (history.length > 24) history.removeAt(0);
    dirty = true;
  }

  void change(VoidCallback action) {
    setState(() {
      remember();
      action();
    });
  }

  void undo() {
    if (history.isEmpty) return;
    setState(() {
      final previous = history.removeLast();
      layout = DiaryLayout.decode(previous.json);
      background = previous.background;
      selected = null;
      dirty = true;
    });
  }

  Future<bool> save() async {
    try {
      await db.saveDiaryDesign(entry.id!, layout.encode(), background);
      pendingBackgrounds.remove(background);
      // The previous background may have been removed from storage on save.
      history.clear();
      if (mounted) setState(() => dirty = false);
      return true;
    } catch (_) {
      if (mounted) showMessage(context, '排版保存失败，请重试。');
      return false;
    }
  }

  Future<void> close({bool apply = false}) async {
    if (leaving || busy) return;
    if (dirty || apply) {
      setState(() => busy = true);
      if (!await save()) {
        if (mounted) setState(() => busy = false);
        return;
      }
    }
    if (!mounted) return;
    setState(() => leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  Future<void> chooseBackground() async {
    final choice = await showModalBottomSheet<String>(
        context: context,
        builder: (sheet) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(
                    leading: const Icon(Icons.image_outlined),
                    title: const Text('从相册选择背景'),
                    onTap: () => Navigator.pop(sheet, 'photo')),
                if (background != null)
                  ListTile(
                      leading: const Icon(Icons.crop_outlined),
                      title: const Text('调整取景'),
                      onTap: () => Navigator.pop(sheet, 'crop')),
                if (background != null)
                  ListTile(
                      leading: const Icon(Icons.hide_image_outlined),
                      title: const Text('移除背景图'),
                      onTap: () => Navigator.pop(sheet, 'remove')),
                ListTile(
                    leading: const Icon(Icons.palette_outlined),
                    title: const Text('更换底色'),
                    onTap: () => Navigator.pop(sheet, 'color')),
              ]),
            ));
    if (!mounted || choice == null) return;
    if (choice == 'remove') {
      change(() {
        background = null;
        layout.backgroundCrop = null;
      });
    } else if (choice == 'crop') {
      final name = background!;
      if (!await decode(name)) {
        if (mounted) showMessage(context, '背景图片无法读取。');
        return;
      }
      if (!mounted) return;
      final crop = await cropBackground(images[name]!, layout.backgroundCrop);
      if (mounted && crop != null && crop != layout.backgroundCrop) {
        change(() => layout.backgroundCrop = crop);
      }
    } else if (choice == 'color') {
      final color = await pickColor(layout.color);
      if (mounted && color != null) change(() => layout.color = color);
    } else {
      await pickImage(asBackground: true);
    }
  }

  Future<Rect?> cropBackground(ui.Image image, [Rect? initialCrop]) =>
      Navigator.push<Rect>(
        context,
        MaterialPageRoute(
            builder: (_) =>
                BackgroundCropPage(image: image, initialCrop: initialCrop)),
      );

  Future<void> pickImage({required bool asBackground}) async {
    setState(() => busy = true);
    String? uncommitted;
    try {
      final file = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 2400,
          maxHeight: 2400,
          imageQuality: 93);
      if (!mounted || file == null) return;
      final name = await db.createImg(
          'design_${DateTime.now().microsecondsSinceEpoch}',
          await file.readAsBytes());
      if (name == null) throw StateError('图片保存失败');
      uncommitted = name;
      if (!await decode(name)) throw StateError('无法解码图片');
      if (!mounted) return;
      if (asBackground) {
        final crop = await cropBackground(images[name]!);
        if (!mounted || crop == null) return;
        pendingBackgrounds.add(name);
        change(() {
          background = name;
          layout.backgroundCrop = crop;
        });
      } else {
        await db.addImg(
            EntryImage(
                entryId: entry.id,
                imgPath: name,
                imgRank: imageNames.length,
                timeCreate: DateTime.now()),
            updateStatsAndSync: false);
        if (mounted) {
          imageNames.add(name);
          appendPhoto(name);
        }
      }
      uncommitted = null;
    } catch (_) {
      if (mounted) showMessage(context, '无法添加图片，请换一张试试。');
    } finally {
      if (uncommitted != null) {
        images.remove(uncommitted)?.dispose();
        await removeUnused(uncommitted);
      }
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> addPhoto() async {
    if (layout.blocks.length >= canvasLimit) return;
    final unused = imageNames
        .where((name) => !layout.blocks.any((b) => b.photo && b.value == name))
        .toList();
    final result = await showModalBottomSheet<String>(
        context: context,
        builder: (sheet) => SafeArea(
                child: ListView(shrinkWrap: true, children: [
              ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('从相册添加'),
                  onTap: () => Navigator.pop(sheet, 'gallery')),
              for (final name in unused)
                ListTile(
                    leading: const Icon(Icons.image_outlined),
                    title: Text('日记照片 ${imageNames.indexOf(name) + 1}'),
                    onTap: () => Navigator.pop(sheet, name)),
            ])));
    if (!mounted || result == null) return;
    if (result == 'gallery') {
      await pickImage(asBackground: false);
    } else {
      setState(() => busy = true);
      final loaded = await decode(result);
      if (!mounted) return;
      setState(() => busy = false);
      if (loaded) {
        appendPhoto(result);
      } else {
        showMessage(context, '这张照片无法读取。');
      }
    }
  }

  void appendPhoto(String name) {
    final height = DiaryCanvas(entry, layout, images, background).height;
    change(() {
      final block = LayoutBlock('photo',
          value: name, y: height - 24, width: 220, height: 152);
      fitPhoto(block, entry, images[name]!, oldFrame: false);
      layout.blocks.add(block);
      selected = layout.blocks.length - 1;
    });
  }

  Future<void> chooseTemplate() async {
    final template = await showModalBottomSheet<int>(
        context: context,
        builder: (sheet) => SafeArea(
              child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('选择模板', style: Theme.of(sheet).textTheme.titleLarge),
                      const SizedBox(height: 12),
                      Wrap(spacing: 10, runSpacing: 8, children: [
                        for (var i = 0; i < layoutTemplates.length; i++)
                          ActionChip(
                              label: Text(layoutTemplates[i]),
                              onPressed: () => Navigator.pop(sheet, i)),
                      ]),
                    ],
                  )),
            ));
    if (!mounted || template == null) return;
    if (dirty ||
        history.isNotEmpty ||
        selected != null ||
        (await db.getDiaryDesign(entry.id!)).layout != null) {
      if (!mounted ||
          !await confirm(context, '应用新模板？', '模板会替换当前图层排版。你可以在本次编辑中撤销。')) {
        return;
      }
    }
    if (!mounted) return;
    setState(() => busy = true);
    final next = seedLayout(entry, imageNames, template);
    for (final block in next.blocks.where((b) => b.photo)) {
      await decode(block.value!);
    }
    if (!mounted) return;
    next.backgroundCrop = layout.backgroundCrop;
    fitCanvasPhotos(next, entry, images, oldFrame: false);
    change(() {
      layout = next;
      selected = null;
    });
    setState(() => busy = false);
  }

  Future<int?> pickColor(int current) => showModalBottomSheet<int>(
        context: context,
        builder: (sheet) => SafeArea(
            child: Padding(
          padding: const EdgeInsets.all(20),
          child: Wrap(spacing: 12, runSpacing: 10, children: [
            for (final value in {
              current,
              0xfff7f6f1,
              0xffffffff,
              0xff1e222d,
              0xff304f41,
              0xffdfeddf,
              0xfff1dcd7,
              0xffd9e7f4,
              0xff733843,
              0xff244669
            })
              Semantics(
                label: '颜色 ${value.toRadixString(16).substring(2)}',
                child: InkWell(
                    onTap: () => Navigator.pop(sheet, value),
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: Color(value),
                        shape: BoxShape.circle,
                        border: Border.all(color: ShiyePalette.line),
                      ),
                      child: value == current
                          ? Icon(Icons.check,
                              color: Color(value).computeLuminance() > .4
                                  ? Colors.black
                                  : Colors.white)
                          : null,
                    )),
              ),
          ]),
        )),
      );

  int? hit(DiaryCanvas painter, Offset point) {
    for (var i = painter.geometry.length - 1; i >= 0; i--) {
      if (painter.geometry[i].contains(point)) return i;
    }
    return null;
  }

  void startGesture(
      DiaryCanvas painter, ScaleStartDetails details, double scale) {
    final point = details.localFocalPoint / scale;
    final index = selected;
    var resizing = false;
    if (index != null) {
      final g = painter.geometry[index];
      final local = g.local(point);
      resizing = (local.dx.abs() - g.size.width / 2).abs() < 17 &&
          (local.dy.abs() - g.size.height / 2).abs() < 17;
    }
    final target = resizing ? index : hit(painter, point);
    if (target == null) return;
    setState(() => selected = target);
    _gestureFrom = LayoutBlock.fromJson(layout.blocks[target].toJson());
    _gestureStart = point;
    _resizing = resizing;
    _gestureChanged = false;
  }

  void updateGesture(ScaleUpdateDetails details, double scale) {
    final from = _gestureFrom;
    if (from == null || selected == null) return;
    final delta = details.localFocalPoint / scale - _gestureStart!;
    if (!_gestureChanged &&
        delta.distance < 2 &&
        (details.scale - 1).abs() < .02 &&
        details.rotation.abs() < .02) {
      return;
    }
    if (!_gestureChanged) remember();
    _gestureChanged = true;
    final block = layout.blocks[selected!];
    final resize = _resizing || details.pointerCount > 1;
    setState(() {
      if (resize) {
        final factor = _resizing
            ? (1 + (delta.dx + delta.dy) / from.width).clamp(.2, 5.0)
            : details.scale;
        if (block.photo) {
          final maxScale =
              math.min(paperWidth / from.width, 4000 / from.height);
          final minScale =
              math.min(maxScale, 32 / math.max(from.width, from.height));
          final bounded = factor.clamp(minScale, maxScale);
          block.width = from.width * bounded;
          block.height = from.height * bounded;
        } else if (_resizing) {
          block.width = (from.width * factor).clamp(32, paperWidth);
        } else {
          block.size = (from.size * factor).clamp(12, 48);
        }
        block.rotation =
            (from.rotation + details.rotation + math.pi) % (2 * math.pi) -
                math.pi;
      } else {
        block.x = (from.x + delta.dx).clamp(0, paperWidth - block.width);
        block.y = (from.y + delta.dy).clamp(0, positionLimit);
      }
    });
  }

  Future<void> layerMenu(int index) async {
    final choice = await showModalBottomSheet<String>(
        context: context,
        builder: (sheet) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final item in [
                  ('top', '移到最上层'),
                  ('bottom', '移到最下层'),
                  ('copy', '复制图层'),
                  ('delete', '删除图层')
                ])
                  ListTile(
                      title: Text(item.$2),
                      onTap: () => Navigator.pop(sheet, item.$1)),
              ]),
            ));
    if (!mounted || choice == null) return;
    if (choice == 'copy' && layout.blocks.length >= canvasLimit) return;
    change(() {
      final block = layout.blocks[index];
      if (choice == 'copy') {
        layout.blocks.add(LayoutBlock.fromJson(block.toJson())
          ..x = (block.x + 12).clamp(0, paperWidth - block.width)
          ..y = (block.y + 20).clamp(0, positionLimit));
        selected = layout.blocks.length - 1;
      } else {
        layout.blocks.removeAt(index);
        if (choice == 'top') layout.blocks.add(block);
        if (choice == 'bottom') layout.blocks.insert(0, block);
        selected = switch (choice) {
          'top' => layout.blocks.length - 1,
          'bottom' => 0,
          _ => null
        };
      }
    });
  }

  Future<void> export() async {
    final choice = await showModalBottomSheet<String>(
        context: context,
        builder: (sheet) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final item in [
                  ('gallery', '保存到相册', Icons.photo_library_outlined),
                  ('save', '保存 PNG 文件', Icons.save_alt),
                  ('share', '分享图片', Icons.share_outlined)
                ])
                  ListTile(
                      leading: Icon(item.$3),
                      title: Text(item.$2),
                      onTap: () => Navigator.pop(sheet, item.$1)),
              ]),
            ));
    if (!mounted || choice == null) return;
    setState(() => busy = true);
    try {
      if (!widget.quickExport && dirty && !await save()) return;
      final requiredImages = {
        for (final block in layout.blocks.where((block) => block.photo))
          block.value!,
        if (background != null) background!
      };
      for (final name in requiredImages) {
        if (!await decode(name)) {
          if (mounted) showMessage(context, '有照片或背景无法读取，请移除该图层后重试。');
          return;
        }
      }
      fitCanvasPhotos(layout, entry, images, oldFrame: true);
      final data = await DiaryCanvas(entry, layout, images, background).png();
      if (data == null) throw StateError('PNG 生成失败');
      final bytes =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final name = '拾页日记_${DateTime.now().millisecondsSinceEpoch}.png';
      if (choice == 'share') {
        final folder = await getTemporaryDirectory();
        final file =
            await File('${folder.path}/$name').writeAsBytes(bytes, flush: true);
        await Share.shareXFiles([XFile(file.path, mimeType: 'image/png')]);
      } else {
        final savedToGallery = choice == 'gallery' &&
            await const MethodChannel('app.shiye.diary/gallery')
                    .invokeMethod<bool>(
                        'savePng', {'name': name, 'bytes': bytes}) ==
                true;
        if (!savedToGallery) {
          final path = await FilePicker.platform.saveFile(
              fileName: name,
              dialogTitle: '保存日记图片',
              bytes: bytes,
              type: FileType.custom,
              allowedExtensions: ['png']);
          if (path == null) return;
        }
        if (mounted) {
          showMessage(context, savedToGallery ? '已保存到相册。' : 'PNG 已保存。');
        }
      }
    } catch (_) {
      if (mounted) showMessage(context, '图片导出失败，请检查存储空间后重试。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> removeUnused(String name) async {
    try {
      await db.deleteImg(name);
    } catch (_) {/* The file has no database reference. */}
  }

  @override
  void dispose() {
    for (final image in images.values) {
      image.dispose();
    }
    for (final name in pendingBackgrounds) {
      removeUnused(name);
    }
    super.dispose();
  }

  Widget controls() {
    final index = selected;
    if (index == null) return const SizedBox.shrink();
    final block = layout.blocks[index];
    return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          if (!block.photo) ...[
            IconButton(
                tooltip: '文字颜色',
                onPressed: () async {
                  final color = await pickColor(block.color);
                  if (mounted && color != null) {
                    change(() => block.color = color);
                  }
                },
                icon: const Icon(Icons.format_color_text)),
            IconButton(
                tooltip: '粗体',
                isSelected: block.bold,
                onPressed: () => change(() => block.bold = !block.bold),
                icon: const Icon(Icons.format_bold)),
            IconButton(
                tooltip: '切换对齐',
                onPressed: () =>
                    change(() => block.align = (block.align + 1) % 3),
                icon: Icon([
                  Icons.format_align_left,
                  Icons.format_align_center,
                  Icons.format_align_right
                ][block.align])),
            TextButton(
                onPressed: () => showSize(index),
                child: Text('${block.size.round()} 号')),
          ],
          IconButton(
              tooltip: '图层选项',
              onPressed: () => layerMenu(index),
              icon: const Icon(Icons.layers_outlined)),
        ]));
  }

  Future<void> showSize(int index) async {
    var value = layout.blocks[index].size;
    final picked = await showDialog<double>(
        context: context,
        builder: (dialog) => StatefulBuilder(
              builder: (dialog, update) => AlertDialog(
                  title: const Text('字号'),
                  content: Slider(
                      min: 12,
                      max: 48,
                      divisions: 36,
                      value: value,
                      label: value.round().toString(),
                      onChanged: (next) => update(() => value = next)),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialog),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.pop(dialog, value),
                        child: const Text('应用'))
                  ]),
            ));
    if (mounted && picked != null) {
      change(() => layout.blocks[index].size = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = !widget.quickExport;
    return PopScope(
      canPop: leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) close();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(editing ? '日记排版' : '导出预览'),
          leading: BackButton(onPressed: busy ? null : close),
          actions: [
            if (editing)
              IconButton(
                  tooltip: moveMode ? '切换到滚动' : '切换到移动图层',
                  isSelected: moveMode,
                  onPressed: !ready || busy
                      ? null
                      : () => setState(() => moveMode = !moveMode),
                  icon: const Icon(Icons.pan_tool_outlined),
                  selectedIcon: const Icon(Icons.open_with)),
            if (editing)
              IconButton(
                  tooltip: '保存并返回',
                  onPressed: ready && !busy ? () => close(apply: true) : null,
                  icon: const Icon(Icons.check)),
            TextButton.icon(
                onPressed: ready && !busy ? export : null,
                icon: const Icon(Icons.ios_share),
                label: const Text('导出')),
          ],
        ),
        body: loadError != null
            ? Center(child: Text(loadError!))
            : !ready
                ? const Center(child: CircularProgressIndicator())
                : Stack(children: [
                    AbsorbPointer(
                        absorbing: busy,
                        child: SingleChildScrollView(
                          physics: moveMode
                              ? const NeverScrollableScrollPhysics()
                              : null,
                          padding: const EdgeInsets.all(16),
                          child: Center(
                              child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 608),
                            child: LayoutBuilder(builder: (context, bounds) {
                              final scale = bounds.maxWidth / paperWidth;
                              final painter = DiaryCanvas(
                                  entry, layout, images, background,
                                  selected: selected);
                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapUp: !editing
                                    ? null
                                    : (details) {
                                        setState(() => selected = hit(painter,
                                            details.localPosition / scale));
                                      },
                                onDoubleTapDown: !editing
                                    ? null
                                    : (details) {
                                        final target = hit(painter,
                                            details.localPosition / scale);
                                        if (target != null &&
                                            layout.blocks[target].role ==
                                                'body') {
                                          editBody();
                                        }
                                      },
                                onLongPressStart: !editing
                                    ? null
                                    : (details) {
                                        final target = hit(painter,
                                            details.localPosition / scale);
                                        if (target != null) layerMenu(target);
                                      },
                                onScaleStart: !editing || !moveMode
                                    ? null
                                    : (details) =>
                                        startGesture(painter, details, scale),
                                onScaleUpdate: !editing || !moveMode
                                    ? null
                                    : (details) =>
                                        updateGesture(details, scale),
                                onScaleEnd: !editing || !moveMode
                                    ? null
                                    : (_) => _gestureFrom = null,
                                child: CustomPaint(
                                  painter: painter,
                                  size: Size(
                                      bounds.maxWidth, painter.height * scale),
                                ),
                              );
                            }),
                          )),
                        )),
                    if (busy) const LinearProgressIndicator(),
                  ]),
        bottomNavigationBar: ready && editing
            ? SafeArea(
                top: false,
                child: AbsorbPointer(
                  absorbing: busy,
                  child: Material(
                    color: ShiyePalette.surface,
                    elevation: 0,
                    shape: const Border(
                        top: BorderSide(color: ShiyePalette.line)),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      controls(),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(children: [
                          TextButton.icon(
                              onPressed: editBody,
                              icon: const Icon(Icons.title),
                              label: const Text('正文排版')),
                          TextButton.icon(
                              onPressed: addPhoto,
                              icon: const Icon(
                                  Icons.add_photo_alternate_outlined),
                              label: const Text('照片')),
                          TextButton.icon(
                              onPressed: chooseBackground,
                              icon: const Icon(Icons.image_outlined),
                              label: const Text('背景')),
                          TextButton.icon(
                              onPressed: chooseTemplate,
                              icon: const Icon(Icons.dashboard_outlined),
                              label: const Text('模板')),
                          IconButton(
                              onPressed: history.isEmpty ? null : undo,
                              tooltip: '撤销',
                              icon: const Icon(Icons.undo)),
                        ]),
                      ),
                    ]),
                  ),
                ))
            : null,
      ),
    );
  }
}
