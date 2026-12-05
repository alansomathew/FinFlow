import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/app_database.dart';
import '../../../database/database_provider.dart';
import '../../insights/data/daily_budget_repository.dart';
import 'investments_repository.dart';

/// One scheme's NAV from AMFI's daily file.
class FundNav {
  const FundNav({
    required this.schemeCode,
    required this.name,
    required this.nav,
    required this.date,
    this.plan = '',
    this.option = '',
  });

  final String schemeCode;
  final String name;
  final String plan;
  final String option;
  final double nav;
  final DateTime date;

  /// Name with plan and option, as people recognise the fund.
  String get fullName =>
      [name, plan, option].where((s) => s.trim().isNotEmpty).join(' · ');
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

/// '04-Dec-2026' → DateTime(2026, 12, 4); null when unreadable.
DateTime? parseAmfiDate(String text) {
  final p = text.trim().split('-');
  if (p.length != 3) return null;
  final day = int.tryParse(p[0]);
  final month = _months[p[1].toLowerCase()];
  final year = int.tryParse(p[2]);
  if (day == null || month == null || year == null) return null;
  return DateTime(year, month, day);
}

/// Parses AMFI's NAVAll.txt. Rows are `;`-separated:
/// `code;ISIN growth/payout;ISIN reinvest;name[;plan;option];NAV;date`
/// (the plan and option columns are newer). Header, category and fund
/// house lines, and rows without a usable NAV (`N.A.`, 0), are skipped.
List<FundNav> parseAmfiNav(String text) {
  final out = <FundNav>[];
  for (final raw in const LineSplitter().convert(text)) {
    final parts = raw.split(';');
    if (parts.length < 6) continue;
    final code = parts.first.trim();
    if (code.isEmpty || int.tryParse(code) == null) continue;
    final nav = double.tryParse(parts[parts.length - 2].trim());
    final date = parseAmfiDate(parts.last);
    if (nav == null || nav <= 0 || date == null) continue;
    final hasPlan = parts.length >= 8;
    out.add(
      FundNav(
        schemeCode: code,
        name: parts[3].trim(),
        plan: hasPlan ? parts[4].trim() : '',
        option: hasPlan ? parts[5].trim() : '',
        nav: nav,
        date: date,
      ),
    );
  }
  return out;
}

String _dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Downloads AMFI's daily NAV file (about 2 MB), keeps every scheme in the
/// `fund_navs` table, and moves linked holdings to the latest NAV. Runs on
/// the phone: in the background job, when the app opens, and when the fund
/// search needs the list.
class FundNavRepository {
  FundNavRepository(this._ref);

  final Ref _ref;

  static final _url = Uri.parse('https://portal.amfiindia.com/spages/NAVAll.txt');

  AppDatabase get _db => _ref.read(appDatabaseProvider);

  /// Whether any holding follows a NAV (only then is a daily download
  /// worth the data).
  Future<bool> hasLinkedHoldings() async {
    final rows =
        await (_db.select(_db.investments)..where(
              (t) => t.deletedAt.isNull() & t.schemeCode.isNotNull(),
            ))
            .get();
    return rows.isNotEmpty;
  }

  /// When the list was last downloaded, or null.
  Future<DateTime?> lastFetched() async {
    final max = _db.fundNavs.updatedAt.max();
    final row = await (_db.selectOnly(_db.fundNavs)..addColumns([max]))
        .getSingle();
    return row.read(max);
  }

  /// Downloads when the list is missing or from an earlier day ([force]
  /// downloads anyway), then updates linked holdings. Returns how many
  /// holdings got a new price; throws on a network or file problem.
  Future<int> refreshIfStale({bool force = false}) async {
    final now = _ref.read(clockProvider)();
    final last = await lastFetched();
    final fresh =
        last != null &&
        last.year == now.year &&
        last.month == now.month &&
        last.day == now.day;
    if (!force && fresh) return applyToHoldings();

    final text = await _download();
    final navs = await Isolate.run(() => parseAmfiNav(text));
    if (navs.isEmpty) throw const FormatException('No NAVs in AMFI file');
    await _db.batch((b) {
      b.insertAllOnConflictUpdate(_db.fundNavs, [
        for (final n in navs)
          FundNavsCompanion.insert(
            schemeCode: n.schemeCode,
            name: n.name,
            plan: Value(n.plan),
            option: Value(n.option),
            nav: n.nav,
            navDate: _dayKey(n.date),
            updatedAt: Value(now),
          ),
      ]);
    });
    return applyToHoldings();
  }

  Future<String> _download() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(_url);
      final response = await request.close().timeout(
        const Duration(seconds: 60),
      );
      if (response.statusCode != 200) {
        throw HttpException('AMFI returned ${response.statusCode}', uri: _url);
      }
      // AMFI serves Latin-1/Windows-1252 text; latin1 never fails on it.
      return await response
          .transform(latin1.decoder)
          .join()
          .timeout(const Duration(seconds: 90));
    } finally {
      client.close(force: true);
    }
  }

  /// Sets each linked holding's price to its scheme's NAV, saving (and
  /// syncing) only the ones that changed. Returns how many changed.
  Future<int> applyToHoldings() async {
    final repo = _ref.read(investmentsRepositoryProvider);
    var changed = 0;
    for (final inv in await repo.getInvestments()) {
      final code = inv.schemeCode;
      if (code == null || code.isEmpty) continue;
      final nav = await navFor(code);
      if (nav == null) continue;
      // Prices are stored in paise.
      if ((nav.nav * 100).round() == (inv.currentPrice * 100).round()) {
        continue;
      }
      await repo.addInvestment(inv.withPrice(nav.nav));
      changed++;
    }
    return changed;
  }

  Future<FundNav?> navFor(String schemeCode) async {
    final row = await (_db.select(
      _db.fundNavs,
    )..where((t) => t.schemeCode.equals(schemeCode))).getSingleOrNull();
    return row == null ? null : _toNav(row);
  }

  /// Funds whose name contains every word of [query] (case-insensitive),
  /// Direct and Growth plans first.
  Future<List<FundNav>> search(String query, {int limit = 40}) async {
    final words = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 1)
        .toList();
    if (words.isEmpty) return [];
    final q = _db.select(_db.fundNavs);
    for (final w in words) {
      q.where((t) => t.name.lower().like('%$w%'));
    }
    q.limit(200);
    final rows = (await q.get()).map(_toNav).toList();
    int rank(FundNav n) =>
        (n.plan.toLowerCase().contains('direct') ? 0 : 2) +
        (n.option.toLowerCase().contains('growth') ? 0 : 1);
    rows.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : a.fullName.compareTo(b.fullName);
    });
    return rows.take(limit).toList();
  }

  FundNav _toNav(FundNavRow row) => FundNav(
    schemeCode: row.schemeCode,
    name: row.name,
    plan: row.plan,
    option: row.option,
    nav: row.nav,
    date: DateTime.tryParse(row.navDate) ?? DateTime(2000),
  );
}

final fundNavRepositoryProvider = Provider<FundNavRepository>(
  (ref) => FundNavRepository(ref),
);

/// For the background job and app open: refresh only when a holding is
/// linked; never throws (a failed download is retried next time).
Future<int> refreshNavsIfLinked(FundNavRepository repo) async {
  try {
    if (!await repo.hasLinkedHoldings()) return 0;
    return await repo.refreshIfStale();
  } catch (e) {
    debugPrint('AMFI NAV refresh failed: $e');
    return 0;
  }
}
