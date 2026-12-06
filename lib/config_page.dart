import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'app_model.dart';
import 'config.dart';
import 'native.dart';
import 'theme.dart';

class ConfigPage extends StatefulWidget {
  const ConfigPage(this.model, {super.key});
  final AppModel model;

  @override
  State<ConfigPage> createState() => _ConfigPageState();
}

class _ConfigPageState extends State<ConfigPage> {
  static const _maxConfigBytes = 8 * 1024 * 1024;
  late final TextEditingController _raw;
  RuleTable? _table;
  ParsedConfig? _yamlSummary;
  var _source = true;
  var _editorGeneration = 0;
  String? _fileMessage;

  AppModel get model => widget.model;

  @override
  void initState() {
    super.initState();
    _raw = TextEditingController(text: model.draft.text);
    _syncParsed(model.draft.text);
  }

  @override
  void didUpdateWidget(covariant ConfigPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_raw.text != model.draft.text) {
      _raw.text = model.draft.text;
      _syncParsed(model.draft.text);
    }
  }

  void _syncParsed(String text) {
    _table = RuleTable.editable(model.native, text);
    if (_table != null) {
      _yamlSummary = null;
      _source = false;
    } else {
      try {
        final parsed = ParsedConfig.fromMap(model.native.parse(text));
        _yamlSummary = parsed.isYaml ? parsed : null;
      } catch (_) {
        _yamlSummary = null;
      }
      _source = true;
    }
  }

  @override
  void dispose() {
    _raw.dispose();
    super.dispose();
  }

  Future<bool> _discardConfirmed() async {
    if (!model.dirty) return true;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('替换当前草稿？'),
            content: const Text('当前草稿有未保存的更改。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('保留草稿'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('替换'),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _replace(Profile profile) {
    model.replace(profile);
    _raw.text = profile.text;
    setState(() {
      _syncParsed(profile.text);
      _editorGeneration++;
      _fileMessage = null;
    });
  }

  Future<void> _exampleYaml() async {
    if (await _discardConfirmed() && mounted) _replace(model.exampleYaml);
  }

  Future<void> _exampleToml() async {
    if (await _discardConfirmed() && mounted) _replace(model.exampleToml);
  }

  Future<void> _import() async {
    try {
      final path = await NativeCore.chooseFile();
      if (path == null || !mounted) return;
      final input = File(path);
      if (await input.length() > _maxConfigBytes) {
        throw const FormatException('配置文件大小不能超过 8 MiB。');
      }
      final source = utf8.decode(await input.readAsBytes());
      if (mounted && await _discardConfirmed() && mounted) {
        _replace(Profile(p.basename(path), source));
      }
    } catch (error) {
      if (mounted) setState(() => _fileMessage = '导入失败。$error');
    }
  }

  Future<void> _export() async {
    final candidate = model.draft;
    final defaultName = candidate.name.endsWith('.yaml') ||
            candidate.name.endsWith('.yml') ||
            candidate.name.endsWith('.toml')
        ? candidate.name
        : candidate.isYaml
        ? 'kazenlo.yaml'
        : 'kazenlo.toml';
    try {
      final target = await NativeCore.chooseFile(saveAs: defaultName);
      if (target == null) return;
      await File(target).writeAsString(candidate.text, flush: true);
      if (mounted) setState(() => _fileMessage = '已导出 $target');
    } catch (error) {
      if (mounted) setState(() => _fileMessage = '导出失败。$error');
    }
  }

  void _editTable() {
    final text = _table!.toToml();
    _raw.text = text;
    model.edit(text);
    setState(() => _fileMessage = null);
  }

  void _selectSource(bool value) {
    if (value == _source) return;
    setState(() {
      if (!value && _table == null) {
        _table = RuleTable.editable(model.native, _raw.text);
        if (_table == null) {
          _fileMessage = 'Mihomo YAML 配置请在原文视图编辑（或在「节点」页进行图形化管理）。';
          return;
        }
        _editorGeneration++;
      }
      _fileMessage = null;
      _source = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final colors = Desk.of(context);
    final config = _table;
    final summary = _yamlSummary;
    final notice = _fileMessage ?? model.configurationMessage;
    final error =
        notice != null && (notice.contains('失败') || notice.contains('无法'));

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: Desk.group),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageTitle('配置'),
          const SizedBox(height: 19),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: model.busy ? null : _exampleYaml,
                child: const Text('新建 Mihomo YAML'),
              ),
              OutlinedButton(
                onPressed: model.busy ? null : _exampleToml,
                child: const Text('新建 TOML'),
              ),
              OutlinedButton.icon(
                onPressed: model.busy ? null : _import,
                icon: const Icon(Icons.file_open_outlined, size: 17),
                label: const Text('导入 YAML / TOML'),
              ),
              OutlinedButton(
                onPressed: model.busy ? null : _export,
                child: const Text('导出配置'),
              ),
              OutlinedButton(
                onPressed: model.busy || !model.dirty ? null : model.save,
                child: const Text('保存'),
              ),
              FilledButton(
                onPressed: model.busy || !model.unapplied ? null : model.apply,
                child: const Text('校验并应用'),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Semantics(
            liveRegion: true,
            child: Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                Text('草稿  ${model.draft.name}', style: theme.bodySmall),
                Text(
                  model.dirty ? '未保存' : '已保存',
                  style: theme.bodySmall?.copyWith(
                    color: model.dirty ? colors.warn : colors.muted,
                  ),
                ),
                Text(
                  model.unapplied ? '未应用 · 当前 ${model.applied.name}' : '已应用',
                  style: theme.bodySmall?.copyWith(
                    color: model.unapplied ? colors.warn : colors.muted,
                  ),
                ),
              ],
            ),
          ),
          if (notice != null) ...[
            const SizedBox(height: 9),
            Semantics(
              liveRegion: true,
              child: SelectableText(
                notice,
                style: theme.bodySmall?.copyWith(
                  color: error ? colors.bad : colors.ink,
                ),
              ),
            ),
          ],
          if (summary != null) ...[
            const SizedBox(height: 14),
            Panel(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Wrap(
                  spacing: 18,
                  runSpacing: 6,
                  children: [
                    Text('格式：Mihomo YAML', style: theme.bodySmall),
                    Text('Mixed 端口：${summary.mixedPort}', style: theme.bodySmall),
                    Text('模式：${summary.mode}', style: theme.bodySmall),
                    Text('节点：${summary.proxyCount}', style: theme.bodySmall),
                    Text('策略组：${summary.groupCount}', style: theme.bodySmall),
                    Text('规则：${summary.ruleCount}', style: theme.bodySmall),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('TOML 规则表格')),
                ButtonSegment(value: true, label: Text('YAML / TOML 原文')),
              ],
              selected: {_source},
              showSelectedIcon: false,
              onSelectionChanged: model.busy
                  ? null
                  : (values) => _selectSource(values.single),
            ),
          ),
          const SizedBox(height: 14),
          if (_source) ...[
            TextField(
              controller: _raw,
              readOnly: model.busy,
              onChanged: (text) {
                _table = null;
                _fileMessage = null;
                try {
                  final parsed = ParsedConfig.fromMap(model.native.parse(text));
                  _yamlSummary = parsed.isYaml ? parsed : null;
                } catch (_) {
                  _yamlSummary = null;
                }
                model.edit(text);
              },
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: '配置原文（支持 Mihomo YAML 与 Legacy TOML）',
                alignLabelWithHint: true,
              ),
              style: Desk.mono,
              minLines: 16,
              maxLines: 22,
            ),
          ] else if (config != null) ...[
            KeyedSubtree(
              key: ValueKey(_editorGeneration),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth >= 650
                          ? (constraints.maxWidth - 24) / 3
                          : constraints.maxWidth >= 420
                          ? (constraints.maxWidth - 12) / 2
                          : constraints.maxWidth;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 13,
                        children: [
                          SizedBox(
                            width: width,
                            child: TextFormField(
                              initialValue: config.socks,
                              readOnly: model.busy,
                              style: Desk.mono,
                              decoration: const InputDecoration(
                                labelText: 'SOCKS5 监听地址',
                              ),
                              onChanged: (value) {
                                config.socks = value;
                                _editTable();
                              },
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: TextFormField(
                              initialValue: config.http,
                              readOnly: model.busy,
                              style: Desk.mono,
                              decoration: const InputDecoration(
                                labelText: 'HTTP CONNECT 监听地址',
                              ),
                              onChanged: (value) {
                                config.http = value;
                                _editTable();
                              },
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _Dropdown(
                              label: '默认动作',
                              value: config.action,
                              choices: actionLabels,
                              changed: model.busy
                                  ? null
                                  : (value) {
                                      config.action = value;
                                      _editTable();
                                    },
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 14,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text('分流规则', style: theme.titleMedium),
                          ),
                          Text('从上到下匹配，第一条命中的规则生效。', style: theme.bodySmall),
                        ],
                      ),
                      OutlinedButton.icon(
                        onPressed: model.busy
                            ? null
                            : () {
                                config.rules.add(
                                  Rule(
                                    'domain_suffix',
                                    'example.invalid',
                                    'reject',
                                  ),
                                );
                                _editTable();
                              },
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('添加规则'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  _ruleTable(config),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _ruleTable(RuleTable config) {
    final theme = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 550;
        return Panel(
          child: Column(
            children: [
              if (!compact) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 127,
                        child: Text('匹配方式', style: theme.bodySmall),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text('匹配值', style: theme.bodySmall)),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 112,
                        child: Text('动作', style: theme.bodySmall),
                      ),
                      const SizedBox(width: 119),
                    ],
                  ),
                ),
                const Divider(),
              ],
              if (config.rules.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('没有分流规则，将使用默认动作。'),
                ),
              for (final (index, rule) in config.rules.indexed)
                _RuleRow(
                  key: ObjectKey(rule),
                  rule: rule,
                  number: index + 1,
                  busy: model.busy,
                  compact: compact,
                  edited: _editTable,
                  up: index == 0 ? null : () => _move(config, index, -1),
                  down: index + 1 == config.rules.length
                      ? null
                      : () => _move(config, index, 1),
                  delete: () {
                    config.rules.removeAt(index);
                    _editTable();
                  },
                  divider: index + 1 < config.rules.length,
                ),
            ],
          ),
        );
      },
    );
  }

  void _move(RuleTable config, int index, int step) {
    final rule = config.rules.removeAt(index);
    config.rules.insert(index + step, rule);
    _editTable();
  }
}

class _Dropdown extends StatelessWidget {
  const _Dropdown({
    required this.label,
    required this.value,
    required this.choices,
    required this.changed,
    this.showLabel = true,
  });
  final String label;
  final String value;
  final Map<String, String> choices;
  final bool showLabel;
  final ValueChanged<String>? changed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: showLabel ? null : label,
    child: DropdownButtonFormField<String>(
      initialValue: value,
      style: Theme.of(context).textTheme.bodyMedium,
      isExpanded: true,
      isDense: true,
      decoration: InputDecoration(labelText: showLabel ? label : null),
      items: [
        for (final entry in choices.entries)
          DropdownMenuItem(
            value: entry.key,
            child: Text(entry.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: changed == null
          ? null
          : (value) {
              if (value != null) changed!(value);
            },
    ),
  );
}

class _RuleRow extends StatelessWidget {
  const _RuleRow({
    required this.rule,
    required this.number,
    required this.busy,
    required this.compact,
    required this.edited,
    required this.up,
    required this.down,
    required this.delete,
    required this.divider,
    super.key,
  });
  final Rule rule;
  final int number;
  final bool busy, compact, divider;
  final VoidCallback edited, delete;
  final VoidCallback? up, down;

  @override
  Widget build(BuildContext context) {
    final match = _Dropdown(
      label: '第 $number 条规则的匹配方式',
      showLabel: false,
      value: rule.match,
      choices: matchLabels,
      changed: busy
          ? null
          : (value) {
              rule.match = value;
              edited();
            },
    );
    final value = Semantics(
      label: '第 $number 条规则的匹配值',
      child: TextFormField(
        initialValue: rule.value,
        readOnly: busy,
        style: Desk.mono,
        decoration: InputDecoration(
          hintText: rule.match == 'ip_cidr' ? '192.0.2.0/24' : 'example.com',
        ),
        onChanged: (value) {
          rule.value = value;
          edited();
        },
      ),
    );
    final action = _Dropdown(
      label: '第 $number 条规则的动作',
      showLabel: false,
      value: rule.action,
      choices: actionLabels,
      changed: busy
          ? null
          : (value) {
              rule.action = value;
              edited();
            },
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '上移第 $number 条',
          icon: const Icon(Icons.arrow_upward, size: 17),
          onPressed: busy ? null : up,
        ),
        IconButton(
          tooltip: '下移第 $number 条',
          icon: const Icon(Icons.arrow_downward, size: 17),
          onPressed: busy ? null : down,
        ),
        IconButton(
          tooltip: '删除第 $number 条',
          icon: const Icon(Icons.delete_outline, size: 17),
          onPressed: busy ? null : delete,
        ),
      ],
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: compact
              ? Column(
                  children: [
                    value,
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: match),
                        const SizedBox(width: 6),
                        Expanded(child: action),
                        controls,
                      ],
                    ),
                  ],
                )
              : Row(
                  children: [
                    SizedBox(width: 127, child: match),
                    const SizedBox(width: 10),
                    Expanded(child: value),
                    const SizedBox(width: 10),
                    SizedBox(width: 112, child: action),
                    const SizedBox(width: 5),
                    controls,
                  ],
                ),
        ),
        if (divider) const Divider(),
      ],
    );
  }
}
