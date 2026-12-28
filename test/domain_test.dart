import 'package:flutter_test/flutter_test.dart';
import 'package:storyleaf/domain/book.dart';
import 'package:storyleaf/domain/reading.dart';

BookEdition bookOf(int n) => BookEdition.fromJson({
  'id': 'b',
  'title': 'Book',
  'author': 'Author',
  'source': 'test',
  'language': 'en',
  'chapters': [
    {
      'title': 'One',
      'paragraphs': ['${List.generate(n, (i) => 'word${i + 1}').join(' ')}.'],
    },
  ],
});
WordEvidence fact(
  int word,
  String day, {
  bool error = false,
  VoiceStatus voice = VoiceStatus.notRequested,
  WordMatch match = WordMatch.confirmed,
}) => WordEvidence(
  id: '$day:$word:$error',
  profile: 'a',
  edition: 'b',
  session: 'session',
  word: word,
  startSample: 0,
  endSample: 320,
  day: LocalDay(day, DateTime.parse(day), 0),
  match: match,
  voice: voice,
  error: error,
);
void main() {
  test('book stable indices, punctuation, RU/EN normalization', () {
    final b = BookEdition.fromJson({
      'id': 'ru',
      'title': 'Книга',
      'author': 'А',
      'source': 'test',
      'language': 'ru',
      'chapters': [
        {
          'title': 'One',
          'paragraphs': ['«Ёжик», сказал он.', 'Тёмный лес.'],
        },
      ],
    });
    expect(b.words.map((x) => x.text), [
      'Ёжик',
      'сказал',
      'он',
      'Тёмный',
      'лес',
    ]);
    expect(b.text(const WordRange(0, 5)), '«Ёжик», сказал он.\n\nТёмный лес.');
    expect(normalizeWord('Ёжик!', BookLanguage.ru), 'ежик');
    expect(normalizeWord('DON’T', BookLanguage.en), "don't");
  });
  test('daily and lifetime counts independent; error survives correction', () {
    final d1 = [
      for (var i = 0; i < 100; i++) fact(i, '2026-01-01'),
      fact(6, '2026-01-01', error: true),
      fact(17, '2026-01-01', error: true),
    ];
    final d2 = [
      for (var i = 80; i < 150; i++) fact(i, '2026-01-02'),
      fact(17, '2026-01-02', error: true, match: WordMatch.unresolved),
    ];
    expect(Coverage(d1).words.length, 100);
    expect(Coverage(d2).words.length, 70);
    expect(Coverage([...d1, ...d2]).words.length, 150);
    expect(Coverage(d1).errors.length, 2);
    expect(Coverage(d2).errors.length, 1);
  });
  test('voice is independent and mismatch cannot become reading error', () {
    final c = Coverage([
      fact(1, '2026-01-01', error: true, voice: VoiceStatus.mismatched),
      fact(2, '2026-01-01', voice: VoiceStatus.matched),
    ]);
    expect(c.words, {1, 2});
    expect(c.errors, isEmpty);
    expect(c.qualified, {2});
  });
  test('typed goal range survives repagination and bounds', () {
    final b = bookOf(500);
    final layout = PageLayout([
      const WordRange(0, 90),
      const WordRange(90, 180),
      const WordRange(180, 250),
      const WordRange(250, 500),
    ]);
    final r = goalRange(b, 10, GoalUnit.pages, 2, layout: layout);
    expect((r.start, r.end), (10, 180));
    expect(goalRange(b, 490, GoalUnit.words, 30).end, 500);
    expect(() => goalRange(b, 500, GoalUnit.words, 1), throwsArgumentError);
    expect(goalRange(b, 10, GoalUnit.chapter, 1).end, 500);
  });
  test('reference completion and gap, voice, manual unchanged coverage', () {
    final b = bookOf(300), day = '2026-01-01';
    const p = ReferenceCompletionPolicy();
    final facts = [
      for (var i = 0; i < 300; i++)
        if (i % 25 != 0) fact(i, day),
    ];
    final c = Coverage(facts);
    expect(c.words.length, 288);
    expect(
      p.evaluate(
        CompletionInput(
          b,
          const WordRange(0, 300),
          c,
          voiceRequired: false,
          available: true,
        ),
      ),
      CompletionDecision.reached,
    );
    expect(
      p.evaluate(
        CompletionInput(
          b,
          const WordRange(0, 300),
          c,
          voiceRequired: true,
          available: true,
        ),
      ),
      CompletionDecision.needsReview,
    );
    expect(
      p.evaluate(
        CompletionInput(
          b,
          const WordRange(0, 300),
          c,
          voiceRequired: false,
          available: false,
        ),
      ),
      CompletionDecision.unavailable,
    );
    final gap = Coverage([
      for (var i = 0; i < 300; i++)
        if (i < 30 || i >= 40) fact(i, day),
    ]);
    expect(
      p.evaluate(
        CompletionInput(
          b,
          const WordRange(0, 300),
          gap,
          voiceRequired: false,
          available: true,
        ),
      ),
      CompletionDecision.notReached,
    );
    final plan = DailyPlan(
      id: 'p',
      profile: 'a',
      edition: 'b',
      date: day,
      revision: 1,
      amount: 300,
      range: const WordRange(0, 300),
      unit: GoalUnit.words,
      created: DateTime.utc(2026),
    );
    expect(goalPercent(plan, c), 96);
    expect(
      goalPercent(
        plan.change(status: PlanStatus.completed, kind: CompletionKind.parent),
        c,
      ),
      100,
    );
    expect(c.words.length, 288);
  });

  test('reference split/merge and contractions/numbers are deterministic', () {
    expect(spokenForms('DON’T', BookLanguage.en), [
      ["don't"],
      ['do', 'not'],
    ]);
    expect(spokenForms('twenty-one', BookLanguage.en), [
      ['twenty-one'],
      ['twenty', 'one'],
    ]);
    expect(spokenForms('2', BookLanguage.ru), [
      ['2'],
      ['два'],
    ]);
    expect(normalizeWord('ЁЖ', BookLanguage.ru), 'еж');
    final b = bookOf(500);
    expect(goalRange(b, 10, GoalUnit.range, 1, end: 30).length, 20);
    expect(
      () => goalRange(b, 10, GoalUnit.range, 1, end: 10),
      throwsArgumentError,
    );
  });
}
