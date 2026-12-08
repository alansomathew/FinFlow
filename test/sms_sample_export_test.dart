import 'dart:convert';

import 'package:finflow/src/features/sms/domain/sms_sample_export.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('masks people, references and phone numbers; keeps what parses', () {
    const sms =
        'Rs.500.00 credited to HDFC Bank A/c XX4821 on 05-12-26 from VPA '
        'ramesh.k@okaxis (UPI 433912345679). Call 9876543210. '
        'Transferred to Mr. Ramesh Kumar. Paid swiggy@icici';
    final out = anonymiseSms(sms);
    expect(out, contains('user@okaxis'));
    expect(out, isNot(contains('ramesh')));
    expect(out, contains('swiggy@icici'));
    expect(out, contains('UPI 000000000000'));
    expect(out, contains('0000000000'));
    expect(out, contains('Mr PERSON'));
    expect(out, contains('Rs.500.00'));
    expect(out, contains('XX4821'));
  });

  test('person-to-person UPI paths lose the name', () {
    expect(
      anonymiseSms('UPI/P2A/434012345686/RAMESH KU\nAxis Bank'),
      'UPI/P2A/000000000000/PERSON\nAxis Bank',
    );
  });

  test('samples come out in the corpus format, once each', () {
    final json = buildSampleJson([
      (sender: 'VM-HDFCBK', body: 'Rs 250 debited from A/c XX4821 to SWIGGY.'),
      (sender: 'VM-HDFCBK', body: 'Rs 250 debited from A/c XX4821 to SWIGGY.'),
      (sender: 'VM-HDFCBK', body: 'Your OTP is 123456'),
    ]);
    final list = jsonDecode(json) as List;
    expect(list.length, 2);
    expect(list.first['expect']['amount'], 250);
    expect(list.first['expect']['payee'], 'SWIGGY');
    expect(list.first['verified'], isFalse);
    expect(list.last['expect'], isNull);
  });
}
