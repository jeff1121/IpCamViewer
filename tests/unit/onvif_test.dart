import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ip_cam_viewer/onvif.dart';
import 'package:xml/xml.dart';

const soap = 'http://www.w3.org/2003/05/soap-envelope';
const dev = 'http://www.onvif.org/ver10/device/wsdl';
const media = 'http://www.onvif.org/ver10/media/wsdl';
const tt = 'http://www.onvif.org/ver10/schema';
const wsd = 'http://schemas.xmlsoap.org/ws/2005/04/discovery';
const wsa = 'http://schemas.xmlsoap.org/ws/2004/08/addressing';

void main() {
  test(
    'one probe discovers only correlated device endpoints from its sender',
    () async {
      final fixture = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(fixture.close);
      var probes = 0;
      fixture.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = fixture.receive()!;
        probes++;
        final doc = XmlDocument.parse(utf8.decode(packet.data));
        String field(String local, String ns) =>
            doc.findAllElements(local, namespaceUri: ns).single.innerText;
        final id = field('MessageID', wsa);
        expect(field('Action', wsa), '$wsd/Probe');
        expect(field('Types', wsd), endsWith(':NetworkVideoTransmitter'));
        void send(String xml) =>
            fixture.send(utf8.encode(xml), packet.address, packet.port);
        void reply(String relatesTo, String endpoints) => send(
          '''
<s:Envelope xmlns:s="$soap" xmlns:d="$wsd" xmlns:a="$wsa"><s:Header>
<a:Action>$wsd/ProbeMatches</a:Action><a:RelatesTo>$relatesTo</a:RelatesTo></s:Header>
<s:Body><d:ProbeMatches><d:ProbeMatch><d:XAddrs>$endpoints</d:XAddrs></d:ProbeMatch></d:ProbeMatches></s:Body></s:Envelope>''',
        );
        send('<invalid');
        reply('uuid:unrelated', 'http://127.0.0.1/stale');
        reply(
          id,
          'http://127.0.0.1/onvif/device_service\n http://127.0.0.2/foreign http://name:secret@127.0.0.1/device',
        );
        reply(id, 'http://127.0.0.1/onvif/device_service');
      });
      expect(await discoverCamerasOnLoopback(fixture.port), [
        Uri.parse('http://127.0.0.1/onvif/device_service'),
      ]);
      expect(probes, 1);
    },
  );

  test('does not replay a credentialed POST on a redirect', () async {
    final paths = <String>[];
    final device = await fixtureServer((request, _, _) {
      paths.add(request.uri.path);
      request.response.statusCode = HttpStatus.temporaryRedirect;
      request.response.headers.set(
        HttpHeaders.locationHeader,
        request.requestedUri.replace(host: 'localhost', path: '/redirect'),
      );
      return '';
    });
    await expectLater(
      resolveStreams(device, 'operator', 'fixture-password'),
      throwsStateError,
    );
    expect(paths, ['/device']);
  });

  test(
    'rejects a media XAddr on another host before requesting profiles',
    () async {
      final actions = <String>[];
      final device = await fixtureServer((request, op, _) {
        actions.add(op.name.local);
        return capabilities(
          request.requestedUri
              .replace(host: 'localhost', path: '/media')
              .toString(),
        );
      });
      await expectLater(
        resolveStreams(device, 'operator', 'fixture-password'),
        throwsFormatException,
      );
      expect(actions, ['GetCapabilities']);
    },
  );

  for (final uri in [
    'rtsp://localhost/video',
    'rtsp://user:secret@127.0.0.1/video',
    'http://127.0.0.1/video',
  ]) {
    test(
      'rejects unsafe stream candidate ${Uri.parse(uri).host} (${Uri.parse(uri).scheme}, userinfo=${Uri.parse(uri).userInfo.isNotEmpty})',
      () async {
        final device = await fixtureServer((request, op, doc) {
          expect(doc.findAllElements('Security', namespaceUri: '*'), isEmpty);
          return switch (op.name.local) {
            'GetCapabilities' => capabilities(
              request.requestedUri.resolve('/media').toString(),
            ),
            'GetProfiles' =>
              '<m:GetProfilesResponse>${profile('first')}</m:GetProfilesResponse>',
            'GetStreamUri' => stream(uri),
            _ => fail('Unexpected operation'),
          };
        });
        await expectLater(
          resolveStreams(device, '', ''),
          throwsFormatException,
        );
      },
    );
  }

  test('does not expose SOAP fault text or malformed response contents', () async {
    for (final body in [
      '<s:Fault><s:Reason><s:Text>fixture-secret</s:Text></s:Reason></s:Fault>',
      '<bad>fixture-secret',
      'x' * (1024 * 1024 + 1),
    ]) {
      final device = await fixtureServer((_, _, _) => body);
      await expectLater(
        resolveStreams(device, '', ''),
        throwsA(
          predicate(
            (e) =>
                (e is StateError || e is FormatException) &&
                !e.toString().contains('fixture-secret'),
          ),
        ),
      );
    }
  });

  test('times out when a camera never finishes the SOAP response', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.write('<s:Envelope');
      await request.response.flush(); // Deliberately do not complete the body.
    });
    await expectLater(
      resolveStreams(
        Uri.parse('http://127.0.0.1:${server.port}/device'),
        '',
        '',
      ),
      throwsA(isA<TimeoutException>()),
    );
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('requests the largest video profile first and smallest for the grid', () async {
    String sized(String id, int w, int h) =>
        '<m:Profiles token="$id"><t:VideoEncoderConfiguration><t:Resolution><t:Width>$w</t:Width><t:Height>$h</t:Height></t:Resolution></t:VideoEncoderConfiguration></m:Profiles>';
    final tokens = <String>[];
    final device = await fixtureServer((request, op, doc) {
      switch (op.name.local) {
        case 'GetCapabilities':
          return capabilities(
            request.requestedUri.resolve('/media').toString(),
          );
        case 'GetProfiles':
          return '<m:GetProfilesResponse>${sized('medium', 1280, 720)}${sized('panorama', 1440, 180)}${sized('main', 1920, 1080)}${sized('other-main', 1920, 1080)}</m:GetProfilesResponse>';
        case 'GetStreamUri':
          final id = op
              .getElement('ProfileToken', namespaceUri: media)!
              .innerText;
          tokens.add(id);
          return stream('rtsp://127.0.0.1/$id');
        default:
          fail('Unexpected operation');
      }
    });
    final result = await resolveStreams(device, '', '');
    expect(tokens, ['main', 'panorama']);
    expect(result.map((uri) => uri.path), ['/main', '/panorama']);
  });

  test('uses Media1 and a fresh UsernameToken to resolve the first two video profiles', () async {
    const username = '使用者 A&B';
    const password = 'fixture-only-password';
    final actions = <String>[];
    final tokens = <String>[];
    final nonces = <String>{};
    final device = await fixtureServer((request, op, envelope) {
      if (request.contentLength < 0) {
        request.response.statusCode = HttpStatus.lengthRequired;
        return '';
      }
      final opName = op.name.local;
      actions.add(opName);
      final ns = opName == 'GetCapabilities' ? dev : media;
      expect(op.namespaceUri, ns);
      expect(request.method, 'POST');
      expect(request.uri.path, ns == dev ? '/device' : '/media1');
      expect(request.headers.contentType?.parameters['action'], '$ns/$opName');
      String field(String name) =>
          envelope.findAllElements(name, namespaceUri: '*').single.innerText;
      expect(field('Username'), username);
      final nonce = field('Nonce');
      expect(nonces.add(nonce), isTrue);
      final created = field('Created');
      expect(DateTime.parse(created).isUtc, isTrue);
      final expected = sha1.convert([
        ...base64Decode(nonce),
        ...utf8.encode(created),
        ...utf8.encode(password),
      ]);
      expect(field('Password'), base64Encode(expected.bytes));
      expect(envelope.toXmlString(), isNot(contains(password)));
      switch (opName) {
        case 'GetCapabilities':
          expect(field('Category'), 'Media');
          return capabilities(
            request.requestedUri.resolve('/media1').toString(),
          );
        case 'GetProfiles':
          return '<m:GetProfilesResponse><m:Profiles token="audio"/>'
              '${profile('p&amp;1')}${profile('p&amp;1')}${profile('p2')}${profile('unused')}</m:GetProfilesResponse>';
        case 'GetStreamUri':
          expect(field('Stream'), 'RTP-Unicast');
          expect(field('Protocol'), 'RTSP');
          tokens.add(field('ProfileToken'));
          return stream(
            'rtsp://127.0.0.1:8554/${tokens.length}?channel=1&amp;mode=live',
          );
        default:
          fail('Unexpected operation');
      }
    });
    final result = await resolveStreams(device, username, password);
    expect(actions, [
      'GetCapabilities',
      'GetProfiles',
      'GetStreamUri',
      'GetStreamUri',
    ]);
    expect(tokens, ['p&1', 'p2']);
    expect(result.map((uri) => uri.toString()), [
      'rtsp://127.0.0.1:8554/1?channel=1&mode=live',
      'rtsp://127.0.0.1:8554/2?channel=1&mode=live',
    ]);
  });
}

String capabilities(String address) =>
    '<d:GetCapabilitiesResponse><d:Capabilities><t:Media><t:XAddr>$address</t:XAddr></t:Media></d:Capabilities></d:GetCapabilitiesResponse>';
String profile(String token) =>
    '<m:Profiles token="$token"><t:VideoEncoderConfiguration/></m:Profiles>';
String stream(String uri) =>
    '<m:GetStreamUriResponse><m:MediaUri><t:Uri>$uri</t:Uri></m:MediaUri></m:GetStreamUriResponse>';

Future<Uri> fixtureServer(
  String Function(HttpRequest, XmlElement, XmlDocument) reply,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen((request) async {
    try {
      final doc = XmlDocument.parse(await utf8.decoder.bind(request).join());
      final op = doc
          .findAllElements('Body', namespaceUri: soap)
          .single
          .childElements
          .single;
      final body = reply(request, op, doc);
      request.response.write(
        '<s:Envelope xmlns:s="$soap" xmlns:d="$dev" xmlns:m="$media" xmlns:t="$tt"><s:Body>$body</s:Body></s:Envelope>',
      );
    } finally {
      await request.response.close();
    }
  });
  return Uri.parse('http://127.0.0.1:${server.port}/device');
}
