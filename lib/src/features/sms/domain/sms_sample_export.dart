import 'dart:convert';

import '../../../utils/sms_parser.dart';

/// Merchants whose UPI handles are kept when anonymising (they identify a
/// business, not a person).
const _merchantHandles = [
  'swiggy',
  'zomato',
  'amazon',
  'flipkart',
  'myntra',
  'blinkit',
  'zepto',
  'bigbasket',
  'paytm',
  'phonepe',
  'uber',
  'ola',
  'rapido',
  'irctc',
  'netflix',
  'spotify',
  'jio',
  'airtel',
  'zerodha',
  'groww',
];

/// [body] with personal details masked, for sharing as a parser test
/// sample: UPI handles of people become `user@bank`, long numbers
/// (references, phones, full account numbers) become zeros of the same
/// length, and names after Mr/Mrs/Ms or in person-to-person UPI paths
/// become PERSON. Amounts, dates, masked account tails (XX1234) and
/// merchant names stay, because the parser needs them.
String anonymiseSms(String body) {
  var s = body.replaceAllMapped(
    RegExp(r'([A-Za-z0-9._\-]+)@([A-Za-z0-9.]+)'),
    (m) {
      final local = m.group(1)!.toLowerCase();
      final keep = _merchantHandles.any(local.contains);
      return '${keep ? m.group(1) : 'user'}@${m.group(2)}';
    },
  );
  s = s.replaceAllMapped(
    RegExp(r'\d{6,}'),
    (m) => '0' * m.group(0)!.length,
  );
  s = s.replaceAllMapped(
    RegExp(
      r"\b(MR|MRS|MS)\.?\s+[A-Za-z]+(?:\s+[A-Z][A-Za-z]*){0,2}",
      caseSensitive: false,
    ),
    (m) => '${m.group(1)} PERSON',
  );
  s = s.replaceAllMapped(
    RegExp(r'(UPI/P2A/\d+/)[^/\n]+', caseSensitive: false),
    (m) => '${m.group(1)}PERSON',
  );
  return s;
}

/// Anonymised samples in the format of `test/fixtures/sms_corpus.json`,
/// with what the parser currently reads as the expected result, to be
/// checked by a person before they are added to the corpus.
String buildSampleJson(List<({String sender, String body})> messages) {
  final out = <Map<String, Object?>>[];
  final seen = <String>{};
  for (final m in messages) {
    final body = anonymiseSms(m.body);
    if (!seen.add(body)) continue;
    final parsed = SmsParser.parse(body, sender: m.sender);
    out.add({
      'bank': parsed?.bank ?? 'Unknown',
      'sender': m.sender.replaceAll(RegExp(r'\d'), '0'),
      'body': body,
      'expect': parsed == null
          ? null
          : {
              'type': parsed.type,
              'amount': parsed.amount,
              'account': parsed.accountLast4,
              'payee': parsed.payee,
              if (parsed.isCardPayment) 'cardPayment': true,
            },
      'verified': false,
    });
  }
  return const JsonEncoder.withIndent(' ').convert(out);
}
