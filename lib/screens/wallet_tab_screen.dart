import 'package:flutter/material.dart';

import '../models/orbit_wallet.dart';
import '../services/orbit_wallet_service.dart';
import '../theme/wallet_theme.dart';
import '../widgets/wallet_visuals.dart';
import 'wallet_editors.dart';

class WalletTabScreen extends StatelessWidget {
  const WalletTabScreen({super.key, required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    return AnimatedBuilder(
      animation: OrbitWalletService.instance,
      builder: (context, _) {
        final service = OrbitWalletService.instance;
        final tab = service.state.tab(tabId);
        if (tab == null) {
          return Scaffold(
            backgroundColor: palette.canvas,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              foregroundColor: palette.ink,
            ),
            body: Center(
              child: Text(
                'This tab is no longer available.',
                style: TextStyle(color: palette.muted),
              ),
            ),
          );
        }
        final counterparty = tab.groupId.isNotEmpty
            ? (service.state.group(tab.groupId)?.name ?? 'Group')
            : (service.state.friend(tab.friendId)?.name ?? 'Friend');
        final balance = tab.balanceMinor;
        final entries = [...tab.entries]
          ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
        return Scaffold(
          backgroundColor: palette.canvas,
          floatingActionButton: tab.closed
              ? null
              : FloatingActionButton.extended(
                  backgroundColor: palette.indigo,
                  foregroundColor: const Color(0xFF12131F),
                  onPressed: () => _addEntry(context, tab),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add entry'),
                ),
          body: WalletBackdrop(
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 12, 2),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: palette.ink,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tab.name,
                                style: TextStyle(
                                  color: palette.ink,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                counterparty,
                                style: TextStyle(
                                  color: palette.muted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
                          color: palette.raised,
                          icon: Icon(
                            Icons.more_horiz_rounded,
                            color: palette.muted,
                          ),
                          onSelected: (value) async {
                            if (value == 'edit') {
                              final edited = await Navigator.of(context)
                                  .push<WalletTab>(
                                    MaterialPageRoute(
                                      builder: (_) => WalletTabEditor(tab: tab),
                                    ),
                                  );
                              if (edited != null) await service.saveTab(edited);
                            } else if (value == 'toggle') {
                              await service.setTabClosed(tab.id, !tab.closed);
                            } else if (value == 'delete' &&
                                tab.entries.isEmpty) {
                              await service.deleteTab(tab.id);
                              if (context.mounted) Navigator.of(context).pop();
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit tab'),
                            ),
                            PopupMenuItem(
                              value: 'toggle',
                              child: Text(
                                tab.closed ? 'Reopen tab' : 'Close tab',
                              ),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              enabled: tab.entries.isEmpty,
                              child: const Text('Delete empty tab'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 110),
                      children: [
                        _balanceCard(
                          context,
                          palette,
                          tab,
                          balance,
                          counterparty,
                        ),
                        WalletSectionLabel(
                          'Ledger',
                          trailing: Text(
                            '${tab.entries.length} entries',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 10,
                            ),
                          ),
                        ),
                        if (entries.isEmpty)
                          WalletSurface(
                            child: Text(
                              'No ledger entries yet. Add an expense, contribution or repayment; '
                              'the balance is always derived from these entries.',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 12,
                                height: 1.45,
                              ),
                            ),
                          )
                        else
                          for (final entry in entries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _entryRow(context, palette, tab, entry),
                            ),
                        const SizedBox(height: 14),
                        if (!tab.closed)
                          OutlinedButton.icon(
                            onPressed: () =>
                                _addEntry(context, tab, kind: 'repayment'),
                            icon: const Icon(
                              Icons.check_circle_outline_rounded,
                              size: 18,
                            ),
                            label: const Text('Record a repayment'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _balanceCard(
    BuildContext context,
    WalletPalette palette,
    WalletTab tab,
    int balance,
    String counterparty,
  ) {
    final positive = balance >= 0;
    final color = balance == 0
        ? palette.muted
        : (positive ? palette.sage : palette.amber);
    return WalletSurface(
      accent: color,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              WalletPill(
                label: tab.closed ? 'CLOSED' : 'OPEN',
                color: tab.closed ? palette.muted : palette.sage,
                filled: true,
              ),
              const Spacer(),
              Text(
                'Current tab balance',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            Money.format(balance.abs()),
            style: TextStyle(
              color: color,
              fontSize: 36,
              fontWeight: FontWeight.w300,
              letterSpacing: -1.4,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            balance == 0
                ? 'Settled with $counterparty'
                : positive
                ? '$counterparty owes you'
                : 'You owe $counterparty',
            style: TextStyle(color: palette.muted, fontSize: 11.5),
          ),
          const SizedBox(height: 10),
          Text(
            'Balances are derived from the ledger. Entries are never deleted when you settle; '
            'recording a repayment keeps the full history.',
            style: TextStyle(
              color: palette.muted.withValues(alpha: 0.8),
              fontSize: 9.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _entryRow(
    BuildContext context,
    WalletPalette palette,
    WalletTab tab,
    WalletTabEntry entry,
  ) {
    final color = switch (entry.kind) {
      'expense' => palette.coral,
      'contribution' => palette.sage,
      'repayment' => palette.sage,
      'adjustment' => palette.amber,
      _ => palette.muted,
    };
    final icon = switch (entry.kind) {
      'expense' => Icons.receipt_long_rounded,
      'contribution' => Icons.volunteer_activism_rounded,
      'repayment' => Icons.check_circle_rounded,
      'adjustment' => Icons.tune_rounded,
      _ => Icons.sticky_note_2_rounded,
    };
    return WalletSurface(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: () async {
        if (entry.kind == 'note' && entry.amountMinor == 0) return;
        final choice = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: palette.surface,
            title: Text(
              'Ledger entry',
              style: TextStyle(color: palette.ink, fontSize: 16),
            ),
            content: Text(
              '${entry.description.isEmpty ? entry.kind : entry.description}\n'
              '${Money.format(entry.amountMinor, sign: true)}',
              style: TextStyle(color: palette.muted, fontSize: 13),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, 'delete'),
                child: Text('Delete', style: TextStyle(color: palette.coral)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        );
        if (choice == 'delete') {
          await OrbitWalletService.instance.deleteTabEntry(tab.id, entry.id);
        }
      },
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.description.isEmpty
                      ? entry.kind[0].toUpperCase() + entry.kind.substring(1)
                      : entry.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${entry.kind.toUpperCase()} · ${walletTimestamp(entry.occurredAt)}',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 9.5,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
          ),
          Text(
            entry.kind == 'note'
                ? '—'
                : Money.format(entry.amountMinor, sign: true),
            style: TextStyle(
              color: entry.amountMinor == 0 ? palette.muted : color,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addEntry(
    BuildContext context,
    WalletTab tab, {
    String kind = 'expense',
  }) async {
    final result = await showWalletLedgerEntryDialog(
      context,
      defaultKind: kind,
    );
    if (result == null) return;
    if (result.kind == 'note') {
      await OrbitWalletService.instance.addTabEntry(
        tabId: tab.id,
        kind: 'note',
        amountMinor: result.amountMinor,
        description: result.description.isEmpty ? 'Note' : result.description,
      );
      return;
    }
    await OrbitWalletService.instance.addTabEntry(
      tabId: tab.id,
      kind: result.kind,
      amountMinor: result.amountMinor,
      description: result.description,
      positiveAdjustment: result.positive,
    );
  }
}
