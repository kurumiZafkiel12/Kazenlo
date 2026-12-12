import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'config.dart';
import 'native.dart';

enum CorePhase {
  stopped('已停止'),
  starting('启动中'),
  running('运行中'),
  stopping('停止中'),
  failed('失败');

  const CorePhase(this.label);
  final String label;
}

enum LogSource {
  stdout('stdout'),
  stderr('stderr'),
  system('进程');

  const LogSource(this.label);
  final String label;
}

class CoreLog {
  CoreLog(this.source, this.text) : time = DateTime.now();
  final LogSource source;
  final String text;
  final DateTime time;

  String get clock => time.toIso8601String().substring(11, 23);
  String get line => '$clock  [${source.label}]  $text';
}

class CoreProcess {
  CoreProcess(this.native, this.changed, this.log);

  final NativeCore native;
  final void Function() changed;
  final void Function(LogSource, String) log;
  CorePhase phase = CorePhase.stopped;
  String? mixed;
  String? socks;
  String? http;
  String? apiUrl;
  String? tunDevice;
  String? tunError;
  int? get tunRouteCount => _current?.tunRouteCount;
  String? error;
  _CoreRun? _current;
  bool get hasProcess => _current != null;

  String? get systemProxyAddress => localAddress(mixed ?? http);

  static String? localAddress(String? raw) {
    if (raw == null) return null;
    if (raw.startsWith('0.0.0.0:')) return '127.0.0.1:${raw.substring(8)}';
    if (raw.startsWith('[::]:')) return '[::1]:${raw.substring(5)}';
    return raw;
  }

  /// Wait until the core confirms TUN adapter readiness or reports TUN disabled.
  Future<bool> waitForTunReady({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final run = _current;
    if (run == null || phase != CorePhase.running) return false;
    if (run.tunDevice != null) return true;
    if (run.tunError != null) return false;
    try {
      await Future.any<void>([
        run.tunSettled.future,
        run.exited.future,
      ]).timeout(timeout);
    } on TimeoutException {
      // Timed out waiting for TUN adapter startup
    }
    if (_current != run) return false;
    tunDevice = run.tunDevice;
    tunError = run.tunError;
    changed();
    return run.tunDevice != null;
  }

  Future<void> launch(
    File executable,
    File snapshot,
    String version,
    ParsedConfig config, {
    bool? tunOverride,
  }) async {
    if (_current != null) throw StateError('上一个内核尚未退出。');
    phase = CorePhase.starting;
    tunDevice = null;
    tunError = null;
    error = null;
    changed();
    _CoreRun? run;
    try {
      final stopFile = Platform.isWindows
          ? File('${snapshot.path}.stop')
          : null;
      final process = await Process.start(
        executable.path,
        [snapshot.path],
        workingDirectory: executable.parent.path,
        environment: stopFile == null
            ? null
            : {
                'AVENROUTE_STOP_FILE': stopFile.path,
                if (tunOverride != null)
                  'AVENROUTE_TUN_ENABLE': tunOverride ? '1' : '0',
              },
      );
      run = _CoreRun(
        process,
        expectApi: config.externalController != null,
        stopFile: stopFile,
      );
      _current = run;
      log(LogSource.system, '已启动内核进程 PID ${process.pid}');
      unawaited(_read(process.stdout, LogSource.stdout, run));
      unawaited(_read(process.stderr, LogSource.stderr, run));
      unawaited(_watch(run));
      await Future.any<void>([
        run.ready.future,
        run.exited.future.then<void>(
          (_) => throw const FormatException('内核启动后退出。'),
        ),
      ]).timeout(
        Duration(seconds: Platform.isWindows && config.isYaml ? 20 : 8),
      );
      // Give AvenRoute a brief moment to emit all listener lines (MIXED/SOCKS5/HTTP/API/TUN)
      await Future<void>.delayed(const Duration(milliseconds: 90));
      if (_current != run || !native.alive(process.pid)) {
        throw const FormatException('内核未能保持运行。');
      }
      if (run.banner != 'AvenRoute $version') {
        throw FormatException('内核版本与预期不符（${run.banner ?? "无版本信息"}）。');
      }
      mixed = run.mixed;
      socks = run.socks;
      http = run.http;
      apiUrl = run.apiUrl;
      tunDevice = run.tunDevice;
      tunError = run.tunError;
      phase = CorePhase.running;
      changed();
    } catch (failure) {
      if (run != null && _current == run) {
        run.expectedExit = true;
        try {
          await _terminate(run);
        } on TimeoutException {
          error = '内核启动失败且尚未退出，请重试停止。';
          phase = CorePhase.failed;
          changed();
          throw FormatException(error!);
        }
      }
      final occupied =
          run?.stderr.any(
            (line) =>
                line.contains('10048') ||
                line.contains('Address already in use') ||
                line.contains('os error 98'),
          ) ??
          false;
      error = occupied
          ? _portError(config)
          : run?.stderr.isNotEmpty == true
          ? run!.stderr.join('\n')
          : failure is TimeoutException
          ? '等待内核确认监听地址超时。'
          : failure is FormatException
          ? failure.message
          : '无法启动内核。$failure';
      phase = CorePhase.failed;
      log(LogSource.system, error!);
      changed();
      throw FormatException(error!);
    }
  }

  Future<void> _read(
    Stream<List<int>> stream,
    LogSource source,
    _CoreRun run,
  ) async {
    try {
      await for (final line
          in stream
              .transform(const Utf8Decoder(allowMalformed: true))
              .transform(const LineSplitter())) {
        log(source, line);
        if (source == LogSource.stderr) {
          if (run.stderr.length == 20) run.stderr.removeAt(0);
          run.stderr.add(line);
          const tunMarker = 'TUN disabled:';
          final markerIndex = line.indexOf(tunMarker);
          if (markerIndex >= 0) {
            run.tunError = line
                .substring(markerIndex + tunMarker.length)
                .trim();
            if (_current == run) {
              tunError = run.tunError;
              tunDevice = null;
              changed();
            }
            if (!run.tunSettled.isCompleted) run.tunSettled.complete();
          }
          continue;
        }
        if (line.startsWith('AvenRoute ')) run.banner = line;
        if (line.startsWith('MIXED ')) run.mixed = line.substring(6).trim();
        if (line.startsWith('SOCKS5 ')) run.socks = line.substring(7).trim();
        if (line.startsWith('HTTP CONNECT ')) {
          run.http = line.substring(13).trim();
        }
        if (line.startsWith('API ')) run.apiUrl = line.substring(4).trim();
        if (line.startsWith('TUN-ROUTES ')) {
          run.tunRouteCount = int.tryParse(line.substring(11).trim());
        }
        if (line.startsWith('TUN ')) {
          run.tunDevice = line.substring(4).trim();
          if (_current == run) {
            tunDevice = run.tunDevice;
            tunError = null;
            changed();
          }
          if (!run.tunSettled.isCompleted) run.tunSettled.complete();
        }
        final hasInbound =
            run.mixed != null || run.socks != null || run.http != null;
        final apiReady = !run.expectApi || run.apiUrl != null;
        if (run.banner != null &&
            hasInbound &&
            apiReady &&
            !run.ready.isCompleted) {
          run.ready.complete();
        }
      }
    } catch (error) {
      log(LogSource.system, '读取 ${source.label} 失败。$error');
    } finally {
      (source == LogSource.stdout ? run.stdoutDone : run.stderrDone).complete();
    }
  }

  Future<void> _watch(_CoreRun run) async {
    final code = await run.process.exitCode;
    try {
      await Future.wait<void>([
        run.stdoutDone.future,
        run.stderrDone.future,
      ]).timeout(const Duration(milliseconds: 500));
    } on TimeoutException {
      // Do not let an inherited stdout/stderr pipe hide a dead core.
    }
    log(LogSource.system, '内核退出码 $code');
    if (_current == run) {
      _current = null;
      mixed = null;
      socks = null;
      http = null;
      apiUrl = null;
      tunDevice = null;
      tunError = null;
      if (phase == CorePhase.running && !run.expectedExit) {
        phase = CorePhase.failed;
        error = '内核意外退出（退出码 $code）。';
        log(LogSource.system, error!);
        changed();
      }
    }
    if (!run.tunSettled.isCompleted) run.tunSettled.complete();
    final stopFile = run.stopFile;
    if (stopFile != null) {
      try {
        if (await stopFile.exists()) await stopFile.delete();
      } on FileSystemException catch (error) {
        log(LogSource.system, '无法删除退出标记。$error');
      }
    }
    run.exited.complete();
  }

  Future<void> _terminate(_CoreRun run) async {
    final stopFile = run.stopFile;
    if (stopFile != null && _current == run) {
      try {
        await stopFile.writeAsString('', flush: true);
        await run.exited.future.timeout(const Duration(seconds: 8));
        return;
      } on TimeoutException {
        log(LogSource.system, '等待内核清理 TUN 路由超时，正在结束内核。');
      } on FileSystemException catch (error) {
        log(LogSource.system, '无法请求内核清理 TUN 路由。$error');
      } finally {
        // The process can exit while the marker is being written.
        try {
          if (await stopFile.exists()) await stopFile.delete();
        } on FileSystemException catch (error) {
          log(LogSource.system, '无法删除退出标记。$error');
        }
      }
    }
    run.process.kill();
    try {
      await run.exited.future.timeout(
        Duration(seconds: Platform.isLinux ? 3 : 5),
      );
    } on TimeoutException {
      if (!Platform.isLinux) rethrow;
      run.process.kill(ProcessSignal.sigkill);
      await run.exited.future.timeout(const Duration(seconds: 2));
    }
  }

  Future<void> stop() async {
    final run = _current;
    if (run != null) {
      phase = CorePhase.stopping;
      run.expectedExit = true;
      changed();
      try {
        await _terminate(run);
      } on TimeoutException {
        tunDevice = null;
        run.expectedExit = false;
        phase = CorePhase.failed;
        error = '内核尚未退出，请重试停止或关闭客户端。';
        changed();
        rethrow;
      }
    }
    tunDevice = null;
    tunError = null;
    phase = CorePhase.stopped;
    error = null;
    changed();
  }

  String _portError(ParsedConfig config) {
    for (final endpoint in config.configuredEndpoints) {
      final port = int.tryParse(
        endpoint.substring(endpoint.lastIndexOf(':') + 1),
      );
      if (port == null || port == 0) continue;
      final code = native.portError(endpoint);
      if (code == 10048 || code == 10013 || code == 98 || code == 13) {
        return '端口 $port 已被占用（$endpoint）。';
      }
    }
    return '监听端口已被占用，请检查配置中的端口设置。';
  }
}

class _CoreRun {
  _CoreRun(this.process, {this.expectApi = false, this.stopFile});

  final File? stopFile;
  int? tunRouteCount;

  final Process process;
  final bool expectApi;
  final ready = Completer<void>();
  final tunSettled = Completer<void>();
  final exited = Completer<void>();
  final stdoutDone = Completer<void>();
  final stderrDone = Completer<void>();
  final stderr = <String>[];
  bool expectedExit = false;
  String? banner;
  String? mixed;
  String? socks;
  String? http;
  String? apiUrl;
  String? tunDevice;
  String? tunError;
}
