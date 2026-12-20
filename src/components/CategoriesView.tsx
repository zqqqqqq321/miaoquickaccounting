import { useMemo, useState } from 'react';
import {
  BookOpen,
  Check,
  ChevronRight,
  Download,
  LogOut,
  Pencil,
  Plus,
  Trash2,
  X,
} from 'lucide-react';
import {
  LEDGER_CURRENCY_SHORT_LABELS,
  type Category,
  type CategoryType,
  type Ledger,
  type Transaction,
  VALIDATION_LIMITS,
  formatMoney,
} from '../types/ledger';
import { createCategory, deleteCategory, updateCategoryName } from '../lib/firestoreService';
import { CategoryIconBadge } from './CuteIcons';

interface CategoriesViewProps {
  uid: string;
  ledgers: Ledger[];
  categories: Category[];
  transactions: Transaction[];
  userEmail: string;
  userDisplayName: string;
  onOpenNewLedger: () => void;
  onOpenEditLedger: (ledger: Ledger) => void;
  onSignOut: () => void;
}

export function CategoriesView({
  uid,
  ledgers,
  categories,
  transactions,
  userEmail,
  userDisplayName,
  onOpenNewLedger,
  onOpenEditLedger,
  onSignOut,
}: CategoriesViewProps) {
  const [newExpenseName, setNewExpenseName] = useState('');
  const [newIncomeName, setNewIncomeName] = useState('');
  const [submittingType, setSubmittingType] = useState<CategoryType | null>(null);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [editingName, setEditingName] = useState('');
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const groupedCategories = useMemo(() => {
    const sorted = [...categories].sort((a, b) => a.sortOrder - b.sortOrder);
    const dedup = (type: CategoryType) => {
      const seen = new Set<string>();
      return sorted.filter((c) => {
        if (c.type !== type) return false;
        if (seen.has(c.name)) return false;
        seen.add(c.name);
        return true;
      });
    };
    return {
      expense: dedup('expense'),
      income: dedup('income'),
    };
  }, [categories]);

  const categoryStats = useMemo(() => {
    const stats = new Map<string, number>();
    transactions.forEach((tx) => {
      const key = `${tx.type}:${tx.categoryName}`;
      stats.set(key, (stats.get(key) ?? 0) + 1);
    });
    return stats;
  }, [transactions]);

  const ledgerTxCounts = useMemo(() => {
    const counts = new Map<string, number>();
    transactions.forEach((tx) => {
      counts.set(tx.ledgerId, (counts.get(tx.ledgerId) ?? 0) + 1);
    });
    return counts;
  }, [transactions]);

  async function handleAdd(type: CategoryType, e: React.FormEvent) {
    e.preventDefault();
    const rawName = type === 'expense' ? newExpenseName : newIncomeName;
    const name = rawName.trim();
    if (!name) return;

    const existingList =
      type === 'expense' ? groupedCategories.expense : groupedCategories.income;
    if (existingList.some((c) => c.name === name)) {
      setErrorMsg(`「${name}」已存在于${type === 'expense' ? '支出' : '收入'}条目中`);
      return;
    }

    setSubmittingType(type);
    setErrorMsg(null);
    try {
      await createCategory(uid, {
        type,
        name,
        color: type === 'expense' ? '#F26C57' : '#2BB69B',
        icon: type === 'expense' ? 'receipt' : 'wallet',
        sortOrder: existingList.length + 1,
      });
      if (type === 'expense') setNewExpenseName('');
      else setNewIncomeName('');
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : '添加条目失败');
    } finally {
      setSubmittingType(null);
    }
  }

  async function handleSaveRename(catId: string) {
    if (!editingName.trim()) {
      setEditingId(null);
      return;
    }
    try {
      await updateCategoryName(catId, editingName.trim());
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : '重命名失败');
    } finally {
      setEditingId(null);
    }
  }

  async function handleDelete(catId: string) {
    setErrorMsg(null);
    try {
      await deleteCategory(catId);
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : '删除失败');
    }
  }

  function renderCategoryCard(
    type: CategoryType,
    title: string,
    items: Category[],
    inputValue: string,
    setInputValue: (val: string) => void
  ) {
    const isIncome = type === 'income';
    return (
      <section className="rounded-2xl bg-white border border-[#ECEEF2] overflow-hidden shadow-[0_2px_12px_rgba(0,0,0,0.025)] flex flex-col">
        <div className="px-5 py-3.5 border-b border-[#F2F3F6] flex items-center justify-between bg-[#FAFBFD]">
          <div className="flex items-center gap-2">
            <span
              className={`w-2 h-2 rounded-full ${isIncome ? 'bg-[#2BB69B]' : 'bg-[#F26C57]'}`}
            />
            <h3 className="text-sm font-bold text-[#2B2E34]">{title}</h3>
          </div>
          <span className="text-xs font-mono-tabular text-[#8A9099]">{items.length} 项</span>
        </div>

        <form
          onSubmit={(e) => handleAdd(type, e)}
          className="px-4 py-3 border-b border-[#F2F3F6] flex items-center gap-2"
        >
          <input
            type="text"
            maxLength={VALIDATION_LIMITS.CATEGORY_NAME_MAX}
            value={inputValue}
            onChange={(e) => setInputValue(e.target.value)}
            placeholder={isIncome ? '新增收入分类' : '新增支出分类'}
            className="flex-1 min-h-[40px] rounded-xl border border-[#E6E8ED] bg-[#FAFBFD] px-3 text-sm text-[#2B2E34] placeholder:text-[#B2B7C2] focus:outline-none focus:border-[#F26C57] focus:bg-white"
          />
          <button
            type="submit"
            disabled={submittingType === type || !inputValue.trim()}
            className={`min-h-[40px] px-3.5 rounded-xl text-white text-xs font-semibold disabled:opacity-40 inline-flex items-center gap-1 whitespace-nowrap shrink-0 cursor-pointer ${
              isIncome ? 'bg-[#2BB69B] hover:bg-[#24A088]' : 'coral-gradient hover:opacity-95'
            }`}
          >
            <Plus className="w-3.5 h-3.5" />
            <span>添加</span>
          </button>
        </form>

        {items.length === 0 ? (
          <div className="px-6 py-8 text-center text-xs text-[#9AA0AC]">暂无分类</div>
        ) : (
          <div className="divide-y divide-[#F4F5F8]">
            {items.map((cat) => {
              const count = categoryStats.get(`${cat.type}:${cat.name}`) ?? 0;
              const isEditing = editingId === cat.id;

              return (
                <div
                  key={cat.id}
                  className="px-4 py-3 min-h-[56px] flex items-center justify-between gap-3 hover:bg-[#FAFBFD]"
                >
                  {isEditing ? (
                    <div className="flex-1 flex items-center gap-2">
                      <input
                        type="text"
                        maxLength={VALIDATION_LIMITS.CATEGORY_NAME_MAX}
                        value={editingName}
                        onChange={(e) => setEditingName(e.target.value)}
                        onKeyDown={(e) => {
                          if (e.key === 'Enter') {
                            e.preventDefault();
                            void handleSaveRename(cat.id);
                          }
                          if (e.key === 'Escape') {
                            setEditingId(null);
                          }
                        }}
                        autoFocus
                        className="flex-1 min-h-[38px] rounded-xl border border-[#F26C57] px-3 text-sm text-[#2B2E34] focus:outline-none"
                      />
                      <button
                        type="button"
                        onClick={() => void handleSaveRename(cat.id)}
                        aria-label="保存名称"
                        className="w-9 h-9 flex items-center justify-center rounded-xl bg-[#2BB69B] text-white cursor-pointer"
                      >
                        <Check className="w-4 h-4" />
                      </button>
                      <button
                        type="button"
                        onClick={() => setEditingId(null)}
                        aria-label="取消"
                        className="w-9 h-9 flex items-center justify-center rounded-xl border border-[#E6E8ED] text-[#6E7582] cursor-pointer"
                      >
                        <X className="w-4 h-4" />
                      </button>
                    </div>
                  ) : (
                    <>
                      <div className="min-w-0 flex items-center gap-3">
                        <CategoryIconBadge name={cat.name} type={type} size="sm" />
                        <div className="min-w-0">
                          <p className="text-sm font-semibold text-[#2B2E34] truncate">
                            {cat.name}
                          </p>
                          <p className="text-[11px] text-[#9AA0AC] font-mono-tabular">
                            累计 {count} 笔
                          </p>
                        </div>
                      </div>

                      <div className="flex items-center gap-1 shrink-0">
                        <button
                          type="button"
                          onClick={() => {
                            setEditingId(cat.id);
                            setEditingName(cat.name);
                          }}
                          aria-label={`重命名 ${cat.name}`}
                          className="w-9 h-9 flex items-center justify-center rounded-xl text-[#A3A9B5] hover:text-[#2B2E34] hover:bg-[#F2F3F6] cursor-pointer"
                        >
                          <Pencil className="w-3.5 h-3.5" />
                        </button>
                        <button
                          type="button"
                          onClick={() => void handleDelete(cat.id)}
                          aria-label={`删除 ${cat.name}`}
                          className="w-9 h-9 flex items-center justify-center rounded-xl text-[#A3A9B5] hover:text-[#D94A38] hover:bg-[#FFF2F0] cursor-pointer"
                        >
                          <Trash2 className="w-3.5 h-3.5" />
                        </button>
                      </div>
                    </>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </section>
    );
  }

  return (
    <div className="max-w-4xl mx-auto space-y-6">
      <div>
        <h2 className="text-lg font-bold text-[#2B2E34]">设置</h2>
        <p className="text-xs text-[#8A9099] mt-0.5">管理账本、通用收支分类与账号选项</p>
      </div>

      {errorMsg && (
        <div className="px-4 py-3 rounded-xl bg-[#FFF2F0] border border-[#FFD6D0] text-xs font-medium text-[#D94A38]">
          {errorMsg}
        </div>
      )}

      {/* Section 1: 账本管理 (Moved from 记账 page) */}
      <section className="rounded-2xl bg-white border border-[#ECEEF2] overflow-hidden shadow-[0_2px_12px_rgba(0,0,0,0.025)]">
        <div className="px-5 py-3.5 border-b border-[#F2F3F6] flex items-center justify-between bg-[#FAFBFD]">
          <div className="flex items-center gap-2">
            <BookOpen className="w-4 h-4 text-[#F26C57]" />
            <h3 className="text-sm font-bold text-[#2B2E34]">账本管理</h3>
          </div>
          <button
            type="button"
            onClick={onOpenNewLedger}
            className="min-h-[32px] px-3 rounded-full coral-gradient text-white text-xs font-semibold inline-flex items-center gap-1 cursor-pointer hover:opacity-95"
          >
            <Plus className="w-3.5 h-3.5" />
            <span>新建账本</span>
          </button>
        </div>

        <div className="divide-y divide-[#F4F5F8]">
          {ledgers.map((ledger) => {
            const count = ledgerTxCounts.get(ledger.id) ?? 0;
            return (
              <button
                key={ledger.id}
                type="button"
                onClick={() => onOpenEditLedger(ledger)}
                className="w-full px-5 py-3.5 flex items-center justify-between gap-3 hover:bg-[#FAFBFD] transition-colors cursor-pointer text-left"
              >
                <div className="min-w-0 flex items-center gap-3">
                  <span
                    className="w-3.5 h-3.5 rounded-full shrink-0"
                    style={{ backgroundColor: ledger.color || '#F26C57' }}
                  />
                  <div className="min-w-0">
                    <p className="text-sm font-semibold text-[#2B2E34] truncate">{ledger.name}</p>
                    <p className="text-[11px] text-[#9AA0AC] truncate mt-0.5">
                      {LEDGER_CURRENCY_SHORT_LABELS[ledger.currency] ?? ledger.currency} · {count} 笔账单
                      {ledger.monthlyBudget > 0
                        ? ` · 月预算 ${formatMoney(ledger.monthlyBudget, ledger.currency === 'DUAL' ? 'CNY' : ledger.currency)}`
                        : ''}
                    </p>
                  </div>
                </div>
                <div className="flex items-center gap-1.5 text-xs font-medium text-[#8A9099] shrink-0">
                  <span>编辑</span>
                  <ChevronRight className="w-4 h-4 text-[#C5CAD3]" />
                </div>
              </button>
            );
          })}
        </div>
      </section>

      {/* Section 2: 收支条目设置 */}
      <div className="space-y-3">
        <div>
          <h3 className="text-sm font-bold text-[#2B2E34]">收支条目</h3>
          <p className="text-xs text-[#8A9099] mt-0.5">所有账本共享同一套收入与支出分类</p>
        </div>

        <div className="grid grid-cols-1 md:grid-cols-2 gap-4 items-start">
          {renderCategoryCard(
            'expense',
            '支出条目',
            groupedCategories.expense,
            newExpenseName,
            setNewExpenseName
          )}
          {renderCategoryCard(
            'income',
            '收入条目',
            groupedCategories.income,
            newIncomeName,
            setNewIncomeName
          )}
        </div>
      </div>

      {/* Section 3: 账号与源码 */}
      <section className="rounded-2xl bg-white border border-[#ECEEF2] overflow-hidden shadow-[0_2px_12px_rgba(0,0,0,0.025)] divide-y divide-[#F4F5F8]">
        <div className="px-5 py-3.5 flex items-center justify-between gap-3">
          <div className="min-w-0">
            <p className="text-sm font-semibold text-[#2B2E34] truncate">
              {userDisplayName || userEmail}
            </p>
            <p className="text-[11px] text-[#9AA0AC] truncate mt-0.5">{userEmail}</p>
          </div>
          <span className="text-[11px] font-medium px-2.5 py-1 rounded-full bg-[#E9F8F5] text-[#1F9B83] shrink-0">
            云端同步
          </span>
        </div>

        <a
          href="/api/flutter/archive.zip"
          download="ledgerflow-flutter-ios.zip"
          className="w-full px-5 py-3.5 flex items-center justify-between gap-3 hover:bg-[#FAFBFD] transition-colors text-sm text-[#2B2E34]"
        >
          <span className="inline-flex items-center gap-2.5 font-medium">
            <Download className="w-4 h-4 text-[#F26C57]" />
            <span>下载 Flutter iOS + FastAPI 源码 (.zip)</span>
          </span>
          <ChevronRight className="w-4 h-4 text-[#C5CAD3]" />
        </a>

        <button
          type="button"
          onClick={onSignOut}
          className="w-full px-5 py-3.5 flex items-center justify-between gap-3 hover:bg-[#FFF6F5] transition-colors text-sm text-[#D94A38] cursor-pointer"
        >
          <span className="inline-flex items-center gap-2.5 font-medium">
            <LogOut className="w-4 h-4" />
            <span>退出登录</span>
          </span>
        </button>
      </section>
    </div>
  );
}
