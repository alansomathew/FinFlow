# SMS patterns and Remote Config (steps 7.1–7.2)

FinFlow reads bank, card and UPI alerts with a generic parser (`lib/src/utils/sms_parser.dart`) plus a **pattern set**: the texts that are never transactions (OTPs, reminders, offers, failed payments) and per-bank extras. The set ships inside the app and can be replaced from **Firebase Remote Config** without an app update.

## Remote Config parameters

| Key | Value | Used for |
|---|---|---|
| `sms_patterns` | JSON (format below) | SMS pattern set. Empty = the bundled set. |
| `ai_models` | `gemini-4-hydrogen, gemini-3.8-flash` | Money coach models, newest first. Empty = the app's own list. |

The app fetches at most every 12 hours and keeps the last values for offline use.

## Rules the app applies

- A remote pattern set is used only if the JSON parses, **every regex compiles**, and its `version` is **not lower** than the bundled one (now 1).
- Anything wrong → the bundled set is used. To **roll back**, clear the `sms_patterns` value (or publish an older version) and publish.
- Regexes are case-insensitive and run on the SMS in upper case with spaces collapsed.

## Pattern format

```json
{
  "version": 2,
  "ignore": ["regex", "..."],
  "banks": [
    {
      "id": "hdfc", "name": "HDFC Bank",
      "senders": ["HDFCBK"], "keywords": ["HDFC BANK"],
      "ignore": [], "debit": [], "credit": [],
      "amount": ["group 1 is the amount"],
      "merchant": ["group 1 is the merchant"]
    }
  ]
}
```

Bank `debit`/`credit` regexes decide the type before the generic words; `amount` and `merchant` are tried before the generic rules.

## Publishing a fix

1. Add the failing SMS (anonymised) to `test/fixtures/sms_corpus.json` and run `flutter test test/sms_corpus_test.dart`.
2. Fix it in the pattern JSON, raise `version`, keep the test green.
3. Firebase console → Remote Config → `sms_patterns` → paste the JSON → Publish.
4. Copy the same JSON into `bundledSmsPatternsJson` in `lib/src/features/sms/domain/sms_patterns.dart` for the next release.

## Collecting real samples

In the app: SMS simulator → **Share samples**. It writes the bank SMS on the phone to a JSON file with reference numbers, phone numbers, people's UPI IDs and names masked, and what the parser currently reads as `expect` (`"verified": false`). Check each entry, correct `expect`, set `verified` to true, and add it to the corpus.

## Current bundled set (version 1)

```json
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
```
