import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import '../entries_database.dart';
import '../models/entry.dart';
import '../models/image.dart';
import 'models/layout.dart';
import 'diary_body.dart';

class DiaryBackup {
  // shortcut: backups use memory; switch to streaming for archives above 100 MB.
  static const maxBytes = 100 * 1024 * 1024;

  static Future<Uint8List> export() async {
    final db = EntriesDatabase.instance;
    final categories = await db.getCategories();
    final entries = await db.getAllEntries();
    final images = await db.getAllEntryImages();
    final designs = await db.getDiaryDesigns();
    final archive = Archive();
    final manifest = utf8.encode(jsonEncode({
      'format': 'shiye-diary',
      'version': 2,
      'categories': categories
          .map((c) => {'id': c.id, 'name': c.name, 'position': c.position})
          .toList(),
      'entries': entries
          .map((e) => {
                ...e.toJson(),
                'layout_json': designs[e.id]?['layout_json'],
                'layout_background': designs[e.id]?['layout_background'],
              })
          .toList(),
      'images': images.map((e) => e.toJson()).toList(),
    }));
    var size = manifest.length;
    if (size > maxBytes) throw const FormatException('初版备份上限为 100 MB');
    archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
    Future<void> addImage(String directory, String name) async {
      final bytes = await db.getImgBytes(name);
      if (bytes == null) throw const FormatException('有照片无法读取，备份已停止；请先检查照片');
      size += bytes.length;
      if (size > maxBytes) {
        throw const FormatException('初版备份上限为 100 MB，请减少照片后重试');
      }
      archive.addFile(ArchiveFile('$directory/$name', bytes.length, bytes));
    }

    for (final image in images) {
      await addImage('images', image.imgPath);
    }
    for (final design in designs.values) {
      final background = design['layout_background'] as String?;
      if (background != null) await addImage('backgrounds', background);
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static ({
    List<Map<String, Object?>> categories,
    List<Map<String, Object?>> entries,
    List<Map<String, Object?>> images,
    Map<String, List<int>> files
  }) parse(Uint8List bytes) {
    if (bytes.length > maxBytes) throw const FormatException('备份文件超过 100 MB');
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    var size = 0;
    final files = <String, List<int>>{};
    for (final file in archive.files) {
      size += file.size;
      if (size > maxBytes || files.containsKey(file.name)) {
        throw const FormatException('备份大小超限或包含重复文件');
      }
      if (!file.isFile ||
          (file.name != 'manifest.json' &&
              (!RegExp(r'^(images|backgrounds)/[^/]+$').hasMatch(file.name) ||
                  !safeImageName(file.name.split('/').last)))) {
        throw const FormatException('备份中包含不安全的文件路径');
      }
      files[file.name] = file.content as List<int>;
    }
    if (!files.containsKey('manifest.json')) {
      throw const FormatException('这不是拾页日记备份');
    }
    final data = jsonDecode(utf8.decode(files['manifest.json']!));
    if (data is! Map ||
        data['format'] != 'shiye-diary' ||
        ![1, 2].contains(data['version'])) {
      throw const FormatException('备份格式或版本不支持');
    }
    List<Map<String, Object?>> rows(String key) => (data[key] as List)
        .map((e) => Map<String, Object?>.from(e as Map))
        .toList();
    final categories = rows('categories');
    final entries = rows('entries');
    final images = rows('images');
    final categoryIds = <int>{};
    final names = <String>{};
    for (final c in categories) {
      if (c['id'] is! int ||
          !categoryIds.add(c['id'] as int) ||
          !names
              .add(EntriesDatabase.validateCategoryName(c['name'] as String))) {
        throw const FormatException('备份分类数据无效');
      }
    }
    final entryIds = <int>{};
    final backgroundNames = <String>{};
    for (final row in entries) {
      final entry = Entry.fromJson(row);
      validateDiaryBody(entry);
      if (entry.id == null ||
          !entryIds.add(entry.id!) ||
          (entry.categoryId != null &&
              !categoryIds.contains(entry.categoryId)) ||
          ![0, 1].contains(row['is_draft'])) {
        throw const FormatException('备份日记数据无效');
      }
      final layout =
          data['version'] == 2 ? row['layout_json'] as String? : null;
      final background =
          data['version'] == 2 ? row['layout_background'] as String? : null;
      if (background != null &&
          (layout == null ||
              !safeImageName(background) ||
              !backgroundNames.add(background) ||
              !files.containsKey('backgrounds/$background'))) {
        throw const FormatException('画布背景不完整');
      }
      row
        ..clear()
        ..addAll(entry.toJson())
        ..addAll({'layout_json': layout, 'layout_background': background});
    }
    final owners = {
      for (final image in images) image['img_path']: image['entry_id']
    };
    for (final row in entries) {
      final raw = row['layout_json'] as String?;
      if (raw == null) continue;
      if (DiaryLayout.decode(raw)
          .blocks
          .any((b) => b.photo && owners[b.value] != row['id'])) {
        throw const FormatException('画布引用了不存在的日记照片');
      }
    }
    final imageIds = <int>{};
    final imageNames = <String>{};
    for (final row in images) {
      final image = EntryImage.fromJson(row);
      if (image.id == null ||
          !imageIds.add(image.id!) ||
          !imageNames.add(image.imgPath) ||
          !entryIds.contains(image.entryId) ||
          !files.containsKey('images/${image.imgPath}')) {
        throw const FormatException('备份照片数据不完整');
      }
      row
        ..clear()
        ..addAll(image.toJson());
    }
    for (final c in categories) {
      c.removeWhere((key, _) => !['id', 'name', 'position'].contains(key));
    }
    return (
      categories: categories,
      entries: entries,
      images: images,
      files: files
    );
  }

  static Future<int> restore(Uint8List bytes) async {
    final backup = parse(bytes);
    final db = EntriesDatabase.instance;
    final created = <String>[];
    var committed = false;
    try {
      Future<String> copyImage(String path) async {
        final name = await db.createImg(
            'restore_${DateTime.now().microsecondsSinceEpoch}',
            Uint8List.fromList(backup.files[path]!));
        if (name == null) throw const FormatException('照片写入失败');
        created.add(name);
        return name;
      }

      final renamed = <String, String>{};
      for (final image in backup.images) {
        final old = image['img_path'] as String;
        image['img_path'] = renamed[old] = await copyImage('images/$old');
      }
      for (final row in backup.entries) {
        final raw = row['layout_json'] as String?;
        final background = row['layout_background'] as String?;
        if (raw != null) {
          final layout = DiaryLayout.decode(raw);
          for (final block in layout.blocks.where((b) => b.photo)) {
            block.value = renamed[block.value]!;
          }
          row['layout_json'] = layout.encode();
        }
        if (background != null) {
          row['layout_background'] = await copyImage('backgrounds/$background');
        }
      }
      final count = await db.mergeDiaryBackup(
          backup.categories, backup.entries, backup.images);
      committed = true;
      return count;
    } finally {
      if (!committed) {
        for (final name in created) {
          try {
            await db.deleteImg(name);
          } catch (_) {/* Only uncommitted copies. */}
        }
      }
    }
  }
}
