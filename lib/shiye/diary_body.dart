import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

import '../models/entry.dart';

String plainDiaryBody(Document document) {
  final text = document.toPlainText();
  return text.endsWith('\n') ? text.substring(0, text.length - 1) : text;
}

List<Map<String, dynamic>> _bodyOps(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! List || decoded.isEmpty) {
    throw const FormatException('正文格式无效');
  }
  return [
    for (final op in decoded)
      if (op is Map<String, dynamic> &&
          op['insert'] is String &&
          (op['attributes'] == null ||
              op['attributes'] is Map<String, dynamic>))
        op
      else
        throw const FormatException('正文格式无效')
  ];
}

void validateDiaryBody(Entry entry) {
  final raw = entry.bodyDelta;
  if (raw == null) return;
  final content = _bodyOps(raw).map((op) => op['insert'] as String).join();
  if (content != '${entry.text}\n') {
    throw const FormatException('备份正文与样式内容不一致');
  }
}

Document openDiaryBody(Entry? entry) {
  try {
    if (entry?.bodyDelta case final raw?) {
      validateDiaryBody(entry!);
      return Document.fromJson(_bodyOps(raw));
    }
  } on Exception {
    // A malformed style record still has the searchable plain text.
  }
  return Document.fromJson([
    {'insert': '${entry?.text ?? ""}\n'}
  ]);
}

String? encodeDiaryBody(Document document) {
  final ops = document.toDelta().toJson();
  return ops.any((op) => op['attributes'] != null) ? jsonEncode(ops) : null;
}

class DiaryParagraph {
  final TextSpan text;
  final TextAlign align;
  const DiaryParagraph(this.text, this.align);
}

List<DiaryParagraph> diaryParagraphs(
    Entry entry, TextStyle base, TextAlign defaultAlign) {
  final raw = entry.bodyDelta;
  if (raw == null) {
    return [
      DiaryParagraph(TextSpan(text: entry.text, style: base), defaultAlign)
    ];
  }
  try {
    final paragraphs = <DiaryParagraph>[];
    var spans = <TextSpan>[];
    var listNumber = 0;
    for (final op in _bodyOps(raw)) {
      final attributes = op['attributes'] as Map<String, dynamic>? ?? const {};
      final parts = (op['insert'] as String).split('\n');
      for (var i = 0; i < parts.length; i++) {
        if (parts[i].isNotEmpty) {
          final size = double.tryParse(attributes['size'].toString());
          final color = attributes['color'];
          final argb =
              color is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color)
                  ? int.parse(color.substring(1), radix: 16) | 0xff000000
                  : null;
          spans.add(TextSpan(
            text: parts[i],
            style: TextStyle(
              fontSize:
                  size != null && size.isFinite ? size.clamp(8, 72) : null,
              fontWeight: attributes['bold'] == true ? FontWeight.bold : null,
              fontStyle: attributes['italic'] == true ? FontStyle.italic : null,
              color: argb == null ? null : Color(argb),
            ),
          ));
        }
        if (i == parts.length - 1) break;
        final numbered = attributes['list'] == 'ordered';
        listNumber = numbered ? listNumber + 1 : 0;
        final header = attributes['header'];
        final spacing = double.tryParse(attributes['line-height'].toString());
        final style = base.copyWith(
          fontSize: header == 1
              ? (base.fontSize ?? 17) * 1.5
              : header == 2
                  ? (base.fontSize ?? 17) * 1.25
                  : null,
          fontWeight: header == 1 || header == 2 ? FontWeight.bold : null,
          height:
              spacing != null && spacing.isFinite ? spacing.clamp(1, 3) : null,
        );
        paragraphs.add(DiaryParagraph(
          TextSpan(style: style, children: [
            if (numbered) TextSpan(text: '$listNumber.  '),
            if (attributes['list'] == 'bullet') const TextSpan(text: '•  '),
            if (spans.isEmpty) const TextSpan(text: '\u200b'),
            ...spans,
          ]),
          switch (attributes['align']) {
            'left' => TextAlign.left,
            'center' => TextAlign.center,
            'right' => TextAlign.right,
            _ => defaultAlign,
          },
        ));
        spans = [];
      }
    }
    if (paragraphs.isNotEmpty) return paragraphs;
  } on FormatException {
    // The plain text remains readable if this record cannot be rendered.
  }
  return [
    DiaryParagraph(TextSpan(text: entry.text, style: base), defaultAlign)
  ];
}
