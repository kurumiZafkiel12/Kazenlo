import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Switch;
import 'package:flutter_test/flutter_test.dart';
import 'package:kazenlo/app_model.dart';
import 'package:kazenlo/main.dart';
import 'package:kazenlo/core_process.dart';

void main() {
  final bundle = Platform.environment['KAZENLO_TEST_BUNDLE'];

  testWidgets('100 log lines per second do not notify the application tree', (
    tester,
  ) async {
    late AppModel model;
    await tester.runAsync(() async {
      final folder = await Directory.systemTemp.createTemp('kazenlo-logs-');
      model = await AppModel.load(
        bundledDirectory: bundle,
        profileDirectory: folder,
      );
      addTearDown(() async {
        model.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await folder.delete(recursive: true);
      });
    });
    var updates = 0;
    model.addListener(() => updates++);
    model.logsVisible = true;
    for (var i = 0; i < 100; i++) {
      model.core.log(LogSource.stdout, 'line $i');
      await tester.pump(const Duration(milliseconds: 10));
    }
    final visible = model.logRevision.value;
    expect(visible, inInclusiveRange(5, 7));
    model.logsVisible = false;
    for (var i = 0; i < 100; i++) {
      model.core.log(LogSource.stdout, 'hidden $i');
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(model.logRevision.value, visible);
    expect(updates, 0);
    expect(identical(model.history, model.history), isTrue);
    debugPrint('100 lines/s: visible=$visible, hidden=0, root=$updates');
  }, skip: !Platform.isWindows || bundle == null);

  testWidgets('inactive rules and elevated import fallback remain accessible', (
    tester,
  ) async {
    late AppModel model;
    await tester.runAsync(() async {
      final folder = await Directory.systemTemp.createTemp(
        'kazenlo-diagnostics-',
      );
      model = await AppModel.load(
        bundledDirectory: bundle,
        profileDirectory: folder,
      );
      model.ruleWarning = '4 条规则未生效：GEOSITE×3、AND×1';
      model.dropReady = false;
      addTearDown(() async {
        model.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await folder.delete(recursive: true);
      });
    });
    await tester.pumpWidget(Kazenlo(model, initialPage: Destination.config));
    expect(find.textContaining('4 条规则未生效'), findsOneWidget);
    expect(find.textContaining('请使用文件选择器'), findsOneWidget);
    expect(find.text('导入本地 YAML / TOML'), findsOneWidget);
    await tester.tap(find.text('查看详情'));
    await tester.pumpAndSettle();
    expect(find.text('复制结果'), findsOneWidget);
  }, skip: !Platform.isWindows || bundle == null);

  testWidgets('zero capture routes display a warning', (tester) async {
    late AppModel model;
    await tester.runAsync(() async {
      final folder = await Directory.systemTemp.createTemp('kazenlo-zero-');
      model = await AppModel.load(
        bundledDirectory: bundle,
        profileDirectory: folder,
      );
      model.core.phase = CorePhase.running;
      model.core.tunDevice = 'AvenRoute';
      addTearDown(() async {
        model.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await folder.delete(recursive: true);
      });
    });
    await tester.pumpWidget(Kazenlo(model));
    expect(find.textContaining('未接管任何网段'), findsOneWidget);
  }, skip: !Platform.isWindows || bundle == null);

  testWidgets(
    'overview and navigation fit wide, compact, and high-DPI layouts',
    skip: bundle == null,
    (tester) async {
      late Directory temporary;
      late AppModel model;
      await tester.runAsync(() async {
        temporary = await Directory.systemTemp.createTemp('kazenlo-ui-');
        model = await AppModel.load(
          bundledDirectory: bundle,
          profileDirectory: temporary,
        );
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          await model.core.stop();
          model.dispose();
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await temporary.delete(recursive: true);
        });
      });

      // 1280x800 @ 1.0x (wide command strip)
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(Kazenlo(model));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (Platform.isLinux) {
        expect(find.text('系统代理'), findsOneWidget);
        expect(find.text('TUN 网卡（实验）'), findsOneWidget);
        expect(find.text('桌面代理状态').hitTestable(), findsOneWidget);
        if (!model.supportsSystemProxy) {
          expect(find.textContaining('当前桌面无法使用自动设置'), findsOneWidget);
        }
        final tunSwitch = find.descendant(
          of: find.byKey(const ValueKey('tun-switch')),
          matching: find.byType(Switch),
        );
        await tester.ensureVisible(tunSwitch);
        expect(tunSwitch.hitTestable(), findsOneWidget);
        // Do not request real system authorization in a layout test.
        if (!model.supportsTun) {
          await tester.tap(tunSwitch);
          await tester.pumpAndSettle();
          expect(find.textContaining('Linux TUN 启动失败'), findsWidgets);
          expect(tester.widget<Switch>(tunSwitch).value, isFalse);
        }
        await tester.ensureVisible(find.text('启动内核'));
        await tester.pumpAndSettle();
      }

      // The overview's configuration action should open the actual editor page.
      expect(find.text('启动内核').hitTestable(), findsOneWidget);
      final manageConfig = find.text('管理配置');
      await tester.ensureVisible(manageConfig);
      await tester.pumpAndSettle();
      await tester.tap(manageConfig);
      await tester.pumpAndSettle();
      expect(find.text('校验并应用'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('workspace-proxies')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('内核已停止').hitTestable(), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('workspace-logs')));
      await tester.pumpAndSettle();
      expect(find.text('暂停跟随').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('workspace-overview')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(680, 500);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The overview keeps its scroll position across navigation and resize.
      final startCore = find.text('启动内核');
      await Scrollable.ensureVisible(tester.element(startCore), alignment: 0.5);
      await tester.pumpAndSettle();
      expect(startCore.hitTestable(), findsOneWidget);

      // 520x680 @ 2.0x (narrow viewport)
      tester.view.physicalSize = const Size(520, 680);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(Kazenlo(model));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
