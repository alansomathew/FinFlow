---
title: Data Policy
permalink: /data/
---

# FinFlow Data Policy

Last updated: 7 December 2026

This page lists, data type by data type, what FinFlow keeps, where, who else processes it and for how long. It adds detail to the [Privacy Policy](../privacy/).

## Principles

- **Your data is yours.** It is used only to run FinFlow for you. No ads, no selling, no data brokers.
- **Only what is needed.** Each feature collects only what it needs.
- **On your phone first.** Everything works without an account. Signing in only adds a private backup.
- **Opt in for anything sensitive.** SMS reading and the AI coach stay off until you turn them on.
- **Easy to leave.** Export, clear or delete your data whenever you like.

## Data by type

### Sign-in (signed-in users only)

- What: email, Google display name and photo link, Firebase user ID.
- Where: Google Firebase Authentication.
- Shared with: Google (Firebase), as our processor.
- Kept: until you delete your account.

### Profile

- What: name, date of birth, occupation, marital status, children, parents depending on you, goal, city, risk comfort.
- Where: your phone; signed-in users also Cloud Firestore.
- Shared with: Google (Firebase). The AI coach (if on) receives only your age band, occupation, number of dependents, city, goal and risk comfort.
- Kept: until you change it, clear your data or delete your account.

### Accounts, transactions, income, budgets, categories, loans, investments, goals

- What: what you enter or approve, including merchant or payee names, notes and the last 4 digits of card or account numbers.
- Where: your phone; signed-in users also Cloud Firestore, readable only by you.
- Shared with: Google (Firebase) for storage and sync. The AI coach (if on) receives rounded totals, category and merchant names, loan, investment and goal details, never notes or account digits.
- Kept: until you delete them, clear your data or delete your account.

### SMS messages

- What: only messages that look like bank, card or UPI alerts. Others are ignored.
- Where: only on your phone. The text is never uploaded, synced or sent to the AI coach.
- Kept: the text is cleared 30 days after you add or skip the transaction. FinFlow keeps a small record that the message was handled, so it is not offered twice.
- Turn off: Android Settings → Apps → FinFlow → Permissions → SMS.

### AI money coach (only if turned on)

- What: the summary described in the Privacy Policy, section 4.
- Where: sent to Google Gemini through Firebase AI Logic (paid service, not used to train Google's models). The reply is stored on your phone.
- Kept by Google: for a limited time for abuse monitoring, under Google's terms.
- Turn off: Settings → AI tips.

### Crash and performance reports

- What: error details, device model, Android and app version, a random installation ID, app start and screen timings.
- Where: Google Firebase Crashlytics and Performance Monitoring.
- Kept: crash reports up to 90 days.

### Device integrity (App Check)

- What: a token from Google Play Integrity proving the request comes from the genuine app on a real device.
- Where: Google. Used only to block abuse.

### Mutual fund prices

- FinFlow downloads AMFI's public price list. Nothing about you is sent.

### Payments (if you buy FinFlow Pro)

- Handled entirely by Google Play. We receive only whether you have an active purchase, never your card or UPI details.

## Security

- Encrypted connections (HTTPS/TLS) for everything that leaves your phone.
- Per-user security rules in Cloud Firestore: no one else can read your records.
- Firebase App Check against fake clients.
- Optional app lock with fingerprint, face or device PIN.
- FinFlow's database is excluded from Android cloud backups.
- Breaches are reported to affected users and the Data Protection Board of India as the DPDP Rules require.

## Your controls in the app

- **See and correct**: every record and your profile are editable.
- **Export**: Settings → Export transactions (CSV).
- **Clear everything on this phone**: Settings → Clear All Data.
- **Delete your account and cloud data**: Settings → Delete account, or see [Delete your account](../delete-account/).
- **Withdraw consent**: switch off SMS access or the AI coach at any time.
- **Questions or complaints**: [CONTACT EMAIL] (reply within 90 days at most).
