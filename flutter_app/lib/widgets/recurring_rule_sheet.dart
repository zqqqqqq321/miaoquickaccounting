import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../models/recurring_rule.dart';
import '../utils/app_colors.dart';
import '../utils/category_style.dart';

class RecurringRuleSheet extends StatefulWidget {
  final List<LedgerModel> ledgers;
  final List<CategoryModel> categories;
  final RecurringRuleModel? editingRule;
  final RecurringRulePreset? initialPreset;
  final String Function() generateId;
  final Future<void> Function(RecurringRuleModel rule) onSave;
  final Future<void> Function(String ruleId)? onDelete;

  const RecurringRuleSheet({
    super.key,
    required this.ledgers,
    required this.categories,
    this.editingRule,
    this.initialPreset,
    required this.generateId,
    required this.onSave,
    this.onDelete,
  });

  @override
  State<RecurringRuleSheet> createState() => _RecurringRuleSheetState();
}

class _RecurringRuleSheetState extends State<RecurringRuleSheet> {
  final _nameCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  late CategoryType _type;
  late String _ledgerId;
  late String _categoryId;
  late String _currency;
  late int _dayOfMonth;
  late bool _enabled;
  bool _saving = false;
  String? _error;

  List<CategoryModel> _categoriesFor(CategoryType type) {
    final sorted = widget.categories.where((c) => c.type == type).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final seen = <String>{};
    return sorted.where((c) => seen.add(c.name)).toList();
  }

  String _defaultCurrencyForLedger(String ledgerId) {
    final ledger = widget.ledgers.where((l) => l.id == ledgerId).firstOrNull;
    if (ledger != null && ledger.currency == 'USD') return 'USD';
    return 'CNY';
  }

  @override
  void initState() {
    super.initState();
    final editing = widget.editingRule;
    final preset = widget.initialPreset;

    if (editing != null) {
      _nameCtrl.text = editing.name;
      _amountCtrl.text = editing.amount == editing.amount.truncateToDouble()
          ? editing.amount.toStringAsFixed(0)
          : editing.amount.toStringAsFixed(2);
      _noteCtrl.text = editing.note;
      _type = editing.type;
      _ledgerId = widget.ledgers.any((l) => l.id == editing.ledgerId)
          ? editing.ledgerId
          : (widget.ledgers.firstOrNull?.id ?? '');
      _categoryId = editing.categoryId;
      _currency = editing.currency;
      _dayOfMonth = editing.dayOfMonth;
      _enabled = editing.enabled;
    } else {
      _type = preset?.type ?? CategoryType.expense;
      _ledgerId = widget.ledgers.firstOrNull?.id ?? '';
      _currency = _defaultCurrencyForLedger(_ledgerId);
      _dayOfMonth = preset?.defaultDay ?? 1;
      _enabled = true;
      _categoryId = '';
      if (preset != null) {
        _nameCtrl.text = preset.name;
        _noteCtrl.text = preset.defaultNote;
        final cats = _categoriesFor(_type);
        final matched = cats
            .where((c) => c.name.contains(preset.categoryHint))
            .firstOrNull;
        if (matched != null) _categoryId = matched.id;
      }
    }

    _ensureValidCategory();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _ensureValidCategory() {
    final cats = _categoriesFor(_type);
    if (cats.isEmpty) {
      _categoryId = '';
      return;
    }
    if (cats.any((c) => c.id == _categoryId)) return;
    if (widget.editingRule != null) {
      final byName = cats
          .where((c) => c.name == widget.editingRule!.categoryName)
          .firstOrNull;
      if (byName != null) {
        _categoryId = byName.id;
        return;
      }
    }
    _categoryId = cats.first.id;
  }

  void _applyPreset(RecurringRulePreset preset) {
    setState(() {
      _type = preset.type;
      _nameCtrl.text = preset.name;
      _noteCtrl.text = preset.defaultNote;
      _dayOfMonth = preset.defaultDay;
      final cats = _categoriesFor(_type);
      final matched =
          cats.where((c) => c.name.contains(preset.categoryHint)).firstOrNull;
      _categoryId = matched?.id ?? (cats.firstOrNull?.id ?? '');
    });
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final amount = double.tryParse(_amountCtrl.text.trim());
    if (name.isEmpty) {
      setState(() => _error = '请输入规则名称（如：房租、话费）');
      return;
    }
    if (amount == null || amount <= 0) {
      setState(() => _error = '请输入大于 0 的金额');
      return;
    }
    if (_ledgerId.isEmpty) {
      setState(() => _error = '请先创建一个账本');
      return;
    }
    final cats = _categoriesFor(_type);
    final selectedCat = cats.where((c) => c.id == _categoryId).firstOrNull ??
        cats.firstOrNull;
    if (selectedCat == null) {
      setState(() => _error = '请先在下方添加对应收支分类');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final existing = widget.editingRule;
      final rule = RecurringRuleModel(
        id: existing?.id ?? widget.generateId(),
        name: name,
        ledgerId: _ledgerId,
        categoryId: selectedCat.id,
        categoryName: selectedCat.name,
        type: _type,
        amount: double.parse(amount.toStringAsFixed(2)),
        currency: _currency,
        dayOfMonth: _dayOfMonth,
        note: _noteCtrl.text.trim(),
        enabled: _enabled,
        lastTriggeredMonth: existing?.lastTriggeredMonth,
        createdAt: existing?.createdAt ?? DateTime.now().toIso8601String(),
      );
      await widget.onSave(rule);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() {
        _error = e.toString();
        _saving = false;
      });
    }
  }

  Future<void> _delete() async {
    final editing = widget.editingRule;
    if (editing == null || widget.onDelete == null) return;
    setState(() => _saving = true);
    try {
      await widget.onDelete!(editing.id);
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
    final cats = _categoriesFor(_type);
    final accent =
        _type == CategoryType.income ? AppColors.income : AppColors.expense;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset + 24),
      child: SingleChildScrollView(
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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.editingRule != null ? '编辑周期规则' : '新建周期自动记账 / 模板',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),

            // Quick presets when creating
            if (widget.editingRule == null) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: recurringRulePresets
                    .map(
                      (p) => ActionChip(
                        label: Text(p.name, style: const TextStyle(fontSize: 12)),
                        backgroundColor: const Color(0xFFF5F6F8),
                        side: BorderSide.none,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _applyPreset(p),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
            ],

            if (_error != null) ...[
              Text(
                _error!,
                style: const TextStyle(fontSize: 12, color: AppColors.expense),
              ),
              const SizedBox(height: 8),
            ],

            // Expense / Income Toggle
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<CategoryType>(
                segments: const [
                  ButtonSegment(value: CategoryType.expense, label: Text('固定支出')),
                  ButtonSegment(value: CategoryType.income, label: Text('固定收入')),
                ],
                selected: {_type},
                onSelectionChanged: (s) {
                  setState(() {
                    _type = s.first;
                    _categoryId = '';
                    _ensureValidCategory();
                  });
                },
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: _nameCtrl,
              maxLength: 32,
              decoration: const InputDecoration(
                labelText: '规则名称',
                hintText: '如：房租、话费网费、健身房、iCloud',
                counterText: '',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: '金额',
                      hintText: '0.00',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: supportedCurrencies.contains(_currency)
                        ? _currency
                        : 'CNY',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '币种',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: supportedCurrencies
                        .map(
                          (c) => DropdownMenuItem(
                            value: c,
                            child: Text('${currencySymbols[c] ?? ''} $c'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _currency = v ?? 'CNY'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: widget.ledgers.any((l) => l.id == _ledgerId)
                        ? _ledgerId
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '记入账本',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: widget.ledgers
                        .map(
                          (l) => DropdownMenuItem(
                            value: l.id,
                            child: Text(
                              l.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        _ledgerId = v;
                        final l = widget.ledgers
                            .where((e) => e.id == v)
                            .firstOrNull;
                        if (l != null &&
                            (l.currency == 'CNY' || l.currency == 'USD')) {
                          _currency = l.currency;
                        }
                      });
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: cats.any((c) => c.id == _categoryId)
                        ? _categoryId
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '分类',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: cats.map((c) {
                      final visual = resolveCategoryVisual(
                        c.name,
                        type: c.type,
                        colorHex: c.color,
                        iconKey: c.icon,
                      );
                      return DropdownMenuItem(
                        value: c.id,
                        child: Row(
                          children: [
                            Icon(visual.icon, size: 15, color: visual.color),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                c.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (v) => setState(() => _categoryId = v ?? ''),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _dayOfMonth,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '每月入账日',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: List.generate(
                      31,
                      (i) => DropdownMenuItem(
                        value: i + 1,
                        child: Text('每月 ${i + 1} 号'),
                      ),
                    ),
                    onChanged: (v) => setState(() => _dayOfMonth = v ?? 1),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      '到点自动入账',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    activeTrackColor: AppColors.income.withValues(alpha: 0.45),
                    activeThumbColor: AppColors.income,
                    value: _enabled,
                    onChanged: (v) => setState(() => _enabled = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            TextField(
              controller: _noteCtrl,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: '备注（选填）',
                hintText: '入账时自动填入备注栏',
                counterText: '',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 18),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (widget.editingRule != null && widget.onDelete != null)
                  TextButton(
                    onPressed: _saving ? null : _delete,
                    child: const Text(
                      '删除规则',
                      style: TextStyle(color: AppColors.expense),
                    ),
                  )
                else
                  const SizedBox.shrink(),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                  ),
                  onPressed: _saving ? null : _submit,
                  child: Text(_saving ? '保存中...' : '保存规则'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
