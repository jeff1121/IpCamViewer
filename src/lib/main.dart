import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'add_camera.dart';
import 'cameras.dart';
import 'monitor_wall.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(Viewer(store: CameraStore()));
}

class Viewer extends StatelessWidget {
  const Viewer({required this.store, super.key});
  final CameraStore store;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'IPCam Viewer',
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    home: WatchPage(store: store),
  );
}

class WatchPage extends StatefulWidget {
  const WatchPage({required this.store, super.key});
  final CameraStore store;
  @override
  State<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends State<WatchPage> {
  List<Camera> cameras = [];
  bool busy = true, loadFailed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      loadFailed = false;
    });
    try {
      final data = await widget.store.load();
      if (mounted) setState(() => cameras = data);
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save(List<Camera> next) async {
    setState(() => busy = true);
    try {
      await widget.store.save(next);
      if (mounted) setState(() => cameras = next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('無法寫入加密觀看清單；觀看清單未變更。')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> add() async {
    final camera = await showDialog<Camera>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AddCamera(),
    );
    if (mounted && camera != null) await save([...cameras, camera]);
  }

  Future<void> remove(String id) async {
    final camera = cameras.firstWhere((c) => c.id == id);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('從觀看清單移除？'),
        content: Text('將移除「${camera.name}」與這筆儲存的連線資訊，不會更動攝影機。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (mounted && ok == true) {
      await save(cameras.where((c) => c.id != id).toList());
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Widget body;
    if (loadFailed) {
      body = _Message(
        icon: Icons.lock_outline,
        title: '無法開啟加密觀看清單',
        detail:
            '觀看清單以 SQLCipher 加密存放在本機使用者資料夾，金鑰在系統憑證庫'
            '（macOS 鑰匙圈、Windows 帳戶 DPAPI 加密檔、Linux 金鑰圈）。'
            '請確認已登入並解鎖後重試；App 不會覆寫或改存成未加密檔案。',
        action: TextButton(onPressed: load, child: const Text('重試')),
      );
    } else if (busy && cameras.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else if (cameras.isEmpty) {
      body = _Message(
        icon: Icons.videocam_outlined,
        title: '尚未設定攝影機',
        detail: '透過 ONVIF 探索同一區網的設備，或直接輸入 RTSP 串流網址。',
        action: FilledButton.icon(
          onPressed: busy ? null : add,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('新增第一台攝影機'),
        ),
      );
    } else {
      body = MonitorWall(cameras: cameras);
    }
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(
            count: cameras.length,
            busy: busy,
            actions: [
              PopupMenuButton<String>(
                enabled: !busy && cameras.isNotEmpty,
                tooltip: '移除攝影機',
                icon: const Icon(Icons.playlist_remove),
                onSelected: remove,
                itemBuilder: (_) => [
                  for (final c in cameras)
                    PopupMenuItem(
                      value: c.id,
                      child: Row(
                        children: [
                          Icon(
                            Icons.remove_circle_outline,
                            size: 18,
                            color: scheme.error,
                          ),
                          const SizedBox(width: 10),
                          Text('移除 ${c.name}'),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: busy || loadFailed ? null : add,
                style: TextButton.styleFrom(
                  backgroundColor: scheme.primary,
                  foregroundColor: scheme.onPrimary,
                  disabledBackgroundColor: scheme.onSurface.withValues(
                    alpha: 0.12,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('新增攝影機'),
              ),
            ],
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: scheme.outlineVariant),
                  boxShadow: [
                    BoxShadow(
                      color: scheme.shadow.withValues(alpha: 0.06),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: body,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.count,
    required this.busy,
    required this.actions,
  });
  final int count;
  final bool busy;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: Argon.brandGradient,
              borderRadius: BorderRadius.circular(9),
              boxShadow: [
                BoxShadow(
                  color: Argon.primary.withValues(alpha: 0.35),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(
              Icons.videocam_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('IPCam Viewer', style: theme.textTheme.titleMedium),
                Text(
                  busy ? '同步中…' : '觀看清單 · $count 台攝影機',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.detail,
    required this.action,
  });
  final IconData icon;
  final String title, detail;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 30, color: scheme.onPrimaryContainer),
              ),
              const SizedBox(height: 16),
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              action,
            ],
          ),
        ),
      ),
    );
  }
}
