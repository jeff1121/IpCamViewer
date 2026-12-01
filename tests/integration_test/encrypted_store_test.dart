import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ip_cam_viewer/cameras.dart';

class _MemorySecrets extends SecretStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

// Runs inside the sandboxed macOS app bundle. Uses a temporary folder and an
// in-memory key store: never the personal watchlist or the real Keychain.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the app bundle ships SQLCipher and keeps data in its container',
    () async {
      expect(sqlcipherVersion(), isNotNull);
      final home = await userDataDirectory();
      expect(home.path, contains('/Library/Containers/'));
      expect(
        home.path,
        endsWith('/Library/Application Support/org.localviewer.ipCamViewer'),
      );
    },
  );

  test('an encrypted watchlist round-trips inside the sandbox', () async {
    final dir = Directory.systemTemp.createTempSync('encrypted_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final secrets = _MemorySecrets();
    final camera = (
      id: '1',
      name: 'Door',
      main: Uri.parse('rtsp://10.0.0.5/stream1'),
      sub: null,
      user: 'viewer',
      password: 'sandbox-secret',
    );
    CameraStore store() =>
        CameraStore(directory: () async => dir, secrets: secrets);
    await store().save([camera]);
    expect(await store().load(), [camera]);
    final bytes = File('${dir.path}/cameras.db').readAsBytesSync();
    expect(latin1.decode(bytes.sublist(0, 15)), isNot('SQLite format 3'));
    expect(latin1.decode(bytes).contains('sandbox-secret'), isFalse);
  });
}
