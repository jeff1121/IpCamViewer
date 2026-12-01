import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ip_cam_viewer/cameras.dart';

/// In-memory stand-in for the OS credential store (Keychain / DPAPI /
/// Secret Service). Never touches the real Keychain.
class FakeSecrets extends SecretStore {
  final values = <String, String>{};
  bool dropWrites = false;
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    if (!dropWrites) values[key] = value;
  }

  @override
  Future<void> delete(String key) async => values.remove(key);
}

void main() {
  late Directory dir;
  late FakeSecrets secrets;
  CameraStore store() =>
      CameraStore(directory: () async => dir, secrets: secrets);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('camera_store_test');
    secrets = FakeSecrets();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  final front = (
    id: '1',
    name: '前門',
    main: Uri.parse('rtsp://10.0.0.5:554/stream1'),
    sub: Uri.parse('rtsp://10.0.0.5:554/stream2'),
    user: 'admin@前門',
    password: 'p:/?#%@ 密碼',
  );
  final yard = (
    id: '2',
    name: 'Yard',
    main: Uri.parse('rtsp://10.0.0.6/live'),
    sub: null,
    user: '',
    password: '',
  );

  test('a saved watchlist reads back in order after reopening', () async {
    await store().save([front, yard]);
    expect(await store().load(), [front, yard]);
  });
  File db() => File('${dir.path}/cameras.db');
  bool hasBytes(List<int> haystack, String needle) {
    final n = utf8.encode(needle);
    outer:
    for (var i = 0; i + n.length <= haystack.length; i++) {
      for (var j = 0; j < n.length; j++) {
        if (haystack[i + j] != n[j]) continue outer;
      }
      return true;
    }
    return false;
  }

  // Legacy builds: one JSON value, credentials inside the URLs.
  String legacyJson(List<Camera> cameras) => jsonEncode([
    for (final c in cameras)
      {
        'id': c.id,
        'name': c.name,
        'main': withLogin(c.main, c.user, c.password).toString(),
        'sub': c.sub == null
            ? null
            : withLogin(c.sub!, c.user, c.password).toString(),
      },
  ]);

  test('the linked SQLite is SQLCipher', () {
    expect(sqlcipherVersion(), isNotNull);
  });

  test('the file on disk is encrypted and holds no readable secrets', () async {
    await store().save([front, yard]);
    final bytes = db().readAsBytesSync();
    expect(
      ascii.decode(bytes.sublist(0, 15), allowInvalid: true),
      isNot('SQLite format 3'),
    );
    for (final secret in [
      front.password,
      front.user,
      '10.0.0.5',
      'stream1',
      '前門',
      secrets.values[CameraStore.databaseKey]!,
    ]) {
      expect(hasBytes(bytes, secret), isFalse, reason: secret);
    }
    expect(secrets.values[CameraStore.databaseKey], matches(r'^[0-9a-f]{64}$'));
    expect(dir.listSync().map((e) => e.uri.pathSegments.last), ['cameras.db']);
    final cli = File('/usr/bin/sqlite3');
    if (cli.existsSync()) {
      final r = Process.runSync(cli.path, [db().path, 'SELECT * FROM cameras']);
      expect(r.exitCode, isNot(0));
      expect('${r.stdout}', isNot(contains('stream1')));
    }
  });

  test('stream URLs are stored without credentials', () async {
    await store().save([front]);
    final legacyStyle = (
      id: '3',
      name: 'x',
      main: withLogin(front.main, 'u', 'p'),
      sub: null,
      user: 'u',
      password: 'p',
    );
    await expectLater(store().save([legacyStyle]), throwsArgumentError);
    final loaded = await store().load();
    expect(loaded.single.main.userInfo, isEmpty);
    expect(loaded.single.sub!.userInfo, isEmpty);
    expect(hasBytes(db().readAsBytesSync(), '@10.0.0.5'), isFalse);
  });

  test(
    'a missing key fails without regenerating it or touching the file',
    () async {
      await store().save([front]);
      final before = db().readAsBytesSync();
      secrets.values.remove(CameraStore.databaseKey);
      await expectLater(store().load(), throwsA(isA<StoreException>()));
      await expectLater(store().save([yard]), throwsA(isA<StoreException>()));
      expect(secrets.values, isEmpty);
      expect(db().readAsBytesSync(), before);
    },
  );

  test('a wrong key fails without overwriting the database', () async {
    await store().save([front]);
    final before = db().readAsBytesSync();
    secrets.values[CameraStore.databaseKey] = 'ab' * 32;
    await expectLater(store().load(), throwsA(isA<StoreException>()));
    await expectLater(store().save([yard]), throwsA(isA<StoreException>()));
    expect(db().readAsBytesSync(), before);
  });

  test(
    'a key that cannot be stored stops before any database is created',
    () async {
      secrets.dropWrites = true;
      await expectLater(store().save([front]), throwsA(isA<StoreException>()));
      expect(db().existsSync(), isFalse);
    },
  );

  test(
    'legacy watchlist migrates, splits logins, then the old entry is gone',
    () async {
      secrets.values[CameraStore.legacyKey] = legacyJson([front, yard]);
      expect(await store().load(), [front, yard]);
      expect(secrets.values.containsKey(CameraStore.legacyKey), isFalse);
      expect(dir.listSync().map((e) => e.uri.pathSegments.last), [
        'cameras.db',
      ]);
      expect(await store().load(), [front, yard]);
    },
  );

  test(
    'a failed migration keeps the legacy entry and creates no database',
    () async {
      final legacy = legacyJson([front]);
      secrets
        ..values[CameraStore.legacyKey] = legacy
        ..dropWrites = true;
      await expectLater(store().load(), throwsA(isA<StoreException>()));
      expect(secrets.values[CameraStore.legacyKey], legacy);
      expect(dir.listSync(), isEmpty);

      secrets.dropWrites = false;
      secrets.values[CameraStore.legacyKey] = '{not json';
      await expectLater(store().load(), throwsA(isA<StoreException>()));
      expect(secrets.values[CameraStore.legacyKey], '{not json');
      expect(db().existsSync(), isFalse);
      await expectLater(store().save([yard]), throwsA(isA<StoreException>()));
      expect(db().existsSync(), isFalse);
    },
  );

  test(
    'legacy entries whose two streams use different logins are kept',
    () async {
      final mixed = jsonEncode([
        {
          'id': '1',
          'name': 'x',
          'main': 'rtsp://a:b@10.0.0.5/1',
          'sub': 'rtsp://c:d@10.0.0.5/2',
        },
      ]);
      secrets.values[CameraStore.legacyKey] = mixed;
      await expectLater(store().load(), throwsA(isA<StoreException>()));
      expect(secrets.values[CameraStore.legacyKey], mixed);
    },
  );

  test('an interrupted migration finishes only when contents match', () async {
    await store().save([front]);
    secrets.values[CameraStore.legacyKey] = legacyJson([front, yard]);
    expect(await store().load(), [front]);
    expect(secrets.values.containsKey(CameraStore.legacyKey), isTrue);
    secrets.values[CameraStore.legacyKey] = legacyJson([front]);
    expect(await store().load(), [front]);
    expect(secrets.values.containsKey(CameraStore.legacyKey), isFalse);
  });

  test('data folder is per-user on each desktop OS', () {
    expect(
      desktopDataDirectory('windows', {
        'LOCALAPPDATA': r'C:\Users\a\AppData\Local',
        'APPDATA': r'C:\Users\a\AppData\Roaming',
      }),
      r'C:\Users\a\AppData\Local\IPCamViewer',
    );
    expect(
      desktopDataDirectory('linux', {
        'XDG_DATA_HOME': '/home/a/data',
        'HOME': '/home/a',
      }),
      '/home/a/data/ipcamviewer',
    );
    expect(
      desktopDataDirectory('linux', {
        'XDG_DATA_HOME': 'rel',
        'HOME': '/home/a',
      }),
      '/home/a/.local/share/ipcamviewer',
    );
    expect(
      () => desktopDataDirectory('windows', {}),
      throwsA(isA<StoreException>()),
    );
    expect(desktopDataDirectory('macos', {'HOME': '/Users/a'}), isNull);
  });
}
