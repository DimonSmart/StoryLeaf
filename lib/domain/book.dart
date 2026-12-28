/// Stable addresses are zero-based word indices scoped to one immutable edition.
enum BookLanguage { en, ru, es }

class WordRange {
  final int start, end;
  const WordRange(this.start, this.end)
    : assert(start >= 0),
      assert(end >= start);
  int get length => end - start;
  bool contains(int index) => index >= start && index < end;
}

class WordToken {
  final int index, paragraph, chapter, sentence;
  final String text, before;
  const WordToken(
    this.index,
    this.paragraph,
    this.chapter,
    this.sentence,
    this.text,
    this.before,
  );
}

/// Non-words ( punctuation/whitespace) remain in the original spans.
class Chapter {
  final String title;
  final WordRange range;
  const Chapter(this.title, this.range);
}

class BookEdition {
  final String id, title, author, source;
  final BookLanguage language;
  final List<WordToken> words;
  final List<Chapter> chapters;
  final String trailing;
  BookEdition._(
    this.id,
    this.title,
    this.author,
    this.source,
    this.language,
    this.words,
    this.chapters,
    this.trailing,
  );
  static final _word = RegExp(
    r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*",
    unicode: true,
  );
  factory BookEdition.fromJson(Map<String, dynamic> data) {
    final words = <WordToken>[];
    final chapters = <Chapter>[];
    var paragraph = 0, sentence = 0;
    var pending = '';
    for (final (chapterIndex, item) in (data['chapters'] as List).indexed) {
      final start = words.length;
      for (final p in item['paragraphs'] as List) {
        final text = p as String;
        var last = 0;
        for (final m in _word.allMatches(text)) {
          final prefix = pending + text.substring(last, m.start);
          if (RegExp(r'[.!?…]').hasMatch(prefix)) sentence++;
          words.add(
            WordToken(
              words.length,
              paragraph,
              chapterIndex,
              sentence,
              m.group(0)!,
              prefix,
            ),
          );
          pending = '';
          last = m.end;
        }
        pending += '${text.substring(last)}\n\n';
        paragraph++;
      }
      chapters.add(
        Chapter(item['title'] as String, WordRange(start, words.length)),
      );
    }
    return BookEdition._(
      data['id'],
      data['title'],
      data['author'],
      data['source'],
      BookLanguage.values.byName(data['language']),
      List.unmodifiable(words),
      List.unmodifiable(chapters),
      pending.trimRight(),
    );
  }

  /// Each interword span belongs to the previous word for page boundaries.
  String suffix(int index) =>
      index + 1 == words.length ? trailing : words[index + 1].before;
  String displayWord(int index) => words[index].text + suffix(index);
  String text(WordRange range) {
    if (range.length == 0) return '';
    final out = StringBuffer(range.start == 0 ? words.first.before : '');
    for (var i = range.start; i < range.end; i++) {
      out.write(displayWord(i));
    }
    return out.toString().trimRight();
  }
}

String normalizeWord(String word, BookLanguage language) {
  var normalized = word.toLowerCase().replaceAll('’', "'").trim();
  if (language == BookLanguage.ru) normalized = normalized.replaceAll('ё', 'е');
  return normalized.replaceAll(RegExp(r"[^\p{L}\p{N}'\-]", unicode: true), '');
}

/// Small deterministic normalization fixtures, not a calibrated aligner.
/// A display token can be spoken as more than one token.
List<List<String>> spokenForms(String text, BookLanguage language) {
  final n = normalizeWord(text, language);
  final result = <List<String>>[
    [n],
  ];
  if (n.contains('-')) result.add(n.split('-'));
  if (language == BookLanguage.en) {
    final variants = {
      "don't": "do not",
      "can't": "can not",
      "I'm".toLowerCase(): "i am",
      "it's": "it is",
      "we're": "we are",
    };
    if (variants.containsKey(n)) result.add(variants[n]!.split(' '));
  }
  final number = int.tryParse(n);
  if (number != null && number >= 0 && number <= 10) {
    final names = language == BookLanguage.ru
        ? [
            'ноль',
            'один',
            'два',
            'три',
            'четыре',
            'пять',
            'шесть',
            'семь',
            'восемь',
            'девять',
            'десять',
          ]
        : [
            'zero',
            'one',
            'two',
            'three',
            'four',
            'five',
            'six',
            'seven',
            'eight',
            'nine',
            'ten',
          ];
    if (language != BookLanguage.es) result.add([names[number]]);
  }
  return result;
}

class LayoutSpec {
  final double width, height, fontSize, scale;
  const LayoutSpec(this.width, this.height, this.fontSize, this.scale);
}

class PageLayout {
  final List<WordRange> pages;
  final LayoutSpec? spec;
  const PageLayout(this.pages, {this.spec});
  String get version => spec == null
      ? "fixture"
      : "${spec!.width.round()}:${spec!.height.round()}:${spec!.fontSize}:${spec!.scale}";
  int pageFor(int word) {
    var low = 0, high = pages.length - 1;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (pages[mid].end <= word) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }
}

abstract interface class BookPaginator {
  Future<PageLayout> layout(BookEdition book, LayoutSpec spec);
}
