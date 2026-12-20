import { useEffect, useMemo, useState } from 'react';
import { ChevronDown, ChevronLeft, Delete, Pencil, Sparkles } from 'lucide-react';
import {
  type Category,
  type CategoryType,
  CURRENCY_SYMBOLS,
  DUAL_CURRENCIES,
  getTodayDateStr,
  type Ledger,
  type PrimaryCurrency,
  resolveTxCurrency,
  type Transaction,
  VALIDATION_LIMITS,
} from '../types/ledger';
import { createCategory, createTransaction, updateTransaction } from '../lib/firestoreService';
import { CalendarPicker } from './CalendarPicker';
import { CategoryIconBadge } from './CuteIcons';

interface QuickAddModalProps {
  open: boolean;
  onClose: () => void;
  uid: string;
  ledgers: Ledger[];
  categories: Category[];
  defaultLedgerId: string;
  editingTx: Transaction | null;
}

function evaluateExpression(expr: string): number {
  const cleaned = expr.replace(/[^0-9.+-]/g, '');
  if (!cleaned) return 0;
  const tokens = cleaned.match(/[+-]?\d*\.?\d+/g);
  if (!tokens) return 0;
  let total = 0;
  for (const tok of tokens) {
    const val = parseFloat(tok);
    if (Number.isFinite(val)) total += val;
  }
  return Math.round(total * 100) / 100;
}

export function QuickAddModal({
  open,
  onClose,
  uid,
  ledgers,
  categories,
  defaultLedgerId,
  editingTx,
}: QuickAddModalProps) {
  const [entryMode, setEntryMode] = useState<'manual' | 'gemini'>('manual');
  const [ledgerId, setLedgerId] = useState<string>(defaultLedgerId);
  const [type, setType] = useState<CategoryType>('expense');
  const [currency, setCurrency] = useState<PrimaryCurrency>('CNY');
  const [categoryId, setCategoryId] = useState<string>('');
  const [expr, setExpr] = useState<string>('');
  const [occurredAt, setOccurredAt] = useState<string>(getTodayDateStr());
  const [note, setNote] = useState<string>('');
  const [saving, setSaving] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const [aiText, setAiText] = useState('');
  const [aiParsing, setAiParsing] = useState(false);
  const [aiReason, setAiReason] = useState<string | null>(null);
  const [aiSuggestedCategoryName, setAiSuggestedCategoryName] = useState<string | null>(null);
  const [usedGemini, setUsedGemini] = useState(false);

  useEffect(() => {
    if (!open) return;
    setErrorMsg(null);
    setAiReason(null);
    setAiSuggestedCategoryName(null);
    if (editingTx) {
      const parentLedger = ledgers.find((l) => l.id === editingTx.ledgerId);
      const resolved = resolveTxCurrency(editingTx, parentLedger);
      setEntryMode('manual');
      setLedgerId(editingTx.ledgerId);
      setType(editingTx.type);
      setCurrency(resolved === 'USD' ? 'USD' : 'CNY');
      setCategoryId(editingTx.categoryId);
      setExpr(String(editingTx.amount));
      setOccurredAt(editingTx.occurredAt);
      setNote(editingTx.note);
      setUsedGemini(editingTx.source === 'gemini');
    } else {
      const targetLedgerId = defaultLedgerId || ledgers[0]?.id || '';
      const targetLedger = ledgers.find((l) => l.id === targetLedgerId);
      setEntryMode('manual');
      setLedgerId(targetLedgerId);
      setType('expense');
      setCurrency(targetLedger?.currency === 'USD' ? 'USD' : 'CNY');
      setExpr('');
      setOccurredAt(getTodayDateStr());
      setNote('');
      setAiText('');
      setUsedGemini(false);
    }
  }, [open, editingTx, defaultLedgerId, ledgers]);

  const filteredCategories = useMemo(() => {
    const byType = categories
      .filter((c) => c.type === type)
      .sort((a, b) => a.sortOrder - b.sortOrder);
    const seen = new Set<string>();
    return byType.filter((c) => {
      if (seen.has(c.name)) return false;
      seen.add(c.name);
      return true;
    });
  }, [categories, type]);

  useEffect(() => {
    if (!open) return;
    if (filteredCategories.length > 0) {
      const stillValid = filteredCategories.some((c) => c.id === categoryId);
      if (!stillValid) setCategoryId(filteredCategories[0].id);
    } else {
      setCategoryId('');
    }
  }, [open, filteredCategories, categoryId]);

  if (!open) return null;

  const activeCategory = filteredCategories.find((c) => c.id === categoryId) ?? filteredCategories[0];
  const currencySymbol = CURRENCY_SYMBOLS[currency] ?? '¥';
  const isIncome = type === 'income';
  const hasOperator = /\d[+-]\d/.test(expr);
  const displayValue = expr || '0.00';

  function handleKey(key: string) {
    setErrorMsg(null);
    if (key === 'BACK') {
      setExpr((prev) => prev.slice(0, -1));
      return;
    }
    if (key === '+' || key === '-') {
      setExpr((prev) => {
        if (!prev) return '';
        if (prev.endsWith('+') || prev.endsWith('-')) return prev.slice(0, -1) + key;
        return prev + key;
      });
      return;
    }
    if (key === '.') {
      setExpr((prev) => {
        const lastPart = prev.split(/[+-]/).pop() ?? '';
        if (lastPart.includes('.')) return prev;
        return prev ? prev + '.' : '0.';
      });
      return;
    }
    setExpr((prev) => {
      const lastPart = prev.split(/[+-]/).pop() ?? '';
      if (lastPart.includes('.') && lastPart.split('.')[1].length >= 2) return prev;
      if (prev.length >= 18) return prev;
      if (prev === '0') return key;
      return prev + key;
    });
  }

  async function handleGeminiParse() {
    if (!aiText.trim()) {
      setErrorMsg('请输入一句话记账描述');
      return;
    }
    setAiParsing(true);
    setErrorMsg(null);
    setAiReason(null);
    setAiSuggestedCategoryName(null);
    try {
      const resp = await fetch('/api/gemini/parse-transaction', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          text: aiText.trim(),
          today: getTodayDateStr(),
          ledgers: ledgers.map((l) => ({ id: l.id, name: l.name, currency: l.currency })),
          categories: categories.map((c) => ({
            id: c.id,
            ledgerId: 'global',
            type: c.type,
            name: c.name,
          })),
        }),
      });
      const data = await resp.json();
      if (!resp.ok || !data.ok) throw new Error(data.error || 'Gemini 解析失败');
      const parsed = data.parsed as {
        ledgerId: string;
        type: string;
        currency?: string;
        categoryId: string;
        categoryName: string;
        amount: number;
        occurredAt: string;
        note: string;
        reason: string;
      };

      const targetType: CategoryType = parsed.type === 'income' ? 'income' : 'expense';
      setType(targetType);
      setCurrency(parsed.currency === 'USD' ? 'USD' : 'CNY');

      if (parsed.ledgerId && ledgers.some((l) => l.id === parsed.ledgerId)) {
        const mentioned = ledgers.find((l) => l.id === parsed.ledgerId);
        if (mentioned && aiText.includes(mentioned.name)) setLedgerId(mentioned.id);
      }

      const matchedCat = categories.find(
        (c) =>
          c.type === targetType &&
          (c.id === parsed.categoryId || c.name === parsed.categoryName)
      );
      if (matchedCat) setCategoryId(matchedCat.id);
      else if (parsed.categoryName) setAiSuggestedCategoryName(parsed.categoryName);

      if (Number.isFinite(parsed.amount) && parsed.amount > 0) {
        setExpr(String(parsed.amount));
      }
      if (/^\d{4}-\d{2}-\d{2}$/.test(parsed.occurredAt)) {
        setOccurredAt(parsed.occurredAt);
      }
      setNote((parsed.note || aiText).slice(0, VALIDATION_LIMITS.NOTE_MAX));
      setAiReason(parsed.reason || '已完成识别，请核对后保存。');
      setUsedGemini(true);
      setEntryMode('manual');
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : '智能解析出错');
    } finally {
      setAiParsing(false);
    }
  }

  async function handleSave(keepOpen: boolean) {
    setErrorMsg(null);
    const numAmount = evaluateExpression(expr);
    if (!ledgerId) {
      setErrorMsg('请先选择账本');
      return;
    }
    if (!Number.isFinite(numAmount) || numAmount <= 0) {
      setErrorMsg('请输入大于 0 的金额');
      return;
    }

    setSaving(true);
    try {
      let finalCategoryId = categoryId;
      let finalCategoryName = activeCategory?.name ?? '';

      if (!finalCategoryId) {
        const fallbackName =
          aiSuggestedCategoryName || (type === 'expense' ? '其他' : '工资');
        finalCategoryId = await createCategory(uid, {
          type,
          name: fallbackName,
          color: type === 'expense' ? '#F26C57' : '#2BB69B',
        });
        finalCategoryName = fallbackName;
      }

      const payload = {
        ledgerId,
        categoryId: finalCategoryId,
        categoryName: finalCategoryName,
        type,
        amount: numAmount,
        currency,
        occurredAt,
        note,
      };

      if (editingTx) {
        await updateTransaction(editingTx.id, payload);
      } else {
        await createTransaction(uid, {
          ...payload,
          source: usedGemini ? 'gemini' : 'manual',
        });
      }

      if (keepOpen && !editingTx) {
        setExpr('');
        setNote('');
        setAiReason(null);
        setUsedGemini(false);
      } else {
        onClose();
      }
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : '保存失败');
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
        className="bg-white w-full sm:max-w-[440px] rounded-t-3xl sm:rounded-3xl shadow-2xl overflow-hidden flex flex-col max-h-[96vh]"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Top Navigation Row: Back | Ledger Selector | AI Toggle */}
        <div className="px-3 pt-3 pb-1 flex items-center justify-between gap-2 bg-white">
          <button
            type="button"
            onClick={onClose}
            aria-label="返回"
            className="w-9 h-9 rounded-full flex items-center justify-center text-[#5A606B] hover:bg-[#F3F4F6] cursor-pointer shrink-0"
          >
            <ChevronLeft className="w-5 h-5" />
          </button>

          <div className="relative inline-flex items-center">
            <select
              aria-label="切换账本"
              value={ledgerId}
              onChange={(e) => setLedgerId(e.target.value)}
              className="appearance-none bg-transparent text-sm font-bold text-[#F26C57] pr-5 pl-2 py-1 focus:outline-none cursor-pointer"
            >
              {ledgers.map((l) => (
                <option key={l.id} value={l.id}>
                  {l.name}
                </option>
              ))}
            </select>
            <ChevronDown className="w-3.5 h-3.5 text-[#F26C57] pointer-events-none -ml-4" />
          </div>

          {!editingTx ? (
            <button
              type="button"
              onClick={() => setEntryMode((m) => (m === 'manual' ? 'gemini' : 'manual'))}
              className={`px-2.5 py-1 rounded-full text-xs font-semibold inline-flex items-center gap-1 transition-colors cursor-pointer shrink-0 ${
                entryMode === 'gemini'
                  ? 'coral-gradient text-white'
                  : 'text-[#2BB69B] hover:bg-[#EDF9F6]'
              }`}
            >
              <Sparkles className="w-3 h-3" />
              <span>{entryMode === 'gemini' ? '键盘' : 'AI'}</span>
            </button>
          ) : (
            <div className="w-9 shrink-0" />
          )}
        </div>

        {/* Underline Tabs: 支出 | 收入 */}
        <div className="flex items-center justify-center gap-14 border-b border-[#F3F4F6] bg-white">
          <button
            type="button"
            onClick={() => {
              setType('expense');
              setEntryMode('manual');
            }}
            className={`relative py-2.5 text-sm font-bold transition-colors cursor-pointer ${
              type === 'expense' ? 'text-[#F26C57]' : 'text-[#8E95A0] hover:text-[#2B2E34]'
            }`}
          >
            支出
            {type === 'expense' && (
              <span className="absolute bottom-0 left-1/2 -translate-x-1/2 w-5 h-[2.5px] rounded-full bg-[#F26C57]" />
            )}
          </button>
          <button
            type="button"
            onClick={() => {
              setType('income');
              setEntryMode('manual');
            }}
            className={`relative py-2.5 text-sm font-bold transition-colors cursor-pointer ${
              type === 'income' ? 'text-[#2BB69B]' : 'text-[#8E95A0] hover:text-[#2B2E34]'
            }`}
          >
            收入
            {type === 'income' && (
              <span className="absolute bottom-0 left-1/2 -translate-x-1/2 w-5 h-[2.5px] rounded-full bg-[#2BB69B]" />
            )}
          </button>
        </div>

        {entryMode === 'gemini' && !editingTx ? (
          <div className="p-5 space-y-4">
            {errorMsg && (
              <div className="p-3 rounded-xl bg-[#FFF2F0] text-xs font-medium text-[#D94A38]">
                {errorMsg}
              </div>
            )}
            <textarea
              rows={3}
              value={aiText}
              onChange={(e) => setAiText(e.target.value)}
              maxLength={280}
              placeholder="例如：今天午饭花了 45 元，或咖啡 $6.5"
              className="w-full rounded-2xl border border-[#E5E7EB] bg-[#F9FAFB] px-4 py-3 text-sm text-[#2B2E34] placeholder:text-[#A8B0BA] focus:outline-none focus:border-[#F26C57]"
            />
            <div className="flex flex-wrap gap-2">
              {['餐饮 45元', 'Amazon 买书 $24.9', '收到工资 18500元'].map((sample) => (
                <button
                  key={sample}
                  type="button"
                  onClick={() => setAiText(sample)}
                  className="px-3 py-1.5 rounded-full bg-[#F5F6F8] text-xs font-medium text-[#5A606B] hover:bg-[#EAECEF] cursor-pointer"
                >
                  {sample}
                </button>
              ))}
            </div>
            <button
              type="button"
              onClick={handleGeminiParse}
              disabled={aiParsing}
              className="w-full h-11 rounded-full coral-gradient text-white text-sm font-bold disabled:opacity-50 cursor-pointer"
            >
              {aiParsing ? '正在识别...' : '智能识别并填入'}
            </button>
          </div>
        ) : (
          <>
            {/* Amber Amount Banner (matches Screenshots 2 & 3) */}
            <div
              className={`px-5 py-4 flex items-center justify-between gap-3 text-white ${
                isIncome ? 'bg-gradient-to-b from-[#2CC0A3] to-[#21A68C]' : 'amber-banner'
              }`}
            >
              <span className="text-lg font-bold tracking-wide truncate">
                {activeCategory?.name || (isIncome ? '收入' : '支出')}
              </span>
              <div className="flex items-baseline gap-1 font-mono-tabular shrink-0">
                <span className="text-base opacity-85">{currencySymbol}</span>
                <span className="text-3xl font-bold tracking-tight">
                  {displayValue}
                </span>
              </div>
            </div>

            {errorMsg && (
              <div className="mx-4 mt-2.5 px-3 py-2 rounded-xl bg-[#FFF2F0] text-xs font-medium text-[#D94A38]">
                {errorMsg}
              </div>
            )}

            {aiReason && (
              <div className="mx-4 mt-2.5 px-3 py-2 rounded-xl bg-[#FFF8EB] text-xs text-[#9C650D]">
                {aiReason}
              </div>
            )}

            {/* 5-Column Thin-Line Circular Category Grid */}
            <div className="px-3 py-4 overflow-y-auto flex-1 min-h-[170px] max-h-[260px]">
              <div className="grid grid-cols-5 gap-y-4 gap-x-1">
                {filteredCategories.map((cat) => {
                  const active = cat.id === categoryId;
                  return (
                    <button
                      key={cat.id}
                      type="button"
                      onClick={() => setCategoryId(cat.id)}
                      className="flex flex-col items-center justify-start gap-1.5 cursor-pointer active:scale-95 transition-transform"
                    >
                      <CategoryIconBadge name={cat.name} type={type} size="md" active={active} />
                      <span
                        className={`text-[11px] truncate max-w-full px-0.5 ${
                          active
                            ? isIncome
                              ? 'text-[#1BA68A] font-bold'
                              : 'text-[#E09B24] font-bold'
                            : 'text-[#5A606B] font-medium'
                        }`}
                      >
                        {cat.name}
                      </span>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Inline Date + Note Strip */}
            <div className="px-4 py-2.5 border-t border-[#F0F1F4] flex items-center gap-3 bg-white">
              <CalendarPicker value={occurredAt} onChange={setOccurredAt} compact />
              <span className="h-4 w-px bg-[#E5E7EB] shrink-0" />
              <div className="flex-1 flex items-center gap-1.5 min-w-0">
                <Pencil className="w-3.5 h-3.5 text-[#8E95A0] shrink-0" strokeWidth={1.7} />
                <input
                  type="text"
                  maxLength={VALIDATION_LIMITS.NOTE_MAX}
                  value={note}
                  onChange={(e) => setNote(e.target.value)}
                  placeholder="写点啥备注下"
                  className="w-full bg-transparent text-sm text-[#2B2E34] placeholder:text-[#A8B0BA] focus:outline-none"
                />
              </div>
            </div>

            {/* Inline Currency Toggle Strip */}
            <div className="px-4 py-2 border-t border-[#F3F4F6] flex items-center justify-between gap-2 bg-[#FAFAFB]">
              <span className="text-xs font-medium text-[#8E95A0]">币种</span>
              <div className="inline-flex items-center gap-1 p-0.5 rounded-full bg-[#ECEEF2]">
                {DUAL_CURRENCIES.map((code) => {
                  const active = currency === code;
                  return (
                    <button
                      key={code}
                      type="button"
                      onClick={() => setCurrency(code)}
                      className={`px-3 py-0.5 rounded-full text-[11px] font-bold transition-colors cursor-pointer ${
                        active ? 'bg-white text-[#2B2E34] shadow-xs' : 'text-[#8E95A0]'
                      }`}
                    >
                      {code === 'CNY' ? '¥ 人民币' : '$ 美元'}
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Calculator Numeric Keypad (Matches Screenshots 2 & 3) */}
            <div className="grid grid-cols-4 gap-2 p-2.5 bg-[#F4F5F7] pb-safe">
              {['1', '2', '3'].map((k) => (
                <button
                  key={k}
                  type="button"
                  onClick={() => handleKey(k)}
                  className="h-12 rounded-xl bg-white text-lg font-semibold text-[#2B2E34] hover:bg-[#FAFAFB] active:scale-95 transition-transform shadow-[0_1px_2px_rgba(0,0,0,0.04)] cursor-pointer font-mono-tabular"
                >
                  {k}
                </button>
              ))}
              <button
                type="button"
                disabled={saving || Boolean(editingTx)}
                onClick={() => void handleSave(true)}
                className="h-12 rounded-xl bg-white text-xs font-semibold text-[#2B2E34] hover:bg-[#FAFAFB] active:scale-95 transition-transform shadow-[0_1px_2px_rgba(0,0,0,0.04)] disabled:opacity-40 cursor-pointer"
              >
                再记一笔
              </button>

              {['4', '5', '6'].map((k) => (
                <button
                  key={k}
                  type="button"
                  onClick={() => handleKey(k)}
                  className="h-12 rounded-xl bg-white text-lg font-semibold text-[#2B2E34] hover:bg-[#FAFAFB] active:scale-95 transition-transform shadow-[0_1px_2px_rgba(0,0,0,0.04)] cursor-pointer font-mono-tabular"
                >
                  {k}
                </button>
              ))}
              <button
                type="button"
                onClick={() => handleKey('+')}
                className="h-12 rounded-xl bg-white text-xl font-medium text-[#2B2E34] hover:bg-[#FAFAFB] active:scale-95 transition-transform shadow-[0_1px_2px_rgba(0,0,0,0.04)] cursor-pointer"
              >
                +
              </button>

              {['7', '8', '9'].map((k) => (
                <button
                  key={k}
                  type="button"
                  onClick={() => handleKey(k)}
                  className="h-12 rounded-xl bg-white text-lg font-semibold text-[#2B2E34] hover:bg-[#FAFAFB] active:scale-95 transition-transform shadow-[0_1px_2px_rgba(0,0,0,0.04)] cursor-pointer font-mono-tabular"
                >
                  {k}
                </button>
              ))}
              <button
                type="button"
                onClick={() => handleKey('-')}
                className="h-12 rounded-xl bg-white text-xl font-medium text-[#2B2E34] hover:bg-[#FAFAFB] active:scale-95 transition-transform shadow-[0_1px_2px_rgba(0,0,0,0.04)] cursor-pointer"
              >
                −
              </button>

              <button
                type="button"
                onClick={() => handleKey('.')}
                className="h-12 rounded-xl bg-white text-xl font-bold text-[#2B2E34] hover:bg-[#FAFAFB] active:scale-95 transition-transform shadow-[0_1px_2px_rgba(0,0,0,0.04)] cursor-pointer"
              >
                .
              </button>
              <button
                type="button"
                onClick={() => handleKey('0')}
                className="h-12 rounded-xl bg-white text-lg font-semibold text-[#2B2E34] hover:bg-[#FAFAFB] active:scale-95 transition-transform shadow-[0_1px_2px_rgba(0,0,0,0.04)] cursor-pointer font-mono-tabular"
              >
                0
              </button>
              <button
                type="button"
                onClick={() => handleKey('BACK')}
                aria-label="退格"
                className="h-12 rounded-xl bg-white flex items-center justify-center text-[#2B2E34] hover:bg-[#FAFAFB] active:scale-95 transition-transform shadow-[0_1px_2px_rgba(0,0,0,0.04)] cursor-pointer"
              >
                <Delete className="w-5 h-5" strokeWidth={1.8} />
              </button>
              <button
                type="button"
                disabled={saving}
                onClick={() => {
                  if (hasOperator) {
                    const res = evaluateExpression(expr);
                    setExpr(res > 0 ? String(res) : '');
                  } else {
                    void handleSave(false);
                  }
                }}
                className="h-12 rounded-xl coral-gradient text-white text-base font-bold active:scale-95 transition-transform shadow-sm disabled:opacity-50 cursor-pointer"
              >
                {saving ? '...' : hasOperator ? '=' : 'OK'}
              </button>
            </div>
          </>
        )}
      </div>
    </div>
  );
}
