import { useEffect, useState } from 'react';
import { Trash2, X } from 'lucide-react';
import {
  LEDGER_CURRENCY_LABELS,
  type Ledger,
  type LedgerCurrency,
  LEDGER_COLORS,
  VALIDATION_LIMITS,
} from '../types/ledger';
import { createLedger, deleteLedgerWithChildren, updateLedger } from '../lib/firestoreService';

interface LedgerModalProps {
  open: boolean;
  onClose: () => void;
  uid: string;
  editingLedger: Ledger | null;
  totalLedgerCount: number;
  onCreatedOrUpdated: (ledgerId: string) => void;
  onDeleted: (deletedLedgerId: string) => void;
}

const CURRENCIES: LedgerCurrency[] = ['DUAL', 'CNY', 'USD', 'HKD', 'JPY', 'EUR'];

export function LedgerModal({
  open,
  onClose,
  uid,
  editingLedger,
  totalLedgerCount,
  onCreatedOrUpdated,
  onDeleted,
}: LedgerModalProps) {
  const [name, setName] = useState('');
  const [description, setDescription] = useState('');
  const [currency, setCurrency] = useState<LedgerCurrency>('DUAL');
  const [color, setColor] = useState(LEDGER_COLORS[0]);
  const [monthlyBudget, setMonthlyBudget] = useState('');
  const [saving, setSaving] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  useEffect(() => {
    if (!open) return;
    setErrorMsg(null);
    setConfirmDelete(false);
    if (editingLedger) {
      setName(editingLedger.name);
      setDescription(editingLedger.description);
      setCurrency(editingLedger.currency);
      setColor(editingLedger.color || LEDGER_COLORS[0]);
      setMonthlyBudget(editingLedger.monthlyBudget > 0 ? String(editingLedger.monthlyBudget) : '');
    } else {
      setName('');
      setDescription('');
      setCurrency('DUAL');
      setColor(LEDGER_COLORS[totalLedgerCount % LEDGER_COLORS.length]);
      setMonthlyBudget('');
    }
  }, [open, editingLedger, totalLedgerCount]);

  if (!open) return null;

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (!name.trim()) {
      setErrorMsg('请输入账本名称');
      return;
    }
    setSaving(true);
    setErrorMsg(null);
    try {
      const budgetVal = Number(monthlyBudget) || 0;
      if (editingLedger) {
        await updateLedger(editingLedger.id, {
          name,
          description,
          currency,
          color,
          monthlyBudget: budgetVal,
        });
        onCreatedOrUpdated(editingLedger.id);
      } else {
        const newId = await createLedger(uid, {
          name,
          description,
          currency,
          color,
          monthlyBudget: budgetVal,
        });
        onCreatedOrUpdated(newId);
      }
      onClose();
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : '保存账本失败');
    } finally {
      setSaving(false);
    }
  }

  async function handleDelete() {
    if (!editingLedger) return;
    setSaving(true);
    setErrorMsg(null);
    try {
      await deleteLedgerWithChildren(uid, editingLedger.id);
      onDeleted(editingLedger.id);
      onClose();
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : '删除账本失败');
    } finally {
      setSaving(false);
    }
  }

  return (
    <div
      className="fixed inset-0 z-50 bg-black/35 backdrop-blur-xs flex items-end sm:items-center justify-center p-0 sm:p-4"
      onClick={onClose}
    >
      <div
        className="bg-white w-full sm:max-w-md rounded-t-3xl sm:rounded-3xl border border-[#ECEEF2] shadow-2xl overflow-hidden"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="px-6 py-4 border-b border-[#F0F1F4] flex items-center justify-between">
          <h2 className="text-base font-bold text-[#2B2E34]">
            {editingLedger ? '编辑账本' : '新建账本'}
          </h2>
          <button
            type="button"
            onClick={onClose}
            aria-label="关闭窗口"
            className="w-8 h-8 rounded-full flex items-center justify-center text-[#8E95A0] hover:bg-[#F3F4F6] hover:text-[#2B2E34] cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="p-6 space-y-4">
          {errorMsg && (
            <div className="p-3 rounded-xl bg-[#FFF2F0] text-xs text-[#D94A38]">{errorMsg}</div>
          )}

          <div>
            <label className="block text-xs font-semibold text-[#5A606B] mb-1.5">账本名称</label>
            <input
              type="text"
              required
              maxLength={VALIDATION_LIMITS.LEDGER_NAME_MAX}
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="例如：日常账本、旅行账本"
              className="w-full h-11 rounded-xl border border-[#E5E7EB] bg-[#F9FAFB] px-3.5 text-sm text-[#2B2E34] placeholder:text-[#A8B0BA] focus:outline-none focus:border-[#F26C57]"
            />
          </div>

          <div className="space-y-3">
            <div>
              <label className="block text-xs font-semibold text-[#5A606B] mb-1.5">账本币种</label>
              <select
                value={currency}
                onChange={(e) => setCurrency(e.target.value as LedgerCurrency)}
                className="w-full h-11 rounded-xl border border-[#E5E7EB] bg-[#F9FAFB] px-3 text-sm text-[#2B2E34] focus:outline-none focus:border-[#F26C57]"
              >
                {CURRENCIES.map((c) => (
                  <option key={c} value={c}>
                    {LEDGER_CURRENCY_LABELS[c]}
                  </option>
                ))}
              </select>
              <p className="text-[11px] text-[#8E95A0] mt-1">
                选择「双币种」可同时记人民币和美元；单币种账本记账时也可随时切换币种。
              </p>
            </div>
            <div>
              <label className="block text-xs font-semibold text-[#5A606B] mb-1.5">月度预算</label>
              <input
                type="number"
                min="0"
                step="0.01"
                value={monthlyBudget}
                onChange={(e) => setMonthlyBudget(e.target.value)}
                placeholder="8000"
                className="w-full h-11 rounded-xl border border-[#E5E7EB] bg-[#F9FAFB] px-3.5 text-sm font-mono-tabular text-[#2B2E34] placeholder:text-[#A8B0BA] focus:outline-none focus:border-[#F26C57]"
              />
            </div>
          </div>

          <div>
            <label className="block text-xs font-semibold text-[#5A606B] mb-1.5">备注</label>
            <input
              type="text"
              maxLength={VALIDATION_LIMITS.LEDGER_DESC_MAX}
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              placeholder="简短记录用途"
              className="w-full h-11 rounded-xl border border-[#E5E7EB] bg-[#F9FAFB] px-3.5 text-sm text-[#2B2E34] placeholder:text-[#A8B0BA] focus:outline-none focus:border-[#F26C57]"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-[#5A606B] mb-2">标识颜色</label>
            <div className="flex items-center gap-3">
              {LEDGER_COLORS.map((hex) => (
                <button
                  key={hex}
                  type="button"
                  onClick={() => setColor(hex)}
                  aria-label={`选择颜色 ${hex}`}
                  className={`w-8 h-8 rounded-full transition-transform cursor-pointer ${
                    color === hex ? 'ring-2 ring-offset-2 ring-[#2B2E34] scale-110' : 'opacity-80 hover:opacity-100'
                  }`}
                  style={{ backgroundColor: hex }}
                />
              ))}
            </div>
          </div>

          {editingLedger && totalLedgerCount > 1 && (
            <div className="pt-2 border-t border-[#F0F1F4]">
              {!confirmDelete ? (
                <button
                  type="button"
                  onClick={() => setConfirmDelete(true)}
                  className="text-xs font-semibold text-[#E05252] hover:text-[#C53030] inline-flex items-center gap-1 cursor-pointer"
                >
                  <Trash2 className="w-3.5 h-3.5" />
                  <span>删除此账本及全部账目</span>
                </button>
              ) : (
                <div className="p-3 rounded-xl bg-[#FFF2F0] space-y-2">
                  <p className="text-xs text-[#C53030]">
                    确认删除「{editingLedger.name}」吗？相关收支记录将被永久移除。
                  </p>
                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      disabled={saving}
                      onClick={handleDelete}
                      className="px-3 py-1.5 rounded-lg bg-[#E05252] text-white text-xs font-semibold cursor-pointer"
                    >
                      确认删除
                    </button>
                    <button
                      type="button"
                      onClick={() => setConfirmDelete(false)}
                      className="px-3 py-1.5 rounded-lg border border-[#E5E7EB] bg-white text-xs text-[#5A606B] cursor-pointer"
                    >
                      取消
                    </button>
                  </div>
                </div>
              )}
            </div>
          )}

          <div className="pt-2 flex items-center gap-3">
            <button
              type="button"
              onClick={onClose}
              className="h-11 px-5 rounded-full border border-[#E5E7EB] text-sm font-semibold text-[#5A606B] hover:bg-[#F5F6F8] cursor-pointer"
            >
              取消
            </button>
            <button
              type="submit"
              disabled={saving}
              className="flex-1 h-11 px-6 rounded-full coral-gradient text-white text-sm font-bold disabled:opacity-50 cursor-pointer shadow-xs"
            >
              {saving ? '保存中...' : editingLedger ? '保存修改' : '创建账本'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}
