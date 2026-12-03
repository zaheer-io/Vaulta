# Vaulta — Offline-First Personal Finance & Smart Ledger

Vaulta is an offline-first personal finance, expense, wallet, budgeting, and recurring bill tracker built with **Flutter**, **Riverpod**, and **Drift (SQLite)**, featuring optional **Firebase Auth + Firestore** Last-Write-Wins cloud sync.

---

## Key Features

- **Offline-First SQLite Storage**: Full local persistence with Drift (`vaulta_wallet.sqlite`) — works 100% offline with zero account required.
- **Multi-Wallet Management**: Track Bank, Cash, Credit Card (with credit limit, billing & due dates), and Debit-linked accounts with real-time net worth and balance calculation.
- **Fast Transaction Entry & Transformers Calculator**:
  - Smooth animated **Income / Expense / Transfer** switcher.
  - Built-in **3D morphing Calculator** (`AC`, `%`, `÷`, `×`, `−`, `+`, `00`, `=`) that injects calculated totals directly into the transaction amount.
  - Wheel time & date picker, saved locations with time-window suggestions, payment method chips (`UPI`, `Card`, `Cash`, `NetBanking`, `Wallet`), tags, notes, and bill/receipt scanning & photo attachment with full-screen zoom.
- **Smart Budgets, Calendar & Committed Bills**:
  - Monthly overall, category-specific, weekly, daily, and custom trip/event budgets with rollover, daily safe-to-spend tracking, and threshold alerts (50%, 75%, 90%, 100%).
  - Integrated **Budget Calendar & Period Comparison** inside every budget detail window (Day-over-Day, Week-over-Week, Month-over-Month bars, status dots, and tap-to-filter day transactions).
  - **50/30/20** zero-based split generator and a **Committed Bills & Subscriptions** insight card.
- **Vaulta AI Financial Advisor (OpenRouter)**:
  - ChatGPT-style **Liquid Glass** conversational UI with borderless editorial replies, frosted header, floating glass input capsule, living thinking/fade animations, colored category pills, and empty-spend quick actions.
  - Multi-model selector (**Gemini 2.5 Flash Lite**, **GPT-4o Mini**, **GPT-4.1 Mini**, **Llama 3.3 70B**, **DeepSeek V4.1 Flash**, **OpenRouter Auto Free**, or custom model IDs) + **Concise / Detailed** response styles.
  - **Full App Data Access & Low-Credit Mode**: Reads live wallets, categories, labels/tags, saved locations, location-based transactions, all budgets (including yesterday/last-day evaluations), recurring bills/EMIs, salary schedules, and recent transactions on-demand with local chat persistence.
- **Activity, Calendar & Recurring Schedules**:
  - Searchable & filterable transaction history (Today, This Month, Last Month, 3 Months, Custom range, wallets, categories, tags).
  - Interactive calendar view and **Salary, Bill & Subscription** manager (including custom-day cycles like 28-day mobile recharges, due-cycle status pills, and **Auto-Debit** automatic recording on due dates) with local background notifications.
- **Analytics & Reports**:
  - Net cash flow, category breakdown donut chart, and monthly comparison visualizations.
- **Backup, Restore & Portability**:
  - **Full JSON Backup & Import** (all wallets, categories, tags, transactions, budgets, recurring rules, salary schedules, and settings) with Merge or Replace All preview.
  - **Encrypted ZIP Archive** (`vaulta_wallet.sqlite` + `vaulta_backup.json` + receipts + SHA-256 `manifest.json`).
  - **Formatted Multi-Page PDF Report** & **Excel-compatible UTF-8 BOM CSV**.
- **Security & Privacy**:
  - Biometric & PIN App Lock, balance masking (`Hide Balances`), and optional Firebase Cloud Sync (`/users/{uid}/...`).

---

## Tech Stack

- **Framework**: Flutter (Material 3 + custom Liquid Glass design tokens)
- **State Management**: `flutter_riverpod`
- **Local Database**: `drift` + `sqlite3_flutter_libs`
- **Charts & PDF**: `fl_chart`, `pdf`
- **Cloud Sync (Optional)**: `firebase_core`, `firebase_auth`, `cloud_firestore`
- **AI Advisor (Optional)**: OpenRouter REST API (`dart:io` `HttpClient`) + `flutter_secure_storage`
- **Device & Security**: `local_auth`, `flutter_secure_storage`, `flutter_local_notifications`, `file_picker`, `image_picker`, `google_mlkit_document_scanner`

---

## Getting Started

```bash
# 1. Install dependencies
flutter pub get

# 2. Run code analyzer & tests
flutter analyze
flutter test

# 3. Run the app (optionally pass an OpenRouter key for Vaulta AI, or set it in-app)
flutter run --dart-define=OPENROUTER_API_KEY=your_openrouter_key
```

### Vaulta AI Setup
You can configure your OpenRouter API key either via `--dart-define=OPENROUTER_API_KEY=...` at build/run time or directly inside the app via **Vaulta AI → `Vaulta AI ▾` → OpenRouter API Key** (stored encrypted on-device in `FlutterSecureStorage`).

### Firebase Firestore Rules
If using optional Cloud Sync, publish [firestore.rules](firestore.rules) in **Firebase Console → Firestore Database → Rules**.

---

## Developer

**Muhammed Zaheer R**
- GitHub: [zaheer-io](https://github.com/zaheer-io)
- LinkedIn: [muhammed-zaheer-r](https://www.linkedin.com/in/muhammed-zaheer-r/)
- Portfolio: [zaheerprofile.netlify.app](https://zaheerprofile.netlify.app/)
