import 'package:flutter/foundation.dart';

class ParsedSms {
  final double amount;
  final String accountLast4;
  final String payee;
  final String type; // 'debit' or 'credit'
  final String refId;
  final int confidenceScore;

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
      'isCardPayment': isCardPayment,
    };
  }
}

class SmsParser {
  static const _creditKeywords = ['CREDITED', 'RECEIVED', 'DEPOSITED'];
  static const _debitKeywords = [
    'DEBITED',
    'SPENT',
    'CHARGED',
    'PAID TO',
    'SENT',
    'WITHDRAWN',
  ];

  /// Index of the earliest of [keywords] in [text], or -1 if none appear.
  static int _firstIndexOf(String text, List<String> keywords) {
    var first = -1;
    for (final k in keywords) {
      final i = text.indexOf(k);
      if (i >= 0 && (first < 0 || i < first)) first = i;
    }
    return first;
  }

  // Regex pattern matcher for Indian Bank SMS notifications
  static ParsedSms? parse(String messageBody) {
    try {
      final text = messageBody.toUpperCase();
      double? amount;
      String accountLast4 = '0000';
      String payee = 'Unknown Merchant';
      String type = 'debit';
      String refId = '';
      int confidence = 0;

      // 1. Determine transaction type (debit / credit). Whichever keyword
      // comes first wins: "A/c XX123 debited for Rs 500; SWIGGY credited"
      // is a debit even though it also says "credited", and "Rs 500
      // credited to A/c XX123 by debit of ..." is a credit.
      final creditAt = _firstIndexOf(text, _creditKeywords);
      final debitAt = _firstIndexOf(text, _debitKeywords);
      if (creditAt >= 0 && (debitAt < 0 || creditAt < debitAt)) {
        type = 'credit';
      } else {
        type = 'debit';
      }

      // 2. Parse Amount: "Rs 1,850.00" / "INR 500" first, then amounts
      // written without a currency word ("debited by 500.0", SBI UPI style).
      final amountRegex = RegExp(
        r'(?:RS\.?|INR)\s*([\d,]+\.?\d*)',
        caseSensitive: false,
      );
      final bareAmountRegex = RegExp(
        r'(?:DEBITED|CREDITED)\s+(?:BY|FOR|WITH)\s+([\d,]+(?:\.\d+)?)',
        caseSensitive: false,
      );
      final amountMatch =
          amountRegex.firstMatch(text) ?? bareAmountRegex.firstMatch(text);
      if (amountMatch != null) {
        final rawAmount = amountMatch.group(1)?.replaceAll(',', '') ?? '0';
        amount = double.tryParse(rawAmount);
        confidence += 30;
      }

      // 3. Parse Account Last 4
      final accountRegex = RegExp(
        r'(?:A/C|CARD|ACC|ACCOUNT)\s*(?:XX|X)*(\d{4})',
        caseSensitive: false,
      );
      // "card ending 5631" (HDFC card alerts) has no A/C or XX before it.
      final endingRegex = RegExp(
        r'\bENDING\s+(?:IN\s+|WITH\s+)?[X*]*(\d{4})',
        caseSensitive: false,
      );
      final accountMatch =
          accountRegex.firstMatch(text) ?? endingRegex.firstMatch(text);
      if (accountMatch != null) {
        accountLast4 = accountMatch.group(1) ?? '0000';
        confidence += 25;
      }

      // 4. Parse Ref / UPI ID
      final refRegex = RegExp(
        r'(?:REF|REF\s*NO|UPI|TXN|TXN\s*ID)[:#\s]*([\w\d]{6,16})',
        caseSensitive: false,
      );
      final refMatch = refRegex.firstMatch(text);
      if (refMatch != null) {
        refId = refMatch.group(1) ?? '';
        confidence += 25;
      }

      // 5. Parse Payee / Merchant Name
      // ICICI card style first: "... on 22-Nov-26 on BHARAT FUEL CEN."
      final datedMerchantRegex = RegExp(
        r"\bON\s+\d{1,2}-[A-Z]{3}-\d{2,4}\s+(?:ON|AT)\s+"
        r"([A-Z0-9][A-Z0-9 &'\-]{2,30}?)\.",
        caseSensitive: false,
      );
      // Then "TO MERCHANT" / "AT MERCHANT" / "INFO/MERCHANT". The \b stops
      // "AT" matching inside words such as BHARAT.
      final merchantRegex = RegExp(
        r'\b(?:TO|AT|INFO|INFO\s*FOR|SHOP)\s+([A-Z0-9\s\-]{3,15})'
        r'(?:\.|\s+ON|\s+REF|\s+BAL)',
        caseSensitive: false,
      );
      final merchantMatch =
          datedMerchantRegex.firstMatch(text) ?? merchantRegex.firstMatch(text);

      // 6. Credit card bill payment, from either side:
      // - the card's SMS: a credit mentioning a card and a payment
      //   ("Payment of Rs X received on your Credit Card XX6006");
      // - the bank's SMS: a debit towards a credit card ("Rs X debited from
      //   A/c XX9999 towards HDFC Credit Card"), but not card spending.
      // Refunds, reversals and cashback are never card payments.
      final notRefund =
          !text.contains('REFUND') &&
          !text.contains('REVERSAL') &&
          !text.contains('CASHBACK');
      final cardSide =
          type == 'credit' && text.contains('CARD') && text.contains('PAYMENT');
      final bankSide =
          type == 'debit' &&
          (text.contains('CREDIT CARD') || text.contains('CC PAYMENT')) &&
          (text.contains('PAYMENT') || text.contains('TOWARDS')) &&
          !text.contains('SPENT') &&
          !text.contains('USING');
      final isCardPayment = notRefund && (cardSide || bankSide);
      if (isCardPayment) confidence += 20;

      if (merchantMatch != null) {
        payee = merchantMatch.group(1)?.trim() ?? 'Unknown Merchant';
        confidence += 20;
      } else if (isCardPayment) {
        payee = 'Card bill payment';
      } else {
        // Fallback: search for prominent Indian merchants
        final merchants = [
          'SWIGGY',
          'ZOMATO',
          'AMAZON',
          'FLIPKART',
          'PAYTM',
          'PHONEPE',
          'UBER',
          'OLA',
          'NETFLIX',
          'SPOTIFY',
          'KITE',
          'ZERODHA',
        ];
        for (var m in merchants) {
          if (text.contains(m)) {
            payee = m;
            confidence += 15;
            break;
          }
        }
      }

      if (amount != null) {
        return ParsedSms(
          amount: amount,
          accountLast4: accountLast4,
          payee: payee,
          type: type,
          refId: refId,
          confidenceScore: confidence,
          isCardPayment: isCardPayment,
        );
      }
    } catch (e) {
      debugPrint("SMS Parsing error: $e");
    }
    return null;
  }
}
