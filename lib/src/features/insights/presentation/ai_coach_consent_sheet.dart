import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../legal/domain/legal_document.dart';
import '../../legal/presentation/legal_screen.dart';
import '../../profile/data/profile_repository.dart';
import '../application/ai_tips_controller.dart';

/// Asks before the AI money coach is turned on, saying exactly what is
/// sent to Google Gemini. Turns it on only when the person agrees; never
/// for anyone under 18. Returns whether it is on.
Future<bool> askToEnableAiCoach(BuildContext context, WidgetRef ref) async {
  final age = ref.read(personalProfileProvider).valueOrNull?.age();
  if (!isAdultForAi(age)) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'The AI money coach is only for people aged 18 and over.',
        ),
      ),
    );
    return false;
  }
  final agreed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => const _ConsentSheet(),
  );
  if (agreed != true) return false;
  await ref.read(aiTipsEnabledProvider.notifier).set(true);
  return true;
}

class _ConsentSheet extends StatelessWidget {
  const _ConsentSheet();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final body = TextStyle(
      color: colors.textPrimary,
      fontSize: 13,
      height: 1.4,
    );
    Widget point(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('•  ', style: body),
          Expanded(child: Text(text, style: body)),
        ],
      ),
    );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSizes.lg,
          0,
          AppSizes.lg,
          AppSizes.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Turn on the AI money coach?',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            AppSizes.h8,
            Text(
              'The coach looks at your spending, loans, investments and '
              'goals and suggests how to save more, clear loans and reach '
              'your goals. To do this FinFlow sends Google Gemini:',
              style: body,
            ),
            AppSizes.h8,
            point('Rounded amounts, never exact balances'),
            point('Your spending categories and the merchants you pay most'),
            point('Your loans, investments and goals'),
            point(
              'Your age band, work, family size, city, goal and risk '
              'comfort',
            ),
            AppSizes.h4,
            Text(
              'Never your name, email, account or card numbers, notes or '
              'SMS text. Google does not use it to train its models. The '
              'tips are general guidance, not investment advice. You can '
              'turn the coach off any time in Settings.',
              style: body.copyWith(color: colors.textSecondary),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => openLegal(context, LegalDoc.privacy),
                child: const Text('Read the Privacy Policy'),
              ),
            ),
            AppSizes.h8,
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Not now'),
                  ),
                ),
                AppSizes.w12,
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text('I agree, turn on'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
