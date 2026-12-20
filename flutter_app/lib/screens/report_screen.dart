import 'dart:math';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../services/api_service.dart';

enum ReportGranularity { daily, weekly, monthly, yearly }
enum CurrencyViewMode { both, cny, usd }

class _Bucket {
  final String key;
  final String label;
  double income = 0;
  double expense = 0;

  _Bucket(this.key, this.label);
}

class ReportScreen extends StatefulWidget {
  final List<LedgerModel> ledgers;
  final List<TransactionModel> transactions;
  final String selectedLedgerId;
  final void Function(String id) onSelectLedger;
  final ApiService apiService;

  const ReportScreen({
    super.key,
    required this.ledgers,
    required this.transactions,
    required this.selectedLedgerId,
    required this.onSelectLedger,
    required this.apiService,
  });

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  static const _ink = Color(0xFF3B2F2F);
  static const _border = Color(0xFFF0E4D2);

  ReportGranularity _granularity = ReportGranularity.monthly;
  CurrencyViewMode _currencyMode = CurrencyViewMode.both;
  final Map<String, ReportInsightResult> _insights = {};
  final Map<String, bool> _loadingInsight = {};
  final Map<String, String?> _insightError = {};

  String _isoWeekKey(String dateStr) {
    final dt = DateTime.tryParse(dateStr);
    if (dt == null) return dateStr.substring(0, 7);
    final thursday = dt.add(Duration(days: 4 - dt.weekday));
    final firstJan = DateTime(thursday.year, 1, 1);
    final weekNo = ((thursday.difference(firstJan).inDays) ~/ 7) + 1;
    return '${thursday.year}-W${weekNo.toString().padLeft(2, '0')}';
  }

  Future<void> _fetchInsight({
    required String ledgerName,
    required String currency,
    required double totalIncome,
    required double totalExpense,
    required List<Map<String, dynamic>> topExp,
    required List<Map<String, dynamic>> topInc,
    required List<_Bucket> series,
  }) async {
    setState(() {
      _loadingInsight[currency] = true;
      _insightError[currency] = null;
    });
    try {
      const periodLabels = {
        ReportGranularity.daily: '近14天（按日）',
        ReportGranularity.weekly: '近8周（按周）',
        ReportGranularity.monthly: '近6个月（按月）',
        ReportGranularity.yearly: '年度汇总',
      };
      final result = await widget.apiService.generateReportInsight(
        ledgerName: ledgerName,
        currency: currency,
        periodLabel: periodLabels[_granularity] ?? '近期',
        totalIncome: totalIncome,
        totalExpense: totalExpense,
        netBalance: totalIncome - totalExpense,
        topExpenseCategories: topExp,
        topIncomeCategories: topInc,
        trendSeries: series
            .map((b) => {
                  'label': b.label,
                  'income': b.income,
                  'expense': b.expense,
                  'net': b.income - b.expense,
                })
            .toList(),
      );
      setState(() {
        _insights[currency] = result;
        _loadingInsight[currency] = false;
      });
    } catch (e) {
      setState(() {
        _insightError[currency] = e.toString();
        _loadingInsight[currency] = false;
      });
    }
  }

  Widget _buildCurrencySection(
    String currency,
    List<TransactionModel> ledgerScoped,
    Map<String, LedgerModel> ledgerMap,
    LedgerModel? activeLedger,
  ) {
    final isUsd = currency == 'USD';
    final badgeBg = isUsd ? const Color(0xFFE8F0FE) : const Color(0xFFFFF3C4);
    final badgeInk = isUsd ? const Color(0xFF3E6BC7) : const Color(0xFFB45309);
    final title = isUsd ? '\$ 美元报表 (USD)' : '¥ 人民币报表 (CNY)';

    final scoped = ledgerScoped.where((tx) {
      final resolved = resolveTxCurrency(tx, ledgerMap[tx.ledgerId]);
      return isUsd ? resolved == 'USD' : resolved != 'USD';
    }).toList();

    final now = DateTime.now();
    final buckets = <String, _Bucket>{};

    if (_granularity == ReportGranularity.daily) {
      for (var i = 13; i >= 0; i--) {
        final d = now.subtract(Duration(days: i));
        final key = d.toIso8601String().substring(0, 10);
        buckets[key] = _Bucket(key, key.substring(5));
      }
    } else if (_granularity == ReportGranularity.weekly) {
      for (var i = 7; i >= 0; i--) {
        final d = now.subtract(Duration(days: i * 7));
        final key = _isoWeekKey(d.toIso8601String().substring(0, 10));
        buckets[key] = _Bucket(key, key.substring(5));
      }
    } else if (_granularity == ReportGranularity.monthly) {
      for (var i = 5; i >= 0; i--) {
        final d = DateTime(now.year, now.month - i, 1);
        final key = '${d.year}-${d.month.toString().padLeft(2, '0')}';
        buckets[key] = _Bucket(key, '${d.month}月');
      }
    } else {
      final years = <String>{now.year.toString()};
      for (final tx in scoped) {
        if (tx.occurredAt.length >= 4) years.add(tx.occurredAt.substring(0, 4));
      }
      final sorted = years.toList()..sort();
      for (final yr in sorted) {
        buckets[yr] = _Bucket(yr, '$yr年');
      }
    }

    double totalIncome = 0;
    double totalExpense = 0;
    final expCats = <String, double>{};
    final incCats = <String, double>{};

    for (final tx in scoped) {
      final key = switch (_granularity) {
        ReportGranularity.daily => tx.occurredAt,
        ReportGranularity.weekly => _isoWeekKey(tx.occurredAt),
        ReportGranularity.monthly => tx.occurredAt.substring(0, 7),
        ReportGranularity.yearly => tx.occurredAt.substring(0, 4),
      };
      final bucket = buckets[key];
      if (tx.type == CategoryType.income) {
        totalIncome += tx.amount;
        incCats[tx.categoryName] = (incCats[tx.categoryName] ?? 0) + tx.amount;
        if (bucket != null) bucket.income += tx.amount;
      } else {
        totalExpense += tx.amount;
        expCats[tx.categoryName] = (expCats[tx.categoryName] ?? 0) + tx.amount;
        if (bucket != null) bucket.expense += tx.amount;
      }
    }

    final series = buckets.values.toList();
    double maxVal = 100;
    for (final b in series) {
      maxVal = max(maxVal, max(b.income, b.expense));
    }

    final topExp = expCats.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topInc = incCats.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final insight = _insights[currency];
    final loading = _loadingInsight[currency] == true;
    final error = _insightError[currency];

    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: badgeInk,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: loading || scoped.isEmpty
                    ? null
                    : () => _fetchInsight(
                          ledgerName: activeLedger?.name ?? '全部账本',
                          currency: currency,
                          totalIncome: totalIncome,
                          totalExpense: totalExpense,
                          topExp: topExp
                              .take(6)
                              .map((e) => {'name': e.key, 'total': e.value})
                              .toList(),
                          topInc: topInc
                              .take(6)
                              .map((e) => {'name': e.key, 'total': e.value})
                              .toList(),
                          series: series,
                        ),
                icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                label: Text(loading ? '分析中...' : 'AI 洞察'),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // KPI Strip
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFDF7),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _ReportMetric(
                    '累计收入',
                    formatMoney(totalIncome, currency),
                    const Color(0xFF1F9D8F),
                  ),
                ),
                Expanded(
                  child: _ReportMetric(
                    '累计支出',
                    formatMoney(totalExpense, currency),
                    const Color(0xFFE54D66),
                  ),
                ),
                Expanded(
                  child: _ReportMetric(
                    '净结余',
                    formatMoney(totalIncome - totalExpense, currency),
                    (totalIncome - totalExpense) >= 0
                        ? _ink
                        : const Color(0xFFE54D66),
                  ),
                ),
              ],
            ),
          ),

          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                error,
                style: const TextStyle(fontSize: 12, color: Color(0xFFE54D66)),
              ),
            ),
          if (insight != null)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF9E6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFF3DE8A)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(insight.summary, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 6),
                  ...insight.highlights.map(
                    (h) => Text(
                      '• $h',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF6B5B53),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '建议：${insight.suggestion}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),

          const SizedBox(height: 14),
          if (scoped.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  '当前范围暂无${isUsd ? '美元' : '人民币'}记录',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFFA09086),
                  ),
                ),
              ),
            )
          else ...[
            const Text(
              '收支趋势（薄荷绿：收入 / 草莓红：支出）',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF7A6860),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 190,
              child: BarChart(
                BarChartData(
                  maxY: maxVal * 1.15,
                  gridData:
                      const FlGridData(show: true, drawVerticalLine: false),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (val, _) {
                          final idx = val.toInt();
                          if (idx < 0 || idx >= series.length) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              series[idx].label,
                              style: const TextStyle(fontSize: 10),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: List.generate(series.length, (i) {
                    final b = series[i];
                    return BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: b.income,
                          color: const Color(0xFF2EC4B6),
                          borderRadius: BorderRadius.circular(4),
                          width: 8,
                        ),
                        BarChartRodData(
                          toY: b.expense,
                          color: const Color(0xFFFF6B81),
                          borderRadius: BorderRadius.circular(4),
                          width: 8,
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
            const SizedBox(height: 14),
            _BreakdownList(
              title: '支出名目排行',
              items: topExp,
              total: totalExpense,
              currency: currency,
              barColor: const Color(0xFFFF6B81),
            ),
            const SizedBox(height: 12),
            _BreakdownList(
              title: '收入名目排行',
              items: topInc,
              total: totalIncome,
              currency: currency,
              barColor: const Color(0xFF2EC4B6),
            ),
            if (widget.selectedLedgerId == 'all' &&
                widget.ledgers.length > 1) ...[
              const SizedBox(height: 12),
              const Divider(color: Color(0xFFF5ECE0)),
              const SizedBox(height: 6),
              const Text(
                '各账本对比',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              ...widget.ledgers.map((l) {
                double lInc = 0, lExp = 0;
                for (final tx in scoped) {
                  if (tx.ledgerId == l.id) {
                    if (tx.type == CategoryType.income) {
                      lInc += tx.amount;
                    } else {
                      lExp += tx.amount;
                    }
                  }
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        l.name,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '收 ${formatMoney(lInc, currency)} · 支 ${formatMoney(lExp, currency)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF6B5B53),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ledgerMap = {for (final l in widget.ledgers) l.id: l};
    final activeLedger = widget.selectedLedgerId == 'all'
        ? null
        : ledgerMap[widget.selectedLedgerId];

    final ledgerScoped = widget.selectedLedgerId == 'all'
        ? widget.transactions
        : widget.transactions
            .where((t) => t.ledgerId == widget.selectedLedgerId)
            .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('全部账本'),
                  selected: widget.selectedLedgerId == 'all',
                  selectedColor: const Color(0xFFFFE066),
                  onSelected: (_) => widget.onSelectLedger('all'),
                ),
              ),
              ...widget.ledgers.map((l) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(l.name),
                      selected: widget.selectedLedgerId == l.id,
                      selectedColor: const Color(0xFFFFE066),
                      onSelected: (_) => widget.onSelectLedger(l.id),
                    ),
                  )),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SegmentedButton<CurrencyViewMode>(
          segments: const [
            ButtonSegment(value: CurrencyViewMode.both, label: Text('双币分开看')),
            ButtonSegment(value: CurrencyViewMode.cny, label: Text('¥ 人民币')),
            ButtonSegment(value: CurrencyViewMode.usd, label: Text('\$ 美元')),
          ],
          selected: {_currencyMode},
          onSelectionChanged: (s) => setState(() => _currencyMode = s.first),
        ),
        const SizedBox(height: 10),
        SegmentedButton<ReportGranularity>(
          segments: const [
            ButtonSegment(value: ReportGranularity.daily, label: Text('按日')),
            ButtonSegment(value: ReportGranularity.weekly, label: Text('按周')),
            ButtonSegment(value: ReportGranularity.monthly, label: Text('按月')),
            ButtonSegment(value: ReportGranularity.yearly, label: Text('按年')),
          ],
          selected: {_granularity},
          onSelectionChanged: (s) => setState(() => _granularity = s.first),
        ),
        const SizedBox(height: 14),
        if (_currencyMode == CurrencyViewMode.both ||
            _currencyMode == CurrencyViewMode.cny)
          _buildCurrencySection('CNY', ledgerScoped, ledgerMap, activeLedger),
        if (_currencyMode == CurrencyViewMode.both ||
            _currencyMode == CurrencyViewMode.usd)
          _buildCurrencySection('USD', ledgerScoped, ledgerMap, activeLedger),
      ],
    );
  }
}

class _ReportMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _ReportMetric(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Color(0xFF8C7A70)),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _BreakdownList extends StatelessWidget {
  final String title;
  final List<MapEntry<String, double>> items;
  final double total;
  final String currency;
  final Color barColor;

  const _BreakdownList({
    required this.title,
    required this.items,
    required this.total,
    required this.currency,
    required this.barColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          const Text(
            '暂无数据',
            style: TextStyle(fontSize: 12, color: Color(0xFFA09086)),
          )
        else
          ...items.map((e) {
            final ratio = total > 0 ? (e.value / total).clamp(0.0, 1.0) : 0.0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        e.key,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${formatMoney(e.value, currency)} (${(ratio * 100).toStringAsFixed(1)}%)',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF6B5B53),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(
                    value: ratio,
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(6),
                    backgroundColor: const Color(0xFFF6EFE6),
                    color: barColor,
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}
