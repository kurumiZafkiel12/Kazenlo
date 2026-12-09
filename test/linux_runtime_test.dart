import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazenlo/app_model.dart';
import 'package:kazenlo/core_process.dart';
import 'package:path/path.dart' as p;

void main() {
  final bundle = Platform.environment['KAZENLO_TEST_BUNDLE'];
  test(
    'Linux bundle imports, controls and cleans up AvenRoute',
    skip: !Platform.isLinux || bundle == null
        ? 'Set KAZENLO_TEST_BUNDLE to a Linux bundle.'
        : false,
    () async {
      final data = await Directory.systemTemp.createTemp('kazenlo-linux-');
      final model = await AppModel.load(
        bundledDirectory: bundle,
        profileDirectory: data,
      );
      addTearDown(() async {
        await model.shutdown();
        model.dispose();
        await data.delete(recursive: true);
      });
      Future<int> probeLock() async {
        final result = await Process.run('python3', [
          '-c',
          'import fcntl, sys\n'
              'with open(sys.argv[1], "r+") as f:\n'
              '    try: fcntl.lockf(f, fcntl.LOCK_EX | fcntl.LOCK_NB)\n'
              '    except BlockingIOError: sys.exit(3)\n',
          p.join(data.path, 'session.lock'),
        ]);
        return result.exitCode;
      }

      expect(await probeLock(), 3, reason: 'Open profile must be locked');
      expect(model.version, '0.1.4');
      expect(model.supportsTun, isFalse);
      expect(model.supportsCoreUpdates, isFalse);
      if (!model.supportsSystemProxy) {
        await model.setSystemProxy(true);
        expect(model.systemProxyNotice, contains('当前无法使用桌面系统代理'));
        expect(model.wantSystemProxy, isFalse);
        expect(model.core.phase, CorePhase.stopped);
      }

      const source = '''
---
"mixed-port": 0
allow-lan: true
bind-address: '*'
external-controller: '0.0.0.0:0'
tun: {enable: true, auto-route: true}
proxy-groups:
  - {name: Test, type: select, proxies: [DIRECT, REJECT]}
rules: ['MATCH,Test']
''';
      final yaml = File(p.join(data.path, 'input.yaml'));
      await yaml.writeAsString(source);
      await model.importLocalFile(yaml);
      expect(model.applied.text, source);
      expect(model.running, isFalse, reason: model.applyFailure);
      await model.toggleCore();
      expect(model.running, isTrue, reason: model.applyFailure);
      expect(model.manualHttpProxy, matches(r'^127\.0\.0\.1:[1-9]\d+$'));
      expect(model.manualSocksProxy, model.manualHttpProxy);
      expect(model.core.apiUrl, startsWith('http://127.0.0.1:'));
      expect(model.tunEnabled, isFalse);
      expect(model.proxyGroups.map((g) => g.name), contains('Test'));
      await model.selectProxy('Test', 'REJECT');
      expect(model.proxies['Test']?.now, 'REJECT');
      await model.setRouteMode('direct');
      expect(model.routeMode, 'direct');
      await model.refreshRuntimeState();
      expect(model.routeMode, 'direct');
      final bad = File(p.join(data.path, 'invalid.yaml'));
      await bad.writeAsString('rules: [');
      await model.importLocalFile(bad);
      expect(model.applyFailure, isNotNull);
      expect(model.applied.text, source);
      expect(model.running, isTrue);
      expect(
        await data.list().any(
          (entry) => p.basename(entry.path).startsWith('running-'),
        ),
        isFalse,
      );
      final settings = File(p.join(data.path, 'settings.json'));
      expect((await settings.stat()).mode & 0x1ff, 0x180); // 0600

      final launch = model.history.lastWhere(
        (entry) => entry.text.contains('PID '),
      );
      final childPid = int.parse(launch.text.split(' ').last);
      await model.toggleCore();
      expect(model.native.alive(childPid), isFalse);
      expect(model.core.hasProcess, isFalse);
      expect(model.manualHttpProxy, isNull);
      await model.importNodes('socks5://127.0.0.1:65535#Local', applyNow: true);
      expect(model.running, isFalse);
      await model.toggleCore();
      expect(model.running, isTrue, reason: model.applyFailure);
      expect(model.proxies, contains('Local'));
      final lastLaunch = model.history.lastWhere(
        (entry) => entry.text.contains('PID '),
      );
      final lastChild = int.parse(lastLaunch.text.split(' ').last);
      expect(Process.killPid(lastChild, ProcessSignal.sigkill), isTrue);
      for (var i = 0; i < 50 && model.core.phase != CorePhase.failed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(model.core.phase, CorePhase.failed);
      expect(model.manualHttpProxy, isNull);
      expect(model.proxies, isEmpty);
      await model.toggleCore();
      expect(model.running, isTrue, reason: model.applyFailure);
      await model.shutdown();
      expect(model.core.hasProcess, isFalse);
      expect(await probeLock(), 0, reason: 'Shutdown must release the lock');
    },
  );
}
