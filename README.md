# FinFlow — Smart Personal Finance Manager

<div align="center">
  <img src="assets/logo/app_icon_512.png" width="128" height="128" alt="FinFlow Logo" />

  ### Offline-first personal finance for India: bank SMS tracking, payday budgets, loans, investments and an optional AI money coach.

  [![Flutter](https://img.shields.io/badge/Flutter-3.44.0-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
  [![Dart](https://img.shields.io/badge/Dart-3.12.0-0175C2?logo=dart&logoColor=white)](https://dart.dev/)
  [![Platform](https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white)](https://developer.android.com/)
  [![Database](https://img.shields.io/badge/Database-Drift%20%7C%20SQLite-4169E1?logo=sqlite&logoColor=white)](https://drift.simonbinder.eu/)
  [![Firebase](https://img.shields.io/badge/Backend-Firebase-FFCA28?logo=firebase&logoColor=black)](https://firebase.google.com/)
  [![CI](https://github.com/alansomathew/FinFlow/actions/workflows/ci.yaml/badge.svg)](https://github.com/alansomathew/FinFlow/actions)
  [![License](https://img.shields.io/badge/License-Proprietary-blue.svg)](#)
</div>

---

## 📌 Overview

**FinFlow** is a personal finance app for India, built with Flutter for Android. It reads bank, card and UPI alerts on the phone, turns the salary into a needs / wants / savings plan with a daily spending limit, and tracks loans, investments and goals in one place.

It is **offline-first**: Drift (SQLite) on the phone is the source of truth. **Guest mode** works with no account; signing in adds a private Cloud Firestore backup and sync across phones. Background work (EMIs, SIP instalments, recurring payments, reminders, month close) runs on the phone with WorkManager, with no server.

---

## ✨ Features

### 🏠 Home
* Money in hand (bank, cash, wallets; cards shown as dues), this month's income and spending, total wealth.
* Daily spending limit from the salary plan, financial health score, shortcuts to accounts, investments and goals. Every card opens its page.

### 📨 Automatic tracking from bank SMS
* Reads bank, card and UPI alerts **on the phone only**; the text never leaves it and is cleared 30 days after review.
* 23 banks, cards and payment banks recognised; OTPs, reminders, offers and failed payments skipped; balance-aware amounts; merchants from UPI paths, card alerts, salary credits and more.
* Duplicate detection (bank + UPI pairs, card bill payments as transfers) and a review sheet before anything is saved.
* Patterns can be updated from **Firebase Remote Config** without an app release ([docs/sms_patterns.md](docs/sms_patterns.md)).

### 📊 Budgets
* Salary planner: needs, wants and savings (50/30/20 or your own split); EMIs, SIPs and bills taken out first.
* **Budget month can start on payday** (e.g. 25th to 24th).
* Category budgets with unallocated money, "Move money", rollover, 80% / 100% alerts and an overspend alert that rebalances the daily limit.
* Built-in and your own categories, with rename and delete.

### 💳 Accounts and transactions
* Bank accounts, credit cards, wallets and cash with derived balances; expense, income and transfer (card bill payments) entries.
* Recurring payments you can see, change or stop; CSV and PDF export.

### 📉 Loans
* EMIs posted automatically, progress and outstanding principal, Snowball / Avalanche payoff planner, card EMIs.

### 📈 Investments (Pro)
* Stocks, mutual funds, SIPs (with yearly step-up), FDs, RDs, Post Office schemes, gold, SGBs and chit funds.
* Mutual fund prices (NAV) from AMFI every day; SIP instalments buy units at the latest NAV; XIRR per SIP.

### 🎯 Goals, insights and reports
* Savings goals with target dates; monthly plan and health score history; analytics with category breakdowns, 6-month trend and net worth (Pro).
* **AI money coach** (opt-in, adults only): Gemini through Firebase AI Logic analyses rounded totals, categories, merchants, loans, investments and goals and suggests how to cut spending, close loans and reach goals. FinFlow does the maths; the model never computes numbers.

### 🔔 Reminders
* Morning budget, 9 PM summary, bill / EMI / SIP reminders, quiet hours.

### 🔐 Privacy and security
* App lock (fingerprint, face or PIN) with screenshot blocking, App Check, Crashlytics, per-user Firestore rules.
* In-app Privacy Policy, Terms of Use, Data Policy and account deletion ([legal/](legal/), published on GitHub Pages).

### ⭐ FinFlow Pro
* Google Play subscription (₹149 a month / ₹999 a year): unlimited accounts, goals, loans, recurring payments and SMS reading, investments, Pro analytics and more AI coach refreshes.

### 🌐 Languages and themes
* English, Hindi, Tamil, Kannada, Malayalam and Marathi; light, dark and system themes.

---

## 🏗️ Architecture & Technology Stack

Feature-first structure; repositories read and write Drift and queue Firestore writes; Riverpod for state.

```text
lib/
├── main.dart                     # Firebase, App Check, Remote Config, background work
└── src/
    ├── app.dart                  # MaterialApp.router, theme & localization
    ├── background/               # WorkManager runner and tasks (posting, reminders, prices)
    ├── constants/                # Colours, sizes, theme
    ├── database/                 # Drift database, tables, migrations, clear-data
    ├── features/
    │   ├── accounts/  analytics/  auth/  budget/  dashboard/  debt/
    │   ├── goals/     insights/   investments/  legal/  onboarding/
    │   ├── pro/       profile/    settings/     sms/    transactions/
    ├── routing/                  # GoRouter
    ├── services/                 # Notifications, billing, Remote Config, Firebase services, budget month
    ├── sync/                     # Cloud writer and Firestore snapshot sync
    ├── utils/                    # SMS parser, month keys
    └── widgets/                  # Shared widgets (app lock gate...)
legal/                            # Privacy, Terms, Data Policy, account deletion (app + GitHub Pages)
docs/                             # Delivery plan, SMS patterns, release and Play Store guides
tool/rules_test/                  # Firestore security rules tests (emulator)
```

### Core Technologies

| Layer | Technology |
|---|---|
| Framework | Flutter 3.44, Dart 3.12, Android |
| State | Riverpod 2 |
| Local database | Drift (SQLite), money stored as integer paise |
| Backend | Firebase Auth, Cloud Firestore, App Check (Play Integrity), Crashlytics, Performance, Remote Config |
| AI | Firebase AI Logic (Gemini) |
| Background | WorkManager, flutter_local_notifications |
| Billing | in_app_purchase (Google Play subscriptions) |
| Charts, PDF | fl_chart, pdf, printing |
| SMS | another_telephony (on-device only) |

---

## 🚀 Getting Started

### Prerequisites
1. Flutter SDK 3.44 · 2. Android Studio with SDK and command-line tools · 3. JDK 17 · 4. Git

```bash
flutter doctor -v
```

### Setup

```bash
git clone https://github.com/alansomathew/FinFlow.git
cd FinFlow
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # Drift code
flutter gen-l10n
```

Firebase config (`android/app/google-services.json`, `lib/firebase_options.dart`) is in the repo; run `flutterfire configure` to use your own project. For App Check in debug builds, register the debug token printed on first run (Firebase console → App Check → Manage debug tokens).

### Run

```bash
flutter run                 # debug
flutter run --profile       # Crashlytics test crash in Settings
```

### Release build

```bash
flutter build appbundle --release
```

Signing uses `android/key.properties` (not committed) or CI secrets; see [docs/release.md](docs/release.md). Play Console answers (listing, Data safety, SMS declaration) are in [docs/play_store.md](docs/play_store.md).

---

## 🧪 Testing & Code Quality

Unit and widget tests cover the database and migrations, money paths, budgets and budget months, daily limit and alerts, monthly plan and health score, background posting, SIP tracker and XIRR, AMFI NAV parsing, the AI coach prompt, legal pages, billing, and the SMS corpus (`test/fixtures/sms_corpus.json`).

```bash
flutter test
dart format --output=none --set-exit-if-changed .
flutter analyze
npm ci --prefix tool/rules_test
npx firebase-tools emulators:exec --only firestore --project demo-finflow "npm --prefix tool/rules_test test"   # Firestore rules
```

---

## 🔄 CI/CD

* **CI** (`.github/workflows/ci.yaml`): format, analyze, tests, debug APK, Firestore rules tests on the emulator.
* **Legal pages** (`pages.yaml`): publishes `legal/` to GitHub Pages.
* **Release** (`release.yml`, see docs/release.md): on a `v*` tag, builds a signed app bundle with the version from the tag.

---

## 🗺️ Delivery Plan

Detailed steps, decisions and notes: [docs/FinFlow_Phased_Delivery_Plan.md](docs/FinFlow_Phased_Delivery_Plan.md).

| Phase | Scope | Status |
|:---:|---|:---:|
| P0 | Safety net and visible-bug fixes | ✅ |
| P1 | Local-first data layer and sync | ✅ |
| P2 | Notifications and the daily budget | ✅ |
| P3 | Monthly plan and health score | ✅ |
| P4 | On-device background engine | ✅ |
| P5 | Security, settings, onboarding | ✅ except database encryption (5.3) |
| P6 | Investments live data and AI coach | ✅ |
| P7 | SMS coverage and Remote Config | ✅ (real SMS samples being collected) |
| P8 | Play Billing, release signing, store readiness | ✅ code · Play Console set-up pending |
| P9 | Pro extras (multi-currency, joint wallet, receipt OCR) | ⏳ after launch |
| P10 | Cloud Functions: server purchase checks, cross-device alerts | ⏳ after launch |

---

## 🤝 Collaboration Manual

We welcome contributions and collaborative development on FinFlow! To maintain code quality, architecture consistency, and smooth code reviews, please follow this collaboration manual.

### 1. Branching Strategy & Workflow

1. **Branching Model**:
   * All active development branches diverge from and merge back into `master`.
   * Keep your local `master` branch up to date:
     ```bash
     git checkout master
     git pull origin master
     ```
   * Create a descriptive topic branch:
     ```bash
     git checkout -b <type>/<short-description>
     ```
   * **Branch Naming Conventions**:
     * `feat/<feature-name>`: Net-new capabilities or enhancements (e.g. `feat/sms-upi-filters`)
     * `fix/<bug-description>`: Bug fixes (e.g. `fix/balance-negative-overflow`)
     * `refactor/<scope>`: Code refactoring without behavioral changes (e.g. `refactor/drift-daos`)
     * `docs/<topic>`: Documentation and manuals (e.g. `docs/collaboration-guide`)
     * `test/<scope>`: Adding or fixing test suites (e.g. `test/duplicate-detector`)

2. **Code Generation & Drift DB Changes**:
   * If you introduce or modify Drift tables (`lib/src/database/tables/`) or add code-generated dependencies:
     ```bash
     flutter pub get
     dart run build_runner build --delete-conflicting-outputs
     ```
   * Commit both the table definitions and the generated files (`.g.dart`) together.
   * Add database migration logic to `lib/src/database/app_database.dart` whenever schema version increments.

### 2. Coding & Architectural Standards

* **Feature-First Organization**: Group all code by feature under `lib/src/features/<feature>/` split across:
  * `data/`: Repositories, local database DAOs, remote API/Firestore services.
  * `domain/`: Pure Dart business models, validation entities, value objects.
  * `presentation/`: Riverpod providers, UI screens, widgets, and dialog sheets.
* **State Management**:
  * Use **Flutter Riverpod** (`StateNotifierProvider` / `NotifierProvider` / `FutureProvider`).
  * Avoid storing business logic inside StatefulWidget state.
* **Localization & Strings**:
  * Never hardcode user-facing strings in UI widgets.
  * Add all new text strings to `lib/l10n/app_en.arb` and generate classes via `flutter gen-l10n`.
* **Theme Compliance**:
  * Use `Theme.of(context)` and semantic colors (`colors.surface`, `colors.textPrimary`, `colors.primary`) to ensure dark/light mode compatibility.

### 3. Commit Message Guidelines

We enforce the **Conventional Commits** specification:

```text
<type>(<scope>): <concise description in imperative mood>

[optional body explaining context and rationale]

[optional footer(s), e.g., Closes #24]
```

#### Commit Types:
* `feat`: A new user-facing feature.
* `fix`: A bug fix.
* `docs`: Documentation updates.
* `style`: Code formatting, semicolons, whitespace (no functional changes).
* `refactor`: Restructuring code without changing behavior or fixing bugs.
* `perf`: Performance optimizations.
* `test`: Adding or updating test cases.
* `chore`: Dependency updates, tooling, CI workflows, gradle adjustments.

#### Examples:
```bash
git commit -m "feat(budget): add rollover surplus toggle for category limits"
git commit -m "fix(sms): resolve race condition in insertOrIgnore row ID check"
git commit -m "docs: add collaboration manual to README"
```

### 4. Local Quality Assurance (Pre-PR Checklist)

Every pull request must pass the automated CI suite. Before pushing your branch, run the local verification pipeline:

```bash
# 1. Check code formatting (fails if any file needs reformatting)
dart format --output=none --set-exit-if-changed .

# 2. Run static analyzer (must report zero errors and zero warnings)
flutter analyze

# 3. Run all unit and widget tests
flutter test
```

### 5. Pull Request (PR) & Code Review Process

1. **Create Focused PRs**: Keep PRs focused on a single responsibility to enable swift reviews.
2. **PR Description**:
   * **Context**: Explain the problem or feature objective.
   * **Implementation**: Summarize the changes made.
   * **Testing**: Detail steps taken to verify correctness (include test results).
   * **Screenshots / Recordings**: Required for any UI modifications (both Dark & Light modes).
3. **CI Validation**: Ensure all GitHub Actions checks (`analyze-and-test`, `build-debug-apk`) are green.
4. **Peer Review**: At least one maintainer approval is required before merging into `master`.

---

## 📄 License & Author

* **Author**: Alanso Mathew ([@alansomathew](https://github.com/alansomathew))
* **Project**: FinFlow — Smart Personal Finance Manager
* **License**: Private / Proprietary (All rights reserved).

