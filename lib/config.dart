import 'dart:convert';

import 'native.dart';

const matchLabels = {
  'domain': '域名',
  'domain_suffix': '域名后缀',
  'ip_cidr': 'CIDR',
};
const actionLabels = {'direct': '直连', 'reject': '拒绝'};

class Profile {
  const Profile(this.name, this.text);
  factory Profile.fromJson(Map<dynamic, dynamic> data) =>
      Profile(data['name'] as String, data['text'] as String);

  final String name;
  final String text;

  Map<String, String> toJson() => {'name': name, 'text': text};

  @override
  bool operator ==(Object other) =>
      other is Profile && other.name == name && other.text == text;

  @override
  int get hashCode => Object.hash(name, text);
}

class Rule {
  Rule(this.match, this.value, this.action);

  String match;
  String value;
  String action;
}

class RuleTable {
  RuleTable.fromMap(Map<String, dynamic> map)
    : socks = map['socks5'] as String,
      http = map['http_connect'] as String,
      action = map['default_action'] as String,
      rules = (map['rules'] as List<dynamic>)
          .map(
            (entry) => Rule(
              entry['match'] as String,
              entry['value'] as String,
              entry['action'] as String,
            ),
          )
          .toList();

  String socks;
  String http;
  String action;
  final List<Rule> rules;

  static RuleTable? editable(NativeCore native, String source) {
    try {
      final table = RuleTable.fromMap(native.parse(source));
      final normalized = source.replaceAll('\r\n', '\n').trim();
      return normalized == table.toToml().trim() ? table : null;
    } on FormatException {
      return null;
    }
  }

  String toToml() {
    final output = StringBuffer()
      ..writeln('socks5 = ${jsonEncode(socks)}')
      ..writeln('http_connect = ${jsonEncode(http)}')
      ..writeln('default_action = ${jsonEncode(action)}');
    for (final rule in rules) {
      output
        ..writeln()
        ..writeln('[[rules]]')
        ..writeln('match = ${jsonEncode(rule.match)}')
        ..writeln('value = ${jsonEncode(rule.value)}')
        ..writeln('action = ${jsonEncode(rule.action)}');
    }
    return output.toString();
  }
}
