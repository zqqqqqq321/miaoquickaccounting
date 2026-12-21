import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../services/firestore_service.dart';
import '../utils/app_colors.dart';
import '../utils/category_style.dart';

/// Pure filter helper used by [TransactionSearchScreen] and unit tests.
List<TransactionModel> filterTransactions({
  required List<TransactionModel> transactions,
  required Map<String, LedgerModel> ledgerMap,
  String keyword = '',
  String? ledgerId,
  CategoryType? type,
  String? currency,
  double? minAmount,
  double? maxAmount,
}) {
  final kw = keyword.trim().toLowerCase();

  final matched = transactions.where((tx) {
    if (ledgerId != null && ledgerId.isNotEmpty && tx.ledgerId != ledgerId) {
      return false;
    }
    if (type != null && tx.type != type) {
      return false;
    }
    final resolvedCur = resolveTxCurrency(tx, ledgerMap[tx.ledgerId]);
    if (currency != null && currency.isNotEmpty && resolvedCur != currency) {
      return false;
    }
    if (minAmount != null && tx.amount < minAmount) {
      return false;
    }
    if (maxAmount != null && tx.amount > maxAmount) {
      return false;
    }
    if (kw.isNotEmpty) {
      final ledgerName = ledgerMap[tx.ledgerId]?.name ?? '';
      final haystack =
          '${tx.categoryName} ${tx.note} $ledgerName ${tx.occurredAt}'
              .toLowerCase();
      if (!haystack.contains(kw)) {
        return false;
      }
    }
    return true;
  }).toList();

  matched.sort((a, b) {
    final cmp = b.occurredAt.compareTo(a.occurredAt);
    if (cmp != 0) return cmp;
    return b.id.compareTo(a.id);
  });
  return matched;
}

class TransactionSearchScreen extends StatefulWidget {
  final String uid;
  final List<LedgerModel> ledgers;
  final List<CategoryModel> categories;
  final List<TransactionModel> transactions;
  final String initialLedgerId;
  final void Function(TransactionModel tx) onOpenEditTx;
  final FirestoreService firestore;

  const TransactionSearchScreen({
    super.key,
    required this.uid,
    required this.ledgers,
    this.categories = const [],
    required this.transactions,
    required this.initialLedgerId,
    required this.onOpenEditTx,
    required this.firestore,
  });

  @override
  State<TransactionSearchScreen> createState() =>
      _TransactionSearchScreenState();
}

class _TransactionSearchScreenState extends State<TransactionSearchScreen> {
  final _keywordCtrl = TextEditingController();
  final _minCtrl = TextEditingController();
  final _maxCtrl = TextEditingController();

  late bool _allLedgers;
  CategoryType? _typeFilter;
  String? _currencyFilter;
  bool _showFilters = true;

  @override
  void initState() {
    super.initState();
    _allLedgers = widget.initialLedgerId.isEmpty;
  }

  @override
  void dispose() {
    _keywordCtrl.dispose();
    _minCtrl.dispose();
    _maxCtrl.dispose();
    super.dispose();
  }

  double? _parseBound(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return double.tryParse(trimmed);
  }

  bool get _hasActiveFilters =>
      _keywordCtrl.text.trim().isNotEmpty ||
      _typeFilter != null ||
      _currencyFilter != null ||
      _minCtrl.text.trim().isNotEmpty ||
      _maxCtrl.text.trim().isNotEmpty;

  void _resetFilters() {
    setState(() {
      _keywordCtrl.clear();
      _minCtrl.clear();
      _maxCtrl.clear();
      _typeFilter = null;
      _currencyFilter = null;
    });
  }

  Future<void> _deleteWithUndo(TransactionModel tx) async {
    await widget.firestore.deleteTransaction(tx.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '已删除 ${tx.categoryName} ${formatMoney(tx.amount, tx.currency ?? 'CNY')}',
        ),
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
              source: tx.source,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ledgerMap = {for (final l in widget.ledgers) l.id: l};
    final activeLedger = ledgerMap[widget.initialLedgerId];

    // Collect available currencies present in user's data (+ CNY & USD defaults)
    final currencies = <String>{'CNY', 'USD'};
    for (final tx in widget.transactions) {
      currencies.add(resolveTxCurrency(tx, ledgerMap[tx.ledgerId]));
    }
    final currencyOptions = currencies.toList();

    final minAmount = _parseBound(_minCtrl.text);
    final maxAmount = _parseBound(_maxCtrl.text);

    final results = filterTransactions(
      transactions: widget.transactions,
      ledgerMap: ledgerMap,
      keyword: _keywordCtrl.text,
      ledgerId: _allLedgers ? null : widget.initialLedgerId,
      type: _typeFilter,
      currency: _currencyFilter,
      minAmount: minAmount,
      maxAmount: maxAmount,
    );

    double cnyInc = 0, cnyExp = 0, usdInc = 0, usdExp = 0;
    for (final tx in results) {
      final cur = resolveTxCurrency(tx, ledgerMap[tx.ledgerId]);
      if (tx.type == CategoryType.income) {
        if (cur == 'USD') {
          usdInc += tx.amount;
        } else {
          cnyInc += tx.amount;
        }
      } else {
        if (cur == 'USD') {
          usdExp += tx.amount;
        } else {
          cnyExp += tx.amount;
        }
      }
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          tooltip: '返回',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: AppColors.ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Container(
          height: 38,
          margin: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF5F6F8),
            borderRadius: BorderRadius.circular(19),
          ),
          child: TextField(
            key: const Key('search_keyword_field'),
            controller: _keywordCtrl,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 14, color: AppColors.ink),
            decoration: InputDecoration(
              hintText: '搜索备注、分类...',
              hintStyle: const TextStyle(fontSize: 13, color: AppColors.muted),
              prefixIcon: const Icon(Icons.search_rounded, size: 18, color: AppColors.muted),
              suffixIcon: _keywordCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 16, color: AppColors.muted),
                      onPressed: () {
                        _keywordCtrl.clear();
                        setState(() {});
                      },
                    )
                  : null,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 9),
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: _showFilters ? '收起筛选' : '展开筛选',
            onPressed: () => setState(() => _showFilters = !_showFilters),
            icon: Icon(
              _showFilters ? Icons.tune_rounded : Icons.filter_list_rounded,
              size: 20,
              color: _hasActiveFilters ? AppColors.expense : AppColors.ink,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_showFilters)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Row 1: Scope + Type
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        if (widget.ledgers.length > 1 && activeLedger != null) ...[
                          _FilterChipPill(
                            label: _allLedgers ? '全部账本' : activeLedger.name,
                            selected: _allLedgers,
                            accent: AppColors.ink,
                            icon: Icons.book_outlined,
                            onTap: () => setState(() => _allLedgers = !_allLedgers),
                          ),
                          const SizedBox(width: 6),
                        ],
                        _FilterChipPill(
                          label: '全部类型',
                          selected: _typeFilter == null,
                          accent: AppColors.ink,
                          onTap: () => setState(() => _typeFilter = null),
                        ),
                        const SizedBox(width: 6),
                        _FilterChipPill(
                          label: '支出',
                          selected: _typeFilter == CategoryType.expense,
                          accent: AppColors.expense,
                          onTap: () => setState(() => _typeFilter = CategoryType.expense),
                        ),
                        const SizedBox(width: 6),
                        _FilterChipPill(
                          label: '收入',
                          selected: _typeFilter == CategoryType.income,
                          accent: AppColors.income,
                          onTap: () => setState(() => _typeFilter = CategoryType.income),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Row 2: Currency pills
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _FilterChipPill(
                          label: '全部币种',
                          selected: _currencyFilter == null,
                          accent: AppColors.ink,
                          onTap: () => setState(() => _currencyFilter = null),
                        ),
                        ...currencyOptions.map((cur) {
                          final sym = currencySymbols[cur] ?? '';
                          return Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: _FilterChipPill(
                              label: '$sym $cur',
                              selected: _currencyFilter == cur,
                              accent: const Color(0xFF4B8DF8),
                              onTap: () => setState(() => _currencyFilter = cur),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Row 3: Amount range + Reset
                  Row(
                    children: [
                      Expanded(
                        child: _AmountBoundField(
                          controller: _minCtrl,
                          hint: '最低金额',
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('~', style: TextStyle(color: AppColors.muted)),
                      ),
                      Expanded(
                        child: _AmountBoundField(
                          controller: _maxCtrl,
                          hint: '最高金额',
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      if (_hasActiveFilters) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            minimumSize: const Size(0, 34),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: _resetFilters,
                          child: const Text(
                            '重置',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.expense,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),

          // Summary Strip
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: AppColors.surfaceSubtle,
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '共 ${results.length} 笔',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                if (cnyInc > 0 || (usdInc == 0 && usdExp == 0))
                  Text(
                    '收入 ${formatMoney(cnyInc, 'CNY')}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.income,
                    ),
                  ),
                if (cnyExp > 0 || (usdInc == 0 && usdExp == 0))
                  Text(
                    '支出 ${formatMoney(cnyExp, 'CNY')}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.expense,
                    ),
                  ),
                if (usdInc > 0)
                  Text(
                    '收入 ${formatMoney(usdInc, 'USD')}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.income,
                    ),
                  ),
                if (usdExp > 0)
                  Text(
                    '支出 ${formatMoney(usdExp, 'USD')}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.expense,
                    ),
                  ),
              ],
            ),
          ),

          // Results List
          Expanded(
            child: results.isEmpty
                ? const Center(
                    child: Text(
                      '没有找到符合条件的账单',
                      style: TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 32),
                    itemCount: results.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, indent: 64, color: Color(0xFFF2F4F7)),
                    itemBuilder: (context, idx) {
                      final tx = results[idx];
                      final ledger = ledgerMap[tx.ledgerId];
                      final cur = resolveTxCurrency(tx, ledger);
                      final isIncome = tx.type == CategoryType.income;
                      final visual = resolveCategoryVisualFromList(
                        widget.categories,
                        categoryId: tx.categoryId,
                        categoryName: tx.categoryName,
                        type: tx.type,
                      );
                      final amountColor =
                          isIncome ? AppColors.income : AppColors.expense;
                      final amountSign = isIncome ? '+' : '-';

                      return Dismissible(
                        key: Key('search_${tx.id}'),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          color: AppColors.expense,
                          child: const Icon(Icons.delete_outline, color: Colors.white),
                        ),
                        onDismissed: (_) => _deleteWithUndo(tx),
                        child: ListTile(
                          onTap: () => widget.onOpenEditTx(tx),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 2,
                          ),
                          leading: CircleAvatar(
                            radius: 18,
                            backgroundColor: visual.color.withValues(alpha: 0.13),
                            child: Icon(visual.icon, size: 18, color: visual.color),
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  tx.categoryName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                              if (_allLedgers && ledger != null) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF3F4F7),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    ledger.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            tx.note.isNotEmpty
                                ? '${tx.occurredAt} · ${tx.note}'
                                : tx.occurredAt,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                          ),
                          trailing: Text(
                            '$amountSign${formatMoney(tx.amount, cur)}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: amountColor,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final IconData? icon;
  final VoidCallback onTap;

  const _FilterChipPill({
    required this.label,
    required this.selected,
    required this.accent,
    this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? accent : const Color(0xFFF5F6F8),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: selected ? Colors.white : AppColors.ink),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? Colors.white : AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AmountBoundField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  const _AmountBoundField({
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 34,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: const TextStyle(fontSize: 12.5, color: AppColors.ink),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(fontSize: 12, color: AppColors.muted),
          filled: true,
          fillColor: const Color(0xFFF5F6F8),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}
