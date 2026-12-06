import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'app_model.dart';
import 'clash_api.dart';
import 'native.dart';
import 'theme.dart';

class ProxiesPage extends StatefulWidget {
  const ProxiesPage(this.model, {super.key});
  final AppModel model;

  @override
  State<ProxiesPage> createState() => _ProxiesPageState();
}

class _ProxiesPageState extends State<ProxiesPage> {
  String? _selectedGroup;

  AppModel get model => widget.model;

  Future<void> _showSubDialog() async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('从订阅链接导入'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('支持 Clash / Mihomo YAML 订阅链接，或通用 Base64 节点订阅链接。'),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                style: Desk.mono,
                decoration: const InputDecoration(
                  labelText: '订阅 URL',
                  hintText: 'https://example.com/subscribe?token=...',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ctrl.text.trim()),
            child: const Text('拉取并应用'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (url != null && url.isNotEmpty) {
      await model.importSubscriptionUrl(url, applyNow: true);
    }
  }

  Future<void> _showLinksDialog() async {
    final ctrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('粘贴节点链接或 YAML'),
        content: SizedBox(
          width: 540,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '支持多行粘贴 vless://、vmess://、trojan://、ss://、hysteria2://、tuic://、socks5://，或 Base64 订阅内容 / Mihomo YAML。',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                style: Desk.mono,
                minLines: 6,
                maxLines: 12,
                decoration: const InputDecoration(
                  labelText: '节点链接 / Base64 / YAML',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ctrl.text),
            child: const Text('导入并应用'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (raw != null && raw.trim().isNotEmpty) {
      await model.importNodes(raw, applyNow: true);
    }
  }

  Future<void> _importYamlFile() async {
    try {
      final path = await NativeCore.chooseFile();
      if (path == null || !mounted) return;
      final source = utf8.decode(await File(path).readAsBytes());
      await model.importNodes(
        source,
        profileName: p.basename(path),
        applyNow: true,
      );
    } catch (error) {
      if (mounted) {
        model.proxyMessage = '导入文件失败：$error';
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final colors = Desk.of(context);
    final groups = model.proxyGroups;
    ProxyNodeInfo? activeGroup;
    if (groups.isNotEmpty) {
      activeGroup = groups.firstWhere(
        (g) => g.name == _selectedGroup,
        orElse: () => groups.first,
      );
    }

    final errorBanner = model.applyFailure;

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: Desk.group),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const PageTitle('代理'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: model.busy ? null : _showSubDialog,
                    icon: const Icon(Icons.cloud_download_outlined, size: 17),
                    label: const Text('订阅链接导入'),
                  ),
                  OutlinedButton.icon(
                    onPressed: model.busy ? null : _showLinksDialog,
                    icon: const Icon(Icons.add_link_rounded, size: 17),
                    label: const Text('粘贴节点'),
                  ),
                  OutlinedButton.icon(
                    onPressed: model.busy ? null : _importYamlFile,
                    icon: const Icon(Icons.file_open_outlined, size: 17),
                    label: const Text('导入 YAML'),
                  ),
                  if (activeGroup != null)
                    OutlinedButton.icon(
                      onPressed: model.testingDelays
                          ? null
                          : () => model.testGroupDelays(activeGroup!.name),
                      icon: const Icon(Icons.bolt_rounded, size: 17),
                      label: Text(model.testingDelays ? '测速中…' : '测速'),
                    ),
                ],
              ),
            ],
          ),
          if (errorBanner != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.panel,
                borderRadius: BorderRadius.circular(Desk.radius),
                border: Border.all(color: colors.bad),
              ),
              child: SelectableText(
                errorBanner,
                style: theme.bodySmall?.copyWith(color: colors.bad),
              ),
            ),
          ] else if (model.proxyMessage != null) ...[
            const SizedBox(height: 10),
            SelectableText(
              model.proxyMessage!,
              style: theme.bodySmall?.copyWith(
                color: model.proxyMessage!.contains('失败')
                    ? colors.bad
                    : colors.muted,
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (!model.running)
            Panel(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('尚未导入节点或内核未启动', style: theme.titleMedium),
                    const SizedBox(height: 6),
                    Text(
                      '点击右上角「订阅链接导入」「粘贴节点」或「导入 YAML」，导入后会自动启动 AvenRoute 内核并展示策略组。',
                      style: theme.bodySmall,
                    ),
                  ],
                ),
              ),
            )
          else if (groups.isEmpty)
            Panel(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Text(
                  '当前配置（${model.applied.name}）还没有策略组。请点击上方「订阅链接导入」或「导入 YAML」导入你的机场订阅。',
                  style: theme.bodyMedium,
                ),
              ),
            )
          else ...[
            // Horizontal pill tab bar for proxy groups (like FlClash / Clash)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final g in groups) ...[
                    _GroupPill(
                      label: g.name,
                      selected: g.name == activeGroup?.name,
                      onTap: () => setState(() => _selectedGroup = g.name),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (activeGroup != null)
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final member in activeGroup.all)
                    _NodeCard(
                      name: member,
                      type: _prettyType(model.proxies[member]?.type ?? 'Node'),
                      selected: activeGroup.now == member,
                      delayMs:
                          model.liveDelays[member] ??
                          model.proxies[member]?.delayMs,
                      onTap: () => model.selectProxy(activeGroup!.name, member),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }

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

class _GroupPill extends StatelessWidget {
  const _GroupPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Desk.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xff2856ca) : colors.panel,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? const Color(0xff2856ca) : colors.line,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : colors.ink,
          ),
        ),
      ),
    );
  }
}

class _NodeCard extends StatelessWidget {
  const _NodeCard({
    required this.name,
    required this.type,
    required this.selected,
    required this.delayMs,
    required this.onTap,
  });

  final String name;
  final String type;
  final bool selected;
  final int? delayMs;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Desk.of(context);
    final theme = Theme.of(context).textTheme;
    final delayText = delayMs == null
        ? ''
        : delayMs! < 0
        ? '失败'
        : '$delayMs ms';
    final delayColor = delayMs == null
        ? colors.muted
        : delayMs! < 0
        ? colors.bad
        : delayMs! < 250
        ? colors.good
        : colors.warn;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 230,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: selected ? colors.selection : colors.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? colors.accent : colors.line,
            width: selected ? 1.5 : 1,
          ),
        ),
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
                    style: theme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.ink,
                    ),
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 18,
                    color: Color(0xff3b82f6),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(type, style: theme.bodySmall),
                if (delayText.isNotEmpty)
                  Text(
                    delayText,
                    style: Desk.mono.copyWith(fontSize: 12.5, color: delayColor),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
