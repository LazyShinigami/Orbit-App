# Orbit Wallet - Implementation Plan

## Objective

Replace the Wallet Manager placeholder with a complete personal finance and
shared-expense microservice inside Orbit Vault: transactions, budgets,
friends/groups, split expenses, running tabs, settlements, insights, exports
and five interactive Android widgets.

## Architecture

- **Money is integer minor units.** `Money` stores `amountMinor` plus an ISO
  currency. No floating-point arithmetic is used for balances, splits,
  budgets, averages or settlement suggestions. Ratios/percentages are derived
  with integer math and doubled where needed for display precision.
- **Single local wallet document** (`wallet_state_v1_<uid>`) in
  `SharedPreferences`: categories, transactions, budgets, friends, groups,
  shared expenses, tabs, ledger entries and settlements.
- **Derived balances** are recomputed from immutable ledger/shared records.
  Editing an unsettled shared expense recalculates balances; settled records
  stay untouched and corrections use explicit adjustment entries.
- **Widget integration layer**: every mutation writes a compact, read-only
  widget snapshot (`wallet_widget_v1`) to `SharedPreferences` and asks the
  native `WalletWidgets` renderer to refresh. Widgets never own financial
  data or duplicate accounting logic.
- **Widget interactions** launch the app at a focused route. Android
  RemoteViews cannot host editable text fields, so amount entry, split
  editing and repayment entry use the compact Flutter editors (explicitly
  permitted for complex entry flows).
- **Optional cloud mirror** reuses the existing Firebase project: a best-effort
  `users/<uid>/walletState/main` document with a monotonic revision, guarded
  by local-first writes. No new cloud infrastructure or auth.
- Follows existing `AppTheme` brightness; Midnight Ledger palette has dark and
  light variants.

## Data model

- Category: id, name, icon key, ARGB colour, kind (expense/income), built-in.
- Transaction: id, amount minor, currency, type (expense/income/transfer),
  category, subcategory, date/time, payment method, merchant, notes, optional
  receipt, optional recurring rule, optional group/tab link, timestamps.
- Budget: id, name, scope (monthly/weekly/category/custom), category id,
  amount, period start/end, warning threshold, carry-forward, savings target.
- Friend: id, name, contact, avatar path, archived.
- Group: id, name, purpose, participant ids, archived.
- SharedExpense: id, group, description, total, currency, date, payer id,
  participant ids, per-person shares, split method, receipt, settled flag.
- Tab: id, name, counterparty friend or group, closed flag.
- TabEntry: id, kind (expense/contribution/repayment/adjustment/note), signed
  amount, description, date.
- Settlement: id, group, from/to participant, amount, date, note.

## Checkpoints

| # | Checkpoint | Status |
| --- | --- | --- |
| 0 | Inspection, plan and log | COMPLETED |
| 1 | Data models and accounting foundation | COMPLETED |
| 2 | Transaction management | COMPLETED |
| 3 | Budgets | COMPLETED |
| 4 | Friends, shared expenses, groups | COMPLETED |
| 5 | Running tabs and settlements | COMPLETED |
| 6 | Main service UI | COMPLETED |
| 7 | Insights and reports | COMPLETED |
| 8 | Android widgets W1-W5 | COMPLETED (device verification blocked) |
| 9 | Synchronisation and reliability | COMPLETED |
| 10 | Final refinement and verification | COMPLETED (device checks blocked) |

## Feature status

- Integer money, multi-currency records: implemented. Aggregates are EUR-only;
  non-EUR transaction amounts are preserved but excluded from EUR totals.
- Transaction CRUD/search/filter/sort/details/receipts: implemented, including
  receipt image attachment and recurring configuration.
- Custom categories and payment methods: implemented.
- Budgets (monthly/weekly/category/custom), carry-forward, thresholds:
  implemented.
- Safe-to-spend, projections, previous-period comparisons: implemented.
- Friends, groups, equal/custom/percentage/item/unequal splits: implemented.
- Shared balances, selective participants, validation: implemented.
- Tabs, ledger entries, partial repayments, reopen, history: implemented;
  settled entries are retained and repayment is separate from income.
- Settlement optimiser preserving net balances: implemented.
- Five UI destinations and editors: implemented.
- Insights, heatmap, CSV/monthly report: implemented.
- W1-W5 widgets and configuration: implemented and compiling; on-device
  placement, resize, configuration and reboot behaviour are blocked without an
  attached adb device.
- Local persistence, widget consistency, cloud mirror: implemented.
- Tests, analyse, build: implemented. Accounting tests pass and the debug APK
  builds.

## Implemented files

Flutter:
- `lib/models/orbit_wallet.dart`
- `lib/services/wallet_accounting.dart`
- `lib/services/orbit_wallet_service.dart`
- `lib/theme/wallet_theme.dart`
- `lib/widgets/wallet_visuals.dart`
- `lib/screens/orbit_wallet_screen.dart`
- `lib/screens/wallet_editors.dart`
- `lib/screens/wallet_tab_screen.dart`
- `test/wallet_accounting_test.dart`
- `lib/screens/home_screen.dart` (feature card, routes, widget entry points)
- `lib/services/orbit_widget_sync_service.dart` (wallet preparation)

Kotlin / Android:
- `android/app/src/main/kotlin/com/orbitvault/app/wallet/WalletWidgets.kt`
- `android/app/src/main/res/layout/wallet_widget.xml`
- `android/app/src/main/res/xml/wallet_widget_info.xml`
- `android/app/src/main/AndroidManifest.xml`
- `android/app/src/main/kotlin/com/orbitvault/app/MainActivity.kt`

## Verification plan

- `dart format` on touched files.
- `flutter analyze --no-pub`.
- `flutter test --no-pub` including wallet accounting tests.
- `flutter build apk --debug --no-pub`.
- Device/widget checks depend on an attached adb device.

## Known issues / constraints

- No bank connections or transfers are implemented by design.
- Multi-currency records are preserved per transaction; aggregate totals are
  EUR-only to avoid implicit conversion at current rates.
- Receipt OCR is not implemented; attachments are manually chosen.
- RemoteViews cannot host text inputs, so entry flows open compact Flutter
  editors from the widgets.
- Cloud mirror is last-write-wins with revision guard; conflicts are not
  auto-merged.
- Runtime widget checks (placement, resize, reboot, offline) are blocked because
  `adb devices` reports no attached device.
