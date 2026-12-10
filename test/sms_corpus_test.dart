import 'dart:convert';
import 'dart:io';

import 'package:finflow/src/features/sms/domain/sms_patterns.dart';
import 'package:finflow/src/utils/sms_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// Step 7.1: every SMS in test/fixtures/sms_corpus.json, from 20+ banks,
/// cards and UPI apps, plus texts that must be skipped (OTPs, reminders,
/// offers, failed payments). Add real anonymised samples (Settings → SMS
/// simulator → Share samples) to the file as they arrive.
void main() {
  final corpus =
      (jsonDecode(File('test/fixtures/sms_corpus.json').readAsStringSync())
              as List)
          .cast<Map<String, dynamic>>();

  setUp(() => SmsParser.patterns = SmsPatternSet.bundled);

  test('covers at least 15 banks', () {
    final banks = {
      for (final c in corpus)
        if (c['bank'] != 'Any' && c['bank'] != 'Other') c['bank'],
    };
    expect(banks.length, greaterThanOrEqualTo(15));
  });

  test('reads amount and type (or skips) at least 95% right', () {
    var right = 0, accountRight = 0, accounts = 0, payeeRight = 0, payees = 0;
    final misses = <String>[];
    for (final c in corpus) {
      final p = SmsParser.parse(c['body'] as String, sender: c['sender']);
      final e = c['expect'] as Map<String, dynamic>?;
      final ok = e == null
          ? p == null
          : p != null &&
                p.type == e['type'] &&
                (p.amount - (e['amount'] as num)).abs() < 0.005 &&
                p.isCardPayment == (e['cardPayment'] == true);
      if (ok) {
        right++;
      } else {
        misses.add('${c['bank']}: ${c['body']} -> ${p?.toMap()}');
      }
      if (e != null && p != null) {
        accounts++;
        if (p.accountLast4 == e['account']) accountRight++;
        if (e['payee'] != null) {
          payees++;
          if (p.payee == e['payee']) {
            payeeRight++;
          } else {
            misses.add(
              'payee ${c['bank']}: want ${e['payee']}, got ${p.payee}',
            );
          }
        }
      }
    }
    // ignore: avoid_print
    print(
      'SMS corpus: ${corpus.length} messages · type/amount '
      '$right/${corpus.length} · account $accountRight/$accounts · '
      'payee $payeeRight/$payees${misses.isEmpty ? '' : '\n${misses.join('\n')}'}',
    );
    expect(right / corpus.length, greaterThanOrEqualTo(0.95));
    expect(accountRight / accounts, greaterThanOrEqualTo(0.90));
    expect(payeeRight / payees, greaterThanOrEqualTo(0.85));
  });
}
