import 'package:finflow/src/features/investments/data/amfi_nav_source.dart';
import 'package:flutter_test/flutter_test.dart';

/// Trimmed from a real NAVAll.txt (current 8-column format), plus rows in
/// the older 6-column format and rows the parser must skip.
const _sample = '''
Scheme Code;ISIN Div Payout/ ISIN Growth;ISIN Div Reinvestment;Scheme Name;Plan;Option;Net Asset Value;Date

Open Ended Schemes(Equity Scheme - Flexi Cap Fund)

Axis Mutual Fund

135762;INF846K01WO1;-;Axis Children's Fund;Direct Plan;Growth Option;31.6725;04-Dec-2026
135765;INF846K01WP8;-;Axis Children's Fund;Direct Plan;IDCW Option;29.1761;04-Dec-2026

Old Format Mutual Fund

120503;INF209K01YN0;-;Old Fund - Direct Plan - Growth;84.2100;03-Dec-2026
999001;INF000000001;-;Fund Without NAV;Direct Plan;Growth Option;N.A.;04-Dec-2026
999002;INF000000002;-;Zero NAV Fund;Regular Plan;Growth Option;0.0000;04-Dec-2026
999003;INF000000003;-;Bad Date Fund;Direct Plan;Growth Option;10.5;yesterday
''';

void main() {
  test('reads current and older rows, skips headers and bad rows', () {
    final navs = parseAmfiNav(_sample);
    expect(navs.map((n) => n.schemeCode), ['135762', '135765', '120503']);

    final axis = navs.first;
    expect(axis.name, "Axis Children's Fund");
    expect(axis.plan, 'Direct Plan');
    expect(axis.option, 'Growth Option');
    expect(axis.nav, 31.6725);
    expect(axis.date, DateTime(2026, 12, 4));
    expect(axis.fullName, "Axis Children's Fund · Direct Plan · Growth Option");

    final old = navs.last;
    expect(old.name, 'Old Fund - Direct Plan - Growth');
    expect(old.plan, '');
    expect(old.nav, 84.21);
    expect(old.date, DateTime(2026, 12, 3));
  });

  test('handles Windows line endings', () {
    final navs = parseAmfiNav(_sample.replaceAll('\n', '\r\n'));
    expect(navs, hasLength(3));
  });

  test('AMFI dates', () {
    expect(parseAmfiDate('04-Dec-2026'), DateTime(2026, 12, 4));
    expect(parseAmfiDate('31-jan-2027'), DateTime(2027, 1, 31));
    expect(parseAmfiDate('2026-12-04'), isNull);
  });
}
