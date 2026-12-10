import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../../database/app_database.dart';
import '../../../utils/sms_parser.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../../transactions/presentation/transfer_accounts_dialog.dart';
import '../data/sms_device_service.dart';
import '../data/sms_repository.dart';
import '../domain/sms_duplicate_detector.dart';
import '../../budget/data/custom_categories_repository.dart';
import '../../pro/presentation/pro_screen.dart';

/// Confidence threshold above which a parse is shown in green rather than
/// amber -- purely a visual signal now. Every parsed SMS still requires an
/// explicit per-item Add or Skip; there is deliberately no bulk auto-add,
/// so a transaction is never created without the user looking at that
/// specific message and deciding on it.
const _autoAcceptConfidence = 70;

/// The real, device-driven counterpart to the manual-paste SMS Sandbox:
/// shows whatever the device's actual SMS inbox has staged for review,
/// requests the SMS permission if not yet granted, and requires an
/// individual Add/Skip decision on every item -- no bulk "add all" shortcut,
/// so nothing is ever added without being asked about first. Triggered
/// automatically on app foreground/resume (see home_screen.dart).
class SmsReviewSheet extends ConsumerStatefulWidget {
  const SmsReviewSheet({super.key});

  @override
  ConsumerState<SmsReviewSheet> createState() => _SmsReviewSheetState();
}

class _SmsReviewSheetState extends ConsumerState<SmsReviewSheet> {
  bool _loading = true;
  bool _hasPermission = false;
  bool _permanentlyDenied = false;
  List<SmsInboxData> _queue = [];
  Map<String, DuplicateMatch> _matches = {};
  int _remainingThisMonth = kFreeSmsParseLimit;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final device = ref.read(smsDeviceServiceProvider);
    final smsRepo = ref.read(smsRepositoryProvider);

    final hasPermission = await device.hasPermission();
    if (hasPermission) {
      await device.scanInbox();
      device.startForegroundListening();
    }
    final permanentlyDenied =
        !hasPermission && await device.isPermanentlyDenied();
    final queue = await smsRepo.getPendingInbox();
    final remaining = await smsRepo.parsesRemainingThisMonth();
    final matches = await _findDuplicates(queue);

    if (!mounted) return;
    setState(() {
      _hasPermission = hasPermission;
      _permanentlyDenied = permanentlyDenied;
      _queue = queue;
      _matches = matches;
      _remainingThisMonth = remaining;
      _loading = false;
    });
  }

  /// Checks every pending SMS against the ledger so likely duplicates
  /// (bank SMS + UPI app SMS for one payment) are labelled before the user
  /// adds them twice. Labels only -- the user still decides on each item.
  Future<Map<String, DuplicateMatch>> _findDuplicates(
    List<SmsInboxData> queue,
  ) async {
    final matches = <String, DuplicateMatch>{};
    if (queue.isEmpty) return matches;
    final existing = await ref
        .read(transactionRepositoryProvider)
        .getTransactions();
    final accounts = await ref.read(accountsRepositoryProvider).getAccounts();
    for (final sms in queue) {
      final parsed = SmsParser.parse(sms.messageBody, sender: sms.sender);
      if (parsed == null) continue;
      matches[sms.id] = SmsDuplicateDetector.check(
        parsed: parsed,
        smsDate: sms.date,
        resolvedAccountId: SmsDuplicateDetector.resolveAccount(
          accounts,
          parsed.accountLast4,
        )?.id,
        existingTransactions: existing,
      );
    }
    return matches;
  }

  Future<void> _requestPermission() async {
    final status = await ref.read(smsDeviceServiceProvider).requestPermission();
    if (status.isPermanentlyDenied) {
      if (!mounted) return;
      setState(() => _permanentlyDenied = true);
      return;
    }
    await _refresh();
  }

  Future<void> _addSingle(
    SmsInboxData sms,
    ParsedSms parsed, {
    required TransactionCategory category,
    required AccountModel account,
  }) async {
    final smsRepo = ref.read(smsRepositoryProvider);
    final tx = TransactionModel(
      id: const Uuid().v4(),
      amount: parsed.amount,
      category: category.name,
      bucket: parsed.type == 'credit' ? BudgetBucket.income : category.bucket,
      accountId: account.id,
      date: sms.date,
      payee: parsed.payee,
      note: 'Auto-parsed from SMS alert',
      refId: parsed.refId,
    );
    await ref.read(transactionListProvider.notifier).add(tx);
    await smsRepo.markParsed(sms.id);
  }

  /// Asks the user to confirm (or change) both the category and the
  /// account this parsed SMS should be filed under before it's added.
  /// Category defaults to a guess derived from the merchant/payee name --
  /// often wrong for income (a salary credit's "payee" is an employer
  /// name, which never matches a category preset). Account defaults to
  /// [SmsDuplicateDetector.resolveAccount]'s best guess, which is only
  /// ever a *guess* (exact last-4 match if the account has one set,
  /// otherwise a fuzzy name/id check) -- for a card SMS with no confident
  /// match at all, [bestGuessAccount] is null and the dropdown just falls
  /// back to the first account, same as everywhere else in the app,
  /// rather than silently skipping the SMS entirely.
  Future<({TransactionCategory category, AccountModel account})?>
  _pickCategoryAndAccount(
    TransactionCategory defaultCategory,
    ParsedSms parsed,
    List<AccountModel> accounts,
    AccountModel? bestGuessAccount,
  ) async {
    final isIncome = parsed.type == 'credit';
    // The user's own categories too: make sure they're loaded first.
    await ref.read(customCategoryListProvider.notifier).refresh();
    if (!mounted) return null;
    final options = TransactionCategory.all
        .where(
          (c) =>
              c.bucket != BudgetBucket.transfer &&
              (isIncome
                  ? c.bucket == BudgetBucket.income
                  : c.bucket != BudgetBucket.income),
        )
        .toList();
    TransactionCategory selectedCategory = options.contains(defaultCategory)
        ? defaultCategory
        : options.first;
    AccountModel selectedAccount = bestGuessAccount ?? accounts.first;

    return showDialog<({TransactionCategory category, AccountModel account})>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            final colors = context.colors;
            return AlertDialog(
              backgroundColor: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              ),
              title: Text(
                'Confirm Transaction',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '₹${parsed.amount.toStringAsFixed(2)} · ${parsed.payee}',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                  AppSizes.h12,
                  DropdownButtonFormField<TransactionCategory>(
                    initialValue: selectedCategory,
                    dropdownColor: colors.surface,
                    style: TextStyle(color: colors.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Category',
                      labelStyle: TextStyle(color: colors.textSecondary),
                    ),
                    items: options.map((c) {
                      return DropdownMenuItem(
                        value: c,
                        child: Text('${c.icon}  ${c.name}'),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setStateDialog(() => selectedCategory = val);
                      }
                    },
                  ),
                  AppSizes.h12,
                  DropdownButtonFormField<AccountModel>(
                    initialValue: selectedAccount,
                    dropdownColor: colors.surface,
                    style: TextStyle(color: colors.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Account',
                      labelStyle: TextStyle(color: colors.textSecondary),
                      helperText: bestGuessAccount == null
                          ? "Couldn't auto-match this SMS to an account -- "
                                'pick the right one'
                          : null,
                      helperStyle: TextStyle(
                        color: colors.warning,
                        fontSize: 11,
                      ),
                    ),
                    items: accounts.map((a) {
                      return DropdownMenuItem(value: a, child: Text(a.name));
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setStateDialog(() => selectedAccount = val);
                      }
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context, (
                    category: selectedCategory,
                    account: selectedAccount,
                  )),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.primary,
                  ),
                  child: const Text(
                    'Confirm & Add',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _addItem(SmsInboxData sms) async {
    final parsed = SmsParser.parse(sms.messageBody, sender: sms.sender);
    if (parsed == null) {
      await ref.read(smsRepositoryProvider).markSkipped(sms.id);
      await _refresh();
      return;
    }

    final smsRepo = ref.read(smsRepositoryProvider);
    if (!await smsRepo.canParseMoreThisMonth()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Free tier allows up to $kFreeSmsParseLimit SMS parses per month. Upgrade to Pro for unlimited.',
          ),
          backgroundColor: context.colors.warning,
          action: SnackBarAction(
            label: 'See Pro',
            onPressed: () => openPro(context),
          ),
        ),
      );
      return;
    }

    final accounts = await ref.read(accountsRepositoryProvider).getAccounts();
    if (!mounted) return;
    if (accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add an account first to log this transaction.'),
        ),
      );
      return;
    }

    final bestGuessAccount = SmsDuplicateDetector.resolveAccount(
      accounts,
      parsed.accountLast4,
    );
    if (parsed.isCardPayment) {
      await _recordCardPayment(sms, parsed, accounts, bestGuessAccount);
      return;
    }
    final defaultCategory = TransactionCategory.getByName(parsed.payee);
    final choice = await _pickCategoryAndAccount(
      defaultCategory,
      parsed,
      accounts,
      bestGuessAccount,
    );
    if (!mounted || choice == null) return;

    await _addSingle(
      sms,
      parsed,
      category: choice.category,
      account: choice.account,
    );
    await ref.read(accountListProvider.notifier).refresh();
    if (!mounted) return;
    await _refresh();
  }

  /// A card bill payment is a transfer: money leaves a bank account and the
  /// card's outstanding goes down. The SMS names one side (the card, for
  /// the card's "payment received" SMS; the bank, for the bank's "debited
  /// towards credit card" SMS) and the user confirms both.
  Future<void> _recordCardPayment(
    SmsInboxData sms,
    ParsedSms parsed,
    List<AccountModel> accounts,
    AccountModel? matched,
  ) async {
    if (accounts.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Add both the paying bank account and the credit card first.',
          ),
        ),
      );
      return;
    }
    final fromCardSms = parsed.type == 'credit';
    final cards = accounts.where((a) => a.type == 'credit_card').toList();

    // The card being paid: matched from the card's SMS, else the first card.
    final card =
        (fromCardSms ? matched : null) ??
        (cards.isNotEmpty ? cards.first : null);

    // Paying account: matched from the bank's SMS, else whichever account
    // paid this card last time, else the first account that is not a card.
    AccountModel? payer = fromCardSms ? null : matched;
    if (payer == null && card != null) {
      final existing = await ref
          .read(transactionRepositoryProvider)
          .getTransactions();
      TransactionModel? last;
      for (final t in existing) {
        if (!t.isTransfer || t.toAccountId != card.id) continue;
        if (last == null || t.date.isAfter(last.date)) last = t;
      }
      final lastPayerId = last?.accountId;
      payer = accounts.where((a) => a.id == lastPayerId).firstOrNull;
    }
    final paidFrom =
        payer ??
        accounts.firstWhere(
          (a) => a.type != 'credit_card',
          orElse: () => accounts.first,
        );
    final paidTo =
        card ??
        accounts.firstWhere((a) => a != paidFrom, orElse: () => accounts.last);

    if (!mounted) return;
    final choice = await showTransferAccountsDialog(
      context,
      title: 'Record card payment',
      subtitle: '₹${parsed.amount.toStringAsFixed(2)} credit card bill payment',
      accounts: accounts,
      from: paidFrom,
      to: paidTo,
    );
    if (!mounted || choice == null) return;

    await ref
        .read(transactionListProvider.notifier)
        .add(
          TransactionModel(
            id: const Uuid().v4(),
            amount: parsed.amount,
            category: TransactionCategory.cardPayment.name,
            bucket: BudgetBucket.transfer,
            accountId: choice.from.id,
            toAccountId: choice.to.id,
            date: sms.date,
            payee: 'Card bill payment',
            note: 'Auto-parsed from SMS alert',
            refId: parsed.refId,
          ),
        );
    await ref.read(smsRepositoryProvider).markParsed(sms.id);
    await ref.read(accountListProvider.notifier).refresh();
    if (!mounted) return;
    await _refresh();
  }

  Widget _duplicateNote(String message) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.content_copy_rounded, size: 14, color: colors.warning),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colors.warning, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _skipItem(SmsInboxData sms) async {
    await ref.read(smsRepositoryProvider).markSkipped(sms.id);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSizes.radiusLg),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSizes.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              AppSizes.h12,
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Review Bank SMS',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Text(
                    '$_remainingThisMonth/$kFreeSmsParseLimit left this month',
                    style: TextStyle(color: colors.textSecondary, fontSize: 11),
                  ),
                ],
              ),
              AppSizes.h16,
              if (_loading)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (!_hasPermission)
                Expanded(child: _buildPermissionRequest())
              else
                Expanded(child: _buildQueue()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPermissionRequest() {
    final colors = context.colors;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.sms_rounded, color: colors.primaryLight, size: 48),
          AppSizes.h16,
          Text(
            'Detect transactions automatically',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          AppSizes.h8,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSizes.lg),
            child: Text(
              _permanentlyDenied
                  ? 'SMS permission was denied. You can still add transactions manually, or enable it from system settings.'
                  : 'FinFlow can read bank and UPI SMS alerts on this device to suggest transactions -- nothing is sent anywhere; parsing happens entirely on your device. You can always add transactions manually instead.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
          AppSizes.h24,
          ElevatedButton(
            onPressed: _permanentlyDenied
                ? openAppSettings
                : _requestPermission,
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              ),
            ),
            child: Text(
              _permanentlyDenied ? 'Open Settings' : 'Enable SMS Detection',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          AppSizes.h8,
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              "I'll add transactions manually",
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQueue() {
    final colors = context.colors;
    if (_queue.isEmpty) {
      return Center(
        child: Text(
          "You're all caught up.\nNo pending SMS to review.",
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.textSecondary),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: _queue.length,
            itemBuilder: (context, index) {
              final sms = _queue[index];
              final parsed = SmsParser.parse(
                sms.messageBody,
                sender: sms.sender,
              );
              return Card(
                color: colors.cardBg,
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(AppSizes.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            sms.sender,
                            style: TextStyle(
                              color: colors.primaryLight,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            DateFormat('dd MMM hh:mm a').format(sms.date),
                            style: TextStyle(
                              color: colors.textMuted,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                      AppSizes.h8,
                      Text(
                        sms.messageBody,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                      if (parsed != null) ...[
                        AppSizes.h8,
                        Text(
                          '₹${parsed.amount.toStringAsFixed(2)} · ${parsed.payee} · Confidence: ${parsed.confidenceScore}%',
                          style: TextStyle(
                            color:
                                parsed.confidenceScore >= _autoAcceptConfidence
                                ? colors.success
                                : colors.warning,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (parsed.isCardPayment &&
                            _matches[sms.id] != DuplicateMatch.recordedTransfer)
                          _duplicateNote(
                            'Credit card bill payment: it will be recorded '
                            'as a transfer from your bank to the card, not '
                            'as income or spending.',
                          ),
                        if (_matches[sms.id] == DuplicateMatch.recordedTransfer)
                          _duplicateNote(
                            'Already recorded as a card payment or transfer. '
                            'Skip it.',
                          )
                        else if (_matches[sms.id] == DuplicateMatch.duplicate)
                          _duplicateNote(
                            'Looks already recorded: same reference, or the '
                            'same amount and account within 5 minutes. Skip '
                            'it unless this was a separate payment.',
                          )
                        else if (_matches[sms.id] == DuplicateMatch.possible)
                          _duplicateNote(
                            'Possible duplicate: a transaction with the same '
                            'amount and account is already logged today.',
                          ),
                      ] else ...[
                        AppSizes.h8,
                        Text(
                          "Couldn't parse this message automatically.",
                          style: TextStyle(color: colors.error, fontSize: 11),
                        ),
                      ],
                      AppSizes.h12,
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton(
                            onPressed: () => _skipItem(sms),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: colors.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AppSizes.radiusSm,
                                ),
                              ),
                            ),
                            child: Text(
                              'Skip',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 11,
                              ),
                            ),
                          ),
                          AppSizes.w8,
                          ElevatedButton(
                            onPressed: parsed != null
                                ? () => _addItem(sms)
                                : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.primary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AppSizes.radiusSm,
                                ),
                              ),
                            ),
                            child: Text(
                              parsed != null && parsed.isCardPayment
                                  ? 'Record card payment'
                                  : 'Add',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
