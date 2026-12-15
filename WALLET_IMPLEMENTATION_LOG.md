# Orbit Wallet - Implementation Log

Chronological record. Statuses: NOT STARTED / IN PROGRESS / BLOCKED / COMPLETED.

## 2026-12-13 - Checkpoint 0: inspection and architecture

Status: COMPLETED.

- Inspected `HomeScreen`: Wallet Manager exists only as a `_showComingSoon`
  feature card (loose index 5); no placeholder screen or wallet code exists.
- Inspected navigation: feature cards push screens and widgets deliver
  `EXTRA_WIDGET_ROUTE` through `OrbitWidgetBridge` to `HomeScreen._openOrbitRoute`.
- Inspected persistence: repositories use local caches plus Firestore; other
  lightweight services use `SharedPreferences`. Wallet will use a local-first
  JSON document with an optional Firestore mirror.
- Inspected theming: `AppTheme` provides a dark Midnight palette; wallet adds a
  light Midnight Ledger variant and follows `Theme.brightness`.
- Inspected Android widgets: `OrbitWidgetRenderer`, providers, info XML and
  RemoteViews chronometers; timer widgets show the snapshot-from-Flutter
  pattern. Wallet widgets will read a compact snapshot written by Flutter.
- Inspected `MainActivity` channel registration and route extras.
- Created `WALLET_IMPLEMENTATION_PLAN.md` and this log.
- Verification: inspection only; no files modified yet.
- Next: accounting models, money arithmetic, repository and tests.

## 2026-12-13 - Checkpoint 1: data models and accounting foundation

Status: COMPLETED.

- Added `lib/models/orbit_wallet.dart`: integer-minor `Money`, categories,
  transactions (receipts, recurring rules, currencies), budgets, friends,
  groups, shared expenses and shares, running tabs, ledger entries,
  settlements and the serialisable `WalletState`.
- Added `lib/services/wallet_accounting.dart`: month/week/custom period
  helpers, EUR totals, category totals, carry-forward, safe-to-spend,
  projections, split calculations (equal, custom, percentage, item, unequal),
  bilateral/group balances, settlement optimiser, trend, heatmap, savings rate
  and comparison helpers.
- Added `lib/services/orbit_wallet_service.dart`: local-first state document,
  CRUD for every entity, recurring materialisation, widget snapshot writer,
  Firestore revision mirror and CSV export.
- Added `test/wallet_accounting_test.dart` covering money parsing/formatting,
  equal and percentage splits, safe-to-spend, carry-forward, bilateral/group
  balances and settlement preservation.
- Verification: `flutter test --no-pub` passes all wallet accounting tests.

## 2026-12-13 - Checkpoint 2: transaction management

Status: COMPLETED.

- Added transaction editor with quick-entry and full modes, expense/income/
  transfer types, amount + currency, category/subcategory, date/time, payment
  method, merchant, notes, receipt image, recurring interval and group/tab
  links.
- Added transaction detail sheet, edit/delete actions, search, type/category/
  payment filters, month filter and sort controls.
- Added category editor (name, icon, colour, expense/income kind) and seeded
  default categories.
- Verification: included in `flutter analyze` and wallet tests.

## 2026-12-13 - Checkpoint 3: budgets

Status: COMPLETED.

- Added monthly, weekly, category and custom-range budgets with start/end
  pickers, warning threshold, carry-forward and savings target.
- Added derived spend, remaining, progress, safe-to-spend, projected spend and
  previous-period comparison in the UI.
- Added category budget creation directly from the budgets destination.
- Verification: carry-forward and safe-to-spend covered by tests; analyse clean.

## 2026-12-13 - Checkpoint 4: friends, groups and shared expenses

Status: COMPLETED.

- Added friend and group editors, participant selection and group purposes.
- Added shared-expense editor with equal, custom, percentage, item and unequal
  splits, per-person inputs, validation and settled-record protection.
- Added shared destination with friend/group balances and settlement actions.
- Verification: split validation and balance preservation covered by tests.

## 2026-12-13 - Checkpoint 5: running tabs and settlements

Status: COMPLETED.

- Added running-tab screen with immutable chronological ledger, derived
  balance, expense/contribution/repayment/adjustment/note entries, partial and
  full repayment, close/reopen and recorded settlement history.
- Added settlement optimiser using greedy debtor-to-creditor matching while
  preserving every participant's net position.
- Repayments are recorded in the ledger and never create income transactions.
- Verification: optimiser and tab balance covered by tests.

## 2026-12-13 - Checkpoint 6: main service UI

Status: COMPLETED.

- Replaced the `Wallet Manager` coming-soon card with `Orbit Wallet`.
- Added a five-destination screen: Overview, Transactions, Budgets, Shared and
  Insights, with a Midnight Ledger dark palette plus an ivory light variant.
- Added route handling for `wallet`, `walletExpense`, `walletShared`,
  `walletSharedAdd`, `walletTab` and `walletBudget`.
- Added transaction/budget/category/friend/group/shared/tab editors and detail
  sheets.
- Verification: `flutter analyze --no-pub` reports no issues.

## 2026-12-13 - Checkpoint 7: insights and reports

Status: COMPLETED.

- Added category spend, six-month trend, income vs expenses, averages, biggest
  transactions, calendar heatmap, budget adherence, savings rate, personal vs
  shared spending, outstanding balances and monthly CSV export (file + copy).

## 2026-12-13 - Checkpoint 8: Android widgets W1-W5

Status: COMPLETED (device verification blocked).

- Added Kotlin `WalletWidgets.kt` with W1 snapshot, W2 quick expense, W3
  shared ledger, W4 budget monitor and W5 open tabs providers.
- Widgets read only the Flutter-written `flutter.wallet_widget_v1` snapshot;
  they never own financial records or duplicate calculations.
- Added responsive rendering for compact, medium, expanded, wide and tall
  sizes by selectively showing progress, stats, rows and actions.
- Added per-widget configuration activity for theme and filter selection.
- Added `wallet_widget.xml`, `wallet_widget_info.xml`, manifest receivers and
  the `com.orbitvault.app/wallet-widgets` `refresh` channel in `MainActivity`.
- Widget actions launch focused Flutter routes (`wallet`, `walletExpense`,
  `walletShared`, `walletSharedAdd`, `walletTab`, `walletBudget`).
- Verification: debug APK compiles all five providers and the config activity.
  Device placement, resize, reboot and offline checks remain blocked because
  `adb devices` reports no attached device.

## 2026-12-13 - Checkpoint 9: synchronisation and reliability

Status: COMPLETED.

- Wallet preparation now runs from `OrbitWidgetSyncService.syncAll` for the
  signed-in user.
- Every mutation persists locally, bumps the revision, writes the widget
  snapshot and invokes the native refresh channel.
- Firestore mirror is best-effort, debounced and guarded by revision checks;
  offline or unavailable Firebase never blocks local accounting.
- Account switching scopes the local document by uid and rewrites the widget
  snapshot for the active user.

## 2026-12-13 - Checkpoint 10: final refinement and verification

Status: COMPLETED (device checks blocked).

- Formatted touched Dart files and fixed all analyzer findings.
- Verification completed:
  - `flutter test --no-pub`: 32 tests passed, including 8 wallet accounting
    tests.
  - `flutter analyze --no-pub`: no issues (re-run after final edits).
  - `flutter build apk --debug --no-pub`: `✓ Built build\app\outputs\flutter-apk\app-debug.apk`.
- Blocked: no adb device, so widget placement, resize, configuration, reboot,
  offline rendering and physical-device UI checks could not be executed.
- APK manifest inspection confirmed all five wallet providers, the config
  activity and `wallet_widget_info.xml`/`wallet_widget.xml` are packaged.

