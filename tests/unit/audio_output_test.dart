import 'package:flutter_test/flutter_test.dart';
import 'package:ip_cam_viewer/monitor_wall.dart';

void main() {
  // libmpv tries PipeWire first. When no PipeWire server is running, that try
  // can hang (seen on GitHub's Linux VMs, which have no sound server), so the
  // app leaves PipeWire out unless its socket is there.
  bool none(String path) => false;

  test('without a PipeWire socket, mpv uses PulseAudio or ALSA', () {
    expect(
      linuxAudioOutputs({'XDG_RUNTIME_DIR': '/run/user/1000'}, none),
      'pulse,alsa',
    );
    expect(linuxAudioOutputs({}, none), 'pulse,alsa');
  });

  test("with the user's PipeWire socket, mpv keeps its own choice", () {
    expect(
      linuxAudioOutputs(
        {'XDG_RUNTIME_DIR': '/run/user/1000'},
        (path) => path == '/run/user/1000/pipewire-0',
      ),
      isNull,
    );
    expect(
      linuxAudioOutputs(
        {'PIPEWIRE_RUNTIME_DIR': '/tmp/pw', 'XDG_RUNTIME_DIR': '/run/user/1000'},
        (path) => path == '/tmp/pw/pipewire-0',
      ),
      isNull,
    );
  });

  test('a system-wide PipeWire counts too', () {
    expect(
      linuxAudioOutputs(
        {'XDG_RUNTIME_DIR': '/run/user/1000'},
        (path) => path == '/run/pipewire/pipewire-0',
      ),
      isNull,
    );
  });

  test('a PipeWire server named in PIPEWIRE_REMOTE is left to mpv', () {
    expect(linuxAudioOutputs({'PIPEWIRE_REMOTE': 'my-server'}, none), isNull);
  });
}
