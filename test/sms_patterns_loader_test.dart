import 'dart:convert';

import 'package:finflow/src/features/sms/domain/sms_patterns.dart';
import 'package:finflow/src/services/remote_settings.dart';
import 'package:finflow/src/utils/sms_parser.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _bundled() =>
    jsonDecode(bundledSmsPatternsJson) as Map<String, dynamic>;

void main() {
  tearDown(() => RemoteSettings.apply());

  test('the bundled set loads', () {
    final set = SmsPatternSet.bundled;
    expect(set.version, greaterThanOrEqualTo(1));
    expect(set.banks.length, greaterThanOrEqualTo(15));
    expect(set.bankFor('VM-HDFCBK', '')?.name, 'HDFC Bank');
    expect(set.bankFor(null, 'RS 5 DEBITED - AXIS BANK')?.id, 'axis');
  });

  test('a newer valid remote set is used', () {
    final remote = _bundled()
      ..['version'] = 2
      ..['ignore'] = [...(_bundled()['ignore'] as List), r'\bTEST ALERT\b'];
    final set = SmsPatternSet.choose(jsonEncode(remote));
    expect(set.version, 2);

    RemoteSettings.apply(smsPatterns: jsonEncode(remote));
    expect(
      SmsParser.parse('TEST ALERT: Rs 500 debited from A/c XX1234'),
      isNull,
    );
  });

  test('bad JSON, a broken regex or an older version fall back', () {
    expect(SmsPatternSet.choose('{not json').version, 1);
    final broken = _bundled()
      ..['version'] = 3
      ..['ignore'] = ['(unclosed'];
    expect(
      identical(
        SmsPatternSet.choose(jsonEncode(broken)),
        SmsPatternSet.bundled,
      ),
      isTrue,
    );
    final older = _bundled()..['version'] = 0;
    expect(
      identical(SmsPatternSet.choose(jsonEncode(older)), SmsPatternSet.bundled),
      isTrue,
    );
    expect(identical(SmsPatternSet.choose(''), SmsPatternSet.bundled), isTrue);
  });

  test('clearing the remote value rolls back to the bundled set', () {
    final remote = _bundled()..['version'] = 5;
    RemoteSettings.apply(smsPatterns: jsonEncode(remote));
    expect(SmsParser.patterns.version, 5);
    RemoteSettings.apply(smsPatterns: '');
    expect(identical(SmsParser.patterns, SmsPatternSet.bundled), isTrue);
  });

  test('AI model list from Remote Config', () {
    expect(parseModelList('gemini-4-hydrogen, gemini-3.8-flash'), [
      'gemini-4-hydrogen',
      'gemini-3.8-flash',
    ]);
    expect(parseModelList(''), isNull);
    expect(parseModelList('not a model'), isNull);
    RemoteSettings.apply(models: 'gemini-4-neon\ngemini-3.5-flash-lite');
    expect(RemoteSettings.aiModels, ['gemini-4-neon', 'gemini-3.5-flash-lite']);
  });
}
