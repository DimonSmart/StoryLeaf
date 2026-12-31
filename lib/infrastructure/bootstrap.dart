import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../domain/speech.dart';
import '../domain/reading.dart';
import '../application/app_model.dart';
import '../presentation/story_app.dart';
import 'store.dart';

Future<void> bootstrap({
  required SpeechRecognizer recognizer,
  required ReadingAligner aligner,
  required VoiceEnrollment enrollment,
  required SpeakerVerifier verifier,
  CompletionPolicy? policy,
  DemoAction? demoAction,
  bool demo = false,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Demo and regular builds cannot see the other's data; no production setting enables demo.
  final ns = demo ? 'storyleaf_demo_v1' : 'storyleaf_v1';
  final dir = Directory(
    path.join((await getApplicationSupportDirectory()).path, ns),
  );
  await dir.create(recursive: true);
  if (Platform.isIOS) {
    try {
      await const MethodChannel('storyleaf/privacy')
          .invokeMethod('excludeFromBackup', dir.path);
    } on PlatformException {
      /* documented manual check */
    }
  }
  final factory = platformDatabaseFactory();
  final store = await ReadingStore.open(
    factory,
    path.join(dir.path, 'reading.sqlite'),
  );
  final model = StoryModel(
    store: store,
    templates: SecureVoiceTemplates(ns),
    recognizer: recognizer,
    aligner: aligner,
    enrollment: enrollment,
    verifier: verifier,
    policy: policy,
    demoAction: demoAction,
    demo: demo,
  );
  await model.initialize();
  runApp(StoryApp(model));
}

DatabaseFactory platformDatabaseFactory() =>
    Platform.isLinux || Platform.isWindows
    ? sqfliteFfi()
    : sqflite.databaseFactory;

DatabaseFactory sqfliteFfi() {
  sqfliteFfiInit();
  return databaseFactoryFfi;
}
