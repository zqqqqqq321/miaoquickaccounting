import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import '../models/ledger_models.dart';

class ParsedTransactionResult {
  final String ledgerId;
  final CategoryType type;
  final String currency;
  final String categoryId;
  final String categoryName;
  final double amount;
  final String occurredAt;
  final String note;
  final String reason;

  ParsedTransactionResult({
    required this.ledgerId,
    required this.type,
    required this.currency,
    required this.categoryId,
    required this.categoryName,
    required this.amount,
    required this.occurredAt,
    required this.note,
    required this.reason,
  });
}

class ReportInsightResult {
  final String summary;
  final List<String> highlights;
  final String suggestion;

  ReportInsightResult({
    required this.summary,
    required this.highlights,
    required this.suggestion,
  });
}

class ApiService {
  // Replace with your deployed Cloud Run FastAPI service URL
  static const String baseUrl = 'https://YOUR-CLOUD-RUN-FASTAPI-URL.run.app';

  Future<Map<String, String>> _authHeaders() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('用户未登录');
    }
    final token = await user.getIdToken();
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  Future<ParsedTransactionResult> parseTransactionWithGemini({
    required String text,
    required List<LedgerModel> ledgers,
    required List<CategoryModel> categories,
  }) async {
    final headers = await _authHeaders();
    final resp = await http.post(
      Uri.parse('$baseUrl/v1/ai/parse-transaction'),
      headers: headers,
      body: jsonEncode({
        'text': text,
        'today': todayDateStr(),
        'ledgers': ledgers
            .map((l) => {'id': l.id, 'name': l.name, 'currency': l.currency})
            .toList(),
        'categories': categories
            .map((c) => {
                  'id': c.id,
                  'ledgerId': c.ledgerId,
                  'type': c.type == CategoryType.income ? 'income' : 'expense',
                  'name': c.name,
                })
            .toList(),
      }),
    );

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('FastAPI 识别失败 (${resp.statusCode}): ${resp.body}');
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    final parsed = body['parsed'] as Map<String, dynamic>;
    return ParsedTransactionResult(
      ledgerId: (parsed['ledgerId'] ?? '') as String,
      type: parsed['type'] == 'income' ? CategoryType.income : CategoryType.expense,
      currency: parsed['currency'] == 'USD' ? 'USD' : 'CNY',
      categoryId: (parsed['categoryId'] ?? '') as String,
      categoryName: (parsed['categoryName'] ?? '') as String,
      amount: ((parsed['amount'] ?? 0) as num).toDouble(),
      occurredAt: (parsed['occurredAt'] ?? todayDateStr()) as String,
      note: (parsed['note'] ?? '') as String,
      reason: (parsed['reason'] ?? '') as String,
    );
  }

  Future<ReportInsightResult> generateReportInsight({
    required String ledgerName,
    required String currency,
    required String periodLabel,
    required double totalIncome,
    required double totalExpense,
    required double netBalance,
    required List<Map<String, dynamic>> topExpenseCategories,
    required List<Map<String, dynamic>> topIncomeCategories,
    required List<Map<String, dynamic>> trendSeries,
  }) async {
    final headers = await _authHeaders();
    final resp = await http.post(
      Uri.parse('$baseUrl/v1/ai/report-insight'),
      headers: headers,
      body: jsonEncode({
        'ledgerName': ledgerName,
        'currency': currency,
        'periodLabel': periodLabel,
        'totalIncome': totalIncome,
        'totalExpense': totalExpense,
        'netBalance': netBalance,
        'topExpenseCategories': topExpenseCategories,
        'topIncomeCategories': topIncomeCategories,
        'trendSeries': trendSeries,
      }),
    );

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('生成趋势洞察失败 (${resp.statusCode})');
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    final insight = body['insight'] as Map<String, dynamic>;
    return ReportInsightResult(
      summary: (insight['summary'] ?? '') as String,
      highlights: ((insight['highlights'] ?? []) as List).map((e) => e.toString()).toList(),
      suggestion: (insight['suggestion'] ?? '') as String,
    );
  }
}
