import 'dart:math';
import 'ledger_models.dart';

class RecurringRulePreset {
  final String name;
  final String categoryHint;
  final CategoryType type;
  final int defaultDay;
  final String defaultNote;

  const RecurringRulePreset({
    required this.name,
    required this.categoryHint,
    required this.type,
    required this.defaultDay,
    required this.defaultNote,
  });
}

const List<RecurringRulePreset> recurringRulePresets = [
  RecurringRulePreset(
    name: '房租',
    categoryHint: '住宿',
    type: CategoryType.expense,
    defaultDay: 1,
    defaultNote: '每月房租',
  ),
  RecurringRulePreset(
    name: '话费网费',
    categoryHint: '通讯',
    type: CategoryType.expense,
    defaultDay: 5,
    defaultNote: '手机话费与宽带',
  ),
  RecurringRulePreset(
    name: '健身房',
    categoryHint: '运动',
    type: CategoryType.expense,
    defaultDay: 10,
    defaultNote: '健身房月卡',
  ),
  RecurringRulePreset(
    name: '会员订阅',
    categoryHint: '娱乐',
    type: CategoryType.expense,
    defaultDay: 15,
    defaultNote: '云存储/影音订阅',
  ),
];

class RecurringRuleModel {
  final String id;
  final String name;
  final String ledgerId;
  final String categoryId;
  final String categoryName;
  final CategoryType type;
  final double amount;
  final String currency;
  final int dayOfMonth; // 1..31
  final String note;
  final bool enabled;
  final String? lastTriggeredMonth; // yyyy-MM
  final String createdAt;

  const RecurringRuleModel({
    required this.id,
    required this.name,
    required this.ledgerId,
    required this.categoryId,
    required this.categoryName,
    required this.type,
    required this.amount,
    required this.currency,
    required this.dayOfMonth,
    required this.note,
    required this.enabled,
    this.lastTriggeredMonth,
    required this.createdAt,
  });

  /// Returns the effective day of month clamped to the last day of [year]-[month]
  /// (e.g. day 31 in February becomes 28 or 29).
  int effectiveDayFor(int year, int month) {
    final maxDay = DateTime(year, month + 1, 0).day;
    return min(dayOfMonth.clamp(1, 31), maxDay);
  }

  /// Deterministic Firestore transaction ID for monthly idempotent auto-posting.
  /// Complies with Firestore rule `^[a-zA-Z0-9_\-]+$` (<= 128 chars).
  String deterministicTxIdForMonth(String monthKey) {
    final safeRule = id.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final safeMonth = monthKey.replaceAll('-', '_');
    final raw = 'rec_${safeRule}_$safeMonth';
    return raw.length <= 120 ? raw : raw.substring(0, 120);
  }

  RecurringRuleModel copyWith({
    String? id,
    String? name,
    String? ledgerId,
    String? categoryId,
    String? categoryName,
    CategoryType? type,
    double? amount,
    String? currency,
    int? dayOfMonth,
    String? note,
    bool? enabled,
    String? lastTriggeredMonth,
    bool clearLastTriggeredMonth = false,
    String? createdAt,
  }) {
    return RecurringRuleModel(
      id: id ?? this.id,
      name: name ?? this.name,
      ledgerId: ledgerId ?? this.ledgerId,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      currency: currency ?? this.currency,
      dayOfMonth: dayOfMonth ?? this.dayOfMonth,
      note: note ?? this.note,
      enabled: enabled ?? this.enabled,
      lastTriggeredMonth: clearLastTriggeredMonth
          ? null
          : (lastTriggeredMonth ?? this.lastTriggeredMonth),
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'ledgerId': ledgerId,
        'categoryId': categoryId,
        'categoryName': categoryName,
        'type': type == CategoryType.income ? 'income' : 'expense',
        'amount': amount,
        'currency': currency,
        'dayOfMonth': dayOfMonth,
        'note': note,
        'enabled': enabled,
        'lastTriggeredMonth': lastTriggeredMonth,
        'createdAt': createdAt,
      };

  factory RecurringRuleModel.fromJson(Map<String, dynamic> json) {
    return RecurringRuleModel(
      id: (json['id'] ?? '') as String,
      name: (json['name'] ?? '') as String,
      ledgerId: (json['ledgerId'] ?? '') as String,
      categoryId: (json['categoryId'] ?? '') as String,
      categoryName: (json['categoryName'] ?? '其他') as String,
      type: json['type'] == 'income' ? CategoryType.income : CategoryType.expense,
      amount: ((json['amount'] ?? 0) as num).toDouble(),
      currency: (json['currency'] ?? 'CNY') as String,
      dayOfMonth: ((json['dayOfMonth'] ?? 1) as num).toInt().clamp(1, 31),
      note: (json['note'] ?? '') as String,
      enabled: (json['enabled'] ?? true) as bool,
      lastTriggeredMonth: json['lastTriggeredMonth'] as String?,
      createdAt: (json['createdAt'] ?? DateTime.now().toIso8601String()) as String,
    );
  }
}
