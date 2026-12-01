import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ip_cam_viewer/cameras.dart';
import 'package:ip_cam_viewer/main.dart';

class MemoryStore extends CameraStore {
  @override
  Future<List<Camera>> load() async => [];
}

void main() {
  test('RTSP endpoints use separate, escaped credential fields', () {
    expect(() => streamAddress('http://localhost/'), throwsFormatException);
    expect(
      () => streamAddress('rtsp://user:pw@localhost/live'),
      throwsFormatException,
    );
    final result = withLogin(
      streamAddress('rtsp://localhost/live?channel=2'),
      'user@a',
      'p:/?#%',
    );
    expect(Uri.decodeComponent(result.userInfo.split(':').last), 'p:/?#%');
    expect(result.host, 'localhost');
    expect(result.query, 'channel=2');
  });
  testWidgets(
    'manual add validates RTSP before connecting; cancel returns to wall',
    (tester) async {
      await tester.pumpWidget(Viewer(store: MemoryStore()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新增攝影機').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('手動 RTSP'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('預覽'));
      await tester.pumpAndSettle();
      expect(find.textContaining('請輸入完整 RTSP'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    },
  );
}
