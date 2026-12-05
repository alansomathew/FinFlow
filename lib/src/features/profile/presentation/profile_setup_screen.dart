import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../../auth/data/auth_repository.dart';
import '../../onboarding/presentation/onboarding_screen.dart';
import '../data/profile_repository.dart';
import '../domain/personal_profile.dart';

/// Shows [child] once the profile has a name and date of birth; until
/// then, after any sign-in (Google, email or guest), the profile form.
class ProfileGate extends ConsumerWidget {
  const ProfileGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(personalProfileProvider);
    return profile.when(
      // Profile first, then the set-up guide for a new user.
      data: (p) => p != null && p.isComplete
          ? OnboardingGate(child: child)
          : const ProfileSetupScreen(),
      // Never lock someone out over a storage error.
      error: (_, _) => child,
      loading: () => Scaffold(
        backgroundColor: context.colors.background,
        body: const Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

/// "About you": name and date of birth (required), then occupation,
/// family, main goal, city and risk comfort (all optional). Used after
/// sign-in and from Settings → Your profile ([editing]).
class ProfileSetupScreen extends ConsumerStatefulWidget {
  const ProfileSetupScreen({super.key, this.editing = false});

  final bool editing;

  @override
  ConsumerState<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends ConsumerState<ProfileSetupScreen> {
  final _name = TextEditingController();
  final _city = TextEditingController();
  DateTime? _dob;
  String? _occupation;
  bool? _married;
  int _kids = 0;
  bool _parents = false;
  String? _goal;
  String? _risk;
  bool _saving = false;
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    final saved = ref.read(personalProfileProvider).valueOrNull;
    final user = ref.read(authProvider);
    if (saved != null) {
      _name.text = saved.name;
      _city.text = saved.city;
      _dob = saved.dob;
      _occupation = saved.occupation;
      _married = saved.married;
      _kids = saved.kids;
      _parents = saved.parentsDependent;
      _goal = saved.goal;
      _risk = saved.risk;
    } else if (user != null &&
        !user.isGuest &&
        user.displayName.isNotEmpty &&
        !user.displayName.contains('@')) {
      // From Google: a starting point the user can change.
      _name.text = user.displayName;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 25, now.month, now.day),
      firstDate: DateTime(now.year - 100),
      lastDate: DateTime(now.year - 13, now.month, now.day),
      initialDatePickerMode: DatePickerMode.year,
      helpText: 'Date of birth',
    );
    if (picked != null) setState(() => _dob = picked);
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    if (_name.text.trim().isEmpty || _dob == null) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    await ref
        .read(personalProfileProvider.notifier)
        .save(
          PersonalProfile(
            name: _name.text,
            dob: _dob,
            occupation: _occupation,
            married: _married,
            kids: _kids,
            parentsDependent: _parents,
            goal: _goal,
            city: _city.text,
            risk: _risk,
          ),
        );
    // From Settings it's a pushed page; after sign-in the gate swaps to
    // the app by itself.
    if (widget.editing && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    Widget label(String text, {String? hint}) => Padding(
      padding: const EdgeInsets.only(top: AppSizes.lg, bottom: AppSizes.sm),
      child: Text.rich(
        TextSpan(
          text: text,
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
          children: [
            if (hint != null)
              TextSpan(
                text: '  $hint',
                style: TextStyle(
                  color: colors.textMuted,
                  fontWeight: FontWeight.normal,
                  fontSize: 12,
                ),
              ),
          ],
        ),
      ),
    );

    Widget chips<T>(Map<T, String> options, T? value, ValueChanged<T?> pick) =>
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in options.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: value == e.key,
                onSelected: (on) => pick(on ? e.key : null),
              ),
          ],
        );

    final age = _dob == null ? null : PersonalProfile(dob: _dob).age();

    return Scaffold(
      backgroundColor: colors.background,
      appBar: widget.editing ? AppBar(title: const Text('Your profile')) : null,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSizes.lg),
          children: [
            if (!widget.editing) ...[
              Text(
                'About you',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              AppSizes.h8,
              Text(
                'A few details so FinFlow\'s tips fit your age and situation. '
                'Only your name and date of birth are needed; you can change '
                'everything later in Settings.',
                style: TextStyle(color: colors.textSecondary),
              ),
            ],
            label('Your name'),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: colors.textPrimary),
              decoration: InputDecoration(
                hintText: 'What should we call you?',
                errorText: _tried && _name.text.trim().isEmpty
                    ? 'Enter your name'
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            label('Date of birth'),
            InkWell(
              onTap: _pickDob,
              child: InputDecorator(
                decoration: InputDecoration(
                  errorText: _tried && _dob == null
                      ? 'Pick your date of birth'
                      : null,
                  suffixIcon: const Icon(Icons.cake_outlined),
                ),
                child: Text(
                  _dob == null
                      ? 'Select'
                      : '${DateFormat('d MMMM yyyy').format(_dob!)} · $age years',
                  style: TextStyle(
                    color: _dob == null ? colors.textMuted : colors.textPrimary,
                  ),
                ),
              ),
            ),
            label('What do you do?', hint: 'optional'),
            chips(
              PersonalProfile.occupations,
              _occupation,
              (v) => setState(() => _occupation = v),
            ),
            label('Family', hint: 'optional'),
            chips(
              const {true: 'Married', false: 'Single'},
              _married,
              (v) => setState(() => _married = v),
            ),
            AppSizes.h8,
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Children',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
                IconButton(
                  onPressed: _kids > 0 ? () => setState(() => _kids--) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text(
                  '$_kids',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  onPressed: _kids < 10 ? () => setState(() => _kids++) : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _parents,
              activeThumbColor: colors.primary,
              onChanged: (v) => setState(() => _parents = v),
              title: Text(
                'Parents depend on my income',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
            label('Main money goal', hint: 'optional'),
            chips(
              PersonalProfile.goals,
              _goal,
              (v) => setState(() => _goal = v),
            ),
            label('City', hint: 'optional'),
            TextField(
              controller: _city,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: colors.textPrimary),
              decoration: const InputDecoration(hintText: 'e.g. Pune'),
            ),
            label('Comfort with investment risk', hint: 'optional'),
            chips(
              PersonalProfile.risks,
              _risk,
              (v) => setState(() => _risk = v),
            ),
            AppSizes.h32,
            ElevatedButton(
              onPressed: _saving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: Text(
                widget.editing ? 'Save' : 'Continue',
                style: const TextStyle(color: Colors.white, fontSize: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
