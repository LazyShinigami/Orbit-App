import 'package:flutter/material.dart';

import '../models/vault_entry.dart';
import '../theme/app_theme.dart';

/// A compact platform group. Multiple accounts share one tile and fan out into
/// an account list, keeping the vault quick to scan while retaining individual
/// edit and delete controls.
class EntryTile extends StatelessWidget {
  const EntryTile({
    super.key,
    required this.entries,
    required this.onEdit,
    required this.onDelete,
    required this.width,
    required this.height,
    required this.tilt,
    this.colorOverride,
  });

  final List<VaultEntry> entries;
  final ValueChanged<VaultEntry> onEdit;
  final ValueChanged<VaultEntry> onDelete;
  final double width;
  final double height;
  final double tilt;
  final Color? colorOverride;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final lead = entries.first;
    final accent = colorOverride ?? Color(lead.color);
    return Transform.rotate(
      angle: tilt,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (entries.length > 2)
              Positioned(
                left: 8,
                right: 3,
                top: 5,
                bottom: -3,
                child: _stackSlab(accent.withValues(alpha: .4), 17),
              ),
            if (entries.length > 1)
              Positioned(
                left: 4,
                right: 1,
                top: 2,
                bottom: -1,
                child: _stackSlab(accent.withValues(alpha: .62), 11),
              ),
            Positioned.fill(
              child: Material(
                color: AppTheme.surfaceRaised,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _openGroup(context),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          accent.withValues(alpha: .3),
                          AppTheme.surfaceRaised,
                          AppTheme.surface,
                        ],
                      ),
                      border: Border.all(color: accent.withValues(alpha: .48)),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: .16),
                          blurRadius: 18,
                          offset: const Offset(0, 9),
                        ),
                        const BoxShadow(
                          color: Color(0xAA05060D),
                          blurRadius: 10,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final compact =
                            constraints.maxWidth < 150 ||
                            constraints.maxHeight < 130;
                        final iconSize = compact ? 29.0 : 35.0;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: iconSize,
                                  height: iconSize,
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: .22),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    lead.icon,
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: compact ? 13 : 16,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                PopupMenuButton<String>(
                                  tooltip: 'Platform actions',
                                  padding: EdgeInsets.zero,
                                  onSelected: (action) {
                                    if (action == 'edit') {
                                      onEdit(lead);
                                    } else if (action == 'delete') {
                                      onDelete(lead);
                                    } else {
                                      _openGroup(context);
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    if (entries.length > 1)
                                      const PopupMenuItem(
                                        value: 'manage',
                                        child: Text('View accounts'),
                                      ),
                                    const PopupMenuItem(
                                      value: 'edit',
                                      child: Text('Edit'),
                                    ),
                                    const PopupMenuItem(
                                      value: 'delete',
                                      child: Text('Delete'),
                                    ),
                                  ],
                                  child: const Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(
                                      Icons.more_horiz_rounded,
                                      color: AppTheme.muted,
                                      size: 18,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 3),
                                if (entries.length > 1)
                                  Container(
                                    constraints: const BoxConstraints(
                                      minWidth: 22,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: .2),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      '${entries.length}',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: accent,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const Spacer(),
                            Text(
                              lead.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.ink,
                                fontSize: compact ? 12 : 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              entries.length == 1
                                  ? (lead.username.isEmpty
                                        ? 'No username saved'
                                        : lead.username)
                                  : '${entries.length} accounts · tap to view',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.muted,
                                fontSize: compact ? 9 : 10,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Icon(
                                  Icons.key_rounded,
                                  size: 12,
                                  color: accent,
                                ),
                                const SizedBox(width: 5),
                                const Expanded(
                                  child: Text(
                                    '••••••••',
                                    maxLines: 1,
                                    overflow: TextOverflow.clip,
                                    style: TextStyle(
                                      color: AppTheme.muted,
                                      letterSpacing: 1,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                                if (entries.length > 1)
                                  Icon(
                                    Icons.layers_rounded,
                                    size: 13,
                                    color: accent,
                                  ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stackSlab(Color color, double radius) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: color.withValues(alpha: .8)),
    ),
  );

  Future<void> _openGroup(BuildContext context) async {
    if (entries.length == 1) {
      await showDialog<void>(
        context: context,
        builder: (_) => _PasswordDetail(entry: entries.first),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceRaised,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(17, 15, 17, 15),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.muted.withValues(alpha: .6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 17),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${entries.first.title} accounts',
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '${entries.length}',
                    style: const TextStyle(color: AppTheme.muted),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: entries.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: Color(
                          entry.color,
                        ).withValues(alpha: .2),
                        child: Text(
                          entry.icon,
                          style: TextStyle(color: Color(entry.color)),
                        ),
                      ),
                      title: Text(
                        entry.username.isEmpty
                            ? 'No username saved'
                            : entry.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: const Text('Saved account'),
                      trailing: PopupMenuButton<String>(
                        onSelected: (action) {
                          Navigator.pop(sheetContext);
                          if (action == 'view') {
                            showDialog<void>(
                              context: context,
                              builder: (_) => _PasswordDetail(entry: entry),
                            );
                          } else if (action == 'edit') {
                            onEdit(entry);
                          } else {
                            onDelete(entry);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'view',
                            child: Text('View password'),
                          ),
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        showDialog<void>(
                          context: context,
                          builder: (_) => _PasswordDetail(entry: entry),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PasswordDetail extends StatefulWidget {
  const _PasswordDetail({required this.entry});
  final VaultEntry entry;

  @override
  State<_PasswordDetail> createState() => _PasswordDetailState();
}

class _PasswordDetailState extends State<_PasswordDetail> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: AppTheme.surfaceRaised,
    title: Text(
      widget.entry.title,
      style: const TextStyle(color: AppTheme.ink),
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'USERNAME',
          style: TextStyle(
            color: AppTheme.muted,
            fontSize: 10,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 5),
        SelectableText(
          widget.entry.username.isEmpty ? '—' : widget.entry.username,
        ),
        const SizedBox(height: 19),
        const Text(
          'PASSWORD',
          style: TextStyle(
            color: AppTheme.muted,
            fontSize: 10,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: SelectableText(
                _visible
                    ? widget.entry.password
                    : '•' * widget.entry.password.length,
              ),
            ),
            IconButton(
              onPressed: () => setState(() => _visible = !_visible),
              tooltip: _visible ? 'Hide password' : 'Show password',
              icon: Icon(
                _visible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            ),
          ],
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
