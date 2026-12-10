# Google Play readiness (step 8.3)

What to enter in Play Console, section by section. Placeholders in [brackets].

## Before you start

- [ ] Legal pages published: `https://alansomathew.github.io/FinFlow/privacy/` and `/delete-account/` (placeholders in `legal/*.md` filled in).
- [ ] A billing account linked to the Firebase project (Gemini paid service, as the Privacy Policy states).
- [ ] Database encryption (step 5.3) working, or the Privacy Policy wording on phone storage checked again.
- [ ] Release signed with the upload key (docs/release.md).
- [x] README matches the shipped features; notifications use the one-colour status bar icon.

## Monetize → Subscriptions

| Product ID | Base plan | Price | Renewal |
|---|---|---|---|
| `finflow_pro_monthly` | `monthly` | ₹149 | Every month |
| `finflow_pro_yearly` | `yearly` | ₹999 | Every year |

Name both "FinFlow Pro". Optional: a 7-day free trial offer on each. Add testers' Gmail addresses in Settings → License testing so they can buy without being charged.

## Store listing

- **App name (30):** FinFlow: Budget & SMS Tracker
- **Short description (80):** Track spending from bank SMS, set budgets, clear loans and grow savings.
- **Full description:**

> FinFlow is a money app built for India. It reads your bank and UPI SMS on your phone, so expenses add themselves, and turns your salary into a simple plan: what you need, what you want and what you save.
>
> • Automatic expense tracking from bank, card and UPI SMS (read only on your phone; the text never leaves it)
> • Budgets per category, a daily spending limit from your salary, and alerts before you overspend
> • Your budget month can start on payday
> • Loans and EMIs with payoff plans, investments (mutual funds with live NAVs, SIPs with XIRR, FDs, RDs, Post Office schemes, gold, chit funds) and savings goals
> • Financial health score and monthly reports
> • Optional AI money coach that suggests how to cut spending, close loans faster and reach goals (you choose whether to turn it on)
> • Works fully offline as a guest; sign in to back up and sync
> • App lock with fingerprint or face, no ads, your data is never sold
>
> FinFlow Pro (₹149/month or ₹999/year) removes all limits and unlocks investments and Pro analytics.
>
> FinFlow gives general information, not investment advice.

- **Category:** Finance · **Tags:** Budget, Expense tracker, Personal finance
- **Graphics:** icon 512×512 PNG, feature graphic 1024×500, 4–8 phone screenshots (Home, Budget, Categories, SMS review, Loans, Investments, Money coach). Use sample data (login → "Or explore with sample data"), never real accounts.
- **Contact email:** [CONTACT EMAIL] · **Privacy policy:** the privacy URL above.

## App content

**Privacy policy:** `https://alansomathew.github.io/FinFlow/privacy/`

**App access:** All functionality is available without special access. Instructions for reviewers: "On the sign-in screen tap Continue as guest (or Or explore with sample data). Pro features: use a license tester account."

**Ads:** No.

**Content rating:** Questionnaire category "Utility, Productivity, Communication, or Other"; answer No to all content questions. Expected rating: Everyone / 3+ (the app is still for adults; see target audience).

**Target audience:** 18 and over only. Not designed for children.

**News app / Government app / COVID / Health:** No.

**Financial features declaration:** FinFlow provides *personal finance management / budgeting*. It does **not** offer loans, credit, banking, payments, trading, crypto or insurance. Answer accordingly (no personal loans → no lending declarations needed).

**Account deletion:** Yes, users can create accounts. Deletion in app: Settings → Delete account. Web link: `https://alansomathew.github.io/FinFlow/delete-account/`. Data deleted: everything; nothing retained (crash reports expire within 90 days).

### Data safety

Encrypted in transit: **Yes**. Users can request deletion: **Yes**. Data shared with third parties: **No** (Google Firebase and Gemini process data for FinFlow as service providers, which Play does not count as sharing).

| Data type | Collected | Optional? | Purposes |
|---|---|---|---|
| Personal info → Name | Yes | Required (profile) | App functionality, Personalization |
| Personal info → Email address | Yes | Optional (sign-in) | App functionality, Account management |
| Personal info → User IDs | Yes | Optional (sign-in) | App functionality, Account management |
| Personal info → Other info (date of birth, occupation, family, city) | Yes | Partly optional | Personalization |
| Financial info → Other financial info (transactions, balances, budgets, loans, investments, goals) | Yes (signed-in backup; AI coach summary if on) | Optional | App functionality, Personalization |
| Financial info → Purchase history | No (Play handles purchases) | – | – |
| Messages → SMS | **No** (processed only on the phone, never leaves it) | – | – |
| App info and performance → Crash logs, Diagnostics | Yes | Required | Analytics (stability) |
| Device or other IDs | Yes (Crashlytics installation ID, App Check) | Required | Analytics, Fraud prevention and security |
| Location, Contacts, Photos, Audio, Calendar, Web history | No | – | – |

### Sensitive permissions: SMS (READ_SMS, RECEIVE_SMS)

Permissions declaration form → Core functionality: **SMS-based money management** ("apps that track and manage budget").

Description to paste:

> FinFlow is a personal budgeting app. With the user's permission it reads bank, card and UPI transaction alerts in the SMS inbox to record expenses and income automatically, which is the app's core feature. Only messages that look like transaction alerts are processed; personal messages are ignored. Message text is processed and stored only on the device, is never uploaded or shared, and is cleared 30 days after the user reviews it. Users can use the app without SMS access by adding transactions manually.

Video demo (record on a test phone with sample bank SMS): open FinFlow → onboarding SMS step explains the permission → grant it → a bank SMS appears in the review sheet → tap Add → it shows in Transactions and the budget.

Also declare `POST_NOTIFICATIONS` (budget alerts) and `USE_BIOMETRIC` (app lock) where asked; no other sensitive permissions.

## Testing tracks

1. Internal testing: upload the AAB, add yourself; check sign-in, SMS, notifications and a test purchase with a license tester.
2. Closed testing (Play requires at least 12 testers for 14 days for new personal developer accounts before production).
3. Read the **pre-launch report** (Test and release → Pre-launch report) and fix crashes and accessibility warnings.
4. Production.
