import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'config.dart';
import 'core_process.dart';
import 'native.dart';

class CoreRelease {
  const CoreRelease(this.version, this.path);
  final String version;
  final String path;
}

class AppModel extends ChangeNotifier {
  AppModel._(this.native, this.data, this.bin, this.example, this._instance) {
    saved = applied = draft = example;
    core = CoreProcess(native, notifyListeners, _log);
  }

  static const baseline = '0.0.1';
  static const logLimit = 1500;
  final NativeCore native;
  final Directory data;
  final RandomAccessFile _instance;
  final String bin;
  final Profile example;
  late final CoreProcess core;
  late Profile saved;
  late Profile draft;
  late Profile applied;
  ThemeMode theme = ThemeMode.system;
  var version = baseline;
  var busy = false;
  var checking = false;
  var updateMessage = '启动后检查 GitHub 官方发布。';
  String? configurationMessage;
  String? applyFailure;
  CoreRelease? update;
  Timer? _updateTimer;
  final _history = ListQueue<CoreLog>();
  List<CoreLog> get history => _history.toList(growable: false);
  bool get dirty => draft != saved;
  bool get unapplied => draft != applied;
  bool get running => core.phase == CorePhase.running;
  File get _settings => File(p.join(data.path, 'settings.json'));
  File _executable(String version) => version == baseline
      ? File(p.join(bin, 'avenroute.exe'))
      : File(p.join(data.path, 'kernels', version, 'avenroute.exe'));

  static Future<AppModel> load({
    String? bundledDirectory,
    Directory? profileDirectory,
  }) async {
    final native = NativeCore(bundledDirectory: bundledDirectory);
    final jobError = native.installJob();
    if (jobError != 0) throw StateError('无法创建 Windows 进程清理任务（$jobError）。');
    final bin = bundledDirectory ?? p.dirname(Platform.resolvedExecutable);
    final override = Platform.environment['KAZENLO_DATA_DIR'];
    final portable = File(p.join(bin, 'portable.enabled')).existsSync();
    final local =
        Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
    final data =
        profileDirectory ??
        Directory(
          override ??
              (portable ? p.join(bin, 'data') : p.join(local, 'Kazenlo')),
        );
    await data.create(recursive: true);
    final example = Profile(
      '示例配置',
      await File(p.join(bin, 'avenroute.example.toml')).readAsString(),
    );
    final instance = await File(
      p.join(data.path, 'session.lock'),
    ).open(mode: FileMode.append);
    try {
      await instance.lock(FileLock.exclusive);
    } on FileSystemException {
      await instance.close();
      throw StateError('此数据目录已由另一个 Kazenlo 窗口使用。');
    }
    final model = AppModel._(native, data, bin, example, instance);
    final settings = model._settings;
    if (await settings.exists()) {
      try {
        final json =
            jsonDecode(await settings.readAsString()) as Map<String, dynamic>;
        final saved = Profile.fromJson(json['saved'] as Map);
        final applied = Profile.fromJson(json['applied'] as Map);
        final mode = ThemeMode.values.byName(json['theme'] as String);
        final version = json['version'] as String;
        if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version)) {
          throw const FormatException('内核版本格式无效。');
        }
        model.saved = model.draft = saved;
        model.applied = applied;
        model.theme = mode;
        if (await model._executable(version).exists()) {
          model.version = version;
        } else {
          model.applyFailure = '找不到已安装的内核 $version，已回到随附版本 $baseline。';
        }
      } catch (error) {
        final backup =
            'settings-invalid-${DateTime.now().millisecondsSinceEpoch}.json';
        await settings.rename(p.join(data.path, backup));
        model.applyFailure = '本地设置无法读取，已保留备份并使用示例配置。';
        model._log(LogSource.system, '$error');
      }
    }
    return model;
  }

  void startUpdates() {
    _updateTimer ??= Timer.periodic(
      const Duration(hours: 6),
      (_) => unawaited(checkUpdates()),
    );
    unawaited(checkUpdates());
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    unawaited(_instance.close());
    super.dispose();
  }

  void edit(String text) {
    if (busy) return;
    draft = Profile(draft.name, text);
    configurationMessage = null;
    notifyListeners();
  }

  void replace(Profile profile) {
    if (busy) return;
    draft = profile;
    configurationMessage = null;
    notifyListeners();
  }

  void _log(LogSource source, String text) {
    if (_history.length == logLimit) _history.removeFirst();
    _history.add(CoreLog(source, text));
    notifyListeners();
  }

  Future<void> _persist({
    Profile? saved,
    Profile? applied,
    ThemeMode? theme,
    String? version,
  }) async {
    final temp = File(p.join(data.path, 'settings-$pid.tmp'));
    await temp.writeAsString(
      jsonEncode({
        'saved': (saved ?? this.saved).toJson(),
        'applied': (applied ?? this.applied).toJson(),
        'theme': (theme ?? this.theme).name,
        'version': version ?? this.version,
      }),
      flush: true,
    );
    await temp.rename(_settings.path);
  }

  Future<void> _operation(Future<void> Function() action) async {
    if (busy) return;
    busy = true;
    notifyListeners();
    try {
      await action();
    } catch (error) {
      configurationMessage = _message(error);
      _log(LogSource.system, configurationMessage!);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  static String _message(Object error) =>
      error is FormatException ? error.message : '$error';

  Future<void> save() => _operation(() async {
    await _persist(saved: draft);
    saved = draft;
    configurationMessage = '已保存草稿。';
  });

  Future<void> setTheme(ThemeMode mode) => _operation(() async {
    await _persist(theme: mode);
    theme = mode;
  });

  Future<void> toggleCore() => _operation(() async {
    applyFailure = null;
    if (core.hasProcess) {
      await core.stop();
      return;
    }
    try {
      await _launch(applied, version);
    } catch (error) {
      applyFailure = _message(error);
    }
  });

  Future<void> _launch(Profile profile, String version) async {
    final config = RuleTable.fromMap(native.parse(profile.text));
    final snapshot = File(p.join(data.path, 'running-$pid.toml'));
    await snapshot.writeAsString(profile.text, flush: true);
    try {
      await core.launch(_executable(version), snapshot, version, config);
    } finally {
      try {
        await snapshot.delete();
      } on FileSystemException catch (error) {
        _log(LogSource.system, '无法删除临时配置。$error');
      }
    }
  }

  Future<void> apply() => _operation(() async {
    configurationMessage = null;
    final candidate = draft;
    try {
      native.parse(candidate.text);
    } catch (error) {
      final reason = _message(error);
      configurationMessage = '配置校验失败。\n$reason';
      applyFailure = configurationMessage;
      _log(LogSource.system, configurationMessage!);
      return;
    }
    final previous = applied;
    final wasRunning = running;
    try {
      if (core.hasProcess) await core.stop();
      await _launch(candidate, version);
      if (!wasRunning) await core.stop();
      await _persist(applied: candidate);
      applied = candidate;
      applyFailure = null;
      configurationMessage = '已应用配置。';
    } catch (error) {
      applyFailure = '应用失败。${_message(error)}';
      await _restore(previous, version, wasRunning);
      configurationMessage = applyFailure;
    }
  });

  Future<void> _restore(
    Profile previous,
    String previousVersion,
    bool wasRunning,
  ) async {
    if (!wasRunning) return;
    try {
      if (core.hasProcess) await core.stop();
      await _launch(previous, previousVersion);
      applyFailure = '$applyFailure\n已恢复上一份可用配置和内核。';
    } catch (error) {
      applyFailure = '$applyFailure\n恢复失败。${_message(error)}';
    }
    _log(LogSource.system, applyFailure!);
  }

  Future<void> checkUpdates() async {
    if (checking) return;
    checking = true;
    updateMessage = '正在检查官方发布…';
    notifyListeners();
    final current = version;
    try {
      final result = await NativeCore.stage(
        current,
        p.join(data.path, 'kernels'),
      );
      if (version != current) return;
      if (result['available'] == true) {
        update = CoreRelease(
          result['version'] as String,
          result['path'] as String,
        );
        updateMessage = 'v${update!.version} 已下载并通过 SHA-256 校验。';
      } else {
        update = null;
        updateMessage = 'v$current 已是最新版本。';
      }
    } catch (error) {
      updateMessage = '暂时无法检查内核更新。请重试或查看日志。';
      _log(LogSource.system, '检查更新失败。${_message(error)}');
    } finally {
      checking = false;
      notifyListeners();
    }
  }

  Future<void> installUpdate() => _operation(() async {
    final candidate = update;
    if (candidate == null || checking) return;
    final previous = version;
    final wasRunning = running;
    if (!await File(candidate.path).exists()) {
      updateMessage = '找不到下载的内核，请重新检查更新。';
      return;
    }
    try {
      if (core.hasProcess) await core.stop();
      await _launch(applied, candidate.version);
      if (!wasRunning) await core.stop();
      await _persist(version: candidate.version);
      version = candidate.version;
      update = null;
      applyFailure = null;
      updateMessage = '已安装内核 v$version。';
    } catch (error) {
      applyFailure = '内核更新失败。${_message(error)}';
      updateMessage = applyFailure!;
      await _restore(applied, previous, wasRunning);
      _log(LogSource.system, updateMessage);
    }
  });
}
