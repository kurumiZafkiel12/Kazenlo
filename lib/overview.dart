import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_model.dart';
import 'core_process.dart';
import 'main.dart' show Destination;
import 'theme.dart';

class Overview extends StatelessWidget {
  const Overview(this.model, this.visit, {super.key});
  final AppModel model;
  final void Function(Destination) visit;

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final core = model.core;
    final colors = Desk.of(context);
    final theme = Theme.of(context).textTheme;
    final statusColor = switch (core.phase) {
      CorePhase.running => colors.good,
      CorePhase.starting || CorePhase.stopping => colors.warn,
      CorePhase.failed => colors.bad,
      CorePhase.stopped => colors.muted,
    };
    final cause = model.applyFailure ?? core.error;
    final action = core.hasProcess
        ? '停止'
        : core.phase == CorePhase.failed
        ? '重试启动'
        : '启动';

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: Desk.group),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageTitle('概览'),
          const SizedBox(height: Desk.group),
          Panel(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final status = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('内核状态', style: theme.bodySmall),
                      const SizedBox(height: 5),
                      Semantics(
                        liveRegion: true,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Icon(
                                  core.phase == CorePhase.failed
                                      ? Icons.error_outline
                                      : Icons.circle,
                                  size: core.phase == CorePhase.failed
                                      ? 17
                                      : 10,
                                  color: statusColor,
                                ),
                              ),
                              TextSpan(text: '  ${core.phase.label}'),
                            ],
                          ),
                          style: theme.titleMedium?.copyWith(
                            color: statusColor,
                          ),
                        ),
                      ),
                    ],
                  );
                  final profile = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('当前配置', style: theme.bodySmall),
                      const SizedBox(height: 5),
                      Text(
                        model.applied.name,
                        style: theme.titleMedium,
                        softWrap: true,
                      ),
                    ],
                  );
                  final button = FilledButton.icon(
                    onPressed: model.busy ? null : model.toggleCore,
                    icon: Icon(
                      core.hasProcess
                          ? Icons.stop_rounded
                          : Icons.play_arrow_rounded,
                      size: 20,
                    ),
                    label: Text(action),
                  );
                  final header = constraints.maxWidth >= 470
                      ? Row(
                          children: [
                            SizedBox(width: 140, child: status),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: profile,
                              ),
                            ),
                            button,
                          ],
                        )
                      : Wrap(
                          spacing: 20,
                          runSpacing: 14,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [status, profile, button],
                        );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: 16),
                      const Divider(),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 16,
                        runSpacing: 12,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(value: 'rule', label: Text('规则')),
                                ButtonSegment(
                                  value: 'global',
                                  label: Text('全局'),
                                ),
                                ButtonSegment(
                                  value: 'direct',
                                  label: Text('直连'),
                                ),
                              ],
                              selected: {model.routeMode},
                              showSelectedIcon: false,
                              onSelectionChanged: model.busy
                                  ? null
                                  : (values) => unawaited(
                                      model.setRouteMode(values.single),
                                    ),
                            ),
                          ),
                          Wrap(
                            spacing: 16,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text('系统代理', style: theme.bodyMedium),
                                  Switch(
                                    value: model.systemProxy,
                                    onChanged: model.busy
                                        ? null
                                        : (val) => unawaited(
                                            model.setSystemProxy(val),
                                          ),
                                  ),
                                ],
                              ),
                              Tooltip(
                                message:
                                    '实验功能：当前仅转发 IPv4 UDP 流量，需同目录放置 wintun.dll 并以管理员身份运行。',
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text('TUN 网卡（实验）', style: theme.bodyMedium),
                                    Switch(
                                      value: model.tunEnabled,
                                      onChanged: model.busy
                                          ? null
                                          : (val) => unawaited(
                                              model.setTunMode(val),
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (cause != null) ...[
                        const SizedBox(height: 14),
                        const Divider(),
                        const SizedBox(height: 13),
                        Semantics(
                          liveRegion: true,
                          child: SelectableText(
                            cause,
                            style: theme.bodyMedium?.copyWith(
                              color: colors.bad,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          children: [
                            TextButton.icon(
                              onPressed: () => visit(Destination.config),
                              icon: const Icon(Icons.tune, size: 16),
                              label: const Text('打开配置'),
                            ),
                            TextButton.icon(
                              onPressed: () => visit(Destination.logs),
                              icon: const Icon(Icons.subject, size: 16),
                              label: const Text('查看日志'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _StatChip(
                label: '累计上传',
                value: _formatBytes(model.traffic.uploadTotal),
              ),
              _StatChip(
                label: '累计下载',
                value: _formatBytes(model.traffic.downloadTotal),
              ),
              _StatChip(
                label: '活跃连接',
                value: '${model.traffic.activeConnections}',
              ),
              _StatChip(
                label: '已加载策略组',
                value: '${model.proxyGroups.length}',
              ),
            ],
          ),
          const SizedBox(height: Desk.group),
          Semantics(
            header: true,
            child: Text('监听入口', style: theme.titleMedium),
          ),
          const SizedBox(height: 11),
          Panel(
            child: Column(
              children: [
                if (core.mixed != null || (core.socks == null && core.http == null)) ...[
                  _Endpoint('Mixed (SOCKS5 + HTTP)', core.mixed),
                  if (core.socks != null || core.http != null || core.apiUrl != null)
                    const Divider(),
                ],
                if (core.socks != null) ...[
                  _Endpoint('SOCKS5', core.socks),
                  if (core.http != null || core.apiUrl != null) const Divider(),
                ],
                if (core.http != null) ...[
                  _Endpoint('HTTP CONNECT', core.http),
                  if (core.apiUrl != null) const Divider(),
                ],
                if (core.apiUrl != null)
                  _Endpoint('Clash Control API', core.apiUrl),
              ],
            ),
          ),
          const SizedBox(height: Desk.group),
          Semantics(
            header: true,
            child: Text('内核更新', style: theme.titleMedium),
          ),
          const SizedBox(height: 11),
          const Divider(),
          const SizedBox(height: 13),
          Wrap(
            spacing: 18,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('AvenRoute v${model.version}', style: Desk.mono),
              OutlinedButton.icon(
                onPressed: model.checking || model.busy
                    ? null
                    : model.checkUpdates,
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('检查更新'),
              ),
              if (model.update != null)
                FilledButton(
                  onPressed: model.busy || model.checking
                      ? null
                      : model.installUpdate,
                  child: const Text('安装已下载版本'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(model.updateMessage, style: theme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Panel(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: SizedBox(
          width: 130,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.bodySmall),
              const SizedBox(height: 4),
              Text(value, style: Desk.mono.copyWith(fontSize: 16)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Endpoint extends StatefulWidget {
  const _Endpoint(this.label, this.address);
  final String label;
  final String? address;

  @override
  State<_Endpoint> createState() => _EndpointState();
}

class _EndpointState extends State<_Endpoint> {
  Timer? _timer;
  String? _feedback;

  @override
  void didUpdateWidget(covariant _Endpoint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.address != widget.address) {
      _timer?.cancel();
      _feedback = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    final address = widget.address;
    if (address == null) return;
    String result;
    try {
      await Clipboard.setData(ClipboardData(text: address));
      result = '已复制';
    } catch (_) {
      result = '复制失败';
    }
    if (!mounted || widget.address != address) return;
    _timer?.cancel();
    setState(() => _feedback = result);
    _timer = Timer(
      const Duration(seconds: 3),
      () => setState(() => _feedback = null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Desk.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final label = Text(
            widget.label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          );
          final value = SelectableText(
            widget.address ?? '未监听',
            style: widget.address == null
                ? Theme.of(context).textTheme.bodySmall
                : Desk.mono.copyWith(color: colors.ink),
          );
          final copy = OutlinedButton.icon(
            onPressed: widget.address == null ? null : _copy,
            icon: Icon(
              _feedback == '已复制' ? Icons.check : Icons.copy_outlined,
              size: 16,
            ),
            label: Semantics(
              liveRegion: true,
              child: Text(_feedback ?? '复制地址'),
            ),
          );
          if (constraints.maxWidth < 435) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                label,
                const SizedBox(height: 3),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [value, copy],
                ),
              ],
            );
          }
          return Row(
            children: [
              SizedBox(width: 185, child: label),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: value,
                ),
              ),
              copy,
            ],
          );
        },
      ),
    );
  }
}
