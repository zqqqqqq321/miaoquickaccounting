import 'dart:math';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/ledger_models.dart';
import '../services/api_service.dart';
import '../utils/app_colors.dart';
import '../utils/category_style.dart';

enum ReportGranularity { daily, weekly, monthly, yearly }
enum CurrencyViewMode { both, consolidatedCny, cny, usd }
enum ReportRangePreset { last7Days, thisMonth, lastMonth, last3Months, thisYear, all, custom }

class _Bucket {
  final String key;
  final String label;
  double income = 0;
  double expense = 0;

  _Bucket(this.key, this.label);
}

class ReportScreen extends StatefulWidget {
  final List<LedgerModel> ledgers;
  final List<CategoryModel> categories;
  final List<TransactionModel> transactions;
  final Set<String> selectedLedgerIds;
  final void Function(Set<String> ids) onSelectLedgers;
  final ApiService apiService;
  final void Function(TransactionModel tx)? onOpenEditTx;
  final double usdToCnyRate;
  final Future<void> Function(double rate)? onUpdateUsdToCnyRate;

  const ReportScreen({
    super.key,
    required this.ledgers,
    this.categories = const [],
    required this.transactions,
    required this.selectedLedgerIds,
    required this.onSelectLedgers,
    required this.apiService,
    this.onOpenEditTx,
    this.usdToCnyRate = defaultUsdToCnyRate,
    this.onUpdateUsdToCnyRate,
  });

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  static const _ink = AppColors.ink;
  static const _muted = AppColors.muted;
  static const _border = AppColors.border;
  static const _coral = AppColors.expense;
  static const _mint = AppColors.income;

  ReportGranularity _granularity = ReportGranularity.daily;
  CurrencyViewMode _currencyMode = CurrencyViewMode.both;
  ReportRangePreset _preset = ReportRangePreset.thisMonth;
  late DateTime _startDate;
  late DateTime _endDate;
  bool _userPickedRange = false;
  late double _localRate;

  final Map<String, CategoryType> _donutTypeBySection = {};
  final Map<String, int> _touchedSliceBySection = {};
  final Map<String, ReportInsightResult> _insights = {};
  final Map<String, bool> _loadingInsight = {};
  final Map<String, String?> _insightError = {};

  @override
  void initState() {
    super.initState();
    _localRate = widget.usdToCnyRate;
    _initSmartDefaultRange();
  }

  @override
  void didUpdateWidget(covariant ReportScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.usdToCnyRate != widget.usdToCnyRate) {
      _localRate = widget.usdToCnyRate;
    }
    if (!_userPickedRange &&
        oldWidget.transactions.isEmpty &&
        widget.transactions.isNotEmpty) {
      _initSmartDefaultRange();
    }
  }

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  String _fmtDate(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  void _initSmartDefaultRange() {
    final now = DateTime.now();
    final curMonthStart = DateTime(now.year, now.month, 1);
    final curMonthEnd = DateTime(now.year, now.month + 1, 0);
    final curPrefix = '${now.year}-${now.month.toString().padLeft(2, '0')}';

    final hasCurMonth =
        widget.transactions.any((t) => t.occurredAt.startsWith(curPrefix));

    if (hasCurMonth || widget.transactions.isEmpty) {
      _preset = ReportRangePreset.thisMonth;
      _startDate = curMonthStart;
      _endDate = curMonthEnd;
      _granularity = ReportGranularity.daily;
      return;
    }

    // Snap to the latest month that actually contains data
    DateTime? latest;
    for (final tx in widget.transactions) {
      final dt = DateTime.tryParse(tx.occurredAt);
      if (dt != null && (latest == null || dt.isAfter(latest))) {
        latest = dt;
      }
    }
    if (latest != null) {
      final prevMonth = DateTime(now.year, now.month - 1, 1);
      final isPrevMonth =
          latest.year == prevMonth.year && latest.month == prevMonth.month;
      _preset = isPrevMonth
          ? ReportRangePreset.lastMonth
          : ReportRangePreset.custom;
      _startDate = DateTime(latest.year, latest.month, 1);
      _endDate = DateTime(latest.year, latest.month + 1, 0);
      _granularity = ReportGranularity.daily;
    } else {
      _preset = ReportRangePreset.thisMonth;
      _startDate = curMonthStart;
      _endDate = curMonthEnd;
      _granularity = ReportGranularity.daily;
    }
  }

  void _applyPreset(ReportRangePreset preset) {
    final now = _dateOnly(DateTime.now());
    DateTime start;
    DateTime end;
    ReportGranularity gran;

    switch (preset) {
      case ReportRangePreset.last7Days:
        end = now;
        start = now.subtract(const Duration(days: 6));
        gran = ReportGranularity.daily;
      case ReportRangePreset.thisMonth:
        start = DateTime(now.year, now.month, 1);
        end = DateTime(now.year, now.month + 1, 0);
        gran = ReportGranularity.daily;
      case ReportRangePreset.lastMonth:
        start = DateTime(now.year, now.month - 1, 1);
        end = DateTime(now.year, now.month, 0);
        gran = ReportGranularity.daily;
      case ReportRangePreset.last3Months:
        start = DateTime(now.year, now.month - 2, 1);
        end = DateTime(now.year, now.month + 1, 0);
        gran = ReportGranularity.monthly;
      case ReportRangePreset.thisYear:
        start = DateTime(now.year, 1, 1);
        end = DateTime(now.year, 12, 31);
        gran = ReportGranularity.monthly;
      case ReportRangePreset.all:
        DateTime? earliest;
        DateTime? latest;
        for (final tx in widget.transactions) {
          final dt = DateTime.tryParse(tx.occurredAt);
          if (dt == null) continue;
          if (earliest == null || dt.isBefore(earliest)) earliest = dt;
          if (latest == null || dt.isAfter(latest)) latest = dt;
        }
        start = earliest != null ? _dateOnly(earliest) : DateTime(now.year, 1, 1);
        end = latest != null ? _dateOnly(latest) : now;
        final spanDays = end.difference(start).inDays;
        gran = spanDays > 540
            ? ReportGranularity.yearly
            : (spanDays > 62 ? ReportGranularity.monthly : ReportGranularity.daily);
      case ReportRangePreset.custom:
        _pickDateRange();
        return;
    }

    setState(() {
      _userPickedRange = true;
      _preset = preset;
      _startDate = start;
      _endDate = end;
      _granularity = gran;
    });
  }

  void _stepRange(int direction) {
    // direction: -1 = previous period, +1 = next period
    DateTime newStart;
    DateTime newEnd;

    final isFullMonth = _startDate.day == 1 &&
        _endDate.day == DateTime(_endDate.year, _endDate.month + 1, 0).day &&
        _startDate.year == _endDate.year &&
        _startDate.month == _endDate.month;

    if (isFullMonth) {
      newStart = DateTime(_startDate.year, _startDate.month + direction, 1);
      newEnd = DateTime(newStart.year, newStart.month + 1, 0);
    } else if (_preset == ReportRangePreset.thisYear ||
        (_startDate.month == 1 &&
            _startDate.day == 1 &&
            _endDate.month == 12 &&
            _endDate.day == 31 &&
            _startDate.year == _endDate.year)) {
      newStart = DateTime(_startDate.year + direction, 1, 1);
      newEnd = DateTime(_endDate.year + direction, 12, 31);
    } else if (_preset == ReportRangePreset.last3Months) {
      newStart = DateTime(_startDate.year, _startDate.month + (direction * 3), 1);
      newEnd = DateTime(newStart.year, newStart.month + 3, 0);
    } else {
      final spanDays = _endDate.difference(_startDate).inDays + 1;
      newStart = _startDate.add(Duration(days: direction * spanDays));
      newEnd = _endDate.add(Duration(days: direction * spanDays));
    }

    setState(() {
      _userPickedRange = true;
      _preset = ReportRangePreset.custom;
      _startDate = newStart;
      _endDate = newEnd;
    });
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2014, 1, 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
      helpText: '选择报表起止日期',
      saveText: '确定',
      cancelText: '取消',
      confirmText: '确定',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
                primary: _coral,
                onPrimary: Colors.white,
                surface: Colors.white,
              ),
        ),
        child: child!,
      ),
    );
    if (picked == null) return;
    final start = _dateOnly(picked.start);
    final end = _dateOnly(picked.end);
    final spanDays = end.difference(start).inDays + 1;

    setState(() {
      _userPickedRange = true;
      _preset = ReportRangePreset.custom;
      _startDate = start;
      _endDate = end;
      if (spanDays <= 35) {
        _granularity = ReportGranularity.daily;
      } else if (spanDays <= 120) {
        _granularity = ReportGranularity.weekly;
      } else if (spanDays <= 730) {
        _granularity = ReportGranularity.monthly;
      } else {
        _granularity = ReportGranularity.yearly;
      }
    });
  }

  Future<void> _pickSingleDate({required bool isStart}) async {
    final now = DateTime.now();
    final initial = isStart ? _startDate : _endDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2014, 1, 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: isStart ? '选择开始日期' : '选择结束日期',
      confirmText: '确定',
      cancelText: '取消',
    );
    if (picked == null) return;
    final d = _dateOnly(picked);
    setState(() {
      _userPickedRange = true;
      _preset = ReportRangePreset.custom;
      if (isStart) {
        _startDate = d;
        if (_endDate.isBefore(_startDate)) _endDate = _startDate;
      } else {
        _endDate = d;
        if (_startDate.isAfter(_endDate)) _startDate = _endDate;
      }
    });
  }

  String _isoWeekKey(String dateStr) {
    final dt = DateTime.tryParse(dateStr);
    if (dt == null) return dateStr.length >= 7 ? dateStr.substring(0, 7) : dateStr;
    final thursday = dt.add(Duration(days: 4 - dt.weekday));
    final firstJan = DateTime(thursday.year, 1, 1);
    final weekNo = ((thursday.difference(firstJan).inDays) ~/ 7) + 1;
    return '${thursday.year}-W${weekNo.toString().padLeft(2, '0')}';
  }

  Map<String, _Bucket> _buildBuckets(List<TransactionModel> scoped) {
    final buckets = <String, _Bucket>{};
    final spanDays = _endDate.difference(_startDate).inDays + 1;

    if (_granularity == ReportGranularity.daily) {
      if (spanDays <= 62) {
        for (var i = 0; i < spanDays; i++) {
          final d = _startDate.add(Duration(days: i));
          final key = _fmtDate(d);
          buckets[key] = _Bucket(key, '${d.month}/${d.day}');
        }
      } else {
        // Long daily span: keep only days that have records to stay crisp
        final days = <String>{};
        for (final tx in scoped) {
          if (tx.occurredAt.length >= 10) days.add(tx.occurredAt.substring(0, 10));
        }
        final sorted = days.toList()..sort();
        for (final k in sorted) {
          buckets[k] = _Bucket(k, k.substring(5));
        }
      }
    } else if (_granularity == ReportGranularity.weekly) {
      if (spanDays <= 366) {
        var cur = _startDate;
        while (!cur.isAfter(_endDate)) {
          final key = _isoWeekKey(_fmtDate(cur));
          buckets.putIfAbsent(key, () => _Bucket(key, key.substring(5)));
          cur = cur.add(const Duration(days: 7));
        }
        final endKey = _isoWeekKey(_fmtDate(_endDate));
        buckets.putIfAbsent(endKey, () => _Bucket(endKey, endKey.substring(5)));
      } else {
        final weeks = <String>{};
        for (final tx in scoped) {
          weeks.add(_isoWeekKey(tx.occurredAt));
        }
        final sorted = weeks.toList()..sort();
        for (final k in sorted) {
          buckets[k] = _Bucket(k, k.substring(2));
        }
      }
    } else if (_granularity == ReportGranularity.monthly) {
      var cur = DateTime(_startDate.year, _startDate.month, 1);
      final endMonth = DateTime(_endDate.year, _endDate.month, 1);
      final sameYear = _startDate.year == _endDate.year;
      var guard = 0;
      while (!cur.isAfter(endMonth) && guard < 180) {
        final key = '${cur.year}-${cur.month.toString().padLeft(2, '0')}';
        final label = sameYear
            ? '${cur.month}月'
            : '${cur.year.toString().substring(2)}/${cur.month}';
        buckets[key] = _Bucket(key, label);
        cur = DateTime(cur.year, cur.month + 1, 1);
        guard++;
      }
    } else {
      for (var y = _startDate.year; y <= _endDate.year; y++) {
        final yr = y.toString();
        buckets[yr] = _Bucket(yr, '$yr年');
      }
    }

    return buckets;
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
      final rangeLabel = '${_fmtDate(_startDate)} ~ ${_fmtDate(_endDate)}';
      final result = await widget.apiService.generateReportInsight(
        ledgerName: ledgerName,
        currency: currency,
        periodLabel: rangeLabel,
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

  String _presetLabel(ReportRangePreset p) => switch (p) {
        ReportRangePreset.last7Days => '近7天',
        ReportRangePreset.thisMonth => '本月',
        ReportRangePreset.lastMonth => '上月',
        ReportRangePreset.last3Months => '近3月',
        ReportRangePreset.thisYear => '今年',
        ReportRangePreset.all => '全部',
        ReportRangePreset.custom => '自定义',
      };

  String _currencyModeLabel(CurrencyViewMode m) => switch (m) {
        CurrencyViewMode.both => '双币分开',
        CurrencyViewMode.consolidatedCny => '折合人民币',
        CurrencyViewMode.cny => '仅人民币',
        CurrencyViewMode.usd => '仅美元',
      };

  String _granularityLabel(ReportGranularity g) => switch (g) {
        ReportGranularity.daily => '按日',
        ReportGranularity.weekly => '按周',
        ReportGranularity.monthly => '按月',
        ReportGranularity.yearly => '按年',
      };

  String _ledgerFilterLabel(List<LedgerModel> selectedLedgers) {
    if (widget.selectedLedgerIds.isEmpty ||
        selectedLedgers.length == widget.ledgers.length) {
      return '全部账本';
    }
    if (selectedLedgers.length == 1) {
      return selectedLedgers.first.name;
    }
    return '已选${selectedLedgers.length}个账本';
  }

  Future<void> _openLedgerMultiSelectSheet() async {
    final draft = Set<String>.from(widget.selectedLedgerIds);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isAll = draft.isEmpty;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E5EC),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '选择报表账本（支持多选）',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: _ink,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          setModalState(() => draft.clear());
                        },
                        child: const Text(
                          '全选',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _coral,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 8, color: Color(0xFFF2F4F7)),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    activeColor: _coral,
                    value: isAll,
                    title: const Text(
                      '全部账本',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                    onChanged: (_) {
                      setModalState(() => draft.clear());
                    },
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: ListView(
                      shrinkWrap: true,
                      children: widget.ledgers.map((l) {
                        final checked = draft.contains(l.id);
                        return CheckboxListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                          activeColor: Color(parseHexColor(l.color)),
                          value: checked,
                          secondary: CircleAvatar(
                            radius: 6,
                            backgroundColor: Color(parseHexColor(l.color)),
                          ),
                          title: Text(
                            l.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: _ink,
                            ),
                          ),
                          subtitle: Text(
                            currencyShortLabels[l.currency] ?? l.currency,
                            style: const TextStyle(fontSize: 11.5, color: _muted),
                          ),
                          onChanged: (val) {
                            setModalState(() {
                              if (val == true) {
                                draft.add(l.id);
                                if (draft.length == widget.ledgers.length) {
                                  draft.clear();
                                }
                              } else {
                                draft.remove(l.id);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _ink,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        widget.onSelectLedgers(Set<String>.from(draft));
                      },
                      child: Text(
                        draft.isEmpty ? '查看全部账本' : '确定（已选 ${draft.length} 个账本）',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openRateDialog() async {
    final saved = await showDialog<double>(
      context: context,
      builder: (_) => _ExchangeRateDialog(initialRate: _localRate),
    );
    if (saved != null && mounted) {
      setState(() {
        _localRate = saved;
        _currencyMode = CurrencyViewMode.consolidatedCny;
      });
      await widget.onUpdateUsdToCnyRate?.call(saved);
    }
  }

  Future<void> _openCategoryDrillDown({
    required String categoryName,
    required CategoryType type,
    required List<TransactionModel> transactions,
    required Map<String, LedgerModel> ledgerMap,
    required String displayCurrency,
    required bool isConsolidated,
  }) async {
    final sorted = [...transactions]
      ..sort((a, b) {
        final cmp = b.occurredAt.compareTo(a.occurredAt);
        if (cmp != 0) return cmp;
        return b.id.compareTo(a.id);
      });

    double totalDisplay = 0;
    for (final tx in sorted) {
      final cur = resolveTxCurrency(tx, ledgerMap[tx.ledgerId]);
      totalDisplay += isConsolidated
          ? convertToCny(tx.amount, cur, _localRate)
          : tx.amount;
    }

    final visual = resolveCategoryVisualFromList(
      widget.categories,
      categoryName: categoryName,
      type: type,
    );
    final isIncome = type == CategoryType.income;
    final semanticColor = isIncome ? _mint : _coral;
    final rangeLabel = '${_fmtDate(_startDate)} ~ ${_fmtDate(_endDate)}';

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.62,
        minChildSize: 0.35,
        maxChildSize: 0.9,
        builder: (_, scrollCtrl) => SafeArea(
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
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 2, 18, 10),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: visual.color.withValues(alpha: 0.14),
                      child: Icon(visual.icon, size: 18, color: visual.color),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$categoryName · ${sorted.length} 笔',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                          Text(
                            rangeLabel,
                            style: const TextStyle(fontSize: 11.5, color: _muted),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      formatMoney(totalDisplay, displayCurrency),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: semanticColor,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF2F4F7)),
              Expanded(
                child: sorted.isEmpty
                    ? const Center(
                        child: Text(
                          '暂无明细',
                          style: TextStyle(fontSize: 13, color: _muted),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.only(bottom: 24),
                        itemCount: sorted.length,
                        separatorBuilder: (_, __) => const Divider(
                          height: 1,
                          indent: 18,
                          color: Color(0xFFF2F4F7),
                        ),
                        itemBuilder: (_, idx) {
                          final tx = sorted[idx];
                          final ledger = ledgerMap[tx.ledgerId];
                          final origCur = resolveTxCurrency(tx, ledger);
                          final converted = isConsolidated && origCur != 'CNY'
                              ? convertToCny(tx.amount, origCur, _localRate)
                              : null;

                          return ListTile(
                            onTap: widget.onOpenEditTx == null
                                ? null
                                : () {
                                    Navigator.pop(ctx);
                                    widget.onOpenEditTx!(tx);
                                  },
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 2,
                            ),
                            title: Text(
                              tx.note.isNotEmpty ? tx.note : tx.categoryName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: _ink,
                              ),
                            ),
                            subtitle: Text(
                              ledger != null
                                  ? '${tx.occurredAt} · ${ledger.name}'
                                  : tx.occurredAt,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: _muted,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '${isIncome ? '+' : '-'}${formatMoney(tx.amount, origCur)}',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: semanticColor,
                                      ),
                                    ),
                                    if (converted != null)
                                      Text(
                                        '≈ ${formatMoney(converted, 'CNY')}',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          color: _muted,
                                        ),
                                      ),
                                  ],
                                ),
                                if (widget.onOpenEditTx != null) ...[
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 18,
                                    color: Color(0xFFC5CAD3),
                                  ),
                                ],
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

  Widget _buildCompactFilterBar(List<LedgerModel> selectedLedgers) {
    final presets = const [
      (ReportRangePreset.last7Days, '近7天'),
      (ReportRangePreset.thisMonth, '本月'),
      (ReportRangePreset.lastMonth, '上月'),
      (ReportRangePreset.last3Months, '近3月'),
      (ReportRangePreset.thisYear, '今年'),
      (ReportRangePreset.all, '全部'),
      (ReportRangePreset.custom, '自定义'),
    ];

    final granularities = const [
      (ReportGranularity.daily, '按日'),
      (ReportGranularity.weekly, '按周'),
      (ReportGranularity.monthly, '按月'),
      (ReportGranularity.yearly, '按年'),
    ];

    return Column(
      children: [
        // Row 1: 4 compact dropdown pills (账本多选 / 时间范围 / 币种与汇率 / 统计周期)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _DropdownPill(
                key: const Key('report_ledger_dropdown'),
                label: _ledgerFilterLabel(selectedLedgers),
                active: widget.selectedLedgerIds.isNotEmpty,
                onTap: _openLedgerMultiSelectSheet,
              ),
              const SizedBox(width: 6),
              PopupMenuButton<ReportRangePreset>(
                key: const Key('report_range_dropdown'),
                color: Colors.white,
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onSelected: _applyPreset,
                itemBuilder: (_) => presets
                    .map(
                      (entry) => PopupMenuItem<ReportRangePreset>(
                        value: entry.$1,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              entry.$2,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: _preset == entry.$1
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _preset == entry.$1 ? _coral : _ink,
                              ),
                            ),
                            if (_preset == entry.$1)
                              const Icon(Icons.check_rounded, size: 16, color: _coral),
                          ],
                        ),
                      ),
                    )
                    .toList(),
                child: _DropdownPill(
                  label: _presetLabel(_preset),
                  active: false,
                ),
              ),
              const SizedBox(width: 6),
              PopupMenuButton<String>(
                key: const Key('report_currency_dropdown'),
                color: Colors.white,
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onSelected: (val) {
                  if (val == 'edit_rate') {
                    _openRateDialog();
                    return;
                  }
                  setState(() {
                    _currencyMode = switch (val) {
                      'consolidated' => CurrencyViewMode.consolidatedCny,
                      'cny' => CurrencyViewMode.cny,
                      'usd' => CurrencyViewMode.usd,
                      _ => CurrencyViewMode.both,
                    };
                  });
                },
                itemBuilder: (_) => [
                  _currencyMenuItem(
                    'consolidated',
                    '折合人民币（合并）',
                    _currencyMode == CurrencyViewMode.consolidatedCny,
                  ),
                  _currencyMenuItem(
                    'both',
                    '双币分开看',
                    _currencyMode == CurrencyViewMode.both,
                  ),
                  _currencyMenuItem(
                    'cny',
                    '仅人民币 (¥)',
                    _currencyMode == CurrencyViewMode.cny,
                  ),
                  _currencyMenuItem(
                    'usd',
                    '仅美元 (\$)',
                    _currencyMode == CurrencyViewMode.usd,
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem<String>(
                    value: 'edit_rate',
                    child: Row(
                      children: [
                        const Icon(Icons.currency_exchange_rounded,
                            size: 15, color: _coral),
                        const SizedBox(width: 6),
                        Text(
                          '参考汇率 1\$=¥${_localRate.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _coral,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                child: _DropdownPill(
                  label: _currencyModeLabel(_currencyMode),
                  active: _currencyMode == CurrencyViewMode.consolidatedCny,
                ),
              ),
              const SizedBox(width: 6),
              PopupMenuButton<ReportGranularity>(
                key: const Key('report_granularity_dropdown'),
                color: Colors.white,
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onSelected: (g) => setState(() => _granularity = g),
                itemBuilder: (_) => granularities
                    .map(
                      (entry) => PopupMenuItem<ReportGranularity>(
                        value: entry.$1,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              entry.$2,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: _granularity == entry.$1
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _granularity == entry.$1 ? _coral : _ink,
                              ),
                            ),
                            if (_granularity == entry.$1)
                              const Icon(Icons.check_rounded, size: 16, color: _coral),
                          ],
                        ),
                      ),
                    )
                    .toList(),
                child: _DropdownPill(
                  label: _granularityLabel(_granularity),
                  active: false,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Row 2: Minimal single-line Date Range bar (no redundant helper notes)
        Row(
          children: [
            _StepArrowButton(
              icon: Icons.chevron_left_rounded,
              tooltip: '上一周期',
              onTap: _preset == ReportRangePreset.all ? null : () => _stepRange(-1),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8F9FB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => _pickSingleDate(isStart: true),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          child: Text(
                            _fmtDate(_startDate),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Text('至', style: TextStyle(fontSize: 11, color: _muted)),
                    ),
                    Flexible(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => _pickSingleDate(isStart: false),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          child: Text(
                            _fmtDate(_endDate),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _pickDateRange,
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(Icons.date_range_rounded, size: 16, color: _coral),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            _StepArrowButton(
              icon: Icons.chevron_right_rounded,
              tooltip: '下一周期',
              onTap: _preset == ReportRangePreset.all ? null : () => _stepRange(1),
            ),
          ],
        ),
      ],
    );
  }

  PopupMenuItem<String> _currencyMenuItem(
    String value,
    String label,
    bool selected,
  ) {
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? _coral : _ink,
            ),
          ),
          if (selected)
            const Icon(Icons.check_rounded, size: 16, color: _coral),
        ],
      ),
    );
  }

  Widget _buildCurrencySection(
    String sectionKey, // 'CNY', 'USD', or 'CONSOLIDATED'
    List<TransactionModel> rangeScoped,
    Map<String, LedgerModel> ledgerMap,
    List<LedgerModel> selectedLedgers,
  ) {
    final isConsolidated = sectionKey == 'CONSOLIDATED';
    final isUsd = sectionKey == 'USD';
    final displayCurrency = isUsd ? 'USD' : 'CNY';

    final badgeBg = isConsolidated
        ? const Color(0xFFEAF7F3)
        : (isUsd ? const Color(0xFFE8F0FE) : const Color(0xFFFFF1EE));
    final badgeInk = isConsolidated
        ? _mint
        : (isUsd ? const Color(0xFF3E6BC7) : _coral);
    final title = isConsolidated
        ? '¥ 折合人民币总览'
        : (isUsd ? '\$ 美元报表 (USD)' : '¥ 人民币报表 (CNY)');

    final scoped = isConsolidated
        ? rangeScoped
        : rangeScoped.where((tx) {
            final resolved = resolveTxCurrency(tx, ledgerMap[tx.ledgerId]);
            return isUsd ? resolved == 'USD' : resolved != 'USD';
          }).toList();

    final buckets = _buildBuckets(scoped);

    double totalIncome = 0;
    double totalExpense = 0;
    double rawUsdTotal = 0;
    final expCats = <String, double>{};
    final incCats = <String, double>{};
    final expTxByCat = <String, List<TransactionModel>>{};
    final incTxByCat = <String, List<TransactionModel>>{};

    for (final tx in scoped) {
      final resolvedCur = resolveTxCurrency(tx, ledgerMap[tx.ledgerId]);
      final val = isConsolidated
          ? convertToCny(tx.amount, resolvedCur, _localRate)
          : tx.amount;
      if (isConsolidated && resolvedCur == 'USD') {
        rawUsdTotal += tx.amount;
      }

      final safeDate = tx.occurredAt.length >= 10
          ? tx.occurredAt.substring(0, 10)
          : tx.occurredAt;
      final key = switch (_granularity) {
        ReportGranularity.daily => safeDate,
        ReportGranularity.weekly => _isoWeekKey(safeDate),
        ReportGranularity.monthly =>
          safeDate.length >= 7 ? safeDate.substring(0, 7) : safeDate,
        ReportGranularity.yearly =>
          safeDate.length >= 4 ? safeDate.substring(0, 4) : safeDate,
      };
      final bucket = buckets[key];
      if (tx.type == CategoryType.income) {
        totalIncome += val;
        incCats[tx.categoryName] = (incCats[tx.categoryName] ?? 0) + val;
        incTxByCat.putIfAbsent(tx.categoryName, () => []).add(tx);
        if (bucket != null) bucket.income += val;
      } else {
        totalExpense += val;
        expCats[tx.categoryName] = (expCats[tx.categoryName] ?? 0) + val;
        expTxByCat.putIfAbsent(tx.categoryName, () => []).add(tx);
        if (bucket != null) bucket.expense += val;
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

    final insight = _insights[sectionKey];
    final loading = _loadingInsight[sectionKey] == true;
    final error = _insightError[sectionKey];

    final labelStep = series.length <= 6
        ? 1
        : (series.length / 6).ceil().clamp(1, 20);
    final rodWidth = series.length > 20
        ? 3.5
        : (series.length > 10 ? 5.5 : 8.0);

    final defaultDonutType = (totalExpense == 0 && totalIncome > 0)
        ? CategoryType.income
        : CategoryType.expense;
    final donutType = _donutTypeBySection[sectionKey] ?? defaultDonutType;
    final donutItems = donutType == CategoryType.income ? topInc : topExp;
    final donutTotal = donutType == CategoryType.income ? totalIncome : totalExpense;

    final scopeName = selectedLedgers.length == 1
        ? selectedLedgers.first.name
        : (widget.selectedLedgerIds.isEmpty
            ? '全部账本'
            : '${selectedLedgers.length}个账本');

    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: badgeInk,
                        ),
                      ),
                    ),
                    if (isConsolidated)
                      InkWell(
                        key: const Key('report_rate_badge'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: _openRateDialog,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5F6F8),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: _border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '1\$≈¥${_localRate.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: _ink,
                                ),
                              ),
                              const SizedBox(width: 3),
                              const Icon(
                                Icons.edit_rounded,
                                size: 11,
                                color: _muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: loading || scoped.isEmpty
                    ? null
                    : () => _fetchInsight(
                          ledgerName: scopeName,
                          currency: sectionKey,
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
                icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                label: Text(
                  loading ? '分析中...' : 'AI 洞察',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // KPI Strip
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8F9FB),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _ReportMetric(
                        '区间收入',
                        formatMoney(totalIncome, displayCurrency),
                        _mint,
                      ),
                    ),
                    Expanded(
                      child: _ReportMetric(
                        '区间支出',
                        formatMoney(totalExpense, displayCurrency),
                        _coral,
                      ),
                    ),
                    Expanded(
                      child: _ReportMetric(
                        '净结余',
                        formatMoney(totalIncome - totalExpense, displayCurrency),
                        (totalIncome - totalExpense) >= 0 ? _mint : _coral,
                      ),
                    ),
                  ],
                ),
                if (isConsolidated && rawUsdTotal > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    '含美元流水 ${formatMoney(rawUsdTotal, 'USD')}，已按 1 USD = ¥${_localRate.toStringAsFixed(2)} 折算',
                    style: const TextStyle(fontSize: 10.5, color: _muted),
                  ),
                ],
              ],
            ),
          ),

          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                error,
                style: const TextStyle(fontSize: 12, color: _coral),
              ),
            ),
          if (insight != null)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF9EE),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFF5DFB8)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(insight.summary, style: const TextStyle(fontSize: 13, color: _ink)),
                  const SizedBox(height: 6),
                  ...insight.highlights.map(
                    (h) => Text(
                      '• $h',
                      style: const TextStyle(fontSize: 12, color: _muted),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '建议：${insight.suggestion}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                    ),
                  ),
                ],
              ),
            ),

          const SizedBox(height: 14),
          if (scoped.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 22),
              child: Center(
                child: Text(
                  isConsolidated
                      ? '所选范围内暂无账单记录'
                      : '所选范围内暂无${isUsd ? '美元' : '人民币'}记录',
                  style: const TextStyle(fontSize: 12, color: _muted),
                ),
              ),
            )
          else ...[
            const Text(
              '收支趋势（薄荷绿：收入 / 珊瑚红：支出）',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _muted,
              ),
            ),
            const SizedBox(height: 10),
            if (series.isNotEmpty)
              SizedBox(
                height: 190,
                child: BarChart(
                  BarChartData(
                    maxY: maxVal * 1.15,
                    gridData: const FlGridData(show: true, drawVerticalLine: false),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 44,
                          getTitlesWidget: (val, meta) {
                            if (val == meta.max || val < 0) {
                              return const SizedBox.shrink();
                            }
                            final label = val >= 10000
                                ? '${(val / 10000).toStringAsFixed(1)}w'
                                : (val >= 1000
                                    ? '${(val / 1000).toStringAsFixed(1)}k'
                                    : val.toInt().toString());
                            return Text(
                              label,
                              style: const TextStyle(fontSize: 10, color: _muted),
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 24,
                          getTitlesWidget: (val, _) {
                            final idx = val.toInt();
                            if (idx < 0 || idx >= series.length) {
                              return const SizedBox.shrink();
                            }
                            if (idx % labelStep != 0 && idx != series.length - 1) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                series[idx].label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 10, color: _muted),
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
                        barsSpace: 2,
                        barRods: [
                          BarChartRodData(
                            toY: b.income,
                            color: _mint,
                            borderRadius: BorderRadius.circular(3),
                            width: rodWidth,
                          ),
                          BarChartRodData(
                            toY: b.expense,
                            color: _coral,
                            borderRadius: BorderRadius.circular(3),
                            width: rodWidth,
                          ),
                        ],
                      );
                    }),
                  ),
                ),
              ),

            // Donut Chart: Category Distribution
            const SizedBox(height: 16),
            _CategoryDonutCard(
              type: donutType,
              categories: widget.categories,
              items: donutItems,
              total: donutTotal,
              currency: displayCurrency,
              touchedIndex: _touchedSliceBySection[sectionKey] ?? -1,
              onToggleType: (t) => setState(() {
                _donutTypeBySection[sectionKey] = t;
                _touchedSliceBySection[sectionKey] = -1;
              }),
              onTouchSlice: (idx) => setState(() {
                _touchedSliceBySection[sectionKey] = idx;
              }),
              onTapCategory: (catName) {
                final txs = donutType == CategoryType.income
                    ? (incTxByCat[catName] ?? const <TransactionModel>[])
                    : (expTxByCat[catName] ?? const <TransactionModel>[]);
                if (txs.isNotEmpty) {
                  _openCategoryDrillDown(
                    categoryName: catName,
                    type: donutType,
                    transactions: txs,
                    ledgerMap: ledgerMap,
                    displayCurrency: displayCurrency,
                    isConsolidated: isConsolidated,
                  );
                }
              },
            ),

            const SizedBox(height: 16),
            _BreakdownList(
              title: '支出名目排行',
              type: CategoryType.expense,
              categories: widget.categories,
              items: topExp.take(8).toList(),
              total: totalExpense,
              currency: displayCurrency,
              barColor: _coral,
              onTapCategory: (catName) => _openCategoryDrillDown(
                categoryName: catName,
                type: CategoryType.expense,
                transactions: expTxByCat[catName] ?? const [],
                ledgerMap: ledgerMap,
                displayCurrency: displayCurrency,
                isConsolidated: isConsolidated,
              ),
            ),
            const SizedBox(height: 14),
            _BreakdownList(
              title: '收入名目排行',
              type: CategoryType.income,
              categories: widget.categories,
              items: topInc.take(6).toList(),
              total: totalIncome,
              currency: displayCurrency,
              barColor: _mint,
              onTapCategory: (catName) => _openCategoryDrillDown(
                categoryName: catName,
                type: CategoryType.income,
                transactions: incTxByCat[catName] ?? const [],
                ledgerMap: ledgerMap,
                displayCurrency: displayCurrency,
                isConsolidated: isConsolidated,
              ),
            ),
            if (selectedLedgers.length > 1) ...[
              const SizedBox(height: 12),
              const Divider(color: _border),
              const SizedBox(height: 6),
              const Text(
                '各账本对比',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _ink),
              ),
              const SizedBox(height: 6),
              ...selectedLedgers.map((l) {
                double lInc = 0, lExp = 0;
                for (final tx in scoped) {
                  if (tx.ledgerId == l.id) {
                    final resolvedCur = resolveTxCurrency(tx, ledgerMap[tx.ledgerId]);
                    final val = isConsolidated
                        ? convertToCny(tx.amount, resolvedCur, _localRate)
                        : tx.amount;
                    if (tx.type == CategoryType.income) {
                      lInc += val;
                    } else {
                      lExp += val;
                    }
                  }
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 4.5,
                        backgroundColor: Color(parseHexColor(l.color)),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 4,
                        child: Text(
                          l.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 6,
                        child: Text.rich(
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          TextSpan(
                            style: const TextStyle(fontSize: 11.5, color: _muted),
                            children: [
                              TextSpan(
                                text: '收 ${formatMoney(lInc, displayCurrency)}',
                                style: const TextStyle(color: _mint),
                              ),
                              const TextSpan(text: ' · '),
                              TextSpan(
                                text: '支 ${formatMoney(lExp, displayCurrency)}',
                                style: const TextStyle(color: _coral),
                              ),
                            ],
                          ),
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
    final effectiveLedgerIds = widget.selectedLedgerIds
        .where(ledgerMap.containsKey)
        .toSet();
    final selectedLedgers = effectiveLedgerIds.isEmpty
        ? widget.ledgers
        : widget.ledgers.where((l) => effectiveLedgerIds.contains(l.id)).toList();

    final startStr = _fmtDate(_startDate);
    final endStr = _fmtDate(_endDate);

    final rangeScoped = widget.transactions.where((t) {
      if (effectiveLedgerIds.isNotEmpty &&
          !effectiveLedgerIds.contains(t.ledgerId)) {
        return false;
      }
      final datePart =
          t.occurredAt.length >= 10 ? t.occurredAt.substring(0, 10) : t.occurredAt;
      return datePart.compareTo(startStr) >= 0 && datePart.compareTo(endStr) <= 0;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        _buildCompactFilterBar(selectedLedgers),
        const SizedBox(height: 12),

        if (_currencyMode == CurrencyViewMode.consolidatedCny)
          _buildCurrencySection(
            'CONSOLIDATED',
            rangeScoped,
            ledgerMap,
            selectedLedgers,
          )
        else ...[
          if (_currencyMode == CurrencyViewMode.both ||
              _currencyMode == CurrencyViewMode.cny)
            _buildCurrencySection('CNY', rangeScoped, ledgerMap, selectedLedgers),
          if (_currencyMode == CurrencyViewMode.both ||
              _currencyMode == CurrencyViewMode.usd)
            _buildCurrencySection('USD', rangeScoped, ledgerMap, selectedLedgers),
        ],
      ],
    );
  }
}

class _ExchangeRateDialog extends StatefulWidget {
  final double initialRate;
  const _ExchangeRateDialog({required this.initialRate});

  @override
  State<_ExchangeRateDialog> createState() => _ExchangeRateDialogState();
}

class _ExchangeRateDialogState extends State<_ExchangeRateDialog> {
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialRate.toStringAsFixed(2));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = double.tryParse(_ctrl.text.trim());
    if (parsed == null || parsed <= 0 || parsed >= 1000) {
      setState(() => _error = '请输入有效的参考汇率（如 7.20）');
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('设置参考汇率 (CNY ↔ USD)'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '用于「折合人民币」合并总览与双币预算折算（默认 7.20）',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              prefixText: '1 USD = ¥ ',
              errorText: _error,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(defaultUsdToCnyRate),
          child: const Text('恢复默认'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.expense),
          onPressed: _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _DropdownPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback? onTap;

  const _DropdownPill({
    super.key,
    required this.label,
    required this.active,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = active
        ? AppColors.expense.withValues(alpha: 0.1)
        : const Color(0xFFF5F6F8);
    final border = active
        ? AppColors.expense.withValues(alpha: 0.35)
        : AppColors.border;
    final fg = active ? AppColors.expense : AppColors.ink;

    final content = Container(
      height: 34,
      padding: const EdgeInsets.only(left: 10, right: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 96),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
          Icon(Icons.arrow_drop_down_rounded, size: 17, color: fg),
        ],
      ),
    );

    if (onTap == null) return content;
    return InkWell(
      borderRadius: BorderRadius.circular(17),
      onTap: onTap,
      child: content,
    );
  }
}

class _CategoryDonutCard extends StatelessWidget {
  final CategoryType type;
  final List<CategoryModel> categories;
  final List<MapEntry<String, double>> items;
  final double total;
  final String currency;
  final int touchedIndex;
  final ValueChanged<CategoryType> onToggleType;
  final ValueChanged<int> onTouchSlice;
  final ValueChanged<String> onTapCategory;

  const _CategoryDonutCard({
    required this.type,
    required this.categories,
    required this.items,
    required this.total,
    required this.currency,
    required this.touchedIndex,
    required this.onToggleType,
    required this.onTouchSlice,
    required this.onTapCategory,
  });

  @override
  Widget build(BuildContext context) {
    // Group beyond top 5 into '其他' for crisp visual legibility
    final slices = <MapEntry<String, double>>[];
    if (items.length <= 6) {
      slices.addAll(items);
    } else {
      slices.addAll(items.take(5));
      final rest = items.skip(5).fold<double>(0, (sum, e) => sum + e.value);
      if (rest > 0) {
        slices.add(MapEntry('其他合并', rest));
      }
    }

    final validTouch =
        touchedIndex >= 0 && touchedIndex < slices.length ? touchedIndex : -1;
    final focusedSlice = validTouch >= 0 ? slices[validTouch] : null;
    final isIncome = type == CategoryType.income;
    final accent = isIncome ? AppColors.income : AppColors.expense;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                '分类占比',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MiniSegmentButton(
                      label: '支出',
                      selected: type == CategoryType.expense,
                      color: AppColors.expense,
                      onTap: () => onToggleType(CategoryType.expense),
                    ),
                    _MiniSegmentButton(
                      label: '收入',
                      selected: type == CategoryType.income,
                      color: AppColors.income,
                      onTap: () => onToggleType(CategoryType.income),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (slices.isEmpty || total <= 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  isIncome ? '暂无收入占比数据' : '暂无支出占比数据',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ),
            )
          else
            Row(
              children: [
                SizedBox(
                  width: 150,
                  height: 150,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      PieChart(
                        PieChartData(
                          sectionsSpace: 2,
                          centerSpaceRadius: 42,
                          pieTouchData: PieTouchData(
                            touchCallback: (event, response) {
                              if (!event.isInterestedForInteractions ||
                                  response == null ||
                                  response.touchedSection == null) {
                                return;
                              }
                              final idx =
                                  response.touchedSection!.touchedSectionIndex;
                              onTouchSlice(idx == touchedIndex ? -1 : idx);
                            },
                          ),
                          sections: List.generate(slices.length, (i) {
                            final e = slices[i];
                            final visual = resolveCategoryVisualFromList(
                              categories,
                              categoryName: e.key,
                              type: type,
                            );
                            final isTouched = i == validTouch;
                            return PieChartSectionData(
                              value: e.value,
                              color: visual.color,
                              radius: isTouched ? 28 : 22,
                              showTitle: false,
                            );
                          }),
                        ),
                      ),
                      SizedBox(
                        width: 78,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              focusedSlice != null
                                  ? focusedSlice.key
                                  : (isIncome ? '总收入' : '总支出'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: AppColors.muted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                formatMoney(
                                  focusedSlice != null
                                      ? focusedSlice.value
                                      : total,
                                  currency,
                                ),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: focusedSlice != null
                                      ? AppColors.ink
                                      : accent,
                                ),
                              ),
                            ),
                            if (focusedSlice != null)
                              Text(
                                '${(focusedSlice.value / total * 100).toStringAsFixed(1)}%',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.muted,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: List.generate(slices.length, (i) {
                      final e = slices[i];
                      final visual = resolveCategoryVisualFromList(
                        categories,
                        categoryName: e.key,
                        type: type,
                      );
                      final pct = (e.value / total * 100).toStringAsFixed(1);
                      final canDrill = e.key != '其他合并';
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: canDrill ? () => onTapCategory(e.key) : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 4,
                            horizontal: 4,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: visual.color,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  e.key,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '$pct%',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _MiniSegmentButton extends StatelessWidget {
  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  const _MiniSegmentButton({
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.muted,
          ),
        ),
      ),
    );
  }
}

class _StepArrowButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  const _StepArrowButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFECEEF2)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 34,
            height: 36,
            child: Icon(
              icon,
              size: 20,
              color: enabled ? const Color(0xFF2B2E34) : const Color(0xFFD0D4DC),
            ),
          ),
        ),
      ),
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
          style: const TextStyle(fontSize: 11, color: Color(0xFF8A9099)),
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
  final CategoryType type;
  final List<CategoryModel> categories;
  final List<MapEntry<String, double>> items;
  final double total;
  final String currency;
  final Color barColor;
  final ValueChanged<String>? onTapCategory;

  const _BreakdownList({
    required this.title,
    required this.type,
    required this.categories,
    required this.items,
    required this.total,
    required this.currency,
    required this.barColor,
    this.onTapCategory,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          const Text(
            '暂无数据',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          )
        else
          ...items.map((e) {
            final ratio = total > 0 ? (e.value / total).clamp(0.0, 1.0) : 0.0;
            final visual = resolveCategoryVisualFromList(
              categories,
              categoryName: e.key,
              type: type,
            );
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onTapCategory == null ? null : () => onTapCategory!(e.key),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(visual.icon, size: 15, color: visual.color),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            e.key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${formatMoney(e.value, currency)} (${(ratio * 100).toStringAsFixed(1)}%)',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF6E7582),
                          ),
                        ),
                        if (onTapCategory != null)
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: Color(0xFFC5CAD3),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    LinearProgressIndicator(
                      value: ratio,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(6),
                      backgroundColor: const Color(0xFFF2F4F7),
                      color: visual.color,
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

