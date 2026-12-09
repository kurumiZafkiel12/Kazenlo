import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazenlo/subscription_fetcher.dart';

void main() {
  test(
    'HTTPS-only subscriptions reject cleartext before making a request',
    () async {
      await expectLater(
        SubscriptionFetcher.fetch(
          'http://127.0.0.1:1/?token=private',
          httpsOnly: true,
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            allOf(contains('HTTPS'), isNot(contains('private'))),
          ),
        ),
      );
    },
  );

  test(
    'HTTP compatibility mode follows relative redirects and strips a BOM',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        if (request.uri.path == '/subscribe') {
          request.response.statusCode = HttpStatus.temporaryRedirect;
          request.response.headers.set(HttpHeaders.locationHeader, '/profile');
        } else {
          request.response.headers.contentType = ContentType(
            'text',
            'plain',
            charset: 'utf-8',
          );
          request.response.write('\uFEFFrules: [MATCH,DIRECT]');
        }
        await request.response.close();
      });
      final body = await SubscriptionFetcher.fetch(
        'http://127.0.0.1:${server.port}/subscribe',
      );
      expect(body, 'rules: [MATCH,DIRECT]');
    },
  );
}
