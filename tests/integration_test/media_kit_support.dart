import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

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

/// Prints what mpv reports for [player] (error-level log lines and errors),
/// so a failed CI run shows why a feed did not play.
void traceMpv(Player player, String name) {
  final subs = <StreamSubscription<Object>>[
    player.stream.log.listen(
      (l) => debugPrint('[mpv $name] ${l.level} ${l.prefix}: ${l.text}'),
    ),
    player.stream.error.listen((e) => debugPrint('[mpv $name] error: $e')),
  ];
  addTearDown(() async {
    for (final s in subs) {
      await s.cancel();
    }
  });
}

/// The player state a playback assertion depends on, for failure messages.
String describePlayer(Player player) {
  final s = player.state;
  return 'width=${s.width} height=${s.height} playing=${s.playing} '
      'buffering=${s.buffering} completed=${s.completed} volume=${s.volume} '
      'audio tracks=${s.tracks.audio.map((t) => t.id).toList()}';
}

/// Pumps until [player] reports its video size. The first rendered frame and
/// mpv's `width` property arrive through separate callbacks, in either order.
Future<void> untilVideoSize(WidgetTester tester, Player player) async {
  final clock = Stopwatch()..start();
  while ((player.state.width ?? 0) <= 0 &&
      clock.elapsed < const Duration(seconds: 8)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(player.state.width, greaterThan(0), reason: describePlayer(player));
}
