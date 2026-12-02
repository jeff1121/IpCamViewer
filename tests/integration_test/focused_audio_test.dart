import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ip_cam_viewer/cameras.dart';
import 'package:ip_cam_viewer/monitor_wall.dart';
import 'package:ip_cam_viewer/theme.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'media_kit_support.dart';

// Local synthetic H.264 fixtures: audio.mp4 has a silent AAC track;
// video.mp4 has no audio track. Setup: docs/verification.md.
final audio = Uri.parse('http://127.0.0.1:18555/audio.mp4');
final video = Uri.parse('http://127.0.0.1:18555/video.mp4');

Future<void> until(
  WidgetTester tester,
  bool Function() done,
  String reason, {
  Player? player,
}) async {
  final clock = Stopwatch()..start();
  while (!done() && clock.elapsed < const Duration(seconds: 8)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(
    done(),
    isTrue,
    reason: player == null ? reason : '$reason (${describePlayer(player)})',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  forgetStaleMediaKitHandles();
  testWidgets('explicit focus enables just that feed; returning silences it', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final cameras = <Camera>[
      (
        id: 'a',
        name: 'A',
        main: audio,
        sub: null,
        user: 'viewer',
        password: 'p@ss w',
      ),
      (id: 'b', name: 'B', main: audio, sub: video, user: '', password: ''),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: MonitorWall(cameras: cameras)),
      ),
    );
    Player firstPlayer() =>
        tester.widget<Video>(find.byType(Video).first).controller.player;
    final p = firstPlayer();
    traceMpv(p, 'A');
    // Stored URLs carry no login; the wall joins it only for the player.
    expect(cameras.first.main.userInfo, isEmpty);
    await until(
      tester,
      () => p.state.playlist.medias.isNotEmpty,
      'The feed opens its media',
    );
    expect(
      p.state.playlist.medias.first.uri,
      'http://viewer:p%40ss%20w@127.0.0.1:18555/audio.mp4',
    );
    await until(
      tester,
      () => p.state.width != null && p.state.volume == 0,
      'The default one-tile wall starts silent',
      player: p,
    );
    await tester.tap(find.text('9 格'));
    await tester.pump();
    expect(find.byType(Video), findsNWidgets(2));
    await tester.tap(find.bySemanticsLabel('放大攝影機畫面：A'));
    await tester.pump();
    expect(
      firstPlayer(),
      same(p),
      reason: 'Focusing the same URI must not reopen the stream',
    );
    await until(
      tester,
      () => p.state.volume > 0,
      'Focused A should become audible',
    );
    await tester.tap(find.byTooltip('靜音'));
    await until(
      tester,
      () => p.state.volume == 0,
      'Mute silences the focused camera',
    );
    await tester.tap(find.byTooltip('開啟聲音'));
    await until(
      tester,
      () => p.state.volume > 0,
      'Unmute restores sound without reopening',
    );
    await tester.tap(find.byTooltip('返回監看牆'));
    await tester.pump();
    await until(
      tester,
      () => p.state.volume == 0,
      'Back must mute even when the URI stays the same',
    );
    await tester.tap(find.bySemanticsLabel('放大攝影機畫面：B'));
    await tester.pump();
    await until(
      tester,
      () => firstPlayer().state.volume > 0,
      'B opens the main stream with sound',
    );
    await tester.tap(find.text('副串流'));
    await tester.pump();
    await until(
      tester,
      () => find.text('此串流無音訊').evaluate().isNotEmpty,
      'The video-only stream is labelled, not treated as offline',
    );
    expect(firstPlayer().state.volume, 0);
    await untilVideoSize(tester, firstPlayer());
    await tester.tap(find.text('主串流'));
    await tester.pump();
    await until(
      tester,
      () => firstPlayer().state.volume > 0,
      'Switching back to the main stream restores focused audio',
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview cannot speak over the wall, even if enlarged', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final wall = <Camera>[
      (id: 'a', name: 'A', main: audio, sub: null, user: '', password: ''),
    ];
    final preview = <Camera>[
      (id: 'b', name: '預覽', main: audio, sub: null, user: '', password: ''),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: MonitorWall(cameras: wall)),
      ),
    );
    final wallPlayer = tester
        .widget<Video>(find.byType(Video))
        .controller
        .player;
    traceMpv(wallPlayer, 'wall');
    await tester.tap(find.bySemanticsLabel('放大攝影機畫面：A'));
    await until(
      tester,
      () => wallPlayer.state.volume > 0,
      'Wall is audible before the dialog',
      player: wallPlayer,
    );
    final dialog = showDialog<void>(
      context: tester.element(find.byType(MonitorWall)),
      builder: (_) =>
          Dialog(child: MonitorWall(cameras: preview, allowFocusAudio: false)),
    );
    await tester.pumpAndSettle();
    final previewPlayer = tester
        .widget<Video>(find.byType(Video).last)
        .controller
        .player;
    traceMpv(previewPlayer, 'preview');
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == '放大攝影機畫面：預覽',
      ),
    );
    await tester.pump();
    await until(
      tester,
      () => previewPlayer.state.width != null && wallPlayer.state.volume == 0,
      'Playing preview must silence the covered wall',
    );
    expect(previewPlayer.state.volume, 0);
    expect(find.byTooltip('靜音'), findsNothing);
    Navigator.pop(tester.element(find.byType(Dialog)));
    await tester.pumpAndSettle();
    await dialog;
    await until(
      tester,
      () => wallPlayer.state.volume > 0,
      'Returning to the focused wall restores sound',
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
