import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/ledger_models.dart';

/// Escapes a single CSV field according to RFC 4180.
String escapeCsvField(String value) {
  final needsQuotes = value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r');
  if (!needsQuotes) return value;
  final escaped = value.replaceAll('"', '""');
  return '"$escaped"';
}

/// Builds CSV text (without BOM) sorted by occurredAt descending.
String buildTransactionsCsvContent({
  required List<TransactionModel> transactions,
  required List<LedgerModel> ledgers,
}) {
  final ledgerMap = {for (final l in ledgers) l.id: l};
  final sorted = [...transactions]
    ..sort((a, b) {
      final cmp = b.occurredAt.compareTo(a.occurredAt);
      if (cmp != 0) return cmp;
      return b.id.compareTo(a.id);
    });

  final buffer = StringBuffer();
  buffer.writeln('日期,账本,收支类型,分类,金额,币种,备注,来源');

  for (final tx in sorted) {
    final ledger = ledgerMap[tx.ledgerId];
    final ledgerName = ledger?.name ?? '未命名账本';
    final typeLabel = tx.type == CategoryType.income ? '收入' : '支出';
    final currency = resolveTxCurrency(tx, ledger);
    final amountStr = tx.amount.toStringAsFixed(currency == 'JPY' ? 0 : 2);
    final sourceLabel = switch (tx.source) {
      'gemini' => 'AI速记',
      'shortcut' => '快捷指令',
      _ => '手动/模板',
    };

    final row = [
      tx.occurredAt,
      ledgerName,
      typeLabel,
      tx.categoryName,
      amountStr,
      currency,
      tx.note,
      sourceLabel,
    ].map(escapeCsvField).join(',');
    buffer.writeln(row);
  }

  return buffer.toString();
}

/// Returns UTF-8 bytes prefixed with UTF-8 BOM (0xEF, 0xBB, 0xBF) so Excel and
/// Apple Numbers open Chinese characters without garbled encoding.
List<int> buildTransactionsCsvBytes({
  required List<TransactionModel> transactions,
  required List<LedgerModel> ledgers,
}) {
  const utf8Bom = [0xEF, 0xBB, 0xBF];
  final csvText = buildTransactionsCsvContent(
    transactions: transactions,
    ledgers: ledgers,
  );
  return [...utf8Bom, ...utf8.encode(csvText)];
}

class CsvExportService {
  Future<File> writeBackupFile({
    required List<TransactionModel> transactions,
    required List<LedgerModel> ledgers,
    DateTime? now,
  }) async {
    final dir = await getTemporaryDirectory();
    final stamp = DateFormat('yyyyMMdd_HHmm').format(now ?? DateTime.now());
    final file = File('${dir.path}/喵喵速记备份_$stamp.csv');
    final bytes = buildTransactionsCsvBytes(
      transactions: transactions,
      ledgers: ledgers,
    );
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<ShareResult> exportAndShare({
    required List<TransactionModel> transactions,
    required List<LedgerModel> ledgers,
    Rect? sharePositionOrigin,
  }) async {
    final file = await writeBackupFile(
      transactions: transactions,
      ledgers: ledgers,
    );
    return SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/csv')],
        subject: '喵喵速记账单 CSV 备份',
        text: '喵喵速记共导出 ${transactions.length} 笔账单（UTF-8 BOM，可直接用 Excel / Numbers 打开）',
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }
}
