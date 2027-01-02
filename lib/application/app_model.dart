import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/book.dart';
import '../domain/reading.dart';
import '../domain/speech.dart';
import '../infrastructure/store.dart';
import '../infrastructure/adapters.dart';
import 'reading_session.dart';

typedef DemoAction = Future<void> Function(
  ReadingSessionController controller,
  String scenario,
  WordRange visible,
);

class StoryModel extends ChangeNotifier {
  final ReadingStore store;
  final VoiceTemplateStore templates;
  final SpeechRecognizer recognizer;
  final ReadingAligner aligner;
  final VoiceEnrollment enrollment;
  final SpeakerVerifier verifier;
  final CompletionPolicy? policy;
  final DemoAction? demoAction;
  final Clock clock;
  final bool demo;
  late final ParentPin pin = ParentPin(store, clock);
  List<BookEdition> books = [];
  Profile? profile;
  String language = 'en', palette = 'paper';
  double fontSize = 22;
  bool reduceMotion = false;
  bool parent = false;
  String? latestBook;
  final Map<String, int> bookmarks = {};
  final Map<String, PageLayout> readerLayouts = {};
  AudioSource? _microphone;
  final AudioSource Function()? audioSourceFactory;
  bool readingBusy = false;
  String? readingError;
  int _readingRequest = 0;
  Future<void>? _readingOperation;
  final Map<String, List<WordEvidence>> evidence = {};
  final Map<String, Set<String>> measured = {}, measuredErrors = {};
  final Map<String, Map<String, Measurement>> measurementStates = {},
      errorStates = {};
  DailyPlan? current;
  List<DailyPlan> history = [];
  List<Map<String, Object?>> sessionHistory = [];
  ReadingSessionController? session;
  bool demoPlaying = false;
  StoryModel({
    required this.store,
    required this.templates,
    required this.recognizer,
    required this.aligner,
    required this.enrollment,
    required this.verifier,
    this.policy,
    this.demoAction,
    this.clock = const _DefaultClock(),
    this.audioSourceFactory,
    this.demo = false,
  });
  String t(String en, String ru) => language == 'ru' ? ru : en;
  String get today => LocalDay.at(clock.now()).date;
  BookEdition? get lastBook =>
      books.where((b) => b.id == latestBook).firstOrNull;
  Future<void> initialize() async {
    books = await Future.wait(
      ['tom-sawyer-1876-v1', 'filipok-1875-v1'].map(
        (id) async => BookEdition.fromJson(
          jsonDecode(await rootBundle.loadString('assets/books/$id.json')),
        ),
      ),
    );
    language = await store.setting('language') ?? 'en';
    palette = await store.setting('palette') ?? 'paper';
    fontSize = double.tryParse(await store.setting('fontSize') ?? '22') ?? 22;
    reduceMotion = await store.setting('reduceMotion') == 'true';
    profile = await store.profile();
    latestBook = await store.setting('lastBook');
    await refresh();
  }

  Future<void>? _refreshInProgress;
  bool _refreshAgain = false;

  /// Partial and final speech arrive asynchronously. Coalesce refresh requests
  /// instead of launching overlapping SQLite queries or letting a stale result
  /// race the next revision.
  Future<void> refresh() {
    _refreshAgain = true;
    return _refreshInProgress ??= _drainRefresh();
  }

  Future<void> _drainRefresh() async {
    try {
      do {
        _refreshAgain = false;
        await _refreshNow();
      } while (_refreshAgain);
    } finally {
      _refreshInProgress = null;
    }
  }

  Future<void> _refreshNow() async {
    final p = profile;
    if (p != null) {
      for (final b in books) {
        bookmarks[b.id] = await store.bookmark(p.id, b.id);
        evidence[b.id] = await store.facts(p.id, b.id);
        measured[b.id] = await store.measuredDays(p.id, b.id);
        measurementStates[b.id] = await store.measurements(p.id, b.id);
        errorStates[b.id] = await store.measurements(p.id, b.id, errors: true);
        measuredErrors[b.id] = await store.measuredDays(
          p.id,
          b.id,
          errors: true,
        );
      }
      history = await store.plans(p.id);
      if (policy != null) {
        for (final goal in history.where(
          (plan) => plan.status == PlanStatus.active,
        )) {
          final selected = books
              .where((book) => book.id == goal.edition)
              .firstOrNull;
          if (selected != null &&
              planDecision(selected, goal) == CompletionDecision.reached) {
            await store.updatePlan(
              goal.change(
                status: PlanStatus.completed,
                kind: goal.voiceRequired
                    ? CompletionKind.automatic
                    : CompletionKind.textOnly,
                completed: clock.now().toUtc(),
              ),
            );
          }
        }
        history = await store.plans(p.id);
      }
      current = await store.currentPlan(p.id, today);
      sessionHistory = await store.sessions(p.id);
    }
    notifyListeners();
  }

  Coverage coverage(BookEdition b, {String? day}) => Coverage(
    (evidence[b.id] ?? []).where((e) => day == null || e.day.date == day),
  );
  bool hasData(BookEdition b, {String? day, bool errors = false}) {
    final dates = (errors ? measuredErrors : measured)[b.id] ?? {};
    return day == null ? dates.isNotEmpty : dates.contains(day);
  }

  int lifetimeErrors(BookEdition b) => (evidence[b.id] ?? [])
      .where((e) => e.countedError)
      .map((e) => '${e.day.date}:${e.word}')
      .toSet()
      .length;
  CompletionDecision planDecision(BookEdition book, DailyPlan plan) {
    if (plan.status == PlanStatus.completed) return CompletionDecision.reached;
    return policy?.evaluate(
          CompletionInput(
            book,
            plan.range,
            coverage(book, day: plan.date),
            voiceRequired: plan.voiceRequired,
            available: true,
          ),
        ) ??
        CompletionDecision.unavailable;
  }

  DailyPlan? planFor(BookEdition b) =>
      current?.edition == b.id && current?.date == today ? current : null;
  Future<void> createProfile(String name, String code) async {
    await pin.create(code);
    profile = Profile('local-child', name.trim());
    await store.saveProfile(profile!);
    await refresh();
  }

  Future<bool> unlock(String code) async {
    parent = await pin.verify(code);
    notifyListeners();
    return parent;
  }

  void lock() {
    parent = false;
    notifyListeners();
  }

  Future<void> settings({
    String? language,
    String? palette,
    double? font,
    bool? reduced,
  }) async {
    if (language != null) {
      this.language = language;
      await store.set('language', language);
    }
    if (palette != null) {
      this.palette = palette;
      await store.set('palette', palette);
    }
    if (font != null) {
      readerLayouts.clear();
      fontSize = font;
      await store.set('fontSize', font.toString());
    }
    if (reduced != null) {
      reduceMotion = reduced;
      await store.set('reduceMotion', reduced.toString());
    }
    notifyListeners();
  }

  Future<void> bookmark(BookEdition b, int word) async {
    bookmarks[b.id] = word;
    latestBook = b.id;
    if (profile != null) await store.saveBookmark(profile!.id, b.id, word);
    notifyListeners();
  }

  Future<void> assign(
    BookEdition b,
    WordRange range,
    GoalUnit unit,
    int amount,
  ) async {
    if (!parent || profile == null || range.length == 0) return;
    final old = current;
    final now = clock.now();
    final same = old?.date == today && old?.edition == b.id;
    await store.assign(
      DailyPlan(
        id: same ? old!.id : 'p:${now.microsecondsSinceEpoch}',
        profile: profile!.id,
        edition: b.id,
        date: today,
        revision: same ? old!.revision + 1 : 1,
        amount: amount,
        range: range,
        unit: unit,
        created: now.toUtc(),
        voiceRequired: profile!.voiceRequired,
      ),
    );
    await refresh();
  }

  Future<void> confirm(DailyPlan p) async {
    if (!parent) return;
    await store.updatePlan(
      p.change(
        status: PlanStatus.completed,
        kind: CompletionKind.parent,
        completed: clock.now().toUtc(),
      ),
    );
    await refresh();
  }

  Future<void> cancelPlan(DailyPlan p) async {
    if (!parent) return;
    await store.updatePlan(p.change(status: PlanStatus.cancelled));
    await refresh();
  }

  Future<void> acknowledge(DailyPlan p) async {
    await store.updatePlan(p.change(acknowledged: true));
    await refresh();
  }

  Future<void> setVoice(bool enabled) async {
    if (!parent || profile == null) return;
    if (!enabled) await templates.delete(profile!.id);
    profile = Profile(profile!.id, profile!.name, voiceRequired: enabled);
    await store.saveProfile(profile!);
    notifyListeners();
  }

  EnrollmentProgress? enrollmentProgress;
  String? enrollmentError;
  bool enrolling = false;
  Future<void> enrollDemo() async {
    if (!parent || !demo || profile == null || !profile!.voiceRequired) return;
    if (enrolling) return;
    enrolling = true;
    enrollmentError = null;
    notifyListeners();
    try {
      final e = await enrollment.open(AudioConfig('demo-enrollment', 1));
      await for (final progress in e.updates) {
        enrollmentProgress = progress;
        notifyListeners();
      }
      await templates.save(profile!.id, await e.finish());
    } catch (_) {
      enrollmentError = t(
        'Enrollment was not saved',
        'Регистрация не сохранена',
      );
    } finally {
      enrolling = false;
      notifyListeners();
    }
  }

  Future<void> reset({bool confirmedLostPin = false}) async {
    if (!parent && !confirmedLostPin) return;
    ++_readingRequest;
    await _readingOperation;
    await session?.cancel();
    await _disposeAudio();
    session = null;
    _microphone = null;
    await refresh();
    if (profile != null) await templates.delete(profile!.id);
    await store.erase();
    profile = null;
    parent = false;
    latestBook = null;
    current = null;
    history = [];
    sessionHistory = [];
    bookmarks.clear();
    evidence.clear();
    measured.clear();
    measuredErrors.clear();
    measurementStates.clear();
    errorStates.clear();
    notifyListeners();
  }

  Future<void> _disposeAudio() async {
    final source = _microphone;
    try {
      if (source is MicrophoneSource) {
        await source.dispose();
      } else {
        await source?.stop();
      }
    } catch (_) {
      readingError ??= 'Microphone interrupted';
    }
  }

  Future<EngineAvailability> readingAvailability(BookEdition b) async {
    final speech = await recognizer.checkAvailability(b.language);
    return speech.ready ? aligner.checkAvailability(b.language) : speech;
  }

  Future<void> startReading(BookEdition b, WordRange visible) {
    if (profile == null || readingBusy || session?.active == true)
      return Future.value();
    final request = ++_readingRequest;
    readingBusy = true;
    readingError = null;
    notifyListeners();
    return _readingOperation = _startReading(b, visible, request);
  }

  Future<void> _startReading(
    BookEdition b,
    WordRange visible,
    int request,
  ) async {
    try {
      if (!(await readingAvailability(b)).ready || request != _readingRequest)
        return;
      await session?.cancel();
      await _disposeAudio();
      _microphone = null;
      if (request != _readingRequest || profile == null) return;
      final controller = ReadingSessionController(
        store: store,
        recognizer: recognizer,
        aligner: aligner,
        book: b,
        profile: profile!,
        clock: clock,
        policy: policy,
        verifier: demo ? null : verifier,
        voiceTemplate: demo || !profile!.voiceRequired
            ? null
            : await templates.load(profile!.id),
        onChanged: unawaitedRefresh,
        onReadingPositionChanged: demo ? null : (word) => bookmark(b, word),
      );
      if (request != _readingRequest) return;
      session = controller;
      if (!demo) _microphone = audioSourceFactory?.call() ?? MicrophoneSource();
      await controller.start(
        visible,
        audio: _microphone,
        stillWanted: () => request == _readingRequest,
      );
      if (request != _readingRequest) {
        await controller.cancel();
        await _disposeAudio();
        _microphone = null;
        session = null;
      }
    } catch (_) {
      readingError = 'Local recognition unavailable or interrupted';
      await session?.cancel();
      await _disposeAudio();
      _microphone = null;
      session = null;
    } finally {
      readingBusy = false;
      notifyListeners();
    }
  }

  void unawaitedRefresh() {
    // Provisional words and input level need no SQLite round trip.
    notifyListeners();
    refresh().catchError((Object error) {
      readingError = 'Could not refresh reading progress';
      notifyListeners();
    });
  }

  Future<void> stopReading() async {
    ++_readingRequest;
    await _readingOperation;
    if (readingBusy) return;
    readingBusy = true;
    notifyListeners();
    try {
      await session?.finish();
      readingError = session?.error ?? readingError;
    } catch (_) {
      readingError = 'Local recognition interrupted';
      await session?.cancel();
    } finally {
      await _disposeAudio();
      _microphone = null;
      session = null;
      try {
        await refresh();
      } finally {
        readingBusy = false;
        notifyListeners();
      }
    }
  }

  Future<void> playDemo(
    BookEdition b,
    String scenario,
    WordRange visible,
  ) async {
    if (demoAction == null) return;
    if (session == null || session!.book.id != b.id || !session!.active) {
      await startReading(b, visible);
    }
    if (session != null) {
      demoPlaying = true;
      try {
        await demoAction!(session!, scenario, visible);
        await refresh();
      } finally {
        demoPlaying = false;
        notifyListeners();
      }
    }
  }
}

class _DefaultClock implements Clock {
  const _DefaultClock();
  @override
  DateTime now() => DateTime.now();
}
