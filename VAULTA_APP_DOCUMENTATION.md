# Vaulta — Complete Application Documentation

**Version:** `1.0.5+6`  
**Platform:** Flutter (Android, iOS, macOS)  
**Architecture:** Clean Architecture (`core`, `domain`, `data`, `presentation`) with Riverpod state management and local-first SQLite (Drift) + optional Firebase Cloud Sync.

---

## 1. Tech Stack & Key Dependencies

| Category | Packages / Tools |
| :--- | :--- |
| **Framework & State** | `flutter`, `material_ui`, `flutter_riverpod` (`3.5.0`) |
| **Local Database** | `drift` (`2.35.4`), `sqlite3_flutter_libs`, `path_provider`, `path` |
| **Cloud & Auth** | `firebase_core`, `firebase_auth`, `cloud_firestore` |
| **AI & Receipt OCR** | `google_mlkit_document_scanner` (`0.7.2`), `image_picker`, `gemini_advisor_service` (Groq/Gemini-compatible REST client) |
| **Charts & PDF/Backup** | `fl_chart` (`1.3.1`), `pdf` (`3.13.1`), `archive` (`4.7.1`), `file_picker` |
| **Security & Storage** | `local_auth` (`3.0.2`), `flutter_secure_storage` (`11.2.0`), `crypto` |
| **Notifications & OTA** | `flutter_local_notifications`, `timezone`, **Shorebird** (`shorebird.yaml`) |
| **Formatting & Utils** | `intl`, `uuid`, `permission_handler`, `url_launcher` |

---

## 2. Project Folder Structure

```text
lib/
├── main.dart
├── core/
│   ├── constants/        # category_icons.dart, default_categories.dart
│   ├── providers/        # app_providers.dart (Riverpod providers & streams)
│   ├── router/           # vaulta_page_route.dart (custom page transitions)
│   ├── theme/            # vaulta_theme.dart, vaulta_tokens.dart
│   └── utils/            # date_utils.dart, money.dart (integer minor units)
├── domain/
│   ├── entities/         # account, budget, category, recurring_rule, saved_location,
│   │                     # savings_goal, split_iou, tag, transaction_record, user_profile
│   └── usecases/         # analytics_calculator, balance_calculator, budget_calculator,
│                         # history_filter, recurrence_engine
├── data/
│   ├── database/         # app_database.dart, tables.dart, app_database.g.dart
│   ├── repositories/     # budget_repository, goals_and_splits_repository,
│   │                     # recurring_repository, wallet_repository
│   └── services/         # app_version_service, backup_service, cloud_auth_service,
│                         # cloud_sync_service, gemini_advisor_service,
│                         # notification_service, portability_service,
│                         # receipt_storage_service, security_service,
│                         # tigris_storage_service, user_profile_service
└── presentation/
    ├── activity/         # activity_screen.dart (History, Calendar, Recurring)
    ├── ai/               # vaulta_ai_screen.dart (Vaulta AI chat & Vision OCR)
    ├── auth/             # cloud_auth_screen.dart
    ├── budgets/          # budgets_screen.dart, add_budget_screen.dart
    ├── dashboard/        # dashboard_screen.dart, dashboard_enhancements.dart
    ├── insights/         # insights_screen.dart
    ├── navigation/       # vaulta_shell.dart
    ├── onboarding/       # onboarding_screen.dart
    ├── profile/          # user_profile_screen.dart
    ├── recurring/        # recurring_screen.dart, add_edit_recurring_screen.dart
    ├── settings/         # settings_screen.dart, app_lock_screen.dart,
    │                     # manage_categories_tags_screen.dart
    ├── splash/           # splash_screen.dart
    ├── splits/           # split_management_screen.dart
    ├── transactions/     # add_transaction_screen.dart, transaction_detail_screen.dart
    ├── wallets/          # wallets_screen.dart, account_detail_screen.dart,
    │                     # add_edit_account_screen.dart
    └── widgets/          # app_update_dialog.dart, glass_card.dart, money_text.dart,
                          # vaulta_logo.dart, vaulta_markdown_text.dart,
                          # vaulta_popup_menu.dart, vaulta_toast.dart, wheel_time_picker.dart
```

---

## 3. Design System & UI Elements

### Theme & Color Tokens (`vaulta_tokens.dart`, `vaulta_theme.dart`)
- **Theme Persistence:** Light / Dark / System mode persisted via `ThemeModeNotifier` in `FlutterSecureStorage` and loaded during splash.
- **Brand & Semantic Palette:**
  - **Vaulta Royal Blue:** `#2563EB` (primary action buttons, active segmented controls, AI Vision accents, hero highlights).
  - **Dark Mode:** Deep obsidian-navy canvas (`#05070E` → `#0B1126`), translucent glass surfaces (`#16FFFFFF` / `#1FFFFFFF`), `primaryAccent: #5B6CFF`, `brandCyan: #38BDF8`, `income: #22D39A`, `expense: #F43F5E`, `transfer: #9B87FF`.
  - **Light Mode:** Soft slate-white canvas (`#F3F6FC` → `#EAF0F8`), crisp cards with subtle borders.

### Reusable UI Components (`lib/presentation/widgets/`)
| Widget | Role |
| :--- | :--- |
| **`VaultaBackdrop`** | Gradient canvas backdrop supporting light and dark themes. |
| **`GlassCard`** | Frosted glass / elevated card container (`GlassSurfaceLevel.standard` & `.glass`, `VaultaRadii.featureCard`, `VaultaRadii.pill`, `VaultaRadii.sheet`). |
| **`VaultaShell`** | 5-tab floating glassmorphic bottom navigation bar (**Home**, **Wallets**, **+ Add**, **Budgets**, **Activity**) with smooth `220ms` directional tab transitions. |
| **`MoneyText`** | Tabular-figure INR currency formatter (`Money.format` using integer minor units/paisa) with privacy masking (`Money.masked()`). |
| **`VaultaMarkdownText`** | Clean Markdown renderer used in Vaulta AI replies and the in-app update dialog. |
| **`VaultaPopupMenu`** | Styled contextual overflow menu (edit, pause, delete, etc.). |
| **`VaultaToast`** | Floating feedback toasts (`success`, `info`, `warning`, `show`). |
| **`WheelTimePicker`** | Scrollable time picker wheel used in transaction scheduling. |
| **`VaultaLogo`** | Vector/branded Vaulta emblem for splash, onboarding, and about sections. |
| **`AppUpdateDialog`** | GitHub Releases checker dialog with Markdown release notes and APK download link. |

### UI Patterns Used Across Screens
- **Material 3 `SegmentedButton`:** Used in *Categories, Labels & Locations* and *Split Management* (`Pending` / `By Person` / `Settled`).
- **Custom 3D Split-Flap & Custom Keypad:** Used in *Add Transaction* for fast numeric entry and formula evaluation.
- **Rounded Modal Bottom Sheets (`borderRadius: 24`):** Used for *More Details*, *Choose Categories* (2-column searchable grid), *Settle Split*, *AI Settings*, and *Live Financial Snapshot*.
- **`fl_chart` Visualizations:** Net-worth 30-day sparkline on Home, spending trends, and category breakdown charts in *Insights*.

---

## 4. Core Features & Screens

### 1. Splash, Onboarding & App Lock
- **`SplashScreen`:** Loads user profile and persisted theme mode (`ThemeModeNotifier.ensureLoaded`) with animated logo transition.
- **`OnboardingScreen`:** Shown on first launch when no accounts exist, guiding initial wallet creation.
- **`AppLockScreen` & `SecurityService`:** Optional biometric (`local_auth`) / PIN protection on app launch.

### 2. Home Dashboard (`dashboard_screen.dart`, `dashboard_enhancements.dart`)
- **Total Balance Hero Card:** Displays net worth across accounts, privacy hide/show toggle, and 30-day `NetWorthSparkline` (flicker-free across tab switches).
- **Bento Quick Tiles & Shortcuts:** Direct access to **Vaulta AI**, **Insights / Analytics**, **Budgets**, and **Add Transaction**.
- **Owed to Me Banner (`OwedToMeBanner`):** Live summary of pending split IOUs; tapping opens `SplitManagementScreen`.
- **Savings Goals / Sinking Funds (`SavingsGoalsSection`):** Track goal targets and record contributions.
- **Recent Transactions:** Quick preview of latest activity.

### 3. Wallets & Accounts (`wallets_screen.dart`, `account_detail_screen.dart`, `add_edit_account_screen.dart`)
- Supports **Bank**, **Cash**, **UPI / Wallet**, and **Credit Card** (with statement/credit limit tracking and settlements).
- Archive/unarchive accounts, view per-account ledger, and calculate balances via `BalanceCalculator` in integer minor units.

### 4. Add / Edit Transaction & Split Expense (`add_transaction_screen.dart`, `transaction_detail_screen.dart`)
- **Transaction Types:** `Income`, `Expense`, `Transfer` (including credit card settlements).
- **Custom Numeric Keypad & Formula Support:** Fast calculator-style input with live result preview.
- **More Details Bottom Sheet:**
  - Merchant / description with recent merchant quick-chips.
  - Payment method pills (`UPI`, `Card`, `Cash`, `Wallet`, `NetBanking`).
  - **Tags** (multi-select & create on the fly), **Receipt Attachment** (camera/gallery + local `ReceiptStorageService` / optional Tigris S3 storage), **Location** (saved locations), and **Extra Notes**.
  - **Split Expense (Track Owed):**
    - 3 Split Modes: **Equal** (`−` / `+` people stepper), **Exact ₹** (with `50%`, `67%`, `75%` quick-fills), and **Percent %** (`25%`, `50%`, `75%` presets).
    - **Multi-Friend & Recent Quick-Picks:** Add multiple friends as removable pills or tap recent counterparties.
    - **Proper Accounting:** Saves the **full paid amount** to the wallet so bank/wallet balances remain accurate, while creating individual `SplitIou` records for each friend and showing a live **Your Share (Net)** vs. **Owed to You** summary.

### 5. Dedicated Split Management (`split_management_screen.dart`)
- **Hero Summary Card:** Total owed to you, pending count, people count, and settled total.
- **3 Segmented Views:**
  - **Pending:** Individual `SplitIou` cards with **Settle** and **Delete**.
  - **By Person:** Groups pending splits per friend with **Settle All**.
  - **Settled:** Settled history with **Reopen** and **Delete**.
- **Wallet Reimbursement on Settle:** Choose the receiving wallet and optionally record a `Split settled: <title> (<friend>)` income entry in Activity so wallet balances update automatically.

### 6. Activity, Calendar & Recurring (`activity_screen.dart`, `recurring_screen.dart`, `add_edit_recurring_screen.dart`)
- **History:** Day-grouped transactions with search, bulk select/delete, type filters (`All`, `Expense`, `Income`, `Transfer`, `Today`), **Splits** shortcut pill (with pending count), and **Split • ₹X owed** / **Split settled** badges on split transactions.
- **Calendar:** Visual daily spending/income calendar view.
- **Recurring:** Automated bills, subscriptions, and expected salary/income (`RecurrenceEngine` + `processDueAutoDebits()`), supporting `markOccurrencePaid` and `skipOccurrence`.

### 7. Budgets (`budgets_screen.dart`, `add_budget_screen.dart`)
- **Budget Periods:** `Monthly`, `Weekly`, `Daily`, and `Custom` (Event / Trip with auto-archive).
- **Optional Multi-Category Scope:**
  - Segmented toggle between **All Categories (Total Budget)** and **Specific Categories**.
  - **Choose Categories Bottom Sheet:** Searchable 2-column grid with `Select All / Clear`, `+ New Category`, and Vaulta Royal Blue selection pills.
  - Supports running simultaneous budgets (e.g., ₹12,000 Monthly Total + ₹150 Daily Total + ₹150 Food & Fuel Daily).
- **Advanced Filters & Rollover:** Optional daily limit target, wallet filter, merchant/keyword filter, tag filter, refund/cashback deduction, unused budget rollover with optional cap, and 4-column **Alert Thresholds** (`50%`, `75%`, `90%`, `100%`).
- **Safe-to-Spend & Pace Tracking:** Live daily safe-to-spend, tomorrow's adjusted allowance, and status badges (`On Track`, `Spending Fast`, `Over Budget`).

### 8. Vaulta AI & AI Vision Receipt OCR (`vaulta_ai_screen.dart`, `gemini_advisor_service.dart`)
- **Contextual Financial Assistant:** Answers personal finance, math/calculations, and Vaulta navigation questions using a live `FinancialSnapshotSummary` (balances, budgets, recent transactions, categories) without auto-mutating data, rendering tappable **Quick Actions** buttons (`#2563EB`) for relevant screens.
- **Smooth Launch Choreography:** Animated welcome state for new chats and a fast `320ms` pre-scrolled entrance for existing chat history.
- **AI Vision Receipt OCR (`_ReceiptScanningOverlay`):**
  - Integrated with `google_mlkit_document_scanner` for auto-cropped receipt capture.
  - Focused blurred HUD overlay featuring a **VAULTA AI VISION** badge, cyan corner reticles, sweeping laser scan beam, and a 4-stage extraction progress checklist (`Reading receipt text & layout` → `Detecting merchant, date & time` → `Extracting items, tax & total` → `Matching Vaulta category`).

### 9. Insights & Analytics (`insights_screen.dart`)
- Category breakdowns, income vs. expense comparisons, and spending trends powered by `AnalyticsCalculator` and `fl_chart`.

### 10. Settings, Categories, Cloud Sync & Portability (`settings_screen.dart`, `manage_categories_tags_screen.dart`, `cloud_auth_screen.dart`)
- **Categories, Labels & Locations:** Managed via Material 3 `SegmentedButton` with custom icon/color pickers and archive controls.
- **Cloud Sync & Auth:** Firebase Authentication + Firestore sync (`CloudSyncService`) with tombstone tracking for deleted items.
- **Backup & Export (`BackupService`, `PortabilityService`):** Encrypted/ZIP JSON backups, Excel-compatible UTF-8 BOM CSV export, and multi-section PDF reports.
- **Notifications & OTA:** Local budget/bill/salary threshold alerts (`NotificationService`), GitHub Releases in-app update checker (`AppVersionService`), and Shorebird OTA code push (`shorebird.yaml`).

---

## 5. Automated Test Coverage (`test/`)

The project includes **57 passing automated tests** (`flutter analyze`: 0 issues) covering:
- `test/widget_test.dart` — Onboarding, dashboard, floating nav, Add Transaction keypad, Create Budget flow, Activity, and reduced-motion rendering.
- `test/core/money_test.dart` — Minor-unit parsing, Indian INR formatting, safe percentages.
- `test/domain/budget_calculator_test.dart` — Rollovers, thresholds, total vs. multi-category daily/monthly budgets.
- `test/data/app_database_test.dart` — Drift schema initialization, foreign keys, default categories.
- `test/data/wallet_repository_test.dart` — Account CRUD, transactions, balance updates.
- `test/data/budget_repository_test.dart` — Budget persistence and alert deduplication.
- `test/data/recurring_repository_test.dart` — Pending salary, idempotent `markOccurrencePaid`, skipped/open occurrences.
- `test/data/goals_and_splits_repository_test.dart` — SavingsGoal & SplitIou CRUD + tombstones.
- `test/data/backup_json_and_pdf_test.dart` & `test/data/portability_service_test.dart` — JSON backup, CSV, and PDF generation.
- `test/data/services/` — `app_version_service_test.dart`, `gemini_advisor_service_test.dart`, `receipt_ocr_parser_test.dart`, `tigris_storage_service_test.dart`.
