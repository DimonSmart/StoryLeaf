import '../application/reading_session.dart';
import '../domain/book.dart';
import '../domain/reading.dart';
import '../domain/speech.dart';

int _serial = 0;
Future<void> runDemo(
  ReadingSessionController c,
  String scenario,
  WordRange visible,
) async {
  final cfg = c.configuration!;
  final plan = await c.store.currentPlan(
    c.profile.id,
    LocalDay.at(c.clock.now()).date,
  );
  final previous = Coverage(
    await c.store.facts(
      c.profile.id,
      c.book.id,
      day: LocalDay.at(c.clock.now()).date,
    ),
  ).words;
  final range = plan?.edition == c.book.id ? plan!.range : visible;
  final first = range.start;
  final existing = previous.where(range.contains).length;
  final quota = switch (scenario) {
    '120' => 120,
    '100' => 100,
    '80' => 80,
    'extra' => 150,
    _ => 8,
  };
  final start = scenario == 'extra'
      ? range.end
      : (scenario == 'repeat' ? first : first + existing);
  final end = (start + quota).clamp(0, c.book.words.length);
  final words = <int>[
    for (var i = start; i < end; i++)
      if (scenario != 'skip' || i != start + 2) i,
  ];
  if (words.isEmpty) return;
  final n = ++_serial;
  final interval = SampleInterval(n * 16000, (n + 1) * 16000);
  final event = RecognitionUpdate(cfg, 'demo-$n', 0, false, interval, [
    for (final i in words.take(3)) RecognizedToken('$i'),
  ]);
  await c.acceptRecognition(event);
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final finalEvent = RecognitionUpdate(cfg, 'demo-$n', 1, true, interval, [
    for (final i in words)
      RecognizedToken(scenario == 'error' && i == start ? 'error:$i' : '$i'),
  ]);
  await c.acceptRecognition(finalEvent);
  if (scenario == 'duplicate') await c.acceptRecognition(finalEvent);
  if (c.profile.voiceRequired && scenario != 'pending') {
    await c.acceptVoice(
      SpeakerInterval(
        cfg,
        interval,
        0,
        true,
        scenario == 'mismatch' ? VoiceStatus.mismatched : VoiceStatus.matched,
      ),
    );
  }
}
