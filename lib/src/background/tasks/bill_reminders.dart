import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../database/database_provider.dart';
import '../../features/accounts/data/accounts_repository.dart';
import '../../features/debt/domain/loan_progress.dart';
import '../../features/investments/data/investments_repository.dart';
import '../../features/investments/domain/investment_kinds.dart';
import '../../features/investments/domain/investment_value.dart';
import '../../features/insights/application/daily_budget_controller.dart';
import '../../features/insights/data/daily_budget_repository.dart';
import '../../features/transactions/domain/transaction.dart';
import '../../services/notification_service.dart';

/// A credit card's bill: the stored due date repeats monthly on its day.
typedef CardBill = ({String id, String name, DateTime dueDate});

/// A loan's EMI schedule (bank loans; card EMIs come with the card bill).
typedef LoanEmi = ({
  String id,
  String lender,
  double emi,
  DateTime start,
  int tenure,
});

/// A recurring SIP (or other Savings rule) and its next date.
typedef SipRule = ({
  String id,
  String name,
  double amount,
  DateTime nextDue,
  String frequency,
});

/// A deposit or chit reaching maturity.
typedef Maturity = ({String id, String name, DateTime date, double amount});

/// One reminder to schedule.
typedef BillReminder = ({String key, DateTime at, String title, String body});

/// How far ahead reminders are planned. The job re-plans every few hours,
/// so this only needs to cover a gap in runs.
const reminderHorizon = Duration(days: 35);

const _reminderHour = 9;

DateTime _at9(DateTime day) =>
    DateTime(day.year, day.month, day.day, _reminderHour);

/// The [day]-of-month date in month [monthOffset] after [from]'s month,
/// or that month's last day.
DateTime _monthly(DateTime from, int monthOffset, int day) {
  final lastDay = DateTime(from.year, from.month + monthOffset + 1, 0).day;
  return DateTime(
    from.year,
    from.month + monthOffset,
    day > lastDay ? lastDay : day,
  );
}

/// Reminders due between [now] and [reminderHorizon] from now, at 9 AM:
///
/// - card bills: 7, 3 and 1 days before the due date;
/// - EMIs: 3 days before;
/// - SIPs: on the day;
/// - deposits (FD, RD, Post Office schemes): 7 days before maturity and
///   on the day.
///
/// Each has a stable [BillReminder.key] (kind, item, date) so re-planning
/// replaces rather than duplicates.
List<BillReminder> planBillReminders({
  required DateTime now,
  List<CardBill> cards = const [],
  List<LoanEmi> loans = const [],
  List<SipRule> sips = const [],
  List<Maturity> maturities = const [],
}) {
  final end = now.add(reminderHorizon);
  final today = DateTime(now.year, now.month, now.day);
  final date = DateFormat('d MMM');
  final out = <BillReminder>[];

  void add(String key, DateTime day, String title, String body) {
    final at = _at9(day);
    if (at.isAfter(now) && !at.isAfter(end)) {
      out.add((key: key, at: at, title: title, body: body));
    }
  }

  for (final card in cards) {
    // Next due dates from today on, the stored one repeating monthly.
    final day = card.dueDate.day;
    for (var m = 0; m <= 2; m++) {
      final due = _monthly(today, m, day);
      if (due.isBefore(today)) continue;
      for (final before in const [7, 3, 1]) {
        final when = due.subtract(Duration(days: before));
        final title = before == 1
            ? '${card.name} bill due tomorrow'
            : '${card.name} bill due in $before days';
        add(
          'card|${card.id}|${due.toIso8601String()}|$before',
          when,
          title,
          'Pay by ${date.format(due)} to avoid interest and late fees.',
        );
      }
    }
  }

  for (final loan in loans) {
    for (var k = 1; k <= loan.tenure; k++) {
      final due = emiDueDate(loan.start, k);
      if (due.isBefore(today)) continue;
      if (due.subtract(const Duration(days: 3)).isAfter(end)) break;
      add(
        'emi|${loan.id}|$k',
        due.subtract(const Duration(days: 3)),
        '${loan.lender} EMI of ${formatInr(loan.emi)} on ${date.format(due)}',
        'In 3 days. Keep the amount in the debit account.',
      );
    }
  }

  for (final sip in sips) {
    var due = sip.nextDue;
    while (!due.isAfter(end)) {
      add(
        'sip|${sip.id}|${due.toIso8601String()}',
        due,
        'SIP day: ${formatInr(sip.amount)} to ${sip.name}',
        'Due today. Keep the amount in the account.',
      );
      due = switch (sip.frequency) {
        'daily' => due.add(const Duration(days: 1)),
        'weekly' => due.add(const Duration(days: 7)),
        _ => DateTime(due.year, due.month + 1, due.day),
      };
    }
  }

  for (final m in maturities) {
    final day = DateTime(m.date.year, m.date.month, m.date.day);
    if (day.isBefore(today)) continue;
    add(
      'maturity|${m.id}|7',
      day.subtract(const Duration(days: 7)),
      '${m.name} matures on ${date.format(day)}',
      'About ${formatInr(m.amount)}. Decide whether to renew or move it.',
    );
    add(
      'maturity|${m.id}|0',
      day,
      '${m.name} matures today',
      'About ${formatInr(m.amount)}. Collect it or renew it.',
    );
  }

  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

/// Schedules [planBillReminders] from the phone's data, replacing what
/// the previous run scheduled.
class BillReminderScheduler {
  BillReminderScheduler(this._ref);

  final Ref _ref;

  static const idsKey = 'bill_reminder_ids';

  /// Notification ids 5000–8999.
  static int idFor(String key) {
    var hash = 0;
    for (final unit in key.codeUnits) {
      hash = (hash * 31 + unit) % 4000;
    }
    return 5000 + hash;
  }

  /// Never throws.
  Future<int> reschedule() async {
    try {
      final db = _ref.read(appDatabaseProvider);
      final now = _ref.read(clockProvider)();

      final accounts = await _ref
          .read(accountsRepositoryProvider)
          .getAccounts();
      final cards = <CardBill>[
        for (final a in accounts)
          if (a.type == 'credit_card')
            if (DateTime.tryParse(a.cardDueDate) case final due?)
              (
                id: a.id,
                name: a.cardLast4.isEmpty
                    ? a.name
                    : '${a.name} ••${a.cardLast4}',
                dueDate: due,
              ),
      ];

      final loanRows = await (db.select(
        db.loans,
      )..where((l) => l.deletedAt.isNull())).get();
      final loans = <LoanEmi>[
        for (final l in loanRows)
          if (!l.isCardEmi)
            if (DateTime.tryParse(l.startDate) case final start?)
              (
                id: l.id,
                lender: l.lenderName,
                emi: l.emiAmount,
                start: start,
                tenure: l.tenureMonths,
              ),
      ];

      final ruleRows = await (db.select(
        db.recurringRules,
      )..where((r) => r.isActive.equals(true))).get();
      final sips = <SipRule>[
        for (final r in ruleRows)
          if (r.bucket == BudgetBucket.savings.name)
            (
              id: r.id,
              name: r.payee,
              amount: r.amount,
              nextDue: r.nextDueDate,
              frequency: r.frequency,
            ),
      ];

      final investments = await _ref
          .read(investmentsRepositoryProvider)
          .getInvestments();
      // SIPs, RDs and other monthly payments into investments: a reminder
      // on the debit day, with this month's (stepped-up) amount.
      for (final inv in investments) {
        final start = DateTime.tryParse(inv.startDate ?? '');
        if (!inv.kind.monthlyDeposit ||
            (inv.monthlyAmount ?? 0) <= 0 ||
            start == null) {
          continue;
        }
        var k = inv.instalmentIndexOn(now) ?? 0;
        var due = monthsAfter(start, k);
        if (due.isBefore(DateTime(now.year, now.month, now.day))) {
          k++;
          due = monthsAfter(start, k);
        }
        final tenure = inv.tenureMonths ?? 0;
        if (tenure > 0 && k >= tenure) continue;
        sips.add((
          id: 'inv_${inv.id}',
          name: inv.name,
          amount: inv.instalmentFor(k),
          nextDue: due,
          frequency: 'monthly',
        ));
      }
      final maturities = <Maturity>[
        for (final inv in investments)
          if (inv.kind.group == InvestmentGroup.deposit)
            if (inv.valueOn(now) case final v
                when v.maturityDate != null && v.maturityValue != null)
              (
                id: inv.id,
                name: inv.name,
                date: v.maturityDate!,
                amount: v.maturityValue!,
              ),
      ];

      final plans = planBillReminders(
        now: now,
        maturities: maturities,
        cards: cards,
        loans: loans,
        sips: sips,
      );

      final notifications = _ref.read(notificationServiceProvider);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload(); // the app or the job may have changed it
      for (final old in prefs.getStringList(idsKey) ?? const <String>[]) {
        final id = int.tryParse(old);
        if (id != null) await notifications.cancel(id);
      }
      final ids = <int>{};
      for (final p in plans) {
        final id = idFor(p.key);
        if (!ids.add(id)) continue; // rare hash clash: keep the earlier one
        await notifications.schedule(
          id: id,
          channel: NotificationChannelKind.alerts,
          title: p.title,
          body: p.body,
          at: p.at,
        );
      }
      await prefs.setStringList(idsKey, [for (final id in ids) '$id']);
      return ids.length;
    } catch (e) {
      debugPrint('Bill reminders not scheduled: $e');
      return 0;
    }
  }
}

final billReminderSchedulerProvider = Provider<BillReminderScheduler>(
  (ref) => BillReminderScheduler(ref),
);
