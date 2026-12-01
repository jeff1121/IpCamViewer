import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ip_cam_viewer/add_camera.dart';

// Opt-in hardware check. Only the specified IPv4 address is contacted;
// no credentials, playback, Keychain access or saved camera list are needed.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const ip = String.fromEnvironment('ONVIF_TEST_IP');
  const port = int.fromEnvironment('ONVIF_TEST_PORT', defaultValue: 2020);

  testWidgets('scan by IP fills in the real camera endpoint', (tester) async {
    expect(InternetAddress.tryParse(ip)?.type, InternetAddressType.IPv4);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AddCamera())),
    );
    await tester.pumpAndSettle();
    Finder field(String label) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    );
    await tester.enterText(field('IP 或網段'), ip);
    final scan = find.widgetWithText(FilledButton, '掃描');
    await tester.ensureVisible(scan);
    await tester.tap(scan);
    await tester.pump();
    final deadline = Stopwatch()..start();
    while (find.text('停止').evaluate().isNotEmpty &&
        deadline.elapsed < const Duration(seconds: 30)) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      tester.widget<TextField>(field('ONVIF 裝置服務網址')).controller!.text,
      'http://$ip:$port/onvif/device_service',
    );
  }, skip: ip.isEmpty);
}
