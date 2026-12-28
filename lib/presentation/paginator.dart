import 'package:flutter/material.dart';

import '../domain/book.dart';

class TextPaginator implements BookPaginator {
  final String fontFamily;
  const TextPaginator({this.fontFamily = 'StorySerif'});
  TextStyle style(LayoutSpec s) => TextStyle(
    inherit: false,
    fontFamily: fontFamily,
    fontSize: s.fontSize,
    height: 1.55,
  );
  @override
  Future<PageLayout> layout(BookEdition book, LayoutSpec spec) async {
    final result = <WordRange>[];
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.linear(spec.scale),
    );
    var start = 0;
    while (start < book.words.length) {
      final chapter = book.chapters[book.words[start].chapter];
      final chapterEnd = chapter.range.end;
      final availableHeight =
          spec.height - (start == chapter.range.start ? 38 : 0);
      var lo = start + 1, hi = chapterEnd.clamp(start + 1, start + 600);
      // Find maximum fitting range with exact text metrics, never split words.
      while (lo < hi) {
        final mid = (lo + hi + 1) ~/ 2;
        painter.text = TextSpan(
          text: book.text(WordRange(start, mid)),
          style: style(spec),
        );
        painter.layout(maxWidth: spec.width);
        if (painter.height <= availableHeight) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
      result.add(WordRange(start, lo));
      start = lo;
      if (result.length % 24 == 0) await Future<void>.delayed(Duration.zero);
    }
    painter.dispose();
    return PageLayout(result);
  }
}
