import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazenlo/app_model.dart';
import 'package:kazenlo/config.dart';
import 'package:kazenlo/core_process.dart';
import 'package:path/path.dart' as p;

String config(int socks) =>
    '''
socks5 = "127.0.0.1:$socks"
http_connect = "127.0.0.1:0"
default_action = "direct"
''';

void main() {
  final bundle = Platform.environment['KAZENLO_TEST_BUNDLE'];
  test(
    'real Windows core lifecycle, failures and transactional recovery',
    skip: bundle == null
        ? 'Set KAZENLO_TEST_BUNDLE to a built Release directory.'
        : false,
    () async {
      final temporary = await Directory.systemTemp.createTemp('kazenlo-test-');
      final model = await AppModel.load(
        bundledDirectory: bundle,
        profileDirectory: temporary,
      );
      addTearDown(() async {
        await model.core.stop();
        model.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await temporary.delete(recursive: true);
      });

      final working = Profile('合格配置', config(0));
      model.replace(working);
      await model.apply();
      expect(model.applied, working);
      expect(model.saved, isNot(working));
      expect(model.core.phase, CorePhase.stopped);
      for (var index = 0; index < 3; index++) {
        await model.toggleCore();
        expect(model.core.phase, CorePhase.running, reason: model.applyFailure);
        expect(model.core.socks, matches(r'^127\.0\.0\.1:[1-9]\d+$'));
        expect(model.core.socks, isNot(model.core.http));
        await model.toggleCore();
        expect(model.core.phase, CorePhase.stopped);
      }
      await model.toggleCore();
      final previousEndpoint = model.core.socks;
      model.edit('socks5 = 100');
      await model.save();
      await model.apply();
      expect(model.saved.text, 'socks5 = 100');
      expect(model.applied, working);
      expect(model.core.socks, previousEndpoint);
      expect(model.applyFailure, contains('配置校验失败'));

      final occupied = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      try {
        final failed = Profile('占用端口', config(occupied.port));
        model.replace(failed);
        await model.apply();
        expect(model.applied, working);
        expect(model.running, isTrue);
        expect(model.applyFailure, contains('端口 ${occupied.port} 已被占用'));
        expect(model.applyFailure, contains('已恢复'));
      } finally {
        await occupied.close();
      }

      final updateSlot = Directory(p.join(temporary.path, 'kernels', '0.0.2'));
      await updateSlot.create(recursive: true);
      final wrongVersion = await File(
        p.join(bundle!, 'avenroute.exe'),
      ).copy(p.join(updateSlot.path, 'avenroute.exe'));
      model.update = CoreRelease('0.0.2', wrongVersion.path);
      await model.installUpdate();
      expect(model.version, AppModel.baseline);
      expect(model.running, isTrue);
      expect(model.applyFailure, contains('内核版本与预期不符'));

      final lastLaunch = model.history.lastWhere(
        (entry) => entry.text.contains('PID '),
      );
      final pid = int.parse(lastLaunch.text.split(' ').last);
      expect(Process.killPid(pid), isTrue);
      for (var i = 0; i < 40 && model.core.phase != CorePhase.failed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(model.core.phase, CorePhase.failed);
      expect(model.core.error, contains('内核意外退出'));
      expect(
        model.history.any((entry) => entry.text.contains('内核退出码')),
        isTrue,
      );
      expect(
        model.history.any((entry) => entry.source == LogSource.stderr),
        isTrue,
      );
      final reloaded = await File(
        p.join(temporary.path, 'settings.json'),
      ).readAsString();
      expect(reloaded, contains('合格配置'));
    },
  );
}
