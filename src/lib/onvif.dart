import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:xml/xml.dart';

const _soap = 'http://www.w3.org/2003/05/soap-envelope';
const _address = 'http://schemas.xmlsoap.org/ws/2004/08/addressing';
const _discovery = 'http://schemas.xmlsoap.org/ws/2005/04/discovery';
const _httpSchemes = {'http', 'https'};
final _random = Random.secure();
List<int> _randomBytes(int count) =>
    List.generate(count, (_) => _random.nextInt(256));

String _messageId() {
  final bytes = _randomBytes(16);
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return 'uuid:${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

// Never propagate XML parser diagnostics: they can include device-supplied text.
XmlElement _envelope(List<int> bytes) {
  try {
    final text = utf8.decode(bytes);
    if (!text.contains('<!DOCTYPE')) {
      final envelope = XmlDocument.parse(text)
          .getElement('Envelope', namespaceUri: _soap);
      if (envelope != null) return envelope;
    }
  } on FormatException {
    // Invalid UTF-8 or XML.
  } on XmlException {
    // Invalid XML.
  }
  throw const FormatException('Invalid ONVIF envelope.');
}

bool _validUri(Uri uri, Set<String> schemes) =>
    schemes.contains(uri.scheme) &&
    uri.host.isNotEmpty &&
    !uri.authority.contains('@') &&
    !uri.hasFragment &&
    uri.port <= 65535 &&
    (!uri.hasPort || uri.port > 0);

/// Sends a single link-local IPv4 WS-Discovery Probe, only when invoked.
Future<List<Uri>> discoverCameras() =>
    _discover(InternetAddress('239.255.255.250'), 3702);

/// Exercises the same probe exchange without transmitting to the LAN.
@visibleForTesting
Future<List<Uri>> discoverCamerasOnLoopback(int port) =>
    _discover(InternetAddress.loopbackIPv4, port);

Iterable<Uri> _probeMatches(Datagram packet, String id) sync* {
  final envelope = _envelope(packet.data);
  final header = envelope.getElement('Header', namespaceUri: _soap);
  String? field(String name) =>
      header?.getElement(name, namespaceUri: _address)?.innerText.trim();
  if (field('RelatesTo') != id ||
      field('Action') != '$_discovery/ProbeMatches') {
    return;
  }

  final matches = envelope
      .getElement('Body', namespaceUri: _soap)
      ?.getElement('ProbeMatches', namespaceUri: _discovery);
  if (matches == null) return;
  for (final match in matches.findElements(
    'ProbeMatch',
    namespaceUri: _discovery,
  )) {
    final addresses = match
        .getElement('XAddrs', namespaceUri: _discovery)
        ?.innerText;
    if (addresses == null) continue;
    for (final text in addresses.trim().split(RegExp(r'\s+'))) {
      final uri = Uri.tryParse(text);
      if (uri != null &&
          _validUri(uri, _httpSchemes) &&
          uri.host == packet.address.address) {
        yield uri;
      }
    }
  }
}

Future<List<Uri>> _discover(InternetAddress target, int port) async {
  final id = _messageId();
  final found = <Uri>{};
  final probe = utf8.encode(
    '''<s:Envelope xmlns:s="$_soap" xmlns:a="$_address" xmlns:d="$_discovery" xmlns:dn="http://www.onvif.org/ver10/network/wsdl">
<s:Header><a:MessageID>$id</a:MessageID><a:To>urn:schemas-xmlsoap-org:ws:2005:04:discovery</a:To><a:Action>$_discovery/Probe</a:Action></s:Header>
<s:Body><d:Probe><d:Types>dn:NetworkVideoTransmitter</d:Types></d:Probe></s:Body></s:Envelope>''',
  );
  RawDatagramSocket? socket;
  var finished = false;
  Future<void> exchange() async {
    final bound = await RawDatagramSocket.bind(
      target.isLoopback ? target : InternetAddress.anyIPv4,
      0,
    );
    if (finished) {
      bound.close();
      return;
    } // Bind completed after deadline.
    socket = bound;
    bound.multicastHops = 1;
    bound.writeEventsEnabled = false;
    if (bound.send(probe, target, port) != probe.length) {
      throw const SocketException('Could not send discovery probe.');
    }
    var packets = 0;
    await for (final event in bound) {
      if (event != RawSocketEvent.read) continue;
      final packet = bound.receive();
      if (packet == null) continue;
      try {
        for (final uri in _probeMatches(packet, id)) {
          found.add(uri);
          if (found.length >= 64) return;
        }
      } on FormatException {
        // Ignore malformed/unrelated datagrams; continue collecting valid replies.
      }
      if (++packets >= 128) return;
    }
  }

  try {
    await exchange().timeout(const Duration(seconds: 2), onTimeout: () {});
    return found.toList();
  } finally {
    finished = true;
    socket?.close();
  }
}

const _device = 'http://www.onvif.org/ver10/device/wsdl';
const _media = 'http://www.onvif.org/ver10/media/wsdl';
const _schema = 'http://www.onvif.org/ver10/schema';
const _oasis = 'http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss';
const _requestLimit = Duration(seconds: 5);
const _maxBytes = 1024 * 1024;

// Some cameras (including the Tapo C250) close chunked SOAP requests.
Future<HttpClientResponse> _sendSoap(HttpClientRequest request, String xml) {
  final bytes = utf8.encode(xml);
  request.contentLength = bytes.length;
  request.add(bytes);
  return request.close();
}

String _escape(String value) => XmlText(value).toXmlString();

String _security(String username, String password) {
  if (username.isEmpty) return '';
  final nonce = _randomBytes(20);
  final created = DateTime.now().toUtc().toIso8601String();
  // WS-Security UsernameToken PasswordDigest mandates SHA-1 and raw nonce bytes.
  final digest = sha1.convert([
    ...nonce,
    ...utf8.encode(created),
    ...utf8.encode(password),
  ]);
  return '''<wsse:Security s:mustUnderstand="true" xmlns:wsse="$_oasis-wssecurity-secext-1.0.xsd" xmlns:wsu="$_oasis-wssecurity-utility-1.0.xsd"><wsse:UsernameToken>
<wsse:Username>${_escape(username)}</wsse:Username><wsse:Password Type="$_oasis-username-token-profile-1.0#PasswordDigest">${base64Encode(digest.bytes)}</wsse:Password>
<wsse:Nonce EncodingType="$_oasis-soap-message-security-1.0#Base64Binary">${base64Encode(nonce)}</wsse:Nonce><wsu:Created>$created</wsu:Created>
</wsse:UsernameToken></wsse:Security>''';
}

Uri _advertised(String? address, Uri device, Set<String> schemes) {
  final uri = Uri.tryParse(address?.trim() ?? '');
  if (uri == null ||
      !_validUri(uri, schemes) ||
      uri.host != device.host ||
      (device.scheme == 'https' && uri.scheme == 'http')) {
    throw const FormatException(
      'Untrusted or invalid advertised ONVIF endpoint.',
    );
  }
  return uri;
}

Iterable<String> _profileTokens(XmlElement response) {
  final tokens = <String>{};
  String? high, low;
  var maxArea = 0, minArea = 0;
  for (final profile in response.findElements(
    'Profiles',
    namespaceUri: _media,
  )) {
    final token = profile.getAttribute('token');
    final encoder = profile.getElement(
      'VideoEncoderConfiguration',
      namespaceUri: _schema,
    );
    if (encoder == null ||
        token == null ||
        token.isEmpty ||
        !tokens.add(token)) {
      continue;
    }
    final size = encoder.getElement('Resolution', namespaceUri: _schema);
    int? dimension(String name) => int.tryParse(
      size?.getElement(name, namespaceUri: _schema)?.innerText.trim() ?? '',
    );
    final width = dimension('Width'), height = dimension('Height');
    if (width == null ||
        height == null ||
        width <= 0 ||
        height <= 0 ||
        width > 0x7fffffff ||
        height > 0x7fffffff) {
      continue;
    }
    final area = width * height;
    if (area > maxArea) {
      high = token;
      maxArea = area;
    }
    if (low == null || area < minArea) {
      low = token;
      minArea = area;
    }
  }
  return high != null && low != null && high != low
      ? [high, low]
      : tokens.take(2);
}

/// Returns up to two same-host RTSP(S) URIs without adding credentials.
/// Largest and smallest video encoder resolutions win (first profile on ties).
/// If sizes do not distinguish profiles, uses the first two in device order.
/// No stream is opened here.
Future<List<Uri>> resolveStreams(
  Uri device,
  String username,
  String password,
) async {
  if (!_validUri(device, _httpSchemes) ||
      (username.isEmpty && password.isNotEmpty)) {
    throw const FormatException('Invalid ONVIF device endpoint or username.');
  }
  final client = HttpClient()
    ..connectionTimeout = _requestLimit
    ..findProxy = (_) => 'DIRECT';
  Future<XmlElement> post(
    Uri endpoint,
    String ns,
    String action, [
    String args = '',
  ]) async {
    final request = await client.postUrl(endpoint);
    request.followRedirects = false;
    request.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/soap+xml; charset=utf-8; action="$ns/$action"',
    );
    final response = await _sendSoap(
      request,
      '''<s:Envelope xmlns:s="$_soap" xmlns:o="$ns" xmlns:t="$_schema"><s:Header>${_security(username, password)}</s:Header>
<s:Body><o:$action>$args</o:$action></s:Body></s:Envelope>''',
    );
    if (response.statusCode != HttpStatus.ok) {
      // Do not include the request URI, redirect location, or server fault text.
      throw StateError('ONVIF $action failed (HTTP ${response.statusCode}).');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > _maxBytes) {
        throw const FormatException('ONVIF response too large.');
      }
      bytes.add(chunk);
    }
    final body = _envelope(bytes.takeBytes())
        .getElement('Body', namespaceUri: _soap);
    final result = body?.getElement('${action}Response', namespaceUri: ns);
    if (result == null ||
        body?.getElement('Fault', namespaceUri: _soap) != null) {
      throw StateError('Missing or unsuccessful ONVIF $action response.');
    }
    return result;
  }

  try {
    final caps = await post(
      device,
      _device,
      'GetCapabilities',
      '<o:Category>Media</o:Category>',
    ).timeout(_requestLimit);
    final media = _advertised(
      caps
          .getElement('Capabilities', namespaceUri: _device)
          ?.getElement('Media', namespaceUri: _schema)
          ?.getElement('XAddr', namespaceUri: _schema)
          ?.innerText,
      device,
      _httpSchemes,
    );
    final profiles = await post(
      media,
      _media,
      'GetProfiles',
    ).timeout(_requestLimit);
    final streams = <Uri>{};
    for (final token in _profileTokens(profiles)) {
      final reply = await post(
        media,
        _media,
        'GetStreamUri',
        '<o:StreamSetup><t:Stream>RTP-Unicast</t:Stream><t:Transport><t:Protocol>RTSP</t:Protocol></t:Transport></o:StreamSetup><o:ProfileToken>${_escape(token)}</o:ProfileToken>',
      ).timeout(_requestLimit);
      streams.add(
        _advertised(
          reply
              .getElement('MediaUri', namespaceUri: _media)
              ?.getElement('Uri', namespaceUri: _schema)
              ?.innerText,
          device,
          const {'rtsp', 'rtsps'},
        ),
      );
    }
    return streams.toList();
  } on IOException {
    throw const HttpException('ONVIF connection failed.');
  } finally {
    // Cancels outstanding work on a timeout, including a stalled response body.
    client.close(force: true);
  }
}

/// Hosts and ports the user asked to probe.
typedef ScanTarget = ({List<InternetAddress> hosts, List<int> ports});

/// Common ONVIF device-service ports, tried in order when none is given.
const onvifPorts = [80, 8080, 8000, 2020, 8899];
const _minPrefix = 22; // At most 1,024 addresses per scan.
const _privateBlocks = [
  (0x0A000000, 8), // 10.0.0.0/8
  (0xAC100000, 12), // 172.16.0.0/12
  (0xC0A80000, 16), // 192.168.0.0/16
  (0xA9FE0000, 16), // 169.254.0.0/16 link-local
  (0x64400000, 10), // 100.64.0.0/10 shared address space
  (0x7F000000, 8), // 127.0.0.0/8 loopback
];

/// Parses `192.168.1.101`, `192.168.1.101:8899`, `192.168.1.0/24` or
/// `192.168.1.0/24:8000`. Ranges must be private and no larger than /22.
ScanTarget parseScanTarget(String input) {
  final match = RegExp(
    r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?:/(\d{1,2}))?(?::(\d{1,5}))?$',
  ).firstMatch(input.trim());
  if (match == null) {
    throw const FormatException(
      '請輸入 IPv4 位址或網段，例如 192.168.1.101 或 192.168.1.0/24。',
    );
  }
  var ip = 0;
  for (var i = 1; i <= 4; i++) {
    final octet = int.parse(match[i]!);
    if (octet > 255) throw const FormatException('IP 位址每段須介於 0–255。');
    ip = (ip << 8) | octet;
  }
  final port = match[6] == null ? null : int.parse(match[6]!);
  if (port != null && (port < 1 || port > 65535)) {
    throw const FormatException('連接埠須介於 1–65535。');
  }
  final ports = port == null ? onvifPorts : [port];
  InternetAddress address(int v) => InternetAddress.fromRawAddress(
    Uint8List.fromList([v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255]),
  );
  if (match[5] == null) return (hosts: [address(ip)], ports: ports);

  final prefix = int.parse(match[5]!);
  if (prefix > 32) throw const FormatException('網段遮罩須介於 /22–/32。');
  if (prefix < _minPrefix) {
    throw const FormatException('網段太大：一次最多掃描 /22（1,024 個位址）。');
  }
  final mask = (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
  final network = ip & mask;
  final private = _privateBlocks.any((b) {
    final blockMask = (0xFFFFFFFF << (32 - b.$2)) & 0xFFFFFFFF;
    return network & blockMask == b.$1;
  });
  if (!private) {
    throw const FormatException(
      '網段掃描僅限私有網路（10.x、172.16–31.x、192.168.x）；公網設備請輸入單一 IP。',
    );
  }
  final size = 1 << (32 - prefix);
  // Skip the network and broadcast addresses except on /31 and /32.
  final skip = size > 2 ? 1 : 0;
  return (
    hosts: [for (var i = skip; i < size - skip; i++) address(network + i)],
    ports: ports,
  );
}

const _scanConnect = Duration(milliseconds: 800);
const _scanReply = Duration(seconds: 3);
const _scanWorkers = 48;

/// Probes only the given targets with an unauthenticated
/// GetSystemDateAndTime, which ONVIF devices answer before login.
/// Returns one device service URI per responding host, in address order.
Future<List<Uri>> scanForCameras(
  ScanTarget target, {
  void Function(int done, int total)? onProgress,
  bool Function()? cancelled,
}) async {
  final client = HttpClient()
    ..connectionTimeout = _scanConnect
    ..findProxy = (_) => 'DIRECT';
  final found = <InternetAddress, Uri>{};
  final queue = target.hosts.toList();
  var done = 0;

  Future<void> worker() async {
    while (queue.isNotEmpty && !(cancelled?.call() ?? false)) {
      final host = queue.removeAt(0);
      for (final port in target.ports) {
        if (cancelled?.call() ?? false) break;
        // A filtered port says nothing about ONVIF on the host's other ports.
        final uri = await _identify(client, host, port);
        if (uri != null) {
          found[host] = uri;
          break;
        }
      }
      onProgress?.call(++done, target.hosts.length);
    }
  }

  try {
    await Future.wait([
      for (var i = 0; i < min(_scanWorkers, queue.length); i++) worker(),
    ]);
  } finally {
    client.close(force: true);
  }
  int key(InternetAddress a) =>
      a.rawAddress.fold(0, (value, byte) => value << 8 | byte);
  final hosts = found.keys.toList()..sort((a, b) => key(a) - key(b));
  return [for (final h in hosts) found[h]!];
}

Future<Uri?> _identify(
  HttpClient client,
  InternetAddress host,
  int port,
) async {
  final uri = Uri(
    scheme: 'http',
    host: host.address,
    port: port,
    path: '/onvif/device_service',
  );
  try {
    return await () async {
      final request = await client.postUrl(uri);
      request.followRedirects = false;
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/soap+xml; charset=utf-8; action="$_device/GetSystemDateAndTime"',
      );
      final response = await _sendSoap(
        request,
        '<s:Envelope xmlns:s="$_soap" xmlns:o="$_device"><s:Body><o:GetSystemDateAndTime/></s:Body></s:Envelope>',
      );
      if (response.statusCode == HttpStatus.unauthorized) {
        await response.drain<void>();
        return uri; // Device requires login even for this call.
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (bytes.length + chunk.length > 64 * 1024) return null;
        bytes.add(chunk);
      }
      final body = _envelope(bytes.takeBytes())
          .getElement('Body', namespaceUri: _soap);
      final answered =
          body?.getElement(
                'GetSystemDateAndTimeResponse',
                namespaceUri: _device,
              ) !=
              null ||
          body?.getElement('Fault', namespaceUri: _soap) != null;
      return answered ? uri : null;
    }().timeout(_scanReply);
  } catch (_) {
    return null; // Not an ONVIF device service.
  }
}
