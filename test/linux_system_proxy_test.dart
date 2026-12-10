import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazenlo/app_model.dart';
import 'package:kazenlo/config.dart';
import 'package:kazenlo/core_process.dart';
import 'package:kazenlo/native.dart';
import 'package:path/path.dart' as p;

// Run in a private D-Bus session with a disposable XDG_CONFIG_HOME. Never run
// this against the developer's desktop settings.
void main() {
  final env = Platform.environment;
  final bundle = env['KAZENLO_TEST_BUNDLE'];
  final configHome = env['XDG_CONFIG_HOME'];
  final isolated =
      env['KAZENLO_TEST_GNOME_PROXY'] == '1' &&
      env['DBUS_SESSION_BUS_ADDRESS'] != null &&
      configHome != null &&
      p.isAbsolute(configHome) &&
      configHome != p.join(env['HOME'] ?? '', '.config');

  test(
    'GNOME readback, drift, restart, exit and startup recovery',
    skip: !Platform.isLinux || bundle == null || !isolated
        ? 'Requires a Linux bundle and isolated GNOME proxy test session.'
        : false,
    () async {
      final data = await Directory.systemTemp.createTemp('kazenlo-gnome-');
      const schema = 'org.gnome.system.proxy';
      Future<String> gsettings(List<String> args) async {
        final result = await Process.run('gsettings', args);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        return (result.stdout as String).trim();
      }

      await gsettings(['set', schema, 'mode', 'auto']);
      await gsettings(['set', '$schema.http', 'host', "'previous.proxy'"]);
      await gsettings(['set', '$schema.http', 'port', '7897']);
      addTearDown(() async {
        await gsettings(['reset', schema, 'mode']);
        await gsettings(['reset', '$schema.http', 'host']);
        await gsettings(['reset', '$schema.http', 'port']);
      });
      final oldMode = await gsettings(['get', schema, 'mode']);
      expect(oldMode, "'auto'");
      final oldHttpPort = await gsettings(['get', '$schema.http', 'port']);
      final oldHttpHost = await gsettings(['get', '$schema.http', 'host']);
      final oldHttpsPort = await gsettings(['get', '$schema.https', 'port']);
      final oldSocksPort = await gsettings(['get', '$schema.socks', 'port']);
      final model = await AppModel.load(
        bundledDirectory: bundle,
        profileDirectory: data,
      );
      AppModel? reloaded;
      addTearDown(() async {
        await (reloaded ?? model).shutdown();
        reloaded?.dispose();
        model.dispose();
        await data.delete(recursive: true);
      });

      Future<void> expectConfigured() async {
        final server = model.manualHttpProxy!;
        final port = server.split(':').last;
        expect(await gsettings(['get', schema, 'mode']), "'manual'");
        expect(await gsettings(['get', '$schema.http', 'host']), "'127.0.0.1'");
        for (final protocol in ['http', 'https', 'socks']) {
          expect(await gsettings(['get', '$schema.$protocol', 'port']), port);
        }
        expect(model.systemProxy, isTrue);
      }

      Future<void> expectRestored() async {
        expect(await gsettings(['get', schema, 'mode']), oldMode);
        expect(await gsettings(['get', '$schema.http', 'port']), oldHttpPort);
        expect(await gsettings(['get', '$schema.http', 'host']), oldHttpHost);
        expect(await gsettings(['get', '$schema.https', 'port']), oldHttpsPort);
        expect(await gsettings(['get', '$schema.socks', 'port']), oldSocksPort);
        expect(model.systemProxy, isFalse);
      }

      expect(
        model.supportsSystemProxy,
        isTrue,
        reason: model.systemProxyNotice,
      );
      model.replace(
        const Profile('test.yaml', "mixed-port: 0\nrules: ['MATCH,DIRECT']\n"),
      );
      await model.apply();
      await model.toggleCore();
      expect(model.running, isTrue, reason: model.applyFailure);
      expect(model.systemProxy, isFalse);

      await model.setSystemProxy(true);
      await expectConfigured();
      final port = model.manualHttpProxy!.split(':').last;
      await gsettings([
        'set',
        '$schema.http',
        'port',
        port == '9' ? '10' : '9',
      ]);
      await model.refreshRuntimeState();
      expect(model.systemProxy, isFalse);
      expect(model.systemProxyNotice, isNotNull);
      // Put the owned endpoint back so restoration can legitimately restore
      // the original snapshot rather than overwriting an outside edit.
      await gsettings(['set', '$schema.http', 'port', port]);
      await model.refreshRuntimeState();
      expect(model.systemProxy, isTrue);
      await model.setSystemProxy(false);
      await expectRestored();

      await model.setSystemProxy(true);
      model.replace(
        const Profile(
          'new.yaml',
          "mixed-port: 0\nmode: global\nrules: ['MATCH,DIRECT']\n",
        ),
      );
      await model.apply();
      expect(model.applied.name, 'new.yaml', reason: model.applyFailure);
      await expectConfigured();
      await model.toggleCore();
      await expectRestored();

      await model.setSystemProxy(true);
      await expectConfigured();
      final launch = model.history.lastWhere((it) => it.text.contains('PID '));
      expect(
        Process.killPid(
          int.parse(launch.text.split(' ').last),
          ProcessSignal.sigkill,
        ),
        isTrue,
      );
      for (var i = 0; i < 50 && model.core.phase != CorePhase.failed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(model.core.phase, CorePhase.failed);
      await expectRestored();

      await model.setSystemProxy(true);
      await expectConfigured();
      await model.shutdown();
      await expectRestored();

      // Create a leftover backup/settings pair without an in-process owner.
      NativeCore(bundledDirectory: bundle).setSystemProxy(
        enable: true,
        server: '127.0.0.1:32123',
        statePath: p.join(data.path, 'sysproxy-backup.json'),
      );
      reloaded = await AppModel.load(
        bundledDirectory: bundle,
        profileDirectory: data,
      );
      await expectRestored();
      expect(reloaded.systemProxy, isFalse);
    },
  );
}
