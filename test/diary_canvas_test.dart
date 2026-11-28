import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:daily_you/models/entry.dart';
import 'package:daily_you/shiye/diary_body.dart';
import 'package:daily_you/shiye/diary_canvas.dart';
import 'package:daily_you/shiye/models/layout.dart';

Future<ui.Image> swatch(int width, int height, List<Color> bands) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  for (var i = 0; i < bands.length; i++) {
    canvas.drawRect(
      Rect.fromLTWH(
          i * width / bands.length, 0, width / bands.length, height.toDouble()),
      Paint()..color = bands[i],
    );
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('长文 PNG 继续向下排版，远处图层也被导出', () async {
    await initializeDateFormatting('zh_CN');
    final date = DateTime(2026, 11, 28);
    final entry = Entry(
        text: List.filled(72, '今天写一行').join('\n'),
        title: '长日记',
        timeCreate: date,
        timeModified: date);
    final layout = seedLayout(entry, [], 0);
    final base = DiaryCanvas(entry, layout, {}, null);
    expect(base.height, greaterThan(3 * paperHeight));
    final photo = await swatch(46, 56, [const Color(0xff1040a0)]);
    addTearDown(photo.dispose);
    layout.blocks.add(LayoutBlock('photo',
        value: 'marker.png',
        x: 12,
        y: base.height + 64,
        width: 46,
        height: 56,
        photoFitted: true));
    final export = DiaryCanvas(entry, DiaryLayout.decode(layout.encode()),
        {'marker.png': photo}, null);
    final png = (await export.png())!;
    expect(png.getUint32(0), 0x89504e47);
    final width = png.getUint32(16);
    final height = png.getUint32(20);
    expect(height / width, closeTo(export.height / paperWidth, .02));
    final image = await decodeImageFromList(png.buffer.asUint8List());
    final rgba = (await image.toByteData())!;
    final scale = width / paperWidth;
    final offset = 4 *
        (((base.height + 90) * scale).floor() * width + (30 * scale).floor());
    expect(rgba.getUint32(offset), 0x1040a0ff);
    image.dispose();
  });

  test('旧照片保持中心与原比例，照片外无底框；非居中背景在长图复用', () async {
    final date = DateTime(2026, 11, 28);
    final entry = Entry(text: '', timeCreate: date, timeModified: date);
    final photo = await swatch(120, 60, [const Color(0xff1010ee)]);
    final backdrop = await swatch(
        200, 100, [const Color(0xff993333), const Color(0xff339933)]);
    addTearDown(photo.dispose);
    addTearDown(backdrop.dispose);
    final block = LayoutBlock('photo',
        value: 'photo.png', x: 100, y: 620, width: 140, height: 140);
    final old = BlockGeometry(block, entry);
    fitPhoto(block, entry, photo);
    expect(block.width / block.height, 2);
    expect(BlockGeometry(block, entry).center, old.center);
    final layout = DiaryLayout([block],
        backgroundCrop: const Rect.fromLTRB(.625, 0, 1, 1));
    final painter = DiaryCanvas(entry, DiaryLayout.decode(layout.encode()),
        {'photo.png': photo, 'bg.png': backdrop}, 'bg.png');
    final png = (await painter.png())!;
    final image = await decodeImageFromList(png.buffer.asUint8List());
    addTearDown(image.dispose);
    final rgba = (await image.toByteData())!;
    int pixel(int x, int y) {
      final scale = image.width / paperWidth;
      return rgba.getUint32(
          4 * ((y * scale).floor() * image.width + (x * scale).floor()));
    }

    expect(pixel(20, 20), 0x339933ff);
    expect(pixel(20, 580), 0x339933ff);
    expect(pixel(170, 635), 0x339933ff);
    expect(pixel(170, 690), 0x1010eeff);
  });

  test('原文选区样式保存后可继续编辑，阅读和画布都使用段落样式', () async {
    final date = DateTime(2026, 11, 28);
    final old =
        Entry(text: '我的想法\n关键句\n', timeCreate: date, timeModified: date);
    final doc = openDiaryBody(old);
    addTearDown(doc.close);
    expect(plainDiaryBody(doc), old.text);
    doc.format(0, 1, Attribute.h1);
    doc.format(5, 3, Attribute.bold);
    doc.format(5, 1, Attribute.centerAlignment);
    final saved =
        old.copy(bodyDelta: encodeDiaryBody(doc), text: plainDiaryBody(doc));
    validateDiaryBody(saved);
    final reopened = openDiaryBody(saved);
    addTearDown(reopened.close);
    expect(reopened.toDelta().toJson(), doc.toDelta().toJson());
    final paragraphs = diaryParagraphs(
        saved, const TextStyle(fontSize: 16, height: 1.5), TextAlign.left);
    expect(paragraphs.first.text.style!.fontSize, 24);
    expect(
        paragraphs[1].text.children!.first.style!.fontWeight, FontWeight.bold);
    expect(paragraphs[1].align, TextAlign.center);
    final block = LayoutBlock('body', value: '旧画布的副本');
    expect(
        measureText(block, saved, false).single.text!.toPlainText(), '旧画布的副本');
    final painters = measureText(block, saved, true);
    expect(painters[1].textAlign, TextAlign.center);
    for (final painter in painters) {
      painter.dispose();
    }
  });
}
