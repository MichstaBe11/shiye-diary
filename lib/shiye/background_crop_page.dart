import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'diary_canvas.dart';
import 'models/layout.dart';

class BackgroundCropPage extends StatefulWidget {
  final ui.Image image;
  final Rect? initialCrop;
  const BackgroundCropPage({super.key, required this.image, this.initialCrop});

  @override
  State<BackgroundCropPage> createState() => _BackgroundCropPageState();
}

class _BackgroundCropPageState extends State<BackgroundCropPage> {
  late final Rect centered = backgroundSource(widget.image, null);
  late Rect crop = backgroundSource(widget.image, widget.initialCrop);
  late Rect startCrop;
  late Offset startFocalPoint;

  void moveCrop(ScaleUpdateDetails details, Size viewport) {
    final width = (startCrop.width / details.scale)
        .clamp(centered.width / 8, centered.width);
    final height = width * paperHeight / paperWidth;
    final start = startFocalPoint;
    final focal = details.localFocalPoint;
    final left = startCrop.left +
        start.dx * startCrop.width / viewport.width -
        focal.dx * width / viewport.width;
    final top = startCrop.top +
        start.dy * startCrop.height / viewport.height -
        focal.dy * height / viewport.height;
    setState(() => crop = Rect.fromLTWH(
          left.clamp(0, widget.image.width - width),
          top.clamp(
              0, (widget.image.height - height).clamp(0, double.infinity)),
          width,
          height,
        ));
  }

  void finish() => Navigator.pop(
        context,
        Rect.fromLTRB(
          (crop.left / widget.image.width).clamp(0, 1),
          (crop.top / widget.image.height).clamp(0, 1),
          (crop.right / widget.image.width).clamp(0, 1),
          (crop.bottom / widget.image.height).clamp(0, 1),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xff202523),
        appBar: AppBar(
          leading: const BackButton(),
          title: const Text('调整背景取景'),
          actions: [
            TextButton(
              onPressed: () => setState(() => crop = centered),
              child: const Text('重置'),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: paperWidth / paperHeight,
                    child: LayoutBuilder(builder: (context, constraints) {
                      final viewport = constraints.biggest;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onScaleStart: (details) {
                          startCrop = crop;
                          startFocalPoint = details.localFocalPoint;
                        },
                        onScaleUpdate: (details) => moveCrop(details, viewport),
                        child: CustomPaint(
                          painter: _CropPreview(widget.image, crop),
                          size: viewport,
                        ),
                      );
                    }),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('一指拖动 · 双指缩放',
                    style: TextStyle(color: Colors.white70)),
              ),
              FilledButton(onPressed: finish, child: const Text('使用此背景')),
            ]),
          ),
        ),
      );
}

class _CropPreview extends CustomPainter {
  final ui.Image image;
  final Rect crop;
  const _CropPreview(this.image, this.crop);

  @override
  void paint(Canvas canvas, Size size) {
    final frame = Offset.zero & size;
    canvas.drawImageRect(
        image, crop, frame, Paint()..filterQuality = FilterQuality.medium);
    final grid = Paint()
      ..color = Colors.white54
      ..style = PaintingStyle.stroke;
    for (final part in [1 / 3, 2 / 3]) {
      final x = size.width * part;
      final y = size.height * part;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    canvas.drawRect(frame.deflate(.5), grid);
  }

  @override
  bool shouldRepaint(_CropPreview oldDelegate) =>
      crop != oldDelegate.crop || image != oldDelegate.image;
}
