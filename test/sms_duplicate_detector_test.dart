import 'package:finflow/src/features/sms/domain/sms_duplicate_detector.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:finflow/src/utils/sms_parser.dart';
import 'package:flutter_test/flutter_test.dart';

ParsedSms _sms(
  double amount, {
  String type = 'debit',
  String refId = '',
  bool isCardPayment = false,
}) {
  return ParsedSms(
    amount: amount,
    accountLast4: '1234',
    payee: 'Shop',
    type: type,
    refId: refId,
    confidenceScore: 80,
    isCardPayment: isCardPayment,
  );
}

TransactionModel _tx(
  double amount,
  DateTime date, {
  String accountId = 'acc1',
  BudgetBucket bucket = BudgetBucket.wants,
  String refId = '',
  String? toAccountId,
}) {
  return TransactionModel(
    id: 'tx-$amount-${date.toIso8601String()}',
    amount: amount,
    category: 'Shopping',
    bucket: bucket,
    accountId: accountId,
    date: date,
    payee: 'Shop',
    refId: refId,
    toAccountId: toAccountId,
  );
}

void main() {
  final at = DateTime(2026, 12, 5, 13, 42);

  DuplicateMatch check(
    ParsedSms parsed,
    List<TransactionModel> existing, {
    String? accountId = 'acc1',
    DateTime? when,
  }) {
    return SmsDuplicateDetector.check(
      parsed: parsed,
      smsDate: when ?? at,
      resolvedAccountId: accountId,
      existingTransactions: existing,
    );
  }

  test('nothing on record is unique', () {
    expect(check(_sms(500), []), DuplicateMatch.unique);
  });

  test('same reference id is a duplicate, whatever the amount', () {
    final existing = [_tx(499, DateTime(2026, 12, 1), refId: 'UPI99887766')];
    expect(
      check(_sms(500, refId: 'UPI99887766'), existing),
      DuplicateMatch.duplicate,
    );
  });

  test('bank SMS + UPI SMS two minutes apart is a duplicate', () {
    final existing = [_tx(500, at.subtract(const Duration(minutes: 2)))];
    expect(check(_sms(500), existing), DuplicateMatch.duplicate);
  });

  test('UPI SMS with no known account still matches within 5 minutes', () {
    final existing = [_tx(500, at.add(const Duration(minutes: 3)))];
    expect(
      check(_sms(500), existing, accountId: null),
      DuplicateMatch.duplicate,
    );
  });

  test('two same-amount purchases hours apart are only possible', () {
    final existing = [_tx(20, DateTime(2026, 12, 5, 9, 0))];
    expect(check(_sms(20), existing), DuplicateMatch.possible);
  });

  test('a refund is not a duplicate of the purchase', () {
    final existing = [_tx(500, at.subtract(const Duration(minutes: 1)))];
    expect(check(_sms(500, type: 'credit'), existing), DuplicateMatch.unique);
  });

  test('same amount on a different card is not a duplicate', () {
    final existing = [
      _tx(500, at.subtract(const Duration(minutes: 1)), accountId: 'acc2'),
    ];
    expect(check(_sms(500), existing), DuplicateMatch.unique);
  });

  test('same amount on a different day is unique', () {
    final existing = [_tx(500, DateTime(2026, 12, 4, 13, 42))];
    expect(check(_sms(500), existing), DuplicateMatch.unique);
  });

  test('amounts are compared to the paisa, not with double ==', () {
    final existing = [_tx(0.1 + 0.2, at)];
    expect(check(_sms(0.3), existing), DuplicateMatch.duplicate);
  });

  group('recorded transfers', () {
    TransactionModel cardPayment(DateTime date, {String refId = ''}) => _tx(
      14198,
      date,
      accountId: 'bank',
      toAccountId: 'card',
      bucket: BudgetBucket.transfer,
      refId: refId,
    );

    test('the bank SMS a day after the card payment is already recorded', () {
      final existing = [cardPayment(at.subtract(const Duration(days: 1)))];
      expect(
        check(_sms(14198), existing, accountId: 'bank'),
        DuplicateMatch.recordedTransfer,
      );
    });

    test('the card SMS matches through the to-account', () {
      final existing = [cardPayment(at)];
      expect(
        check(_sms(14198, type: 'credit'), existing, accountId: 'card'),
        DuplicateMatch.recordedTransfer,
      );
    });

    test('same reference as a transfer is already recorded', () {
      final existing = [cardPayment(DateTime(2026, 11, 1), refId: 'VE17L3')];
      expect(
        check(_sms(1, refId: 'VE17L3'), existing, accountId: null),
        DuplicateMatch.recordedTransfer,
      );
    });

    test('a same-amount spend on another account is not matched', () {
      final existing = [cardPayment(at)];
      expect(
        check(_sms(14198), existing, accountId: 'wallet'),
        DuplicateMatch.unique,
      );
    });

    test('unknown account matches only if the SMS is a card payment', () {
      final existing = [cardPayment(at)];
      expect(
        check(_sms(14198), existing, accountId: null),
        DuplicateMatch.unique,
      );
      expect(
        check(_sms(14198, isCardPayment: true), existing, accountId: null),
        DuplicateMatch.recordedTransfer,
      );
    });

    test('more than 2 days apart is not matched', () {
      final existing = [cardPayment(at.subtract(const Duration(days: 3)))];
      expect(
        check(_sms(14198), existing, accountId: 'bank'),
        DuplicateMatch.unique,
      );
    });
  });
}
