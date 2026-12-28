import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:storyleaf/application/app_model.dart';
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
      databaseFactory,
      '${temp.path}/isolated.db',
    );
    final m = StoryModel(
      store: store,
      templates: const SecureVoiceTemplates('storyleaf_device_test'),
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
    await store.close();
    await temp.delete(recursive: true);
  });
}
