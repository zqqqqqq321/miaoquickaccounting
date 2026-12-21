import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../models/recurring_rule.dart';
import '../services/csv_export_service.dart';
import '../services/firestore_service.dart';
import '../utils/app_colors.dart';
import '../utils/category_style.dart';
import '../widgets/recurring_rule_sheet.dart';

class CategoriesScreen extends StatefulWidget {
  final String uid;
  final List<LedgerModel> ledgers;
  final List<CategoryModel> categories;
  final List<TransactionModel> transactions;
  final VoidCallback onOpenNewLedger;
  final void Function(LedgerModel ledger) onOpenEditLedger;
  final FirestoreService firestore;
  final List<RecurringRuleModel> recurringRules;
  final String Function()? generateRuleId;
  final Future<void> Function(RecurringRuleModel rule)? onSaveRule;
  final Future<void> Function(String ruleId)? onDeleteRule;
  final Future<void> Function(String ruleId, bool enabled)? onToggleRule;
  final Future<void> Function(RecurringRuleModel rule)? onRunRuleNow;
  final CsvExportService? csvExportService;

  const CategoriesScreen({
    super.key,
    required this.uid,
    required this.ledgers,
    required this.categories,
    required this.transactions,
    required this.onOpenNewLedger,
    required this.onOpenEditLedger,
    required this.firestore,
    this.recurringRules = const [],
    this.generateRuleId,
    this.onSaveRule,
    this.onDeleteRule,
    this.onToggleRule,
    this.onRunRuleNow,
    this.csvExportService,
  });

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  static const _ink = AppColors.ink;
  static const _muted = AppColors.muted;
  static const _coral = AppColors.expense;
  static const _mint = AppColors.income;
  static const _border = AppColors.border;

  CategoryType _activeGroup = CategoryType.expense;
  final _addCtrl = TextEditingController();
  final _exportBtnKey = GlobalKey();
  String _newIconKey = 'restaurant';
  String _newColorHex = '#E89A1C';
  bool _adding = false;
  bool _exportingCsv = false;
  String? _runningRuleId;

  @override
  void dispose() {
    _addCtrl.dispose();
    super.dispose();
  }

  List<CategoryModel> _dedupByType(CategoryType type) {
    final sorted = widget.categories.where((c) => c.type == type).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final seen = <String>{};
    return sorted.where((c) => seen.add(c.name)).toList();
  }

  Future<void> _pickIconForNewCategory() async {
    final picked = await showModalBottomSheet<({String iconKey, String colorHex})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CategoryIconPickerSheet(
        initialIconKey: _newIconKey,
        initialColorHex: _newColorHex,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _newIconKey = picked.iconKey;
        _newColorHex = picked.colorHex;
      });
    }
  }

  Future<void> _addSubcategory(int nextSort) async {
    final name = _addCtrl.text.trim();
    if (name.isEmpty) return;
    if (_dedupByType(_activeGroup).any((c) => c.name == name)) return;
    setState(() => _adding = true);
    try {
      await widget.firestore.createCategory(
        uid: widget.uid,
        type: _activeGroup,
        name: name,
        sortOrder: nextSort,
        icon: _newIconKey,
        color: _newColorHex,
      );
      _addCtrl.clear();
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  /// Dedicated StatefulWidget sheet so the TextEditingController is disposed
  /// strictly inside State.dispose() AFTER the exit animation finishes.
  Future<void> _showEditCategorySheet(CategoryModel cat) async {
    final result = await showModalBottomSheet<
        ({String name, String iconKey, String colorHex})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CategoryEditorSheet(
        initialName: cat.name,
        initialIconKey: resolveIconKeyForCategory(cat),
        initialColorHex: cat.color.isNotEmpty
            ? cat.color
            : (findCategoryIconOption(resolveIconKeyForCategory(cat))
                    ?.defaultColorHex ??
                '#F26C57'),
      ),
    );
    if (result != null && result.name.isNotEmpty) {
      await widget.firestore.updateCategory(
        categoryId: cat.id,
        name: result.name,
        icon: result.iconKey,
        color: result.colorHex,
      );
    }
  }

  Future<void> _openRuleSheet({
    RecurringRuleModel? editingRule,
    RecurringRulePreset? preset,
  }) async {
    if (widget.onSaveRule == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => RecurringRuleSheet(
        ledgers: widget.ledgers,
        categories: widget.categories,
        editingRule: editingRule,
        initialPreset: preset,
        generateId: widget.generateRuleId ??
            () => 'auto_${DateTime.now().millisecondsSinceEpoch}',
        onSave: widget.onSaveRule!,
        onDelete: widget.onDeleteRule,
      ),
    );
  }

  Future<void> _handleRunRuleNow(RecurringRuleModel rule) async {
    if (widget.onRunRuleNow == null || _runningRuleId != null) return;
    setState(() => _runningRuleId = rule.id);
    try {
      await widget.onRunRuleNow!(rule);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已立即记一笔：${rule.name} ${formatMoney(rule.amount, rule.currency)}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('入账失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _runningRuleId = null);
    }
  }

  Future<void> _handleExportCsv() async {
    if (_exportingCsv) return;
    if (widget.transactions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('暂无账单记录可导出')),
      );
      return;
    }

    setState(() => _exportingCsv = true);
    try {
      Rect? origin;
      final box =
          _exportBtnKey.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        origin = box.localToGlobal(Offset.zero) & box.size;
      }
      final exporter = widget.csvExportService ?? CsvExportService();
      await exporter.exportAndShare(
        transactions: widget.transactions,
        ledgers: widget.ledgers,
        sharePositionOrigin: origin,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导出 CSV 失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _exportingCsv = false);
    }
  }

  String _currentMonthKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final list = _dedupByType(_activeGroup);
    final counts = <String, int>{};
    final ledgerCounts = <String, int>{};
    final ledgerMap = {for (final l in widget.ledgers) l.id: l};
    for (final tx in widget.transactions) {
      final key = '${tx.type.name}:${tx.categoryName}';
      counts[key] = (counts[key] ?? 0) + 1;
      ledgerCounts[tx.ledgerId] = (ledgerCounts[tx.ledgerId] ?? 0) + 1;
    }
    final curMonth = _currentMonthKey();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        // 1. 账本管理
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: _border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '账本管理',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: widget.onOpenNewLedger,
                      icon: const Icon(Icons.add_rounded, size: 18, color: _coral),
                      label: const Text(
                        '新建账本',
                        style: TextStyle(
                          color: _coral,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF3F4F7)),
              ...widget.ledgers.map((l) {
                final dot = Color(parseHexColor(l.color));
                final count = ledgerCounts[l.id] ?? 0;
                final budgetLabel = l.monthlyBudget > 0
                    ? ' · 预算 ${formatMoney(l.monthlyBudget, l.currency == 'USD' ? 'USD' : 'CNY')}'
                    : '';
                return ListTile(
                  onTap: () => widget.onOpenEditLedger(l),
                  leading: CircleAvatar(radius: 7, backgroundColor: dot),
                  title: Text(
                    l.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  subtitle: Text(
                    '${currencyShortLabels[l.currency] ?? l.currency} · $count 笔账单$budgetLabel',
                    style: const TextStyle(fontSize: 11, color: _muted),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFFC5CAD3),
                  ),
                );
              }),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. 周期自动记账 / 常用模板（Automation）
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: _border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '周期自动记账 / 常用模板',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            '每月固定账单到点自动入账（按月防重复），也支持一键记一笔',
                            style: TextStyle(fontSize: 11, color: _muted),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('add_automation_btn'),
                      onPressed: () => _openRuleSheet(),
                      icon: const Icon(Icons.add_rounded, size: 18, color: _coral),
                      label: const Text(
                        '新建规则',
                        style: TextStyle(
                          color: _coral,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF3F4F7)),
              if (widget.recurringRules.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '点击快速创建常见固定账单：',
                        style: TextStyle(fontSize: 12, color: _muted),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: recurringRulePresets.map((p) {
                          return ActionChip(
                            label: Text(
                              '+ ${p.name}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _ink,
                              ),
                            ),
                            backgroundColor: const Color(0xFFF6F7F9),
                            side: const BorderSide(color: _border),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _openRuleSheet(preset: p),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: widget.recurringRules.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, color: Color(0xFFF3F4F7)),
                  itemBuilder: (context, idx) {
                    final rule = widget.recurringRules[idx];
                    final visual = resolveCategoryVisualFromList(
                      widget.categories,
                      categoryId: rule.categoryId,
                      categoryName: rule.categoryName,
                      type: rule.type,
                    );
                    final isIncome = rule.type == CategoryType.income;
                    final amountColor = isIncome ? _mint : _coral;
                    final ledgerName = ledgerMap[rule.ledgerId]?.name ?? '默认账本';
                    final postedThisMonth = rule.lastTriggeredMonth == curMonth;
                    final isRunning = _runningRuleId == rule.id;

                    return InkWell(
                      onTap: () => _openRuleSheet(editingRule: rule),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 16,
                                  backgroundColor:
                                      visual.color.withValues(alpha: 0.14),
                                  child: Icon(
                                    visual.icon,
                                    size: 16,
                                    color: visual.color,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              rule.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                                color: _ink,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            '${isIncome ? '+' : '-'}${formatMoney(rule.amount, rule.currency)}',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                              color: amountColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '每月${rule.dayOfMonth}号 · $ledgerName · ${rule.categoryName}${rule.note.isNotEmpty ? ' · ${rule.note}' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: _muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: rule.enabled,
                                  activeThumbColor: _mint,
                                  activeTrackColor:
                                      _mint.withValues(alpha: 0.35),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  onChanged: (v) =>
                                      widget.onToggleRule?.call(rule.id, v),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: !rule.enabled
                                        ? const Color(0xFFF3F4F7)
                                        : (postedThisMonth
                                            ? _mint.withValues(alpha: 0.12)
                                            : const Color(0xFFFFF5EB)),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    !rule.enabled
                                        ? '已暂停自动入账'
                                        : (postedThisMonth
                                            ? '本月已自动入账'
                                            : '本月待自动入账'),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: !rule.enabled
                                          ? _muted
                                          : (postedThisMonth
                                              ? _mint
                                              : AppColors.warning),
                                    ),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    side: const BorderSide(color: _border),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  onPressed: isRunning
                                      ? null
                                      : () => _handleRunRuleNow(rule),
                                  icon: Icon(
                                    Icons.flash_on_rounded,
                                    size: 14,
                                    color: amountColor,
                                  ),
                                  label: Text(
                                    isRunning ? '入账中...' : '立即记一笔',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: _ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3. 数据备份与导出 (UTF-8 BOM CSV)
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: _border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: _mint.withValues(alpha: 0.14),
                  child: const Icon(
                    Icons.file_download_outlined,
                    size: 20,
                    color: _mint,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '一键导出 CSV 备份',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: _ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '共 ${widget.transactions.length} 笔账单 · UTF-8 BOM（Excel/Numbers 中文无乱码）',
                        style: const TextStyle(fontSize: 11, color: _muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: _exportBtnKey,
                  style: FilledButton.styleFrom(
                    backgroundColor: _ink,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: _exportingCsv ? null : _handleExportCsv,
                  child: Text(
                    _exportingCsv ? '导出中...' : '导出',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        // 4. 收支条目管理
        const Text(
          '收支条目（所有账本通用）',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
        const SizedBox(height: 10),
        SegmentedButton<CategoryType>(
          segments: const [
            ButtonSegment(value: CategoryType.expense, label: Text('支出条目')),
            ButtonSegment(value: CategoryType.income, label: Text('收入条目')),
          ],
          selected: {_activeGroup},
          onSelectionChanged: (s) {
            final next = s.first;
            setState(() {
              _activeGroup = next;
              if (next == CategoryType.income && _newIconKey == 'restaurant') {
                _newIconKey = 'wallet';
                _newColorHex = '#2BB69B';
              } else if (next == CategoryType.expense && _newIconKey == 'wallet') {
                _newIconKey = 'restaurant';
                _newColorHex = '#E89A1C';
              }
            });
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Tooltip(
              message: '从图标库选择图标',
              child: InkWell(
                key: const Key('new_category_icon_picker_btn'),
                borderRadius: BorderRadius.circular(12),
                onTap: _pickIconForNewCategory,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: Color(parseHexColor(_newColorHex))
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Color(parseHexColor(_newColorHex))
                          .withValues(alpha: 0.4),
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(
                        findCategoryIconOption(_newIconKey)?.icon ??
                            Icons.star_rounded,
                        size: 21,
                        color: Color(parseHexColor(_newColorHex)),
                      ),
                      const Positioned(
                        right: 2,
                        bottom: 2,
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 13,
                          color: _muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const Key('new_category_name_field'),
                controller: _addCtrl,
                maxLength: 32,
                decoration: InputDecoration(
                  hintText: _activeGroup == CategoryType.income
                      ? '新增收入分类'
                      : '新增支出分类',
                  counterText: '',
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _border),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor:
                      _activeGroup == CategoryType.income ? _mint : _coral,
                ),
                onPressed: _adding ? null : () => _addSubcategory(list.length + 1),
                child: const Text('添加'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: _border),
          ),
          clipBehavior: Clip.antiAlias,
          child: list.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text('暂无分类', style: TextStyle(color: _muted)),
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: list.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, color: Color(0xFFF3F4F7)),
                  itemBuilder: (context, i) {
                    final cat = list[i];
                    final count = counts['${cat.type.name}:${cat.name}'] ?? 0;
                    final visual = resolveCategoryVisual(
                      cat.name,
                      type: cat.type,
                      colorHex: cat.color,
                      iconKey: cat.icon,
                    );
                    return ListTile(
                      onTap: () => _showEditCategorySheet(cat),
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: visual.color.withValues(alpha: 0.14),
                        child: Icon(visual.icon, size: 17, color: visual.color),
                      ),
                      title: Text(
                        cat.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(
                        '累计 $count 笔',
                        style: const TextStyle(fontSize: 11, color: _muted),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: '编辑名称与图标',
                            onPressed: () => _showEditCategorySheet(cat),
                            icon: const Icon(
                              Icons.edit_outlined,
                              size: 18,
                              color: _muted,
                            ),
                          ),
                          IconButton(
                            tooltip: '删除',
                            onPressed: () =>
                                widget.firestore.deleteCategory(cat.id),
                            icon: const Icon(
                              Icons.delete_outline,
                              size: 18,
                              color: _coral,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _CategoryIconPickerSheet extends StatefulWidget {
  final String initialIconKey;
  final String initialColorHex;

  const _CategoryIconPickerSheet({
    required this.initialIconKey,
    required this.initialColorHex,
  });

  @override
  State<_CategoryIconPickerSheet> createState() =>
      _CategoryIconPickerSheetState();
}

class _CategoryIconPickerSheetState extends State<_CategoryIconPickerSheet> {
  late String _iconKey;
  late String _colorHex;

  @override
  void initState() {
    super.initState();
    _iconKey = widget.initialIconKey;
    _colorHex = widget.initialColorHex;
  }

  @override
  Widget build(BuildContext context) {
    final activeColor = Color(parseHexColor(_colorHex));

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.68,
        minChildSize: 0.45,
        maxChildSize: 0.88,
        builder: (_, scrollCtrl) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE2E5EC),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '选择分类图标与颜色',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: activeColor,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => Navigator.of(context).pop(
                      (iconKey: _iconKey, colorHex: _colorHex),
                    ),
                    child: const Text('确定'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _ColorSwatchRow(
                selectedHex: _colorHex,
                onSelected: (hex) => setState(() => _colorHex = hex),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _IconLibraryGrid(
                  scrollController: scrollCtrl,
                  selectedIconKey: _iconKey,
                  accentColor: activeColor,
                  onSelected: (opt) => setState(() {
                    _iconKey = opt.key;
                    _colorHex = opt.defaultColorHex;
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryEditorSheet extends StatefulWidget {
  final String initialName;
  final String initialIconKey;
  final String initialColorHex;

  const _CategoryEditorSheet({
    required this.initialName,
    required this.initialIconKey,
    required this.initialColorHex,
  });

  @override
  State<_CategoryEditorSheet> createState() => _CategoryEditorSheetState();
}

class _CategoryEditorSheetState extends State<_CategoryEditorSheet> {
  late final TextEditingController _ctrl;
  late String _iconKey;
  late String _colorHex;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialName);
    _iconKey = widget.initialIconKey;
    _colorHex = widget.initialColorHex;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) return;
    Navigator.of(context).pop(
      (name: trimmed, iconKey: _iconKey, colorHex: _colorHex),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final activeColor = Color(parseHexColor(_colorHex));
    final activeIcon =
        findCategoryIconOption(_iconKey)?.icon ?? Icons.star_rounded;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          minChildSize: 0.5,
          maxChildSize: 0.92,
          builder: (_, scrollCtrl) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E5EC),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '编辑条目',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: 4),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: activeColor,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: _submit,
                          child: const Text('保存'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: activeColor.withValues(alpha: 0.14),
                      child: Icon(activeIcon, size: 22, color: activeColor),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const Key('edit_category_name_field'),
                        controller: _ctrl,
                        maxLength: 32,
                        onSubmitted: (_) => _submit(),
                        decoration: const InputDecoration(
                          labelText: '条目名称',
                          counterText: '',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _ColorSwatchRow(
                  selectedHex: _colorHex,
                  onSelected: (hex) => setState(() => _colorHex = hex),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _IconLibraryGrid(
                    scrollController: scrollCtrl,
                    selectedIconKey: _iconKey,
                    accentColor: activeColor,
                    onSelected: (opt) => setState(() {
                      _iconKey = opt.key;
                    }),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorSwatchRow extends StatelessWidget {
  final String selectedHex;
  final ValueChanged<String> onSelected;

  const _ColorSwatchRow({
    required this.selectedHex,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: categoryColorHexes.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, idx) {
          final hex = categoryColorHexes[idx];
          final selected = hex.toUpperCase() == selectedHex.toUpperCase();
          return GestureDetector(
            onTap: () => onSelected(hex),
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: Color(parseHexColor(hex)),
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(color: AppColors.ink, width: 2.5)
                    : null,
              ),
              child: selected
                  ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
                  : null,
            ),
          );
        },
      ),
    );
  }
}

class _IconLibraryGrid extends StatelessWidget {
  final ScrollController scrollController;
  final String selectedIconKey;
  final Color accentColor;
  final ValueChanged<CategoryIconOption> onSelected;

  const _IconLibraryGrid({
    required this.scrollController,
    required this.selectedIconKey,
    required this.accentColor,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      controller: scrollController,
      padding: const EdgeInsets.only(bottom: 16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 10,
        crossAxisSpacing: 8,
        childAspectRatio: 1.05,
      ),
      itemCount: categoryIconOptions.length,
      itemBuilder: (_, idx) {
        final opt = categoryIconOptions[idx];
        final selected = opt.key == selectedIconKey;
        return InkWell(
          key: Key('icon_opt_${opt.key}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => onSelected(opt),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            decoration: BoxDecoration(
              color: selected
                  ? accentColor.withValues(alpha: 0.14)
                  : const Color(0xFFF7F8FA),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? accentColor : AppColors.border,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  opt.icon,
                  size: 22,
                  color: selected ? accentColor : AppColors.ink,
                ),
                const SizedBox(height: 4),
                Text(
                  opt.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? accentColor : AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
