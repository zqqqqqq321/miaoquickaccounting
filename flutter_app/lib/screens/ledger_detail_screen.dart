import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../services/firestore_service.dart';

class _DayGroup {
  final String dateStr;
  final String label;
  final List<TransactionModel> items = [];
  double cnyIncome = 0;
  double cnyExpense = 0;
  double usdIncome = 0;
  double usdExpense = 0;

  _DayGroup(this.dateStr, this.label);
}

class LedgerDetailScreen extends StatefulWidget {
  final String uid;
  final List<LedgerModel> ledgers;
  final List<TransactionModel> transactions;
  final String selectedLedgerId;
  final void Function(String id) onSelectLedger;
  final VoidCallback onOpenQuickAdd;
  final void Function(TransactionModel tx) onOpenEditTx;
  final FirestoreService firestore;

  const LedgerDetailScreen({
    super.key,
    required this.uid,
    required this.ledgers,
    required this.transactions,
    required this.selectedLedgerId,
    required this.onSelectLedger,
    required this.onOpenQuickAdd,
    required this.onOpenEditTx,
    required this.firestore,
  });

  @override
  State<LedgerDetailScreen> createState() => _LedgerDetailScreenState();
}

class _LedgerDetailScreenState extends State<LedgerDetailScreen> {
  static const _ink = Color(0xFF2B2E34);
  static const _lineColor = Color(0xFFE6E8ED);
  static const _muted = Color(0xFF8A9099);
  static const _mint = Color(0xFF2BB69B);
  static const _coral = Color(0xFFF26C57);
  static const _amber = Color(0xFFE09B24);

  late final DateTime _activeMonth;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _activeMonth = DateTime(now.year, now.month, 1);
  }

  String _formatDayLabel(String dateStr) {
    final parts = dateStr.split('-');
    if (parts.length != 3) return dateStr;
    final m = int.tryParse(parts[1]) ?? 1;
    final d = int.tryParse(parts[2]) ?? 1;
    return '$m月$d日';
  }

  @override
  Widget build(BuildContext context) {
    final activeLedger = widget.ledgers
            .where((l) => l.id == widget.selectedLedgerId)
            .firstOrNull ??
        widget.ledgers.firstOrNull;
    final effectiveLedgerId = activeLedger?.id ?? '';
    final monthKey =
        '${_activeMonth.year}-${_activeMonth.month.toString().padLeft(2, '0')}';

    final scoped = widget.transactions
        .where((tx) =>
            (effectiveLedgerId.isEmpty || tx.ledgerId == effectiveLedgerId) &&
            tx.occurredAt.startsWith(monthKey))
        .toList()
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));

    double incCny = 0, incUsd = 0;
    double expCny = 0, expUsd = 0;
    final groupMap = <String, _DayGroup>{};

    for (final tx in scoped) {
      final cur = resolveTxCurrency(tx, activeLedger);
      final group = groupMap.putIfAbsent(
        tx.occurredAt,
        () => _DayGroup(tx.occurredAt, _formatDayLabel(tx.occurredAt)),
      );
      group.items.add(tx);
      if (tx.type == CategoryType.income) {
        if (cur == 'USD') {
          incUsd += tx.amount;
          group.usdIncome += tx.amount;
        } else {
          incCny += tx.amount;
          group.cnyIncome += tx.amount;
        }
      } else {
        if (cur == 'USD') {
          expUsd += tx.amount;
          group.usdExpense += tx.amount;
        } else {
          expCny += tx.amount;
          group.cnyExpense += tx.amount;
        }
      }
    }

    final dayGroups = groupMap.values.toList()
      ..sort((a, b) => b.dateStr.compareTo(a.dateStr));
    final netCny = incCny - expCny;
    final monthShort = '${_activeMonth.month}月';
    final showUsd = incUsd > 0 || expUsd > 0 || activeLedger?.currency == 'USD';

    return Container(
      color: Colors.white,
      child: Column(
        children: [
          // Top-left ledger dropdown + centered balance strip
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Column(
              children: [
                if (widget.ledgers.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F6F8),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFE6E8ED)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: effectiveLedgerId.isNotEmpty ? effectiveLedgerId : null,
                          isDense: true,
                          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: Color(0xFF6E7582)),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _ink),
                          items: widget.ledgers.map((l) {
                            final dot = Color(parseHexColor(l.color));
                            return DropdownMenuItem<String>(
                              value: l.id,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircleAvatar(radius: 4.5, backgroundColor: dot),
                                  const SizedBox(width: 6),
                                  Text('${l.name}${l.currency == 'DUAL' ? ' (双币)' : ''}'),
                                ],
                              ),
                            );
                          }).toList(),
                          onChanged: (v) {
                            if (v != null) widget.onSelectLedger(v);
                          },
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  '$monthShort结余 ${formatMoney(netCny, 'CNY')}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: netCny < 0 ? _coral : _mint,
                  ),
                ),
              ],
            ),
          ),

          // Hero row: Income | Circular Target-Pin 记一笔 | Expense
          SizedBox(
            height: 124,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  bottom: 0,
                  child: Container(width: 1, height: 18, color: _lineColor),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('$monthShort收入', style: const TextStyle(fontSize: 12, color: _coral)),
                            const SizedBox(height: 4),
                            Text(
                              formatMoney(incCny, 'CNY'),
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _coral),
                            ),
                            if (showUsd)
                              Text(
                                formatMoney(incUsd, 'USD'),
                                style: const TextStyle(fontSize: 11, color: _muted),
                              ),
                          ],
                        ),
                      ),
                      GestureDetector(
                        onTap: widget.onOpenQuickAdd,
                        child: Container(
                          width: 92,
                          height: 92,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: _coral, width: 2.5),
                            boxShadow: [
                              BoxShadow(
                                color: _coral.withOpacity(0.14),
                                blurRadius: 14,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ClipOval(
                                child: Image.asset(
                                  'assets/app_icon.jpg',
                                  width: 44,
                                  height: 44,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              const SizedBox(height: 3),
                              const Text(
                                '记一笔',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFD86A5A)),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('$monthShort支出', style: const TextStyle(fontSize: 12, color: _mint)),
                            const SizedBox(height: 4),
                            Text(
                              formatMoney(expCny, 'CNY'),
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _mint),
                            ),
                            if (showUsd)
                              Text(
                                formatMoney(expUsd, 'USD'),
                                style: const TextStyle(fontSize: 11, color: _muted),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Continuous Center Timeline
          Expanded(
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.center,
                    child: Container(width: 1, color: _lineColor),
                  ),
                ),
                if (dayGroups.isEmpty)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        '本月还没有记录\n点击上方「记一笔」开始记账',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: _muted, height: 1.6),
                      ),
                    ),
                  )
                else
                  ListView.builder(
                    padding: const EdgeInsets.only(bottom: 96, top: 4),
                    itemCount: dayGroups.length,
                    itemBuilder: (context, idx) {
                      final g = dayGroups[idx];
                      final net = g.cnyIncome - g.cnyExpense;
                      return Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 12),
                                    child: Text(
                                      g.label,
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(fontSize: 12, color: _muted),
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFC5CAD3),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 12),
                                    child: Text(
                                      '${net > 0 ? '+' : net < 0 ? '-' : ''}${net.abs().toStringAsFixed(2)}',
                                      style: const TextStyle(fontSize: 12, color: _muted),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ...g.items.map((tx) {
                            final isIncome = tx.type == CategoryType.income;
                            final cur = resolveTxCurrency(tx, activeLedger);
                            final accent = isIncome ? _amber : _mint;
                            final meta = tx.note;

                            return Dismissible(
                              key: Key(tx.id),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 16),
                                color: _coral,
                                child: const Icon(Icons.delete_outline, color: Colors.white),
                              ),
                              onDismissed: (_) => widget.firestore.deleteTransaction(tx.id),
                              child: InkWell(
                                onTap: () => widget.onOpenEditTx(tx),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: isIncome
                                            ? Padding(
                                                padding: const EdgeInsets.only(right: 12),
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.end,
                                                  children: [
                                                    Text(
                                                      '${tx.categoryName} ${cur == 'USD' ? '\$' : ''}${tx.amount.toStringAsFixed(2)}',
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight: FontWeight.w600,
                                                        color: _ink,
                                                      ),
                                                    ),
                                                    if (meta.isNotEmpty)
                                                      Text(
                                                        meta,
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: const TextStyle(fontSize: 11, color: _muted),
                                                      ),
                                                  ],
                                                ),
                                              )
                                            : const SizedBox.shrink(),
                                      ),
                                      Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          shape: BoxShape.circle,
                                          border: Border.all(color: accent, width: 1.4),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          tx.categoryName.isNotEmpty
                                              ? tx.categoryName.substring(0, 1)
                                              : '账',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: accent,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: !isIncome
                                            ? Padding(
                                                padding: const EdgeInsets.only(left: 12),
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      '${tx.categoryName} ${cur == 'USD' ? '\$' : ''}${tx.amount.toStringAsFixed(2)}',
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight: FontWeight.w600,
                                                        color: _ink,
                                                      ),
                                                    ),
                                                    if (meta.isNotEmpty)
                                                      Text(
                                                        meta,
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: const TextStyle(fontSize: 11, color: _muted),
                                                      ),
                                                  ],
                                                ),
                                              )
                                            : const SizedBox.shrink(),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
