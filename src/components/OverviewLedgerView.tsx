import { useMemo, useState } from 'react';
import { ChevronDown, Trash2 } from 'lucide-react';
import {
  formatAmountPlain,
  formatMoney,
  type Ledger,
  resolveTxCurrency,
  type Transaction,
} from '../types/ledger';
import { deleteTransaction } from '../lib/firestoreService';
import { CategoryIconBadge, MascotMark } from './CuteIcons';

interface OverviewLedgerViewProps {
  ledgers: Ledger[];
  transactions: Transaction[];
  selectedLedgerId: string;
  onSelectLedger: (id: string) => void;
  onOpenQuickAdd: () => void;
  onOpenEditTx: (tx: Transaction) => void;
  loading: boolean;
}

interface DayGroup {
  dateStr: string;
  label: string;
  items: Transaction[];
  cnyIncome: number;
  cnyExpense: number;
  usdIncome: number;
  usdExpense: number;
}

function getCurrentMonthStr(): string {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`;
}

function formatDayLabel(dateStr: string): string {
  const parts = dateStr.split('-');
  if (parts.length !== 3) return dateStr;
  return `${Number(parts[1])}月${Number(parts[2])}日`;
}

function formatMonthShort(monthStr: string): string {
  const m = Number(monthStr.split('-')[1]);
  return `${m}月`;
}

export function OverviewLedgerView({
  ledgers,
  transactions,
  selectedLedgerId,
  onSelectLedger,
  onOpenQuickAdd,
  onOpenEditTx,
  loading,
}: OverviewLedgerViewProps) {
  const activeMonth = useMemo(() => getCurrentMonthStr(), []);
  const [deletingId, setDeletingId] = useState<string | null>(null);

  const activeLedger =
    ledgers.find((l) => l.id === selectedLedgerId) ?? ledgers[0] ?? null;
  const effectiveLedgerId = activeLedger?.id ?? '';

  const {
    dayGroups,
    cnyIncome,
    cnyExpense,
    usdIncome,
    usdExpense,
    hasUsd,
    totalCount,
  } = useMemo(() => {
    const scoped = transactions
      .filter(
        (tx) =>
          (!effectiveLedgerId || tx.ledgerId === effectiveLedgerId) &&
          tx.occurredAt.startsWith(activeMonth)
      )
      .sort((a, b) =>
        a.occurredAt < b.occurredAt ? 1 : a.occurredAt > b.occurredAt ? -1 : 0
      );

    let cInc = 0;
    let cExp = 0;
    let uInc = 0;
    let uExp = 0;
    let seenUsd = false;
    const groupMap = new Map<string, DayGroup>();

    scoped.forEach((tx) => {
      const cur = resolveTxCurrency(tx, activeLedger);
      if (cur === 'USD') seenUsd = true;

      let group = groupMap.get(tx.occurredAt);
      if (!group) {
        group = {
          dateStr: tx.occurredAt,
          label: formatDayLabel(tx.occurredAt),
          items: [],
          cnyIncome: 0,
          cnyExpense: 0,
          usdIncome: 0,
          usdExpense: 0,
        };
        groupMap.set(tx.occurredAt, group);
      }
      group.items.push(tx);

      if (tx.type === 'income') {
        if (cur === 'USD') {
          uInc += tx.amount;
          group.usdIncome += tx.amount;
        } else {
          cInc += tx.amount;
          group.cnyIncome += tx.amount;
        }
      } else {
        if (cur === 'USD') {
          uExp += tx.amount;
          group.usdExpense += tx.amount;
        } else {
          cExp += tx.amount;
          group.cnyExpense += tx.amount;
        }
      }
    });

    const groups = Array.from(groupMap.values()).sort((a, b) =>
      a.dateStr < b.dateStr ? 1 : a.dateStr > b.dateStr ? -1 : 0
    );

    return {
      dayGroups: groups,
      cnyIncome: cInc,
      cnyExpense: cExp,
      usdIncome: uInc,
      usdExpense: uExp,
      hasUsd: seenUsd || activeLedger?.currency === 'USD',
      totalCount: scoped.length,
    };
  }, [transactions, effectiveLedgerId, activeMonth, activeLedger]);

  async function handleDelete(txId: string) {
    setDeletingId(txId);
    try {
      await deleteTransaction(txId);
    } finally {
      setDeletingId(null);
    }
  }

  const monthShort = formatMonthShort(activeMonth);
  const cnyNet = cnyIncome - cnyExpense;
  const usdNet = usdIncome - usdExpense;

  return (
    <div className="space-y-3">
      {/* Top-Left Ledger Dropdown Switcher */}
      {ledgers.length > 0 && (
        <div className="flex items-center justify-start">
          <div className="relative inline-flex items-center">
            <span
              className="w-2.5 h-2.5 rounded-full pointer-events-none absolute left-3"
              style={{ backgroundColor: activeLedger?.color || '#F26C57' }}
            />
            <select
              aria-label="切换账本"
              value={effectiveLedgerId}
              onChange={(e) => onSelectLedger(e.target.value)}
              className="appearance-none h-9 pl-7 pr-8 rounded-full bg-[#F5F6F8] hover:bg-[#ECEEF2] border border-[#E6E8ED] text-xs sm:text-sm font-semibold text-[#2B2E34] focus:outline-none focus:border-[#F26C57] cursor-pointer transition-colors"
            >
              {ledgers.map((ledger) => (
                <option key={ledger.id} value={ledger.id}>
                  {ledger.name}
                  {ledger.currency === 'DUAL' ? ' (双币)' : ''}
                </option>
              ))}
            </select>
            <ChevronDown className="w-4 h-4 text-[#6E7582] pointer-events-none absolute right-2.5" />
          </div>
        </div>
      )}

      {/* Main Clean White Timeline Surface (Matches Screenshot 1) */}
      <div className="bg-white rounded-3xl overflow-hidden flex flex-col min-h-[540px]">
        {/* Top Balance Strip */}
        <div className="py-2.5 text-center border-b border-[#F4F5F7] text-xs sm:text-sm font-semibold text-[#2BB69B] font-mono-tabular flex flex-wrap items-center justify-center gap-x-4 gap-y-0.5">
          <span>
            {monthShort}结余 {cnyNet < 0 ? '-' : ''}
            {formatAmountPlain(Math.abs(cnyNet), 'CNY')}
          </span>
          {hasUsd && (
            <span className="text-[#4B8DF8]">
              美元结余 {formatMoney(usdNet, 'USD')}
            </span>
          )}
        </div>

        {/* Hero Summary Row with Circular「记一笔」Button */}
        <div className="relative px-4 sm:px-10 pt-5 pb-3">
          <div className="grid grid-cols-[1fr_auto_1fr] items-center gap-3 sm:gap-8">
            {/* Left: 当月收入 */}
            <div className="text-center min-w-0">
              <p className="text-xs font-medium text-[#F26C57]">{monthShort}收入</p>
              <p className="mt-1 text-xl sm:text-2xl font-mono-tabular font-bold text-[#F26C57] truncate">
                {formatAmountPlain(cnyIncome, 'CNY')}
              </p>
              {hasUsd && (
                <p className="text-[11px] font-mono-tabular font-semibold text-[#4B8DF8] truncate">
                  {formatMoney(usdIncome, 'USD')}
                </p>
              )}
            </div>

            {/* Center: Circular Target Pin「记一笔」Button */}
            <button
              type="button"
              onClick={onOpenQuickAdd}
              className="relative z-10 w-[88px] h-[88px] sm:w-[96px] sm:h-[96px] rounded-full bg-white border-[2px] border-[#F26C57] hover:bg-[#FFF8F6] active:scale-95 transition-all shadow-[0_6px_24px_rgba(242,108,87,0.14)] flex flex-col items-center justify-center gap-1 cursor-pointer shrink-0"
            >
              <MascotMark className="w-12 h-12 ring-2 ring-[#FFF1EE]" />
              <span className="text-[11px] font-bold text-[#D86A5A] tracking-wide">
                记一笔
              </span>
            </button>

            {/* Right: 当月支出 */}
            <div className="text-center min-w-0">
              <p className="text-xs font-medium text-[#2BB69B]">{monthShort}支出</p>
              <p className="mt-1 text-xl sm:text-2xl font-mono-tabular font-bold text-[#2BB69B] truncate">
                {formatAmountPlain(cnyExpense, 'CNY')}
              </p>
              {hasUsd && (
                <p className="text-[11px] font-mono-tabular font-semibold text-[#4B8DF8] truncate">
                  {formatMoney(usdExpense, 'USD')}
                </p>
              )}
            </div>
          </div>
          {/* Vertical hairline stem connecting circle straight to timeline */}
          <div className="pointer-events-none absolute left-1/2 -translate-x-1/2 bottom-0 h-3 w-px bg-[#D7DBE0]" />
        </div>

        {/* Continuous Center Vertical Timeline */}
        <div className="relative flex-1 px-2 sm:px-6 pb-12">
          <div className="pointer-events-none absolute left-1/2 -translate-x-1/2 top-0 bottom-0 w-px bg-[#D7DBE0]" />

          {loading ? (
            <div className="py-12 space-y-6">
              {[1, 2, 3].map((row) => (
                <div
                  key={row}
                  className="grid grid-cols-[1fr_44px_1fr] items-center animate-pulse"
                >
                  <div />
                  <div className="w-9 h-9 rounded-full bg-[#F1F3F6] mx-auto relative z-10" />
                  <div className="h-4 w-24 bg-[#F1F3F6] rounded ml-3" />
                </div>
              ))}
            </div>
          ) : totalCount === 0 ? (
            <div className="relative z-10 py-16 flex flex-col items-center justify-center text-center">
              <div className="bg-white px-6 py-4 rounded-2xl space-y-1.5">
                <p className="text-sm font-semibold text-[#5A606B]">
                  当月还没有记账记录
                </p>
                <p className="text-xs text-[#9AA1AC]">
                  点击上方圆形「记一笔」按钮开始记录
                </p>
              </div>
            </div>
          ) : (
            <div className="pt-2 space-y-6">
              {dayGroups.map((group) => {
                const dayCnyNet = group.cnyIncome - group.cnyExpense;
                const dayUsdNet = group.usdIncome - group.usdExpense;
                const hasCny = group.cnyIncome > 0 || group.cnyExpense > 0;
                const hasGroupUsd = group.usdIncome > 0 || group.usdExpense > 0;
                const isNetPositive = dayCnyNet > 0;

                return (
                  <div key={group.dateStr} className="space-y-3.5">
                    {/* Daily Date Divider Node on Center Line */}
                    <div className="grid grid-cols-[1fr_24px_1fr] items-center pt-2 pb-0.5">
                      <div className="text-right pr-3 text-xs font-medium text-[#9AA1AC] font-mono-tabular">
                        {isNetPositive ? (
                          <span>
                            {hasCny && `+${formatAmountPlain(Math.abs(dayCnyNet), 'CNY')}`}
                            {hasGroupUsd && (
                              <span className="ml-1.5 text-[#4B8DF8]">
                                {dayUsdNet >= 0 ? '+' : '-'}
                                {formatMoney(Math.abs(dayUsdNet), 'USD')}
                              </span>
                            )}
                          </span>
                        ) : (
                          group.label
                        )}
                      </div>
                      <div className="flex justify-center">
                        <span className="relative z-10 w-2 h-2 rounded-full bg-[#C6CBD2] ring-4 ring-white" />
                      </div>
                      <div className="text-left pl-3 text-xs font-medium text-[#9AA1AC] font-mono-tabular">
                        {isNetPositive ? (
                          group.label
                        ) : (
                          <span>
                            {hasCny && `-${formatAmountPlain(Math.abs(dayCnyNet), 'CNY')}`}
                            {hasGroupUsd && (
                              <span className="ml-1.5 text-[#4B8DF8]">
                                {dayUsdNet >= 0 ? '+' : '-'}
                                {formatMoney(Math.abs(dayUsdNet), 'USD')}
                              </span>
                            )}
                          </span>
                        )}
                      </div>
                    </div>

                    {/* Transactions for this Day */}
                    <div className="space-y-3.5">
                      {group.items.map((tx) => {
                        const isIncome = tx.type === 'income';
                        const cur = resolveTxCurrency(tx, activeLedger);
                        const isUsd = cur === 'USD';

                        const txContent = (
                          <div
                            onClick={() => onOpenEditTx(tx)}
                            className={`group inline-flex items-center gap-1.5 max-w-full rounded-xl px-1.5 py-1 hover:bg-[#F7F8FA] transition-colors cursor-pointer ${
                              isIncome ? 'flex-row-reverse' : 'flex-row'
                            }`}
                          >
                            <div className={`min-w-0 ${isIncome ? 'text-right' : 'text-left'}`}>
                              <p
                                className={`flex items-baseline gap-1.5 flex-wrap ${
                                  isIncome ? 'justify-end' : 'justify-start'
                                }`}
                              >
                                <span className="text-sm font-medium text-[#2B2E34] truncate">
                                  {tx.categoryName}
                                </span>
                                <span
                                  className={`text-sm font-mono-tabular font-semibold ${
                                    isUsd ? 'text-[#4B8DF8]' : 'text-[#2B2E34]'
                                  }`}
                                >
                                  {isUsd ? formatMoney(tx.amount, 'USD') : formatAmountPlain(tx.amount, 'CNY')}
                                </span>
                              </p>
                              {tx.note && (
                                <p className="text-[11px] text-[#9AA1AC] mt-0.5 truncate max-w-[140px] sm:max-w-[220px]">
                                  {tx.note}
                                </p>
                              )}
                            </div>

                            <button
                              type="button"
                              disabled={deletingId === tx.id}
                              onClick={(e) => {
                                e.stopPropagation();
                                void handleDelete(tx.id);
                              }}
                              aria-label="删除"
                              className="w-7 h-7 rounded-lg flex items-center justify-center text-[#C4C9D2] opacity-70 sm:opacity-0 sm:group-hover:opacity-100 hover:text-[#E05252] hover:bg-[#FFF2F0] disabled:opacity-40 cursor-pointer shrink-0 transition-all"
                            >
                              <Trash2 className="w-3.5 h-3.5" />
                            </button>
                          </div>
                        );

                        return (
                          <div
                            key={tx.id}
                            className="grid grid-cols-[1fr_44px_1fr] items-center min-h-[44px]"
                          >
                            <div className="pr-2 sm:pr-3 flex justify-end min-w-0">
                              {isIncome ? txContent : null}
                            </div>

                            <div className="flex justify-center">
                              <button
                                type="button"
                                onClick={() => onOpenEditTx(tx)}
                                title={tx.categoryName}
                                className="relative z-10 rounded-full ring-4 ring-white bg-white hover:scale-105 active:scale-95 transition-transform cursor-pointer"
                              >
                                <CategoryIconBadge name={tx.categoryName} type={tx.type} size="sm" />
                              </button>
                            </div>

                            <div className="pl-2 sm:pl-3 flex justify-start min-w-0">
                              {!isIncome ? txContent : null}
                            </div>
                          </div>
                        );
                      })}
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
