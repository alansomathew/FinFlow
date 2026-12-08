import 'dart:convert';

/// Bank SMS patterns: the rules that reject non-transaction texts (OTPs,
/// reminders, offers), and per-bank extras the generic parser in
/// `utils/sms_parser.dart` tries first. Shipped with the app
/// ([bundledSmsPatternsJson]) and replaceable from Firebase Remote Config
/// (step 7.2) without an app update: a new set is used only if it parses,
/// every regex compiles and its version is not older than the bundled one.
class BankPattern {
  const BankPattern({
    required this.id,
    required this.name,
    this.senders = const [],
    this.keywords = const [],
    this.ignore = const [],
    this.debit = const [],
    this.credit = const [],
    this.amount = const [],
    this.merchant = const [],
  });

  final String id;
  final String name;

  /// Parts of the SMS sender header, e.g. 'HDFCBK' in 'VM-HDFCBK'.
  final List<String> senders;

  /// Words in the text that name the bank, e.g. 'HDFC BANK'.
  final List<String> keywords;

  /// Extra texts to skip for this bank.
  final List<RegExp> ignore;

  /// Matched before the generic debit/credit words.
  final List<RegExp> debit;
  final List<RegExp> credit;

  /// Group 1 is the amount / the merchant.
  final List<RegExp> amount;
  final List<RegExp> merchant;

  static RegExp compile(String source) =>
      RegExp(source, caseSensitive: false, multiLine: true);

  static List<RegExp> _list(Object? raw) => [
    for (final s in (raw as List? ?? const [])) compile(s as String),
  ];

  static List<String> _strings(Object? raw) => [
    for (final s in (raw as List? ?? const [])) (s as String).toUpperCase(),
  ];

  factory BankPattern.fromJson(Map<String, dynamic> map) => BankPattern(
    id: map['id'] as String,
    name: map['name'] as String,
    senders: _strings(map['senders']),
    keywords: _strings(map['keywords']),
    ignore: _list(map['ignore']),
    debit: _list(map['debit']),
    credit: _list(map['credit']),
    amount: _list(map['amount']),
    merchant: _list(map['merchant']),
  );
}

class SmsPatternSet {
  const SmsPatternSet({
    required this.version,
    required this.ignore,
    required this.banks,
  });

  final int version;

  /// Texts that are never transactions, for every bank.
  final List<RegExp> ignore;
  final List<BankPattern> banks;

  /// The set in [json], or null if anything about it is wrong (bad JSON, a
  /// regex that doesn't compile, missing fields).
  static SmsPatternSet? tryParse(String? json) {
    if (json == null || json.trim().isEmpty) return null;
    try {
      final map = jsonDecode(json) as Map<String, dynamic>;
      return SmsPatternSet(
        version: (map['version'] as num).toInt(),
        ignore: BankPattern._list(map['ignore']),
        banks: [
          for (final b in map['banks'] as List)
            BankPattern.fromJson(b as Map<String, dynamic>),
        ],
      );
    } catch (_) {
      return null;
    }
  }

  static final SmsPatternSet bundled = tryParse(bundledSmsPatternsJson)!;

  /// [remote] when it is usable and not older than [bundled]; otherwise
  /// [bundled]. Clearing the Remote Config value rolls back to bundled.
  static SmsPatternSet choose(String? remote) {
    final set = tryParse(remote);
    if (set == null || set.version < bundled.version) return bundled;
    return set;
  }

  /// The bank that sent the SMS: by sender header first, then by name in
  /// the (upper-case) text.
  BankPattern? bankFor(String? sender, String upperText) {
    final from = sender?.toUpperCase();
    if (from != null && from.isNotEmpty) {
      for (final b in banks) {
        if (b.senders.any(from.contains)) return b;
      }
    }
    for (final b in banks) {
      if (b.keywords.any(upperText.contains)) return b;
    }
    return null;
  }
}

/// Version 1 of the patterns, shipped with the app. Keep in step with the
/// Remote Config parameter `sms_patterns` (see docs/sms_patterns.md).
const bundledSmsPatternsJson = r'''
{
  "version": 1,
  "ignore": [
    "\\bOTP\\s*(IS|FOR|:)",
    "\\b(USE|ENTER)\\s+OTP\\b",
    "\\d{4,8}\\s+IS\\s+(YOUR\\s+|THE\\s+)?OTP\\b",
    "ONE[- ]?TIME PASSWORD",
    "VERIFICATION CODE",
    "\\bWILL BE (DEBITED|CHARGED|DEDUCTED|AUTO[- ]?DEBITED)\\b",
    "\\bIS DUE\\b",
    "\\bDUE (ON|BY|DATE)\\b",
    "\\bMIN(IMUM)?\\.? (AMT|AMOUNT) DUE\\b",
    "\\bHAS REQUESTED\\b",
    "\\bCOLLECT REQUEST\\b",
    "\\bPAYMENT REQUEST\\b",
    "\\bMANDATE\\b",
    "\\bPRE-?APPROVED\\b",
    "\\bLOAN OF UP ?TO\\b",
    "\\bCASHBACK (OF )?UP ?TO\\b",
    "\\bOFFER\\b",
    "\\b(FAILED|DECLINED|UNSUCCESSFUL)\\b",
    "\\bREMINDER\\b"
  ],
  "banks": [
    {"id": "hdfc", "name": "HDFC Bank", "senders": ["HDFCBK", "HDFCBN"], "keywords": ["HDFC BANK", "HDFC"]},
    {"id": "icici", "name": "ICICI Bank", "senders": ["ICICIB", "ICICIT"], "keywords": ["ICICI"]},
    {"id": "sbi", "name": "State Bank of India", "senders": ["SBIINB", "SBIUPI", "SBMSMS", "CBSSBI", "ATMSBI"], "keywords": ["-SBI", " SBI ", "SBI UPI", "STATE BANK"]},
    {"id": "sbicard", "name": "SBI Card", "senders": ["SBICRD", "SBICARD"], "keywords": ["SBI CREDIT CARD", "SBICARD"]},
    {"id": "axis", "name": "Axis Bank", "senders": ["AXISBK", "AXISBN"], "keywords": ["AXIS BANK"]},
    {"id": "kotak", "name": "Kotak Mahindra Bank", "senders": ["KOTAKB", "KMBANK"], "keywords": ["KOTAK"]},
    {"id": "pnb", "name": "Punjab National Bank", "senders": ["PNBSMS", "PUNBNK"], "keywords": ["PNB"]},
    {"id": "bob", "name": "Bank of Baroda", "senders": ["BOBTXN", "BOBSMS", "BARODA"], "keywords": ["BANK OF BARODA", "BOB"]},
    {"id": "canara", "name": "Canara Bank", "senders": ["CANBNK", "CNRBNK"], "keywords": ["CANARA BANK"]},
    {"id": "union", "name": "Union Bank of India", "senders": ["UNIONB", "UBOI"], "keywords": ["UNION BANK"]},
    {"id": "boi", "name": "Bank of India", "senders": ["BOIIND", "BOISMS"], "keywords": ["BANK OF INDIA", "BOI"]},
    {"id": "indian", "name": "Indian Bank", "senders": ["INDBNK", "INDIAN"], "keywords": ["INDIAN BANK"]},
    {"id": "iob", "name": "Indian Overseas Bank", "senders": ["IOBCHN", "IOBBNK"], "keywords": ["IOB"]},
    {"id": "central", "name": "Central Bank of India", "senders": ["CBOIND", "CENTBK"], "keywords": ["CENTRAL BANK"]},
    {"id": "idfc", "name": "IDFC FIRST Bank", "senders": ["IDFCFB", "IDFCBK"], "keywords": ["IDFC FIRST"]},
    {"id": "indusind", "name": "IndusInd Bank", "senders": ["INDUSB", "INDUSL"], "keywords": ["INDUSIND"]},
    {"id": "yes", "name": "YES BANK", "senders": ["YESBNK", "YESBK"], "keywords": ["YES BANK"]},
    {"id": "federal", "name": "Federal Bank", "senders": ["FEDBNK", "FEDFIB"], "keywords": ["FEDERAL BANK"]},
    {"id": "au", "name": "AU Small Finance Bank", "senders": ["AUBANK", "AUSFBL"], "keywords": ["AU SMALL FINANCE", "AU BANK"]},
    {"id": "paytm", "name": "Paytm Payments Bank", "senders": ["PAYTMB", "PYTMBK"], "keywords": ["PAYTM PAYMENTS BANK"]},
    {"id": "airtel", "name": "Airtel Payments Bank", "senders": ["AIRBNK", "AIRTEL"], "keywords": ["AIRTEL PAYMENTS BANK"]},
    {"id": "onecard", "name": "OneCard", "senders": ["ONECRD", "OneCrd"], "keywords": ["ONECARD"]},
    {"id": "amex", "name": "American Express", "senders": ["AMEXIN"], "keywords": ["AMERICAN EXPRESS", "AMEX"]}
  ]
}
''';
