import {
  collection,
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  getDocs,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import type { User } from 'firebase/auth';
import { db, handleFirestoreError, OperationType } from './firebase';
import {
  type AccountType,
  type CategoryType,
  type CurrencyCode,
  type LedgerCurrency,
  type TransactionSource,
  type UserProfile,
  VALIDATION_LIMITS,
} from '../types/ledger';

function generateId(prefix: string): string {
  const rand = Math.random().toString(36).slice(2, 10);
  return `${prefix}_${Date.now()}_${rand}`;
}

function generateProfileToken(): string {
  const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  let token = 'lf_';
  for (let i = 0; i < 20; i += 1) {
    token += chars[Math.floor(Math.random() * chars.length)];
  }
  return token;
}

function sanitizeText(input: string, maxLen: number): string {
  return input.trim().slice(0, maxLen);
}

function sanitizeAmount(amount: number): number {
  const rounded = Math.round(Number(amount) * 100) / 100;
  if (!Number.isFinite(rounded) || rounded <= 0) {
    return 0.01;
  }
  return Math.min(rounded, VALIDATION_LIMITS.AMOUNT_MAX);
}

function sanitizeSignedBalance(amount: number): number {
  const rounded = Math.round(Number(amount) * 100) / 100;
  if (!Number.isFinite(rounded)) return 0;
  return Math.max(-VALIDATION_LIMITS.AMOUNT_MAX, Math.min(VALIDATION_LIMITS.AMOUNT_MAX, rounded));
}

export async function ensureUserProfile(user: User): Promise<UserProfile> {
  const path = `users/${user.uid}`;
  try {
    const userRef = doc(db, 'users', user.uid);
    const snap = await getDoc(userRef);
    if (snap.exists()) {
      return snap.data() as UserProfile;
    }

    const profile: UserProfile = {
      uid: user.uid,
      displayName:
        sanitizeText(user.displayName || user.email?.split('@')[0] || '记账用户', 100) ||
        '记账用户',
      email: sanitizeText(user.email || 'user@example.com', 200),
      shortcutToken: generateProfileToken(),
    };

    await setDoc(userRef, {
      ...profile,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    return profile;
  } catch (error) {
    handleFirestoreError(error, OperationType.WRITE, path);
  }
}

export async function seedStarterLedger(uid: string): Promise<string> {
  const ledgerId = generateId('ldg');
  const ledgerPath = `ledgers/${ledgerId}`;
  try {
    await setDoc(doc(db, 'ledgers', ledgerId), {
      ownerId: uid,
      name: '日常账本',
      description: '每日餐饮、交通、居家与固定收入记录',
      currency: 'CNY',
      color: '#F26C57',
      monthlyBudget: 8000,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    return ledgerId;
  } catch (error) {
    handleFirestoreError(error, OperationType.CREATE, ledgerPath);
  }
}

export async function seedStarterCategories(uid: string): Promise<void> {
  const path = 'categories';
  try {
    const starterCategories: Array<{
      type: CategoryType;
      name: string;
      color: string;
      icon: string;
    }> = [
      { type: 'expense', name: '餐饮', color: '#E89A1C', icon: 'utensils' },
      { type: 'expense', name: '日用品', color: '#3F98B6', icon: 'shopping-bag' },
      { type: 'expense', name: '交通', color: '#2E9E77', icon: 'car' },
      { type: 'expense', name: '住宿', color: '#7D8B68', icon: 'home' },
      { type: 'expense', name: '娱乐', color: '#5A73C4', icon: 'gamepad' },
      { type: 'expense', name: '医疗', color: '#C95A6B', icon: 'heart-pulse' },
      { type: 'expense', name: '学习', color: '#4B8D7A', icon: 'graduation-cap' },
      { type: 'expense', name: '旅游', color: '#C28A5B', icon: 'plane' },
      { type: 'expense', name: '服饰', color: '#B0745A', icon: 'shirt' },
      { type: 'expense', name: '其他', color: '#6E7582', icon: 'star' },
      { type: 'income', name: '工资', color: '#E89A1C', icon: 'wallet' },
      { type: 'income', name: '奖金', color: '#2BB69B', icon: 'award' },
      { type: 'income', name: '投资收益', color: '#C95A6B', icon: 'trending-up' },
      { type: 'income', name: '收红包', color: '#D4625A', icon: 'gift' },
    ];

    const batch = writeBatch(db);
    starterCategories.forEach((cat, idx) => {
      const catId = generateId('cat');
      batch.set(doc(db, 'categories', catId), {
        ownerId: uid,
        ledgerId: 'global',
        type: cat.type,
        name: cat.name,
        color: cat.color,
        icon: cat.icon,
        sortOrder: idx + 1,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    });
    await batch.commit();
  } catch (error) {
    handleFirestoreError(error, OperationType.CREATE, path);
  }
}

export async function seedStarterAccounts(uid: string): Promise<void> {
  const path = 'accounts';
  try {
    const starter: Array<{
      name: string;
      type: AccountType;
      currency: CurrencyCode;
      color: string;
      note: string;
    }> = [
      { name: '现金', type: 'cash', currency: 'CNY', color: '#E89A1C', note: '随身钱包现金' },
      { name: '微信零钱', type: 'ewallet', currency: 'CNY', color: '#2BB69B', note: '日常移动支付' },
      { name: '支付宝', type: 'ewallet', currency: 'CNY', color: '#4B8DF8', note: '线上消费与余额宝' },
      { name: '银行卡', type: 'bank', currency: 'CNY', color: '#F26C57', note: '主要储蓄账户' },
    ];

    const batch = writeBatch(db);
    starter.forEach((acc) => {
      const accId = generateId('acc');
      batch.set(doc(db, 'accounts', accId), {
        ownerId: uid,
        name: acc.name,
        type: acc.type,
        currency: acc.currency,
        initialBalance: 0,
        color: acc.color,
        note: acc.note,
        includeInTotal: true,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    });
    await batch.commit();
  } catch (error) {
    handleFirestoreError(error, OperationType.CREATE, path);
  }
}

export async function createLedger(
  uid: string,
  input: {
    name: string;
    description: string;
    currency: LedgerCurrency;
    color: string;
    monthlyBudget: number;
  }
): Promise<string> {
  const ledgerId = generateId('ldg');
  const path = `ledgers/${ledgerId}`;
  try {
    const safeName = sanitizeText(input.name, VALIDATION_LIMITS.LEDGER_NAME_MAX);
    if (!safeName) {
      throw new Error('账本名称不能为空');
    }
    const safeBudget =
      Number.isFinite(input.monthlyBudget) && input.monthlyBudget >= 0
        ? Math.min(Math.round(input.monthlyBudget * 100) / 100, VALIDATION_LIMITS.AMOUNT_MAX)
        : 0;

    await setDoc(doc(db, 'ledgers', ledgerId), {
      ownerId: uid,
      name: safeName,
      description: sanitizeText(input.description, VALIDATION_LIMITS.LEDGER_DESC_MAX),
      currency: input.currency,
      color: sanitizeText(input.color || '#F26C57', 24),
      monthlyBudget: safeBudget,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });

    return ledgerId;
  } catch (error) {
    handleFirestoreError(error, OperationType.CREATE, path);
  }
}

export async function updateLedger(
  ledgerId: string,
  input: {
    name: string;
    description: string;
    currency: LedgerCurrency;
    color: string;
    monthlyBudget: number;
  }
): Promise<void> {
  const path = `ledgers/${ledgerId}`;
  try {
    const safeBudget =
      Number.isFinite(input.monthlyBudget) && input.monthlyBudget >= 0
        ? Math.min(Math.round(input.monthlyBudget * 100) / 100, VALIDATION_LIMITS.AMOUNT_MAX)
        : 0;
    await updateDoc(doc(db, 'ledgers', ledgerId), {
      name: sanitizeText(input.name, VALIDATION_LIMITS.LEDGER_NAME_MAX) || '未命名账本',
      description: sanitizeText(input.description, VALIDATION_LIMITS.LEDGER_DESC_MAX),
      currency: input.currency,
      color: sanitizeText(input.color || '#F26C57', 24),
      monthlyBudget: safeBudget,
      updatedAt: serverTimestamp(),
    });
  } catch (error) {
    handleFirestoreError(error, OperationType.UPDATE, path);
  }
}

export async function deleteLedgerWithChildren(uid: string, ledgerId: string): Promise<void> {
  const path = `ledgers/${ledgerId}`;
  try {
    const txSnap = await getDocs(
      query(
        collection(db, 'transactions'),
        where('ownerId', '==', uid),
        where('ledgerId', '==', ledgerId)
      )
    );

    const refs = [...txSnap.docs.map((d) => d.ref), doc(db, 'ledgers', ledgerId)];
    for (let i = 0; i < refs.length; i += 400) {
      const batch = writeBatch(db);
      refs.slice(i, i + 400).forEach((r) => batch.delete(r));
      await batch.commit();
    }
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, path);
  }
}

export async function createAccount(
  uid: string,
  input: {
    name: string;
    type: AccountType;
    currency: CurrencyCode;
    initialBalance: number;
    color: string;
    note: string;
    includeInTotal: boolean;
  }
): Promise<string> {
  const accountId = generateId('acc');
  const path = `accounts/${accountId}`;
  try {
    const safeName = sanitizeText(input.name, VALIDATION_LIMITS.ACCOUNT_NAME_MAX);
    if (!safeName) {
      throw new Error('账户名称不能为空');
    }
    await setDoc(doc(db, 'accounts', accountId), {
      ownerId: uid,
      name: safeName,
      type: input.type,
      currency: input.currency,
      initialBalance: sanitizeSignedBalance(input.initialBalance),
      color: sanitizeText(input.color || '#F26C57', 24),
      note: sanitizeText(input.note, VALIDATION_LIMITS.ACCOUNT_NOTE_MAX),
      includeInTotal: Boolean(input.includeInTotal),
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    return accountId;
  } catch (error) {
    handleFirestoreError(error, OperationType.CREATE, path);
  }
}

export async function updateAccount(
  accountId: string,
  input: {
    name: string;
    type: AccountType;
    currency: CurrencyCode;
    initialBalance: number;
    color: string;
    note: string;
    includeInTotal: boolean;
  }
): Promise<void> {
  const path = `accounts/${accountId}`;
  try {
    await updateDoc(doc(db, 'accounts', accountId), {
      name: sanitizeText(input.name, VALIDATION_LIMITS.ACCOUNT_NAME_MAX) || '未命名账户',
      type: input.type,
      currency: input.currency,
      initialBalance: sanitizeSignedBalance(input.initialBalance),
      color: sanitizeText(input.color || '#F26C57', 24),
      note: sanitizeText(input.note, VALIDATION_LIMITS.ACCOUNT_NOTE_MAX),
      includeInTotal: Boolean(input.includeInTotal),
      updatedAt: serverTimestamp(),
    });
  } catch (error) {
    handleFirestoreError(error, OperationType.UPDATE, path);
  }
}

export async function deleteAccount(accountId: string): Promise<void> {
  const path = `accounts/${accountId}`;
  try {
    await deleteDoc(doc(db, 'accounts', accountId));
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, path);
  }
}

export async function createCategory(
  uid: string,
  input: {
    type: CategoryType;
    name: string;
    color?: string;
    icon?: string;
    sortOrder?: number;
  }
): Promise<string> {
  const categoryId = generateId('cat');
  const path = `categories/${categoryId}`;
  try {
    const safeName = sanitizeText(input.name, VALIDATION_LIMITS.CATEGORY_NAME_MAX);
    if (!safeName) {
      throw new Error('细分条目名称不能为空');
    }
    await setDoc(doc(db, 'categories', categoryId), {
      ownerId: uid,
      ledgerId: 'global',
      type: input.type,
      name: safeName,
      color: sanitizeText(input.color || (input.type === 'expense' ? '#F26C57' : '#2BB69B'), 24),
      icon: sanitizeText(input.icon || 'tag', 32),
      sortOrder: Math.max(0, Math.min(10000, Math.round(input.sortOrder ?? 99))),
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    return categoryId;
  } catch (error) {
    handleFirestoreError(error, OperationType.CREATE, path);
  }
}

export async function updateCategoryName(categoryId: string, name: string): Promise<void> {
  const path = `categories/${categoryId}`;
  try {
    const safeName = sanitizeText(name, VALIDATION_LIMITS.CATEGORY_NAME_MAX);
    if (!safeName) return;
    await updateDoc(doc(db, 'categories', categoryId), {
      name: safeName,
      updatedAt: serverTimestamp(),
    });
  } catch (error) {
    handleFirestoreError(error, OperationType.UPDATE, path);
  }
}

export async function deleteCategory(categoryId: string): Promise<void> {
  const path = `categories/${categoryId}`;
  try {
    await deleteDoc(doc(db, 'categories', categoryId));
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, path);
  }
}

export async function createTransaction(
  uid: string,
  input: {
    ledgerId: string;
    categoryId: string;
    categoryName: string;
    type: CategoryType;
    amount: number;
    currency: CurrencyCode;
    accountId?: string;
    accountName?: string;
    occurredAt: string;
    note: string;
    source: TransactionSource;
  }
): Promise<string> {
  const txId = generateId('tx');
  const path = `transactions/${txId}`;
  try {
    const payload: Record<string, unknown> = {
      ownerId: uid,
      ledgerId: input.ledgerId,
      categoryId: input.categoryId,
      categoryName: sanitizeText(input.categoryName, VALIDATION_LIMITS.CATEGORY_NAME_MAX) || '未分类',
      type: input.type,
      amount: sanitizeAmount(input.amount),
      currency: input.currency || 'CNY',
      occurredAt: /^\d{4}-\d{2}-\d{2}$/.test(input.occurredAt)
        ? input.occurredAt
        : new Date().toISOString().slice(0, 10),
      note: sanitizeText(input.note, VALIDATION_LIMITS.NOTE_MAX),
      source: input.source,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    };
    if (input.accountId) {
      payload.accountId = input.accountId;
      payload.accountName = sanitizeText(input.accountName || '', VALIDATION_LIMITS.ACCOUNT_NAME_MAX);
    }
    await setDoc(doc(db, 'transactions', txId), payload);
    return txId;
  } catch (error) {
    handleFirestoreError(error, OperationType.CREATE, path);
  }
}

export async function updateTransaction(
  txId: string,
  input: {
    ledgerId: string;
    categoryId: string;
    categoryName: string;
    type: CategoryType;
    amount: number;
    currency: CurrencyCode;
    accountId?: string;
    accountName?: string;
    occurredAt: string;
    note: string;
  }
): Promise<void> {
  const path = `transactions/${txId}`;
  try {
    const payload: Record<string, unknown> = {
      ledgerId: input.ledgerId,
      categoryId: input.categoryId,
      categoryName: sanitizeText(input.categoryName, VALIDATION_LIMITS.CATEGORY_NAME_MAX) || '未分类',
      type: input.type,
      amount: sanitizeAmount(input.amount),
      currency: input.currency || 'CNY',
      occurredAt: /^\d{4}-\d{2}-\d{2}$/.test(input.occurredAt)
        ? input.occurredAt
        : new Date().toISOString().slice(0, 10),
      note: sanitizeText(input.note, VALIDATION_LIMITS.NOTE_MAX),
      updatedAt: serverTimestamp(),
    };
    if (input.accountId) {
      payload.accountId = input.accountId;
      payload.accountName = sanitizeText(input.accountName || '', VALIDATION_LIMITS.ACCOUNT_NAME_MAX);
    } else {
      payload.accountId = deleteField();
      payload.accountName = deleteField();
    }
    await updateDoc(doc(db, 'transactions', txId), payload);
  } catch (error) {
    handleFirestoreError(error, OperationType.UPDATE, path);
  }
}

export async function deleteTransaction(txId: string): Promise<void> {
  const path = `transactions/${txId}`;
  try {
    await deleteDoc(doc(db, 'transactions', txId));
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, path);
  }
}
