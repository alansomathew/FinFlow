import '../../transactions/domain/transaction.dart';

/// Net effect of [transactions] on each account, keyed by account id:
/// income adds to the balance, spending (needs, wants, savings) subtracts,
/// and a transfer subtracts from its from-account and adds to its
/// to-account. An account's balance is its opening balance plus this.
Map<String, double> netChangeByAccount(
  Iterable<TransactionModel> transactions,
) {
  final net = <String, double>{};
  void add(String id, double amount) => net[id] = (net[id] ?? 0) + amount;
  for (final t in transactions) {
    if (t.isTransfer) {
      add(t.accountId, -t.amount);
      final to = t.toAccountId;
      if (to != null) add(to, t.amount);
    } else {
      add(t.accountId, t.bucket == BudgetBucket.income ? t.amount : -t.amount);
    }
  }
  return net;
}
