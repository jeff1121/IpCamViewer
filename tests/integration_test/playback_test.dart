import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ip_cam_viewer/cameras.dart';
import 'package:ip_cam_viewer/main.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'media_kit_support.dart';

class _TemporaryList extends CameraStore {
  List<Camera> entries = [];
  @override
  Future<List<Camera>> load() async => entries;
  @override
  Future<void> save(List<Camera> cameras) async => entries = cameras;
}

// Requires a running H.264 RTSP test pattern on loopback. Does not access the
// LAN, system Keychain or a real camera. See docs/verification.md.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  forgetStaleMediaKitHandles();
  testWidgets('preview renders an RTSP frame; save and render in the wall', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final store = _TemporaryList();
    await tester.pumpWidget(Viewer(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '新增攝影機'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('手動 RTSP'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'rtsp://127.0.0.1:18554/test',
    );
    await tester.tap(find.text('預覽'));
    await tester.pumpAndSettle();
    Future<void> firstFrame() async {
      final controller = tester
          .widget<Video>(find.byType(Video).last)
          .controller;
      traceMpv(controller.player, 'rtsp');
      try {
        await controller.waitUntilFirstFrameRendered.timeout(
          const Duration(seconds: 15),
        );
      } on TimeoutException {
        fail('No frame in 15 s (${describePlayer(controller.player)})');
      }
      await untilVideoSize(tester, controller.player);
    }

    await firstFrame();
    await tester.tap(find.text('加入觀看清單'));
    await tester.pumpAndSettle();
    expect(store.entries.single.main.host, '127.0.0.1');
    await firstFrame();
    for (final size in [9, 16]) {
      await tester.tap(find.text('$size 格'));
      await tester.pumpAndSettle();
      final layout = find.byType(SegmentedButton<int>);
      expect(tester.widget<SegmentedButton<int>>(layout).selected, {size});
      await firstFrame();
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
