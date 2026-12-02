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

// Runs inside the built app (the sandboxed bundle on macOS). Uses a temporary
// folder and an in-memory key store: never the personal watchlist or the real
// OS credential store (see secret_store_test.dart for that).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the app ships SQLCipher and keeps data in the per-user data folder',
    () async {
      expect(sqlcipherVersion(), isNotNull);
      final home = (await userDataDirectory()).path;
      final env = Platform.environment;
      if (Platform.isMacOS) {
        expect(home, contains('/Library/Containers/'));
        expect(
          home,
          endsWith('/Library/Application Support/org.localviewer.ipCamViewer'),
        );
      } else if (Platform.isWindows) {
        expect(home, '${env['LOCALAPPDATA']}\\IPCamViewer');
      } else if (Platform.isLinux) {
        final xdg = env['XDG_DATA_HOME'] ?? '';
        expect(
          home,
          xdg.startsWith('/')
              ? '$xdg/ipcamviewer'
              : '${env['HOME']}/.local/share/ipcamviewer',
        );
      } else {
        fail('unsupported platform ${Platform.operatingSystem}');
      }
      // Never next to the executable, where every user would share it.
      final install = File(Platform.resolvedExecutable).parent.path;
      expect(home, isNot(startsWith(install)));
    },
  );

  test('an encrypted watchlist round-trips inside the app', () async {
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
