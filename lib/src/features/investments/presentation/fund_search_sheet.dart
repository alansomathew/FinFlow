import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../data/amfi_nav_source.dart';

/// Opens the fund search and returns the chosen fund (null if closed).
Future<FundNav?> showFundSearch(BuildContext context) {
  return showModalBottomSheet<FundNav>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSizes.radiusLg),
      ),
    ),
    builder: (_) => const FractionallySizedBox(
      heightFactor: 0.9,
      child: _FundSearchSheet(),
    ),
  );
}

/// Searches every mutual fund in AMFI's daily list by name. Downloads the
/// list first if this phone hasn't got today's.
class _FundSearchSheet extends ConsumerStatefulWidget {
  const _FundSearchSheet();

  @override
  ConsumerState<_FundSearchSheet> createState() => _FundSearchSheetState();
}

class _FundSearchSheetState extends ConsumerState<_FundSearchSheet> {
  final _query = TextEditingController();
  Timer? _debounce;
  bool _downloading = true;
  String? _error;
  List<FundNav> _results = const [];

  FundNavRepository get _repo => ref.read(fundNavRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    setState(() {
      _downloading = true;
      _error = null;
    });
    try {
      await _repo.refreshIfStale();
    } catch (e) {
      // An older list still works for searching.
      if (await _repo.lastFetched() == null) {
        _error =
            'Could not download the fund list from AMFI. Check your '
            'internet connection and try again.';
      }
    }
    if (!mounted) return;
    setState(() => _downloading = false);
    if (_query.text.isNotEmpty) _search(_query.text);
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () => _search(text));
  }

  Future<void> _search(String text) async {
    final results = await _repo.search(text);
    if (mounted) setState(() => _results = results);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final date = DateFormat('d MMM');

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSizes.md,
        AppSizes.md,
        AppSizes.md,
        MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Find your mutual fund',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          AppSizes.h4,
          Text(
            'From AMFI\'s daily NAV list. Its price then updates every day.',
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
          ),
          AppSizes.h12,
          TextField(
            controller: _query,
            autofocus: true,
            enabled: !_downloading && _error == null,
            onChanged: _onChanged,
            style: TextStyle(color: colors.textPrimary),
            decoration: const InputDecoration(
              hintText: 'e.g. parag flexi cap direct',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          AppSizes.h8,
          Expanded(
            child: _downloading
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        AppSizes.h12,
                        Text(
                          'Getting today\'s fund list from AMFI…',
                          style: TextStyle(color: colors.textSecondary),
                        ),
                      ],
                    ),
                  )
                : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.textSecondary),
                        ),
                        AppSizes.h12,
                        OutlinedButton(
                          onPressed: _prepare,
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  )
                : _results.isEmpty
                ? Center(
                    child: Text(
                      _query.text.trim().length < 2
                          ? 'Type part of the fund\'s name'
                          : 'No fund matches. Try fewer words.',
                      style: TextStyle(color: colors.textMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: _results.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: colors.border),
                    itemBuilder: (context, i) {
                      final f = _results[i];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          f.name,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13,
                          ),
                        ),
                        subtitle: Text(
                          [
                            if (f.plan.isNotEmpty) f.plan,
                            if (f.option.isNotEmpty) f.option,
                            'NAV ₹${f.nav.toStringAsFixed(2)} '
                                'on ${date.format(f.date)}',
                          ].join(' · '),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                        onTap: () => Navigator.pop(context, f),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
