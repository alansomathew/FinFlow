import '../../transactions/domain/transaction.dart';

/// Net effect of [transactions] on each account, keyed by account id:
/// income adds to the balance, every other bucket (needs, wants, savings)
/// subtracts. An account's balance is its opening balance plus this.
Map<String, double> netChangeByAccount(
  Iterable<TransactionModel> transactions,
) {
  final net = <String, double>{};
  for (final t in transactions) {
    final signed = t.bucket == BudgetBucket.income ? t.amount : -t.amount;
    net[t.accountId] = (net[t.accountId] ?? 0) + signed;
  }
  return net;
}
