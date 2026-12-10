import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

typedef _JsonNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);

class NativeCore {
  NativeCore({String? bundledDirectory})
    : _library = _openLibrary(bundledDirectory);

  static DynamicLibrary _openLibrary(String? bundledDirectory) {
    if (Platform.isAndroid) {
      return DynamicLibrary.open('libkazenlo_native.so');
    }
    final dir = bundledDirectory ?? p.dirname(Platform.resolvedExecutable);
    final fileName = Platform.isWindows
        ? 'kazenlo_native.dll'
        : 'libkazenlo_native.so';
    return DynamicLibrary.open(p.join(dir, fileName));
  }

  final DynamicLibrary _library;

  int installJob() => _library.lookupFunction<Int32 Function(), int Function()>(
    'kazenlo_install_job',
  )();

  bool alive(int pid) =>
      _library.lookupFunction<Int32 Function(Uint32), int Function(int)>(
        'kazenlo_alive',
      )(pid) ==
      1;

  void privateDirectory(String path) => _linuxStorage('directory', path);

  void protectPrivateFile(String path) => _linuxStorage('protect', path);

  void writePrivateFile(String path, String text) =>
      _linuxStorage('write', path, text);

  void _linuxStorage(String action, String path, [String? text]) {
    _call(
      'kazenlo_linux_storage',
      jsonEncode({'action': action, 'path': path, 'text': ?text}),
    );
  }

  Map<String, dynamic> prepareLinuxYaml(String text, String secret) => _call(
    'kazenlo_linux_launch_yaml',
    jsonEncode({'text': text, 'secret': secret}),
  );

  Map<String, dynamic> parse(String text) => _call('kazenlo_parse', text);

  int? portError(String endpoint) =>
      _call('kazenlo_port', endpoint)['error_code'] as int?;

  Map<String, dynamic> importNodes(String raw, {String? existingYaml}) => _call(
    'kazenlo_import_nodes',
    jsonEncode({'raw': raw, 'existing_yaml': existingYaml}),
  );

  Map<String, dynamic> setSystemProxy({
    required bool enable,
    String? server,
    String? statePath,
  }) {
    return _call(
      'kazenlo_sysproxy',
      jsonEncode({'enable': enable, 'server': server, 'state_path': statePath}),
    );
  }

  bool systemProxyStatus(String server) =>
      _call(
            'kazenlo_sysproxy',
            jsonEncode({'action': 'status', 'server': server}),
          )['active']
          as bool;

  Map<String, dynamic> recoverSystemProxy(String statePath) =>
      _call('kazenlo_sysproxy_recover', jsonEncode({'state_path': statePath}));

  static Future<Map<String, dynamic>> fetchSubscription(
    String url, {
    String? existingYaml,
    String? bundledDirectory,
  }) => Isolate.run(
    () => NativeCore(bundledDirectory: bundledDirectory)._call(
      'kazenlo_fetch_sub',
      jsonEncode({'url': url, 'existing_yaml': existingYaml}),
    ),
  );

  static Future<String?> chooseFile({String? saveAs}) => Isolate.run(
    () =>
        NativeCore()._call('kazenlo_dialog', saveAs ?? 'open')['path']
            as String?,
  );

  static Future<Map<String, dynamic>> stage(String version, String directory) {
    return Isolate.run(
      () => NativeCore()._call(
        'kazenlo_release',
        jsonEncode({'version': version, 'directory': directory}),
      ),
    );
  }

  Map<String, dynamic> _call(String symbol, String text) {
    if (text.contains('\u0000')) {
      throw const FormatException('配置不能包含 NUL 字符。');
    }
    final input = text.toNativeUtf8();
    final function = _library.lookupFunction<_JsonNative, _JsonNative>(symbol);
    final free = _library
        .lookupFunction<_FreeNative, void Function(Pointer<Utf8>)>(
          'kazenlo_free',
        );
    try {
      final result = function(input);
      try {
        final envelope =
            jsonDecode(result.toDartString()) as Map<String, dynamic>;
        if (envelope['error'] case final String error) {
          throw FormatException(error.trim());
        }
        return envelope['value'] as Map<String, dynamic>;
      } finally {
        free(result);
      }
    } finally {
      malloc.free(input);
    }
  }
}
