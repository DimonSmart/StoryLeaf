import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:storyleaf/domain/book.dart';
import 'package:storyleaf/domain/local_alignment.dart';
import 'package:storyleaf/domain/reading.dart';
import 'package:storyleaf/domain/speech.dart';

BookEdition fixtureBook(String text) => BookEdition.fromJson({
  'id': 'tom-sawyer-en-001',
  'title': 'Fixture',
  'author': 'Twain',
  'source': 'public domain',
  'language': 'en',
  'chapters': [
    {
      'title': 'Passage',
      'paragraphs': [text],
    },
  ],
});
const config = AudioConfig('alignment-fixture', 1);
final _wordPattern = RegExp(
  r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*",
  unicode: true,
);
RecognitionUpdate hypothesis(
  String text,
  String utterance, {
  required bool finalResult,
  int revision = 1,
}) => RecognitionUpdate(
  config,
  utterance,
  revision,
  finalResult,
  const SampleInterval(0, 100000),
  [
    for (final (i, m) in _wordPattern.allMatches(text).indexed)
      RecognizedToken(
        m.group(0)!,
        interval: SampleInterval(i * 100, (i + 1) * 100),
      ),
  ],
);
Coverage coverage(List<AlignmentFact> facts) => Coverage([
  for (final f in facts)
    WordEvidence(
      id: f.id,
      profile: 'p',
      edition: 'e',
      session: 's',
      word: f.word,
      startSample: f.interval.start,
      endSample: f.interval.end,
      day: LocalDay.at(DateTime(2026, 1, 1)),
      match: f.match,
      voice: VoiceStatus.notRequested,
      error: f.error,
    ),
]);
CompletionDecision decision(BookEdition b, Coverage c, {bool voice = false}) =>
    const LocalTextCompletionPolicy().evaluate(
      CompletionInput(
        b,
        WordRange(0, b.words.length),
        c,
        voiceRequired: voice,
        available: true,
      ),
    );

void main() {
  final fixture = File('experiments/speech-lab/fixtures/tom-sawyer-en-001.txt')
      .readAsStringSync();
  final book = fixtureBook(fixture);
  test('Frozen independent ASR hypotheses: both natural takes complete, both incomplete controls fail', () async {
    final json = jsonDecode(
      File('experiments/speech-lab/results/first-run.json').readAsStringSync(),
    );
    final r = json['runs'][0];
    expect(book.words.length, 143);
    for (final (cases, expected) in [
      (r['takes'], CompletionDecision.reached),
      (r['negative_controls'], CompletionDecision.notReached),
    ]) {
      for (final item in cases) {
        final aligner = await const LocalReadingAligner().open(
          AlignmentConfig(config, book, WordRange(0, book.words.length)),
        );
        final update = await aligner.apply(
          hypothesis(item['hypothesis_not_gold'], 'a', finalResult: true),
        );
        final c = coverage(update.facts);
        expect(
          decision(book, c),
          expected,
          reason:
              '${item['file'] ?? item['control']}: ${c.words.length} matches with ${c.errors.length} affected words',
        );
        expect(c.errors, isNotEmpty);
        expect(c.words.length, lessThanOrEqualTo(book.words.length));
        expect(
          (await aligner.apply(
            hypothesis(item['hypothesis_not_gold'], 'a', finalResult: true),
          )).facts,
          isEmpty,
        );
      }
    }
  });
  test('Partial replacement, segmentation, repeated words, explicit gap and unverified voice', () async {
    final aligner = await const LocalReadingAligner().open(
      AlignmentConfig(config, book, WordRange(0, book.words.length)),
    );
    final a = book.text(const WordRange(0, 45));
    final b = book.text(const WordRange(45, 90));
    final c = book.text(WordRange(90, book.words.length));
    final partial = await aligner.apply(hypothesis(a, 'a', finalResult: false));
    expect(partial.provisional, isNotEmpty);
    expect(partial.facts, isEmpty);
    final facts = <AlignmentFact>[];
    for (final (id, text) in [('a', '$a $a'), ('b', b), ('c', c)]) {
      facts.addAll(
        (await aligner.apply(
          hypothesis(text, id, finalResult: true, revision: 2),
        )).facts,
      );
    }
    final merged = coverage(facts);
    expect(merged.words.length, book.words.length);
    expect(merged.errors, isNotEmpty);
    expect(decision(book, merged), CompletionDecision.reached);
    expect(decision(book, merged, voice: true), CompletionDecision.needsReview);
    for (final text in [
      book.text(const WordRange(0, 130)),
      '${book.text(const WordRange(0, 60))} ${book.text(WordRange(75, book.words.length))}',
      List.filled(143, 'banana').join(' '),
      book.text(WordRange(120, book.words.length)),
    ]) {
      final x = await const LocalReadingAligner().open(
        AlignmentConfig(config, book, WordRange(0, book.words.length)),
      );
      final result = await x.apply(
        hypothesis(text, 'negative', finalResult: true),
      );
      expect(
        decision(book, coverage(result.facts)),
        CompletionDecision.notReached,
      );
    }
  });
  test(
    'Printed repeated words are distinct legitimate book positions',
    () async {
      final book = fixtureBook('He had had enough and went home.');
      final aligner = await const LocalReadingAligner().open(
        AlignmentConfig(config, book, WordRange(0, book.words.length)),
      );
      final result = await aligner.apply(
        hypothesis(
          'He had had enough and went home',
          'printed',
          finalResult: true,
        ),
      );
      final c = coverage(result.facts);
      expect(c.words.length, book.words.length);
      expect(c.errors, isEmpty);
    },
  );
  test(
    'A short first partial can align at a goal starting mid-spread',
    () async {
      final edition = BookEdition.fromJson(
        jsonDecode(
          File('assets/books/tom-sawyer-1876-v1.json').readAsStringSync(),
        ),
      );
      const goalStart = 178;
      final alignment = await const LocalReadingAligner().open(
        AlignmentConfig(config, edition, const WordRange(100, 300)),
      );
      final passage = edition.text(const WordRange(goalStart, goalStart + 8));
      final result = await alignment.apply(
        hypothesis(passage, 'mid-spread', finalResult: false),
      );
      expect(result.provisional, {
        for (var i = goalStart; i < goalStart + 8; i++) i,
      });
    },
  );
}
