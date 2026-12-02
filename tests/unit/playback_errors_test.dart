import 'package:flutter_test/flutter_test.dart';
import 'package:ip_cam_viewer/monitor_wall.dart';
import 'package:media_kit/media_kit.dart';

PlayerLog log(String prefix, String text, {String level = 'error'}) =>
    PlayerLog(prefix: prefix, level: level, text: text);

void main() {
  test('a failed hardware-decoder probe does not end playback', () {
    // Logged by mpv on Windows PCs without a usable hardware decoder (seen on
    // GitHub's Windows VMs); mpv then decodes in software.
    expect(
      endsPlayback(log('vd', 'Failed to allocate AVHWDeviceContext.')),
      isFalse,
    );
    expect(
      endsPlayback(log('ffmpeg', 'AVHWDeviceContext: Cannot load nvcuda.dll')),
      isFalse,
    );
    expect(
      endsPlayback(
        log(
          'ffmpeg/video',
          'h264: Failed setup for format dxva2_vld: hwaccel initialisation '
              'returned error.',
        ),
      ),
      isFalse,
    );
  });

  test('a broken audio track does not take the picture down', () {
    expect(endsPlayback(log('ad', 'Could not open audio decoder')), isFalse);
    expect(
      endsPlayback(log('ao/wasapi', 'There are no playback devices available')),
      isFalse,
    );
  });

  test('failures to open or read the stream end playback', () {
    expect(
      endsPlayback(log('cplayer', 'Failed to recognize file format.')),
      isTrue,
    );
    expect(
      endsPlayback(log('stream', 'Failed to open rtsp://host/live.')),
      isTrue,
    );
    expect(endsPlayback(log('file', 'Cannot open file')), isTrue);
    expect(
      endsPlayback(log('ffmpeg', 'tcp: Connection to tcp://host:80 failed')),
      isTrue,
    );
  });

  test('only error-level messages count', () {
    expect(
      endsPlayback(log('cplayer', 'Failed to open', level: 'warn')),
      isFalse,
    );
  });
}
