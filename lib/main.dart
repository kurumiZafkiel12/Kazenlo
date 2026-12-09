import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';

import 'app_model.dart';
import 'config_page.dart';
import 'logs_page.dart';
import 'overview.dart';
import 'proxies_page.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final model = await AppModel.load();
    if (Platform.isLinux) {
      AppLifecycleListener(
        onExitRequested: () async {
          try {
            await model.shutdown();
          } catch (error, stack) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stack,
                context: ErrorDescription('while stopping the Kazenlo core'),
              ),
            );
          }
          return AppExitResponse.exit;
        },
      );
    }
    runApp(Kazenlo(model));
    if (Platform.isLinux && Platform.environment['KAZENLO_CI_SMOKE'] == '1') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        stderr.writeln('Kazenlo desktop ready');
      });
    }
    model.startUpdates();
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

class Kazenlo extends StatelessWidget {
  const Kazenlo(this.model, {super.key});
  final AppModel model;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => MaterialApp(
      title: 'Kazenlo',
      debugShowCheckedModeBanner: false,
      theme: Desk.theme(Brightness.light),
      darkTheme: Desk.theme(Brightness.dark),
      themeMode: model.theme,
      themeAnimationDuration: Duration.zero,
      home: Shell(model),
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
  const Shell(this.model, {super.key});
  final AppModel model;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  Destination destination = Destination.overview;
  final _contentKey = GlobalKey();

  void visit(Destination value) => setState(() => destination = value);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final mobile = Platform.isAndroid
          ? constraints.maxWidth < 600
          : constraints.maxWidth < 500;
      final wide = constraints.maxWidth >= 840;
      final minimal = constraints.maxWidth < 530;
      final colors = Desk.of(context);
      final inset = wide
          ? 36.0
          : minimal
          ? 14.0
          : 22.0;
      final pages = IndexedStack(
        index: destination.index,
        children: [
          for (final page in Destination.values)
            ExcludeFocus(
              excluding: page != destination,
              child: ExcludeSemantics(
                excluding: page != destination,
                child: switch (page) {
                  Destination.overview => Overview(widget.model, visit),
                  Destination.proxies => ProxiesPage(widget.model, visit),
                  Destination.config => ConfigPage(widget.model, visit),
                  Destination.logs => LogsPage(
                    widget.model,
                    active: destination == page,
                  ),
                },
              ),
            ),
        ],
      );

      // Keep active editors and search fields mounted across layout changes.
      final content = SizedBox.expand(key: _contentKey, child: pages);

      final themeButton = PopupMenuButton<ThemeMode>(
        tooltip: (wide && !mobile) ? '' : '外观主题',
        enabled: !widget.model.busy,
        initialValue: widget.model.theme,
        onSelected: (value) => unawaited(widget.model.setTheme(value)),
        itemBuilder: (context) => const [
          PopupMenuItem(value: ThemeMode.system, child: Text('跟随系统')),
          PopupMenuItem(value: ThemeMode.light, child: Text('浅色')),
          PopupMenuItem(value: ThemeMode.dark, child: Text('深色')),
        ],
        icon: (wide && !mobile)
            ? null
            : const Icon(Icons.contrast_outlined, size: 20),
        child: (wide && !mobile)
            ? const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                child: Row(
                  children: [
                    Icon(Icons.contrast_outlined, size: 18),
                    SizedBox(width: 10),
                    Flexible(child: Text('外观主题')),
                  ],
                ),
              )
            : null,
      );

      if (mobile) {
        return Scaffold(
          appBar: AppBar(
            backgroundColor: colors.rail,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            titleSpacing: 16,
            title: Row(
              children: [
                Image.asset(
                  'assets/app_icon.png',
                  width: 24,
                  height: 24,
                  filterQuality: FilterQuality.high,
                ),
                const SizedBox(width: 8),
                Text(
                  'Kazenlo',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: colors.ink,
                    letterSpacing: -.35,
                  ),
                ),
              ],
            ),
            actions: [themeButton, const SizedBox(width: 4)],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Container(height: 1, color: colors.line),
            ),
          ),
          body: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(inset, 14, inset, 0),
              child: content,
            ),
          ),
          bottomNavigationBar: NavigationBar(
            backgroundColor: colors.rail,
            indicatorColor: colors.selection,
            selectedIndex: destination.index,
            onDestinationSelected: (i) => visit(Destination.values[i]),
            destinations: [
              for (final page in Destination.values)
                NavigationDestination(icon: Icon(page.icon), label: page.label),
            ],
          ),
        );
      }

      return Scaffold(
        body: FocusTraversalGroup(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: wide ? 216 : 60,
                decoration: BoxDecoration(
                  color: colors.rail,
                  border: Border(right: BorderSide(color: colors.line)),
                ),
                padding: EdgeInsets.fromLTRB(
                  wide ? 16 : 8,
                  20,
                  wide ? 16 : 8,
                  12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(left: wide ? 6 : 0, bottom: 27),
                      child: Row(
                        mainAxisAlignment: wide
                            ? MainAxisAlignment.start
                            : MainAxisAlignment.center,
                        children: [
                          Image.asset(
                            'assets/app_icon.png',
                            width: 28,
                            height: 28,
                            filterQuality: FilterQuality.high,
                          ),
                          if (wide) ...[
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'Kazenlo',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w700,
                                  color: colors.ink,
                                  letterSpacing: -.45,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (wide)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 0, 9),
                        child: Text(
                          '工作区',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final page in Destination.values)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 5),
                                child: Semantics(
                                  selected: destination == page,
                                  child: Tooltip(
                                    message: wide ? '' : page.label,
                                    child: TextButton(
                                      onPressed: () => visit(page),
                                      style: TextButton.styleFrom(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: wide ? 12 : 0,
                                        ),
                                        foregroundColor: destination == page
                                            ? colors.accent
                                            : colors.ink,
                                        backgroundColor: destination == page
                                            ? colors.selection
                                            : null,
                                        alignment: wide
                                            ? Alignment.centerLeft
                                            : Alignment.center,
                                      ),
                                      child: wide
                                          ? Row(
                                              children: [
                                                Icon(page.icon, size: 19),
                                                const SizedBox(width: 11),
                                                Flexible(
                                                  child: Text(page.label),
                                                ),
                                              ],
                                            )
                                          : Icon(
                                              page.icon,
                                              size: 20,
                                              semanticLabel: page.label,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(),
                    const SizedBox(height: 7),
                    themeButton,
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1340),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        inset,
                        wide ? 29 : 19,
                        inset,
                        0,
                      ),
                      child: content,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
