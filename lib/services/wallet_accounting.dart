import 'dart:math' as math;

import '../models/orbit_wallet.dart';

/// Pure accounting functions. This file deliberately has no Flutter or plugin
/// imports so every calculation can be unit tested and reused by widgets.
class WalletAccounting {
  WalletAccounting._();

  // --- calendar and periods ---------------------------------------------

  static DateTime monthStart(DateTime date) => DateTime(date.year, date.month);

  static DateTime monthEnd(DateTime date) =>
      DateTime(date.year, date.month + 1, 0, 23, 59, 59, 999);

  static DateTime nextMonthStart(DateTime date) =>
      DateTime(date.year, date.month + 1);

  static DateTime weekStart(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    return day.subtract(Duration(days: day.weekday - 1));
  }

  static DateTime weekEnd(DateTime date) => weekStart(
    date,
  ).add(const Duration(days: 6, hours: 23, minutes: 59, seconds: 59));

  static int daysInMonth(DateTime date) =>
      DateTime(date.year, date.month + 1, 0).day;

  static bool inRange(int millis, int start, int end) =>
      millis >= start && millis <= end;

  static List<WalletTransaction> inPeriod(
    List<WalletTransaction> transactions,
    int start,
    int end, {
    String? categoryId,
    String? type,
    String? paymentMethod,
  }) => transactions.where((transaction) {
    if (!inRange(transaction.occurredAt, start, end)) return false;
    if (categoryId != null &&
        categoryId.isNotEmpty &&
        transaction.categoryId != categoryId) {
      return false;
    }
    if (type != null && type.isNotEmpty && transaction.type != type) {
      return false;
    }
    if (paymentMethod != null &&
        paymentMethod.isNotEmpty &&
        transaction.paymentMethod != paymentMethod) {
      return false;
    }
    return true;
  }).toList();

  static int expenseTotal(Iterable<WalletTransaction> transactions) =>
      transactions
          .where((entry) => entry.isExpense && entry.currency == Money.eur)
          .fold(0, (sum, entry) => sum + entry.amountMinor);

  static int incomeTotal(Iterable<WalletTransaction> transactions) =>
      transactions
          .where((entry) => entry.isIncome && entry.currency == Money.eur)
          .fold(0, (sum, entry) => sum + entry.amountMinor);

  static int transferTotal(Iterable<WalletTransaction> transactions) =>
      transactions
          .where((entry) => entry.isTransfer && entry.currency == Money.eur)
          .fold(0, (sum, entry) => sum + entry.amountMinor);

  static Map<String, int> totalsByCategory(
    Iterable<WalletTransaction> transactions, {
    bool income = false,
  }) {
    final totals = <String, int>{};
    for (final entry in transactions) {
      if (entry.currency != Money.eur) continue;
      if (income ? !entry.isIncome : !entry.isExpense) continue;
      totals[entry.categoryId] =
          (totals[entry.categoryId] ?? 0) + entry.amountMinor;
    }
    return totals;
  }

  // --- budgets -----------------------------------------------------------

  static (int, int) budgetRange(WalletBudget budget) =>
      (budget.startAt, budget.endAt);

  static WalletBudget? activeMonthlyBudget(
    List<WalletBudget> budgets,
    DateTime now,
  ) {
    final start = monthStart(now).millisecondsSinceEpoch;
    final end = monthEnd(now).millisecondsSinceEpoch;
    for (final budget in budgets) {
      if (budget.scope != 'monthly' && budget.scope != 'category') continue;
      if (budget.startAt <= end && budget.endAt >= start) return budget;
    }
    return null;
  }

  /// Budgets that apply to the selected calendar month, preferring exact
  /// monthly records. Falls back to annualised user preferences.
  static WalletBudget? monthlyBudgetFor(
    List<WalletBudget> budgets,
    DateTime month,
  ) {
    final start = monthStart(month).millisecondsSinceEpoch;
    final end = monthEnd(month).millisecondsSinceEpoch;
    WalletBudget? best;
    for (final budget in budgets) {
      if (budget.scope != 'monthly') continue;
      if (budget.startAt <= end && budget.endAt >= start) {
        if (best == null || budget.startAt > best.startAt) best = budget;
      }
    }
    return best;
  }

  static List<WalletBudget> categoryBudgetsFor(
    List<WalletBudget> budgets,
    DateTime month,
  ) {
    final start = monthStart(month).millisecondsSinceEpoch;
    final end = monthEnd(month).millisecondsSinceEpoch;
    return budgets
        .where(
          (budget) =>
              budget.scope == 'category' &&
              budget.startAt <= end &&
              budget.endAt >= start,
        )
        .toList();
  }

  static int budgetSpent(
    WalletBudget budget,
    List<WalletTransaction> transactions,
  ) {
    final scoped = inPeriod(
      transactions,
      budget.startAt,
      budget.endAt,
      categoryId: budget.isCategory ? budget.categoryId : null,
      type: 'expense',
    );
    return expenseTotal(scoped);
  }

  /// Carry-forward adds the previous period's underspend once, bounded below
  /// at zero. It never compounds historical records.
  static int effectiveBudgetAmount(
    WalletBudget budget,
    List<WalletTransaction> transactions,
    DateTime now,
  ) {
    if (!budget.carryForward) return budget.amountMinor;
    final length = budget.endAt - budget.startAt;
    if (length <= 0) return budget.amountMinor;
    final previousStart = budget.startAt - length;
    final previousEnd = budget.startAt - 1;
    final previousSpent = expenseTotal(
      inPeriod(
        transactions,
        previousStart,
        previousEnd,
        categoryId: budget.isCategory ? budget.categoryId : null,
        type: 'expense',
      ),
    );
    final previousRemaining = budget.amountMinor - previousSpent;
    return math.max(0, budget.amountMinor + previousRemaining);
  }

  static int remaining(WalletBudget budget, int spentMinor) =>
      budget.amountMinor - spentMinor;

  static int remainingDays(int endAt, DateTime now) {
    final end = DateTime.fromMillisecondsSinceEpoch(endAt);
    final today = DateTime(now.year, now.month, now.day);
    final last = DateTime(end.year, end.month, end.day);
    return math.max(1, last.difference(today).inDays + 1);
  }

  /// Safe-to-spend is an estimate: remaining budget divided by remaining days.
  /// It is not a bank balance.
  static int safeToSpendPerDay(int remainingMinor, int remainingDays) {
    if (remainingDays <= 0) return 0;
    return remainingMinor ~/ remainingDays;
  }

  /// Straight-line projection of period spending using integer math.
  static int projectedSpend(int spentMinor, int elapsedDays, int totalDays) {
    if (elapsedDays <= 0) return spentMinor;
    return (spentMinor * totalDays) ~/ elapsedDays;
  }

  static int elapsedDays(int startAt, DateTime now) {
    final start = DateTime.fromMillisecondsSinceEpoch(startAt);
    final today = DateTime(now.year, now.month, now.day);
    final first = DateTime(start.year, start.month, start.day);
    return math.max(1, today.difference(first).inDays + 1);
  }

  static String budgetStatus({
    required int spentMinor,
    required int amountMinor,
    required int thresholdPercent,
  }) {
    if (amountMinor <= 0) return 'unset';
    if (spentMinor >= amountMinor) return 'over';
    if (Money.percent(spentMinor, amountMinor) >= thresholdPercent) {
      return 'warning';
    }
    return 'healthy';
  }

  // --- shared expense splits --------------------------------------------

  /// Splits [totalMinor] equally. The remainder cents are assigned one each to
  /// participants in stable order, so the shares always sum to the total.
  static List<WalletShare> equalSplit(
    int totalMinor,
    List<String> participantIds,
  ) {
    if (participantIds.isEmpty) return const [];
    final count = participantIds.length;
    final base = totalMinor ~/ count;
    var remainder = totalMinor - base * count;
    return [
      for (final id in participantIds)
        WalletShare(
          participantId: id,
          amountMinor: base + (remainder-- > 0 ? 1 : 0),
        ),
    ];
  }

  /// Percentage split with basis points (10000 = 100%). Returns null when the
  /// percentages do not total 100% or a value is negative.
  static List<WalletShare>? percentageSplit(
    int totalMinor,
    Map<String, int> percentagesBasisPoints,
  ) {
    if (percentagesBasisPoints.isEmpty) return null;
    final totalPct = percentagesBasisPoints.values.fold(0, (a, b) => a + b);
    if (totalPct != 10000) return null;
    if (percentagesBasisPoints.values.any((value) => value < 0)) return null;
    final shares = <WalletShare>[];
    var allocated = 0;
    for (final entry in percentagesBasisPoints.entries) {
      final amount = (totalMinor * entry.value) ~/ 10000;
      allocated += amount;
      shares.add(WalletShare(participantId: entry.key, amountMinor: amount));
    }
    // Assign the rounding remainder deterministically to the largest share.
    var remainder = totalMinor - allocated;
    if (remainder > 0) {
      final ordered = [...shares]
        ..sort((a, b) => b.amountMinor.compareTo(a.amountMinor));
      var index = 0;
      while (remainder > 0) {
        final target = ordered[index % ordered.length].participantId;
        final position = shares.indexWhere((s) => s.participantId == target);
        shares[position] = WalletShare(
          participantId: target,
          amountMinor: shares[position].amountMinor + 1,
        );
        remainder--;
        index++;
      }
    }
    return shares;
  }

  static bool sharesMatchTotal(int totalMinor, List<WalletShare> shares) =>
      shares.fold(0, (sum, share) => sum + share.amountMinor) == totalMinor;

  // --- participant balances ---------------------------------------------

  /// Net position per participant for one group. Positive means the
  /// participant is owed money. The user is `me`.
  static Map<String, int> groupBalances(
    WalletState state,
    String groupId, {
    bool includeSettlements = true,
  }) {
    final net = <String, int>{'me': 0};
    for (final group in state.groups) {
      if (group.id != groupId) continue;
      for (final id in group.participantIds) {
        net.putIfAbsent(id, () => 0);
      }
    }
    for (final expense in state.sharedExpenses) {
      if (expense.groupId != groupId) continue;
      net.putIfAbsent(expense.paidBy, () => 0);
      net[expense.paidBy] = (net[expense.paidBy] ?? 0) + expense.totalMinor;
      for (final share in expense.shares) {
        net.putIfAbsent(share.participantId, () => 0);
        net[share.participantId] =
            (net[share.participantId] ?? 0) - share.amountMinor;
      }
    }
    if (includeSettlements) {
      for (final settlement in state.settlements) {
        if (settlement.groupId != groupId) continue;
        net.putIfAbsent(settlement.from, () => 0);
        net.putIfAbsent(settlement.to, () => 0);
        net[settlement.from] =
            (net[settlement.from] ?? 0) + settlement.amountMinor;
        net[settlement.to] = (net[settlement.to] ?? 0) - settlement.amountMinor;
      }
    }
    return net;
  }

  /// Simplified repayment plan. It only reallocates existing net balances and
  /// therefore preserves every participant's net position.
  static List<WalletSuggestedTransfer> optimiseSettlements(
    Map<String, int> netBalances,
  ) {
    final creditors = <String, int>{};
    final debtors = <String, int>{};
    netBalances.forEach((id, value) {
      if (value > 0) {
        creditors[id] = value;
      } else if (value < 0) {
        debtors[id] = -value;
      }
    });
    final creditorIds = creditors.keys.toList()
      ..sort((a, b) => creditors[b]!.compareTo(creditors[a]!));
    final debtorIds = debtors.keys.toList()
      ..sort((a, b) => debtors[b]!.compareTo(debtors[a]!));
    final transfers = <WalletSuggestedTransfer>[];
    var c = 0;
    var d = 0;
    var guard = 0;
    while (c < creditorIds.length && d < debtorIds.length && guard < 500) {
      guard++;
      final creditor = creditorIds[c];
      final debtor = debtorIds[d];
      final amount = math.min(creditors[creditor]!, debtors[debtor]!);
      if (amount > 0) {
        transfers.add(
          WalletSuggestedTransfer(
            from: debtor,
            to: creditor,
            amountMinor: amount,
          ),
        );
        creditors[creditor] = creditors[creditor]! - amount;
        debtors[debtor] = debtors[debtor]! - amount;
      }
      if (creditors[creditor] == 0) c++;
      if (debtors[debtor] == 0) d++;
    }
    return transfers;
  }

  /// Bilateral friend balance derived from shared expenses paid by the user or
  /// the friend, plus that friend's tabs and settlements.
  static WalletBalance friendBalance(WalletState state, String friendId) {
    var shared = 0;
    for (final expense in state.sharedExpenses) {
      if (expense.settled || expense.currency != Money.eur) continue;
      if (!expense.participantIds.contains(friendId)) continue;
      if (expense.paidBy == 'me') {
        shared += expense.shareFor(friendId);
      } else if (expense.paidBy == friendId) {
        shared -= expense.shareFor('me');
      }
    }
    final friendTabs = state.tabs
        .where((tab) => tab.friendId == friendId)
        .toList();
    final tabs = friendTabs.fold(0, (sum, tab) => sum + tab.balanceMinor);
    var settlements = 0;
    for (final settlement in state.settlements) {
      if (settlement.from == friendId && settlement.to == 'me') {
        settlements -= settlement.amountMinor;
      } else if (settlement.from == 'me' && settlement.to == friendId) {
        settlements += settlement.amountMinor;
      }
    }
    return WalletBalance(
      participantId: friendId,
      sharedMinor: shared,
      tabsMinor: tabs,
      settlementsMinor: settlements,
      tabs: friendTabs,
    );
  }

  static Map<String, WalletBalance> allFriendBalances(WalletState state) {
    final result = <String, WalletBalance>{};
    for (final friend in state.friends) {
      if (friend.archived) continue;
      result[friend.id] = friendBalance(state, friend.id);
    }
    return result;
  }

  static int totalOwedToMe(Map<String, WalletBalance> balances) => balances
      .values
      .where((balance) => balance.netMinor > 0)
      .fold(0, (sum, balance) => sum + balance.netMinor);

  static int totalIOwe(Map<String, WalletBalance> balances) => balances.values
      .where((balance) => balance.netMinor < 0)
      .fold(0, (sum, balance) => sum - balance.netMinor);

  // --- insights ----------------------------------------------------------

  static Map<int, int> dailyExpenses(
    List<WalletTransaction> transactions,
    int startAt,
    int endAt,
  ) {
    final result = <int, int>{};
    for (final entry in transactions) {
      if (!entry.isExpense || entry.currency != Money.eur) continue;
      if (!inRange(entry.occurredAt, startAt, endAt)) continue;
      final date = DateTime.fromMillisecondsSinceEpoch(entry.occurredAt);
      final key = DateTime(
        date.year,
        date.month,
        date.day,
      ).millisecondsSinceEpoch;
      result[key] = (result[key] ?? 0) + entry.amountMinor;
    }
    return result;
  }

  static int averageDailySpend(
    List<WalletTransaction> transactions,
    int startAt,
    int endAt,
  ) {
    final spent = expenseTotal(
      inPeriod(transactions, startAt, endAt, type: 'expense'),
    );
    final start = DateTime.fromMillisecondsSinceEpoch(startAt);
    final end = DateTime.fromMillisecondsSinceEpoch(endAt);
    final days = math.max(1, end.difference(start).inDays + 1);
    return spent ~/ days;
  }

  static int savingsRateBasisPoints(int incomeMinor, int expenseMinor) {
    if (incomeMinor <= 0) return 0;
    final savings = incomeMinor - expenseMinor;
    return (savings * 10000) ~/ incomeMinor;
  }

  static int sharedSpendInPeriod(WalletState state, int startAt, int endAt) {
    var total = 0;
    for (final expense in state.sharedExpenses) {
      if (expense.currency != Money.eur) continue;
      if (!inRange(expense.occurredAt, startAt, endAt)) continue;
      total += expense.shareFor('me');
    }
    return total;
  }

  static List<WalletTransaction> biggestExpenses(
    List<WalletTransaction> transactions,
    int startAt,
    int endAt, {
    int limit = 5,
  }) {
    final result =
        inPeriod(
            transactions,
            startAt,
            endAt,
            type: 'expense',
          ).where((entry) => entry.currency == Money.eur).toList()
          ..sort((a, b) => b.amountMinor.compareTo(a.amountMinor));
    return result.take(limit).toList();
  }

  /// Returns the last [count] months, oldest first, with EUR expense and income
  /// totals for trend charts.
  static List<({DateTime month, int expense, int income})> monthlyTrend(
    List<WalletTransaction> transactions,
    DateTime now, {
    int count = 6,
  }) {
    final result = <({DateTime month, int expense, int income})>[];
    for (var offset = count - 1; offset >= 0; offset--) {
      final month = DateTime(now.year, now.month - offset);
      final start = monthStart(month).millisecondsSinceEpoch;
      final end = monthEnd(month).millisecondsSinceEpoch;
      final scoped = inPeriod(transactions, start, end);
      result.add((
        month: month,
        expense: expenseTotal(scoped),
        income: incomeTotal(scoped),
      ));
    }
    return result;
  }
}
