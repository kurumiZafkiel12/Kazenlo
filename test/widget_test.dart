import 'package:flutter_test/flutter_test.dart';
import 'package:kazenlo/config.dart';
import 'package:kazenlo/core_process.dart';

void main() {
  test('rule table serializes in the chosen match order', () {
    final table = RuleTable.fromMap({
      'socks5': '127.0.0.1:1080',
      'http_connect': '127.0.0.1:8080',
      'default_action': 'direct',
      'rules': [
        {'match': 'domain', 'value': 'local.test', 'action': 'direct'},
        {'match': 'ip_cidr', 'value': '127.0.0.0/8', 'action': 'reject'},
      ],
    });
    table.rules.insert(0, table.rules.removeLast());
    final output = table.toToml();
    expect(
      output.indexOf('127.0.0.0/8'),
      lessThan(output.indexOf('local.test')),
    );
    expect(output, contains('[[rules]]\nmatch = "ip_cidr"'));
  });

  test('saved and applied comparisons include both name and source', () {
    expect(const Profile('示例', 'a'), const Profile('示例', 'a'));
    expect(const Profile('示例', 'a'), isNot(const Profile('示例', 'b')));
    expect(const Profile('示例', 'a'), isNot(const Profile('导入', 'a')));
  });

  test('copyable output includes real channel and original text', () {
    final log = CoreLog(LogSource.stderr, 'bind failed');
    expect(log.line, endsWith('[stderr]  bind failed'));
  });
}
