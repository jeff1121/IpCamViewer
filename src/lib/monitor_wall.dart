import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'cameras.dart';
import 'theme.dart';

// On GitHub's GPU-less macOS VM, media_kit's hardware texture path crashes
// the app, so CI builds the macOS integration tests with
// --dart-define=SOFTWARE_VIDEO=true. Every other build, including the Windows
// and Linux tests, keeps hardware rendering.
const _softwareVideo = bool.fromEnvironment('SOFTWARE_VIDEO');

/// Whether an mpv log line means the stream cannot be opened or read.
///
/// media_kit's `stream.error` also reports decoder messages: a failed
/// hardware-decoder probe (after which mpv decodes in software, as on PCs
/// without a usable GPU decoder) or a broken audio track. Those must not take
/// the picture down; a video decoder that really fails is caught by the
/// first-frame timeout instead.
bool endsPlayback(PlayerLog log) =>
    log.level == 'error' &&
    switch (log.prefix) {
      'file' || 'stream' || 'cplayer' => true,
      'ffmpeg' => log.text.startsWith('tcp:'),
      _ => false,
    };

/// The audio outputs mpv may use on Linux, or null to keep mpv's own choice.
///
/// mpv tries PipeWire first. With no PipeWire server running (a PulseAudio-only
/// desktop, or a VM with no sound server at all) that try fails, and cleaning
/// up after it sometimes hangs inside libpipewire (`pw_thread_loop_stop`) while
/// several players start at once, freezing the app. So PipeWire is left out
/// unless its socket is where libpipewire looks for it: `$PIPEWIRE_RUNTIME_DIR`,
/// `$XDG_RUNTIME_DIR` or `$USERPROFILE`, then `/run/pipewire`.
String? linuxAudioOutputs(
  Map<String, String> environment,
  bool Function(String path) exists,
) {
  if (environment.containsKey('PIPEWIRE_REMOTE')) return null;
  final userDir =
      environment['PIPEWIRE_RUNTIME_DIR'] ??
      environment['XDG_RUNTIME_DIR'] ??
      environment['USERPROFILE'];
  final sockets = [
    if (userDir != null) '$userDir/pipewire-0',
    '/run/pipewire/pipewire-0',
  ];
  return sockets.any(exists) ? null : 'pulse,alsa';
}

/// A paged camera wall. Camera IDs must be stable and unique; names are
/// user-facing labels, not addresses. Fullscreen belongs to the OS window.
class MonitorWall extends StatefulWidget {
  const MonitorWall({
    required this.cameras,
    this.allowFocusAudio = true,
    super.key,
  });

  /// The add-camera preview stays silent even when the preview tile is tapped.
  final bool allowFocusAudio;
  final List<Camera> cameras;

  @override
  State<MonitorWall> createState() => _MonitorWallState();
}

class _MonitorWallState extends State<MonitorWall> {
  int _size = 1;
  int _page = 0;
  String? _focusId;
  bool _preferSub = false;

  int get _pages => (widget.cameras.length + _size - 1) ~/ _size;

  @override
  void didUpdateWidget(MonitorWall oldWidget) {
    super.didUpdateWidget(oldWidget);
    _page = _page.clamp(0, math.max(0, _pages - 1));
    if (!widget.cameras.any((c) => c.id == _focusId)) _focusId = null;
  }

  void _changeLayout(int size) {
    final index = _focusId == null
        ? _page * _size
        : widget.cameras.indexWhere((c) => c.id == _focusId);
    setState(() {
      _size = size;
      _page = index ~/ size;
      _focusId = null;
      _preferSub = false;
    });
  }

  void _focus(Camera camera) => setState(() {
    _focusId = _focusId == null ? camera.id : null;
    _preferSub = false;
  });

  Widget _toolbar(BuildContext context, List<Camera> visible, bool focused) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final first = visible.first;
    final single = focused || _size == 1;
    final left = <Widget>[
      if (focused) ...[
        IconButton(
          tooltip: '返回監看牆',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => _focus(first),
        ),
        const SizedBox(width: 4),
        Text('放大檢視', style: theme.textTheme.titleSmall),
        const SizedBox(width: 10),
        Text(first.name, style: muted),
      ] else ...[
        Semantics(
          label: '切換監看牆版面',
          container: true,
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: 1,
                icon: Icon(Icons.crop_square_rounded, size: 16),
                label: Text('1 格'),
              ),
              ButtonSegment(
                value: 9,
                icon: Icon(Icons.grid_on_rounded, size: 16),
                label: Text('9 格'),
              ),
              ButtonSegment(
                value: 16,
                icon: Icon(Icons.grid_4x4_rounded, size: 16),
                label: Text('16 格'),
              ),
            ],
            selected: {_size},
            onSelectionChanged: (s) => _changeLayout(s.first),
          ),
        ),
        if (_pages > 1) ...[
          const SizedBox(width: 12),
          IconButton(
            tooltip: '上一頁',
            icon: const Icon(Icons.chevron_left),
            onPressed: _page == 0 ? null : () => setState(() => _page--),
          ),
          Text(
            '${_page + 1} / $_pages',
            style: theme.textTheme.labelLarge?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          IconButton(
            tooltip: '下一頁',
            icon: const Icon(Icons.chevron_right),
            onPressed: _page + 1 == _pages
                ? null
                : () => setState(() => _page++),
          ),
        ],
      ],
    ];
    final right = <Widget>[
      if (single)
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            const ButtonSegment(
              value: false,
              icon: Icon(Icons.hd_outlined, size: 16),
              label: Text('主串流'),
            ),
            ButtonSegment(
              value: true,
              enabled: first.sub != null,
              icon: const Icon(Icons.sd_outlined, size: 16),
              label: const Text('副串流'),
            ),
          ],
          selected: {_preferSub && first.sub != null},
          onSelectionChanged: (v) => setState(() => _preferSub = v.first),
        )
      else
        Text('共 ${widget.cameras.length} 台', style: muted),
    ];
    return LayoutBuilder(
      builder: (context, bounds) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: bounds.maxWidth - 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(children: left),
              const SizedBox(width: 16),
              Row(children: right),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (widget.cameras.isEmpty) {
      return Material(
        child: Center(
          child: Text(
            '尚未設定攝影機',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }
    final focused = _focusId != null;
    final audioAllowed =
        widget.allowFocusAudio && (ModalRoute.isCurrentOf(context) ?? true);
    final single = focused || _size == 1;
    final visible = focused
        ? [widget.cameras.firstWhere((c) => c.id == _focusId)]
        : widget.cameras.skip(_page * _size).take(_size).toList();
    final side = single ? 1 : (_size == 9 ? 3 : 4);
    final gap = single ? 0.0 : 4.0;
    return Material(
      color: scheme.surface,
      child: LayoutBuilder(
        builder: (context, bounds) {
          return Column(
            children: [
              SizedBox(
                height: math.min(56.0, bounds.maxHeight / 2),
                width: double.infinity,
                child: _toolbar(context, visible, focused),
              ),
              const Divider(height: 1),
              Expanded(
                child: ColoredBox(
                  color: context.tokens.wall,
                  child: LayoutBuilder(
                    builder: (context, area) {
                      final w = (area.maxWidth - gap * (side + 1)) / side;
                      final h = (area.maxHeight - gap * (side + 1)) / side;
                      if (w <= 0 || h <= 0) return const SizedBox.shrink();
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          for (final (index, cam) in visible.indexed)
                            Positioned(
                              key: ValueKey(cam.id),
                              left: gap + (index % side) * (w + gap),
                              top: gap + (index ~/ side) * (h + gap),
                              width: w,
                              height: h,
                              child: _Feed(
                                name: cam.name,
                                // Credentials join the URL only here, in
                                // memory, for the player.
                                uri: withLogin(
                                  !single || _preferSub
                                      ? cam.sub ?? cam.main
                                      : cam.main,
                                  cam.user,
                                  cam.password,
                                ),
                                expanded: focused,
                                audioAllowed: audioAllowed,
                                radius: single ? 0 : 6,
                                onTap: () => _focus(cam),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Feed extends StatefulWidget {
  const _Feed({
    required this.name,
    required this.uri,
    required this.expanded,
    required this.audioAllowed,
    required this.radius,
    required this.onTap,
  });
  final String name;
  final Uri uri;
  final bool expanded;
  final bool audioAllowed;
  final double radius;
  final VoidCallback onTap;

  @override
  State<_Feed> createState() => _FeedState();
}

class _FeedState extends State<_Feed> {
  static const _timeout = Duration(seconds: 15);
  final _subscriptions = <StreamSubscription<dynamic>>[];
  Timer? _deadline;
  Player? _player;
  VideoController? _video;
  bool _ready = false;
  bool _hasAudio = false;
  bool _soundRequested = false;
  bool _userMuted = false;
  String? _failure;
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(_Feed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.expanded) _userMuted = false;
    if (oldWidget.uri != widget.uri) {
      _release();
      _start();
    } else {
      unawaited(_syncSound());
    }
  }

  Future<void> _syncSound() async {
    final player = _player;
    final audible =
        widget.expanded &&
        widget.audioAllowed &&
        _ready &&
        _hasAudio &&
        !_userMuted;
    if (player == null || _soundRequested == audible) return;
    _soundRequested = audible;
    try {
      // media_kit serializes volume changes on each native player.
      await player.setVolume(audible ? 100 : 0);
    } catch (_) {
      if (_current(player) && _soundRequested == audible) {
        _fail(player, '無法切換串流音量');
      }
    }
  }

  bool _current(Player player) => mounted && identical(player, _player);

  void _start() {
    _failure = null;
    _ready = false;
    _hasAudio = false;
    _soundRequested = false;
    try {
      MediaKit.ensureInitialized();
      final player = _player = Player(
        configuration: const PlayerConfiguration(muted: true),
      );
      final video = _video = VideoController(
        player,
        configuration: const VideoControllerConfiguration(
          enableHardwareAcceleration: !_softwareVideo,
        ),
      );
      _subscriptions.add(
        player.stream.tracks.listen((tracks) {
          final hasAudio = tracks.audio.any(
            (t) => t.id != 'auto' && t.id != 'no',
          );
          if (!_current(player) || hasAudio == _hasAudio) return;
          setState(() => _hasAudio = hasAudio);
          unawaited(_syncSound());
        }),
      );
      _subscriptions.add(
        player.stream.log.listen((log) {
          if (endsPlayback(log)) _fail(player, '無法播放串流');
        }),
      );
      _subscriptions.add(
        player.stream.completed.listen((end) {
          if (end) _fail(player, '串流已結束');
        }),
      );
      _subscriptions.add(
        player.stream.buffering.listen((buffering) {
          if (_current(player) && _ready) _watchBuffer(player, buffering);
        }),
      );
      _deadline = Timer(_timeout, () => _fail(player, '連線逾時'));
      unawaited(_open(player, video, widget.uri));
    } catch (_) {
      _release();
      _failure = '無法啟動播放器';
    }
  }

  Future<void> _open(Player player, VideoController video, Uri uri) async {
    try {
      // Without a usable sound device (a PC with no speakers, a hosted CI
      // VM) mpv reports an error that would take the picture down with it;
      // play the video silently instead.
      if (player.platform case final NativePlayer native) {
        await native.setProperty('audio-fallback-to-null', 'yes');
        if (Platform.isLinux) {
          final outputs = linuxAudioOutputs(
            Platform.environment,
            (path) =>
                FileSystemEntity.typeSync(path) !=
                FileSystemEntityType.notFound,
          );
          if (outputs != null) await native.setProperty('ao', outputs);
        }
      }
      // open() returning does not mean a network camera has delivered video.
      await Future.wait([
        video.waitUntilFirstFrameRendered,
        player.open(Media(uri.toString())),
      ], eagerError: true);
      if (!_current(player)) return;
      setState(() => _ready = true);
      unawaited(_syncSound());
      _watchBuffer(player, player.state.buffering);
    } catch (_) {
      _fail(player, '無法播放串流');
    }
  }

  void _watchBuffer(Player player, bool buffering) {
    _deadline?.cancel();
    if (buffering) {
      _deadline = Timer(_timeout, () => _fail(player, '串流逾時'));
    }
  }

  void _fail(Player player, String message) {
    if (!_current(player)) return;
    _release();
    setState(() => _failure = message);
  }

  void _release() {
    final player = _player;
    _player = null; // Invalidate late callbacks before native teardown starts.
    _video = null;
    _deadline?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel().ignore();
    }
    _subscriptions.clear();
    if (_soundRequested) player?.setVolume(0).ignore();
    player?.dispose().ignore(); // Player also releases its video controller.
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = _video, failure = _failure, tokens = context.tokens;
    final status = failure != null
        ? tokens.offline
        : _ready
        ? tokens.live
        : tokens.connecting;
    final shape = BorderRadius.circular(widget.radius);
    const caption = TextStyle(color: Colors.white, fontSize: 12.5);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: tokens.tile,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (video != null)
              IgnorePointer(
                child: Video(
                  key: ObjectKey(video),
                  controller: video,
                  controls: NoVideoControls,
                  fit: BoxFit.contain,
                  wakelock: false,
                  pauseUponEnteringBackgroundMode: false,
                ),
              ),
            Semantics(
              label: '${widget.expanded ? '返回監看牆' : '放大攝影機畫面'}：${widget.name}',
              button: true,
              child: InkWell(
                onTap: widget.onTap,
                hoverColor: Colors.white.withValues(alpha: 0.03),
                splashColor: Argon.primary.withValues(alpha: 0.15),
              ),
            ),
            LayoutBuilder(
              builder: (context, bounds) {
                final bar = math.min(32.0, bounds.maxHeight / 3);
                return Stack(
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: bar,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xA6000000), Color(0x00000000)],
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Row(
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: status,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: status.withValues(alpha: 0.6),
                                        blurRadius: 6,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    widget.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: caption.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                AnimatedOpacity(
                                  opacity: _hover ? 1 : 0,
                                  duration: const Duration(milliseconds: 180),
                                  child: Icon(
                                    widget.expanded
                                        ? Icons.close_fullscreen
                                        : Icons.open_in_full,
                                    size: 14,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      top: bar,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: failure != null
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IgnorePointer(
                                        child: Column(
                                          children: [
                                            const Icon(
                                              Icons.videocam_off_outlined,
                                              color: Colors.white60,
                                              size: 26,
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              failure,
                                              style: caption.copyWith(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      OutlinedButton.icon(
                                        onPressed: () => setState(_start),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(
                                            color: Colors.white38,
                                          ),
                                          minimumSize: const Size(0, 32),
                                        ),
                                        icon: const Icon(
                                          Icons.refresh,
                                          size: 16,
                                        ),
                                        label: const Text('重試'),
                                      ),
                                    ],
                                  )
                                : !_ready
                                ? const IgnorePointer(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.sensors,
                                          color: Colors.white54,
                                          size: 24,
                                        ),
                                        SizedBox(height: 8),
                                        Text(
                                          '連線中…',
                                          style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            if (widget.expanded && widget.audioAllowed && _ready)
              Positioned(
                right: 12,
                bottom: 12,
                child: Material(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(8),
                  child: _hasAudio
                      ? IconButton(
                          color: Colors.white,
                          tooltip: _userMuted ? '開啟聲音' : '靜音',
                          icon: Icon(
                            _userMuted ? Icons.volume_off : Icons.volume_up,
                          ),
                          onPressed: () {
                            setState(() => _userMuted = !_userMuted);
                            unawaited(_syncSound());
                          },
                        )
                      : const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Text('此串流無音訊', style: caption),
                        ),
                ),
              ),
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: _hover ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: shape,
                    border: Border.all(
                      color: Argon.primary.withValues(alpha: 0.9),
                      width: 2,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
