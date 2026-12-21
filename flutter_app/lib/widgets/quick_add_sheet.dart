import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/ledger_models.dart';
import '../services/api_service.dart';
import '../services/firestore_service.dart';
import '../utils/category_style.dart';

/// Evaluates simple chained addition/subtraction expressions (e.g. "45+18.5-3").
/// Returns null if empty, malformed, or <= 0.
double? evaluateAmountExpression(String raw) {
  var expr = raw.replaceAll(' ', '').trim();
  while (expr.isNotEmpty && (expr.endsWith('+') || expr.endsWith('-'))) {
    expr = expr.substring(0, expr.length - 1);
  }
  if (expr.isEmpty) return null;

  double total = 0;
  var sign = 1.0;
  var tokenStart = 0;

  for (var i = 0; i <= expr.length; i++) {
    final isEnd = i == expr.length;
    final ch = isEnd ? '' : expr[i];
    if (isEnd || (i > 0 && (ch == '+' || ch == '-'))) {
      final token = expr.substring(tokenStart, i);
      final value = double.tryParse(token);
      if (value == null) return null;
      total += sign * value;
      if (!isEnd) {
        sign = ch == '-' ? -1.0 : 1.0;
        tokenStart = i + 1;
      }
    }
  }

  final rounded = double.parse(total.toStringAsFixed(2));
  return rounded > 0 ? rounded : null;
}

bool hasActiveArithmetic(String raw) {
  final expr = raw.trim();
  if (expr.length < 3) return false;
  final plusIdx = expr.indexOf('+', 1);
  final minusIdx = expr.indexOf('-', 1);
  return (plusIdx > 0 && plusIdx < expr.length - 1) ||
      (minusIdx > 0 && minusIdx < expr.length - 1);
}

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
  static const _ink = Color(0xFF2B2E34);
  static const _muted = Color(0xFF8A9099);
  static const _coral = Color(0xFFF26C57);
  static const _mint = Color(0xFF2BB69B);
  static const _border = Color(0xFFECEEF2);
  static const _keyBg = Color(0xFFFAFAFC);

  late String _ledgerId;
  late CategoryType _type;
  late String _currency;
  String _categoryId = '';
  String _expr = '';
  String _occurredAt = todayDateStr();

  final _noteCtrl = TextEditingController();
  final _noteFocus = FocusNode();
  final _aiCtrl = TextEditingController();

  bool _showAiBar = false;
  bool _parsingAi = false;
  bool _saving = false;
  bool _noteFocused = false;
  String? _statusMessage;
  bool _statusIsError = false;

  LedgerModel? get _activeLedger {
    for (final l in widget.ledgers) {
      if (l.id == _ledgerId) return l;
    }
    return widget.ledgers.isNotEmpty ? widget.ledgers.first : null;
  }

  List<CategoryModel> _filteredCategories(CategoryType type) {
    final sorted = widget.categories.where((c) => c.type == type).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final seen = <String>{};
    return sorted.where((c) => seen.add(c.name)).toList();
  }

  String _defaultCurrencyForLedger(String ledgerId) {
    for (final l in widget.ledgers) {
      if (l.id == ledgerId) {
        if (l.currency == 'USD') return 'USD';
        return 'CNY';
      }
    }
    return 'CNY';
  }

  @override
  void initState() {
    super.initState();
    _noteFocus.addListener(() {
      if (mounted && _noteFocused != _noteFocus.hasFocus) {
        setState(() => _noteFocused = _noteFocus.hasFocus);
      }
    });

    final tx = widget.editingTx;
    if (tx != null) {
      _ledgerId = tx.ledgerId;
      _type = tx.type;
      _currency = tx.currency ?? _defaultCurrencyForLedger(tx.ledgerId);
      _categoryId = tx.categoryId;
      _expr = tx.amount == tx.amount.truncateToDouble()
          ? tx.amount.toStringAsFixed(0)
          : tx.amount.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '');
      _occurredAt = tx.occurredAt;
      _noteCtrl.text = tx.note;
    } else {
      _ledgerId = widget.defaultLedgerId.isNotEmpty
          ? widget.defaultLedgerId
          : (widget.ledgers.isNotEmpty ? widget.ledgers.first.id : '');
      _type = widget.defaultType;
      _currency = _defaultCurrencyForLedger(_ledgerId);
      _occurredAt = todayDateStr();
    }

    _ensureValidCategory();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _noteFocus.dispose();
    _aiCtrl.dispose();
    super.dispose();
  }

  void _ensureValidCategory() {
    final cats = _filteredCategories(_type);
    if (cats.isEmpty) {
      _categoryId = '';
      return;
    }
    if (cats.any((c) => c.id == _categoryId)) return;
    if (widget.editingTx != null) {
      final byName = cats.where((c) => c.name == widget.editingTx!.categoryName);
      if (byName.isNotEmpty) {
        _categoryId = byName.first.id;
        return;
      }
    }
    _categoryId = cats.first.id;
  }

  void _switchType(CategoryType next) {
    if (_type == next) return;
    setState(() {
      _type = next;
      _categoryId = '';
      _statusMessage = null;
      _ensureValidCategory();
    });
  }

  String _currentToken() {
    final idx = _expr.lastIndexOf(RegExp(r'[+-]'));
    return idx == -1 ? _expr : _expr.substring(idx + 1);
  }

  void _onKeyTap(String key) {
    HapticFeedback.lightImpact();
    setState(() {
      _statusMessage = null;
      if (key == '⌫') {
        if (_expr.isNotEmpty) {
          _expr = _expr.substring(0, _expr.length - 1);
        }
        return;
      }

      if (key == '+' || key == '-') {
        if (_expr.isEmpty) return;
        if (_expr.endsWith('+') || _expr.endsWith('-')) {
          _expr = '${_expr.substring(0, _expr.length - 1)}$key';
        } else {
          if (_expr.endsWith('.')) {
            _expr = _expr.substring(0, _expr.length - 1);
          }
          _expr = '$_expr$key';
        }
        return;
      }

      if (key == '.') {
        final token = _currentToken();
        if (token.contains('.')) return;
        if (token.isEmpty) {
          _expr = '${_expr}0.';
        } else {
          _expr = '$_expr.';
        }
        return;
      }

      // Digit 0..9
      final token = _currentToken();
      if (token.contains('.')) {
        final decimals = token.split('.').last;
        if (decimals.length >= 2) return;
      } else if (token.length >= 8) {
        return;
      }

      if (token == '0') {
        _expr = '${_expr.substring(0, _expr.length - 1)}$key';
      } else {
        _expr = '$_expr$key';
      }
    });
  }

  void _evaluateInPlace() {
    final val = evaluateAmountExpression(_expr);
    if (val == null) {
      setState(() {
        _statusMessage = '请输入大于 0 的金额';
        _statusIsError = true;
      });
      return;
    }
    setState(() {
      _expr = _formatEditableAmount(val);
      _statusMessage = null;
    });
  }

  String _formatEditableAmount(double val) {
    if (val == val.truncateToDouble()) {
      return val.toStringAsFixed(0);
    }
    return val.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '');
  }

  Future<void> _pickDate() async {
    _noteFocus.unfocus();
    final initial = DateTime.tryParse(_occurredAt) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2014, 1, 1),
      lastDate: DateTime(DateTime.now().year + 2, 12, 31),
      helpText: '选择记账日期',
      confirmText: '确定',
      cancelText: '取消',
    );
    if (picked != null) {
      setState(() {
        _occurredAt =
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  String _shortDateLabel(String isoDate) {
    if (isoDate == todayDateStr()) return '今天';
    final parts = isoDate.split('-');
    if (parts.length == 3) {
      final y = int.tryParse(parts[0]);
      final m = parts[1];
      final d = parts[2];
      if (y != null && y != DateTime.now().year) {
        return '${parts[0].substring(2)}.$m.$d';
      }
      return '$m.$d';
    }
    return isoDate;
  }

  Future<void> _showLedgerPicker() async {
    _noteFocus.unfocus();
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
                  '选择记入账本',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _ink),
                ),
              ),
              const SizedBox(height: 6),
              ...widget.ledgers.map((l) {
                final selected = l.id == _ledgerId;
                return ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  selected: selected,
                  selectedTileColor: _coral.withValues(alpha: 0.08),
                  leading: CircleAvatar(
                    radius: 7,
                    backgroundColor: Color(parseHexColor(l.color)),
                  ),
                  title: Text(
                    l.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  subtitle: Text(
                    currencyShortLabels[l.currency] ?? l.currency,
                    style: const TextStyle(fontSize: 12, color: _muted),
                  ),
                  trailing: selected
                      ? const Icon(Icons.check_circle_rounded, color: _coral, size: 20)
                      : null,
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() {
                      _ledgerId = l.id;
                      if (l.currency == 'USD' || l.currency == 'CNY') {
                        _currency = l.currency;
                      }
                    });
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _parseWithGemini() async {
    final text = _aiCtrl.text.trim();
    if (text.isEmpty) return;
    _noteFocus.unfocus();
    setState(() {
      _parsingAi = true;
      _statusMessage = null;
    });
    try {
      final parsed = await widget.apiService.parseTransactionWithGemini(
        text: text,
        ledgers: widget.ledgers,
        categories: widget.categories,
      );
      setState(() {
        if (parsed.ledgerId.isNotEmpty &&
            widget.ledgers.any((l) => l.id == parsed.ledgerId)) {
          _ledgerId = parsed.ledgerId;
        }
        _type = parsed.type;
        _currency = parsed.currency;
        _expr = _formatEditableAmount(parsed.amount);
        _occurredAt = parsed.occurredAt;
        _noteCtrl.text = parsed.note;
        final cats = _filteredCategories(_type);
        final matched = cats.where(
          (c) => c.id == parsed.categoryId || c.name == parsed.categoryName,
        );
        if (matched.isNotEmpty) {
          _categoryId = matched.first.id;
        } else {
          _ensureValidCategory();
        }
        _statusMessage = parsed.reason.isNotEmpty
            ? 'AI 已识别：${parsed.reason}'
            : 'AI 已自动填充，确认后点 OK 保存';
        _statusIsError = false;
        _parsingAi = false;
        _showAiBar = false;
      });
    } catch (e) {
      setState(() {
        _statusMessage = 'AI 识别失败：$e';
        _statusIsError = true;
        _parsingAi = false;
      });
    }
  }

  Future<void> _save({required bool keepOpen}) async {
    final amount = evaluateAmountExpression(_expr);
    if (amount == null || amount <= 0) {
      setState(() {
        _statusMessage = '请先输入大于 0 的金额';
        _statusIsError = true;
      });
      return;
    }

    final cats = _filteredCategories(_type);
    final selectedCat = cats.where((c) => c.id == _categoryId).firstOrNull ??
        cats.firstOrNull;
    final catId = selectedCat?.id ?? _categoryId;
    final catName = selectedCat?.name ?? (_type == CategoryType.income ? '其他收入' : '其他');

    if (_ledgerId.isEmpty) {
      setState(() {
        _statusMessage = '请先选择一个账本';
        _statusIsError = true;
      });
      return;
    }

    setState(() {
      _saving = true;
      _statusMessage = null;
    });

    try {
      if (widget.editingTx != null) {
        await widget.firestore.updateTransaction(
          txId: widget.editingTx!.id,
          ledgerId: _ledgerId,
          categoryId: catId,
          categoryName: catName,
          type: _type,
          amount: amount,
          occurredAt: _occurredAt,
          note: _noteCtrl.text,
          currency: _currency,
        );
      } else {
        await widget.firestore.createTransaction(
          uid: widget.uid,
          ledgerId: _ledgerId,
          categoryId: catId,
          categoryName: catName,
          type: _type,
          amount: amount,
          occurredAt: _occurredAt,
          note: _noteCtrl.text,
          currency: _currency,
          source: _aiCtrl.text.trim().isNotEmpty ? 'ai_text' : 'manual',
        );
      }

      if (!mounted) return;
      if (keepOpen && widget.editingTx == null) {
        setState(() {
          _saving = false;
          _expr = '';
          _noteCtrl.clear();
          _aiCtrl.clear();
          _statusMessage = '已记一笔：$catName ${formatMoney(amount, _currency)}';
          _statusIsError = false;
        });
      } else {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _statusMessage = '保存失败：$e';
        _statusIsError = true;
      });
    }
  }

  Future<void> _confirmDelete() async {
    final tx = widget.editingTx;
    if (tx == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这笔账单？'),
        content: Text('${tx.categoryName} ${formatMoney(tx.amount, tx.currency ?? 'CNY')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _coral),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.firestore.deleteTransaction(tx.id);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = _filteredCategories(_type);
    final selectedCat = cats.where((c) => c.id == _categoryId).firstOrNull ??
        cats.firstOrNull;
    final selectedName = selectedCat?.name ?? (_type == CategoryType.income ? '收入' : '支出');
    final heroVisual = resolveCategoryVisual(
      selectedName,
      type: _type,
      colorHex: selectedCat?.color,
      iconKey: selectedCat?.icon,
    );
    final curSymbol = currencySymbols[_currency] ?? '¥';
    final displayExpr = _expr.isEmpty ? '0.00' : _expr;
    final pendingCalc = hasActiveArithmetic(_expr);
    final activeLedger = _activeLedger;
    final isEditing = widget.editingTx != null;

    return Scaffold(
      backgroundColor: Colors.white,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            // 1. Top App Bar: Back | Centered Ledger Switcher | AI速记 Toggle
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 12, 2),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: _ink),
                  ),
                  Expanded(
                    child: Center(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: widget.ledgers.length > 1 ? _showLedgerPicker : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  activeLedger?.name ?? '记一笔',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: _ink,
                                  ),
                                ),
                              ),
                              if (widget.ledgers.length > 1)
                                const Icon(
                                  Icons.arrow_drop_down_rounded,
                                  size: 20,
                                  color: _ink,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => setState(() => _showAiBar = !_showAiBar),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: _showAiBar
                            ? _coral.withValues(alpha: 0.12)
                            : const Color(0xFFF5F6F8),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 14,
                            color: _showAiBar ? _coral : const Color(0xFF6E7582),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'AI速记',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _showAiBar ? _coral : _ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Optional Collapsible AI One-Sentence Bar
            if (_showAiBar)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8F6),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _coral.withValues(alpha: 0.28)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _aiCtrl,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _parseWithGemini(),
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(
                          hintText: '一句话记账，如：午饭牛肉面 35 元 / 打车 18 美元',
                          hintStyle: TextStyle(fontSize: 12, color: _muted),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _coral,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _parsingAi ? null : _parseWithGemini,
                      child: Text(
                        _parsingAi ? '识别中' : '识别',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),

            // 2. Clean 支出 / 收入 Underline Tabs
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _TypeTabItem(
                  label: '支出',
                  selected: _type == CategoryType.expense,
                  accentColor: _coral,
                  onTap: () => _switchType(CategoryType.expense),
                ),
                const SizedBox(width: 44),
                _TypeTabItem(
                  label: '收入',
                  selected: _type == CategoryType.income,
                  accentColor: _mint,
                  onTap: () => _switchType(CategoryType.income),
                ),
              ],
            ),

            // 3. Dynamic Category-Colored Hero Amount Strip (有鱼记账 signature bar)
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              width: double.infinity,
              height: 62,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              color: heroVisual.color,
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(heroVisual.icon, size: 19, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      selectedName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          '$curSymbol $displayExpr',
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Optional Toast / Validation Banner
            if (_statusMessage != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                color: _statusIsError
                    ? const Color(0xFFFFF1F2)
                    : const Color(0xFFECFDF5),
                child: Text(
                  _statusMessage!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _statusIsError
                        ? const Color(0xFFBE123C)
                        : const Color(0xFF047857),
                  ),
                ),
              ),

            // 4. 5-Column Scrollable Category Icon Grid
            Expanded(
              child: cats.isEmpty
                  ? const Center(
                      child: Text(
                        '暂无分类，请前往设置页添加',
                        style: TextStyle(color: _muted, fontSize: 13),
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 5,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 6,
                        childAspectRatio: 0.84,
                      ),
                      itemCount: cats.length,
                      itemBuilder: (context, index) {
                        final cat = cats[index];
                        final active = cat.id == _categoryId;
                        final visual = resolveCategoryVisual(
                          cat.name,
                          type: cat.type,
                          colorHex: cat.color,
                          iconKey: cat.icon,
                        );
                        return GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _categoryId = cat.id);
                          },
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: active
                                      ? visual.color.withValues(alpha: 0.14)
                                      : const Color(0xFFF7F8FA),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: active ? visual.color : const Color(0xFFE6E8ED),
                                    width: active ? 1.8 : 1.0,
                                  ),
                                ),
                                child: Icon(
                                  visual.icon,
                                  size: 21,
                                  color: active ? visual.color : const Color(0xFF5A606B),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                cat.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                  color: active ? visual.color : _ink,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),

            // 5. Compact Metadata Strip: Date | Inline Remark | Currency Pill
            Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: _border)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: _pickDate,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF5F6F8),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.calendar_today_rounded, size: 14, color: _muted),
                                const SizedBox(width: 5),
                                Text(
                                  _shortDateLabel(_occurredAt),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: _ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 18,
                          margin: const EdgeInsets.symmetric(horizontal: 10),
                          color: _border,
                        ),
                        const Icon(Icons.edit_outlined, size: 15, color: _muted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: _noteCtrl,
                            focusNode: _noteFocus,
                            maxLength: 140,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _noteFocus.unfocus(),
                            style: const TextStyle(fontSize: 13.5, color: _ink),
                            decoration: const InputDecoration(
                              hintText: '写点啥备注下',
                              hintStyle: TextStyle(fontSize: 13, color: _muted),
                              counterText: '',
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(vertical: 6),
                            ),
                          ),
                        ),
                        if (_noteFocused)
                          TextButton(
                            onPressed: () => _noteFocus.unfocus(),
                            style: TextButton.styleFrom(
                              minimumSize: Size.zero,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              '完成',
                              style: TextStyle(color: _coral, fontWeight: FontWeight.w700),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    child: Row(
                      children: [
                        _CurrencyChip(
                          label: '¥ 人民币',
                          selected: _currency == 'CNY',
                          onTap: () => setState(() => _currency = 'CNY'),
                        ),
                        const SizedBox(width: 8),
                        _CurrencyChip(
                          label: '\$ 美元',
                          selected: _currency == 'USD',
                          onTap: () => setState(() => _currency = 'USD'),
                        ),
                        const Spacer(),
                        if (isEditing)
                          TextButton.icon(
                            onPressed: _saving ? null : _confirmDelete,
                            style: TextButton.styleFrom(
                              foregroundColor: _coral,
                              minimumSize: Size.zero,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.delete_outline_rounded, size: 16),
                            label: const Text(
                              '删除',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // 6. Built-in 4x4 Calculator Keypad (auto-hides while typing remark)
            if (!_noteFocused)
              Container(
                decoration: const BoxDecoration(
                  color: _border,
                  border: Border(top: BorderSide(color: _border)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildKeypadRow([
                      _KeySpec('1', () => _onKeyTap('1')),
                      _KeySpec('2', () => _onKeyTap('2')),
                      _KeySpec('3', () => _onKeyTap('3')),
                      isEditing
                          ? _KeySpec(
                              '清空',
                              () => setState(() => _expr = ''),
                              fontSize: 15,
                              textColor: _muted,
                            )
                          : _KeySpec(
                              '再记一笔',
                              _saving ? null : () => _save(keepOpen: true),
                              fontSize: 14,
                              textColor: _ink,
                            ),
                    ]),
                    const SizedBox(height: 1),
                    _buildKeypadRow([
                      _KeySpec('4', () => _onKeyTap('4')),
                      _KeySpec('5', () => _onKeyTap('5')),
                      _KeySpec('6', () => _onKeyTap('6')),
                      _KeySpec('+', () => _onKeyTap('+'), fontSize: 22),
                    ]),
                    const SizedBox(height: 1),
                    _buildKeypadRow([
                      _KeySpec('7', () => _onKeyTap('7')),
                      _KeySpec('8', () => _onKeyTap('8')),
                      _KeySpec('9', () => _onKeyTap('9')),
                      _KeySpec('-', () => _onKeyTap('-'), fontSize: 24),
                    ]),
                    const SizedBox(height: 1),
                    _buildKeypadRow([
                      _KeySpec('.', () => _onKeyTap('.'), fontSize: 24),
                      _KeySpec('0', () => _onKeyTap('0')),
                      _KeySpec(
                        '⌫',
                        () => _onKeyTap('⌫'),
                        icon: Icons.backspace_outlined,
                      ),
                      pendingCalc
                          ? _KeySpec(
                              '=',
                              _evaluateInPlace,
                              bgColor: heroVisual.color,
                              textColor: Colors.white,
                              fontSize: 24,
                            )
                          : _KeySpec(
                              _saving ? '...' : 'OK',
                              _saving ? null : () => _save(keepOpen: false),
                              bgColor: _coral,
                              textColor: Colors.white,
                              fontSize: 18,
                            ),
                    ]),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeypadRow(List<_KeySpec> keys) {
    return Row(
      children: [
        for (var i = 0; i < keys.length; i++) ...[
          if (i > 0) const SizedBox(width: 1),
          Expanded(
            child: Material(
              color: keys[i].bgColor ?? _keyBg,
              child: InkWell(
                onTap: keys[i].onTap,
                child: SizedBox(
                  height: 54,
                  child: Center(
                    child: keys[i].icon != null
                        ? Icon(
                            keys[i].icon,
                            size: 21,
                            color: keys[i].textColor ?? _ink,
                          )
                        : Text(
                            keys[i].label,
                            style: TextStyle(
                              fontSize: keys[i].fontSize ?? 21,
                              fontWeight: FontWeight.w600,
                              color: keys[i].textColor ?? _ink,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _KeySpec {
  final String label;
  final VoidCallback? onTap;
  final Color? bgColor;
  final Color? textColor;
  final double? fontSize;
  final IconData? icon;

  const _KeySpec(
    this.label,
    this.onTap, {
    this.bgColor,
    this.textColor,
    this.fontSize,
    this.icon,
  });
}

class _TypeTabItem extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  const _TypeTabItem({
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? accentColor : const Color(0xFF6E7582),
              ),
            ),
            const SizedBox(height: 5),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: selected ? 28 : 0,
              height: 2.5,
              decoration: BoxDecoration(
                color: accentColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CurrencyChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _CurrencyChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const coral = Color(0xFFF26C57);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? coral.withValues(alpha: 0.12) : const Color(0xFFF5F6F8),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? coral : const Color(0xFFE6E8ED),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? coral : const Color(0xFF6E7582),
          ),
        ),
      ),
    );
  }
}
