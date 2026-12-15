import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_vault/models/orbit_wallet.dart';
import 'package:orbit_vault/services/wallet_accounting.dart';

WalletState _state({
  List<WalletTransaction> transactions = const [],
  List<WalletBudget> budgets = const [],
  List<WalletFriend> friends = const [],
  List<WalletGroup> groups = const [],
  List<WalletSharedExpense> shared = const [],
  List<WalletTab> tabs = const [],
  List<WalletSettlement> settlements = const [],
}) => WalletState(
  categories: seedWalletCategories(),
  transactions: transactions,
  budgets: budgets,
  friends: friends,
  groups: groups,
  sharedExpenses: shared,
  tabs: tabs,
  settlements: settlements,
);

void main() {
  group('Money', () {
    test('parses decimal input without floating point', () {
      expect(Money.parseMinor('12'), 1200);
      expect(Money.parseMinor('12.3'), 1230);
      expect(Money.parseMinor('12,34'), 1234);
      expect(Money.parseMinor('€0.05'), 5);
      expect(Money.parseMinor(''), isNull);
      expect(Money.parseMinor('-4'), isNull);
      expect(Money.parseMinor('1.2.3'), isNull);
    });

    test('formats minor units and percentages', () {
      expect(Money.format(123456), '€1,234.56');
      expect(Money.format(-50), '−€0.50');
      expect(Money.format(1234, currency: 'USD'), 'USD 12.34');
      expect(Money.percent(1, 3), 33);
      expect(Money.basisPoints(1, 3), 3333);
    });
  });

  group('splits', () {
    test('equal split always sums to the total', () {
      final shares = WalletAccounting.equalSplit(1000, ['me', 'a', 'b']);
      expect(shares.fold(0, (s, e) => s + e.amountMinor), 1000);
      expect(shares.first.amountMinor, 334);
      expect(shares.last.amountMinor, 333);
      expect(WalletAccounting.sharesMatchTotal(1000, shares), isTrue);
    });

    test('percentage split validates totals and allocates remainder', () {
      final shares = WalletAccounting.percentageSplit(1001, {
        'me': 3333,
        'a': 3333,
        'b': 3334,
      });
      expect(shares, isNotNull);
      expect(shares!.fold(0, (s, e) => s + e.amountMinor), 1001);
      expect(
        WalletAccounting.percentageSplit(1000, {'me': 5000, 'a': 4000}),
        isNull,
      );
    });
  });

  group('budgets', () {
    test('safe-to-spend uses remaining budget and remaining days', () {
      expect(WalletAccounting.safeToSpendPerDay(10000, 4), 2500);
      expect(WalletAccounting.safeToSpendPerDay(-100, 4), -25);
      final remaining = WalletAccounting.remainingDays(
        DateTime(2026, 12, 31, 23, 59).millisecondsSinceEpoch,
        DateTime(2026, 12, 29),
      );
      expect(remaining, 3);
    });

    test('carry-forward adds previous underspend once', () {
      final start = DateTime(2026, 12, 1).millisecondsSinceEpoch;
      final end = DateTime(2026, 12, 31, 23, 59).millisecondsSinceEpoch;
      final prev = DateTime(2026, 11, 1).millisecondsSinceEpoch;
      final budget = WalletBudget(
        id: 'b',
        name: 'Monthly',
        scope: 'monthly',
        amountMinor: 50000,
        startAt: start,
        endAt: end,
        carryForward: true,
      );
      final transactions = [
        WalletTransaction(
          id: 't1',
          amountMinor: 40000,
          type: 'expense',
          categoryId: 'c_groceries',
          occurredAt: prev,
        ),
        WalletTransaction(
          id: 't2',
          amountMinor: 10000,
          type: 'expense',
          categoryId: 'c_groceries',
          occurredAt: start + 1000,
        ),
      ];
      expect(
        WalletAccounting.effectiveBudgetAmount(
          budget,
          transactions,
          DateTime(2026, 12, 5),
        ),
        60000,
      );
    });
  });

  group('shared balances', () {
    final friendA = WalletFriend(id: 'a', name: 'Ada');
    final friendB = WalletFriend(id: 'b', name: 'Bo');

    test('bilateral friend balance includes shares, tabs and settlements', () {
      final state = _state(
        friends: [friendA],
        shared: [
          WalletSharedExpense(
            id: 's1',
            description: 'Dinner',
            totalMinor: 3000,
            paidBy: 'me',
            participantIds: ['me', 'a'],
            shares: [
              const WalletShare(participantId: 'me', amountMinor: 1500),
              const WalletShare(participantId: 'a', amountMinor: 1500),
            ],
            occurredAt: DateTime(2026, 12, 1).millisecondsSinceEpoch,
          ),
        ],
        tabs: [
          WalletTab(
            id: 'tab1',
            name: 'Coffee',
            friendId: 'a',
            entries: [
              WalletTabEntry(
                id: 'e1',
                kind: 'expense',
                amountMinor: 500,
                occurredAt: 1,
              ),
            ],
          ),
        ],
        settlements: [
          WalletSettlement(
            id: 'settle1',
            from: 'a',
            to: 'me',
            amountMinor: 300,
            occurredAt: 2,
          ),
        ],
      );
      final balance = WalletAccounting.friendBalance(state, 'a');
      expect(balance.sharedMinor, 1500);
      expect(balance.tabsMinor, 500);
      expect(balance.settlementsMinor, -300);
      expect(balance.netMinor, 1700);
    });

    test('group balances and optimiser preserve every net position', () {
      final state = _state(
        friends: [friendA, friendB],
        groups: [
          const WalletGroup(
            id: 'g1',
            name: 'Trip',
            purpose: 'Trip',
            participantIds: ['a', 'b'],
          ),
        ],
        shared: [
          WalletSharedExpense(
            id: 's1',
            description: 'Hotel',
            totalMinor: 9000,
            paidBy: 'me',
            participantIds: ['me', 'a', 'b'],
            shares: const [
              WalletShare(participantId: 'me', amountMinor: 3000),
              WalletShare(participantId: 'a', amountMinor: 3000),
              WalletShare(participantId: 'b', amountMinor: 3000),
            ],
            occurredAt: 1,
            groupId: 'g1',
          ),
          WalletSharedExpense(
            id: 's2',
            description: 'Taxi',
            totalMinor: 3000,
            paidBy: 'a',
            participantIds: ['me', 'a'],
            shares: const [
              WalletShare(participantId: 'me', amountMinor: 1500),
              WalletShare(participantId: 'a', amountMinor: 1500),
            ],
            occurredAt: 2,
            groupId: 'g1',
          ),
        ],
      );
      final nets = WalletAccounting.groupBalances(state, 'g1');
      expect(nets['me'], 6000 + 1500 - 3000 - 0);
      expect(nets['a'], 3000 - 3000 - 1500);
      expect(nets['b'], -3000);
      expect(nets.values.fold(0, (s, e) => s + e), 0);

      final transfers = WalletAccounting.optimiseSettlements(nets);
      final applied = <String, int>{...nets};
      for (final transfer in transfers) {
        applied[transfer.from] =
            (applied[transfer.from] ?? 0) + transfer.amountMinor;
        applied[transfer.to] =
            (applied[transfer.to] ?? 0) - transfer.amountMinor;
      }
      applied.forEach((id, value) => expect(value, 0, reason: id));
    });
  });
}
