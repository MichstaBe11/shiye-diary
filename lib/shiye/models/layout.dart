import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

const paperWidth = 420.0;
const paperHeight = 560.0;
const canvasLimit = 200;
const positionLimit = 1000000.0;

class LayoutBlock {
  final String role;
  String? value;
  double x, y, width, height, rotation, size;
  int color;
  bool bold;
  bool photoFitted;
  int align;

  LayoutBlock(
    this.role, {
    this.value,
    this.x = 24,
    this.y = 24,
    this.width = 372,
    this.height = 240,
    this.rotation = 0,
    this.size = 18,
    this.color = 0xff304f41,
    this.bold = false,
    this.photoFitted = false,
    this.align = 0,
  });

  bool get photo => role == 'photo';

  Map<String, Object?> toJson() => {
        'role': role,
        'value': value,
        'x': x,
        'y': y,
        'w': width,
        'h': height,
        'rotation': rotation,
        'size': size,
        'color': color,
        'bold': bold,
        'align': align,
        if (photoFitted) 'photoFitted': true,
      };

  factory LayoutBlock.fromJson(Map<String, dynamic> json) {
    double number(String key, double low, double high) {
      final value = json[key];
      if (value is! num || !value.isFinite || value < low || value > high) {
        throw const FormatException('画布坐标或样式无效');
      }
      return value.toDouble();
    }

    final role = json['role'];
    final value = json['value'];
    final color = json['color'];
    final align = json['align'];
    if (!['title', 'body', 'date', 'text', 'photo'].contains(role) ||
        (value != null && value is! String) ||
        (role == 'photo' && (value is! String || !safeImageName(value))) ||
        color is! int ||
        color < 0 ||
        color > 0xffffffff ||
        align is! int ||
        align < 0 ||
        align > 2 ||
        json['bold'] is! bool) {
      throw const FormatException('画布图层无效');
    }
    return LayoutBlock(role as String,
        value: value as String?,
        x: number('x', 0, paperWidth),
        y: number('y', 0, positionLimit),
        width: number(
            'w',
            role == 'photo' && json['photoFitted'] == true ? .0001 : 32,
            paperWidth),
        height: number('h',
            role == 'photo' && json['photoFitted'] == true ? .0001 : 32, 4000),
        rotation: number('rotation', -math.pi, math.pi),
        size: number('size', 12, 48),
        color: color,
        bold: json['bold'] as bool,
        photoFitted: json['photoFitted'] == true,
        align: align);
  }
}

bool safeImageName(String name) =>
    name != '.' && name != '..' && RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(name);

class DiaryLayout {
  int color;
  final List<LayoutBlock> blocks;
  bool linkBody;
  Rect? backgroundCrop;
  DiaryLayout(this.blocks,
      {this.color = 0xfff7f6f1, this.linkBody = false, this.backgroundCrop});

  String encode() => jsonEncode({
        'color': color,
        'blocks': blocks.map((b) => b.toJson()).toList(),
        if (linkBody) 'linkBody': true,
        if (backgroundCrop case final rect?)
          'backgroundCrop': [rect.left, rect.top, rect.right, rect.bottom],
      });

  factory DiaryLayout.decode(String raw) {
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic> ||
        data['color'] is! int ||
        data['color'] < 0 ||
        data['color'] > 0xffffffff ||
        data['blocks'] is! List ||
        data['blocks'].length > canvasLimit) {
      throw const FormatException('画布布局无效');
    }
    Rect? crop;
    if (data['backgroundCrop'] case final value?) {
      if (value is! List ||
          value.length != 4 ||
          value.any((n) => n is! num || !n.isFinite || n < 0 || n > 1)) {
        throw const FormatException('背景取景范围无效');
      }
      crop = Rect.fromLTRB(value[0].toDouble(), value[1].toDouble(),
          value[2].toDouble(), value[3].toDouble());
      if (crop.width < .000001 || crop.height < .000001) {
        throw const FormatException('背景取景范围无效');
      }
    }
    return DiaryLayout(
        (data['blocks'] as List)
            .map((e) => LayoutBlock.fromJson(e as Map<String, dynamic>))
            .toList(),
        color: data['color'] as int,
        linkBody: data['linkBody'] == true,
        backgroundCrop: crop);
  }
}

const layoutTemplates = ['素笺', '明信片', '杂志页', '拍立得', '留白', '夜色'];
