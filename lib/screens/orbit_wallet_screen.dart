import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/orbit_wallet.dart';
import '../services/orbit_wallet_service.dart';
import '../services/wallet_accounting.dart';
import '../theme/wallet_theme.dart';
import '../widgets/wallet_visuals.dart';
import 'wallet_editors.dart';
import 'wallet_tab_screen.dart';

class OrbitWalletScreen extends StatefulWidget {
  const OrbitWalletScreen({super.key, this.initialTab = 0, this.initialAction});

  final int initialTab;
  final String? initialAction;

  @override
  State<OrbitWalletScreen> createState() => _OrbitWalletScreenState();
}

class _OrbitWalletScreenState extends State<OrbitWalletScreen> {
  late int _tab;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  final _search = TextEditingController();
  final Set<String> _types = {};
  final Set<String> _payments = {};
  String? _categoryFilter;
  String _sort = 'newest';
  bool _monthOnly = false;
  bool _initialActionDone = false;
  OrbitWalletService get _service => OrbitWalletService.instance;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 4);
    _service.addListener(_refresh);
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'local';
    await _service.prepareForUser(uid);
    if (!_service.isLoaded) await _service.load(pullRemote: false);
    await _service.materialiseRecurring();
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _handleInitialAction();
    });
  }

  void _handleInitialAction() {
    if (_initialActionDone) return;
    final action = widget.initialAction;
    if (action == null || action.isEmpty) return;
    _initialActionDone = true;
    if (action == 'quickExpense') {
      _openTransaction(quick: true);
    } else if (action.startsWith('quickExpense:')) {
      final categoryId = action.substring('quickExpense:'.length);
      _openTransaction(
        quick: true,
        categoryId: categoryId.isEmpty ? null : categoryId,
      );
    } else if (action == 'income') {
      _openTransaction(quick: true, type: 'income');
    } else if (action == 'shared') {
      setState(() => _tab = 3);
      _openSharedExpenseEditor();
    } else if (action == 'budget') {
      setState(() => _tab = 2);
      _openBudgetEditor();
    } else if (action.startsWith('tab:')) {
      _openTab(action.substring(4));
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _service.removeListener(_refresh);
    _search.dispose();
    super.dispose();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: WalletPalette.of(context).raised,
      ),
    );
  }

  // --- editors -----------------------------------------------------------

  Future<void> _openTransaction({
    WalletTransaction? transaction,
    bool quick = false,
    String type = 'expense',
    String? categoryId,
  }) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => WalletTransactionEditor(
          transaction: transaction,
          quick: quick,
          initialType: type,
          initialCategoryId: categoryId,
        ),
      ),
    );
  }

  Future<void> _showTransactionDetail(WalletTransaction transaction) async {
    final palette = WalletPalette.of(context);
    final category = _service.state.category(transaction.categoryId);
    final color = transaction.isIncome ? palette.sage : palette.coral;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border.all(color: palette.line),
        ),
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.line,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color:
                          (category == null
                                  ? palette.muted
                                  : Color(category.color))
                              .withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      walletCategoryIcon(category?.icon ?? 'category'),
                      color: category == null
                          ? palette.muted
                          : Color(category.color),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          transaction.merchant.isEmpty
                              ? (category?.name ?? 'Transaction')
                              : transaction.merchant,
                          style: TextStyle(
                            color: palette.ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${transaction.type[0].toUpperCase()}${transaction.type.substring(1)} · '
                          '${walletTimestamp(transaction.occurredAt, withTime: true)}',
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${transaction.isIncome ? '+' : '−'}${Money.format(transaction.amountMinor, currency: transaction.currency)}',
                    style: TextStyle(
                      color: color,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _detailRow('Category', category?.name ?? 'Uncategorised'),
              if (transaction.subcategory.isNotEmpty)
                _detailRow('Subcategory', transaction.subcategory),
              _detailRow('Payment method', transaction.paymentMethod),
              _detailRow('Currency', transaction.currency),
              if (transaction.groupId.isNotEmpty)
                _detailRow(
                  'Group',
                  _service.state.group(transaction.groupId)?.name ?? 'Group',
                ),
              if (transaction.recurring.enabled)
                _detailRow(
                  'Repeats',
                  'Every ${transaction.recurring.intervalDays} days',
                ),
              if (transaction.receiptPath.isNotEmpty)
                _detailRow(
                  'Receipt',
                  transaction.receiptPath.split(RegExp(r'[/\\]')).last,
                ),
              if (transaction.notes.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'NOTES',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  transaction.notes,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(context, 'edit'),
                      icon: const Icon(Icons.edit_outlined, size: 17),
                      label: const Text('Edit'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(context, 'delete'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.coral,
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 17),
                      label: const Text('Delete'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'edit') {
      await _openTransaction(transaction: transaction);
    } else if (action == 'delete') {
      final confirmed = await _confirm(
        'Delete this transaction?',
        'The entry is removed from budgets and insights. This cannot be undone.',
      );
      if (confirmed) {
        await _service.deleteTransaction(transaction.id);
        _snack('Transaction deleted.');
      }
    }
  }

  Widget _detailRow(String label, String value) {
    final palette = WalletPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: TextStyle(color: palette.muted, fontSize: 11.5),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(color: palette.ink, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openBudgetEditor({WalletBudget? budget}) async {
    final result = await showWalletBudgetEditor(context, budget: budget);
    if (result != null) await _service.saveBudget(result);
  }

  Future<void> _openSharedExpenseEditor({
    WalletSharedExpense? expense,
    String groupId = '',
  }) async {
    final hasFriends = _service.state.friends.any((friend) => !friend.archived);
    if (!hasFriends && expense == null) {
      final add = await _confirm(
        'Add a friend first',
        'Shared expenses need at least one friend. Add someone to split with.',
      );
      if (add) await _openFriendEditor();
      return;
    }
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            WalletSharedExpenseEditor(expense: expense, groupId: groupId),
      ),
    );
  }

  Future<void> _openFriendEditor({WalletFriend? friend}) async {
    final result = await showWalletFriendEditor(context, friend: friend);
    if (result != null) await _service.saveFriend(result);
  }

  Future<void> _openGroupEditor({WalletGroup? group}) async {
    final result = await showWalletGroupEditor(context, group: group);
    if (result != null) await _service.saveGroup(result);
  }

  Future<void> _openTabEditor({WalletTab? tab}) async {
    final result = await Navigator.of(context).push<WalletTab>(
      MaterialPageRoute(builder: (_) => WalletTabEditor(tab: tab)),
    );
    if (result != null) await _service.saveTab(result);
  }

  void _openTab(String id) {
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => WalletTabScreen(tabId: id)));
  }

  Future<bool> _confirm(String title, String message) async {
    final palette = WalletPalette.of(context);
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text(title, style: TextStyle(color: palette.ink, fontSize: 17)),
        content: Text(
          message,
          style: TextStyle(color: palette.muted, fontSize: 12.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel', style: TextStyle(color: palette.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Confirm', style: TextStyle(color: palette.coral)),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  // --- frame -------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      floatingActionButton: _fab(palette),
      body: WalletBackdrop(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _header(palette),
              if (_tab == 0 || _tab == 4) _monthBar(palette),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: KeyedSubtree(
                    key: ValueKey(_tab),
                    child: _body(palette),
                  ),
                ),
              ),
              _navBar(palette),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fab(WalletPalette palette) {
    final (icon, label, action) = switch (_tab) {
      0 => (Icons.add_rounded, 'Expense', () => _openTransaction(quick: true)),
      1 => (Icons.add_rounded, 'Entry', () => _showAddEntryMenu()),
      2 => (Icons.add_rounded, 'Budget', () => _openBudgetEditor()),
      3 => (Icons.add_rounded, 'Shared', () => _showSharedMenu()),
      _ => (Icons.ios_share_rounded, 'Export', () => _exportReport()),
    };
    return FloatingActionButton.extended(
      backgroundColor: palette.indigo,
      foregroundColor: const Color(0xFF12131F),
      onPressed: action,
      icon: Icon(icon, size: 20),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
    );
  }

  void _showAddEntryMenu() {
    final palette = WalletPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.south_west_rounded, color: palette.coral),
              title: Text('Add expense', style: TextStyle(color: palette.ink)),
              onTap: () {
                Navigator.pop(context);
                _openTransaction(quick: true);
              },
            ),
            ListTile(
              leading: Icon(Icons.north_east_rounded, color: palette.sage),
              title: Text('Add income', style: TextStyle(color: palette.ink)),
              onTap: () {
                Navigator.pop(context);
                _openTransaction(quick: true, type: 'income');
              },
            ),
            ListTile(
              leading: Icon(Icons.swap_horiz_rounded, color: palette.blue),
              title: Text('Add transfer', style: TextStyle(color: palette.ink)),
              onTap: () {
                Navigator.pop(context);
                _openTransaction(quick: true, type: 'transfer');
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showSharedMenu() {
    final palette = WalletPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.receipt_long_rounded, color: palette.indigo),
              title: Text(
                'Shared expense',
                style: TextStyle(color: palette.ink),
              ),
              onTap: () {
                Navigator.pop(context);
                _openSharedExpenseEditor();
              },
            ),
            ListTile(
              leading: Icon(
                Icons.person_add_alt_1_rounded,
                color: palette.sage,
              ),
              title: Text('Add friend', style: TextStyle(color: palette.ink)),
              onTap: () {
                Navigator.pop(context);
                _openFriendEditor();
              },
            ),
            ListTile(
              leading: Icon(Icons.groups_rounded, color: palette.amber),
              title: Text('New group', style: TextStyle(color: palette.ink)),
              onTap: () {
                Navigator.pop(context);
                _openGroupEditor();
              },
            ),
            ListTile(
              leading: Icon(Icons.receipt_rounded, color: palette.violet),
              title: Text(
                'New running tab',
                style: TextStyle(color: palette.ink),
              ),
              onTap: () {
                Navigator.pop(context);
                _openTabEditor();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(WalletPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 16, 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MIDNIGHT LEDGER',
                  style: TextStyle(
                    color: palette.violet,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Orbit Wallet',
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 28,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Add category',
            onPressed: () => showWalletCategoryEditor(context),
            icon: Icon(Icons.category_outlined, color: palette.muted, size: 20),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: () async {
              await _service.load(pullRemote: true);
              await _service.materialiseRecurring();
              _snack('Wallet refreshed.');
            },
            icon: Icon(Icons.refresh_rounded, color: palette.muted, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _monthBar(WalletPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
      child: Row(
        children: [
          _monthArrow(palette, Icons.chevron_left_rounded, () {
            setState(() => _month = DateTime(_month.year, _month.month - 1));
          }),
          Expanded(
            child: Center(
              child: Text(
                walletMonthLabel(_month),
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          _monthArrow(palette, Icons.chevron_right_rounded, () {
            final now = DateTime.now();
            if (_month.year == now.year && _month.month == now.month) return;
            setState(() => _month = DateTime(_month.year, _month.month + 1));
          }),
        ],
      ),
    );
  }

  Widget _monthArrow(WalletPalette palette, IconData icon, VoidCallback onTap) {
    return Material(
      color: palette.surface,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 19, color: palette.muted),
        ),
      ),
    );
  }

  Widget _navBar(WalletPalette palette) {
    const items = [
      (
        Icons.space_dashboard_outlined,
        Icons.space_dashboard_rounded,
        'Overview',
      ),
      (Icons.receipt_long_outlined, Icons.receipt_long_rounded, 'Entries'),
      (Icons.savings_outlined, Icons.savings_rounded, 'Budgets'),
      (Icons.people_alt_outlined, Icons.people_alt_rounded, 'Shared'),
      (Icons.insights_outlined, Icons.insights_rounded, 'Insights'),
    ];
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: palette.line),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.dark ? 0.30 : 0.08),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          for (var index = 0; index < items.length; index++)
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _tab = index),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 170),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: _tab == index
                        ? palette.indigo.withValues(alpha: 0.15)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _tab == index ? items[index].$2 : items[index].$1,
                        size: 19,
                        color: _tab == index ? palette.indigo : palette.muted,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        items[index].$3,
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                          color: _tab == index ? palette.indigo : palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(WalletPalette palette) {
    return switch (_tab) {
      0 => _overviewTab(palette),
      1 => _transactionsTab(palette),
      2 => _budgetsTab(palette),
      3 => _sharedTab(palette),
      _ => _insightsTab(palette),
    };
  }

  // --- overview ----------------------------------------------------------

  Widget _overviewTab(WalletPalette palette) {
    final now = DateTime.now();
    final start = WalletAccounting.monthStart(_month).millisecondsSinceEpoch;
    final end = WalletAccounting.monthEnd(_month).millisecondsSinceEpoch;
    final scoped = WalletAccounting.inPeriod(
      _service.state.transactions,
      start,
      end,
    );
    final spent = WalletAccounting.expenseTotal(scoped);
    final income = WalletAccounting.incomeTotal(scoped);
    final budget = WalletAccounting.monthlyBudgetFor(
      _service.state.budgets,
      _month,
    );
    final effective = budget == null
        ? 0
        : WalletAccounting.effectiveBudgetAmount(
            budget,
            _service.state.transactions,
            now,
          );
    final remaining = budget == null ? 0 : effective - spent;
    final days = WalletAccounting.remainingDays(end, now);
    final safe = budget == null
        ? 0
        : WalletAccounting.safeToSpendPerDay(remaining, days);
    final categoryTotals = WalletAccounting.totalsByCategory(scoped);
    final sortedCategories = categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final recent = [..._service.state.transactions]
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    final balances = WalletAccounting.allFriendBalances(_service.state);
    final owed = WalletAccounting.totalOwedToMe(balances);
    final iOwe = WalletAccounting.totalIOwe(balances);
    final trend = WalletAccounting.monthlyTrend(
      _service.state.transactions,
      _month,
    );
    final isCurrentMonth = _month.year == now.year && _month.month == now.month;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
      children: [
        _heroCard(
          palette,
          spent: spent,
          income: income,
          budget: budget,
          effective: effective,
          remaining: remaining,
          safe: safe,
          days: days,
          isCurrentMonth: isCurrentMonth,
        ),
        if (_service.state.transactions.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: _onboardingCard(palette),
          ),
        WalletSectionLabel(
          'Six-month trend',
          trailing: Text(
            'EXPENSES / INCOME',
            style: TextStyle(
              color: palette.muted,
              fontSize: 8.5,
              letterSpacing: 1.1,
            ),
          ),
        ),
        WalletSurface(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: Column(
            children: [
              WalletTrendChart(
                expenses: trend.map((entry) => entry.expense).toList(),
                incomes: trend.map((entry) => entry.income).toList(),
                labels: trend
                    .map(
                      (entry) => walletMonthLabel(
                        entry.month,
                        short: true,
                      ).split(' ').first,
                    )
                    .toList(),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _legendDot(palette.coral, 'Expenses', spent),
                  const SizedBox(width: 16),
                  _legendDot(palette.sage, 'Income', income),
                ],
              ),
            ],
          ),
        ),
        WalletSectionLabel(
          'Where the money went',
          trailing: TextButton(
            onPressed: () => setState(() => _tab = 4),
            child: const Text('Insights'),
          ),
        ),
        if (sortedCategories.isEmpty)
          WalletSurface(
            child: Text(
              'No spending recorded for ${walletMonthLabel(_month)}. '
              'Your category breakdown appears as soon as you add an expense.',
              style: TextStyle(
                color: palette.muted,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          )
        else
          WalletSurface(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Column(
              children: [
                for (final entry in sortedCategories.take(6))
                  _categoryRow(palette, entry.key, entry.value, spent),
              ],
            ),
          ),
        WalletSectionLabel('Outstanding'),
        _balancesCard(palette, owed, iOwe, balances),
        WalletSectionLabel(
          'Recent activity',
          trailing: recent.isEmpty
              ? null
              : TextButton(
                  onPressed: () => setState(() => _tab = 1),
                  child: const Text('See all'),
                ),
        ),
        if (recent.isEmpty)
          WalletSurface(
            child: Text(
              'Nothing here yet. Your latest entries will appear in this feed.',
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
          )
        else
          for (final transaction in recent.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _transactionRow(palette, transaction),
            ),
      ],
    );
  }

  Widget _heroCard(
    WalletPalette palette, {
    required int spent,
    required int income,
    required WalletBudget? budget,
    required int effective,
    required int remaining,
    required int safe,
    required int days,
    required bool isCurrentMonth,
  }) {
    final progress = effective <= 0 ? 0.0 : (spent / effective).clamp(0.0, 1.0);
    final status = WalletAccounting.budgetStatus(
      spentMinor: spent,
      amountMinor: effective,
      thresholdPercent: budget?.thresholdPercent ?? 80,
    );
    final statusColor = palette.statusColor(status);
    return WalletSurface(
      accent: palette.indigo,
      highlight: true,
      padding: const EdgeInsets.fromLTRB(18, 16, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isCurrentMonth
                          ? 'SPENT THIS MONTH'
                          : 'SPENT IN ${walletMonthLabel(_month).toUpperCase()}',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      Money.format(spent),
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 34,
                        height: 1,
                        fontWeight: FontWeight.w300,
                        letterSpacing: -1.6,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      budget == null
                          ? 'No monthly budget set'
                          : '${budget.name} · ${Money.format(effective)}',
                      style: TextStyle(color: palette.muted, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              WalletRing(
                progress: progress,
                color: statusColor,
                size: 74,
                stroke: 7,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      effective <= 0
                          ? '—'
                          : '${Money.percent(spent, effective)}%',
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'used',
                      style: TextStyle(color: palette.muted, fontSize: 8),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: WalletStat(
                  label: 'Income',
                  value: Money.format(income),
                  accent: palette.sage,
                  icon: Icons.north_east_rounded,
                ),
              ),
              Container(width: 1, height: 34, color: palette.line),
              const SizedBox(width: 14),
              Expanded(
                child: WalletStat(
                  label: 'Remaining',
                  value: budget == null ? '—' : Money.format(remaining),
                  accent: remaining < 0 ? palette.coral : palette.ink,
                  icon: Icons.account_balance_wallet_outlined,
                ),
              ),
              Container(width: 1, height: 34, color: palette.line),
              const SizedBox(width: 14),
              Expanded(
                child: WalletStat(
                  label: 'Safe / day',
                  value: budget == null ? '—' : Money.format(safe),
                  accent: budget == null ? palette.muted : palette.amber,
                  icon: Icons.shield_outlined,
                  caption: budget == null ? null : '$days days left',
                ),
              ),
            ],
          ),
          if (budget == null)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => _openBudgetEditor(),
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.indigo,
                    foregroundColor: const Color(0xFF12131F),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Set a monthly budget'),
                ),
              ),
            ),
          if (budget != null && status == 'warning')
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'You are approaching this budget. ${Money.percent(spent, effective)}% used.',
                style: TextStyle(color: palette.amber, fontSize: 11),
              ),
            ),
          if (budget != null && status == 'over')
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Budget exceeded by ${Money.format(-remaining)}.',
                style: TextStyle(color: palette.coral, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String label, int value) {
    final palette = WalletPalette.of(context);
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          '$label ${Money.formatWhole(value)}',
          style: TextStyle(color: palette.muted, fontSize: 9.5),
        ),
      ],
    );
  }

  Widget _onboardingCard(WalletPalette palette) {
    return WalletSurface(
      accent: palette.sage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: palette.sage, size: 19),
              const SizedBox(width: 8),
              Text(
                'Start your ledger',
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Record one expense to see real totals, safe-to-spend and category '
            'insights. Nothing is pre-filled or estimated.',
            style: TextStyle(
              color: palette.muted,
              fontSize: 11.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: () => _openTransaction(quick: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.indigo,
                    foregroundColor: const Color(0xFF12131F),
                  ),
                  child: const Text('Add expense'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() => _tab = 2),
                  child: const Text('Plan a budget'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _categoryRow(
    WalletPalette palette,
    String categoryId,
    int amount,
    int total,
  ) {
    final category = _service.state.category(categoryId);
    final color = category == null ? palette.muted : Color(category.color);
    final fraction = total == 0 ? 0.0 : amount / total;
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                walletCategoryIcon(category?.icon ?? 'category'),
                size: 15,
                color: color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  category?.name ?? 'Uncategorised',
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                Money.format(amount),
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 34,
                child: Text(
                  '${(fraction * 100).round()}%',
                  textAlign: TextAlign.right,
                  style: TextStyle(color: palette.muted, fontSize: 9.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          WalletBar(progress: fraction, color: color, height: 5),
        ],
      ),
    );
  }

  Widget _balancesCard(
    WalletPalette palette,
    int owed,
    int iOwe,
    Map<String, WalletBalance> balances,
  ) {
    final rows =
        balances.values.where((balance) => balance.netMinor != 0).toList()
          ..sort((a, b) => b.netMinor.abs().compareTo(a.netMinor.abs()));
    if (rows.isEmpty) {
      return WalletSurface(
        onTap: () => setState(() => _tab = 3),
        child: Row(
          children: [
            Icon(Icons.handshake_outlined, color: palette.muted, size: 19),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                'No shared balances. Split a dinner or start a tab in Shared.',
                style: TextStyle(color: palette.muted, fontSize: 11.5),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: palette.muted, size: 18),
          ],
        ),
      );
    }
    return WalletSurface(
      onTap: () => setState(() => _tab = 3),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: WalletStat(
                  label: 'Owed to you',
                  value: Money.format(owed),
                  accent: palette.sage,
                  icon: Icons.south_west_rounded,
                ),
              ),
              Expanded(
                child: WalletStat(
                  label: 'You owe',
                  value: Money.format(iOwe),
                  accent: palette.amber,
                  icon: Icons.north_east_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final balance in rows.take(3))
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _service.state.displayName(balance.participantId),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.ink, fontSize: 11.5),
                    ),
                  ),
                  Text(
                    Money.format(balance.netMinor, sign: true),
                    style: TextStyle(
                      color: balance.owesMe ? palette.sage : palette.amber,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _transactionRow(WalletPalette palette, WalletTransaction transaction) {
    final category = _service.state.category(transaction.categoryId);
    final color = transaction.isIncome
        ? palette.sage
        : transaction.isTransfer
        ? palette.blue
        : palette.coral;
    return WalletSurface(
      onTap: () => _showTransactionDetail(transaction),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (category == null ? palette.muted : Color(category.color))
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              walletCategoryIcon(category?.icon ?? 'category'),
              size: 17,
              color: category == null ? palette.muted : Color(category.color),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  transaction.merchant.isEmpty
                      ? (category?.name ?? 'Transaction')
                      : transaction.merchant,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${transaction.paymentMethod} · ${walletTimestamp(transaction.occurredAt)}',
                  style: TextStyle(color: palette.muted, fontSize: 9.5),
                ),
              ],
            ),
          ),
          Text(
            '${transaction.isIncome ? '+' : '−'}${Money.format(transaction.amountMinor, currency: transaction.currency)}',
            style: TextStyle(
              color: color,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  // --- transactions ------------------------------------------------------

  List<WalletTransaction> get _filteredTransactions {
    final query = _search.text.trim().toLowerCase();
    final start = _monthOnly
        ? WalletAccounting.monthStart(_month).millisecondsSinceEpoch
        : null;
    final end = _monthOnly
        ? WalletAccounting.monthEnd(_month).millisecondsSinceEpoch
        : null;
    final items = _service.state.transactions.where((transaction) {
      if (_types.isNotEmpty && !_types.contains(transaction.type)) return false;
      if (_payments.isNotEmpty &&
          !_payments.contains(transaction.paymentMethod)) {
        return false;
      }
      if (_categoryFilter != null &&
          transaction.categoryId != _categoryFilter) {
        return false;
      }
      if (_monthOnly &&
          (transaction.occurredAt < start! || transaction.occurredAt > end!)) {
        return false;
      }
      if (query.isEmpty) return true;
      final category =
          _service.state.category(transaction.categoryId)?.name ?? '';
      return transaction.merchant.toLowerCase().contains(query) ||
          transaction.notes.toLowerCase().contains(query) ||
          category.toLowerCase().contains(query) ||
          transaction.paymentMethod.toLowerCase().contains(query);
    }).toList();
    items.sort((a, b) {
      switch (_sort) {
        case 'oldest':
          return a.occurredAt.compareTo(b.occurredAt);
        case 'highest':
          return b.amountMinor.compareTo(a.amountMinor);
        case 'lowest':
          return a.amountMinor.compareTo(b.amountMinor);
        default:
          return b.occurredAt.compareTo(a.occurredAt);
      }
    });
    return items;
  }

  Widget _transactionsTab(WalletPalette palette) {
    final items = _filteredTransactions;
    final spent = WalletAccounting.expenseTotal(items);
    final income = WalletAccounting.incomeTotal(items);
    final groups = <String, List<WalletTransaction>>{};
    for (final transaction in items) {
      final date = DateTime.fromMillisecondsSinceEpoch(transaction.occurredAt);
      final key = '${date.year}-${date.month}-${date.day}';
      groups.putIfAbsent(key, () => []).add(transaction);
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: palette.line),
                  ),
                  child: TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(color: palette.ink, fontSize: 12.5),
                    decoration: InputDecoration(
                      hintText: 'Search merchant, note, category',
                      hintStyle: TextStyle(color: palette.muted, fontSize: 12),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: palette.muted,
                      ),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () {
                                _search.clear();
                                setState(() {});
                              },
                              icon: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: palette.muted,
                              ),
                            ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _filterButton(palette),
            ],
          ),
        ),
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            children: [
              for (final option in const [
                ('expense', 'Expenses'),
                ('income', 'Income'),
                ('transfer', 'Transfers'),
              ]) ...[
                WalletPill(
                  label: option.$2,
                  selected: _types.contains(option.$1),
                  onTap: () => setState(() {
                    if (!_types.add(option.$1)) _types.remove(option.$1);
                  }),
                ),
                const SizedBox(width: 6),
              ],
              WalletPill(
                label: '${walletMonthLabel(_month, short: true)} only',
                icon: Icons.calendar_month_rounded,
                selected: _monthOnly,
                onTap: () => setState(() => _monthOnly = !_monthOnly),
              ),
              const SizedBox(width: 6),
              WalletPill(
                label: _sortLabel(),
                icon: Icons.swap_vert_rounded,
                selected: _sort != 'newest',
                onTap: _showSortMenu,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
          child: Row(
            children: [
              Text(
                '${items.length} entries',
                style: TextStyle(color: palette.muted, fontSize: 10.5),
              ),
              const Spacer(),
              Text(
                '−${Money.format(spent)}  ·  +${Money.format(income)}',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 10.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? _emptyTransactions(palette)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 90),
                  children: [
                    for (final entry in groups.entries) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 6),
                        child: Text(
                          walletTimestamp(
                            DateTime.parse(entry.key).millisecondsSinceEpoch,
                          ),
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      for (final transaction in entry.value)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: _transactionRow(palette, transaction),
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  String _sortLabel() => switch (_sort) {
    'oldest' => 'Oldest first',
    'highest' => 'Highest amount',
    'lowest' => 'Lowest amount',
    _ => 'Newest first',
  };

  void _showSortMenu() {
    final palette = WalletPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in const [
              ('newest', 'Newest first'),
              ('oldest', 'Oldest first'),
              ('highest', 'Highest amount'),
              ('lowest', 'Lowest amount'),
            ])
              ListTile(
                title: Text(
                  option.$2,
                  style: TextStyle(color: palette.ink, fontSize: 13),
                ),
                trailing: _sort == option.$1
                    ? Icon(Icons.check_rounded, color: palette.indigo, size: 18)
                    : null,
                onTap: () {
                  setState(() => _sort = option.$1);
                  Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _filterButton(WalletPalette palette) {
    final active = _categoryFilter != null || _payments.isNotEmpty;
    return Material(
      color: active ? palette.indigo.withValues(alpha: 0.16) : palette.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _showFilterSheet,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Icon(
            Icons.tune_rounded,
            size: 18,
            color: active ? palette.indigo : palette.muted,
          ),
        ),
      ),
    );
  }

  void _showFilterSheet() {
    final palette = WalletPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final categories = _service.state.categories;
          final payments = _service.paymentMethods.toList();
          return Container(
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 26),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Filters',
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _categoryFilter = null;
                            _payments.clear();
                            _types.clear();
                            _monthOnly = false;
                          });
                          setSheetState(() {});
                        },
                        child: const Text('Reset'),
                      ),
                    ],
                  ),
                  WalletSectionLabel('Category', top: 6),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (final category in categories)
                        WalletPill(
                          label: category.name,
                          color: Color(category.color),
                          selected: _categoryFilter == category.id,
                          onTap: () {
                            setState(() {
                              _categoryFilter = _categoryFilter == category.id
                                  ? null
                                  : category.id;
                            });
                            setSheetState(() {});
                          },
                        ),
                    ],
                  ),
                  WalletSectionLabel('Payment method', top: 16),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (final method in payments)
                        WalletPill(
                          label: method,
                          selected: _payments.contains(method),
                          onTap: () {
                            setState(() {
                              if (!_payments.add(method)) {
                                _payments.remove(method);
                              }
                            });
                            setSheetState(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.indigo,
                        foregroundColor: const Color(0xFF12131F),
                      ),
                      child: const Text('Apply filters'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _emptyTransactions(WalletPalette palette) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.receipt_long_rounded, size: 42, color: palette.indigo),
            const SizedBox(height: 10),
            Text(
              'No matching entries',
              style: TextStyle(
                color: palette.ink,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              'Try clearing filters or record your first expense.',
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.muted, fontSize: 11.5),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => _openTransaction(quick: true),
              style: FilledButton.styleFrom(
                backgroundColor: palette.indigo,
                foregroundColor: const Color(0xFF12131F),
              ),
              child: const Text('Add expense'),
            ),
          ],
        ),
      ),
    );
  }

  // --- budgets -----------------------------------------------------------

  Widget _budgetsTab(WalletPalette palette) {
    final now = DateTime.now();
    final budget = WalletAccounting.monthlyBudgetFor(
      _service.state.budgets,
      now,
    );
    final monthStart = WalletAccounting.monthStart(now).millisecondsSinceEpoch;
    final monthEnd = WalletAccounting.monthEnd(now).millisecondsSinceEpoch;
    final spent = WalletAccounting.expenseTotal(
      WalletAccounting.inPeriod(
        _service.state.transactions,
        monthStart,
        monthEnd,
        type: 'expense',
      ),
    );
    final effective = budget == null
        ? 0
        : WalletAccounting.effectiveBudgetAmount(
            budget,
            _service.state.transactions,
            now,
          );
    final remaining = budget == null ? 0 : effective - spent;
    final days = WalletAccounting.remainingDays(monthEnd, now);
    final safe = budget == null
        ? 0
        : WalletAccounting.safeToSpendPerDay(remaining, days);
    final elapsed = WalletAccounting.elapsedDays(monthStart, now);
    final totalDays = DateTime(now.year, now.month + 1, 0).day;
    final projected = WalletAccounting.projectedSpend(
      spent,
      elapsed,
      totalDays,
    );
    final previousMonth = DateTime(now.year, now.month - 1);
    final previousBudget = WalletAccounting.monthlyBudgetFor(
      _service.state.budgets,
      previousMonth,
    );
    final previousSpent = WalletAccounting.expenseTotal(
      WalletAccounting.inPeriod(
        _service.state.transactions,
        WalletAccounting.monthStart(previousMonth).millisecondsSinceEpoch,
        WalletAccounting.monthEnd(previousMonth).millisecondsSinceEpoch,
        type: 'expense',
      ),
    );
    final categoryBudgets = WalletAccounting.categoryBudgetsFor(
      _service.state.budgets,
      now,
    );
    final otherBudgets = _service.state.budgets
        .where((entry) => entry.scope == 'weekly' || entry.scope == 'custom')
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
      children: [
        WalletSurface(
          accent: palette.sage,
          highlight: true,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    walletMonthLabel(now).toUpperCase(),
                    style: TextStyle(
                      color: palette.muted,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const Spacer(),
                  WalletPill(
                    label: budget == null ? 'NO BUDGET' : budget.name,
                    color: palette.sage,
                    filled: true,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    budget == null ? '—' : Money.format(remaining),
                    style: TextStyle(
                      color: remaining < 0 ? palette.coral : palette.ink,
                      fontSize: 30,
                      height: 1,
                      fontWeight: FontWeight.w300,
                      letterSpacing: -1.2,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      'remaining',
                      style: TextStyle(color: palette.muted, fontSize: 10.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (budget != null) ...[
                WalletBar(
                  progress: effective <= 0 ? 0 : spent / effective,
                  color: remaining < 0 ? palette.coral : palette.sage,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      '${Money.format(spent)} spent',
                      style: TextStyle(color: palette.muted, fontSize: 10.5),
                    ),
                    const Spacer(),
                    Text(
                      'of ${Money.format(effective)}',
                      style: TextStyle(color: palette.muted, fontSize: 10.5),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: WalletStat(
                      label: 'Safe / day',
                      value: budget == null ? '—' : Money.format(safe),
                      accent: palette.amber,
                      caption: '$days days left',
                    ),
                  ),
                  Expanded(
                    child: WalletStat(
                      label: 'Projected',
                      value: budget == null ? '—' : Money.format(projected),
                      accent: budget != null && projected > effective
                          ? palette.coral
                          : palette.ink,
                      caption: 'by month end',
                    ),
                  ),
                  Expanded(
                    child: WalletStat(
                      label: 'vs last month',
                      value: previousSpent == 0
                          ? '—'
                          : '${spent >= previousSpent ? '+' : '−'}${Money.format((spent - previousSpent).abs())}',
                      accent: spent > previousSpent
                          ? palette.amber
                          : palette.sage,
                      caption: previousBudget == null
                          ? 'no prior budget'
                          : 'prior budget set',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _openBudgetEditor(budget: budget),
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.indigo,
                        foregroundColor: const Color(0xFF12131F),
                      ),
                      icon: const Icon(Icons.edit_rounded, size: 16),
                      label: Text(
                        budget == null ? 'Set monthly budget' : 'Edit budget',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Safe-to-spend is an estimate from your remaining budget and days left, '
                'not a bank balance.',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 9,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        WalletSectionLabel(
          'Category budgets',
          trailing: TextButton(
            onPressed: () => _openCategoryBudget(),
            child: const Text('Add'),
          ),
        ),
        if (categoryBudgets.isEmpty)
          WalletSurface(
            onTap: _openCategoryBudget,
            child: Text(
              'Add a category budget to watch groceries, dining or transport separately.',
              style: TextStyle(
                color: palette.muted,
                fontSize: 11.5,
                height: 1.4,
              ),
            ),
          )
        else
          for (final entry in categoryBudgets)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: _categoryBudgetCard(palette, entry),
            ),
        if (otherBudgets.isNotEmpty) ...[
          const WalletSectionLabel('Other periods'),
          for (final entry in otherBudgets)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: _categoryBudgetCard(palette, entry),
            ),
        ],
        WalletSectionLabel(
          'Budgets on other periods',
          trailing: TextButton(
            onPressed: () => _openBudgetEditor(),
            child: const Text('New'),
          ),
        ),
        Text(
          'Weekly and custom-range budgets are available from New. '
          'Carry-forward adds an underspend only once per period.',
          style: TextStyle(color: palette.muted, fontSize: 10.5, height: 1.4),
        ),
      ],
    );
  }

  Future<void> _openCategoryBudget() async {
    final palette = WalletPalette.of(context);
    final categories = _service.state.categories
        .where((category) => category.kind == 'expense')
        .toList();
    final category = await showModalBottomSheet<WalletCategory>(
      context: context,
      backgroundColor: palette.surface,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
              child: Text(
                'Which category?',
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final item in categories)
              ListTile(
                leading: Icon(
                  walletCategoryIcon(item.icon),
                  color: Color(item.color),
                  size: 20,
                ),
                title: Text(item.name, style: TextStyle(color: palette.ink)),
                onTap: () => Navigator.pop(context, item),
              ),
          ],
        ),
      ),
    );
    if (category == null || !mounted) return;
    final budget = await showWalletBudgetEditor(
      context,
      budget: WalletBudget(
        id: '',
        name: '${category.name} budget',
        scope: 'category',
        categoryId: category.id,
        amountMinor: 0,
        startAt: WalletAccounting.monthStart(
          DateTime.now(),
        ).millisecondsSinceEpoch,
        endAt: WalletAccounting.monthEnd(DateTime.now()).millisecondsSinceEpoch,
      ),
    );
    if (budget != null) await _service.saveBudget(budget);
  }

  Widget _categoryBudgetCard(WalletPalette palette, WalletBudget budget) {
    final spent = WalletAccounting.budgetSpent(
      budget,
      _service.state.transactions,
    );
    final remaining = budget.amountMinor - spent;
    final category = _service.state.category(budget.categoryId);
    final color = category == null ? palette.indigo : Color(category.color);
    final status = WalletAccounting.budgetStatus(
      spentMinor: spent,
      amountMinor: budget.amountMinor,
      thresholdPercent: budget.thresholdPercent,
    );
    return WalletSurface(
      accent: color,
      padding: const EdgeInsets.fromLTRB(13, 12, 6, 12),
      onTap: () => _openBudgetEditor(budget: budget),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              walletCategoryIcon(category?.icon ?? 'category'),
              size: 17,
              color: color,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        budget.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${Money.format(spent)} / ${Money.format(budget.amountMinor)}',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 10,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                WalletBar(
                  progress: budget.amountMinor == 0
                      ? 0
                      : spent / budget.amountMinor,
                  color: palette.statusColor(status),
                  height: 5,
                ),
                const SizedBox(height: 4),
                Text(
                  status == 'over'
                      ? 'Over by ${Money.format(-remaining)}'
                      : '${Money.format(remaining)} left',
                  style: TextStyle(
                    color: palette.statusColor(status),
                    fontSize: 9.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- shared ------------------------------------------------------------

  Widget _sharedTab(WalletPalette palette) {
    final balances = WalletAccounting.allFriendBalances(_service.state);
    final owed = WalletAccounting.totalOwedToMe(balances);
    final iOwe = WalletAccounting.totalIOwe(balances);
    final friends = _service.state.friends
        .where((friend) => !friend.archived)
        .toList();
    final groups = _service.state.groups
        .where((group) => !group.archived)
        .toList();
    final tabs = _service.state.tabs.where((tab) => !tab.closed).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
      children: [
        WalletSurface(
          accent: palette.indigo,
          highlight: true,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: WalletStat(
                      label: 'Owed to you',
                      value: Money.format(owed),
                      accent: palette.sage,
                      icon: Icons.south_west_rounded,
                      caption:
                          '${balances.values.where((b) => b.owesMe).length} friends',
                    ),
                  ),
                  Container(width: 1, height: 40, color: palette.line),
                  const SizedBox(width: 14),
                  Expanded(
                    child: WalletStat(
                      label: 'You owe',
                      value: Money.format(iOwe),
                      accent: palette.amber,
                      icon: Icons.north_east_rounded,
                      caption:
                          '${balances.values.where((b) => b.iOwe).length} friends',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _openSharedExpenseEditor(),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Shared expense'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _openFriendEditor,
                      icon: const Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 16,
                      ),
                      label: const Text('Friend'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        WalletSectionLabel(
          'Friends',
          trailing: TextButton(
            onPressed: _openFriendEditor,
            child: const Text('Add'),
          ),
        ),
        if (friends.isEmpty)
          WalletSurface(
            child: Text(
              'Add a friend to split an expense. Balances appear here and settle '
              'through the same records used by the widgets.',
              style: TextStyle(
                color: palette.muted,
                fontSize: 11.5,
                height: 1.4,
              ),
            ),
          )
        else
          for (final friend in friends)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _friendRow(palette, friend, balances[friend.id]),
            ),
        WalletSectionLabel(
          'Groups & trips',
          trailing: TextButton(
            onPressed: () => _openGroupEditor(),
            child: const Text('New'),
          ),
        ),
        if (groups.isEmpty)
          WalletSurface(
            child: Text(
              'Create a group for flatmates, a trip or a shared subscription. '
              'Net balances stay intact when suggestions are optimised.',
              style: TextStyle(
                color: palette.muted,
                fontSize: 11.5,
                height: 1.4,
              ),
            ),
          )
        else
          for (final group in groups)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _groupRow(palette, group),
            ),
        WalletSectionLabel(
          'Running tabs',
          trailing: TextButton(
            onPressed: () => _openTabEditor(),
            child: const Text('New'),
          ),
        ),
        if (tabs.isEmpty)
          WalletSurface(
            child: Text(
              'Tabs track ongoing shared costs like coffee, petrol or groceries. '
              'Every repayment stays in the ledger.',
              style: TextStyle(
                color: palette.muted,
                fontSize: 11.5,
                height: 1.4,
              ),
            ),
          )
        else
          for (final tab in tabs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _tabRow(palette, tab),
            ),
      ],
    );
  }

  Widget _friendRow(
    WalletPalette palette,
    WalletFriend friend,
    WalletBalance? balance,
  ) {
    final net = balance?.netMinor ?? 0;
    final color = net == 0
        ? palette.muted
        : (net > 0 ? palette.sage : palette.amber);
    return WalletSurface(
      onTap: () => _showFriendDetail(friend),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      child: Row(
        children: [
          _avatar(palette, friend.name, palette.violet),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  friend.name,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  net == 0
                      ? 'Settled up'
                      : net > 0
                      ? 'Owes you'
                      : 'You owe',
                  style: TextStyle(color: palette.muted, fontSize: 9.5),
                ),
              ],
            ),
          ),
          Text(
            Money.format(net.abs()),
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 17, color: palette.muted),
        ],
      ),
    );
  }

  Widget _groupRow(WalletPalette palette, WalletGroup group) {
    final nets = WalletAccounting.groupBalances(_service.state, group.id);
    final net = nets['me'] ?? 0;
    final color = net == 0
        ? palette.muted
        : (net > 0 ? palette.sage : palette.amber);
    final expenseCount = _service.state.sharedExpenses
        .where((e) => e.groupId == group.id)
        .length;
    return WalletSurface(
      onTap: () => _showGroupDetail(group),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.amber.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.groups_rounded, size: 18, color: palette.amber),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group.name,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${group.purpose} · ${group.participantIds.length + 1} people · $expenseCount expenses',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.muted, fontSize: 9.5),
                ),
              ],
            ),
          ),
          Text(
            Money.format(net, sign: true),
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 17, color: palette.muted),
        ],
      ),
    );
  }

  Widget _tabRow(WalletPalette palette, WalletTab tab) {
    final balance = tab.balanceMinor;
    final counterparty = tab.groupId.isNotEmpty
        ? (_service.state.group(tab.groupId)?.name ?? 'Group')
        : (_service.state.friend(tab.friendId)?.name ?? 'Friend');
    final color = balance == 0
        ? palette.muted
        : (balance > 0 ? palette.sage : palette.amber);
    return WalletSurface(
      onTap: () => _openTab(tab.id),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.violet.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.receipt_rounded, size: 18, color: palette.violet),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tab.name,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '$counterparty · ${tab.entries.length} entries',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.muted, fontSize: 9.5),
                ),
              ],
            ),
          ),
          Text(
            Money.format(balance.abs()),
            style: TextStyle(
              color: color,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 17, color: palette.muted),
        ],
      ),
    );
  }

  Widget _avatar(WalletPalette palette, String name, Color color) {
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        shape: BoxShape.circle,
      ),
      child: Text(
        initial,
        style: TextStyle(
          color: color,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Future<void> _showFriendDetail(WalletFriend friend) async {
    final palette = WalletPalette.of(context);
    final balance = WalletAccounting.friendBalance(_service.state, friend.id);
    final shared =
        _service.state.sharedExpenses
            .where(
              (expense) =>
                  !expense.settled &&
                  expense.participantIds.contains(friend.id) &&
                  (expense.paidBy == 'me' || expense.paidBy == friend.id),
            )
            .toList()
          ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    final settlements =
        _service.state.settlements
            .where((entry) => entry.from == friend.id || entry.to == friend.id)
            .toList()
          ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: MediaQuery.sizeOf(context).height * 0.86,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                _avatar(palette, friend.name, palette.violet),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        friend.name,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (friend.contact.isNotEmpty)
                        Text(
                          friend.contact,
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 10.5,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () async {
                    Navigator.pop(context);
                    await _openFriendEditor(friend: friend);
                  },
                  icon: Icon(
                    Icons.edit_outlined,
                    color: palette.muted,
                    size: 19,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: WalletStat(
                    label: 'Shared',
                    value: Money.format(balance.sharedMinor, sign: true),
                    accent: palette.ink,
                  ),
                ),
                Expanded(
                  child: WalletStat(
                    label: 'Tabs',
                    value: Money.format(balance.tabsMinor, sign: true),
                    accent: palette.ink,
                  ),
                ),
                Expanded(
                  child: WalletStat(
                    label: 'Net',
                    value: Money.format(balance.netMinor, sign: true),
                    accent: balance.netMinor >= 0
                        ? palette.sage
                        : palette.amber,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      _openSharedExpenseEditor();
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.indigo,
                      foregroundColor: const Color(0xFF12131F),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Shared expense'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      _recordRepayment(friend);
                    },
                    icon: const Icon(Icons.payments_outlined, size: 16),
                    label: const Text('Repayment'),
                  ),
                ),
              ],
            ),
            WalletSectionLabel('Recent shared expenses'),
            if (shared.isEmpty)
              Text(
                'No unsettled shared expenses.',
                style: TextStyle(color: palette.muted, fontSize: 11.5),
              )
            else
              for (final expense in shared.take(8))
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          expense.description,
                          style: TextStyle(color: palette.ink, fontSize: 11.5),
                        ),
                      ),
                      Text(
                        expense.paidBy == 'me'
                            ? '${friend.name} owes ${Money.format(expense.shareFor(friend.id))}'
                            : 'You owe ${Money.format(expense.shareFor('me'))}',
                        style: TextStyle(color: palette.muted, fontSize: 9.5),
                      ),
                    ],
                  ),
                ),
            WalletSectionLabel('Tabs'),
            if (balance.tabs.isEmpty)
              Text(
                'No tabs with ${friend.name}.',
                style: TextStyle(color: palette.muted, fontSize: 11.5),
              )
            else
              for (final tab in balance.tabs)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    tab.name,
                    style: TextStyle(color: palette.ink, fontSize: 12.5),
                  ),
                  subtitle: Text(
                    tab.closed ? 'Closed' : 'Open',
                    style: TextStyle(color: palette.muted, fontSize: 9.5),
                  ),
                  trailing: Text(
                    Money.format(tab.balanceMinor.abs()),
                    style: TextStyle(
                      color: tab.balanceMinor >= 0
                          ? palette.sage
                          : palette.amber,
                      fontSize: 11.5,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    _openTab(tab.id);
                  },
                ),
            WalletSectionLabel('Settlement history'),
            if (settlements.isEmpty)
              Text(
                'No settlements recorded.',
                style: TextStyle(color: palette.muted, fontSize: 11.5),
              )
            else
              for (final entry in settlements.take(6))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          entry.from == 'me'
                              ? 'You paid ${friend.name}'
                              : '${friend.name} paid you',
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                      Text(
                        Money.format(entry.amountMinor),
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 10.5,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        walletTimestamp(entry.occurredAt),
                        style: TextStyle(color: palette.muted, fontSize: 9),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _showGroupDetail(WalletGroup group) async {
    final palette = WalletPalette.of(context);
    final nets = WalletAccounting.groupBalances(_service.state, group.id);
    final suggestions = WalletAccounting.optimiseSettlements(nets);
    final expenses =
        _service.state.sharedExpenses
            .where((expense) => expense.groupId == group.id)
            .toList()
          ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: MediaQuery.sizeOf(context).height * 0.88,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.name,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${group.purpose} · ${group.participantIds.length + 1} people',
                        style: TextStyle(color: palette.muted, fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () async {
                    Navigator.pop(context);
                    await _openGroupEditor(group: group);
                  },
                  icon: Icon(
                    Icons.edit_outlined,
                    color: palette.muted,
                    size: 19,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      _openSharedExpenseEditor(groupId: group.id);
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.indigo,
                      foregroundColor: const Color(0xFF12131F),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add expense'),
                  ),
                ),
              ],
            ),
            WalletSectionLabel('Balances'),
            for (final entry in nets.entries)
              if (entry.key != 'me' || entry.value != 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _service.state.displayName(entry.key),
                          style: TextStyle(color: palette.ink, fontSize: 12),
                        ),
                      ),
                      Text(
                        entry.value == 0
                            ? 'Settled'
                            : Money.format(entry.value, sign: true),
                        style: TextStyle(
                          color: entry.value == 0
                              ? palette.muted
                              : entry.value > 0
                              ? palette.sage
                              : palette.amber,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            WalletSectionLabel(
              'Settle up',
              trailing: Text(
                'Net balances preserved',
                style: TextStyle(color: palette.muted, fontSize: 8.5),
              ),
            ),
            if (suggestions.isEmpty)
              Text(
                'Everyone is settled.',
                style: TextStyle(color: palette.muted, fontSize: 11.5),
              )
            else
              for (final transfer in suggestions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: WalletSurface(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_service.state.displayName(transfer.from)} → '
                            '${_service.state.displayName(transfer.to)}',
                            style: TextStyle(
                              color: palette.ink,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        Text(
                          Money.format(transfer.amountMinor),
                          style: TextStyle(
                            color: palette.sage,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 6),
                        TextButton(
                          onPressed: () async {
                            await _service.recordSettlement(
                              from: transfer.from,
                              to: transfer.to,
                              amountMinor: transfer.amountMinor,
                              groupId: group.id,
                              note: 'Settlement for ${group.name}',
                            );
                            if (context.mounted) Navigator.pop(context);
                          },
                          child: const Text('Record'),
                        ),
                      ],
                    ),
                  ),
                ),
            WalletSectionLabel('Shared expenses'),
            if (expenses.isEmpty)
              Text(
                'No group expenses yet.',
                style: TextStyle(color: palette.muted, fontSize: 11.5),
              )
            else
              for (final expense in expenses.take(10))
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              expense.description,
                              style: TextStyle(
                                color: palette.ink,
                                fontSize: 11.5,
                              ),
                            ),
                            Text(
                              'Paid by ${_service.state.displayName(expense.paidBy)} · '
                              '${walletTimestamp(expense.occurredAt)}',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 9,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        Money.format(expense.totalMinor),
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 11.5,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _recordRepayment(WalletFriend friend) async {
    final palette = WalletPalette.of(context);
    final amount = TextEditingController();
    var theyPaidMe = true;
    final made = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          backgroundColor: palette.surface,
          title: Text(
            'Record repayment',
            style: TextStyle(color: palette.ink, fontSize: 17),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  WalletPill(
                    label: '${friend.name} paid me',
                    selected: theyPaidMe,
                    onTap: () => setState(() => theyPaidMe = true),
                  ),
                  WalletPill(
                    label: 'I paid ${friend.name}',
                    selected: !theyPaidMe,
                    onTap: () => setState(() => theyPaidMe = false),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                style: TextStyle(color: palette.ink),
                decoration: const InputDecoration(labelText: 'Amount'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel', style: TextStyle(color: palette.muted)),
            ),
            TextButton(
              onPressed: () {
                final minor = Money.parseMinor(amount.text);
                if (minor == null || minor <= 0) return;
                Navigator.pop(context, true);
              },
              child: const Text('Record'),
            ),
          ],
        ),
      ),
    );
    if (made == true) {
      final minor = Money.parseMinor(amount.text) ?? 0;
      final from = theyPaidMe ? friend.id : 'me';
      final to = theyPaidMe ? 'me' : friend.id;
      await _service.recordSettlement(
        from: from,
        to: to,
        amountMinor: minor,
        note: 'Manual repayment',
      );
      _snack('Repayment recorded. It is not income.');
    }
    amount.dispose();
  }

  // --- insights ----------------------------------------------------------

  Widget _insightsTab(WalletPalette palette) {
    final start = WalletAccounting.monthStart(_month).millisecondsSinceEpoch;
    final end = WalletAccounting.monthEnd(_month).millisecondsSinceEpoch;
    final scoped = WalletAccounting.inPeriod(
      _service.state.transactions,
      start,
      end,
    );
    final spent = WalletAccounting.expenseTotal(scoped);
    final income = WalletAccounting.incomeTotal(scoped);
    final average = WalletAccounting.averageDailySpend(
      _service.state.transactions,
      start,
      end,
    );
    final biggest = WalletAccounting.biggestExpenses(
      _service.state.transactions,
      start,
      end,
    );
    final categoryTotals = WalletAccounting.totalsByCategory(scoped);
    final sorted = categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final trend = WalletAccounting.monthlyTrend(
      _service.state.transactions,
      _month,
    );
    final budget = WalletAccounting.monthlyBudgetFor(
      _service.state.budgets,
      _month,
    );
    final budgetSpent = budget == null
        ? spent
        : WalletAccounting.budgetSpent(budget, _service.state.transactions);
    final savings = income - spent;
    final savingsRate = WalletAccounting.savingsRateBasisPoints(income, spent);
    final shared = WalletAccounting.sharedSpendInPeriod(
      _service.state,
      start,
      end,
    );
    final personal = (spent - shared).clamp(0, spent);
    final balances = WalletAccounting.allFriendBalances(_service.state);
    final owed = WalletAccounting.totalOwedToMe(balances);
    final iOwe = WalletAccounting.totalIOwe(balances);
    final daily = WalletAccounting.dailyExpenses(
      _service.state.transactions,
      start,
      end,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
      children: [
        WalletSurface(
          accent: palette.violet,
          highlight: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'MONTHLY REPORT · ${walletMonthLabel(_month).toUpperCase()}',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: WalletStat(
                      label: 'Expenses',
                      value: Money.format(spent),
                      accent: palette.coral,
                    ),
                  ),
                  Expanded(
                    child: WalletStat(
                      label: 'Income',
                      value: Money.format(income),
                      accent: palette.sage,
                    ),
                  ),
                  Expanded(
                    child: WalletStat(
                      label: 'Savings rate',
                      value: '${(savingsRate / 100).toStringAsFixed(1)}%',
                      accent: savingsRate >= 0 ? palette.sage : palette.coral,
                      caption: Money.format(savings, sign: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _exportReport,
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: const Text('Export monthly CSV'),
                ),
              ),
            ],
          ),
        ),
        WalletSectionLabel('Income vs expenses'),
        WalletSurface(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: Column(
            children: [
              WalletTrendChart(
                expenses: trend.map((entry) => entry.expense).toList(),
                incomes: trend.map((entry) => entry.income).toList(),
                labels: trend
                    .map(
                      (entry) => walletMonthLabel(
                        entry.month,
                        short: true,
                      ).split(' ').first,
                    )
                    .toList(),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _legendDot(palette.coral, 'Expenses', spent),
                  const SizedBox(width: 16),
                  _legendDot(palette.sage, 'Income', income),
                ],
              ),
            ],
          ),
        ),
        WalletSectionLabel('Spending calendar'),
        _calendarHeatmap(palette, daily),
        WalletSectionLabel('By category'),
        if (sorted.isEmpty)
          WalletSurface(
            child: Text(
              'No expenses in this month.',
              style: TextStyle(color: palette.muted, fontSize: 11.5),
            ),
          )
        else
          WalletSurface(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Column(
              children: [
                for (final entry in sorted)
                  _categoryRow(palette, entry.key, entry.value, spent),
              ],
            ),
          ),
        WalletSectionLabel('Key figures'),
        Row(
          children: [
            Expanded(
              child: _miniStat(
                palette,
                'Average / day',
                Money.format(average),
                Icons.timelapse_rounded,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _miniStat(
                palette,
                'Shared spend',
                Money.format(shared),
                Icons.people_alt_outlined,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _miniStat(
                palette,
                'Personal spend',
                Money.format(personal),
                Icons.person_outline_rounded,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _miniStat(
                palette,
                'Budget adherence',
                budget == null
                    ? 'No budget'
                    : '${Money.percent(budgetSpent, budget.amountMinor)}%',
                Icons.savings_outlined,
              ),
            ),
          ],
        ),
        WalletSectionLabel('Biggest transactions'),
        if (biggest.isEmpty)
          WalletSurface(
            child: Text(
              'No expenses this month.',
              style: TextStyle(color: palette.muted, fontSize: 11.5),
            ),
          )
        else
          for (final transaction in biggest)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _transactionRow(palette, transaction),
            ),
        WalletSectionLabel('Outstanding shared balances'),
        WalletSurface(
          child: Row(
            children: [
              Expanded(
                child: WalletStat(
                  label: 'Owed to you',
                  value: Money.format(owed),
                  accent: palette.sage,
                ),
              ),
              Expanded(
                child: WalletStat(
                  label: 'You owe',
                  value: Money.format(iOwe),
                  accent: palette.amber,
                ),
              ),
              Expanded(
                child: WalletStat(
                  label: 'Net',
                  value: Money.format(owed - iOwe, sign: true),
                  accent: owed >= iOwe ? palette.sage : palette.amber,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _miniStat(
    WalletPalette palette,
    String label,
    String value,
    IconData icon,
  ) {
    return WalletSurface(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Row(
        children: [
          Icon(icon, size: 16, color: palette.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(color: palette.muted, fontSize: 9),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _calendarHeatmap(WalletPalette palette, Map<int, int> daily) {
    final first = WalletAccounting.monthStart(_month);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = first.weekday - 1;
    final maxSpend = daily.values.isEmpty
        ? 1
        : daily.values.reduce((a, b) => a > b ? a : b);
    final cells = <Widget>[
      for (var index = 0; index < leading; index++) const SizedBox.shrink(),
      for (var day = 1; day <= daysInMonth; day++)
        _heatCell(
          palette,
          day,
          daily[DateTime(
                _month.year,
                _month.month,
                day,
              ).millisecondsSinceEpoch] ??
              0,
          maxSpend,
        ),
    ];
    return WalletSurface(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        children: [
          Row(
            children: [
              for (final label in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            children: cells,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                'Less',
                style: TextStyle(color: palette.muted, fontSize: 8.5),
              ),
              const SizedBox(width: 5),
              for (final alpha in const [0.06, 0.18, 0.34, 0.55, 0.85])
                Container(
                  width: 14,
                  height: 8,
                  margin: const EdgeInsets.only(right: 3),
                  decoration: BoxDecoration(
                    color: palette.coral.withValues(alpha: alpha),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              const SizedBox(width: 3),
              Text(
                'More',
                style: TextStyle(color: palette.muted, fontSize: 8.5),
              ),
              const Spacer(),
              Text(
                'Peak ${Money.formatWhole(maxSpend)}',
                style: TextStyle(color: palette.muted, fontSize: 8.5),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heatCell(WalletPalette palette, int day, int amount, int maxSpend) {
    final fraction = maxSpend <= 0 ? 0.0 : amount / maxSpend;
    final alpha = amount == 0
        ? 0.05
        : (0.15 + fraction * 0.75).clamp(0.15, 0.9);
    return Tooltip(
      message: amount == 0 ? 'No spending' : Money.format(amount),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: amount == 0
              ? palette.line.withValues(alpha: 0.4)
              : palette.coral.withValues(alpha: alpha),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          '$day',
          style: TextStyle(
            color: amount > 0 && alpha > 0.45
                ? const Color(0xFF1B1010)
                : palette.muted,
            fontSize: 8.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Future<void> _exportReport() async {
    final start = WalletAccounting.monthStart(_month).millisecondsSinceEpoch;
    final end = WalletAccounting.monthEnd(_month).millisecondsSinceEpoch;
    final path = await _service.exportCsv(startAt: start, endAt: end);
    final csv = _service.buildCsv(startAt: start, endAt: end);
    if (!mounted) return;
    final palette = WalletPalette.of(context);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text(
          'Monthly report',
          style: TextStyle(color: palette.ink, fontSize: 17),
        ),
        content: Text(
          path == null
              ? 'The CSV could not be written to storage. You can still copy it.'
              : 'Saved to:\n$path\n\n${walletMonthLabel(_month)} · ${csv.split('\n').length - 2} transactions',
          style: TextStyle(color: palette.muted, fontSize: 11.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: csv));
              Navigator.pop(context);
              _snack('CSV copied to clipboard.');
            },
            child: const Text('Copy CSV'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
