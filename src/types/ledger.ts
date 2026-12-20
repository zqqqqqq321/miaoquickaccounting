export type CurrencyCode = 'CNY' | 'USD' | 'HKD' | 'JPY' | 'EUR';
export type LedgerCurrency = 'DUAL' | CurrencyCode;
export type PrimaryCurrency = 'CNY' | 'USD';
export type CategoryType = 'expense' | 'income';
export type TransactionSource = 'manual' | 'gemini';
export type AccountType = 'cash' | 'bank' | 'ewallet' | 'credit' | 'investment' | 'other';

export interface UserProfile {
  uid: string;
  displayName: string;
  email: string;
  shortcutToken: string;
  defaultLedgerId?: string;
  createdAt?: unknown;
  updatedAt?: unknown;
}

export interface Ledger {
  id: string;
  ownerId: string;
  name: string;
  description: string;
  currency: LedgerCurrency;
  color: string;
  monthlyBudget: number;
  createdAt?: unknown;
  updatedAt?: unknown;
}

export interface Account {
  id: string;
  ownerId: string;
  name: string;
  type: AccountType;
  currency: CurrencyCode;
  initialBalance: number;
  color: string;
  note: string;
  includeInTotal: boolean;
  createdAt?: unknown;
  updatedAt?: unknown;
}

export interface Category {
  id: string;
  ownerId: string;
  ledgerId: string;
  type: CategoryType;
  name: string;
  color: string;
  icon: string;
  sortOrder: number;
  createdAt?: unknown;
  updatedAt?: unknown;
}

export interface Transaction {
  id: string;
  ownerId: string;
  ledgerId: string;
  categoryId: string;
  categoryName: string;
  type: CategoryType;
  amount: number;
  currency?: CurrencyCode;
  accountId?: string;
  accountName?: string;
  occurredAt: string; // YYYY-MM-DD
  note: string;
  source: TransactionSource;
  createdAt?: unknown;
  updatedAt?: unknown;
}

export const DUAL_CURRENCIES: PrimaryCurrency[] = ['CNY', 'USD'];

export const ACCOUNT_TYPES: AccountType[] = [
  'cash',
  'ewallet',
  'bank',
  'credit',
  'investment',
  'other',
];

export const ACCOUNT_TYPE_LABELS: Record<AccountType, string> = {
  cash: '现金',
  ewallet: '电子钱包',
  bank: '银行卡',
  credit: '信用卡',
  investment: '投资理财',
  other: '其他账户',
};

export const CURRENCY_SYMBOLS: Record<CurrencyCode, string> = {
  CNY: '¥',
  USD: '$',
  HKD: 'HK$',
  JPY: '¥',
  EUR: '€',
};

export const CURRENCY_LABELS: Record<CurrencyCode, string> = {
  CNY: '人民币 (CNY)',
  USD: '美元 (USD)',
  HKD: '港币 (HKD)',
  JPY: '日元 (JPY)',
  EUR: '欧元 (EUR)',
};

export const LEDGER_CURRENCY_LABELS: Record<LedgerCurrency, string> = {
  DUAL: '双币种 (人民币 ¥ + 美元 $)',
  CNY: '人民币 (CNY)',
  USD: '美元 (USD)',
  HKD: '港币 (HKD)',
  JPY: '日元 (JPY)',
  EUR: '欧元 (EUR)',
};

export const LEDGER_CURRENCY_SHORT_LABELS: Record<LedgerCurrency, string> = {
  DUAL: '双币种 ¥ / $',
  CNY: '人民币 ¥',
  USD: '美元 $',
  HKD: '港币 HK$',
  JPY: '日元 ¥',
  EUR: '欧元 €',
};

export const CURRENCY_SHORT_LABELS: Record<CurrencyCode, string> = {
  CNY: '人民币 ¥',
  USD: '美元 $',
  HKD: '港币 HK$',
  JPY: '日元 ¥',
  EUR: '欧元 €',
};

export const LEDGER_COLORS = [
  '#F26C57', // Coral
  '#E89A1C', // Amber
  '#2BB69B', // Mint Teal
  '#4B8DF8', // Sky Blue
  '#8B6CE8', // Soft Violet
  '#C97B63', // Terracotta
];

export const VALIDATION_LIMITS = {
  LEDGER_NAME_MAX: 40,
  LEDGER_DESC_MAX: 120,
  ACCOUNT_NAME_MAX: 40,
  ACCOUNT_NOTE_MAX: 120,
  CATEGORY_NAME_MAX: 32,
  NOTE_MAX: 140,
  AMOUNT_MAX: 100000000,
};

export function resolveTxCurrency(tx: Transaction, ledger?: Ledger | null): CurrencyCode {
  if (tx.currency) return tx.currency;
  if (ledger?.currency && ledger.currency !== 'DUAL') return ledger.currency;
  return 'CNY';
}

export function formatMoney(amount: number, currency: CurrencyCode = 'CNY'): string {
  const symbol = CURRENCY_SYMBOLS[currency] ?? '¥';
  const absVal = Math.abs(amount);
  const formatted = absVal.toLocaleString('zh-CN', {
    minimumFractionDigits: currency === 'JPY' ? 0 : 2,
    maximumFractionDigits: currency === 'JPY' ? 0 : 2,
  });
  return `${amount < 0 ? '-' : ''}${symbol}${formatted}`;
}

export function formatAmountPlain(amount: number, currency: CurrencyCode = 'CNY'): string {
  return amount.toLocaleString('zh-CN', {
    minimumFractionDigits: currency === 'JPY' ? 0 : 2,
    maximumFractionDigits: currency === 'JPY' ? 0 : 2,
  });
}

export function getTodayDateStr(): string {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function formatDateShortDot(dateStr: string): string {
  const [, m, d] = dateStr.split('-');
  if (!m || !d) return dateStr;
  return `${Number(m)}.${d}`;
}

export function formatDateWithWeekday(dateStr: string): string {
  const [y, m, d] = dateStr.split('-').map(Number);
  if (!y || !m || !d) return dateStr;
  const dt = new Date(y, m - 1, d);
  const weekdays = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
  return `${y}年${m}月${d}日 · ${weekdays[dt.getDay()]}`;
}
