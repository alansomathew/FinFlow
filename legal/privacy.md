---
title: Privacy Policy
permalink: /privacy/
---

# FinFlow Privacy Policy

Last updated: 7 December 2026

This policy explains what personal data the FinFlow app collects, why, who it is shared with, how long it is kept, and the rights you have. It is written to meet India's Digital Personal Data Protection Act, 2023 and the DPDP Rules, 2025, and Google Play's User Data policy.

## In short

- FinFlow is a money app. Your financial records are used only to run the app for you.
- As a guest, everything stays on your phone. If you sign in, your records are also kept in your private cloud space so they are backed up and synced.
- SMS messages are read only on your phone, only if you allow it, and the message text never leaves your phone.
- The AI money coach is off until you turn it on. When on, it sends a rounded summary of your money to Google's Gemini AI to get advice.
- No ads. Your data is never sold or used for advertising.
- You can see, correct, export and delete your data in the app at any time.

## 1. Who is responsible for your data

FinFlow is built and run by an individual developer, [YOUR FULL NAME] ("we", "us"), who is the Data Fiduciary for your personal data under the DPDP Act.

- Contact and grievance officer: [YOUR FULL NAME]
- Email: [CONTACT EMAIL]
- Postal address: [POSTAL ADDRESS]

## 2. What we collect and why

We collect only what each feature needs.

**Sign-in details** (only if you sign in): your email address, the name and profile photo link from your Google account if you use Google sign-in, and a user ID created by Firebase. Purpose: to sign you in and keep your data in your own private cloud space.

**Your profile**: name, date of birth, occupation, whether you are married, number of children, whether your parents depend on you, your main money goal, city and comfort with investment risk. Purpose: to greet you, check that you are 18 or over, and make tips and the AI coach fit your situation. Only name and date of birth are required.

**Financial records you add or approve**: accounts (name, type, balance, credit limit, the last 4 digits of a card or account number), transactions (amount, date, category, merchant or payee, note), salary and income, budgets, custom categories, loans, investments (including mutual fund scheme codes) and savings goals. Purpose: budgeting, reports, reminders, your financial health score and the features you use. We never ask for full card numbers, CVV, UPI PIN, net-banking passwords or OTPs.

**SMS messages** (only if you grant the SMS permission): FinFlow reads your SMS inbox on your phone and keeps only messages that look like bank, card or UPI transaction alerts. It reads the amount, merchant, date and the last digits of the account from them so you can add the transaction with one tap. Purpose: automatic expense tracking (the "SMS-based money management" use allowed by Google Play). The message text is stored only on your phone, is never uploaded, and is cleared 30 days after you have added or skipped it. Personal messages are ignored.

**AI money coach** (only if you turn it on): see section 4.

**Technical data**: crash reports (the error, device model, Android version, app version and a random installation ID), app performance timings, and a device integrity check (Firebase App Check with Google Play Integrity) that proves requests come from the real FinFlow app. Purpose: fixing bugs, keeping the app fast and preventing abuse. These reports are not used to identify you.

**Mutual fund prices**: if a holding is linked to a fund, FinFlow downloads the public daily price list from AMFI. Nothing about you is sent to AMFI.

**What we do not collect**: contacts, location, photos, call logs, your bank login details, or an advertising profile.

## 3. Guest mode and signed-in mode

- **Guest**: all your data stays in the app's storage on your phone. Uninstalling the app or using Clear All Data deletes it. Nothing is sent to our cloud, apart from technical reports and, if you turn it on, the AI coach summary.
- **Signed in**: your records are also stored in Google Cloud Firestore under your user ID, readable only by you (enforced by security rules). This backs up your data and syncs it to your other phones. The raw SMS text is never synced.

## 4. The AI money coach

The money coach is optional and off until you agree to turn it on. When on, FinFlow sends Google's Gemini AI (through Firebase AI Logic) a summary that contains:

- rounded amounts (to the nearest ₹10 or ₹100), never exact balances;
- your spending categories and the names of the merchants you pay most;
- your loans (lender name, amount owed, rate, EMI), investments (type, name, value) and goals;
- your age band (not your date of birth), occupation, number of dependents, city, goal and risk comfort.

It never sends your name, email, account or card numbers, transaction notes or SMS text. FinFlow uses Google's paid Gemini API service, under which Google does not use your data to train its models; Google may keep it for a limited time to detect abuse, as described in Google's terms. The coach's suggestions are general guidance, not investment advice (see the Terms of Use). You can turn the coach off at any time in Settings → AI tips; FinFlow then stops sending anything.

## 5. Who we share data with

We do not sell, rent or trade your personal data, and we do not use it for advertising. We share it only with service providers who process it for us under contract (Data Processors), and only for the purposes above:

- **Google Firebase** (Google LLC / Google Cloud): sign-in (Authentication), cloud storage and sync (Cloud Firestore), crash reports (Crashlytics), performance monitoring, and App Check.
- **Google Gemini through Firebase AI Logic**: the AI money coach, only if you turn it on.
- **Google Play**: app delivery, device integrity checks and, if FinFlow offers paid features, payments. We never see your card or UPI payment details.

We may disclose data if Indian law, a court or a government authority requires it, and only to the extent required.

## 6. Where your data is stored

On your phone, and for signed-in users in Google Cloud data centres in [FIRESTORE REGION, e.g. asia-south1 (Mumbai)]. Some Google services (such as crash reporting and Gemini) may process data in other countries. Such transfers follow the DPDP Act and any restrictions notified by the Government of India.

## 7. How long we keep it

- Financial records and profile: until you delete them, clear your data or delete your account.
- SMS text on your phone: cleared 30 days after the message is added or skipped.
- Crash reports: up to 90 days.
- After you delete your account, your cloud data and sign-in account are deleted immediately; copies in Google's systems are removed within Google's own deletion periods.
- If we are ever required by law to keep something longer, we keep only that, only for that long.

## 8. How we protect it

- All traffic between the app and Google's servers is encrypted (HTTPS/TLS).
- Cloud data is stored per user and protected by security rules: only you can read your records.
- App Check blocks requests that do not come from the genuine app.
- The app can be locked with your fingerprint, face or device PIN (Settings → Security).
- FinFlow's own database is excluded from Android cloud backups, and it relies on Android's device encryption on your phone.

No system is perfectly secure. If a personal data breach happens, we will tell affected users and the Data Protection Board of India as the DPDP Rules require, including what happened, its likely impact, what we are doing about it and what you can do.

## 9. Your rights

Under the DPDP Act you can:

- **Access**: see a summary of your data. Everything FinFlow holds about you is visible in the app, and Settings → Export transactions gives you a copy.
- **Correct and update**: edit any record or your profile in the app.
- **Erase**: delete individual records, use Settings → Clear All Data, or delete your account (see [Delete your account](../delete-account/)).
- **Withdraw consent**: turn off SMS access in Android settings, turn off the AI coach in Settings, or delete your account. Withdrawing is as easy as giving consent. It does not affect processing already done.
- **Nominate**: name a person to exercise these rights for you if you die or become unable to. Email us with their name and contact details.
- **Grievance redressal**: write to our grievance officer at [CONTACT EMAIL]. We will reply as soon as we can and within 90 days. If you are not satisfied, you may complain to the Data Protection Board of India.

To protect you, we may ask you to confirm a request from the email linked to your account.

## 10. Age limit

FinFlow is meant for people aged 18 and over, and the AI coach is never available to anyone under 18. We do not knowingly collect data from children. If you believe a child has given us data, email us and we will delete it.

## 11. Changes to this policy

If we change this policy in a way that matters, we will tell you in the app before the change applies and, where the law requires, ask for your consent again. The date at the top shows the latest version.

## 12. Contact

[YOUR FULL NAME], FinFlow
Email: [CONTACT EMAIL]
Address: [POSTAL ADDRESS]
