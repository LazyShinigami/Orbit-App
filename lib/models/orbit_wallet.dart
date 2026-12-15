import 'dart:convert';
import 'dart:math' as math;

/// Integer minor-unit money helpers. All financial arithmetic in Orbit Wallet
/// stays on integers; this file never converts balances through `double`.
class Money {
  Money._();

  static const eur = 'EUR';

  /// Parses user input such as `12`, `12.5`, `12,50`, `€12.50` into cents.
  /// Returns null for malformed or negative input.
  static int? parseMinor(String input) {
    var text = input.trim().replaceAll(' ', '').replaceAll(',', '.');
    if (text.contains('-')) return null;
    text = text.replaceAll(RegExp(r'[^0-9.]'), '');
    if (text.isEmpty || text == '.') return null;
    final parts = text.split('.');
    if (parts.length > 2) return null;
    final whole = parts.first.isEmpty ? '0' : parts.first;
    var fraction = parts.length == 2 ? parts[1] : '';
    if (fraction.length > 2) fraction = fraction.substring(0, 2);
    fraction = fraction.padRight(2, '0');
    final major = int.tryParse(whole);
    final minor = int.tryParse(fraction);
    if (major == null || minor == null) return null;
    return major * 100 + minor;
  }

  /// Formats minor units without locale dependencies.
  static String format(int minor, {String currency = eur, bool sign = false}) {
    final negative = minor < 0;
    final abs = minor.abs();
    final whole = abs ~/ 100;
    final cents = (abs % 100).toString().padLeft(2, '0');
    final grouped = _group(whole);
    final prefix = negative ? '−' : (sign ? '+' : '');
    return '$prefix${_symbol(currency)}$grouped.$cents';
  }

  static String formatWhole(
    int minor, {
    String currency = eur,
    bool sign = false,
  }) {
    final negative = minor < 0;
    final abs = minor.abs();
    final whole = abs ~/ 100;
    final prefix = negative ? '−' : (sign ? '+' : '');
    return '$prefix${_symbol(currency)}${_group(whole)}';
  }

  static String _group(int value) {
    final digits = value.toString();
    final buffer = StringBuffer();
    for (var index = 0; index < digits.length; index++) {
      if (index > 0 && (digits.length - index) % 3 == 0) buffer.write(',');
      buffer.write(digits[index]);
    }
    return buffer.toString();
  }

  static String _symbol(String currency) =>
      currency == eur ? '€' : '$currency ';

  static int percent(int part, int whole) {
    if (whole <= 0) return 0;
    if (part <= 0) return 0;
    return ((part * 100 + whole ~/ 2) ~/ whole).clamp(0, 999);
  }

  /// Ratio in hundredths of a percent (e.g. 5234 = 52.34%).
  static int basisPoints(int part, int whole) {
    if (whole == 0) return 0;
    return ((part * 10000 + whole ~/ 2) ~/ whole);
  }
}

int _int(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

String _str(dynamic value, [String fallback = '']) =>
    value is String ? value : (value?.toString() ?? fallback);

bool _bool(dynamic value, [bool fallback = false]) =>
    value is bool ? value : fallback;

List<String> _strings(dynamic value) => (value is List)
    ? value.map((entry) => entry.toString()).toList()
    : <String>[];

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

const walletPaymentMethods = <String>[
  'Card',
  'Cash',
  'Bank transfer',
  'Direct debit',
  'Mobile wallet',
  'Other',
];

const walletCurrencies = <String>['EUR', 'USD', 'GBP', 'CHF', 'SEK', 'PLN'];

const walletGroupPurposes = <String>[
  'Flatmates',
  'Trip',
  'Holiday',
  'Shared subscription',
  'Dinner',
  'Event',
  'Custom',
];

class WalletCategory {
  const WalletCategory({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    required this.kind,
    this.builtIn = false,
  });

  final String id;
  final String name;
  final String icon;
  final int color;
  final String kind; // expense | income
  final bool builtIn;

  factory WalletCategory.fromJson(Map<String, dynamic> json) => WalletCategory(
    id: _str(json['id']),
    name: _str(json['name'], 'Other'),
    icon: _str(json['icon'], 'category'),
    color: _int(json['color'], 0xFFC7B8FF),
    kind: _str(json['kind'], 'expense'),
    builtIn: _bool(json['builtIn']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'icon': icon,
    'color': color,
    'kind': kind,
    'builtIn': builtIn,
  };

  WalletCategory copyWith({String? name, String? icon, int? color}) =>
      WalletCategory(
        id: id,
        name: name ?? this.name,
        icon: icon ?? this.icon,
        color: color ?? this.color,
        kind: kind,
        builtIn: builtIn,
      );
}

/// Optional recurring configuration. The service materialises due occurrences;
/// it never stores fabricated future transactions.
class WalletRecurring {
  const WalletRecurring({
    this.enabled = false,
    this.intervalDays = 30,
    this.nextDueAt = 0,
  });

  final bool enabled;
  final int intervalDays;
  final int nextDueAt;

  factory WalletRecurring.fromJson(Map<String, dynamic> json) =>
      WalletRecurring(
        enabled: _bool(json['enabled']),
        intervalDays: math.max(1, _int(json['intervalDays'], 30)),
        nextDueAt: _int(json['nextDueAt']),
      );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'intervalDays': intervalDays,
    'nextDueAt': nextDueAt,
  };
}

class WalletTransaction {
  const WalletTransaction({
    required this.id,
    required this.amountMinor,
    required this.type,
    required this.categoryId,
    required this.occurredAt,
    this.currency = Money.eur,
    this.subcategory = '',
    this.paymentMethod = 'Card',
    this.merchant = '',
    this.notes = '',
    this.receiptPath = '',
    this.groupId = '',
    this.tabId = '',
    this.recurring = const WalletRecurring(),
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  final String id;
  final int amountMinor; // always positive; `type` carries direction
  final String currency;
  final String type; // expense | income | transfer
  final String categoryId;
  final String subcategory;
  final int occurredAt;
  final String paymentMethod;
  final String merchant;
  final String notes;
  final String receiptPath;
  final String groupId;
  final String tabId;
  final WalletRecurring recurring;
  final int createdAt;
  final int updatedAt;

  bool get isExpense => type == 'expense';
  bool get isIncome => type == 'income';
  bool get isTransfer => type == 'transfer';
  int get signedMinor => type == 'income' ? amountMinor : amountMinor;

  factory WalletTransaction.fromJson(Map<String, dynamic> json) =>
      WalletTransaction(
        id: _str(json['id']),
        amountMinor: _int(json['amountMinor']).abs(),
        currency: _str(json['currency'], Money.eur),
        type: _str(json['type'], 'expense'),
        categoryId: _str(json['categoryId']),
        subcategory: _str(json['subcategory']),
        occurredAt: _int(json['occurredAt']),
        paymentMethod: _str(json['paymentMethod'], 'Card'),
        merchant: _str(json['merchant']),
        notes: _str(json['notes']),
        receiptPath: _str(json['receiptPath']),
        groupId: _str(json['groupId']),
        tabId: _str(json['tabId']),
        recurring: WalletRecurring.fromJson(_map(json['recurring'])),
        createdAt: _int(json['createdAt']),
        updatedAt: _int(json['updatedAt']),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'amountMinor': amountMinor,
    'currency': currency,
    'type': type,
    'categoryId': categoryId,
    'subcategory': subcategory,
    'occurredAt': occurredAt,
    'paymentMethod': paymentMethod,
    'merchant': merchant,
    'notes': notes,
    'receiptPath': receiptPath,
    'groupId': groupId,
    'tabId': tabId,
    'recurring': recurring.toJson(),
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  WalletTransaction copyWith({
    int? amountMinor,
    String? currency,
    String? type,
    String? categoryId,
    String? subcategory,
    int? occurredAt,
    String? paymentMethod,
    String? merchant,
    String? notes,
    String? receiptPath,
    String? groupId,
    String? tabId,
    WalletRecurring? recurring,
  }) => WalletTransaction(
    id: id,
    amountMinor: amountMinor ?? this.amountMinor,
    currency: currency ?? this.currency,
    type: type ?? this.type,
    categoryId: categoryId ?? this.categoryId,
    subcategory: subcategory ?? this.subcategory,
    occurredAt: occurredAt ?? this.occurredAt,
    paymentMethod: paymentMethod ?? this.paymentMethod,
    merchant: merchant ?? this.merchant,
    notes: notes ?? this.notes,
    receiptPath: receiptPath ?? this.receiptPath,
    groupId: groupId ?? this.groupId,
    tabId: tabId ?? this.tabId,
    recurring: recurring ?? this.recurring,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

class WalletBudget {
  const WalletBudget({
    required this.id,
    required this.name,
    required this.scope,
    required this.amountMinor,
    required this.startAt,
    required this.endAt,
    this.categoryId = '',
    this.thresholdPercent = 80,
    this.carryForward = false,
    this.savingsTargetMinor = 0,
    this.createdAt = 0,
  });

  final String id;
  final String name;
  final String scope; // monthly | weekly | category | custom
  final String categoryId;
  final int amountMinor;
  final int startAt;
  final int endAt;
  final int thresholdPercent;
  final bool carryForward;
  final int savingsTargetMinor;
  final int createdAt;

  bool get isMonthly => scope == 'monthly';
  bool get isWeekly => scope == 'weekly';
  bool get isCategory => scope == 'category';

  factory WalletBudget.fromJson(Map<String, dynamic> json) => WalletBudget(
    id: _str(json['id']),
    name: _str(json['name'], 'Budget'),
    scope: _str(json['scope'], 'monthly'),
    categoryId: _str(json['categoryId']),
    amountMinor: _int(json['amountMinor']).abs(),
    startAt: _int(json['startAt']),
    endAt: _int(json['endAt']),
    thresholdPercent: _int(json['thresholdPercent'], 80).clamp(1, 100),
    carryForward: _bool(json['carryForward']),
    savingsTargetMinor: _int(json['savingsTargetMinor']).abs(),
    createdAt: _int(json['createdAt']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'scope': scope,
    'categoryId': categoryId,
    'amountMinor': amountMinor,
    'startAt': startAt,
    'endAt': endAt,
    'thresholdPercent': thresholdPercent,
    'carryForward': carryForward,
    'savingsTargetMinor': savingsTargetMinor,
    'createdAt': createdAt,
  };
}

class WalletFriend {
  const WalletFriend({
    required this.id,
    required this.name,
    this.contact = '',
    this.avatarPath = '',
    this.archived = false,
    this.createdAt = 0,
  });

  final String id;
  final String name;
  final String contact;
  final String avatarPath;
  final bool archived;
  final int createdAt;

  factory WalletFriend.fromJson(Map<String, dynamic> json) => WalletFriend(
    id: _str(json['id']),
    name: _str(json['name'], 'Friend'),
    contact: _str(json['contact']),
    avatarPath: _str(json['avatarPath']),
    archived: _bool(json['archived']),
    createdAt: _int(json['createdAt']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'contact': contact,
    'avatarPath': avatarPath,
    'archived': archived,
    'createdAt': createdAt,
  };

  WalletFriend copyWith({String? name, String? contact, bool? archived}) =>
      WalletFriend(
        id: id,
        name: name ?? this.name,
        contact: contact ?? this.contact,
        avatarPath: avatarPath,
        archived: archived ?? this.archived,
        createdAt: createdAt,
      );
}

class WalletGroup {
  const WalletGroup({
    required this.id,
    required this.name,
    required this.purpose,
    required this.participantIds,
    this.archived = false,
    this.createdAt = 0,
  });

  final String id;
  final String name;
  final String purpose;
  final List<String> participantIds; // friend ids; the user is implicit
  final bool archived;
  final int createdAt;

  factory WalletGroup.fromJson(Map<String, dynamic> json) => WalletGroup(
    id: _str(json['id']),
    name: _str(json['name'], 'Group'),
    purpose: _str(json['purpose'], 'Custom'),
    participantIds: _strings(json['participantIds']),
    archived: _bool(json['archived']),
    createdAt: _int(json['createdAt']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'purpose': purpose,
    'participantIds': participantIds,
    'archived': archived,
    'createdAt': createdAt,
  };

  WalletGroup copyWith({
    String? name,
    String? purpose,
    List<String>? participantIds,
    bool? archived,
  }) => WalletGroup(
    id: id,
    name: name ?? this.name,
    purpose: purpose ?? this.purpose,
    participantIds: participantIds ?? this.participantIds,
    archived: archived ?? this.archived,
    createdAt: createdAt,
  );
}

class WalletShare {
  const WalletShare({required this.participantId, required this.amountMinor});

  final String participantId; // friend id, or `me`
  final int amountMinor;

  factory WalletShare.fromJson(Map<String, dynamic> json) => WalletShare(
    participantId: _str(json['participantId']),
    amountMinor: _int(json['amountMinor']),
  );

  Map<String, dynamic> toJson() => {
    'participantId': participantId,
    'amountMinor': amountMinor,
  };
}

class WalletSharedExpense {
  const WalletSharedExpense({
    required this.id,
    required this.description,
    required this.totalMinor,
    required this.paidBy,
    required this.participantIds,
    required this.shares,
    required this.occurredAt,
    this.currency = Money.eur,
    this.splitMethod = 'equal',
    this.groupId = '',
    this.tabId = '',
    this.receiptPath = '',
    this.notes = '',
    this.settled = false,
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  final String id;
  final String description;
  final int totalMinor;
  final String currency;
  final String paidBy; // `me` or friend id
  final List<String> participantIds; // includes payer when applicable
  final List<WalletShare> shares;
  final String splitMethod; // equal | custom | percentage | item | unequal
  final int occurredAt;
  final String groupId;
  final String tabId;
  final String receiptPath;
  final String notes;
  final bool settled;
  final int createdAt;
  final int updatedAt;

  factory WalletSharedExpense.fromJson(Map<String, dynamic> json) =>
      WalletSharedExpense(
        id: _str(json['id']),
        description: _str(json['description'], 'Shared expense'),
        totalMinor: _int(json['totalMinor']).abs(),
        currency: _str(json['currency'], Money.eur),
        paidBy: _str(json['paidBy'], 'me'),
        participantIds: _strings(json['participantIds']),
        shares: (json['shares'] as List<dynamic>? ?? const [])
            .map((entry) => WalletShare.fromJson(_map(entry)))
            .toList(),
        splitMethod: _str(json['splitMethod'], 'equal'),
        occurredAt: _int(json['occurredAt']),
        groupId: _str(json['groupId']),
        tabId: _str(json['tabId']),
        receiptPath: _str(json['receiptPath']),
        notes: _str(json['notes']),
        settled: _bool(json['settled']),
        createdAt: _int(json['createdAt']),
        updatedAt: _int(json['updatedAt']),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'description': description,
    'totalMinor': totalMinor,
    'currency': currency,
    'paidBy': paidBy,
    'participantIds': participantIds,
    'shares': shares.map((share) => share.toJson()).toList(),
    'splitMethod': splitMethod,
    'occurredAt': occurredAt,
    'groupId': groupId,
    'tabId': tabId,
    'receiptPath': receiptPath,
    'notes': notes,
    'settled': settled,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  int get sharesTotal =>
      shares.fold(0, (sum, share) => sum + share.amountMinor);

  int shareFor(String participantId) => shares
      .where((share) => share.participantId == participantId)
      .fold(0, (sum, share) => sum + share.amountMinor);
}

class WalletTabEntry {
  const WalletTabEntry({
    required this.id,
    required this.kind,
    required this.amountMinor,
    required this.occurredAt,
    this.description = '',
  });

  final String id;
  final String kind; // expense | contribution | repayment | adjustment | note
  final int amountMinor; // signed: positive increases what the friend owes
  final int occurredAt;
  final String description;

  factory WalletTabEntry.fromJson(Map<String, dynamic> json) => WalletTabEntry(
    id: _str(json['id']),
    kind: _str(json['kind'], 'expense'),
    amountMinor: _int(json['amountMinor']),
    occurredAt: _int(json['occurredAt']),
    description: _str(json['description']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'amountMinor': amountMinor,
    'occurredAt': occurredAt,
    'description': description,
  };
}

class WalletTab {
  const WalletTab({
    required this.id,
    required this.name,
    required this.entries,
    this.friendId = '',
    this.groupId = '',
    this.closed = false,
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  final String id;
  final String name;
  final String friendId;
  final String groupId;
  final bool closed;
  final List<WalletTabEntry> entries;
  final int createdAt;
  final int updatedAt;

  int get balanceMinor =>
      entries.fold(0, (sum, entry) => sum + entry.amountMinor);

  factory WalletTab.fromJson(Map<String, dynamic> json) => WalletTab(
    id: _str(json['id']),
    name: _str(json['name'], 'Tab'),
    friendId: _str(json['friendId']),
    groupId: _str(json['groupId']),
    closed: _bool(json['closed']),
    entries: (json['entries'] as List<dynamic>? ?? const [])
        .map((entry) => WalletTabEntry.fromJson(_map(entry)))
        .toList(),
    createdAt: _int(json['createdAt']),
    updatedAt: _int(json['updatedAt']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'friendId': friendId,
    'groupId': groupId,
    'closed': closed,
    'entries': entries.map((entry) => entry.toJson()).toList(),
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  WalletTab copyWith({
    String? name,
    String? friendId,
    String? groupId,
    bool? closed,
    List<WalletTabEntry>? entries,
  }) => WalletTab(
    id: id,
    name: name ?? this.name,
    friendId: friendId ?? this.friendId,
    groupId: groupId ?? this.groupId,
    closed: closed ?? this.closed,
    entries: entries ?? this.entries,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

class WalletSettlement {
  const WalletSettlement({
    required this.id,
    required this.from,
    required this.to,
    required this.amountMinor,
    required this.occurredAt,
    this.groupId = '',
    this.note = '',
    this.createdAt = 0,
  });

  final String id;
  final String from; // payer: `me` or friend id
  final String to; // receiver: `me` or friend id
  final int amountMinor;
  final int occurredAt;
  final String groupId;
  final String note;
  final int createdAt;

  factory WalletSettlement.fromJson(Map<String, dynamic> json) =>
      WalletSettlement(
        id: _str(json['id']),
        from: _str(json['from']),
        to: _str(json['to']),
        amountMinor: _int(json['amountMinor']).abs(),
        occurredAt: _int(json['occurredAt']),
        groupId: _str(json['groupId']),
        note: _str(json['note']),
        createdAt: _int(json['createdAt']),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'from': from,
    'to': to,
    'amountMinor': amountMinor,
    'occurredAt': occurredAt,
    'groupId': groupId,
    'note': note,
    'createdAt': createdAt,
  };
}

class WalletSuggestedTransfer {
  const WalletSuggestedTransfer({
    required this.from,
    required this.to,
    required this.amountMinor,
  });

  final String from;
  final String to;
  final int amountMinor;
}

/// A partner balance derived from shared expenses, tab ledgers and
/// settlements. Positive means the partner owes the user.
class WalletBalance {
  const WalletBalance({
    required this.participantId,
    required this.sharedMinor,
    required this.tabsMinor,
    required this.settlementsMinor,
    required this.tabs,
  });

  final String participantId;
  final int sharedMinor;
  final int tabsMinor;
  final int settlementsMinor;
  final List<WalletTab> tabs;

  int get netMinor => sharedMinor + tabsMinor + settlementsMinor;
  bool get owesMe => netMinor > 0;
  bool get iOwe => netMinor < 0;
}

class WalletState {
  WalletState({
    required this.categories,
    required this.transactions,
    required this.budgets,
    required this.friends,
    required this.groups,
    required this.sharedExpenses,
    required this.tabs,
    required this.settlements,
    this.revision = 0,
    this.updatedAt = 0,
    this.seeded = false,
  });

  final List<WalletCategory> categories;
  final List<WalletTransaction> transactions;
  final List<WalletBudget> budgets;
  final List<WalletFriend> friends;
  final List<WalletGroup> groups;
  final List<WalletSharedExpense> sharedExpenses;
  final List<WalletTab> tabs;
  final List<WalletSettlement> settlements;
  final int revision;
  final int updatedAt;
  final bool seeded;

  static final empty = WalletState(
    categories: const [],
    transactions: const [],
    budgets: const [],
    friends: const [],
    groups: const [],
    sharedExpenses: const [],
    tabs: const [],
    settlements: const [],
  );

  factory WalletState.fromJson(Map<String, dynamic> json) => WalletState(
    categories: (json['categories'] as List<dynamic>? ?? const [])
        .map((entry) => WalletCategory.fromJson(_map(entry)))
        .toList(),
    transactions: (json['transactions'] as List<dynamic>? ?? const [])
        .map((entry) => WalletTransaction.fromJson(_map(entry)))
        .toList(),
    budgets: (json['budgets'] as List<dynamic>? ?? const [])
        .map((entry) => WalletBudget.fromJson(_map(entry)))
        .toList(),
    friends: (json['friends'] as List<dynamic>? ?? const [])
        .map((entry) => WalletFriend.fromJson(_map(entry)))
        .toList(),
    groups: (json['groups'] as List<dynamic>? ?? const [])
        .map((entry) => WalletGroup.fromJson(_map(entry)))
        .toList(),
    sharedExpenses: (json['sharedExpenses'] as List<dynamic>? ?? const [])
        .map((entry) => WalletSharedExpense.fromJson(_map(entry)))
        .toList(),
    tabs: (json['tabs'] as List<dynamic>? ?? const [])
        .map((entry) => WalletTab.fromJson(_map(entry)))
        .toList(),
    settlements: (json['settlements'] as List<dynamic>? ?? const [])
        .map((entry) => WalletSettlement.fromJson(_map(entry)))
        .toList(),
    revision: _int(json['revision']),
    updatedAt: _int(json['updatedAt']),
    seeded: _bool(json['seeded']),
  );

  factory WalletState.fromJsonString(String source) {
    if (source.trim().isEmpty) return empty;
    final decoded = jsonDecode(source);
    if (decoded is! Map) return empty;
    return WalletState.fromJson(Map<String, dynamic>.from(decoded));
  }

  Map<String, dynamic> toJson() => {
    'categories': categories.map((entry) => entry.toJson()).toList(),
    'transactions': transactions.map((entry) => entry.toJson()).toList(),
    'budgets': budgets.map((entry) => entry.toJson()).toList(),
    'friends': friends.map((entry) => entry.toJson()).toList(),
    'groups': groups.map((entry) => entry.toJson()).toList(),
    'sharedExpenses': sharedExpenses.map((entry) => entry.toJson()).toList(),
    'tabs': tabs.map((entry) => entry.toJson()).toList(),
    'settlements': settlements.map((entry) => entry.toJson()).toList(),
    'revision': revision,
    'updatedAt': updatedAt,
    'seeded': seeded,
  };

  WalletState copyWith({
    List<WalletCategory>? categories,
    List<WalletTransaction>? transactions,
    List<WalletBudget>? budgets,
    List<WalletFriend>? friends,
    List<WalletGroup>? groups,
    List<WalletSharedExpense>? sharedExpenses,
    List<WalletTab>? tabs,
    List<WalletSettlement>? settlements,
    int? revision,
    int? updatedAt,
    bool? seeded,
  }) => WalletState(
    categories: categories ?? this.categories,
    transactions: transactions ?? this.transactions,
    budgets: budgets ?? this.budgets,
    friends: friends ?? this.friends,
    groups: groups ?? this.groups,
    sharedExpenses: sharedExpenses ?? this.sharedExpenses,
    tabs: tabs ?? this.tabs,
    settlements: settlements ?? this.settlements,
    revision: revision ?? this.revision,
    updatedAt: updatedAt ?? this.updatedAt,
    seeded: seeded ?? this.seeded,
  );

  WalletCategory? category(String id) {
    for (final item in categories) {
      if (item.id == id) return item;
    }
    return null;
  }

  WalletFriend? friend(String id) {
    for (final item in friends) {
      if (item.id == id) return item;
    }
    return null;
  }

  WalletGroup? group(String id) {
    for (final item in groups) {
      if (item.id == id) return item;
    }
    return null;
  }

  WalletTab? tab(String id) {
    for (final item in tabs) {
      if (item.id == id) return item;
    }
    return null;
  }

  String displayName(String participantId) => participantId == 'me'
      ? 'You'
      : (friend(participantId)?.name ?? 'Removed friend');
}

/// Default categories. Colours follow the Midnight Ledger palette.
List<WalletCategory> seedWalletCategories() => const [
  WalletCategory(
    id: 'c_groceries',
    name: 'Groceries',
    icon: 'grocery',
    color: 0xFF9EE3A2,
    kind: 'expense',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_restaurants',
    name: 'Restaurants',
    icon: 'restaurant',
    color: 0xFFFFC58C,
    kind: 'expense',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_transport',
    name: 'Transport',
    icon: 'transport',
    color: 0xFF7CC8FF,
    kind: 'expense',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_housing',
    name: 'Housing',
    icon: 'housing',
    color: 0xFFC7B8FF,
    kind: 'expense',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_utilities',
    name: 'Utilities',
    icon: 'utilities',
    color: 0xFF80E4D6,
    kind: 'expense',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_shopping',
    name: 'Shopping',
    icon: 'shopping',
    color: 0xFFF2A5D2,
    kind: 'expense',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_entertainment',
    name: 'Entertainment',
    icon: 'entertainment',
    color: 0xFFFFB4A8,
    kind: 'expense',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_health',
    name: 'Health',
    icon: 'health',
    color: 0xFFB7E3A2,
    kind: 'expense',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_education',
    name: 'Education',
    icon: 'education',
    color: 0xFF9FB8FF,
    kind: 'expense',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_travel',
    name: 'Travel',
    icon: 'travel',
    color: 0xFF8CD9C8,
    kind: 'expense',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_other_expense',
    name: 'Other',
    icon: 'other',
    color: 0xFFA3A0BA,
    kind: 'expense',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_salary',
    name: 'Salary',
    icon: 'salary',
    color: 0xFF9EE3A2,
    kind: 'income',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_freelance',
    name: 'Freelance',
    icon: 'freelance',
    color: 0xFF80E4D6,
    kind: 'income',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_business',
    name: 'Business',
    icon: 'business',
    color: 0xFF7CC8FF,
    kind: 'income',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_refunds',
    name: 'Refunds',
    icon: 'refund',
    color: 0xFFFFC58C,
    kind: 'income',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_gifts',
    name: 'Gifts',
    icon: 'gift',
    color: 0xFFF2A5D2,
    kind: 'income',
    builtIn: true,
  ),
  WalletCategory(
    id: 'c_other_income',
    name: 'Other',
    icon: 'other',
    color: 0xFFA3A0BA,
    kind: 'income',
    builtIn: true,
  ),
];
