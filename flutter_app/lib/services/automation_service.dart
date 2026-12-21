import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ledger_models.dart';
import '../models/recurring_rule.dart';
import '../utils/app_colors.dart';
import 'firestore_service.dart';

class AutomationRunResult {
  final List<RecurringRuleModel> updatedRules;
  final List<RecurringRuleModel> triggeredRules;

  const AutomationRunResult({
    required this.updatedRules,
    required this.triggeredRules,
  });
}

class AutomationService {
  static String _rulesKey(String uid) => 'miao_recurring_rules_$uid';
  static String _rateKey(String uid) => 'miao_usd_cny_rate_$uid';

  String generateRuleId() {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final rand = Random().nextInt(900000) + 100000;
    return 'auto_${ts}_$rand';
  }

  Future<double> loadUsdToCnyRate(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getDouble(_rateKey(uid));
    if (stored != null && stored > 0 && stored < 1000) {
      return stored;
    }
    return defaultUsdToCnyRate;
  }

  Future<void> saveUsdToCnyRate(String uid, double rate) async {
    if (rate <= 0 || rate >= 1000) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_rateKey(uid), double.parse(rate.toStringAsFixed(4)));
  }

  Future<List<RecurringRuleModel>> loadRules(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_rulesKey(uid));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(RecurringRuleModel.fromJson)
          .where((r) => r.id.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveRules(String uid, List<RecurringRuleModel> rules) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(rules.map((r) => r.toJson()).toList());
    await prefs.setString(_rulesKey(uid), encoded);
  }

  Future<List<RecurringRuleModel>> upsertRule(
    String uid,
    RecurringRuleModel rule,
  ) async {
    final current = await loadRules(uid);
    final idx = current.indexWhere((r) => r.id == rule.id);
    if (idx >= 0) {
      current[idx] = rule;
    } else {
      current.insert(0, rule);
    }
    await saveRules(uid, current);
    return current;
  }

  Future<List<RecurringRuleModel>> deleteRule(String uid, String ruleId) async {
    final current = await loadRules(uid);
    current.removeWhere((r) => r.id == ruleId);
    await saveRules(uid, current);
    return current;
  }

  Future<List<RecurringRuleModel>> toggleRuleEnabled(
    String uid,
    String ruleId,
    bool enabled,
  ) async {
    final current = await loadRules(uid);
    final updated = current
        .map((r) => r.id == ruleId ? r.copyWith(enabled: enabled) : r)
        .toList();
    await saveRules(uid, updated);
    return updated;
  }

  CategoryModel? _resolveCategory(
    RecurringRuleModel rule,
    List<CategoryModel> categories,
  ) {
    final exact = categories
        .where((c) => c.id == rule.categoryId && c.type == rule.type)
        .firstOrNull;
    if (exact != null) return exact;

    final byName = categories
        .where((c) => c.name == rule.categoryName && c.type == rule.type)
        .firstOrNull;
    if (byName != null) return byName;

    return categories.where((c) => c.type == rule.type).firstOrNull;
  }

  LedgerModel? _resolveLedger(
    RecurringRuleModel rule,
    List<LedgerModel> ledgers,
  ) {
    final exact = ledgers.where((l) => l.id == rule.ledgerId).firstOrNull;
    if (exact != null) return exact;
    return ledgers.firstOrNull;
  }

  /// Evaluates all enabled rules against [now] and auto-posts any due monthly
  /// rules idempotently (at most once per rule per yyyy-MM).
  Future<AutomationRunResult> runDueAutomations({
    required String uid,
    required List<RecurringRuleModel> rules,
    required List<LedgerModel> ledgers,
    required List<CategoryModel> categories,
    required List<TransactionModel> existingTransactions,
    required FirestoreService firestore,
    DateTime? now,
  }) async {
    if (rules.isEmpty || ledgers.isEmpty || categories.isEmpty) {
      return AutomationRunResult(updatedRules: rules, triggeredRules: const []);
    }

    final current = now ?? DateTime.now();
    final monthKey =
        '${current.year}-${current.month.toString().padLeft(2, '0')}';
    final existingIds = existingTransactions.map((t) => t.id).toSet();

    final updated = <RecurringRuleModel>[];
    final triggered = <RecurringRuleModel>[];
    bool dirty = false;

    for (final rule in rules) {
      if (!rule.enabled || rule.amount <= 0) {
        updated.add(rule);
        continue;
      }

      final effectiveDay = rule.effectiveDayFor(current.year, current.month);
      if (current.day < effectiveDay) {
        updated.add(rule);
        continue;
      }

      if (rule.lastTriggeredMonth == monthKey) {
        updated.add(rule);
        continue;
      }

      final txId = rule.deterministicTxIdForMonth(monthKey);
      if (existingIds.contains(txId)) {
        // Already posted earlier (e.g. synced from another device)
        updated.add(rule.copyWith(lastTriggeredMonth: monthKey));
        dirty = true;
        continue;
      }

      final ledger = _resolveLedger(rule, ledgers);
      final category = _resolveCategory(rule, categories);
      if (ledger == null || category == null) {
        updated.add(rule);
        continue;
      }

      final occurredAt =
          '$monthKey-${effectiveDay.toString().padLeft(2, '0')}';
      final noteText = rule.note.trim().isNotEmpty
          ? rule.note.trim()
          : '${rule.name}（自动记账）';

      try {
        final created = await firestore.createTransactionWithId(
          txId: txId,
          uid: uid,
          ledgerId: ledger.id,
          categoryId: category.id,
          categoryName: category.name,
          type: rule.type,
          amount: rule.amount,
          occurredAt: occurredAt,
          note: noteText,
          currency: rule.currency,
          source: 'manual',
        );
        final nextRule = rule.copyWith(lastTriggeredMonth: monthKey);
        updated.add(nextRule);
        dirty = true;
        if (created) {
          triggered.add(nextRule);
        }
      } catch (_) {
        updated.add(rule);
      }
    }

    if (dirty) {
      await saveRules(uid, updated);
    }

    return AutomationRunResult(
      updatedRules: updated,
      triggeredRules: triggered,
    );
  }

  /// Immediately records one transaction from [rule] using today's date.
  Future<void> runRuleNow({
    required String uid,
    required RecurringRuleModel rule,
    required List<LedgerModel> ledgers,
    required List<CategoryModel> categories,
    required FirestoreService firestore,
    DateTime? now,
  }) async {
    final ledger = _resolveLedger(rule, ledgers);
    final category = _resolveCategory(rule, categories);
    if (ledger == null || category == null) {
      throw StateError('请先创建账本和对应收支分类');
    }
    final dt = now ?? DateTime.now();
    final dateStr =
        '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    final noteText =
        rule.note.trim().isNotEmpty ? rule.note.trim() : rule.name;

    await firestore.createTransaction(
      uid: uid,
      ledgerId: ledger.id,
      categoryId: category.id,
      categoryName: category.name,
      type: rule.type,
      amount: rule.amount,
      occurredAt: dateStr,
      note: noteText,
      currency: rule.currency,
      source: 'manual',
    );
  }
}
