import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:storyleaf/infrastructure/bootstrap.dart';
import 'package:storyleaf/application/app_model.dart';
import 'package:storyleaf/domain/speech.dart';
import 'package:storyleaf/infrastructure/adapters.dart';
import 'package:storyleaf/infrastructure/store.dart';
import 'package:storyleaf/presentation/story_app.dart';
import 'package:storyleaf/presentation/reader.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Native SQLite reader entry with no network or engine', (
    tester,
  ) async {
    final temp = await Directory.systemTemp.createTemp('storyleaf-device-test');
    final store = await ReadingStore.open(
      platformDatabaseFactory(),
      '${temp.path}/isolated.db',
    );
    final templates = SecureVoiceTemplates(
      'storyleaf_device_test_${temp.path.hashCode.abs()}',
    );
    final m = StoryModel(
      store: store,
      templates: templates,
      recognizer: UnavailableRecognizer(),
      aligner: UnavailableAligner(),
      enrollment: UnavailableEnrollment(),
      verifier: UnavailableVerifier(),
    );
    await m.initialize();
    await m.createProfile('Test reader', '1234');
    await tester.pumpWidget(StoryApp(m));
    await tester.pumpAndSettle();
    expect(find.text('Your bookshelf'), findsOneWidget);
    await tester.tap(find.text('Филипок').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.byType(ReaderScreen)));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Recognition currently unavailable'),
      findsOneWidget,
    );
    expect(m.coverage(m.books.last).words, isEmpty);
    expect(tester.takeException(), isNull);

    // Exercise the real platform secure-storage plugin with non-user bytes.
    final profileId = m.profile!.id;
    try {
      await templates.save(
        profileId,
        VoiceTemplate(
          'test',
          'v1',
          DateTime.utc(2026),
          Uint8List.fromList([1, 2, 3]),
        ),
      );
      final loaded = await templates.load(profileId);
      expect(loaded?.bytes, orderedEquals([1, 2, 3]));
    } finally {
      await templates.delete(profileId);
    }
    expect(await templates.load(profileId), isNull);
    await m.bookmark(m.books.last, 10);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(store.close);
    final reopened = await ReadingStore.open(
      platformDatabaseFactory(),
      '${temp.path}/isolated.db',
    );
    expect((await reopened.profile())?.id, profileId);
    expect(await reopened.bookmark(profileId, m.books.last.id), 10);
    await reopened.close();
    await temp.delete(recursive: true);
  });
}
