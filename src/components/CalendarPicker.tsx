import { useEffect, useMemo, useState } from 'react';
import { Calendar as CalendarIcon, ChevronLeft, ChevronRight, X } from 'lucide-react';
import { formatDateShortDot, getTodayDateStr } from '../types/ledger';

interface CalendarPickerProps {
  value: string; // YYYY-MM-DD
  onChange: (nextDate: string) => void;
  compact?: boolean;
}

function pad2(n: number): string {
  return String(n).padStart(2, '0');
}

function toDateStr(year: number, monthIndex: number, day: number): string {
  return `${year}-${pad2(monthIndex + 1)}-${pad2(day)}`;
}

function shiftDays(baseStr: string, deltaDays: number): string {
  const [y, m, d] = baseStr.split('-').map(Number);
  const dt = new Date(y, m - 1, d + deltaDays);
  return toDateStr(dt.getFullYear(), dt.getMonth(), dt.getDate());
}

export function CalendarPicker({ value, onChange, compact = false }: CalendarPickerProps) {
  const [open, setOpen] = useState(false);

  const parsed = useMemo(() => {
    const [y, m, d] = (value || getTodayDateStr()).split('-').map(Number);
    const now = new Date();
    return {
      year: y || now.getFullYear(),
      monthIndex: m ? m - 1 : now.getMonth(),
      day: d || now.getDate(),
    };
  }, [value]);

  const [viewYear, setViewYear] = useState(parsed.year);
  const [viewMonth, setViewMonth] = useState(parsed.monthIndex);

  useEffect(() => {
    if (open) {
      setViewYear(parsed.year);
      setViewMonth(parsed.monthIndex);
    }
  }, [open, parsed.year, parsed.monthIndex]);

  const todayStr = getTodayDateStr();
  const years = useMemo(() => {
    const base = new Date().getFullYear();
    const list: number[] = [];
    for (let y = base - 10; y <= base + 5; y += 1) list.push(y);
    return list;
  }, []);

  const calendarCells = useMemo(() => {
    const firstDayOfWeek = new Date(viewYear, viewMonth, 1).getDay();
    const daysInMonth = new Date(viewYear, viewMonth + 1, 0).getDate();
    const cells: Array<{ day: number | null; dateStr: string | null }> = [];
    for (let i = 0; i < firstDayOfWeek; i += 1) cells.push({ day: null, dateStr: null });
    for (let d = 1; d <= daysInMonth; d += 1) {
      cells.push({ day: d, dateStr: toDateStr(viewYear, viewMonth, d) });
    }
    while (cells.length % 7 !== 0) cells.push({ day: null, dateStr: null });
    return cells;
  }, [viewYear, viewMonth]);

  function prevMonth() {
    if (viewMonth === 0) {
      setViewYear((y) => y - 1);
      setViewMonth(11);
    } else {
      setViewMonth((m) => m - 1);
    }
  }

  function nextMonth() {
    if (viewMonth === 11) {
      setViewYear((y) => y + 1);
      setViewMonth(0);
    } else {
      setViewMonth((m) => m + 1);
    }
  }

  function pick(dateStr: string) {
    onChange(dateStr);
    setOpen(false);
  }

  return (
    <div className="relative">
      <button
        type="button"
        onClick={() => setOpen(true)}
        className={
          compact
            ? 'inline-flex items-center gap-1.5 text-sm font-semibold text-[#2B2E34] hover:text-[#F26C57] transition-colors cursor-pointer whitespace-nowrap'
            : 'w-full min-h-[42px] px-3 rounded-xl border border-[#E5E7EB] bg-[#F9FAFB] hover:border-[#F26C57] text-sm font-medium text-[#2B2E34] flex items-center gap-2 transition-colors cursor-pointer'
        }
      >
        <CalendarIcon className="w-4 h-4 text-[#5A606B] shrink-0" strokeWidth={1.7} />
        <span className="font-mono-tabular">{formatDateShortDot(value)}</span>
      </button>

      {open && (
        <div
          className="fixed inset-0 z-[70] bg-black/35 backdrop-blur-xs flex items-center justify-center p-4"
          onClick={() => setOpen(false)}
        >
          <div
            className="w-full max-w-sm bg-white rounded-3xl border border-[#ECEEF2] shadow-2xl p-5 space-y-4"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="flex items-center justify-between">
              <span className="text-base font-bold text-[#2B2E34]">选择记账日期</span>
              <button
                type="button"
                onClick={() => setOpen(false)}
                aria-label="关闭日历"
                className="w-8 h-8 rounded-full flex items-center justify-center text-[#8E95A0] hover:bg-[#F3F4F6] hover:text-[#2B2E34] cursor-pointer"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="flex items-center gap-2">
              {[
                { label: '今天', date: todayStr },
                { label: '昨天', date: shiftDays(todayStr, -1) },
                { label: '前天', date: shiftDays(todayStr, -2) },
              ].map((s) => (
                <button
                  key={s.label}
                  type="button"
                  onClick={() => pick(s.date)}
                  className={`flex-1 py-1.5 rounded-xl text-xs font-semibold transition-colors cursor-pointer ${
                    value === s.date
                      ? 'coral-gradient text-white'
                      : 'bg-[#F5F6F8] text-[#5A606B] hover:bg-[#EAECEF]'
                  }`}
                >
                  {s.label}
                </button>
              ))}
            </div>

            <div className="flex items-center justify-between gap-2 bg-[#F7F8FA] rounded-2xl p-1.5">
              <button
                type="button"
                onClick={prevMonth}
                aria-label="上个月"
                className="w-9 h-9 rounded-xl flex items-center justify-center text-[#5A606B] hover:bg-white cursor-pointer"
              >
                <ChevronLeft className="w-4 h-4" />
              </button>
              <div className="flex items-center gap-1.5">
                <select
                  aria-label="选择年份"
                  value={viewYear}
                  onChange={(e) => setViewYear(Number(e.target.value))}
                  className="bg-white border border-[#E5E7EB] rounded-lg px-2 py-1 text-xs font-bold text-[#2B2E34] font-mono-tabular focus:outline-none cursor-pointer"
                >
                  {years.map((y) => (
                    <option key={y} value={y}>
                      {y}年
                    </option>
                  ))}
                </select>
                <select
                  aria-label="选择月份"
                  value={viewMonth}
                  onChange={(e) => setViewMonth(Number(e.target.value))}
                  className="bg-white border border-[#E5E7EB] rounded-lg px-2 py-1 text-xs font-bold text-[#2B2E34] font-mono-tabular focus:outline-none cursor-pointer"
                >
                  {Array.from({ length: 12 }, (_, idx) => (
                    <option key={idx} value={idx}>
                      {idx + 1}月
                    </option>
                  ))}
                </select>
              </div>
              <button
                type="button"
                onClick={nextMonth}
                aria-label="下个月"
                className="w-9 h-9 rounded-xl flex items-center justify-center text-[#5A606B] hover:bg-white cursor-pointer"
              >
                <ChevronRight className="w-4 h-4" />
              </button>
            </div>

            <div className="grid grid-cols-7 text-center text-[11px] font-semibold text-[#8E95A0]">
              {['日', '一', '二', '三', '四', '五', '六'].map((wd) => (
                <div key={wd} className="py-1">
                  {wd}
                </div>
              ))}
            </div>

            <div className="grid grid-cols-7 gap-1">
              {calendarCells.map((cell, idx) => {
                if (!cell.day || !cell.dateStr) return <div key={`empty-${idx}`} className="h-9" />;
                const isSelected = cell.dateStr === value;
                const isToday = cell.dateStr === todayStr;
                return (
                  <button
                    key={cell.dateStr}
                    type="button"
                    onClick={() => pick(cell.dateStr!)}
                    className={`h-9 rounded-xl text-xs font-mono-tabular transition-all flex items-center justify-center cursor-pointer active:scale-95 ${
                      isSelected
                        ? 'coral-gradient text-white font-bold shadow-xs'
                        : isToday
                          ? 'ring-1.5 ring-[#F26C57]/60 text-[#F26C57] font-bold bg-[#FFF5F3]'
                          : 'text-[#2B2E34] hover:bg-[#F3F4F6]'
                    }`}
                  >
                    {cell.day}
                  </button>
                );
              })}
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
