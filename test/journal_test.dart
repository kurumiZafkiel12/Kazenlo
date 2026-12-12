import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazenlo/app_model.dart';
import 'package:kazenlo/windows_guard.dart';

void main() {
  const record =
      '{"pid":12,"guid":"1","name":"AvenRoute","index":5,"timestamp":123,"routes":[{"prefix":"203.0.113.0/24","next_hop":"0.0.0.0"}]}';
  test('live owner suppresses stale route warning', () {
    expect(AppModel.journalWarning(record, (_) => false), isNull);
    if (Platform.isWindows) expect(journalOwnerDead(pid), isFalse);
  });
  test('dead owner exposes count', () {
    expect(AppModel.journalWarning(record, (_) => true), contains('1 条'));
  });
  test('damaged journal offers quarantine', () {
    expect(AppModel.journalWarning('{', (_) => true), '记录损坏');
  });
}
