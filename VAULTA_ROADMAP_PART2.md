# Vaulta — Part 2 Implementation Plan (5 Phases)

This document outlines the 5-phase product expansion plan for Vaulta, building on the existing `v1.0.5+6` foundation (local-first Drift SQLite, Riverpod, `BudgetCalculator`, `AnalyticsCalculator`, Firebase Sync, and Vaulta AI).

---

## Phase 1 — Smarter Proactive Insights (Pace Projections & Unusual Spend Nudges)
**Status:** Completed  
**Goal:** Turn passive budget/category totals into proactive, actionable nudges before the user overspends.

### Scope
1. **Budget Pace Projections (`lib/domain/usecases/budget_calculator.dart`):**
   - Compute `projectedExceedDate(BudgetPeriodStatus status, DateTime referenceDate)` using the current period's daily burn rate (`spentMinor / elapsedDays`) vs. `effectiveAllowanceMinor`.
   - Identify budgets that are currently under 100% but projected to exceed before `periodEnd` (e.g., *"You'll likely exceed your Food budget by the 24th"*).
2. **Unusual-Spend Anomaly Detection (`lib/domain/usecases/analytics_calculator.dart`):**
   - Compare each expense category's current-month (or 30-day) spend against its prior 3-month rolling average.
   - Surface categories running significantly above baseline (e.g., `>= 25%` above 3-month average and above a minimum rupee threshold so tiny ₹20 variances don't spam).
3. **Proactive Insights UI (`dashboard_screen.dart` & `insights_screen.dart`):**
   - Add a clean, dismissible **Smart Nudges** section on Home (top 2 highest-priority nudges) and a full **Proactive Nudges** section inside Insights.
   - Tapping a nudge navigates directly to **Budgets** or **Insights** for that item.
4. **Tests:** Unit tests for `projectedExceedDate` and `detectSpendingAnomalies` in `budget_calculator_test.dart` / `analytics_calculator_test.dart`.

---

## Phase 2 — Monthly Recap ("Vaulta Wrapped") & Shareable Summary
**Status:** Completed  
**Goal:** Generate an engaging, shareable end-of-month / on-demand summary story.

### Scope
1. **Recap Engine (`lib/domain/usecases/analytics_calculator.dart`):**
   - Compute `MonthlyRecapSummary`: total income, total spend, savings rate, biggest category delta vs. previous month (e.g., *"You spent 12% less on Food this month"*), top merchant, highest spend day, and net worth delta.
2. **Story UI (`lib/presentation/insights/monthly_recap_screen.dart`):**
   - Swipeable `PageView` story slides styled with Vaulta Royal Blue (`#2563EB`) and `GlassCard` surfaces.
   - Export/share a slide as a PNG card via `RenderRepaintBoundary`.
3. **Entry Points:** Banner card on Home (during the last 3 days / first 5 days of a month) and an always-available **Monthly Recap** button in Insights.

---

## Phase 3 — Net Worth Beyond Wallets (Assets & Liabilities)
**Status:** Completed  
**Goal:** Track manual Assets (FD, Mutual Funds, Gold, Stocks, Property) and Liabilities (Loans, EMIs) alongside liquid wallets.

### Scope
1. **Domain & Persistence:**
   - `AssetLiabilityItem` entity (`id`, `name`, `kind` [asset/liability], `category` [fd, mutualFund, gold, stock, loan, emi, other], `principalMinor`, `currentValueMinor`, `interestRateBps`, `notes`, `updatedAt`).
   - Repository + tombstone support + `CloudSyncService` sync.
2. **Net Worth Screen (`lib/presentation/wallets/net_worth_screen.dart`):**
   - Assets vs. Liabilities breakdown, quick-update valuation modal, and net worth composition chart.
3. **Dashboard Integration:**
   - **Total Balance** card shows Liquid Wallets + Total Net Worth toggle/subtitle without altering daily budget calculations.

---

## Phase 4 — Regional Language Support (`en`, `hi`, `ml`, `ta`)
**Goal:** Support English, Hindi, Malayalam, and Tamil with runtime language switching.

### Scope
1. **Localization Infrastructure:**
   - Enable `flutter_localizations` + `generate: true` in `pubspec.yaml`, add `l10n.yaml` and `lib/l10n/app_{en,hi,ml,ta}.arb`.
   - Persist selected locale via `LocaleNotifier` in `FlutterSecureStorage` (matching `ThemeModeNotifier`).
2. **Settings & Incremental String Migration:**
   - Language selector in `settings_screen.dart`.
   - Migrate navigation, dashboard, budgets, transactions, and AI UI strings to `AppLocalizations`.

---

## Phase 5 — Shared / Household Budgets (Firebase Multi-User Sync)
**Goal:** Allow two or more users to share a household budget in real time via Firestore.

### Scope
1. **Firestore Data Model & Rules:**
   - `/households/{householdId}/budgets/{budgetId}` with `memberUids`, invite code/join flow, and member-attributed spend totals.
   - Author `firestore.rules` updates via `firestore-rules-author` enforcing `request.auth.uid in resource.data.memberUids`.
2. **Shared Budget Sync & UI:**
   - `SharedBudgetSyncService` alongside `CloudSyncService`.
   - **Shared / Household** option in `add_budget_screen.dart` and member contribution breakdown in `budgets_screen.dart`.
