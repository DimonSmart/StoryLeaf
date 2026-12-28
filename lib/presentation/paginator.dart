import 'package:flutter/material.dart';

import '../domain/book.dart';

/// Shared reader geometry: phones in landscape remain a single readable page.
class ReaderGeometry {
  final bool spread;
  final double margin;
  final LayoutSpec spec;
  ReaderGeometry._(this.spread, this.margin, this.spec);
  factory ReaderGeometry.forViewport(
    Size viewport,
    double fontSize,
    TextScaler textScaler,
  ) {
    final spread =
        viewport.width >= 760 &&
        viewport.height >= 500 &&
        viewport.width > viewport.height * 1.1;
    final margin = spread
        ? 36.0
        : viewport.width < 500
        ? 22.0
        : ((viewport.width - 620) / 2).clamp(40.0, 170.0);
    return ReaderGeometry._(
      spread,
      margin,
      LayoutSpec(
        (spread ? viewport.width / 2 : viewport.width) - margin * 2,
        (viewport.height - 82).clamp(90.0, 2000.0),
        fontSize,
        textScaler.scale(fontSize) / fontSize,
      ),
    );
  }
}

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
          spec.height - (start == chapter.range.start ? 88 : 0);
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
    return PageLayout(result, spec: spec);
  }
}
