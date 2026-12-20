import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

enum CategoryType { expense, income }

enum AccountType { cash, ewallet, bank, credit, investment, other }

const List<AccountType> accountTypes = [
  AccountType.cash,
  AccountType.ewallet,
  AccountType.bank,
  AccountType.credit,
  AccountType.investment,
  AccountType.other,
];

const Map<AccountType, String> accountTypeLabels = {
  AccountType.cash: '现金',
  AccountType.ewallet: '电子钱包',
  AccountType.bank: '银行卡',
  AccountType.credit: '信用卡',
  AccountType.investment: '投资理财',
  AccountType.other: '其他账户',
};

const List<String> supportedCurrencies = ['CNY', 'USD', 'HKD', 'JPY', 'EUR'];

const List<String> supportedLedgerCurrencies = ['DUAL', 'CNY', 'USD', 'HKD', 'JPY', 'EUR'];

const Map<String, String> currencySymbols = {
  'CNY': '¥',
  'USD': '\$',
  'HKD': 'HK\$',
  'JPY': '¥',
  'EUR': '€',
};

const Map<String, String> currencyLabels = {
  'DUAL': '双币种 (人民币 ¥ + 美元 \$)',
  'CNY': '人民币 (CNY)',
  'USD': '美元 (USD)',
  'HKD': '港币 (HKD)',
  'JPY': '日元 (JPY)',
  'EUR': '欧元 (EUR)',
};

const List<String> dualCurrencies = ['CNY', 'USD'];

const Map<String, String> currencyShortLabels = {
  'DUAL': '双币种 ¥ / \$',
  'CNY': '人民币',
  'USD': '美元',
  'HKD': '港币',
  'JPY': '日元',
  'EUR': '欧元',
};

const List<String> ledgerColorHexes = [
  '#F26C57',
  '#E89A1C',
  '#2BB69B',
  '#4B8DF8',
  '#8B6CE8',
  '#C97B63',
];

String formatMoney(double amount, [String currency = 'CNY']) {
  final symbol = currencySymbols[currency] ?? '¥';
  final decimals = currency == 'JPY' ? 0 : 2;
  final formatter = NumberFormat.currency(
    locale: 'zh_CN',
    symbol: '',
    decimalDigits: decimals,
  );
  final absFormatted = formatter.format(amount.abs()).trim();
  return '${amount < 0 ? '-' : ''}$symbol$absFormatted';
}

String todayDateStr() {
  return DateFormat('yyyy-MM-dd').format(DateTime.now());
}

int parseHexColor(String hex) {
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length == 6) {
    return int.tryParse('FF$clean', radix: 16) ?? 0xFFF26C57;
  }
  return 0xFFF26C57;
}

AccountType parseAccountType(String? raw) {
  for (final t in accountTypes) {
    if (t.name == raw) return t;
  }
  return AccountType.other;
}

class LedgerModel {
  final String id;
  final String ownerId;
  final String name;
  final String description;
  final String currency;
  final String color;
  final double monthlyBudget;

  const LedgerModel({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.description,
    required this.currency,
    required this.color,
    required this.monthlyBudget,
  });

  factory LedgerModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return LedgerModel(
      id: doc.id,
      ownerId: (data['ownerId'] ?? '') as String,
      name: (data['name'] ?? '未命名账本') as String,
      description: (data['description'] ?? '') as String,
      currency: (data['currency'] ?? 'CNY') as String,
      color: (data['color'] ?? '#F26C57') as String,
      monthlyBudget: ((data['monthlyBudget'] ?? 0) as num).toDouble(),
    );
  }
}

class AccountModel {
  final String id;
  final String ownerId;
  final String name;
  final AccountType type;
  final String currency;
  final double initialBalance;
  final String color;
  final String note;
  final bool includeInTotal;

  const AccountModel({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.type,
    required this.currency,
    required this.initialBalance,
    required this.color,
    required this.note,
    required this.includeInTotal,
  });

  factory AccountModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return AccountModel(
      id: doc.id,
      ownerId: (data['ownerId'] ?? '') as String,
      name: (data['name'] ?? '未命名账户') as String,
      type: parseAccountType(data['type'] as String?),
      currency: (data['currency'] ?? 'CNY') as String,
      initialBalance: ((data['initialBalance'] ?? 0) as num).toDouble(),
      color: (data['color'] ?? '#F26C57') as String,
      note: (data['note'] ?? '') as String,
      includeInTotal: (data['includeInTotal'] ?? true) as bool,
    );
  }
}

class CategoryModel {
  final String id;
  final String ownerId;
  final String ledgerId;
  final CategoryType type;
  final String name;
  final String color;
  final String icon;
  final int sortOrder;

  const CategoryModel({
    required this.id,
    required this.ownerId,
    required this.ledgerId,
    required this.type,
    required this.name,
    required this.color,
    required this.icon,
    required this.sortOrder,
  });

  factory CategoryModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final typeStr = (data['type'] ?? 'expense') as String;
    return CategoryModel(
      id: doc.id,
      ownerId: (data['ownerId'] ?? '') as String,
      ledgerId: (data['ledgerId'] ?? '') as String,
      type: typeStr == 'income' ? CategoryType.income : CategoryType.expense,
      name: (data['name'] ?? '') as String,
      color: (data['color'] ?? '#F26C57') as String,
      icon: (data['icon'] ?? 'tag') as String,
      sortOrder: ((data['sortOrder'] ?? 99) as num).toInt(),
    );
  }
}

class TransactionModel {
  final String id;
  final String ownerId;
  final String ledgerId;
  final String categoryId;
  final String categoryName;
  final CategoryType type;
  final double amount;
  final String? currency;
  final String? accountId;
  final String? accountName;
  final String occurredAt;
  final String note;
  final String source;

  const TransactionModel({
    required this.id,
    required this.ownerId,
    required this.ledgerId,
    required this.categoryId,
    required this.categoryName,
    required this.type,
    required this.amount,
    this.currency,
    this.accountId,
    this.accountName,
    required this.occurredAt,
    required this.note,
    required this.source,
  });

  factory TransactionModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final typeStr = (data['type'] ?? 'expense') as String;
    final rawCurrency = data['currency'] as String?;
    return TransactionModel(
      id: doc.id,
      ownerId: (data['ownerId'] ?? '') as String,
      ledgerId: (data['ledgerId'] ?? '') as String,
      categoryId: (data['categoryId'] ?? '') as String,
      categoryName: (data['categoryName'] ?? '未分类') as String,
      type: typeStr == 'income' ? CategoryType.income : CategoryType.expense,
      amount: ((data['amount'] ?? 0) as num).toDouble(),
      currency: (rawCurrency != null && supportedCurrencies.contains(rawCurrency))
          ? rawCurrency
          : null,
      accountId: data['accountId'] as String?,
      accountName: data['accountName'] as String?,
      occurredAt: (data['occurredAt'] ?? todayDateStr()) as String,
      note: (data['note'] ?? '') as String,
      source: (data['source'] ?? 'manual') as String,
    );
  }
}

String resolveTxCurrency(TransactionModel tx, LedgerModel? ledger) {
  if (tx.currency != null && tx.currency!.isNotEmpty) {
    return tx.currency!;
  }
  if (ledger != null && ledger.currency.isNotEmpty && ledger.currency != 'DUAL') {
    return ledger.currency;
  }
  return 'CNY';
}
