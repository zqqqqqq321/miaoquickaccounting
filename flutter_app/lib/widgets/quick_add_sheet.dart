import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../services/api_service.dart';
import '../services/firestore_service.dart';

class QuickAddSheet extends StatefulWidget {
  final String uid;
  final List<LedgerModel> ledgers;
  final List<CategoryModel> categories;
  final String defaultLedgerId;
  final CategoryType defaultType;
  final TransactionModel? editingTx;
  final FirestoreService firestore;
  final ApiService apiService;

  const QuickAddSheet({
    super.key,
    required this.uid,
    required this.ledgers,
    required this.categories,
    required this.defaultLedgerId,
    this.defaultType = CategoryType.expense,
    required this.editingTx,
    required this.firestore,
    required this.apiService,
  });

  @override
  State<QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<QuickAddSheet> {
  static const _ink = Color(0xFF3B2F2F);
  static const _coral = Color(0xFFFF6B81);
  static const _coralBg = Color(0xFFFFE6EA);
  static const _mint = Color(0xFF2EC4B6);
  static const _mintBg = Color(0xFFD8F6EC);
  static const _sunny = Color(0xFFFFE066);
  static const _border = Color(0xFFF0E4D2);

  bool _geminiMode = false;
  late String _ledgerId;
  late CategoryType _type;
  late String _currency;
  String _categoryId = '';
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _aiCtrl = TextEditingController();
  late String _occurredAt;
  bool _saving = false;
  bool _parsing = false;
  bool _usedGemini = false;
  String? _aiReason;
  String? _error;

  @override
  void initState() {
    super.initState();
    final tx = widget.editingTx;
    if (tx != null) {
      _ledgerId = tx.ledgerId;
      _type = tx.type;
      final ledger = widget.ledgers.where((l) => l.id == tx.ledgerId).firstOrNull;
      final resolved = resolveTxCurrency(tx, ledger);
      _currency = resolved == 'USD' ? 'USD' : 'CNY';
      _categoryId = tx.categoryId;
      _amountCtrl.text = tx.amount.toString();
      _occurredAt = tx.occurredAt;
      _noteCtrl.text = tx.note;
      _usedGemini = tx.source == 'gemini';
    } else {
      _ledgerId = widget.defaultLedgerId.isNotEmpty
          ? widget.defaultLedgerId
          : (widget.ledgers.isNotEmpty ? widget.ledgers.first.id : '');
      final activeLedger =
          widget.ledgers.where((l) => l.id == _ledgerId).firstOrNull;
      _currency = activeLedger?.currency == 'USD' ? 'USD' : 'CNY';
      _type = widget.defaultType;
      _occurredAt = todayDateStr();
      _syncDefaultCategory();
    }
  }

  List<CategoryModel> get _filteredCategories {
    final list = widget.categories.where((c) => c.type == _type).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final seen = <String>{};
    return list.where((c) => seen.add(c.name)).toList();
  }

  void _syncDefaultCategory() {
    final cats = _filteredCategories;
    if (cats.isNotEmpty) {
      if (!cats.any((c) => c.id == _categoryId)) {
        _categoryId = cats.first.id;
      }
    } else {
      _categoryId = '';
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _aiCtrl.dispose();
    super.dispose();
  }

  Future<void> _parseWithGemini() async {
    final text = _aiCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请输入记账描述');
      return;
    }
    setState(() {
      _parsing = true;
      _error = null;
      _aiReason = null;
    });
    try {
      final parsed = await widget.apiService.parseTransactionWithGemini(
        text: text,
        ledgers: widget.ledgers,
        categories: widget.categories,
      );
      setState(() {
        if (widget.editingTx != null &&
            widget.ledgers.any((l) => l.id == parsed.ledgerId)) {
          _ledgerId = parsed.ledgerId;
        }
        _type = parsed.type;
        _currency = parsed.currency == 'USD' ? 'USD' : 'CNY';
        if (widget.categories.any((c) => c.id == parsed.categoryId)) {
          _categoryId = parsed.categoryId;
        } else {
          _syncDefaultCategory();
        }
        if (parsed.amount > 0) {
          _amountCtrl.text = parsed.amount.toString();
        }
        _occurredAt = parsed.occurredAt;
        _noteCtrl.text = parsed.note;
        _aiReason = parsed.reason;
        _usedGemini = true;
        _geminiMode = false;
        _parsing = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _parsing = false;
      });
    }
  }

  Future<void> _pickDate() async {
    final initial = DateTime.tryParse(_occurredAt) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2015),
      lastDate: DateTime(2035),
      helpText: '选择记账日期（年 / 月 / 日）',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked != null) {
      setState(() {
        _occurredAt =
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (_ledgerId.isEmpty) {
      setState(() => _error = '请先选择一个账本');
      return;
    }
    if (amount <= 0) {
      setState(() => _error = '请输入大于 0 的有效金额');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      var catId = _categoryId;
      var catName = _filteredCategories
          .where((c) => c.id == catId)
          .map((c) => c.name)
          .firstOrNull;

      if (catId.isEmpty || catName == null) {
        catName = _type == CategoryType.expense ? '日常支出' : '其他收入';
        catId = await widget.firestore.createCategory(
          uid: widget.uid,
          type: _type,
          name: catName,
          sortOrder: 99,
        );
      }

      if (widget.editingTx != null) {
        await widget.firestore.updateTransaction(
          txId: widget.editingTx!.id,
          ledgerId: _ledgerId,
          categoryId: catId,
          categoryName: catName,
          type: _type,
          amount: amount,
          currency: _currency,
          occurredAt: _occurredAt,
          note: _noteCtrl.text,
        );
      } else {
        await widget.firestore.createTransaction(
          uid: widget.uid,
          ledgerId: _ledgerId,
          categoryId: catId,
          categoryName: catName,
          type: _type,
          amount: amount,
          currency: _currency,
          occurredAt: _occurredAt,
          note: _noteCtrl.text,
          source: _usedGemini ? 'gemini' : 'manual',
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() {
        _error = e.toString();
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final cats = _filteredCategories;
    final isExpense = _type == CategoryType.expense;
    final headerBg = isExpense ? _coralBg : _mintBg;
    final accent = isExpense ? _coral : _mint;
    final currentLedger =
        widget.ledgers.where((l) => l.id == _ledgerId).firstOrNull;
    final symbol = currencySymbols[_currency] ?? '¥';

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
        color: const Color(0xFFFFFDF7),
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top Colored Banner with Income / Expense Toggle at the VERY TOP
              Container(
                color: headerBg,
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.85),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _TopTypeButton(
                                    label: '记支出',
                                    selected: isExpense,
                                    activeColor: _coral,
                                    onTap: () {
                                      setState(() {
                                        _type = CategoryType.expense;
                                        _syncDefaultCategory();
                                      });
                                    },
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: _TopTypeButton(
                                    label: '记收入',
                                    selected: !isExpense,
                                    activeColor: _mint,
                                    onTap: () {
                                      setState(() {
                                        _type = CategoryType.income;
                                        _syncDefaultCategory();
                                      });
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded, color: _ink),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(Icons.menu_book_rounded, size: 15, color: _ink),
                        const SizedBox(width: 6),
                        Text(
                          widget.editingTx != null
                              ? '编辑账目'
                              : (currentLedger?.name ?? '未选择'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.editingTx == null) ...[
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(child: Text('手动记账')),
                              selected: !_geminiMode,
                              selectedColor: _sunny,
                              onSelected: (_) => setState(() => _geminiMode = false),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(child: Text('AI 一句话记账')),
                              selected: _geminiMode,
                              selectedColor: _sunny,
                              onSelected: (_) => setState(() => _geminiMode = true),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_error != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: _coralBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFFC81E42),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    if (_geminiMode && widget.editingTx == null) ...[
                      TextField(
                        controller: _aiCtrl,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: '自然语言描述（支持人民币和美元）',
                          hintText: '例如：今天买咖啡花了 6.5 美元，或昨天吃午饭 48 元',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: const BorderSide(color: _border),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: _ink,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          onPressed: _parsing ? null : _parseWithGemini,
                          child: Text(_parsing ? 'Gemini 识别中...' : '智能识别并填入'),
                        ),
                      ),
                    ] else ...[
                      if (_aiReason != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF6CC),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'AI 识别：$_aiReason',
                            style: const TextStyle(fontSize: 12, color: _ink),
                          ),
                        ),
                      ],
                      if (widget.editingTx != null) ...[
                        DropdownButtonFormField<String>(
                          value: _ledgerId.isNotEmpty ? _ledgerId : null,
                          decoration: InputDecoration(
                            labelText: '所属账本',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          items: widget.ledgers
                              .map((l) =>
                                  DropdownMenuItem(value: l.id, child: Text(l.name)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _ledgerId = v);
                          },
                        ),
                        const SizedBox(height: 12),
                      ],

                      // Currency Selector: CNY vs USD
                      Row(
                        children: [
                          const Text(
                            '币种',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF7A6860),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(value: 'CNY', label: Text('¥ 人民币')),
                                ButtonSegment(value: 'USD', label: Text('\$ 美元')),
                              ],
                              selected: {_currency},
                              onSelectionChanged: (s) =>
                                  setState(() => _currency = s.first),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Amount Field
                      TextField(
                        controller: _amountCtrl,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                        decoration: InputDecoration(
                          prefixText: '$symbol ',
                          prefixStyle: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                          labelText: '金额 (${currencyShortLabels[_currency] ?? _currency})',
                          hintText: '0.00',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: const BorderSide(color: _border),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      Text(
                        isExpense ? '支出名目' : '收入名目',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF7A6860),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: cats.map((cat) {
                          final active = cat.id == _categoryId;
                          return ChoiceChip(
                            label: Text(
                              cat.name,
                              style: TextStyle(
                                fontWeight:
                                    active ? FontWeight.w700 : FontWeight.w500,
                                color: active ? Colors.white : _ink,
                              ),
                            ),
                            selected: active,
                            selectedColor: accent,
                            backgroundColor: Colors.white,
                            side: BorderSide(color: active ? accent : _border),
                            onSelected: (_) =>
                                setState(() => _categoryId = cat.id),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),

                      // Calendar Date Picker + Note
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: _pickDate,
                            style: OutlinedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: _ink,
                              side: const BorderSide(color: _border),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.calendar_month_rounded, size: 18),
                            label: Text(
                              _occurredAt,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _noteCtrl,
                              maxLength: 140,
                              decoration: InputDecoration(
                                labelText: '备注',
                                counterText: '',
                                filled: true,
                                fillColor: Colors.white,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          onPressed: _saving ? null : _save,
                          child: Text(
                            _saving
                                ? '保存中...'
                                : (isExpense ? '保存这笔支出' : '保存这笔收入'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopTypeButton extends StatelessWidget {
  final String label;
  final bool selected;
  final Color activeColor;
  final VoidCallback onTap;

  const _TopTypeButton({
    required this.label,
    required this.selected,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : const Color(0xFF6B5B53),
          ),
        ),
      ),
    );
  }
}
