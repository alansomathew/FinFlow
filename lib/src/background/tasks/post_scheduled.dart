import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/debt/data/debt_repository.dart';
import '../../features/investments/data/investments_repository.dart';
import '../../features/transactions/data/recurring_repository.dart';

/// Posts everything that has fallen due: recurring transactions (bills,
/// salary...), loan EMIs and investment instalments (RD, SIP, PPF, chit). Run on app open and by the background
/// job; both may run at once, and every posted item has an id made from
/// its rule or loan and due date, so nothing is posted twice.
class ScheduledPosting {
  ScheduledPosting(this._ref);

  final Ref _ref;

  /// Returns how many transactions were posted.
  Future<int> postDue() async {
    final recurring = await _ref
        .read(recurringRepositoryProvider)
        .materializeDueRules();
    final emis = await _ref.read(debtRepositoryProvider).postDueEmis();
    final instalments = await _ref
        .read(investmentsRepositoryProvider)
        .postDueInstalments();
    return recurring + emis + instalments;
  }
}

final scheduledPostingProvider = Provider<ScheduledPosting>(
  (ref) => ScheduledPosting(ref),
);
