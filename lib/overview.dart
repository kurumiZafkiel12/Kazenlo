import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_model.dart';
import 'core_process.dart';
import 'main.dart' show Destination;
import 'theme.dart';
import 'visuals.dart';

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
    final text = Theme.of(context).textTheme;
    final statusColor = switch (core.phase) {
      CorePhase.running => colors.good,
      CorePhase.starting || CorePhase.stopping => colors.warn,
      CorePhase.failed => colors.bad,
      CorePhase.stopped => colors.muted,
    };
    final moving =
        core.phase == CorePhase.starting || core.phase == CorePhase.stopping;
    final action = switch (core.phase) {
      CorePhase.starting => '正在启动…',
      CorePhase.stopping => '正在停止…',
      _ when core.hasProcess => '停止内核',
      CorePhase.failed => '重试启动',
      _ => '启动内核',
    };
    final causes = {?core.error, ?model.applyFailure};
    final endpoints = [
      if (Platform.isLinux) ...[
        if (model.manualHttpProxy case final address?)
          _Endpoint('HTTP', address),
        if (model.manualSocksProxy case final address?)
          _Endpoint('SOCKS5', address),
      ] else ...[
        if (core.mixed != null) _Endpoint('Mixed (SOCKS5 + HTTP)', core.mixed),
        if (core.socks != null) _Endpoint('SOCKS5', core.socks),
        if (core.http != null) _Endpoint('HTTP CONNECT', core.http),
      ],
      if (core.apiUrl != null) _Endpoint('Clash Control API', core.apiUrl),
    ];

    final compact = WorkspaceVisuals.of(context)?.compact ?? false;
    final connection = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Column(
            children: [
              Text('内核状态', style: text.bodySmall),
              Text(
                core.phase.label,
                textAlign: TextAlign.center,
                style: text.headlineSmall?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: compact ? 8 : 13),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: Size(compact ? 132 : 152, compact ? 40 : 48),
            shape: const StadiumBorder(),
          ),
          onPressed: model.busy || moving ? null : model.toggleCore,
          icon: Icon(
            core.hasProcess ? Icons.stop_rounded : Icons.power_settings_new,
          ),
          label: Text(action),
        ),
      ],
    );
    final routing = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text('路由与系统接入', style: text.titleMedium),
        ),
        _routing(context),
      ],
    );
    final profile = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: '已应用配置  ·  '),
              TextSpan(
                text: model.applied.name,
                style: Desk.mono.copyWith(color: colors.ink),
              ),
              if (model.unapplied)
                TextSpan(
                  text: '  ·  有未应用的草稿',
                  style: TextStyle(color: colors.warn),
                ),
            ],
          ),
          style: text.bodySmall,
        ),
        TextButton.icon(
          onPressed: () => visit(Destination.config),
          icon: const Icon(Icons.layers_outlined, size: 17),
          label: const Text('管理配置'),
        ),
      ],
    );
    return ListView(
      key: const PageStorageKey('overview'),
      padding: const EdgeInsets.only(bottom: Desk.group),
      children: [
        const PageTitle(
          '概览',
          indexLabel: '01 / OPERATE',
          detail: '管理内核、当前配置与本地代理入口。',
        ),
        if (model.portableTest)
          const Notice(
            title: '未签名测试版 · 手动代理',
            message: '启动后将下方监听地址填入浏览器或应用的代理设置。此版不修改系统代理，不启用 TUN 或内核更新。',
          ),
        SizedBox(height: compact ? 10 : 18),
        Panel(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              compact ? 12 : 20,
              compact ? 12 : 20,
              compact ? 12 : 20,
              6,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (constraints.maxWidth >= 810) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ExcludeSemantics(
                              child: Text(
                                'AVENROUTE\nCONTROL',
                                style: Desk.kicker.copyWith(
                                  color: colors.muted,
                                  height: 1.6,
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: 188, child: connection),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 14),
                            child: routing,
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    connection,
                    const SizedBox(height: 12),
                    routing,
                  ],
                  const SizedBox(height: 12),
                  const Divider(),
                  profile,
                ],
              ),
            ),
          ),
        ),
        if (causes.isNotEmpty) ...[
          const SizedBox(height: Desk.gap),
          Notice(
            title: '内核或配置错误',
            message: causes.join('\n\n'),
            isError: true,
            actions: [
              TextButton(
                onPressed: () => visit(Destination.config),
                child: const Text('打开配置'),
              ),
              TextButton(
                onPressed: () => visit(Destination.logs),
                child: const Text('查看日志'),
              ),
            ],
          ),
        ],
        if (Platform.isLinux) ...[
          const SizedBox(height: Desk.gap),
          _linuxProxyStatus(),
        ],
        const SizedBox(height: Desk.gap),
        Panel(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 640 ? 4 : 2;
                final width = constraints.maxWidth / columns;
                final metrics = [
                  (
                    '累计上传',
                    _formatBytes(model.traffic.uploadTotal),
                    Icons.arrow_upward,
                  ),
                  (
                    '累计下载',
                    _formatBytes(model.traffic.downloadTotal),
                    Icons.arrow_downward,
                  ),
                  (
                    '活跃连接',
                    '${model.traffic.activeConnections}',
                    Icons.swap_horiz,
                  ),
                  ('已加载策略组', '${model.proxyGroups.length}', Icons.hub_outlined),
                ];
                return Wrap(
                  runSpacing: 6,
                  children: [
                    for (final (label, value, icon) in metrics)
                      SizedBox(
                        width: width,
                        child: Row(
                          children: [
                            Icon(icon, size: 16, color: colors.accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(label, style: text.bodySmall),
                                  Text(
                                    model.running ? value : '—',
                                    style: Desk.mono,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: Desk.group),
        _Section(
          '监听入口',
          child: endpoints.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '暂无监听地址。内核启动后，可在此查看并复制地址。',
                    style: text.bodySmall,
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < endpoints.length; i++) ...[
                      if (i > 0) const Divider(),
                      endpoints[i],
                    ],
                  ],
                ),
        ),
        const SizedBox(height: Desk.group),
        _Section(
          '内核更新',
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('AvenRoute v${model.version}', style: Desk.mono),
                    if (model.supportsCoreUpdates || Platform.isAndroid)
                      OutlinedButton.icon(
                        onPressed: model.checking || model.busy
                            ? null
                            : model.checkUpdates,
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('检查更新'),
                      ),
                    if (model.supportsCoreUpdates && model.update != null)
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
                  child: Text(model.updateMessage, style: text.bodySmall),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _linuxProxyStatus() {
    final active = model.linuxSystemProxyReadback;
    final title = switch (active) {
      true => '桌面代理已指向 Kazenlo',
      false => '桌面代理未指向 Kazenlo',
      null when model.running => '未能确认桌面代理指向 Kazenlo',
      _ => '桌面代理状态',
    };
    final notice = model.systemProxyNotice;
    return Semantics(
      liveRegion: true,
      child: Notice(
        title: title,
        message: [
          ?notice,
          if (model.running && active != true)
            '内核运行不代表流量经过 Kazenlo。请开启系统代理，或在应用中手动填入下方的监听地址。'
          else if (!model.running)
            '启动内核后，可使用 GNOME/Zorin 系统代理或手动设置应用代理。',
          if (!model.supportsSystemProxy)
            '当前桌面无法使用自动设置；仍可手动使用本地 HTTP 或 SOCKS5 代理。',
          '部分应用可能不遵循系统代理；桌面代理不会接管所有流量。',
        ].join('\n'),
        isError: notice != null || (model.running && active != true),
        actions: [
          if (model.systemProxyRestorePending &&
              (!model.wantSystemProxy || active != true))
            TextButton(
              onPressed: model.busy ? null : () => model.setSystemProxy(false),
              child: const Text('重试恢复桌面代理'),
            ),
        ],
      ),
    );
  }

  Widget _routing(BuildContext context) {
    final message = model.proxyMessage;
    final canChangeMode =
        !model.busy &&
        (!Platform.isLinux || (model.running && model.core.apiUrl != null));
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'rule', label: Text('规则')),
                ButtonSegment(value: 'global', label: Text('全局')),
                ButtonSegment(value: 'direct', label: Text('直连')),
              ],
              selected: {model.routeMode},
              showSelectedIcon: false,
              onSelectionChanged: canChangeMode
                  ? (values) => unawaited(model.setRouteMode(values.single))
                  : null,
            ),
          ),
          if (message != null && message.startsWith('切换模式失败')) ...[
            const SizedBox(height: 8),
            Notice(title: '路由模式', message: message, isError: true),
          ],
          const SizedBox(height: 8),
          if (Platform.isLinux || model.supportsSystemProxy)
            Wrap(
              spacing: 16,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _OptionSwitch(
                  label: Platform.isAndroid ? 'VPN 代理' : '系统代理',
                  value:
                      model.systemProxy &&
                      (!Platform.isLinux || model.wantSystemProxy),
                  onChanged:
                      !model.supportsSystemProxy ||
                          model.busy ||
                          (model.systemProxyRestorePending &&
                              (!model.wantSystemProxy || !model.systemProxy))
                      ? null
                      : model.setSystemProxy,
                ),
                if (Platform.isLinux || model.supportsTun)
                  Tooltip(
                    message: Platform.isLinux
                        ? (model.supportsTun
                              ? '需要系统授权才能启用 TUN 网卡。'
                              : '当前安装不支持 Linux TUN，点击可查看原因。')
                        : '通过 YAML 配置接管指定 IPv4 或 IPv6 网段。',
                    child: _OptionSwitch(
                      key: const ValueKey('tun-switch'),
                      label: Platform.isWindows ? 'TUN 网卡' : 'TUN 网卡（实验）',
                      value: model.tunEnabled,
                      onChanged: model.busy ? null : model.setTunMode,
                    ),
                  ),
              ],
            ),
          if (model.staleRoutes && !model.tunEnabled)
            TextButton(
              onPressed: model.busy ? null : model.recoverTun,
              child: Text(
                model.routeWarning == '记录损坏'
                    ? 'TUN 记录损坏，强制清理记录（保留无法核实的路由）'
                    : '${model.routeWarning ?? "检测到可能残留的 TUN 路由"}，清理已登记的路由',
              ),
            ),
          if (Platform.isWindows && model.tunEnabled)
            Text(
              model.tunStatus,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: (model.core.tunRouteCount ?? 0) == 0
                    ? Desk.of(context).warn
                    : null,
              ),
            ),
          if (Platform.isLinux &&
              message != null &&
              message.startsWith('Linux TUN 启动失败：')) ...[
            const SizedBox(height: 8),
            Notice(title: 'TUN 网卡', message: message, isError: true),
          ],
          if (Platform.isLinux && (!model.running || model.core.apiUrl == null))
            Text(
              '切换路由模式需要正在运行且启用了控制 API 的 YAML 配置。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, {required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      ),
      const SizedBox(height: 9),
      Panel(child: child),
    ],
  );
}

class _OptionSwitch extends StatelessWidget {
  const _OptionSwitch({
    super.key,
    required this.label,
    required this.value,
    this.onChanged,
  });
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(label),
        Switch(value: value, onChanged: onChanged),
      ],
    ),
  );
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
