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

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: Desk.group),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageTitle('节点与订阅'),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: model.busy ? null : _showSubDialog,
                icon: const Icon(Icons.cloud_download_outlined, size: 18),
                label: const Text('订阅链接导入'),
              ),
              OutlinedButton.icon(
                onPressed: model.busy ? null : _showLinksDialog,
                icon: const Icon(Icons.add_link_rounded, size: 18),
                label: const Text('粘贴节点链接'),
              ),
              OutlinedButton.icon(
                onPressed: model.busy ? null : _importYamlFile,
                icon: const Icon(Icons.file_open_outlined, size: 18),
                label: const Text('导入 YAML 文件'),
              ),
              if (model.running)
                OutlinedButton.icon(
                  onPressed: model.busy ? null : model.refreshRuntimeState,
                  icon: const Icon(Icons.refresh, size: 17),
                  label: const Text('刷新节点'),
                ),
            ],
          ),
          if (model.proxyMessage != null) ...[
            const SizedBox(height: 12),
            SelectableText(
              model.proxyMessage!,
              style: theme.bodySmall?.copyWith(
                color: model.proxyMessage!.contains('失败')
                    ? colors.bad
                    : colors.ink,
              ),
            ),
          ],
          const SizedBox(height: 22),
          if (!model.running)
            Panel(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('内核尚未运行', style: theme.titleMedium),
                    const SizedBox(height: 6),
                    Text(
                      '导入订阅或节点后会自动启动 AvenRoute 0.0.3 内核并加载策略组；你也可以直接启动当前配置。',
                      style: theme.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: model.busy ? null : model.toggleCore,
                      icon: const Icon(Icons.play_arrow_rounded, size: 19),
                      label: const Text('启动内核'),
                    ),
                  ],
                ),
              ),
            )
          else if (groups.isEmpty)
            Panel(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  model.core.apiUrl == null
                      ? '当前配置未开启 external-controller（或为旧版 TOML），请在 YAML 中配置 external-controller: 127.0.0.1:9090 或通过上方按钮导入节点。'
                      : '当前配置中没有策略组，已就绪的节点数量：${model.proxies.length}。',
                  style: theme.bodyMedium,
                ),
              ),
            )
          else
            for (final group in groups) ...[
              _GroupSection(model: model, group: group),
              const SizedBox(height: 18),
            ],
        ],
      ),
    );
  }
}

class _GroupSection extends StatelessWidget {
  const _GroupSection({required this.model, required this.group});
  final AppModel model;
  final ProxyNodeInfo group;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final colors = Desk.of(context);
    return Panel(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(group.name, style: theme.titleMedium),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.selection,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        group.type,
                        style: theme.bodySmall?.copyWith(color: colors.accent),
                      ),
                    ),
                    if (group.now != null)
                      Text('当前：${group.now}', style: theme.bodySmall),
                  ],
                ),
                OutlinedButton.icon(
                  onPressed: model.testingDelays
                      ? null
                      : () => model.testGroupDelays(group.name),
                  icon: const Icon(Icons.speed_rounded, size: 16),
                  label: Text(model.testingDelays ? '测速中…' : '全组测速'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final member in group.all)
                  _NodeCard(
                    name: member,
                    type: model.proxies[member]?.type ?? 'Node',
                    selected: group.now == member,
                    delayMs:
                        model.liveDelays[member] ??
                        model.proxies[member]?.delayMs,
                    onTap: () => model.selectProxy(group.name, member),
                  ),
              ],
            ),
          ],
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
        ? '超时'
        : '${delayMs}ms';
    final delayColor = delayMs == null
        ? colors.muted
        : delayMs! < 0
        ? colors.bad
        : delayMs! < 250
        ? colors.good
        : colors.warn;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Desk.radius),
      child: Container(
        width: 210,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? colors.selection : colors.canvas,
          borderRadius: BorderRadius.circular(Desk.radius),
          border: Border.all(
            color: selected ? colors.accent : colors.line,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyMedium?.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? colors.accent : colors.ink,
              ),
            ),
            const SizedBox(height: 5),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(type, style: theme.bodySmall),
                if (delayText.isNotEmpty)
                  Text(
                    delayText,
                    style: Desk.mono.copyWith(fontSize: 12, color: delayColor),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
