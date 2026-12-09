import 'dart:convert';
import 'dart:io';

class SubscriptionFetcher {
  static const _maxBytes = 12 * 1024 * 1024;
  static const _timeout = Duration(seconds: 20);

  static Future<String> fetch(String rawUrl, {bool httpsOnly = false}) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !_allowed(uri, httpsOnly: httpsOnly)) {
      throw FormatException(
        httpsOnly
            ? '订阅链接必须使用 HTTPS，且不能包含 URL 用户名或密码。'
            : '订阅链接无效，必须以 http:// 或 https:// 开头。',
      );
    }

    // Try direct first, then use the environment proxy if configured.
    for (final direct in [true, false]) {
      try {
        return await _fetchOnce(uri, direct: direct);
      } on FormatException {
        rethrow;
      } catch (_) {
        // Network errors may print the full URI, including a subscription token.
      }
    }
    throw const FormatException('拉取订阅失败，请检查网络、代理和服务器 TLS 证书。');
  }

  static bool _allowed(Uri uri, {required bool httpsOnly}) =>
      (uri.scheme == 'https' || (!httpsOnly && uri.scheme == 'http')) &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;

  static Future<String> _fetchOnce(Uri uri, {required bool direct}) async {
    final client = HttpClient()
      ..connectionTimeout = _timeout
      ..autoUncompress = true
      ..findProxy = (uri) =>
          direct ? 'DIRECT' : HttpClient.findProxyFromEnvironment(uri);
    try {
      return await _read(client, uri).timeout(_timeout);
    } finally {
      client.close(force: true);
    }
  }

  static Future<String> _read(HttpClient client, Uri uri) async {
    var httpsOnly = uri.scheme == 'https';
    for (var redirects = 0; redirects <= 8; redirects++) {
      final req = await client.getUrl(uri);
      req.followRedirects = false;
      req.headers.set(
        'User-Agent',
        'clash-verge/v2.0.0 mihomo/1.19 Kazenlo/0.0.3',
      );
      req.headers.set('Accept', '*/*');
      final resp = await req.close();
      if (const {301, 302, 303, 307, 308}.contains(resp.statusCode)) {
        final location = resp.headers.value(HttpHeaders.locationHeader);
        final target = location == null || location.isEmpty
            ? null
            : Uri.tryParse(location);
        if (target == null) {
          throw const FormatException('订阅重定向缺少有效的目标地址。');
        }
        final next = uri.resolveUri(target);
        if (!_allowed(next, httpsOnly: httpsOnly)) {
          throw const FormatException('订阅重定向的目标无效或不安全。');
        }
        await resp.drain<void>();
        uri = next;
        httpsOnly = httpsOnly || uri.scheme == 'https';
        continue;
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw FormatException('订阅服务器返回 HTTP ${resp.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in resp) {
        if (bytes.length + chunk.length > _maxBytes) {
          throw const FormatException('订阅内容超过 12 MiB 限制。');
        }
        bytes.addAll(chunk);
      }
      var text = utf8.decode(bytes, allowMalformed: true);
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      if (text.trim().isEmpty) {
        throw const FormatException('订阅服务器返回了空内容。');
      }
      return text;
    }
    throw const FormatException('订阅重定向次数过多。');
  }
}
