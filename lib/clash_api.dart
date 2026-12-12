import 'dart:convert';
import 'dart:io';

class ProxyNodeInfo {
  const ProxyNodeInfo({
    required this.name,
    required this.type,
    required this.delayMs,
    this.now,
    this.all = const [],
  });

  final String name;
  final String type;
  final int? delayMs;
  final String? now;
  final List<String> all;

  bool get isGroup => all.isNotEmpty;
}

class TrafficSnapshot {
  const TrafficSnapshot({
    required this.uploadTotal,
    required this.downloadTotal,
    required this.activeConnections,
  });

  final int uploadTotal;
  final int downloadTotal;
  final int activeConnections;
}

class ProxiesPayload {
  const ProxiesPayload(this.proxies, this.groupOrder);
  final Map<String, ProxyNodeInfo> proxies;
  final List<String> groupOrder;
}

class ClashApiClient {
  ClashApiClient(this.baseUrl, {this.secret});

  final HttpClient _client = HttpClient()..findProxy = (_) => 'DIRECT';

  void dispose() => _client.close(force: true);

  final String baseUrl;
  final String? secret;

  Future<Map<String, dynamic>> rules() async =>
      await _request('GET', '/rules') as Map<String, dynamic>;

  Future<Map<String, dynamic>> diagnose(
    String host,
    int port,
    bool udp,
  ) async =>
      await _request(
            'GET',
            '/rules/diagnose?host=${Uri.encodeQueryComponent(host)}&port=$port&network=${udp ? "udp" : "tcp"}',
          )
          as Map<String, dynamic>;

  Future<Map<String, dynamic>> getConfigs() async {
    final res = await _request('GET', '/configs');
    return (res as Map<String, dynamic>?) ?? {};
  }

  Future<void> patchMode(String mode) async {
    await _request('PATCH', '/configs', body: {'mode': mode});
  }

  Future<ProxiesPayload> getProxies() async {
    final res = await _request('GET', '/proxies') as Map<String, dynamic>?;
    final raw = (res?['proxies'] as Map<String, dynamic>?) ?? {};
    final order = ((res?['groupOrder'] as List<dynamic>?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final out = <String, ProxyNodeInfo>{};
    for (final entry in raw.entries) {
      final map = entry.value as Map<String, dynamic>;
      final history = (map['history'] as List<dynamic>?) ?? const [];
      int? delay;
      if (history.isNotEmpty && history.last is Map) {
        delay = (history.last as Map)['delay'] as int?;
      }
      final all = ((map['all'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .toList();
      out[entry.key] = ProxyNodeInfo(
        name: entry.key,
        type: (map['type'] ?? 'Unknown').toString(),
        delayMs: delay,
        now: map['now']?.toString(),
        all: all,
      );
    }
    return ProxiesPayload(out, order);
  }

  Future<void> selectProxy(String groupName, String memberName) async {
    final encoded = Uri.encodeComponent(groupName);
    await _request('PUT', '/proxies/$encoded', body: {'name': memberName});
  }

  Future<int?> testDelay(
    String name, {
    String url = 'https://www.gstatic.com/generate_204',
    int timeoutMs = 5000,
  }) async {
    final encoded = Uri.encodeComponent(name);
    final qUrl = Uri.encodeQueryComponent(url);
    final res = await _request(
      'GET',
      '/proxies/$encoded/delay?url=$qUrl&timeout=$timeoutMs',
      timeout: Duration(milliseconds: timeoutMs + 2000),
    );
    if (res is Map<String, dynamic>) {
      return res['delay'] as int?;
    }
    return null;
  }

  Future<TrafficSnapshot> getConnections() async {
    final res = await _request('GET', '/connections') as Map<String, dynamic>?;
    final up = (res?['uploadTotal'] as int?) ?? 0;
    final down = (res?['downloadTotal'] as int?) ?? 0;
    final list = (res?['connections'] as List<dynamic>?) ?? const [];
    return TrafficSnapshot(
      uploadTotal: up,
      downloadTotal: down,
      activeConnections: list.length,
    );
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final req = await _client.openUrl(method, uri).timeout(timeout);
    if (method == 'GET' && path == '/connections') {
      req.headers.set('X-Kazenlo-Poll', '1');
    }
    if (secret != null && secret!.isNotEmpty) {
      req.headers.set('Authorization', 'Bearer $secret');
    }
    if (body != null) {
      final payload = utf8.encode(jsonEncode(body));
      req.headers.contentType = ContentType.json;
      req.contentLength = payload.length;
      req.add(payload);
    }
    final resp = await req.close().timeout(timeout);
    final raw = await resp.transform(utf8.decoder).join().timeout(timeout);
    if (resp.statusCode >= 400) {
      String detail = raw.trim();
      try {
        final parsed = jsonDecode(raw);
        if (parsed is Map && parsed['message'] is String) {
          detail = (parsed['message'] as String).trim();
        }
      } catch (_) {}
      throw FormatException(
        detail.isNotEmpty ? detail : 'Clash API HTTP ${resp.statusCode}',
      );
    }
    if (raw.trim().isEmpty) return null;
    return jsonDecode(raw);
  }
}
