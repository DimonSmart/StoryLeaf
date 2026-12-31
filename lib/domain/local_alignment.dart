import 'dart:math';
import 'dart:typed_data';

import 'book.dart';
import 'reading.dart';
import 'speech.dart';

/// Experimental reference alignment of actual English ASR hypotheses. Exact
/// lexical matches (including declared spoken forms) are evidence; unmatched
/// or inserted tokens only contribute to estimated quality, never coverage.
class LocalReadingAligner implements ReadingAligner {
  const LocalReadingAligner();
  @override
  Future<EngineAvailability> checkAvailability(BookLanguage language) async =>
      language == BookLanguage.en
      ? const EngineAvailability(Availability.ready)
      : const EngineAvailability(
          Availability.unsupportedLanguage,
          'English alignment only',
        );
  @override
  Future<AlignmentSession> open(AlignmentConfig config) async {
    if (!(await checkAvailability(config.book.language)).ready)
      throw StateError('Alignment unavailable');
    return _LocalAlignment(config);
  }
}

class _Lexeme {
  final String text;
  final int word;
  final SampleInterval? time;
  const _Lexeme(this.text, this.word, [this.time]);
}

List<String> _canonical(String text) {
  final forms = spokenForms(text, BookLanguage.en);
  // Use the same deterministic normalization for the model and the book.
  return forms.last.where((v) => v.isNotEmpty).toList();
}

class _LocalAlignment implements AlignmentSession {
  final AlignmentConfig config;
  late WordRange _visible = config.visibleRange;
  late int _cursor = _visible.start;
  late int _floor = _visible.start, _ceiling = _visible.end;
  final _finalized = <String>{};
  bool _cancelled = false, _hasFinalAnchor = false;
  _LocalAlignment(this.config);

  @override
  void setVisibleRange(WordRange range) {
    if (range.start > _ceiling || range.end < _floor) {
      // Explicit jump to a different region: start there; do not credit the gap.
      _floor = range.start;
      _ceiling = range.end;
      _cursor = range.start;
      _hasFinalAnchor = false;
    } else {
      _floor = min(_floor, range.start);
      _ceiling = max(_ceiling, range.end);
      // Returning to a previous page is allowed and unique evidence is deduped.
      if (range.end <= _cursor) {
        _cursor = range.start;
        _hasFinalAnchor = false;
      }
    }
    _visible = range;
  }

  @override
  Future<AlignmentUpdate> apply(RecognitionUpdate update) async {
    if (_cancelled ||
        update.config.sessionId != config.audio.sessionId ||
        update.config.generation != config.audio.generation ||
        _finalized.contains(update.utterance))
      return const AlignmentUpdate();
    if (update.isFinal) _finalized.add(update.utterance);
    final hypothesis = <_Lexeme>[
      for (final (i, token) in update.tokens.indexed)
        for (final word in _canonical(token.text))
          _Lexeme(word, i, token.interval ?? update.interval),
    ];
    if (hypothesis.isEmpty || hypothesis.length > 512)
      return const AlignmentUpdate();
    // Bounded semi-global alignment against the currently read pages around
    // the committed cursor. Never search the entire book for isolated words.
    final start = max(_floor, _cursor - 8);
    // The first words may be read from anywhere on the displayed spread,
    // e.g. a goal whose exact start is in the middle of a page. After the
    // first final anchor, restrict search to a bounded forward neighborhood.
    final lookAhead = _hasFinalAnchor
        ? max(20, hypothesis.length * 3 + 12)
        : 512;
    final end = min(
      min(_ceiling, config.book.words.length),
      _cursor + lookAhead,
    );
    if (end <= start) return const AlignmentUpdate();
    final reference = <_Lexeme>[
      for (var index = start; index < end; index++)
        for (final word in _canonical(config.book.words[index].text))
          _Lexeme(word, index),
    ];
    if (reference.isEmpty) return const AlignmentUpdate();
    final repeats = _collapseRetries(reference, hypothesis);
    final operations = _align(reference, hypothesis);
    final exact = operations.where((o) => o.kind == _Edit.match).toList();
    var streak = 0, longestStreak = 0;
    for (final operation in operations) {
      streak = operation.kind == _Edit.match ? streak + 1 : 0;
      longestStreak = max(longestStreak, streak);
    }
    // Reject accidental matches to a few common words. For short utterances,
    // accept only exact, ordered words at the point where reading left off.
    if (hypothesis.length >= 4
        ? exact.length < 3 ||
              (exact.length / hypothesis.length < .60 &&
                  !(exact.length >= 8 && longestStreak >= 5))
        : exact.length != hypothesis.length ||
              exact.firstOrNull == null ||
              reference[exact.first.ref!].word > _cursor + 1) {
      return const AlignmentUpdate();
    }
    final required = <int, int>{};
    final hits = <int, List<SampleInterval>>{};
    for (final word in reference) {
      required.update(word.word, (value) => value + 1, ifAbsent: () => 1);
    }
    for (final match in exact) {
      final word = reference[match.ref!].word;
      hits.putIfAbsent(word, () => []).add(hypothesis[match.hyp!].time!);
    }
    final confirmed = <int>{
      for (final entry in hits.entries)
        if (entry.value.length == required[entry.key]) entry.key,
    };
    if (confirmed.isEmpty) return const AlignmentUpdate();
    final first = confirmed.reduce(min), last = confirmed.reduce(max);
    if (!update.isFinal)
      return AlignmentUpdate(position: last, provisional: confirmed);
    _cursor = max(_cursor, last + 1);
    _hasFinalAnchor = true;
    final facts = <AlignmentFact>[];
    for (final word in confirmed) {
      final times = hits[word]!;
      facts.add(
        AlignmentFact(
          '${update.utterance}:word:$word',
          word,
          SampleInterval(
            times.map((t) => t.start).reduce(min),
            times.map((t) => t.end).reduce(max),
          ),
          WordMatch.confirmed,
        ),
      );
    }
    // A reference mismatch or omission between accepted anchors affects the
    // word's quality, without counting it as read. Insertions/retries are
    // attributed to the nearest accepted anchor; duplicate words never earn
    // extra coverage. These are ASR-estimated deviations, not human grades.
    // A tandem retry absent from the printed passage is not an invitation to
    // map its second copy to later similar words. Keep the first evidence and
    // attach each repeated token to its corresponding accepted book position.
    final matched = <_Lexeme, int>{
      for (final op in exact) hypothesis[op.hyp!]: reference[op.ref!].word,
    };
    for (final (i, retry) in repeats.indexed) {
      final word = matched[retry.$1] ?? first;
      if (confirmed.contains(word)) {
        facts.add(
          AlignmentFact(
            '${update.utterance}:retry:$i',
            word,
            retry.$2.time!,
            WordMatch.unresolved,
            error: true,
          ),
        );
      }
    }
    var anchor = first;
    for (final (i, op) in operations.indexed) {
      if (op.kind == _Edit.match) {
        final word = reference[op.ref!].word;
        if (confirmed.contains(word)) anchor = word;
      } else if (op.kind == _Edit.insert) {
        final h = hypothesis[op.hyp!];
        facts.add(
          AlignmentFact(
            '${update.utterance}:extra:$i',
            anchor,
            h.time!,
            WordMatch.unresolved,
            error: true,
          ),
        );
      } else {
        final word = reference[op.ref!].word;
        if (word < first || word > last || confirmed.contains(word)) continue;
        final time = op.hyp == null
            ? update.interval
            : hypothesis[op.hyp!].time!;
        facts.add(
          AlignmentFact(
            '${update.utterance}:error:$i',
            word,
            time,
            WordMatch.unresolved,
            error: true,
          ),
        );
      }
    }
    return AlignmentUpdate(position: last, facts: facts);
  }

  @override
  Future<AlignmentUpdate> finish() async => const AlignmentUpdate();
  @override
  Future<void> cancel() async {
    _cancelled = true;
  }
}

/// Collapse immediately repeated phrases only when the book itself does not
/// print that tandem repetition. Preserve the observed samples for quality.
List<(_Lexeme, _Lexeme)> _collapseRetries(
  List<_Lexeme> reference,
  List<_Lexeme> hypothesis,
) {
  final repeats = <(_Lexeme, _Lexeme)>[];
  bool same(List<_Lexeme> words, int a, int b, int length) {
    for (var k = 0; k < length; k++) {
      if (words[a + k].text != words[b + k].text) return false;
    }
    return true;
  }

  bool printed(int start, int length) {
    for (var i = 0; i + 2 * length <= reference.length; i++) {
      if (!same(reference, i, i + length, length)) continue;
      var equal = true;
      for (var k = 0; k < length; k++) {
        if (reference[i + k].text != hypothesis[start + k].text) {
          equal = false;
          break;
        }
      }
      if (equal) return true;
    }
    return false;
  }

  for (var start = 0; start + 1 < hypothesis.length;) {
    var retryLength = 0;
    for (
      var length = min(64, (hypothesis.length - start) ~/ 2);
      length > 0;
      length--
    ) {
      if (same(hypothesis, start, start + length, length) &&
          !printed(start, length)) {
        retryLength = length;
        break;
      }
    }
    if (retryLength == 0) {
      start++;
      continue;
    }
    for (var k = 0; k < retryLength; k++) {
      repeats.add((hypothesis[start + k], hypothesis[start + retryLength + k]));
    }
    hypothesis.removeRange(start + retryLength, start + 2 * retryLength);
  }
  return repeats;
}

enum _Edit { match, substitute, delete, insert }

class _Operation {
  final _Edit kind;
  final int? ref, hyp;
  const _Operation(this.kind, this.ref, this.hyp);
}

/// Unit-cost Levenshtein, exact-match tie breaker; free reference prefix and
/// suffix (the child may be reading a short part of the visible passage).
List<_Operation> _align(List<_Lexeme> reference, List<_Lexeme> hypothesis) {
  final n = hypothesis.length, m = reference.length, width = m + 1;
  final scores = Int32List((n + 1) * width);
  final parents = Uint8List(scores.length);
  const cost = 10000;
  for (var i = 1; i <= n; i++) {
    scores[i * width] = i * cost;
    parents[i * width] = _Edit.insert.index;
    for (var j = 1; j <= m; j++) {
      final at = i * width + j;
      final equal = hypothesis[i - 1].text == reference[j - 1].text;
      var best = scores[at - width - 1] + (equal ? -1 : cost);
      var op = equal ? _Edit.match : _Edit.substitute;
      final delete = scores[at - 1] + cost, insert = scores[at - width] + cost;
      if (delete < best) {
        best = delete;
        op = _Edit.delete;
      }
      if (insert < best) {
        best = insert;
        op = _Edit.insert;
      }
      scores[at] = best;
      parents[at] = op.index;
    }
  }
  var j = 0;
  for (var col = 1; col <= m; col++) {
    if (scores[n * width + col] < scores[n * width + j]) j = col;
  }
  var i = n;
  final out = <_Operation>[];
  while (i > 0) {
    final op = _Edit.values[parents[i * width + j]];
    switch (op) {
      case _Edit.match:
      case _Edit.substitute:
        out.add(_Operation(op, --j, --i));
      case _Edit.delete:
        out.add(_Operation(op, --j, null));
      case _Edit.insert:
        out.add(_Operation(op, null, --i));
    }
  }
  return out.reversed.toList();
}

/// Provisional experimental policy from the adult-volunteer Speech Lab. Goal
/// completion is independent of estimated quality; no automatic voice verdict.
class LocalTextCompletionPolicy implements CompletionPolicy {
  const LocalTextCompletionPolicy();
  @override
  CompletionDecision evaluate(CompletionInput input) {
    if (!input.available) return CompletionDecision.unavailable;
    final r = input.range, c = input.coverage;
    if (r.length == 0) return CompletionDecision.notReached;
    int count(int start, int end) =>
        c.words.where((n) => n >= start && n < end).length;
    final anchorSize = min(5, r.length), requiredAnchor = min(3, anchorSize);
    if (count(r.start, r.end) < (r.length * .90).ceil() ||
        ReferenceCompletionPolicy.maxGap(r, c.words) > 8 ||
        count(r.start, r.start + anchorSize) < requiredAnchor ||
        count(r.end - anchorSize, r.end) < requiredAnchor ||
        count(max(r.start, r.end - 2), r.end) == 0)
      return CompletionDecision.notReached;
    if (input.voiceRequired &&
        (c.qualified.where(r.contains).length < (r.length * .90).ceil() ||
            ReferenceCompletionPolicy.maxGap(r, c.qualified) > 10 ||
            c.pending.where(r.contains).any((n) => !c.qualified.contains(n)) ||
            c.mismatched
                .where(r.contains)
                .any((n) => !c.qualified.contains(n))))
      return CompletionDecision.needsReview;
    return CompletionDecision.reached;
  }
}
