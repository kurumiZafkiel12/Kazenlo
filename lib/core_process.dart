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
  String? socks;
  String? http;
  String? error;
  _CoreRun? _current;
  bool get hasProcess => _current != null;

  Future<void> launch(
    File executable,
    File snapshot,
    String version,
    RuleTable config,
  ) async {
    if (_current != null) throw StateError('上一个内核尚未退出。');
    phase = CorePhase.starting;
    error = null;
    changed();
    _CoreRun? run;
    try {
      final process = await Process.start(executable.path, [
        snapshot.path,
      ], workingDirectory: executable.parent.path);
      run = _CoreRun(process);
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
      ]).timeout(const Duration(seconds: 6));
      await Future<void>.delayed(const Duration(milliseconds: 65));
      if (_current != run || !native.alive(process.pid)) {
        throw const FormatException('内核未能保持运行。');
      }
      if (run.banner != 'AvenRoute $version') {
        throw FormatException('内核版本与预期不符（${run.banner ?? "无版本信息"}）。');
      }
      socks = run.socks;
      http = run.http;
      phase = CorePhase.running;
      changed();
    } catch (failure) {
      if (run != null && _current == run) {
        run.expectedExit = true;
        await _terminate(run);
      }
      final occupied =
          run?.stderr.any((line) => line.contains('10048')) ?? false;
      error = occupied
          ? _portError(config)
          : run?.stderr.isNotEmpty == true
          ? run!.stderr.join('\n')
          : failure is TimeoutException
          ? '等待内核确认两个监听地址超时。'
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
          continue;
        }
        if (line.startsWith('AvenRoute ')) run.banner = line;
        if (line.startsWith('SOCKS5 ')) run.socks = line.substring(7);
        if (line.startsWith('HTTP CONNECT ')) run.http = line.substring(13);
        if (run.banner != null &&
            run.socks != null &&
            run.http != null &&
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
    await Future.wait<void>([run.stdoutDone.future, run.stderrDone.future]);
    log(LogSource.system, '内核退出码 $code');
    if (_current == run) {
      _current = null;
      socks = null;
      http = null;
      if (phase == CorePhase.running && !run.expectedExit) {
        phase = CorePhase.failed;
        error = '内核意外退出（退出码 $code）。';
        log(LogSource.system, error!);
        changed();
      }
    }
    run.exited.complete();
  }

  Future<void> _terminate(_CoreRun run) async {
    run.process.kill();
    await run.exited.future.timeout(const Duration(seconds: 5));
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
        run.expectedExit = false;
        phase = CorePhase.failed;
        error = '内核尚未退出，请重试停止或关闭客户端。';
        changed();
        rethrow;
      }
    }
    phase = CorePhase.stopped;
    error = null;
    changed();
  }

  String _portError(RuleTable config) {
    final fixed = <(String, int)>[];
    for (final endpoint in [config.socks, config.http]) {
      final port = int.parse(endpoint.substring(endpoint.lastIndexOf(':') + 1));
      if (port == 0) continue;
      fixed.add((endpoint, port));
      final code = native.portError(endpoint);
      if (code == 10048 || code == 10013) {
        return '端口 $port 已被占用（$endpoint）。';
      }
    }
    if (fixed.length == 1) {
      final (endpoint, port) = fixed.single;
      return '端口 $port 已被占用（$endpoint）。';
    }
    return '监听端口已被占用。请检查 SOCKS5 和 HTTP CONNECT 的端口。';
  }
}

class _CoreRun {
  _CoreRun(this.process);

  final Process process;
  final ready = Completer<void>();
  final exited = Completer<void>();
  final stdoutDone = Completer<void>();
  final stderrDone = Completer<void>();
  final stderr = <String>[];
  bool expectedExit = false;
  String? banner;
  String? socks;
  String? http;
}
