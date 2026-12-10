# FinFlow — Phased Delivery Plan (whole application)

Status: **APPROVED 2026-12-01** (user: "start with coding") — executing P0
Date: 2026-12-01
Inputs: `docs/FinFlow_Requirements_SRS.txt`, `docs/FinFlow_Project_Plan.txt`, `docs/DEVELOPMENT_ROADMAP.md`,
FinFlow System Architecture doc (ADR-001…005 + System Design tab), FinFlow Code vs Plan Gap Report (2026-12-01).
Ticket: none yet — see "Tickets" below (to be created before any step is worked).

Goal: take FinFlow from "screens work for a guest on one phone" to a correct, offline-first app that
plans each user's month, enforces a daily budget with rebalance alerts, scores financial stability, and
ships to the Play Store in Q2 2027 (target late April / May).

Naming: program phases are **P0–P9** so they don't collide with the roadmap's Phases 1–12.
Mapping to the roadmap is given per phase.

Sizes: XS ≤1 file · S 2–3 files · M 4–7 files · L/XL must be split (none remain below).

---

## Phases

### P0 — Safety net and visible-bug fixes
Roadmap: cross-cutting fixes. Why first: users see wrong numbers today; tests make P1 safe.
Verified when: `flutter analyze` clean, `flutter test` green with the new tests, and a manual
check on a device on the 31st-day case (fake clock in test) shows a finite daily limit.
Files to touch: `lib/src/database/app_database.dart`, all `*_repository.dart`, `dashboard_tab.dart`,
`sms_parser.dart`, `sms_duplicate_detector.dart`, `home_screen.dart`, `test/*`.

#### Step 0.1: Inject AppDatabase through a Riverpod provider (Size: M)
- Acceptance: no repository references `AppDatabase.instance`; tests can override the DB with `AppDatabase.forTesting(NativeDatabase.memory())`.
- Verification command: `flutter analyze && flutter test`
- Files likely touched: `app_database.dart` (add `appDatabaseProvider`), 9 repositories, `pro_tier_service.dart`, `app_settings_service.dart`
- Test seams: repository constructors via `ProviderContainer(overrides: …)`
- Blocked by: none

#### Step 0.2: Characterisation tests for money paths (Size: M)
- Acceptance: tests for add/edit/delete keeping account balance right (guest path); budget spend for a month excludes income and other months; dedupe cases (bank+UPI pair, two ₹20 same day, refund vs spend).
- Verification command: `flutter test test/transaction_repository_test.dart test/budget_repository_test.dart test/sms_duplicate_detector_test.dart`
- Files likely touched: 3 new test files
- Test seams: `TransactionRepository`, `BudgetRepository.getBudgets`, `SmsDuplicateDetector.isDuplicate`
- Blocked by: 0.1

#### Step 0.3: Fix daily chip month length (Size: XS)
- Acceptance: days left = real days in month − today + 1; never divides by zero; Feb/30/31 covered by a test.
- Verification command: `flutter test test/daily_limit_test.dart`
- Files likely touched: `dashboard_tab.dart` (extract `daysLeftInMonth()` to `utils/month_key.dart`)
- Test seams: pure function
- Blocked by: none

#### Step 0.4: Fix SMS debit/credit detection order (Size: S)
- Acceptance: "debited … credited to X" parses as debit; "credited … by debit of" parses as credit (earliest keyword wins); amounts without "Rs" (SBI "debited by 500.0") parse.
- Verification command: `flutter test test/sms_parser_test.dart`
- Files likely touched: `sms_parser.dart`, `sms_parser_test.dart`
- Test seams: `SmsParser.parse`
- Blocked by: none

#### Step 0.5: Dedupe tightening (Size: S)
- Acceptance: exact ref-id match = duplicate; amount+account+type within ±5 min = duplicate; same-day-only match = "possible duplicate" shown in review sheet, user decides.
- Verification command: `flutter test test/sms_duplicate_detector_test.dart`
- Files likely touched: `sms_duplicate_detector.dart`, `sms_review_sheet.dart`
- Test seams: `SmsDuplicateDetector` (returns enum `duplicate | possible | unique`)
- Blocked by: 0.2

#### Step 0.6: Hide Pro toggle in release; honest dashboard tips (Size: S)
- Acceptance: Pro switch only renders under `kDebugMode`; `_generateAiTip` states only computed facts (no fixed merchant names, no fixed "1.5 months", no "₹1.2L").
- Verification command: `flutter analyze && flutter build apk --release` then manual check of profile menu
- Files likely touched: `home_screen.dart`, `dashboard_tab.dart`
- Test seams: widget test on the tip function extracted to `insights/domain/simple_tips.dart`
- Blocked by: none

**Checkpoint A** after P0.

---

### P1 — Correct, local-first data layer (ADR-001, ADR-005)
Roadmap: re-opens Phase 1 data decisions. Highest-risk phase → done early.
Verified when: on a signed-in test account, airplane-mode add/edit/delete completes instantly, survives app
kill, and appears in Firestore within 30 s of reconnect; balances match on two devices.
Files to touch: `lib/src/database/**`, all repositories, new `lib/src/sync/**`, `migration_service.dart`, `clear_data_service.dart`.

#### Step 1.1: Derived account balances (Size: M)
- Acceptance: `accounts.opening_balance` added (schema v14, backfilled from current balance minus net transactions); displayed balance = opening + Σ transactions; `_adjustBalance` deleted.
- Verification command: `flutter test test/transaction_repository_test.dart test/migration_v14_test.dart`
- Files likely touched: `accounts_table.dart`, `app_database.dart`, `accounts_repository.dart`, `transaction_repository.dart`, `net_worth_calculator.dart`
- Test seams: `AccountsRepository.watchAccounts()`; Drift schema migration test
- Blocked by: 0.2

#### Step 1.2: Money to integer paise (Size: M)
- Acceptance: every money column is `IntColumn …Paise` (schema v15, multiply-and-round backfill); domain models carry `int`; display formats from paise.
- Verification command: `dart run build_runner build && flutter test`
- Files likely touched: 9 table files, `app_database.dart`, domain models, `utils/money.dart` (new)
- Test seams: migration test v14→v15 with fractional amounts; formatter unit test
- Blocked by: 1.1
- Note: in-place migration confirmed (only test devices have data).

#### Step 1.3: Soft deletes everywhere (Size: S)
- Acceptance: deletes set `deletedAt` + `updatedAt`; all queries filter `deletedAt IS NULL`; Firestore receives `deleted: true` instead of a delete.
- Verification command: `flutter test test/transaction_repository_test.dart`
- Files likely touched: repositories with delete methods, `transactions_table.dart`
- Test seams: repository delete → watch stream excludes row
- Blocked by: 1.1

#### Step 1.3b: Transfers between own accounts, starting with card bill payments (Size: M)
- Acceptance: a card bill payment is recorded as one transfer that lowers the paying bank account and reduces the card's outstanding, and is excluded from income, spending, budgets, savings rate and the Health Score; the bank "debited towards card" SMS and the card "payment received" SMS for the same payment become one transfer, not a spend plus an income; the SMS review offers "Record as card payment" with a paying-account picker.
- Verification command: `flutter test test/transfer_test.dart test/sms_parser_test.dart`
- Files likely touched: `transaction.dart` (transfer buckets), `account_balance.dart`, `budget_repository.dart`, `analytics_tab.dart`, `dashboard_tab.dart`, `simple_tips.dart`, `export_service.dart`, `sms_review_sheet.dart`, `sms_sandbox_sheet.dart`, `sms_duplicate_detector.dart`, `transactions_tab.dart`, `account_detail_screen.dart`
- Test seams: `netChangeByAccount`, `BudgetRepository.getBudgets`, `buildSimpleTip`, `SmsDuplicateDetector.check`
- Blocked by: 1.3
- Decisions (gate 2026-12-01): ask for the paying account each time (picker defaults to the account last used for that card); a bank "debited towards card" SMS matching a recorded card payment (same amount within 2 days) is labelled "already recorded as card payment"; card payments already saved as Income are left as they are; transfers work between any two accounts (bank, card, wallet, cash), with a Transfer option in the add-transaction form.
- Prerequisite done 2026-12-01: parser flags card bill payments (`ParsedSms.isCardPayment`), reads "card ending NNNN" and "Ref#", and no longer matches "AT" inside merchant names; the review sheet warns that card payments are not income.


#### Step 1.4: Local-first sync on Firestore's own write queue — all repositories (Size: L, merges old 1.4–1.6)
- Decision (gate 2026-12-01): use Firestore's built-in offline write queue instead of a custom outbox table. ADR-001 amended below.
- Acceptance: every repository reads only from Drift; every write goes to Drift first, then a fire-and-forget Firestore write (`CloudWriter`, null for guests); `CloudSync` listens to all eight per-user collections (accounts first), skips this phone's own pending writes, upserts or soft-deletes Drift rows, then reloads the affected list providers; no `cloud_firestore` import left in `lib/src/features`. Guest upload also fixed: budget doc id `<category>_<YYYY-MM>`, goals / custom categories / monthly income included, closed accounts uploaded as closed, raw SMS no longer uploaded, batches of ≤450 writes.
- Verification command: `flutter test test/cloud_sync_test.dart`; `grep -r "cloud_firestore" lib/src/features` returns nothing; manual two-device check (add on phone A, appears on phone B; delete on B, disappears on A; airplane-mode add syncs after reconnect).
- Files touched: `lib/src/sync/cloud_writer.dart`, `lib/src/sync/cloud_sync.dart`, 7 repositories, `migration_service.dart`, `app.dart`, `test/cloud_sync_test.dart`
- Test seams: `applyCloudDocuments(db, collection, docs)`
- Blocked by: 1.3
- Known limits: last write wins per document (no field-level merge); a transaction whose account never arrives is skipped and logged; list providers stay `StateNotifier`s refreshed by CloudSync (moving to Drift streams is optional later work).

#### Step 1.7: Guest migration, sign-out and Clear All Data on the sync layer (Size: S)
- Acceptance: guest upload already fixed in 1.4; sign-out stops CloudSync and wipes Drift; Clear All Data deletes cloud then local (keeps current fail-loud behaviour); regression test for the Phase-1 data-loss bug.
- Verification command: `flutter test test/migration_service_test.dart`
- Files likely touched: `migration_service.dart`, `clear_data_service.dart`, `auth_repository.dart`
- Test seams: `MigrationService.migrate()` with failing fake Firestore
- Blocked by: 1.4

#### Step 1.8: Monthly totals table for budgets/dashboard (Size: S)
- Acceptance: `category_month_totals` updated in the same transaction as each write; budget screen no longer loads all transactions; nightly self-check rebuild.
- Verification command: `flutter test test/budget_repository_test.dart`
- Files likely touched: new table, `transaction_repository.dart`, `budget_repository.dart`
- Test seams: `BudgetRepository.watchBudgets(month)`
- Blocked by: 1.2

**Checkpoint B** after P1 (manual airplane-mode + two-device test, then tag `v0.2.0`).

---

### P2 — Notifications and the daily budget (the vision core)
Roadmap: Phase 4 deferred alerts + new daily budget design.
Verified when: on a device, spending past today's limit shows a notification within 2 s with the
rebalanced limit, offline; 80%/100% envelope alerts fire once each; streak shows on dashboard.
Files to touch: `pubspec.yaml`, `AndroidManifest.xml`, new `lib/src/features/insights/**`, `lib/src/services/notification_service.dart`, `dashboard_tab.dart`, `budget_tab.dart`.

#### Step 2.1: Notification service and permission (Size: S)
- Acceptance: `flutter_local_notifications` with channels (alerts, daily, summaries); Android 13 `POST_NOTIFICATIONS` request with rationale; tapping opens the right screen.
- Verification command: `flutter build apk --debug` + manual test on Android 13+ device
- Files likely touched: `pubspec.yaml`, `AndroidManifest.xml`, `services/notification_service.dart`, `app_router.dart`
- Test seams: `NotificationService` interface with a fake for tests
- Blocked by: none (can run in parallel with P1)

#### Step 2.2: StabilityEngine.dailyLimit (Size: S)
- Acceptance: flexible budget = Wants + variable Needs (category flag) minus fixed commitments; limit = remaining ÷ days left incl. today; worked example ₹15,000 → day-5 overspend → ₹464 passes.
- Verification command: `flutter test test/stability_engine_test.dart`
- Files likely touched: `insights/domain/stability_engine.dart`, `transaction.dart` (category `isFixed` flag)
- Test seams: pure Dart
- Blocked by: 1.2

#### Step 2.3: daily_budget_log, day close and streak (Size: S)
- Acceptance: table (date, limit, spent, status, alerted_at); day closes at local midnight or next app open; streak = consecutive `within` days.
- Verification command: `flutter test test/daily_budget_log_test.dart`
- Files likely touched: new table, `app_database.dart`, `insights/data/daily_budget_repository.dart`
- Test seams: repository with a fake clock
- Blocked by: 2.2, 1.4

#### Step 2.4: Overspend alert with rebalance and guardrails (Size: M)
- Acceptance: on any transaction save, recompute; if over limit send one alert per day with new limit; red zone < 50% of starting limit offers in-bucket move; ₹0 floor; quiet hours 22:00–07:00.
- Verification command: `flutter test test/overspend_alert_test.dart` + manual airplane-mode check
- Files likely touched: `insights/application/daily_budget_controller.dart`, `transaction_repository.dart` hook, `notification_service.dart`, `dashboard_tab.dart` (chip + streak)
- Test seams: controller with fake notifier and clock
- Blocked by: 2.1, 2.3

#### Step 2.5: Morning and 9 PM scheduled notifications (Size: S)
- Acceptance: 08:00 "Today's budget"; 21:00 summary + tomorrow's limit; both user-toggleable; rescheduled after reboot.
- Verification command: manual device test across a reboot
- Files likely touched: `notification_service.dart`, `AndroidManifest.xml` (boot receiver)
- Test seams: scheduling function returns planned times (unit test)
- Blocked by: 2.4

#### Step 2.6: Envelope 80%/100% alerts and rollover (Size: S)
- Acceptance: alert once per envelope per month at each threshold; `rolloverEnabled` adds unspent amount to next month's limit during carry-forward.
- Verification command: `flutter test test/budget_alerts_test.dart test/budget_repository_test.dart`
- Files likely touched: `budget_repository.dart`, `insights/application/envelope_alerts.dart`
- Test seams: repository + alert controller
- Blocked by: 2.1, 1.8

**Checkpoint C** after P2 (one-week dogfood on your own phone).

---

### P3 — Monthly plan and Financial Health Score
Roadmap: new (SRS FR-11 Health Score).
Verified when: month close produces a plan and a score; the dashboard shows the 12-month score trend and the single biggest improvement action.

#### Step 3.1: MonthlyPlan generation (Size: M)
- Acceptance: income (salary planner, else 3-month median credits) − fixed commitments → envelopes 50/30/20, adjusted when commitments exceed Needs; saved in `monthly_plans`.
- Verification command: `flutter test test/monthly_plan_test.dart`
- Files likely touched: `stability_engine.dart`, new `monthly_plans` table, `salary_budget_planner_sheet.dart`
- Test seams: pure Dart
- Blocked by: 2.2

#### Step 3.2: Health Score and trend card (Size: M)
- Acceptance: five components with the weights and bounds in the architecture doc; missing components drop and weights re-normalise; `health_scores` table; dashboard card with trend + top action.
- Verification command: `flutter test test/health_score_test.dart`
- Files likely touched: `insights/domain/health_score.dart`, new table, `dashboard_tab.dart`
- Test seams: pure Dart
- Blocked by: 3.1

#### Step 3.3: Client-side month close (Size: S)
- Acceptance: on first open after the reset day, archive totals, compute score, create next plan; idempotent per month.
- Verification command: `flutter test test/month_close_test.dart`
- Files likely touched: `insights/application/month_close.dart`
- Test seams: fake clock
- Blocked by: 3.2

---

### P4 — On-device background engine (Spark plan, no Cloud Functions)
Roadmap: Phase 4/6/8 deferred server jobs, done client-side per gate answer (launch stays on Spark).
Verified when: with the app closed for 24 h, a due recurring rule and an EMI are posted, reminders fire,
and the month close runs on the reset day; re-running the job never double-posts.
Files to touch: `pubspec.yaml` (`workmanager`), `lib/src/background/**`, `recurring_repository.dart`,
`debt_repository.dart`, `firestore.rules`, `tool/rules_test/**`, `.github/workflows/ci.yaml`.

#### Step 4.1: WorkManager background runner (Size: S)
- Acceptance: periodic job (~every 6 h, plus on boot and app open) opens Drift in a background isolate and runs registered tasks; a run log table records each run.
- Verification command: `flutter test test/background_runner_test.dart` + manual `adb shell cmd jobscheduler run` check
- Files likely touched: `pubspec.yaml`, `background/runner.dart`, `main.dart`, `AndroidManifest.xml`
- Test seams: `BackgroundRunner.runOnce(db, clock)`
- Blocked by: 1.4

#### Step 4.2: Idempotent scheduled posting (recurring, EMI, SIP) (Size: M)
- Acceptance: posted transaction id = `{ruleId}_{dueDate}` so app-open and background runs cannot double-post; EMI posting updates loan outstanding principal; posts go through the repository (Drift first, then the cloud write queue).
- Verification command: `flutter test test/scheduled_posting_test.dart`
- Files likely touched: `recurring_repository.dart`, `debt_repository.dart`, `background/tasks/post_scheduled.dart`
- Test seams: task run twice with same clock → one row
- Blocked by: 4.1, 1.7

#### Step 4.3: Local reminders and background month close (Size: S)
- Acceptance: card-due 7/3/1 days, EMI 3 days, SIP day reminders scheduled locally (NFR-02); month close (3.3) also runs from the background job.
- Verification command: `flutter test test/reminder_schedule_test.dart`
- Files likely touched: `background/tasks/reminders.dart`, `notification_service.dart`, `month_close.dart`
- Test seams: scheduling function returns planned notifications
- Blocked by: 4.1, 3.3, 2.1

#### Step 4.4: Firestore rules hardening + rules tests in CI (Size: S)
- Acceptance: field validation (int paise, `updatedAt` present, `deleted` bool); unknown collections denied; rules tests run on the emulator in CI (emulator needs no Blaze).
- Verification command: `firebase emulators:exec --only firestore "npm --prefix tool/rules_test test"`
- Files likely touched: `firestore.rules`, `tool/rules_test/**`, `.github/workflows/ci.yaml`
- Test seams: `@firebase/rules-unit-testing`
- Blocked by: 1.2

Not at launch (moves to P10 with Blaze): cross-device push alerts, server-side month close for users who never open the app, server-verified purchases.

**Checkpoint D** after P4.

---

### P5 — Security, settings and onboarding (launch-blocking)
Roadmap: Phase 12 items.
Verified when: release APK opens behind biometric lock, DB file is unreadable with `sqlite3`, Crashlytics receives a test crash, new install completes the wizard.

#### Step 5.1: Settings screen (Size: M)
- Acceptance: theme, language, currency, notification toggles, quiet hours, budget reset day, unspent-money choice, biometric toggle, export, delete account, sign out.
- Verification command: widget test `test/settings_screen_test.dart`
- Files likely touched: `features/settings/**`, `app_router.dart`, `home_screen.dart` (menu slimmed)
- Blocked by: 2.5

#### Step 5.2: Biometric lock and auto-lock (Size: S)
- Acceptance: `local_auth`; Never/1/2/5/10 min; FLAG_SECURE on balance screens.
- Verification command: manual device test
- Files likely touched: `pubspec.yaml`, `services/app_lock_service.dart`, `app.dart`, `MainActivity.kt`
- Blocked by: 5.1

#### Step 5.3: SQLCipher encryption with migration (Size: M)
- Acceptance: key in Android Keystore via `flutter_secure_storage`; existing plaintext DB re-encrypted once on upgrade; fallback re-sync from cloud if migration fails for signed-in users.
- Verification command: `flutter test test/encryption_migration_test.dart` + manual `adb pull` check
- Files likely touched: `pubspec.yaml` (`sqlcipher_flutter_libs`), `app_database.dart`
- Blocked by: 1.7

#### Step 5.4: App Check, Crashlytics, Performance (Size: S)
- Acceptance: Play Integrity App Check enforced on Firestore and Firebase AI Logic; all `catch (e)` log to Crashlytics.
- Verification command: test crash visible in console; App Check metrics show verified requests
- Files likely touched: `pubspec.yaml`, `main.dart`, repositories
- Blocked by: none

#### Step 5.5: Onboarding wizard (Size: M)
- Acceptance: 5 skippable steps (currency → account → income → budget → SMS + notifications permission); re-open from Settings.
- Verification command: widget test `test/onboarding_test.dart`
- Files likely touched: `features/onboarding/**`, `app_router.dart`, `splash_screen.dart`
- Blocked by: 3.1, 5.1

---

### P6 — Investments live data and AI tips (client-side)
Roadmap: Phases 8 (deferred feeds) and 10, done without Cloud Functions.
Verified when: NAVs refresh daily without user input; Gemini tips appear within the tier quota, and a template tip shows offline or over quota.

#### Step 6.1: On-device AMFI NAV fetch (Size: M)
- Acceptance: background task downloads the AMFI daily NAV file once per weekday, updates holdings linked by scheme code into a local `prices` table; manual price stays as an override; fund search uses the same file.
- Verification command: `flutter test test/amfi_nav_parser_test.dart`
- Files likely touched: `features/investments/data/amfi_nav_source.dart`, new `prices` table, `background/tasks/fetch_prices.dart`, `investment_form_sheet.dart`
- Test seams: parser on a saved sample file
- Blocked by: 4.1

#### Step 6.2: SIP tracker, reminders and XIRR (Size: M)
- Acceptance: SIP rules (amount, day, step-up); reminder on debit day; invested vs current value; XIRR per SIP.
- Verification command: `flutter test test/xirr_test.dart test/sip_tracker_test.dart`
- Files likely touched: `features/investments/**`, `recurring_rules_table.dart` (kind = sip)
- Test seams: pure Dart XIRR
- Blocked by: 6.1, 4.2

#### Step 6.3: Gemini tips via Firebase AI Logic from the app (Size: M)
- Acceptance: `firebase_ai` with App Check; sends only the anonymised monthly summary (totals and ratios); Free 3/week, Pro 20/day counted locally; template fallback; opt-out toggle in Settings.
- Verification command: `flutter test test/insight_prompt_builder_test.dart test/insight_quota_test.dart`
- Files likely touched: `features/insights/data/gemini_tips_source.dart`, `insights/application/tips_controller.dart`, `dashboard_tab.dart`, `pubspec.yaml`
- Test seams: prompt builder (asserts no merchant names, account digits or SMS text) and quota with fake clock
- Blocked by: 3.2, 5.4

### P7 — SMS coverage
Roadmap: Phase 3 completion.
Verified when: a labelled corpus of ≥ 200 real (anonymised) SMS from ≥ 15 banks/UPI apps parses with ≥ 95% amount/type accuracy.

#### Step 7.1: Test corpus and bank-specific patterns (Size: M)
- Acceptance: corpus file with expected outputs; per-bank pattern table; accuracy test.
- Verification command: `flutter test test/sms_corpus_test.dart`
- Blocked by: 0.4

#### Step 7.2: Patterns delivered via Remote Config (Size: S)
- Acceptance: patterns JSON fetched with 12 h cache; bundled fallback; rollback tested.
- Verification command: `flutter test test/sms_patterns_loader_test.dart`
- Blocked by: 7.1

### P8 — Monetisation and release
Roadmap: Phases 11 (billing) and 12 (launch).
Verified when: a closed-testing build installs from Play, Pro purchase unlocks after server verification, Data Safety + SMS declaration approved.

#### Step 8.1: Play Billing, client-side entitlement (Size: M)
- Acceptance: `in_app_purchase` with monthly ₹149 and yearly ₹999 products; `isPro` comes from Play's purchase state (restored on reinstall); debug toggle removed.
- Verification command: Play license-tester purchase and restore on the closed track
- Files likely touched: `pubspec.yaml`, `services/billing_service.dart`, `pro_tier_service.dart`, `home_screen.dart`
- Test seams: `BillingService` fake → `isProProvider`
- Blocked by: 0.6
- Known risk (accepted for launch): no server verification, so a tampered app could unlock Pro; fixed in P10.

#### Step 8.2: Release signing, versioning, CI release build (Size: S)
- Acceptance: upload keystore (secrets in GitHub Actions), AAB build job, version from tags.
- Verification command: CI `build-release-aab` job green
- Blocked by: none

#### Step 8.3: Store readiness (Size: S)
- Acceptance: README matches shipped features; SMS permission declaration; Data Safety form; privacy policy URL; listing assets.
- Verification command: Play Console pre-launch report clean
- Blocked by: 5.3, 7.1, 8.2

### P10 — Move to Blaze and Cloud Functions (post-launch)
Server-side `monthlyClose`, `postScheduled`, `budgetThresholds` + FCM for cross-device alerts, `fetchPrices` shared cache, `generateInsights` with server quotas, `verifyPurchase` with Play RTDN, `deleteUserData`. Scope as in the System Design tab; detailed steps written at pickup.

### P9 — Pro extras (post-launch, fog)
Multi-currency (FR-12), joint wallet (FR-13), receipt OCR, Excel export, CAS import, weekly budget mode.
**Fog:** researched at pickup; joint wallet needs a new conflict model (append-only shared ledger).

---

## Dependency frontier (what can run in parallel)

- Start now: 0.1, 0.3, 0.4, 0.6, 2.1, 5.4, 8.2
- After 0.1 → 0.2 → (0.5, 1.1) → 1.2/1.3 → 1.3b → 1.4 → 1.7
- P2 needs 1.2 (+1.4 for 2.3); P3 needs P2; P4 needs 1.4/1.7; P5/P6/P7/P8 as listed per step.
- Launch = P0–P8 all done (gate answer). P9 and P10 are post-launch.

## Execution notes

- 2026-12-01 P0: found that `SmsDuplicateDetector.isDuplicate` was never called anywhere, so SMS dedupe was not active at all (the gap report listed it as built). Step 0.5 now wires the new `check()` into the SMS review sheet as labels; nothing is auto-skipped.
- 2026-12-01 P0: tests 0.2 and 0.5 written together against the new dedupe behaviour rather than characterising the old, unused one.
- UI/top-level setters (`login_screen.dart`, `migration_service.dart`, `clear_data_service.dart`, `setThemeMode`, `setLanguageCode`, `setProTierForTesting`) still use `AppDatabase.instance`; they move with step 1.7.

- 2026-12-01 1.1: balance = opening balance + net of transactions (income adds, other buckets subtract). Schema v14 adds `accounts.opening_balance`, backfilled as stored balance minus transactions; the demo seeder runs the same backfill. Cloud documents without `opening_balance` use their `balance` as the opening value (transactions never updated it in Firestore). The stored `balance` column is kept, unread, until step 1.2 rebuilds the money columns. Covered by a method-level backfill test, not a full Drift schema-upgrade test.

- 2026-12-01: the installed build_runner no longer accepts `--delete-conflicting-outputs` (it warns and ignores it); plan commands now use `dart run build_runner build`. The README still shows the old flag.

- 2026-12-01 1.2 (deviation from the step's acceptance): money is stored as INTEGER paise through a Drift `PaiseConverter`, but domain models and screens still work in `double` rupees. Every write is rounded to the paisa and SQL sums are exact; converting the domain arithmetic to `int` is deferred to the StabilityEngine work (2.2/3.x), where the new money math is written. Reason: the type converter changes 11 files instead of ~60, with no UI risk. Schema v15 rebuilds the 9 money tables with `alterTable`, recreates the two SQL-created transaction indexes, and is covered by a real v13→v15 upgrade test. Firestore documents still hold rupee doubles until the sync layer (1.4) defines the cloud schema.

- 2026-12-01 1.3: deletes in transactions, loans, goals, investments and budgets are soft (local `deletedAt` + `updatedAt`; Firestore `deleted: true` merged in). Cloud reads skip deleted documents; saving an item clears its deleted mark (matters for budgets, keyed by category + month); guest-to-cloud upload skips deleted rows. Custom categories and recurring rules have no delete path today.
- Found while doing 1.3, for step 1.7: the guest-to-cloud migration never uploads savings goals, custom categories or monthly income, and it uploads closed accounts as open (AccountModel carries no closed flag).

- 2026-12-01: user reported card bill payments showing as income in the SMS review (samples: HDFC "Online Payment … credited to your card ending 5631", ICICI "Payment … received on your ICICI Bank Credit Card XX6006 through BBPS"). Root cause: FinFlow has no transfer concept, so any credit becomes Income. Added step 1.3b; parser fixes shipped with step 1.3's branch.

- 2026-12-01 1.3b: a transfer is one transaction row with bucket `transfer`, `accountId` = from, new nullable `to_account_id` = to (schema v16). Category is "Card Payment" when the to-account is a credit card, else "Transfer"; neither is a preset, so they never appear in category or budget pickers. Balances: from −amount, to +amount (`netChangeByAccount`, `effectOn`, backfill SQL). Excluded from budgets, tips, analytics top categories and income/expense trend. SMS: bank-side "debited towards Credit Card" is also flagged as a card payment; new `DuplicateMatch.recordedTransfer` (same ref, or same amount within 2 days on either account; unknown account only if the SMS is itself a card payment). Migration note: the v15 table rebuild must list post-v15 columns in `newColumns`, and v16's `addColumn` runs only when upgrading from exactly v15. Recurring transfers are not supported (repeat toggle hidden in Transfer mode).

- 2026-12-01 1.3b fix: the v14 upgrade step called the shared backfill, which now reads `to_account_id`; from v13 that column does not exist until the v15 rebuild, so every upgrade from v13 or older would have failed on first launch. Caught by `money_migration_test`. The v14 step now calls `backfillOpeningBalances(includeTransfers: false)`. Lesson: a migration step must not call code that reads the *current* schema; it should use SQL written for the schema at that version.

- 2026-12-07 extras: legal pages (Privacy Policy, Terms, Data Policy, account deletion) in `legal/`, bundled in the app and published by GitHub Pages; AI coach is opt-in with recorded consent and never for under-18s; reviewed SMS text cleared after 30 days.
- 2026-12-07 5.1 completion: budget month start day (1–28) in Settings → Money. A period is named after the month it ends in (start 25: 25 Nov – 24 Dec is '2026-12'), so existing month keys, budgets and salary entries keep working when the day changes. `budgetStartDay` is a global read by `budgetMonthOf`/`budgetMonthRange`; loaded in main and the background job. Budgets, salary plan, daily limit, health score, envelope alerts, month close, tips and the AI coach follow it; analytics charts and commitments stay on calendar months.
- 2026-12-07: recurring payments screen (see, change, stop) and rename/delete for custom categories (transactions, budgets and repeats follow; delete moves transactions to a chosen category). Tall bottom sheets use `useSafeArea` so they stop below the status bar.

- 2026-12-08 P7: the corpus's first 94 messages are format samples written from known bank alert formats, not real SMS; accuracy on them is an upper bound until real samples replace them. Remote patterns are accepted only when every regex compiles and the version is not lower than the bundled one; an empty value rolls back.

## Decision log

| Decision | Chosen option | Why |
| --- | --- | --- |
| Phase order | Bug fixes → data layer → daily budget → score → backend → security → AI/investments → release | Fix wrong numbers first; data layer is highest risk and everything builds on it |
| Sync model | Drift-only reads + Firestore's built-in write queue + snapshot listener (ADR-001, amended 2026-12-01) | Offline-first NFR; fixes stale balances and silent write loss |
| Money type | Integer paise on disk now (1.2, via converter); integer domain math with the StabilityEngine | No rounding drift in limits, EMIs, scores |
| Balances | Derived, not stored | Removes the signed-in balance bug class |
| Daily alerts | On device first, server only for other devices | < 2 s, works offline |
| Dedupe same-day rule | Downgrade to "possible duplicate" prompt | SRS rule silently drops real repeat purchases |
| Phase naming | P0–P10 | Avoid clashing with roadmap Phases 1–12 |
| Launch scope | All of P0–P8, target Q2 2027 (late April / May) | Gate answer: 40 steps at ~2/week ≈ 20 weeks |
| Firebase plan | Stay on Spark until after launch; server-dependent work done on device | Gate answer; keeps cost at zero pre-revenue |
| Background jobs | WorkManager on the phone, idempotent ids | Replaces Cloud Functions for launch |
| AI tips | Gemini via Firebase AI Logic called from the app + App Check, local quotas | Works on Spark with no server; small anonymised prompts; quotas are soft until P10 |
| Ollama (self-hosted model) | Rejected for production (gate answer); optional for prompt prototyping on the dev PC | Ollama runs on a PC/server, not on Android: production use needs a rented GPU server (cost, uptime, security) and breaks the no-server launch. Revisit only if Gemini cost or privacy becomes a blocker; on-device options (Gemini Nano, Gemma via MediaPipe) are the better fallback then |
| Purchases | Client-side Play entitlement | No Functions to verify; accepted risk until P10 |
| Migrations | In-place with backfill | Gate answer: only test devices have data |
| Tracking | One GitHub Issue per step, blockers first | Gate answer |
| DB encryption (5.3) | SQLite3MultipleCiphers via the `sqlite3` 3.x build hook (`source: sqlite3mc`), not `sqlcipher_flutter_libs` | drift ≥ 2.32 / sqlite3 3.x replaced the libs packages; key in Android Keystore via flutter_secure_storage; `allowBackup=false` so a restored DB never meets a missing key |
| Logging handled errors (5.4) | Every debugPrint that reports a failure becomes a once-per-run Crashlytics non-fatal; all printed lines are breadcrumbs; `reportError()` for new code | The app's 34 catch blocks already print their failures; one hook covers them all instead of editing each |
| Failed encryption migration (5.3) | Keep using the plain DB and retry next start; a DB whose key is lost is discarded and signed-in users re-sync from Firestore | No data loss on a failed copy; the plan's "re-sync" fallback only where the data truly can't be read |

## Not yet specified

- P4: Android may delay WorkManager jobs on battery-saver phones (Xiaomi, Oppo, Vivo); measure at 4.1 pickup and add an "unrestricted battery" prompt if needed
- P6: confirm Firebase AI Logic's Gemini Developer API runs on the Spark plan and its free quota, at 6.3 pickup
- P6: stock-price provider (roadmap open decision #1) — open; P6 ships MF NAV only unless decided
- P6: Gemini model tier and monthly cap — answered at 6.3 pickup against real cost
- P7: source of real SMS samples — answered 2026-12-08: the app's "Share samples" export (anonymised) from the developer's phone and volunteers; corpus starts with format samples written from known bank formats
- P9: fog, researched at pickup

## Always / Never

- Always: one PR per step on `feat/…`/`fix/…` branches per README conventions; CI green before merge; tests land with the step; migrations have upgrade tests.
- Always: Drift is the source of truth after P1; money is integer paise after 1.2.
- Never: iOS/web, Account Aggregator/Plaid, ads, Syncfusion, raw SMS leaving the device, LLM computing numbers.
- Never (before launch): Cloud Functions, Blaze plan, FCM server pushes.
- Never: a new feature on a repository that still reads Firestore directly (after 1.4).

## Progress

| Phase | Status |
| --- | --- |
| P0 Safety net & visible bugs | Done 2026-12-01 |
| P1 Local-first data layer | Done |
| P2 Notifications & daily budget | Done |
| P3 Monthly plan & Health Score | Done |
| P4 On-device background engine | Done |
| P5 Security, settings, onboarding | Code done except 5.3 — 5.3 encryption switched off (Flutter 3.44 + AGP 9 doesn't package SQLite3MultipleCiphers; launch blocker, retry on a Flutter fix); 5.4 console: Play Integrity + debug token + Firestore enforcement + Crashlytics test crash pending; 5.1 budget month start day added 2026-12-07 |
| P6 Investments live data & AI tips | Code done — 6.1 AMFI NAV (v23), 6.2 SIP tracker with step-up, NAV-based units and XIRR (v24), 6.3 AI money coach (automatic analysis, opt-in consent, adults only, newest Gemini model first). Pending: AI Logic console set-up, Blaze billing before launch |
| P7 SMS coverage | Code done — 7.1 parser rewrite (OTP/reminder/offer/failed rejection, balance-aware amounts, 8 merchant formats, 23-bank pattern table), corpus of 94 format samples from 23 banks/cards/UPI apps (type/amount 100%, account 100%, payee 100% in a JS port run; Dart run pending), anonymised sample export in the SMS simulator; 7.2 `sms_patterns` + `ai_models` via Remote Config with 12 h cache, bundled fallback and rollback. Pending: replace format samples with ≥200 real anonymised SMS (Q7) |
| P8 Monetisation & release | Code done 2026-12-08 — 8.1 Play Billing (`finflow_pro_monthly` ₹149, `finflow_pro_yearly` ₹999; Pro from Play's active subscriptions at every start, acknowledged purchases, restore, offline keeps last state, debug switch kept for debug builds only), Pro page and "See Pro" on every free limit; 8.2 release signing from key.properties or CI env, release workflow in docs/release.md (version from tags); 8.3 Play Console answers in docs/play_store.md, README rewritten to match shipped features (2026-12-09), one-colour notification icon. Pending (owner): products in Play Console, upload key + secrets, release.yml, closed testing with 12 testers × 14 days, 5.3 encryption |
| P9 Pro extras | Fog / post-launch |
| P10 Blaze + Cloud Functions | Post-launch |

## Tickets

Every step above becomes one GitHub Issue before any step is worked, created blockers-first, each
description starting `Blocked by: #…`, on alansomathew/FinFlow (confirmed).

- 2026-12-01 1.4 (ADR-001 amended): the custom outbox + SyncWorker is replaced by Firestore's own offline queue, which already persists pending writes on disk and retries them across restarts. Old steps 1.5 and 1.6 merged into 1.4. Trade-off: no "needs attention" state for writes the server keeps rejecting (they are logged); acceptable while security rules are simple. Revisit if conflict handling or server-side validation is added.
- Found while doing 1.4: the slow, frozen screens came from every list reading the whole Firestore collection on each refresh; reads are now local only.
- Step 1.7 still owns: sign-out wiping local data, Clear All Data on the sync layer, and `clear_data_service.dart` (still talks to Firestore directly).
- 2026-12-01 1.7 done: Clear All Data lists cloud documents from the server (offline fails cleanly) with 30 s timeouts, also removes the legacy `sms_inbox` collection, then wipes the phone; sign-out clears auth state before wiping so CloudSync stops first, and asks before deleting a guest's only copy or a signed-in user's unsynced saves (`hasUnsyncedCloudWrites`); the upload offer after sign-in now triggers on any local data (`AppDatabase.hasUserData`), not only transactions; "Start Fresh" restarts CloudSync so cloud data already pulled is copied back. Regression test `test/sign_in_out_data_test.dart` proves a failed cloud step leaves local data intact. Still on `AppDatabase.instance`: `AuthNotifier.signOut`, demo seeder, settings and Pro-tier services (no `Ref` there; harmless with one database).
- 2026-12-02 1.8 (deviation): no `category_month_totals` table. Budget spending is now one SQLite `SUM ... GROUP BY category` over the month's rows (`BudgetRepository.spentByCategory`, exact in paise, needs/wants/savings only, deleted rows excluded) with a new `idx_transactions_date` index, so the budget screen no longer loads every transaction. Reason: a maintained totals table would have to be updated by every write path (repository, CloudSync, migrations, transfers, edits that move months) and needs a nightly repair; an indexed aggregate over one month is milliseconds at personal-finance sizes and can't drift. Revisit if a profile shows it slow. Indexes are now also ensured in `beforeOpen` (IF NOT EXISTS), so new indexes need no schema bump.
- 2026-12-02 2.1: `flutter_local_notifications` pinned to ^22.0.0, not the latest 23.x, because 23.0.0 needs Android Gradle Plugin 9.1.1 and compileSdk 37 (project is on AGP 9.0.1); 22.x needs AGP 8.11.1+, compileSdk 36 and core library desugaring (added to `android/app/build.gradle.kts`). Channels: alerts (high), daily (default), summaries (low). A tap opens a home tab via the payload (`NotificationTarget`), including a tap that launched the app. Permission asked once on Android 13+ after a short explanation, never over the SMS review sheet. The small icon is the launcher icon for now; a monochrome notification icon is a P8 polish item. `POST_NOTIFICATIONS` comes from the plugin's own manifest.
- 2026-12-02 2.2: `StabilityEngine.dailyBudget` returns today's limit ((budget − spent before today) ÷ days left incl. today) and the rebalanced next-days limit ((budget − spent through today) ÷ days after today) — the doc's ₹464 is the second one. Money worked in paise, rounded down, floor ₹0. Fixed categories via `TransactionCategory.isFixed`: Rent, Utilities, EMI, Insurance, Education, Subscriptions. A transaction counts when its own bucket is Needs or Wants and its category isn't fixed. Flexible budget = flexible envelope limits; with none, 80% of monthly income minus the larger of fixed envelope limits and fixed spending so far; null when neither (prompt the user to set a budget). Custom categories can't be marked fixed yet (needs a form toggle; later).
- 2026-12-02 bug (user report): saving a monthly amount in the salary planner "didn't show". Cause: the planner saved only the monthly income, which no screen displayed, and closed with "Saved as your budget". Fix: `monthlyIncomeProvider`; the budget tab shows the income (empty state, and "of ₹X income · ₹Y unallocated" / "over your income by" in the header); snackbar says income saved and asks to split it into categories; CloudSync reloads it.
- 2026-12-02 2.3: schema v17 adds `daily_budget_log` (date PK, limit, spent, status open/within/over, alerted_at), phone-only (rebuildable from transactions and budgets, so not synced). `DailyBudgetRepository.refreshLog()` closes missed days (up to 31 back; nothing before the first run) and records today as open; `streak()` counts consecutive closed `within` days ending yesterday. Midnight close happens on next app open/resume/save rather than a background timer (P4 adds the background engine). Fake clock via `clockProvider`.
- 2026-12-02 2.4: `DailyBudgetController.checkAfterSave()` runs (not awaited) after every add, edit or delete through `TransactionListNotifier` (form, SMS review, sandbox, delete); it refreshes the log, and when today is over its limit sends one alert per day on the alerts channel, never 22:00–07:00 (a quiet-hours overspend is not sent later). Messages: rebalance ("next 25 days is now ₹464", doc wording), red zone (adds "under half your usual ₹X", tap opens Budgets to move money), spent-out (₹0 a day plus month overspend), last day. Changes synced from another device update the chip but don't alert (that device alerts). Dashboard "safe daily spend" chip replaced by `DailyBudgetChip`: left/over, amber at 80%, red over, next-days limit when over, 🔥 streak. Auto-posted recurring transactions don't trigger the check (they don't go through the notifier); the 9 PM summary covers them.
- 2026-12-03 2.5: 8 AM "Today's budget: ₹X" (daily channel) and 9 PM "Today: ₹spent of ₹limit. Tomorrow's budget: ₹Y" (summaries channel), planned by the pure `planDailyReminders` and scheduled one-shot with `zonedSchedule` (UTC instant, inexact while idle: no exact-alarm permission). Re-planned on app open, resume, every transaction save and when a switch changes, so the figures stay current; the plugin's boot receiver keeps them across a restart. Switches in the profile menu (on by default, stored in SharedPreferences). Limits until P4's background engine: a 9 PM for tomorrow is only planned once the app is opened or a save happens tomorrow, and no morning is planned for the 1st from the month's last day. `timezone` added as a direct dependency.
- 2026-12-03 2.6: envelope alerts at 80% and 100% once per envelope per month (marks kept in SharedPreferences per month, older months pruned); jumping past 100% sends only the 100% one; quiet hours hold an alert until the next save after 07:00; tap opens Budgets. Checked in `checkAfterSave` after the daily overspend check. Rollover: schema v18 adds `budgets.carried_in` (also listed in the v15 rebuild's newColumns); on the 1st, a rollover envelope's limit = own limit (limit − carried in) + last month's unspent (never negative), so carried money doesn't compound. Edit dialog gains a "Carry unspent money to next month" switch and shows the carried amount. Not Pro-gated yet (billing is P8).
- 2026-12-03 3.1: `planMonth` (pure, paise): 50/30/20, then Savings raised to committed SIPs (from Wants, then non-fixed Needs), then Needs raised to fixed commitments (from Wants, then Savings down to committed SIPs); what still doesn't fit is `shortfall`. `flexible` = Needs − fixed + Wants. Inputs (`MonthlyPlanRepository.inputsFor`): planner income, else median of the last 3 months' income (months with none skipped); fixed = largest of (running-loan EMIs + active Needs/Wants recurring rules), fixed-category budget limits, last month's fixed-category spending (largest, not sum, to avoid counting rent twice); committed savings = active Savings recurring rules. Schema v19 `monthly_plans` (phone-only for now, rebuildable; not synced). Salary planner shows adjusted pools and percentages live as income is typed, notes fixed bills/SIPs and any shortfall, and stores the plan on save. Daily limit still uses its own fallback; switching it to `plan.flexible` is part of 3.3.
- 2026-12-03 3.2: `computeHealthScore` (pure) with the doc's weights and linear bounds; parts without data drop out and weights re-normalise, each with a hint. Debt load is scored whenever income exists (no loans = 100). Investing consistency counts months with a Savings-bucket transaction in the last six (a new user starts low, by design). Liquid savings = bank, cash and wallet balances (credit cards excluded). Average Needs = mean of the previous three months that had any, else this month so far. Top action = the part with the biggest weight × gap that has something concrete to do (overspent envelope named, rupee amounts to 20% savings / 6-month fund). Schema v20 `health_scores` (phone-only). Dashboard card under the daily chip: score, change since last stored month, 12-month bars, part pills, action and first hint; it recomputes and stores the current month on every data change, so the trend fills in as months pass (3.3 finalises a month at close).
- 2026-12-03 3.3: `MonthClose.runIfDue()` on app open and resume: closes every month after the last closed one (SharedPreferences `month_closed_through`, marked month by month so an interruption resumes; first run closes only last month; at most 12 after a long gap) by storing its final Health Score; then carries budgets into the new month (rollover) and saves the new month's plan, and sends one "October closed" summary (score, change, new plan's everyday money). "Archive totals" needs no new table: budgets keep their monthly rows and spending is derived from transactions. Daily limit now uses the saved plan's `flexible` when the month has no Wants/variable-Needs envelopes (before the 80%-of-income fallback). Reset day fixed at the 1st (column exists; a setting can come in P5).
- 2026-12-04 4.1: `workmanager` ^0.10.10 (AGP 9 build fixed in 0.10.6; project already has `android.builtInKotlin=false`). `callbackDispatcher` (background isolate): Firebase init (best effort), then `BackgroundRunner(defaultBackgroundTasks).runOnce(db: AppDatabase.instance, clock: DateTime.now)`. Registered from `main()`: periodic every ~6 h (keep existing schedule; WorkManager survives reboots itself, so no extra boot receiver) plus a one-off after each app open. Each task gets a `ProviderContainer` wired to that run's db and clock, so it reuses the app's repositories; failures are logged and don't stop later tasks. Schema v21 `background_runs` log (last 200 kept, not cleared by Clear All Data). The SQLite file is opened with `busy_timeout = 5000` because the app and the job can open it at the same time. First registered task: `daily-log` (closes finished days for the streak).
- 2026-12-04 4.2: `ScheduledPosting.postDue()` (splash on app open + background task `post-scheduled`, before `daily-log`) posts due recurring occurrences (id `{ruleId}_{YYYY-MM-DD}`) and EMIs (id `emi_{loanId}_{YYYY-MM-DD}`) through `TransactionRepository.addTransaction` (Drift, then cloud queue). `TransactionRepository.exists(id)` also sees deleted rows, so a run that read a stale due date posts nothing and a deleted occurrence isn't brought back. EMI k falls k months after the start date on the same day (clamped to month end); only EMIs due on/after the day the loan was added are posted (no back-fill), card EMIs are skipped (they come from the card statement). Outstanding principal stays derived (`AmortizationEngine.outstandingBalance` by date), which matches the posted instalments, so no stored balance (deviation from "updates outstanding principal"). Background runs fix the user for the run (Firebase user restored with a 5 s wait, else saved guest) via `AuthNotifier.fixed`, so posts reach the cloud for signed-in users. Recurring posts made before 4.2 keep their random ids; no duplicates because `nextDueDate` had already moved past them.
- 2026-12-04 loan form (user request): "EMIs already paid" field kept in step with the start date (enter either), and a live summary: paid / left, balance (principal still owed, from the schedule), principal vs interest paid, next and last EMI. `loanProgress` and `emiDueDate` now live in `debt/domain/loan_progress.dart`. Already-paid EMIs are not posted as expenses.
- 2026-12-04 4.3: `planBillReminders` (pure) at 9 AM within a 35-day horizon: card bills 7/3/1 days before (the stored due date repeats monthly on its day), bank-loan EMIs 3 days before, Savings recurring rules (SIPs) on the day; stable keys → ids 5000–8999; previous run's ids (SharedPreferences) cancelled before scheduling. Background task order: post-scheduled, daily-log, month-close, daily-reminders, bill-reminders; the app also re-plans on open. `prefs.reload()` before month close and bill reminders so the app and the job (separate isolates, separate caches) don't repeat each other's work.
- 2026-12-04 4.4 (deviation): rules validate the documents the app actually writes, which hold money as rupee numbers with no `updatedAt` (only soft deletes carry `updated_at`). Requiring int paise and `updatedAt` would reject every current write; moving the cloud schema to paise needs a migration of existing documents and is left for later. What the rules enforce: owner-only access; only the eight synced collections (plus read/delete of legacy `sms_inbox`; profile doc read-only); per-collection field allowlists and types (non-negative amounts, signed balances, known buckets/account types, string lengths, rate 0–100, tenure 1–600, `YYYY-MM` months); `id` = doc id and budget id `category_month` on create; required fields on create; merge writes checked only on the fields they change, so older documents with extra fields still update; `deleted` must be bool; a delete marker alone can't create a document. Tests: `tool/rules_test` (node:test + @firebase/rules-unit-testing 6, firebase 13) on the emulator (`demo-finflow`, no Blaze); CI job `firestore-rules` (Java 21, firebase-tools 15). Not yet run: the emulator couldn't be downloaded in the cloud session, so the first run is in CI. Deploy with `firebase deploy --only firestore:rules` after CI is green.
- 2026-12-05 5.1 (partial by design): Settings screen (from the profile menu, which is slimmed to navigation + Settings) with Appearance (theme, language), Notifications (budget-alerts switch, configurable quiet hours, 8 AM / 9 PM switches), Money (currency shown as Indian Rupee only, disabled), Data (export CSV, Clear All Data, debug Pro switch), Account (who's signed in, sign out, Delete account for signed-in users: cloud then phone data, then the Firebase sign-in; "requires-recent-login" leaves data deleted and asks to sign in again to finish). Quiet hours and the alerts switch now gate both overspend and envelope alerts (`NotificationSettings`). Left out until the features exist, rather than showing switches that do nothing: currency choice (app is rupee-only), budget reset day (month logic assumes the 1st), unspent-money choice (rollover vs a savings goal), biometric toggle (5.2 adds it here).
- 2026-12-05 5.2: `local_auth` ^3.0.2; MainActivity is now `FlutterFragmentActivity` (needed by the prompt), launch/normal themes moved to AppCompat parents (+ `androidx.appcompat`), `USE_BIOMETRIC` permission. App lock (Settings → Security): turning it on first passes the unlock prompt; the app locks on start and after being away for the chosen time (Immediately, 1, 2, 5, 10 min, or only on start); the prompt's own background/foreground trip is ignored. `AppLockGate` (MaterialApp builder) covers every screen and dialog. FLAG_SECURE via a `finflow/window` method channel, applied app-wide while App lock is on rather than per balance screen (simpler, and the recent-apps preview is hidden too).
- 2026-12-06 (user request, gate answers: full deposit maths, full chit tracking, auto-post monthly payments, plan vs actual): Budget page "Salary split this month" card (plan Needs/Wants/Savings vs actual spending/saving, from `MonthlyPlanRepository.actualsFor`). Investments rebuilt around `InvestmentKind` (market: stocks, MF, SIP, ETF, gold, SGB, NPS, bonds, REIT/InvIT, crypto; Post Office RD, TD 1/2/3/5y, MIS, SCSS, NSC, KVP, PPF, SSY; bank FD/RD, company FD, EPF/VPF; chit fund). Post Office rates prefilled from the Oct–Dec 2026 notification (unchanged since Jan 2024; editable). `valueInvestment` (pure): compound lump sum, monthly-deposit RD/PPF/SSY (deposits stop at 15 y for SSY), payout schemes, KVP doubling, chit (paid net of dividends, still owed, net gain/cost vs prize or full value); checked against official RD/NSC/TD figures. Schema v22 adds nullable investment columns (also in the v15 rebuild's newColumns); Firestore rules allow and validate them. Monthly payments auto-post as Savings (`inv_{id}_{date}`, no back-fill, skipped when "Paid from" is empty, e.g. EPF); deposits get maturity reminders (7 days before, on the day); running instalments count as committed savings in the monthly plan. Not done: chit dividends per month (one running total), live NAV/prices (P6). Investments stays behind the Pro gate.
