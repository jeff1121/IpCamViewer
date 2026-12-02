import 'dart:io';

/// Call before the first media_kit Player of a test run.
///
/// Debug builds of media_kit keep a native pointer for hot restart in
/// `<temp>/com.alexmercerind.media_kit.NativeReferenceHolder.<pid>`, and
/// trust that file whenever it exists. Windows reuses process IDs quickly, so
/// a test run can find the previous run's file, follow a dead pointer and
/// crash before any test starts. A fresh test process has nothing to restore.
void forgetStaleMediaKitHandles() {
  final file = File(
    '${Directory.systemTemp.path}${Platform.pathSeparator}'
    'com.alexmercerind.media_kit.NativeReferenceHolder.$pid',
  );
  if (file.existsSync()) file.deleteSync();
}
