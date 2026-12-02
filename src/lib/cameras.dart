import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

/// A watchlist entry. Stream URLs never carry credentials; [user] and
/// [password] are joined to a URL only in memory, at connect time
/// (see [withLogin]).
typedef Camera = ({
  String id,
  String name,
  Uri main,
  Uri? sub,
  String user,
  String password,
});

Uri streamAddress(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      !{'rtsp', 'rtsps'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    throw const FormatException('請輸入完整 RTSP 網址，帳密請填在獨立欄位。');
  }
  return uri;
}

Uri withoutLogin(Uri uri) => uri.replace(userInfo: '');

Uri withLogin(Uri uri, String user, String password) => user.isEmpty
    ? withoutLogin(uri)
    : uri.replace(
        userInfo:
            '${Uri.encodeComponent(user)}:${Uri.encodeComponent(password)}',
      );

class StoreException implements Exception {
  const StoreException(this.message);
  final String message;
  @override
  String toString() => 'StoreException: $message';
}

/// The per-user application data folder on Windows and Linux, or null where
/// the platform convention comes from elsewhere (macOS: the sandbox
/// container's Application Support, via path_provider). Never the install
/// directory or a folder shared between users.
String? desktopDataDirectory(String os, Map<String, String> env) {
  switch (os) {
    case 'windows':
      final base = env['LOCALAPPDATA'] ?? '';
      if (base.isEmpty) throw const StoreException('找不到 %LOCALAPPDATA%。');
      return '$base\\IPCamViewer';
    case 'linux':
      final xdg = env['XDG_DATA_HOME'] ?? '';
      final home = env['HOME'] ?? '';
      // The XDG spec says relative values must be ignored.
      if (xdg.startsWith('/')) return '$xdg/ipcamviewer';
      if (home.isEmpty) throw const StoreException('找不到使用者家目錄。');
      return '$home/.local/share/ipcamviewer';
    default:
      return null;
  }
}

Future<Directory> userDataDirectory() async {
  final path = desktopDataDirectory(
    Platform.operatingSystem,
    Platform.environment,
  );
  return path == null ? getApplicationSupportDirectory() : Directory(path);
}

/// The linked SQLCipher version, or null when the bundled library is plain
/// SQLite (where `PRAGMA key` would be silently ignored).
String? sqlcipherVersion() {
  final db = sqlite3.openInMemory();
  try {
    final rows = db.select('PRAGMA cipher_version');
    final version = rows.isEmpty ? '' : '${rows.first.values.first ?? ''}';
    return version.isEmpty ? null : version;
  } finally {
    db.close();
  }
}

/// OS credential store for the current user. macOS: the login Keychain.
/// Windows: an AES-GCM `.secure` file under
/// `%APPDATA%\<CompanyName>\<ProductName>` whose key is held in Credential
/// Manager. Linux: one
/// Secret Service item labelled with the GTK application ID.
class SecretStore {
  const SecretStore();
  static const _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
  Future<String?> read(String key) => _storage.read(key: key);
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Earlier builds kept the whole watchlist, credentials embedded in the
/// URLs, as one JSON value in the credential store.
List<Camera> parseLegacyWatchlist(String json) {
  (String, String) login(String info) {
    if (info.isEmpty) return ('', '');
    final colon = info.indexOf(':');
    return colon < 0
        ? (Uri.decodeComponent(info), '')
        : (
            Uri.decodeComponent(info.substring(0, colon)),
            Uri.decodeComponent(info.substring(colon + 1)),
          );
  }

  try {
    return [
      for (final entry in jsonDecode(json) as List)
        () {
          final main = Uri.parse(entry['main'] as String);
          final sub = entry['sub'] == null
              ? null
              : Uri.parse(entry['sub'] as String);
          if (sub != null && sub.userInfo != main.userInfo) {
            throw const FormatException('main and sub logins differ');
          }
          final (user, password) = login(main.userInfo);
          return (
            id: entry['id'] as String,
            name: entry['name'] as String,
            main: withoutLogin(main),
            sub: sub == null ? null : withoutLogin(sub),
            user: user,
            password: password,
          );
        }(),
    ];
  } catch (_) {
    throw const StoreException('無法解析舊版觀看清單，已保留原資料。');
  }
}

/// The watchlist in an SQLCipher-encrypted `cameras.db` in the user's own
/// application data folder. The random 256-bit key lives only in the OS
/// credential store. There is no plaintext fallback.
class CameraStore {
  CameraStore({
    Future<Directory> Function()? directory,
    this.secrets = const SecretStore(),
  }) : _directory = directory ?? userDataDirectory;

  static const legacyKey = 'org.localviewer.watchlist.v1';
  static const databaseKey = 'org.localviewer.cameras-db-key.v1';
  static const fileName = 'cameras.db';
  static final _hexKey = RegExp(r'^[0-9a-f]{64}$');

  final Future<Directory> Function() _directory;
  final SecretStore secrets;

  Future<File> _file() async {
    final dir = await _directory();
    await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$fileName');
  }

  Future<List<Camera>> load() async {
    final file = await _file();
    final legacy = await secrets.read(legacyKey);
    if (!file.existsSync()) {
      return legacy == null ? [] : _migrate(file, legacy);
    }
    final cameras = _read(file, await _existingKey());
    // Finish a migration that stopped after the database was in place.
    if (legacy != null) {
      try {
        if (_same(parseLegacyWatchlist(legacy), cameras)) {
          await secrets.delete(legacyKey);
        }
      } on Object catch (_) {
        // Keep the old entry; it is retried on the next load.
      }
    }
    return cameras;
  }

  Future<void> save(List<Camera> cameras) async {
    final file = await _file();
    if (!file.existsSync() && await secrets.read(legacyKey) != null) {
      throw const StoreException('請先完成舊版觀看清單的搬移。');
    }
    final key = file.existsSync() ? await _existingKey() : await _newKey();
    _write(file, key, cameras, create: !file.existsSync());
  }

  Future<List<Camera>> _migrate(File file, String legacy) async {
    final cameras = parseLegacyWatchlist(legacy);
    final key = await _newKey();
    final temp = File('${file.path}.migrating');
    _remove(temp);
    try {
      _write(temp, key, cameras, create: true);
      if (!_same(_read(temp, key), cameras)) {
        throw const StoreException('搬移後的資料與舊版不一致，已保留原資料。');
      }
      temp.renameSync(file.path);
    } catch (_) {
      _remove(temp);
      rethrow;
    }
    if (!_same(_read(file, key), cameras)) {
      throw const StoreException('搬移後的資料與舊版不一致，已保留原資料。');
    }
    try {
      await secrets.delete(legacyKey);
    } on Object catch (_) {
      // The database is complete; deletion is retried on the next load.
    }
    return cameras;
  }

  Future<String> _existingKey() async {
    final key = await secrets.read(databaseKey);
    if (key == null) {
      throw const StoreException('找不到觀看清單的加密金鑰，無法開啟（不會覆寫原檔）。');
    }
    return _checked(key);
  }

  Future<String> _newKey() async {
    final existing = await secrets.read(databaseKey);
    if (existing != null) return _checked(existing);
    final random = Random.secure();
    final key = [
      for (var i = 0; i < 32; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    await secrets.write(databaseKey, key);
    if (await secrets.read(databaseKey) != key) {
      throw const StoreException('無法把加密金鑰存入系統憑證庫。');
    }
    return key;
  }

  String _checked(String key) => _hexKey.hasMatch(key)
      ? key
      : throw const StoreException('觀看清單的加密金鑰格式不正確。');

  Database _open(File file, String key, {required bool create}) {
    if (sqlcipherVersion() == null) {
      throw const StoreException('此版本未內建 SQLCipher，拒絕以未加密方式儲存帳密。');
    }
    final db = sqlite3.open(
      file.path,
      mode: create ? OpenMode.readWriteCreate : OpenMode.readWrite,
    );
    try {
      // Raw 256-bit key: must be the first statement on the connection.
      db.execute("PRAGMA key = \"x'$key'\"");
      db.select('SELECT count(*) FROM sqlite_master');
      return db;
    } catch (_) {
      db.close();
      throw const StoreException('無法解開觀看清單：金鑰不符或檔案損毀（不會覆寫原檔）。');
    }
  }

  List<Camera> _read(File file, String key) {
    final db = _open(file, key, create: false);
    try {
      return [
        for (final row in db.select(
          'SELECT id, name, main_url, sub_url, username, password '
          'FROM cameras ORDER BY position',
        ))
          (
            id: row['id'] as String,
            name: row['name'] as String,
            main: Uri.parse(row['main_url'] as String),
            sub: row['sub_url'] == null
                ? null
                : Uri.parse(row['sub_url'] as String),
            user: row['username'] as String,
            password: row['password'] as String,
          ),
      ];
    } on SqliteException catch (_) {
      throw const StoreException('觀看清單資料庫格式不正確。');
    } finally {
      db.close();
    }
  }

  void _write(
    File file,
    String key,
    List<Camera> cameras, {
    required bool create,
  }) {
    for (final c in cameras) {
      if (c.main.userInfo.isNotEmpty || (c.sub?.userInfo ?? '').isNotEmpty) {
        throw ArgumentError('Stream URLs must not embed credentials.');
      }
    }
    final db = _open(file, key, create: create);
    try {
      db.execute('BEGIN IMMEDIATE');
      try {
        db.execute('''
          CREATE TABLE IF NOT EXISTS cameras (
            position INTEGER NOT NULL,
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            main_url TEXT NOT NULL,
            sub_url TEXT,
            username TEXT NOT NULL,
            password TEXT NOT NULL
          ) STRICT''');
        db.execute('DELETE FROM cameras');
        final insert = db.prepare(
          'INSERT INTO cameras '
          '(position, id, name, main_url, sub_url, username, password) '
          'VALUES (?, ?, ?, ?, ?, ?, ?)',
        );
        try {
          for (final (i, c) in cameras.indexed) {
            insert.execute([
              i,
              c.id,
              c.name,
              '${c.main}',
              c.sub?.toString(),
              c.user,
              c.password,
            ]);
          }
        } finally {
          insert.close();
        }
        db.execute('PRAGMA user_version = 1');
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      db.close();
    }
  }

  static void _remove(File file) {
    for (final path in [file.path, '${file.path}-journal']) {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    }
  }

  static bool _same(List<Camera> a, List<Camera> b) =>
      a.length == b.length &&
      [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);
}
