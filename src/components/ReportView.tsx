import { useMemo, useState } from 'react';
import {
  Bar,
  BarChart,
  CartesianGrid,
  Line,
  LineChart,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';
import { BarChart3, ChevronDown, ChevronLeft, ChevronRight, Sparkles, TrendingUp } from 'lucide-react';
import {
  formatAmountPlain,
  formatMoney,
  type Ledger,
  resolveTxCurrency,
  type Transaction,
} from '../types/ledger';
import { CategoryIconBadge } from './CuteIcons';

interface ReportViewProps {
  ledgers: Ledger[];
  transactions: Transaction[];
  selectedLedgerId: string;
  onSelectLedger: (id: string) => void;
  onOpenQuickAdd: () => void;
}

type PeriodMode = 'week' | 'month' | 'year' | 'all';
type CurrencyViewMode = 'both' | 'CNY' | 'USD';
type FocusMetric = 'expense' | 'income' | 'net';
type ChartType = 'line' | 'bar';

interface CombinedRow {
  key: string;
  label: string;
  cnyIncome: number;
  cnyExpense: number;
  cnyNet: number;
  usdIncome: number;
  usdExpense: number;
  usdNet: number;
  cnyMetric: number;
  usdMetric: number;
  items: Transaction[];
}

interface InsightResult {
  summary: string;
  highlights: string[];
  suggestion: string;
}

function getCurrentMonthOffset(offset: number) {
  const now = new Date();
  const d = new Date(now.getFullYear(), now.getMonth() + offset, 1);
  return {
    year: d.getFullYear(),
    month: d.getMonth() + 1,
    key: `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`,
    label: `${d.getFullYear()}年${d.getMonth() + 1}月`,
  };
}

function getWeekBounds(offset: number) {
  const now = new Date();
  const day = now.getDay() || 7;
  const monday = new Date(now);
  monday.setDate(now.getDate() - day + 1 + offset * 7);
  const sunday = new Date(monday);
  sunday.setDate(monday.getDate() + 6);
  const fmt = (d: Date) =>
    `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  return {
    startStr: fmt(monday),
    endStr: fmt(sunday),
    label: `${monday.getMonth() + 1}.${monday.getDate()} - ${sunday.getMonth() + 1}.${sunday.getDate()}`,
    start: monday,
  };
}

function round2(n: number): number {
  return Math.round(n * 100) / 100;
}

export function ReportView({
  ledgers,
  transactions,
  selectedLedgerId,
  onSelectLedger,
  onOpenQuickAdd,
}: ReportViewProps) {
  const [periodMode, setPeriodMode] = useState<PeriodMode>('year');
  const [periodOffset, setPeriodOffset] = useState(0);
  const [currencyView, setCurrencyView] = useState<CurrencyViewMode>('both');
  const [focusMetric, setFocusMetric] = useState<FocusMetric>('expense');
  const [chartType, setChartType] = useState<ChartType>('line');
  const [expandedRow, setExpandedRow] = useState<string | null>(null);
  const [insight, setInsight] = useState<InsightResult | null>(null);
  const [insightLoading, setInsightLoading] = useState(false);
  const [insightError, setInsightError] = useState<string | null>(null);

  const ledgerMap = useMemo(() => {
    const map = new Map<string, Ledger>();
    ledgers.forEach((l) => map.set(l.id, l));
    return map;
  }, [ledgers]);

  const activeLedger =
    selectedLedgerId === 'all' ? null : ledgers.find((l) => l.id === selectedLedgerId) ?? null;

  const targetYear = new Date().getFullYear() + periodOffset;
  const monthInfo = getCurrentMonthOffset(periodOffset);
  const weekInfo = getWeekBounds(periodOffset);

  const periodLabel =
    periodMode === 'year'
      ? `${targetYear}年`
      : periodMode === 'month'
        ? monthInfo.label
        : periodMode === 'week'
          ? weekInfo.label
          : '全部年份';

  const showCny = currencyView === 'both' || currencyView === 'CNY';
  const showUsd = currencyView === 'both' || currencyView === 'USD';

  const ledgerTx = useMemo(() => {
    return transactions.filter((tx) => {
      if (selectedLedgerId !== 'all' && tx.ledgerId !== selectedLedgerId) return false;
      const cur = resolveTxCurrency(tx, ledgerMap.get(tx.ledgerId));
      const isUsd = cur === 'USD';
      if (currencyView === 'CNY') return !isUsd;
      if (currencyView === 'USD') return isUsd;
      return true;
    });
  }, [transactions, selectedLedgerId, ledgerMap, currencyView]);

  const { scopedTx, rows, avgLabel, totals } = useMemo(() => {
    const rowList: CombinedRow[] = [];
    let filtered: Transaction[] = [];
    let avgName = '月均';

    const buildRow = (key: string, label: string, items: Transaction[]): CombinedRow => {
      let cInc = 0;
      let cExp = 0;
      let uInc = 0;
      let uExp = 0;
      items.forEach((tx) => {
        const cur = resolveTxCurrency(tx, ledgerMap.get(tx.ledgerId));
        const isUsd = cur === 'USD';
        if (tx.type === 'income') {
          if (isUsd) uInc += tx.amount;
          else cInc += tx.amount;
        } else if (isUsd) {
          uExp += tx.amount;
        } else {
          cExp += tx.amount;
        }
      });
      cInc = round2(cInc);
      cExp = round2(cExp);
      uInc = round2(uInc);
      uExp = round2(uExp);
      const cNet = round2(cInc - cExp);
      const uNet = round2(uInc - uExp);
      return {
        key,
        label,
        cnyIncome: cInc,
        cnyExpense: cExp,
        cnyNet: cNet,
        usdIncome: uInc,
        usdExpense: uExp,
        usdNet: uNet,
        cnyMetric: focusMetric === 'expense' ? cExp : focusMetric === 'income' ? cInc : cNet,
        usdMetric: focusMetric === 'expense' ? uExp : focusMetric === 'income' ? uInc : uNet,
        items,
      };
    };

    if (periodMode === 'year') {
      avgName = '月均';
      filtered = ledgerTx.filter((tx) => tx.occurredAt.startsWith(String(targetYear)));
      for (let m = 1; m <= 12; m += 1) {
        const key = `${targetYear}-${String(m).padStart(2, '0')}`;
        const items = filtered.filter((tx) => tx.occurredAt.startsWith(key));
        rowList.push(buildRow(key, `${m}月`, items));
      }
    } else if (periodMode === 'month') {
      avgName = '日均';
      filtered = ledgerTx.filter((tx) => tx.occurredAt.startsWith(monthInfo.key));
      const daysInMonth = new Date(monthInfo.year, monthInfo.month, 0).getDate();
      for (let d = 1; d <= daysInMonth; d += 1) {
        const key = `${monthInfo.key}-${String(d).padStart(2, '0')}`;
        const items = filtered.filter((tx) => tx.occurredAt === key);
        rowList.push(buildRow(key, `${d}日`, items));
      }
    } else if (periodMode === 'week') {
      avgName = '日均';
      filtered = ledgerTx.filter(
        (tx) => tx.occurredAt >= weekInfo.startStr && tx.occurredAt <= weekInfo.endStr
      );
      const dayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
      for (let i = 0; i < 7; i += 1) {
        const dt = new Date(weekInfo.start);
        dt.setDate(dt.getDate() + i);
        const key = `${dt.getFullYear()}-${String(dt.getMonth() + 1).padStart(2, '0')}-${String(dt.getDate()).padStart(2, '0')}`;
        const items = filtered.filter((tx) => tx.occurredAt === key);
        rowList.push(buildRow(key, dayNames[i], items));
      }
    } else {
      avgName = '年均';
      filtered = ledgerTx;
      const years = new Set<string>([String(new Date().getFullYear())]);
      filtered.forEach((tx) => years.add(tx.occurredAt.slice(0, 4)));
      Array.from(years)
        .sort()
        .forEach((yr) => {
          const items = filtered.filter((tx) => tx.occurredAt.startsWith(yr));
          rowList.push(buildRow(yr, `${yr}年`, items));
        });
    }

    const total = rowList.reduce(
      (acc, r) => ({
        cnyIncome: round2(acc.cnyIncome + r.cnyIncome),
        cnyExpense: round2(acc.cnyExpense + r.cnyExpense),
        cnyNet: round2(acc.cnyNet + r.cnyNet),
        usdIncome: round2(acc.usdIncome + r.usdIncome),
        usdExpense: round2(acc.usdExpense + r.usdExpense),
        usdNet: round2(acc.usdNet + r.usdNet),
      }),
      { cnyIncome: 0, cnyExpense: 0, cnyNet: 0, usdIncome: 0, usdExpense: 0, usdNet: 0 }
    );

    return { scopedTx: filtered, rows: rowList, avgLabel: avgName, totals: total };
  }, [
    ledgerTx,
    ledgerMap,
    periodMode,
    targetYear,
    monthInfo.key,
    monthInfo.year,
    monthInfo.month,
    weekInfo.startStr,
    weekInfo.endStr,
    weekInfo.start,
    focusMetric,
  ]);

  const hasCnyData = totals.cnyIncome > 0 || totals.cnyExpense > 0;
  const hasUsdData = totals.usdIncome > 0 || totals.usdExpense > 0;
  const divisor = Math.max(1, rows.length);

  const avg = {
    cnyIncome: totals.cnyIncome / divisor,
    cnyExpense: totals.cnyExpense / divisor,
    cnyNet: totals.cnyNet / divisor,
    usdIncome: totals.usdIncome / divisor,
    usdExpense: totals.usdExpense / divisor,
    usdNet: totals.usdNet / divisor,
  };

  const cnyColor =
    focusMetric === 'expense' ? '#2BB69B' : focusMetric === 'income' ? '#F26C57' : '#6366F1';
  const usdColor = '#4B8DF8';
  const focusLabel =
    focusMetric === 'expense' ? '支出' : focusMetric === 'income' ? '收入' : '结余';

  const avgCnyFocus =
    focusMetric === 'expense' ? avg.cnyExpense : focusMetric === 'income' ? avg.cnyIncome : avg.cnyNet;
  const avgUsdFocus =
    focusMetric === 'expense' ? avg.usdExpense : focusMetric === 'income' ? avg.usdIncome : avg.usdNet;

  const tableRows = useMemo(() => {
    return [...rows]
      .reverse()
      .filter((r) => periodMode === 'year' || periodMode === 'all' || r.items.length > 0);
  }, [rows, periodMode]);

  const showDualAxis = currencyView === 'both' && hasCnyData && hasUsdData;

  async function handleGenerateInsight() {
    setInsightLoading(true);
    setInsightError(null);
    try {
      const targetCur = currencyView === 'USD' ? 'USD' : 'CNY';
      const relevantTx = scopedTx.filter((tx) => {
        const cur = resolveTxCurrency(tx, ledgerMap.get(tx.ledgerId));
        return targetCur === 'USD' ? cur === 'USD' : cur !== 'USD';
      });
      const topExpMap = new Map<string, number>();
      const topIncMap = new Map<string, number>();
      relevantTx.forEach((tx) => {
        const m = tx.type === 'expense' ? topExpMap : topIncMap;
        m.set(tx.categoryName, (m.get(tx.categoryName) ?? 0) + tx.amount);
      });
      const resp = await fetch('/api/gemini/report-insight', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          ledgerName: activeLedger ? activeLedger.name : '全部账本',
          currency: targetCur,
          periodLabel,
          totalIncome: targetCur === 'USD' ? totals.usdIncome : totals.cnyIncome,
          totalExpense: targetCur === 'USD' ? totals.usdExpense : totals.cnyExpense,
          netBalance: targetCur === 'USD' ? totals.usdNet : totals.cnyNet,
          topExpenseCategories: Array.from(topExpMap.entries())
            .sort((a, b) => b[1] - a[1])
            .slice(0, 6)
            .map(([name, total]) => ({ name, total })),
          topIncomeCategories: Array.from(topIncMap.entries())
            .sort((a, b) => b[1] - a[1])
            .slice(0, 6)
            .map(([name, total]) => ({ name, total })),
          trendSeries: rows.slice(-12).map((r) => ({
            label: r.label,
            income: targetCur === 'USD' ? r.usdIncome : r.cnyIncome,
            expense: targetCur === 'USD' ? r.usdExpense : r.cnyExpense,
            net: targetCur === 'USD' ? r.usdNet : r.cnyNet,
          })),
        }),
      });
      const data = await resp.json();
      if (!resp.ok || !data.ok) throw new Error(data.error || '生成趋势洞察失败');
      setInsight(data.insight as InsightResult);
    } catch (err) {
      setInsightError(err instanceof Error ? err.message : '生成洞察失败');
    } finally {
      setInsightLoading(false);
    }
  }

  function renderDualCell(
    cnyVal: number,
    usdVal: number,
    cnyClass: string,
    showSigned = false
  ) {
    const fmtCny = `${showSigned && cnyVal < 0 ? '-' : ''}${formatAmountPlain(Math.abs(cnyVal), 'CNY')}`;
    const fmtUsd = `${showSigned && usdVal < 0 ? '-' : ''}${formatMoney(Math.abs(usdVal), 'USD')}`;

    if (currencyView === 'CNY') {
      return <span className={cnyClass}>{fmtCny}</span>;
    }
    if (currencyView === 'USD') {
      return <span className="text-[#4B8DF8]">{fmtUsd}</span>;
    }
    // Dual mode inside ONE single cell
    return (
      <div className="flex flex-col items-end leading-tight gap-0.5">
        <span className={cnyClass}>{fmtCny}</span>
        {(hasUsdData || usdVal !== 0) && (
          <span className="text-[11px] font-medium text-[#4B8DF8]">{fmtUsd}</span>
        )}
      </div>
    );
  }

  return (
    <div className="space-y-5">
      {/* Top Centered Period Switcher Pill Bar: 周 | 月 | 年 | 总 */}
      <div className="flex justify-center">
        <div className="inline-flex items-center p-1 rounded-xl bg-[#F0F1F4]">
          {(
            [
              { id: 'week', label: '周' },
              { id: 'month', label: '月' },
              { id: 'year', label: '年' },
              { id: 'all', label: '总' },
            ] as const
          ).map((item) => {
            const active = periodMode === item.id;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => {
                  setPeriodMode(item.id);
                  setPeriodOffset(0);
                  setExpandedRow(null);
                }}
                className={`px-6 py-1.5 rounded-lg text-xs sm:text-sm font-semibold transition-all cursor-pointer whitespace-nowrap ${
                  active ? 'coral-gradient text-white shadow-xs' : 'text-[#5A606B] hover:text-[#2B2E34]'
                }`}
              >
                {item.label}
              </button>
            );
          })}
        </div>
      </div>

      {/* Sub-toolbar: Ledger Scope | < 2026年 > | Currency Filter */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <select
          aria-label="筛选账本"
          value={selectedLedgerId}
          onChange={(e) => {
            onSelectLedger(e.target.value);
            setExpandedRow(null);
          }}
          className="h-9 px-3 rounded-full bg-[#F5F6F8] text-xs font-semibold text-[#2B2E34] focus:outline-none cursor-pointer"
        >
          <option value="all">全部账本</option>
          {ledgers.map((l) => (
            <option key={l.id} value={l.id}>
              {l.name}
            </option>
          ))}
        </select>

        {periodMode !== 'all' ? (
          <div className="inline-flex items-center gap-2 text-sm font-bold text-[#2B2E34] font-mono-tabular">
            <button
              type="button"
              onClick={() => {
                setPeriodOffset((o) => o - 1);
                setExpandedRow(null);
              }}
              aria-label="上一周期"
              className="w-7 h-7 rounded-full flex items-center justify-center text-[#F26C57] hover:bg-[#FFF2F0] cursor-pointer"
            >
              <ChevronLeft className="w-4 h-4" />
            </button>
            <span className="min-w-[72px] text-center whitespace-nowrap">{periodLabel}</span>
            <button
              type="button"
              onClick={() => {
                setPeriodOffset((o) => o + 1);
                setExpandedRow(null);
              }}
              aria-label="下一周期"
              className="w-7 h-7 rounded-full flex items-center justify-center text-[#F26C57] hover:bg-[#FFF2F0] cursor-pointer"
            >
              <ChevronRight className="w-4 h-4" />
            </button>
          </div>
        ) : (
          <span className="text-sm font-bold text-[#2B2E34]">全部历史统计</span>
        )}

        <div className="inline-flex items-center p-0.5 rounded-full bg-[#F0F1F4]">
          {(
            [
              { id: 'both', label: '双币' },
              { id: 'CNY', label: '¥' },
              { id: 'USD', label: '$' },
            ] as const
          ).map((mode) => (
            <button
              key={mode.id}
              type="button"
              onClick={() => setCurrencyView(mode.id)}
              className={`px-3 py-1 rounded-full text-xs font-bold transition-colors cursor-pointer whitespace-nowrap ${
                currencyView === mode.id
                  ? 'bg-white text-[#2B2E34] shadow-xs'
                  : 'text-[#8E95A0] hover:text-[#2B2E34]'
              }`}
            >
              {mode.label}
            </button>
          ))}
        </div>
      </div>

      {/* Meta strip + AI Insight button */}
      <div className="flex items-center justify-between px-1">
        <div className="flex items-center gap-2 flex-wrap">
          {currencyView === 'both' ? (
            <>
              <span className="px-2.5 py-0.5 rounded-full text-xs font-semibold bg-[#FFF0EC] text-[#F26C57]">
                ¥ 人民币
              </span>
              <span className="px-2.5 py-0.5 rounded-full text-xs font-semibold bg-[#EAF2FF] text-[#3B6FD8]">
                $ 美元
              </span>
            </>
          ) : (
            <span
              className={`px-2.5 py-0.5 rounded-full text-xs font-bold ${
                currencyView === 'USD'
                  ? 'bg-[#EAF2FF] text-[#3B6FD8]'
                  : 'bg-[#FFF0EC] text-[#F26C57]'
              }`}
            >
              {currencyView === 'USD' ? '$ 美元 USD' : '¥ 人民币 CNY'}
            </span>
          )}
          <span className="text-xs text-[#8E95A0]">共 {scopedTx.length} 笔</span>
        </div>

        <button
          type="button"
          onClick={handleGenerateInsight}
          disabled={insightLoading || scopedTx.length === 0}
          className="px-3 py-1.5 rounded-full bg-[#F5F6F8] hover:bg-[#EAECEF] text-xs font-semibold text-[#5A606B] inline-flex items-center gap-1 disabled:opacity-40 cursor-pointer"
        >
          <Sparkles className="w-3.5 h-3.5 text-[#F26C57]" />
          <span>{insightLoading ? '分析中...' : 'AI 洞察'}</span>
        </button>
      </div>

      {/* ONE Unified 3-Column Summary Card */}
      <div className="bg-white border border-[#F0F1F4] rounded-2xl shadow-[0_2px_12px_rgba(0,0,0,0.03)] grid grid-cols-3 divide-x divide-[#F3F4F6] overflow-hidden">
        {(
          [
            {
              id: 'expense',
              label: '支出',
              cny: totals.cnyExpense,
              usd: totals.usdExpense,
              activeText: 'text-[#2BB69B]',
              triColor: '#2BB69B',
            },
            {
              id: 'income',
              label: '收入',
              cny: totals.cnyIncome,
              usd: totals.usdIncome,
              activeText: 'text-[#F26C57]',
              triColor: '#F26C57',
            },
            {
              id: 'net',
              label: '结余',
              cny: totals.cnyNet,
              usd: totals.usdNet,
              activeText: 'text-[#6366F1]',
              triColor: '#6366F1',
            },
          ] as const
        ).map((cell) => {
          const active = focusMetric === cell.id;
          const signed = cell.id === 'net';
          return (
            <button
              key={cell.id}
              type="button"
              onClick={() => setFocusMetric(cell.id)}
              className={`relative py-4 px-2 text-center transition-colors cursor-pointer ${
                active ? 'bg-[#F3FBF9]/70' : 'hover:bg-[#FAFAFB]'
              }`}
            >
              <p className={`text-xs font-semibold ${active ? cell.activeText : 'text-[#8E95A0]'}`}>
                {cell.label}
              </p>

              {showCny && (
                <p
                  className={`mt-1 text-base sm:text-xl font-mono-tabular font-bold truncate ${
                    active ? cell.activeText : 'text-[#2B2E34]'
                  }`}
                >
                  {signed && cell.cny < 0 ? '-' : ''}
                  {formatAmountPlain(Math.abs(cell.cny), 'CNY')}
                </p>
              )}

              {showUsd && (currencyView === 'USD' || hasUsdData || cell.usd !== 0) && (
                <p
                  className={`font-mono-tabular font-bold truncate ${
                    currencyView === 'USD'
                      ? 'mt-1 text-base sm:text-xl text-[#4B8DF8]'
                      : 'mt-0.5 text-xs text-[#4B8DF8]'
                  }`}
                >
                  {signed && cell.usd < 0 ? '-' : ''}
                  {formatMoney(Math.abs(cell.usd), 'USD')}
                </p>
              )}

              {active && (
                <span
                  className="absolute bottom-1 left-1/2 -translate-x-1/2 w-0 h-0 border-l-[5px] border-r-[5px] border-t-[6px] border-l-transparent border-r-transparent"
                  style={{ borderTopColor: cell.triColor }}
                />
              )}
            </button>
          );
        })}
      </div>

      {insightError && (
        <div className="p-3 rounded-xl bg-[#FFF2F0] text-xs text-[#D94A38]">{insightError}</div>
      )}

      {insight && (
        <div className="p-4 rounded-2xl bg-[#FFF9F2] border border-[#F6DFB8] space-y-2">
          <div className="flex items-center justify-between">
            <h3 className="text-xs font-bold text-[#2B2E34]">
              智能分析简报
            </h3>
            <button
              type="button"
              onClick={() => setInsight(null)}
              className="text-xs text-[#8E95A0] hover:text-[#2B2E34] cursor-pointer"
            >
              收起
            </button>
          </div>
          <p className="text-xs sm:text-sm text-[#2B2E34] leading-relaxed">{insight.summary}</p>
          <ul className="space-y-1 text-xs text-[#6E7480] list-disc pl-4">
            {insight.highlights.map((h, i) => (
              <li key={i}>{h}</li>
            ))}
          </ul>
          <p className="text-xs font-semibold text-[#2B2E34]">建议：{insight.suggestion}</p>
        </div>
      )}

      {/* ONE Unified 趋势统计 Chart Card (CNY + USD plotted together when 双币) */}
      <section className="bg-white border border-[#F0F1F4] rounded-2xl shadow-[0_2px_12px_rgba(0,0,0,0.03)] p-4 sm:p-5 space-y-3">
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-3 flex-wrap">
            <h3 className="text-base font-bold text-[#2B2E34]">趋势统计</h3>
            {currencyView === 'both' && (
              <div className="inline-flex items-center gap-3 text-[11px] font-semibold text-[#6E7582]">
                <span className="inline-flex items-center gap-1">
                  <span className="w-2.5 h-2.5 rounded-full" style={{ backgroundColor: cnyColor }} />
                  人民币 ¥
                </span>
                <span className="inline-flex items-center gap-1">
                  <span className="w-2.5 h-2.5 rounded-full bg-[#4B8DF8]" />
                  美元 $
                </span>
              </div>
            )}
          </div>
          <div className="inline-flex items-center p-0.5 rounded-full bg-[#F2F3F6]">
            <button
              type="button"
              onClick={() => setChartType('line')}
              aria-label="折线图"
              className={`px-3 py-1 rounded-full transition-colors cursor-pointer ${
                chartType === 'line' ? 'coral-gradient text-white shadow-xs' : 'text-[#8E95A0]'
              }`}
            >
              <TrendingUp className="w-4 h-4" />
            </button>
            <button
              type="button"
              onClick={() => setChartType('bar')}
              aria-label="柱状图"
              className={`px-3 py-1 rounded-full transition-colors cursor-pointer ${
                chartType === 'bar' ? 'coral-gradient text-white shadow-xs' : 'text-[#8E95A0]'
              }`}
            >
              <BarChart3 className="w-4 h-4" />
            </button>
          </div>
        </div>

        {scopedTx.length === 0 ? (
          <div className="py-10 text-center space-y-2.5">
            <p className="text-xs text-[#9AA1AC]">该周期暂无记账记录</p>
            <button
              type="button"
              onClick={onOpenQuickAdd}
              className="px-4 py-1.5 rounded-full coral-gradient text-white text-xs font-bold cursor-pointer"
            >
              去记一笔
            </button>
          </div>
        ) : (
          <>
            <div className="h-[240px] w-full">
              <ResponsiveContainer width="100%" height="100%">
                {chartType === 'line' ? (
                  <LineChart data={rows} margin={{ top: 10, right: 12, left: 0, bottom: 0 }}>
                    <CartesianGrid strokeDasharray="4 4" stroke="#ECEEF2" vertical={false} />
                    <XAxis
                      dataKey="label"
                      tick={{ fontSize: 11, fill: '#8E95A0' }}
                      axisLine={false}
                      tickLine={false}
                    />
                    <YAxis
                      yAxisId="cny"
                      tick={{ fontSize: 11, fill: '#8E95A0' }}
                      axisLine={false}
                      tickLine={false}
                      width={48}
                      hide={currencyView === 'USD'}
                    />
                    {showUsd && (showDualAxis || currencyView === 'USD') && (
                      <YAxis
                        yAxisId="usd"
                        orientation={showDualAxis ? 'right' : 'left'}
                        tick={{ fontSize: 11, fill: '#4B8DF8' }}
                        axisLine={false}
                        tickLine={false}
                        width={46}
                      />
                    )}
                    <Tooltip
                      contentStyle={{
                        borderRadius: '12px',
                        border: '1px solid #ECEEF2',
                        fontSize: '12px',
                      }}
                      formatter={(val: unknown, name: string | number | undefined) => {
                        if (name === 'usdMetric') {
                          return [formatMoney(Number(val) || 0, 'USD'), `美元${focusLabel}`];
                        }
                        return [formatMoney(Number(val) || 0, 'CNY'), `人民币${focusLabel}`];
                      }}
                    />
                    {showCny && (
                      <Line
                        yAxisId="cny"
                        type="monotone"
                        dataKey="cnyMetric"
                        name="cnyMetric"
                        stroke={cnyColor}
                        strokeWidth={2.4}
                        dot={false}
                        activeDot={{ r: 5, fill: cnyColor }}
                      />
                    )}
                    {showUsd && (currencyView === 'USD' || hasUsdData) && (
                      <Line
                        yAxisId={showDualAxis || currencyView === 'USD' ? 'usd' : 'cny'}
                        type="monotone"
                        dataKey="usdMetric"
                        name="usdMetric"
                        stroke={usdColor}
                        strokeWidth={2.2}
                        strokeDasharray={currencyView === 'both' ? '5 3' : undefined}
                        dot={false}
                        activeDot={{ r: 5, fill: usdColor }}
                      />
                    )}
                  </LineChart>
                ) : (
                  <BarChart data={rows} margin={{ top: 10, right: 12, left: 0, bottom: 0 }}>
                    <CartesianGrid strokeDasharray="4 4" stroke="#ECEEF2" vertical={false} />
                    <XAxis
                      dataKey="label"
                      tick={{ fontSize: 11, fill: '#8E95A0' }}
                      axisLine={false}
                      tickLine={false}
                    />
                    <YAxis
                      yAxisId="cny"
                      tick={{ fontSize: 11, fill: '#8E95A0' }}
                      axisLine={false}
                      tickLine={false}
                      width={48}
                      hide={currencyView === 'USD'}
                    />
                    {showUsd && (showDualAxis || currencyView === 'USD') && (
                      <YAxis
                        yAxisId="usd"
                        orientation={showDualAxis ? 'right' : 'left'}
                        tick={{ fontSize: 11, fill: '#4B8DF8' }}
                        axisLine={false}
                        tickLine={false}
                        width={46}
                      />
                    )}
                    <Tooltip
                      contentStyle={{
                        borderRadius: '12px',
                        border: '1px solid #ECEEF2',
                        fontSize: '12px',
                      }}
                      formatter={(val: unknown, name: string | number | undefined) => {
                        if (name === 'usdMetric') {
                          return [formatMoney(Number(val) || 0, 'USD'), `美元${focusLabel}`];
                        }
                        return [formatMoney(Number(val) || 0, 'CNY'), `人民币${focusLabel}`];
                      }}
                    />
                    {showCny && (
                      <Bar
                        yAxisId="cny"
                        dataKey="cnyMetric"
                        name="cnyMetric"
                        fill={cnyColor}
                        radius={[5, 5, 0, 0]}
                        maxBarSize={20}
                      />
                    )}
                    {showUsd && (currencyView === 'USD' || hasUsdData) && (
                      <Bar
                        yAxisId={showDualAxis || currencyView === 'USD' ? 'usd' : 'cny'}
                        dataKey="usdMetric"
                        name="usdMetric"
                        fill={usdColor}
                        radius={[5, 5, 0, 0]}
                        maxBarSize={20}
                      />
                    )}
                  </BarChart>
                )}
              </ResponsiveContainer>
            </div>

            <div className="pt-1 flex flex-wrap items-center justify-between gap-2 text-xs">
              <div className="text-[#8E95A0] font-mono-tabular flex flex-wrap items-center gap-x-3 gap-y-0.5">
                {showCny && (
                  <span>
                    {avgLabel}
                    {focusLabel}：
                    <span className="font-bold" style={{ color: cnyColor }}>
                      {formatMoney(avgCnyFocus, 'CNY')}
                    </span>
                  </span>
                )}
                {showUsd && (currencyView === 'USD' || hasUsdData) && (
                  <span>
                    {currencyView === 'USD' ? `${avgLabel}${focusLabel}：` : ''}
                    <span className="font-bold text-[#4B8DF8]">
                      {formatMoney(avgUsdFocus, 'USD')}
                    </span>
                  </span>
                )}
              </div>
              <div className="flex items-center gap-4">
                {(
                  [
                    { id: 'expense', label: '支出', color: '#2BB69B' },
                    { id: 'income', label: '收入', color: '#F26C57' },
                    { id: 'net', label: '结余', color: '#6366F1' },
                  ] as const
                ).map((item) => (
                  <button
                    key={item.id}
                    type="button"
                    onClick={() => setFocusMetric(item.id)}
                    className={`inline-flex items-center gap-1 cursor-pointer ${
                      focusMetric === item.id ? 'font-bold text-[#2B2E34]' : 'text-[#8E95A0]'
                    }`}
                  >
                    <span
                      className="w-1.5 h-1.5 rounded-full"
                      style={{ backgroundColor: item.color }}
                    />
                    <span>{item.label}</span>
                  </button>
                ))}
              </div>
            </div>
          </>
        )}
      </section>

      {/* ONE Unified 账单统计 Table Card */}
      <section className="bg-white border border-[#F0F1F4] rounded-2xl shadow-[0_2px_12px_rgba(0,0,0,0.03)] overflow-hidden">
        <div className="px-5 py-3.5 border-b border-[#F3F4F6] flex items-center justify-between">
          <h3 className="text-base font-bold text-[#2B2E34]">账单统计</h3>
          {currencyView === 'both' && hasUsdData && (
            <span className="text-[11px] text-[#8E95A0]">
              上：人民币 · <span className="text-[#4B8DF8]">下：美元</span>
            </span>
          )}
        </div>

        <div className="overflow-x-auto">
          <table className="w-full text-xs sm:text-sm">
            <thead>
              <tr className="bg-[#FAFAFB] text-[#5A606B] font-semibold">
                <th className="py-2.5 px-4 text-left font-medium">日期</th>
                <th className="py-2.5 px-3 text-right font-medium">支出</th>
                <th className="py-2.5 px-3 text-right font-medium">收入</th>
                <th className="py-2.5 px-4 text-right font-medium">结余</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-[#F3F4F6] font-mono-tabular">
              <tr className="bg-white">
                <td className="py-3 px-4 text-[#8E95A0] font-sans align-top">总计</td>
                <td className="py-3 px-3 text-right align-top">
                  {renderDualCell(totals.cnyExpense, totals.usdExpense, 'text-[#F26C57] font-semibold')}
                </td>
                <td className="py-3 px-3 text-right align-top">
                  {renderDualCell(totals.cnyIncome, totals.usdIncome, 'text-[#2B2E34] font-semibold')}
                </td>
                <td className="py-3 px-4 text-right align-top">
                  {renderDualCell(totals.cnyNet, totals.usdNet, 'text-[#2B2E34] font-semibold', true)}
                </td>
              </tr>
              <tr className="bg-[#FCFCFD]">
                <td className="py-3 px-4 text-[#8E95A0] font-sans align-top">{avgLabel}</td>
                <td className="py-3 px-3 text-right align-top">
                  {renderDualCell(avg.cnyExpense, avg.usdExpense, 'text-[#F26C57]')}
                </td>
                <td className="py-3 px-3 text-right align-top">
                  {renderDualCell(avg.cnyIncome, avg.usdIncome, 'text-[#2B2E34]')}
                </td>
                <td className="py-3 px-4 text-right align-top">
                  {renderDualCell(avg.cnyNet, avg.usdNet, 'text-[#2B2E34]', true)}
                </td>
              </tr>
              {tableRows.map((row) => {
                const isExpanded = expandedRow === row.key;
                const displayDate =
                  periodMode === 'year'
                    ? `${targetYear}.${row.label.replace('月', '')}`
                    : row.label;
                return (
                  <tr
                    key={row.key}
                    onClick={() => setExpandedRow(isExpanded ? null : row.key)}
                    className={`cursor-pointer transition-colors ${
                      row.items.length > 0 ? 'hover:bg-[#FAFAFB]' : 'opacity-55'
                    }`}
                  >
                    <td className="py-3 px-4 text-[#8E95A0] whitespace-nowrap align-top">
                      <span className="inline-flex items-center gap-1">
                        {displayDate}
                        {row.items.length > 0 && (
                          <ChevronDown
                            className={`w-3.5 h-3.5 text-[#C0C5CE] transition-transform ${
                              isExpanded ? 'rotate-180' : ''
                            }`}
                          />
                        )}
                      </span>
                    </td>
                    <td className="py-3 px-3 text-right align-top">
                      {renderDualCell(row.cnyExpense, row.usdExpense, 'text-[#F26C57]')}
                    </td>
                    <td className="py-3 px-3 text-right align-top">
                      {renderDualCell(row.cnyIncome, row.usdIncome, 'text-[#2B2E34]')}
                    </td>
                    <td className="py-3 px-4 text-right align-top">
                      {renderDualCell(row.cnyNet, row.usdNet, 'text-[#2B2E34]', true)}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>

        {/* Inline Expanded Period Details (Shows both CNY & USD transactions together) */}
        {expandedRow && (() => {
          const matched = tableRows.find((r) => r.key === expandedRow);
          if (!matched || matched.items.length === 0) return null;
          return (
            <div className="px-4 py-3 bg-[#FAFAFB] border-t border-[#F0F1F4] space-y-2">
              <p className="text-xs font-semibold text-[#5A606B]">
                {matched.label} 明细（{matched.items.length} 笔）
              </p>
              <div className="space-y-1.5">
                {matched.items.slice(0, 15).map((tx) => {
                  const cur = resolveTxCurrency(tx, ledgerMap.get(tx.ledgerId));
                  const isUsd = cur === 'USD';
                  return (
                    <div key={tx.id} className="flex items-center justify-between text-xs">
                      <div className="flex items-center gap-2 min-w-0">
                        <CategoryIconBadge name={tx.categoryName} type={tx.type} size="sm" />
                        <span className="text-[#2B2E34] truncate">
                          {tx.categoryName}
                          {tx.note ? ` · ${tx.note}` : ''}
                        </span>
                      </div>
                      <span
                        className={`font-mono-tabular font-semibold shrink-0 ${
                          isUsd
                            ? 'text-[#4B8DF8]'
                            : tx.type === 'income'
                              ? 'text-[#2BB69B]'
                              : 'text-[#2B2E34]'
                        }`}
                      >
                        {tx.type === 'income' ? '+' : '-'}
                        {formatMoney(tx.amount, cur)}
                      </span>
                    </div>
                  );
                })}
              </div>
            </div>
          );
        })()}
      </section>
    </div>
  );
}
