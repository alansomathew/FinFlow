import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../features/sms/domain/sms_patterns.dart';

class ParsedSms {
  final double amount;
  final String accountLast4;
  final String payee;
  final String type; // 'debit' or 'credit'
  final String refId;
  final int confidenceScore;

  /// The bank that sent it, when known ('HDFC Bank').
  final String? bank;

  /// A credit card bill payment, seen from the card ("Payment of Rs X
  /// received on your Credit Card", [type] 'credit') or from the paying
  /// bank ("debited towards Credit Card", [type] 'debit'). Either way it is
  /// a transfer between the user's own accounts, not income or spending.
  final bool isCardPayment;

  ParsedSms({
    required this.amount,
    required this.accountLast4,
    required this.payee,
    required this.type,
    required this.refId,
    required this.confidenceScore,
    this.bank,
    this.isCardPayment = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'amount': amount,
      'accountLast4': accountLast4,
      'payee': payee,
      'type': type,
      'refId': refId,
      'confidenceScore': confidenceScore,
      'bank': bank,
      'isCardPayment': isCardPayment,
    };
  }
}

/// Reads Indian bank, card and UPI transaction alerts. Generic rules cover
/// most banks; [patterns] adds per-bank rules and the list of texts that
/// are never transactions (OTPs, reminders, offers, failed payments). The
/// patterns can be updated from Remote Config (step 7.2).
class SmsParser {
  static SmsPatternSet patterns = SmsPatternSet.bundled;

  static RegExp _re(String s) => RegExp(s, caseSensitive: false);

  // Debit and credit words. Whichever appears first wins: "A/c XX123
  // debited for Rs 500; SWIGGY credited" is a debit, "Rs 500 credited to
  // A/c XX123 by debit of ..." a credit. "Debit card" / "credit card" are
  // not type words.
  static final _debitWords = [
    _re(r'\bDEBITED\b'),
    _re(r'\bDEBIT\b(?!\s*CARD)'),
    _re(r'\bSPENT\b'),
    _re(r'\bCHARGED\b'),
    _re(r'\bPAID\b'),
    _re(r'\bSENT\b'),
    _re(r'\bWITHDRAWN\b'),
    _re(r'\bWITHDRAWAL\b'),
    _re(r'\bDR\b\.?'),
    _re(r'\bTRANSFERRED\b'),
    _re(r'\bTRF\b'),
    _re(r'\bPURCHASE\b'),
    _re(r'\bUSED\s+(?:FOR|AT)\b'),
    _re(r'\bDEDUCTED\b'),
    _re(r'\b(?:TXN|TRANSACTION)\s+OF\b'),
    _re(r'\bFOR\s+USING\b'),
    _re(r'\bDONE\s+(?:USING|ON|AT)\b'),
  ];
  static final _creditWords = [
    _re(r'\bCREDITED\b'),
    _re(r'\bCREDIT\b(?!\s*CARD)'),
    _re(r'\bRECEIVED\b'),
    _re(r'\bDEPOSITED\b'),
    _re(r'\bCR\b\.?'),
    _re(r'\bREFUND(?:ED)?\b'),
    _re(r'\bREVERSED\b'),
    _re(r'\bDEPOSIT\b'),
    _re(r'\bADDED\s+TO\b'),
  ];

  static int _first(String text, List<RegExp> words) {
    var first = -1;
    for (final w in words) {
      final m = w.firstMatch(text);
      if (m != null && (first < 0 || m.start < first)) first = m.start;
    }
    return first;
  }

  static final _amount = _re(
    r'(?:\b(?:RS|INR)\.?|₹)\s*:?\s*([\d,]*\d(?:\.\d+)?)',
  );
  static final _bareAmount = _re(
    r'(?:DEBITED|CREDITED)\s+(?:BY|FOR|WITH)\s+([\d,]*\d(?:\.\d+)?)',
  );
  static final _balanceBefore = _re(r'(?:BAL|LIMIT|LMT|AVAILABLE|AVL)\W*$');

  /// The transaction amount: the first rupee amount that isn't a balance
  /// or available limit.
  static double? _amountIn(String flat) {
    for (final m in _amount.allMatches(flat)) {
      final before = flat.substring(math.max(0, m.start - 24), m.start);
      if (_balanceBefore.hasMatch(before)) continue;
      final value = double.tryParse(m.group(1)!.replaceAll(',', ''));
      if (value != null && value > 0) return value;
    }
    final bare = _bareAmount.firstMatch(flat);
    return bare == null
        ? null
        : double.tryParse(bare.group(1)!.replaceAll(',', ''));
  }

  static final _account = _re(
    r'(?:A/C|\bAC\b|\bACCT\b|\bACCOUNT\b|CARD\b)'
    r'(?:\s*(?:NO\.?|NUMBER|ENDING(?:\s+(?:IN|WITH))?))?'
    r'[\s:.#]*((?:[X*]+\s?)?[X*\d][X*\d\-]{1,})',
  );
  static final _ending = _re(r'\bENDING\s+(?:IN\s+|WITH\s+)?[X*]*(\d{4})');

  /// Last 4 digits of the account or card ('0000' when not found).
  static String? _accountIn(String flat) {
    for (final m in _account.allMatches(flat)) {
      final digits = m.group(1)!.replaceAll(RegExp(r'\D'), '');
      if (digits.length >= 3) {
        return digits.substring(math.max(0, digits.length - 4));
      }
    }
    return _ending.firstMatch(flat)?.group(1);
  }

  static final _ref = [
    _re(r'UPI/(?:P2[AM]/)?(\d{9,14})'),
    _re(
      r'\b(?:UPI\s*REF(?:\s*NO)?|REF\s*NO|REFNO|RRN|REF|UPI|TXN\s*ID|TXN)[:#.\s]*([A-Z0-9]{6,16})\b',
    ),
  ];

  /// Merchant or payee, most specific formats first. Group 1 is the name.
  static final _merchant = [
    // ICICI card: "... on 22-Nov-26 on BHARAT FUEL CEN."
    _re(
      r"\bON\s+\d{1,2}-[A-Z]{3}-\d{2,4}\s+(?:ON|AT)\s+([A-Z0-9][A-Z0-9 &'\-]{2,30}?)\.",
    ),
    // "UPI/P2M/433912345685/ZOMATO", "towards UPI/433.../SWIGGY."
    _re(
      r"UPI/(?:P2[AM]/)?\d{6,}/([A-Z0-9][A-Z0-9 &.'\-]{1,30}?)(?=/|\n|\.\s|\.$|\s+(?:AVL|NOT|ON|REF|BAL|TOTAL)\b|\s+\d|$)",
    ),
    // ICICI: "debited for Rs 500 on 01-Dec-26; SWIGGY credited."
    _re(r"[;,]\s*([A-Z][A-Z0-9 &.'\-]{1,30}?)\s+CREDITED"),
    // "to VPA swiggy@icici", "from ramesh@okaxis"
    _re(r"\b(?:TO|FROM|BY)\s+(?:VPA\s+)?([A-Z][A-Z0-9._\-]{1,40})@[A-Z0-9.]+"),
    // SBI: "trf to SWIGGY Refno", "Transferred to Mr. RAMESH KUMAR."
    _re(
      r"\b(?:TRF|TRANSFERRED)\s+TO\s+(?:(?:MR|MRS|MS)\.?\s+)?([A-Z][A-Z0-9 &.'\-]{1,30}?)(?=\s+REF|\.\s|\.$|\s+ON\b|\s+AVL|\s*\(|$)",
    ),
    // "NEFT Cr-ACME CORP-SALARY", "NEFT/ACME CORP/SALARY"
    _re(
      r"\b(?:NEFT|IMPS|RTGS)\s*(?:CR)?\s*[-/]\s*([A-Z][A-Z0-9 &.]{2,30}?)\s*[-/]",
    ),
    // Axis card: the line after the date and time.
    _re(
      r"\d{2}-\d{2}-\d{2,4},?\s+\d{2}:\d{2}(?::\d{2})?(?:\s*IST)?\s*\n([^\n]{3,40})\n",
    ),
    // "to SWIGGY.", "at AMAZON INDIA on", "Info: ZOMATO", "towards NETFLIX"
    _re(
      r"\b(?:TO|AT|INFO:?|TOWARDS|FROM|BY|FOR)\s+([A-Z][A-Z0-9 &.'\-]{1,40}?)(?=\s+ON\b|\s+REF|\s+AVL|\s+BAL|\.\s|\.$|\s*\(|\s+UPI|\s+VIA|\s+USING|\s+FOR\b|\s+(?:FROM|IN)\b|\s+DATED|\s*$|\n)",
    ),
  ];

  static final _badPayee = _re(
    r'^(?:YOUR\b|A/C|AC\b|ACCT|ACCOUNT|CARD\b|THE\b|MOBILE|NUMBER|BLOCK|CALL|'
    r'DISPUTE|REPORT|CUSTOMER|DEAR|BENEFICIARY|NET ?BANKING|ATM\b|DATE\b|'
    r'RS\b|INR\b|UPI\b|VPA\b|NEFT\b|IMPS\b|RTGS\b|BANK\b|LINKED|MR\b|MS\b|MRS\b)'
    r'|A/C|\bACCOUNT\b|\bXX\d|^(?:RS|INR)\W*\d|\d{5,}',
  );

  static String? _clean(String? raw) {
    if (raw == null) return null;
    var s = raw
        .replaceAll(RegExp(r'[._]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r"[\s\-&'.]+$"), '');
    if (s.length < 2 || !RegExp('[A-Z]').hasMatch(s)) return null;
    if (_badPayee.hasMatch(s)) return null;
    return s;
  }

  static const _knownMerchants = [
    'SWIGGY',
    'ZOMATO',
    'AMAZON',
    'FLIPKART',
    'MYNTRA',
    'BLINKIT',
    'ZEPTO',
    'BIGBASKET',
    'PAYTM',
    'PHONEPE',
    'UBER',
    'OLA',
    'RAPIDO',
    'IRCTC',
    'NETFLIX',
    'SPOTIFY',
    'HOTSTAR',
    'JIO',
    'AIRTEL',
    'ZERODHA',
    'GROWW',
    'KITE',
  ];

  static String? _merchantIn(String text, String flat, BankPattern? bank) {
    for (final r in [...?bank?.merchant, ..._merchant]) {
      final target = r.pattern.contains(r'\n') ? text : flat;
      // A rejected candidate ("to your A/c") can hide a good one inside
      // it, so the next search starts one character later, not after it.
      var start = 0;
      while (start < target.length) {
        final m = r.allMatches(target, start).firstOrNull;
        if (m == null) break;
        final name = _clean(m.group(1));
        if (name != null) return name;
        start = m.start + 1;
      }
    }
    for (final m in _knownMerchants) {
      if (RegExp('\\b$m').hasMatch(flat)) return m;
    }
    return null;
  }

  static ParsedSms? parse(String messageBody, {String? sender}) {
    try {
      final text = messageBody.toUpperCase().replaceAll('\r', '');
      final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
      final set = patterns;
      final bank = set.bankFor(sender, flat);

      // Not a transaction: OTPs, reminders, offers, failed payments...
      for (final r in [...set.ignore, ...?bank?.ignore]) {
        if (r.hasMatch(flat)) return null;
      }

      // 1. Debit or credit. No such word: a balance or other notice.
      final String type;
      if (bank != null && bank.debit.any((r) => r.hasMatch(flat))) {
        type = 'debit';
      } else if (bank != null && bank.credit.any((r) => r.hasMatch(flat))) {
        type = 'credit';
      } else {
        final debitAt = _first(flat, _debitWords);
        final creditAt = _first(flat, _creditWords);
        if (debitAt < 0 && creditAt < 0) return null;
        type = creditAt >= 0 && (debitAt < 0 || creditAt < debitAt)
            ? 'credit'
            : 'debit';
      }

      // 2. Amount.
      double? amount;
      for (final r in bank?.amount ?? const <RegExp>[]) {
        final m = r.firstMatch(flat);
        if (m != null) {
          amount = double.tryParse(m.group(1)!.replaceAll(',', ''));
          if (amount != null) break;
        }
      }
      amount ??= _amountIn(flat);
      if (amount == null || amount <= 0) return null;
      var confidence = 30;

      // 3. Account or card.
      final account = _accountIn(flat);
      if (account != null) confidence += 25;

      // 4. Reference.
      var refId = '';
      for (final r in _ref) {
        final m = r.firstMatch(flat);
        if (m != null) {
          refId = m.group(1)!;
          break;
        }
      }
      if (refId.isNotEmpty) confidence += 25;

      // 5. Credit card bill payment, from either side. Refunds,
      // reversals and cashback are never card payments.
      final notRefund =
          !flat.contains('REFUND') &&
          !flat.contains('REVERSAL') &&
          !flat.contains('CASHBACK');
      final cardSide =
          type == 'credit' && flat.contains('CARD') && flat.contains('PAYMENT');
      final bankSide =
          type == 'debit' &&
          (flat.contains('CREDIT CARD') || flat.contains('CC PAYMENT')) &&
          (flat.contains('PAYMENT') || flat.contains('TOWARDS')) &&
          !flat.contains('SPENT') &&
          !flat.contains('USING');
      final isCardPayment = notRefund && (cardSide || bankSide);
      if (isCardPayment) confidence += 20;

      // 6. Merchant or payee.
      String payee;
      if (isCardPayment) {
        payee = 'Card bill payment';
      } else if (RegExp(r'\bATM\b').hasMatch(flat) &&
          (flat.contains('WITHDRAW') || flat.contains('CASH'))) {
        payee = 'ATM withdrawal';
        confidence += 20;
      } else {
        final name = _merchantIn(text, flat, bank);
        if (name != null) confidence += 20;
        payee = name ?? 'Unknown Merchant';
      }

      return ParsedSms(
        amount: amount,
        accountLast4: account ?? '0000',
        payee: payee,
        type: type,
        refId: refId,
        confidenceScore: confidence,
        bank: bank?.name,
        isCardPayment: isCardPayment,
      );
    } catch (e) {
      debugPrint('SMS parsing error: $e');
      return null;
    }
  }
}
