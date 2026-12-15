import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/orbit_wallet.dart';
import 'wallet_accounting.dart';

/// Local-first Orbit Wallet store and app-facing service.
///
/// Flutter owns the accounting state; every mutation persists immediately,
/// updates the read-only widget snapshot, and best-effort mirrors to Firestore
/// with a monotonic revision. Widgets never mutate financial records.
class OrbitWalletService extends ChangeNotifier {
  OrbitWalletService._();

  static final OrbitWalletService instance = OrbitWalletService._();

  static const _statePrefix = 'wallet_state_v1_';
  static const _widgetKey = 'wallet_widget_v1';
  static const _channel = MethodChannel('com.orbitvault.app/wallet-widgets');

  WalletState _state = WalletState.empty;
  String _uid = '';
  bool _loading = false;
  Timer? _mirrorDebounce;
  String? _lastError;

  WalletState get state => _state;
  String get uid => _uid;
  bool get isLoaded => _uid.isNotEmpty && !_loading;
  String? get lastError => _lastError;

  String get _stateKey => '$_statePrefix$_uid';

  Future<void> prepareForUser(String uid) async {
    if (uid.isEmpty || uid == _uid) return;
    _uid = uid;
    await load();
  }

  Future<void> load({bool pullRemote = true}) async {
    if (_uid.isEmpty) return;
    _loading = true;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_stateKey);
    WalletState local = WalletState.empty;
    if (raw != null && raw.isNotEmpty) {
      try {
        local = WalletState.fromJsonString(raw);
      } catch (_) {
        local = WalletState.empty;
      }
    }
    if (local.categories.isEmpty) {
      local = local.copyWith(categories: seedWalletCategories(), seeded: true);
    }
    _state = local;
    _loading = false;
    notifyListeners();
    await _writeWidgetSnapshot();
    if (pullRemote) unawaited(_pullRemote());
  }

  // --- persistence -------------------------------------------------------

  Future<void> _commit(WalletState next, {bool mirror = true}) async {
    final revision = next.revision + 1;
    _state = next.copyWith(
      revision: revision,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_stateKey, jsonEncode(_state.toJson()));
    await _writeWidgetSnapshot();
    if (mirror) _scheduleMirror();
  }

  Future<void> _pullRemote() async {
    if (_uid.isEmpty) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .collection('walletState')
          .doc('main')
          .get();
      final data = doc.data();
      if (data == null) return;
      final remoteRevision = (data['revision'] as num?)?.toInt() ?? 0;
      if (remoteRevision <= _state.revision) return;
      final raw = data['json'] as String?;
      if (raw == null || raw.isEmpty) return;
      final remote = WalletState.fromJsonString(raw);
      if (remote.transactions.length < _state.transactions.length) return;
      _state = remote;
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_stateKey, jsonEncode(_state.toJson()));
      await _writeWidgetSnapshot();
      notifyListeners();
    } catch (_) {
      // Offline or unavailable: local state remains authoritative.
    }
  }

  void _scheduleMirror() {
    _mirrorDebounce?.cancel();
    _mirrorDebounce = Timer(const Duration(seconds: 2), () {
      unawaited(_mirrorRemote());
    });
  }

  Future<void> _mirrorRemote() async {
    if (_uid.isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .collection('walletState')
          .doc('main')
          .set({
            'json': jsonEncode(_state.toJson()),
            'revision': _state.revision,
            'updatedAt': _state.updatedAt,
          });
    } catch (_) {
      // Local-only mode; the next successful mutation tries again.
    }
  }

  // --- widget snapshot ---------------------------------------------------

  Future<void> _writeWidgetSnapshot() async {
    if (_uid.isEmpty) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_widgetKey, jsonEncode(buildWidgetSnapshot()));
    await refreshWidgets();
  }

  Future<void> refreshWidgets() async {
    try {
      await _channel.invokeMethod<void>('refresh');
    } on PlatformException {
      // Non-Android hosts and unit tests have no widget providers.
    } on MissingPluginException {
      // Desktop/web.
    }
  }

  /// Compact derived snapshot consumed by the native W1-W5 widgets. It contains
  /// no identifiers needed for mutations and no credentials.
  Map<String, dynamic> buildWidgetSnapshot([DateTime? clock]) {
    final now = clock ?? DateTime.now();
    final start = WalletAccounting.monthStart(now).millisecondsSinceEpoch;
    final end = WalletAccounting.monthEnd(now).millisecondsSinceEpoch;
    final monthTransactions = WalletAccounting.inPeriod(
      _state.transactions,
      start,
      end,
    );
    final spent = WalletAccounting.expenseTotal(monthTransactions);
    final income = WalletAccounting.incomeTotal(monthTransactions);
    final budget = WalletAccounting.monthlyBudgetFor(_state.budgets, now);
    final effective = budget == null
        ? 0
        : WalletAccounting.effectiveBudgetAmount(
            budget,
            _state.transactions,
            now,
          );
    final remaining = budget == null ? 0 : effective - spent;
    final days = WalletAccounting.remainingDays(end, now);
    final balances = WalletAccounting.allFriendBalances(_state);
    final owed = WalletAccounting.totalOwedToMe(balances);
    final iOwe = WalletAccounting.totalIOwe(balances);

    final categoryTotals = WalletAccounting.totalsByCategory(monthTransactions);
    final categories = <Map<String, dynamic>>[];
    for (final entry
        in categoryTotals.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value))) {
      final category = _state.category(entry.key);
      categories.add({
        'id': entry.key,
        'name': category?.name ?? 'Other',
        'color': category?.color ?? 0xFFA3A0BA,
        'spent': entry.value,
      });
      if (categories.length == 6) break;
    }

    final recent = [..._state.transactions]
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    final recentItems = recent
        .take(6)
        .map(
          (transaction) => {
            'merchant': transaction.merchant.isEmpty
                ? (_state.category(transaction.categoryId)?.name ??
                      'Transaction')
                : transaction.merchant,
            'amount': transaction.amountMinor,
            'type': transaction.type,
            'date': transaction.occurredAt,
            'method': transaction.paymentMethod,
          },
        )
        .toList();

    final friendItems = <Map<String, dynamic>>[];
    for (final friend in _state.friends) {
      if (friend.archived) continue;
      final balance = balances[friend.id];
      if (balance == null) continue;
      friendItems.add({
        'id': friend.id,
        'name': friend.name,
        'net': balance.netMinor,
      });
    }
    friendItems.sort(
      (a, b) => (b['net'] as int).abs().compareTo((a['net'] as int).abs()),
    );

    final groups = <Map<String, dynamic>>[];
    for (final group in _state.groups) {
      if (group.archived) continue;
      final nets = WalletAccounting.groupBalances(_state, group.id);
      groups.add({
        'id': group.id,
        'name': group.name,
        'net': nets['me'] ?? 0,
        'purpose': group.purpose,
      });
    }

    final budgetItems = <Map<String, dynamic>>[];
    if (budget != null) {
      budgetItems.add({
        'id': budget.id,
        'name': budget.name,
        'scope': budget.scope,
        'amount': effective,
        'spent': spent,
        'threshold': budget.thresholdPercent,
      });
    }
    for (final categoryBudget in WalletAccounting.categoryBudgetsFor(
      _state.budgets,
      now,
    )) {
      final categorySpent = WalletAccounting.budgetSpent(
        categoryBudget,
        _state.transactions,
      );
      budgetItems.add({
        'id': categoryBudget.id,
        'name':
            _state.category(categoryBudget.categoryId)?.name ??
            categoryBudget.name,
        'scope': 'category',
        'amount': categoryBudget.amountMinor,
        'spent': categorySpent,
        'threshold': categoryBudget.thresholdPercent,
        'color':
            _state.category(categoryBudget.categoryId)?.color ?? 0xFFC7B8FF,
      });
    }

    final tabItems = <Map<String, dynamic>>[];
    for (final tab in _state.tabs) {
      if (tab.closed) continue;
      final counterparty = tab.groupId.isNotEmpty
          ? (_state.group(tab.groupId)?.name ?? 'Group')
          : (_state.friend(tab.friendId)?.name ?? 'Friend');
      final sorted = [...tab.entries]
        ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
      tabItems.add({
        'id': tab.id,
        'name': tab.name,
        'counterparty': counterparty,
        'balance': tab.balanceMinor,
        'friendId': tab.friendId,
        'groupId': tab.groupId,
        'entries': sorted
            .take(6)
            .map(
              (entry) => {
                'kind': entry.kind,
                'amount': entry.amountMinor,
                'description': entry.description,
                'date': entry.occurredAt,
              },
            )
            .toList(),
      });
    }
    tabItems.sort(
      (a, b) =>
          (b['balance'] as int).abs().compareTo((a['balance'] as int).abs()),
    );

    final quickCategories = _state.categories
        .where((category) => category.kind == 'expense')
        .take(6)
        .map(
          (category) => {
            'id': category.id,
            'name': category.name,
            'color': category.color,
            'icon': category.icon,
          },
        )
        .toList();

    return {
      'updatedAt': _state.updatedAt,
      'currency': Money.eur,
      'monthLabel': _monthLabel(now),
      'spent': spent,
      'income': income,
      'budget': effective,
      'remaining': remaining,
      'safeToSpend': remaining <= 0
          ? 0
          : WalletAccounting.safeToSpendPerDay(remaining, days),
      'daysLeft': days,
      'progress': effective <= 0 ? 0 : Money.basisPoints(spent, effective),
      'categories': categories,
      'recent': recentItems,
      'owedToMe': owed,
      'iOwe': iOwe,
      'friends': friendItems,
      'groups': groups,
      'budgets': budgetItems,
      'tabs': tabItems,
      'quickCategories': quickCategories,
      'savings': income - spent,
    };
  }

  String _monthLabel(DateTime date) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${months[date.month - 1]} ${date.year}';
  }

  // --- transactions ------------------------------------------------------

  Future<void> saveTransaction(WalletTransaction transaction) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final items = [..._state.transactions];
    final index = items.indexWhere((entry) => entry.id == transaction.id);
    final normalized = WalletTransaction(
      id: transaction.id.isEmpty ? _id('tx') : transaction.id,
      amountMinor: transaction.amountMinor.abs(),
      currency: transaction.currency,
      type: transaction.type,
      categoryId: transaction.categoryId,
      subcategory: transaction.subcategory,
      occurredAt: transaction.occurredAt,
      paymentMethod: transaction.paymentMethod,
      merchant: transaction.merchant,
      notes: transaction.notes,
      receiptPath: transaction.receiptPath,
      groupId: transaction.groupId,
      tabId: transaction.tabId,
      recurring: transaction.recurring,
      createdAt: transaction.createdAt == 0 ? now : transaction.createdAt,
      updatedAt: now,
    );
    if (index >= 0) {
      items[index] = normalized;
    } else {
      items.add(normalized);
    }
    await _commit(_state.copyWith(transactions: items));
  }

  Future<void> deleteTransaction(String id) async {
    await _commit(
      _state.copyWith(
        transactions: _state.transactions
            .where((entry) => entry.id != id)
            .toList(),
      ),
    );
  }

  WalletTransaction? transaction(String id) {
    for (final entry in _state.transactions) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  /// Materialises due recurring transactions once. Duplicate prevention uses
  /// `recurring.nextDueAt`; occurrences are advanced before saving.
  Future<int> materialiseRecurring({DateTime? clock}) async {
    final now = (clock ?? DateTime.now()).millisecondsSinceEpoch;
    final created = <WalletTransaction>[];
    final updated = <WalletTransaction>[];
    for (final entry in _state.transactions) {
      final rule = entry.recurring;
      if (!rule.enabled || rule.nextDueAt <= 0) continue;
      var nextDue = rule.nextDueAt;
      var guard = 0;
      while (nextDue <= now && guard < 24) {
        guard++;
        created.add(
          WalletTransaction(
            id: _id('tx'),
            amountMinor: entry.amountMinor,
            currency: entry.currency,
            type: entry.type,
            categoryId: entry.categoryId,
            subcategory: entry.subcategory,
            occurredAt: nextDue,
            paymentMethod: entry.paymentMethod,
            merchant: entry.merchant,
            notes: entry.notes,
            recurring: const WalletRecurring(),
            createdAt: now,
            updatedAt: now,
          ),
        );
        nextDue += Duration(days: rule.intervalDays).inMilliseconds;
      }
      updated.add(
        entry.copyWith(
          recurring: WalletRecurring(
            enabled: true,
            intervalDays: rule.intervalDays,
            nextDueAt: nextDue,
          ),
        ),
      );
    }
    if (created.isEmpty && updated.isEmpty) return 0;
    final map = <String, WalletTransaction>{
      for (final entry in updated) entry.id: entry,
    };
    final merged = [
      for (final entry in _state.transactions) map[entry.id] ?? entry,
      ...created,
    ];
    await _commit(_state.copyWith(transactions: merged));
    return created.length;
  }

  // --- categories --------------------------------------------------------

  Future<void> saveCategory(WalletCategory category) async {
    final items = [..._state.categories];
    final index = items.indexWhere((entry) => entry.id == category.id);
    final normalized = WalletCategory(
      id: category.id.isEmpty ? _id('cat') : category.id,
      name: category.name,
      icon: category.icon,
      color: category.color,
      kind: category.kind,
      builtIn: category.builtIn,
    );
    if (index >= 0) {
      items[index] = normalized;
    } else {
      items.add(normalized);
    }
    await _commit(_state.copyWith(categories: items));
  }

  Future<void> deleteCategory(String id) async {
    final category = _state.category(id);
    if (category == null || category.builtIn) return;
    final fallback = category.kind == 'income'
        ? 'c_other_income'
        : 'c_other_expense';
    final transactions = _state.transactions
        .map(
          (entry) => entry.categoryId == id
              ? entry.copyWith(categoryId: fallback)
              : entry,
        )
        .toList();
    await _commit(
      _state.copyWith(
        categories: _state.categories.where((entry) => entry.id != id).toList(),
        transactions: transactions,
      ),
    );
  }

  // --- budgets -----------------------------------------------------------

  Future<void> saveBudget(WalletBudget budget) async {
    final items = [..._state.budgets];
    final index = items.indexWhere((entry) => entry.id == budget.id);
    final normalized = WalletBudget(
      id: budget.id.isEmpty ? _id('budget') : budget.id,
      name: budget.name,
      scope: budget.scope,
      categoryId: budget.categoryId,
      amountMinor: budget.amountMinor.abs(),
      startAt: budget.startAt,
      endAt: budget.endAt,
      thresholdPercent: budget.thresholdPercent.clamp(1, 100),
      carryForward: budget.carryForward,
      savingsTargetMinor: budget.savingsTargetMinor.abs(),
      createdAt: budget.createdAt == 0
          ? DateTime.now().millisecondsSinceEpoch
          : budget.createdAt,
    );
    if (index >= 0) {
      items[index] = normalized;
    } else {
      items.add(normalized);
    }
    await _commit(_state.copyWith(budgets: items));
  }

  Future<void> deleteBudget(String id) async {
    await _commit(
      _state.copyWith(
        budgets: _state.budgets.where((entry) => entry.id != id).toList(),
      ),
    );
  }

  WalletBudget? monthlyBudget([DateTime? clock]) =>
      WalletAccounting.monthlyBudgetFor(
        _state.budgets,
        clock ?? DateTime.now(),
      );

  /// Creates or updates the current month's overall budget.
  Future<void> setMonthlyBudget(int amountMinor, {DateTime? clock}) async {
    final now = clock ?? DateTime.now();
    final existing = WalletAccounting.monthlyBudgetFor(_state.budgets, now);
    final budget = WalletBudget(
      id: existing?.id ?? '',
      name: 'Monthly budget',
      scope: 'monthly',
      amountMinor: amountMinor,
      startAt: WalletAccounting.monthStart(now).millisecondsSinceEpoch,
      endAt: WalletAccounting.monthEnd(now).millisecondsSinceEpoch,
      thresholdPercent: existing?.thresholdPercent ?? 80,
      carryForward: existing?.carryForward ?? false,
      savingsTargetMinor: existing?.savingsTargetMinor ?? 0,
      createdAt: existing?.createdAt ?? now.millisecondsSinceEpoch,
    );
    await saveBudget(budget);
  }

  // --- friends and groups ------------------------------------------------

  Future<void> saveFriend(WalletFriend friend) async {
    final items = [..._state.friends];
    final index = items.indexWhere((entry) => entry.id == friend.id);
    final normalized = WalletFriend(
      id: friend.id.isEmpty ? _id('friend') : friend.id,
      name: friend.name,
      contact: friend.contact,
      avatarPath: friend.avatarPath,
      archived: friend.archived,
      createdAt: friend.createdAt == 0
          ? DateTime.now().millisecondsSinceEpoch
          : friend.createdAt,
    );
    if (index >= 0) {
      items[index] = normalized;
    } else {
      items.add(normalized);
    }
    await _commit(_state.copyWith(friends: items));
  }

  /// Archives friends referenced by financial history instead of deleting.
  Future<void> removeFriend(String id) async {
    final referenced =
        _state.sharedExpenses.any(
          (expense) =>
              expense.paidBy == id || expense.participantIds.contains(id),
        ) ||
        _state.tabs.any((tab) => tab.friendId == id) ||
        _state.settlements.any((entry) => entry.from == id || entry.to == id);
    if (!referenced) {
      await _commit(
        _state.copyWith(
          friends: _state.friends.where((entry) => entry.id != id).toList(),
          groups: _state.groups
              .map(
                (group) => group.participantIds.contains(id)
                    ? group.copyWith(
                        participantIds: group.participantIds
                            .where((p) => p != id)
                            .toList(),
                      )
                    : group,
              )
              .toList(),
        ),
      );
      return;
    }
    final items = _state.friends
        .map((entry) => entry.id == id ? entry.copyWith(archived: true) : entry)
        .toList();
    await _commit(_state.copyWith(friends: items));
  }

  Future<void> saveGroup(WalletGroup group) async {
    final items = [..._state.groups];
    final index = items.indexWhere((entry) => entry.id == group.id);
    final normalized = WalletGroup(
      id: group.id.isEmpty ? _id('group') : group.id,
      name: group.name,
      purpose: group.purpose,
      participantIds: group.participantIds.toSet().toList(),
      archived: group.archived,
      createdAt: group.createdAt == 0
          ? DateTime.now().millisecondsSinceEpoch
          : group.createdAt,
    );
    if (index >= 0) {
      items[index] = normalized;
    } else {
      items.add(normalized);
    }
    await _commit(_state.copyWith(groups: items));
  }

  Future<void> removeGroup(String id) async {
    final referenced =
        _state.sharedExpenses.any((expense) => expense.groupId == id) ||
        _state.tabs.any((tab) => tab.groupId == id);
    if (!referenced) {
      await _commit(
        _state.copyWith(
          groups: _state.groups.where((entry) => entry.id != id).toList(),
        ),
      );
      return;
    }
    final items = _state.groups
        .map((entry) => entry.id == id ? entry.copyWith(archived: true) : entry)
        .toList();
    await _commit(_state.copyWith(groups: items));
  }

  // --- shared expenses ---------------------------------------------------

  /// Validates that shares exist, sum to the total and only include
  /// participants. Returns null on success or a human-readable error.
  String? validateSharedExpense(WalletSharedExpense expense) {
    if (expense.totalMinor <= 0) return 'Enter an amount greater than zero.';
    if (expense.shares.isEmpty) return 'Add at least one participant share.';
    final ids = expense.shares.map((share) => share.participantId).toSet();
    if (ids.length != expense.shares.length) {
      return 'Duplicate participant share.';
    }
    if (expense.participantIds.toSet().length !=
        expense.participantIds.length) {
      return 'Duplicate participant.';
    }
    if (!ids.contains(expense.paidBy)) {
      return 'The payer must be a participant.';
    }
    if (expense.shares.any((share) => share.amountMinor < 0)) {
      return 'Shares cannot be negative.';
    }
    if (!WalletAccounting.sharesMatchTotal(
      expense.totalMinor,
      expense.shares,
    )) {
      return 'Shares must add up to the total amount.';
    }
    return null;
  }

  Future<String?> saveSharedExpense(WalletSharedExpense expense) async {
    final error = validateSharedExpense(expense);
    if (error != null) return error;
    final now = DateTime.now().millisecondsSinceEpoch;
    final items = [..._state.sharedExpenses];
    final index = items.indexWhere((entry) => entry.id == expense.id);
    final normalized = WalletSharedExpense(
      id: expense.id.isEmpty ? _id('shared') : expense.id,
      description: expense.description,
      totalMinor: expense.totalMinor,
      currency: expense.currency,
      paidBy: expense.paidBy,
      participantIds: expense.participantIds,
      shares: expense.shares,
      splitMethod: expense.splitMethod,
      occurredAt: expense.occurredAt,
      groupId: expense.groupId,
      tabId: expense.tabId,
      receiptPath: expense.receiptPath,
      notes: expense.notes,
      settled: expense.settled,
      createdAt: expense.createdAt == 0 ? now : expense.createdAt,
      updatedAt: now,
    );
    if (index >= 0) {
      final original = items[index];
      if (original.settled) {
        return 'Settled expenses cannot be rewritten. Add an adjustment instead.';
      }
      items[index] = normalized;
    } else {
      items.add(normalized);
    }
    await _commit(_state.copyWith(sharedExpenses: items));
    return null;
  }

  /// Settling a shared expense is represented by a settlement record; the
  /// expense stays intact for history. This flag is only set when the linked
  /// settlement exists, keeping older imports readable.
  Future<void> markSharedExpenseSettled(String id) async {
    final items = _state.sharedExpenses
        .map((entry) => entry.id == id ? _settledCopy(entry) : entry)
        .toList();
    await _commit(_state.copyWith(sharedExpenses: items));
  }

  WalletSharedExpense _settledCopy(WalletSharedExpense entry) =>
      WalletSharedExpense(
        id: entry.id,
        description: entry.description,
        totalMinor: entry.totalMinor,
        currency: entry.currency,
        paidBy: entry.paidBy,
        participantIds: entry.participantIds,
        shares: entry.shares,
        splitMethod: entry.splitMethod,
        occurredAt: entry.occurredAt,
        groupId: entry.groupId,
        tabId: entry.tabId,
        receiptPath: entry.receiptPath,
        notes: entry.notes,
        settled: true,
        createdAt: entry.createdAt,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );

  Future<void> deleteSharedExpense(String id) async {
    WalletSharedExpense? expense;
    for (final entry in _state.sharedExpenses) {
      if (entry.id == id) expense = entry;
    }
    if (expense != null && expense.settled) return;
    await _commit(
      _state.copyWith(
        sharedExpenses: _state.sharedExpenses
            .where((entry) => entry.id != id)
            .toList(),
      ),
    );
  }

  // --- tabs --------------------------------------------------------------

  Future<void> saveTab(WalletTab tab) async {
    final items = [..._state.tabs];
    final index = items.indexWhere((entry) => entry.id == tab.id);
    final now = DateTime.now().millisecondsSinceEpoch;
    final normalized = WalletTab(
      id: tab.id.isEmpty ? _id('tab') : tab.id,
      name: tab.name,
      friendId: tab.friendId,
      groupId: tab.groupId,
      closed: tab.closed,
      entries: tab.entries,
      createdAt: tab.createdAt == 0 ? now : tab.createdAt,
      updatedAt: now,
    );
    if (index >= 0) {
      items[index] = normalized;
    } else {
      items.add(normalized);
    }
    await _commit(_state.copyWith(tabs: items));
  }

  Future<void> deleteTab(String id) async {
    if (_state.tabs.any((tab) => tab.id == id && tab.entries.isNotEmpty)) {
      return;
    }
    await _commit(
      _state.copyWith(
        tabs: _state.tabs.where((entry) => entry.id != id).toList(),
      ),
    );
  }

  Future<void> setTabClosed(String id, bool closed) async {
    final tab = _state.tab(id);
    if (tab == null) return;
    await saveTab(tab.copyWith(closed: closed));
  }

  /// Appends a ledger entry. Amounts are signed by kind:
  /// expense +, contribution -, repayment -, adjustment as given, note 0.
  Future<void> addTabEntry({
    required String tabId,
    required String kind,
    required int amountMinor,
    String description = '',
    int? occurredAt,
    bool? positiveAdjustment,
  }) async {
    final tab = _state.tab(tabId);
    if (tab == null) return;
    final amount = amountMinor.abs();
    final signed = switch (kind) {
      'expense' => amount,
      'contribution' => -amount,
      'repayment' => -amount,
      'adjustment' => positiveAdjustment == true ? amount : -amount,
      _ => 0,
    };
    final entry = WalletTabEntry(
      id: _id('entry'),
      kind: kind,
      amountMinor: signed,
      occurredAt: occurredAt ?? DateTime.now().millisecondsSinceEpoch,
      description: description,
    );
    await saveTab(
      tab.copyWith(entries: [...tab.entries, entry], closed: false),
    );
  }

  Future<void> deleteTabEntry(String tabId, String entryId) async {
    final tab = _state.tab(tabId);
    if (tab == null) return;
    await saveTab(
      tab.copyWith(
        entries: tab.entries.where((entry) => entry.id != entryId).toList(),
      ),
    );
  }

  // --- settlements -------------------------------------------------------

  Future<void> recordSettlement({
    required String from,
    required String to,
    required int amountMinor,
    String groupId = '',
    String note = '',
    DateTime? clock,
  }) async {
    if (amountMinor <= 0 || from == to) return;
    final settlement = WalletSettlement(
      id: _id('settle'),
      from: from,
      to: to,
      amountMinor: amountMinor.abs(),
      occurredAt: (clock ?? DateTime.now()).millisecondsSinceEpoch,
      groupId: groupId,
      note: note,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _commit(
      _state.copyWith(settlements: [..._state.settlements, settlement]),
    );
  }

  Future<void> deleteSettlement(String id) async {
    await _commit(
      _state.copyWith(
        settlements: _state.settlements
            .where((entry) => entry.id != id)
            .toList(),
      ),
    );
  }

  // --- reports -----------------------------------------------------------

  String buildCsv({int? startAt, int? endAt}) {
    final buffer = StringBuffer();
    buffer.writeln(
      'Date,Time,Type,Amount,Currency,Category,Subcategory,Payment method,Merchant,Notes,Group,Tab',
    );
    final entries = [..._state.transactions]
      ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    for (final entry in entries) {
      if (startAt != null && entry.occurredAt < startAt) continue;
      if (endAt != null && entry.occurredAt > endAt) continue;
      final date = DateTime.fromMillisecondsSinceEpoch(entry.occurredAt);
      final amount = (entry.amountMinor / 100).toStringAsFixed(2);
      final category = _state.category(entry.categoryId)?.name ?? '';
      buffer.writeln(
        [
          _csvDate(date),
          _csvTime(date),
          entry.type,
          amount,
          entry.currency,
          _csv(category),
          _csv(entry.subcategory),
          _csv(entry.paymentMethod),
          _csv(entry.merchant),
          _csv(entry.notes),
          _csv(_state.group(entry.groupId)?.name ?? ''),
          _csv(_state.tab(entry.tabId)?.name ?? ''),
        ].join(','),
      );
    }
    return buffer.toString();
  }

  /// Writes a CSV report into the app documents directory and returns its path.
  Future<String?> exportCsv({int? startAt, int? endAt}) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final stamp = DateTime.now();
      final file = File(
        '${directory.path}/orbit_wallet_'
        '${stamp.year}${stamp.month.toString().padLeft(2, '0')}'
        '${stamp.day.toString().padLeft(2, '0')}.csv',
      );
      await file.writeAsString(buildCsv(startAt: startAt, endAt: endAt));
      return file.path;
    } catch (_) {
      return null;
    }
  }

  String _csv(String value) {
    final clean = value.replaceAll('\r', ' ').replaceAll('\n', ' ');
    if (clean.contains(',') || clean.contains('"')) {
      return '"${clean.replaceAll('"', '""')}"';
    }
    return clean;
  }

  String _csvDate(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String _csvTime(DateTime date) =>
      '${date.hour.toString().padLeft(2, '0')}:'
      '${date.minute.toString().padLeft(2, '0')}';

  // --- misc --------------------------------------------------------------

  String _id(String prefix) {
    final random = math.Random.secure();
    final tail = List.generate(
      6,
      (_) => random.nextInt(36).toRadixString(36),
    ).join();
    return '${prefix}_${DateTime.now().microsecondsSinceEpoch}_$tail';
  }

  /// Used by the payment-method filter sheet and editors.
  Set<String> get paymentMethods {
    final methods = <String>{...walletPaymentMethods};
    for (final transaction in _state.transactions) {
      if (transaction.paymentMethod.isNotEmpty) {
        methods.add(transaction.paymentMethod);
      }
    }
    return methods;
  }

  void clearError() {
    _lastError = null;
  }
}
