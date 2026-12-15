import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models/orbit_wallet.dart';
import '../services/orbit_wallet_service.dart';
import '../services/wallet_accounting.dart';
import '../theme/wallet_theme.dart';
import '../widgets/wallet_visuals.dart';

const _weekdayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class WalletTransactionEditor extends StatefulWidget {
  const WalletTransactionEditor({
    super.key,
    this.transaction,
    this.quick = false,
    this.initialType = 'expense',
    this.initialCategoryId,
  });

  final WalletTransaction? transaction;
  final bool quick;
  final String initialType;
  final String? initialCategoryId;

  @override
  State<WalletTransactionEditor> createState() =>
      _WalletTransactionEditorState();
}

class _WalletTransactionEditorState extends State<WalletTransactionEditor> {
  late final TextEditingController _amount;
  late final TextEditingController _merchant;
  late final TextEditingController _notes;
  late final TextEditingController _subcategory;
  late String _type;
  late String _categoryId;
  late String _currency;
  late String _paymentMethod;
  late DateTime _occurredAt;
  late bool _showMore;
  late bool _recurring;
  late int _intervalDays;
  late String _groupId;
  late String _receiptPath;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final transaction = widget.transaction;
    _amount = TextEditingController(
      text: transaction == null
          ? ''
          : (transaction.amountMinor / 100).toStringAsFixed(
              transaction.amountMinor % 100 == 0 ? 0 : 2,
            ),
    );
    _merchant = TextEditingController(text: transaction?.merchant ?? '');
    _notes = TextEditingController(text: transaction?.notes ?? '');
    _subcategory = TextEditingController(text: transaction?.subcategory ?? '');
    _type = transaction?.type ?? widget.initialType;
    _categoryId =
        transaction?.categoryId ??
        widget.initialCategoryId ??
        (widget.initialType == 'income' ? 'c_salary' : 'c_groceries');
    _currency = transaction?.currency ?? Money.eur;
    _paymentMethod = transaction?.paymentMethod ?? 'Card';
    _occurredAt = transaction == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(transaction.occurredAt);
    _showMore = !widget.quick || widget.transaction != null;
    _recurring = transaction?.recurring.enabled ?? false;
    _intervalDays = transaction?.recurring.intervalDays ?? 30;
    _groupId = transaction?.groupId ?? '';
    _receiptPath = transaction?.receiptPath ?? '';
  }

  @override
  void dispose() {
    _amount.dispose();
    _merchant.dispose();
    _notes.dispose();
    _subcategory.dispose();
    super.dispose();
  }

  Future<void> _pickReceipt() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 82,
      );
      if (file == null) return;
      setState(() => _receiptPath = file.path);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not open the image picker.');
    }
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
    );
    setState(() {
      _occurredAt = DateTime(
        date.year,
        date.month,
        date.day,
        time?.hour ?? _occurredAt.hour,
        time?.minute ?? _occurredAt.minute,
      );
    });
  }

  Future<void> _save() async {
    final minor = Money.parseMinor(_amount.text);
    if (minor == null || minor <= 0) {
      setState(() => _error = 'Enter an amount like 12.50.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final existing = widget.transaction;
    final transaction = WalletTransaction(
      id: existing?.id ?? '',
      amountMinor: minor,
      currency: _currency,
      type: _type,
      categoryId: _categoryId,
      subcategory: _subcategory.text.trim(),
      occurredAt: _occurredAt.millisecondsSinceEpoch,
      paymentMethod: _paymentMethod,
      merchant: _merchant.text.trim(),
      notes: _notes.text.trim(),
      receiptPath: _receiptPath,
      groupId: _groupId,
      recurring: WalletRecurring(
        enabled: _recurring,
        intervalDays: _intervalDays,
        nextDueAt: _recurring
            ? (existing?.recurring.enabled == true
                  ? existing!.recurring.nextDueAt
                  : _occurredAt
                        .add(Duration(days: _intervalDays))
                        .millisecondsSinceEpoch)
            : 0,
      ),
      createdAt: existing?.createdAt ?? 0,
    );
    await OrbitWalletService.instance.saveTransaction(transaction);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    final service = OrbitWalletService.instance;
    final categories = service.state.categories
        .where((category) => category.kind == _type)
        .toList();
    final groups = service.state.groups
        .where((group) => !group.archived)
        .toList();
    return Scaffold(
      backgroundColor: palette.canvas,
      body: WalletBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 14, 2),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: palette.ink),
                    ),
                    Expanded(
                      child: Text(
                        widget.transaction == null ? 'New entry' : 'Edit entry',
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _saving ? null : _save,
                      style: TextButton.styleFrom(
                        foregroundColor: palette.indigo,
                      ),
                      child: Text(_saving ? 'Saving…' : 'Save'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
                  children: [
                    _typeSelector(palette),
                    const SizedBox(height: 16),
                    _amountField(palette),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _error!,
                          style: TextStyle(color: palette.coral, fontSize: 12),
                        ),
                      ),
                    const SizedBox(height: 18),
                    Text(
                      _type == 'income' ? 'INCOME CATEGORY' : 'CATEGORY',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final category in categories)
                          _categoryChip(palette, category),
                      ],
                    ),
                    if (_showMore) ...[
                      const SizedBox(height: 18),
                      _labeledField(
                        palette,
                        'Merchant or recipient',
                        _merchant,
                        hint: _type == 'income'
                            ? 'Employer, client…'
                            : 'Shop, restaurant…',
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _pickerField(
                              palette,
                              'Date & time',
                              walletTimestamp(
                                _occurredAt.millisecondsSinceEpoch,
                                withTime: true,
                              ),
                              Icons.schedule_rounded,
                              _pickDate,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: _paymentField(palette)),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: _currencyField(palette)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _labeledField(
                              palette,
                              'Subcategory',
                              _subcategory,
                              hint: 'Optional',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _labeledField(
                        palette,
                        'Notes',
                        _notes,
                        hint: 'Anything to remember',
                        maxLines: 2,
                      ),
                      if (groups.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _groupField(palette, groups),
                      ],
                      const SizedBox(height: 14),
                      _receiptRow(palette),
                      const SizedBox(height: 6),
                      _recurringRow(palette),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: TextButton.icon(
                          onPressed: () => setState(() => _showMore = true),
                          icon: Icon(
                            Icons.tune_rounded,
                            size: 17,
                            color: palette.muted,
                          ),
                          label: Text(
                            'Add merchant, date, payment method and more',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        style: FilledButton.styleFrom(
                          backgroundColor: _type == 'income'
                              ? palette.sage
                              : palette.indigo,
                          foregroundColor: const Color(0xFF12131F),
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(15),
                          ),
                        ),
                        child: Text(
                          widget.transaction == null
                              ? 'Save entry'
                              : 'Save changes',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _typeSelector(WalletPalette palette) {
    const types = [
      ('expense', 'Expense'),
      ('income', 'Income'),
      ('transfer', 'Transfer'),
    ];
    return Row(
      children: [
        for (final type in types)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    _type = type.$1;
                    final next = OrbitWalletService.instance.state.categories
                        .where(
                          (category) =>
                              category.kind ==
                              (_type == 'income' ? 'income' : 'expense'),
                        )
                        .toList();
                    if (next.isNotEmpty &&
                        !next.any((category) => category.id == _categoryId)) {
                      _categoryId = next.first.id;
                    }
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _type == type.$1
                        ? palette.indigo.withValues(alpha: 0.18)
                        : palette.surface,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: _type == type.$1 ? palette.indigo : palette.line,
                    ),
                  ),
                  child: Text(
                    type.$2,
                    style: TextStyle(
                      color: _type == type.$1 ? palette.indigo : palette.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _amountField(WalletPalette palette) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          _currency == 'EUR' ? '€' : _currency,
          style: TextStyle(
            color: palette.muted,
            fontSize: 30,
            fontWeight: FontWeight.w300,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: _amount,
            autofocus: widget.quick,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              LengthLimitingTextInputFormatter(12),
            ],
            style: TextStyle(
              color: palette.ink,
              fontSize: 42,
              fontWeight: FontWeight.w300,
              letterSpacing: -1.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            decoration: InputDecoration(
              hintText: '0.00',
              hintStyle: TextStyle(
                color: palette.muted.withValues(alpha: 0.5),
                fontSize: 42,
                fontWeight: FontWeight.w300,
              ),
              border: InputBorder.none,
            ),
          ),
        ),
      ],
    );
  }

  Widget _categoryChip(WalletPalette palette, WalletCategory category) {
    final selected = _categoryId == category.id;
    final color = Color(category.color);
    return GestureDetector(
      onTap: () => setState(() => _categoryId = category.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.18) : palette.surface,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: selected ? color : palette.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(walletCategoryIcon(category.icon), size: 14, color: color),
            const SizedBox(width: 5),
            Text(
              category.name,
              style: TextStyle(
                color: selected ? color : palette.ink,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _labeledField(
    WalletPalette palette,
    String label,
    TextEditingController controller, {
    String? hint,
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.muted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Container(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: palette.line),
          ),
          child: TextField(
            controller: controller,
            maxLines: maxLines,
            style: TextStyle(color: palette.ink, fontSize: 13),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(color: palette.muted, fontSize: 12.5),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _pickerField(
    WalletPalette palette,
    String label,
    String value,
    IconData icon,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: palette.muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: palette.line),
            ),
            child: Row(
              children: [
                Icon(icon, size: 15, color: palette.muted),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.ink, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _paymentField(WalletPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Payment method',
          style: TextStyle(
            color: palette.muted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: palette.line),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _paymentMethod,
              isExpanded: true,
              dropdownColor: palette.raised,
              icon: Icon(
                Icons.expand_more_rounded,
                size: 18,
                color: palette.muted,
              ),
              style: TextStyle(color: palette.ink, fontSize: 12),
              items: [
                for (final method in OrbitWalletService.instance.paymentMethods)
                  DropdownMenuItem(value: method, child: Text(method)),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _paymentMethod = value);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _currencyField(WalletPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Currency',
          style: TextStyle(
            color: palette.muted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: palette.line),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _currency,
              isExpanded: true,
              dropdownColor: palette.raised,
              icon: Icon(
                Icons.expand_more_rounded,
                size: 18,
                color: palette.muted,
              ),
              style: TextStyle(color: palette.ink, fontSize: 12),
              items: [
                for (final currency in walletCurrencies)
                  DropdownMenuItem(value: currency, child: Text(currency)),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _currency = value);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _groupField(WalletPalette palette, List<WalletGroup> groups) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Group link',
          style: TextStyle(
            color: palette.muted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: palette.line),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _groupId.isEmpty ? '' : _groupId,
              isExpanded: true,
              dropdownColor: palette.raised,
              icon: Icon(
                Icons.expand_more_rounded,
                size: 18,
                color: palette.muted,
              ),
              style: TextStyle(color: palette.ink, fontSize: 12),
              items: [
                const DropdownMenuItem(value: '', child: Text('No group')),
                for (final group in groups)
                  DropdownMenuItem(value: group.id, child: Text(group.name)),
              ],
              onChanged: (value) => setState(() => _groupId = value ?? ''),
            ),
          ),
        ),
      ],
    );
  }

  Widget _receiptRow(WalletPalette palette) {
    return WalletSurface(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      child: Row(
        children: [
          Icon(Icons.receipt_long_rounded, size: 18, color: palette.muted),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              _receiptPath.isEmpty
                  ? 'Attach a receipt'
                  : _receiptPath.split(RegExp(r'[/\\]')).last,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _receiptPath.isEmpty ? palette.muted : palette.ink,
                fontSize: 12,
              ),
            ),
          ),
          if (_receiptPath.isNotEmpty)
            IconButton(
              onPressed: () => setState(() => _receiptPath = ''),
              icon: Icon(Icons.close_rounded, size: 17, color: palette.muted),
            ),
          TextButton(
            onPressed: _pickReceipt,
            child: Text(_receiptPath.isEmpty ? 'Choose' : 'Change'),
          ),
        ],
      ),
    );
  }

  Widget _recurringRow(WalletPalette palette) {
    return WalletSurface(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 4),
      child: Column(
        children: [
          SwitchListTile.adaptive(
            value: _recurring,
            onChanged: (value) => setState(() => _recurring = value),
            contentPadding: EdgeInsets.zero,
            activeThumbColor: palette.indigo,
            title: Text(
              'Repeat automatically',
              style: TextStyle(color: palette.ink, fontSize: 12.5),
            ),
            subtitle: Text(
              'Creates the next entry when it becomes due.',
              style: TextStyle(color: palette.muted, fontSize: 10.5),
            ),
          ),
          if (_recurring)
            Row(
              children: [
                Text(
                  'Every',
                  style: TextStyle(color: palette.muted, fontSize: 11),
                ),
                const SizedBox(width: 8),
                DropdownButton<int>(
                  value: _intervalDays,
                  dropdownColor: palette.raised,
                  underline: const SizedBox.shrink(),
                  style: TextStyle(color: palette.ink, fontSize: 12),
                  items: const [
                    DropdownMenuItem(value: 7, child: Text('week')),
                    DropdownMenuItem(value: 14, child: Text('2 weeks')),
                    DropdownMenuItem(value: 30, child: Text('month')),
                    DropdownMenuItem(value: 365, child: Text('year')),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _intervalDays = value);
                  },
                ),
                const Spacer(),
              ],
            ),
        ],
      ),
    );
  }
}

Future<WalletBudget?> showWalletBudgetEditor(
  BuildContext context, {
  WalletBudget? budget,
}) => showModalBottomSheet<WalletBudget>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _WalletBudgetSheet(budget: budget),
);

class _WalletBudgetSheet extends StatefulWidget {
  const _WalletBudgetSheet({this.budget});
  final WalletBudget? budget;

  @override
  State<_WalletBudgetSheet> createState() => _WalletBudgetSheetState();
}

class _WalletBudgetSheetState extends State<_WalletBudgetSheet> {
  late final TextEditingController _name;
  late final TextEditingController _amount;
  late final TextEditingController _savings;
  late String _scope;
  late String _categoryId;
  late int _threshold;
  late bool _carry;
  String? _error;

  @override
  void initState() {
    super.initState();
    final budget = widget.budget;
    _name = TextEditingController(text: budget?.name ?? 'Monthly budget');
    _amount = TextEditingController(
      text: budget == null ? '' : (budget.amountMinor / 100).toStringAsFixed(2),
    );
    _savings = TextEditingController(
      text: budget == null || budget.savingsTargetMinor == 0
          ? ''
          : (budget.savingsTargetMinor / 100).toStringAsFixed(2),
    );
    _scope = budget?.scope ?? 'monthly';
    _categoryId = budget?.categoryId ?? 'c_groceries';
    _threshold = budget?.thresholdPercent ?? 80;
    _carry = budget?.carryForward ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _savings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    final now = DateTime.now();
    final categories = OrbitWalletService.instance.state.categories
        .where((category) => category.kind == 'expense')
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border.all(color: palette.line),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
              const SizedBox(height: 14),
              Text(
                widget.budget == null ? 'New budget' : 'Edit budget',
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 7,
                children: [
                  for (final scope in const [
                    ('monthly', 'Monthly'),
                    ('weekly', 'Weekly'),
                    ('category', 'Category'),
                    ('custom', 'Custom'),
                  ])
                    WalletPill(
                      label: scope.$2,
                      selected: _scope == scope.$1,
                      onTap: () => setState(() => _scope = scope.$1),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _name,
                style: TextStyle(color: palette.ink),
                decoration: const InputDecoration(labelText: 'Budget name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                style: TextStyle(color: palette.ink),
                decoration: const InputDecoration(
                  labelText: 'Budget amount (EUR)',
                ),
              ),
              if (_scope == 'category') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _categoryId,
                  dropdownColor: palette.raised,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: [
                    for (final category in categories)
                      DropdownMenuItem(
                        value: category.id,
                        child: Text(category.name),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _categoryId = value);
                  },
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Warning threshold: $_threshold%',
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
              Slider(
                value: _threshold.toDouble(),
                min: 40,
                max: 100,
                divisions: 12,
                activeColor: palette.indigo,
                label: '$_threshold%',
                onChanged: (value) =>
                    setState(() => _threshold = value.round()),
              ),
              TextField(
                controller: _savings,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                style: TextStyle(color: palette.ink),
                decoration: const InputDecoration(
                  labelText: 'Savings target (optional)',
                ),
              ),
              SwitchListTile.adaptive(
                value: _carry,
                onChanged: (value) => setState(() => _carry = value),
                activeThumbColor: palette.indigo,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Carry forward underspending',
                  style: TextStyle(color: palette.ink, fontSize: 12.5),
                ),
                subtitle: Text(
                  'Adds the previous period remainder once.',
                  style: TextStyle(color: palette.muted, fontSize: 10.5),
                ),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: palette.coral, fontSize: 12),
                ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.indigo,
                    foregroundColor: const Color(0xFF12131F),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () {
                    final minor = Money.parseMinor(_amount.text);
                    if (minor == null || minor <= 0) {
                      setState(() => _error = 'Enter a valid amount.');
                      return;
                    }
                    final start = _scope == 'weekly'
                        ? WalletAccounting.weekStart(now)
                        : WalletAccounting.monthStart(now);
                    final end = _scope == 'weekly'
                        ? WalletAccounting.weekEnd(now)
                        : WalletAccounting.monthEnd(now);
                    Navigator.of(context).pop(
                      WalletBudget(
                        id: widget.budget?.id ?? '',
                        name: _name.text.trim().isEmpty
                            ? 'Budget'
                            : _name.text.trim(),
                        scope: _scope,
                        categoryId: _scope == 'category' ? _categoryId : '',
                        amountMinor: minor,
                        startAt:
                            widget.budget?.startAt ??
                            start.millisecondsSinceEpoch,
                        endAt:
                            widget.budget?.endAt ?? end.millisecondsSinceEpoch,
                        thresholdPercent: _threshold,
                        carryForward: _carry,
                        savingsTargetMinor:
                            Money.parseMinor(_savings.text) ?? 0,
                        createdAt: widget.budget?.createdAt ?? 0,
                      ),
                    );
                  },
                  child: Text(
                    widget.budget == null ? 'Create budget' : 'Save budget',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showWalletCategoryEditor(
  BuildContext context, {
  WalletCategory? category,
  String kind = 'expense',
}) async {
  final palette = WalletPalette.of(context);
  final name = TextEditingController(text: category?.name ?? '');
  final service = OrbitWalletService.instance;
  var icon = category?.icon ?? 'category';
  var color = category == null
      ? walletColorChoices.first
      : Color(category.color);
  var selectedKind = category?.kind ?? kind;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                category == null ? 'New category' : 'Edit category',
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: name,
                style: TextStyle(color: palette.ink),
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  WalletPill(
                    label: 'Expense',
                    selected: selectedKind == 'expense',
                    onTap: () => setState(() => selectedKind = 'expense'),
                  ),
                  const SizedBox(width: 8),
                  WalletPill(
                    label: 'Income',
                    selected: selectedKind == 'income',
                    onTap: () => setState(() => selectedKind = 'income'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final key in walletIconChoices)
                    GestureDetector(
                      onTap: () => setState(() => icon = key),
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: icon == key
                              ? color.withValues(alpha: 0.18)
                              : palette.raised,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: icon == key ? color : palette.line,
                          ),
                        ),
                        child: Icon(
                          walletCategoryIcon(key),
                          size: 19,
                          color: icon == key ? color : palette.muted,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                children: [
                  for (final choice in walletColorChoices)
                    GestureDetector(
                      onTap: () => setState(() => color = choice),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: choice,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: color == choice
                                ? palette.ink
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.indigo,
                    foregroundColor: const Color(0xFF12131F),
                  ),
                  onPressed: () async {
                    final trimmed = name.text.trim();
                    if (trimmed.isEmpty) return;
                    await service.saveCategory(
                      WalletCategory(
                        id: category?.id ?? '',
                        name: trimmed,
                        icon: icon,
                        color: color.toARGB32(),
                        kind: selectedKind,
                        builtIn: category?.builtIn ?? false,
                      ),
                    );
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  child: const Text('Save category'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<WalletFriend?> showWalletFriendEditor(
  BuildContext context, {
  WalletFriend? friend,
}) async {
  final palette = WalletPalette.of(context);
  final name = TextEditingController(text: friend?.name ?? '');
  final contact = TextEditingController(text: friend?.contact ?? '');
  return showDialog<WalletFriend>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: palette.surface,
      title: Text(
        friend == null ? 'Add friend' : 'Edit friend',
        style: TextStyle(color: palette.ink, fontSize: 17),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: name,
            autofocus: true,
            style: TextStyle(color: palette.ink),
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: contact,
            style: TextStyle(color: palette.ink),
            decoration: const InputDecoration(labelText: 'Contact (optional)'),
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
            final trimmed = name.text.trim();
            if (trimmed.isEmpty) return;
            Navigator.pop(
              context,
              WalletFriend(
                id: friend?.id ?? '',
                name: trimmed,
                contact: contact.text.trim(),
                avatarPath: friend?.avatarPath ?? '',
                archived: friend?.archived ?? false,
                createdAt: friend?.createdAt ?? 0,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

Future<WalletGroup?> showWalletGroupEditor(
  BuildContext context, {
  WalletGroup? group,
}) async {
  final palette = WalletPalette.of(context);
  final service = OrbitWalletService.instance;
  final name = TextEditingController(text: group?.name ?? '');
  var purpose = group?.purpose ?? walletGroupPurposes.first;
  final selected = <String>{...?group?.participantIds};
  final friends = service.state.friends
      .where((friend) => !friend.archived)
      .toList();
  return showModalBottomSheet<WalletGroup>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                group == null ? 'New group' : 'Edit group',
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: name,
                style: TextStyle(color: palette.ink),
                decoration: const InputDecoration(labelText: 'Group name'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: purpose,
                dropdownColor: palette.raised,
                decoration: const InputDecoration(labelText: 'Purpose'),
                items: [
                  for (final item in walletGroupPurposes)
                    DropdownMenuItem(value: item, child: Text(item)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => purpose = value);
                },
              ),
              const SizedBox(height: 14),
              Text(
                'PARTICIPANTS',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              if (friends.isEmpty)
                Text(
                  'Add friends first to include them in a group.',
                  style: TextStyle(color: palette.muted, fontSize: 11.5),
                )
              else
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    for (final friend in friends)
                      WalletPill(
                        label: friend.name,
                        selected: selected.contains(friend.id),
                        onTap: () => setState(() {
                          if (!selected.add(friend.id)) {
                            selected.remove(friend.id);
                          }
                        }),
                      ),
                  ],
                ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.indigo,
                    foregroundColor: const Color(0xFF12131F),
                  ),
                  onPressed: () {
                    final trimmed = name.text.trim();
                    if (trimmed.isEmpty) return;
                    Navigator.pop(
                      context,
                      WalletGroup(
                        id: group?.id ?? '',
                        name: trimmed,
                        purpose: purpose,
                        participantIds: selected.toList(),
                        archived: group?.archived ?? false,
                        createdAt: group?.createdAt ?? 0,
                      ),
                    );
                  },
                  child: const Text('Save group'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class WalletSharedExpenseEditor extends StatefulWidget {
  const WalletSharedExpenseEditor({
    super.key,
    this.expense,
    this.groupId = '',
    this.tabId = '',
  });

  final WalletSharedExpense? expense;
  final String groupId;
  final String tabId;

  @override
  State<WalletSharedExpenseEditor> createState() =>
      _WalletSharedExpenseEditorState();
}

class _WalletSharedExpenseEditorState extends State<WalletSharedExpenseEditor> {
  late final TextEditingController _description;
  late final TextEditingController _total;
  late final TextEditingController _notes;
  late String _paidBy;
  late String _groupId;
  late String _splitMethod;
  late DateTime _date;
  final Map<String, TextEditingController> _custom = {};
  final Set<String> _participants = {};
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final expense = widget.expense;
    _description = TextEditingController(text: expense?.description ?? '');
    _total = TextEditingController(
      text: expense == null
          ? ''
          : (expense.totalMinor / 100).toStringAsFixed(2),
    );
    _notes = TextEditingController(text: expense?.notes ?? '');
    _paidBy = expense?.paidBy ?? 'me';
    _groupId = expense?.groupId ?? widget.groupId;
    _splitMethod = expense?.splitMethod ?? 'equal';
    _date = expense == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(expense.occurredAt);
    _participants.addAll(expense?.participantIds ?? const ['me']);
    if (expense != null) {
      for (final share in expense.shares) {
        _custom[share.participantId] = TextEditingController(
          text: _splitMethod == 'percentage'
              ? (Money.basisPoints(share.amountMinor, expense.totalMinor) / 100)
                    .toStringAsFixed(2)
              : (share.amountMinor / 100).toStringAsFixed(2),
        );
      }
    }
  }

  @override
  void dispose() {
    _description.dispose();
    _total.dispose();
    _notes.dispose();
    for (final controller in _custom.values) {
      controller.dispose();
    }
    super.dispose();
  }

  List<String> get _availableParticipants => [
    'me',
    ...OrbitWalletService.instance.state.friends
        .where((friend) => !friend.archived)
        .map((friend) => friend.id),
  ];

  TextEditingController _controllerFor(String id) =>
      _custom.putIfAbsent(id, () => TextEditingController());

  int get _totalMinor => Money.parseMinor(_total.text) ?? 0;

  List<WalletShare> _buildShares() {
    final ids = _participants.toList()..sort();
    if (_splitMethod == 'equal') {
      return WalletAccounting.equalSplit(_totalMinor, ids);
    }
    if (_splitMethod == 'percentage') {
      final percentages = <String, int>{};
      for (final id in ids) {
        final value =
            double.tryParse(_controllerFor(id).text.replaceAll(',', '.')) ?? 0;
        percentages[id] = (value * 100).round();
      }
      return WalletAccounting.percentageSplit(_totalMinor, percentages) ??
          const [];
    }
    return [
      for (final id in ids)
        WalletShare(
          participantId: id,
          amountMinor: Money.parseMinor(_controllerFor(id).text) ?? 0,
        ),
    ];
  }

  Future<void> _save() async {
    if (_description.text.trim().isEmpty) {
      setState(() => _error = 'Describe the shared expense.');
      return;
    }
    if (_totalMinor <= 0) {
      setState(() => _error = 'Enter a total amount.');
      return;
    }
    if (_participants.isEmpty) {
      setState(() => _error = 'Select at least one participant.');
      return;
    }
    final shares = _buildShares();
    if (shares.isEmpty) {
      setState(
        () => _error = _splitMethod == 'percentage'
            ? 'Percentages must add up to 100%.'
            : 'Enter a valid share for each participant.',
      );
      return;
    }
    final expense = WalletSharedExpense(
      id: widget.expense?.id ?? '',
      description: _description.text.trim(),
      totalMinor: _totalMinor,
      paidBy: _paidBy,
      participantIds: _participants.toList(),
      shares: shares,
      splitMethod: _splitMethod,
      occurredAt: _date.millisecondsSinceEpoch,
      groupId: _groupId,
      tabId: widget.tabId,
      notes: _notes.text.trim(),
      createdAt: widget.expense?.createdAt ?? 0,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await OrbitWalletService.instance.saveSharedExpense(expense);
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    final service = OrbitWalletService.instance;
    final friends = service.state.friends
        .where((friend) => !friend.archived)
        .toList();
    final groups = service.state.groups
        .where((group) => !group.archived)
        .toList();
    final shares = _buildShares();
    final allocated = shares.fold(0, (sum, share) => sum + share.amountMinor);
    return Scaffold(
      backgroundColor: palette.canvas,
      body: WalletBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 14, 2),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: palette.ink),
                    ),
                    Expanded(
                      child: Text(
                        widget.expense == null
                            ? 'Shared expense'
                            : 'Edit shared expense',
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _saving ? null : _save,
                      style: TextButton.styleFrom(
                        foregroundColor: palette.indigo,
                      ),
                      child: Text(_saving ? 'Saving…' : 'Save'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
                  children: [
                    TextField(
                      controller: _description,
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'What was it for?',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _total,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 28,
                        fontWeight: FontWeight.w300,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Total amount (EUR)',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'PAID BY',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 7,
                      children: [
                        WalletPill(
                          label: 'You',
                          selected: _paidBy == 'me',
                          onTap: () => setState(() => _paidBy = 'me'),
                        ),
                        for (final friend in friends)
                          WalletPill(
                            label: friend.name,
                            selected: _paidBy == friend.id,
                            onTap: () => setState(() {
                              _paidBy = friend.id;
                              _participants.add(friend.id);
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'PARTICIPANTS',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final id in _availableParticipants)
                          WalletPill(
                            label: id == 'me'
                                ? 'You'
                                : service.state.displayName(id),
                            selected: _participants.contains(id),
                            onTap: () => setState(() {
                              if (!_participants.add(id)) {
                                _participants.remove(id);
                              }
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'SPLIT',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final method in const [
                          ('equal', 'Equally'),
                          ('custom', 'Custom'),
                          ('percentage', 'Percentage'),
                          ('item', 'By item'),
                          ('unequal', 'Unequal'),
                        ])
                          WalletPill(
                            label: method.$2,
                            selected: _splitMethod == method.$1,
                            onTap: () =>
                                setState(() => _splitMethod = method.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_splitMethod == 'equal')
                      for (final share in shares)
                        _shareRow(
                          palette,
                          share.participantId,
                          Money.format(share.amountMinor),
                        )
                    else
                      for (final id in (_participants.toList()..sort()))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  id == 'me'
                                      ? 'You'
                                      : service.state.displayName(id),
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 110,
                                child: TextField(
                                  controller: _controllerFor(id),
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                      RegExp(r'[0-9.,]'),
                                    ),
                                  ],
                                  textAlign: TextAlign.right,
                                  onChanged: (_) => setState(() {}),
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 13,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText: _splitMethod == 'percentage'
                                        ? '%'
                                        : '0.00',
                                    suffixText: _splitMethod == 'percentage'
                                        ? '%'
                                        : '€',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    const SizedBox(height: 6),
                    Text(
                      'Allocated ${Money.format(allocated)} of ${Money.format(_totalMinor)}',
                      style: TextStyle(
                        color: allocated == _totalMinor
                            ? palette.sage
                            : palette.amber,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (groups.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue: _groupId,
                        dropdownColor: palette.raised,
                        decoration: const InputDecoration(labelText: 'Group'),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('No group'),
                          ),
                          for (final group in groups)
                            DropdownMenuItem(
                              value: group.id,
                              child: Text(group.name),
                            ),
                        ],
                        onChanged: (value) =>
                            setState(() => _groupId = value ?? ''),
                      ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _notes,
                      maxLines: 2,
                      style: TextStyle(color: palette.ink),
                      decoration: const InputDecoration(
                        labelText: 'Notes (optional)',
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _error!,
                          style: TextStyle(color: palette.coral, fontSize: 12),
                        ),
                      ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        style: FilledButton.styleFrom(
                          backgroundColor: palette.indigo,
                          foregroundColor: const Color(0xFF12131F),
                          padding: const EdgeInsets.symmetric(vertical: 15),
                        ),
                        child: const Text('Save shared expense'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _shareRow(WalletPalette palette, String id, String amount) {
    final service = OrbitWalletService.instance;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              id == 'me' ? 'You' : service.state.displayName(id),
              style: TextStyle(color: palette.ink, fontSize: 12.5),
            ),
          ),
          Text(
            amount,
            style: TextStyle(
              color: palette.muted,
              fontSize: 12.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class WalletTabEditor extends StatefulWidget {
  const WalletTabEditor({super.key, this.tab});
  final WalletTab? tab;

  @override
  State<WalletTabEditor> createState() => _WalletTabEditorState();
}

class _WalletTabEditorState extends State<WalletTabEditor> {
  late final TextEditingController _name;
  late String _friendId;
  late String _groupId;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.tab?.name ?? '');
    _friendId = widget.tab?.friendId ?? '';
    _groupId = widget.tab?.groupId ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = WalletPalette.of(context);
    final service = OrbitWalletService.instance;
    final friends = service.state.friends
        .where((friend) => !friend.archived)
        .toList();
    final groups = service.state.groups
        .where((group) => !group.archived)
        .toList();
    return Scaffold(
      backgroundColor: palette.canvas,
      body: WalletBackdrop(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: palette.ink),
                  ),
                  Text(
                    widget.tab == null ? 'New tab' : 'Edit tab',
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                style: TextStyle(color: palette.ink),
                decoration: const InputDecoration(labelText: 'Tab name'),
              ),
              const SizedBox(height: 16),
              Text(
                'TAB IS FOR',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final friend in friends)
                    WalletPill(
                      label: friend.name,
                      selected: _friendId == friend.id && _groupId.isEmpty,
                      onTap: () => setState(() {
                        _friendId = friend.id;
                        _groupId = '';
                      }),
                    ),
                  for (final group in groups)
                    WalletPill(
                      label: group.name,
                      selected: _groupId == group.id,
                      onTap: () => setState(() {
                        _groupId = group.id;
                        _friendId = '';
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.indigo,
                    foregroundColor: const Color(0xFF12131F),
                  ),
                  onPressed: () {
                    if (_name.text.trim().isEmpty) return;
                    if (_friendId.isEmpty && _groupId.isEmpty) return;
                    Navigator.pop(
                      context,
                      WalletTab(
                        id: widget.tab?.id ?? '',
                        name: _name.text.trim(),
                        friendId: _friendId,
                        groupId: _groupId,
                        closed: widget.tab?.closed ?? false,
                        entries: widget.tab?.entries ?? const [],
                        createdAt: widget.tab?.createdAt ?? 0,
                      ),
                    );
                  },
                  child: Text(widget.tab == null ? 'Create tab' : 'Save tab'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small dialog for ledgers and repayment entry.
Future<({String kind, int amountMinor, String description, bool positive})?>
showWalletLedgerEntryDialog(
  BuildContext context, {
  String defaultKind = 'expense',
}) async {
  final palette = WalletPalette.of(context);
  final amount = TextEditingController();
  final description = TextEditingController();
  var kind = defaultKind;
  var positive = true;
  return showDialog<
    ({String kind, int amountMinor, String description, bool positive})
  >(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text(
          'Add ledger entry',
          style: TextStyle(color: palette.ink, fontSize: 17),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final option in const [
                    ('expense', 'Expense'),
                    ('contribution', 'Contribution'),
                    ('repayment', 'Repayment'),
                    ('adjustment', 'Adjustment'),
                    ('note', 'Note'),
                  ])
                    WalletPill(
                      label: option.$2,
                      selected: kind == option.$1,
                      onTap: () => setState(() => kind = option.$1),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                style: TextStyle(color: palette.ink),
                decoration: InputDecoration(
                  labelText: kind == 'note' ? 'Amount (optional)' : 'Amount',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: description,
                style: TextStyle(color: palette.ink),
                decoration: const InputDecoration(labelText: 'Description'),
              ),
              if (kind == 'adjustment')
                SwitchListTile.adaptive(
                  value: positive,
                  onChanged: (value) => setState(() => positive = value),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    positive
                        ? 'Increases what they owe'
                        : 'Reduces what they owe',
                    style: TextStyle(color: palette.ink, fontSize: 11.5),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: TextStyle(color: palette.muted)),
          ),
          TextButton(
            onPressed: () {
              final minor = Money.parseMinor(amount.text) ?? 0;
              if (kind != 'note' && minor <= 0) return;
              Navigator.pop(context, (
                kind: kind,
                amountMinor: minor,
                description: description.text.trim(),
                positive: positive,
              ));
            },
            child: const Text('Add'),
          ),
        ],
      ),
    ),
  );
}

String walletWeekday(int weekday) => _weekdayLabels[(weekday - 1).clamp(0, 6)];
