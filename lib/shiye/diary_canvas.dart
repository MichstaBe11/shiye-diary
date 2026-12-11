import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/entry.dart';
import 'common.dart';
import 'diary_body.dart';
import 'models/layout.dart';

Future<ui.Image> decodeCanvasImage(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final codec = await descriptor.instantiateCodec(
        targetWidth: descriptor.width >= descriptor.height
            ? math.min(2160, descriptor.width)
            : null,
        targetHeight: descriptor.height > descriptor.width
            ? math.min(2160, descriptor.height)
            : null,
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

String blockText(LayoutBlock block, Entry entry, {bool linkBody = false}) =>
    (block.role == 'body' && linkBody ? null : block.value) ??
    switch (block.role) {
      'title' => entry.title.isEmpty ? '无题' : entry.title,
      'body' => entry.text,
      'date' => diaryDate(entry.timeCreate),
      _ => '',
    };

List<TextPainter> measureText(LayoutBlock block, Entry entry, bool linkBody) {
  final style = TextStyle(
    fontSize: block.size,
    color: Color(block.color),
    height: 1.45,
    fontWeight: block.bold ? FontWeight.w700 : FontWeight.normal,
  );
  final align =
      [TextAlign.left, TextAlign.center, TextAlign.right][block.align];
  final paragraphs = block.role == 'body' && (linkBody || block.value == null)
      ? diaryParagraphs(entry, style, align)
      : [
          DiaryParagraph(
              TextSpan(text: blockText(block, entry), style: style), align)
        ];
  return [
    for (final paragraph in paragraphs)
      TextPainter(
        text: paragraph.text,
        textDirection: TextDirection.ltr,
        locale: const Locale('zh', 'CN'),
        textAlign: paragraph.align,
      )..layout(minWidth: block.width - 16, maxWidth: block.width - 16)
  ];
}

double contentHeight(LayoutBlock block, Entry entry, {bool linkBody = false}) {
  if (block.photo) return block.height;
  var height = 16.0;
  for (final text in measureText(block, entry, linkBody)) {
    height += text.height;
    text.dispose();
  }
  return height;
}

DiaryLayout seedLayout(Entry entry, List<String> photos, int template) {
  final blocks = <LayoutBlock>[];
  final night = template == 5;
  final color = night ? 0xffececf1 : 0xff304f41;
  final layout = DiaryLayout(blocks,
      linkBody: true,
      color: night
          ? 0xff202535
          : template == 4
              ? 0xffffffff
              : 0xfff7f6f1);
  var photoIndex = 0;
  var y = 24.0;
  void photo(double x, double top, double width, double height) {
    blocks.add(LayoutBlock('photo',
        value: photos[photoIndex++],
        x: x,
        y: top,
        width: width,
        height: height));
  }

  if (photos.isNotEmpty && (template == 1 || template == 3)) {
    photo(template == 3 ? 62 : 24, y, template == 3 ? 296 : 372, 236);
    y += 246;
  }
  if (photos.isNotEmpty && template == 2) photo(24, y, 138, 250);
  final column = template == 2 && photos.isNotEmpty ? 176.0 : 24.0;
  if (template == 4) y += 54;
  for (final role in ['date', 'title', 'body']) {
    final block = LayoutBlock(role,
        x: column,
        y: y,
        width: paperWidth - column - 24,
        color: color,
        size: role == 'title'
            ? 33
            : role == 'date'
                ? 13
                : 18,
        bold: role == 'title',
        align:
            (template == 1 || template == 3 || template == 4 || night) ? 1 : 0);
    blocks.add(block);
    y += contentHeight(block, entry) + 8;
  }
  if (column > 24) y = math.max(y, 284);
  while (photoIndex < photos.length && blocks.length < canvasLimit) {
    final width = night ? 260.0 : 372.0;
    photo((paperWidth - width) / 2, y, width, width * .68);
    y += width * .68 + 12;
  }
  return layout;
}

class BlockGeometry {
  final Offset center;
  final Size size;
  final double scale, angle, bottom;

  BlockGeometry._(this.center, this.size, this.scale, this.angle, this.bottom);

  factory BlockGeometry(LayoutBlock block, Entry entry,
      {bool linkBody = false}) {
    final height = contentHeight(block, entry, linkBody: linkBody);
    final w = block.width;
    final angle = block.rotation;
    final sin = math.sin(angle).abs();
    final cos = math.cos(angle).abs();
    final rotatedWidth = w * cos + height * sin;
    final scale = math.min(1.0, paperWidth / rotatedWidth);
    final halfWidth = rotatedWidth * scale / 2;
    final halfHeight = (w * sin + height * cos) * scale / 2;
    final center = Offset(
      (block.x + w / 2)
          .clamp(halfWidth, math.max(halfWidth, paperWidth - halfWidth)),
      math.max(block.y + height / 2, halfHeight),
    );
    return BlockGeometry._(
        center, Size(w, height), scale, angle, center.dy + halfHeight);
  }

  Offset local(Offset point) {
    final delta = (point - center) / scale;
    return Offset(delta.dx * math.cos(angle) + delta.dy * math.sin(angle),
        -delta.dx * math.sin(angle) + delta.dy * math.cos(angle));
  }

  bool contains(Offset point) => (Offset.zero & size)
      .contains(local(point) + Offset(size.width / 2, size.height / 2));
}

void fitPhoto(LayoutBlock block, Entry entry, ui.Image image,
    {bool oldFrame = true}) {
  if (block.photoFitted) return;
  final old = BlockGeometry(block, entry);
  final inset = oldFrame ? 8 : 0;
  final visible = applyBoxFit(
        BoxFit.contain,
        Size(image.width.toDouble(), image.height.toDouble()),
        Size(block.width - inset, block.height - inset),
      ).destination *
      old.scale;
  block
    ..width = visible.width
    ..height = visible.height
    ..x =
        (old.center.dx - visible.width / 2).clamp(0, paperWidth - visible.width)
    ..y = (old.center.dy - visible.height / 2).clamp(0, positionLimit)
    ..photoFitted = true;
}

void fitCanvasPhotos(
    DiaryLayout layout, Entry entry, Map<String, ui.Image> images,
    {required bool oldFrame}) {
  for (final block in layout.blocks.where((block) => block.photo)) {
    final image = images[block.value];
    if (image != null) fitPhoto(block, entry, image, oldFrame: oldFrame);
  }
}

Rect backgroundSource(ui.Image image, Rect? crop) {
  final size = Size(image.width.toDouble(), image.height.toDouble());
  final source = crop == null
      ? Offset.zero & size
      : Rect.fromLTRB(crop.left * size.width, crop.top * size.height,
          crop.right * size.width, crop.bottom * size.height);
  final fitted = applyBoxFit(
      BoxFit.cover, source.size, const Size(paperWidth, paperHeight));
  return Alignment.center.inscribe(fitted.source, source);
}

class DiaryCanvas extends CustomPainter {
  final Entry entry;
  final DiaryLayout layout;
  final Map<String, ui.Image> photos;
  final String? background;
  final int? selected;
  final List<BlockGeometry> geometry;
  late final double height = geometry.fold(
      paperHeight, (height, block) => math.max(height, block.bottom + 24));

  DiaryCanvas(this.entry, this.layout, this.photos, this.background,
      {this.selected})
      : geometry = layout.blocks
            .map((block) =>
                BlockGeometry(block, entry, linkBody: layout.linkBody))
            .toList();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / paperWidth;
    canvas.save();
    canvas.scale(scale);
    canvas.drawRect(Rect.fromLTWH(0, 0, paperWidth, height),
        Paint()..color = Color(layout.color));
    final backdrop = photos[background];
    if (backdrop != null) {
      final source = backgroundSource(backdrop, layout.backgroundCrop);
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, paperWidth, height));
      for (var top = 0.0; top < height; top += paperHeight) {
        canvas.drawImageRect(
            backdrop,
            source,
            Rect.fromLTWH(0, top, paperWidth, paperHeight),
            Paint()..filterQuality = FilterQuality.medium);
      }
      canvas.restore();
    }
    for (var i = 0; i < layout.blocks.length; i++) {
      final block = layout.blocks[i];
      final g = geometry[i];
      final rect = Rect.fromCenter(
          center: Offset.zero, width: g.size.width, height: g.size.height);
      canvas.save();
      canvas.translate(g.center.dx, g.center.dy);
      canvas.rotate(block.rotation);
      canvas.scale(g.scale);
      if (block.photo) {
        final image = photos[block.value];
        if (image != null) {
          canvas.drawImageRect(
            image,
            Rect.fromLTWH(
                0, 0, image.width.toDouble(), image.height.toDouble()),
            rect,
            Paint()..filterQuality = FilterQuality.medium,
          );
        }
      } else {
        var offset = rect.topLeft + const Offset(8, 8);
        for (final text in measureText(block, entry, layout.linkBody)) {
          text.paint(canvas, offset);
          offset += Offset(0, text.height);
          text.dispose();
        }
      }
      if (i == selected) {
        final border = Paint()
          ..color = const Color(0xffa94a36)
          ..strokeWidth = 1.6
          ..style = PaintingStyle.stroke;
        canvas.drawRect(rect, border);
        for (final corner in [
          rect.topLeft,
          rect.topRight,
          rect.bottomLeft,
          rect.bottomRight
        ]) {
          canvas.drawCircle(corner, 5, Paint()..color = border.color);
        }
      }
      canvas.restore();
    }
    canvas.restore();
  }

  Future<ByteData?> png() async {
    // Keep the raster under 24 megapixels and within Android texture limits.
    final ratio = math.min(2160 / paperWidth,
        math.min(16000 / height, math.sqrt(24000000 / (paperWidth * height))));
    final size = Size(paperWidth * ratio, height * ratio);
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder), size);
    final picture = recorder.endRecording();
    try {
      final image =
          await picture.toImage(size.width.ceil(), size.height.ceil());
      try {
        return await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  @override
  bool shouldRepaint(DiaryCanvas oldDelegate) => true;
}
