import 'package:flutter/material.dart';

import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../accounts/data/accounts_repository.dart';

/// Asks which account money moved from and to, for a transfer such as a
/// credit card bill payment. Returns null if cancelled. Confirm stays
/// disabled while both sides are the same account.
Future<({AccountModel from, AccountModel to})?> showTransferAccountsDialog(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<AccountModel> accounts,
  required AccountModel from,
  required AccountModel to,
}) {
  // One entry per id, so the dropdowns never see two equal values.
  final options = {for (final a in accounts) a.id: a}.values.toList();
  var selectedFrom = options.firstWhere(
    (a) => a == from,
    orElse: () => options.first,
  );
  var selectedTo = options.firstWhere(
    (a) => a == to,
    orElse: () => options.last,
  );

  return showDialog<({AccountModel from, AccountModel to})>(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setStateDialog) {
          final colors = context.colors;
          final sameAccount = selectedFrom == selectedTo;

          DropdownButtonFormField<AccountModel> picker({
            required String label,
            required AccountModel value,
            required ValueChanged<AccountModel> onPicked,
          }) {
            return DropdownButtonFormField<AccountModel>(
              initialValue: value,
              dropdownColor: colors.surface,
              style: TextStyle(color: colors.textPrimary),
              decoration: InputDecoration(
                labelText: label,
                labelStyle: TextStyle(color: colors.textSecondary),
              ),
              items: options
                  .map((a) => DropdownMenuItem(value: a, child: Text(a.name)))
                  .toList(),
              onChanged: (val) {
                if (val != null) setStateDialog(() => onPicked(val));
              },
            );
          }

          return AlertDialog(
            backgroundColor: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
            ),
            title: Text(
              title,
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
                  subtitle,
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
                AppSizes.h12,
                picker(
                  label: 'Paid from',
                  value: selectedFrom,
                  onPicked: (a) => selectedFrom = a,
                ),
                AppSizes.h12,
                picker(
                  label: 'Paid to',
                  value: selectedTo,
                  onPicked: (a) => selectedTo = a,
                ),
                if (sameAccount) ...[
                  AppSizes.h8,
                  Text(
                    'Pick two different accounts.',
                    style: TextStyle(color: colors.error, fontSize: 11),
                  ),
                ],
                AppSizes.h8,
                Text(
                  'A transfer is not income or spending: it moves money '
                  'between your own accounts.',
                  style: TextStyle(color: colors.textMuted, fontSize: 11),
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
                onPressed: sameAccount
                    ? null
                    : () => Navigator.pop(context, (
                        from: selectedFrom,
                        to: selectedTo,
                      )),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.primary,
                ),
                child: const Text(
                  'Record',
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
