import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../domain/book.dart';
import '../domain/reading.dart';
import '../domain/speech.dart';

/// One local profile for the MVP; all durable facts still carry profile identity.
class Profile {
  final String id, name;
  final bool voiceRequired;
  const Profile(this.id, this.name, {this.voiceRequired = false});
}

class ReadingStore {
  final Database db;
  ReadingStore(this.db);
  static Future<ReadingStore> open(DatabaseFactory factory, String path) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) await _createSessions(db);
          if (oldVersion < 3)
            await db.execute(
              "ALTER TABLE plans ADD COLUMN voice_required INTEGER NOT NULL DEFAULT 0",
            );
        },
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE settings (key TEXT PRIMARY KEY,value TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE bookmark (profile TEXT,edition TEXT,word INTEGER, PRIMARY KEY(profile,edition))',
          );
          await db.execute(
            'CREATE TABLE evidence (id TEXT PRIMARY KEY,profile TEXT,edition TEXT,session TEXT,word INTEGER,start_sample INTEGER,end_sample INTEGER,day TEXT,utc TEXT,offset INTEGER,match TEXT,voice TEXT,error INTEGER)',
          );
          await db.execute(
            'CREATE INDEX evidence_lookup ON evidence(profile,edition,day)',
          );
          await db.execute(
            'CREATE TABLE plans (id TEXT,revision INTEGER,profile TEXT,edition TEXT,day TEXT,start INTEGER,end INTEGER,unit TEXT,amount INTEGER,status TEXT,kind TEXT,created TEXT,completed TEXT,acknowledged INTEGER,voice_required INTEGER NOT NULL DEFAULT 0,PRIMARY KEY(id,revision))',
          );
          await db.execute('CREATE INDEX plan_lookup ON plans(profile,day)');
          await db.execute(
            'CREATE TABLE measurements (profile TEXT,edition TEXT,day TEXT,text INTEGER,errors INTEGER,PRIMARY KEY(profile,edition,day))',
          );
          await _createSessions(db);
        },
      ),
    );
    await db.update(
      "sessions",
      {"status": "interrupted"},
      where: "status=?",
      whereArgs: ["active"],
    );
    return ReadingStore(db);
  }

  static Future<void> _createSessions(Database db) => db.execute(
    'CREATE TABLE sessions (id TEXT PRIMARY KEY,profile TEXT,edition TEXT,started TEXT,ended TEXT,status TEXT,text_measurement INTEGER,error_measurement INTEGER)',
  );
  Future<void> startSession(
    String id,
    String profile,
    String edition,
    DateTime time,
  ) async {
    await db.insert('sessions', {
      'id': id,
      'profile': profile,
      'edition': edition,
      'started': time.toUtc().toIso8601String(),
      'status': 'active',
      'text_measurement': Measurement.measured.index,
      'error_measurement': Measurement.measured.index,
    });
  }

  Future<void> endSession(
    String id,
    DateTime time, {
    required bool cancelled,
  }) async {
    await db.update(
      'sessions',
      {
        'ended': time.toUtc().toIso8601String(),
        'status': cancelled ? 'interrupted' : 'finished',
      },
      where: 'id=?',
      whereArgs: [id],
    );
  }

  Future<List<Map<String, Object?>>> sessions(String profile) => db.query(
    'sessions',
    where: 'profile=?',
    whereArgs: [profile],
    orderBy: 'started DESC',
  );

  Future<String?> setting(String key) async {
    final rows = await db.query('settings', where: 'key=?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> set(String key, String value) async {
    await db.insert('settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Profile?> profile() async {
    final raw = await setting('profile');
    if (raw == null) return null;
    final v = jsonDecode(raw) as Map<String, dynamic>;
    return Profile(v['id'], v['name'], voiceRequired: v['voice'] == true);
  }

  Future<void> saveProfile(Profile p) => set(
    'profile',
    jsonEncode({'id': p.id, 'name': p.name, 'voice': p.voiceRequired}),
  );
  Future<int> bookmark(String profile, String edition) async {
    final rows = await db.query(
      'bookmark',
      where: 'profile=? AND edition=?',
      whereArgs: [profile, edition],
    );
    return rows.isEmpty ? 0 : rows.first['word'] as int;
  }

  Future<void> saveBookmark(String profile, String edition, int word) async {
    await db.insert('bookmark', {
      'profile': profile,
      'edition': edition,
      'word': word,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await set('lastBook', edition);
  }

  Map<String, Object?> _fact(WordEvidence e) => {
    'id': e.id,
    'profile': e.profile,
    'edition': e.edition,
    'session': e.session,
    'word': e.word,
    'start_sample': e.startSample,
    'end_sample': e.endSample,
    'day': e.day.date,
    'utc': e.day.utc.toIso8601String(),
    'offset': e.day.offsetMinutes,
    'match': e.match.name,
    'voice': e.voice.name,
    'error': e.error ? 1 : 0,
  };
  WordEvidence _readFact(Map<String, Object?> r) => WordEvidence(
    id: r['id'] as String,
    profile: r['profile'] as String,
    edition: r['edition'] as String,
    session: r['session'] as String,
    word: r['word'] as int,
    startSample: r['start_sample'] as int,
    endSample: r['end_sample'] as int,
    day: LocalDay(
      r['day'] as String,
      DateTime.parse(r['utc'] as String),
      r['offset'] as int,
    ),
    match: WordMatch.values.byName(r['match'] as String),
    voice: VoiceStatus.values.byName(r['voice'] as String),
    error: r['error'] == 1,
  );
  Future<void> addFacts(Iterable<WordEvidence> facts) async {
    await db.transaction((tx) async {
      for (final e in facts) {
        await tx.insert(
          'evidence',
          _fact(e),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        // Same immutable final identity may receive a later voice verdict only.
        if (e.voice != VoiceStatus.pending) {
          await tx.update(
            'evidence',
            {'voice': e.voice.name},
            where: 'id=? AND session=? AND word=? AND profile=? AND edition=?',
            whereArgs: [e.id, e.session, e.word, e.profile, e.edition],
          );
        }
        await _mergeMeasurement(
          tx,
          e.profile,
          e.edition,
          e.day.date,
          Measurement.measured,
          Measurement.measured,
        );
      }
    });
  }

  Future<List<WordEvidence>> facts(
    String profile,
    String edition, {
    String? day,
  }) async {
    final rows = await db.query(
      'evidence',
      where: 'profile=? AND edition=?${day == null ? '' : ' AND day=?'}',
      whereArgs: [profile, edition, ?day],
    );
    return rows.map(_readFact).toList();
  }

  static Future<void> _mergeMeasurement(
    DatabaseExecutor tx,
    String profile,
    String edition,
    String day,
    Measurement text,
    Measurement errors,
  ) => tx.rawInsert(
    'INSERT INTO measurements(profile,edition,day,text,errors) VALUES(?,?,?,?,?) ON CONFLICT(profile,edition,day) DO UPDATE SET text=MAX(text,excluded.text),errors=MAX(errors,excluded.errors)',
    [profile, edition, day, text.index, errors.index],
  );
  Future<void> markMeasured(
    String profile,
    String edition,
    String day, {
    bool errors = true,
  }) => _mergeMeasurement(
    db,
    profile,
    edition,
    day,
    Measurement.measured,
    errors ? Measurement.measured : Measurement.notMeasured,
  );
  Future<void> markPartial(String profile, String edition, String day) =>
      _mergeMeasurement(
        db,
        profile,
        edition,
        day,
        Measurement.partial,
        Measurement.partial,
      );
  Future<Map<String, Measurement>> measurements(
    String profile,
    String edition, {
    bool errors = false,
  }) async {
    final field = errors ? 'errors' : 'text';
    final rows = await db.query(
      'measurements',
      where: 'profile=? AND edition=?',
      whereArgs: [profile, edition],
    );
    return {
      for (final row in rows)
        row['day'] as String: Measurement.values[row[field] as int],
    };
  }

  Future<Set<String>> measuredDays(
    String profile,
    String edition, {
    bool errors = false,
  }) async {
    final rows = await db.query(
      'measurements',
      where: 'profile=? AND edition=? AND ${errors ? 'errors' : 'text'}>0',
      whereArgs: [profile, edition],
    );
    return rows.map((r) => r['day'] as String).toSet();
  }

  Map<String, Object?> _plan(DailyPlan p) => {
    'id': p.id,
    'revision': p.revision,
    'profile': p.profile,
    'edition': p.edition,
    'day': p.date,
    'start': p.range.start,
    'end': p.range.end,
    'unit': p.unit.name,
    'amount': p.amount,
    'status': p.status.name,
    'kind': p.kind?.name,
    'created': p.created.toIso8601String(),
    'completed': p.completed?.toIso8601String(),
    'acknowledged': p.acknowledged ? 1 : 0,
    'voice_required': p.voiceRequired ? 1 : 0,
  };
  DailyPlan _readPlan(Map<String, Object?> r) => DailyPlan(
    id: r['id'] as String,
    revision: r['revision'] as int,
    profile: r['profile'] as String,
    edition: r['edition'] as String,
    date: r['day'] as String,
    range: WordRange(r['start'] as int, r['end'] as int),
    unit: GoalUnit.values.byName(r['unit'] as String),
    amount: r['amount'] as int,
    status: PlanStatus.values.byName(r['status'] as String),
    kind: r['kind'] == null
        ? null
        : CompletionKind.values.byName(r['kind'] as String),
    created: DateTime.parse(r['created'] as String),
    completed: r['completed'] == null
        ? null
        : DateTime.parse(r['completed'] as String),
    acknowledged: r['acknowledged'] == 1,
    voiceRequired: r['voice_required'] == 1,
  );
  Future<List<DailyPlan>> plans(String profile) async => (await db.query(
    'plans',
    where: 'profile=?',
    whereArgs: [profile],
    orderBy: 'created DESC,revision DESC',
  )).map(_readPlan).toList();
  Future<DailyPlan?> currentPlan(String profile, String day) async {
    final rows = await db.query(
      'plans',
      where: "profile=? AND day=? AND status IN ('active','completed')",
      whereArgs: [profile, day],
      orderBy: 'created DESC,revision DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : _readPlan(rows.first);
  }

  Future<void> assign(DailyPlan p) async {
    await db.transaction((tx) async {
      await tx.update(
        'plans',
        {'status': PlanStatus.replaced.name},
        where: "profile=? AND day=? AND status IN ('active','completed')",
        whereArgs: [p.profile, p.date],
      );
      await tx.insert('plans', _plan(p));
    });
  }

  Future<void> updatePlan(DailyPlan p) async {
    await db.update(
      'plans',
      _plan(p),
      where: 'id=? AND revision=?',
      whereArgs: [p.id, p.revision],
    );
  }

  Future<void> erase() async {
    await db.transaction((tx) async {
      for (final table in [
        'evidence',
        'sessions',
        'plans',
        'measurements',
        'bookmark',
        'settings',
      ]) {
        await tx.delete(table);
      }
    });
  }

  Future<void> close() => db.close();
}

class ParentPin {
  final ReadingStore store;
  final Clock clock;
  ParentPin(this.store, this.clock);
  Future<Uint8List> _derive(String pin, List<int> salt) async {
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 120000,
      bits: 256,
    ).deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);
    return Uint8List.fromList(await key.extractBytes());
  }

  Future<void> create(String pin) async {
    if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) {
      throw ArgumentError('PIN must be 4–8 digits');
    }
    final rng = Random.secure(),
        salt = List<int>.generate(16, (_) => rng.nextInt(256));
    await store.set(
      'pin',
      jsonEncode({
        'salt': base64Encode(salt),
        'hash': base64Encode(await _derive(pin, salt)),
      }),
    );
    await store.set('pinAttempts', '0');
    await store.set('pinUntil', '0');
  }

  Future<bool> verify(String value) async {
    final until = int.parse(await store.setting('pinUntil') ?? '0');
    if (clock.now().millisecondsSinceEpoch < until) return false;
    final raw = await store.setting('pin');
    if (raw == null) return false;
    final v = jsonDecode(raw) as Map<String, dynamic>;
    final actual = await _derive(value, base64Decode(v['salt'])),
        expected = base64Decode(v['hash']);
    var mismatch = actual.length ^ expected.length;
    for (var i = 0; i < actual.length && i < expected.length; i++) {
      mismatch |= actual[i] ^ expected[i];
    }
    if (mismatch == 0) {
      await store.set('pinAttempts', '0');
      return true;
    }
    final n = int.parse(await store.setting('pinAttempts') ?? '0') + 1;
    await store.set('pinAttempts', n.toString());
    if (n >= 5) {
      await store.set(
        'pinUntil',
        clock
            .now()
            .add(const Duration(seconds: 30))
            .millisecondsSinceEpoch
            .toString(),
      );
      await store.set('pinAttempts', '0');
    }
    return false;
  }
}

class SecureVoiceTemplates implements VoiceTemplateStore {
  final String namespace;
  final FlutterSecureStorage storage;
  const SecureVoiceTemplates(
    this.namespace, {
    this.storage = const FlutterSecureStorage(
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.unlocked_this_device,
      ),
    ),
  });
  String _key(String profile) => '${namespace}_voice_$profile';
  @override
  Future<VoiceTemplate?> load(String profile) async {
    final raw = await storage.read(key: _key(profile));
    if (raw == null) return null;
    final v = jsonDecode(raw) as Map<String, dynamic>;
    return VoiceTemplate(
      v['model'],
      v['format'],
      DateTime.parse(v['date']),
      base64Decode(v['bytes']),
    );
  }

  @override
  Future<void> save(String profile, VoiceTemplate t) => storage.write(
    key: _key(profile),
    value: jsonEncode({
      'model': t.modelId,
      'format': t.formatVersion,
      'date': t.registered.toIso8601String(),
      'bytes': base64Encode(t.bytes),
    }),
  );
  @override
  Future<void> delete(String profile) => storage.delete(key: _key(profile));
}
