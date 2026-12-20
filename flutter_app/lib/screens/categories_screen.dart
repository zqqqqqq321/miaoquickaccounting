import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../services/firestore_service.dart';

class CategoriesScreen extends StatefulWidget {
  final String uid;
  final List<LedgerModel> ledgers;
  final List<CategoryModel> categories;
  final List<TransactionModel> transactions;
  final VoidCallback onOpenNewLedger;
  final void Function(LedgerModel ledger) onOpenEditLedger;
  final FirestoreService firestore;

  const CategoriesScreen({
    super.key,
    required this.uid,
    required this.ledgers,
    required this.categories,
    required this.transactions,
    required this.onOpenNewLedger,
    required this.onOpenEditLedger,
    required this.firestore,
  });

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  static const _ink = Color(0xFF2B2E34);
  static const _muted = Color(0xFF8A9099);
  static const _coral = Color(0xFFF26C57);
  static const _border = Color(0xFFECEEF2);

  CategoryType _activeGroup = CategoryType.expense;
  final _addCtrl = TextEditingController();
  bool _adding = false;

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
      );
      _addCtrl.clear();
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _showRenameDialog(CategoryModel cat) async {
    final ctrl = TextEditingController(text: cat.name);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名条目'),
        content: TextField(
          controller: ctrl,
          maxLength: 32,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _coral),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated != null && updated.isNotEmpty) {
      await widget.firestore.updateCategoryName(cat.id, updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _dedupByType(_activeGroup);
    final counts = <String, int>{};
    final ledgerCounts = <String, int>{};
    for (final tx in widget.transactions) {
      final key = '${tx.type.name}:${tx.categoryName}';
      counts[key] = (counts[key] ?? 0) + 1;
      ledgerCounts[tx.ledgerId] = (ledgerCounts[tx.ledgerId] ?? 0) + 1;
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        // 账本管理 (Moved from 记账 page)
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _border),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '账本管理',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink),
                    ),
                    TextButton.icon(
                      onPressed: widget.onOpenNewLedger,
                      icon: const Icon(Icons.add_rounded, size: 18, color: _coral),
                      label: const Text(
                        '新建账本',
                        style: TextStyle(color: _coral, fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF3F4F7)),
              ...widget.ledgers.map((l) {
                final dot = Color(parseHexColor(l.color));
                final count = ledgerCounts[l.id] ?? 0;
                return ListTile(
                  onTap: () => widget.onOpenEditLedger(l),
                  leading: CircleAvatar(radius: 7, backgroundColor: dot),
                  title: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: Text(
                    '${currencyShortLabels[l.currency] ?? l.currency} · $count 笔账单',
                    style: const TextStyle(fontSize: 11, color: _muted),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFFC5CAD3)),
                );
              }),
            ],
          ),
        ),
        const SizedBox(height: 20),

        const Text(
          '收支条目（所有账本通用）',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink),
        ),
        const SizedBox(height: 10),
        SegmentedButton<CategoryType>(
          segments: const [
            ButtonSegment(value: CategoryType.expense, label: Text('支出条目')),
            ButtonSegment(value: CategoryType.income, label: Text('收入条目')),
          ],
          selected: {_activeGroup},
          onSelectionChanged: (s) => setState(() => _activeGroup = s.first),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _addCtrl,
                maxLength: 32,
                decoration: InputDecoration(
                  hintText: _activeGroup == CategoryType.income ? '新增收入分类' : '新增支出分类',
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
                style: FilledButton.styleFrom(backgroundColor: _coral),
                onPressed: _adding ? null : () => _addSubcategory(list.length + 1),
                child: const Text('添加'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _border),
          ),
          child: list.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('暂无分类', style: TextStyle(color: _muted))),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF3F4F7)),
                  itemBuilder: (context, i) {
                    final cat = list[i];
                    final count = counts['${cat.type.name}:${cat.name}'] ?? 0;
                    return ListTile(
                      title: Text(cat.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                      subtitle: Text('累计 $count 笔', style: const TextStyle(fontSize: 11, color: _muted)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            onPressed: () => _showRenameDialog(cat),
                            icon: const Icon(Icons.edit_outlined, size: 18, color: _muted),
                          ),
                          IconButton(
                            onPressed: () => widget.firestore.deleteCategory(cat.id),
                            icon: const Icon(Icons.delete_outline, size: 18, color: _coral),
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
