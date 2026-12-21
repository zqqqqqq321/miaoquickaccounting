import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../services/firestore_service.dart';
import '../utils/app_colors.dart';
import '../utils/category_style.dart';

enum BudgetStatus { healthy, warning, overspent }

class BudgetProgressInfo {
  final double spent;
  final double budget;
  final double ratio;
  final double remaining;
  final BudgetStatus status;
  final Color color;

  const BudgetProgressInfo({
    required this.spent,
    required this.budget,
    required this.ratio,
    required this.remaining,
    required this.status,
    required this.color,
  });
}

/// Computes minimalist monthly budget progress with green -> yellow -> red alert.
BudgetProgressInfo computeBudgetProgress(double spent, double budget) {
  final safeSpent = spent < 0 ? 0.0 : spent;
  final ratio = budget > 0 ? safeSpent / budget : 0.0;
  final remaining = budget - safeSpent;
  final BudgetStatus status;
  final Color color;
  if (ratio > 1.0) {
    status = BudgetStatus.overspent;
    color = AppColors.expense;
  } else if (ratio >= 0.8) {
    status = BudgetStatus.warning;
    color = AppColors.warning;
  } else {
    status = BudgetStatus.healthy;
    color = AppColors.income;
  }
  return BudgetProgressInfo(
    spent: safeSpent,
    budget: budget,
    ratio: ratio,
    remaining: remaining,
    status: status,
    color: color,
  );
}

class _MonthStats {
  final String monthKey; // yyyy-MM
  final int year;
  final int month;
  double cnyIncome = 0;
  double cnyExpense = 0;
  double usdIncome = 0;
  double usdExpense = 0;
  int txCount = 0;

  _MonthStats(this.monthKey, this.year, this.month);
}

sealed class _TimelineEntry {
  final String monthKey;
  final double height;
  const _TimelineEntry(this.monthKey, this.height);
}

class _MonthBannerEntry extends _TimelineEntry {
  final _MonthStats stats;
  final bool isCurrentMonthEmpty;
  _MonthBannerEntry(
    this.stats, {
    this.isCurrentMonthEmpty = false,
  }) : super(stats.monthKey, 52.0);
}

class _DayHeaderEntry extends _TimelineEntry {
  final String dateStr;
  final String label;
  final double cnyNet;
  final double usdNet;
  final bool hasCny;
  final bool hasUsd;

  const _DayHeaderEntry({
    required String monthKey,
    required this.dateStr,
    required this.label,
    required this.cnyNet,
    required this.usdNet,
    required this.hasCny,
    required this.hasUsd,
  }) : super(monthKey, 36.0);
}

class _TxRowEntry extends _TimelineEntry {
  final TransactionModel tx;
  const _TxRowEntry(String monthKey, this.tx) : super(monthKey, 64.0);
}

class _TimelineModel {
  final List<_TimelineEntry> entries;
  final List<_MonthStats> months;
  final Map<String, _MonthStats> monthStatsByKey;
  final Map<String, double> monthOffsetByKey;
  final List<double> cumulativeOffsets;

  const _TimelineModel({
    required this.entries,
    required this.months,
    required this.monthStatsByKey,
    required this.monthOffsetByKey,
    required this.cumulativeOffsets,
  });
}

class LedgerDetailScreen extends StatefulWidget {
  final String uid;
  final List<LedgerModel> ledgers;
  final List<CategoryModel> categories;
  final List<TransactionModel> transactions;
  final String selectedLedgerId;
  final void Function(String id) onSelectLedger;
  final VoidCallback onOpenQuickAdd;
  final void Function(TransactionModel tx) onOpenEditTx;
  final FirestoreService firestore;
  final double usdToCnyRate;

  const LedgerDetailScreen({
    super.key,
    required this.uid,
    required this.ledgers,
    this.categories = const [],
    required this.transactions,
    required this.selectedLedgerId,
    required this.onSelectLedger,
    required this.onOpenQuickAdd,
    required this.onOpenEditTx,
    required this.firestore,
    this.usdToCnyRate = defaultUsdToCnyRate,
  });

  @override
  State<LedgerDetailScreen> createState() => _LedgerDetailScreenState();
}

class _LedgerDetailScreenState extends State<LedgerDetailScreen> {
  static const _ink = AppColors.ink;
  static const _lineColor = Color(0xFFE6E8ED);
  static const _muted = AppColors.muted;
  static const _mint = AppColors.income;
  static const _coral = AppColors.expense;

  final ScrollController _scrollController = ScrollController();
  String? _visibleMonthKey;
  bool _showBackToTop = false;
  _TimelineModel? _cachedModel;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
  }

  @override
  void didUpdateWidget(covariant LedgerDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedLedgerId != widget.selectedLedgerId) {
      _visibleMonthKey = null;
      _showBackToTop = false;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    final model = _cachedModel;
    if (model == null || model.entries.isEmpty || !_scrollController.hasClients) {
      return;
    }
    final offset = _scrollController.offset.clamp(0.0, double.infinity);
    final showTop = offset > 260;

    // Binary search cumulative offsets to identify the currently visible month
    final offsets = model.cumulativeOffsets;
    var lo = 0;
    var hi = model.entries.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (offsets[mid + 1] <= offset + 12) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final monthKey = model.entries[lo].monthKey;
    if (monthKey != _visibleMonthKey || showTop != _showBackToTop) {
      setState(() {
        _visibleMonthKey = monthKey;
        _showBackToTop = showTop;
      });
    }
  }

  String _currentMonthKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  String _formatDayLabel(String dateStr) {
    final dt = DateTime.tryParse(dateStr);
    if (dt == null) return dateStr;
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final wk = weekdays[dt.weekday - 1];
    return '${dt.month}月${dt.day}日 $wk';
  }

  String _formatMonthTitle(int year, int month, {bool includeYear = true}) {
    if (!includeYear && year == DateTime.now().year) {
      return '$month月';
    }
    return '$year年$month月';
  }

  _TimelineModel _buildTimeline(
    List<TransactionModel> scoped,
    LedgerModel? activeLedger,
  ) {
    final sorted = [...scoped]
      ..sort((a, b) {
        final cmp = b.occurredAt.compareTo(a.occurredAt);
        if (cmp != 0) return cmp;
        return b.id.compareTo(a.id);
      });

    final now = DateTime.now();
    final curMonthKey = _currentMonthKey();
    final monthStatsMap = <String, _MonthStats>{};
    final dayItemsByMonth = <String, Map<String, List<TransactionModel>>>{};

    for (final tx in sorted) {
      final safeDate = tx.occurredAt.length >= 10
          ? tx.occurredAt.substring(0, 10)
          : todayDateStr();
      final mKey = safeDate.substring(0, 7);
      final parts = mKey.split('-');
      final y = int.tryParse(parts[0]) ?? now.year;
      final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? now.month) : now.month;

      final ms = monthStatsMap.putIfAbsent(mKey, () => _MonthStats(mKey, y, m));
      ms.txCount++;
      final cur = resolveTxCurrency(tx, activeLedger);
      if (tx.type == CategoryType.income) {
        if (cur == 'USD') {
          ms.usdIncome += tx.amount;
        } else {
          ms.cnyIncome += tx.amount;
        }
      } else {
        if (cur == 'USD') {
          ms.usdExpense += tx.amount;
        } else {
          ms.cnyExpense += tx.amount;
        }
      }

      dayItemsByMonth
          .putIfAbsent(mKey, () => <String, List<TransactionModel>>{})
          .putIfAbsent(safeDate, () => <TransactionModel>[])
          .add(tx);
    }

    // Always keep current month at top if there is historical data so users see
    // current month first and seamlessly scroll straight into prior months.
    final hasAnyTx = sorted.isNotEmpty;
    if (hasAnyTx && !monthStatsMap.containsKey(curMonthKey)) {
      monthStatsMap[curMonthKey] = _MonthStats(curMonthKey, now.year, now.month);
    }

    final monthKeys = monthStatsMap.keys.toList()..sort((a, b) => b.compareTo(a));
    final months = monthKeys.map((k) => monthStatsMap[k]!).toList();

    final entries = <_TimelineEntry>[];
    final monthOffsets = <String, double>{};
    final cumulativeOffsets = <double>[0.0];
    double cursor = 0.0;

    for (final mKey in monthKeys) {
      final stats = monthStatsMap[mKey]!;
      monthOffsets[mKey] = cursor;
      final isCurEmpty = mKey == curMonthKey && stats.txCount == 0;
      final banner = _MonthBannerEntry(stats, isCurrentMonthEmpty: isCurEmpty);
      entries.add(banner);
      cursor += banner.height;
      cumulativeOffsets.add(cursor);

      final dayMap = dayItemsByMonth[mKey];
      if (dayMap == null) continue;
      final dayKeys = dayMap.keys.toList()..sort((a, b) => b.compareTo(a));
      for (final dKey in dayKeys) {
        final items = dayMap[dKey]!;
        double cnyNet = 0, usdNet = 0;
        bool hasCny = false, hasUsd = false;
        for (final tx in items) {
          final cur = resolveTxCurrency(tx, activeLedger);
          final signed = tx.type == CategoryType.income ? tx.amount : -tx.amount;
          if (cur == 'USD') {
            usdNet += signed;
            hasUsd = true;
          } else {
            cnyNet += signed;
            hasCny = true;
          }
        }
        final header = _DayHeaderEntry(
          monthKey: mKey,
          dateStr: dKey,
          label: _formatDayLabel(dKey),
          cnyNet: cnyNet,
          usdNet: usdNet,
          hasCny: hasCny,
          hasUsd: hasUsd,
        );
        entries.add(header);
        cursor += header.height;
        cumulativeOffsets.add(cursor);

        for (final tx in items) {
          final row = _TxRowEntry(mKey, tx);
          entries.add(row);
          cursor += row.height;
          cumulativeOffsets.add(cursor);
        }
      }
    }

    return _TimelineModel(
      entries: entries,
      months: months,
      monthStatsByKey: monthStatsMap,
      monthOffsetByKey: monthOffsets,
      cumulativeOffsets: cumulativeOffsets,
    );
  }

  void _jumpToMonth(String monthKey, _TimelineModel model) {
    final targetOffset = model.monthOffsetByKey[monthKey];
    if (targetOffset == null || !_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final clamped = targetOffset.clamp(0.0, maxScroll);
    _scrollController.animateTo(
      clamped,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
    setState(() => _visibleMonthKey = monthKey);
  }

  Future<void> _showLedgerPicker(LedgerModel? activeLedger) async {
    final counts = <String, int>{};
    for (final tx in widget.transactions) {
      counts[tx.ledgerId] = (counts[tx.ledgerId] ?? 0) + 1;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE2E5EC),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  '切换账本',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _ink),
                ),
              ),
              const SizedBox(height: 6),
              ...widget.ledgers.map((l) {
                final selected = l.id == activeLedger?.id;
                final dot = Color(parseHexColor(l.color));
                final count = counts[l.id] ?? 0;
                return ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  selected: selected,
                  selectedTileColor: _coral.withValues(alpha: 0.08),
                  leading: CircleAvatar(radius: 7, backgroundColor: dot),
                  title: Text(
                    l.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: _ink),
                  ),
                  subtitle: Text(
                    '${currencyShortLabels[l.currency] ?? l.currency} · $count 笔账单',
                    style: const TextStyle(fontSize: 12, color: _muted),
                  ),
                  trailing: selected
                      ? const Icon(Icons.check_circle_rounded, color: _coral, size: 20)
                      : null,
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onSelectLedger(l.id);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showMonthJumpSheet(_TimelineModel model, String activeMonthKey) async {
    if (model.months.isEmpty) return;
    final byYear = <int, List<_MonthStats>>{};
    for (final m in model.months) {
      byYear.putIfAbsent(m.year, () => []).add(m);
    }
    final years = byYear.keys.toList()..sort((a, b) => b.compareTo(a));

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        minChildSize: 0.35,
        maxChildSize: 0.85,
        builder: (_, sheetCtrl) => SafeArea(
          child: Column(
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E5EC),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '快速跳转月份',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _ink),
                    ),
                    Text(
                      '也可直接在时间线上下滑动',
                      style: TextStyle(fontSize: 11, color: _muted),
                    ),
                  ],
                ),
              ),
              const Divider(height: 16, color: Color(0xFFF1F3F6)),
              Expanded(
                child: ListView.builder(
                  controller: sheetCtrl,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  itemCount: years.length,
                  itemBuilder: (_, idx) {
                    final year = years[idx];
                    final items = byYear[year]!;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$year年',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: items.map((m) {
                              final isActive = m.monthKey == activeMonthKey;
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _jumpToMonth(m.monthKey, model);
                                },
                                child: Container(
                                  width: 78,
                                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                                  decoration: BoxDecoration(
                                    color: isActive
                                        ? _coral.withValues(alpha: 0.12)
                                        : const Color(0xFFF6F7F9),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isActive ? _coral : const Color(0xFFEAECEF),
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        '${m.month}月',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: isActive ? _coral : _ink,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${m.txCount}笔',
                                        style: const TextStyle(fontSize: 10, color: _muted),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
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

  Future<void> _deleteWithUndo(TransactionModel tx) async {
    await widget.firestore.deleteTransaction(tx.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已删除 ${tx.categoryName} ${formatMoney(tx.amount, tx.currency ?? 'CNY')}'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: '撤销',
          textColor: const Color(0xFFFFD166),
          onPressed: () {
            widget.firestore.createTransaction(
              uid: widget.uid,
              ledgerId: tx.ledgerId,
              categoryId: tx.categoryId,
              categoryName: tx.categoryName,
              type: tx.type,
              amount: tx.amount,
              occurredAt: tx.occurredAt,
              note: tx.note,
              currency: tx.currency ?? 'CNY',
              accountId: tx.accountId,
              accountName: tx.accountName,
              source: tx.source,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeLedger = widget.ledgers
            .where((l) => l.id == widget.selectedLedgerId)
            .firstOrNull ??
        widget.ledgers.firstOrNull;
    final effectiveLedgerId = activeLedger?.id ?? '';

    final scoped = widget.transactions
        .where((tx) => effectiveLedgerId.isEmpty || tx.ledgerId == effectiveLedgerId)
        .toList();

    final model = _buildTimeline(scoped, activeLedger);
    _cachedModel = model;

    final now = DateTime.now();
    final defaultMonthKey = model.months.isNotEmpty
        ? model.months.first.monthKey
        : _currentMonthKey();
    final activeMonthKey =
        (_visibleMonthKey != null && model.monthStatsByKey.containsKey(_visibleMonthKey))
            ? _visibleMonthKey!
            : defaultMonthKey;
    final activeStats = model.monthStatsByKey[activeMonthKey] ??
        _MonthStats(activeMonthKey, now.year, now.month);

    final isUsdPrimary = activeLedger?.currency == 'USD' &&
        activeStats.cnyIncome == 0 &&
        activeStats.cnyExpense == 0;
    final primaryCur = isUsdPrimary ? 'USD' : 'CNY';
    final primaryInc = isUsdPrimary ? activeStats.usdIncome : activeStats.cnyIncome;
    final primaryExp = isUsdPrimary ? activeStats.usdExpense : activeStats.cnyExpense;
    final primaryNet = primaryInc - primaryExp;
    final showSecondaryUsd =
        !isUsdPrimary && (activeStats.usdIncome > 0 || activeStats.usdExpense > 0);
    final monthLabel = _formatMonthTitle(activeStats.year, activeStats.month, includeYear: false);

    return Material(
      color: Colors.white,
      child: Stack(
        children: [
          Column(
            children: [
              // Top bar: Ledger switcher pill + Month quick-jump pill
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Column(
                  children: [
                    Row(
                      children: [
                        if (widget.ledgers.isNotEmpty)
                          Flexible(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => _showLedgerPicker(activeLedger),
                              child: Container(
                                height: 34,
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF5F6F8),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: const Color(0xFFE6E8ED)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircleAvatar(
                                      radius: 4.5,
                                      backgroundColor: Color(
                                        parseHexColor(activeLedger?.color ?? '#F26C57'),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        '${activeLedger?.name ?? '账本'}${activeLedger?.currency == 'DUAL' ? ' (双币)' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: _ink,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 18,
                                      color: Color(0xFF6E7582),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        const Spacer(),
                        if (model.months.isNotEmpty)
                          InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => _showMonthJumpSheet(model, activeMonthKey),
                            child: Container(
                              height: 34,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF5F3),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: _coral.withValues(alpha: 0.25)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.calendar_month_rounded, size: 15, color: _coral),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${activeStats.year}.${activeStats.month.toString().padLeft(2, '0')}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: _coral,
                                    ),
                                  ),
                                  const Icon(Icons.arrow_drop_down_rounded, size: 17, color: _coral),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$monthLabel结余 ${formatMoney(primaryNet, primaryCur)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: primaryNet < 0 ? _coral : _mint,
                      ),
                    ),
                    if (activeLedger != null && activeLedger.monthlyBudget > 0)
                      _buildBudgetProgressBar(
                        activeLedger: activeLedger,
                        stats: activeStats,
                        primaryCur: primaryCur,
                        primaryExp: primaryExp,
                      ),
                  ],
                ),
              ),

              // Hero row: Dynamic visible-month Income (Mint) | Circular 记一笔 | Expense (Coral)
              SizedBox(
                height: 118,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      bottom: 0,
                      child: Container(width: 1, height: 14, color: _lineColor),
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
                                Text('$monthLabel收入', style: const TextStyle(fontSize: 12, color: _mint)),
                                const SizedBox(height: 4),
                                Text(
                                  formatMoney(primaryInc, primaryCur),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: _mint,
                                  ),
                                ),
                                if (showSecondaryUsd)
                                  Text(
                                    formatMoney(activeStats.usdIncome, 'USD'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11, color: _muted),
                                  ),
                              ],
                            ),
                          ),
                          GestureDetector(
                            onTap: widget.onOpenQuickAdd,
                            child: Container(
                              width: 90,
                              height: 90,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border: Border.all(color: _coral, width: 2.5),
                                boxShadow: [
                                  BoxShadow(
                                    color: _coral.withValues(alpha: 0.14),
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
                                      width: 42,
                                      height: 42,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  const Text(
                                    '记一笔',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFD86A5A),
                                    ),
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
                                Text('$monthLabel支出', style: const TextStyle(fontSize: 12, color: _coral)),
                                const SizedBox(height: 4),
                                Text(
                                  formatMoney(primaryExp, primaryCur),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: _coral,
                                  ),
                                ),
                                if (showSecondaryUsd)
                                  Text(
                                    formatMoney(activeStats.usdExpense, 'USD'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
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

              // Continuous multi-month vertical timeline (virtualized for 5,000+ rows)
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
                    if (model.entries.isEmpty)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            '还没有账单记录\n点击上方「记一笔」开始记账',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13, color: _muted, height: 1.6),
                          ),
                        ),
                      )
                    else
                      ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: model.entries.length,
                        itemBuilder: (context, idx) {
                          final entry = model.entries[idx];
                          return switch (entry) {
                            _MonthBannerEntry() => _buildMonthBanner(entry, activeLedger),
                            _DayHeaderEntry() => _buildDayHeader(entry),
                            _TxRowEntry() => _buildTxRow(entry.tx, activeLedger),
                          };
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (_showBackToTop)
            Positioned(
              right: 16,
              bottom: 16,
              child: FloatingActionButton.small(
                heroTag: 'timeline_top',
                backgroundColor: Colors.white,
                foregroundColor: _coral,
                elevation: 3,
                tooltip: '回到最新',
                onPressed: () {
                  _scrollController.animateTo(
                    0,
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOutCubic,
                  );
                },
                child: const Icon(Icons.vertical_align_top_rounded, size: 20),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBudgetProgressBar({
    required LedgerModel activeLedger,
    required _MonthStats stats,
    required String primaryCur,
    required double primaryExp,
  }) {
    final isDual = activeLedger.currency == 'DUAL';
    final effectiveSpent = isDual
        ? stats.cnyExpense + stats.usdExpense * widget.usdToCnyRate
        : primaryExp;
    final budgetCur = isDual ? 'CNY' : primaryCur;
    final info = computeBudgetProgress(effectiveSpent, activeLedger.monthlyBudget);
    final pct = (info.ratio * 100).round();

    final statusText = switch (info.status) {
      BudgetStatus.overspent =>
        '月预算已超支 ${formatMoney(info.remaining.abs(), budgetCur)} ($pct%)',
      BudgetStatus.warning =>
        '月预算已用 $pct% · 剩 ${formatMoney(info.remaining, budgetCur)}',
      BudgetStatus.healthy =>
        '月预算已用 $pct% · 剩 ${formatMoney(info.remaining, budgetCur)}',
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 2),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: info.status == BudgetStatus.healthy
                        ? FontWeight.w500
                        : FontWeight.w700,
                    color: info.status == BudgetStatus.healthy
                        ? _muted
                        : info.color,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${formatMoney(info.spent, budgetCur)} / ${formatMoney(info.budget, budgetCur)}',
                style: const TextStyle(fontSize: 10.5, color: _muted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              key: const Key('monthly_budget_progress'),
              value: info.ratio.clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: const Color(0xFFF0F2F5),
              color: info.color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthBanner(_MonthBannerEntry entry, LedgerModel? activeLedger) {
    final s = entry.stats;
    final useUsd = activeLedger?.currency == 'USD' &&
        s.cnyIncome == 0 &&
        s.cnyExpense == 0;
    final cur = useUsd ? 'USD' : 'CNY';
    final inc = useUsd ? s.usdIncome : s.cnyIncome;
    final exp = useUsd ? s.usdExpense : s.cnyExpense;

    return SizedBox(
      height: entry.height,
      child: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFFF6F7F9),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE8EBF0)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${s.year}年${s.month}月',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _ink,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: entry.isCurrentMonthEmpty
                    ? const Text(
                        '本月暂无记录 · 往下滑看历史',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: _muted),
                      )
                    : Text.rich(
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        TextSpan(
                          style: const TextStyle(fontSize: 11, color: _muted),
                          children: [
                            TextSpan(
                              text: '收 ${formatMoney(inc, cur)}',
                              style: const TextStyle(
                                color: _mint,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const TextSpan(text: ' · '),
                            TextSpan(
                              text: '支 ${formatMoney(exp, cur)}',
                              style: const TextStyle(
                                color: _coral,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDayHeader(_DayHeaderEntry g) {
    final netVal = g.hasCny ? g.cnyNet : g.usdNet;
    final primaryText = g.hasCny
        ? '${g.cnyNet > 0 ? '+' : g.cnyNet < 0 ? '-' : ''}${formatMoney(g.cnyNet.abs(), 'CNY')}'
        : '${g.usdNet > 0 ? '+' : g.usdNet < 0 ? '-' : ''}${formatMoney(g.usdNet.abs(), 'USD')}';
    final netColor =
        netVal > 0 ? _mint : (netVal < 0 ? _coral : _muted);

    return SizedBox(
      height: g.height,
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                g.label,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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
                primaryText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: netColor,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTxRow(TransactionModel tx, LedgerModel? activeLedger) {
    final isIncome = tx.type == CategoryType.income;
    final cur = resolveTxCurrency(tx, activeLedger);
    final visual = resolveCategoryVisualFromList(
      widget.categories,
      categoryId: tx.categoryId,
      categoryName: tx.categoryName,
      type: tx.type,
    );
    final accent = isIncome ? _mint : visual.color;
    final meta = tx.note;
    final amountText = '${cur == 'USD' ? '\$' : '¥'}${tx.amount.toStringAsFixed(2)}';

    return SizedBox(
      height: 64.0,
      child: Dismissible(
        key: Key(tx.id),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          color: _coral,
          child: const Icon(Icons.delete_outline, color: Colors.white),
        ),
        onDismissed: (_) => _deleteWithUndo(tx),
        child: InkWell(
          onTap: () => widget.onOpenEditTx(tx),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: isIncome
                      ? Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text.rich(
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '${tx.categoryName} ',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: _ink,
                                      ),
                                    ),
                                    TextSpan(
                                      text: '+$amountText',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: _mint,
                                      ),
                                    ),
                                  ],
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
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: accent, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: Icon(visual.icon, size: 17, color: accent),
                ),
                Expanded(
                  child: !isIncome
                      ? Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text.rich(
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '${tx.categoryName} ',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: _ink,
                                      ),
                                    ),
                                    TextSpan(
                                      text: '-$amountText',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: _coral,
                                      ),
                                    ),
                                  ],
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
      ),
    );
  }
}

