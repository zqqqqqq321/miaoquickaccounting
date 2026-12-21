import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../services/firestore_service.dart';

class LedgerFormSheet extends StatefulWidget {
  final String uid;
  final LedgerModel? editingLedger;
  final int totalLedgerCount;
  final FirestoreService firestore;
  final void Function(String ledgerId) onSaved;
  final void Function(String deletedId) onDeleted;

  const LedgerFormSheet({
    super.key,
    required this.uid,
    required this.editingLedger,
    required this.totalLedgerCount,
    required this.firestore,
    required this.onSaved,
    required this.onDeleted,
  });

  @override
  State<LedgerFormSheet> createState() => _LedgerFormSheetState();
}

class _LedgerFormSheetState extends State<LedgerFormSheet> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  String _currency = 'DUAL';
  String _color = ledgerColorHexes.first;
  bool _saving = false;
  bool _confirmDelete = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final l = widget.editingLedger;
    if (l != null) {
      _nameCtrl.text = l.name;
      _descCtrl.text = l.description;
      _budgetCtrl.text = l.monthlyBudget.toStringAsFixed(0);
      _currency = l.currency;
      _color = l.color;
    } else {
      _budgetCtrl.text = '5000';
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _budgetCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请输入账本名称');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final budget = double.tryParse(_budgetCtrl.text.trim()) ?? 0.0;
      if (widget.editingLedger != null) {
        await widget.firestore.updateLedger(
          ledgerId: widget.editingLedger!.id,
          name: name,
          description: _descCtrl.text,
          currency: _currency,
          color: _color,
          monthlyBudget: budget,
        );
        widget.onSaved(widget.editingLedger!.id);
      } else {
        final newId = await widget.firestore.createLedger(
          uid: widget.uid,
          name: name,
          description: _descCtrl.text,
          currency: _currency,
          color: _color,
          monthlyBudget: budget,
        );
        widget.onSaved(newId);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() {
        _error = e.toString();
        _saving = false;
      });
    }
  }

  Future<void> _delete() async {
    final l = widget.editingLedger;
    if (l == null) return;
    setState(() => _saving = true);
    try {
      await widget.firestore.deleteLedgerWithChildren(widget.uid, l.id);
      widget.onDeleted(l.id);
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
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottomInset + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.editingLedger != null ? '编辑账本设置' : '新建账本',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(fontSize: 12, color: Color(0xFFBE123C))),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              maxLength: 40,
              decoration: const InputDecoration(
                labelText: '账本名称',
                hintText: '如：家庭账本、旅行基金',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descCtrl,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: '备注描述（选填）',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _currency,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '默认币种',
                      border: OutlineInputBorder(),
                    ),
                    items: supportedLedgerCurrencies
                        .map((c) => DropdownMenuItem(
                              value: c,
                              child: Text(
                                currencyLabels[c] ?? c,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => _currency = v ?? 'DUAL'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _budgetCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '月度预算 (0为不设)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text('账本标识色', style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              children: ledgerColorHexes.map((hex) {
                final selected = _color == hex;
                return GestureDetector(
                  onTap: () => setState(() => _color = hex),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: Color(parseHexColor(hex)),
                      shape: BoxShape.circle,
                      border: selected
                          ? Border.all(color: const Color(0xFF0F172A), width: 3)
                          : null,
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (widget.editingLedger != null && widget.totalLedgerCount > 1)
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () {
                            if (_confirmDelete) {
                              _delete();
                            } else {
                              setState(() => _confirmDelete = true);
                            }
                          },
                    child: Text(
                      _confirmDelete ? '确认删除账本及流水' : '删除账本',
                      style: const TextStyle(color: Color(0xFFE11D48)),
                    ),
                  )
                else
                  const SizedBox.shrink(),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F172A),
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  ),
                  onPressed: _saving ? null : _submit,
                  child: Text(_saving ? '保存中...' : '保存账本'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
