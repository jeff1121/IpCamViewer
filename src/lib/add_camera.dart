import 'package:flutter/material.dart';

import 'cameras.dart';
import 'monitor_wall.dart';
import 'onvif.dart';

class AddCamera extends StatefulWidget {
  const AddCamera({super.key});
  @override
  State<AddCamera> createState() => _AddCameraState();
}

class _AddCameraState extends State<AddCamera> {
  final name = TextEditingController();
  final endpoint = TextEditingController();
  final main = TextEditingController();
  final sub = TextEditingController();
  final user = TextEditingController();
  final password = TextEditingController();
  final target = TextEditingController();
  bool manual = false, busy = false, noteError = false;
  bool scanning = false, stopRequested = false;
  int scanDone = 0, scanTotal = 0;
  List<Uri> devices = [];
  String? note;
  Camera? preview;

  @override
  void dispose() {
    stopRequested = true;
    for (final c in [name, endpoint, main, sub, user, password, target]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> scanRange() async {
    if (scanning) {
      setState(() => stopRequested = true);
      return;
    }
    final ScanTarget parsed;
    try {
      parsed = parseScanTarget(target.text);
    } on FormatException catch (e) {
      setState(() {
        note = e.message;
        noteError = true;
      });
      return;
    }
    final total = parsed.hosts.length;
    setState(() {
      scanning = true;
      stopRequested = false;
      scanDone = 0;
      scanTotal = total;
      devices = [];
      noteError = false;
      note = total == 1
          ? '正在檢查 ${parsed.hosts.single.address} 的 ONVIF 服務…'
          : '正在掃描 $total 個位址的 ONVIF 服務…';
    });
    try {
      final found = await scanForCameras(
        parsed,
        cancelled: () => stopRequested,
        onProgress: (done, _) {
          if (mounted) setState(() => scanDone = done);
        },
      );
      if (!mounted) return;
      setState(() {
        devices = found;
        if (found.length == 1) endpoint.text = found.single.toString();
        noteError = found.isEmpty;
        final prefix = stopRequested ? '已停止，' : '';
        note = found.isEmpty
            ? '$prefix沒有找到 ONVIF 服務。請確認 IP、攝影機已啟用 ONVIF，或在位址後加上連接埠（例如 :8899）。'
            : found.length == 1
            ? '$prefix找到 1 台攝影機，已填入裝置服務網址。'
            : '$prefix找到 ${found.length} 台攝影機，請選擇一台。';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          note = '掃描失敗。請檢查區域網路權限後再試。';
          noteError = true;
        });
      }
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  Future<void> discover() async {
    setState(() {
      busy = true;
      note = '正在尋找同一區網內的 ONVIF 攝影機…';
      noteError = false;
      devices = [];
    });
    try {
      final found = await discoverCameras();
      if (!mounted) return;
      setState(() {
        devices = found;
        noteError = found.isEmpty;
        note = found.isEmpty
            ? '沒有收到回應。請確認區域網路權限、Wi-Fi 與 ONVIF 設定，或手動輸入位址。'
            : '找到 ${found.length} 個服務，請選擇你的攝影機。';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          note = '無法探索。請檢查區域網路權限，或手動新增。';
          noteError = true;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> prepare() async {
    setState(() {
      busy = true;
      note = null;
    });
    String? validation;
    try {
      List<Uri> streams;
      if (password.text.isNotEmpty && user.text.isEmpty) {
        validation = '請填寫帳號。';
        return;
      }
      if (manual) {
        try {
          streams = [
            streamAddress(main.text),
            if (sub.text.trim().isNotEmpty) streamAddress(sub.text),
          ];
        } on FormatException catch (e) {
          validation = e.message;
          return;
        }
      } else {
        final uri = Uri.tryParse(endpoint.text.trim());
        if (uri == null ||
            uri.host.isEmpty ||
            !{'http', 'https'}.contains(uri.scheme) ||
            uri.userInfo.isNotEmpty) {
          validation = '請先選擇探索結果，或輸入完整的 ONVIF 裝置服務網址。';
          return;
        }
        streams = await resolveStreams(uri, user.text, password.text);
      }
      if (!mounted) return;
      final primary = withoutLogin(streams.first);
      setState(
        () => preview = (
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          name: name.text.trim().isEmpty ? primary.host : name.text.trim(),
          main: primary,
          sub: streams.length < 2 ? null : withoutLogin(streams[1]),
          user: user.text,
          password: user.text.isEmpty ? '' : password.text,
        ),
      );
    } catch (_) {
      validation = '未能取得影像設定。請確認 ONVIF 已啟用、位址與專用帳密正確，或改用手動 RTSP。';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          note = validation;
          noteError = true;
        });
      }
    }
  }

  Widget field(
    TextEditingController ctrl,
    String label, {
    String? hint,
    IconData? icon,
    bool secret = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextField(
      controller: ctrl,
      obscureText: secret,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: icon == null ? null : Icon(icon, size: 18),
      ),
    ),
  );

  Widget section(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Text(
      title,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final previewing = preview != null;
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      actionsPadding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
      title: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              previewing ? Icons.visibility_outlined : Icons.videocam_outlined,
              color: scheme.onPrimaryContainer,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(previewing ? '確認攝影機預覽' : '新增攝影機'),
                const SizedBox(height: 2),
                Text(
                  previewing
                      ? '畫面正常後再加入觀看清單。'
                      : '透過 ONVIF 自動取得串流，或直接輸入 RTSP 網址。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: previewing
            ? ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: SizedBox(
                    height: 310,
                    child: MonitorWall(
                      cameras: [preview!],
                      allowFocusAudio: false,
                    ),
                  ),
                ),
              )
            : SingleChildScrollView(
                child: AbsorbPointer(
                  absorbing: busy,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: false,
                            icon: Icon(Icons.travel_explore, size: 18),
                            label: Text('ONVIF 探索'),
                          ),
                          ButtonSegment(
                            value: true,
                            icon: Icon(Icons.link, size: 18),
                            label: Text('手動 RTSP'),
                          ),
                        ],
                        selected: {manual},
                        onSelectionChanged: (v) => setState(() {
                          manual = v.first;
                          note = null;
                        }),
                      ),
                      section(context, '連線來源'),
                      if (!manual) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: target,
                                  enabled: !scanning,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: (_) => scanRange(),
                                  decoration: const InputDecoration(
                                    labelText: 'IP 或網段',
                                    hintText: '192.168.1.101 或 192.168.1.0/24',
                                    helperText:
                                        '單一 IP 可加連接埠，例如 192.168.1.101:8899',
                                    prefixIcon: Icon(
                                      Icons.lan_outlined,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                height: 48,
                                child: scanning
                                    ? OutlinedButton.icon(
                                        onPressed: stopRequested
                                            ? null
                                            : scanRange,
                                        icon: const Icon(
                                          Icons.stop_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('停止'),
                                      )
                                    : FilledButton.icon(
                                        onPressed: scanRange,
                                        icon: const Icon(Icons.radar, size: 18),
                                        label: const Text('掃描'),
                                      ),
                              ),
                            ],
                          ),
                        ),
                        if (scanning)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: LinearProgressIndicator(
                                    value: scanTotal == 0
                                        ? null
                                        : scanDone / scanTotal,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  '已掃描 $scanDone / $scanTotal',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: TextButton.icon(
                              onPressed: scanning ? null : discover,
                              icon: const Icon(Icons.travel_explore, size: 18),
                              label: const Text('或自動探索同網段設備（WS-Discovery）'),
                            ),
                          ),
                        ),
                        if (devices.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final d in devices)
                                  ChoiceChip(
                                    avatar: const Icon(
                                      Icons.videocam_outlined,
                                      size: 16,
                                    ),
                                    label: Text(d.authority),
                                    selected: endpoint.text == d.toString(),
                                    onSelected: (_) => setState(() {
                                      endpoint.text = d.toString();
                                      note = null;
                                    }),
                                  ),
                              ],
                            ),
                          ),
                        field(
                          endpoint,
                          'ONVIF 裝置服務網址',
                          hint: 'http://192.168.1.10/onvif/device_service',
                          icon: Icons.dns_outlined,
                        ),
                      ] else ...[
                        field(
                          main,
                          '主串流網址',
                          hint: 'rtsp://192.168.1.10:554/…',
                          icon: Icons.hd_outlined,
                        ),
                        field(sub, '低解析度子串流（選填）', icon: Icons.sd_outlined),
                      ],
                      section(context, '顯示與登入'),
                      field(name, '顯示名稱（選填）', icon: Icons.label_outline),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: field(
                              user,
                              '帳號（如需要）',
                              icon: Icons.person_outline,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: field(
                              password,
                              '密碼',
                              secret: true,
                              icon: Icons.lock_outline,
                            ),
                          ),
                        ],
                      ),
                      if (note != null) _Notice(text: note!, error: noteError),
                      if (busy)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: LinearProgressIndicator(
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        if (previewing)
          OutlinedButton(
            onPressed: () => setState(() => preview = null),
            child: const Text('返回修改'),
          ),
        FilledButton.icon(
          onPressed: busy || scanning
              ? null
              : previewing
              ? () => Navigator.pop(context, preview)
              : prepare,
          icon: Icon(
            previewing ? Icons.check : Icons.play_arrow_rounded,
            size: 18,
          ),
          label: Text(previewing ? '加入觀看清單' : '預覽'),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.error});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = error ? scheme.onErrorContainer : scheme.onPrimaryContainer;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: error ? scheme.errorContainer : scheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            error ? Icons.error_outline : Icons.info_outline,
            size: 18,
            color: fg,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: fg, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
