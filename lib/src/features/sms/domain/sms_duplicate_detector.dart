import '../../accounts/data/accounts_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../../../utils/sms_parser.dart';

/// How a parsed SMS relates to transactions already in the ledger.
enum DuplicateMatch {
  /// Nothing similar on record.
  unique,

  /// Same amount, type and account on the same day, but more than 5
  /// minutes apart -- could be a second real purchase (two teas on one
  /// card), so the user decides.
  possible,

  /// Same reference/UPI id, or same amount, type and account within
  /// +/-5 minutes -- almost certainly the same transaction (the usual
  /// "bank SMS + UPI app SMS" pair).
  duplicate,

  /// Matches a transfer already recorded (same reference, or same amount
  /// within 2 days on one of its accounts) -- typically the bank's
  /// "debited towards credit card" SMS after the card payment was saved
  /// from the card's SMS, or the other way round.
  recordedTransfer,
}

/// Duplicate detection, adapted from the SRS composite key (FR-04.3):
/// - An exact reference/UPI id match is a duplicate.
/// - Same amount + same type + same account within +/-5 minutes is a
///   duplicate.
/// - Same amount + same type + same account on the same calendar day (but
///   further apart) is only a *possible* duplicate, shown to the user
///   instead of being dropped: the SRS rule would otherwise hide genuine
///   repeat purchases.
///
/// An unknown account (null/empty, e.g. a UPI-app SMS without card digits)
/// matches any account.
///
/// Recorded transfers are checked separately: the other side of a card
/// payment often arrives a day later and from the other account.
class SmsDuplicateDetector {
  static DuplicateMatch check({
    required ParsedSms parsed,
    required DateTime smsDate,
    required String? resolvedAccountId,
    required List<TransactionModel> existingTransactions,
  }) {
    final isCredit = parsed.type == 'credit';
    final accountKnown =
        resolvedAccountId != null && resolvedAccountId.isNotEmpty;
    var result = DuplicateMatch.unique;

    final account = resolvedAccountId;
    for (final tx in existingTransactions) {
      if (tx.isTransfer) {
        if (parsed.refId.isNotEmpty && tx.refId == parsed.refId) {
          return DuplicateMatch.recordedTransfer;
        }
        if (!_sameAmount(tx.amount, parsed.amount)) continue;
        final withinTwoDays =
            tx.date.difference(smsDate).abs() <= const Duration(days: 2);
        // With a known account it must be one of the transfer's two
        // accounts; without one, only an SMS that itself looks like a card
        // payment is matched, so an unrelated same-amount spend is not.
        final sameAccount = account != null && account.isNotEmpty
            ? tx.touches(account)
            : parsed.isCardPayment;
        if (withinTwoDays && sameAccount) {
          return DuplicateMatch.recordedTransfer;
        }
        continue;
      }
      if (parsed.refId.isNotEmpty && tx.refId == parsed.refId) {
        return DuplicateMatch.duplicate;
      }
      if (!_sameAmount(tx.amount, parsed.amount)) continue;
      if (isCredit != (tx.bucket == BudgetBucket.income)) continue;
      if (accountKnown && tx.accountId != resolvedAccountId) continue;

      if (tx.date.difference(smsDate).abs() <= const Duration(minutes: 5)) {
        return DuplicateMatch.duplicate;
      }
      if (_sameDay(tx.date, smsDate)) result = DuplicateMatch.possible;
    }
    return result;
  }

  /// Amounts are doubles until money moves to integer paise (plan step
  /// 1.2), so compare to the nearest paisa rather than with `==`.
  static bool _sameAmount(double a, double b) => (a - b).abs() < 0.005;

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Best-effort match of a parsed SMS's account-last-4 digits to a
  /// concrete account -- an exact match against the account's own stored
  /// [AccountModel.cardLast4] first (set explicitly by the user when
  /// creating the account, so this is the only genuinely reliable check),
  /// falling back to a fuzzy "digits appear in the account name" heuristic
  /// for accounts that haven't set it. Returns null rather than guessing
  /// [accounts.first] when nothing matches -- a wrong guess silently
  /// misattributes real spending to the wrong account (most visibly, a
  /// credit card's spend landing on an unrelated bank account), so callers
  /// must ask the user to pick instead of trusting a blind default.
  static AccountModel? resolveAccount(
    List<AccountModel> accounts,
    String last4,
  ) {
    if (accounts.isEmpty || last4.isEmpty) return null;
    for (final a in accounts) {
      if (a.cardLast4.isNotEmpty && a.cardLast4 == last4) return a;
    }
    for (final a in accounts) {
      if (a.name.contains(last4) || a.id.contains(last4)) return a;
    }
    return null;
  }
}
