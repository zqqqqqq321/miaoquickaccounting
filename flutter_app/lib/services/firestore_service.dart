import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import '../models/ledger_models.dart';

class FirestoreService {
  static const String databaseId = 'ai-studio-096cc372-14e8-421e-88d0-814b3cfda690';

  final FirebaseFirestore _db = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: databaseId,
  );

  String _generateId(String prefix) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final rand = Random().nextInt(900000) + 100000;
    return '${prefix}_${ts}_$rand';
  }

  String _generateToken() {
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rng = Random.secure();
    final suffix = List.generate(20, (_) => chars[rng.nextInt(chars.length)]).join();
    return 'lf_$suffix';
  }

  String _clamp(String input, int maxLen) {
    final trimmed = input.trim();
    if (trimmed.length <= maxLen) return trimmed;
    return trimmed.substring(0, maxLen);
  }

  Future<void> ensureUserProfile(User user) async {
    final ref = _db.collection('users').doc(user.uid);
    final snap = await ref.get();
    if (snap.exists) return;

    final rawName = user.displayName ?? user.email?.split('@').first ?? '记账用户';
    await ref.set({
      'uid': user.uid,
      'displayName': _clamp(rawName.isEmpty ? '记账用户' : rawName, 100),
      'email': _clamp(user.email ?? 'user@example.com', 200),
      'shortcutToken': _generateToken(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<LedgerModel>> ledgersStream(String uid) {
    return _db
        .collection('ledgers')
        .where('ownerId', isEqualTo: uid)
        .snapshots()
        .map((snap) => snap.docs.map(LedgerModel.fromDoc).toList());
  }

  Stream<List<AccountModel>> accountsStream(String uid) {
    return _db
        .collection('accounts')
        .where('ownerId', isEqualTo: uid)
        .snapshots()
        .map((snap) => snap.docs.map(AccountModel.fromDoc).toList());
  }

  Stream<List<CategoryModel>> categoriesStream(String uid) {
    return _db
        .collection('categories')
        .where('ownerId', isEqualTo: uid)
        .snapshots()
        .map((snap) => snap.docs.map(CategoryModel.fromDoc).toList());
  }

  Stream<List<TransactionModel>> transactionsStream(String uid) {
    return _db
        .collection('transactions')
        .where('ownerId', isEqualTo: uid)
        .snapshots()
        .map((snap) => snap.docs.map(TransactionModel.fromDoc).toList());
  }

  Future<String> seedStarterLedger(String uid) async {
    final ledgerId = _generateId('ldg');
    await _db.collection('ledgers').doc(ledgerId).set({
      'ownerId': uid,
      'name': '日常账本',
      'description': '每日餐饮、交通、居家与固定收入记录',
      'currency': 'CNY',
      'color': '#F26C57',
      'monthlyBudget': 8000.0,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return ledgerId;
  }

  Future<void> seedStarterAccounts(String uid) async {
    final starter = <Map<String, String>>[
      {'name': '现金', 'type': 'cash', 'currency': 'CNY', 'color': '#E89A1C', 'note': '随身钱包现金'},
      {'name': '微信零钱', 'type': 'ewallet', 'currency': 'CNY', 'color': '#2BB69B', 'note': '日常移动支付'},
      {'name': '支付宝', 'type': 'ewallet', 'currency': 'CNY', 'color': '#4B8DF8', 'note': '线上消费与余额宝'},
      {'name': '银行卡', 'type': 'bank', 'currency': 'CNY', 'color': '#F26C57', 'note': '主要储蓄账户'},
    ];
    final batch = _db.batch();
    for (final acc in starter) {
      final accId = _generateId('acc');
      batch.set(_db.collection('accounts').doc(accId), {
        'ownerId': uid,
        'name': acc['name'],
        'type': acc['type'],
        'currency': acc['currency'],
        'initialBalance': 0.0,
        'color': acc['color'],
        'note': acc['note'],
        'includeInTotal': true,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  Future<void> seedStarterCategories(String uid) async {
    final starterCategories = <Map<String, String>>[
      {'type': 'expense', 'name': '餐饮', 'color': '#E89A1C', 'icon': 'utensils'},
      {'type': 'expense', 'name': '日用品', 'color': '#3F98B6', 'icon': 'shopping-bag'},
      {'type': 'expense', 'name': '交通', 'color': '#2E9E77', 'icon': 'car'},
      {'type': 'expense', 'name': '住宿', 'color': '#7D8B68', 'icon': 'home'},
      {'type': 'expense', 'name': '娱乐', 'color': '#5A73C4', 'icon': 'gamepad'},
      {'type': 'expense', 'name': '医疗', 'color': '#C95A6B', 'icon': 'heart-pulse'},
      {'type': 'expense', 'name': '学习', 'color': '#4B8D7A', 'icon': 'graduation-cap'},
      {'type': 'expense', 'name': '旅游', 'color': '#C28A5B', 'icon': 'plane'},
      {'type': 'expense', 'name': '服饰', 'color': '#B0745A', 'icon': 'shirt'},
      {'type': 'expense', 'name': '其他', 'color': '#6E7582', 'icon': 'star'},
      {'type': 'income', 'name': '工资', 'color': '#E89A1C', 'icon': 'wallet'},
      {'type': 'income', 'name': '奖金', 'color': '#2BB69B', 'icon': 'award'},
      {'type': 'income', 'name': '投资收益', 'color': '#C95A6B', 'icon': 'trending-up'},
      {'type': 'income', 'name': '收红包', 'color': '#D4625A', 'icon': 'gift'},
    ];

    final batch = _db.batch();
    for (var i = 0; i < starterCategories.length; i++) {
      final cat = starterCategories[i];
      final catId = _generateId('cat');
      batch.set(_db.collection('categories').doc(catId), {
        'ownerId': uid,
        'ledgerId': 'global',
        'type': cat['type'],
        'name': cat['name'],
        'color': cat['color'],
        'icon': cat['icon'],
        'sortOrder': i + 1,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  Future<String> createAccount({
    required String uid,
    required String name,
    required AccountType type,
    required String currency,
    required double initialBalance,
    required String color,
    required String note,
    required bool includeInTotal,
  }) async {
    final accId = _generateId('acc');
    await _db.collection('accounts').doc(accId).set({
      'ownerId': uid,
      'name': _clamp(name, 40),
      'type': type.name,
      'currency': currency,
      'initialBalance': initialBalance.clamp(-100000000, 100000000).toDouble(),
      'color': _clamp(color, 24),
      'note': _clamp(note, 120),
      'includeInTotal': includeInTotal,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return accId;
  }

  Future<void> updateAccount({
    required String accountId,
    required String name,
    required AccountType type,
    required String currency,
    required double initialBalance,
    required String color,
    required String note,
    required bool includeInTotal,
  }) async {
    await _db.collection('accounts').doc(accountId).update({
      'name': _clamp(name, 40),
      'type': type.name,
      'currency': currency,
      'initialBalance': initialBalance.clamp(-100000000, 100000000).toDouble(),
      'color': _clamp(color, 24),
      'note': _clamp(note, 120),
      'includeInTotal': includeInTotal,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteAccount(String accountId) async {
    await _db.collection('accounts').doc(accountId).delete();
  }

  Future<String> createLedger({
    required String uid,
    required String name,
    required String description,
    required String currency,
    required String color,
    required double monthlyBudget,
  }) async {
    final ledgerId = _generateId('ldg');
    await _db.collection('ledgers').doc(ledgerId).set({
      'ownerId': uid,
      'name': _clamp(name, 40),
      'description': _clamp(description, 120),
      'currency': currency,
      'color': _clamp(color, 24),
      'monthlyBudget': monthlyBudget.clamp(0, 100000000).toDouble(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return ledgerId;
  }

  Future<void> updateLedger({
    required String ledgerId,
    required String name,
    required String description,
    required String currency,
    required String color,
    required double monthlyBudget,
  }) async {
    await _db.collection('ledgers').doc(ledgerId).update({
      'name': _clamp(name, 40),
      'description': _clamp(description, 120),
      'currency': currency,
      'color': _clamp(color, 24),
      'monthlyBudget': monthlyBudget.clamp(0, 100000000).toDouble(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteLedgerWithChildren(String uid, String ledgerId) async {
    final txSnap = await _db
        .collection('transactions')
        .where('ownerId', isEqualTo: uid)
        .where('ledgerId', isEqualTo: ledgerId)
        .get();

    final refs = [
      ...txSnap.docs.map((d) => d.reference),
      _db.collection('ledgers').doc(ledgerId),
    ];

    for (var i = 0; i < refs.length; i += 400) {
      final batch = _db.batch();
      final end = (i + 400 < refs.length) ? i + 400 : refs.length;
      for (final ref in refs.sublist(i, end)) {
        batch.delete(ref);
      }
      await batch.commit();
    }
  }

  Future<String> createCategory({
    required String uid,
    required CategoryType type,
    required String name,
    required int sortOrder,
    String? icon,
    String? color,
  }) async {
    final catId = _generateId('cat');
    final isExpense = type == CategoryType.expense;
    final safeIcon = _clamp(
      (icon != null && icon.trim().isNotEmpty)
          ? icon
          : (isExpense ? 'star' : 'wallet'),
      32,
    );
    final safeColor = _clamp(
      (color != null && color.trim().isNotEmpty)
          ? color
          : (isExpense ? '#F26C57' : '#2BB69B'),
      24,
    );
    await _db.collection('categories').doc(catId).set({
      'ownerId': uid,
      'ledgerId': 'global',
      'type': isExpense ? 'expense' : 'income',
      'name': _clamp(name, 32),
      'color': safeColor,
      'icon': safeIcon,
      'sortOrder': sortOrder.clamp(0, 10000),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return catId;
  }

  Future<void> updateCategory({
    required String categoryId,
    required String name,
    required String icon,
    required String color,
  }) async {
    final safeName = _clamp(name, 32);
    if (safeName.isEmpty) return;
    final safeIcon = _clamp(icon.trim().isEmpty ? 'star' : icon, 32);
    final safeColor = _clamp(color.trim().isEmpty ? '#F26C57' : color, 24);
    await _db.collection('categories').doc(categoryId).update({
      'name': safeName,
      'icon': safeIcon,
      'color': safeColor,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateCategoryName(String categoryId, String name) async {
    final safe = _clamp(name, 32);
    if (safe.isEmpty) return;
    await _db.collection('categories').doc(categoryId).update({
      'name': safe,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteCategory(String categoryId) async {
    await _db.collection('categories').doc(categoryId).delete();
  }

  Future<void> createTransaction({
    required String uid,
    required String ledgerId,
    required String categoryId,
    required String categoryName,
    required CategoryType type,
    required double amount,
    required String occurredAt,
    required String note,
    String currency = 'CNY',
    String? accountId,
    String? accountName,
    String source = 'manual',
  }) async {
    final txId = _generateId('tx');
    final clampedAmount = double.parse(
      amount.clamp(0.01, 100000000).toStringAsFixed(2),
    );
    final safeCurrency =
        supportedCurrencies.contains(currency) ? currency : 'CNY';
    final payload = <String, dynamic>{
      'ownerId': uid,
      'ledgerId': ledgerId,
      'categoryId': categoryId,
      'categoryName': _clamp(categoryName, 32),
      'type': type == CategoryType.income ? 'income' : 'expense',
      'amount': clampedAmount,
      'currency': safeCurrency,
      'occurredAt': occurredAt,
      'note': _clamp(note, 140),
      'source': source,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (accountId != null && accountId.isNotEmpty) {
      payload['accountId'] = accountId;
      payload['accountName'] = _clamp(accountName ?? '', 40);
    }
    await _db.collection('transactions').doc(txId).set(payload);
  }

  /// Idempotently creates a transaction with a caller-provided deterministic [txId].
  /// Returns `true` if newly created, or `false` if a document with [txId] already exists.
  Future<bool> createTransactionWithId({
    required String txId,
    required String uid,
    required String ledgerId,
    required String categoryId,
    required String categoryName,
    required CategoryType type,
    required double amount,
    required String occurredAt,
    required String note,
    String currency = 'CNY',
    String source = 'manual',
  }) async {
    final ref = _db.collection('transactions').doc(txId);
    final existing = await ref.get();
    if (existing.exists) return false;

    final clampedAmount = double.parse(
      amount.clamp(0.01, 100000000).toStringAsFixed(2),
    );
    final safeCurrency =
        supportedCurrencies.contains(currency) ? currency : 'CNY';
    final safeSource =
        (source == 'manual' || source == 'gemini' || source == 'shortcut')
            ? source
            : 'manual';

    await ref.set({
      'ownerId': uid,
      'ledgerId': ledgerId,
      'categoryId': categoryId,
      'categoryName': _clamp(categoryName, 32),
      'type': type == CategoryType.income ? 'income' : 'expense',
      'amount': clampedAmount,
      'currency': safeCurrency,
      'occurredAt': occurredAt,
      'note': _clamp(note, 140),
      'source': safeSource,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return true;
  }

  Future<void> updateTransaction({
    required String txId,
    required String ledgerId,
    required String categoryId,
    required String categoryName,
    required CategoryType type,
    required double amount,
    required String occurredAt,
    required String note,
    String currency = 'CNY',
    String? accountId,
    String? accountName,
  }) async {
    final clampedAmount = double.parse(
      amount.clamp(0.01, 100000000).toStringAsFixed(2),
    );
    final safeCurrency =
        supportedCurrencies.contains(currency) ? currency : 'CNY';
    final payload = <String, dynamic>{
      'ledgerId': ledgerId,
      'categoryId': categoryId,
      'categoryName': _clamp(categoryName, 32),
      'type': type == CategoryType.income ? 'income' : 'expense',
      'amount': clampedAmount,
      'currency': safeCurrency,
      'occurredAt': occurredAt,
      'note': _clamp(note, 140),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (accountId != null && accountId.isNotEmpty) {
      payload['accountId'] = accountId;
      payload['accountName'] = _clamp(accountName ?? '', 40);
    } else {
      payload['accountId'] = FieldValue.delete();
      payload['accountName'] = FieldValue.delete();
    }
    await _db.collection('transactions').doc(txId).update(payload);
  }

  Future<void> deleteTransaction(String txId) async {
    await _db.collection('transactions').doc(txId).delete();
  }
}
