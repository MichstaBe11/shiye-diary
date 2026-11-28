import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:daily_you/entries_database.dart';
import 'package:daily_you/models/entry.dart';
import 'package:daily_you/models/image.dart';
import 'package:daily_you/shiye/backup.dart';
import 'package:daily_you/shiye/app.dart';
import 'package:daily_you/shiye/diary_canvas.dart';
import 'package:daily_you/shiye/editor_page.dart';
import 'package:daily_you/shiye/models/layout.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final db = EntriesDatabase.instance;
  late Directory temp;
  Entry note(
          {String title = '阅读摘要',
          String text = '今天读到了关于勇气的一句话',
          int? category,
          bool draft = false}) =>
      Entry(
          title: title,
          text: text,
          categoryId: category,
          isDraft: draft,
          timeCreate: DateTime(2026, 11, 25),
          timeModified: DateTime(2026, 11, 25));

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('shiye_test_');
    await db.initDB(pathOverride: '${temp.path}/test.db');
  });
  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  test('预设、自定义分类、排序、重复名称校验', () async {
    expect((await db.getCategories()).map((e) => e.name),
        ['阅读摘要', '人物故事', '感悟随笔', '灵感', '待办']);
    final id = await db.saveCategory('  旅行见闻  ');
    await expectLater(db.saveCategory('旅行见闻'), throwsFormatException);
    await expectLater(db.saveCategory('未分类'), throwsFormatException);
    await db.saveCategory('旅行', id: id);
    final ids =
        (await db.getCategories()).map((e) => e.id).toList().reversed.toList();
    await db.reorderCategories(ids);
    expect((await db.getCategories()).first.name, '旅行');
  });

  test('搜索标题与正文，并正确叠加分类；百分号按字面搜索', () async {
    final id = (await db.getCategories()).first.id;
    await db.saveDiary(note(category: id));
    await db.saveDiary(note(title: '灵感', text: '进度 100% _ 成功'));
    expect((await db.searchEntries('勇气')).length, 1);
    expect((await db.searchEntries('阅读')).length, 1);
    expect(await db.searchEntries('勇气', uncategorized: true), isEmpty);
    expect((await db.searchEntries('勇气', categoryId: id)).length, 1);
    expect((await db.searchEntries('%')).length, 1);
    expect((await db.searchEntries('_')).length, 1);
    expect(await db.searchEntries("' OR 1=1 --"), isEmpty);
  });

  test('重命名和删除分类保留日记；已删分类无法重新挂回日记', () async {
    final id = (await db.getCategories()).first.id;
    final entry = await db.saveDiary(note(category: id));
    await db.saveCategory('读书', id: id);
    expect((await db.getEntry(entry.id!))!.categoryId, id);
    await db.deleteCategory(id);
    expect((await db.getEntry(entry.id!))!.text, entry.text);
    expect((await db.getEntry(entry.id!))!.categoryId, isNull);
    await db.saveDiary(entry);
    expect((await db.getEntry(entry.id!))!.categoryId, isNull);
  });

  test('草稿关闭数据库重开后可恢复，再发布为正式日记', () async {
    final entry = await db.saveDiary(note(draft: true));
    await db.close();
    await db.initDB(pathOverride: '${temp.path}/test.db');
    expect((await db.getEntry(entry.id!))!.isDraft, isTrue);
    await db.saveDiary(entry.copy(isDraft: false, text: '已完成'));
    expect((await db.getEntry(entry.id!))!.text, '已完成');
    expect((await db.getAllEntries()).length, 1);
    await db.deleteDiary(entry.id!);
    expect(await db.getAllEntries(), isEmpty);
  });

  testWidgets('正文排版页打开旧日记，通过工具栏加粗原文并保存', (tester) async {
    final entry =
        await tester.runAsync(() => db.saveDiary(note(text: '我的想法\n关键句')));
    final open = find.text('打开正文');
    final field = find.byType(QuillEditor);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: const [
        ...GlobalMaterialLocalizations.delegates,
        FlutterQuillLocalizations.delegate,
      ],
      home: Scaffold(body: Builder(builder: (context) {
        return TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => DiaryEditor(entry: entry, bodyOnly: true)),
          ),
          child: const Text('打开正文'),
        );
      })),
    ));
    await tester.tap(open);
    await tester.runAsync(() async {
      for (var i = 0; i < 40 && field.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    await tester.pumpAndSettle();
    final body = tester.widget<QuillEditor>(field).controller;
    body.updateSelection(const TextSelection(baseOffset: 5, extentOffset: 8),
        ChangeSource.local);
    await tester.pump();
    await tester.tap(find.byTooltip('粗体'));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('完成'));
      for (var i = 0; i < 40 && field.evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    await tester.pumpAndSettle();
    expect(open, findsOneWidget);
    final saved = await tester.runAsync(() => db.getEntry(entry!.id!));
    expect(saved!.text, entry!.text);
    expect(saved.bodyDelta, contains('"bold":true'));
  });

  testWidgets('点写一页后，空白正文能唤起输入并保存新日记', (tester) async {
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final write = find.text('写一页');
    final body = find.byKey(const ValueKey('diaryBody'));
    final hint = find.text('今天读到了什么，遇见了谁？', findRichText: true);
    await tester.runAsync(() async {
      await tester.pumpWidget(const ShiyeApp());
      for (var i = 0; i < 40 && write.evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump(const Duration(milliseconds: 25));
      }
      await tester.tap(write);
      for (var i = 0; i < 40 && body.evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump(const Duration(milliseconds: 25));
      }
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(hint, findsOneWidget);

    await tester.tapAt(tester.getTopLeft(body) + const Offset(16, 16));
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
    const text = '今天写下第一篇日记。';
    // The platform inserts before the editor's final paragraph break.
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '$text\n',
      selection: TextSelection.collapsed(offset: text.length),
    ));
    await tester.pump();
    expect(hint, findsNothing);
    await tester.runAsync(() async {
      await tester.tap(find.text('完成'));
      for (var i = 0; i < 40 && body.evaluate().isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump(const Duration(milliseconds: 25));
      }
    });
    await tester.pumpAndSettle();
    expect(write, findsOneWidget);
    final entries = await tester.runAsync(db.getAllEntries);
    expect(entries!.single.text, text);
    expect(entries.single.isDraft, isFalse);
  });

  testWidgets('点√保存排版后立即显示画布，重新打开仍显示该排版', (tester) async {
    const title = '排版后的长日记';
    await tester.runAsync(() async {
      await initializeDateFormatting('zh_CN');
      await db.saveDiary(
          note(title: title, text: List.filled(32, '写下一段日记').join('\n')));
    });
    final fromHome = find.text(title);
    final plainView = find.text('排版 / 生成图片');
    final savedView = find.byKey(const ValueKey('savedDiaryCanvas'));
    final apply = find.byWidgetPredicate((widget) =>
        widget is IconButton &&
        widget.tooltip == '保存并返回' &&
        widget.onPressed != null);

    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (finder.evaluate().isNotEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(finder, findsOneWidget);
    }

    await tester.runAsync(() async {
      await tester.pumpWidget(const ShiyeApp());
      await waitFor(fromHome.hitTestable());
      await tester.tap(fromHome);
      await waitFor(plainView.hitTestable());
      expect(savedView, findsNothing);
      await tester.tap(plainView);
      await waitFor(apply.hitTestable());
      await tester.tap(apply);
      await waitFor(savedView);
    });
    await tester.pumpAndSettle();
    final first = tester.widget<CustomPaint>(savedView).painter! as DiaryCanvas;
    expect(first.selected, isNull);
    expect(first.height, greaterThan(paperHeight));
    expect(find.text('重新排版'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(savedView, findsNothing);
      await waitFor(fromHome.hitTestable());
      await tester.tap(fromHome);
      await waitFor(savedView);
    });
    await tester.pumpAndSettle();
    final reopened =
        tester.widget<CustomPaint>(savedView).painter! as DiaryCanvas;
    expect(reopened.layout.encode(), first.layout.encode());
  });

  test('v3 数据库升级保留文字、日期与照片关联', () async {
    await db.close();
    final path = '${temp.path}/legacy.db';
    final legacy =
        await openDatabase(path, version: 3, onCreate: (sql, _) async {
      await sql.execute(
          'CREATE TABLE entries (id INTEGER PRIMARY KEY, text TEXT NOT NULL, mood INTEGER, time_create TEXT, time_modified TEXT)');
      await sql.execute(
          'CREATE TABLE entry_images (id INTEGER PRIMARY KEY, entry_id INTEGER, img_path TEXT, img_rank INTEGER, time_create TEXT)');
      await sql.insert('entries', {
        'id': 7,
        'text': '旧日记',
        'time_create': '2025-01-01T00:00:00.000',
        'time_modified': '2025-01-01T00:00:00.000'
      });
      await sql.insert('entry_images', {
        'id': 3,
        'entry_id': 7,
        'img_path': 'old.jpg',
        'img_rank': 0,
        'time_create': '2025-01-01T00:00:00.000'
      });
    });
    await legacy.close();
    await db.initDB(pathOverride: path);
    expect((await db.getEntry(7))!.text, '旧日记');
    expect((await db.getEntry(7))!.title, '');
    expect((await db.getImagesForEntry(7)).single.imgPath, 'old.jpg');
    expect((await db.getCategories()).length, 5);
    expect((await db.getDiaryDesign(7)).layout, isNull);
  });

  test('v1 备份可导入，旧日记排版为空', () async {
    final manifest = utf8.encode(jsonEncode({
      'format': 'shiye-diary',
      'version': 1,
      'categories': [],
      'images': [],
      'entries': [note(title: '旧备份').copy(id: 1).toJson()],
    }));
    final archive = Archive()
      ..addFile(ArchiveFile('manifest.json', manifest.length, manifest));
    expect(
        await DiaryBackup.restore(
            Uint8List.fromList(ZipEncoder().encode(archive))),
        1);
    final restored = (await db.getAllEntries()).single;
    expect(restored.title, '旧备份');
    expect((await db.getDiaryDesign(restored.id!)).layout, isNull);
  });

  test('备份导入以副本添加，保留已有内容和相同文字的不同日记', () async {
    await db.saveDiary(note(title: '本机原有'));
    final imported = note(title: '导入日记').copy(id: 42).toJson();
    expect(await db.mergeDiaryBackup([], [imported], []), 1);
    expect(await db.mergeDiaryBackup([], [imported], []), 1);
    expect((await db.getAllEntries()).length, 3);
  });

  test('损坏备份与路径穿越被拒绝，数据库内容不受影响', () async {
    final archive = Archive()
      ..addFile(ArchiveFile('../unsafe.txt', 3, [1, 2, 3]));
    expect(
        () =>
            DiaryBackup.parse(Uint8List.fromList(ZipEncoder().encode(archive))),
        throwsFormatException);
    final bad = utf8.encode(jsonEncode({'format': 'other', 'version': 1}));
    final other = Archive()
      ..addFile(ArchiveFile('manifest.json', bad.length, bad));
    expect(
        () => DiaryBackup.parse(Uint8List.fromList(ZipEncoder().encode(other))),
        throwsFormatException);
    expect(await db.getAllEntries(), isEmpty);
  });

  test('文字、分类、照片完整导出恢复；副本照片不依赖原文件', () async {
    final category = (await db.getCategories()).first;
    final entry = await db.saveDiary(
        note(title: '有照片的书摘', category: category.id, text: '关于勇气').copy(
            bodyDelta: jsonEncode([
      {'insert': '关于'},
      {
        'insert': '勇气',
        'attributes': {'bold': true}
      },
      {'insert': '\n'},
    ])));
    final photo = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3, 4]);
    final name = await db.createImg('test.png', photo);
    await db.addImg(
        EntryImage(
            entryId: entry.id,
            imgPath: name!,
            imgRank: 0,
            timeCreate: DateTime.now()),
        updateStatsAndSync: false);
    final background = (await db.createImg('background.png', photo))!;
    final layout = DiaryLayout([
      LayoutBlock('photo', value: name, x: 48, y: 390, width: 184, height: 140),
      LayoutBlock('text', value: '排版专用文字', bold: true),
    ], backgroundCrop: const Rect.fromLTRB(.25, 0, 1, 1));
    await db.saveDiaryDesign(entry.id!, layout.encode(), background);
    await db.saveDiary(entry.copy(title: '更新标题'));
    final backup = await DiaryBackup.export();
    await db.deleteDiary(entry.id!);
    await db.deleteCategory(category.id);
    expect(await DiaryBackup.restore(backup), 1);
    final restored = (await db.getAllEntries()).single;
    expect(restored.title, '更新标题');
    expect(restored.bodyDelta, entry.bodyDelta);
    expect((await db.searchEntries('关于勇气')).single.id, restored.id);
    final categories = await db.getCategories();
    expect(categories.singleWhere((c) => c.id == restored.categoryId).name,
        '阅读摘要');
    final image = (await db.getImagesForEntry(restored.id!)).single;
    db.imageCache.clear();
    expect(await db.getImgBytes(image.imgPath), photo);
    final design = await db.getDiaryDesign(restored.id!);
    expect(await db.getImgBytes(design.background!), photo);
    final restoredLayout = DiaryLayout.decode(design.layout!);
    expect(restoredLayout.backgroundCrop, layout.backgroundCrop);
    final blocks = restoredLayout.blocks;
    expect(blocks.first.value, image.imgPath);
    expect(blocks.first.x, 48);
    expect(blocks.last.value, '排版专用文字');
    await db.removeImg(image, updateData: false);
    expect(
        DiaryLayout.decode((await db.getDiaryDesign(restored.id!)).layout!)
            .blocks
            .single
            .role,
        'text');
    await db.deleteDiary(restored.id!);
    expect(await db.getImgBytes(design.background!), isNull);
  });
}
