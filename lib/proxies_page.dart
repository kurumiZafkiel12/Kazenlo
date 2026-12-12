import 'package:material_ui/material_ui.dart';

import 'app_model.dart';
import 'clash_api.dart';
import 'core_process.dart';
import 'main.dart' show Destination;
import 'theme.dart';

class ProxiesPage extends StatefulWidget {
  const ProxiesPage(this.model, this.visit, {super.key});
  final AppModel model;
  final void Function(Destination) visit;

  @override
  State<ProxiesPage> createState() => _ProxiesPageState();
}

class _ProxiesPageState extends State<ProxiesPage> {
  String? _selectedGroup;
  final _search = TextEditingController();
  bool _refreshing = false;
  bool _selecting = false;

  AppModel get model => widget.model;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    try {
      await model.refreshRuntimeState();
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _select(String group, String member) async {
    setState(() => _selecting = true);
    try {
      await model.selectProxy(group, member);
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final groups = model.running ? model.proxyGroups : const <ProxyNodeInfo>[];
    final group = groups.isEmpty
        ? null
        : groups.firstWhere(
            (group) => group.name == _selectedGroup,
            orElse: () => groups.first,
          );
    final query = _search.text.trim().toLowerCase();
    final members =
        group?.all
            .where(
              (name) => query.isEmpty || name.toLowerCase().contains(query),
            )
            .toList(growable: false) ??
        const <String>[];
    final ready = model.running && !model.busy;
    final proxyMessage = model.proxyMessage;
    final applyFailure = model.applyFailure;
    final selectable = ready && !_selecting && !_refreshing;

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 940
            ? 3
            : constraints.maxWidth >= 510
            ? 2
            : 1;
        return CustomScrollView(
          key: const PageStorageKey('proxies'),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PageTitle(
                    '代理',
                    indexLabel: '02 / ROUTE',
                    detail: '浏览策略组、切换节点并查看延迟。',
                  ),
                  if (applyFailure != null) ...[
                    const SizedBox(height: Desk.gap),
                    Notice(
                      title: '配置或内核错误',
                      message: applyFailure,
                      isError: true,
                    ),
                  ],
                  if (proxyMessage != null && proxyMessage != applyFailure) ...[
                    const SizedBox(height: Desk.gap),
                    Notice(
                      title: '代理操作',
                      message: proxyMessage,
                      isError:
                          proxyMessage.startsWith('切换节点失败') ||
                          proxyMessage.startsWith('切换模式失败'),
                    ),
                  ],
                  const SizedBox(height: 20),
                  if (group == null)
                    _empty()
                  else
                    Panel(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Semantics(
                              label: '策略组',
                              child: DropdownButton<String>(
                                isExpanded: true,
                                menuMaxHeight: 420,
                                value: group.name,
                                items: [
                                  for (final item in groups)
                                    DropdownMenuItem(
                                      value: item.name,
                                      child: Text(
                                        item.name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (value) => setState(() {
                                  _selectedGroup = value;
                                  _search.clear();
                                }),
                              ),
                            ),
                            Text(
                              '${group.type} · 当前：${group.now ?? "未选择"}',
                              style: text.bodySmall,
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                SizedBox(
                                  width: 280,
                                  child: TextField(
                                    controller: _search,
                                    decoration: InputDecoration(
                                      labelText: '筛选节点',
                                      prefixIcon: const Icon(
                                        Icons.search,
                                        size: 19,
                                      ),
                                      suffixIcon: _search.text.isEmpty
                                          ? null
                                          : IconButton(
                                              tooltip: '清除筛选',
                                              onPressed: () =>
                                                  setState(_search.clear),
                                              icon: const Icon(
                                                Icons.close,
                                                size: 18,
                                              ),
                                            ),
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                FilledButton.icon(
                                  onPressed: selectable && !model.testingDelays
                                      ? () => model.testGroupDelays(group.name)
                                      : null,
                                  icon: const Icon(
                                    Icons.bolt_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    model.testingDelays ? '测速中…' : '测速',
                                  ),
                                ),
                                _refreshButton(),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (group != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      '节点 · ${members.length} / ${group.all.length}',
                      style: text.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (members.isEmpty)
                      const Notice(title: '没有匹配节点', message: '请尝试其他关键词或清除筛选。'),
                  ],
                ],
              ),
            ),
            if (group != null)
              SliverList.builder(
                itemCount: (members.length + columns - 1) ~/ columns,
                itemBuilder: (context, row) => Padding(
                  padding: const EdgeInsets.only(bottom: Desk.gap),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var col = 0; col < columns; col++) ...[
                        if (col > 0) const SizedBox(width: Desk.gap),
                        Expanded(
                          child: row * columns + col < members.length
                              ? _node(
                                  group,
                                  members[row * columns + col],
                                  selectable,
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: Desk.group)),
          ],
        );
      },
    );
  }

  Widget _refreshButton() => OutlinedButton.icon(
    onPressed: model.running && !model.busy && !_refreshing && !_selecting
        ? _refresh
        : null,
    icon: const Icon(Icons.refresh_rounded, size: 18),
    label: Text(_refreshing ? '刷新中…' : '刷新'),
  );

  Widget _empty() {
    final phase = model.core.phase;
    return Notice(
      title: model.running ? '暂无策略组' : '内核${phase.label}',
      message: model.running
          ? '尚未从「${model.applied.name}」获取到策略组。可刷新状态，或检查配置是否包含策略组。'
          : '启动内核后即可查看当前配置的策略组。也可先前往配置页导入订阅或文件。',
      actions: [
        TextButton.icon(
          onPressed: () => widget.visit(Destination.config),
          icon: const Icon(Icons.layers_outlined, size: 18),
          label: const Text('前往配置页'),
        ),
        if (model.running)
          _refreshButton()
        else if (!model.core.hasProcess &&
            phase != CorePhase.starting &&
            phase != CorePhase.stopping)
          FilledButton.icon(
            onPressed: model.busy ? null : model.toggleCore,
            icon: const Icon(Icons.play_arrow_rounded, size: 19),
            label: Text(phase == CorePhase.failed ? '重试启动' : '启动内核'),
          ),
      ],
    );
  }

  Widget _node(ProxyNodeInfo group, String member, bool selectable) =>
      _NodeCard(
        name: member,
        type: _prettyType(model.proxies[member]?.type ?? 'Node'),
        selected: group.now == member,
        delayMs: model.liveDelays[member] ?? model.proxies[member]?.delayMs,
        delayError: model.liveDelayErrors[member],
        onTap: selectable && group.now != member
            ? () => _select(group.name, member)
            : null,
      );

  static String _prettyType(String raw) {
    switch (raw.toLowerCase()) {
      case 'ss':
      case 'shadowsocks':
        return 'Shadowsocks';
      case 'vless':
        return 'Vless';
      case 'vmess':
        return 'VMess';
      case 'trojan':
        return 'Trojan';
      case 'hysteria2':
      case 'hy2':
        return 'Hysteria2';
      case 'tuic':
        return 'TUIC';
      case 'wireguard':
      case 'wg':
        return 'WireGuard';
      default:
        return raw;
    }
  }
}

class _NodeCard extends StatelessWidget {
  const _NodeCard({
    required this.name,
    required this.type,
    required this.selected,
    required this.delayMs,
    required this.delayError,
    required this.onTap,
  });

  final String name;
  final String type;
  final bool selected;
  final int? delayMs;
  final String? delayError;
  final VoidCallback? onTap;

  static String _shortError(String? err) {
    if (err == null || err.isEmpty) return '失败';
    final lower = err.toLowerCase();
    final timedOut = lower.contains('timeout') || lower.contains('timed out');
    if (lower.startsWith('resolving')) return timedOut ? '解析超时' : '解析失败';
    if (lower.startsWith('connecting')) return timedOut ? '连接超时' : '连接失败';
    if (lower.startsWith('tls handshake')) return timedOut ? '握手超时' : '握手失败';
    if (lower.startsWith('anytls auth')) return timedOut ? '认证超时' : '认证失败';
    if (lower.contains('timeout') || lower.contains('timed out')) {
      if (lower.contains('opening proxy connection')) return '连接超时';
      if (lower.contains('negotiating tls')) return '目标握手超时';
      if (lower.contains('http probe')) return '探测发送超时';
      if (lower.contains('http response')) return '目标响应超时';
      return '超时';
    }
    if (lower.contains('peer rejected session') ||
        lower.contains('auth') ||
        lower.contains('unauthorized') ||
        lower.contains('password')) {
      return '认证失败';
    }
    if (lower.contains('tls') ||
        lower.contains('cert') ||
        lower.contains('handshake') ||
        lower.contains('quic')) {
      return '握手失败';
    }
    if (lower.contains('dns') || lower.contains('resolve')) return 'DNS失败';
    if (lower.contains('refused') || lower.contains('unreachable')) {
      return '连接拒绝';
    }
    if (lower.contains('status') || lower.contains('non-http')) return '响应异常';
    if (lower.contains('unsupported')) return '未支持';
    return '失败';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Desk.of(context);
    final theme = Theme.of(context).textTheme;
    final delayText = delayMs == null
        ? '未测速'
        : delayMs! < 0
        ? _shortError(delayError)
        : '$delayMs ms';
    final delayColor = delayMs == null
        ? colors.muted
        : delayMs! < 0
        ? colors.bad
        : delayMs! < 250
        ? colors.good
        : colors.warn;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Desk.radius),
      side: BorderSide(color: selected ? colors.accent : colors.line),
    );
    final card = Semantics(
      selected: selected,
      child: Material(
        color: selected ? colors.selection : colors.panel,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.check_circle, size: 18, color: colors.accent),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    Text(type, style: theme.bodySmall),
                    Text(
                      delayText,
                      style: Desk.mono.copyWith(
                        fontSize: 12.5,
                        color: delayColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Tooltip(
      message: delayMs != null && delayMs! < 0 && delayError != null
          ? '$name\n$delayError'
          : name,
      child: card,
    );
  }
}
