import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ip_cam_viewer/cameras.dart';

// Writes the watchlist key into the REAL OS credential store of the current
// user, so it only runs when asked to (CI VMs, or a throwaway account):
//
//   flutter test -d linux --dart-define=REAL_SECRET_STORE=true \
//     integration_test/secret_store_test.dart
//
// It refuses to run when this user already has a watchlist key, and removes
// the key it created. The database itself goes to a temporary folder.
const _enabled = bool.fromEnvironment('REAL_SECRET_STORE');

class _NoSecrets extends SecretStore {
  @override
  Future<String?> read(String key) async => null;
}

const _secrets = SecretStore();

/// Linux: the item flutter_secure_storage keeps for this GTK application ID
/// (APPLICATION_ID in linux/CMakeLists.txt), read with libsecret's own CLI.
Future<String> _linuxItem() async {
  final r = await Process.run('secret-tool', [
    'lookup',
    'account',
    'org.localviewer.ipCamViewer.secureStorage',
  ]);
  return r.exitCode == 0 ? '${r.stdout}' : '';
}

/// Windows: the encrypted value file. Its folder comes from CompanyName and
/// ProductName in windows/runner/Runner.rc.
File _windowsFile() => File(
  '${Platform.environment['APPDATA']}\\org.localviewer\\IPCam Viewer\\'
  '${CameraStore.databaseKey}.secure',
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the database key lives in the OS credential store, not in the files',
    () async {
      if (await _secrets.read(CameraStore.databaseKey) != null) {
        fail(
          'This user already has an IPCam Viewer key; refusing to touch it. '
          'Run on a CI VM or a throwaway account.',
        );
      }
      final dir = Directory.systemTemp.createTempSync('secret_store');
      addTearDown(() async {
        await _secrets.delete(CameraStore.databaseKey);
        dir.deleteSync(recursive: true);
      });
      final camera = (
        id: '1',
        name: 'Door',
        main: Uri.parse('rtsp://10.0.0.5/stream1'),
        sub: null,
        user: 'viewer',
        password: 'os-store-secret',
      );

      await CameraStore(directory: () async => dir).save([camera]);
      final key = await _secrets.read(CameraStore.databaseKey);
      expect(key, matches(RegExp(r'^[0-9a-f]{64}$')));

      // A new store, as after restarting the app, opens it with the OS key...
      expect(await CameraStore(directory: () async => dir).load(), [camera]);
      // ...and without that key the file cannot be opened.
      await expectLater(
        CameraStore(directory: () async => dir, secrets: _NoSecrets()).load(),
        throwsA(isA<StoreException>()),
      );
      for (final f in dir.listSync().whereType<File>()) {
        final text = latin1.decode(f.readAsBytesSync());
        expect(text.contains(key!), isFalse, reason: f.path);
        expect(text.contains('os-store-secret'), isFalse, reason: f.path);
      }

      // Check where the key really is, outside flutter_secure_storage.
      if (Platform.isLinux) {
        expect(await _linuxItem(), contains(key));
      } else if (Platform.isWindows) {
        final file = _windowsFile();
        expect(file.existsSync(), isTrue, reason: file.path);
        // AES-GCM ciphertext: the key is not in the file in clear.
        expect(latin1.decode(file.readAsBytesSync()).contains(key!), isFalse);
        final creds = await Process.run('cmdkey', ['/list']);
        expect('${creds.stdout}', contains('key_ip_cam_viewer_'));
      }

      await _secrets.delete(CameraStore.databaseKey);
      expect(await _secrets.read(CameraStore.databaseKey), isNull);
      if (Platform.isLinux) {
        expect(await _linuxItem(), isNot(contains(key)));
      } else if (Platform.isWindows) {
        expect(_windowsFile().existsSync(), isFalse);
      }
    },
    skip: _enabled
        ? false
        : 'uses the real OS credential store; pass '
              '--dart-define=REAL_SECRET_STORE=true',
  );
}
