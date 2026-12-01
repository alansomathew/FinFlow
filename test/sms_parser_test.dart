import 'package:flutter_test/flutter_test.dart';
import 'package:finflow/src/utils/sms_parser.dart';

void main() {
  group('SMS Parser Engine Tests', () {
    test('HDFC Debit SMS Parsing', () {
      const sms =
          'Alert: Rs 1,850.00 debited from HDFC A/c xx8712 to SWIGGY. Ref 61502939.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.amount, 1850.0);
      expect(parsed.accountLast4, '8712');
      expect(parsed.payee, 'SWIGGY');
      expect(parsed.type, 'debit');
      expect(parsed.refId, '61502939');
      expect(parsed.confidenceScore, greaterThanOrEqualTo(80));
    });

    test('SBI Debit SMS Parsing', () {
      const sms =
          'Dear Customer, SBI A/c xx5678 debited by Rs 500.00 via UPI to RAJESH STORES. Ref 61503120.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.amount, 500.0);
      expect(parsed.accountLast4, '5678');
      expect(parsed.payee, 'RAJESH STORES');
      expect(parsed.type, 'debit');
      expect(parsed.refId, '61503120');
    });

    test('ICICI Debit SMS Parsing', () {
      const sms =
          'ICICI Bank Card xx2001 debited by Rs 2,450.00 at AMAZON INDIA on 29-May-2026.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.amount, 2450.0);
      expect(parsed.accountLast4, '2001');
      expect(parsed.payee, 'AMAZON INDIA');
      expect(parsed.type, 'debit');
    });

    test('debit that also says "credited" is still a debit', () {
      const sms =
          'ICICI Bank Acct XX123 debited for Rs 500.00 on 01-Dec-26; '
          'SWIGGY credited. UPI:533412345678. Call 18002662 for dispute.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.amount, 500.0);
      expect(parsed.type, 'debit');
    });

    test('credit that also mentions a debit is still a credit', () {
      const sms =
          'Rs 25,000.00 credited to A/c XX4321 on 01-12-26 by debit of '
          'A/c XX9999. Ref 612345678.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.amount, 25000.0);
      expect(parsed.type, 'credit');
      expect(parsed.accountLast4, '4321');
    });

    test('amount without Rs/INR (SBI UPI style) is parsed', () {
      const sms =
          'Dear UPI user A/C X1234 debited by 500.0 on date 01Dec26 trf to '
          'SWIGGY Refno 612345678901.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.amount, 500.0);
      expect(parsed.type, 'debit');
      expect(parsed.accountLast4, '1234');
    });

    test('HDFC card bill payment is a card payment, not income', () {
      const sms =
          'HDFC Bank Cardmember, Online Payment of Rs.14198 vide Ref# '
          'VE17L3ZUQ was credited to your card ending 5631 On 30/NOV/2026'
          '_value Date 30/NOV/2026';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.amount, 14198.0);
      expect(parsed.accountLast4, '5631');
      expect(parsed.refId, 'VE17L3ZUQ');
      expect(parsed.type, 'credit');
      expect(parsed.isCardPayment, isTrue);
      expect(parsed.payee, 'Card bill payment');
    });

    test('ICICI card bill payment via BBPS is a card payment', () {
      const sms =
          'Payment of Rs 3,555.66 has been received on your ICICI Bank '
          'Credit Card XX6006 through Bharat Bill Payment System on '
          '17-NOV-26.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.amount, 3555.66);
      expect(parsed.accountLast4, '6006');
      expect(parsed.isCardPayment, isTrue);
    });

    test('ICICI card spend reads the full merchant name', () {
      const sms =
          'INR 1,101.00 spent using ICICI Bank Card XX6006 on 22-Nov-26 on '
          'BHARAT FUEL CEN. Avl Limit: INR 77,819.00. If not you, call '
          '1800 2662/SMS BLOCK 6006 to 9215676766.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.amount, 1101.0);
      expect(parsed.type, 'debit');
      expect(parsed.accountLast4, '6006');
      expect(parsed.payee, 'BHARAT FUEL CEN');
      expect(parsed.isCardPayment, isFalse);
    });

    test('the bank side of a card payment is a card payment', () {
      const sms =
          'Rs 14,198.00 debited from A/c XX9999 on 30-11-26 towards HDFC '
          'Bank Credit Card XX5631. Ref 776655443322.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.type, 'debit');
      expect(parsed.accountLast4, '9999');
      expect(parsed.isCardPayment, isTrue);
    });

    test('spending on a credit card is not a card payment', () {
      const sms =
          'INR 1,101.00 spent using ICICI Bank Credit Card XX6006 on '
          '22-Nov-26 on BHARAT FUEL CEN.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isCardPayment, isFalse);
    });

    test('a refund to a card is a credit but not a card payment', () {
      const sms =
          'Refund of Rs 499.00 credited to your ICICI Bank Card XX6006 '
          'from AMAZON. Ref 998877665544.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.type, 'credit');
      expect(parsed.isCardPayment, isFalse);
    });

    test('Non-financial SMS Parsing Fallback', () {
      const sms = 'Meeting scheduled at 4 PM tomorrow. Please join.';
      final parsed = SmsParser.parse(sms);
      expect(parsed, isNull);
    });
  });
}
