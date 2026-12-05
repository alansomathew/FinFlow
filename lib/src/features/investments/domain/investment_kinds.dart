/// How an investment's value is worked out.
enum ValueMethod {
  /// Units × price, the price updated by the user (stocks, funds, gold).
  market,

  /// One deposit growing with compound interest (FD, Post Office TD, NSC).
  lumpSum,

  /// Equal monthly deposits growing with compound interest (RD, PPF, SSY,
  /// EPF).
  recurring,

  /// One deposit that pays its interest out (Post Office MIS, SCSS); the
  /// deposit itself stays the same.
  payout,

  /// Kisan Vikas Patra: the deposit doubles over the term.
  doubling,

  /// Chit fund (chitti): monthly instalments, one auction prize.
  chit,
}

/// Groups shown as tabs.
enum InvestmentGroup {
  market('Market'),
  deposit('Deposits & schemes'),
  chit('Chit funds');

  const InvestmentGroup(this.label);

  final String label;
}

/// One kind of investment people in India commonly hold, with sensible
/// defaults. Rates are prefills only (the user can change them):
/// Post Office small savings rates as notified for October–December 2026,
/// unchanged since January 2024. Bank and company deposits vary by
/// institution, so they have no default rate.
class InvestmentKind {
  const InvestmentKind({
    required this.id,
    required this.label,
    required this.group,
    required this.method,
    this.defaultRate,
    this.defaultTenureMonths,
    this.depositMonths,
    this.compoundsPerYear = 4,
    this.payoutsPerYear = 0,
    this.monthlyDeposit = false,
    this.hint,
  });

  /// Stored in the database; never change an existing one.
  final String id;
  final String label;
  final InvestmentGroup group;
  final ValueMethod method;

  /// Interest rate, % a year.
  final double? defaultRate;
  final int? defaultTenureMonths;

  /// For schemes where deposits stop before maturity (SSY: 15 of 21
  /// years). Null means deposits run the whole tenure.
  final int? depositMonths;
  final int compoundsPerYear;

  /// For payout schemes: 12 = monthly (MIS), 4 = quarterly (SCSS).
  final int payoutsPerYear;

  /// Paid in every month (RD, SIP, PPF, chit).
  final bool monthlyDeposit;

  /// A line of help in the form.
  final String? hint;

  /// Category used when a payment into it is posted as a transaction:
  /// always a preset Savings category, so it counts in Savings envelopes
  /// and the 50/30/20 split. The investment's name goes in the payee.
  String get postingCategory => switch (id) {
    'sip' || 'mf' || 'etf' => 'SIP',
    'stock' => 'Stocks',
    'gold' || 'sgb' => 'Gold',
    'chit' => 'Chit Fund',
    _ => 'FD / RD',
  };

  static const all = <InvestmentKind>[
    // Market: value from the price the user updates.
    InvestmentKind(
      id: 'stock',
      label: 'Stocks',
      group: InvestmentGroup.market,
      method: ValueMethod.market,
    ),
    InvestmentKind(
      id: 'mf',
      label: 'Mutual fund (lump sum)',
      group: InvestmentGroup.market,
      method: ValueMethod.market,
    ),
    InvestmentKind(
      id: 'sip',
      label: 'Mutual fund SIP',
      group: InvestmentGroup.market,
      method: ValueMethod.market,
      monthlyDeposit: true,
      hint:
          'Enter units and NAV from your statement; the monthly SIP is '
          'added as a Savings transaction.',
    ),
    InvestmentKind(
      id: 'etf',
      label: 'ETF / index fund',
      group: InvestmentGroup.market,
      method: ValueMethod.market,
    ),
    InvestmentKind(
      id: 'gold',
      label: 'Gold (digital / physical / ETF)',
      group: InvestmentGroup.market,
      method: ValueMethod.market,
      hint: 'Units in grams; price per gram.',
    ),
    InvestmentKind(
      id: 'sgb',
      label: 'Sovereign Gold Bond',
      group: InvestmentGroup.market,
      method: ValueMethod.market,
      hint: 'Units in grams; the 2.5% yearly interest is paid to your bank.',
    ),
    InvestmentKind(
      id: 'nps',
      label: 'NPS (National Pension System)',
      group: InvestmentGroup.market,
      method: ValueMethod.market,
    ),
    InvestmentKind(
      id: 'bond',
      label: 'Bonds / debentures',
      group: InvestmentGroup.market,
      method: ValueMethod.market,
    ),
    InvestmentKind(
      id: 'reit',
      label: 'REIT / InvIT',
      group: InvestmentGroup.market,
      method: ValueMethod.market,
    ),
    InvestmentKind(
      id: 'crypto',
      label: 'Crypto',
      group: InvestmentGroup.market,
      method: ValueMethod.market,
    ),

    // Post Office small savings schemes.
    InvestmentKind(
      id: 'po_rd',
      label: 'Post Office RD',
      group: InvestmentGroup.deposit,
      method: ValueMethod.recurring,
      defaultRate: 6.7,
      defaultTenureMonths: 60,
      monthlyDeposit: true,
    ),
    InvestmentKind(
      id: 'po_td1',
      label: 'Post Office TD (1 year)',
      group: InvestmentGroup.deposit,
      method: ValueMethod.lumpSum,
      defaultRate: 6.9,
      defaultTenureMonths: 12,
    ),
    InvestmentKind(
      id: 'po_td2',
      label: 'Post Office TD (2 years)',
      group: InvestmentGroup.deposit,
      method: ValueMethod.lumpSum,
      defaultRate: 7.0,
      defaultTenureMonths: 24,
    ),
    InvestmentKind(
      id: 'po_td3',
      label: 'Post Office TD (3 years)',
      group: InvestmentGroup.deposit,
      method: ValueMethod.lumpSum,
      defaultRate: 7.1,
      defaultTenureMonths: 36,
    ),
    InvestmentKind(
      id: 'po_td5',
      label: 'Post Office TD (5 years)',
      group: InvestmentGroup.deposit,
      method: ValueMethod.lumpSum,
      defaultRate: 7.5,
      defaultTenureMonths: 60,
    ),
    InvestmentKind(
      id: 'po_mis',
      label: 'Post Office MIS (monthly income)',
      group: InvestmentGroup.deposit,
      method: ValueMethod.payout,
      defaultRate: 7.4,
      defaultTenureMonths: 60,
      payoutsPerYear: 12,
    ),
    InvestmentKind(
      id: 'scss',
      label: 'Senior Citizens Savings Scheme',
      group: InvestmentGroup.deposit,
      method: ValueMethod.payout,
      defaultRate: 8.2,
      defaultTenureMonths: 60,
      payoutsPerYear: 4,
    ),
    InvestmentKind(
      id: 'nsc',
      label: 'NSC (National Savings Certificate)',
      group: InvestmentGroup.deposit,
      method: ValueMethod.lumpSum,
      defaultRate: 7.7,
      defaultTenureMonths: 60,
      compoundsPerYear: 1,
    ),
    InvestmentKind(
      id: 'kvp',
      label: 'Kisan Vikas Patra',
      group: InvestmentGroup.deposit,
      method: ValueMethod.doubling,
      defaultRate: 7.5,
      defaultTenureMonths: 115,
      hint: 'Doubles your money in 115 months at 7.5%.',
    ),
    InvestmentKind(
      id: 'ppf',
      label: 'PPF',
      group: InvestmentGroup.deposit,
      method: ValueMethod.recurring,
      defaultRate: 7.1,
      defaultTenureMonths: 180,
      compoundsPerYear: 1,
      monthlyDeposit: true,
      hint: 'Enter what you put in each month (yearly ₹500 to ₹1.5 lakh).',
    ),
    InvestmentKind(
      id: 'ssy',
      label: 'Sukanya Samriddhi Yojana',
      group: InvestmentGroup.deposit,
      method: ValueMethod.recurring,
      defaultRate: 8.2,
      defaultTenureMonths: 252,
      depositMonths: 180,
      compoundsPerYear: 1,
      monthlyDeposit: true,
      hint: 'Deposits for 15 years; matures at 21 years.',
    ),

    // Banks, employers and companies.
    InvestmentKind(
      id: 'bank_fd',
      label: 'Bank FD',
      group: InvestmentGroup.deposit,
      method: ValueMethod.lumpSum,
      hint: 'Use the rate on your FD receipt.',
    ),
    InvestmentKind(
      id: 'bank_rd',
      label: 'Bank RD',
      group: InvestmentGroup.deposit,
      method: ValueMethod.recurring,
      monthlyDeposit: true,
    ),
    InvestmentKind(
      id: 'corp_fd',
      label: 'Company / NBFC FD',
      group: InvestmentGroup.deposit,
      method: ValueMethod.lumpSum,
    ),
    InvestmentKind(
      id: 'epf',
      label: 'EPF / VPF',
      group: InvestmentGroup.deposit,
      method: ValueMethod.recurring,
      compoundsPerYear: 1,
      monthlyDeposit: true,
      hint:
          'Your monthly contribution is cut from salary, so leave the '
          'paying account empty to avoid counting it twice.',
    ),

    // Chit funds.
    InvestmentKind(
      id: 'chit',
      label: 'Chit fund (chitti)',
      group: InvestmentGroup.chit,
      method: ValueMethod.chit,
      monthlyDeposit: true,
    ),
  ];

  /// The kind with [id]; older records typed 'Stock' / 'Mutual Fund' /
  /// 'SIP' map to their new kinds, anything unknown to stocks.
  static InvestmentKind byId(String? id) {
    final legacy = switch (id) {
      'Stock' => 'stock',
      'Mutual Fund' => 'mf',
      'SIP' => 'sip',
      _ => id,
    };
    return all.firstWhere((k) => k.id == legacy, orElse: () => all.first);
  }
}
