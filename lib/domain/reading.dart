import 'book.dart';

enum VoiceStatus {
  notRequested,
  pending,
  matched,
  uncertain,
  mismatched,
  unavailable,
}

enum WordMatch { confirmed, approximate, unresolved }

enum Measurement { notMeasured, measured, partial }

enum GoalUnit { words, pages, chapter, range }

enum PlanStatus { active, completed, cancelled, replaced }

enum CompletionKind { automatic, textOnly, parent }

enum CompletionDecision { notReached, reached, needsReview, unavailable }

class LocalDay {
  final String date;
  final DateTime utc;
  final int offsetMinutes;
  const LocalDay(this.date, this.utc, this.offsetMinutes);
  factory LocalDay.at(DateTime time) {
    final l = time.isUtc ? time.toLocal() : time;
    return LocalDay(
      '${l.year.toString().padLeft(4, '0')}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}',
      l.toUtc(),
      l.timeZoneOffset.inMinutes,
    );
  }
  factory LocalDay.fromUtcOffset(DateTime utc, int offsetMinutes) {
    final local = utc.toUtc().add(Duration(minutes: offsetMinutes));
    return LocalDay(
      local.toIso8601String().substring(0, 10),
      utc.toUtc(),
      offsetMinutes,
    );
  }
  static String subtract(String day, int count) =>
      DateTime.parse("${day}T00:00:00Z")
          .subtract(Duration(days: count))
          .toIso8601String()
          .substring(0, 10);
}

abstract interface class Clock {
  DateTime now();
}

class SystemClock implements Clock {
  @override
  DateTime now() => DateTime.now();
}

class WordEvidence {
  final String id, profile, edition, session;
  final int word, startSample, endSample;
  final LocalDay day;
  final WordMatch match;
  final VoiceStatus voice;
  final bool error;
  const WordEvidence({
    required this.id,
    required this.profile,
    required this.edition,
    required this.session,
    required this.word,
    required this.startSample,
    required this.endSample,
    required this.day,
    required this.match,
    required this.voice,
    this.error = false,
  });
  bool get accepted => match != WordMatch.unresolved;
  bool get countedError =>
      error &&
      (voice == VoiceStatus.notRequested || voice == VoiceStatus.matched);
}

class DailyPlan {
  final String id, profile, edition, date;
  final int revision, amount;
  final WordRange range;
  final GoalUnit unit;
  final PlanStatus status;
  final CompletionKind? kind;
  final DateTime created;
  final DateTime? completed;
  final bool acknowledged, voiceRequired;
  const DailyPlan({
    required this.id,
    required this.profile,
    required this.edition,
    required this.date,
    required this.revision,
    required this.amount,
    required this.range,
    required this.unit,
    required this.created,
    this.status = PlanStatus.active,
    this.kind,
    this.completed,
    this.acknowledged = false,
    this.voiceRequired = false,
  });
  DailyPlan change({
    PlanStatus? status,
    CompletionKind? kind,
    DateTime? completed,
    bool? acknowledged,
  }) => DailyPlan(
    id: id,
    profile: profile,
    edition: edition,
    date: date,
    revision: revision,
    amount: amount,
    range: range,
    unit: unit,
    created: created,
    status: status ?? this.status,
    kind: kind ?? this.kind,
    completed: completed ?? this.completed,
    acknowledged: acknowledged ?? this.acknowledged,
    voiceRequired: voiceRequired,
  );
}

WordRange goalRange(
  BookEdition book,
  int start,
  GoalUnit unit,
  int amount, {
  PageLayout? layout,
  int? end,
}) {
  if (start < 0 || start >= book.words.length || amount < 1) {
    throw ArgumentError('Empty or invalid goal');
  }
  final stop = switch (unit) {
    GoalUnit.words => start + amount,
    GoalUnit.pages =>
      layout!
          .pages[(layout.pageFor(start) + amount - 1).clamp(
            0,
            layout.pages.length - 1,
          )]
          .end,
    GoalUnit.chapter => book.chapters[book.words[start].chapter].range.end,
    GoalUnit.range => end!,
  };
  final bounded = stop.clamp(0, book.words.length);
  if (bounded <= start) throw ArgumentError('Empty goal');
  return WordRange(start, bounded);
}

class Coverage {
  final Set<int> words, qualified, errors, pending, mismatched;
  Coverage(Iterable<WordEvidence> evidence)
    : words = {
        for (final e in evidence)
          if (e.accepted) e.word,
      },
      qualified = {
        for (final e in evidence)
          if (e.accepted && e.voice == VoiceStatus.matched) e.word,
      },
      errors = {
        for (final e in evidence)
          if (e.countedError) e.word,
      },
      pending = {
        for (final e in evidence)
          if (e.accepted && e.voice == VoiceStatus.pending) e.word,
      },
      mismatched = {
        for (final e in evidence)
          if (e.accepted && e.voice == VoiceStatus.mismatched) e.word,
      };
}

class CompletionInput {
  final BookEdition book;
  final WordRange range;
  final Coverage coverage;
  final bool voiceRequired, available;
  const CompletionInput(
    this.book,
    this.range,
    this.coverage, {
    required this.voiceRequired,
    required this.available,
  });
}

abstract interface class CompletionPolicy {
  CompletionDecision evaluate(CompletionInput input);
}

class ReferenceCompletionPolicy implements CompletionPolicy {
  final double textThreshold, voiceThreshold;
  final int textGap, voiceGap;
  const ReferenceCompletionPolicy({
    this.textThreshold = .95,
    this.voiceThreshold = .90,
    this.textGap = 5,
    this.voiceGap = 10,
  });
  static int maxGap(WordRange r, Set<int> seen) {
    var longest = 0, gap = 0;
    for (var i = r.start; i < r.end; i++) {
      if (seen.contains(i)) {
        gap = 0;
      } else {
        gap++;
        if (gap > longest) longest = gap;
      }
    }
    return longest;
  }

  @override
  CompletionDecision evaluate(CompletionInput i) {
    if (!i.available) return CompletionDecision.unavailable;
    final r = i.range, c = i.coverage;
    if (r.length == 0) return CompletionDecision.notReached;
    final count = c.words.where(r.contains).length;
    if (count <
            (r.length < 10 ? r.length : (r.length * textThreshold).ceil()) ||
        maxGap(r, c.words) > textGap ||
        !c.words.contains(r.end - 1)) {
      return CompletionDecision.notReached;
    }
    final expectedSentences = {
      for (var n = r.start; n < r.end; n++) i.book.words[n].sentence,
    };
    final readSentences = {
      for (final n in c.words.where(r.contains)) i.book.words[n].sentence,
    };
    if (!readSentences.containsAll(expectedSentences)) {
      return CompletionDecision.notReached;
    }
    if (i.voiceRequired &&
        (c.qualified.where(r.contains).length <
                (r.length * voiceThreshold).ceil() ||
            maxGap(r, c.qualified) > voiceGap ||
            c.pending.where(r.contains).any((n) => !c.qualified.contains(n)) ||
            c.mismatched
                .where(r.contains)
                .any((n) => !c.qualified.contains(n)))) {
      return CompletionDecision.needsReview;
    }
    return CompletionDecision.reached;
  }
}

int goalPercent(DailyPlan plan, Coverage c) =>
    plan.status == PlanStatus.completed
    ? 100
    : ((100 * c.words.where(plan.range.contains).length) ~/ plan.range.length)
          .clamp(0, 99);
