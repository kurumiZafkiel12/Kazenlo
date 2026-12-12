import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'android_bridge.dart';
import 'clash_api.dart';
import 'config.dart';
import 'core_process.dart';
import 'native.dart';
import 'windows_guard.dart';
import 'subscription_fetcher.dart';

class CoreRelease {
  const CoreRelease(this.version, this.path);
  final String version;
  final String path;
}

class AppModel extends ChangeNotifier {
  AppModel._(
    this.native,
    this.data,
    this.bin,
    this.exampleYaml,
    this.exampleToml,
    this._instance,
  ) {
    version = bundledVersion;
    if (Platform.isLinux) {
      updateMessage = 'Linux 随附 AvenRoute v$version；更新请安装新版 Kazenlo。';
    }
    saved = applied = draft = exampleYaml;
    core = CoreProcess(native, _onCoreChanged, _log);
  }

  static const baseline = '0.1.1';
  static const linuxBaseline = '0.1.4';
  static const windowsBaseline = '0.1.9';
  static String get bundledVersion => Platform.isLinux
      ? linuxBaseline
      : Platform.isWindows
      ? windowsBaseline
      : baseline;
  static const logLimit = 1500;
  final NativeCore native;
  final Directory data;
  final RandomAccessFile _instance;
  final String bin;
  final Profile exampleYaml;
  final Profile exampleToml;
  late final CoreProcess core;
  late Profile saved;
  late Profile draft;
  late Profile applied;
  Profile? _windowsTunProfile;
  bool? _windowsTunOverride;
  List<StoredProfile> profiles = [];
  String? activeProfileId;
  Map<String, String> selectedProxies = {};
  ThemeMode theme = ThemeMode.system;
  var version = baseline;
  var busy = false;
  var checking = false;
  var systemProxy = false;
  var wantSystemProxy = false;
  var _linuxProxyAvailable = false;
  var _linuxProxyRestorePending = false;
  bool? _linuxSystemProxyReadback;
  String? _linuxProxyAvailabilityError;
  String? _linuxProxyStatusError;
  String? _linuxProxyOperationNotice;
  bool? get linuxSystemProxyReadback => _linuxSystemProxyReadback;
  String? get systemProxyNotice {
    final message = [
      _linuxProxyAvailabilityError,
      _linuxProxyOperationNotice,
      _linuxProxyStatusError,
    ].nonNulls.join('\n');
    return message.isEmpty ? null : message;
  }

  bool get systemProxyRestorePending => _linuxProxyRestorePending;
  var _restartingCore = false;
  var routeMode = 'rule';
  var updateMessage = '启动后检查 GitHub 官方发布。';
  String? configurationMessage;
  String? proxyMessage;
  String? applyFailure;
  String? _activeSecret;
  CoreRelease? update;
  Timer? _updateTimer;
  Timer? _pollTimer;
  bool _runtimePolling = true;
  bool _updatesStarted = false;
  bool _runtimePollInProgress = false;
  var _disposed = false;
  Future<void>? _shutdown;
  Completer<void>? _activeOperation;
  int _runtimeGeneration = 0;

  Map<String, ProxyNodeInfo> proxies = const {};
  List<String> groupOrder = const [];
  Map<String, int?> liveDelays = {};
  Map<String, String> liveDelayErrors = {};
  var testingDelays = false;
  TrafficSnapshot traffic = const TrafficSnapshot(
    uploadTotal: 0,
    downloadTotal: 0,
    activeConnections: 0,
  );

  final _history = ListQueue<CoreLog>();
  List<CoreLog>? _snapshot;
  List<CoreLog> get history => _snapshot ??= List.unmodifiable(_history);
  final logRevision = ValueNotifier<int>(0);
  Timer? _logFlush;
  bool logsVisible = false;
  bool get dirty => draft != saved;
  bool get unapplied => draft != applied;
  bool get running => core.phase == CorePhase.running;
  bool get supportsSystemProxy =>
      (Platform.isWindows && !portableTest && !accountChanged) ||
      Platform.isAndroid ||
      _linuxProxyAvailable;
  bool get supportsTun => Platform.isWindows && !portableTest;
  bool get supportsCoreUpdates => Platform.isWindows && !development && !portableTest;
  String? get manualHttpProxy => running ? core.systemProxyAddress : null;
  String? get manualSocksProxy =>
      running ? CoreProcess.localAddress(core.mixed ?? core.socks) : null;

  bool get tunEnabled => running && core.tunDevice != null;
  String get tunStatus {
    final count = core.tunRouteCount;
    return count != null && count > 0
        ? 'TUN 已接管 $count 个配置网段。仅 IP-CIDR 类 DIRECT 规则可静态检查冲突。'
        : '适配器就绪，但未接管任何网段（当前仅接管 tun.route-address 列出的 CIDR）';
  }

  Profile get example => exampleYaml;
  File get _settings => File(p.join(data.path, 'settings.json'));
  String get _sysProxyBackupPath {
    final protected = _protectedBin;
    if (protected != null) {
      return p.join(p.dirname(protected), 'sysproxy-${windowsUserSid()}.json');
    }
    return p.join(
      Platform.isLinux ? data.absolute.path : data.path,
      'sysproxy-backup.json',
    );
  }

  List<ProxyNodeInfo> get proxyGroups {
    final ordered = <ProxyNodeInfo>[];
    final seen = <String>{};
    for (final name in groupOrder) {
      final node = proxies[name];
      if (node != null && node.isGroup && seen.add(name)) {
        ordered.add(node);
      }
    }
    for (final node in proxies.values) {
      if (node.isGroup && seen.add(node.name)) {
        ordered.add(node);
      }
    }
    return ordered;
  }

  ClashApiClient? _controller;
  ClashApiClient? get _api {
    final url = core.apiUrl;
    if (url == null || _disposed) return null;
    if (_controller?.baseUrl != url || _controller?.secret != _activeSecret) {
      _controller?.dispose();
      _controller = ClashApiClient(url, secret: _activeSecret);
    }
    return _controller;
  }

  File _executable(String version) {
    if (Platform.isAndroid) {
      return File(p.join(bin, 'libavenroute.so'));
    }
    if (Platform.isWindows) {
      if (version != bundledVersion) {
        if (_protectedBin != null && verifyUpdate(version)) {
          return File(p.join(_protectedBin!, version, 'AvenRoute.exe'));
        }
        throw const FormatException('内核版本与预期不符，未登记该版本。');
      }
      return File(p.join(_protectedBin ?? bin, 'AvenRoute.exe'));
    }
    return File(p.join(bin, 'avenroute')).absolute;
  }

  bool dropReady = true;
  bool accountChanged = false;
  bool development = false;
  bool portableTest = false;
  String? _protectedBin;
  bool staleRoutes = false;
  String? routeWarning;
  static String? journalWarning(String text, bool Function(int) dead) {
    try {
      final record = jsonDecode(text) as Map;
      final owner = record['pid'] as int;
      final routes = record['routes'] as List;
      if (owner <= 0 ||
          owner > 0xffffffff ||
          record['guid'] is! String ||
          record['index'] is! int ||
          record['name'] is! String ||
          record['timestamp'] is! int ||
          routes.any(
            (r) =>
                r is! Map || r['prefix'] is! String || r['next_hop'] is! String,
          )) {
        return '记录损坏';
      }
      return dead(owner) ? '检测到 ${routes.length} 条可能残留的 TUN 路由' : null;
    } on Object {
      return '记录损坏';
    }
  }

  Future<void> _scanRoutes() async {
    final dir = _protectedBin;
    if (dir == null || tunEnabled) return;
    final root = Platform.environment['SystemRoot']!;
    final netsh = p.join(root, 'System32', 'netsh.exe');
    final journal = File(p.join(p.dirname(dir), 'tun-routes.json'));
    staleRoutes = false;
    routeWarning = null;
    if (await journal.exists()) {
      routeWarning = journalWarning(
        await journal.readAsString(),
        journalOwnerDead,
      );
      staleRoutes = routeWarning != null;
      return;
    }
    for (final family in ['ipv4', 'ipv6']) {
      final result = await Process.run(netsh, [
        'interface',
        family,
        'show',
        'route',
      ]);
      if (result.exitCode != 0) {
        _log(LogSource.system, '无法读取 $family 路由。');
      } else if (RegExp(
        r'\bAvenRoute\b',
        caseSensitive: false,
      ).hasMatch(result.stdout as String)) {
        staleRoutes = true;
      }
    }
  }

  Future<void> recoverTun() => _operation(() async {
    if (portableTest) throw const FormatException('未签名测试版不支持 TUN。');
    final dir = await verifyKernel();
    final result = await Process.run(p.join(dir, 'AvenRoute.exe'), [
      '--recover-tun',
      if (routeWarning == '记录损坏') '--force',
    ]);
    final message = result.stdout.toString().trim();
    _log(LogSource.system, message);
    if (result.stderr.toString().trim().isNotEmpty) {
      _log(LogSource.system, result.stderr.toString().trim());
    }
    if (result.exitCode != 0) {
      throw FormatException('TUN 恢复失败：$message');
    }
    await _scanRoutes();
  });

  static String _linuxDataHome() {
    final xdg = Platform.environment['XDG_DATA_HOME'];
    if (xdg != null && p.isAbsolute(xdg)) return xdg;
    final home = Platform.environment['HOME'];
    if (home == null || !p.isAbsolute(home)) {
      throw StateError('请设置 HOME、XDG_DATA_HOME 或 KAZENLO_DATA_DIR。');
    }
    return p.join(home, '.local', 'share');
  }

  static int? _parsePort(String? address) {
    if (address == null) return null;
    final idx = address.lastIndexOf(':');
    if (idx < 0) return null;
    return int.tryParse(address.substring(idx + 1));
  }

  static Future<AppModel> load({
    String? bundledDirectory,
    Directory? profileDirectory,
  }) async {
    final windowsHost = Platform.isWindows && bundledDirectory == null;
    final dev = windowsHost && windowsDevelopment();
    final testBuild = windowsHost && windowsPortableTest();
    final secure = windowsHost && !dev && !testBuild;
    if (testBuild) await verifyKernel();
    final protectedBin = secure ? await verifyKernel() : null;
    final native = NativeCore(bundledDirectory: bundledDirectory);
    final jobError = native.installJob();
    if (jobError != 0) throw StateError('无法创建 Windows 进程清理任务（$jobError）。');
    late final String bin;
    late final Directory data;
    if (Platform.isAndroid) {
      final paths = await AndroidBridge.getPaths();
      bin = bundledDirectory ?? paths['nativeLibDir']!;
      data = profileDirectory ?? Directory(paths['filesDir']!);
    } else {
      bin = bundledDirectory ?? p.dirname(Platform.resolvedExecutable);
      final override = testBuild
          ? p.join(Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path, 'Kazenlo-Test')
          : dev
          ? p.join(bin, 'dev-profile')
          : Platform.environment['KAZENLO_DATA_DIR'];
      final portable = File(p.join(bin, 'portable.enabled')).existsSync();
      data =
          profileDirectory ??
          Directory(
            override ??
                (portable
                    ? p.join(bin, 'data')
                    : Platform.isLinux
                    ? p.join(_linuxDataHome(), 'kazenlo')
                    : p.join(
                        Platform.environment['LOCALAPPDATA'] ??
                            Directory.systemTemp.path,
                        'Kazenlo',
                      )),
          );
    }
    if (Platform.isLinux) {
      native.privateDirectory(data.absolute.path);
      final lockPath = p.join(data.absolute.path, 'session.lock');
      try {
        native.writePrivateFile(lockPath, '');
      } on FormatException {
        // Existing locks must remain on the same inode for other sessions.
        native.protectPrivateFile(lockPath);
      }
      native.protectPrivateFile(p.join(data.absolute.path, 'settings.json'));
    } else {
      await data.create(recursive: true);
    }

    final tomlFile = File(p.join(bin, 'avenroute.example.toml'));
    final exampleToml = Profile(
      'avenroute.example.toml',
      await tomlFile.exists()
          ? await tomlFile.readAsString()
          : 'socks5 = "127.0.0.1:1080"\nhttp_connect = "127.0.0.1:8080"\ndefault_action = "direct"\n',
    );
    final exampleYaml = testBuild
        ? const Profile(
            'default.yaml',
            'mixed-port: 17890\nallow-lan: false\nmode: rule\nexternal-controller: 127.0.0.1:0\nrules:\n  - MATCH,DIRECT\n',
          )
        : const Profile(
      'default.yaml',
      'mixed-port: 7890\nallow-lan: false\nmode: rule\nexternal-controller: 127.0.0.1:9090\nrules:\n  - MATCH,DIRECT\n',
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

    final model = AppModel._(
      native,
      data,
      bin,
      exampleYaml,
      exampleToml,
      instance,
    );
    model.dropReady = !windowsHost || windowsDropReady();
    model.accountChanged = secure && windowsAccountChanged();
    model.development = dev;
    model.portableTest = testBuild;
    if (testBuild) model.updateMessage = '未签名测试版仅使用随包内核。';
    if (dev) {
      model.updateMessage = '开发构建使用应用目录中的内核，已停用在线更新。';
      model._log(LogSource.system, windowsDevBanner());
    }
    model._protectedBin = protectedBin;
    if (protectedBin != null) {
      final legacy = Directory(p.join(data.path, 'kernels'));
      final retired = Directory(p.join(data.path, 'kernels.retired'));
      if (await FileSystemEntity.type(legacy.path, followLinks: false) ==
              FileSystemEntityType.directory &&
          !await retired.exists()) {
        try {
          await legacy.rename(retired.path);
        } on FileSystemException {
          model._log(LogSource.system, '旧内核缓存无法归档，已忽略。');
        }
      }
    }
    final settings = model._settings;
    if (await settings.exists()) {
      try {
        final json =
            jsonDecode(await settings.readAsString()) as Map<String, dynamic>;
        final saved = Profile.fromJson(json['saved'] as Map);
        final applied = Profile.fromJson(json['applied'] as Map);
        final mode = ThemeMode.values.byName(json['theme'] as String);
        final version = json['version'];
        final approved =
            secure &&
            version is String &&
            version != bundledVersion &&
            verifyUpdate(version);
        if (Platform.isWindows && version != bundledVersion && !approved) {
          model._log(LogSource.system, '已忽略未登记的内核版本，使用随包版本。');
        }
        model.saved = model.draft = saved;
        model.applied = applied;
        model.theme = mode;
        if (json['profiles'] is List) {
          model.profiles = (json['profiles'] as List)
              .whereType<Map>()
              .map(StoredProfile.fromJson)
              .toList();
        }
        model.activeProfileId = json['activeProfileId'] as String?;
        if (json['selectedProxies'] is Map) {
          model.selectedProxies = (json['selectedProxies'] as Map).map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          );
        }
        model.version = approved ? version : bundledVersion;
      } catch (error) {
        final backup =
            'settings-invalid-${DateTime.now().millisecondsSinceEpoch}.json';
        await settings.rename(p.join(data.path, backup));
        model.applyFailure = '本地设置无法读取，已保留备份并使用示例配置。';
        model._log(LogSource.system, '$error');
      }
    }
    if (model.profiles.isEmpty && model.saved.name != 'default.yaml') {
      final migrated = StoredProfile(
        id: 'migrated-${DateTime.now().millisecondsSinceEpoch}',
        name: model.saved.name,
        text: model.saved.text,
        updatedAt: DateTime.now().toIso8601String(),
      );
      model.profiles = [migrated];
      model.activeProfileId = migrated.id;
    }
    if (Platform.isLinux) {
      model._initializeLinuxSystemProxy();
      return model;
    }
    if (!Platform.isWindows || dev || testBuild) return model;
    try {
      if (protectedBin != null &&
          await File(p.join(data.path, 'sysproxy-backup.json')).exists()) {
        model._log(LogSource.system, '已忽略旧的用户目录代理备份，请核对系统代理。');
      }
      await model._scanRoutes();
      if (model.accountChanged) return model;
      final rec = native.recoverSystemProxy(model._sysProxyBackupPath);
      if (rec['recovered'] == true) {
        model._log(LogSource.system, '检测到上次异常退出残留的系统代理，已自动恢复原有 Windows 代理设置。');
      }
    } catch (error) {
      model._log(LogSource.system, '启动恢复系统代理检查失败：$error');
    }
    return model;
  }

  void _initializeLinuxSystemProxy() {
    try {
      final result = native.recoverSystemProxy(_sysProxyBackupPath);
      if (result['skipped_external'] == true) {
        _reportLinuxProxyOperation('检测到外部代理设置变更，未覆盖当前桌面设置。');
      } else if (result['recovered'] == true) {
        _log(LogSource.system, '已从上次会话恢复原有桌面代理设置。');
      }
    } catch (error) {
      _linuxProxyRestorePending = File(_sysProxyBackupPath).existsSync();
      _reportLinuxProxyOperation('启动时无法恢复桌面代理设置：${_message(error)}');
    }
    try {
      // Probe the same backend used for readback without changing settings.
      // With no running listener, the returned match is not a runtime status.
      native.systemProxyStatus('127.0.0.1:1');
      _linuxProxyAvailable = true;
    } catch (error) {
      _linuxProxyAvailabilityError = '当前无法使用桌面系统代理：${_message(error)}';
    }
  }

  String? get _linuxSystemProxyEndpoint {
    if (!running) return null;
    // GNOME configures HTTP, HTTPS and SOCKS to one endpoint. An HTTP-only
    // listener cannot also serve applications that choose the SOCKS setting.
    final endpoint = CoreProcess.localAddress(core.mixed);
    if (endpoint == null || !endpoint.startsWith('127.0.0.1:')) return null;
    final port = _parsePort(endpoint);
    return port != null && port > 0 && port <= 65535 ? endpoint : null;
  }

  void _refreshLinuxSystemProxyStatus() {
    if (!Platform.isLinux || !_linuxProxyAvailable) return;
    final endpoint = _linuxSystemProxyEndpoint;
    bool? active;
    String? error;
    if (running && endpoint == null) {
      error = '当前配置没有可用于桌面代理的 IPv4 回环 Mixed 监听地址。';
    } else if (endpoint != null) {
      try {
        active = native.systemProxyStatus(endpoint);
        if (!active && wantSystemProxy) {
          error = '桌面代理设置已更改，不再匹配 Kazenlo 的监听地址。';
        }
      } catch (failure) {
        error = '无法读取桌面代理设置：${_message(failure)}';
      }
    }
    final changed =
        _linuxSystemProxyReadback != active || _linuxProxyStatusError != error;
    _linuxSystemProxyReadback = active;
    _linuxProxyStatusError = error;
    systemProxy = active == true;
    if (changed) notifyListeners();
  }

  void _reportLinuxProxyOperation(String message) {
    _linuxProxyOperationNotice = message;
    _log(LogSource.system, message);
  }

  void _enableLinuxSystemProxy() {
    final endpoint = _linuxSystemProxyEndpoint;
    if (endpoint == null) {
      throw const FormatException('需要正在运行的 IPv4 回环 Mixed 监听端口。请检查配置，或使用手动代理。');
    }
    // A native write may have saved a backup before failing. Track cleanup
    // separately from whether the desktop currently points at the listener.
    _linuxProxyRestorePending = true;
    try {
      native.setSystemProxy(
        enable: true,
        server: endpoint,
        statePath: _sysProxyBackupPath,
      );
    } catch (_) {
      _linuxProxyRestorePending = File(_sysProxyBackupPath).existsSync();
      _refreshLinuxSystemProxyStatus();
      rethrow;
    }
    wantSystemProxy = true;
    _refreshLinuxSystemProxyStatus();
    if (!systemProxy) {
      throw const FormatException('未能确认桌面代理指向 Kazenlo；请检查桌面设置，或关闭开关以尝试恢复。');
    }
    _log(LogSource.system, '已确认桌面代理指向 $endpoint。');
  }

  bool _restoreLinuxSystemProxy() {
    wantSystemProxy = false;
    if (!_linuxProxyRestorePending) return true;
    try {
      final result = native.setSystemProxy(
        enable: false,
        statePath: _sysProxyBackupPath,
      );
      _linuxProxyRestorePending = false;
      _linuxProxyOperationNotice = null;
      if (result['skipped_external'] == true) {
        _reportLinuxProxyOperation('检测到外部代理设置变更，未覆盖当前桌面设置。');
      } else if (result['restored'] == true) {
        _log(LogSource.system, '已恢复原有桌面代理设置。');
      }
      return true;
    } catch (error) {
      _reportLinuxProxyOperation('无法恢复桌面代理设置：${_message(error)}');
      return false;
    }
  }

  void _onCoreChanged() {
    if (!running) {
      _controller?.dispose();
      _controller = null;
      _runtimeGeneration++;
      proxies = const {};
      groupOrder = const [];
      traffic = const TrafficSnapshot(
        uploadTotal: 0,
        downloadTotal: 0,
        activeConnections: 0,
      );
      if (Platform.isLinux) {
        _linuxSystemProxyReadback = null;
        systemProxy = false;
        _linuxProxyStatusError = null;
        if (_linuxProxyRestorePending &&
            (core.phase == CorePhase.failed ||
                (core.phase == CorePhase.stopping && _shutdown == null))) {
          _restoreLinuxSystemProxy();
        }
      } else if (systemProxy && !_restartingCore) {
        if (Platform.isAndroid) {
          unawaited(AndroidBridge.stopVpn());
        } else {
          try {
            native.setSystemProxy(
              enable: false,
              statePath: _sysProxyBackupPath,
            );
          } catch (_) {}
        }
        systemProxy = false;
        wantSystemProxy = false;
      }
    }
    notifyListeners();
  }

  void startUpdates() {
    _updatesStarted = true;
    if (supportsCoreUpdates) {
      _updateTimer ??= Timer.periodic(
        const Duration(hours: 6),
        (_) => unawaited(checkUpdates()),
      );
    }
    if (!Platform.isWindows || _runtimePolling) _startRuntimePolling();
    unawaited(checkUpdates());
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  void _startRuntimePolling() {
    _pollTimer ??= Timer.periodic(
      Duration(seconds: Platform.isWindows ? 4 : 2),
      (_) => unawaited(_pollRuntime()),
    );
  }

  void setRuntimePolling(bool enabled) {
    if (!Platform.isWindows || _runtimePolling == enabled) return;
    _runtimePolling = enabled;
    if (!enabled) {
      _pollTimer?.cancel();
      _pollTimer = null;
    } else if (_updatesStarted && !_disposed && _shutdown == null) {
      _startRuntimePolling();
      unawaited(_pollRuntime());
    }
  }

  /// Restore the desktop proxy and stop the owned child before window exit.
  Future<void> shutdown() => _shutdown ??= _shutdownInternal();

  Future<void> _shutdownInternal() async {
    _updateTimer?.cancel();
    _pollTimer?.cancel();
    try {
      final pending = _activeOperation;
      if (pending != null) await pending.future;
      final restoreError = Platform.isLinux && !_restoreLinuxSystemProxy()
          ? _linuxProxyOperationNotice
          : null;
      await core.stop();
      if (restoreError != null) throw StateError(restoreError);
    } finally {
      if (Platform.isLinux) await _instance.close();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _controller?.dispose();
    _logFlush?.cancel();
    logRevision.dispose();
    _updateTimer?.cancel();
    _pollTimer?.cancel();
    if (!Platform.isLinux && systemProxy) {
      if (Platform.isAndroid) {
        unawaited(AndroidBridge.stopVpn());
      } else {
        try {
          native.setSystemProxy(enable: false, statePath: _sysProxyBackupPath);
        } catch (_) {}
      }
    }
    if (Platform.isLinux) {
      unawaited(shutdown().catchError((Object _) {}));
    } else {
      unawaited(_instance.close());
    }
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
    _snapshot = null;
    if (logsVisible && !_disposed) {
      _logFlush ??= Timer(const Duration(milliseconds: 150), () {
        _logFlush = null;
        if (logsVisible && !_disposed) logRevision.value++;
      });
    }
  }

  Future<void> _persist({
    Profile? saved,
    Profile? applied,
    ThemeMode? theme,
    String? version,
    List<StoredProfile>? profiles,
    String? activeProfileId,
    bool updateActiveId = false,
    Map<String, String>? selectedProxies,
  }) async {
    final temp = File(
      p.join(data.path, 'settings-$pid-${_generateApiSecret()}.tmp'),
    );
    final text = jsonEncode({
      'saved': (saved ?? this.saved).toJson(),
      'applied': (applied ?? this.applied).toJson(),
      'theme': (theme ?? this.theme).name,
      'version': version ?? this.version,
      'profiles': (profiles ?? this.profiles).map((e) => e.toJson()).toList(),
      'activeProfileId': updateActiveId
          ? activeProfileId
          : this.activeProfileId,
      'selectedProxies': selectedProxies ?? this.selectedProxies,
    });
    if (Platform.isLinux) {
      native.writePrivateFile(temp.path, text);
    } else {
      await temp.writeAsString(text, flush: true);
    }
    try {
      await temp.rename(_settings.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<void> _operation(Future<void> Function() action) async {
    if (busy || _disposed || _shutdown != null) return;
    busy = true;
    if (Platform.isLinux) applyFailure = null;
    final completion = _activeOperation = Completer<void>();
    notifyListeners();
    try {
      await action();
    } catch (error) {
      final msg = _message(error);
      if (Platform.isLinux) applyFailure = msg;
      configurationMessage = msg;
      proxyMessage = msg;
      _log(LogSource.system, msg);
    } finally {
      busy = false;
      _activeOperation = null;
      completion.complete();
      notifyListeners();
    }
  }

  static String _message(Object error) =>
      error is FormatException ? error.message : '$error';

  Future<void> save() => _operation(() async {
    final updatedProfiles = _syncActiveProfileText(draft);
    await _persist(saved: draft, profiles: updatedProfiles);
    profiles = updatedProfiles;
    saved = draft;
    configurationMessage = '已保存草稿。';
  });

  List<StoredProfile> _syncActiveProfileText(Profile profile) {
    if (activeProfileId == null) return profiles;
    return [
      for (final item in profiles)
        if (item.id == activeProfileId)
          item.copyWith(
            name: profile.name,
            text: profile.text,
            updatedAt: DateTime.now().toIso8601String(),
          )
        else
          item,
    ];
  }

  Future<void> setTheme(ThemeMode mode) => _operation(() async {
    await _persist(theme: mode);
    theme = mode;
  });

  Future<void> toggleCore() => _operation(() async {
    applyFailure = null;
    if (core.hasProcess) {
      wantSystemProxy = false;
      if (Platform.isLinux) {
        if (!_restoreLinuxSystemProxy()) return;
      } else if (systemProxy) {
        if (Platform.isAndroid) {
          try {
            await AndroidBridge.stopVpn();
            systemProxy = false;
          } catch (_) {}
        } else {
          try {
            native.setSystemProxy(
              enable: false,
              statePath: _sysProxyBackupPath,
            );
            systemProxy = false;
          } catch (_) {}
        }
      }
      await core.stop();
      return;
    }
    try {
      await _launch(applied, version);
      await refreshRuntimeState(restoreSelections: true);
    } catch (error) {
      applyFailure = _message(error);
    }
  });

  Future<void> setSystemProxy(bool enable) => _operation(() async {
    if (accountChanged) throw const FormatException('当前账户与发起账户不同，系统代理已禁用。');
    if (Platform.isLinux) {
      if (!enable) {
        _restoreLinuxSystemProxy();
        _refreshLinuxSystemProxyStatus();
      } else if (supportsSystemProxy && !_linuxProxyRestorePending) {
        _linuxProxyOperationNotice = null;
        try {
          if (!running) await _launch(applied, version);
          _enableLinuxSystemProxy();
          await refreshRuntimeState(restoreSelections: true);
        } catch (error) {
          _reportLinuxProxyOperation('无法开启系统代理：${_message(error)}');
        }
      }
      return;
    }
    if (!supportsSystemProxy) {
      wantSystemProxy = systemProxy = false;
      throw const FormatException(
        '此平台不支持系统代理。请启动内核后在应用中手动设置本地 HTTP 或 SOCKS5 代理。',
      );
    }
    if (enable) {
      wantSystemProxy = true;
      if (!running) {
        await _launch(applied, version);
        await refreshRuntimeState(restoreSelections: true);
      }
      final server = core.systemProxyAddress;
      if (server == null) {
        wantSystemProxy = false;
        throw const FormatException('当前配置没有监听 HTTP 或 Mixed 端口，无法开启代理。');
      }
      if (Platform.isAndroid) {
        final port = _parsePort(server);
        if (port == null || port <= 0) {
          wantSystemProxy = false;
          throw const FormatException('无法解析本地代理端口。');
        }
        final started = await AndroidBridge.startVpn(port);
        if (!started) {
          wantSystemProxy = false;
          throw const FormatException('未授予 Android VPN 权限，已取消开启。');
        }
        systemProxy = true;
        _log(LogSource.system, '已开启 Android VPN 代理（本地端口 $port）');
      } else {
        native.setSystemProxy(
          enable: true,
          server: server,
          statePath: _sysProxyBackupPath,
        );
        systemProxy = true;
        _log(LogSource.system, '已开启 Windows 系统代理：$server');
      }
    } else {
      wantSystemProxy = false;
      if (Platform.isAndroid) {
        await AndroidBridge.stopVpn();
        systemProxy = false;
        _log(LogSource.system, '已关闭 Android VPN 代理。');
      } else {
        native.setSystemProxy(enable: false, statePath: _sysProxyBackupPath);
        systemProxy = false;
        _log(LogSource.system, '已关闭 Windows 系统代理并恢复原有系统设置。');
      }
    }
  });

  Future<void> setTunMode(bool enable) => _operation(() async {
    if (portableTest) throw const FormatException('未签名测试版不支持 TUN。');
    if (Platform.isLinux) {
      throw const FormatException(
        'Linux TUN 启动失败：随包内核没有 Linux TUN 后端，本版本也未安装提权 helper。'
        '即使系统有 pkexec，也无法启动。请使用系统代理或本地 HTTP/SOCKS5 代理。',
      );
    }
    final profile = applied;
    if (!profile.isYaml) {
      throw const FormatException('请先应用一份 Mihomo YAML 配置，再开启 TUN。');
    }

    final previousProfile = _windowsTunProfile;
    final previousOverride = _windowsTunOverride;
    final wasRunning = running;
    _windowsTunProfile = profile;
    _windowsTunOverride = enable;
    applyFailure = null;
    try {
      if (core.hasProcess) await core.stop();
      await _launch(profile, version);
      if (enable && !await core.waitForTunReady()) {
        throw FormatException(core.tunError ?? '内核未报告 TUN 网卡就绪。');
      }
      if (!enable && core.tunDevice != null) {
        throw const FormatException('内核没有关闭 TUN。');
      }
      await refreshRuntimeState(restoreSelections: true);
      configurationMessage = enable ? tunStatus : '已关闭 TUN 虚拟网卡。';
      _log(LogSource.system, configurationMessage!);
    } catch (error) {
      _windowsTunProfile = previousProfile;
      _windowsTunOverride = previousOverride;
      applyFailure = 'TUN ${enable ? '启动' : '关闭'}失败：${_message(error)}';
      if (core.hasProcess) await core.stop();
      await _restore(profile, version, wasRunning);
      configurationMessage = applyFailure;
    }
  });

  Future<void> setRouteMode(String mode) async {
    final api = _api;
    if (api == null || !running) {
      if (Platform.isLinux) {
        proxyMessage = '请启动启用了控制 API 的 YAML 配置后切换模式。';
        notifyListeners();
        return;
      }
      routeMode = mode;
      notifyListeners();
      return;
    }
    if (busy || !const {'rule', 'global', 'direct'}.contains(mode)) return;
    final generation = _runtimeGeneration;
    try {
      await api.patchMode(mode);
      if (_runtimeGeneration != generation) return;
      routeMode = mode;
      _log(LogSource.system, '已切换运行模式为：$mode');
      notifyListeners();
    } catch (error) {
      proxyMessage = '切换模式失败：${_message(error)}';
      notifyListeners();
    }
  }

  Future<void> selectProxy(String groupName, String memberName) async {
    final api = _api;
    if (api == null || !running || busy) return;
    final generation = _runtimeGeneration;
    try {
      await api.selectProxy(groupName, memberName);
      if (_runtimeGeneration != generation) return;
      selectedProxies[groupName] = memberName;
      await _persist(selectedProxies: selectedProxies);
      proxyMessage = '已将「$groupName」切换为「$memberName」。';
      await refreshRuntimeState();
    } catch (error) {
      proxyMessage = '切换节点失败：${_message(error)}';
      notifyListeners();
    }
  }

  Future<bool> testDelay(String proxyName, {bool notify = true}) async {
    final api = _api;
    final generation = _runtimeGeneration;
    if (api == null || !running) return false;
    try {
      final ms = await api.testDelay(proxyName);
      if (_disposed || generation != _runtimeGeneration) return false;
      final ok = ms != null && ms >= 0;
      liveDelays[proxyName] = ok ? ms : -1;
      if (ok) {
        liveDelayErrors.remove(proxyName);
      } else {
        liveDelayErrors[proxyName] = '控制接口未返回有效延迟。';
      }
      if (notify) notifyListeners();
      return ok;
    } catch (error) {
      if (_disposed || generation != _runtimeGeneration) return false;
      liveDelays[proxyName] = -1;
      liveDelayErrors[proxyName] = _message(error);
      if (notify) notifyListeners();
      return false;
    }
  }

  Future<void> testGroupDelays(String groupName) async {
    final group = proxies[groupName];
    if (group == null || testingDelays || !running) return;
    final generation = _runtimeGeneration;
    testingDelays = true;
    proxyMessage = '正在测速「$groupName」…';
    notifyListeners();
    try {
      final targets = group.all.where((m) => m != 'REJECT').toList();
      var okCount = 0;
      var failCount = 0;
      const batchSize = 12;
      for (var i = 0; i < targets.length; i += batchSize) {
        final slice = targets.sublist(
          i,
          (i + batchSize).clamp(0, targets.length),
        );
        final results = await Future.wait(
          slice.map((member) => testDelay(member, notify: false)),
        );
        if (_disposed || generation != _runtimeGeneration) return;
        notifyListeners();
        for (final ok in results) {
          if (ok) {
            okCount++;
          } else {
            failCount++;
          }
        }
      }
      await refreshRuntimeState();
      if (_disposed || generation != _runtimeGeneration) return;
      proxyMessage =
          '「$groupName」测速完成：成功 $okCount / 失败 $failCount（悬停失败卡片可查看原因）。';
    } finally {
      testingDelays = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> switchProfile(String id) => _operation(() async {
    final target = profiles.firstWhere(
      (item) => item.id == id,
      orElse: () => throw const FormatException('找不到目标配置。'),
    );
    final previousDraft = draft;
    final previousSaved = saved;
    final previousActiveId = activeProfileId;
    final next = target.toProfile();
    await _applyProfileInternal(next, autoStart: !Platform.isLinux);
    if (applyFailure == null) {
      draft = next;
      saved = next;
      activeProfileId = target.id;
      await _persist(
        saved: next,
        applied: next,
        activeProfileId: target.id,
        updateActiveId: true,
      );
      configurationMessage = '已切换并应用配置「${target.name}」。';
    } else {
      draft = previousDraft;
      saved = previousSaved;
      activeProfileId = previousActiveId;
    }
  });

  Future<void> refreshProfile(String id) => _operation(() async {
    final index = profiles.indexWhere((item) => item.id == id);
    if (index < 0) throw const FormatException('找不到要刷新的订阅配置。');
    final existing = profiles[index];
    final url = existing.sourceUrl;
    if (url == null || url.trim().isEmpty) {
      throw const FormatException('此配置不是远程订阅，无法在线刷新。');
    }
    configurationMessage = '正在刷新订阅「${existing.name}」…';
    notifyListeners();

    // Fetch & parse first; on any failure, existing profile stays untouched!
    final rawText = await SubscriptionFetcher.fetch(
      url,
      httpsOnly: Platform.isLinux,
    );
    final res = native.importNodes(rawText, existingYaml: null);
    final yaml = res['yaml'] as String;
    if (Platform.isLinux) native.parse(yaml);
    final added = (res['added'] as int?) ?? 0;
    final updated = existing.copyWith(
      text: yaml,
      updatedAt: DateTime.now().toIso8601String(),
    );
    final nextList = [...profiles];
    nextList[index] = updated;
    profiles = nextList;

    if (activeProfileId == updated.id) {
      final nextProfile = updated.toProfile();
      draft = nextProfile;
      saved = nextProfile;
      await _persist(saved: nextProfile, profiles: nextList);
      await _applyProfileInternal(nextProfile, autoStart: running);
    } else {
      await _persist(profiles: nextList);
    }
    if (activeProfileId != updated.id || applyFailure == null) {
      configurationMessage = '订阅「${updated.name}」刷新成功（共 $added 个节点）。';
    }
  });

  Future<void> deleteProfile(String id) => _operation(() async {
    final nextList = profiles.where((item) => item.id != id).toList();
    profiles = nextList;
    if (activeProfileId == id) {
      if (nextList.isNotEmpty) {
        final fallback = nextList.first;
        activeProfileId = fallback.id;
        draft = fallback.toProfile();
        saved = draft;
        await _persist(
          saved: draft,
          profiles: nextList,
          activeProfileId: fallback.id,
          updateActiveId: true,
        );
        await _applyProfileInternal(draft, autoStart: running);
      } else {
        activeProfileId = null;
        draft = exampleYaml;
        saved = exampleYaml;
        await _persist(
          saved: exampleYaml,
          profiles: nextList,
          activeProfileId: null,
          updateActiveId: true,
        );
      }
    } else {
      await _persist(profiles: nextList);
    }
    configurationMessage = '已删除配置。';
  });

  static const _maxLocalConfigBytes = 8 * 1024 * 1024;

  Future<void> importLocalFile(File file) => _operation(() async {
    if (await FileSystemEntity.type(file.path) != FileSystemEntityType.file) {
      throw const FormatException('请选择普通配置文件。');
    }
    final bytes = <int>[];
    await for (final chunk in file.openRead()) {
      if (bytes.length + chunk.length > _maxLocalConfigBytes) {
        throw const FormatException('配置文件大小不能超过 8 MiB。');
      }
      bytes.addAll(chunk);
    }
    final source = utf8.decode(bytes);
    final profile = Profile(p.basename(file.path), source);
    native.parse(source);
    await _saveLocalImport(profile);
  });

  Future<void> _saveLocalImport(Profile profile) async {
    final stored = StoredProfile(
      id: 'local-${_generateApiSecret()}',
      name: profile.name,
      text: profile.text,
      updatedAt: DateTime.now().toIso8601String(),
    );
    final nextProfiles = [stored, ...profiles];
    await _persist(
      saved: profile,
      profiles: nextProfiles,
      activeProfileId: stored.id,
      updateActiveId: true,
    );
    profiles = nextProfiles;
    activeProfileId = stored.id;
    draft = saved = profile;
    await _applyProfileInternal(profile);
  }

  Future<void> importNodes(
    String raw, {
    String? profileName,
    bool applyNow = true,
  }) => _operation(() async {
    final existing =
        profileName == null &&
            draft.isYaml &&
            !(Platform.isLinux && draft == exampleYaml)
        ? draft.text
        : null;
    final res = native.importNodes(raw, existingYaml: existing);
    final yaml = res['yaml'] as String;
    if (Platform.isLinux) native.parse(yaml);
    final added = (res['added'] as int?) ?? 0;
    final warnings = ((res['warnings'] as List<dynamic>?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final name =
        profileName ??
        (draft.isYaml && draft.name != 'default.yaml'
            ? draft.name
            : 'imported-mihomo.yaml');
    final now = DateTime.now().toIso8601String();
    final id = 'local-${DateTime.now().millisecondsSinceEpoch}';
    final stored = StoredProfile(
      id: id,
      name: name,
      text: yaml,
      updatedAt: now,
    );
    final nextProfiles = [stored, ...profiles];
    final next = stored.toProfile();
    profiles = nextProfiles;
    activeProfileId = stored.id;
    draft = next;
    await _persist(
      saved: next,
      profiles: nextProfiles,
      activeProfileId: stored.id,
      updateActiveId: true,
    );
    saved = next;
    final warnSuffix = warnings.isEmpty ? '' : '\n${warnings.join('\n')}';
    proxyMessage = '成功导入 $added 个节点。$warnSuffix';
    configurationMessage = proxyMessage;
    if (applyNow) {
      await _applyProfileInternal(next, autoStart: !Platform.isLinux);
    }
  });

  Future<void> importSubscriptionUrl(
    String url, {
    String? customName,
    bool applyNow = true,
  }) => _operation(() async {
    final trimmed = url.trim();
    configurationMessage = '正在拉取订阅…';
    proxyMessage = configurationMessage;
    notifyListeners();
    final rawText = await SubscriptionFetcher.fetch(
      trimmed,
      httpsOnly: Platform.isLinux,
    );
    final res = native.importNodes(rawText, existingYaml: null);
    final yaml = res['yaml'] as String;
    if (Platform.isLinux) native.parse(yaml);
    final added = (res['added'] as int?) ?? 0;
    final warnings = ((res['warnings'] as List<dynamic>?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final uri = Uri.tryParse(trimmed);
    final host = uri?.host.isNotEmpty == true ? uri!.host : 'subscription';
    final name = (customName != null && customName.trim().isNotEmpty)
        ? customName.trim()
        : '$host.yaml';
    final now = DateTime.now().toIso8601String();

    final existingIdx = profiles.indexWhere((p) => p.sourceUrl == trimmed);
    late final StoredProfile stored;
    late final List<StoredProfile> nextProfiles;
    if (existingIdx >= 0) {
      stored = profiles[existingIdx].copyWith(
        name: name,
        text: yaml,
        updatedAt: now,
      );
      nextProfiles = [...profiles];
      nextProfiles[existingIdx] = stored;
    } else {
      stored = StoredProfile(
        id: 'sub-${DateTime.now().millisecondsSinceEpoch}',
        name: name,
        text: yaml,
        sourceUrl: trimmed,
        updatedAt: now,
      );
      nextProfiles = [stored, ...profiles];
    }

    final next = stored.toProfile();
    profiles = nextProfiles;
    activeProfileId = stored.id;
    draft = next;
    await _persist(
      saved: next,
      profiles: nextProfiles,
      activeProfileId: stored.id,
      updateActiveId: true,
    );
    saved = next;
    final warnSuffix = warnings.isEmpty ? '' : '\n${warnings.join('\n')}';
    configurationMessage = '已从订阅导入「$name」（共 $added 个节点）。$warnSuffix';
    proxyMessage = configurationMessage;
    if (applyNow) {
      await _applyProfileInternal(next, autoStart: !Platform.isLinux);
    }
  });

  Future<void> refreshRuntimeState({bool restoreSelections = false}) async {
    _refreshLinuxSystemProxyStatus();
    final api = _api;
    if (api == null || !running) return;
    final generation = _runtimeGeneration;
    try {
      final cfg = await api.getConfigs();
      final payload = await api.getProxies();
      if (_runtimeGeneration != generation) return;
      if (cfg['mode'] is String) {
        routeMode = cfg['mode'] as String;
      }
      proxies = payload.proxies;
      groupOrder = payload.groupOrder;
      if (restoreSelections && selectedProxies.isNotEmpty) {
        var restoredAny = false;
        for (final entry in selectedProxies.entries.toList()) {
          if (_runtimeGeneration != generation) return;
          final group = proxies[entry.key];
          if (group != null &&
              group.isGroup &&
              group.all.contains(entry.value) &&
              group.now != entry.value) {
            try {
              await api.selectProxy(entry.key, entry.value);
              restoredAny = true;
            } catch (_) {}
          }
        }
        if (restoredAny) {
          final updated = await api.getProxies();
          if (_runtimeGeneration != generation) return;
          proxies = updated.proxies;
          groupOrder = updated.groupOrder;
        }
      }
      final snapshot = await api.getConnections();
      if (_runtimeGeneration != generation) return;
      traffic = snapshot;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _pollRuntime() async {
    if (!busy) _refreshLinuxSystemProxyStatus();
    final api = _api;
    if (api == null || !running || _runtimePollInProgress) return;
    _runtimePollInProgress = true;
    final generation = _runtimeGeneration;
    try {
      final snapshot = await api.getConnections();
      if (_runtimeGeneration != generation || _disposed) return;
      final previous = traffic;
      final changed =
          previous.uploadTotal != snapshot.uploadTotal ||
          previous.downloadTotal != snapshot.downloadTotal ||
          previous.activeConnections != snapshot.activeConnections;
      traffic = snapshot;
      if (changed) notifyListeners();
    } catch (_) {
    } finally {
      _runtimePollInProgress = false;
    }
  }

  Future<int> _allocateFreePort() async {
    final sock = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = sock.port;
    await sock.close();
    return port;
  }

  static String _generateApiSecret() {
    final rng = Random.secure();
    return List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<String> _prepareYamlForLaunch(String text, ParsedConfig parsed) async {
    var updated = text.startsWith('\uFEFF') ? text.substring(1) : text;
    final bindHost = parsed.allowLan ? '0.0.0.0' : '127.0.0.1';
    if (parsed.mixedPort > 0) {
      final err = native.portError('$bindHost:${parsed.mixedPort}');
      if (err == 10048 || err == 10013 || err == 98 || err == 13) {
        final free = await _allocateFreePort();
        _log(
          LogSource.system,
          'Mixed 端口 ${parsed.mixedPort} 已被其他软件占用，本次运行自动改用 $free。',
        );
        updated = updated.replaceFirst(
          RegExp(r'^mixed-port\s*:.*$', multiLine: true),
          'mixed-port: $free',
        );
      }
    }
    if (Platform.isWindows && parsed.externalController == null) {
      updated = 'external-controller: 127.0.0.1:0\n$updated';
      parsed = ParsedConfig.fromMap(native.parse(updated));
    }
    if (parsed.externalController != null) {
      final ctrl = parsed.externalController!.trim();
      final colonIdx = ctrl.lastIndexOf(':');
      final rawHost = colonIdx > 0 ? ctrl.substring(0, colonIdx) : '127.0.0.1';
      var port = colonIdx >= 0
          ? (int.tryParse(ctrl.substring(colonIdx + 1)) ?? 9090)
          : 9090;
      var changedCtrl = rawHost != '127.0.0.1' && rawHost != 'localhost';
      if (port > 0) {
        final err = native.portError('127.0.0.1:$port');
        if (err == 10048 || err == 10013 || err == 98 || err == 13) {
          final free = await _allocateFreePort();
          _log(
            LogSource.system,
            'API 端口 $port 已被其他软件占用，本次运行自动改用 127.0.0.1:$free。',
          );
          port = free;
          changedCtrl = true;
        }
      }
      if (changedCtrl) {
        updated = updated.replaceFirst(
          RegExp(r'^external-controller\s*:.*$', multiLine: true),
          'external-controller: 127.0.0.1:$port',
        );
      }
      // Enforce loopback-only + per-session random secret if config omits one
      if (parsed.secret == null || parsed.secret!.isEmpty) {
        final generated = _generateApiSecret();
        _activeSecret = generated;
        if (RegExp(r'^secret\s*:.*$', multiLine: true).hasMatch(updated)) {
          updated = updated.replaceFirst(
            RegExp(r'^secret\s*:.*$', multiLine: true),
            'secret: "$generated"',
          );
        } else {
          updated = 'secret: "$generated"\n$updated';
        }
      }
    }
    return updated;
  }

  String? ruleWarning;
  String? ruleSummary;
  bool get canDiagnose => Platform.isWindows && running && core.apiUrl != null;
  Future<String> diagnose(String host, int port, bool udp) async {
    final client = _api;
    if (client == null || host.trim().isEmpty || port < 1 || port > 65535) {
      throw const FormatException('请启动内核并输入域名或 IP 和有效端口。');
    }
    final result = await client.diagnose(host.trim(), port, udp);
    final mode = result['mode']?.toString().toLowerCase();
    if (mode == 'direct' || mode == 'global') {
      return "当前为 ${mode == 'direct' ? 'Direct' : 'Global'} 模式，规则未参与匹配";
    }
    final index = result['index'];
    return index == 0
        ? '默认策略 → ${result["target"]}'
        : '第 $index 条 → ${result["target"]}';
  }

  Future<void> _inspectRules() async {
    ruleWarning = null;
    ruleSummary = null;
    final client = _api;
    if (!Platform.isWindows || client == null) return;
    try {
      final report = await client.rules();
      final rows = report['rules'] as List;
      final counts = <String, int>{};
      for (final row in rows.where((r) => r['active'] == false)) {
        final type = row['type'].toString();
        counts[type] = (counts[type] ?? 0) + 1;
        _log(
          LogSource.system,
          '规则 #${row["index"]} 未生效 · ${row["reason"]}\n${row["raw"]}',
        );
      }
      ruleSummary =
          '共 ${report["total"]} 条规则 · 已生效 ${report["active"]} · 未生效 ${report["inactive"]}';
      _log(LogSource.system, ruleSummary!);
      if (counts.isNotEmpty) {
        final reasons = (report['reasons'] as Map).keys.join('、');
        ruleWarning =
            '${report["inactive"]} 条规则未生效：${counts.entries.map((e) => "${e.key}×${e.value}").join("、")}（$reasons）';
      }
    } catch (e) {
      ruleWarning = '未能读取规则体检结果';
      _log(LogSource.system, '$ruleWarning：$e');
    }
    notifyListeners();
  }

  Future<void> _launch(Profile profile, String version) async {
    var parsed = ParsedConfig.fromMap(native.parse(profile.text));
    _activeSecret = parsed.secret;
    var launchText = profile.text;
    final ext = parsed.isYaml ? 'yaml' : 'toml';
    if (parsed.isYaml) {
      if (Platform.isLinux) {
        final secret = _generateApiSecret();
        final runtime = native.prepareLinuxYaml(launchText, secret);
        launchText = runtime['yaml'] as String;
        parsed = ParsedConfig.fromMap(native.parse(launchText));
        _activeSecret = secret;
        if (runtime['adjusted_mixed_port'] case final int port) {
          _log(LogSource.system, 'Mixed 端口 $port 不可用，本次运行自动选择空闲端口。');
        }
      } else {
        launchText = await _prepareYamlForLaunch(launchText, parsed);
        if (Platform.isWindows) {
          parsed = ParsedConfig.fromMap(native.parse(launchText));
        }
      }
    }
    routeMode = parsed.mode;
    final snapshot = File(
      p.join(data.absolute.path, 'running-$pid-${_generateApiSecret()}.$ext'),
    );
    if (Platform.isLinux) {
      native.writePrivateFile(snapshot.path, launchText);
    } else {
      await snapshot.writeAsString(launchText, flush: true);
    }
    try {
      final executable = _executable(version);
      if (_protectedBin != null || portableTest) await verifyKernel();
      await core.launch(
        executable,
        snapshot,
        version,
        parsed,
        tunOverride: portableTest ? false : identical(profile, _windowsTunProfile)
            ? _windowsTunOverride
            : null,
      );
      if (Platform.isWindows) await _inspectRules();
    } finally {
      try {
        for (var retry = 0; retry < 4; retry++) {
          try {
            await snapshot.delete();
            break;
          } on FileSystemException {
            if (retry == 3) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        }
      } on FileSystemException catch (error) {
        _log(LogSource.system, '无法删除临时配置。$error');
      }
    }
  }

  Future<void> _applyProfileInternal(
    Profile candidate, {
    bool autoStart = false,
  }) async {
    final previous = applied;
    final previouslyRunning = running;
    final wasRunning = previouslyRunning || autoStart;
    var keepSysProxy = wantSystemProxy;
    if (Platform.isLinux && _linuxProxyRestorePending) {
      _refreshLinuxSystemProxyStatus();
      keepSysProxy = keepSysProxy && systemProxy;
      // Do not stop a working core if its desktop proxy could be left stale.
      if (!_restoreLinuxSystemProxy()) {
        configurationMessage = applyFailure = '未应用配置。请先恢复桌面代理设置。';
        return;
      }
      if (_linuxProxyOperationNotice != null) keepSysProxy = false;
    }
    _restartingCore = true;
    try {
      if (core.hasProcess) await core.stop();
      liveDelays.clear();
      liveDelayErrors.clear();
      await _launch(candidate, version);
      if (!wasRunning) {
        await core.stop();
      } else {
        await refreshRuntimeState(restoreSelections: true);
      }
      await _persist(applied: candidate);
      applied = candidate;
      applyFailure = null;
      configurationMessage = '已应用配置。';
      if (!Platform.isLinux &&
          keepSysProxy &&
          running &&
          core.systemProxyAddress != null) {
        if (Platform.isAndroid) {
          final port = _parsePort(core.systemProxyAddress);
          if (port != null && port > 0) {
            systemProxy = await AndroidBridge.startVpn(port);
          }
        } else {
          native.setSystemProxy(
            enable: true,
            server: core.systemProxyAddress,
            statePath: _sysProxyBackupPath,
          );
          systemProxy = true;
        }
      }
    } catch (error) {
      applyFailure = '应用失败。${_message(error)}';
      await _restore(
        previous,
        version,
        Platform.isLinux ? previouslyRunning : wasRunning,
      );
      configurationMessage = applyFailure;
      proxyMessage = applyFailure;
    } finally {
      _restartingCore = false;
    }
    if (Platform.isLinux && keepSysProxy && running) {
      // A proxy failure must not roll back an already-applied profile.
      try {
        _enableLinuxSystemProxy();
      } catch (error) {
        _reportLinuxProxyOperation('内核重启后无法开启系统代理：${_message(error)}');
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
    await _applyProfileInternal(candidate, autoStart: false);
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
      if (Platform.isWindows && systemProxy) {
        final endpoint = core.systemProxyAddress;
        native.setSystemProxy(
          enable: endpoint != null,
          server: endpoint,
          statePath: _sysProxyBackupPath,
        );
        systemProxy = endpoint != null;
      }
      await refreshRuntimeState(restoreSelections: true);
      applyFailure = '$applyFailure\n已恢复上一份可用配置和内核。';
    } catch (error) {
      applyFailure = '$applyFailure\n恢复失败。${_message(error)}';
    }
    _log(LogSource.system, applyFailure!);
  }

  Future<void> checkUpdates() async {
    if (!supportsCoreUpdates && !Platform.isAndroid) return;
    if (Platform.isAndroid) {
      update = null;
      updateMessage =
          'Android 随附 AvenRoute v$baseline（含 REALITY/Vision 与 Hy2 补丁）。';
      notifyListeners();
      return;
    }
    if (checking) return;
    checking = true;
    updateMessage = '正在检查官方发布…';
    notifyListeners();
    final current = version;
    try {
      if (_protectedBin != null) await verifyKernel();
      final result = await NativeCore.stage(current, _protectedBin ?? bin);
      if (version != current) return;
      if (result['available'] == true) {
        if (_protectedBin != null &&
            !verifyUpdate(result['version'] as String)) {
          throw const FormatException('文件被修改或来源不可信。');
        }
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
    if (!supportsCoreUpdates) return;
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
