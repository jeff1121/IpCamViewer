import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ip_cam_viewer/onvif.dart';

const soap = 'http://www.w3.org/2003/05/soap-envelope';
const dev = 'http://www.onvif.org/ver10/device/wsdl';

// Simulate a filtered port at the OS boundary for both raw TCP and HTTP.
final class _FilteredPort extends IOOverrides {
  _FilteredPort(this.port);
  final int port;

  @override
  Future<Socket> socketConnect(
    host,
    int port, {
    sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) async {
    if (port == this.port) throw const SocketException('Connection timed out');
    return super.socketConnect(
      host,
      port,
      sourceAddress: sourceAddress,
      sourcePort: sourcePort,
      timeout: timeout,
    );
  }

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    host,
    int port, {
    sourceAddress,
    int sourcePort = 0,
  }) async {
    if (port == this.port) throw const SocketException('Connection timed out');
    return super.socketStartConnect(
      host,
      port,
      sourceAddress: sourceAddress,
      sourcePort: sourcePort,
    );
  }
}

void main() {
  group('parseScanTarget', () {
    test('single IP probes the common ONVIF ports', () {
      final t = parseScanTarget(' 192.168.1.101 ');
      expect(t.hosts.map((h) => h.address), ['192.168.1.101']);
      expect(t.ports, onvifPorts);
    });

    test('single IP with port probes only that port', () {
      final t = parseScanTarget('192.168.1.101:8899');
      expect(t.ports, [8899]);
    });

    test('a public single IP is allowed', () {
      expect(parseScanTarget('8.8.8.8').hosts.single.address, '8.8.8.8');
    });

    test('/24 yields 254 hosts without network and broadcast', () {
      final t = parseScanTarget('192.168.1.77/24');
      expect(t.hosts, hasLength(254));
      expect(t.hosts.first.address, '192.168.1.1');
      expect(t.hosts.last.address, '192.168.1.254');
    });

    test('/22 is the largest range, /32 is one host', () {
      expect(parseScanTarget('10.0.0.0/22').hosts, hasLength(1022));
      expect(parseScanTarget('10.1.2.3/32').hosts.single.address, '10.1.2.3');
      expect(
        () => parseScanTarget('10.0.0.0/21'),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects public ranges and malformed input', () {
      for (final bad in [
        '8.8.8.0/24',
        '172.32.0.0/24',
        '192.168.1.256',
        '192.168.1',
        '192.168.1.1/33',
        '192.168.1.1:0',
        'camera.local',
        'http://192.168.1.1',
        '',
      ]) {
        expect(
          () => parseScanTarget(bad),
          throwsA(isA<FormatException>()),
          reason: bad,
        );
      }
    });

    test('accepts private ranges', () {
      for (final ok in ['10.9.8.0/24', '172.31.0.0/24', '169.254.1.0/24']) {
        expect(parseScanTarget(ok).hosts, hasLength(254), reason: ok);
      }
    });
  });

  group('scanForCameras on loopback', () {
    Future<HttpServer> serve(
      Future<void> Function(HttpRequest request) handle,
    ) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen(handle);
      return server;
    }

    Future<int> closedPort() async {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = s.port;
      await s.close();
      return port;
    }

    test('finds a device that requires fixed-length SOAP requests', () async {
      String? action;
      final onvif = await serve((request) async {
        if (request.contentLength < 0) {
          request.response.statusCode = HttpStatus.lengthRequired;
          await request.response.close();
          return;
        }
        action = await utf8.decodeStream(request);
        request.response
          ..headers.contentType = ContentType('application', 'soap+xml')
          ..write(
            '<s:Envelope xmlns:s="$soap" xmlns:d="$dev"><s:Body><d:GetSystemDateAndTimeResponse/></s:Body></s:Envelope>',
          );
        await request.response.close();
      });
      final web = await serve((request) async {
        request.response.write('<html>router</html>');
        await request.response.close();
      });
      final progress = <int>[];
      final found = await scanForCameras((
        hosts: [InternetAddress.loopbackIPv4],
        ports: [await closedPort(), web.port, onvif.port],
      ), onProgress: (done, total) => progress.add(done * 10 + total));
      expect(found, [
        Uri.parse('http://127.0.0.1:${onvif.port}/onvif/device_service'),
      ]);
      expect(action, contains('GetSystemDateAndTime'));
      expect(progress, [11]);
    });

    test('range scan still finds a camera after a port times out', () async {
      final camera = await serve((request) async {
        await request.drain<void>();
        request.response.write(
          '<s:Envelope xmlns:s="$soap" xmlns:d="$dev"><s:Body><d:GetSystemDateAndTimeResponse/></s:Body></s:Envelope>',
        );
        await request.response.close();
      });
      final network = _FilteredPort(await closedPort());
      final found = await IOOverrides.runWithIOOverrides(
        () => scanForCameras((
          hosts: [InternetAddress.loopbackIPv4, InternetAddress('127.0.0.2')],
          ports: [network.port, camera.port],
        )),
        network,
      );
      expect(found, [
        Uri.parse('http://127.0.0.1:${camera.port}/onvif/device_service'),
      ]);
    });

    test('treats HTTP 401 and SOAP faults as ONVIF devices', () async {
      final locked = await serve((request) async {
        request.response.statusCode = HttpStatus.unauthorized;
        await request.response.close();
      });
      final fault = await serve((request) async {
        request.response.write(
          '<s:Envelope xmlns:s="$soap"><s:Body><s:Fault/></s:Body></s:Envelope>',
        );
        await request.response.close();
      });
      for (final port in [locked.port, fault.port]) {
        expect(
          await scanForCameras((
            hosts: [InternetAddress.loopbackIPv4],
            ports: [port],
          )),
          hasLength(1),
        );
      }
    });

    test('does not follow redirects or accept oversized replies', () async {
      final redirect = await serve((request) async {
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set(HttpHeaders.locationHeader, 'http://127.0.0.1:1/');
        await request.response.close();
      });
      final huge = await serve((request) async {
        request.response.write(
          '<s:Envelope xmlns:s="$soap"><s:Body><s:Fault>${'x' * 200000}</s:Fault></s:Body></s:Envelope>',
        );
        await request.response.close();
      });
      expect(
        await scanForCameras((
          hosts: [InternetAddress.loopbackIPv4],
          ports: [redirect.port, huge.port],
        )),
        isEmpty,
      );
    });

    test('stops when cancelled', () async {
      final found = await scanForCameras((
        hosts: [InternetAddress.loopbackIPv4],
        ports: [await closedPort()],
      ), cancelled: () => true);
      expect(found, isEmpty);
    });
  });
}
