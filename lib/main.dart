import 'dart:async';
import 'package:flutter/services.dart' show MethodChannel, MethodCall;
import 'dart:io';
import 'dart:ui' show AppExitResponse, FramePhase;

import 'package:flutter/scheduler.dart' show FrameTiming, SchedulerBinding;
import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';

import 'app_model.dart';
import 'config_page.dart';
import 'logs_page.dart';
import 'overview.dart';
import 'proxies_page.dart';
import 'theme.dart';
import 'visuals.dart';

Future<void> main([List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (Platform.isWindows && args.contains('--readonly')) {
      final manifest = File(
        p.join(p.dirname(Platform.resolvedExecutable), 'kernel-manifest.json'),
      );
      String details = '未找到随包清单。';
      if (await manifest.exists() && await manifest.length() <= 65536) {
        details = await manifest.readAsString();
      }
      runApp(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: Desk.theme(Brightness.light),
          darkTheme: Desk.theme(Brightness.dark),
          home: Scaffold(
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(32),
                children: [
                  const Text(
                    'Kazenlo  /  概览',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 24),
                  const Notice(
                    title: '只读模式',
                    message:
                        r'当前位置无法安全提权，或管理员授权已取消。请将正式签名的完整安装包放在仅管理员可写的 C:\Program Files\Kazenlo，重新启动并授权。',
                  ),
                  const SizedBox(height: 20),
                  const Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      FilledButton(onPressed: null, child: Text('启动内核')),
                      OutlinedButton(onPressed: null, child: Text('TUN')),
                      OutlinedButton(onPressed: null, child: Text('系统代理')),
                      OutlinedButton(onPressed: null, child: Text('内核更新')),
                    ],
                  ),
                  const SizedBox(height: 28),
                  const Text('随包清单（未验证）'),
                  const SizedBox(height: 12),
                  SelectableText(
                    details,
                    style: const TextStyle(fontFamily: 'Consolas'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      return;
    }
    final model = await AppModel.load();
    if (Platform.isWindows || Platform.isLinux) {
      AppLifecycleListener(
        onExitRequested: () async {
          try {
            await model.shutdown();
          } catch (error, stack) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stack,
                context: ErrorDescription('while shutting down Kazenlo'),
              ),
            );
          }
          return AppExitResponse.exit;
        },
      );
    }
    final capture = _Capture.fromEnvironment();
    final preferenceFile = File(p.join(model.data.path, 'visual-effects'));
    final preference = await _readPreference(preferenceFile);
    runApp(
      Kazenlo(
        model,
        lowCapacity:
            capture == null &&
            (Platform.isWindows || await detectLowCapacity()),
        preference: capture == null ? preference : VisualPreference.full,
        onPreferenceChanged: capture == null
            ? (value) => _savePreference(model, preferenceFile, value)
            : null,
        initialPage: capture?.page ?? Destination.overview,
        themeOverride: capture?.theme,
      ),
    );
    if (capture != null) {
      await WidgetsBinding.instance.endOfFrame;
      stderr.writeln(
        'Kazenlo capture ready: ${capture.theme.name}/${capture.page.name}',
      );
    }
    if (Platform.isLinux && Platform.environment['KAZENLO_CI_SMOKE'] == '1') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        stderr.writeln('Kazenlo desktop ready');
      });
    }
    if (capture == null) model.startUpdates();
  } catch (error, stack) {
    if (Platform.isLinux) {
      stderr.writeln('Kazenlo initialization failed: $error\n$stack');
    }
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: Desk.theme(Brightness.light),
        darkTheme: Desk.theme(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Notice(
                  title: 'Kazenlo 初始化失败',
                  message: '$error',
                  isError: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<VisualPreference> _readPreference(File file) async {
  try {
    final value = (await file.readAsString()).trim();
    return VisualPreference.values.byName(value);
  } on FileSystemException {
    return VisualPreference.auto;
  } on ArgumentError {
    return VisualPreference.auto;
  }
}

void _savePreference(AppModel model, File file, VisualPreference value) {
  // User-triggered, tiny write; separate from AppModel settings and operations.
  final temporary = File('${file.path}.$pid.tmp');
  try {
    if (Platform.isLinux) {
      model.native.writePrivateFile(temporary.path, value.name);
    } else {
      temporary.writeAsStringSync(value.name, flush: true);
    }
    temporary.renameSync(file.path);
  } on Exception catch (error) {
    debugPrint('Could not save visual preference: $error');
  } finally {
    try {
      if (temporary.existsSync()) temporary.deleteSync();
    } on FileSystemException {
      // A stale temporary preference does not affect the saved value.
    }
  }
}

// CI launches the installed binary with a fresh profile. Only the initial
// route and appearance are overridden; all four pages use the normal model.
class _Capture {
  const _Capture(this.page, this.theme);
  final Destination page;
  final ThemeMode theme;

  static _Capture? fromEnvironment() {
    final env = Platform.environment;
    if (!Platform.isLinux || env['KAZENLO_CI_CAPTURE'] != '1') return null;
    final page = Destination.values.byName(env['KAZENLO_CAPTURE_PAGE'] ?? '');
    final theme = ThemeMode.values.byName(env['KAZENLO_CAPTURE_THEME'] ?? '');
    if (theme == ThemeMode.system) {
      throw ArgumentError('Capture needs light or dark');
    }
    return _Capture(page, theme);
  }
}

class Kazenlo extends StatelessWidget {
  const Kazenlo(
    this.model, {
    super.key,
    this.lowCapacity = false,
    this.preference = VisualPreference.auto,
    this.onPreferenceChanged,
    this.initialPage = Destination.overview,
    this.themeOverride,
  });
  final AppModel model;
  final bool lowCapacity;
  final VisualPreference preference;
  final ValueChanged<VisualPreference>? onPreferenceChanged;
  final Destination initialPage;
  final ThemeMode? themeOverride;

  static final _lightTheme = Desk.theme(Brightness.light);
  static final _darkTheme = Desk.theme(Brightness.dark);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => MaterialApp(
      title: 'Kazenlo',
      debugShowCheckedModeBanner: false,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: themeOverride ?? model.theme,
      themeAnimationDuration: Duration.zero,
      home: Shell(
        model,
        lowCapacity: lowCapacity,
        preference: preference,
        onPreferenceChanged: onPreferenceChanged,
        initialPage: initialPage,
      ),
    ),
  );
}

enum Destination {
  overview('概览', Icons.space_dashboard_outlined),
  proxies('代理', Icons.hub_outlined),
  config('配置', Icons.layers_outlined),
  logs('日志', Icons.subject_rounded);

  const Destination(this.label, this.icon);
  final String label;
  final IconData icon;
}

class Shell extends StatefulWidget {
  const Shell(
    this.model, {
    required this.lowCapacity,
    required this.preference,
    required this.onPreferenceChanged,
    required this.initialPage,
    super.key,
  });
  final AppModel model;
  final bool lowCapacity;
  final VisualPreference preference;
  final ValueChanged<VisualPreference>? onPreferenceChanged;
  final Destination initialPage;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  late Destination destination = widget.initialPage;
  late VisualPreference _preference = widget.preference;
  final _budget = FrameBudget();
  bool _underPressure = false;
  bool _canBlur = false;
  int _budgetUs = 16667;

  bool get _constrained => widget.lowCapacity || _underPressure;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) _drops.setMethodCallHandler(_onDrop);
    WidgetsBinding.instance.addObserver(this);
    if (!widget.lowCapacity) {
      SchedulerBinding.instance.addTimingsCallback(_onTimings);
    }
    _updateRuntimePolling();
  }

  static const _drops = MethodChannel('kazenlo/drop');
  bool _asking = false;
  Future<void> _onDrop(MethodCall call) async {
    if (call.method != 'onDrop' ||
        _asking ||
        widget.model.busy ||
        call.arguments is! String) {
      return;
    }
    final path = call.arguments as String;
    if (!RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(path) ||
        !const [
          '.yaml',
          '.yml',
          '.toml',
        ].contains(p.extension(path).toLowerCase())) {
      return;
    }
    _asking = true;
    try {
      final accept = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('导入配置'),
          content: Text('确认导入以下本地文件？当前未保存的编辑将被替换。\n$path'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('导入'),
            ),
          ],
        ),
      );
      if (!mounted || accept != true) return;
      await widget.model.importLocalFile(File(path));
      if (mounted) visit(Destination.config);
    } finally {
      _asking = false;
    }
  }

  @override
  void dispose() {
    if (Platform.isWindows) _drops.setMethodCallHandler(null);
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _updateRuntimePolling() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    widget.model.logsVisible =
        destination == Destination.logs &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
    widget.model.setRuntimePolling(
      (destination == Destination.overview ||
              destination == Destination.proxies) &&
          (lifecycle == null || lifecycle == AppLifecycleState.resumed),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _updateRuntimePolling();

  @override
  void didHaveMemoryPressure() {
    if (!_underPressure) setState(() => _underPressure = true);
  }

  void _onTimings(List<FrameTiming> timings) {
    if (_preference != VisualPreference.auto || !_canBlur || _constrained) {
      return;
    }
    for (final timing in timings) {
      if (_budget.record(
        timestampUs: timing.timestampInMicroseconds(FramePhase.vsyncStart),
        workUs: timing.totalSpan.inMicroseconds,
        budgetUs: _budgetUs,
      )) {
        setState(() => _underPressure = true);
        break;
      }
    }
  }

  void _chooseEffects(VisualPreference value) {
    if (value == _preference) return;
    setState(() {
      _preference = value;
      _budget.reset();
    });
    widget.onPreferenceChanged?.call(value);
  }

  void visit(Destination value) {
    if (value == destination) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => destination = value);
    _updateRuntimePolling();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 720 || constraints.maxHeight < 540;
      final effects = _preference.useGlass(constrained: _constrained);
      final reduced = MediaQuery.disableAnimationsOf(context);
      final refreshRate = View.of(context).display.refreshRate;
      _budgetUs = (1000000 / (refreshRate > 0 ? refreshRate : 60)).round();
      final nextCanBlur = effects && !compact && !reduced;
      if (!nextCanBlur && _canBlur) _budget.reset();
      _canBlur = nextCanBlur;
      final inset = constraints.maxWidth < 500 ? 10.0 : (compact ? 14.0 : 24.0);
      return WorkspaceVisuals(
        glass: effects && !reduced,
        compact: compact,
        child: Scaffold(
          body: SafeArea(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const RepaintBoundary(child: WorkspaceBackdrop()),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: Desk.commandMaxWidth,
                    ),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        inset,
                        compact ? 8 : 16,
                        inset,
                        0,
                      ),
                      child: FocusTraversalGroup(
                        child: Column(
                          children: [
                            if (widget.model.ruleWarning
                                case final String warning)
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      warning,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Desk.of(context).warn,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => visit(Destination.logs),
                                    child: const Text('查看详情'),
                                  ),
                                ],
                              ),
                            if (widget.model.accountChanged)
                              const Text(
                                '当前以其他管理员账户运行，系统代理与配置将写入该账户。已禁用自动代理写入。',
                              ),
                            _commandStrip(
                              context,
                              constraints.maxWidth,
                              compact,
                            ),
                            SizedBox(height: compact ? 10 : 24),
                            Expanded(
                              child: IndexedStack(
                                index: destination.index,
                                sizing: StackFit.expand,
                                children: [
                                  for (final page in Destination.values)
                                    ExcludeFocus(
                                      excluding: page != destination,
                                      child: ExcludeSemantics(
                                        excluding: page != destination,
                                        child: switch (page) {
                                          Destination.overview => Overview(
                                            widget.model,
                                            visit,
                                          ),
                                          Destination.proxies => ProxiesPage(
                                            widget.model,
                                            visit,
                                          ),
                                          Destination.config => ConfigPage(
                                            widget.model,
                                            visit,
                                          ),
                                          Destination.logs => ListenableBuilder(
                                            listenable:
                                                widget.model.logRevision,
                                            builder: (context, _) => LogsPage(
                                              widget.model,
                                              active: destination == page,
                                            ),
                                          ),
                                        },
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _commandStrip(BuildContext context, double width, bool compact) {
    final colors = Desk.of(context);
    final showBrand = width >= 820;
    final showIcons = width >= 580;
    return CommandGlass(
      child: SizedBox(
        height: compact ? 48 : Desk.commandHeight,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: width >= 500 ? 8 : 2),
          child: Row(
            children: [
              if (showBrand)
                Expanded(
                  child: Row(
                    children: [
                      const SizedBox(width: 8),
                      Image.asset('assets/app_icon.png', width: 26, height: 26),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          'Kazenlo',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.ink,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (!showBrand) const Spacer(),
              Flexible(
                flex: showBrand ? 3 : 20,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final page in Destination.values)
                        Semantics(
                          selected: destination == page,
                          child: TextButton(
                            key: ValueKey('workspace-${page.name}'),
                            onPressed: () => visit(page),
                            style: TextButton.styleFrom(
                              minimumSize: Size(width >= 500 ? 60 : 38, 40),
                              padding: EdgeInsets.symmetric(
                                horizontal: width >= 500 ? 12 : 5,
                              ),
                              backgroundColor: destination == page
                                  ? colors.selection
                                  : null,
                              foregroundColor: destination == page
                                  ? colors.accent
                                  : colors.ink,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (showIcons) ...[
                                  Icon(page.icon, size: 17),
                                  const SizedBox(width: 7),
                                ],
                                Text(page.label),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                flex: showBrand ? 1 : 0,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    PopupMenuButton<ThemeMode>(
                      tooltip: '外观主题',
                      icon: const Icon(Icons.contrast_outlined, size: 19),
                      padding: EdgeInsets.zero,
                      enabled: !widget.model.busy,
                      initialValue: widget.model.theme,
                      onSelected: (value) =>
                          unawaited(widget.model.setTheme(value)),
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: ThemeMode.system,
                          child: Text('跟随系统'),
                        ),
                        PopupMenuItem(
                          value: ThemeMode.light,
                          child: Text('浅色'),
                        ),
                        PopupMenuItem(value: ThemeMode.dark, child: Text('深色')),
                      ],
                    ),
                    PopupMenuButton<VisualPreference>(
                      tooltip:
                          '视觉效果 · ${_preference == VisualPreference.auto && _constrained ? '自动简化' : _preference.label}',
                      icon: Icon(
                        _preference.useGlass(constrained: _constrained)
                            ? Icons.blur_on
                            : Icons.blur_off,
                        size: 19,
                      ),
                      padding: EdgeInsets.zero,
                      initialValue: _preference,
                      onSelected: _chooseEffects,
                      itemBuilder: (context) => [
                        for (final value in VisualPreference.values)
                          PopupMenuItem(value: value, child: Text(value.label)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
